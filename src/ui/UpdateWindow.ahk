#Requires AutoHotkey v2.0

; ==============================================================================
; src/ui/UpdateWindow.ahk
; L3 UI: 업데이트 확인 · 설치
;
; - #Include 도 전역 변수도 없다. 조립 루트가 포함한다.
; - 판단은 하나도 들고 있지 않다. UpdateManager(L2)와 UpdatePlan(L1)이 한다.
;   이 파일은 **보여주고 누른 것을 넘길 뿐**이라, 다시 그려도 동작이 바뀌지 않는다.
; - Show(false) 로 창을 띄우지 않고 전부 만들 수 있다 (테스트용).
;
; 화면에 있는 것 (1.4.1):
;   현재 버전 · 상태 · [지금 확인] · [내려받아 설치] · [릴리즈 페이지 열기]
;   · [ ] 하루에 한 번 자동으로 확인
;
; ★ 전에는 "어디서 가져올까"(확인 방식 · 저장소 · 공유 폴더 · 확인 간격 · 설정 저장)와
;   토큰 칸이 있었다. 저장소가 공개되면서 가져올 곳은 하나뿐이고 토큰은 쓸 일이 없어져,
;   사장님이 "너무 과하다" 고 하셔서 지웠다 (1.4.1). 고를 것이 없는 칸을 보여주면
;   무엇을 골라야 하는지 고민하게 만든다.
; ==============================================================================

class UpdateWindow {
    static Width := 520
    static Height := 250

    _mgr := ""
    _shell := ""
    _onInstall := ""
    _beforeInstall := ""
    _onChanged := ""
    _gui := ""
    _ctrls := ""
    _statusTxt := ""
    _busy := false

    ; opts: { Manager, Shell?, OnInstall?, BeforeInstall?, OnChanged? }
    ;   OnInstall: 설치 파일을 넘긴 뒤 호출된다. 앱을 끝내는 일은 조립 루트가 한다.
    ;   BeforeInstall: 설치를 막을 까닭을 돌려준다 ("" 이면 막지 않는다). **내려받기 전에**
    ;     묻는다 - 설치하면 앱이 닫히므로, 닫히면 잃는 것이 있는지는 루트만 안다.
    ;   OnChanged: 확인 · 자동 확인 변경 뒤에 불린다 (루트가 트레이 글자를 다시 그린다).
    __New(opts) {
        if !IsObject(opts) || !opts.HasProp("Manager")
            throw Error("UpdateWindow: UpdateManager 가 필요합니다.")
        this._mgr := opts.Manager
        this._shell := opts.HasProp("Shell") ? opts.Shell : 0
        this._onInstall := opts.HasProp("OnInstall") ? opts.OnInstall : 0
        this._beforeInstall := opts.HasProp("BeforeInstall") ? opts.BeforeInstall : 0
        this._onChanged := opts.HasProp("OnChanged") ? opts.OnChanged : 0
        this._ctrls := Map()
        this._ctrls.CaseSense := "Off"
    }

    ; 테스트가 읽는 것들
    StatusText => (this._statusTxt = "") ? "" : this._statusTxt.Text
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
            this._gui.Show("w" . UpdateWindow.Width . " h" . UpdateWindow.Height)
    }

    Destroy() {
        try this._gui.Destroy()
        this._gui := ""
        this._ctrls := Map()
        this._ctrls.CaseSense := "Off"
        this._statusTxt := ""
    }

    ; --------------------------------------------------------------------------
    ; 화면 만들기
    ; --------------------------------------------------------------------------

    _Build() {
        g := Gui("-MaximizeBox", "업데이트")
        g.SetFont("s9", "Segoe UI")
        g.OnEvent("Close", (*) => this.Destroy())
        g.OnEvent("Escape", (*) => this.Destroy())
        this._gui := g

        g.SetFont("s11 Bold")
        g.Add("Text", "x20 y16 w480 h24", "업데이트")
        g.SetFont("s9 Norm")

        g.Add("Text", "x20 y46 w480 h18", "현재 버전: v" . this._mgr.CurrentVersion)

        ; --- 상태 ---
        g.Add("Text", "x20 y74 w480 h1 0x10")      ; 가로줄
        g.SetFont("s10")
        this._statusTxt := g.Add("Text", "x20 y86 w480 h40", "")
        g.SetFont("s9")

        this._ctrls["check"] := this._Btn(g, "x20 y132 w120 h30", "지금 확인"
            , (*) => this._OnCheck())
        this._ctrls["install"] := this._Btn(g, "x148 y132 w140 h30", "내려받아 설치"
            , (*) => this._OnInstallClicked())
        this._ctrls["open"] := this._Btn(g, "x296 y132 w150 h30", "릴리즈 페이지 열기"
            , (*) => this._OnOpenRelease())

        ; --- 자동 확인 ---
        g.Add("Text", "x20 y178 w480 h1 0x10")
        auto := g.Add("CheckBox", "x20 y190 w480 h20", "하루에 한 번 자동으로 확인")
        auto.OnEvent("Click", (*) => this._OnAutoClicked())
        this._ctrls["auto"] := auto
        g.SetFont("s8 c707070")
        g.Add("Text", "x38 y210 w462 h18"
            , "새 버전이 있으면 트레이 글자만 바뀝니다. 설치는 언제나 직접 고르십니다.")
        g.SetFont("s9 c000000")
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
        text := UpdatePlan.StatusText(state)
        if (state.Status = "available" && state.AssetName != "")
            text .= "`n" . state.AssetName . " (" . this._Mb(state.Size) . ")"
        this._statusTxt.Text := text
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

    _Mb(bytes) {
        if (bytes <= 0)
            return "크기 모름"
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
            this._statusTxt.Text := "확인하는 중..."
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
            MsgBox("설정을 저장하지 못했습니다.`n`n" . err.Message, "업데이트", "Icon!")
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
            return "설치해도 되는지 확인하지 못했습니다.`n`n" . err.Message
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
            this._Note("설치할 새 버전이 없습니다.")
            return
        }

        blocker := this.InstallBlocker()
        if (blocker != "") {
            this._Note(blocker)
            return
        }

        if (MsgBox("v" . state.LatestVersion . " 를 내려받아 설치할까요?"
            . "`n`n받은 뒤 크기 · SHA-256 · 서명(게시자)을 확인하고,"
            . " 하나라도 맞지 않으면 설치하지 않습니다."
            . "`n`n설치하는 동안 이 프로그램은 닫혔다가, 끝나면 저절로 다시 켜집니다."
            . " 설정 폴더(UserSetting)는 그대로 보존됩니다."
            , "업데이트 설치", "YesNo Icon? Default2") != "Yes")
            return

        this._busy := true
        path := ""
        try {
            this._statusTxt.Text := "내려받는 중..."
            path := this._mgr.PrepareInstall()
        } catch as err {
            this._busy := false
            this._FillStatus()
            MsgBox("설치를 준비하지 못했습니다.`n`n" . err.Message, "업데이트", "Icon!")
            return
        }
        this._busy := false

        try {
            this._mgr.HandOffTo(path)
        } catch as err {
            MsgBox("설치 프로그램을 띄우지 못했습니다.`n`n" . err.Message
                . "`n`n받아 둔 파일: " . path, "업데이트", "Icon!")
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
                throw Error("저장소 이름이 소유자/이름 모양이 아닙니다.")
            if !IsObject(this._shell)
                throw Error("브라우저를 열 수 없습니다.")
            this._shell.OpenUrl(url)
        } catch as err {
            this._Note("릴리즈 페이지를 열지 못했습니다.`n`n" . err.Message)
        }
    }

    _Note(text) {
        MsgBox(text, "업데이트", "Iconi")
    }
}
