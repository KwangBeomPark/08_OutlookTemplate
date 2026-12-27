#Requires AutoHotkey v2.0

; ==============================================================================
; tests/fixtures/FakeWindowDriver.ahk - Outlook 없이 키 순서를 검증하는 가짜 드라이버
;
; docs/ARCHITECTURE.md §2.7. WindowDriver 와 **같은 공개 API** 를 갖되 OS 를 건드리지
; 않고 호출 이력만 남긴다. 어댑터 테스트가 이걸 주입해서
;   "^f 를 보내고 → 900ms 기다리고 → To 를 붙여넣고 → 칩을 확정하고 → ..."
; 를 실제 Outlook 없이 밀리초 단위로 검증한다.
;
; ★ 발송 키 차단은 자기 구현을 두지 않고 WindowDriver.IsSendKeystroke 를 그대로 쓴다.
;   가짜가 따로 판단하면 진짜 가드의 버그를 어댑터 테스트가 못 잡는다.
;   가드 자체는 tests/test_windowdriver.ahk 가 직접 검증한다.
; ==============================================================================

class FakeWindowDriver {
    ; --- 기록 ---
    ; History 는 아래쪽에 getter 로 정의한다. 여기에 필드로도 선언하면
    ; "Property is read-only" 로 터진다 (AHK v2: 같은 이름의 필드와 프로퍼티 충돌).
    SentKeys := []          ; 보낸 키 문자열만 순서대로
    Waits := []             ; 대기한 밀리초만 순서대로
    Activations := []       ; Activate 를 부른 hwnd 순서대로

    ; --- 시뮬레이션 상태 ---
    _windows := Map()       ; hwnd -> { Class, Title }
    _active := 0
    _modifiersHeld := false
    _escPressed := false
    _activateFails := false
    _onWait := ""           ; Wait 가 불릴 때마다 실행할 콜백 (창이 바뀌는 상황 재현용)
    _waitCount := 0

    EscCancels := true
    DefaultActivateTimeoutMs := 1500

    __New(options := "") {
        if (IsObject(options)) {
            if options.HasProp("EscCancels")
                this.EscCancels := options.EscCancels
            if options.HasProp("DefaultActivateTimeoutMs")
                this.DefaultActivateTimeoutMs := options.DefaultActivateTimeoutMs
        }
    }

    ; ==========================================================================
    ; 테스트가 상황을 꾸미는 메서드 (진짜 드라이버에는 없다)
    ; ==========================================================================
    AddWindow(hwnd, winClass, title := "") {
        this._windows[hwnd] := { Class: winClass, Title: title }
        if (this._active = 0)
            this._active := hwnd
        return hwnd
    }

    SetActive(hwnd) {
        this._active := hwnd
    }

    SetModifiersHeld(held) {
        this._modifiersHeld := held
    }

    SetEscPressed(pressed) {
        this._escPressed := pressed
    }

    SetActivateFails(fails) {
        this._activateFails := fails
    }

    ; Wait 가 n 번째로 불릴 때 상황을 바꾼다. 팝아웃 창이 뜨는 순간 재현용.
    OnWait(callback) {
        this._onWait := callback
    }

    TotalWaitMs {
        get {
            total := 0
            for ms in this.Waits
                total += ms
            return total
        }
    }

    ; 보낸 키를 하나로 이어 붙여 순서를 통째로 비교할 때 쓴다
    KeyTrace(delim := " ") {
        out := ""
        for idx, k in this.SentKeys
            out .= (idx = 1 ? "" : delim) . k
        return out
    }

    ; ==========================================================================
    ; WindowDriver 와 동일한 공개 API
    ; ==========================================================================

    ; ---- 창 조회 ----
    FindWindow(spec) {
        for hwnd, info in this._windows {
            if InStr(spec, info.Class)
                return hwnd
            if (info.Title != "" && InStr(spec, info.Title))
                return hwnd
        }
        return 0
    }

    ActiveWindow() => this._active

    WindowClass(hwnd) {
        return this._windows.Has(hwnd) ? this._windows[hwnd].Class : ""
    }

    WindowTitle(hwnd) {
        return this._windows.Has(hwnd) ? this._windows[hwnd].Title : ""
    }

    IsActive(hwnd) {
        return (hwnd != 0 && this._active = hwnd)
    }

    ; ---- 창 조작 ----
    Activate(hwnd, timeoutMs := 0) {
        this.Activations.Push(hwnd)
        this._Record("Activate", hwnd, "", timeoutMs)
        if (this._activateFails)
            return false
        if !this._windows.Has(hwnd)
            return false
        this._active := hwnd
        return true
    }

    ; ---- 입력 ----
    SendKeys(hwnd, keys) {
        if WindowDriver.IsSendKeystroke(keys)
            throw Error("INV-01 위반: 발송 키를 차단했습니다 - " . keys)
        this._RequireActive(hwnd, "SendKeys")
        this.SentKeys.Push(keys)
        this._Record("SendKeys", hwnd, keys, 0)
    }

    ; 리터럴 텍스트에는 키 조합 검사를 걸지 않는다. {Raw} 에서 "!s" 는 글자다.
    ; 줄바꿈만 막는다 ({Raw} 가 Enter 입력으로 바꾸므로). 진짜 드라이버와 같은 규칙이다.
    SendText(hwnd, text) {
        if (InStr(text, "`n") || InStr(text, "`r"))
            throw Error("INV-07 위반: 줄바꿈이 든 텍스트는 보낼 수 없습니다 - " . text)
        this._RequireActive(hwnd, "SendText")
        this.SentKeys.Push("{Raw}" . text)
        this._Record("SendText", hwnd, text, 0)
    }

    Paste(hwnd) {
        this._RequireActive(hwnd, "Paste")
        this.SentKeys.Push("^v")
        this._Record("Paste", hwnd, "^v", 0)
    }

    SendCommit(hwnd, recheck := "") {
        if IsObject(recheck)
            recheck.Call()
        if (this._modifiersHeld)
            throw Error("INV-06 위반: 수정키가 눌린 상태에서 Enter 를 보내려 했습니다")
        this._RequireActive(hwnd, "SendCommit")
        this.ReleaseModifiers()
        this.SentKeys.Push("{Enter}")
        this._Record("SendCommit", hwnd, "{Enter}", 0)
    }

    ; ---- 대기 ----
    Wait(ms, guardHwnd := 0) {
        this._waitCount++
        if (this._onWait != "")
            (this._onWait)(this, this._waitCount)

        if (guardHwnd != 0 && !this.IsActive(guardHwnd))
            throw Error("대기 중 대상 창이 활성에서 벗어났습니다 (hwnd " . guardHwnd . ")")
        if (this.EscCancels && this._escPressed)
            throw Error("사용자가 Esc 로 취소했습니다")

        this.Waits.Push(ms)
        this._Record("Wait", guardHwnd, ms, ms)      ; 진짜처럼 Arg 가 기다린 시간이다
    }

    WaitFor(conditionFn, timeoutMs, pollMs := 25) {
        this._Record("WaitFor", 0, "", timeoutMs)
        return conditionFn.Call() ? true : false
    }

    ; ---- 수정키 ----
    WaitModifiersReleased(timeoutMs := 3000) {
        this._Record("WaitModifiersReleased", 0, "", timeoutMs)
        return !this._modifiersHeld
    }

    ReleaseModifiers() {
        this._Record("ReleaseModifiers", 0, "", 0)
    }

    ; ---- 이력 ----
    History {
        get => this._history.Clone()
    }

    ClearHistory() {
        this._history := []
        this.SentKeys := []
        this.Waits := []
        this.Activations := []
    }

    ; ==========================================================================
    ; 내부
    ; ==========================================================================
    _history := []
    _timeline := ""

    ; 클립보드와 **공유하는** 순서 기록을 붙인다.
    ; 버그 C(붙여넣기 전에 복원하는 레이스)는 두 객체의 호출이 섞인 순서를 봐야 잡힌다.
    SetTimeline(timeline) {
        this._timeline := timeline
    }

    _Record(op, hwnd, arg, ms) {
        this._history.Push({ Op: op, Hwnd: hwnd, Arg: arg, Ms: ms })
        if (this._timeline is Array)
            this._timeline.Push({ Src: "drv", Op: op, Arg: arg, Ms: ms })
    }

    ; 포커스를 되찾지 않는다. 잃었으면 중단 사유다.
    _RequireActive(hwnd, op) {
        if !this.IsActive(hwnd) {
            throw Error(op . ": 대상 창이 활성이 아닙니다 (hwnd " . hwnd
                . ", 현재 활성 " . this._active . "). 포커스를 되찾지 않고 중단합니다.")
        }
    }
}
