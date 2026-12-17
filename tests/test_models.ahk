#Requires AutoHotkey v2.0

; ==============================================================================
; test_models.ahk - domain/Models.ahk 검증
;
; 핵심 목적: CSV 행의 미확정 상태(Map + .Has 방어)가 경계에서 끝나는지,
;            그리고 하드코딩된 필수 헤더 목록이 스키마에서 자동 도출되는지 확인한다.
;            (ARCHITECTURE.md §2.2)
;
; 실행: AutoHotkey64.exe tests\test_models.ahk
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
#Include ..\src\infra\AppPaths.ahk
#Include ..\src\domain\Models.ahk

global SchemaDir := A_ScriptDir . "\..\docs\schema-examples"

T.Init("Models")

MakeRow(pairs*) {
    m := Map()
    m.CaseSense := "Off"
    i := 1
    while (i < pairs.Length) {
        m[pairs[i]] := pairs[i + 1]
        i += 2
    }
    return m
}

; ------------------------------------------------------------------------------
; 1. RowMapper - 스키마 적용
; ------------------------------------------------------------------------------

CaseHydrateBasic() {
    row := RowMapper.Hydrate(MenuRow, MakeRow(
        "seq", "1", "level1", "Request A", "level2", "Item A",
        "cc_groups", "Common_1;Team_A"))
    T.Equal(row.Level1, "Request A")
    T.Equal(row.Level2, "Item A")
    T.Equal(row.CcGroups, "Common_1;Team_A")
}
T.Case("기본 변환", "F-020", CaseHydrateBasic)

CaseOptionalDefaults() {
    ; level1 만 주고 나머지 선택 열은 전부 생략
    row := RowMapper.Hydrate(MenuRow, MakeRow("seq", "1", "level1", "KAM"))
    T.Equal(row.Level2, "", "선택 열 기본값이 적용되지 않았습니다")
    T.Equal(row.CcGroups, "")
    T.Equal(row.ToGroups, "")
    T.Equal(row.BodyId, "")
    T.Equal(row.Action, "", "action 은 비어 있고, 그것이 forward 를 뜻한다")
    T.Equal(row.ActionName, "forward")
    T.Equal(row.Enabled, "1", "enabled 기본값은 1이어야 합니다")
    T.True(row.IsEnabled)
}
T.Case("선택 열 누락 시 기본값을 한 번만 적용한다", "F-020", CaseOptionalDefaults)

CaseRequiredMissing() {
    T.Throws(() => RowMapper.Hydrate(MenuRow, MakeRow("seq", "1", "level2", "Item A")),
        "필수 열 'level1' 가 없습니다")
    T.Throws(() => RowMapper.Hydrate(MenuRow, MakeRow("level1", "Request A", "level2", "Item A")),
        "필수 열 'seq' 가 없습니다",
        "누름 횟수가 없는 메뉴 행을 받았습니다. 그 행은 열 방법이 없습니다")
}
T.Case("필수 열이 없으면 거부한다", "F-020", CaseRequiredMissing)

CaseRequiredEmpty() {
    T.Throws(() => RowMapper.Hydrate(MenuRow, MakeRow("seq", "1", "level1", "   ", "level2", "x")),
        "비어 있습니다")
}
T.Case("필수 열이 비어 있으면 거부한다", "F-020", CaseRequiredEmpty)

CaseErrorNamesFileAndLine() {
    raw := MakeRow("seq", "1", "level2", "Item A")
    raw["__line"] := 14
    ok := false
    try {
        RowMapper.Hydrate(MenuRow, raw, "C:\x\menus_current.tsv")
    } catch as err {
        ok := InStr(err.Message, "menus_current.tsv") && InStr(err.Message, "14행")
    }
    T.True(ok, "오류 메시지에 파일명과 행 번호가 있어야 합니다")
}
T.Case("오류 메시지가 파일과 행을 가리킨다", "F-020", CaseErrorNamesFileAndLine)

CaseTrimApplied() {
    row := RowMapper.Hydrate(MenuRow, MakeRow("seq", "1", "level1", "  Request A  ", "level2", "`tItem A`t"))
    T.Equal(row.Level1, "Request A")
    T.Equal(row.Level2, "Item A")
}
T.Case("양끝 공백을 제거한다", "F-020", CaseTrimApplied)

; ★ 오타를 조용히 넘기지 않는 것이 이 설계의 핵심 이득이다
CasePropertyTypoThrows() {
    row := RowMapper.Hydrate(MenuRow, MakeRow("seq", "1", "level1", "Request A"))
    T.Throws(() => row.CcGroupz, "", "없는 프로퍼티 접근이 조용히 통과했습니다")
}
T.Case("프로퍼티 이름 오타는 즉시 예외가 된다", "F-021", CasePropertyTypoThrows)

; ------------------------------------------------------------------------------
; 2. 추가 열 보존
; ------------------------------------------------------------------------------

CaseExtraColumnsPreserved() {
    raw := MakeRow("seq", "1", "level1", "Request A", "level2", "Item A", "My note", "Handwritten")
    raw["__line"] := 7
    raw["__overflow"] := "버려진 값"
    row := RowMapper.Hydrate(MenuRow, raw)
    T.True(row.ExtraColumns.Has("My note"), "스키마에 없는 열을 버렸습니다")
    T.Equal(row.ExtraColumns["My note"], "Handwritten")
    T.False(row.ExtraColumns.Has("__line"), "내부 메타데이터를 추가 열로 셌습니다")
    T.False(row.ExtraColumns.Has("__overflow"))
}
T.Case("스키마에 없는 열을 보존한다", "F-022", CaseExtraColumnsPreserved)

CaseDehydrateRoundTrip() {
    raw := MakeRow("seq", "2", "enabled", "1", "level1", "Request A", "level2", "Item A",
        "to_groups", "EmailTo2", "cc_groups", "Common_1", "body_id", "BODY2",
        "My note", "보존되어야 함")
    row := RowMapper.Hydrate(MenuRow, raw)
    back := RowMapper.Dehydrate(row, MenuRow)
    T.Equal(back["seq"], "2")
    T.Equal(back["level1"], "Request A")
    T.Equal(back["to_groups"], "EmailTo2")
    T.Equal(back["cc_groups"], "Common_1")
    T.Equal(back["body_id"], "BODY2")
    T.Equal(back["My note"], "보존되어야 함", "추가 열이 저장 시 사라졌습니다")
}
T.Case("Dehydrate 는 추가 열까지 되돌린다", "F-022", CaseDehydrateRoundTrip)

CaseHeadersIncludeExtras() {
    row := RowMapper.Hydrate(MenuRow, MakeRow("seq", "1", "level1", "A", "My note", "x"))
    headers := RowMapper.HeadersFor(MenuRow, [row])
    T.Equal(headers[1], "seq")
    T.True(headers.Length = RowMapper.AllColumns(MenuRow).Length + 1,
        "추가 열이 헤더에 포함되지 않았습니다")
    T.Equal(headers[headers.Length], "My note")
}
T.Case("저장 헤더에 보존된 추가 열이 붙는다", "F-022", CaseHeadersIncludeExtras)

; ------------------------------------------------------------------------------
; 3. 필수 헤더 자동 도출 (하드코딩 목록 대체)
; ------------------------------------------------------------------------------

CaseRequiredColumnsDerived() {
    T.ArrayEqual(RowMapper.RequiredColumns(MenuRow), ["seq", "level1"])
    T.ArrayEqual(RowMapper.RequiredColumns(ApprovalLevel), ["seq", "level_name"])
    T.ArrayEqual(RowMapper.RequiredColumns(RecipientEntry), ["group_id", "email"])
    T.ArrayEqual(RowMapper.RequiredColumns(BodyTemplate), ["body_id", "file_name"])
}
T.Case("필수 열 목록을 스키마에서 도출한다", "F-023", CaseRequiredColumnsDerived)

CaseAllColumnsOrder() {
    T.ArrayEqual(RowMapper.AllColumns(ApprovalLevel),
        ["seq", "level_name", "enabled"])
    T.ArrayEqual(RowMapper.AllColumns(MenuRow),
        ["seq", "level1", "level2", "to_groups", "to_emails", "cc_groups", "cc_emails", "body_id"
        , "action", "target", "enabled", "note"])
}
T.Case("전체 열 순서가 스키마 순서와 같다", "F-023", CaseAllColumnsOrder)

; ------------------------------------------------------------------------------
; 4. HydrateAll - 행별 오류 수집
; ------------------------------------------------------------------------------

CaseHydrateAllCollectsErrors() {
    table := CsvStore.ParseTable("seq`tlevel1`tlevel2`n1`tRequest A`tItem A`n1`t`tItem B`n1`tKAM`tItem C", "`t")
    ; 2번째 데이터 행은 level1 이 비어 있다 -> CsvStore 가 빈 값으로 넘기고 Hydrate 가 거부
    result := RowMapper.HydrateAll(MenuRow, table)
    T.Equal(result.Rows.Length, 2, "정상 행만 통과해야 합니다")
    T.Equal(result.Errors.Length, 1, "오류 행을 수집해야 합니다")
    T.Contains(result.Errors[1], "level1")
}
T.Case("HydrateAll 은 정상 행과 오류를 함께 돌려준다", "F-024", CaseHydrateAllCollectsErrors)

; ------------------------------------------------------------------------------
; 5. 참/거짓 해석
; ------------------------------------------------------------------------------

T.Case("enabled: 1 / Y / yes / true 는 참", "F-025", (*) => (
    T.True(ModelUtil.ParseBool("1")),
    T.True(ModelUtil.ParseBool("Y")),
    T.True(ModelUtil.ParseBool("yes")),
    T.True(ModelUtil.ParseBool("TRUE"))
))

T.Case("enabled: 0 / N / no / false 는 거짓", "F-025", (*) => (
    T.False(ModelUtil.ParseBool("0")),
    T.False(ModelUtil.ParseBool("n")),
    T.False(ModelUtil.ParseBool("No")),
    T.False(ModelUtil.ParseBool("false"))
))

T.Case("enabled: 빈 값은 호출자 기본값", "F-025", (*) => (
    T.True(ModelUtil.ParseBool("", true)),
    T.False(ModelUtil.ParseBool("   ", false))
))

; ★ 받는 사람 · 참조 칸 나누기 - 규칙은 이것 하나다 (엔진 · 설정 창이 같이 쓴다)
T.Case("칸 안 항목을 세미콜론으로 나눈다", "F-018",
    (*) => T.ArrayEqual(ModelUtil.SplitTokens("Common_1;Team_A;EmailTo1"),
        ["Common_1", "Team_A", "EmailTo1"]))

T.Case("손으로 쓴 쉼표도 받아준다", "F-018",
    (*) => T.ArrayEqual(ModelUtil.SplitTokens("A, B ,C;D"), ["A", "B", "C", "D"]))

T.Case("빈 항목과 공백 · 탭 · 줄바꿈은 버린다", "F-018",
    (*) => T.ArrayEqual(ModelUtil.SplitTokens("A;;  `t;B;`r`n"), ["A", "B"]))

T.Case("빈 칸은 빈 배열", "F-018",
    (*) => T.Equal(ModelUtil.SplitTokens("   ").Length, 0))

; ★ 짝짓기 키는 칸 값에 무슨 글자가 있어도 다른 칸 조합과 겹치지 않는다
T.Case("★ KeyOf 는 칸 경계를 값에 기대지 않는다", "F-018", (*) => (
    T.NotEqual(ModelUtil.KeyOf("1", "A||B", "C"), ModelUtil.KeyOf("1", "A", "B||C")),
    T.NotEqual(ModelUtil.KeyOf("A" . Chr(30) . "B", "C"), ModelUtil.KeyOf("A", "B" . Chr(30) . "C")),
    T.NotEqual(ModelUtil.KeyOf("A", ""), ModelUtil.KeyOf("A")),
    T.Equal(ModelUtil.KeyOf("1", "A"), ModelUtil.KeyOf("1", "A")),
    T.Equal(SubStr(ModelUtil.KeyOf("x" . Chr(31) . "2"), -1), "|", "키가 | 로 끝나지 않습니다")
))

T.Case("enabled: 알 수 없는 값은 거부한다", "F-025",
    (*) => T.Throws(() => ModelUtil.ParseBool("maybe"), "참/거짓 값이 아닙니다"))

CaseEnabledOnRow() {
    T.False(RowMapper.Hydrate(MenuRow, MakeRow("seq", "1", "level1", "A", "enabled", "0")).IsEnabled)
    T.True(RowMapper.Hydrate(MenuRow, MakeRow("seq", "1", "level1", "A", "enabled", "Y")).IsEnabled)
}
T.Case("행의 IsEnabled 가 enabled 열을 따른다", "F-025", CaseEnabledOnRow)

; ------------------------------------------------------------------------------
; 6. MenuRow 계산 프로퍼티
; ------------------------------------------------------------------------------

CaseGroupSeparator() {
    row := RowMapper.Hydrate(MenuRow, MakeRow("seq", "1", "level1", "[sep]"))
    T.True(row.IsGroupSeparator)
    T.False(row.IsItemSeparator)
    T.True(row.IsSeparator)
    T.False(row.IsActionable)
}
T.Case("1단 구분선: level1 이 [sep]", "F-026", CaseGroupSeparator)

CaseItemSeparator() {
    row := RowMapper.Hydrate(MenuRow, MakeRow("seq", "1", "level1", "Request A", "level2", "[sep]"))
    T.False(row.IsGroupSeparator)
    T.True(row.IsItemSeparator)
    T.True(row.IsSeparator)
    T.False(row.IsActionable)
}
T.Case("2단 구분선: level2 가 [sep]", "F-026", CaseItemSeparator)

CaseActionableRow() {
    row := RowMapper.Hydrate(MenuRow, MakeRow("seq", "1", "level1", "Request A", "level2", "Item A"))
    T.True(row.IsActionable)
    T.True(row.IsForward, "action 이 비어 있으면 전달이어야 합니다")
    T.Equal(row.SeqNumber, 1)
}
T.Case("일반 항목은 실행 가능하고 기본은 전달이다", "F-026", CaseActionableRow)

; ★ DEC-10: 행이 자기 동작과 본문을 적는다. 단계에서 물려받지 않는다.
CaseRowOwnsItsAction() {
    paste := RowMapper.Hydrate(MenuRow, MakeRow("seq", "1", "level1", "Tools",
        "level2", "Insert Body 2", "action", "PasteSnippet", "body_id", "BODY2"))
    T.Equal(paste.ActionName, "pastesnippet", "대소문자를 다듬어 돌려줘야 합니다")
    T.False(paste.IsForward)
    T.Equal(paste.BodyId, "BODY2",
        "★ 1번 누름에 있어도 이 행의 본문은 BODY2 여야 합니다. 단계를 따라가면 버튼 이름과 동작이 달라집니다")
    T.True(paste.HasBody)

    url := RowMapper.Hydrate(MenuRow, MakeRow("seq", "2", "level1", "Tools",
        "level2", "Portal", "action", "openurl", "target", "https://example.com"))
    T.Equal(url.Target, "https://example.com")
    T.False(url.HasBody, "URL 열기 행은 본문을 쓰지 않습니다")
}
T.Case("★ 행이 자기 동작과 본문을 적는다", "F-026", CaseRowOwnsItsAction)

CaseRowBodyNone() {
    none := RowMapper.Hydrate(MenuRow, MakeRow("seq", "3", "level1", "A", "level2", "B",
        "to_groups", "G", "body_id", "NONE"))
    T.False(none.HasBody, "NONE 은 본문을 붙이지 않는다는 뜻입니다")
    blank := RowMapper.Hydrate(MenuRow, MakeRow("seq", "3", "level1", "A", "level2", "B", "to_groups", "G"))
    T.False(blank.HasBody, "빈 칸도 본문 없음입니다")
}
T.Case("body_id 가 NONE 이거나 비면 본문을 붙이지 않는다", "F-027", CaseRowBodyNone)

; ------------------------------------------------------------------------------
; 7. ApprovalLevel
; ------------------------------------------------------------------------------

CaseLevelIsNameOnly() {
    lv := RowMapper.Hydrate(ApprovalLevel, MakeRow("seq", "3", "level_name", "Recipients only"))
    T.Equal(lv.SeqNumber, 3)
    T.Equal(lv.Name, "Recipients only")
    ; ★ 단계는 규칙을 담지 않는다 (DEC-10). 규칙 열은 스키마에 없어야 한다.
    T.ArrayEqual(RowMapper.AllColumns(ApprovalLevel), ["seq", "level_name", "enabled"],
        "단계 표가 수신자나 본문을 다시 들고 있습니다")
}
T.Case("★ 단계 표는 이름만 담는다", "F-027", CaseLevelIsNameOnly)


CaseSeqMustBePositiveInteger() {
    T.Equal(RowMapper.Hydrate(ApprovalLevel, MakeRow("seq", "0", "level_name", "x")).SeqNumber, 0)
    T.Equal(RowMapper.Hydrate(ApprovalLevel, MakeRow("seq", "abc", "level_name", "x")).SeqNumber, 0)
    T.Equal(RowMapper.Hydrate(ApprovalLevel, MakeRow("seq", "2", "level_name", "x")).SeqNumber, 2)
}
T.Case("seq 는 1 이상 정수만 유효하다", "F-027", CaseSeqMustBePositiveInteger)

; ------------------------------------------------------------------------------
; 8. RecipientEntry
; ------------------------------------------------------------------------------

CaseEmailValidation() {
    ok := RowMapper.Hydrate(RecipientEntry, MakeRow("group_id", "G", "email", "a.b@corp.example"))
    T.True(ok.IsValidEmail)
    bad := RowMapper.Hydrate(RecipientEntry, MakeRow("group_id", "G", "email", "not-an-email"))
    T.False(bad.IsValidEmail)
}
T.Case("이메일 형식을 검사한다", "F-028", CaseEmailValidation)

CaseEmailRejectsSeparators() {
    ; 한 셀에 두 주소를 넣으면 유효하지 않아야 한다 (1행 1이메일 규칙)
    two := RowMapper.Hydrate(RecipientEntry, MakeRow("group_id", "G", "email", "a@example.com" . ";b@example.org"))
    T.False(two.IsValidEmail, "한 셀에 두 주소가 들어간 것을 통과시켰습니다")
}
T.Case("한 셀에 두 주소를 넣으면 유효하지 않다", "F-028", CaseEmailRejectsSeparators)

; ------------------------------------------------------------------------------
; 9. BodyTemplate 경로 안전성
; ------------------------------------------------------------------------------

SafePath(fileName) {
    return RowMapper.Hydrate(BodyTemplate, MakeRow("body_id", "B", "file_name", fileName)).IsSafeRelativePath
}

T.Case("정상 상대 경로를 허용한다", "F-029",
    (*) => T.True(SafePath("body1.html")))

T.Case("상위 경로 이탈을 거부한다", "F-029",
    (*) => T.False(SafePath("..\\..\\windows\\system32\\x.html")))

T.Case("절대 경로를 거부한다", "F-029",
    (*) => T.False(SafePath("\\bodies\\x.html")))

T.Case("드라이브 지정을 거부한다", "F-029",
    (*) => T.False(SafePath("C:\\x.html")))

T.Case("UNC 경로를 거부한다", "F-029",
    (*) => T.False(SafePath("\\\\server\\share\\x.html")))

; ------------------------------------------------------------------------------
; 10. ValidationResult
; ------------------------------------------------------------------------------

CaseValidationResult() {
    v := ValidationResult()
    T.True(v.IsValid)
    v.AddWarning("menus_current.tsv 3행", "참조선이 비어 있습니다")
    T.True(v.IsValid, "경고는 유효성을 깨지 않습니다")
    v.AddError("menus_current.tsv 4행", "그룹을 찾을 수 없습니다", "오타를 고쳐주세요")
    T.False(v.IsValid)
    T.Contains(v.Report(), "오류: [menus_current.tsv 4행]")
    T.Contains(v.Report(), "오타를 고쳐주세요")
}
T.Case("ValidationResult 가 오류와 경고를 구분한다", "F-030", CaseValidationResult)

CaseValidationMerge() {
    a := ValidationResult()
    a.AddError("x", "1")
    b := ValidationResult()
    b.AddError("y", "2")
    b.AddWarning("z", "3")
    a.Merge(b)
    T.Equal(a.Errors.Length, 2)
    T.Equal(a.Warnings.Length, 1)
}
T.Case("ValidationResult 를 합칠 수 있다", "F-030", CaseValidationMerge)

; ------------------------------------------------------------------------------
; 11. ComposeDraft
; ------------------------------------------------------------------------------

CaseComposeDraft() {
    d := ComposeDraft()
    T.False(d.IsSendable, "To 가 비면 실행할 수 없습니다")
    T.False(d.HasBody)
    d.To := ["a@corp.example"]
    d.HtmlBody := "<p>x</p>"
    T.True(d.IsSendable)
    T.True(d.HasBody)
}
T.Case("ComposeDraft 상태 판단", "F-031", CaseComposeDraft)

; ------------------------------------------------------------------------------
; 12. 통합 — 실제 스키마 예시 파일을 끝까지 변환
; ------------------------------------------------------------------------------

CaseIntegrationLevels() {
    table := CsvStore.ReadTable(SchemaDir . "\menuLevel_current.tsv")
    r := RowMapper.HydrateAll(ApprovalLevel, table)
    T.Equal(r.Errors.Length, 0, "예시 menuLevel_current.tsv 에 오류가 있습니다: " . T.Join(r.Errors, " / "))
    T.Equal(r.Rows.Length, 3)
    T.Equal(r.Rows[1].SeqNumber, 1)
    T.Equal(r.Rows[3].SeqNumber, 3)
}
T.Case("예시 menuLevel_current.tsv 를 끝까지 변환한다", "F-032", CaseIntegrationLevels)

CaseIntegrationMenus() {
    table := CsvStore.ReadTable(SchemaDir . "\menus_current.tsv")
    r := RowMapper.HydrateAll(MenuRow, table)
    T.Equal(r.Errors.Length, 0, "예시 menus_current.tsv 에 오류가 있습니다: " . T.Join(r.Errors, " / "))

    actionable := 0
    separators := 0
    bySeq := Map()
    nonForward := 0
    for row in r.Rows {
        bySeq[String(row.Seq)] := true
        if row.IsSeparator
            separators++
        else if row.IsActionable
            actionable++
        if (row.IsActionable && !row.IsForward)
            nonForward++
    }
    T.Equal(bySeq.Count, 3, "예시는 누름 횟수 3개를 다 담아야 합니다")
    T.Equal(actionable, 84, "실행 가능한 행은 (25 담당자 + 3 도구) x 3단계 = 84개입니다")
    T.Equal(separators, 6, "구분선은 단계마다 2개씩 = 6개입니다")
    T.Equal(nonForward, 9, "전달이 아닌 행은 단계마다 3개씩 = 9개입니다")
}
T.Case("예시 menus_current.tsv 를 끝까지 변환한다", "F-032", CaseIntegrationMenus)

CaseIntegrationGroups() {
    table := CsvStore.ReadTable(SchemaDir . "\emailGroup_current.tsv")
    r := RowMapper.HydrateAll(RecipientEntry, table)
    T.Equal(r.Errors.Length, 0, "예시 emailGroup_current.tsv 에 오류가 있습니다: " . T.Join(r.Errors, " / "))
    for row in r.Rows
        T.True(row.IsValidEmail, "유효하지 않은 이메일: " . row.Email)
}
T.Case("예시 emailGroup_current.tsv 의 모든 이메일이 유효하다", "F-032", CaseIntegrationGroups)

CaseIntegrationBodies() {
    table := CsvStore.ReadTable(SchemaDir . "\bodies_current.tsv")
    r := RowMapper.HydrateAll(BodyTemplate, table)
    T.Equal(r.Errors.Length, 0)
    for row in r.Rows
        T.True(row.IsSafeRelativePath, "안전하지 않은 경로: " . row.FileName)
}
T.Case("예시 bodies_current.tsv 의 모든 경로가 안전하다", "F-032", CaseIntegrationBodies)

; 참조 무결성: menus_current.tsv 와 menuLevel_current.tsv 가 가리키는 그룹이 emailGroup_current.tsv 에 모두 있는가
CaseIntegrationReferences() {
    groupsTable := CsvStore.ReadTable(SchemaDir . "\emailGroup_current.tsv")
    known := Map()
    known.CaseSense := "Off"
    for row in RowMapper.HydrateAll(RecipientEntry, groupsTable).Rows
        known[row.GroupId] := true

    missing := []
    CollectTokens(cell, into) {
        for tok in ModelUtil.SplitTokens(cell) {
            if (ModelUtil.IsBareEmail(tok))
                continue
            if !known.Has(tok)
                into.Push(tok)
        }
    }

    ; DEC-10: 그룹을 가리키는 칸은 메뉴 행에만 있다. 단계 표는 이름만 담는다.
    for row in RowMapper.HydrateAll(MenuRow, CsvStore.ReadTable(SchemaDir . "\menus_current.tsv")).Rows {
        CollectTokens(row.ToGroups, missing)
        CollectTokens(row.CcGroups, missing)
    }

    T.Equal(missing.Length, 0, "emailGroup_current.tsv 에 없는 그룹을 참조합니다: " . T.Join(missing, " / "))
}
T.Case("예시 파일의 그룹 참조가 모두 해석된다", "F-032", CaseIntegrationReferences)


; ==============================================================================
; BodyTemplate.PathCandidates - 본문 파일 자리 계산 (F-033)
;
; 이 한 곳이 정답이 되어야 한다. 예전에는 엔진(BodyLoader)과 설정 창이 각자
; 규칙을 들고 있었고, 설정 창 쪽만 "\bodies\" 를 박아 두어 어긋나 있었다.
; ==============================================================================

CasePathCandidatesGivesBothLayouts() {
    got := BodyTemplate.PathCandidates("C:\data", "approval.html")
    T.Equal(got.Length, 2, "자리가 두 개여야 합니다 (설정 폴더 기준 · bodies 기준)")
    T.Equal(got[1], "C:\data\approval.html")
    T.Equal(got[2], "C:\data\bodies\approval.html")
}
T.Case("설정 폴더 기준과 bodies 기준 두 자리를 준다", "F-033", CasePathCandidatesGivesBothLayouts)

CasePathCandidatesNormalizesSlashes() {
    ; ★ 옛 bodies.csv 가 주는 이름이 이 모양이다. 섞인 채로 두면 오류 문구가
    ;   "...\UserSetting\bodies\templates/emailBody01.html" 처럼 읽기 어려워지고,
    ;   경로를 글자로 비교하는 검사가 헛걸음한다.
    got := BodyTemplate.PathCandidates("C:\data", "templates/emailBody01.html")
    T.Equal(got[1], "C:\data\templates\emailBody01.html")
    T.Equal(got[2], "C:\data\bodies\templates\emailBody01.html")
    T.False(InStr(got[1], "/") > 0, "앞쪽 자리에 / 가 남아 있습니다")
    T.False(InStr(got[2], "/") > 0, "뒤쪽 자리에 / 가 남아 있습니다")
}
T.Case("★ / 를 \ 로 맞춰 준다", "F-033", CasePathCandidatesNormalizesSlashes)

; ★ Windows 가 같은 파일로 여는 이름은 같은 글자가 된다 (진짜 Windows 규칙과 대조)
CasePathCandidatesMatchesWindows() {
    for one in [".\body1.html", "./body1.html", "sub\.\a.html", "sub\\a.html", "body1.html.", "body1.html ", "sub.\a.html", "templates/x.html", ".\ Report.html"] {
        got := BodyTemplate.PathCandidates("C:\data", one)
        T.Equal(got.Length, 2, one)
        buf := Buffer(1040, 0)
        DllCall("GetFullPathNameW", "Str", "C:\data\" . one, "UInt", 520, "Ptr", buf, "Ptr", 0, "UInt")
        T.True(got[1] == StrGet(buf, "UTF-16"), "★ " . one . " -> " . got[1] . " / Windows: " . StrGet(buf, "UTF-16"))
    }
    T.Equal(BodyTemplate.PathCandidates("C:\data", ".").Length, 0)
    T.Equal(BodyTemplate.PathCandidates("C:\data", ".\").Length, 0)
}
T.Case("★ 같은 파일을 가리키는 이름은 같은 자리가 된다", "F-033", CasePathCandidatesMatchesWindows)

; 같은 파일인지 보는 열쇠는 Windows 파일 이름 비교(CompareStringOrdinal, 대소문자 무시)와 같다
CasePathKeyMatchesWindows() {
    for one in [["łódź.html", "ŁÓDŹ.HTML"], ["Ä.html", "ä.html"], ["Straße.html", "STRASSE.html"], ["a.html", "A.HTML"], [Chr(0x10428) . ".html", Chr(0x10400) . ".html"], ["a.html", "b.html"], ["é.html", "e.html"]] {
        windows := (DllCall("CompareStringOrdinal", "Str", one[1], "Int", -1, "Str", one[2], "Int", -1, "Int", 1) = 2)
        T.Equal(BodyTemplate.PathKey(one[1]) == BodyTemplate.PathKey(one[2]), windows, "★ " . one[1] . " / " . one[2])
    }
    T.Equal(BodyTemplate.PathKey(".\bodies/x.html"), BodyTemplate.PathKey("bodies\X.html"))
    ; 앞 공백이 있는 이름은 다른 파일이다. 칸에 적힌 글자의 앞 공백은 뺀다.
    T.False(BodyTemplate.PathKey(" a.html") == BodyTemplate.PathKey("a.html"), "★ 앞 공백이 있는 다른 파일을 같은 파일로 봅니다")
    T.Equal(BodyTemplate.PathCandidates("C:\data", "  a.html ")[1], "C:\data\a.html")
    T.Equal(BodyTemplate.PathCandidates("C:\data", ".\ a.html")[1], "C:\data\ a.html")
}
T.Case("★ 같은 파일인지 보는 열쇠는 Windows 와 같다 (Ł = ł, ß ≠ ss)", "F-033", CasePathKeyMatchesWindows)

CasePathCandidatesTolerantOfSeparators() {
    ; 폴더 끝의 구분자는 정리한다 (구분자가 겹치면 안 된다)
    got := BodyTemplate.PathCandidates("C:\data\", "approval.html")
    T.Equal(got[1], "C:\data\approval.html")

    ; ★ 반면 **이름 앞의** 구분자는 절대경로라 거부한다 (F-034).
    ;   예전에는 조용히 떼고 붙였다.
    T.Equal(BodyTemplate.PathCandidates("C:\data", "/approval.html").Length, 0,
        "앞에 / 가 붙은 이름을 받아들였습니다")
}
T.Case("폴더 끝 구분자는 정리하고, 이름 앞 구분자는 거부한다", "F-033", CasePathCandidatesTolerantOfSeparators)

CasePathCandidatesEmptyWhenNothingToJoin() {
    T.Equal(BodyTemplate.PathCandidates("", "approval.html").Length, 0)
    T.Equal(BodyTemplate.PathCandidates("C:\data", "").Length, 0)
    T.Equal(BodyTemplate.PathCandidates("C:\data", "   ").Length, 0)
}
T.Case("설정 폴더나 이름이 비면 자리가 없다", "F-033", CasePathCandidatesEmptyWhenNothingToJoin)


; ------------------------------------------------------------------------------
; AppPaths.NewTables 와 Models 의 TableName 이 같은가 (APP-05)
;
; ★ AppPaths 는 L0 라 Models 를 모른다. 그래서 표 이름을 직접 적어 두었다.
;   한쪽만 바뀌면 "치워도 되는 파일" 판단이 어긋나고, 읽히는 파일을 치울 수 있다.
;   여기가 그 둘을 잇는 유일한 자리다.
; ------------------------------------------------------------------------------

CaseTableNamesAgreeAcrossLayers() {
    want := []
    for cls in [ApprovalLevel, MenuRow, RecipientEntry, BodyTemplate]
        want.Push(cls.TableName)

    got := AppPaths.NewTables
    T.Equal(got.Length, want.Length,
        "★ 표 개수가 다릅니다. AppPaths " . got.Length . " / Models " . want.Length)

    for name in want {
        one := name
        found := false
        for g in got {
            if (StrCompare(g, one, false) = 0)
                found := true
        }
        T.True(found,
            "★ AppPaths.NewTables 에 " . one . " 이 없습니다."
            . " 표 이름을 바꾸셨으면 두 곳을 같이 고쳐야 합니다")
    }
}
T.Case("★ 표 이름이 두 계층에서 일치한다", "APP-05", CaseTableNamesAgreeAcrossLayers)


; ------------------------------------------------------------------------------
; 본문 파일 경로가 설정 폴더를 벗어날 수 있는가 (F-034)
;
; ★ 실제로 뚫려 있던 길: bodies 표의 file_name 에 ..\..\x.html 을 적어 두면
;   PathCandidates 가 그대로 이어 붙였고, 설정 화면의 [HTML 직접 수정] ·
;   [클립보드에서 본문 가져오기] 가 그 경로에 파일을 썼다. enabled=0 으로 두면
;   검증도 지나갔다. 읽기 쪽은 ShellRunner 가 막고 있었는데 쓰기 쪽은 아니었다.
; ------------------------------------------------------------------------------

CasePathCandidatesRefusesEscape() {
    for bad in ["..\..\evil.html", "..\x.html", "\server\share\x.html"
        , "C:\Windows\x.html", "/etc/passwd", "sub\..\..\x.html"] {
        one := bad
        T.Equal(BodyTemplate.PathCandidates("C:\data", one).Length, 0,
            "★ 설정 폴더를 벗어나는 이름을 받아들였습니다: " . one)
    }
}
T.Case("★ 폴더를 벗어나는 본문 이름은 자리를 주지 않는다", "F-034",
    CasePathCandidatesRefusesEscape)

CasePathCandidatesStillAllowsNormalNames() {
    for good in ["BODY1.html", "templates/emailBody01.html", "sub\deep\x.html"] {
        one := good
        T.Equal(BodyTemplate.PathCandidates("C:\data", one).Length, 2,
            "멀쩡한 이름을 거부했습니다: " . one)
    }
}
T.Case("평범한 이름은 그대로 받는다", "F-034", CasePathCandidatesStillAllowsNormalNames)

CaseSafetyRuleLivesInOnePlace() {
    ; 속성과 static 이 같은 답을 내야 한다. 두 벌로 갈라지면 또 어긋난다.
    ; 빈 이름은 Hydrate 가 body_id 로 채우므로 (F-035) 여기서는 다루지 않는다
    for name in ["..\x.html", "BODY1.html", "C:\x.html", "/x.html"] {
        one := name
        b := RowMapper.Hydrate(BodyTemplate,
            MakeRow("body_id", "BODY1", "file_name", one))
        T.Equal(b.IsSafeRelativePath, BodyTemplate.IsSafeRelative(one),
            "★ 속성과 static 의 답이 다릅니다: " . one)
    }
}
T.Case("★ 안전 규칙이 한 곳에만 있다", "F-034", CaseSafetyRuleLivesInOnePlace)

; 파일이 될 수 없는 이름. "*.html" 은 FileExist 가 "있다" 고 답해 없는 본문이 있는 것처럼 보였다 (8묶음 네온 1라운드).
CaseNamesThatAreNotFiles() {
    for name in ["*.html", "body?.html", "bodies\*.html", "a<b.html", "a|b.html", 'a"b.html', "con.html", "bodies\NUL.html", "sub\com1\x.html", "aux"]
        T.False(BodyTemplate.IsSafeRelative(name), "★ " . name)
    for name in ["console.html", "bodies\null.html", "com10.html", "my con.html", "a.con.html"]
        T.True(BodyTemplate.IsSafeRelative(name), "멀쩡한 이름을 거절했습니다: " . name)
}
T.Case("★ 와일드카드 · 장치 이름은 본문 파일이 될 수 없다", "F-034", CaseNamesThatAreNotFiles)

; ------------------------------------------------------------------------------
; file_name 을 비워 두면 body_id 의 소문자 + ".html" (F-035)
; ------------------------------------------------------------------------------

CaseBlankFileNameDefaultsFromBodyId() {
    for blank in ["", "   "] {
        b := RowMapper.Hydrate(BodyTemplate, MakeRow("body_id", "BODY3", "file_name", blank))
        T.Equal(b.FileName, "body3.html", "★ 비운 file_name 이 body_id 로 채워지지 않았습니다")
        T.True(b.IsSafeRelativePath, "채운 이름이 안전하지 않다고 나옵니다")
    }
    ; 적어 둔 이름은 그대로 둔다
    given := RowMapper.Hydrate(BodyTemplate, MakeRow("body_id", "BODY3", "file_name", "team\x.html"))
    T.Equal(given.FileName, "team\x.html", "적어 둔 이름을 덮어썼습니다")
    ; 엔진 · 설정 창이 같이 쓰는 자리 계산이 채운 이름으로 나온다
    c := BodyTemplate.PathCandidates("C:\data", RowMapper.Hydrate(BodyTemplate
        , MakeRow("body_id", "Body3", "file_name", "")).FileName)
    T.Equal(c[1], "C:\data\body3.html")
    ; 열(머리글)은 여전히 꼭 있어야 한다 - 값만 비워 둘 수 있다
    T.True(HasValue(RowMapper.RequiredColumns(BodyTemplate), "file_name"))
}
T.Case("★ file_name 을 비우면 body_id 소문자 + .html 이다", "F-035", CaseBlankFileNameDefaultsFromBodyId)

CaseDefaultFileNameRefusesUnsafeIds() {
    for id in ["A/B", "A\B", "A:B", "A*B", "A?B", "A<B", "A|B", "..", "a..b", ".hidden", "trail.", "NUL", "con", "Com1"] {
        T.Equal(BodyTemplate.DefaultFileName(id), "", "★ 파일 이름으로 못 쓰는 ID 를 통과시켰습니다: " . id)
        b := RowMapper.Hydrate(BodyTemplate, MakeRow("body_id", id, "file_name", ""))
        T.False(b.IsSafeRelativePath, "★ 이름을 만들 수 없는데 안전하다고 나옵니다: " . id)
    }
    T.Equal(BodyTemplate.DefaultFileName("공지_1"), "공지_1.html")
    T.Equal(BodyTemplate.DefaultFileName(""), "")
}
T.Case("★ 파일 이름으로 못 쓰는 body_id 는 이름을 만들지 않는다", "F-035", CaseDefaultFileNameRefusesUnsafeIds)

CaseDefaultFileNameRefusesReservedStems() {
    ; 첫 점 앞이 예약 이름이면 확장자가 붙어도 장치 이름이다. 위첨자 숫자도 같다.
    bad := ["NUL.foo", "con.txt", "Aux.a.b", "COM1.x", "lpt9.html", "NUL ", "COM" . Chr(0xB9), "LPT" . Chr(0xB2)
        , "com" . Chr(0xB3), "COM" . Chr(0xB9) . ".txt", "COM0", "LPT0"]
    for id in bad
        T.Equal(BodyTemplate.DefaultFileName(id), "", "★ 예약 이름을 통과시켰습니다: " . id)
    ; 예약어를 일부로 품었을 뿐인 이름은 쓸 수 있다
    T.Equal(BodyTemplate.DefaultFileName("CONSOLE"), "console.html")
    T.Equal(BodyTemplate.DefaultFileName("COM10"), "com10.html")
    T.Equal(BodyTemplate.DefaultFileName("NULL.a"), "null.a.html")
}
T.Case("★ 예약 장치 이름(첫 점 앞 · 위첨자 숫자)은 이름을 만들지 않는다", "F-035", CaseDefaultFileNameRefusesReservedStems)

HasValue(arr, v) {
    for item in arr {
        if (item = v)
            return true
    }
    return false
}

; 보이지 않는 글자는 유니코드 종류로 본다. 이모지를 잇는 글자는 뺀다.
CaseHiddenCharsByKind() {
    for code in [0x09, 0x0A, 0xA0, 0xAD, 0x034F, 0x061C, 0x115F, 0x180E, 0x3164, 0xFE00, 0xFE0E, 0xFE0F, 0xFFA0, 0xFFF0, 0x1BCA0, 0x1D173, 0xE0000, 0xE0002, 0xE0080, 0xE0100, 0xE0FFF, 0x200B, 0x200C, 0x200D, 0x200E, 0x200F, 0x202E, 0x202F, 0x2028, 0x2060, 0x2066, 0x2069, 0x3000, 0xFEFF] {
        T.True(ModelUtil.HasHidden("Finance" . Chr(code)), "★ 못 봅니다: " . Format("U+{:04X}", code))
        T.Equal(ModelUtil.ShowHidden("a" . Chr(code) . "b"), "a" . (code = 0x0A ? Chr(0x23CE) : Format("[U+{:04X}]", code)) . "b", Format("U+{:04X}", code))
    }
    for ok in ["결재 요청", "Zażółć (1) & [x]", Chr(0x1F468) . Chr(0x200D) . Chr(0x1F469), Chr(0x2764) . Chr(0xFE0F) . Chr(0x200D) . Chr(0x1F525)
        , "1" . Chr(0xFE0F) . Chr(0x20E3), "#" . Chr(0xFE0F) . Chr(0x20E3) . " 공지", Chr(0x2709) . Chr(0xFE0F) . " 메일", Chr(0x1F441) . Chr(0xFE0F) . Chr(0x200D) . Chr(0x1F5E8) . Chr(0xFE0F)
        , Chr(0x1F3F4) . Chr(0xE0067) . Chr(0xE0062) . Chr(0xE007F), ""]
        T.False(ModelUtil.HasHidden(ok), "멀쩡한 글자를 막습니다: " . ok)
    ; 이모지를 잇는 글자도 이모지 사이가 아니면 숨은 글자다 (한글 · 폴란드 글자 사이)
    for bad in ["anna@ksi" . Chr(0x200D) . "ęgowość.pl", "재" . Chr(0x200D) . "무", Chr(0x1F468) . Chr(0x200D) . "무", "ann" . Chr(0xFE0F) . Chr(0x20E3) . "@corp.internal", "재무" . Chr(0xE0067)]
        T.True(ModelUtil.HasHidden(bad), "★ 이모지가 아닌 자리의 연결 글자를 지나칩니다: " . ModelUtil.ShowHidden(bad))
}
T.Case("★ 보이지 않는 글자를 종류로 알아본다", "F-033", CaseHiddenCharsByKind)

; ★ 표시가 다른 두 글은 다르게 보인다 - 직접 적은 ⏎ 와 "[U+…]" 도 보이지 않는 글자의 표시와 겹치지 않는다 (2묶음 솔 27라운드)
CaseShowHiddenIsUnambiguous() {
    pairs := [["Ops" . Chr(0x200B), "Ops[U+200B]"], ["a`nb", "a" . Chr(0x23CE) . "b"], ["a`r`nb", "a`nb" . Chr(0x200B)]
        , ["x" . Chr(0x200B), "x" . Chr(0x200C)]]
    for p in pairs
        T.True(ModelUtil.ShowHidden(p[1]) !== ModelUtil.ShowHidden(p[2]), "★ 다른 두 글이 똑같이 보입니다: " . ModelUtil.ShowHidden(p[1]))
    T.Equal(ModelUtil.ShowHidden("Ops" . Chr(0x200B)), "Ops[U+200B]")
    T.Equal(ModelUtil.ShowHidden("a`r`nb"), "a" . Chr(0x23CE) . "b", "줄바꿈 하나는 ⏎ 하나다")
    T.Equal(ModelUtil.ShowHidden("[x] Zażółć"), "[x] Zażółć", "보통 글자는 그대로 둔다")
}
T.Case("★ 보이지 않는 글자 표시는 겹치지 않는다", "F-033", CaseShowHiddenIsUnambiguous)


CaseBodyRejectsSettingsFiles() {
    for name in ["menus_current.tsv", ".\settings.INI.", "AppSetting.xlsx", ".ot-state\commit\a.html", "presets/_snapshots/x/a.html"]
        T.Equal(BodyTemplate.PathCandidates("C:\data", name).Length, 0, name)
    T.Equal(BodyTemplate.PathCandidates("C:\data", "templates/old.htm").Length, 2)
}
T.Case("설정과 백업 파일을 본문으로 쓰지 않는다", "F-034", CaseBodyRejectsSettingsFiles)

ExitApp T.Summary()
