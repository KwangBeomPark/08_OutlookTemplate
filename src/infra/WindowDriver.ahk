#Requires AutoHotkey v2.0

; ==============================================================================
; infra/WindowDriver.ahk - 창·키보드·대기에 대한 유일한 OS 경계
;
; 계층: L0 인프라. 다른 어떤 파일도 #Include 하지 않는다 (ARCHITECTURE.md §2.1).
; 도메인·UI·설정을 알지 못하고, 전역 변수를 만들지 않는다. 상태는 인스턴스가 가진다.
;
; 앱의 다른 코드는 Send / WinActivate / Sleep 을 직접 부르지 않고 전부 이 클래스를 거친다.
; 경계를 하나로 모으는 이유:
;   1. 발송 금지 불변 조건(INV-01)을 한 곳에서 물리적으로 강제할 수 있다
;   2. 테스트에서 가짜 드라이버로 통째 교체해 Outlook 없이 키 순서를 검증할 수 있다
;
; 이 파일이 막는 핵심 결함:
;   - 기존 SendSafely 는 대상 창이 활성이 아니면 WinActivate 로 되찾아 입력을 이어갔다.
;     전달 창이 새로 떴는데 이전 창을 앞으로 끌어내 거기에 수신자와 본문을 입력한 사고의 원인.
;     이 드라이버는 SendKeys 에서 절대 되찾지 않고 던진다.
;   - 통짜 Sleep 은 대기 중 일어나는 일을 모른다. Wait 은 25ms 로 쪼개 매 구간 확인한다.
;
; 확인하는 것과 확인하지 못하는 것 (안전하다고 단정하지 않는다):
;   확인함  : 보내기 직전 대상 hwnd 가 OS 상 활성 창인지, 키 문자열이 발송 키 패턴인지,
;             수정키가 물리적으로 떨어졌는지.
;   확인못함: 활성 창 안에서 "어느 컨트롤" 에 포커스가 있는지. 키보드와 클립보드만으로는
;             [보내기] 버튼에 포커스가 놓였는지 증명할 수 없다. 그래서 맨 Enter 는
;             SendKeys 에서 전부 차단하고 SendCommit 한 경로로만 보낸다. 이 차단은
;             "문자열 패턴" 기준이라 AHK 가 해석하는 모든 표기를 다 잡는다고 보장하지 못한다.
;
; 테스트 이음새: 실제 OS 를 건드리는 곳은 _Send / _Sleep / _Now / _KeyPressed /
;   _WinActivate 다섯 개로 모았다. 테스트는 서브클래스에서 이것들을 덮어쓸 수 있다.
; ==============================================================================

; 발송 금지(INV-01) 가드가 막았을 때 던지는 예외. 메시지에도 이름이 드러난다.
class SafetyError extends Error {
}

; 대상 창이 활성에서 벗어났을 때 던지는 예외 (재활성화하지 않고 중단 사유로 본다).
class FocusLostError extends Error {
}

; Esc 로 사용자가 취소했을 때 던지는 예외.
class CancelledError extends Error {
}

class WindowDriver {
    EscCancels := true
    DefaultActivateTimeoutMs := 1500
    _log := []
    static MaxHistory := 1000
    static PollMs := 25

    ; options: { EscCancels: true, DefaultActivateTimeoutMs: 1500 } (객체 또는 Map)
    __New(options := "") {
        if IsObject(options) {
            if (options is Map) {
                if options.Has("EscCancels")
                    this.EscCancels := options["EscCancels"] ? true : false
                if options.Has("DefaultActivateTimeoutMs")
                    this.DefaultActivateTimeoutMs := options["DefaultActivateTimeoutMs"]
            } else {
                if options.HasProp("EscCancels")
                    this.EscCancels := options.EscCancels ? true : false
                if options.HasProp("DefaultActivateTimeoutMs")
                    this.DefaultActivateTimeoutMs := options.DefaultActivateTimeoutMs
            }
        }
    }

    ; ==========================================================================
    ; 1. 이력 (진단과 테스트용). 항상 사본을 돌려준다.
    ; ==========================================================================

    History => this._log.Clone()

    ClearHistory() {
        this._log := []
    }

    _Record(op, hwnd, arg := "") {
        this._log.Push({ Op: op, Hwnd: hwnd, Arg: arg, Ms: A_TickCount })
        if (this._log.Length > WindowDriver.MaxHistory)
            this._log.RemoveAt(1)
    }

    ; ==========================================================================
    ; 2. 창 조회 (부작용 없음). 창이 사라져 예외가 나면 0 / "" 로 돌린다.
    ; ==========================================================================

    ; "ahk_class Outlook Host" 같은 문자열 -> hwnd 또는 0
    FindWindow(spec) {
        try {
            return WinExist(spec)
        } catch {
            return 0
        }
    }

    ; 현재 활성 창 hwnd (없으면 0)
    ActiveWindow() {
        try {
            return WinExist("A")
        } catch {
            return 0
        }
    }

    WindowClass(hwnd) {
        try {
            return WinGetClass("ahk_id " . hwnd)
        } catch {
            return ""
        }
    }

    WindowTitle(hwnd) {
        try {
            return WinGetTitle("ahk_id " . hwnd)
        } catch {
            return ""
        }
    }

    WindowProcessName(hwnd) {
        try return WinGetProcessName("ahk_id " . hwnd)
        return ""
    }

    ; Read the focused Edge document through UI Automation without changing focus or clipboard.
    EdgeFocus(hwnd) {
        if (!this.IsActive(hwnd) || this.WindowProcessName(hwnd) != "msedge.exe")
            return ""
        try {
            uia := this._EdgeAutomation()
            ComCall(6, uia, "Ptr", hwnd, "Ptr*", &root := 0) ; ElementFromHandle
            if !root
                return ""
            root := ComValue(13, root, 1)
            ComCall(8, uia, "Ptr*", &focused := 0) ; GetFocusedElement
            if !focused
                return ""
            node := ComValue(13, focused, 1)
            ComCall(16, uia, "Ptr*", &walker := 0) ; RawViewWalker
            if !walker
                return ""
            walker := ComValue(13, walker, 1)
            element := node
            kind := this._EdgeControlType(element)
            editorKind := kind = 50004 || kind = 50003 || kind = 50026
            document := 0
            loop 64 {
                ComCall(3, uia, "Ptr", ComObjValue(node), "Ptr", ComObjValue(root), "Int*", &atRoot := 0)
                if atRoot {
                    if (!IsObject(document) || !this.IsActive(hwnd))
                        return ""
                    url := this._EdgeDocumentUrl(document)
                    if editorKind
                        info := this._EdgeEditorInfo(element, kind, walker, document)
                    else
                        info := { Element: element, Editable: false }
                    info.Document := document
                    info.Url := url
                    return info
                }
                if (this._EdgeControlType(node) = 50030) { ; Document
                    ; Refuse focus within nested documents, including a message's embedded content.
                    if IsObject(document)
                        return ""
                    document := node
                }
                node := this._EdgeParent(node, walker)
                if !IsObject(node)
                    return ""
            }
        }
        return ""
    }

    SameEdgeDocument(a, b) => this.SameEdgeElement(a, b)

    SameEdgeElement(a, b) {
        ; IUIAutomation::CompareElements compares runtime identities across UIA lookups.
        try {
            uia := this._EdgeAutomation()
            ComCall(3, uia, "Ptr", ComObjValue(a), "Ptr", ComObjValue(b), "Int*", &same := 0)
            return same != 0
        }
        return false
    }

    EdgeEditors(hwnd, document) {
        if (!this.IsActive(hwnd) || this.WindowProcessName(hwnd) != "msedge.exe")
            this._BlockFocus("EdgeEditors", hwnd, "")
        uia := this._EdgeAutomation()
        ComCall(16, uia, "Ptr*", &walker := 0) ; RawViewWalker
        walker := ComValue(13, walker, 1)
        condition := this._EdgeEditorCondition(uia)
        ComCall(6, document, "Int", 4, "Ptr", ComObjValue(condition), "Ptr*", &found := 0) ; FindAll descendants
        found := ComValue(13, found, 1)
        ComCall(3, found, "Int*", &count := 0) ; IUIAutomationElementArray::Length
        editors := []
        loop count {
            ComCall(4, found, "Int", A_Index - 1, "Ptr*", &element := 0) ; GetElement
            element := ComValue(13, element, 1)
            info := this._EdgeEditorInfo(element, this._EdgeControlType(element), walker, document)
            if info.Editable {
                ComCall(38, element, "Int*", &offscreen := 0) ; CurrentIsOffscreen
                ComCall(27, element, "Int*", &canFocus := 0) ; CurrentIsKeyboardFocusable
                ComCall(28, element, "Int*", &enabled := 0) ; CurrentIsEnabled
                info.Visible := !offscreen
                info.Focusable := canFocus && enabled
                editors.Push(info)
            }
        }
        return editors
    }

    EdgeRecipientChipCount(well) {
        if (this._EdgeRecipientField(well) = "")
            return -1
        static groups := this._EdgePropertyCondition(this._EdgeAutomation(), 30003, 3, 50026)
        ComCall(6, well, "Int", 4, "Ptr", ComObjValue(groups), "Ptr*", &found := 0)
        found := ComValue(13, found, 1)
        ComCall(3, found, "Int*", &count := 0)
        chips := 0
        loop count {
            ComCall(4, found, "Int", A_Index - 1, "Ptr*", &element := 0)
            element := ComValue(13, element, 1)
            if RegExMatch(this._EdgeAutomationId(element), "i)^REK[0-9A-F]+$")
                chips += 1
        }
        return chips
    }

    EdgeControlInDocument(element, document) {
        try {
            ComCall(16, this._EdgeAutomation(), "Ptr*", &walker := 0) ; RawViewWalker
            walker := ComValue(13, walker, 1)
            node := element
            loop 64 {
                node := this._EdgeParent(node, walker)
                if !IsObject(node)
                    return false
                if (this._EdgeControlType(node) = 50030)
                    return this.SameEdgeDocument(node, document)
            }
        }
        return false
    }

    FocusEdgeEditor(hwnd, element) {
        if (this.IsActive(hwnd) && this.WindowProcessName(hwnd) = "msedge.exe") {
            ; SetFocus can fail while the draft is opening. The caller checks actual focus.
            try ComCall(3, element)
        }
    }

    _EdgeEditorInfo(element, kind, walker, document) {
        info := { Element: element, Name: "", LabelName: ""
            , Container: 0, ContainerName: "", RecipientField: "", Editable: false }
        if (kind = 50026) { ; Outlook can expose an empty recipient input as a focusable Group.
            parent := this._EdgeParent(element, walker)
            if (!IsObject(parent) || this._EdgeControlType(parent) != 50026)
                return info
            info.RecipientField := this._EdgeRecipientField(parent)
            if (info.RecipientField = "")
                return info
            ComCall(27, element, "Int*", &canFocus := 0) ; CurrentIsKeyboardFocusable
            ComCall(28, element, "Int*", &enabled := 0) ; CurrentIsEnabled
            if (!canFocus || !enabled)
                return info
            info.Container := parent
            info.ContainerName := this._EdgeName(parent)
        }
        info.Name := this._EdgeName(element)
        try {
            ComCall(44, element, "Ptr*", &label := 0) ; CurrentLabeledBy
            if label
                info.LabelName := this._EdgeName(ComValue(13, label, 1))
        }
        node := element
        loop 64 {
            node := this._EdgeParent(node, walker)
            if !IsObject(node)
                return info
            type := this._EdgeControlType(node)
            if (type = 50030) { ; Document
                info.Editable := this.SameEdgeDocument(node, document)
                return info
            }
            if (type = 50026 && info.RecipientField = "") {
                recipientField := this._EdgeRecipientField(node)
                if (recipientField != "") {
                    ; The same picker can alternate between Group and Edit while typing.
                    info.RecipientField := recipientField
                    info.Container := node
                    info.ContainerName := this._EdgeName(node)
                }
            }
            if (kind = 50004 && type = 50003 && !IsObject(info.Container)) {
                info.Container := node
                info.ContainerName := this._EdgeName(node)
            }
        }
        return info
    }

    _EdgeRecipientField(group) {
        if RegExMatch(this._EdgeAutomationId(group), "i)^MSG_[A-Z0-9+/=_-]+_(TO|CC)$", &match)
            return StrUpper(SubStr(match[1], 1, 1)) . StrLower(SubStr(match[1], 2))
        return ""
    }

    _EdgeAutomationId(element) {
        ComCall(29, element, "Ptr*", &id := 0) ; CurrentAutomationId
        return WindowDriver._ReadBstr(id)
    }

    _EdgeParent(node, walker) {
        ComCall(3, walker, "Ptr", ComObjValue(node), "Ptr*", &parent := 0)
        return parent ? ComValue(13, parent, 1) : 0
    }

    _EdgeEditorCondition(uia) {
        static condition := 0
        if !condition {
            edit := this._EdgePropertyCondition(uia, 30003, 3, 50004) ; VT_I4 Edit
            combo := this._EdgePropertyCondition(uia, 30003, 3, 50003) ; VT_I4 ComboBox
            group := this._EdgePropertyCondition(uia, 30003, 3, 50026) ; VT_I4 Group
            focusable := this._EdgePropertyCondition(uia, 30009, 11, -1) ; VT_BOOL IsKeyboardFocusable

            ComCall(25, uia, "Ptr", ComObjValue(group), "Ptr", ComObjValue(focusable)
                , "Ptr*", &focusableGroup := 0) ; CreateAndCondition
            focusableGroup := ComValue(13, focusableGroup, 1)
            ComCall(28, uia, "Ptr", ComObjValue(edit), "Ptr", ComObjValue(combo)
                , "Ptr*", &textEditors := 0) ; CreateOrCondition
            textEditors := ComValue(13, textEditors, 1)
            ComCall(28, uia, "Ptr", ComObjValue(textEditors), "Ptr", ComObjValue(focusableGroup)
                , "Ptr*", &combined := 0)
            condition := ComValue(13, combined, 1)
        }
        return condition
    }

    _EdgePropertyCondition(uia, property, variantType, value) {
        ; CreatePropertyCondition takes a VARIANT by value. Win64 passes a pointer to a copy.
        if (A_PtrSize = 8) {
            variant := Buffer(24, 0)
            NumPut("UShort", variantType, variant, 0)
            NumPut("Int", value, variant, 8)
            ComCall(23, uia, "Int", property, "Ptr", variant, "Ptr*", &condition := 0)
        } else {
            ComCall(23, uia, "Int", property, "UInt", variantType, "UInt", 0
                , "Int", value, "UInt", 0, "Ptr*", &condition := 0)
        }
        return ComValue(13, condition, 1)
    }

    _EdgeAutomation() {
        static uia := ComObject("{FF48DBA4-60EF-4201-AA87-54103EEF594E}", "{30CBE57D-D9D0-452A-AB13-7AC5AC4825EE}")
        return uia
    }

    _EdgeControlType(element) {
        ComCall(21, element, "Int*", &kind := 0) ; CurrentControlType
        return kind
    }

    _EdgeName(element) {
        ComCall(23, element, "Ptr*", &name := 0) ; CurrentName
        return WindowDriver._ReadBstr(name)
    }

    _EdgeDocumentUrl(document) {
        ; Chromium exposes a document's committed URL through its Value pattern.
        for property in [30045, 30093] { ; Value.Value, LegacyIAccessible.Value
            value := Buffer(A_PtrSize = 8 ? 24 : 16, 0)
            try {
                ComCall(10, document, "Int", property, "Ptr", value) ; GetCurrentPropertyValue
                if (NumGet(value, 0, "UShort") = 8) { ; VT_BSTR
                    bstr := NumGet(value, 8, "Ptr")
                    if bstr {
                        url := StrGet(bstr, "UTF-16")
                        if (url != "")
                            return url
                    }
                }
            } finally {
                DllCall("OleAut32\VariantClear", "Ptr", value)
            }
        }
        return ""
    }

    static _ReadBstr(value) {
        if !value
            return ""
        try return StrGet(value, "UTF-16")
        finally DllCall("OleAut32\SysFreeString", "Ptr", value)
    }

    IsActive(hwnd) {
        if !hwnd
            return false
        try {
            return WinActive("ahk_id " . hwnd) ? true : false
        } catch {
            return false
        }
    }

    ; ==========================================================================
    ; 3. 창 조작
    ; ==========================================================================

    ; timeoutMs 0 이면 기본값. 활성화에 성공하면 true.
    ; 창을 다시 잡는 판단은 이 메서드를 부르는 위 계층(어댑터)이 명시적으로 한다.
    Activate(hwnd, timeoutMs := 0) {
        limit := (timeoutMs > 0) ? timeoutMs : this.DefaultActivateTimeoutMs
        ok := false
        if hwnd
            ok := this._WinActivate(hwnd, limit)
        this._Record("Activate", hwnd, ok ? "ok" : "fail")
        return ok
    }

    ; ==========================================================================
    ; 4. 입력 (전부 가드를 거친다)
    ; ==========================================================================

    ; 발송 키 또는 맨 {Enter}/{Return} 이면 던진다.
    ; hwnd 가 활성이 아니면 던진다. 재활성화하지 않는다.
    SendKeys(hwnd, keys) {
        this._GuardedSend("SendKeys", hwnd, keys, keys)
    }

    ; 리터럴 텍스트. {Raw} 로 보내 특수문자 해석을 막는다.
    ; 다만 방어적으로 발송 키 검사도 거친다. 그래서 "!s" 처럼 보이는 글자열이나
    ; 줄바꿈이 든 텍스트는 던진다 (본문 줄바꿈은 HTML 템플릿의 <br> 로 처리한다. INV-07).
    ; 리터럴 텍스트를 {Raw} 로 보낸다.
    ;
    ; ★ 리터럴 본문에 키 조합 검사를 적용하지 않는다.
    ;   {Raw} 모드에서 "!s" 는 느낌표와 s 라는 **글자**이지 Alt+S 가 아니다.
    ;   여기에 IsSendKeystroke 를 걸면 "Hi!so" 나 폴란드어 문장 같은 정상 본문을
    ;   발송 키로 오인해 거부한다(구현자가 스스로 신고한 오탐).
    ;
    ;   대신 줄바꿈만 막는다. {Raw} 는 `n 과 `r 을 **실제 Enter 입력**으로 바꾸므로
    ;   그건 INV-07 위반이고 수신자 칸에서는 칩 확정까지 일으킨다.
    ;   여백이 필요하면 HTML 템플릿의 <br> 로 처리한다.
    SendText(hwnd, text) {
        text := String(text)
        if (text = "")
            return

        if (InStr(text, "`n") || InStr(text, "`r"))
            this._BlockSafety("SendText", hwnd, text
                , "INV-07 violation: text containing line breaks cannot be sent. In {Raw} a line break becomes an Enter keystroke")

        if !this.IsActive(hwnd)
            this._BlockFocus("SendText", hwnd, text)

        this._Send("{Raw}" . text)
        this._Record("SendText", hwnd, text)
    }

    Paste(hwnd) {
        this._GuardedSend("Paste", hwnd, "^v", "^v")
    }

    ; 수신자 칩 확정용 {Enter}. 맨 Enter 를 내보낼 수 있는 유일한 공개 경로.
    ; 수정키가 물리적으로 눌려 있으면 OS 가 Ctrl+Enter(즉시 발송)로 합성할 수 있으므로
    ; 먼저 떨어질 때까지 기다리고, 안 떨어지면 보내지 않고 던진다 (INV-06).
    SendCommit(hwnd, recheck := "") {
        if !this.IsActive(hwnd)
            this._BlockFocus("SendCommit", hwnd, "{Enter}")

        if !this.WaitModifiersReleased()
            this._BlockSafety("SendCommit", hwnd, "{Enter}", "", "dom.wdModifierHeld")

        this.ReleaseModifiers()

        ; 수정키를 기다리는 동안 창이 바뀌었을 수 있으니 보내기 직전에 한 번 더 본다.
        if !this.IsActive(hwnd)
            this._BlockFocus("SendCommit", hwnd, "{Enter}")

        if IsObject(recheck)
            recheck.Call()
        if !this.IsActive(hwnd)
            this._BlockFocus("SendCommit", hwnd, "{Enter}")
        if this._AnyModifierDown()
            this._BlockSafety("SendCommit", hwnd, "{Enter}", "", "dom.wdModifierHeld")
        this._Send("{Enter}")
        this._Record("SendCommit", hwnd, "{Enter}")
    }

    ; 모든 키 입력의 공통 가드. checkStr 은 검사용, sendStr 은 실제로 보낼 문자열.
    ; 순서: 발송 키 검사(순수) -> 활성 창 검사 -> 전송. 활성이 아니어도 되찾지 않는다.
    _GuardedSend(op, hwnd, checkStr, sendStr) {
        if WindowDriver.IsSendKeystroke(checkStr) {
            if WindowDriver.ContainsBareEnter(checkStr)
                this._BlockSafety(op, hwnd, checkStr
                    , "INV-01 violation: Enter cannot be sent with SendKeys. Use SendCommit to confirm a recipient - " . checkStr)
            this._BlockSafety(op, hwnd, checkStr
                , "INV-01 violation: a send keystroke was blocked - " . checkStr)
        }

        if !this.IsActive(hwnd)
            this._BlockFocus(op, hwnd, checkStr)

        this._Send(sendStr)
        this._Record(op, hwnd, checkStr)
    }

    ; msgKey: 사용자가 일으킬 수 있는 차단(수정키를 누르고 있음 등)은 글자 표 키를 단다 - 화면이
    ;   ErrText 로 그 사람의 언어로 보인다. 키가 없으면 개발자용 영어 글(코드의 불변식 위반)이다.
    _BlockSafety(op, hwnd, arg, msg, msgKey := "") {
        this._Record("Blocked:" . op, hwnd, arg)
        if (msgKey != "") {
            e := SafetyError("[SafetyError] " . Lang("ko").Tr(msgKey))
            e.MsgKey := msgKey
            e.MsgArgs := []
            throw e
        }
        throw SafetyError("[SafetyError] " . msg)
    }

    _BlockFocus(op, hwnd, arg) {
        this._Record("Blocked:" . op, hwnd, arg)
        e := FocusLostError("[FocusLostError] " . Lang("ko").Tr("dom.wdFocusLostSend", hwnd))
        e.MsgKey := "dom.wdFocusLostSend"
        e.MsgArgs := [hwnd]
        throw e
    }

    ; ==========================================================================
    ; 5. 대기 (취소 가능)
    ; ==========================================================================

    ; 25ms 단위로 쪼개 대기한다. 매 구간마다
    ;   - guardHwnd 가 0 이 아니고 그 창이 활성에서 벗어났으면 즉시 던진다
    ;   - EscCancels 이고 Esc 가 물리적으로 눌려 있으면 즉시 던진다
    ; guardHwnd 가 0 이면 창을 보지 않는다.
    Wait(ms, guardHwnd := 0) {
        start := this._Now()
        this._Record("Wait", guardHwnd, ms)
        while true {
            if (guardHwnd && !this.IsActive(guardHwnd)) {
                e := FocusLostError("[FocusLostError] " . Lang("ko").Tr("dom.wdFocusLostWait", guardHwnd))
                e.MsgKey := "dom.wdFocusLostWait"
                e.MsgArgs := [guardHwnd]
                throw e
            }
            if (this.EscCancels && this._KeyPressed("Esc")) {
                e := CancelledError("[CancelledError] " . Lang("ko").Tr("dom.wdCancelled"))
                e.MsgKey := "dom.wdCancelled"
                e.MsgArgs := []
                throw e
            }

            remaining := ms - (this._Now() - start)
            if (remaining <= 0)
                break
            this._Sleep(Min(WindowDriver.PollMs, remaining))
        }
    }

    ; conditionFn() 이 참이 될 때까지 pollMs 간격으로 확인한다. 참이면 true, 시간 초과면 false.
    WaitFor(conditionFn, timeoutMs, pollMs := 25) {
        if (pollMs < 1)
            pollMs := 1
        start := this._Now()
        while true {
            if conditionFn()
                return true
            remaining := timeoutMs - (this._Now() - start)
            if (remaining <= 0)
                return false
            this._Sleep(Min(pollMs, remaining))
        }
    }

    ; ==========================================================================
    ; 6. 수정키 (INV-06)
    ; ==========================================================================

    ; 물리 키 상태를 보고 수정키가 모두 떨어질 때까지 기다린다. 떨어지면 true, 시간 초과면 false.
    WaitModifiersReleased(timeoutMs := 3000) {
        start := this._Now()
        while true {
            if !this._AnyModifierDown()
                return true
            if ((this._Now() - start) >= timeoutMs)
                return false
            this._Sleep(WindowDriver.PollMs)
        }
    }

    ; 논리적 수정키 상태를 해제한다. 물리 키 상태는 바꾸지 못한다 (그건 WaitModifiersReleased).
    ReleaseModifiers() {
        this._Send("{Ctrl up}{Alt up}{Shift up}{LWin up}{RWin up}")
        this._Record("ReleaseModifiers", 0, "")
    }

    _AnyModifierDown() {
        for k in ["LShift", "RShift", "LCtrl", "RCtrl", "LAlt", "RAlt", "LWin", "RWin"] {
            if this._KeyPressed(k)
                return true
        }
        return false
    }

    ; ==========================================================================
    ; 7. 순수 함수 (정적). 창도 OS 도 건드리지 않는다.
    ; ==========================================================================

    ; 맨 Enter 가 들어 있는가. Ctrl+Enter 등 수정키 조합의 Enter 도 포함한다.
    ; 표기: {Enter} {Return} {NumpadEnter} (뒤에 개수/down/up 이 붙어도 포함),
    ;       {vk0D} {sc01C} {sc11C}, 그리고 문자열 안의 실제 줄바꿈 문자(`n, `r).
    ; 중괄호가 없는 단어(예: "Entertainment")는 키 이름이 아니므로 해당하지 않는다.
    static ContainsBareEnter(keys) {
        keys := String(keys)
        if (InStr(keys, "`n") || InStr(keys, "`r"))
            return true
        s := StrLower(Trim(keys))
        if RegExMatch(s, "\{\s*(?:enter|return|numpadenter)(?:[\s}]|$)")
            return true
        if RegExMatch(s, "\{\s*(?:vk0*d|sc0*1c|sc0*11c)(?:[\s}]|$)")
            return true
        return false
    }

    ; OS 로 내보내기 전에 차단해야 하는 발송 키인가. 대소문자·앞뒤 공백을 무시하고,
    ; 긴 문자열 속에 섞여 있어도 잡는다.
    ;   - 모든 Enter (Ctrl+Enter, Ctrl+Shift+Enter, 맨 Enter 포함)
    ;   - Alt+S : !s  !S  !{s}  !+s  ^!s  그리고  {Alt Down}s
    ; 한계: 문자열 패턴 검사다. AHK 가 해석할 수 있는 모든 표기(예: 임의 vk/sc 코드로 S 를
    ; 지정)를 다 잡는다고 보장하지 않는다.
    static IsSendKeystroke(keys) {
        keys := String(keys)
        if (keys = "")
            return false
        if WindowDriver.ContainsBareEnter(keys)
            return true
        s := StrLower(Trim(keys))
        ; !s, !{s}, !+s 처럼 Alt 접두 뒤 (다른 수정 접두를 건너뛰고) S
        if RegExMatch(s, "![\^+#]*(?:s|\{s(?:[\s}]|$))")
            return true
        ; {Alt Down}s, {LAlt down}{Shift down}s 처럼 Alt 를 누른 채 S
        if RegExMatch(s, "\{[lr]?alt\s+down\}(?:[\^+#]|\{\s*[lr]?(?:ctrl|control|shift|win)\s+down\s*\})*(?:s|\{s(?:[\s}]|$))")
            return true
        return false
    }

    ; ==========================================================================
    ; 8. OS 이음새. 실제 OS 를 건드리는 곳은 여기뿐이다 (테스트에서 덮어쓴다).
    ; ==========================================================================

    _Send(str) {
        Send(str)
    }

    _Sleep(ms) {
        Sleep(ms)
    }

    _Now() {
        return A_TickCount
    }

    ; 물리 키 상태
    _KeyPressed(keyName) {
        return GetKeyState(keyName, "P") ? true : false
    }

    ; WinActivate 후 WinWaitActive 로 확인한다. SendKeys 경로에서는 호출하지 않는다.
    _WinActivate(hwnd, timeoutMs) {
        try {
            WinActivate("ahk_id " . hwnd)
            return WinWaitActive("ahk_id " . hwnd, , timeoutMs / 1000) ? true : false
        } catch {
            return false
        }
    }
}
