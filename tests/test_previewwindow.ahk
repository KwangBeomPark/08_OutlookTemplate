#Requires AutoHotkey v2.0

; ==============================================================================
; test_previewwindow.ahk - ui/PreviewWindow.ahk 검증
;
; ★ 이 테스트는 창을 띄우지 않는다. Show() 를 부르지 않는다.
;   검증 대상은 순수 함수 BuildRows / BuildSummary / BuildCsv 다.
;   화면 배치·리사이즈·행 색칠은 사람이 실제로 열어 봐야 한다.
;
; 이 창의 목적: 사용자가 Outlook 없이 "어떤 메뉴를 누르면 누구에게 무엇이 가는지" 를
;   한눈에 확인하는 것. 지금 단계에서 가장 가치 있는 화면이다.
;
; 계약 정본: step3c2-ui 계약서 §5 (동작 계약 11~19)
; ==============================================================================

#Include TestHarness.ahk
#Include ..\src\infra\CsvStore.ahk
#Include ..\src\domain\Models.ahk
#Include ..\src\domain\Catalog.ahk
#Include ..\src\domain\ActionRegistry.ahk
#Include ..\src\ui\PreviewWindow.ahk
#Include fixtures\CatalogFixture.ahk

T.Init("PreviewWindow")

global PreviewSrc := A_ScriptDir . "\..\src\ui\PreviewWindow.ahk"

FindRow(rows, seq, level1, level2) {
    for r in rows {
        if (r.Seq = seq && r.Level1 = level1 && r.Level2 = level2)
            return r
    }
    return ""
}

HasText(arr, needle) {
    for e in arr {
        if (StrLower(e) = StrLower(needle))
            return true
    }
    return false
}

; ------------------------------------------------------------------------------
; 1. 조합 생성 (계약 11)
; ------------------------------------------------------------------------------

CaseBuildsEveryCombination() {
    cat := Fx.Standard()          ; 누름 횟수 3 x 실행 가능 행 3 = 9줄
    rows := PreviewWindow.BuildRows(cat)
    T.Equal(rows.Length, 9,
        "행 하나가 줄 하나다. 실행 가능한 행 전부가 나와야 합니다")
}
T.Case("실행 가능한 행마다 한 줄씩 만든다", "F-150", CaseBuildsEveryCombination)

CaseExcludesSeparators() {
    rows := PreviewWindow.BuildRows(Fx.Standard())
    for r in rows {
        T.NotEqual(r.Level1, "[sep]", "구분선이 표에 들어갔습니다")
        T.NotEqual(r.Level2, "[sep]", "구분선이 표에 들어갔습니다")
    }
}
T.Case("구분선은 표에서 제외된다", "F-150", CaseExcludesSeparators)

CaseEmptyCatalogGivesEmptyRows() {
    cat := Catalog([], [], [], [])
    rows := PreviewWindow.BuildRows(cat)
    T.Equal(rows.Length, 0, "빈 카탈로그인데 행이 생겼습니다")
}
T.Case("조합이 없으면 빈 배열이고 던지지 않는다", "F-150", CaseEmptyCatalogGivesEmptyRows)

; ------------------------------------------------------------------------------
; 2. ★ 펼쳐진 실제 주소를 보여주는가 (계약 12~13)
; ------------------------------------------------------------------------------

CaseShowsExpandedAddresses() {
    cat := Fx.Standard()
    rows := PreviewWindow.BuildRows(cat)
    r := FindRow(rows, "1", "Request A", "Item A")
    T.True(IsObject(r), "Request A Item A 의 1단계 행을 못 찾았습니다")

    ; 그룹 이름이 아니라 주소여야 한다
    T.True(HasText(r.ToList, "approver1@corp.example"), "To 가 펼쳐진 주소가 아닙니다")
    T.False(HasText(r.ToList, "EmailTo1"), "To 에 그룹 이름이 그대로 들어 있습니다")
    T.True(HasText(r.CcList, "member.a1@corp.example"), "Cc 가 펼쳐진 주소가 아닙니다")
}
T.Case("To 와 Cc 가 펼쳐진 실제 주소다", "F-151", CaseShowsExpandedAddresses)

; 미리보기와 실행이 같은 함수를 쓰는지 — 이게 "보이는 것이 들어가는 것" 의 근거다
CaseMatchesBuildComposeDraft() {
    cat := Fx.Standard()
    rows := PreviewWindow.BuildRows(cat)
    mismatches := 0
    for r in rows {
        mr := cat.FindMenuRow(r.Seq, r.Level1, r.Level2)
        d := cat.BuildComposeDraft(mr)
        if (r.ToList.Length != d.To.Length || r.CcList.Length != d.Cc.Length)
            mismatches++
        if (r.BodyId != d.BodyId)
            mismatches++
    }
    T.Equal(mismatches, 0,
        "미리보기가 실제 실행과 다른 결과를 보여줍니다. 같은 함수를 써야 합니다")
}
T.Case("미리보기가 실제 실행과 같은 결과다", "F-151", CaseMatchesBuildComposeDraft)

; ★ 이관 시나리오가 화면에서도 맞게 보이는가
CaseMigrationVisibleInPreview() {
    cat := Fx.Standard()
    rows := PreviewWindow.BuildRows(cat)

    req1 := FindRow(rows, "1", "Request A", "Item A")
    req2 := FindRow(rows, "2", "Request A", "Item A")

    T.True(HasText(req1.ToList, "approver1@corp.example"), "1단계 받는 사람이 Approver 1 이어야 합니다")
    T.False(HasText(req1.CcList, "approver1@corp.example"), "1단계에서 Approver 1 이 To 와 Cc 에 중복됐습니다")

    T.True(HasText(req2.ToList, "approver2@corp.example"), "2단계 받는 사람이 Approver 2 여야 합니다")
    T.True(HasText(req2.CcList, "approver1@corp.example"), "2단계에서 Approver 1 이 참조에 없습니다")
}
T.Case("단계에 따라 수신자가 바뀌는 것이 화면에 드러난다", "F-151", CaseMigrationVisibleInPreview)

; ------------------------------------------------------------------------------
; 3. 본문 표시 (계약 16)
; ------------------------------------------------------------------------------

CaseBodyNameShown() {
    rows := PreviewWindow.BuildRows(Fx.Standard())
    r := FindRow(rows, "1", "Request A", "Item A")
    T.Equal(r.BodyId, "BODY1")
    T.Contains(r.BodyName, "Body 1", "본문 표시 이름이 안 나옵니다: " . r.BodyName)
}
T.Case("본문 표시 이름을 보여준다", "F-152", CaseBodyNameShown)

CaseNoneBodyLabelled() {
    rows := PreviewWindow.BuildRows(Fx.Standard())
    r := FindRow(rows, "3", "Request A", "Item A")      ; 3단계는 body_id = NONE
    T.Contains(r.BodyName, "본문 없음", "NONE 을 사람이 읽을 말로 보여주지 않습니다: " . r.BodyName)
}
T.Case("본문이 NONE 이면 (본문 없음) 으로 보여준다", "F-152", CaseNoneBodyLabelled)

; ------------------------------------------------------------------------------
; 4. ★ 확인이 필요한 행을 드러내는가 (계약 14~15)
; ------------------------------------------------------------------------------

CaseNormalRowHasNoIssue() {
    rows := PreviewWindow.BuildRows(Fx.Standard())
    r := FindRow(rows, "1", "Request A", "Item A")
    T.False(r.HasIssue, "정상 행에 확인 필요 표시가 붙었습니다: " . r.Flags)
}
T.Case("정상 행에는 확인 표시가 없다", "F-153", CaseNormalRowHasNoIssue)

; DEC-10 이후 "예외" 개념이 없다. 같은 단계의 두 행이 다른 수신자를 가져도
; 그것은 정상이고, 표는 그걸 그대로 보여주면 된다. 확인 표시를 붙일 일이 아니다.
CaseDifferentRecipientsAreNotIssues() {
    cat := Catalog([Fx.Level("1", "L")], [
        Fx.Item("1", "G", "Plain", "EmailTo1"),
        Fx.Item("1", "G", "To someone else", "OTHER")
    ], [
        Fx.Rcpt("EmailTo1", "approver1@corp.example"),
        Fx.Rcpt("OTHER", "other@corp.example")
    ], [])
    rows := PreviewWindow.BuildRows(cat)
    for r in rows {
        T.False(r.HasIssue,
            "행마다 수신자가 다른 것을 문제로 표시했습니다: " . r.Flags)
    }
    T.True(HasText(rows[1].ToList, "approver1@corp.example"))
    T.True(HasText(rows[2].ToList, "other@corp.example"))
}
T.Case("행마다 수신자가 달라도 확인 표시를 붙이지 않는다", "F-153", CaseDifferentRecipientsAreNotIssues)

CaseUnknownTokenIsFlagged() {
    cat := Catalog([Fx.Level("1", "L")], [
        Fx.Item("1", "G", "UnknownGroup", "EmailTo1", "Team_ZZ")
    ], [Fx.Rcpt("EmailTo1", "approver1@corp.example")], [])
    r := PreviewWindow.BuildRows(cat)[1]
    T.True(r.HasIssue, "모르는 그룹을 쓰는 행이 드러나지 않습니다")
    T.Contains(r.Flags, "Team_ZZ", "어느 토큰이 문제인지 알려주지 않습니다")
}
T.Case("모르는 토큰이 있는 행이 드러난다", "F-153", CaseUnknownTokenIsFlagged)

CaseMissingBodyIsFlagged() {
    cat := Catalog([Fx.Level("1", "L")], [
        Fx.Item("1", "G", "MissingBody", "EmailTo1", "", "B99")
    ], [Fx.Rcpt("EmailTo1", "approver1@corp.example")], [])
    r := PreviewWindow.BuildRows(cat)[1]
    T.True(r.HasIssue, "없는 본문을 가리키는 행이 드러나지 않습니다")
    T.Contains(r.Flags, "B99")
}
T.Case("없는 본문을 가리키는 행이 드러난다", "F-153", CaseMissingBodyIsFlagged)

; 구현자가 계약에 없던 것을 추가했다. 받는 사람이 없으면 발송 자체가 불가능하니 맞는 판단이다.
CaseEmptyToIsFlagged() {
    cat := Catalog([Fx.Level("1", "L")], [
        Fx.Item("1", "G", "NoRecipient", "")
    ], [Fx.Rcpt("EmailTo1", "approver1@corp.example")], [])
    r := PreviewWindow.BuildRows(cat)[1]
    T.True(r.HasIssue, "받는 사람이 없는 행이 드러나지 않습니다")
}
T.Case("받는 사람이 없는 행이 드러난다", "F-153", CaseEmptyToIsFlagged)

; ------------------------------------------------------------------------------
; 5. 순수성 (계약 17~18)
; ------------------------------------------------------------------------------

CaseBuildRowsIsPure() {
    cat := Fx.Standard()
    beforeLevels := cat.Levels.Length
    beforeRows := cat.MenuRows.Length
    beforeGroup := cat.GroupEmails("Common_1").Length

    a := PreviewWindow.BuildRows(cat)
    b := PreviewWindow.BuildRows(cat)

    T.Equal(cat.Levels.Length, beforeLevels, "BuildRows 가 카탈로그를 바꿨습니다")
    T.Equal(cat.MenuRows.Length, beforeRows, "BuildRows 가 카탈로그를 바꿨습니다")
    T.Equal(cat.GroupEmails("Common_1").Length, beforeGroup)
    T.Equal(a.Length, b.Length, "두 번 호출 결과가 다릅니다")
}
T.Case("BuildRows 는 순수 함수다", "F-154", CaseBuildRowsIsPure)

CaseReturnedListsAreCopies() {
    cat := Fx.Standard()
    rows := PreviewWindow.BuildRows(cat)
    n := rows[1].ToList.Length
    rows[1].ToList.Push("오염@corp.example")
    fresh := PreviewWindow.BuildRows(cat)
    T.Equal(fresh[1].ToList.Length, n, "반환한 주소 배열이 내부 상태를 가리킵니다")
}
T.Case("반환한 주소 배열이 사본이다", "F-154", CaseReturnedListsAreCopies)

; 순수 함수라 테스트에서 창이 뜨지 않아야 한다
CaseBuildRowsCreatesNoGui() {
    src := FileRead(PreviewSrc, "UTF-8")
    pos := InStr(src, "BuildRows(")
    T.True(pos > 0, "BuildRows 를 찾지 못했습니다")
    ; BuildRows 본문 범위를 대략 잡아 Gui 생성이 없는지 본다
    tail := SubStr(src, pos, 4000)
    stop := InStr(tail, "`n    static BuildSummary")
    body := stop ? SubStr(tail, 1, stop) : tail
    T.False(InStr(body, "Gui(") > 0, "BuildRows 안에서 창을 만듭니다")
    T.False(InStr(body, "MsgBox") > 0, "BuildRows 안에서 대화상자를 띄웁니다")
}
T.Case("BuildRows 는 GUI 를 만들지 않는다", "F-154", CaseBuildRowsCreatesNoGui)

; ------------------------------------------------------------------------------
; 6. CSV 내보내기 (순수 부분)
; ------------------------------------------------------------------------------

CaseBuildCsvIsPure() {
    rows := PreviewWindow.BuildRows(Fx.Standard())
    text := PreviewWindow.BuildCsv(rows)
    T.True(StrLen(text) > 0, "CSV 가 비었습니다")
    T.Contains(text, "Request A", "CSV 에 메뉴 내용이 없습니다")
    T.Contains(text, "approver1@corp.example", "CSV 에 펼쳐진 주소가 없습니다")
}
T.Case("BuildCsv 가 표 내용을 문자열로 만든다", "F-155", CaseBuildCsvIsPure)

; ------------------------------------------------------------------------------
; 7. 디스크·계층
; ------------------------------------------------------------------------------

; 동료 이메일 주소가 뜨는 창이다. 사용자가 고른 경로 말고는 아무 데도 쓰면 안 된다.
CaseWritesOnlyOnExport() {
    src := FileRead(PreviewSrc, "UTF-8")
    writes := 0
    pos := 1
    while (pos := RegExMatch(src, "i)(^|[^.\w])(FileAppend|FileOpen|FileMove|FileDelete)\s*\(", &m, pos)) {
        writes++
        pos += StrLen(m[0])
    }
    T.True(InStr(src, "FileSelect"), "저장 경로를 사용자에게 묻지 않습니다")
    T.True(writes <= 8, "파일 쓰기 호출이 " . writes . "번입니다. 내보내기 외에 디스크에 쓰는 곳이 있는지 확인하십시오")
}
T.Case("내보내기 말고는 디스크에 쓰지 않는다", "F-156", CaseWritesOnlyOnExport)

CaseResizeImplemented() {
    src := FileRead(PreviewSrc, "UTF-8")
    T.True(InStr(src, "OnResize") || InStr(src, '"Size"'), "리사이즈를 다루지 않습니다")
    ; 기존 ManagerGui 처럼 본문이 빈 채로 두면 안 된다
    T.True(InStr(src, "_Layout") || InStr(src, ".Move("),
        "리사이즈 처리가 비어 있습니다. 창을 키워도 내용이 안 커집니다")
}
T.Case("리사이즈를 실제로 구현했다", "F-156", CaseResizeImplemented)

; ------------------------------------------------------------------------------
; ★ 전달이 아닌 동작 — 쓰이지 않는 칸에 수신자를 찍지 않는다
;
;   실제 설정에 `Tools` 라는 1단 메뉴가 있고 그 아래는 전부 상용구 삽입과
;   URL 열기다. 이 행들은 메일을 만들지 않으므로 받는 사람이 없다.
;   그런데 BuildComposeDraft 는 행에 to_override 가 없으면 **결재 단계의 수신자**를
;   채우므로, 그대로 표에 찍으면 "상용구를 넣으면 승인자에게 간다"고 읽힌다.
;   미리보기는 검증의 근거라서, 틀린 것보다 **틀리게 보이는 것**이 더 위험하다.
; ------------------------------------------------------------------------------

MakeToolCatalog() {
    levels := [Fx.Level("1", "MenuGroup1")]
    rows := [
        Fx.Item("1", "Billing", "Item A", "EmailTo1", "", "BODY1"),
        Fx.Act("1", "Tools", "Open the document portal", "openurl",
            "https://example.com/portal"),
        Fx.Act("1", "Tools", "Insert Template", "pastesnippet", "", "BODY1")
    ]
    rcpts := [Fx.Rcpt("EmailTo1", "approver1@example.com", "Approver 1")]
    bodies := [Fx.Body("BODY1", "HTML Body 1", "approval.html")]
    return Catalog(levels, rows, rcpts, bodies)
}

FindPreviewRow(rows, level2) {
    for r in rows {
        if (r.Level2 = level2)
            return r
    }
    throw Error("미리보기 행을 찾지 못했습니다: " . level2)
}

CaseForwardRowStillShowsRecipients() {
    rows := PreviewWindow.BuildRows(MakeToolCatalog())
    r := FindPreviewRow(rows, "Item A")
    T.Equal(r.Action, "forward", "action 열이 없는 행은 전달이어야 합니다")
    T.Equal(r.ActionText, "전달", "전달 행의 동작 표시가 다릅니다")
    T.ArrayEqual(r.ToList, ["approver1@example.com"], "전달 행의 받는 사람이 비었습니다")
    T.Equal(r.BodyName, "HTML Body 1", "전달 행의 본문이 비었습니다")
}
T.Case("전달 행은 그대로 수신자와 본문을 보여준다", "F-157", CaseForwardRowStillShowsRecipients)

CaseOpenUrlRowHidesRecipients() {
    rows := PreviewWindow.BuildRows(MakeToolCatalog())
    r := FindPreviewRow(rows, "Open the document portal")

    T.Equal(r.Action, "openurl", "action 열을 읽지 못했습니다")
    T.Equal(r.ActionText, "URL 열기", "동작 표시가 다릅니다")
    T.Equal(r.ToList.Length, 0,
        "★ URL 열기 행에 받는 사람이 찍혔습니다. 이 동작은 메일을 만들지 않습니다")
    T.Equal(r.CcList.Length, 0, "★ URL 열기 행에 참조가 찍혔습니다")
    T.False(InStr(r.ToText, "@") > 0, "★ 표의 받는 사람 칸에 주소가 보입니다: " . r.ToText)
    T.Equal(r.BodyId, "", "URL 열기 행에 본문 ID 가 찍혔습니다")
    T.Equal(r.Target, "https://example.com/portal", "target 열을 담지 않았습니다")
}
T.Case("★ URL 열기 행에는 수신자·본문을 찍지 않는다", "F-157", CaseOpenUrlRowHidesRecipients)

CasePasteSnippetRowKeepsBodyOnly() {
    rows := PreviewWindow.BuildRows(MakeToolCatalog())
    r := FindPreviewRow(rows, "Insert Template")

    T.Equal(r.ActionText, "상용구 삽입", "동작 표시가 다릅니다")
    T.Equal(r.ToList.Length, 0,
        "★ 상용구 삽입 행에 받는 사람이 찍혔습니다. 이 동작은 메일을 만들지 않습니다")
    T.Equal(r.BodyName, "HTML Body 1",
        "상용구 삽입은 본문을 씁니다. 본문이 비면 무엇이 삽입될지 알 수 없습니다")
}
T.Case("상용구 삽입 행은 본문만 보여준다", "F-157", CasePasteSnippetRowKeepsBodyOnly)

CaseNonForwardRowIsNotFlagged() {
    rows := PreviewWindow.BuildRows(MakeToolCatalog())
    for name in ["Open the document portal", "Insert Template"] {
        r := FindPreviewRow(rows, name)
        T.False(r.HasIssue,
            "전달이 아닌 행에 확인 필요 표시가 붙었습니다. 쓰이지 않는 칸입니다: " . name)
        T.Contains(r.Flags, "쓰지 않는 동작",
            "전달이 아닌 행이라는 설명이 비고에 없습니다: " . name)
    }

    summary := PreviewWindow.BuildSummary(MakeToolCatalog(), rows)
    T.Equal(summary.IssueCount, 0,
        "전달이 아닌 행 때문에 확인 필요 건수가 올라갔습니다")
}
T.Case("전달이 아닌 행을 확인 필요로 세지 않는다", "F-157", CaseNonForwardRowIsNotFlagged)

CaseCsvCarriesActionAndTarget() {
    rows := PreviewWindow.BuildRows(MakeToolCatalog())
    csv := PreviewWindow.BuildCsv(rows)

    T.Contains(csv, "동작", "CSV 머리글에 동작 열이 없습니다")
    T.Contains(csv, "대상", "CSV 머리글에 대상 열이 없습니다")
    T.Contains(csv, "URL 열기", "CSV 에 동작 이름이 없습니다")
    T.Contains(csv, "https://example.com/portal", "CSV 에 대상이 없습니다")

    ; URL 열기 줄에 승인자 주소가 들어가면 엑셀로 내보낸 표도 거짓말을 한다
    for line in StrSplit(csv, "`n") {
        if InStr(line, "URL 열기")
            T.False(InStr(line, "approver1@example.com") > 0,
                "★ CSV 의 URL 열기 줄에 승인자 주소가 들어 있습니다")
    }
}
T.Case("CSV 에 동작·대상 열이 들어간다", "F-157", CaseCsvCarriesActionAndTarget)

CaseUnknownActionShownAsIs() {
    T.Equal(ActionRegistry.DisplayName("dosomething"), "dosomething",
        "모르는 동작 이름을 감췄습니다. 설정에 적은 그대로 보여야 고칠 수 있습니다")
    T.Equal(ActionRegistry.DisplayName(""), "전달", "빈 action 은 전달이어야 합니다")
}
T.Case("모르는 동작 이름은 그대로 보여준다", "F-157", CaseUnknownActionShownAsIs)

CaseLayerRules() {
    src := FileRead(PreviewSrc, "UTF-8")
    T.False(RegExMatch(src, "im)^\s*#Include") > 0, "#Include 가 있습니다. 조립 루트가 포함합니다")
    T.False(RegExMatch(src, "im)^\s*global\s") > 0, "전역 변수가 있습니다")
    T.False(RegExMatch(src, "i)(^|[^.\w])WinActivate\s*\(") > 0, "OS 를 직접 조작합니다")
}
T.Case("계층 규칙을 지킨다", "F-156", CaseLayerRules)

ExitApp T.Summary()
