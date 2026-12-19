#Requires AutoHotkey v2.0

; ==============================================================================
; test_windowdriver.ahk - infra/WindowDriver.ahk 검증
;
; ★ 이 파일은 실제 키를 OS 로 보내지 않는다.
;   - 순수 정적 함수와, OS 입력을 가짜로 바꾼 WindowDriver 의 가드를 호출한다.
;   - 창 조작·입력·대기의 계약은 FakeWindowDriver 로 검증한다. 어댑터가 실제로 쓰는 것도
;     테스트에서는 이 가짜이므로, 가짜가 계약을 지키는지가 중요하다.
;   - 진짜 드라이버가 실제 Outlook 창에서 올바로 동작하는지는 **사람이 확인해야 한다.**
;     그건 이 테스트가 증명하지 않는다. (docs/SPEC.md §4.2.1)
;
; 계약 정본: step3a 계약서 §5 (동작 계약 1~33)
; 실행: AutoHotkey64.exe tests\test_windowdriver.ahk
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
#Include ..\src\infra\WindowDriver.ahk
#Include fixtures\FakeWindowDriver.ahk

T.Init("WindowDriver")

; ------------------------------------------------------------------------------
; 1. ★★ 발송 키 차단 — 이 앱에서 가장 중요한 검사
;
;   New Outlook 에서 포커스가 [보내기] 버튼에 있으면 {Enter} 하나로 메일이 나간다.
;   이 함수가 뚫리면 "절대 발송하지 않는다" 는 불변 조건이 무너진다.
; ------------------------------------------------------------------------------

Blocks(keys) {
    T.True(WindowDriver.IsSendKeystroke(keys), "차단해야 하는데 통과시켰습니다: <" . keys . ">")
}

Allows(keys) {
    T.False(WindowDriver.IsSendKeystroke(keys), "통과시켜야 하는데 차단했습니다: <" . keys . ">")
}

CaseBlocksCtrlEnter() {
    Blocks("^{Enter}")
    Blocks("^{Return}")
    Blocks("^{enter}")
    Blocks("^{RETURN}")
}
T.Case("Ctrl+Enter 를 차단한다", "F-090", CaseBlocksCtrlEnter)

CaseBlocksCtrlShiftEnter() {
    Blocks("^+{Enter}")
    Blocks("+^{Enter}")
}
T.Case("Ctrl+Shift+Enter 를 차단한다", "F-090", CaseBlocksCtrlShiftEnter)

CaseBlocksAltS() {
    Blocks("!s")
    Blocks("!S")
    Blocks("!{s}")
}
T.Case("Alt+S 를 차단한다", "F-090", CaseBlocksAltS)

CaseBlocksAltDownS() {
    Blocks("{Alt Down}s")
    Blocks("{Alt down}S")
}
T.Case("Alt 누른 채 S 를 차단한다", "F-090", CaseBlocksAltDownS)

CaseBlocksBareEnter() {
    Blocks("{Enter}")
    Blocks("{Return}")
    T.True(WindowDriver.ContainsBareEnter("{Enter}"))
    T.True(WindowDriver.ContainsBareEnter("{Tab}{Enter}"))
    T.False(WindowDriver.ContainsBareEnter("{Tab}"))
}
T.Case("맨 Enter 도 SendKeys 경로에서는 차단한다", "F-090", CaseBlocksBareEnter)

CaseBlocksEmbedded() {
    Blocks("{Tab}^{Enter}{Tab}")
    Blocks("  ^{Enter}  ")
    Blocks("^{eNtEr}")
}
T.Case("긴 문자열 안에 섞여 있어도 잡는다", "F-090", CaseBlocksEmbedded)

CaseAllowsNormalKeys() {
    Allows("^f")
    Allows("^v")
    Allows("^a")
    Allows("{Tab}")
    Allows("+{Tab}")
    Allows("{Home}")
    Allows("{End}")
    Allows("{Esc}")
    Allows("")
}
T.Case("정상 조작 키는 통과시킨다", "F-091", CaseAllowsNormalKeys)

; 과잉 차단도 버그다. 중괄호 없는 단어를 막으면 본문 텍스트를 못 보낸다.
CaseAllowsWordsContainingEnter() {
    Allows("Entertainment")
    Allows("Please press enter to continue")
    Allows("return value")
}
T.Case("중괄호 없는 단어는 차단하지 않는다", "F-091", CaseAllowsWordsContainingEnter)

; ------------------------------------------------------------------------------
; 2. 가짜 드라이버가 계약을 지키는가
; ------------------------------------------------------------------------------

MakeDrv() {
    drv := FakeWindowDriver()
    drv.AddWindow(1001, "Outlook Host", "받은 편지함")
    drv.SetActive(1001)
    return drv
}

CaseFakeBlocksSendKeys() {
    drv := MakeDrv()
    T.Throws(() => drv.SendKeys(1001, "^{Enter}"), "INV-01")
    T.Equal(drv.SentKeys.Length, 0, "차단했는데 기록에 남았습니다")
}
T.Case("가짜 드라이버도 발송 키를 차단한다", "F-092", CaseFakeBlocksSendKeys)

CaseFakeBlocksBareEnterOnSendKeys() {
    drv := MakeDrv()
    T.Throws(() => drv.SendKeys(1001, "{Enter}"), "INV-01")
}
T.Case("SendKeys 로는 Enter 를 보낼 수 없다", "F-092", CaseFakeBlocksBareEnterOnSendKeys)

; ★ 지난 사고의 핵심: 포커스를 잃으면 되찾지 말고 중단해야 한다
CaseDoesNotStealFocusBack() {
    drv := MakeDrv()
    drv.AddWindow(2002, "Outlook Host", "전달 작성 중")
    drv.SetActive(2002)                       ; 팝아웃 작성 창이 떠서 활성이 바뀜

    T.Throws(() => drv.SendKeys(1001, "{Tab}"), "활성이 아닙니다",
        "이전 창에 그대로 입력했습니다")
    T.Equal(drv.Activations.Length, 0,
        "포커스를 되찾으려고 Activate 를 불렀습니다. 이게 지난번 사고의 원인입니다")
    T.Equal(drv.SentKeys.Length, 0, "활성이 아닌 창에 키를 보냈습니다")
}
T.Case("포커스를 잃으면 되찾지 않고 중단한다", "F-093", CaseDoesNotStealFocusBack)

; 구현자가 스스로 신고한 오탐. 리터럴 본문에 키 조합 검사를 걸면 정상 텍스트가 거부된다.
CaseSendTextAllowsLiteralBangS() {
    drv := MakeDrv()
    T.NoThrow(() => drv.SendText(1001, "Hi!so glad"), "본문의 '!s' 를 Alt+S 로 오인했습니다")
    T.NoThrow(() => drv.SendText(1001, "zażółć gęślą jaźń"), "폴란드어 본문이 거부됐습니다")
    T.NoThrow(() => drv.SendText(1001, "일반 본문 텍스트 건"), "정상 본문이 거부됐습니다")
}
T.Case("SendText 는 리터럴 본문을 발송 키로 오인하지 않는다", "F-099", CaseSendTextAllowsLiteralBangS)

; {Raw} 는 줄바꿈을 실제 Enter 입력으로 바꾼다. 수신자 칸이면 칩 확정까지 일으킨다.
CaseSendTextRejectsNewline() {
    drv := MakeDrv()
    T.Throws(() => drv.SendText(1001, "첫 줄`n둘째 줄"), "INV-07")
    T.Throws(() => drv.SendText(1001, "첫 줄`r둘째 줄"), "INV-07")
}
T.Case("SendText 는 줄바꿈을 거부한다", "F-099", CaseSendTextRejectsNewline)

CaseSendCommitRefusesWithModifiers() {
    drv := MakeDrv()
    drv.SetModifiersHeld(true)
    T.Throws(() => drv.SendCommit(1001), "INV-06",
        "수정키가 눌린 채로 Enter 를 보냈습니다. OS 가 Ctrl+Enter 로 합성할 수 있습니다")
    T.Equal(drv.SentKeys.Length, 0)
}
T.Case("수정키가 눌려 있으면 Enter 를 보내지 않는다", "F-094", CaseSendCommitRefusesWithModifiers)

class RepressedModifierDriver extends WindowDriver {
    Keys := []
    Repressed := false

    IsActive(hwnd) => true
    _KeyPressed(keyName) => this.Repressed && keyName = "LCtrl"

    _Send(keys) {
        this.Keys.Push(keys)
        this.Repressed := true
    }
}

CaseSendCommitRechecksModifierWithoutCallback() {
    drv := RepressedModifierDriver()
    T.Throws(() => drv.SendCommit(1001), "INV-06")
    T.ArrayEqual(drv.Keys, ["{Ctrl up}{Alt up}{Shift up}{LWin up}{RWin up}"])
}
T.Case("Enter 직전에 다시 눌린 Ctrl을 확인한다", "F-094", CaseSendCommitRechecksModifierWithoutCallback)

CaseSendCommitWorksWhenReleased() {
    drv := MakeDrv()
    drv.SetModifiersHeld(false)
    drv.SendCommit(1001)
    T.ArrayEqual(drv.SentKeys, ["{Enter}"])
    ; 보내기 전에 수정키 해제를 수행했는가
    sawRelease := false
    for h in drv.History {
        if (h.Op = "ReleaseModifiers")
            sawRelease := true
        if (h.Op = "SendCommit")
            break
    }
    T.True(sawRelease, "Enter 전에 ReleaseModifiers 를 수행하지 않았습니다")
}
T.Case("수정키가 떨어져 있으면 Enter 를 보낸다", "F-094", CaseSendCommitWorksWhenReleased)

CaseWaitAbortsOnFocusLoss() {
    drv := MakeDrv()
    drv.OnWait((d, n) => (n = 2 ? d.SetActive(9999) : 0))   ; 두 번째 대기에서 창이 바뀜
    drv.Wait(100, 1001)
    T.Throws(() => drv.Wait(100, 1001), "활성에서 벗어났습니다",
        "대기 중 창이 바뀌었는데 계속 진행했습니다")
}
T.Case("대기 중 창이 바뀌면 즉시 중단한다", "F-095", CaseWaitAbortsOnFocusLoss)

CaseWaitWithoutGuard() {
    drv := MakeDrv()
    drv.SetActive(9999)
    drv.Wait(50)
    T.ArrayEqual(drv.Waits, [50], "guardHwnd 가 0 이면 창을 보지 않아야 합니다")
}
T.Case("guardHwnd 가 0 이면 창을 보지 않는다", "F-095", CaseWaitWithoutGuard)

CaseWaitAbortsOnEsc() {
    drv := MakeDrv()
    drv.SetEscPressed(true)
    T.Throws(() => drv.Wait(100, 1001), "Esc")
}
T.Case("대기 중 Esc 를 누르면 취소한다", "F-095", CaseWaitAbortsOnEsc)

CaseHistoryIsCopy() {
    drv := MakeDrv()
    drv.SendKeys(1001, "^f")
    n := drv.History.Length
    drv.History.Push("오염")
    T.Equal(drv.History.Length, n, "History 가 내부 배열을 그대로 돌려줍니다")
}
T.Case("History 는 사본이다", "F-096", CaseHistoryIsCopy)

CaseHistoryRecordsOps() {
    drv := MakeDrv()
    drv.SendKeys(1001, "^f")
    drv.Wait(900, 1001)
    drv.Paste(1001)
    ops := []
    for h in drv.History
        ops.Push(h.Op)
    T.True(ops.Length >= 3)
    T.Equal(drv.KeyTrace(), "^f ^v")
    T.Equal(drv.TotalWaitMs, 900)
}
T.Case("입력과 대기가 순서대로 기록된다", "F-096", CaseHistoryRecordsOps)

CaseClearHistory() {
    drv := MakeDrv()
    drv.SendKeys(1001, "^f")
    drv.ClearHistory()
    T.Equal(drv.History.Length, 0)
    T.Equal(drv.SentKeys.Length, 0)
}
T.Case("ClearHistory 가 기록을 비운다", "F-096", CaseClearHistory)

CaseWindowLookups() {
    drv := MakeDrv()
    T.Equal(drv.FindWindow("ahk_class Outlook Host"), 1001)
    T.Equal(drv.FindWindow("ahk_class rctrl_renwnd32"), 0, "미지원 클라이언트를 찾았습니다")
    T.Equal(drv.WindowClass(1001), "Outlook Host")
    T.Equal(drv.WindowTitle(1001), "받은 편지함")
    T.True(drv.IsActive(1001))
    T.False(drv.IsActive(0))
}
T.Case("창 조회가 동작한다", "F-097", CaseWindowLookups)

CaseActivate() {
    drv := MakeDrv()
    drv.AddWindow(2002, "Outlook Host", "전달")
    T.True(drv.Activate(2002))
    T.True(drv.IsActive(2002))
    T.ArrayEqual(drv.Activations, [2002])
    T.False(drv.Activate(7777), "없는 창을 활성화했다고 보고했습니다")
}
T.Case("Activate 가 활성 창을 바꾼다", "F-097", CaseActivate)

; ------------------------------------------------------------------------------
; 3. 계층 규칙 — 소스를 문자열로 검사한다
; ------------------------------------------------------------------------------

CaseNoIncludesOrIo() {
    src := FileRead(A_ScriptDir . "\..\src\infra\WindowDriver.ahk", "UTF-8")
    T.False(RegExMatch(src, "im)^\s*#Include") > 0, "L0 인프라에 #Include 가 있습니다")
    T.False(InStr(src, "FileRead") > 0, "파일 I/O 가 있습니다")
    T.False(InStr(src, "FileOpen") > 0, "파일 I/O 가 있습니다")
    T.False(RegExMatch(src, "im)^\s*global\s") > 0, "전역 변수가 있습니다")
    T.False(InStr(src, "MsgBox") > 0, "GUI 호출이 있습니다")
    T.False(InStr(src, "Gui(") > 0, "GUI 호출이 있습니다")
}
T.Case("L0 계층 규칙을 지킨다", "F-098", CaseNoIncludesOrIo)

; 이 파일에 "보내기" 를 수행하는 공개 경로가 있으면 안 된다
CaseNoSendPathExists() {
    src := FileRead(A_ScriptDir . "\..\src\infra\WindowDriver.ahk", "UTF-8")
    T.False(RegExMatch(src, "i)\bSendMail\b") > 0, "발송 메서드가 있습니다")
    T.False(RegExMatch(src, "i)\bSubmit\b") > 0, "발송 메서드가 있습니다")
}
T.Case("발송을 수행하는 공개 경로가 없다", "F-098", CaseNoSendPathExists)

ExitApp T.Summary()
