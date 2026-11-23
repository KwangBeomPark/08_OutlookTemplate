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
        tc := g.Add("Text", "x20 y16 w460 +0x80", text)
        px := 0, py := 0, pw := 0, ph := 0
        tc.GetPos(&px, &py, &pw, &ph)
        ; GetPos · 칸 크기는 GUI 단위(배율 적용 전)이고 A_ScreenHeight 는 픽셀이다 - 단위로 바꿔 비교한다.
        maxH := Floor(A_ScreenHeight / 2 * 96 / A_ScreenDPI)
        if (ph > maxH) {
            tc.Visible := false
            g.Add("Edit", "x20 y16 w460 h" . maxH . " ReadOnly VScroll -WantReturn", text)
            ph := maxH
        }
        by := 16 + ph + 20
        bw := 100
        total := labels.Length * bw + (labels.Length - 1) * 8
        btns := []
        for n, lab in labels {
            opt := "x" . (480 - total + (n - 1) * (bw + 8)) . " y" . by . " w" . bw . " h30"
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
            g.Show("w500 h" . (by + 50))
            try btns[defaultIdx].Focus()
            DetectHiddenWindows(true)
            WinWaitClose("ahk_id " . dlgHwnd)
        } finally {
            DetectHiddenWindows(prevHidden)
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

    static _Picker(res, dlg, n) {
        return (*) => (res.v := n, dlg.Destroy())
    }
}
