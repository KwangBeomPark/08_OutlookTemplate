#Requires AutoHotkey v2.0

; ==============================================================================
; domain/Models.ahk - 도메인 값 객체와 선언적 스키마 매퍼
;
; 계층: L1 순수 도메인. 파일 I/O · GUI · Win32 · 클립보드를 호출하지 않는다.
;       #Include 도 하지 않는다 (ARCHITECTURE.md §2.1).
;
; 이 파일이 없애는 것 (ARCHITECTURE.md §2.2):
;   기존에는 파싱된 CSV 행(Map)이 전 계층을 돌아다니며
;     row.Has("To") ? row["To"] : ""
;   같은 방어적 접근이 5개 파일에 47번 나왔다. 열 하나를 추가하면 그 47곳 중
;   어디를 고쳐야 하는지 알려주는 장치가 없었다.
;
;   이제 RowMapper가 CsvStore 경계에서 한 번만 스키마를 적용하고,
;   이후 모든 코드는 row.CcGroups 처럼 프로퍼티로 읽는다.
;   프로퍼티 이름을 오타 내면 AHK v2가 빈 문자열로 조용히 넘어가는 대신
;   즉시 PropertyError 를 던지므로 버그가 그 자리에서 잡힌다.
;
; 스키마 정본: SPEC.md §5
; ==============================================================================

; ------------------------------------------------------------------------------
; 공통 도우미 (순수 함수)
; ------------------------------------------------------------------------------
class ModelUtil {
    ; "1" / "Y" / "yes" / "true" -> true,  "0" / "N" / "no" / "false" -> false
    ; 빈 값은 호출자가 준 기본값
    static ParseBool(value, default := true) {
        v := Trim(value)
        if (v = "")
            return default
        if (v = "1" || v = "y" || v = "yes" || v = "true" || v = "on")
            return true
        if (v = "0" || v = "n" || v = "no" || v = "false" || v = "off")
            return false
        throw I18n.Err("dom.mdBadBool", value)
    }

    static IsPositiveInteger(value) {
        return RegExMatch(Trim(value), "^[1-9][0-9]*$") > 0
    }

    ; 그룹 토큰이 아니라 실제 이메일 주소인지. Config.IsBareEmail 과 같은 규칙.
    static IsBareEmail(value) {
        return RegExMatch(Trim(value), "^[^@\s" . Chr(59) . ",<>]+@[^@\s" . Chr(59) . ",<>]+\.[^@\s" . Chr(59) . ",<>]+$") > 0
    }

    static NormalizeToken(value) {
        return Trim(value, " `t`r`n")
    }
}

; ------------------------------------------------------------------------------
; RowMapper - 선언적 스키마 적용 경계
; ------------------------------------------------------------------------------
class RowMapper {
    ; 원본 Map 한 행을 타입 객체로 바꾼다.
    ; 필수 열 누락은 던지고, 선택 열 누락은 기본값을 쓴다.
    ; 스키마에 없는 열은 ExtraColumns 에 보존한다 (손으로 추가한 메모 열 보호).
    ; useLang: 오류 글(위치 "[파일 N행]" 포함)의 언어. 안 주면 한국어.
    static Hydrate(targetClass, rawMap, sourceFile := "", useLang := "") {
        ul := IsObject(useLang) ? useLang : Lang("ko")
        obj := targetClass()
        obj.ExtraColumns := Map()
        obj.ExtraColumns.CaseSense := "Off"
        obj.SourceFile := sourceFile
        obj.SourceLine := (rawMap is Map && rawMap.Has("__line")) ? rawMap["__line"] : 0

        known := Map()
        known.CaseSense := "Off"

        for field in targetClass.Schema {
            known[field.col] := true
            hasCol := (rawMap is Map) && rawMap.Has(field.col)
            raw := hasCol ? ModelUtil.NormalizeToken(rawMap[field.col]) : ""

            if (!hasCol && field.required)
                throw I18n.Err("dom.mdColMissing", this.Where(obj, ul), field.col)

            if (hasCol && field.required && raw = "" && !field.HasProp("derive"))
                throw I18n.Err("dom.mdColEmpty", this.Where(obj, ul), field.col)

            value := (raw = "") ? field.default : raw
            ; 비워 둔 칸을 같은 행의 앞선 열로 채우는 스키마 (file_name <- body_id).
            ; 앞선 열이 이미 obj 에 들어 있으므로 스키마 순서가 중요하다.
            if (raw = "" && field.HasProp("derive"))
                value := (field.derive)(obj)

            if field.HasProp("transform") {
                try {
                    value := (field.transform)(value)
                } catch as err {
                    throw I18n.Err("dom.mdColBad", this.Where(obj, ul), field.col, ul.ErrText(err))
                }
            }

            obj.%field.prop% := value
        }

        ; 스키마에 없는 열 보존. 내부 메타데이터(__line, __overflow)는 제외.
        if (rawMap is Map) {
            for col, val in rawMap {
                if (SubStr(col, 1, 2) = "__")
                    continue
                if !known.Has(col)
                    obj.ExtraColumns[col] := val
            }
        }

        return obj
    }

    ; 타입 객체를 저장용 Map 으로 되돌린다. ExtraColumns 도 함께 쓴다.
    static Dehydrate(obj, targetClass) {
        out := Map()
        out.CaseSense := "Off"
        for field in targetClass.Schema
            out[field.col] := obj.%field.prop%
        if (obj.HasProp("ExtraColumns") && obj.ExtraColumns is Map) {
            for col, val in obj.ExtraColumns
                out[col] := val
        }
        return out
    }

    ; CsvStore 로 저장할 때 쓸 헤더 순서. 스키마 순서 + 보존된 추가 열.
    static HeadersFor(targetClass, rows := "") {
        headers := []
        seen := Map()
        seen.CaseSense := "Off"
        for field in targetClass.Schema {
            headers.Push(field.col)
            seen[field.col] := true
        }
        if (rows is Array) {
            for row in rows {
                if !(row.HasProp("ExtraColumns") && row.ExtraColumns is Map)
                    continue
                for col, _ in row.ExtraColumns {
                    if !seen.Has(col) {
                        seen[col] := true
                        headers.Push(col)
                    }
                }
            }
        }
        return headers
    }

    ; 하드코딩된 필수 헤더 목록을 대신한다 (기존 Config.ahk 5개 호출 지점).
    static RequiredColumns(targetClass) {
        out := []
        for field in targetClass.Schema {
            if field.required
                out.Push(field.col)
        }
        return out
    }

    static AllColumns(targetClass) {
        out := []
        for field in targetClass.Schema
            out.Push(field.col)
        return out
    }

    ; 표 전체를 변환한다. 행별 오류를 모아 한 번에 보고한다.
    ; useLang: 모은 행 오류 글의 언어(Lang). 안 주면 한국어.
    static HydrateAll(targetClass, table, useLang := "") {
        ul := IsObject(useLang) ? useLang : Lang("ko")
        rows := []
        errors := []
        for raw in table.Rows {
            try {
                rows.Push(this.Hydrate(targetClass, raw, table.HasProp("Path") ? table.Path : "", ul))
            } catch as err {
                errors.Push(ul.ErrText(err))
            }
        }
        return { Rows: rows, Errors: errors }
    }

    ; useLang: 줄 번호 글자의 언어(Lang). 안 주면 한국어 ("14행").
    static Where(obj, useLang := "") {
        ul := IsObject(useLang) ? useLang : Lang("ko")
        file := ""
        try file := obj.SourceFile
        line := 0
        try line := obj.SourceLine

        parts := ""
        if (file != "") {
            SplitPath(file, &name)
            parts := name
        }
        if (line)
            parts .= (parts != "" ? " " : "") . ul.Tr("dom.locLine", line)
        return (parts != "") ? ("[" . parts . "] ") : ""
    }
}

; ------------------------------------------------------------------------------
; ApprovalLevel - menuLevel_current.tsv (결재 단계. Z 를 누른 횟수별 규칙)
; SPEC.md §5.3
; ------------------------------------------------------------------------------
class ApprovalLevel {
    static TableName := "menuLevel_current.tsv"
    static Schema := [
        { col: "seq",            prop: "Seq",          required: true,  default: "" },
        { col: "level_name",     prop: "Name",         required: true,  default: "" },
        { col: "enabled",        prop: "Enabled",      required: false, default: "1" }
    ]

    IsEnabled => ModelUtil.ParseBool(this.Enabled, true)

    SeqNumber => ModelUtil.IsPositiveInteger(this.Seq) ? Integer(this.Seq) : 0
}

; ------------------------------------------------------------------------------
; MenuRow - menus_current.tsv (2단 메뉴 트리. 담당자는 여기 한 번만)
; SPEC.md §5.4
; ------------------------------------------------------------------------------
class MenuRow {
    static TableName := "menus_current.tsv"
    static Schema := [
        { col: "seq",        prop: "Seq",       required: true,  default: "" },
        { col: "level1",     prop: "Level1",    required: true,  default: "" },
        { col: "level2",     prop: "Level2",    required: false, default: "" },
        { col: "to_groups",  prop: "ToGroups",  required: false, default: "" },
        { col: "cc_groups",  prop: "CcGroups",  required: false, default: "" },
        { col: "body_id",    prop: "BodyId",    required: false, default: "" },
        { col: "action",     prop: "Action",    required: false, default: "" },
        { col: "target",     prop: "Target",    required: false, default: "" },
        { col: "enabled",    prop: "Enabled",   required: false, default: "1" },
        { col: "note",       prop: "Note",      required: false, default: "" }
    ]

    static SeparatorToken := "[sep]"

    IsEnabled => ModelUtil.ParseBool(this.Enabled, true)

    ; 1단 구분선: level1 이 [sep]
    IsGroupSeparator => (this.Level1 = MenuRow.SeparatorToken)

    ; 2단 구분선: level1 은 그룹명, level2 가 [sep]
    IsItemSeparator => (this.Level1 != MenuRow.SeparatorToken && this.Level2 = MenuRow.SeparatorToken)

    IsSeparator => (this.IsGroupSeparator || this.IsItemSeparator)

    ; 실제 실행 가능한 항목인가
    IsActionable => (!this.IsSeparator && this.Level2 != "")

    SeqNumber => ModelUtil.IsPositiveInteger(this.Seq) ? Integer(this.Seq) : 0

    ; 행이 적은 동작. 비어 있으면 전달이다. (SPEC.md §5.3)
    ActionName => (Trim(this.Action) = "") ? "forward" : StrLower(Trim(this.Action))

    IsForward => (this.ActionName = "forward")

    ; body_id = NONE 또는 빈 칸은 "본문을 새로 붙여넣지 않는다"는 뜻.
    ; Outlook 이 이미 만든 전달 원문을 지운다는 뜻이 아니다. (SPEC.md §4.2)
    HasBody => (Trim(this.BodyId) != "" && StrUpper(Trim(this.BodyId)) != "NONE")
}

; ------------------------------------------------------------------------------
; RecipientEntry - emailGroup_current.tsv (1행 = 1이메일)
; SPEC.md §5.5
; ------------------------------------------------------------------------------
class RecipientEntry {
    static TableName := "emailGroup_current.tsv"
    static Schema := [
        { col: "group_id",    prop: "GroupId",    required: true,  default: "" },
        { col: "email",       prop: "Email",      required: true,  default: "" },
        { col: "person_name", prop: "PersonName", required: false, default: "" },
        { col: "note",        prop: "Note",       required: false, default: "" },
        { col: "enabled",     prop: "Enabled",    required: false, default: "1" }
    ]

    IsEnabled => ModelUtil.ParseBool(this.Enabled, true)
    IsValidEmail => ModelUtil.IsBareEmail(this.Email)
}

; ------------------------------------------------------------------------------
; BodyTemplate - bodies_current.tsv (본문 메타데이터. HTML 은 bodies/ 폴더)
; SPEC.md §5.6
; ------------------------------------------------------------------------------
class BodyTemplate {
    static TableName := "bodies_current.tsv"
    static Schema := [
        { col: "body_id",     prop: "BodyId",      required: true,  default: "" },
        { col: "body_name",   prop: "Name",        required: false, default: "" },
        ; ★ 열(머리글)은 꼭 있어야 하지만 **칸은 비워 둘 수 있다.** 비우면 body_id 의 소문자 +
        ;   ".html" 이다 (BODY3 -> body3.html). 규칙은 DefaultFileName 한 곳이고, 표를 모델로
        ;   띄우는 RowMapper 가 여기를 부른다 - 엔진 · 설정 창 · 검사 · 통합문서 읽기가 모두
        ;   같은 모델을 거치므로 어디서나 같은 이름이 나온다.
        { col: "file_name",   prop: "FileName",    required: true,  default: "",
            derive: (row) => BodyTemplate.DefaultFileName(row.BodyId) },
        { col: "description", prop: "Description", required: false, default: "" },
        { col: "enabled",     prop: "Enabled",     required: false, default: "1" }
    ]

    IsEnabled => ModelUtil.ParseBool(this.Enabled, true)

    ; file_name 을 비워 뒀을 때의 파일 이름. body_id 로 안전한 이름을 만들 수 없으면 "".
    ;
    ; ★ "" 을 돌려주면 FileName 이 빈 채로 남아 IsSafeRelative 가 거절한다 - 검증이
    ;   "파일 이름을 만들 수 없다" 고 말한다. 파일 이름에 못 쓰는 글자 (\ / : * ? " < > | 와
    ;   제어문자), 점으로 시작하거나 끝나는 이름, 끝이 빈칸인 이름, Windows 예약 이름 (CON · NUL
    ;   · COM1 …) 은 거절한다. 대소문자는 소문자로 맞춘다.
    static DefaultFileName(bodyId) {
        id := Trim(String(bodyId))
        if (id = "")
            return ""
        if RegExMatch(id, "[\\/:*?`"<>|\x00-\x1F]")
            return ""
        if (SubStr(id, 1, 1) = "." || SubStr(id, -1) = "." || InStr(id, ".."))
            return ""
        ; Windows 는 첫 점 앞의 부분(NUL.foo -> NUL)으로 예약 이름을 가리고, 위첨자 숫자
        ; (COM¹ · LPT² · COM³)도 같은 장치로 본다. 끝 빈칸도 무시한다.
        stem := id
        dot := InStr(id, ".")
        if (dot > 0)
            stem := SubStr(id, 1, dot - 1)
        stem := RTrim(stem, " `t")
        if RegExMatch(stem, "i)^(CON|PRN|AUX|NUL|COM[0-9\xB2\xB3\xB9]|LPT[0-9\xB2\xB3\xB9])$")
            return ""
        return StrLower(id) . ".html"
    }

    ; bodies/ 폴더 밖으로 나가는 경로를 거부한다 (SPEC.md §5.6).
    ; 경로 이탈·UNC·절대경로·드라이브 지정을 모두 막는다.
    ;
    ; ★ 규칙은 static IsSafeRelative 한 곳에만 있다. 예전에는 이 속성과
    ;   PathCandidates 가 각자 판단했고, PathCandidates 는 아예 검사를 안 했다.
    IsSafeRelativePath => BodyTemplate.IsSafeRelative(this.FileName)

    ; 설정 폴더 밖을 가리키는 이름인가. 파일을 보지 않는다 (L1).
    static IsSafeRelative(fileName) {
        p := Trim(String(fileName))
        if (p = "")
            return false
        if InStr(p, "..")
            return false
        if (SubStr(p, 1, 1) = "\" || SubStr(p, 1, 1) = "/")
            return false
        if InStr(p, ":")
            return false
        return true
    }

    ; 본문 HTML 파일이 있을 수 있는 자리. 앞의 것이 우선이다.
    ;
    ; 두 형식이 섞여 있다. 옛 bodies.csv 의 File 열은 **설정 폴더 기준**
    ; ("templates/emailBody01.html") 이고, 새 bodies_current.tsv 의 file_name 은
    ; **bodies 폴더 기준** ("approval.html") 이다. 어느 쪽이든 읽히고 써져야 한다.
    ;
    ; ★ L1 은 파일을 보지 않는다. 자리만 계산해서 돌려준다. 실제로 있는지는
    ;   부르는 쪽(L2 BodyLoader · L3 SettingsWindow)이 확인한다. 그래야 둘이
    ;   같은 곳을 본다 — 예전에는 각자 다른 규칙을 들고 있어서 어긋났다.
    ;
    ; "/" 는 "\" 로 바꿔서 돌려준다. 섞여 있으면 오류 문구가 읽기 어려워지고,
    ; 경로를 글자로 비교하는 쪽(폴더 안인지 보는 검사)이 헛걸음한다.
    static PathCandidates(dataDir, fileName) {
        base := RTrim(String(dataDir), " `t\/")
        ; ★ 설정 파일에 적힐 수 있는 이름이므로 **믿지 않는다.** 예전에는 그냥
        ;   이어 붙였고, 그 결과를 설정 화면이 그대로 써서
        ;   file_name 에 ..\..\x.html 을 적어 두면 설정 폴더 밖에 파일이 써졌다.
        if !this.IsSafeRelative(fileName)
            return []
        rel := Trim(StrReplace(String(fileName), "/", "\"), " `t\")
        if (base = "" || rel = "")
            return []
        return [base . "\" . rel, base . "\bodies\" . rel]
    }
}

; ------------------------------------------------------------------------------
; ComposeDraft - 실행과 미리보기가 공유하는 순수 결과물
; 이것이 같은 함수에서 나오기 때문에 "화면에 보이는 것이 실제로 들어가는 것"이
; 보장된다 (ARCHITECTURE.md §2.3).
; ------------------------------------------------------------------------------
class ComposeDraft {
    To := []            ; 펼쳐진 실제 주소
    Cc := []
    HtmlBody := ""
    PlainBody := ""
    BodyId := ""
    BodyFileName := ""  ; bodies/ 내부 상대 경로. L1 은 파일을 읽지 않으므로 이름만 담는다
    LevelName := ""
    MenuPath := ""      ; "1단 > 2단" 표시용
    UsedOverrides := [] ; 어떤 예외가 적용됐는지 (UI에서 표시)
    UnknownTokens := [] ; 그룹도 이메일도 아닌 토큰. 던지지 않고 호출자가 판단한다
    MissingBodyId := "" ; bodies_current.tsv 에 없는 body_id 를 참조한 경우 그 ID

    ; 본문이 실제로 들어가는가. BodyFileName 이 정해졌으면 L2 가 주입할 예정이므로
    ; 그것도 본문이 있는 것으로 센다.
    HasBody => (Trim(this.HtmlBody) != "" || Trim(this.PlainBody) != "" || Trim(this.BodyFileName) != "")
    IsSendable => (this.To.Length > 0)
}

; ------------------------------------------------------------------------------
; ValidationResult - 검증 결과 수집기
; ------------------------------------------------------------------------------
class ValidationResult {
    Errors := []
    Warnings := []

    IsValid => (this.Errors.Length = 0)

    AddError(location, message, hint := "") {
        text := (location != "" ? "[" . location . "] " : "") . message
        if (hint != "")
            text .= " — " . hint
        this.Errors.Push(text)
        return this
    }

    AddWarning(location, message, hint := "") {
        text := (location != "" ? "[" . location . "] " : "") . message
        if (hint != "")
            text .= " — " . hint
        this.Warnings.Push(text)
        return this
    }

    Merge(other) {
        for e in other.Errors
            this.Errors.Push(e)
        for w in other.Warnings
            this.Warnings.Push(w)
        return this
    }

    ; useLang: 머리말("오류: " · "경고: ")의 언어(Lang). 안 주면 한국어.
    Report(useLang := "") {
        ul := IsObject(useLang) ? useLang : Lang("ko")
        out := ""
        for e in this.Errors
            out .= ul.Tr("dom.repError") . e . "`n"
        for w in this.Warnings
            out .= ul.Tr("dom.repWarn") . w . "`n"
        return out
    }
}
