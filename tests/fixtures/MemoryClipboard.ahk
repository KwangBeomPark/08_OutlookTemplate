#Requires AutoHotkey v2.0

; ==============================================================================
; tests/fixtures/MemoryClipboard.ahk - Win32 클립보드를 건드리지 않는 가짜 클립보드
;
; ClipboardService 와 같은 공개 API 를 갖되 메모리에만 담는다.
;
; ★ 진짜 ClipboardService 는 이력에 내용을 담으면 안 된다(동료 주소가 진단 로그에 남는다).
;   이 가짜는 **테스트 전용**이므로 내용까지 기록한다. 무엇이 어느 칸에 붙었는지
;   확인해야 하기 때문이다.
;
; Timeline: 드라이버와 **공유하는** 순서 기록. 버그 C(붙여넣기 전에 클립보드를 복원하는
;   레이스)를 잡으려면 두 객체의 호출이 섞인 순서를 봐야 한다.
; ==============================================================================

class MemoryClipboard {
    Published := []         ; { Kind: "Text"|"Html", Text, Html } 순서대로
    _history := []
    _timeline := ""
    _fragment := ""
    _text := ""
    _restoreFails := false
    _sequence := 1

    __New(timeline := "") {
        this._timeline := timeline
    }

    ; --- 테스트가 상황을 꾸미는 메서드 ---
    SetFragment(html) {
        this._fragment := html
    }

    SetRestoreFails(fails) {
        this._restoreFails := fails
    }

    ; 마지막으로 붙여넣기 직전에 올라간 내용
    LastPublished {
        get => this.Published.Length ? this.Published[this.Published.Length] : ""
    }

    ; --- ClipboardService 와 동일한 API ---
    BeginSession() {
        this._Mark("BeginSession", "")
        return { Changed: false, Seq: this._sequence }
    }

    PublishText(session, text) {
        this._BeginWrite(session)
        this.Published.Push({ Kind: "Text", Text: text, Html: "" })
        this._Mark("PublishText", text)
    }

    PublishHtml(session, html, plainText := "") {
        this._BeginWrite(session)
        this.Published.Push({ Kind: "Html", Text: plainText, Html: html })
        this._Mark("PublishHtml", html)
    }

    AssertUnchanged(session) {
        if (session.Seq != this._sequence)
            throw I18n.Err("dom.clipChangedDuringDraft")
    }

    _BeginWrite(session) {
        this.AssertUnchanged(session)
        session.Changed := true
        this._sequence++
        session.Seq := this._sequence
    }

    Restore(session) {
        if (session.Seq != this._sequence) {
            this._Mark("RestoreSkipped", "")
            return false
        }
        if (this._restoreFails) {
            session.RestoreError := Error("clipboard is busy")
            this._Mark("RestoreFailed", "")
            return false
        }
        this._Mark("Restore", "")
        return true
    }

    GetHtmlFragment() {
        this._Mark("GetHtmlFragment", "")
        return this._fragment
    }

    SetText(text) {
        this._text := text
        this._sequence++
    }

    GetText() {
        this._Mark("GetText", "")
        return this._text
    }

    History {
        get => this._history.Clone()
    }

    ClearHistory() {
        this._history := []
        this.Published := []
    }

    ; --- 내부 ---
    _Mark(op, arg) {
        this._history.Push({ Op: op, Size: StrLen(arg) })
        if (this._timeline is Array)
            this._timeline.Push({ Src: "clip", Op: op, Arg: arg })
    }
}
