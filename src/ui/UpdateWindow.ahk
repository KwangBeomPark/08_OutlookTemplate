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
    ; 한 줄이 창 폭(480px)을 넘지 않게 짧게 끊는다.
    static UsageLines := [
        "Win + Shift + Z 를 누르면 메뉴가 열립니다.",
        "누른 채로 Z 를 한 번 더 누를 때마다 다음 메뉴 그룹으로 바뀌고,",
        "손을 떼면 그 그룹의 메뉴가 열립니다.",
        "고른 줄에 적힌 받는 사람 · 참조 · 본문으로 전달 초안을 만듭니다.",
        "보내는 것은 직접 하십니다. 이 앱은 메일을 보내지 않습니다."
    ]

    static UsageText() {
        out := ""
        for line in UpdateWindow.UsageLines
            out .= (out = "" ? "" : "`n") . line
        return out
    }

    ; 지금 설정된 메뉴 그룹을 "Z 1번 → 이름" 줄로. 이름은 사용자의 설정에서 온다.
    ;   names = "" (읽지 못함) | [] (없음) | ["이름1", "이름2", ...]
    static GroupsText(names) {
        if !IsObject(names)
            return "설정을 읽지 못해 메뉴 그룹을 보여 드릴 수 없습니다."
        if (names.Length = 0)
            return "메뉴 그룹이 하나도 없습니다."
        out := "지금 설정된 메뉴 그룹"
        for i, name in names
            out .= "`n  Z " . i . "번 → " . Trim(String(name))
        return out
    }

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
    _busy := false

    ; opts: { Manager, AppName?, DataDir?, LevelNames?, Shell?, OnInstall?, BeforeInstall?, OnChanged? }
    ;   LevelNames: 지금 메뉴 그룹 이름 배열을 돌려준다 (못 읽었으면 ""). 창을 만들 때마다
    ;     묻는다 - 설정을 다시 읽으면 이름이 바뀔 수 있다.
    ;   OnInstall: 설치 파일을 넘긴 뒤 호출된다. 앱을 끝내는 일은 조립 루트가 한다.
    ;   BeforeInstall: 설치를 막을 까닭을 돌려준다 ("" 이면 막지 않는다). **내려받기 전에**
    ;     묻는다 - 설치하면 앱이 닫히므로, 닫히면 잃는 것이 있는지는 루트만 안다.
    ;   OnChanged: 확인 · 자동 확인 변경 뒤에 불린다 (루트가 트레이 글자를 다시 그린다).
    __New(opts) {
        if !IsObject(opts) || !opts.HasProp("Manager")
            throw Error("UpdateWindow: UpdateManager 가 필요합니다.")
        this._mgr := opts.Manager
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
        h := this._Build()
        this.Refresh()
        if display
            this._gui.Show("w" . UpdateWindow.Width . " h" . h)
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

    ; 창을 만들고 필요한 높이를 돌려준다. 사용법과 메뉴 그룹 글은 길이가 설정에 따라
    ; 다르므로, 글 칸은 높이를 주지 않고(AHK 가 줄바꿈까지 재서 정한다) 실제 높이를 읽어
    ; 그 아래를 쌓는다. 그룹 이름이 길어도 겹치지 않는다.
    _Build() {
        g := Gui("-MaximizeBox", this._appName . " - 정보 · 업데이트")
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
        g.Add("Text", "x20 y58 w480 h18", "사용법")
        g.SetFont("s9 Norm")
        usage := g.Add("Text", "x20 y78 w480", UpdateWindow.UsageText())
        this._ctrls["usage"] := usage
        y := this._Below(usage, 8)

        groups := g.Add("Text", "x20 y" . y . " w480", UpdateWindow.GroupsText(this._LevelNames()))
        this._ctrls["groups"] := groups
        y := this._Below(groups, 8)

        if (this._dataDir != "") {
            g.SetFont("s8 c707070")
            dir := g.Add("Text", "x20 y" . y . " w480", "설정 폴더: " . this._dataDir)
            g.SetFont("s9 c000000")
            y := this._Below(dir, 4)
        }

        ; --- 업데이트 ---
        y += 6
        g.Add("Text", "x20 y" . y . " w480 h1 0x10")
        y += 12
        g.SetFont("s10")
        this._statusTxt := g.Add("Text", "x20 y" . y . " w480 h40", "")
        g.SetFont("s9")
        y += 46

        this._ctrls["check"] := this._Btn(g, "x20 y" . y . " w120 h30", "지금 확인"
            , (*) => this._OnCheck())
        this._ctrls["install"] := this._Btn(g, "x148 y" . y . " w140 h30", "내려받아 설치"
            , (*) => this._OnInstallClicked())
        this._ctrls["open"] := this._Btn(g, "x296 y" . y . " w150 h30", "릴리즈 페이지 열기"
            , (*) => this._OnOpenRelease())
        y += 44

        auto := g.Add("CheckBox", "x20 y" . y . " w480 h20", "하루에 한 번 자동으로 확인")
        auto.OnEvent("Click", (*) => this._OnAutoClicked())
        this._ctrls["auto"] := auto
        y += 20
        g.SetFont("s8 c707070")
        g.Add("Text", "x38 y" . y . " w462 h18"
            , "새 버전이 있으면 트레이 글자만 바뀝니다. 설치는 언제나 직접 고르십니다.")
        g.SetFont("s9 c000000")
        return y + 18 + 16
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
