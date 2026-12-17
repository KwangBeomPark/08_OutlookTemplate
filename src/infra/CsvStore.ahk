#Requires AutoHotkey v2.0

; ==============================================================================
; infra/CsvStore.ahk - 표 형식 파일(TSV/CSV)의 읽기·쓰기·백업 경계
;
; 계층: L0 인프라. 다른 어떤 파일도 #Include 하지 않는다 (ARCHITECTURE.md §2.1).
;
; 이 파일이 막는 핵심 결함 (F-4):
;   기존 ManagerGui.EnsureUtf8Bom()은 BOM이 없으면 조건 없이 FileRead(path,"UTF-8")로
;   읽고 그 결과를 BOM을 붙여 되썼다. 엑셀이 cp1250(폴란드어)이나 cp949(한국어)로
;   저장했다면 읽는 순간 깨지고, 깨진 내용이 UTF-8로 확정 저장된다. 되돌릴 수 없다.
;   그리고 이 경로는 엑셀 편집이 끝날 때마다 실행됐다.
;
;   CsvStore는 BOM이 없을 때 UTF-8 유효성을 엄격히 검사하고,
;   유효하지 않으면 재저장하지 않고 후보 인코딩을 제시하며 거부한다.
;
; 저장 규약 (SPEC.md §5.2):
;   - 쓰기: 항상 탭 구분 + UTF-8 with BOM + 원자적 쓰기(ReplaceFileW)
;   - 읽기: 헤더 행을 보고 탭 / ';' / ',' 자동 감지
;   - 셀 안 목록 구분자: ';'  (열 구분자가 탭이므로 충돌하지 않는다)
; ==============================================================================

class CsvStore {
    static ColumnDelimiter := "`t"     ; 쓸 때는 항상 탭
    static ListSeparator := ";"        ; 셀 안에서 그룹 토큰을 나열할 때

    ; ==========================================================================
    ; 1. 인코딩 경계
    ; ==========================================================================

    ; 파일 전체를 바이트로 읽는다.
    static ReadBytes(path) {
        if !FileExist(path)
            throw I18n.Err("data.csvNoFile", path)

        f := FileOpen(path, "r")
        if !f
            throw I18n.Err("data.csvCantOpen", path)
        try {
            size := f.Length
            if (size = 0)
                return Buffer(0, 0)
            ; AHK는 텍스트 모드로 열 때 BOM을 건너뛰므로 Pos가 3바이트 뒤에서 시작한다.
            ; 바이트를 그대로 검사해야 하므로 처음으로 되돌린다.
            f.Pos := 0
            buf := Buffer(size, 0)
            read := f.RawRead(buf, size)
            if (read != size)
                throw I18n.Err("data.csvReadShort", path)
            return buf
        } finally {
            f.Close()
        }
    }

    static HasUtf8Bom(buf) {
        if (buf.Size < 3)
            return false
        return NumGet(buf, 0, "UChar") = 0xEF
            && NumGet(buf, 1, "UChar") = 0xBB
            && NumGet(buf, 2, "UChar") = 0xBF
    }

    ; RFC 3629 엄격 검사. 과장 인코딩(overlong), 서로게이트, 범위 초과를 모두 거부한다.
    ;
    ; 이것이 손상 방지의 핵심이다. cp1250의 'ą'(0xB9)나 cp949의 '가'(0xB0 0xA1)는
    ; 선행 바이트 없이 연속 바이트(0x80-0xBF)가 나타나므로 여기서 걸린다.
    static IsValidUtf8(buf, offset := 0) {
        size := buf.Size
        i := offset
        while (i < size) {
            b := NumGet(buf, i, "UChar")

            if (b <= 0x7F) {
                i++
                continue
            }

            if (b >= 0xC2 && b <= 0xDF) {
                need := 1, lo := 0x80, hi := 0xBF
            } else if (b = 0xE0) {
                need := 2, lo := 0xA0, hi := 0xBF
            } else if (b >= 0xE1 && b <= 0xEC) {
                need := 2, lo := 0x80, hi := 0xBF
            } else if (b = 0xED) {
                need := 2, lo := 0x80, hi := 0x9F     ; 서로게이트 영역 차단
            } else if (b >= 0xEE && b <= 0xEF) {
                need := 2, lo := 0x80, hi := 0xBF
            } else if (b = 0xF0) {
                need := 3, lo := 0x90, hi := 0xBF
            } else if (b >= 0xF1 && b <= 0xF3) {
                need := 3, lo := 0x80, hi := 0xBF
            } else if (b = 0xF4) {
                need := 3, lo := 0x80, hi := 0x8F     ; U+10FFFF 초과 차단
            } else {
                return false                           ; 0x80-0xC1, 0xF5-0xFF
            }

            ; 연속 바이트가 모자라면 (잘린 파일) 유효하지 않다
            if (i + need > size - 1)
                return false

            ; 첫 연속 바이트는 좁은 범위, 나머지는 0x80-0xBF
            first := NumGet(buf, i + 1, "UChar")
            if (first < lo || first > hi)
                return false
            k := 2
            while (k <= need) {
                c := NumGet(buf, i + k, "UChar")
                if (c < 0x80 || c > 0xBF)
                    return false
                k++
            }
            i += need + 1
        }
        return true
    }

    static HasNonAscii(buf, offset := 0) {
        i := offset
        while (i < buf.Size) {
            if (NumGet(buf, i, "UChar") > 0x7F)
                return true
            i++
        }
        return false
    }

    ; 인코딩 진단. 재저장 여부를 판단하는 쪽에서 쓴다.
    static Inspect(path) {
        buf := this.ReadBytes(path)
        hasBom := this.HasUtf8Bom(buf)
        offset := hasBom ? 3 : 0
        validUtf8 := this.IsValidUtf8(buf, offset)
        nonAscii := this.HasNonAscii(buf, offset)

        return {
            Path: path,
            Bytes: buf.Size,
            HasBom: hasBom,
            IsValidUtf8: validUtf8,
            HasNonAscii: nonAscii,
            ; BOM이 있거나, 유효한 UTF-8이거나, 순수 ASCII면 안전하게 읽을 수 있다.
            IsSafeToRead: (hasBom || validUtf8 || !nonAscii),
            ; 재저장이 필요한가 (BOM이 없지만 안전하게 읽을 수 있는 경우)
            NeedsBomRepair: (!hasBom && (validUtf8 || !nonAscii))
        }
    }

    ; 깨진 인코딩일 때 사용자에게 보여줄 후보 해석. 여기서 자동 선택하지 않는다.
    static EncodingCandidates(path, previewChars := 120) {
        buf := this.ReadBytes(path)
        out := []
        for cp in [1250, 949, 1252, 1251] {
            try {
                text := StrGet(buf, buf.Size, "CP" . cp)
                text := StrReplace(StrReplace(text, "`r", " "), "`n", " ")
                out.Push({ CodePage: cp, Preview: SubStr(text, 1, previewChars) })
            }
        }
        return out
    }

    ; 깨진 인코딩을 거부할 때 사람에게 보여줄 글.
    ;
    ; ★ 순수 함수다 - 파일을 보지 않고 받은 후보만 엮는다. 그래야 시험이 **문구
    ;   자체**를 볼 수 있다. 전에는 이 글이 ReadText 안에 박혀 있었고, 마지막 줄이
    ;   "설정 화면에서 인코딩을 명시적으로 선택해 가져오세요" 였다.
    ;   **그런 화면이 없다.** 후보를 보여주고 읽기를 멈추는 것까지만 구현돼 있어서,
    ;   이 글을 읽은 사람은 없는 기능을 찾아 설정 화면을 뒤지게 된다. 그리고 이 글이
    ;   뜨는 날은 주소록을 못 읽는 날이므로, 가장 헤매면 안 되는 날이다.
    ;
    ; ★ 그래서 **실제로 할 수 있는 것만** 적는다. 둘 다 앱 밖에서 끝난다 -
    ;   이 글이 뜰 때는 설정 화면이 아예 못 열릴 수도 있기 때문이다.
    ; useLang: 화면 언어(Lang). 안 주면 한국어다. ReadText 는 I18n.Err 로 던지므로
    ;   화면은 Lang.ErrText 로 그 사람의 언어 글을 얻는다 (같은 열쇠 · 같은 인자).
    static EncodingRefusalText(path, candidates := "", useLang := 0) {
        ui := IsObject(useLang) ? useLang : Lang("ko")
        return ui.Tr(CsvStore._EncodingRefusalKey(candidates), String(path)
            , CsvStore._CandidateLines(candidates))
    }

    ; 후보가 있으면 후보를 보여 주는 글, 없으면 그것이 빠진 글.
    static _EncodingRefusalKey(candidates) {
        return (candidates is Array && candidates.Length > 0) ? "data.encRefusalCands" : "data.encRefusal"
    }

    ; 후보 해석 줄들 ("    CP949   글자...`n"). 언어와 무관하다.
    static _CandidateLines(candidates) {
        lines := ""
        if (candidates is Array) {
            for c in candidates
                lines .= "    CP" . c.CodePage . "   " . c.Preview . "`n"
        }
        return lines
    }

    ; 보통 파일인가 (폴더는 아니다). 본문 HTML 을 고르는 모든 자리가 이것을 쓴다 -
    ; body9.html 이라는 **폴더**가 있어도 파일로 세지 않는다.
    static IsRegularFile(path) {
        a := FileExist(String(path))
        return (a != "" && !InStr(a, "D"))
    }

    ; 텍스트로 읽는다. 인코딩이 불확실하면 던지고, 절대 추측해서 되쓰지 않는다.
    static ReadText(path) {
        info := this.Inspect(path)
        buf := this.ReadBytes(path)

        if (buf.Size = 0)
            return ""

        if (!info.IsSafeToRead) {
            cands := this.EncodingCandidates(path)
            throw I18n.Err(CsvStore._EncodingRefusalKey(cands)
                , String(path), CsvStore._CandidateLines(cands))
        }

        offset := info.HasBom ? 3 : 0
        if (buf.Size - offset <= 0)
            return ""
        return StrGet(buf.Ptr + offset, buf.Size - offset, "UTF-8")
    }

    ; ==========================================================================
    ; 2. 원자적 쓰기
    ; ==========================================================================

    static TempPathFor(path) {
        return path . ".tmp" . Random(100000, 999999)
    }

    ; 항상 UTF-8 with BOM. 임시 파일에 쓴 뒤 ReplaceFileW로 교체한다.
    static WriteTextAtomic(path, text) {
        SplitPath(path, , &parentDir)
        if (parentDir != "" && !DirExist(parentDir))
            DirCreate(parentDir)

        temp := this.TempPathFor(path)
        try {
            ; BOM을 직접 붙이고 UTF-8-RAW로 기록한다.
            ; "UTF-8"은 AHK가 BOM을 자동으로 붙이지만, 그 동작에 의존하지 않고 명시한다.
            FileAppend(Chr(0xFEFF) . text, temp, "UTF-8-RAW")
            this.CommitTemp(temp, path)
        } catch as err {
            try {
                if FileExist(temp)
                    FileDelete(temp)
            }
            throw err
        }
    }

    ; 바이트를 그대로 쓴다 (BOM 을 붙이지 않는다). 쓰다 실패하면 있던 파일은 그대로다.
    static WriteBytesAtomic(path, buf) {
        temp := this.TempPathFor(path)
        try {
            f := FileOpen(temp, "w", "UTF-8-RAW")
            if !f
                throw I18n.Err("data.csvCantOpen", temp)
            try
                written := buf.Size ? f.RawWrite(buf, buf.Size) : 0
            finally
                f.Close()
            if (written != buf.Size)
                throw I18n.Err("data.csvReadShort", temp)
            this.CommitTemp(temp, path)
        } catch as err {
            try {
                if FileExist(temp)
                    FileDelete(temp)
            }
            throw err
        }
    }

    ; 없을 때만 만든다 (덮어쓰지 않는다). WriteTextAtomic 과 같은 인코딩(UTF-8 BOM).
    ; 임시 파일에 쓴 뒤 **덮어쓰기 없는 이동**(FileMove(…, 0))으로 놓는다 - 확인과 놓기가
    ; 한 동작이라 그 사이에 생긴 파일을 덮지 않는다.
    ; 돌려주는 값: true = 만들었다, false = 이미 있어서 건드리지 않았다. 그 밖의 실패는 던진다.
    static CreateTextIfAbsent(path, text) {
        SplitPath(path, , &parentDir)
        if (parentDir != "" && !DirExist(parentDir))
            DirCreate(parentDir)
        if (FileExist(path) != "")
            return false

        temp := this.TempPathFor(path)
        try {
            FileAppend(Chr(0xFEFF) . text, temp, "UTF-8-RAW")
            try {
                h := FileOpen(temp, "rw")
                if h {
                    try DllCall("FlushFileBuffers", "Ptr", h.Handle)
                    h.Close()
                }
            }
            ; ★★ FileMove 를 쓰지 않는다: 목적지가 **같은 이름의 폴더**면 AutoHotkey 의 FileMove 는 그 폴더
            ;    안으로 옮기고 성공이라고 한다. MoveFileExW 는 REPLACE_EXISTING 없이(0x8 = WRITE_THROUGH 만)
            ;    부르므로 같은 이름의 파일이든 폴더든 있으면 실패한다.
            if !CsvStore.MoveNoReplace(temp, path) {
                code := A_LastError
                ; 그사이 누가 만들었다면 그것을 둔다. 다른 이유면 던진다.
                if (FileExist(path) = "")
                    throw OSError(code)
                try FileDelete(temp)
                return false
            }
        } catch as err {
            try {
                if FileExist(temp)
                    FileDelete(temp)
            }
            throw err
        }
        return true
    }

    ; src 를 dst 로 **덮어쓰지 않고** 옮긴다. dst 에 같은 이름의 파일이든 **폴더**든 있으면 실패(false)하고
    ; 아무것도 바꾸지 않는다. (AutoHotkey 의 FileMove 는 폴더가 있으면 그 안으로 옮기고 성공이라고 한다.)
    ; 실패하면 A_LastError 에 이유가 남는다.
    static MoveNoReplace(src, dst) {
        return DllCall("MoveFileExW", "Str", src, "Str", dst, "UInt", 0x8) != 0
    }

    static CommitTemp(temp, target) {
        if !FileExist(temp)
            throw Error("The temporary file to commit does not exist: " . temp)

        ; 디스크 플러시
        try {
            h := FileOpen(temp, "rw")
            if h {
                try DllCall("FlushFileBuffers", "Ptr", h.Handle)
                h.Close()
            }
        }

        if FileExist(target) {
            ; ReplaceFileW: 대상이 있을 때 원자적 교체
            if !DllCall("ReplaceFileW", "Str", target, "Str", temp, "Ptr", 0, "UInt", 0, "Ptr", 0, "Ptr", 0) {
                lastErr := A_LastError
                ; 폴백: MoveFileEx + REPLACE_EXISTING | WRITE_THROUGH
                if !DllCall("MoveFileExW", "Str", temp, "Str", target, "UInt", 0x1 | 0x8)
                    throw I18n.Err("data.csvReplaceFail", lastErr, A_LastError, target)
            }
        } else {
            if !DllCall("MoveFileExW", "Str", temp, "Str", target, "UInt", 0x8)
                throw I18n.Err("data.csvMoveFail", A_LastError, target)
        }

        if FileExist(temp)
            try FileDelete(temp)
    }

    ; ==========================================================================
    ; 3. 백업 (슬롯 순환) · 휴지통으로 치우기
    ; ==========================================================================

    ; 파일을 **휴지통으로** 옮긴다. 지우지 않는다.
    ;
    ; ★ 이관을 마친 옛 .csv 를 치울 때 쓴다. 아무도 읽지 않는 파일이 설정 폴더에
    ;   남아 있으면 "왜 고쳐도 반영이 안 되지" 하는 혼동을 부른다. 그렇다고 영영
    ;   지워 버리면 되돌릴 길이 없으므로 휴지통으로 보낸다 — 사용자가 마음을
    ;   바꾸면 탐색기에서 복원할 수 있다.
    ;
    ; 돌려주는 값: 실제로 치운 파일 경로 배열. 없는 파일은 조용히 건너뛴다.
    ; 하나가 실패해도 나머지는 계속한다 (파일이 열려 있을 수 있다).
    static RecycleFiles(paths) {
        moved := []
        if !IsObject(paths)
            return moved
        for p in paths {
            path := Trim(String(p))
            if (path = "" || !FileExist(path))
                continue
            try {
                FileRecycle(path)
                if !FileExist(path)
                    moved.Push(path)
            }
        }
        return moved
    }

    ; ==========================================================================
    ; 4. 표 파싱
    ; ==========================================================================

    ; 헤더 행만 보고 구분자를 정한다. 탭이 있으면 무조건 탭.
    static DetectDelimiter(text) {
        headerLine := text
        if (pos := InStr(text, "`n"))
            headerLine := SubStr(text, 1, pos - 1)
        headerLine := RTrim(headerLine, "`r")

        if InStr(headerLine, "`t")
            return "`t"

        semi := StrLen(headerLine) - StrLen(StrReplace(headerLine, ";"))
        comma := StrLen(headerLine) - StrLen(StrReplace(headerLine, ","))

        if (semi = 0 && comma = 0)
            return "`t"
        return (semi > comma) ? ";" : ","
    }

    ; RFC 4180 식 따옴표 처리. 여러 줄 필드도 지원한다.
    ; path: 오류 글 앞에 "경로: " 를 붙이고 싶을 때 (ReadTable 이 준다). 안 주면 붙이지 않는다.
    static ParseTable(text, delimiter := "", path := "") {
        pre := (path = "") ? "" : path . ": "
        if (Trim(text) = "")
            throw I18n.Err("data.csvTableEmpty", pre)

        if (SubStr(text, 1, 1) = Chr(0xFEFF))
            text := SubStr(text, 2)

        delim := (delimiter != "") ? delimiter : this.DetectDelimiter(text)
        records := this.Tokenize(text, delim, path)

        if (records.Length = 0)
            throw I18n.Err("data.csvNoRows", pre)

        got := this.TableFromRecords(records, path)
        return { Headers: got.Headers, Rows: got.Rows, Delimiter: delim }
    }

    ; 레코드(= 행마다 칸 배열)에서 머리글과 행을 뽑는다.
    ;
    ; ★ ParseTable 에서 떼어냈다. **엑셀 통합문서도 이 함수를 쓴다** - 통합문서에서
    ;   읽은 셀을 레코드 모양으로 만들어 여기에 넣는다. 아래 규칙들은 전부 실제
    ;   사고에서 나온 것이고, 규칙이 두 군데 있으면 반드시 어긋난다. 한 군데만 둔다.
    ; path: 오류 글 앞에 붙일 "경로: " (ParseTable 이 넘긴다). 통합문서는 안 준다.
    static TableFromRecords(records, path := "") {
        pre := (path = "") ? "" : path . ": "
        if !(records is Array) || records.Length = 0
            throw I18n.Err("data.csvNoRows", pre)

        ; ★★ 헤더 가운데가 비어 있으면 **막는다.** 아래 자료는 열 번호로 읽으므로
        ;    (headers[2] = fields[2]), 헤더 2번 칸만 비면 headers 는 [A, C] 가 되고
        ;    모든 줄의 2번 값이 C 열로 들어간다. 엑셀에서 열 제목 한 칸을 지우면
        ;    **수신자 그룹이 다른 그룹으로 조용히 바뀐다** - 오류도 경고도 없이.
        ;    전에는 `continue` 로 넘겨서 정확히 그렇게 됐다.
        ;
        ; ★ 맨 뒤의 빈 칸은 막지 않는다. 엑셀이 줄 끝에 탭을 붙여 저장하는 일이
        ;   흔하고, 뒤쪽 빈 칸은 자료를 밀지 않는다.
        lastNamed := 0
        for hIdx, raw in records[1] {
            if (Trim(raw, " `t`r`n") != "")
                lastNamed := hIdx
        }
        if (lastNamed = 0)
            throw I18n.Err("data.csvNoHeaderNames", pre)

        headers := []
        seen := Map()
        seen.CaseSense := "Off"
        for hIdx, raw in records[1] {
            if (hIdx > lastNamed)
                break
            name := Trim(raw, " `t`r`n")
            if (name = "")
                throw I18n.Err("data.csvHeaderBlank", pre, hIdx)
            if seen.Has(name)
                throw I18n.Err("data.csvHeaderDup", pre, name)
            ; ★ '__' 로 시작하는 이름은 이 파일이 **내부 표시**로 쓴다 (__line ·
            ;   __overflow). 사람이 그 이름을 열 제목으로 쓰면 아래에서 row["__line"]
            ;   이 물리 줄 번호로 덮여, **그 열의 값이 조용히 사라진다.**
            ;   RowMapper.Hydrate 도 '__' 로 시작하는 열은 보존하지 않는다.
            if (SubStr(name, 1, 2) = "__")
                throw I18n.Err("data.csvHeaderUnderscore", pre, name)
            seen[name] := true
            headers.Push(name)
        }

        rows := []
        idx := 2
        while (idx <= records.Length) {
            fields := records[idx]
            hasValue := false
            row := Map()
            row.CaseSense := "Off"
            for hIdx, h in headers {
                v := (hIdx <= fields.Length) ? Trim(fields[hIdx], " `t`r`n") : ""
                row[h] := v
                if (v != "")
                    hasValue := true
            }
            ; 헤더보다 열이 많으면 알려준다 (조용히 버리지 않는다)
            if (fields.Length > headers.Length) {
                extra := ""
                k := headers.Length + 1
                while (k <= fields.Length) {
                    if (Trim(fields[k]) != "")
                        extra .= (extra = "" ? "" : ", ") . Trim(fields[k])
                    k++
                }
                if (extra != "")
                    row["__overflow"] := extra
            }
            row["__line"] := idx
            if hasValue
                rows.Push(row)
            idx++
        }

        return { Headers: headers, Rows: rows }
    }

    static ReadTable(path, delimiter := "") {
        text := this.ReadText(path)
        result := this.ParseTable(text, delimiter, path)
        result.Path := path
        return result
    }

    ; 문자 단위 상태 기계. 따옴표 안의 구분자·줄바꿈을 보존한다.
    static Tokenize(text, delim, path := "") {
        records := []
        fields := []
        field := ""
        inQuotes := false
        i := 1
        len := StrLen(text)

        while (i <= len) {
            ch := SubStr(text, i, 1)

            if inQuotes {
                if (ch = '"') {
                    if (i < len && SubStr(text, i + 1, 1) = '"') {
                        field .= '"'
                        i += 2
                        continue
                    }
                    inQuotes := false
                    i++
                    continue
                }
                field .= ch
                i++
                continue
            }

            if (ch = '"' && field = "") {
                inQuotes := true
                i++
                continue
            }

            if (ch = delim) {
                fields.Push(field)
                field := ""
                i++
                continue
            }

            if (ch = "`r") {
                i++
                continue
            }

            if (ch = "`n") {
                fields.Push(field)
                records.Push(fields)
                fields := []
                field := ""
                i++
                continue
            }

            field .= ch
            i++
        }

        if (inQuotes)
            throw I18n.Err("data.csvOpenQuote", (path = "") ? "" : path . ": ")

        if (field != "" || fields.Length > 0) {
            fields.Push(field)
            records.Push(fields)
        }

        return records
    }

    ; ==========================================================================
    ; 5. 표 쓰기
    ; ==========================================================================

    static EscapeField(value, delim) {
        v := (value = "") ? "" : String(value)
        needsQuote := InStr(v, delim) || InStr(v, '"') || InStr(v, "`n") || InStr(v, "`r")
        if !needsQuote
            return v
        return '"' . StrReplace(v, '"', '""') . '"'
    }

    ; rows 는 Map 배열. headers 순서대로 기록한다.
    static BuildTableText(headers, rows) {
        delim := this.ColumnDelimiter
        out := ""
        for idx, h in headers
            out .= (idx = 1 ? "" : delim) . this.EscapeField(h, delim)
        out .= "`r`n"

        for row in rows {
            line := ""
            for idx, h in headers {
                v := ""
                if (row is Map) {
                    v := row.Has(h) ? row[h] : ""
                } else if IsObject(row) {
                    v := row.HasProp(h) ? row.%h% : ""
                }
                line .= (idx = 1 ? "" : delim) . this.EscapeField(v, delim)
            }
            out .= line . "`r`n"
        }
        return out
    }

    ; 원자적 쓰기. 항상 탭 + UTF-8 BOM.
    static WriteTable(path, headers, rows) {
        if (headers.Length = 0)
            throw Error("A table cannot be saved without headers: " . path)
        this.WriteTextAtomic(path, this.BuildTableText(headers, rows))
    }

    ; ==========================================================================
    ; 6. 셀 안 목록
    ; ==========================================================================

    ; ★ 나누기는 여기 두지 않는다 - 규칙은 `ModelUtil.SplitTokens` 하나다 (도메인 규칙이다).

    static JoinList(items) {
        out := ""
        for idx, v in items
            out .= (idx = 1 ? "" : this.ListSeparator) . Trim(v)
        return out
    }
}
