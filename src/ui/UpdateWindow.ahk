#Requires AutoHotkey v2.0

; ==============================================================================
; src/ui/UpdateWindow.ahk
; L3 UI: 업데이트 확인 · 설치 · 채널 설정
;
; - #Include 도 전역 변수도 없다. 조립 루트가 포함한다.
; - 판단은 하나도 들고 있지 않다. UpdateManager(L2)와 UpdatePlan(L1)이 한다.
;   이 파일은 **보여주고 누른 것을 넘길 뿐**이라, 다시 그려도 동작이 바뀌지 않는다.
; - Show(false) 로 창을 띄우지 않고 전부 만들 수 있다 (테스트용).
;
; 왜 설정 탭이 아니라 창 하나인가:
;   업데이트는 "이 PC 설정" 과 성격이 다르다. 값을 고치는 일보다 **상태를 보고
;   결정하는 일**이 대부분이고(새 버전이 있나, 지금 설치할까), 그 결정에는 확인
;   버튼과 진행 상황이 따라붙는다. 네 번째 탭에 끼워 넣으면 둘 다 좁아진다.
;
; ★ 토큰은 넣을 수만 있고 **읽어서 보여주지 않는다.** 저장은 Windows 자격 증명
;   관리자가 하고, 이 창은 "들어 있다/없다" 만 안다.
; ==============================================================================

class UpdateWindow {
    static Width := 640
    static Height := 492

    _mgr := ""
    _settings := ""
    _shell := ""
    _onInstall := ""
    _beforeInstall := ""
    _onChanged := ""
    _gui := ""
    _ctrls := ""
    _statusTxt := ""
    _tokenTxt := ""
    _busy := false

    ; opts: { Manager, Settings, Shell?, OnInstall?, BeforeInstall?, OnChanged? }
    ;   OnInstall: 설치 파일을 넘긴 뒤 호출된다. 앱을 끝내는 일은 조립 루트가 한다.
    ;   BeforeInstall: 설치를 막을 까닭을 돌려준다 ("" 이면 막지 않는다). **내려받기 전에**
    ;     묻는다 - 설치하면 앱이 닫히므로, 닫히면 잃는 것이 있는지는 루트만 안다.
    ;   OnChanged: 확인 · 설정 저장 · 토큰 변경 뒤에 불린다 (루트가 트레이 글자를 다시 그린다).
    __New(opts) {
        if !IsObject(opts) || !opts.HasProp("Manager")
            throw Error("UpdateWindow: UpdateManager 가 필요합니다.")
        this._mgr := opts.Manager
        this._settings := opts.HasProp("Settings") ? opts.Settings : 0
        this._shell := opts.HasProp("Shell") ? opts.Shell : 0
        this._onInstall := opts.HasProp("OnInstall") ? opts.OnInstall : 0
        this._beforeInstall := opts.HasProp("BeforeInstall") ? opts.BeforeInstall : 0
        this._onChanged := opts.HasProp("OnChanged") ? opts.OnChanged : 0
        this._ctrls := Map()
        this._ctrls.CaseSense := "Off"
    }

    ; 테스트가 읽는 것들
    StatusText => (this._statusTxt = "") ? "" : this._statusTxt.Text
    TokenText => (this._tokenTxt = "") ? "" : this._tokenTxt.Text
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
        this._tokenTxt := ""
    }

    ; --------------------------------------------------------------------------
    ; 화면 만들기
    ; --------------------------------------------------------------------------

    _Build() {
        g := Gui("+Resize -MaximizeBox", "업데이트")
        g.SetFont("s9", "Segoe UI")
        g.OnEvent("Close", (*) => this.Destroy())
        this._gui := g

        g.SetFont("s11 Bold")
        g.Add("Text", "x20 y16 w600 h24", "업데이트")
        g.SetFont("s9 Norm")

        g.Add("Text", "x20 y46 w600 h18", "현재 버전: v" . this._mgr.CurrentVersion)

        ; --- 상태 ---
        g.Add("Text", "x20 y74 w600 h1 0x10")      ; 가로줄
        g.SetFont("s10")
        this._statusTxt := g.Add("Text", "x20 y86 w600 h40", "")
        g.SetFont("s9")

        this._ctrls["check"] := this._Btn(g, "x20 y132 w120 h30", "지금 확인"
            , (*) => this._OnCheck())
        this._ctrls["install"] := this._Btn(g, "x148 y132 w140 h30", "내려받아 설치"
            , (*) => this._OnInstallClicked())
        this._ctrls["open"] := this._Btn(g, "x296 y132 w150 h30", "릴리즈 페이지 열기"
            , (*) => this._OnOpenRelease())

        ; --- 설정 ---
        g.Add("Text", "x20 y178 w600 h1 0x10")
        g.SetFont("s10 Bold")
        g.Add("Text", "x20 y190 w300 h20", "어디서 가져올까")
        g.SetFont("s9 Norm")

        this._Label(g, 20, 222, "확인 방식")
        dd := g.Add("DropDownList", "x150 y220 w180", UpdatePlan.Channels)
        dd.OnEvent("Change", (*) => this._OnChannelChange())
        this._ctrls["Channel"] := dd
        this._Hint(g, 340, 224, 280, "Off 면 아무것도 확인하지 않습니다")

        this._Label(g, 20, 254, "저장소")
        this._ctrls["Repository"] := g.Add("Edit", "x150 y252 w300 h24")
        this._Hint(g, 458, 256, 162, "소유자/이름. 비우면 기본 저장소")

        this._Label(g, 20, 286, "공유 폴더")
        this._ctrls["SharePath"] := g.Add("Edit", "x150 y284 w300 h24")
        this._Hint(g, 458, 288, 162, "\\서버\공유\...")

        this._Label(g, 20, 318, "확인 간격")
        this._ctrls["CheckIntervalHours"] := g.Add("Edit", "x150 y316 w70 h24 Number")
        this._Hint(g, 228, 320, 392, "시간. 0 이면 열 때마다 확인합니다")

        this._Btn(g, "x150 y350 w110 h28", "설정 저장", (*) => this._OnSaveSettings())

        ; --- 토큰 ---
        g.Add("Text", "x20 y390 w600 h1 0x10")
        this._Label(g, 20, 406, "토큰")
        this._tokenTxt := g.Add("Text", "x150 y408 w300 h20", "")
        this._ctrls["token"] := this._Btn(g, "x20 y434 w124 h28", "토큰 넣기"
            , (*) => this._OnSetToken())
        this._ctrls["forget"] := this._Btn(g, "x152 y434 w124 h28", "토큰 지우기"
            , (*) => this._OnClearToken())

        g.SetFont("s8 c707070")
        g.Add("Text", "x288 y438 w332 h36",
            "공개 저장소는 토큰이 필요 없습니다. 비공개 저장소에서 받을 때만 넣으세요."
            . " 토큰은 Windows 자격 증명 관리자에만 저장됩니다.")
        g.SetFont("s9 c000000")
    }

    _Label(g, x, y, text) {
        return g.Add("Text", "x" . x . " y" . (y + 2) . " w124 h20", text)
    }

    _Hint(g, x, y, w, text) {
        g.SetFont("s8 c707070")
        ctl := g.Add("Text", "x" . x . " y" . y . " w" . w . " h32", text)
        g.SetFont("s9 c000000")
        return ctl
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
        this._FillSettings()
        this._FillStatus()
        this._ApplyEnabled()
    }

    _FillSettings() {
        if !IsObject(this._settings)
            return
        for key in ["Channel", "Repository", "SharePath", "CheckIntervalHours"] {
            if !this._ctrls.Has(key)
                continue
            ; DropDownList 의 .Value 는 **번호**다. 이름으로 고르려면 .Text 여야 한다.
            ; 설정 탭(_SetCtrlValue)과 같은 방식으로 둘 다 시도한다.
            ctl := this._ctrls[key]
            value := String(this._settings.Get(key))
            try {
                ctl.Value := value
            } catch {
                try ctl.Text := value
            }
        }
    }

    _FillStatus() {
        state := this._mgr.State
        text := UpdatePlan.StatusText(state)
        if (state.Status = "available" && state.AssetName != "")
            text .= "`n" . state.AssetName . " (" . this._Mb(state.Size) . ")"
        this._statusTxt.Text := text
        this._tokenTxt.Text := this._mgr.HasToken()
            ? "들어 있습니다" : "아직 넣지 않았습니다 (공개 저장소는 필요 없습니다)"
    }

    ; 채널에 따라 쓸 수 없는 칸은 잠근다. 고쳐도 반영되지 않는 칸을 열어 두면
    ; "고쳤는데 왜 안 되지" 를 겪는다 (설정 탭과 같은 규칙).
    _ApplyEnabled() {
        channel := this._ctrls.Has("Channel") ? String(this._ctrls["Channel"].Text) : "Off"
        isGit := (channel = "GitHub")
        isShare := (channel = "LocalShare")

        this._Enable("Repository", isGit)
        this._Enable("SharePath", isShare)
        this._Enable("token", isGit)
        this._Enable("forget", isGit)
        this._Enable("open", isGit)
        this._Enable("check", channel != "Off")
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

    _OnChannelChange() {
        this._ApplyEnabled()
    }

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

    ; ★ 저장소 칸이 비어 있으면 기본 저장소다 (업데이터가 확인하는 곳과 같은 곳).
    ;   전에는 칸의 글자만 읽어서, 칸을 비워 둔 보통의 경우에 이 버튼이 실패했다.
    _OnOpenRelease() {
        try {
            url := UpdatePlan.ReleasesUrl(this._mgr.EffectiveRepository)
            if (url = "")
                throw Error("저장소 이름이 소유자/이름 모양이 아닙니다.")
            if !IsObject(this._shell)
                throw Error("브라우저를 열 수 없습니다.")
            this._shell.OpenUrl(url)
        } catch as err {
            this._Note("릴리즈 페이지를 열지 못했습니다.`n`n" . err.Message)
        }
    }

    ; 값을 **전부 검증한 뒤에만** 쓴다. 하나라도 거부되면 아무것도 저장하지 않는다
    ; (설정 탭과 같은 규칙).
    _OnSaveSettings() {
        if !IsObject(this._settings) {
            this._Note("이 창에서는 설정을 고칠 수 없습니다.")
            return
        }

        channel := UpdatePlan.NormalizeChannel(this._ctrls["Channel"].Text)
        repo := Trim(String(this._ctrls["Repository"].Value))
        share := Trim(String(this._ctrls["SharePath"].Value))
        hours := Trim(String(this._ctrls["CheckIntervalHours"].Value))

        try {
            ; 비워 두면 기본 저장소를 쓴다 - 비운 것은 틀린 것이 아니다
            if (channel = "GitHub" && repo != "")
                UpdatePlan.ValidateRepository(repo)
            if (channel = "LocalShare")
                share := UpdatePlan.ValidateSharePath(share)
            if !RegExMatch(hours, "^[0-9]+$")
                throw Error("확인 간격은 0 이상의 숫자여야 합니다.")
        } catch as err {
            this._Note(err.Message)
            return
        }

        try {
            this._settings.Set("Channel", channel)
            this._settings.Set("Repository", repo)
            this._settings.Set("SharePath", share)
            this._settings.Set("CheckIntervalHours", hours)
            this._settings.Save()
        } catch as err {
            MsgBox("설정을 저장하지 못했습니다.`n`n" . err.Message, "업데이트", "Icon!")
            return
        }
        this.Refresh()
        this._Changed()
        this._Note("저장했습니다.")
    }

    _OnSetToken() {
        value := ""
        ib := InputBox("읽기 전용 토큰을 붙여 넣으세요."
            . "`n`n저장소 하나에 대한 Contents: Read-only 토큰이면 충분합니다."
            , "업데이트 토큰", "w460 h150 Password")
        if (ib.Result != "OK")
            return
        value := ib.Value
        try {
            this._mgr.SetToken(value)
        } catch as err {
            ; err.Message 에 토큰을 넣지 않는 것은 UpdateManager 의 책임이다
            this._Note("토큰을 저장하지 못했습니다.`n`n" . err.Message)
            return
        }
        value := ""
        this._FillStatus()
        this._Changed()
        this._Note("토큰을 저장했습니다.")
    }

    _OnClearToken() {
        if (MsgBox("저장된 업데이트 토큰을 지울까요?", "토큰 지우기", "YesNo Icon? Default2") != "Yes")
            return
        this._mgr.ClearToken()
        this._FillStatus()
        this._ApplyEnabled()
        this._Changed()
    }

    _Note(text) {
        MsgBox(text, "업데이트", "Iconi")
    }
}
