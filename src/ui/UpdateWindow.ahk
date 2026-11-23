#Requires AutoHotkey v2.0

; ==============================================================================
; src/ui/UpdateWindow.ahk
; L3 UI: 정보 · 업데이트 창 (앱 정보 · 사용법 · 업데이트 확인 · 설치)
;
; - #Include 도 전역 변수도 없다. 조립 루트가 포함한다.
; - 판단은 하나도 들고 있지 않다. UpdateManager(L2)와 UpdatePlan(L1)이 한다.
;   이 파일은 **보여주고 누른 것을 넘길 뿐**이라, 다시 그려도 동작이 바뀌지 않는다.
; - Show(false) 로 창을 띄우지 않고 전부 만들 수 있다 (테스트용).
;
; 화면에 있는 것 (1.4.1):
;   앱 이름 · 현재 버전
;   사용법 (Win+Shift+Z 와 Z 누름 횟수 = 메뉴 그룹) · 지금 설정된 메뉴 그룹 · 설정 폴더
;   업데이트 상태 · [지금 확인] · [내려받아 설치] · [릴리즈 페이지 열기]
;   · [ ] 하루에 한 번 자동으로 확인
;
; ★ 트레이의 [ℹ 정보] (MsgBox) 와 [업데이트...] 를 이 창 하나로 합쳤다 (1.4.1).
;   둘 다 버전을 보여주고, 둘 다 가끔 한 번 보는 것이라 항목이 둘일 까닭이 없었다.
;   클래스 이름은 그대로 UpdateWindow 다 - 이름만 바꾸는 큰 변경을 피했다.
;
; ★ 사용법에는 **결재 · 승인 같은 말을 쓰지 않는다** (INV-08). 그 의미는 사용자의
;   설정(메뉴 그룹 이름) 안에만 있다. 옛 [ℹ 정보] 는 "승인 메일 전달", "결재 단계" 라고
;   적어서, 앱이 결재 도구인 것처럼 읽혔다.
;
; ★ 전에는 "어디서 가져올까"(확인 방식 · 저장소 · 공유 폴더 · 확인 간격 · 설정 저장)와
;   토큰 칸이 있었다. 저장소가 공개되면서 가져올 곳은 하나뿐이고 토큰은 쓸 일이 없어져,
;   사장님이 "너무 과하다" 고 하셔서 지웠다 (1.4.1). 고를 것이 없는 칸을 보여주면
;   무엇을 골라야 하는지 고민하게 만든다.
; ==============================================================================

class UpdateWindow {
    static Width := 520

    ; 사용법. 앱이 하는 일을 **일반적인 말로** 적는다 (INV-08).
    ; 글자는 화면 언어 표(StringsCore usage.*)에 있다. 한 줄이 길면 글 칸이 알아서 줄바꿈한다.
    static UsageKeys := ["usage.1", "usage.2", "usage.3", "usage.4", "usage.5"]

    ; lang: Lang 객체 (안 주면 한국어)
    static UsageText(useLang := 0) {
        tr := IsObject(useLang) ? useLang : Lang("ko")
        out := ""
        for key in UpdateWindow.UsageKeys
            out .= (out = "" ? "" : "`n") . tr.Tr(key)
        return out
    }

    ; 지금 설정된 메뉴 그룹을 "Z 1번 → 이름" 줄로. 이름은 사용자의 설정에서 온다.
    ;   names = "" (읽지 못함) | [] (없음) | ["이름1", "이름2", ...]
    static GroupsText(names, useLang := 0) {
        tr := IsObject(useLang) ? useLang : Lang("ko")
        if !IsObject(names)
            return tr.Tr("groups.unreadable")
        if (names.Length = 0)
            return tr.Tr("groups.none")
        out := tr.Tr("groups.head")
        for i, name in names
            out .= "`n" . tr.Tr("groups.line", i, Trim(String(name)))
        return out
    }

    _lang := ""
    _mgr := ""
    _appName := "Outlook Template"
    _dataDir := ""
    _levelNamesFn := ""
    _shell := ""
    _onInstall := ""
    _beforeInstall := ""
    _onChanged := ""
    _gui := ""
    _ctrls := ""
    _statusTxt := ""
    _statusH := 40        ; 상태 글 칸의 지금 높이 (오류가 길면 늘어난다)
    _stack := []          ; 상태 칸 아래에 쌓인 컨트롤 (높이가 늘면 같이 내려간다)
    _height := 0          ; 창의 클라이언트 높이 (Show 에 주는 단위)
    _busy := false

    ; opts: { Manager, Lang?, AppName?, DataDir?, LevelNames?, Shell?, OnInstall?, BeforeInstall?, OnChanged? }
    ;   Lang: 화면 글자를 고르는 Lang 객체. 조립 루트가 만들어 넘긴다 (없으면 한국어).
    ;   LevelNames: 지금 메뉴 그룹 이름 배열을 돌려준다 (못 읽었으면 ""). 창을 만들 때마다
    ;     묻는다 - 설정을 다시 읽으면 이름이 바뀔 수 있다.
    ;   OnInstall: 설치 파일을 넘긴 뒤 호출된다. 앱을 끝내는 일은 조립 루트가 한다.
    ;   BeforeInstall: 설치를 막을 까닭을 돌려준다 ("" 이면 막지 않는다). **내려받기 전에**
    ;     묻는다 - 설치하면 앱이 닫히므로, 닫히면 잃는 것이 있는지는 루트만 안다.
    ;   OnChanged: 확인 · 자동 확인 변경 뒤에 불린다 (루트가 트레이 글자를 다시 그린다).
    __New(opts) {
        if !IsObject(opts) || !opts.HasProp("Manager")
            throw Error("UpdateWindow: an UpdateManager is required (opts.Manager).")
        this._mgr := opts.Manager
        this._lang := (opts.HasProp("Lang") && IsObject(opts.Lang)) ? opts.Lang : Lang("ko")
        if (opts.HasProp("AppName") && Trim(String(opts.AppName)) != "")
            this._appName := Trim(String(opts.AppName))
        this._dataDir := opts.HasProp("DataDir") ? Trim(String(opts.DataDir)) : ""
        this._levelNamesFn := opts.HasProp("LevelNames") ? opts.LevelNames : ""
        this._shell := opts.HasProp("Shell") ? opts.Shell : 0
        this._onInstall := opts.HasProp("OnInstall") ? opts.OnInstall : 0
        this._beforeInstall := opts.HasProp("BeforeInstall") ? opts.BeforeInstall : 0
        this._onChanged := opts.HasProp("OnChanged") ? opts.OnChanged : 0
        this._ctrls := Map()
        this._ctrls.CaseSense := "Off"
    }

    ; 테스트가 읽는 것들
    StatusText => (this._statusTxt = "") ? "" : this._statusTxt.Text
    UsageShown => (this._ctrls.Has("usage") ? this._ctrls["usage"].Text : "")
    GroupsShown => (this._ctrls.Has("groups") ? this._ctrls["groups"].Text : "")
    IsOpen => (this._gui != "")

    Show(display := true) {
        if (this._gui != "") {
            try {
                if display {
                    this._gui.Show()
                    WinActivate("ahk_id " . this._gui.Hwnd)
                }
                return
            }
        }
        this._Build()
        this.Refresh()
        if display
            this._gui.Show("w" . UpdateWindow.Width . " h" . this._height)   ; 오류 글로 늘어난 높이까지
    }

    Destroy() {
        try this._gui.Destroy()
        this._gui := ""
        this._ctrls := Map()
        this._ctrls.CaseSense := "Off"
        this._statusTxt := ""
        this._statusH := 40
        this._stack := []
    }

    ; --------------------------------------------------------------------------
    ; 화면 만들기
    ; --------------------------------------------------------------------------

    ; 창을 만들고 필요한 높이를 돌려준다. 사용법과 메뉴 그룹 글은 길이가 설정에 따라
    ; 다르므로, 글 칸은 높이를 주지 않고(AHK 가 줄바꿈까지 재서 정한다) 실제 높이를 읽어
    ; 그 아래를 쌓는다. 그룹 이름이 길어도 겹치지 않는다.
    _Build() {
        g := Gui("-MaximizeBox", this._lang.Tr("win.title", this._appName))
        g.SetFont("s9", "Segoe UI")
        g.OnEvent("Close", (*) => this.Destroy())
        g.OnEvent("Escape", (*) => this.Destroy())
        this._gui := g

        g.SetFont("s11 Bold")
        g.Add("Text", "x20 y16 w480 h24", this._appName . "   v" . this._mgr.CurrentVersion)
        g.SetFont("s9 Norm")

        ; --- 사용법 ---
        g.Add("Text", "x20 y48 w480 h1 0x10")      ; 가로줄
        g.SetFont("s9 Bold")
        g.Add("Text", "x20 y58 w480 h18", this._lang.Tr("usage.heading"))
        g.SetFont("s9 Norm")
        usage := g.Add("Text", "x20 y78 w480", UpdateWindow.UsageText(this._lang))
        this._ctrls["usage"] := usage
        y := this._Below(usage, 8)

        groups := g.Add("Text", "x20 y" . y . " w480", UpdateWindow.GroupsText(this._LevelNames(), this._lang))
        this._ctrls["groups"] := groups
        y := this._Below(groups, 8)

        if (this._dataDir != "") {
            g.SetFont("s8 c707070")
            dir := g.Add("Text", "x20 y" . y . " w480", this._lang.Tr("win.dir", this._dataDir))
            g.SetFont("s9 c000000")
            y := this._Below(dir, 4)
        }

        ; --- 업데이트 ---
        y += 6
        g.Add("Text", "x20 y" . y . " w480 h1 0x10")
        y += 12
        g.SetFont("s10")
        this._statusTxt := g.Add("Text", "x20 y" . y . " w480 h40", "")
        this._statusH := 40
        this._stack := []
        g.SetFont("s9")
        y += 46

        ; 버튼 폭은 언어와 무관하게 고정이다. 가장 긴 글자(영어 · 폴란드어의 [Download and
        ; install] · [Pobierz i zainstaluj], 20자)가 들어가도록 잡았다. 세 버튼이 20..496 에 놓인다.
        this._ctrls["check"] := this._Btn(g, "x20 y" . y . " w110 h30", this._lang.Tr("btn.check")
            , (*) => this._OnCheck())
        this._ctrls["install"] := this._Btn(g, "x138 y" . y . " w175 h30", this._lang.Tr("btn.install")
            , (*) => this._OnInstallClicked())
        this._ctrls["open"] := this._Btn(g, "x321 y" . y . " w175 h30", this._lang.Tr("btn.openRelease")
            , (*) => this._OnOpenRelease())
        y += 44

        this._stack.Push(this._ctrls["check"], this._ctrls["install"], this._ctrls["open"])
        auto := g.Add("CheckBox", "x20 y" . y . " w480 h20", this._lang.Tr("win.auto"))
        auto.OnEvent("Click", (*) => this._OnAutoClicked())
        this._ctrls["auto"] := auto
        y += 20
        ; 안내 글은 높이를 주지 않는다 - 영어 · 폴란드어는 한 줄을 넘을 수 있어 줄바꿈 높이를 잰다.
        g.SetFont("s8 c707070")
        hint := g.Add("Text", "x38 y" . y . " w462", this._lang.Tr("win.hint"))
        g.SetFont("s9 c000000")
        this._stack.Push(auto, hint)
        this._height := this._Below(hint, 16)
        return this._height
    }

    ; 컨트롤 바로 아래 y (+ 간격)
    _Below(ctl, gap := 0) {
        x := 0, y := 0, w := 0, h := 0
        ctl.GetPos(&x, &y, &w, &h)
        return y + h + gap
    }

    ; 메뉴 그룹 이름. 콜백이 없거나 던지면 "읽지 못함" 이다 - 창은 그래도 열린다.
    _LevelNames() {
        if !IsObject(this._levelNamesFn)
            return ""
        try {
            names := this._levelNamesFn.Call()
            return IsObject(names) ? names : ""
        } catch {
            return ""
        }
    }

    _Btn(g, options, text, handler) {
        btn := g.Add("Button", options, text)
        btn.OnEvent("Click", handler)
        return btn
    }

    ; --------------------------------------------------------------------------
    ; 다시 그리기
    ; --------------------------------------------------------------------------

    Refresh() {
        if (this._gui = "")
            return
        this._FillStatus()
        this._ApplyEnabled()
    }

    _FillStatus() {
        state := this._mgr.State
        text := UpdatePlan.StatusText(state, this._lang)
        if (state.Status = "available" && state.AssetName != "")
            text .= "`n" . this._lang.Tr("status.asset", state.AssetName, this._Mb(state.Size))
        this._statusTxt.Text := text
        this._FitStatus()
        if this._ctrls.Has("auto")
            this._ctrls["auto"].Value := this._mgr.IsEnabled ? 1 : 0
    }

    ; [지금 확인] 과 [릴리즈 페이지 열기] 는 언제나 누를 수 있다 - 자동 확인을 꺼도
    ; 사람이 묻는 것은 막지 않는다. [설치] 만 새 버전을 찾았을 때 열린다.
    _ApplyEnabled() {
        this._Enable("install", this._mgr.State.Status = "available")
    }

    _Enable(key, on) {
        if this._ctrls.Has(key)
            try this._ctrls[key].Enabled := !!on
    }

    ; 상태 글(오류 설명은 여러 줄일 수 있다)이 잘리지 않게 칸 높이를 글에 맞추고, 그 아래를 밀어 내린다.
    ; 짧아지면 다시 올라온다. 최소 높이는 처음 높이(40)다.
    _FitStatus() {
        if (this._statusTxt = "")
            return
        want := Max(40, this._TextHeight(this._statusTxt) + 4)
        delta := want - this._statusH
        if (delta = 0)
            return
        this._statusH := want
        this._statusTxt.Move(, , , want)
        x := 0, y := 0, w := 0, h := 0
        for ctl in this._stack {
            ctl.GetPos(&x, &y, &w, &h)
            ctl.Move(, y + delta)
        }
        this._height += delta        ; 모두 GUI 단위다 (GetPos · Move · Show 가 같은 단위)
        if DllCall("IsWindowVisible", "Ptr", this._gui.Hwnd)
            this._gui.Show("w" . UpdateWindow.Width . " h" . this._height . " NA")
    }

    ; GUI 단위 <-> Win32 픽셀. AHK 의 Add · Show · GetPos · Move 는 DPI 배율이 적용된 GUI 단위이고,
    ; DrawText 는 픽셀이다. 150% 에서 150 단위 = 225 픽셀이다 (순수 함수 - 시험이 읽는다).
    static ToPixels(units, dpi := 96) {
        return Round(units * dpi / 96)
    }
    ; 올림이다: 내림하면 마지막 줄이 한 칸 잘린다
    static ToUnits(pixels, dpi := 96) {
        return Ceil(pixels * 96 / dpi)
    }

    ; 컨트롤의 글이 지금 폭에서 차지하는 높이 (GUI 단위)
    _TextHeight(ctl) {
        x := 0, y := 0, w := 0, h := 0
        ctl.GetPos(&x, &y, &w, &h)
        dc := DllCall("GetDC", "Ptr", ctl.Hwnd, "Ptr")
        font := SendMessage(0x31, 0, 0, ctl.Hwnd)      ; WM_GETFONT
        old := DllCall("SelectObject", "Ptr", dc, "Ptr", font, "Ptr")
        rc := Buffer(16, 0)
        NumPut("Int", UpdateWindow.ToPixels(w, A_ScreenDPI), rc, 8)     ; 폭은 픽셀로
        DllCall("DrawTextW", "Ptr", dc, "Str", ctl.Text, "Int", -1, "Ptr", rc, "UInt", 0x410)   ; WORDBREAK | CALCRECT
        out := UpdateWindow.ToUnits(NumGet(rc, 12, "Int"), A_ScreenDPI)  ; 높이는 GUI 단위로
        DllCall("SelectObject", "Ptr", dc, "Ptr", old, "Ptr")
        DllCall("ReleaseDC", "Ptr", ctl.Hwnd, "Ptr", dc)
        return out
    }

    ; 오류를 사용자 언어로. UpdateManager.Fail 이 단 키(MsgKey)가 있으면 그 글자를, 없으면 원문을 쓴다.
    _ErrText(err) {
        if (HasProp(err, "MsgKey") && err.MsgKey != "") {
            args := (HasProp(err, "MsgArgs") && IsObject(err.MsgArgs)) ? err.MsgArgs : []
            return this._lang.Tr(err.MsgKey, args*)
        }
        return err.Message
    }

    _Mb(bytes) {
        if (bytes <= 0)
            return this._lang.Tr("status.sizeUnknown")
        return Round(bytes / 1048576, 1) . " MB"
    }

    ; --------------------------------------------------------------------------
    ; 동작
    ; --------------------------------------------------------------------------

    _OnCheck() {
        if this._busy
            return
        this._busy := true
        try {
            this._statusTxt.Text := this._lang.Tr("busy.checking")
            this._mgr.CheckNow(true)
            this._FillStatus()
            this._ApplyEnabled()
        } finally {
            this._busy := false
        }
        this._Changed()
    }

    ; 체크박스를 누르면 바로 저장한다. [저장] 버튼을 따로 두지 않는다 - 칸이 하나뿐이다.
    ; 저장하지 못하면 체크 표시를 실제 상태로 되돌린다. 표시와 실제가 어긋나면 안 된다.
    _OnAutoClicked() {
        want := !!this._ctrls["auto"].Value
        try {
            this._mgr.SetAutoCheck(want)
        } catch as err {
            this._ctrls["auto"].Value := this._mgr.IsEnabled ? 1 : 0
            MsgBox(this._lang.Tr("msg.saveFailed", this._ErrText(err)), this._lang.Tr("msg.title"), "Icon!")
            return
        }
        this._ctrls["auto"].Value := this._mgr.IsEnabled ? 1 : 0
        this._Changed()
    }

    ; 설치를 막을 까닭. 콜백이 없으면 막지 않는다. 콜백이 던지면 **막는다** -
    ; 물어볼 수 없었던 것을 "괜찮다" 로 읽으면 고치던 것을 말없이 잃는다.
    InstallBlocker() {
        if !IsObject(this._beforeInstall)
            return ""
        try {
            return Trim(String(this._beforeInstall.Call()))
        } catch as err {
            return this._lang.Tr("msg.blockerUnknown", this._ErrText(err))
        }
    }

    _Changed() {
        if IsObject(this._onChanged)
            try this._onChanged.Call()
    }

    ; ★ 설치는 되돌리기 어려운 동작이다. 무엇을 받았고 무엇을 확인했는지 보여주고
    ;   한 번 더 묻는다.
    _OnInstallClicked() {
        if this._busy
            return
        state := this._mgr.State
        if (state.Status != "available") {
            this._Note(this._lang.Tr("msg.noUpdate"))
            return
        }

        blocker := this.InstallBlocker()
        if (blocker != "") {
            this._Note(blocker)
            return
        }

        ; 번역한 단추 창 (MsgBox 단추는 Windows 언어를 따른다). 기본은 [아니요].
        if !AskDialog.YesNo(this._lang, this._lang.Tr("msg.confirmInstall", state.LatestVersion)
            , this._lang.Tr("msg.installTitle"), true, IsObject(this._gui) ? this._gui.Hwnd : 0)
            return

        this._busy := true
        path := ""
        try {
            this._statusTxt.Text := this._lang.Tr("busy.downloading")
            path := this._mgr.PrepareInstall()
        } catch as err {
            this._busy := false
            this._FillStatus()
            MsgBox(this._lang.Tr("msg.prepareFailed", this._ErrText(err)), this._lang.Tr("msg.title"), "Icon!")
            return
        }
        this._busy := false

        ; ★ 넘기기 **직전에** 한 번 더 본다. 묻는 동안 · 내려받는 동안 트레이에서 설정 창을 열 수 있다
        ;   (질문 창은 그때 있던 창만 잠근다). 그대로 넘기면 설치가 앱을 닫아 저장하지 않은 입력이 사라진다.
        blocker := this.InstallBlocker()
        if (blocker != "") {
            this._Note(blocker)
            return
        }

        try {
            this._mgr.HandOffTo(path)
        } catch as err {
            MsgBox(this._lang.Tr("msg.handoffFailed", this._ErrText(err), path), this._lang.Tr("msg.title"), "Icon!")
            return
        }

        if IsObject(this._onInstall)
            this._onInstall.Call(path)
    }

    ; 업데이터가 확인하는 바로 그 저장소의 릴리즈 페이지를 연다.
    _OnOpenRelease() {
        try {
            url := UpdatePlan.ReleasesUrl(this._mgr.Repository)
            if (url = "")
                throw Error(this._lang.Tr("msg.repoBad"))
            if !IsObject(this._shell)
                throw Error(this._lang.Tr("msg.noBrowser"))
            this._shell.OpenUrl(url)
        } catch as err {
            this._Note(this._lang.Tr("msg.openReleaseFailed", this._ErrText(err)))
        }
    }

    _Note(text) {
        MsgBox(text, this._lang.Tr("msg.title"), "Iconi")
    }
}
