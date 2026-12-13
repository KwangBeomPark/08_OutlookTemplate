#Requires AutoHotkey v2.0

; ==============================================================================
; ui/AskDialog.ahk - 번역한 단추를 가진 질문 창 (L3)
;
; MsgBox 의 [예] [아니요] 는 **Windows 언어**를 따른다. 앱 언어가 폴란드어인데 Windows 가
; 한국어면 질문은 폴란드어, 단추는 "예 / 아니요" 가 된다. 그래서 질문은 모두 이 창으로 묻는다
; (설정 창 · 정보/업데이트 창 · 조립 루트). 단추 글은 부르는 쪽이 그 언어로 넘긴다.
;
; - 모달: 이 앱의 보이는 창을 **모두** 잠근다 (작업 모달). 주인 하나만 잠그면, 묻는 사이 다른
;   창(미리보기 등)으로 옮긴 뒤 물음이 뜰 때 HTML 편집 창이 풀린 채 남았다. 잠근 창만 다시 푼다.
; - 잠금은 finally 에서 푼다 - 질문 창이 뜨는 순간 닫혀 예외가 나도 잠긴 채 남지 않는다.
; - 글이 화면 절반보다 길면(빠진 본문 파일 120개 등) 스크롤되는 읽기 전용 칸에 넣는다 -
;   그러지 않으면 단추가 화면 밖으로 밀린다.
; ==============================================================================

class AskDialog {
    ; 예 / 아니요. 예면 true. useLang: 단추 글의 언어(Lang). defaultNo: Enter 가 [아니요] 를 누른다.
    ; Esc · X 는 [아니요] 다.
    static YesNo(useLang, text, title, defaultNo := false, ownerHwnd := 0) {
        return AskDialog.Show(text, title, AskDialog.YesNoLabels(useLang), defaultNo ? 2 : 1, 2, ownerHwnd) = 1
    }

    static YesNoLabels(useLang) {
        return [useLang.Tr("settings.btnYes"), useLang.Tr("settings.btnNo")]
    }

    ; 단추 글자 폭에 맞춘 단추 너비들 (최소 100). g 는 글꼴을 이미 정한 Gui.
    static ButtonWidths(g, labels, minW := 100) {
        ; (컨트롤은 지울 수 없으므로 글자만 재는 숨긴 Gui 를 따로 쓴다)
        m := Gui("-Caption")
        m.SetFont("s9", "Segoe UI")
        out := []
        try {
            for lab in labels {
                t := m.Add("Text", "x0 y0", lab)
                px := 0, py := 0, pw := 0, ph := 0
                t.GetPos(&px, &py, &pw, &ph)
                out.Push(Max(minW, pw + 28))
            }
        } finally {
            m.Destroy()
        }
        return out
    }

    ; 누른 단추의 번호(1부터). Esc · X 면 cancelIdx.
    ;   ownerHwnd: 위치 · 앞뒤 순서의 기준 창. 0 이면 앞에 있는 이 앱의 창 (없으면 주인 없음).
    static Show(text, title, labels, defaultIdx := 1, cancelIdx := 0, ownerHwnd := 0) {
        res := { v: cancelIdx }
        if !ownerHwnd
            ownerHwnd := AskDialog.ActiveAppWindow()
        g := Gui((ownerHwnd ? "+Owner" . ownerHwnd . " " : "") . "-MinimizeBox -MaximizeBox", title)
        g.SetFont("s9", "Segoe UI")
        ; 높이를 주지 않으면 줄바꿈만큼 자란다. ★ 0x80 = SS_NOPREFIX: 없으면 & 가 단축키 표시로 먹혀
        ;   "a && b" 가 "a & b" 로 보인다 - 실행할 명령을 다르게 보이고 승인받게 된다.
        ; 단추는 글자 폭에 맞춘다 (최소 100, 양옆 여백 포함). 줄이 460 보다 넓어지면 창도 넓힌다.
        widths := AskDialog.ButtonWidths(g, labels)
        total := (labels.Length - 1) * 8
        for w in widths
            total += w
        textW := Max(460, total)
        ; 아주 긴 글은 글자 칸으로 재 보지 않고 바로 스크롤되는 칸에 넣는다 (_LongText 참고).
        isLong := (StrLen(text) > AskDialog.MeasureLimit)
        tc := g.Add("Text", "x20 y16 w" . textW . " +0x80", isLong ? "" : text)
        px := 0, py := 0, pw := 0, ph := 0
        tc.GetPos(&px, &py, &pw, &ph)
        ; GetPos · 칸 크기는 GUI 단위(배율 적용 전)이고 A_ScreenHeight 는 픽셀이다 - 단위로 바꿔 비교한다.
        maxH := Floor(A_ScreenHeight / 2 * 96 / A_ScreenDPI)
        if (isLong || ph > maxH) {
            tc.Visible := false
            AskDialog._LongText(g, "x20 y16 w" . textW . " h" . maxH . " ReadOnly Multi VScroll -WantReturn", text)
            ph := maxH
        }
        by := 16 + ph + 20
        btns := []
        bx := 20 + textW - total
        for n, lab in labels {
            opt := "x" . bx . " y" . by . " w" . widths[n] . " h30"
            bx += widths[n] + 8
            if (n = defaultIdx)
                opt .= " +Default"
            btn := g.Add("Button", opt, lab)
            btn.OnEvent("Click", AskDialog._Picker(res, g, n))
            btns.Push(btn)
        }
        g.OnEvent("Close", (*) => g.Destroy())
        g.OnEvent("Escape", (*) => g.Destroy())
        dlgHwnd := g.Hwnd                     ; 보이기 전에 받아 둔다 (뜨자마자 닫히면 g.Hwnd 가 예외다)
        locked := AskDialog.LockAppWindows(dlgHwnd)
        ; ★ 주인 창을 최소화하면 질문 창이 **숨는다**. 숨은 창을 못 보는 채로 기다리면 닫힌 것으로 보고
        ;   [아니요] 로 끝나 버린다 (창을 되살려 [예] 를 눌러도 아무 일이 없다). 숨은 창도 보며 기다린다.
        prevHidden := A_DetectHiddenWindows
        try {
            g.Show("w" . (textW + 40) . " h" . (by + 50))
            try btns[defaultIdx].Focus()
            DetectHiddenWindows(true)
            WinWaitClose("ahk_id " . dlgHwnd)
        } finally {
            DetectHiddenWindows(prevHidden)
            try g.Destroy()                   ; 띄우다 실패했으면 반쯤 만든 창을 남기지 않는다 (22라운드, 네온)
            for h in locked
                try WinSetEnabled(1, "ahk_id " . h)
            if (ownerHwnd && WinExist("ahk_id " . ownerHwnd))
                try WinActivate("ahk_id " . ownerHwnd)
        }
        return res.v
    }

    ; 이 앱의 보이는 · 켜진 창을 잠그고, 잠근 창 목록을 돌려준다 (푼 쪽은 이 목록만 푼다 - 겹친 질문에도 안전).
    static LockAppWindows(exceptHwnd) {
        locked := []
        pid := DllCall("GetCurrentProcessId", "UInt")
        for h in WinGetList("ahk_pid " . pid) {      ; 숨은 창은 목록에 없다
            if (h = exceptHwnd)
                continue
            try {
                if !(WinGetStyle("ahk_id " . h) & 0x08000000) {    ; WS_DISABLED 가 아니면
                    WinSetEnabled(0, "ahk_id " . h)
                    locked.Push(h)
                }
            }
        }
        return locked
    }

    ; 앞에 있는 창이 이 앱의 창이면 그 창, 아니면 0.
    static ActiveAppWindow() {
        activeHwnd := 0
        try activeHwnd := WinExist("A")
        if activeHwnd {
            try {
                if (WinGetPID("ahk_id " . activeHwnd) = DllCall("GetCurrentProcessId", "UInt"))
                    return activeHwnd
            }
        }
        return 0
    }

    ; ==========================================================================
    ; 설정 창이 쓰는 큰 창 셋 (설정 창에 있던 것을 옮겼다). 주인은 설정 창(Gui)이고, 떠 있는 동안 그 창을
    ; 잠근다 (같은 줄을 두 번 고치는 일이 없게) - 닫으면 풀고 앞으로 가져온다.
    ; 글(단추 · 제목)은 부르는 쪽이 화면 언어로 넘긴다. 시험은 설정 창의 Confirm · Pick 주입으로 창 없이 답한다.
    ; ==========================================================================

    ; 창을 띄우고 닫힐 때까지 기다린다. 그동안 주인 창을 잠그고, 어떻게 끝나든 푼다.
    ; ★ 주인 창을 최소화하면(Win+M) 이 창은 **숨는다**. 숨은 창도 보며 기다리지 않으면 닫힌 것으로 본다: 되살려 [예] 를
    ;   눌러도 아무 일이 없고, HTML 편집 창은 열린 채로 주인 창의 잠금이 풀려 편집 중에 되돌리기를 할 수 있었다 - 그러면
    ;   방금 저장한 글이 사라진다. Show 에는 있던 처리가 이 창들에는 없었다 (19라운드 뒤 네온).
    ; 주인 창을 잠그고 기다리는 창은 모두 이 함수를 지난다 (시험이 본다).
    static WaitModal(ownerGui, g, showOptions, focusCtrl := 0) {
        dlgHwnd := g.Hwnd                     ; 보이기 전에 받아 둔다 (뜨자마자 닫히면 g.Hwnd 가 예외다)
        prevHidden := A_DetectHiddenWindows
        try {
            ownerGui.Opt("+Disabled")
            g.Show(showOptions)
            if IsObject(focusCtrl)
                try focusCtrl.Focus()
            DetectHiddenWindows(true)
            WinWaitClose("ahk_id " . dlgHwnd)
        } finally {
            DetectHiddenWindows(prevHidden)
            try g.Destroy()                   ; 띄우다 실패했으면 남기지 않는다 (이미 닫혔으면 아무 일도 없다)
            try ownerGui.Opt("-Disabled")
            try WinActivate("ahk_id " . ownerGui.Hwnd)
        }
    }

    ; 긴 글을 보여주고 예/아니요를 받는다. MsgBox 는 긴 목록을 자르므로 창을 쓴다.
    ; w · h 는 글 칸의 크기다 (기본 740 x 400). 서식 가져오기처럼 길면 키워서 부른다.
    ; 처음 초점과 Enter · Esc · X 는 [아니오] 다 - 글 칸이 초점을 받으면 글 전체가 선택된 채(파랗게)
    ; 열려 읽기 어렵다 (서식 가져오기 확인 창을 미리 볼 때 찾았다).
    static LongConfirm(ownerGui, title, body, yesLabel, noLabel, w := 740, h := 400) {
        answer := false
        g := Gui("+Owner" . ownerGui.Hwnd . " -MinimizeBox", title)
        g.SetFont("s9", "Consolas")
        AskDialog._LongText(g, "x12 y12 w" . w . " h" . h . " ReadOnly Multi -Wrap +HScroll", body)
        g.SetFont("s9", "Segoe UI")
        ; 단추는 글자 폭에 맞춘다 (최소 130 · 100). 오른쪽 끝(글 칸의 오른쪽)에 붙인다.
        bw := [AskDialog.ButtonWidths(g, [yesLabel], 130)[1], AskDialog.ButtonWidths(g, [noLabel], 100)[1]]
        noX := w + 12 - bw[2]
        ok := g.Add("Button", "x" . (noX - 8 - bw[1]) . " y" . (h + 22) . " w" . bw[1] . " h30", yesLabel)
        no := g.Add("Button", "x" . noX . " y" . (h + 22) . " w" . bw[2] . " h30 +Default", noLabel)
        ok.OnEvent("Click", (*) => (answer := true, g.Destroy()))
        no.OnEvent("Click", (*) => g.Destroy())
        g.OnEvent("Close", (*) => g.Destroy())
        g.OnEvent("Escape", (*) => g.Destroy())

        AskDialog.WaitModal(ownerGui, g, "w" . (w + 24) . " h" . (h + 64), no)
        return answer
    }

    ; 긴 글을 보여주는 읽기 전용 창 (검증 결과처럼 줄이 많은 것). 단추는 [닫기] 하나다.
    static ReadOnly(ownerGui, title, body, closeLabel) {
        g := Gui("+Owner" . ownerGui.Hwnd . " -MinimizeBox", title)
        g.SetFont("s9", "Consolas")
        AskDialog._LongText(g, "x12 y12 w720 h420 ReadOnly Multi -Wrap +HScroll", body)
        g.SetFont("s9", "Segoe UI")
        cw := AskDialog.ButtonWidths(g, [closeLabel], 80)[1]
        btn := g.Add("Button", "x" . (732 - cw) . " y442 w" . cw . " h28 +Default", closeLabel)
        btn.OnEvent("Click", (*) => g.Destroy())
        g.OnEvent("Close", (*) => g.Destroy())
        g.OnEvent("Escape", (*) => g.Destroy())
        AskDialog.WaitModal(ownerGui, g, "w744 h482")
    }

    ; 목록에서 하나 고르게 한다. 고른 번호(1부터) 또는 취소면 0.
    ; ★ 안내문(prompt)은 드롭다운 위에 전체 폭으로 놓는다 (왼쪽 라벨 칸은 80px 라 긴 글이 잘렸다).
    ;   높이는 글이 줄바꿈된 만큼 잰다 (h 를 주지 않으면 자란다).
    ; (전에는 범용 입력 창(_Form)이었다. 부르는 곳이 이 목록 고르기 하나여서 전용 창으로 줄였다.)
    static Pick(ownerGui, title, prompt, items, preselect, okLabel, cancelLabel, width := 620) {
        picked := 0
        g := Gui("+Owner" . ownerGui.Hwnd . " -MinimizeBox -MaximizeBox", title)
        g.SetFont("s9", "Segoe UI")
        y := 16
        if (prompt != "") {
            pc := g.Add("Text", "x20 y" . y . " w" . (width - 40), prompt)
            px := 0, py := 0, pw := 0, ph := 0
            pc.GetPos(&px, &py, &pw, &ph)
            y += ph + 10
        }
        dd := g.Add("DropDownList", "x20 y" . y . " w" . (width - 40), items)
        dd.Value := items.Has(preselect) ? preselect : (items.Length > 0 ? 1 : 0)
        y += 28 + 4 + 6
        bw := [AskDialog.ButtonWidths(g, [okLabel], 80)[1], AskDialog.ButtonWidths(g, [cancelLabel], 80)[1]]
        btnOk := g.Add("Button", "x" . (width - 20 - bw[2] - 10 - bw[1]) . " y" . y . " w" . bw[1] . " h28 +Default", okLabel)
        btnCancel := g.Add("Button", "x" . (width - 20 - bw[2]) . " y" . y . " w" . bw[2] . " h28", cancelLabel)
        btnOk.OnEvent("Click", (*) => (picked := dd.Value, g.Destroy()))
        btnCancel.OnEvent("Click", (*) => g.Destroy())
        g.OnEvent("Close", (*) => g.Destroy())
        g.OnEvent("Escape", (*) => g.Destroy())

        AskDialog.WaitModal(ownerGui, g, "w" . width . " h" . (y + 46))
        return picked
    }

    ; 긴 글을 담는 칸. ★ 글을 **만든 뒤에** 넣는다 - 만들 때 넘기면 글이 6만 자를 넘을 때 Windows 가 칸을
    ;   만들지 못해 "Can't create control" 로 창 전체가 안 열렸다 (메뉴 180개가 함께 쓰는 그룹의 주소 12개를
    ;   바꾸면 확인 글이 18만 자다 - 2묶음 솔 4라운드).
    static MeasureLimit := 4000             ; 이보다 길면 Show 가 높이를 재지 않고 바로 스크롤 칸을 쓴다
    static _LongText(g, opts, text) {
        ed := g.Add("Edit", opts)
        ed.Value := text
        return ed
    }

    static _Picker(res, dlg, n) {
        return (*) => (res.v := n, dlg.Destroy())
    }
}
