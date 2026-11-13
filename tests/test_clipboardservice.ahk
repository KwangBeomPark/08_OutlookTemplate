#Requires AutoHotkey v2.0

; ==============================================================================
; test_clipboardservice.ahk - infra/ClipboardService.ahk 검증
;
; ★ 이 테스트는 실제 Win32 클립보드를 건드리지 않는다.
;   BeginSession/Publish/Restore 를 호출하면 사용자가 복사해 둔 내용을 덮어쓰게 된다.
;   복원이 실패하면 그대로 날아간다. 얇은 위임 계층 하나를 확인하자고 감수할 위험이 아니다.
;
;   그래서 여기서는 순수 함수와 소스 수준 계약만 본다.
;   실제 클립보드 동작은 기존 HtmlClipboard 가 production 에서 쓰이며 검증돼 온 것이고,
;   최종 확인은 사람이 실제 Outlook 에서 한다.
;
; 계약 정본: step3b-settings 계약서 §파일 2 (동작 계약 21~25)
; ==============================================================================

#Include TestHarness.ahk
#Include ..\src\infra\HtmlClipboard.ahk
#Include ..\src\infra\ClipboardService.ahk

T.Init("ClipboardService")

SrcPath := A_ScriptDir . "\..\src\infra\ClipboardService.ahk"

; ------------------------------------------------------------------------------
; 1. 순수 함수
; ------------------------------------------------------------------------------

CaseStripHtmlIsStaticAndPure() {
    T.Equal(ClipboardService.StripHtml("<b>굵은</b> 글씨"), "굵은 글씨")
    T.Equal(ClipboardService.StripHtml(""), "")
    ; 두 번 불러도 같다 (순수 함수)
    T.Equal(ClipboardService.StripHtml("<i>x</i>"), ClipboardService.StripHtml("<i>x</i>"))
}
T.Case("StripHtml 은 static 이고 순수하다", "F-120", CaseStripHtmlIsStaticAndPure)

; 현재 동작을 그대로 적어 둔다. 바뀌면 이 테스트가 잡는다.
;
; 알려진 한계: <br> 과 </p> 가 **공백 없이** 사라져서 줄이 붙는다.
;   "안녕<br>하세요"  ->  "안녕하세요"
; 평문 대체본에서 줄이 단어째로 붙는 셈인데, 이건 기존 HtmlClipboard 의 동작이고
; 지금도 production 에서 쓰이고 있다. 3b 범위가 아니라 건드리지 않는다.
; 평문 대체본은 HTML 을 못 받는 수신자에게만 쓰이므로 영향이 작다.
; 고칠지는 본문 서식 화면(4단계)에서 함께 판단한다.
CaseStripHtmlKnownLimitation() {
    T.Equal(ClipboardService.StripHtml("<p>안녕<br>하세요</p>"), "안녕하세요",
        "StripHtml 동작이 바뀌었습니다. 의도한 변경이면 이 테스트를 갱신하십시오")
}
T.Case("StripHtml 의 현재 줄바꿈 처리를 기록한다", "F-120", CaseStripHtmlKnownLimitation)

; ------------------------------------------------------------------------------
; 2. ★ 이력에 내용이 남지 않아야 한다
;
;   진단 로그에 동료 이메일 주소나 결재 본문이 남으면 안 된다.
;   길이만 기록하는지 소스로 확인한다.
; ------------------------------------------------------------------------------

CaseHistoryStoresLengthNotContent() {
    src := FileRead(SrcPath, "UTF-8")
    ; 이력 항목을 만드는 곳에서 원문 변수를 그대로 담지 않는지
    T.False(RegExMatch(src, "Op:\s*[^,}]+,\s*(Text|Content|Html|Value)\s*:") > 0,
        "이력에 내용을 담는 필드가 있습니다. 주소와 본문이 진단 로그에 남습니다")
    ; ★ 전에는 InStr(src, "Size") 였다. 주석의 "{ Op, Size }" 와 size 매개변수에도
    ;   걸려서, 이력 항목에서 Size 칸을 빼도 통과했다. **칸으로 쓰인 자리**만 찾는다
    ;   (RegExMatch 는 대소문자를 구분하므로 size 변수에는 걸리지 않는다).
    T.True(RegExMatch(src, "\bSize:\s*\S") > 0, "이력에 길이(Size) 를 남기지 않습니다")
}
T.Case("이력에 길이만 남기고 내용을 담지 않는다", "F-121", CaseHistoryStoresLengthNotContent)

CaseHistoryIsCopy() {
    src := FileRead(SrcPath, "UTF-8")
    T.True(InStr(src, ".Clone()"), "History 를 사본으로 돌려주지 않습니다")
}
T.Case("History 를 사본으로 돌려준다", "F-121", CaseHistoryIsCopy)

; ------------------------------------------------------------------------------
; 3. 복원 실패가 전달 작업을 깨면 안 된다
; ------------------------------------------------------------------------------

CaseRestoreNeverThrows() {
    src := FileRead(SrcPath, "UTF-8")
    T.True(InStr(src, "RestoreFailed"),
        "복원 실패를 기록하지 않습니다. 조용히 넘어가면 안 됩니다")
    ; Restore 안에 try/catch 가 있어야 한다
    pos := InStr(src, "Restore(", true)
    T.True(pos > 0, "Restore 메서드가 없습니다")
    tail := SubStr(src, pos, 900)
    ; ★ 전에는 InStr(tail, "try") 였다. 그런데 같은 창 안의 `entry :=` 와
    ;   `Push(entry)` 가 "try" 를 품고 있다 — 증명: InStr("entry := x", "try") = 3.
    ;   대소문자 문제가 아니라 **낱말 안에 든 글자**였고, try/catch 를 통째로
    ;   지워도 통과했다. 낱말 경계로 찾는다.
    T.True(RegExMatch(tail, "\btry\b\s*\{") > 0,
        "Restore 가 예외를 삼키지 않습니다. 복원 실패가 전달을 깨면 안 됩니다")
    T.True(RegExMatch(tail, "\bcatch\b") > 0,
        "try 만 있고 catch 가 없습니다. 삼키려면 받아야 합니다")
}
T.Case("복원 실패는 기록하되 던지지 않는다", "F-121", CaseRestoreNeverThrows)

; ------------------------------------------------------------------------------
; 4. 계약된 API 가 전부 있는가
; ------------------------------------------------------------------------------

CaseApiSurface() {
    src := FileRead(SrcPath, "UTF-8")
    for name in ["BeginSession", "PublishText", "PublishHtml", "Restore", "GetHtmlFragment", "ClearHistory"]
        T.True(RegExMatch(src, "m)^\s*" . name . "\(") > 0,
            "계약된 메서드가 없습니다: " . name)
}
T.Case("계약된 API 가 전부 있다", "F-122", CaseApiSurface)

; ------------------------------------------------------------------------------
; 5. 계층
; ------------------------------------------------------------------------------

CaseLayerRules() {
    src := FileRead(SrcPath, "UTF-8")
    T.False(RegExMatch(src, "im)^\s*#Include") > 0, "L0 에 #Include 가 있습니다")
    T.False(RegExMatch(src, "im)^\s*global\s") > 0, "전역 변수가 있습니다")
    T.False(RegExMatch(src, "i)(^|[^.\w])MsgBox\b") > 0, "GUI 호출이 있습니다")
    ; 기존 HtmlClipboard 를 감싸기만 해야 한다. CF_HTML 을 다시 구현하면 안 된다
    T.True(InStr(src, "HtmlClipboard"), "HtmlClipboard 를 감싸지 않고 다시 구현했습니다")
}
T.Case("L0 계층 규칙을 지키고 기존 구현을 감싼다", "F-123", CaseLayerRules)

ExitApp T.Summary()
