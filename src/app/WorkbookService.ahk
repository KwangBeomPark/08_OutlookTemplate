#Requires AutoHotkey v2.0

; ==============================================================================
; app/WorkbookService.ahk - 통합문서 ↔ 표 네 장
;
; 계층: L2 응용. ExcelBridge(L0) · CsvStore(L0) · WorkbookSchema(L1) 를 엮는다.
;       화면을 모른다. 디스크의 설정은 **건드리지 않는다** - 쓰는 것은
;       SettingsPublisher 뿐이다.
;
; 두 방향이 있다.
;
;   ReadCandidate(path)   통합문서 -> 후보 한 벌 (+ 그 통합문서의 지문)
;   Create(parts, path)   지금 표 네 장 -> 통합문서
;
; ★★ ReadCandidate 는 **읽기만 한다.** 후보를 돌려줄 뿐이고, 무엇이 달라지는지
;    보여주고 사람이 받아들인 뒤에야 발행으로 넘어간다. 이것은 프리셋 불러오기가
;    이미 가는 길과 같다 (후보 -> 차이 -> 승인 -> 기록).
;
; ★ 읽을 때 셀을 **CsvStore.TableFromRecords** 에 넣는다. 그래서 통합문서가 표와
;   정확히 같은 규칙을 탄다 - 가운데 빈 머리글 거부, 중복 거부, 빈 행 건너뛰기,
;   물리 행 번호. 규칙을 두 번 쓰지 않는다.
;
; ★ 행 하나를 못 읽었을 때 **어느 시트 몇 행인지** 말한다. 그래서 하이드레이트에
;   넘기는 `Path` 를 **시트 이름**으로 둔다 - 사용자가 고치는 자리가 시트이기
;   때문이다. tsv 이름을 적으면 없는 파일을 뒤지게 된다.
; ==============================================================================

class WorkbookService {
    ; 통합문서 파일 이름. 설정 폴더 안에 둔다 - 이제 이것이 **원본**이므로
    ; 백업에 들어가야 한다 (Manage-UserData.ps1 이 UserSetting 전체를 담는다).
    ;
    ; ★ 영어 이름이다 (1.3.1). 1.3.0 은 "설정.xlsx" 였다. 시스템 코드페이지가 1252 인
    ;   PC 가 있고(이 전환을 하게 만든 바로 그 사정이다), 그런 곳에서 한글 파일 이름은
    ;   압축 · 메일 첨부 · 오래된 도구에서 깨진다. 설정의 원본 이름이 깨지면 안 된다.
    static FileName := "AppSetting.xlsx"

    ; 앞선 판이 쓰던 이름. 새 이름이 없고 이것만 있으면 **이름을 바꿔 계속 쓰자고
    ; 묻는다** (AdoptLegacy). 조용히 새로 만들면 원본이 둘이 되고, 거기 고쳐 둔 것이
    ; 다음 [읽어오기] 에 들어가지 않는다.
    static LegacyFileNames := ["설정.xlsx"]  ; i18n-keep

    static PathFor(dataDir) {
        base := RTrim(String(dataDir), " `t\/")
        return (base = "") ? "" : base . "\" . WorkbookService.FileName
    }

    ; 새 이름이 **없고** 옛 이름이 있으면 그 옛 경로. 아니면 "".
    static LegacyPathFor(dataDir) {
        base := RTrim(String(dataDir), " `t\/")
        if (base = "")
            return ""
        if (FileExist(WorkbookService.PathFor(base)) != "")
            return ""
        for old in WorkbookService.LegacyFileNames {
            p := base . "\" . old
            if (FileExist(p) != "")
                return p
        }
        return ""
    }

    ; 옛 이름의 통합문서를 새 이름으로 옮긴다. **내용은 손대지 않는다.**
    ;
    ; { Ok: true,  From, To }        옮겼다 (또는 옮길 것이 없다: From = "")
    ; { Ok: false, Problem }         못 옮겼다. 아무것도 바뀌지 않았다
    ;
    ; ★ 덮어쓰지 않는다. 그 사이에 새 이름이 생겼으면 거절한다.
    ; ★ 엑셀이 쥐고 있으면 이름을 바꿀 수 없다 - 그대로 알린다.
    ; useLang: 화면 언어(Lang). 안 주면 한국어다.
    static AdoptLegacy(dataDir, useLang := "") {
        useLang := WorkbookService._LangOf(useLang)
        from := WorkbookService.LegacyPathFor(dataDir)
        if (from = "")
            return { Ok: true, From: "", To: "" }
        to := WorkbookService.PathFor(dataDir)
        if (FileExist(to) != "")
            return { Ok: false, Problem: useLang.Tr("wb.adoptTargetExists", WorkbookService.FileName, from) }
        if ExcelBridge.InUse(from)
            return { Ok: false, Problem: useLang.Tr("wb.adoptInUse", from) }
        try {
            FileMove(from, to, false)
        } catch as err {
            return { Ok: false, Problem: useLang.Tr("wb.adoptFailed", from, useLang.ErrText(err)) }
        }
        if (FileExist(to) = "" || FileExist(from) != "")
            return { Ok: false, Problem: useLang.Tr("wb.adoptUnverified", from, to) }
        return { Ok: true, From: from, To: to }
    }

    ; useLang 를 Lang 으로. 안 주거나 Lang 이 아니면 한국어.
    static _LangOf(useLang) {
        if (IsObject(useLang) && HasMethod(useLang, "Tr"))
            return useLang
        return Lang("ko")
    }

    __New(opts := "") {
        this._bridge := (IsObject(opts) && opts.HasProp("Bridge")) ? opts.Bridge : ExcelBridge()
        this._csv := (IsObject(opts) && opts.HasProp("Csv")) ? opts.Csv : CsvStore
        this._hasher := (IsObject(opts) && opts.HasProp("Hasher")) ? opts.Hasher : FileHasher
        this._version := (IsObject(opts) && opts.HasProp("AppVersion"))
            ? String(opts.AppVersion) : ""
    }

    ; ------------------------------------------------------------------------------
    ; 통합문서 -> 후보
    ;
    ; { Ok: true,  Parts: {Levels,Menus,Groups,Bodies,Warnings}, Fingerprint: "..." }
    ; { Ok: false, Problem: "사람이 읽을 이유" }
    ; ------------------------------------------------------------------------------
    ; useLang: 화면 언어(Lang). 안 주면 한국어다.
    ReadCandidate(path, useLang := "") {
        useLang := WorkbookService._LangOf(useLang)
        if (Trim(String(path)) = "")
            return { Ok: false, Problem: useLang.Tr("wb.noPath") }
        if (FileExist(path) = "")
            return { Ok: false, Problem: useLang.Tr("wb.missingWorkbook", path) }

        ; ★★ 지문은 **읽기 전에** 구한다 (동기화 도구가 읽는 도중 파일을 바꿔치면, 읽은 것은 A 인데 기록은
        ;    B 의 지문이 된다). 읽은 뒤에 한 번 더 구해 같은지 본다 - 아래.
        ;    지문을 못 구하면 **거절한다.** 지문은 "무엇을 읽어 들여놓았는가" 의 유일한 증거다.
        fp := ""
        try {
            fp := this._hasher.Sha256(path)
        } catch as err {
            return { Ok: false, Problem: useLang.Tr("wb.fingerprintFailedWhy", useLang.ErrText(err)) }
        }
        if (Trim(fp) = "")
            return { Ok: false, Problem: useLang.Tr("wb.fingerprintFailed") }

        sheets := ""
        try {
            sheets := this._bridge.ReadSheets(path, WorkbookSchema.SheetNames())
        } catch as err {
            ; ExcelBridge 가 이미 사람이 읽을 글을 만든다 (열려 있음 · 암호 · 엑셀
            ; 못 띄움). 그대로 전한다 - 여기서 다시 쓰면 원인이 흐려진다.
            return { Ok: false, Problem: useLang.ErrText(err) }
        }

        missing := WorkbookSchema.MissingSheets(WorkbookService._KeysOf(sheets))
        if (missing.Length > 0)
            return { Ok: false, Problem: useLang.Tr("wb.missingSheets", WorkbookSchema.JoinNames(missing)) }

        parts := { Levels: [], Menus: [], Groups: [], Bodies: [], Warnings: [] }
        menuHeaders := []
        for one in WorkbookSchema.Sheets {
            got := this._SheetToModels(one, sheets[one.Sheet], useLang)
            if !got.Ok
                return { Ok: false, Problem: got.Problem }
            parts.%WorkbookService._PartKeyFor(one.Sheet)% := got.Rows
            if (one.Class = MenuRow)
                menuHeaders := got.Headers
            for w in got.Warnings
                parts.Warnings.Push(w)
        }

        ; ★ 1.5.0 이 만든 통합문서의 menus 시트에는 to_emails · cc_emails 열이 없다 - 옛 모양으로 읽어
        ;   주소를 주소 칸으로 옮긴다. "열이 없음" 과 "사람이 열을 비움" 을 이렇게 가른다 (menu-editor.md §6).
        mig := RecipientMigration.Normalize(parts, menuHeaders, useLang)
        if !mig.Ok
            return { Ok: false, Problem: useLang.Tr("wb.sheetHasErrors", "menus"
                , WorkbookSchema.TitleIn(WorkbookSchema.EntryFor("menus"), useLang)) . "`n  - " . mig.Problem }
        parts := mig.Parts

        ; 읽는 사이에 파일이 바뀌지 않았는가 - 읽기 전 지문과 같아야 한다.
        fpAfter := ""
        try {
            fpAfter := this._hasher.Sha256(path)
        } catch as err {
            return { Ok: false, Problem: useLang.Tr("wb.fingerprintFailedWhy", useLang.ErrText(err)) }
        }
        if (StrUpper(Trim(fpAfter)) != StrUpper(Trim(fp)))
            return { Ok: false, Problem: useLang.Tr("wb.changedWhileReading") }

        return { Ok: true, Parts: parts, Fingerprint: fp, Path: path }
    }

    ; 시트 하나 -> 모델 배열
    _SheetToModels(entry, records, useLang := "") {
        useLang := WorkbookService._LangOf(useLang)
        table := ""
        try {
            table := this._csv.TableFromRecords(records)
        } catch as err {
            return { Ok: false, Problem: useLang.Tr("wb.sheetUnreadable", entry.Sheet, WorkbookSchema.TitleIn(entry, useLang), useLang.ErrText(err)) }
        }

        problem := WorkbookSchema.MissingColumnProblem(entry.Sheet, table.Headers, useLang)
        if (problem != "")
            return { Ok: false, Problem: problem }

        ; ★ 하이드레이트가 오류에 쓸 자리를 **시트 이름**으로 준다.
        table.Path := entry.Sheet
        res := RowMapper.HydrateAll(entry.Class, table, useLang)
        if (res.Errors.Length > 0) {
            text := useLang.Tr("wb.sheetHasErrors", entry.Sheet, WorkbookSchema.TitleIn(entry, useLang))
            for msg in res.Errors
                text .= "`n  - " . msg
            return { Ok: false, Problem: text }
        }

        ; ★★ 줄이 하나도 없는 시트의 **추가 열 제목**은 살아남지 못한다.
        ;
        ;    표를 쓸 때 머리글은 `RowMapper.HeadersFor(cls, rows)` 가 만드는데,
        ;    추가 열은 **행이 들고 있는 ExtraColumns** 에서 나온다. 줄이 없으면
        ;    들고 있을 행이 없으므로 스키마 열만 남는다.
        ;
        ;    조용히 잃지 않도록 **말해 준다.** 제대로 고치려면 머리글을 행과 따로
        ;    실어 날라야 하는데, 그건 표를 쓰는 길 전체를 바꾸는 일이라 여기서
        ;    하지 않는다. 지금은 사용자가 알고 결정할 수 있게 한다.
        warnings := []
        if (res.Rows.Length = 0) {
            for h in table.Headers {
                known := false
                for field in entry.Class.Schema {
                    if (StrCompare(field.col, h, false) = 0)
                        known := true
                }
                if !known
                    warnings.Push(useLang.Tr("wb.warnExtraHeaderLost", entry.Sheet, h))
            }
        }
        for raw in table.Rows {
            if (raw is Map && raw.Has("__overflow")) {
                warnings.Push(useLang.Tr("wb.warnOverflow", entry.Sheet
                    , (raw.Has("__line") ? raw["__line"] : "?"), raw["__overflow"]))
            }
        }
        return { Ok: true, Rows: res.Rows, Warnings: warnings, Headers: table.Headers }
    }

    static _PartKeyFor(sheetName) {
        if (sheetName = "menuLevel")
            return "Levels"
        if (sheetName = "menus")
            return "Menus"
        if (sheetName = "emailGroup")
            return "Groups"
        return "Bodies"
    }

    static _KeysOf(m) {
        out := []
        if (m is Map) {
            for k, _ in m
                out.Push(k)
        }
        return out
    }

    ; ------------------------------------------------------------------------------
    ; 표 네 장 -> 통합문서
    ;
    ; parts : {Levels, Menus, Groups, Bodies} (하이드레이트된 모델 배열)
    ; ------------------------------------------------------------------------------
    ; useLang: 화면 언어(Lang). 안 주면 한국어다.
    Create(parts, path, useLang := "") {
        useLang := WorkbookService._LangOf(useLang)
        if (Trim(String(path)) = "")
            return { Ok: false, Problem: useLang.Tr("wb.noCreatePath") }
        spec := this.BuildSpec(parts)
        try {
            this._bridge.CreateWorkbook(path, spec)
        } catch as err {
            return { Ok: false, Problem: useLang.ErrText(err) }
        }
        fp := ""
        try fp := this._hasher.Sha256(path)
        return { Ok: true, Path: path, Fingerprint: fp
            , WorkbookId: spec.Provenance["OT_WorkbookId"] }
    }

    ; 설계를 짓는다. 엑셀을 건드리지 않으므로 시험이 그대로 들여다볼 수 있다.
    BuildSpec(parts) {
        sheets := []
        for one in WorkbookSchema.Sheets {
            rows := parts.%WorkbookService._PartKeyFor(one.Sheet)%
            if !(rows is Array)
                rows := []

            ; ★★ 머리글을 스키마에서 뽑지 않는다. HeadersFor 가 사용자 추가 열과
            ;    스키마 밖의 열(menuLevel.note)까지 챙긴다.
            headers := WorkbookSchema.HeadersFor(one.Class, rows)

            grid := []
            for item in rows {
                m := RowMapper.Dehydrate(item, one.Class)
                line := []
                for h in headers
                    line.Push((m is Map && m.Has(h)) ? String(m[h]) : "")
                grid.Push(line)
            }

            sheets.Push({ Name: one.Sheet, Headers: headers, Rows: grid
                , FormatRows: WorkbookService._FormatRowsFor(one.Sheet, grid.Length) })
        }

        prov := Map()
        prov["OT_WorkbookFormat"] := WorkbookSchema.FormatVersion
        prov["OT_WorkbookId"] := WorkbookService._NewWorkbookId()
        prov["OT_CreatedAt"] := FormatTime(A_NowUTC, "yyyy-MM-dd HH:mm:ss")
        prov["OT_AppVersion"] := this._version

        return {
            InfoSheet: WorkbookSchema.InfoSheet,
            HelperSheet: WorkbookSchema.HelperSheet,
            Info: { Title: "Outlook Template - App Settings / 앱 설정", Lines: WorkbookService.InfoLines() },  ; i18n-keep
            Sheets: sheets,
            Lists: WorkbookSchema.Lists(),
            Dropdowns: WorkbookSchema.Dropdowns(),
            Provenance: prov
        }
    }

    ; 서식과 드롭다운을 박을 줄 수. 스키마의 드롭다운 범위와 **같은 수**를 쓴다 -
    ; 다르면 드롭다운이 있는데 서식이 없는 줄이 생긴다.
    static _FormatRowsFor(sheetName, rowCount) {
        best := 0
        for d in WorkbookSchema.Dropdowns() {
            if (StrCompare(d.Sheet, sheetName, false) = 0 && d.Rows > best)
                best := d.Rows
        }
        if (best = 0)
            best := 500
        if (best < rowCount + 50)
            best := rowCount + 50
        return best
    }

    static _NewWorkbookId() {
        return FormatTime(A_NowUTC, "yyyyMMddHHmmss") . "-"
            . Format("{:04x}{:04x}", Random(0, 65535), Random(0, 65535))
    }

    ; 설명 시트(ReadMe)에 적는 글. 여기가 사용자가 제일 먼저 보는 자리다.
    ;
    ; ★ 한 줄은 [영어, 한글] 이다 (1.3.1). ExcelBridge 가 A 열과 B 열에 나란히 적는다.
    ;   통합문서 안의 이름(파일 · 시트 · 목록)을 영어로 바꾸면서, 설명은 두 말로 둔다.
    ;
    ; ★ 앱의 버튼 이름은 한글 그대로 적는다 (화면에 그렇게 보이므로). 영어 쪽에는
    ;   괄호로 뜻을 붙인다.
    ; i18n-keep-begin - 통합문서 ReadMe 시트의 내용(영어 · 한국어 두 열)이다. 화면 글자가 아니라 파일에 쓰는 자료다.
    static InfoLines() {
        return [
            ["English", "한국어"],
            ["", ""],
            ["This workbook is the master copy of the settings. Edit it, save it, then"
                . " press [엑셀에서 읽어오기] (Import from Excel) in the app's settings window."
            , "이 통합문서가 설정의 원본입니다. 고치고 저장하신 뒤, 앱의 설정 창에서"
                . " [엑셀에서 읽어오기] 를 누르시면 반영됩니다."],
            ["Before importing, SAVE and CLOSE this workbook in Excel. Unsaved edits are"
                . " not in the file and would be left out."
            , "읽어올 때는 엑셀에서 저장하고 닫아 주세요. 저장하지 않은 수정은"
                . " 파일에 들어 있지 않아 빠집니다."],
            ["", ""],
            ["The four sheets are the app's four tables. Do not rename the sheets or"
                . " change the row-1 headers."
            , "시트 네 장이 앱의 표 네 장입니다. 시트 이름과 1행 머리글은 바꾸지 마세요."],
            ["    menuLevel     approval levels (how many times Z is pressed)"
            , "    menuLevel     결재 단계 (Z 를 몇 번 누르는가)"],
            ["    menus         menu items", "    menus         메뉴 항목"],
            ["    emailGroup    recipient groups", "    emailGroup    수신자 그룹"],
            ["    bodies        body template index", "    bodies        본문 서식 색인"],
            ["", ""],
            ["Rules", "규칙"],
            ["  · Every cell is formatted as Text. Keep it: otherwise 1-2 turns into a"
                . " date and leading zeros disappear."
            , "  · 모든 칸을 「텍스트」 서식으로 박아 두었습니다. 풀면 1-2 가 날짜가 되고"
                . " 선행 0 이 사라집니다."],
            ["  · Columns you add on the right are NOT text-formatted. Format them as"
                . " Text yourself before typing."
            , "  · 오른쪽에 새로 더한 열은 텍스트 서식이 아닙니다. 값을 넣기 전에"
                . " 직접 텍스트 서식을 주세요."],
            ["  · Recipients in menus take four columns: to_groups / cc_groups hold group"
                . " names only, to_emails / cc_emails hold addresses only. Each cell may hold"
                . " several values separated by semicolons (;), so these columns have no dropdown."
            , "  · menus 의 받는 사람은 칸 넷입니다. to_groups · cc_groups 에는 그룹 이름만,"
                . " to_emails · cc_emails 에는 주소만 적습니다. 한 칸에 여러 값을 쌍반점(;) 으로"
                . " 나눠 적을 수 있어서 이 칸들에는 드롭다운이 없습니다."],
            ["  · You may type a group name in menus before it has addresses. The import"
                . " shows the menus it blocks, and they will not forward until you add a row"
                . " for it in emailGroup. Do not add that row without an address - email is required."
            , "  · 아직 주소가 없는 그룹 이름도 menus 의 그룹 칸에 먼저 적을 수 있습니다. 읽어올 때"
                . " 그 그룹 때문에 막히는 메뉴를 보여 드리고, 그 메뉴는 emailGroup 에"
                . " 주소 줄을 더할 때까지 전달되지 않습니다. emailGroup 에 주소 없이 이름만 적은"
                . " 줄은 두지 마세요 - email 은 꼭 있어야 합니다."],
            ["  · Every dropdown is only a suggestion. Values not in the list are accepted:"
                . " NONE (no body) in body_id, [sep] (separator) in level1 / level2 and"
                . " yes / true in enabled are all valid."
            , "  · 드롭다운은 모두 「제안」 입니다. 목록에 없는 값도 받습니다 -"
                . " body_id 의 NONE(본문 없음), level1·level2 의 [sep](구분선),"
                . " enabled 의 yes/true 가 모두 멀쩡한 값입니다."],
            ["  · Correctness is checked on import. If a row is wrong, the app names the"
                . " sheet and row, and your settings stay as they were."
            , "  · 옳은지 가리는 것은 읽어올 때의 검증입니다. 틀린 줄이 있으면"
                . " 어느 시트 몇 행인지 알려 드리고, 그때까지 설정은 그대로입니다."],
            ["  · No formulas. Settings must be typed text - copy the cell and use"
                . " Paste Values."
            , "  · 수식은 남기지 마세요. 설정은 적어 둔 글자여야 합니다 - 복사해서"
                . " [값 붙여넣기] 를 쓰세요."],
            ["  · You may add columns; they are kept. Each needs a title in row 1, and the"
                . " title must not start with '__' (reserved by the program)."
            , "  · 열을 더하셔도 그대로 보존됩니다. 단 1행에 제목이 있어야 하고,"
                . " 제목을 '__' 로 시작하지는 마세요 (프로그램이 쓰는 이름입니다)."],
            ["  · Renaming a group_id does NOT update menus. Change to_groups / cc_groups"
                . " too. Excel's Replace also changes look-alikes (grpA inside grpAB); the"
                . " difference check lists every menu whose recipients change or that such a"
                . " name blocks."
            , "  · group_id 이름을 바꿔도 menus 는 따라오지 않습니다. to_groups · cc_groups"
                . " 도 함께 바꾸세요. 엑셀의 바꾸기는 비슷한 이름(grpAB 안의 grpA)도 바꾸는데,"
                . " 읽어올 때 차이 확인에 받는 사람이 달라지는 메뉴와 그런 이름 때문에 막히는"
                . " 메뉴가 모두 보입니다."],
            ["", ""],
            ["Not in this workbook", "여기 들어가지 않는 것"],
            ["  · Body HTML. The bodies sheet is only an index; the text itself is"
                . " UserSetting\bodies\*.html, edited in the app."
            , "  · 본문 HTML 은 없습니다. bodies 시트는 색인이고 실제 글은"
                . " UserSetting\bodies\*.html 입니다. 그건 앱에서 고치십니다."],
            ["  · Per-PC settings (Tab count, Outlook profile, update channel) live in"
                . " settings.ini."
            , "  · 이 PC 설정(Tab 횟수 · Outlook 프로필 · 갱신 채널)은 settings.ini 입니다."],
            ["", ""],
            ["Restoring an automatic backup does not change this workbook. After a restore,"
                . " importing this workbook brings the old content back. To keep the"
                . " restored state, rename this file and press [엑셀에서 편집하기]"
                . " (Edit in Excel) to create a new one."
            , "[이전 메뉴 구성, 수신자 그룹, 이메일 본문으로 되돌리기] 를 해도 이 통합문서는 그대로입니다. 되돌린 뒤 이것을 읽어오면"
                . " 되돌리기 전 내용이 다시 들어갑니다. 되돌린 상태를 유지하시려면 이 파일의"
                . " 이름을 바꿔 두시고 [엑셀에서 편집하기] 로 새로 만드십시오."]
        ]
    }
    ; i18n-keep-end
}
