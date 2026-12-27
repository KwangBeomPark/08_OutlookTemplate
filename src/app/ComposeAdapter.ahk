#Requires AutoHotkey v2.0

; ==============================================================================
; app/ComposeAdapter.ahk - Outlook 작성 창에 실제로 타이핑하는 순서
;
; 계층: L2 응용. #Include 를 쓰지 않는다(조립 루트가 한다). 전역 변수를 만들지 않는다.
; 창·키보드·대기는 전부 주입받은 WindowDriver 를 거치고, 클립보드는 주입받은 객체
; (ClipboardService: BeginSession / PublishText / PublishHtml / AssertUnchanged / Restore)를 거친다.
; 이 파일은 Send / WinActivate / Sleep / FileRead 를 직접 부르지 않는다.
;
; 기존 OutlookForwarder.ahk 의 치명적 버그 3개를 여기서 고친다.
;   A. 팝아웃 작성 창을 놓침   -> ^f 직후 활성 창을 다시 해석해 그 hwnd 로만 입력한다.
;                                 포커스를 되찾는 Activate 는 어디서도 부르지 않는다.
;   B. Bcc 가 보이면 Tab 이 밀림 -> Tab 횟수를 설정값(CcToBodyTabs)으로 뺀다.
;      (1.4.1 에 BccVisibleExtraTab 을 이 값 하나로 합쳤다 - Bcc 칸을 펼쳐 두면 하나 더 적는다)
;
; 기다리는 시간은 **단계마다 따로**다 (1.4.1). 순서와 이름은 SettingsStore.TimingKeys 그대로:
;   ForwardOpenMs → 받는 사람(ToPasteMs · ToCommitMs) → Tab(CcTabMs)
;   → 참조(CcPasteMs · CcCommitMs) → Tab × n(BodyTabMs) → BodyReadyMs → BodyPasteMs
;   → 붙여넣기 → ClipboardRestoreMs
;   C. WebView2 의 비동기 붙여넣기 중 클립보드를 복원함 -> 복원 전에 ClipboardRestoreMs 만큼 기다린다.
;
; 확인하는 것과 확인하지 못하는 것:
;   NewOutlookAdapter  - 창만 확인한다. 입력 칸은 보지 못하고 정한 횟수만큼 Tab 을 누른다.
;   EdgeOutlookAdapter - 메일 문서와 입력 칸(받는 사람 · 참조 · 본문)을 UI Automation 으로 확인하고,
;                        확인하지 못하면 멈춘다. 위의 Tab 횟수와 전달 키 설정은 쓰지 않는다.
;   어느 쪽도 "넣은 내용이 맞다" 는 증명하지 못한다. 그래서 결과의 Verified 는 언제나 false 이고,
;   완료 문구도 사람이 수신자와 본문을 확인해야 한다는 것이 드러나게 쓴다.
;
; 실패 처리: 이미 입력된 내용을 되돌리려 하지 않는다. 작성 중인 초안이 Outlook 에 남아
; 있을 수 있으므로 DraftLeftOpen 으로 알리고 사람이 직접 확인하게 한다.
; ==============================================================================

; FillDraft / Execute 가 실패할 때 던지는 예외. 결과 객체를 Result 에 담는다.
; 메시지에는 원인 메시지가 그대로 들어간다(예: "[FocusLostError] ...", "Classic Outlook ...").
class ComposeError extends Error {
    Result := ""   ; { Ok, Stage, Message, Notice, ComposeHwnd, DraftLeftOpen, Verified }
    Cause := ""    ; 원래 던져진 값(SafetyError / FocusLostError / CancelledError 등)
    ActiveClass := ""   ; 멈춘 순간 앞에 있던 창의 클래스
    Trace := ""    ; 멈춘 자리의 진단 글 (ComposeTrace). 주소 · 제목 · 본문은 들어가지 않는다
}

; 멈춘 자리를 표시한 FocusLostError. 여러 자리가 같은 안내 글을 쓰므로 진단은 check 로 구분한다.
;   check : 코드 안의 자리 이름. 자리마다 다르게 짓는다 (시험이 본다)
;   detail: 개수와 칸 종류만. 메일 주소 · 제목 · 칸의 글자 · URL 은 넣지 않는다
StopError(check, text, detail := "") {
    e := FocusLostError(text)
    e.Check := check
    e.Detail := detail
    return e
}

; 멈춘 전달의 진단 글. 사람이 [진단 내용 복사] 를 누를 때만 밖으로 나간다 - 파일로 쓰지 않는다.
; ★ 오류의 글(Message)은 넣지 않는다 (경로 등이 섞일 수 있다). 키는 이 앱이 정한 조작 키만 적고,
;   글자를 치는 연산(SendText)은 이름만 적는다.
;   history: WindowDriver.History ({ Op, Arg, Ms }) - 이번 전달의 것만
ComposeTrace(client, result, cause, activeClass, history) {
    out := "client: " . client . "`nstage: " . result.Stage . "`nerror: " . (IsObject(cause) ? Type(cause) : "-")
    for prop in ["Check", "Detail", "MsgKey", "Number"] {
        if (IsObject(cause) && HasProp(cause, prop) && String(cause.%prop%) != "")
            out .= " | " . cause.%prop%
    }
    if (cause is Error && !HasProp(cause, "Check") && !HasProp(cause, "MsgKey") && cause.What != "")
        out .= " | " . cause.What
    ; 창 클래스에 다른 프로그램의 이름이 붙는 형식(HwndWrapper[이름;...])은 앞부분만 적는다
    activeClass := RegExReplace(activeClass, "\[.*")
    out .= "`nactive window: " . (activeClass = "" ? "-" : activeClass) . "`nsteps (ms from start):"
    i := 1
    while (i <= history.Length) {
        entry := history[i]
        shown := RegExMatch(entry.Op, "^(?:Blocked:)?SendKeys$|^Wait$") ? " " . entry.Arg : ""
        same := 1
        while (i + same <= history.Length && history[i + same].Op = entry.Op && history[i + same].Arg == entry.Arg)
            same += 1
        out .= "`n  " . (entry.Ms - history[1].Ms) . "  " . entry.Op . shown . (same > 1 ? " x" . same : "")
        i += same
    }
    return out
}

; 멈춘 전달을 사람에게 어떻게 말할지 정한다. 화면은 없다 - 루트가 Text 를 보여 주고,
; OfferTiming 이면 [입력 속도 설정], OfferTrace 이면 [진단 내용 복사] 단추를 덧붙인다.
;   result: ComposeError.Result ({ Stage, Message, ... })
;   cause : ComposeError.Cause (던져진 원래 오류, 없으면 "")
; 규칙:
;   * 사전 검사 실패: 메시지만 (단계 이름 없음, 단추 없음)
;   * 사용자가 Esc 로 직접 멈춤 (CancelledError): 취소 메시지만 - "멈췄습니다" 제목도 단추도 없다
;   * 그 밖의 단계: 첫 줄에 단계 이름, 진단 복사 단추. 속도 단추는 원인이 **긍정적으로 표시된 경우에만** (TimingFix) -
;     OpenCompose 에서 전달 창이 제때 뜨지 않았다 (root.noWindowAfter). 사용자가 다른 창으로 옮겨 간 것(WindowDriver 의
;     초점 검사), 클립보드 사용 중 · 수정키 눌림 (SafetyError), Classic Outlook 같은 것은 시간을 늘려도 그대로다.
; 메시지에는 ComposeAdapter._Fail 이 이미 "초안이 남아 있을 수 있다" 를 붙여 두었다 - 다시 붙이지 않는다.
ComposeFailureView(result, cause, useLang) {
    msg := String(result.Message)
    if (IsObject(cause) && cause is CancelledError)
        return { Text: msg, OfferTiming: false, OfferTrace: false }
    switch String(result.Stage) {
        case "OpenCompose": step := useLang.Tr("root.stepOpenCompose")
        case "To": step := useLang.Tr("root.stepTo")
        case "Cc": step := useLang.Tr("root.stepCc")
        case "NavigateBody": step := useLang.Tr("root.stepNavigateBody")
        case "Body": step := useLang.Tr("root.stepBody")
        default: return { Text: msg, OfferTiming: false, OfferTrace: false }
    }
    text := useLang.Tr("root.stoppedAt", step) . "`n`n" . msg
    if (IsObject(cause) && HasProp(cause, "TimingFix") && cause.TimingFix && String(result.Stage) = "OpenCompose")
        return { Text: text . "`n`n" . useLang.Tr("root.timingHint"), OfferTiming: true, OfferTrace: true }
    return { Text: text, OfferTiming: false, OfferTrace: true }
}

; 끝난 작업에서 사람에게 알릴 것이 있으면 그 글, 없으면 "". 성공할 때마다 창을 띄우지 않는다.
;   result: Execute 가 돌려준 것. 전달 · 붙여넣기가 아니면 결과 객체가 아닐 수 있다.
ComposeNoticeView(result, useLang) {
    if (!IsObject(result) || !HasProp(result, "Notice") || result.Notice = "")
        return ""
    return useLang.Tr("root.doneWithNotice", result.Notice)
}

; 클립보드를 되돌리다 **실패**했을 때의 안내. 사용자가 새로 복사해 되돌리지 않은 것은 실패가 아니다.
ClipboardRestoreNotice(session, useLang) {
    return HasProp(session, "RestoreError") ? useLang.Tr("root.restoreFailed", useLang.ErrText(session.RestoreError)) : ""
}

; ------------------------------------------------------------------------------
; NewOutlookAdapter - New Outlook(웹 기반, 창 클래스 "Outlook Host") 전용
; ------------------------------------------------------------------------------
class NewOutlookAdapter {
    _lang := ""
    Client => "New Outlook"      ; 진단 글에 적는 이름
    static WindowClass := "Outlook Host"
    static UnsupportedClasses := Map("rctrl_renwnd32", "Classic Outlook")

    ; 전부 주입받는다. 여기서 직접 만들지 않는다.
    ; useLang: Lang 객체 (사용자에게 보이는 메시지 글자). 안 주면 한국어다.
    __New(driver, clipboard, settings, useLang := 0) {
        this._lang := IsObject(useLang) ? useLang : Lang("ko")
        this._driver := driver
        this._clipboard := clipboard
        this._settings := settings
    }

    ; 이 어댑터가 다루는 창 클래스인가 (대소문자 무시)
    Matches(winClass) {
        return (String(winClass) = NewOutlookAdapter.WindowClass)
    }

    ; 미지원 클라이언트의 이름. 해당 없으면 "".
    UnsupportedName(winClass) {
        for key, name in NewOutlookAdapter.UnsupportedClasses {
            if (String(winClass) = key)
                return name
        }
        return ""
    }

    ; 키를 보내기 전에 지원하지 못하는 요청을 거른다 (INV-05). 반환: ValidationResult
    CheckSupported(draft) {
        res := ValidationResult()

        if (draft.To.Length = 0)
            res.AddError("To", this._lang.Tr("root.noTo"))
        if (draft.UnknownTokens.Length > 0)
            res.AddError(this._lang.Tr("root.fieldRecipients"), this._lang.Tr("root.unknownTokens", this._JoinList(draft.UnknownTokens, ", ")))
        ; 주소가 아직 없는 그룹이 든 줄은 보내지 않는다 - 그 그룹의 사람들이 빠진 채 나간다.
        if (HasProp(draft, "PendingGroups") && draft.PendingGroups.Length > 0)
            res.AddError(this._lang.Tr("root.fieldRecipients"), this._lang.Tr("root.pendingGroups", this._JoinList(draft.PendingGroups, ", ")))
        if (Trim(draft.MissingBodyId) != "")
            res.AddError(this._lang.Tr("root.fieldBody"), this._lang.Tr("root.missingBodyId", draft.MissingBodyId))

        info := this._InspectActive()
        if (info.Problem != "")
            res.AddError(this._lang.Tr("root.fieldActiveWindow"), info.Problem)

        return res
    }

    ; 실제 작업. 성공하면 결과 객체를 돌려주고, 실패하면 ComposeError 를 던진다.
    ; 순서는 계약서 §2 의 15단계를 그대로 따른다.
    FillDraft(draft) {
        stage := "Precheck"
        draftLeftOpen := false
        composeHwnd := 0
        session := 0
        failure := ""
        failed := false
        activeClass := ""
        note := ""

        ; ---- 1~3. 사전 검사 (키를 하나도 보내기 전) ----
        check := this.CheckSupported(draft)
        if !check.IsValid
            this._Fail("Precheck", this._JoinList(check.Errors, "`n"), 0, false, "")
        info := this._InspectActive()
        if (info.Problem != "")
            this._Fail("Precheck", info.Problem, 0, false, "")
        hwnd := info.Hwnd

        ; 설정값 검증도 키를 보내기 전에 끝낸다 (중간에 숫자 오류로 멈추지 않도록)
        try {
            forwardKey := this._ForwardKey()
            tabCount := Integer(this._settings.Get("CcToBodyTabs"))
            t := this._settings.TimingProfile()
        } catch as cfgErr {
            this._Fail("Precheck", this._lang.Tr("root.cfgUnreadable", this._lang.ErrText(cfgErr)), 0, false, cfgErr)
        }
        if (Trim(forwardKey) = "")
            this._Fail("Precheck", this._lang.Tr("root.noForwardKey"), 0, false, "")
        if (tabCount < 0)
            this._Fail("Precheck", this._lang.Tr("root.negTabs", tabCount), 0, false, "")
        restoreOn := this._IsOn(this._settings.Get("RestoreClipboard"))

        try {
            ; ---- 4. 수정키가 떨어질 때까지 기다린다 ----
            if !this._driver.WaitModifiersReleased()
                throw SafetyError(this._lang.Tr("root.modifiersDown"))

            session := this._clipboard.BeginSession()

            ; ---- 5. 전달 단축키 ----
            stage := "OpenCompose"
            this._CheckForwardFocus(info)
            this._driver.SendKeys(hwnd, forwardKey)
            draftLeftOpen := true    ; 여기부터는 새 작성 창이 떴을 수 있다

            ; ---- 6. 작성 창이 준비되면 입력 시작 ----
            compose := this._InspectCompose(info, t.ForwardOpenMs)
            composeHwnd := compose.Hwnd

            stage := "To"
            this._FillRecipientField(compose, "To", session, draft.To, t.ToPasteMs, t.ToCommitMs)

            stage := "Cc"
            this._NavigateCc(compose, draft, t)
            if (this._CountNonEmpty(draft.Cc) > 0)
                this._FillRecipientField(compose, "Cc", session, draft.Cc, t.CcPasteMs, t.CcCommitMs)

            stage := "NavigateBody"
            this._NavigateBody(compose, draft, t, tabCount)

            ; ---- 12. 본문 에디터 안착 대기 ----
            this._driver.Wait(t.BodyReadyMs, composeHwnd)

            ; ---- 13. 본문 ----
            stage := "Body"
            html := String(draft.HtmlBody)
            plain := String(draft.PlainBody)
            if (Trim(html) = "" && Trim(plain) = "") {
                ; 본문 HTML 을 이 파일에서 읽지 않는다. 비어 있으면 건너뛰고 사실을 알린다.
                if (Trim(draft.BodyFileName) != "")
                    note := this._lang.Tr("root.bodyEmptyFile", draft.BodyFileName)
                ; 본문을 정하지 않은 메뉴(NONE)는 사용자가 정한 것이라 알리지 않는다.
            } else {
                this._CheckInput(compose, "Body")
                if (Trim(html) != "")
                    this._clipboard.PublishHtml(session, html, plain)
                else
                    this._clipboard.PublishText(session, plain)
                this._driver.Wait(t.BodyPasteMs, composeHwnd)
                this._CheckInput(compose, "Body")
                this._clipboard.AssertUnchanged(session)
                this._driver.Paste(composeHwnd)
                ; 버그 C 수정: WebView2 가 붙여넣기를 끝낼 때까지 복원하지 않고 기다린다
                this._driver.Wait(t.ClipboardRestoreMs, composeHwnd)
            }
        } catch as err {
            failed := true
            failure := err
            ; 클립보드를 되돌리는 동안 창이 또 바뀔 수 있어 멈춘 순간의 것을 적어 둔다
            activeClass := this._driver.WindowClass(this._driver.ActiveWindow())
        }

        ; ---- 14. 성공이든 실패든 클립보드 복원을 시도한다 ----
        if (IsObject(session) && restoreOn) {
            this._clipboard.Restore(session)      ; 던지지 않는다
            restoreNote := ClipboardRestoreNotice(session, this._lang)
            if (restoreNote != "")
                note .= (note = "" ? "" : "`n`n") . restoreNote
        }

        ; ---- 15. 결과 ----
        if failed {
            reason := (failure is Error) ? this._lang.ErrText(failure) : String(failure)
            this._Fail(stage, reason . (note = "" ? "" : "`n`n" . note), composeHwnd, draftLeftOpen, failure, activeClass)
        }

        return this._Result(true, "Completed", this._lang.Tr("root.draftDone"), composeHwnd, false, note)
    }

    ; 받는 사람 칸 하나를 채우고 칩을 확정한다 (To / Cc 공용, 대기 값은 칸마다 따로).
    ; SendCommit 은 칩 확정용 {Enter} 의 유일하게 허용된 경로다.
    ;   클립보드에 올림 → pasteMs → 붙여넣기 → commitMs → Enter → commitMs
    _FillRecipientField(compose, field, session, addresses, pasteMs, commitMs) {
        this._CheckInput(compose, field)
        this._clipboard.PublishText(session, this._JoinList(addresses, "; "))
        this._driver.Wait(pasteMs)
        before := this._RecipientChipCount(compose, field)
        this._CheckInput(compose, field)
        this._clipboard.AssertUnchanged(session)
        this._driver.Paste(compose.Hwnd)
        this._driver.Wait(commitMs)
        this._clipboard.AssertUnchanged(session)
        if (before >= 0 && this._RecipientChipCount(compose, field) = before + this._CountNonEmpty(addresses))
            return
        this._driver.SendCommit(compose.Hwnd, ObjBindMethod(this, "_CheckRecipientCommit", compose, field, session))
        this._driver.Wait(commitMs, compose.Hwnd)
    }

    _RecipientChipCount(compose, field) => -1

    _ForwardKey() => String(this._settings.Get("ForwardKey"))

    _CheckForwardFocus(info) {
    }

    _CheckInput(compose, field) {
    }

    _CheckRecipientCommit(compose, field, session) {
        this._CheckInput(compose, field)
        this._clipboard.AssertUnchanged(session)
    }

    _InspectCompose(info, waitMs) {
        this._driver.Wait(waitMs)
        active := this._driver.ActiveWindow()
        if !active {
            late := StopError("new.noWindow", this._lang.Tr("root.noWindowAfter"))
            late.TimingFix := true
            throw late
        }
        activeClass := this._driver.WindowClass(active)
        unsupportedName := this.UnsupportedName(activeClass)
        if (unsupportedName != "")
            throw StopError("new.unsupportedWindow", this._lang.Tr("root.unsupportedAfter", unsupportedName))
        if !this.Matches(activeClass)
            throw StopError("new.otherWindow", this._lang.Tr("root.notOutlookAfter", activeClass))
        return { Hwnd: active }
    }

    _NavigateCc(compose, draft, t) {
        this._driver.SendKeys(compose.Hwnd, "{Tab}")
        this._driver.Wait(t.CcTabMs, compose.Hwnd)
    }

    _NavigateBody(compose, draft, t, tabCount) {
        loop tabCount {
            this._driver.SendKeys(compose.Hwnd, "{Tab}")
            this._driver.Wait(t.BodyTabMs, compose.Hwnd)
        }
    }

    ; 현재 활성 창을 살펴 { Hwnd, Class, Problem } 으로 돌려준다. Problem 이 "" 이면 지원 대상.
    _InspectActive() {
        hwnd := this._driver.ActiveWindow()
        if !hwnd
            return { Hwnd: 0, Class: "", Problem: this._lang.Tr("root.noActiveWindow") }
        winClass := this._driver.WindowClass(hwnd)
        unsupportedName := this.UnsupportedName(winClass)
        if (unsupportedName != "")
            return { Hwnd: hwnd, Class: winClass, Problem: this._lang.Tr("root.unsupportedClient", unsupportedName) }
        if !this.Matches(winClass)
            return { Hwnd: hwnd, Class: winClass, Problem: this._lang.Tr("root.notNewOutlook", winClass) }
        return { Hwnd: hwnd, Class: winClass, Problem: "" }
    }

    ; 결과 객체. Verified 는 항상 false 다. notice: 끝났지만 사람이 알아야 할 것 (없으면 "").
    _Result(ok, stage, message, composeHwnd, draftLeftOpen, notice := "") {
        return { Ok: ok, Stage: stage, Message: message, Notice: notice, ComposeHwnd: composeHwnd, DraftLeftOpen: draftLeftOpen, Verified: false }
    }

    ; 실패 결과를 만들어 ComposeError 로 던진다.
    _Fail(stage, reason, composeHwnd, draftLeftOpen, cause, activeClass := "") {
        msg := reason
        if draftLeftOpen
            msg .= this._lang.Tr("root.draftMayRemain")
        e := ComposeError(msg)
        e.Result := this._Result(false, stage, msg, composeHwnd, draftLeftOpen)
        e.Cause := cause
        e.ActiveClass := activeClass
        throw e
    }

    _JoinList(items, delim) {
        res := ""
        first := true
        for item in items {
            s := Trim(String(item))
            if (s = "")
                continue
            res .= (first ? "" : delim) . s
            first := false
        }
        return res
    }

    _CountNonEmpty(items) {
        n := 0
        for item in items {
            if (Trim(String(item)) != "")
                n += 1
        }
        return n
    }

    ; 설정값이 켜짐인가. 빈 문자열, 0, "0", "false", "off", "no" 는 꺼짐.
    _IsOn(value) {
        s := StrLower(Trim(String(value)))
        return !(s = "" || s = "0" || s = "false" || s = "off" || s = "no")
    }
}

; Outlook on the web uses a distinct shortcut and verifies the active document and field.
class EdgeOutlookAdapter extends NewOutlookAdapter {
    Client => "Edge web Outlook"

    Matches(winClass) {
        return winClass = "Chrome_WidgetWin_1"
            && this._driver.WindowProcessName(this._driver.ActiveWindow()) = "msedge.exe"
    }

    static IsMailUrl(url) {
        return RegExMatch(url, "i)^https://outlook\.(?:office\.com|office365\.com|cloud\.microsoft|live\.com)/mail(?:[/?#]|$)") > 0
    }

    static FieldOf(focus) {
        if !focus.Editable
            return ""
        matched := focus.HasOwnProp("RecipientField") ? focus.RecipientField : ""
        for property in ["Name", "LabelName", "ContainerName"] {
            if !focus.HasOwnProp(property)
                continue
            name := StrLower(Trim(focus.%property%, " :`t" . Chr(0xA0)))
            name := RegExReplace(name, ",[ `t]*edit(?:ing)?$")
            field := StringsRoot.EdgeFieldNames.Get(name, "")
            if (field = "")
                continue
            if (matched != "" && matched != field)
                return ""
            matched := field
        }
        return matched
    }

    ; 진단용: 지금 초점이 있는 칸의 종류. 칸의 이름이나 내용은 돌려주지 않는다.
    static FocusKind(focus) {
        if !IsObject(focus)
            return "unreadable"
        if !focus.Editable
            return "notEditable"
        field := EdgeOutlookAdapter.FieldOf(focus)
        return field = "" ? "unknownField" : field
    }

    _ForwardKey() => "^+f"

    _InspectActive() {
        hwnd := this._driver.ActiveWindow()
        focus := this._driver.EdgeFocus(hwnd)
        if (!IsObject(focus) || !EdgeOutlookAdapter.IsMailUrl(focus.Url) || focus.Editable)
            return { Hwnd: hwnd, Problem: this._lang.Tr("root.edgeSelectMessage") }
        return { Hwnd: hwnd, Problem: "", Web: focus }
    }

    _CheckForwardFocus(info) {
        focus := this._CheckDocument(info.Hwnd, info.Web)
        if focus.Editable
            throw StopError("edge.editingBeforeForward", this._lang.Tr("root.edgeSelectMessage"))
        info.ExistingTo := this._FindToFields(info.Hwnd, focus.Document)
        for field in info.ExistingTo {
            if field.Visible
                throw StopError("edge.draftAlreadyOpen", this._lang.Tr("root.edgeSelectMessage")
                    , "toFields=" . info.ExistingTo.Length)
        }
        if this._CheckDocument(info.Hwnd, focus).Editable
            throw StopError("edge.editingAtForward", this._lang.Tr("root.edgeSelectMessage"))
    }

    _InspectCompose(info, waitMs) {
        ; The draft can open without putting keyboard focus in To.
        waitBudget := Max(waitMs, 3500)
        remaining := waitBudget
        tries := 0, noFocus := 0, scanFailed := 0, toFields := 0, usable := 0
        lastFocus := "unreadable"
        while (remaining > 0) {
            tries += 1
            delay := Min(remaining, 175)
            this._driver.Wait(delay, info.Hwnd)
            remaining -= delay
            focusUnconfirmed := false
            focus := this._CheckDocument(info.Hwnd, info.Web, false, true)
            lastFocus := EdgeOutlookAdapter.FocusKind(focus)
            if !IsObject(focus) {
                noFocus += 1
                continue
            }
            try {
                fields := this._FindToFields(info.Hwnd, focus.Document)
            } catch OSError as err {
                ; UIA_E_ELEMENTNOTAVAILABLE: discard the incomplete scan while the draft is opening.
                if ((err.Number & 0xFFFFFFFF) != 0x80040201)
                    throw err
                scanFailed += 1
                continue
            }
            candidates := []
            for field in fields {
                if (field.Visible && field.Focusable)
                    candidates.Push(field)
            }
            toFields := fields.Length, usable := candidates.Length
            focus := this._CheckDocument(info.Hwnd, focus, true, true)
            lastFocus := EdgeOutlookAdapter.FocusKind(focus)
            if !IsObject(focus) {
                noFocus += 1
                continue
            }
            if (EdgeOutlookAdapter.FieldOf(focus) = "To") {
                ; GetFocusedElement can expose To before the document search lists it.
                if (!this._WasPresent(info, focus)
                    && (candidates.Length = 0
                        || (candidates.Length = 1 && this._SameRecipientControl(focus, candidates[1])
                            && !this._WasPresent(info, candidates[1])))) {
                    return { Hwnd: info.Hwnd, Web: focus, Fields: Map("To", focus) }
                }
            } else if (candidates.Length = 1 && !this._WasPresent(info, candidates[1])) {
                field := candidates[1]
                focusUnconfirmed := true
                this._driver.FocusEdgeEditor(info.Hwnd, field.Element)
                focus := this._CheckDocument(info.Hwnd, focus, true, true)
                lastFocus := EdgeOutlookAdapter.FocusKind(focus)
                if !IsObject(focus) {
                    noFocus += 1
                    continue
                }
                if (EdgeOutlookAdapter.FieldOf(focus) = "To" && this._SameRecipientControl(focus, field)
                    && !this._WasPresent(info, focus)) {
                    return { Hwnd: info.Hwnd, Web: focus, Fields: Map("To", focus) }
                }
            }
        }
        reason := focusUnconfirmed ? this._lang.Tr("root.edgeForwardFocusUnconfirmed")
            : this._lang.Tr("root.edgeForwardNotReady")
        throw StopError(focusUnconfirmed ? "edge.toFocusUnconfirmed" : "edge.toNotReady"
            , reason . "`n" . this._lang.Tr("root.edgeForwardWaitBudget", waitBudget)
            , "tries=" . tries . " noFocus=" . noFocus . " scanFailed=" . scanFailed . " lastToFields=" . toFields
                . " lastUsable=" . usable . " existing=" . info.ExistingTo.Length . " focus=" . lastFocus)
    }

    _FindToFields(hwnd, document) {
        fields := []
        for editor in this._driver.EdgeEditors(hwnd, document) {
            if (EdgeOutlookAdapter.FieldOf(editor) != "To")
                continue
            aliasIndex := 0
            for index, field in fields {
                if this._SameRecipientControl(editor, field) {
                    aliasIndex := index
                    break
                }
            }
            if !aliasIndex {
                fields.Push(editor)
                continue
            }
            existing := fields[aliasIndex]
            if (editor.Visible && (!existing.Visible
                || (editor.Focusable && (!existing.Focusable || (IsObject(editor.Container) && !IsObject(existing.Container)))))) {
                ; Prefer the visible, focusable edit inside a recipient picker.
                fields[aliasIndex] := editor
            }
        }
        return fields
    }

    _SameRecipientControl(a, b) {
        aContainer := a.HasOwnProp("Container") ? a.Container : 0
        bContainer := b.HasOwnProp("Container") ? b.Container : 0
        return this._driver.SameEdgeElement(a.Element, b.Element)
            || (IsObject(aContainer) && this._driver.SameEdgeElement(aContainer, b.Element))
            || (IsObject(bContainer) && this._driver.SameEdgeElement(a.Element, bContainer))
            || (IsObject(aContainer) && IsObject(bContainer) && this._driver.SameEdgeElement(aContainer, bContainer))
    }

    _WasPresent(info, field) {
        for existing in info.ExistingTo {
            if this._SameRecipientControl(existing, field)
                return true
        }
        return false
    }

    _CheckDocument(hwnd, expected, sameUrl := true, allowUnavailable := false) {
        focus := this._driver.EdgeFocus(hwnd)
        if (!IsObject(focus) && allowUnavailable && this._driver.IsActive(hwnd))
            return ""
        check := !IsObject(focus) ? "edge.noFocus"
            : !EdgeOutlookAdapter.IsMailUrl(focus.Url) ? "edge.notMail"
            : (sameUrl && focus.Url !== expected.Url) ? "edge.urlChanged"
            : !this._driver.SameEdgeDocument(focus.Document, expected.Document) ? "edge.documentChanged" : ""
        if (check != "")
            throw StopError(check, this._lang.Tr("root.edgeFocusChanged"))
        return focus
    }

    _CheckDraft(compose, focus) {
        anchor := compose.Web
        anchorFocused := EdgeOutlookAdapter.FieldOf(focus) = "To" && this._SameRecipientControl(anchor, focus)
        if (!anchorFocused && !this._driver.EdgeControlInDocument(anchor.Element, focus.Document)
            && !(IsObject(anchor.Container) && this._driver.EdgeControlInDocument(anchor.Container, focus.Document))) {
            throw StopError("edge.draftGone", this._lang.Tr("root.edgeDraftChanged"), "focus=" . EdgeOutlookAdapter.FocusKind(focus))
        }
        for candidate in this._FindToFields(compose.Hwnd, focus.Document) {
            if (candidate.Visible && candidate.Focusable && !this._SameRecipientControl(anchor, candidate))
                throw StopError("edge.otherDraft", this._lang.Tr("root.edgeDraftChanged"), "focus=" . EdgeOutlookAdapter.FocusKind(focus))
        }
    }

    _CheckInput(compose, field) {
        focus := this._CheckDocument(compose.Hwnd, compose.Web)
        if (EdgeOutlookAdapter.FieldOf(focus) != field)
            this._FailMissingField(field, "edge.fieldNotFocused", "want=" . field . " focus=" . EdgeOutlookAdapter.FocusKind(focus))
        if !this._SameRecipientControl(compose.Fields[field], focus)
            throw StopError("edge.fieldReplaced", this._lang.Tr("root.edgeDraftChanged"), "want=" . field)
        this._CheckDraft(compose, focus)
        ; Inspecting the draft and its controls can take time. Recheck actual input focus.
        focus := this._CheckDocument(compose.Hwnd, focus)
        if (EdgeOutlookAdapter.FieldOf(focus) != field || !this._SameRecipientControl(compose.Fields[field], focus))
            throw StopError("edge.fieldLostOnRecheck", this._lang.Tr("root.edgeDraftChanged")
                , "want=" . field . " focus=" . EdgeOutlookAdapter.FocusKind(focus))
    }

    _RecipientChipCount(compose, field) {
        recipient := compose.Fields[field]
        if (!recipient.HasOwnProp("RecipientField") || recipient.RecipientField != field
            || !IsObject(recipient.Container)) {
            return -1
        }
        ; Outlook can commit pasted addresses itself and move keyboard focus.
        focus := this._CheckDocument(compose.Hwnd, compose.Web)
        this._CheckDraft(compose, focus)
        return this._driver.EdgeRecipientChipCount(recipient.Container)
    }

    _FailMissingField(field, check, detail) {
        throw StopError(check, field = "Cc" ? this._lang.Tr("root.edgeCcMissing")
            : this._lang.Tr("root.edgeFieldMissing", field), detail)
    }

    _NavigateCc(compose, draft, t) {
        if (this._CountNonEmpty(draft.Cc) > 0)
            this._TabToField(compose, "Cc", t.CcTabMs)
    }

    _NavigateBody(compose, draft, t, tabCount) {
        if (Trim(draft.HtmlBody) != "" || Trim(draft.PlainBody) != "")
            this._TabToField(compose, "Body", t.BodyTabMs)
    }

    _TabToField(compose, field, waitMs) {
        focus := this._CheckDocument(compose.Hwnd, compose.Web)
        path := ""
        loop 13 {
            current := EdgeOutlookAdapter.FieldOf(focus)
            this._CheckDraft(compose, focus)
            path .= (path = "" ? "" : ">") . EdgeOutlookAdapter.FocusKind(focus)
            if (current = field) {
                compose.Fields[field] := focus
                return
            }
            if ((field = "Cc" && current = "Body") || A_Index = 13)
                this._FailMissingField(field, "edge.tabMissedField", "want=" . field . " path=" . path)
            before := this._CheckDocument(compose.Hwnd, focus)
            if !this._driver.SameEdgeElement(before.Element, focus.Element)
                throw StopError("edge.focusMovedBeforeTab", this._lang.Tr("root.edgeDraftChanged"), "want=" . field . " path=" . path)
            this._driver.SendKeys(compose.Hwnd, "{Tab}")
            focus := this._WaitForTabFocus(compose, before, waitMs)
            if !IsObject(focus)
                this._FailMissingField(field, "edge.tabDidNotMove", "want=" . field . " path=" . path)
        }
    }

    _WaitForTabFocus(compose, before, waitMs) {
        ; Edge can report the prior element briefly after Tab. Don't send another Tab while waiting.
        loop 5 {
            this._driver.Wait(A_Index = 1 ? Max(waitMs, 25) : 50, compose.Hwnd)
            focus := this._CheckDocument(compose.Hwnd, before, true, true)
            if (IsObject(focus) && !this._driver.SameEdgeElement(before.Element, focus.Element))
                return focus
        }
        return ""
    }
}

; ------------------------------------------------------------------------------
; ComposeService - 활성 창을 보고 어댑터를 골라 실행한다
; 새 클라이언트를 추가할 때는 이 파일의 기본 어댑터 목록만 고치면 된다.
; ------------------------------------------------------------------------------
class ComposeService {
    _lang := ""

    ; adapters 를 비우면 New Outlook 및 Edge 웹 Outlook 을 쓴다.
    ; useLang: Lang 객체 (메시지 글자). 안 주면 한국어다.
    __New(driver, clipboard, settings, adapters := "", useLang := 0) {
        this._lang := IsObject(useLang) ? useLang : Lang("ko")
        this._driver := driver
        if IsObject(adapters)
            this._adapters := adapters
        else
            this._adapters := [NewOutlookAdapter(driver, clipboard, settings, this._lang)
                , EdgeOutlookAdapter(driver, clipboard, settings, this._lang)]
    }

    ; 현재 활성 창에 맞는 어댑터. 없으면 던진다.
    ResolveAdapter() {
        hwnd := this._driver.ActiveWindow()
        if !hwnd
            this._Refuse(this._lang.Tr("root.noActiveWindow"))

        winClass := this._driver.WindowClass(hwnd)
        for adapter in this._adapters {
            if adapter.Matches(winClass)
                return adapter
        }
        for adapter in this._adapters {
            unsupportedName := adapter.UnsupportedName(winClass)
            if (unsupportedName != "")
                this._Refuse(this._lang.Tr("root.unsupportedClient", unsupportedName))
        }
        this._Refuse(this._lang.Tr("root.notSupportedOutlook", winClass))
    }

    ; 어댑터를 골라 사전 검사 후 FillDraft 를 부른다. 키는 사전 검사를 통과한 뒤에만 나간다.
    Execute(draft) {
        adapter := this.ResolveAdapter()
        check := adapter.CheckSupported(draft)
        if !check.IsValid {
            msg := ""
            for line in check.Errors
                msg .= (msg = "" ? "" : "`n") . line
            e := ComposeError(msg)
            e.Result := { Ok: false, Stage: "Precheck", Message: msg, ComposeHwnd: 0, DraftLeftOpen: false, Verified: false }
            throw e
        }
        this._driver.ClearHistory()      ; 진단 글에는 이번 전달의 기록만 담는다
        try
            return adapter.FillDraft(draft)
        catch ComposeError as err {
            ; 진단을 만들다 실패해도 원래 오류를 그대로 알린다
            try err.Trace := ComposeTrace(adapter.Client, err.Result, err.Cause
                , err.ActiveClass, this._driver.History)
            throw err
        }
    }

    _Refuse(msg) {
        e := ComposeError(msg)
        e.Result := { Ok: false, Stage: "Precheck", Message: msg, ComposeHwnd: 0, DraftLeftOpen: false, Verified: false }
        throw e
    }
}
