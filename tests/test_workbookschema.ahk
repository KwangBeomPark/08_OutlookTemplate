#Requires AutoHotkey v2.0

; ==============================================================================
; test_workbookschema.ahk - domain/WorkbookSchema.ahk 검증
;
; 핵심 목적: 통합문서의 모양이 **표의 실제 모양과 어긋나지 않는지** 못박는다.
;
; ★★ 가장 중요한 검사는 "스키마에 없는 열까지 머리글에 나오는가" 다.
;
;    `menuLevel_current.tsv` 의 머리글은 seq · level_name · enabled · **note** 인데
;    `ApprovalLevel.Schema` 에는 note 가 없다. 거기에 사용자가 손으로 넣은 열까지
;    더해진다. 스키마의 열만 내보내는 생성기를 쓰면 **통합문서를 만드는 첫 걸음에서
;    그 열들이 조용히 사라진다.** 그 뒤에 읽어오면 표에서도 사라진다.
;
;    그래서 이 검사가 이 파일의 존재 이유다.
;
; 실행: AutoHotkey64.exe tests\test_workbookschema.ahk
; ==============================================================================

#Include TestHarness.ahk
#Include ..\src\domain\I18n.ahk
#Include ..\src\domain\StringsCore.ahk
#Include ..\src\domain\StringsSettings.ahk
#Include ..\src\domain\StringsPreview.ahk
#Include ..\src\domain\StringsRoot.ahk
#Include ..\src\domain\StringsWorkbook.ahk
#Include ..\src\domain\StringsData.ahk
#Include ..\src\domain\StringsDomain.ahk
#Include ..\src\infra\CsvStore.ahk
#Include ..\src\domain\I18n.ahk
#Include ..\src\domain\StringsCore.ahk
#Include ..\src\domain\StringsSettings.ahk
#Include ..\src\domain\StringsPreview.ahk
#Include ..\src\domain\StringsRoot.ahk
#Include ..\src\domain\StringsWorkbook.ahk
#Include ..\src\domain\StringsData.ahk
#Include ..\src\domain\StringsDomain.ahk
#Include ..\src\domain\Models.ahk
#Include ..\src\domain\WorkbookSchema.ahk

T.Init("WorkbookSchema")

; ------------------------------------------------------------------------------
; 1. 시트 ↔ 표 대응
; ------------------------------------------------------------------------------
CaseFourSheetsMapToFourTables() {
    T.Equal(WorkbookSchema.Sheets.Length, 4, "시트가 네 장이 아닙니다")

    seen := Map()
    for one in WorkbookSchema.Sheets {
        T.True(one.Sheet != "", "시트 이름이 비어 있습니다")
        T.True(one.Title != "", "시트 설명이 비어 있습니다")
        T.False(seen.Has(one.Class.TableName), "같은 표에 시트가 둘입니다: " . one.Class.TableName)
        seen[one.Class.TableName] := true

        ; 엑셀 시트 이름 규칙: 31자 이하, [ ] : * ? / \ 금지
        T.True(StrLen(one.Sheet) <= 31, "엑셀 시트 이름은 31자까지입니다: " . one.Sheet)
        for bad in StrSplit("[]:*?/\\")
            T.False(InStr(one.Sheet, bad) > 0, "시트 이름에 쓸 수 없는 글자: " . one.Sheet)
    }

    ; 네 표가 다 덮였나
    for want in ["menuLevel_current.tsv", "menus_current.tsv"
        , "emailGroup_current.tsv", "bodies_current.tsv"] {
        T.True(seen.Has(want), "이 표를 담는 시트가 없습니다: " . want)
    }
}
T.Case("네 시트가 네 표와 1:1 이다", "WB-01", CaseFourSheetsMapToFourTables)

CaseLookupsBothWays() {
    T.Equal(WorkbookSchema.ClassFor("menus"), MenuRow)
    T.Equal(WorkbookSchema.ClassFor("MENUS"), MenuRow, "시트 이름은 대소문자를 가리지 않아야 합니다")
    T.Equal(WorkbookSchema.ClassFor("없는시트"), "")
    T.Equal(WorkbookSchema.SheetFor("emailGroup_current.tsv"), "emailGroup")
    T.Equal(WorkbookSchema.SheetFor("아무거나.tsv"), "")
    T.Equal(WorkbookSchema.SheetNames().Length, 4)
}
T.Case("시트 이름과 표 이름을 양방향으로 찾는다", "WB-01", CaseLookupsBothWays)

; ★ 설명 시트와 사람이 더 만든 시트는 **무시한다.** 지우지 않는다 - 남의 메모일 수 있다.
CaseIgnoresNonDataSheets() {
    T.True(WorkbookSchema.IsIgnoredSheet(WorkbookSchema.InfoSheet))
    T.True(WorkbookSchema.IsIgnoredSheet(WorkbookSchema.HelperSheet))
    T.True(WorkbookSchema.IsIgnoredSheet("내가 만든 메모"), "사람이 더 만든 시트를 자료로 읽습니다")
    T.False(WorkbookSchema.IsIgnoredSheet("menus"))
    T.True(WorkbookSchema.IsDataSheet("bodies"))
    T.False(WorkbookSchema.IsDataSheet(WorkbookSchema.InfoSheet))
}
T.Case("자료 시트가 아닌 것은 무시한다", "WB-01", CaseIgnoresNonDataSheets)

; ------------------------------------------------------------------------------
; 2. ★★ 머리글 - 스키마 밖의 열이 살아남아야 한다
; ------------------------------------------------------------------------------

; 먼저 전제를 확인한다. note 가 ApprovalLevel.Schema 에 **없어야** 이 검사가 뜻이 있다.
; (스키마에 note 가 생기면 이 검사는 다른 열로 옮겨야 한다)
CasePremiseNoteIsOutsideTheSchema() {
    inSchema := false
    for field in ApprovalLevel.Schema {
        if (field.col = "note")
            inSchema := true
    }
    T.False(inSchema, "전제가 바뀌었습니다. note 가 ApprovalLevel.Schema 에 들어왔습니다"
        . " - 아래 검사를 다른 열로 옮기세요")
}
T.Case("전제: menuLevel 의 note 는 스키마 밖이다", "WB-02", CasePremiseNoteIsOutsideTheSchema)

CaseHeadersKeepColumnsOutsideTheSchema() {
    ; 실제 표에서 온 모양 그대로 - note 가 붙어 있다
    parsed := CsvStore.TableFromRecords([
        ["seq", "level_name", "enabled", "note"],
        ["1", "MenuGroup1", "1", "첫 단계"]])
    rows := []
    for raw in parsed.Rows
        rows.Push(RowMapper.Hydrate(ApprovalLevel, raw, "menuLevel_current.tsv"))

    headers := WorkbookSchema.HeadersFor(ApprovalLevel, rows)

    T.Contains(StrLower(WorkbookSchema.JoinNames(headers)), "note"
        , "★★ note 열이 통합문서 머리글에서 사라집니다."
        . " 스키마의 열만 내보내면 사용자가 손으로 넣은 열이 전부 날아갑니다")
    T.Equal(headers.Length, 4, "머리글이 네 개가 아닙니다 (note 가 빠졌습니다)")
}
T.Case("★★ 스키마 밖의 열(note)이 머리글에 남는다", "WB-02"
    , CaseHeadersKeepColumnsOutsideTheSchema)

CaseHeadersKeepHandAddedColumns() {
    parsed := CsvStore.TableFromRecords([
        ["group_id", "email", "person_name", "note", "enabled", "담당부서", "내부메모"],
        ["EmailTo1", "a@corp.example", "가나다", "", "1", "재무", "2026 교체"]])
    rows := []
    for raw in parsed.Rows
        rows.Push(RowMapper.Hydrate(RecipientEntry, raw, "emailGroup_current.tsv"))

    headers := WorkbookSchema.HeadersFor(RecipientEntry, rows)
    joined := WorkbookSchema.JoinNames(headers)
    T.Contains(joined, "담당부서", "★ 손으로 넣은 열이 사라집니다")
    T.Contains(joined, "내부메모", "★ 손으로 넣은 열이 사라집니다")

    ; 스키마 열이 **앞에**, 추가 열이 뒤에 와야 한다 (표를 쓸 때와 같은 차례)
    T.Equal(headers[1], "group_id", "스키마 열이 앞에 오지 않습니다")
}
T.Case("★ 손으로 넣은 열도 머리글에 남는다", "WB-02", CaseHeadersKeepHandAddedColumns)

; 행이 없으면(빈 표) 스키마 열만 나온다. 그건 맞다 - 보존할 추가 열이 없으니까.
CaseEmptyTableGivesSchemaHeaders() {
    headers := WorkbookSchema.HeadersFor(MenuRow, [])
    T.Equal(headers.Length, MenuRow.Schema.Length)
    T.Equal(headers[1], "seq")
}
T.Case("빈 표는 스키마 머리글만 낸다", "WB-02", CaseEmptyTableGivesSchemaHeaders)

; ------------------------------------------------------------------------------
; 3. 빠진 열 · 빠진 시트
; ------------------------------------------------------------------------------
CaseMissingRequiredColumnIsReported() {
    ; menus 의 필수 열을 하나 빼 본다
    required := WorkbookSchema.RequiredColumns("menus")
    T.True(required.Length > 0, "menus 에 필수 열이 없습니다 - 전제가 틀렸습니다")

    headers := []
    for col in required {
        if (col != required[1])
            headers.Push(col)
    }
    problem := WorkbookSchema.MissingColumnProblem("menus", headers)
    T.Contains(problem, required[1], "어느 열이 빠졌는지 말하지 않습니다")
    T.Contains(problem, "menus", "어느 시트인지 말하지 않습니다")
    T.Contains(problem, "열 제목", "무엇을 해야 하는지 말하지 않습니다")

    ; 다 있으면 ""
    T.Equal(WorkbookSchema.MissingColumnProblem("menus", required), ""
        , "필수 열이 다 있는데 문제라고 합니다")
}
T.Case("빠진 필수 열을 이름까지 말한다", "WB-03", CaseMissingRequiredColumnIsReported)

CaseUnknownSheetIsAProblem() {
    T.Contains(WorkbookSchema.MissingColumnProblem("없는시트", ["a"]), "모르는 시트")
}
T.Case("모르는 시트는 문제로 본다", "WB-03", CaseUnknownSheetIsAProblem)

CaseMissingSheetsAreListed() {
    T.Equal(WorkbookSchema.MissingSheets(WorkbookSchema.SheetNames()).Length, 0)
    missing := WorkbookSchema.MissingSheets(["menus", "bodies", "읽어보기"])
    T.Equal(missing.Length, 2)
    T.Contains(WorkbookSchema.JoinNames(missing), "menuLevel")
    T.Contains(WorkbookSchema.JoinNames(missing), "emailGroup")

    ; 아무것도 없으면 네 장 다 빠진 것
    T.Equal(WorkbookSchema.MissingSheets([]).Length, 4)
    T.Equal(WorkbookSchema.MissingSheets("").Length, 4, "배열이 아닌 입력에 터집니다")
}
T.Case("빠진 시트를 전부 센다", "WB-03", CaseMissingSheetsAreListed)

; ------------------------------------------------------------------------------
; 4. 생성기에 넘기는 자료
;
; ★ 열을 **이름으로** 가리켜야 한다. 번호로 적으면 사용자 추가 열 때문에 어긋난다.
; ------------------------------------------------------------------------------
CaseDropdownsPointAtRealColumnsByName() {
    for d in WorkbookSchema.Dropdowns() {
        cls := WorkbookSchema.ClassFor(d.Sheet)
        T.True(cls != "", "드롭다운이 모르는 시트를 가리킵니다: " . d.Sheet)

        found := false
        for field in cls.Schema {
            if (field.col = d.Column)
                found := true
        }
        T.True(found, "드롭다운이 없는 열을 가리킵니다: " . d.Sheet . "." . d.Column)
        T.True(d.Rows > 0, "드롭다운 범위가 비었습니다: " . d.Sheet . "." . d.Column)
    }
}
T.Case("드롭다운이 실제 열을 이름으로 가리킨다", "WB-04", CaseDropdownsPointAtRealColumnsByName)

CaseListsPointAtRealColumns() {
    names := Map()
    for l in WorkbookSchema.Lists() {
        cls := WorkbookSchema.ClassFor(l.Sheet)
        T.True(cls != "", "목록이 모르는 시트를 가리킵니다: " . l.Sheet)
        found := false
        for field in cls.Schema {
            if (field.col = l.Column)
                found := true
        }
        T.True(found, "목록이 없는 열을 가리킵니다: " . l.Sheet . "." . l.Column)
        T.False(names.Has(l.Name), "명명 범위 이름이 겹칩니다: " . l.Name)
        names[l.Name] := true
    }

    ; 명명 범위를 쓰는 드롭다운은 그 이름이 실제로 정의돼 있어야 한다
    for d in WorkbookSchema.Dropdowns() {
        if (SubStr(d.Source, 1, 1) != "=")
            continue
        want := SubStr(d.Source, 2)
        T.True(names.Has(want), "드롭다운이 없는 명명 범위를 가리킵니다: " . want)
    }
}
T.Case("명명 범위가 정의돼 있고 겹치지 않는다", "WB-04", CaseListsPointAtRealColumns)

; ★★ 드롭다운은 전부 "제안" 이어야 한다.
;
;    막으면 멀쩡한 값이 막힌다 - body_id 의 NONE, level1 의 [sep],
;    enabled 의 yes/true. 아래가 그 사실을 못박는다. Strict 를 true 로 바꾸는
;    사람은 이 시험을 먼저 보게 된다.
CaseEveryDropdownIsOnlyASuggestion() {
    for d in WorkbookSchema.Dropdowns() {
        T.False(d.Strict
            , "★★ " . d.Sheet . "." . d.Column . " 드롭다운이 값을 막습니다."
            . " 막으면 NONE · [sep] · yes 같은 멀쩡한 값이 들어가지 않습니다."
            . " 옳은지 가리는 것은 읽어올 때의 검증입니다")
    }
}
T.Case("★★ 드롭다운은 전부 제안일 뿐이다", "WB-04", CaseEveryDropdownIsOnlyASuggestion)

; ★★ 동작 목록이 **명령 실행을 권하지 않는다.**
;
;    옛 설정 창은 동작 선택에서 runcommand 를 일부러 뺐다 (설정 편집기가 임의 명령이
;    도는 길을 권하지 않는다). 1.3.0 에서 통합문서가 그 편집기가 됐는데, 동작
;    드롭다운에 runcommand 가 그대로 들어가 있었다. SPEC 6장을 다시 쓰다 찾았다.
CaseActionListDoesNotOfferRunCommand() {
    seen := false
    for d in WorkbookSchema.Dropdowns() {
        if (d.Sheet != "menus" || d.Column != "action")
            continue
        seen := true
        for one in StrSplit(d.Source, ",") {
            T.False(StrLower(Trim(one)) = "runcommand"
                , "★★ 동작 드롭다운이 명령 실행을 권합니다. 설정 편집기는 그 길을 권하지 않습니다")
        }
        ; 나머지 셋은 그대로 권한다
        for want in ["forward", "pastesnippet", "openurl"]
            T.True(InStr("," . d.Source . ",", "," . want . ",") > 0, want . " 가 목록에서 빠졌습니다")
    }
    T.True(seen, "동작 드롭다운을 찾지 못했습니다")
}
T.Case("★★ 동작 목록이 명령 실행을 권하지 않는다", "WB-04", CaseActionListDoesNotOfferRunCommand)

; 그리고 그 "멀쩡한 값" 들이 정말 멀쩡한지 도메인에 물어 확인한다.
; (이 전제가 깨지면 위 결정을 다시 생각해야 한다)
CasePremiseThoseValuesAreReallyValid() {
    withBody := RowMapper.Hydrate(MenuRow, Map("seq", "1", "level1", "a", "level2", "b"
        , "body_id", "BODY1"), "menus_current.tsv")
    T.True(withBody.HasBody, "전제가 깨졌습니다. 실제 body_id 가 '본문 있음' 이 아닙니다")

    none := RowMapper.Hydrate(MenuRow, Map("seq", "1", "level1", "a", "level2", "b"
        , "body_id", "NONE"), "menus_current.tsv")
    T.False(none.HasBody, "body_id = NONE 이 '본문 없음' 으로 읽히지 않습니다")

    lower := RowMapper.Hydrate(MenuRow, Map("seq", "1", "level1", "a", "level2", "b"
        , "body_id", "none"), "menus_current.tsv")
    T.False(lower.HasBody, "소문자 none 도 '본문 없음' 이어야 합니다")

    T.Equal(MenuRow.SeparatorToken, "[sep]", "구분선 표시가 바뀌었습니다")
    T.True(ModelUtil.ParseBool("yes"), "enabled 가 yes 를 받지 않습니다")
    T.True(ModelUtil.ParseBool("TRUE"), "enabled 가 TRUE 를 받지 않습니다")
    T.False(ModelUtil.ParseBool("off"), "enabled 가 off 를 받지 않습니다")
}
T.Case("전제: NONE · [sep] · yes 는 멀쩡한 값이다", "WB-04", CasePremiseThoseValuesAreReallyValid)

; ------------------------------------------------------------------------------
; 5. 출처 키
;
; ★ 마지막 적용 기록은 통합문서에 적지 않는다. 앱이 통합문서를 쓰지 않는다는 약속이
;   깨지기 때문이다. 여기에는 만들 때 한 번 정해지는 것만 있어야 한다.
; ------------------------------------------------------------------------------
CaseProvenanceHoldsNoMutableRecord() {
    keys := WorkbookSchema.ProvenanceKeys
    T.True(keys.HasProp("Format"), "통합문서 모양 판 번호를 적지 않습니다")
    T.True(keys.HasProp("Id"), "통합문서 식별자를 적지 않습니다")

    ; 적용 기록을 뜻하는 이름이 있으면 설계가 샌 것이다
    for bad in ["Applied", "LastImport", "TsvHash", "Current"]
        T.False(keys.HasProp(bad)
            , "★ 통합문서에 '" . bad . "' 를 적으려 합니다. 그러면 읽어올 때마다"
            . " 통합문서를 고쳐 써야 하고, 앱이 통합문서를 쓰지 않는다는 약속이 깨집니다")

    T.True(WorkbookSchema.FormatVersion != "", "통합문서 모양 판 번호가 비었습니다")
}
T.Case("출처에는 변하는 기록을 두지 않는다", "WB-05", CaseProvenanceHoldsNoMutableRecord)

ExitApp T.Summary()
