#Requires AutoHotkey v2.0

; ==============================================================================
; domain/WorkbookSchema.ahk - 엑셀 통합문서와 표 네 장의 대응
;
; 계층: L1 도메인. **순수하다** - 파일도 COM 도 보지 않는다 (ARCHITECTURE.md §2.1).
;       Models.ahk 뒤에 와야 한다 (표 클래스를 참조한다).
;
; 이 파일이 있는 이유는 하나다. **통합문서의 모양을 한 군데에만 적어 두는 것.**
; L0 의 엑셀 경계는 여기서 받은 것을 그대로 쓰고, 시트 이름이나 열 이름을 스스로
; 알지 않는다. 그래야 모양이 바뀔 때 고칠 자리가 하나다.
;
; ★★ 머리글은 **절대** 스키마에서 바로 뽑지 않는다. RowMapper.HeadersFor 에 묻는다.
;
;    표에는 스키마에 없는 열이 실제로 있다 - `menuLevel_current.tsv` 의 `note` 가
;    그렇다 (ApprovalLevel.Schema 는 seq · level_name · enabled 셋뿐이다). 거기에
;    사용자가 손으로 넣은 메모 열까지 더해진다. RowMapper 는 그것을 ExtraColumns 에
;    일부러 보존하고, _WriteTables 는 HeadersFor 로 다시 써 낸다.
;
;    그래서 스키마의 열만 내보내는 생성기를 쓰면 **통합문서를 만드는 첫 걸음에서
;    사용자 열이 조용히 사라진다.** 검토에서 지적받은 자리이고, 실제로 그랬다.
;
; ★ 드롭다운은 **전부 "제안"** 이다 (Strict: false). 값을 막지 않는다.
;
;   막으면 멀쩡한 값이 들어가지 않는다. 확인해 본 것들:
;     - `body_id` 의 `NONE` 은 "본문 없음" 이다 (Catalog.ahk:425 · Models.ahk:253)
;     - `level1` · `level2` 의 `[sep]` 은 구분선이다 (Models.SeparatorToken)
;     - `enabled` 는 1/y/yes/true/on 과 0/n/no/false/off 를 다 받는다
;       (ModelUtil.ParseBool). `0,1` 만 허용하면 `yes` 가 막힌다
;     - `seq` 는 새 단계를 먼저 menus 에 적고 나중에 menuLevel 에 넣을 수도 있다
;
;   그러므로 드롭다운은 **치는 수고를 덜어 주는 것**이고, 옳은지 가리는 것은
;   읽어올 때의 검증이다. 그 역할을 섞으면 안 된다.
; ==============================================================================

class WorkbookSchema {
    ; 통합문서 모양의 판 번호. 통합문서에 출처로 적어 두고, 읽을 때 확인한다.
    static FormatVersion := "1"

    ; ★ 통합문서 안에 앱이 붙이는 이름은 **영어**다 (1.3.1). 파일 이름(AppSetting.xlsx)과
    ;   같은 이유다 - 시스템 코드페이지가 1252 인 PC 가 있고, 그런 곳에서 한글 이름은
    ;   도구에 따라 깨진다. 사람이 읽는 설명은 ReadMe 시트에 영어와 한글을 함께 적는다.
    ;
    ; ★ 1.3.0 이 만든 통합문서는 이 두 시트가 "읽어보기" · "_목록" 이다. 그대로 읽힌다 -
    ;   읽을 때는 자료 시트 네 장이 아닌 것을 **이름과 상관없이** 무시한다 (IsIgnoredSheet).

    ; 사람이 읽는 설명 시트. 자료가 아니므로 읽을 때 **무시한다.**
    static InfoSheet := "ReadMe"

    ; 숨겨 두는 도움 시트 (드롭다운 목록에 글자를 섞어 넣을 자리).
    static HelperSheet := "_Lists"

    ; ------------------------------------------------------------------------------
    ; 시트 ↔ 표. **이 순서가 통합문서의 시트 순서**다.
    ;
    ; 시트 이름을 표 파일 이름과 다르게(짧게) 둔 이유: 엑셀 시트 이름은 31자 제한이
    ; 있고 `[ ] : * ? / \` 를 못 쓴다. `menuLevel_current.tsv` 를 그대로 쓰면 점이
    ; 들어가 혼란스럽고, 사람이 보는 이름으로도 길다.
    ; ------------------------------------------------------------------------------
    ; i18n-keep-begin - 시트 제목은 통합문서의 자료(영어 / 한국어)다. 번역하지 않는다.
    static Sheets := [
        { Sheet: "menuLevel",  Class: ApprovalLevel,  Title: "Approval levels / 결재 단계" },
        { Sheet: "menus",      Class: MenuRow,        Title: "Menu items / 메뉴 항목" },
        { Sheet: "emailGroup", Class: RecipientEntry, Title: "Recipient groups / 수신자 그룹" },
        { Sheet: "bodies",     Class: BodyTemplate,   Title: "Body template index / 본문 서식 색인" }
    ]
    ; i18n-keep-end

    ; 화면 글에 넣을 시트 제목. 통합문서의 제목은 "English / 한국어" 두 말이다 - 한국어 화면이면
    ; 그대로, 아니면 앞의 영어만 쓴다 (영어 · 폴란드어 안내에 한글이 섞이지 않게).
    static TitleIn(entry, useLang := "") {
        title := entry.Title
        if (IsObject(useLang) && HasProp(useLang, "Code") && useLang.Code != "ko") {
            cut := InStr(title, " / ")
            if cut
                return SubStr(title, 1, cut - 1)
        }
        return title
    }

    static SheetNames() {
        out := []
        for one in WorkbookSchema.Sheets
            out.Push(one.Sheet)
        return out
    }

    static EntryFor(sheetName) {
        name := Trim(String(sheetName))
        for one in WorkbookSchema.Sheets {
            if (StrCompare(one.Sheet, name, false) = 0)
                return one
        }
        return ""
    }

    static ClassFor(sheetName) {
        e := WorkbookSchema.EntryFor(sheetName)
        return (e = "") ? "" : e.Class
    }

    static TitleFor(sheetName) {
        e := WorkbookSchema.EntryFor(sheetName)
        return (e = "") ? "" : e.Title
    }

    ; 표 파일 이름 -> 시트 이름. 없으면 "".
    static SheetFor(tableName) {
        name := Trim(String(tableName))
        for one in WorkbookSchema.Sheets {
            if (StrCompare(one.Class.TableName, name, false) = 0)
                return one.Sheet
        }
        return ""
    }

    ; 자료 시트인가 (설명·도움 시트가 아닌가).
    static IsDataSheet(sheetName) {
        return WorkbookSchema.EntryFor(sheetName) != ""
    }

    ; 읽을 때 건너뛰는 시트인가. 사람이 더 만든 시트도 여기에 걸린다 -
    ; **무시하되 지우지 않는다.** 남의 메모일 수 있다.
    static IsIgnoredSheet(sheetName) {
        name := Trim(String(sheetName))
        if (StrCompare(name, WorkbookSchema.InfoSheet, false) = 0)
            return true
        if (StrCompare(name, WorkbookSchema.HelperSheet, false) = 0)
            return true
        return !WorkbookSchema.IsDataSheet(name)
    }

    ; ------------------------------------------------------------------------------
    ; 머리글
    ;
    ; ★ RowMapper 에 묻는다. 위 주석의 이유가 전부다.
    ; ------------------------------------------------------------------------------
    static HeadersFor(cls, rows := "") {
        return RowMapper.HeadersFor(cls, rows)
    }

    ; 그 시트에 반드시 있어야 하는 열 이름.
    static RequiredColumns(sheetName) {
        cls := WorkbookSchema.ClassFor(sheetName)
        return (cls = "") ? [] : RowMapper.RequiredColumns(cls)
    }

    ; 읽어온 머리글에 필수 열이 다 있는가. 없으면 사람이 읽을 이유, 있으면 "".
    ;
    ; ★ 모양 검사만 한다 (열이 있나 없나). 값이 옳은지는 L2 의 검증이 본다.
    ;   CsvStore.TableFromRecords 가 이미 빈 머리글 · 중복 · '__' 를 막으므로
    ;   여기서는 **빠진 열**만 본다.
    static MissingColumnProblem(sheetName, headers, useLang := "") {
        if !(IsObject(useLang) && HasMethod(useLang, "Tr"))
            useLang := Lang("ko")
        cls := WorkbookSchema.ClassFor(sheetName)
        if (cls = "")
            return useLang.Tr("wb.unknownSheet", sheetName)
        if !(headers is Array)
            return useLang.Tr("wb.headersUnreadable", sheetName)

        have := Map()
        have.CaseSense := "Off"
        for h in headers
            have[Trim(String(h))] := true

        missing := []
        for col in RowMapper.RequiredColumns(cls) {
            if !have.Has(col)
                missing.Push(col)
        }
        if (missing.Length = 0)
            return ""

        return useLang.Tr("wb.missingColumns", sheetName, WorkbookSchema.TitleFor(sheetName)
            , WorkbookSchema.JoinNames(missing))
    }

    ; 네 시트 중 통합문서에 없는 것. 전부 있으면 빈 배열.
    static MissingSheets(presentNames) {
        have := Map()
        have.CaseSense := "Off"
        if (presentNames is Array) {
            for n in presentNames
                have[Trim(String(n))] := true
        }
        out := []
        for one in WorkbookSchema.Sheets {
            if !have.Has(one.Sheet)
                out.Push(one.Sheet)
        }
        return out
    }

    ; ------------------------------------------------------------------------------
    ; 생성기에 넘기는 자료
    ;
    ; L0 생성기는 아래 두 함수가 돌려주는 것만 보고 통합문서를 꾸민다. 시트 이름도
    ; 열 이름도 **스스로 알지 않는다.**
    ;
    ; ★ 열을 **이름으로** 가리킨다. 번호로 적으면 안 된다 - 사용자 추가 열이 있으면
    ;   `body_id` 가 F열이 아니다. 생성기가 실제 머리글에서 위치를 찾아야 한다.
    ; ------------------------------------------------------------------------------

    ; 드롭다운이 참조할 명명 범위.
    ; Literals 는 목록 **앞에** 끼워 넣을 글자 (도움 시트에 적는다).
    static Lists() {
        return [
            { Name: "List_Seq",     Sheet: "menuLevel",  Column: "seq",      Rows: 500,  Literals: [] },
            { Name: "List_BodyId",  Sheet: "bodies",     Column: "body_id",  Rows: 500,  Literals: ["NONE"] },
            { Name: "List_GroupId", Sheet: "emailGroup", Column: "group_id", Rows: 3000, Literals: [] },
            { Name: "List_Level1",  Sheet: "menus",      Column: "level1",   Rows: 5000, Literals: ["[sep]"] }
        ]
    }

    ; 드롭다운. Source 가 "=" 로 시작하면 명명 범위, 아니면 쉼표로 나눈 글자 목록.
    ;
    ; ★ Strict 는 **전부 false** 다. 파일 머리의 주석이 그 이유다 - 막으면 NONE ·
    ;   [sep] · yes 같은 멀쩡한 값이 들어가지 않는다. 옳은지는 읽어올 때 본다.
    static Dropdowns() {
        return [
            { Sheet: "menus",      Column: "seq",     Source: "=List_Seq",     Rows: 5000, Strict: false },
            { Sheet: "menus",      Column: "level1",  Source: "=List_Level1",  Rows: 5000, Strict: false },
            { Sheet: "menus",      Column: "body_id", Source: "=List_BodyId",  Rows: 5000, Strict: false },
            ; ★★ runcommand 는 **목록에 두지 않는다.** 옛 설정 창이 동작 선택에서 일부러
            ;    빼 두었던 것이다 (SPEC §6 - 설정 편집기가 임의 명령이 도는 길을 권하지
            ;    않는다). 통합문서가 그 편집기가 되면서 목록에 끼어 들어가 있었다.
            ;    막지는 않는다(Strict 는 전부 false) - 손으로 적으면 전처럼 들어가고,
            ;    실행할 때마다 확인을 받는다. 다만 **권하지는 않는다.**
            { Sheet: "menus",      Column: "action",  Source: "forward,pastesnippet,openurl"
                                                                           , Rows: 5000, Strict: false },
            { Sheet: "menus",      Column: "enabled", Source: "0,1",        Rows: 5000, Strict: false },
            { Sheet: "menuLevel",  Column: "enabled", Source: "0,1",        Rows: 500,  Strict: false },
            { Sheet: "emailGroup", Column: "enabled", Source: "0,1",        Rows: 3000, Strict: false },
            { Sheet: "bodies",     Column: "enabled", Source: "0,1",        Rows: 500,  Strict: false }
        ]
    }

    ; ------------------------------------------------------------------------------
    ; 통합문서에 적어 두는 출처
    ;
    ; ★ **마지막 적용 기록은 여기 적지 않는다.** 통합문서는 앱이 쓰지 않는 파일이고,
    ;   읽어올 때마다 고쳐 쓰면 그 약속이 깨진다. 적용 기록은 앱이 가진 사이드카에
    ;   둔다. 여기에는 **만들 때 한 번** 정해지고 변하지 않는 것만 적는다.
    ; ------------------------------------------------------------------------------
    static ProvenanceKeys := { Format: "OT_WorkbookFormat"
        , Id: "OT_WorkbookId", Created: "OT_CreatedAt", AppVersion: "OT_AppVersion" }

    ; 이름 목록을 사람이 읽는 한 줄로.
    static JoinNames(names) {
        out := ""
        if (names is Array) {
            for n in names
                out .= (out = "" ? "" : " · ") . String(n)
        }
        return out
    }
}
