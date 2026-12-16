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
#Include ..\src\domain\I18n.ahk
#Include ..\src\domain\StringsCore.ahk
#Include ..\src\domain\StringsSettings.ahk
#Include ..\src\domain\StringsPreview.ahk
#Include ..\src\domain\StringsRoot.ahk
#Include ..\src\domain\StringsWorkbook.ahk
#Include ..\src\domain\StringsData.ahk
#Include ..\src\domain\StringsDomain.ahk
#Include ..\src\ui\ListDraw.ahk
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
    T.True(r.HasIssue, "주소 없는 그룹을 쓰는 행이 드러나지 않습니다")
    T.Contains(r.Flags, "Team_ZZ", "어느 그룹인지 알려주지 않습니다")
    ; 칸에 맞지 않는 글자(주소 칸의 주소 아닌 것)도 드러난다
    cat2 := Catalog([Fx.Level("1", "L")], [
        Fx.Item("1", "G", "BadAddress", "EmailTo1", "", "", "1", "", "not-an-address")
    ], [Fx.Rcpt("EmailTo1", "approver1@corp.example")], [])
    r2 := PreviewWindow.BuildRows(cat2)[1]
    T.True(r2.HasIssue)
    T.Contains(r2.Flags, "not-an-address")
}
T.Case("모르는 토큰 · 주소 없는 그룹이 있는 행이 드러난다", "F-153", CaseUnknownTokenIsFlagged)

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

; ------------------------------------------------------------------------------
; 화면 언어 (i18n P1): 창을 띄우지 않고(Show(false)) 컨트롤 글자를 읽는다.
; 동작 이름(ActionRegistry) · 초안 글자는 P2 라 한국어가 섞일 수 있다 - 표 칸은 한글 검사에서 뺀다.
; ------------------------------------------------------------------------------

HangulRe := "[\x{1100}-\x{11FF}\x{3130}-\x{318F}\x{AC00}-\x{D7AF}]"

MakePreview(code, cat := "") {
    win := PreviewWindow(IsObject(cat) ? cat : Fx.Standard(), "", Lang(code))
    win.Show(false)
    return win
}

; 이 글자가 9pt Segoe UI 에서 차지하는 폭(px). 자동 크기 Text 컨트롤로 잰다.
MeasureW(text) {
    g := Gui()
    g.SetFont("s9", "Segoe UI")
    c := g.Add("Text", , text)
    x := 0, y := 0, w := 0, h := 0
    c.GetPos(&x, &y, &w, &h)
    g.Destroy()
    return w
}

; 창 위쪽 컨트롤(사용자 자료가 아닌 것)의 글자를 모두 모은다
ChromeText(win) {
    out := win._gui.Title . "|" . win._btnIssues.Text . "|" . win._btnRefresh.Text . "|"
        . win._btnCsv.Text . "|" . win._btnClose.Text . "|" . win._hintTxt.Text . "|"
        . win._summaryTxt.Text . "|" . win._detail.Value
    loop 8
        out .= "|" . win._lv.GetText(0, A_Index)
    return out
}

CasePreviewWindowPolish() {
    win := MakePreview("pl")
    T.Equal(win._btnIssues.Text, "Pokaż walidację")
    T.Equal(win._btnRefresh.Text, "Odśwież")
    T.Equal(win._btnCsv.Text, "Eksport CSV")
    T.Equal(win._btnClose.Text, "Zamknij")
    T.Contains(win._gui.Title, "Podgląd przekazywania")
    T.Equal(win._lv.GetText(0, 5), "Odbiorcy (To)")
    T.Equal(win._lv.GetText(0, 8), "Uwagi")
    T.Contains(win._hintTxt.Text, "Wybierz wiersz")
    T.Contains(win._summaryTxt.Text, "Poziomy zatwierdzania:")
    T.Contains(win._summaryTxt.Text, "Kombinacje: 9")
    T.Contains(win._detail.Value, "Wybierz wiersz")
    T.False(RegExMatch(ChromeText(win), HangulRe) > 0, "★ pl 창 틀에 한글이 섞여 있습니다: " . ChromeText(win))
    T.False(InStr(ChromeText(win), "[[") > 0, "★ 표에 없는 키가 보입니다")
    win.Close()
}
T.Case("★ pl 로 만든 미리보기 창은 폴란드어다", "F-235", CasePreviewWindowPolish)

CasePreviewWindowEnglish() {
    win := MakePreview("en")
    T.Equal(win._btnIssues.Text, "View validation")
    T.Equal(win._btnCsv.Text, "Export CSV")
    T.Contains(win._gui.Title, "Forward preview")
    T.Equal(win._lv.GetText(0, 1), "Level")
    T.False(RegExMatch(ChromeText(win), HangulRe) > 0, "★ en 창 틀에 한글이 섞여 있습니다")

    ; 행을 고르면 아래 칸이 영어다 (행 1 = 1단계 Request A / Item A)
    win._OnSelect(win._lv, 1, true)
    T.Contains(win._detail.Value, "Recipients (To): ")
    T.Contains(win._detail.Value, "Cc: ")
    T.Contains(win._detail.Value, "Body: ")
    T.False(InStr(win._detail.Value, "{1}") > 0, "자리 표시자가 안 채워졌습니다")
    win.Close()
}
T.Case("en 로 만든 미리보기 창은 영어다 (행 상세 포함)", "F-235", CasePreviewWindowEnglish)

; ko 는 기존 글자 그대로다. Lang 을 안 줘도 한국어다.
CasePreviewWindowKoreanUnchanged() {
    for win in [MakePreview("ko"), PreviewWindow(Fx.Standard()), PreviewWindow(Fx.Standard(), "", "junk")] {
        if (!win._noShow) {
            win.Show(false)
        }
        T.Equal(win._btnIssues.Text, "검증 결과 보기")
        T.Equal(win._btnRefresh.Text, "새로고침")
        T.Equal(win._btnCsv.Text, "CSV 로 내보내기")
        T.Equal(win._btnClose.Text, "닫기")
        T.Equal(win._gui.Title, "전달 미리보기 (Outlook 없이 확인)")
        T.Equal(win._lv.GetText(0, 5), "받는 사람 (To)")
        T.Equal(win._lv.GetText(0, 6), "참조 (Cc)")
        T.Equal(win._hintTxt.Text, "행을 고르면 전체 주소가 위 칸에 표시됩니다.")
        T.Contains(win._summaryTxt.Text, "결재 단계 3개 · 1단 메뉴")
        T.Contains(win._summaryTxt.Text, "조합 9개")
        T.Equal(win._detail.Value, "행을 고르면 받는 사람·참조 전체와 비고가 여기에 표시됩니다.")
        win.Close()
    }
}
T.Case("★ ko(기본)는 기존 한국어 글자 그대로다", "F-235", CasePreviewWindowKoreanUnchanged)

; 자리 표시자가 채워지는지: 비고 · 요약 · CSV 머리글
CasePreviewFormatsAreFilled() {
    cat := Catalog([Fx.Level("1", "L")], [
        Fx.Item("1", "G", "UnknownGroup", "EmailTo1", "Team_ZZ"),
        Fx.Item("1", "G", "MissingBody", "EmailTo1", "", "B99"),
        Fx.Item("1", "G", "NoRecipient", "")
    ], [Fx.Rcpt("EmailTo1", "approver1@corp.example")], [])
    for code in I18n.Codes {
        useLang := Lang(code)
        rows := PreviewWindow.BuildRows(cat, useLang)
        all := ""
        for r in rows
            all .= r.Flags . "|" . r.BodyName . "|" . r.ToText . "|" . r.LevelName . "`n"
        T.False(InStr(all, "{") > 0, code . ": 자리 표시자가 안 채워졌습니다: " . all)
        T.False(InStr(all, "[[") > 0, code . ": 표에 없는 키가 있습니다")
        T.Contains(rows[1].Flags, "Team_ZZ")
        T.Contains(rows[2].Flags, "B99")
        T.Contains(rows[2].BodyName, "B99")
        T.True(rows[1].HasIssue && rows[2].HasIssue && rows[3].HasIssue)

        sm := PreviewWindow.BuildSummary(cat, rows, useLang)
        T.False(InStr(sm.Text, "{") > 0, code . ": 요약에 자리 표시자가 남았습니다: " . sm.Text)
        T.True(InStr(sm.Line2, PreviewWindow.IssueMark) = 1, code . ": 확인 필요 줄이 경고 기호로 시작하지 않습니다")
        T.Contains(sm.Line2, "3")

        csv := PreviewWindow.BuildCsv(rows, useLang)
        T.False(InStr(csv, "{") > 0, code . ": CSV 에 자리 표시자가 남았습니다")
        head := StrSplit(csv, "`r`n")[1]
        T.Equal(StrSplit(head, ",").Length, 12, code . ": CSV 머리글 열 수가 다릅니다")
        if (code != "ko")
            T.False(RegExMatch(head, HangulRe) > 0, code . ": CSV 머리글에 한글이 있습니다")
    }
    ; ko 값 그대로
    rows := PreviewWindow.BuildRows(cat)
    T.Contains(rows[1].Flags, "주소 없는 그룹: Team_ZZ")
    T.Contains(rows[2].Flags, "없는 본문: B99")
    T.Contains(rows[2].BodyName, "(bodies 에 없음: B99)")
    T.Contains(rows[3].Flags, "받는 사람 없음")
    T.Contains(StrSplit(PreviewWindow.BuildCsv(rows), "`r`n")[1], '"단계","단계명","1단 메뉴","2단 메뉴","동작","받는 사람 (To)","참조 (Cc)","본문 ID","본문","대상","비고","확인 필요"')
    T.Contains(PreviewWindow.BuildCsv(rows), '"예"')
    T.Contains(PreviewWindow.BuildCsv(rows, Lang("pl")), '"Tak"')
    T.Contains(PreviewWindow.BuildCsv(rows, Lang("en")), '"Yes"')
}
T.Case("자리 표시자가 채워지고 CSV 머리글이 언어를 따른다 (ko 는 그대로)", "F-235", CasePreviewFormatsAreFilled)

; 주소가 많으면 '외 N명' 끝말도 언어를 따른다
CaseMoreAddressesSuffix() {
    list := ["a@corp.example", "b@corp.example", "c@corp.example", "d@corp.example"]
    T.Equal(PreviewWindow._ShortList(list, "-", Lang("ko")), "a@corp.example; b@corp.example 외 2명")
    T.Equal(PreviewWindow._ShortList(list, "-", Lang("en")), "a@corp.example; b@corp.example +2 more")
    T.Equal(PreviewWindow._ShortList(list, "-", Lang("pl")), "a@corp.example; b@corp.example +2 więcej")
    T.Equal(PreviewWindow._ShortList([], "-", Lang("pl")), "-")
}
T.Case("주소 목록의 '외 N명' 끝말", "F-235", CaseMoreAddressesSuffix)

; 고정 폭 버튼에 세 언어의 글자가 들어가는가 (실제 글꼴로 잰다). 안쪽 여유는 20px 로 잡는다.
CaseFixedWidthButtonsFit() {
    for code in I18n.Codes {
        useLang := Lang(code)
        for pair in [["prev.btnIssues", PreviewWindow.BtnIssuesW], ["prev.btnRefresh", PreviewWindow.BtnRefreshW]
            , ["prev.btnCsv", PreviewWindow.BtnCsvW], ["prev.btnClose", PreviewWindow.BtnCloseW]] {
            text := useLang.Tr(pair[1])
            w := MeasureW(text)
            T.True(w > 0, "글자 폭을 못 쟀습니다: " . text)
            T.True(w + 20 <= pair[2], code . " [" . text . "] 폭 " . w . "px + 여유 20 이 버튼 폭 " . pair[2] . " 에 안 들어갑니다")
        }
        ; 만들어진 버튼 폭이 상수와 같다 (배치 코드가 다른 숫자를 쓰지 않는다)
        win := MakePreview(code)
        x := 0, y := 0, w := 0, h := 0
        win._btnCsv.GetPos(&x, &y, &w, &h)
        T.Equal(w, PreviewWindow.BtnCsvW)
        win._btnIssues.GetPos(&x, &y, &w, &h)
        T.Equal(w, PreviewWindow.BtnIssuesW)
        win.Close()
    }
}
T.Case("고정 폭 버튼 글자가 폭에 들어간다 (글꼴로 측정)", "F-235", CaseFixedWidthButtonsFit)

; 힌트 칸은 버튼 왼쪽 남는 폭(최소 창 폭 820 기준)에 한 줄로 들어가야 한다
CaseHintFitsAtMinWidth() {
    avail := 820 - 12 - 8 - (12 + PreviewWindow.BtnCloseW + 8 + PreviewWindow.BtnCsvW + 8 + PreviewWindow.BtnRefreshW) - 20
    for code in I18n.Codes {
        text := Lang(code).Tr("prev.hintPickRow")
        w := MeasureW(text)
        T.True(w <= avail, code . " 힌트 글자 폭 " . w . "px 이 남는 폭 " . avail . "px 보다 깁니다")
    }
}
T.Case("힌트 글자가 최소 창 폭에서 한 줄에 들어간다", "F-235", CaseHintFitsAtMinWidth)

; ★ 최소 창 폭(820)에서도 요약 두 줄(세는 줄 + 확인 필요/검증 줄)이 다 보인다.
;   en · pl 은 첫 줄이 줄바꿈되어 길어진다 - 요약 칸이 글 높이만큼 크고, 표는 그 아래에서 시작한다.
CaseSummaryFitsAtMinWidth() {
    for code in I18n.Codes {
        win := MakePreview(code)
        try {
            win._Layout(820, 480)
            sx := 0, sy := 0, sw := 0, sh := 0
            lx := 0, ly := 0, lw := 0, lh := 0
            win._summaryTxt.GetPos(&sx, &sy, &sw, &sh)
            win._lv.GetPos(&lx, &ly, &lw, &lh)
            need := PreviewWindow._TextHeight(win._summary.Text, sw)
            T.True(sh >= need, code . ": 요약 칸 높이 " . sh . "px 가 글 높이 " . need . "px 보다 작아 잘립니다")
            T.True(ly >= sy + sh, code . ": 표(y=" . ly . ")가 요약 칸(끝 " . (sy + sh) . ")을 가립니다")
            T.True(InStr(win._summary.Text, win._summary.Line2) > 0, "두 번째 줄이 요약에 없습니다")
            ; 첫 줄이 한 줄이 못 되더라도 위 폭에서 두 번째 줄 전체가 같은 칸에 들어간다
            T.True(sw >= 820 - 3 * 12 - PreviewWindow.BtnIssuesW, code . ": 요약 칸이 좁아졌습니다")
        } finally {
            win.Close()
        }
    }
}
T.Case("★ 최소 창 폭에서 요약 두 줄이 다 보인다 (글 높이를 재서 칸을 키운다)", "F-235", CaseSummaryFitsAtMinWidth)

; ★ 위 시험의 실제 요약은 최소 폭에서 30px 이라 칸을 40px 로 고정해도 통과했다 (P1 2라운드 리뷰).
;   여기서는 40px 을 넘는 글을 넣어 칸이 글 높이를 따라가는지, 표가 그 아래로 내려가는지 본다.
CaseSummaryGrowsWithTallText() {
    win := MakePreview("pl")
    try {
        tall := ""
        loop 6
            tall .= (tall = "" ? "" : "`n") . "Poziomy zatwierdzania: 3 · Menu 1. poziomu: 24 · Kontakty: 13 · " . A_Index
        win._summary := { Text: tall, Line2: "" }
        win._Layout(820, 480)
        sx := 0, sy := 0, sw := 0, sh := 0
        lx := 0, ly := 0, lw := 0, lh := 0
        win._summaryTxt.GetPos(&sx, &sy, &sw, &sh)
        win._lv.GetPos(&lx, &ly, &lw, &lh)
        need := PreviewWindow._TextHeight(tall, sw)
        T.True(need > 40, "시험 글이 40px 을 넘지 않아 시험이 되지 않습니다: " . need)
        T.True(sh >= need, "★ 요약 칸(" . sh . "px)이 글 높이(" . need . "px)를 따라가지 않습니다")
        T.True(ly >= sy + sh, "★ 표(y=" . ly . ")가 요약 칸(끝 " . (sy + sh) . ")을 가립니다")
    } finally {
        win.Close()
    }
}
T.Case("★ 요약 글이 길면 칸이 커지고 표가 내려간다", "F-235", CaseSummaryGrowsWithTallText)

; 글 높이 캐시는 창 크기를 끌어도 한없이 자라지 않는다
CaseHeightCacheIsBounded() {
    loop PreviewWindow.HeightCacheMax + 20
        PreviewWindow._TextHeight("x", 200 + A_Index)
    T.True(PreviewWindow._heightCache.Count <= PreviewWindow.HeightCacheMax
        , "★ 글 높이 캐시가 " . PreviewWindow._heightCache.Count . "칸으로 자랐습니다")
}
T.Case("글 높이 캐시는 정한 수를 넘지 않는다", "F-235", CaseHeightCacheIsBounded)

; 검증 오류 · 경고 건수는 0 이어도 요약에 있다 (예전에는 버튼에 늘 "오류 0 / 경고 0" 으로 보였다)
CaseZeroValidationCountsShown() {
    for code in I18n.Codes {
        useLang := Lang(code)
        cat := Fx.Standard()
        rows := PreviewWindow.BuildRows(cat, useLang)
        sm := PreviewWindow.BuildSummary(cat, rows, useLang)
        T.Contains(sm.Line2, useLang.Tr("prev.validation", sm.ErrorCount, sm.WarningCount), code . ": 검증 건수가 요약에 없습니다: " . sm.Line2)
    }
    ; 오류도 경고도 0 인 설정
    ;   (예시 주소 @corp.example 은 1.5.1 부터 경고라서 사내용 도메인 .internal 을 쓴다)
    clean := Catalog([Fx.Level("1", "L")], [Fx.Item("1", "G", "OK", "EmailTo1")], [Fx.Rcpt("EmailTo1", "approver1@corp.internal")], [])
    sm0 := PreviewWindow.BuildSummary(clean, PreviewWindow.BuildRows(clean, Lang("ko")), Lang("ko"))
    ; ★ 0 건 설정이어야 시험이 된다 - 조건으로 건너뛰지 않는다 (예전에는 경고 1건이라 아래 검사가 조용히 빠졌다)
    T.Equal(sm0.ErrorCount . "/" . sm0.WarningCount, "0/0", "시험 설정에 오류 · 경고가 있습니다")
    T.Contains(sm0.Line2, "검증 오류 0건 · 경고 0건", "0 건이 요약에서 사라졌습니다")
    ; 설정이 없으면(cat 이 객체가 아니면) 건수를 지어내지 않는다
    smNone := PreviewWindow.BuildSummary("", [], Lang("ko"))
    T.False(InStr(smNone.Line2, "검증 오류") > 0)
}
T.Case("★ 오류 · 경고 0건도 요약에 보인다", "F-235", CaseZeroValidationCountsShown)

; ★ 처음 열 때(Show 를 그냥 부를 때) 표와 요약이 채워진다. Show(false) 는 _IsOpen() 을 건너뛰어
;   이 길을 못 봤다: 띄우기 전에는 WinExist 가 거짓이라 _Refill 이 빈 채로 돌아갔다.
CaseFirstRealOpenFillsTable() {
    win := PreviewWindow(Fx.Standard(), "", Lang("en"))
    try {
        win.Show()
        T.True(win._lv.GetCount() > 0, "★ 처음 열었는데 표가 비어 있습니다")
        T.True(StrLen(win._summaryTxt.Text) > 10, "★ 처음 열었는데 요약이 비어 있습니다")
        T.Equal(win._lv.GetCount(), win._rows.Length)
        T.False(InStr(win._detail.Value, "{") > 0)
    } finally {
        win.Close()
    }
}
T.Case("★ 처음 열면(Show) 표와 요약이 채워진다", "F-235", CaseFirstRealOpenFillsTable)

; 동작 이름: 표의 동작 칸이 화면 언어로 나온다 (저장된 이름 forward 등은 그대로)
CaseActionTextFollowsLang() {
    cat := Fx.Standard()
    ko := PreviewWindow.BuildRows(cat, Lang("ko"))
    pl := PreviewWindow.BuildRows(cat, Lang("pl"))
    T.Equal(pl.Length, ko.Length)
    T.Equal(pl[1].Action, ko[1].Action, "저장된 동작 이름은 언어와 무관합니다")
    for r in pl
        T.False(RegExMatch(r.ActionText, HangulRe) > 0, "★ 폴란드어 표의 동작 칸에 한글이 있습니다: " . r.ActionText)
    T.Equal(ko[1].ActionText, ActionRegistry.DisplayName(ko[1].Action))
}
T.Case("★ 표의 동작 이름이 화면 언어를 따른다", "F-235", CaseActionTextFollowsLang)

; ★ 표를 채우는 동안 끊기지 않는다. 끊긴 사이 새 설정으로 다시 채우면 먼저 시작한 쪽이 옛 줄을 뒤에 붙인다 (21라운드, 솔).
CaseFillIsNotInterrupted() {
    seen := []
    orig := PreviewWindow.GetOwnPropDesc("BuildRows")
    build := orig.Call
    PreviewWindow.DefineProp("BuildRows", { Call: (cls, cat, lang := "") => (seen.Push(A_IsCritical ? 1 : 0), build(cls, cat, lang)) })
    try {
        win := PreviewWindow(Fx.Standard())
        win.Show(false)
        win.UpdateCatalog(Fx.Standard())
        win._Refill()
        T.Equal(seen.Length, 3, "시험 준비: 세 번 채워야 합니다")
        for v in seen
            T.Equal(v, 1, "★ 표를 채우다 끊길 수 있습니다 (" . A_Index . "번째)")
        T.Equal(A_IsCritical ? 1 : 0, 0, "★ 채운 뒤 끊기지 않는 상태가 남았습니다")
        win.Close()
    } finally {
        PreviewWindow.DefineProp("BuildRows", orig)
    }
}
T.Case("★ 미리보기 표를 채우는 동안 끊기지 않는다", "F-160", CaseFillIsNotInterrupted)

ExitApp T.Summary()
