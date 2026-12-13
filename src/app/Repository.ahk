#Requires AutoHotkey v2.0

; ==============================================================================
; app/Repository.ahk - 데이터 폴더에서 Catalog 를 만들어 내는 저장소 (L2)
;
; 계층: L2 응용. #Include 를 쓰지 않는다 (조립 루트가 CsvStore / Models / Catalog 를
;       이 파일보다 먼저 포함한다). UI 를 참조하지 않고, 창·키보드·대기를 건드리지 않는다.
;       전역 변수도 만들지 않는다. 상태는 전부 인스턴스가 가진다.
;
; ★ 형식은 .tsv **하나다** (1.1.5). 옛 쉼표 형식을 읽는 길은 없앴다.
;   두 형식을 동시에 지원하는 동안 "어느 파일이 진짜인가" 가 항상 모호했고,
;   그 모호함에서 결함이 연달아 나왔다 (본문 경로 어긋남, 디스크 수정 사라짐).
;   한 형식만 읽으면 그 물음 자체가 없어진다.
;
; ★ 디스크 쓰기: Load / Reload 는 디스크를 읽기만 한다. 설정 파일을 쓰는 길은 SettingsPublisher 가 부르는 WriteParts 하나다 (CopyLiveSet 은 백업 복사).
; ==============================================================================

class Repository {
    ; --- 상태 (인스턴스가 가진다) ---
    _dataDir := ""
    _csv := ""
    _current := ""
    _warnings := []

    ; 마지막으로 읽은 "전체" 모델. Catalog 는 비활성 항목을 숨기므로
    ; 설정 화면(Parts)이 비활성 행까지 보여주려면 따로 들고 있어야 한다.
    _levels := []
    _menuRows := []
    _recipients := []
    _bodies := []

    ; ★ 매개변수 이름을 'csvStore' 로 두면 안 된다.
    ;   AHK v2 는 변수명과 클래스명이 같은 이름공간이고 대소문자를 구분하지 않으므로
    ;   매개변수 csvStore 가 전역 클래스 CsvStore 를 가려버린다. 그러면 아래 삼항식의
    ;   CsvStore 가 클래스가 아니라 빈 매개변수로 해석되어 this._csv 가 "" 가 된다.
    ;   (docs/ARCHITECTURE.md §5 의 2번)
    ; useLang: 화면 언어(Lang). 경고 · 불완전 목록 글이 이 언어로 나온다. 안 주면 한국어다.
    __New(dataDir, storeImpl := "", useLang := 0) {
        this._lang := IsObject(useLang) ? useLang : Lang("ko")
        this._dataDir := RTrim(dataDir, "\/")
        ; 생략하면 CsvStore 정적 클래스를 그대로 쓴다 (테스트에서는 가짜를 주입할 수 있다)
        this._csv := IsObject(storeImpl) ? storeImpl : CsvStore
    }

    ; --------------------------------------------------------------------------
    ; 공개 조회 (반환 배열·객체는 전부 사본)
    ; --------------------------------------------------------------------------
    Current => this._current
    _loadedStamp := Map()
    LoadedStamp => this._loadedStamp.Clone()
    MenuFormat := 0

    ; 설치된 바이트가 승인한 준비물과 다르면 이전 저장소를 유지한다.
    LoadVerified(expected) {
        this._expected := expected
        try
            return this.Load()
        finally
            this._expected := ""
    }

    _expected := ""

    AssertLoaded() {
        if (this._loadedStamp.Count != 4)
            throw I18n.Err("data.reloadRequired")
        for name, sha in this._loadedStamp {
            if (SettingsPublisher.FileStamp(this._Path(name)) != sha)
                throw I18n.Err("data.changedFile", name)
        }
    }

    HoldBodyTable() {
        path := this._Path(BodyTemplate.TableName)
        held := FileOpen(path, "r-wd")
        if (!held || FileHasher.Sha256(path) != this._loadedStamp[BodyTemplate.TableName])
            throw I18n.Err("data.changedFile", BodyTemplate.TableName)
        return held
    }
    Warnings => this._warnings.Clone()

    ; --------------------------------------------------------------------------
    ; 형식 감지 - **네 장이 다 있으면** New, 아니면 Empty.
    ;
    ; ★★ 전에는 두 장(단계·메뉴)만 봤다. 그러면 이름 바꾸기가 **반쯤** 끝난 폴더가
    ;    정상으로 열렸다. 엑셀이 emailGroup 만 잠고 있던 경우가 그렇다:
    ;    단계·메뉴는 옮겨지고 수신자 표는 없는 채로 열리고, 없는 표는 빈 목록이
    ;    되고, 직접 주소를 적는 메뉴라면 검증도 통과한다. 그리고 **저장 한 번이
    ;    빈 emailGroup_current.tsv 를 만들어** 원본이 영영 옮겨지지 못하게 한다.
    ;    오류 한 번 없이 수신자 그룹 전체가 사라지는 길이었다.
    ;
    ;    네 장은 _WriteTables 가 **언제나 함께** 쓴다. 하나라도 없으면 정상 상태가
    ;    아니므로, 빈 목록으로 메우지 말고 눈에 보이게 막는 것이 맞다.
    ; --------------------------------------------------------------------------
    DetectFormat() {
        for cls in [ApprovalLevel, MenuRow, RecipientEntry, BodyTemplate] {
            if !FileExist(this._Path(cls.TableName))
                return "Empty"
        }
        return "New"
    }

    ; 네 장 중 설정 폴더에 없는 것들. 오류 문구가 무엇이 빠졌는지 말할 수 있게 한다.
    MissingTables() {
        out := []
        for cls in [ApprovalLevel, MenuRow, RecipientEntry, BodyTemplate] {
            if !FileExist(this._Path(cls.TableName))
                out.Push(cls.TableName)
        }
        return out
    }

    ; 형식을 자동 감지해 읽는다. 검증(Validate)은 하지 않는다 - 호출자(또는 Reload)가 한다.
    Load() {
        st := this._ReadAuto()
        this._Commit(st)
        return st.Catalog
    }

    ; 후보를 따로 읽어 검증을 통과할 때만 Current 를 교체한다.
    ; 읽다가 던지거나 검증에 실패하면 Current 와 나머지 상태는 그대로다.
    ; 검증 실패 시 던지는 오류에는 Validation 프로퍼티(ValidationResult)가 붙는다.
    Reload() {
        st := this._ReadAuto()          ; 여기서 던져도 아직 아무것도 바꾸지 않았다
        res := st.Catalog.Validate(this._lang)
        if (!res.IsValid) {
            err := I18n.Err("data.repReloadInvalid", res.Report(this._lang))
            err.Validation := res
            throw err
        }
        this._Commit(st)
        return true
    }

    ; --------------------------------------------------------------------------
    ; 설정 화면용 입구 두 개
    ;
    ; Catalog 는 비활성 행을 숨기는 읽기 전용 스냅샷이다. 고치는 동안에는 비활성
    ; 행도 보이고 고칠 수 있어야 하므로 **전체 행 배열**을 작업 사본으로 넘긴다.
    ; --------------------------------------------------------------------------

    ; 지금 읽어 둔 설정 전체를 사본으로 돌려준다 (비활성 행 포함).
    Parts() {
        return {
            Stamp: this.LoadedStamp, Levels: this._levels.Clone(),
            Menus: this._menuRows.Clone(),
            Groups: this._recipients.Clone(),
            Bodies: this._bodies.Clone()
        }
    }

    ; 고치기 시작한다. EditSession 이 사본을 들고 가므로 저장 전까지 Current 는 그대로다.
    OpenDraft() {
        if (this._current = "")
            throw Error("Settings have not been loaded yet. Call Load() first.")
        return EditSession(this._levels, this._menuRows, this._recipients, this._bodies)
    }


    ; ==========================================================================
    ; 한 벌 내보내기 - **작업 사본(화면 내용)** 을 다른 폴더에 통째로 써 낸다
    ;
    ; ★ 자동 스냅샷은 이것을 쓰지 **않는다.** CopyLiveSet 을 쓴다. 둘을 혼동하면
    ;   그물이 함정이 된다 - 아래 CopyLiveSet 의 설명에 그 이유가 적혀 있다.
    ;   이것은 "지금 화면에 있는 것을 저기에 한 벌 써 둬라" 일 때만 맞다.
    ;
    ; ★ .bak1~5 를 대신하는 장치의 쓰는 쪽이다. 다른 점이 셋이다:
    ;     - 표 한 장이 아니라 **한 벌**이다. 그래서 "화요일 메뉴 + 금요일 그룹"
    ;       같은 섞인 복구가 생기지 않는다 - 그것이 참조 끊어짐의 원인이다
    ;     - 파일 이름이 설정 폴더의 것과 **똑같다.** 되돌릴 때 이름을 바꿀 필요가
    ;       없어야 한다 - 당황한 상태에서 하는 일이다
    ;     - 본문 HTML 도 함께 뜬다. .bak 은 창 안의 작은 편집기로 고치는 HTML 까지
    ;       지켜 주고 있었다. 표만 뜨면 그 그물이 조용히 사라진다
    ;
    ; ★ **어디에 쓸지는 부르는 쪽이 정한다.** Repository 는 presets 폴더 구조를
    ;   알지 않는다 - 표를 읽고 쓰는 것이 이 클래스의 일이다 (L2 는 L0 의 경로
    ;   규칙을 모른다).
    ;
    ; ★ 검증하지 않는다. 지금 쓰고 있는 것을 **그대로** 떠야 한다. 깨진 설정을
    ;   되돌리려는 경우에도 떠 두어야 하므로, 여기서 막으면 안 된다.
    ; ==========================================================================
    ; 후보 한 벌(parts)을 그 폴더에 네 장으로 쓴다. **지금 설정은 건드리지 않는다.**
    ;
    ; ★ 통합문서에서 읽어온 후보를 발행 준비 폴더(staging)에 놓는 길이다.
    ;   발행은 **쓰기만** 해야 하고 메모리 상태를 갈아 끼우는 것은 기록이 다 끝난
    ;   뒤의 일이다 (SettingsChanges.Publish 가 Load 로 한다).
    WriteParts(parts, targetDir) {
        dir := RTrim(String(targetDir), " `t\/")
        if (dir = "")
            throw Error("No target folder was given.")
        if !IsObject(parts)
            throw Error("There are no settings to write.")
        return this._WriteTables(dir, parts.Levels, parts.Menus, parts.Groups, parts.Bodies)
    }

    ; ==========================================================================
    ; 디스크에 있는 지금 설정을 **그대로** 한 벌 복사한다 - 덮어쓰기 직전의 그물
    ;
    ; ★ 자동 스냅샷은 모델에서 다시 써 내지 않고 **이쪽**이어야 한다.
    ;   모델에서 다시 써 내면 두 가지를 못 지킨다:
    ;     - 방금 화면에서 **잘못 고친 것까지** 스냅샷에 들어간다. 되돌리려고 여는
    ;       폴더에 틀린 것이 들어 있으면 그물이 아니라 함정이다
    ;     - 모델이 모르는 열·줄 순서·공백은 다시 써 내는 순간 달라진다. "그대로" 가 아니다
    ;   그래서 **파일을 그대로 복사한다.** 읽지도 해석하지도 않는다 - 엑셀이 형식을
    ;   깨뜨려 읽히지 않게 된 설정도 떠야 하는 것이 이 그물의 요점이다.
    ;
    ; ★ 본문 HTML 은 bodies\ 밖에도 있을 수 있다. BodyTemplate.PathCandidates 가
    ;   두 자리를 허용하므로(설정 폴더 기준 · bodies 폴더 기준) 둘 다 뜬다.
    ;   표만 뜨고 본문을 빼먹으면 되돌린 설정이 없는 파일을 가리킨다.
    ;
    ; ★★ 본문 목록을 **디스크의 bodies 표에서 읽는다.** 메모리(this._bodies)는
    ;    마지막으로 _Commit 한 것이라 디스크와 다를 수 있다 - 엑셀에서 본문 경로를
    ;    templates\new.html 로 바꾸고 [엑셀 다시 읽기] 로 화면에만 받아들인 경우가
    ;    그렇다. 그때 메모리 목록으로 뜨면 **지금 디스크에 있는 new.html 이 빠진다.**
    ;    표를 해석할 수 없으면(엑셀이 형식을 깨뜨린 경우) 메모리로 물러서고
    ;    그 사실을 Incomplete 에 적는다 - 조용히 물러서지 않는다.
    ;
    ; ★ mustInclude: 부르는 쪽이 "이 파일을 지금 덮어쓸 참이다" 라고 알려 주는
    ;   설정 폴더 안의 경로. 표에 적혀 있든 없든 반드시 뜬다.
    ;
    ; ★ 검증하지 않는다. 지금 쓰고 있는 것을 떠야 하므로 여기서 막으면 안 된다.
    ;
    ; 돌려주는 것: { Copied: [이름...], Failed: [이유...], Incomplete: [이유...] }
    ;   **Incomplete 가 비어 있지 않으면 온전한 한 벌이 아니다.** 부르는 쪽이
    ;   그것을 사람에게 말해야 한다 - 조용히 넘어가면 사람은 남았다고 믿고 덮어쓴다.
    ; ==========================================================================
    ; useLang: 화면 언어(Lang). Failed · Incomplete 글이 이 언어로 나온다. 안 주면 생성자의 언어다.
    CopyLiveSet(targetDir, mustInclude := "", useLang := 0) {
        ui := IsObject(useLang) ? useLang : this._lang
        dir := RTrim(String(targetDir), " `t\/")
        if (dir = "")
            throw Error("No folder to keep the copy in was given.")
        if (this._dataDir = "")
            throw Error("The settings folder is unknown.")

        ; 폴더를 못 만들면 던진다. 그물을 아예 못 친다는 뜻이므로 삼키지 않는다.
        if !DirExist(dir)
            DirCreate(dir)

        copied := []
        failed := []
        incomplete := []

        ; 표 네 장. 이름은 모델에게 묻는다 - 되돌릴 때 이름을 바꿀 일이 없어야 한다.
        for cls in [ApprovalLevel, MenuRow, RecipientEntry, BodyTemplate] {
            src := this._dataDir . "\" . cls.TableName
            if (!FileExist(src) || InStr(FileExist(src), "D")) {
                incomplete.Push(ui.Tr("data.repTableMissing", cls.TableName))
                continue
            }
            try {
                FileCopy(src, dir . "\" . cls.TableName, true)
                copied.Push(cls.TableName)
            } catch as err {
                failed.Push(cls.TableName . ": " . ui.ErrText(err))
            }
        }

        ; bodies\ 폴더 전체. 하위 폴더까지 간다 (DirCopy).
        src := this._dataDir . "\bodies"
        if DirExist(src) {
            try {
                DirCopy(src, dir . "\bodies", true)
                copied.Push("bodies\")
            } catch as err {
                failed.Push("bodies\: " . ui.ErrText(err))
            }
        }

        ; bodies\ 밖에 있는 본문. 옛 bodies.csv 의 File 열은 설정 폴더 기준이었으므로
        ; "templates\emailBody01.html" 같은 이름이 아직 남아 있다.
        names := this._LiveBodyFileNames(&listFromDisk)
        if !listFromDisk
            incomplete.Push(ui.Tr("data.repBodiesUnreadable"))
        ; ★ 표의 **칸 글자**는 앞뒤 공백을 빼고 자리로 바꾸지만(PathCandidates), 아래 mustInclude 는 이미 **실제
        ;   파일의 경로**다 - 다시 다듬으면 " a.html" 대신 "a.html" 을 떠서, 덮어쓸 파일이 백업에 없다
        ;   (2묶음 솔 10라운드). 그래서 여기서 둘을 각자 상대 경로로 바꾼 뒤에 합친다.
        rels := []
        base := RTrim(this._dataDir, " `t\/")
        for fn in names {
            cands := BodyTemplate.PathCandidates(base, fn)
            if (cands.Length > 0)             ; 0 = 안전하지 않은 이름. 따라가지 않는다
                rels.Push(SubStr(cands[1], StrLen(base) + 2))
        }
        ; ★★ mustInclude 는 **하나든 여럿이든** 받는다.
        ;
        ;    전에는 글자 하나만 받았다. 그런데 스냅샷 복원은 본문 **여럿**을 한꺼번에
        ;    덮어쓴다. 하나만 넘길 수 있으면 나머지는 그물 없이 덮여서, 표가 참조하지
        ;    않는 새 본문이 **되돌릴 자리 없이 사라진다.** 검토에서 지적받은
        ;    자리이고, 위 주석의 규칙("표에 적혀 있든 없든 반드시 뜬다")을 발행 쪽이
        ;    지키지 못하고 있었다.
        if (mustInclude is Array) {
            for one in mustInclude {
                rels.Push(this._RelativeToData(one))
            }
        } else {
            rels.Push(this._RelativeToData(mustInclude))
        }

        seen := Map()
        for one in rels {
            if !BodyTemplate.IsSafeRelative(one)
                continue
            rel := BodyTemplate.NormalizeRelative(one)
            if (rel = "")
                continue
            if (StrCompare(SubStr(rel, 1, 7), "bodies\", false) = 0)
                continue                      ; 위에서 통째로 떴다
            if seen.Has(BodyTemplate.PathKey(rel))
                continue                      ; 두 행이 같은 파일을 가리킬 수 있다
            seen[BodyTemplate.PathKey(rel)] := true
            src := base . "\" . rel
            if (!FileExist(src) || InStr(FileExist(src), "D"))
                continue                      ; 아직 만들어지지 않은 본문. 뜰 것이 없다
            try {
                sub := ""
                SplitPath(dir . "\" . rel, , &sub)
                if (sub != "" && !DirExist(sub))
                    DirCreate(sub)
                FileCopy(src, dir . "\" . rel, true)
                copied.Push(rel)
            } catch as err {
                failed.Push(rel . ": " . ui.ErrText(err))
            }
        }

        for f in failed
            incomplete.Push(f)
        return { Copied: copied, Failed: failed, Incomplete: incomplete }
    }

    ; 디스크의 bodies 표에 적힌 file_name 들. 표를 읽을 수 없으면 메모리로 물러서고
    ; fromDisk 를 false 로 둔다.
    ;
    ; ★ 모델로 띄우지 않고 표만 읽는다. 한 행이 스키마에 안 맞아도 나머지 본문은
    ;   떠야 하기 때문이다 - 그물은 설정이 깨진 날에 가장 필요하다.
    ; ★ 열 이름을 여기 박지 않는다. 모델의 Schema 에서 찾는다.
    _LiveBodyFileNames(&fromDisk) {
        fromDisk := false
        out := []
        col := "", idCol := ""
        for s in BodyTemplate.Schema {
            if (s.prop = "FileName")
                col := s.col
            if (s.prop = "BodyId")
                idCol := s.col
        }
        path := this._dataDir . "\" . BodyTemplate.TableName
        if (col != "" && FileExist(path)) {
            try {
                table := this._csv.ReadTable(path)
                for row in table.Rows {
                    if !row.Has(col)
                        continue
                    ; 비워 둔 칸은 모델과 같은 규칙으로 채운다 (BodyTemplate.DefaultFileName)
                    name := row[col]
                    if (Trim(name) = "" && idCol != "" && row.Has(idCol))
                        name := BodyTemplate.DefaultFileName(row[idCol])
                    out.Push(name)
                }
                fromDisk := true
                return out
            }
        }
        for item in this._bodies {
            try out.Push(item.FileName)
        }
        return out
    }

    ; 설정 폴더 안의 절대 경로를 설정 폴더 기준 상대 경로로. 밖이면 "".
    _RelativeToData(full) {
        p := String(full)                     ; 실제 경로다 - 공백도 이름의 일부다
        base := this._dataDir
        if (Trim(p) = "" || base = "")
            return ""
        if (StrLen(p) <= StrLen(base) + 1)
            return ""
        if (StrCompare(SubStr(p, 1, StrLen(base) + 1), base . "\", false) != 0)
            return ""
        return SubStr(p, StrLen(base) + 2)
    }

    ; 네 표를 한꺼번에 쓴다. 하나라도 텍스트로 만들지 못하면 아무것도 쓰지 않는다.
    _WriteTables(targetDir, lvls, menus, grps, bods) {
        dir := RTrim(targetDir, "\/")
        if (dir = "")
            throw Error("No folder to save into was given.")

        jobs := [
            [ApprovalLevel, lvls],
            [MenuRow, menus],
            [RecipientEntry, grps],
            [BodyTemplate, bods]
        ]

        ; 1단계: 전부 메모리에서 텍스트로 만들어 본다. 하나라도 실패하면 아무것도 쓰지 않는다.
        prepared := []
        for job in jobs {
            cls := job[1]
            rows := job[2]
            headers := RowMapper.HeadersFor(cls, rows)
            maps := []
            for item in rows
                maps.Push(RowMapper.Dehydrate(item, cls))
            this._csv.BuildTableText(headers, maps)
            prepared.Push({ Path: dir . "\" . cls.TableName, Headers: headers, Maps: maps })
        }

        ; 2단계: 쓴다 (CsvStore.WriteTable 이 **파일 하나씩** 원자적으로 교체한다)
        ;
        ; ★ 네 장 전체가 원자적인 것은 아니다. 세 번째에서 막히면 앞의 두 장은
        ;   이미 새 내용이고 뒤의 두 장은 옛 내용이다 - 표끼리 어긋난 설정이 디스크에
        ;   남는다. 그것을 막을 수는 없으므로(윈도우에 폴더 트랜잭션이 없다)
        ;   **무엇이 바뀌었는지 오류에 담아서** 부르는 쪽이 사실대로 말하게 한다.
        ;   전에는 그냥 던졌고, 화면은 "설정 파일은 그대로입니다" 라고 말했다.
        if !DirExist(dir)
            DirCreate(dir)
        written := []
        for job in prepared {
            try {
                this._csv.WriteTable(job.Path, job.Headers, job.Maps)
            } catch as err {
                e := I18n.Err("data.repWriteBlocked", job.Path, this._lang.ErrText(err))
                e.Written := written.Clone()
                e.Pending := prepared.Length - written.Length
                throw e
            }
            written.Push(job.Path)
        }
        return written
    }

    ; ==========================================================================
    ; 내부: 읽기 공통
    ; ==========================================================================

    _Path(name) {
        return this._dataDir . "\" . name
    }

    _ReadAuto() {
        fmt := this.DetectFormat()
        if (fmt = "New")
            return this._ReadNew()
        missing := ""
        for name in this.MissingTables()
            missing .= "`n    " . name
        throw I18n.Err("data.repNoSettings", missing, this._dataDir)
    }

    ; 후보 상태를 한꺼번에 반영한다. 반드시 후보가 완성된 뒤에만 부른다.
    _Commit(st) {
        this._loadedStamp := st.Stamp
        this.MenuFormat := st.MenuFormat
        this._current := st.Catalog
        this._levels := st.Levels
        this._menuRows := st.MenuRows
        this._recipients := st.Recipients
        this._bodies := st.Bodies
        this._warnings := st.Warnings
    }

    ; ==========================================================================
    ; 내부: 새 형식 (.tsv)
    ; ==========================================================================

    ; 네 파일을 모두 열어 둔 동안 쓰기와 교체를 막아, 파싱한 바이트와 지문을 일치시킨다.
    _ReadNew() {
        held := []
        try {
            for cls in [ApprovalLevel, MenuRow, RecipientEntry, BodyTemplate] {
                file := FileOpen(this._Path(cls.TableName), "r-wd")
                if !file
                    throw I18n.Err("data.repMissingRequired", cls.TableName)
                held.Push(file)
            }
            st := this._ReadTables()
            st.Stamp := Map()
            for cls in [ApprovalLevel, MenuRow, RecipientEntry, BodyTemplate] {
                name := cls.TableName
                sha := FileHasher.Sha256(this._Path(name))
                if IsObject(this._expected) && (!this._expected.Has(name) || this._expected[name] != sha)
                    throw I18n.Err("data.changedFile", name)
                st.Stamp[name] := sha
            }
            if (st.MenuFormat = 1) {
                rec := SettingsPublisher().ReadApplied(this._dataDir)
                if (IsObject(rec) && rec.Has("menus.format") && rec["menus.format"] = "2")
                    throw I18n.Err("data.menuColumnsLost")
            }
            return st
        } finally {
            for file in held
                file.Close()
        }
    }

    _ReadTables() {
        warnings := []
        menuHeaders := ""
        levels := this._ReadModels(ApprovalLevel, "menuLevel_current.tsv", true, warnings)
        menuRows := this._ReadModels(MenuRow, "menus_current.tsv", true, warnings, &menuHeaders)
        recipients := this._ReadModels(RecipientEntry, "emailGroup_current.tsv", false, warnings)
        bodies := this._ReadModels(BodyTemplate, "bodies_current.tsv", false, warnings)

        ; ★ 옛 모양 메뉴 표(받는 사람 칸 둘)는 주소를 주소 칸으로 옮겨 읽는다 - 받는 사람은 그대로다.
        ;   디스크는 바꾸지 않는다 (다음 발행 때 새 모양으로 쓰인다). RecipientMigration 머리 주석.
        mig := RecipientMigration.Normalize({ Levels: levels, Menus: menuRows, Groups: recipients, Bodies: bodies }
            , menuHeaders, this._lang)
        if !mig.Ok
            throw I18n.Err("data.repReadFail", "menus_current.tsv", "`n  " . mig.Problem)
        menuRows := mig.Parts.Menus

        cat := Catalog(levels, menuRows, recipients, bodies)

        return {
            Catalog: cat, Levels: levels, MenuRows: menuRows, MenuFormat: mig.Format,
            Recipients: recipients, Bodies: bodies,
            Warnings: warnings
        }
    }

    ; 표 하나를 읽어 모델 배열로 만든다. 한 행이라도 스키마에 안 맞으면 던진다 (조용히 버리지 않는다).
    ; headers: 읽은 표의 머리글을 돌려받을 자리 (메뉴 표의 모양을 가릴 때 쓴다).
    _ReadModels(cls, fileName, mustExist, warnings, &headers := "") {
        return this._ReadModelsFrom(cls, this._Path(fileName), mustExist, warnings, &headers)
    }

    ; 경로를 직접 받는 쪽. 스냅샷 한 벌을 같은 길로 읽기 위해 나눠 두었다.
    _ReadModelsFrom(cls, path, mustExist, warnings, &headers := "") {
        SplitPath(path, &fileName)
        headers := []
        if !FileExist(path) {
            if mustExist
                throw I18n.Err("data.repMissingRequired", path)
            warnings.Push(this._lang.Tr("data.repEmptyList", fileName))
            return []
        }
        table := this._csv.ReadTable(path)
        headers := table.Headers
        res := RowMapper.HydrateAll(cls, table, this._lang)
        if (res.Errors.Length > 0) {
            lines := ""
            for msg in res.Errors
                lines .= "`n  " . msg
            throw I18n.Err("data.repReadFail", fileName, lines)
        }
        return res.Rows
    }


}
