#Requires AutoHotkey v2.0

; ==============================================================================
; test_updatewindow.ahk - ui/UpdateWindow.ahk 검증
;
; Show(false) 로 **창을 띄우지 않고** 컨트롤을 전부 만들고 자료까지 채운다.
; 설정 화면(test_manager_window.ahk)과 같은 방식이다 - 화면 없이 검증할 수 있는
; 최대치가 이것이고, 좌표 오타와 자료 채우기 오류는 여기서 전부 잡힌다.
;
; 누르는 것(확인 · 설치 · 토큰)은 사람이 봐야 하지만, **버튼이 언제 잠기는지**는
; 여기서 못 박는다 - 설치할 것이 없는데 [설치] 가 눌리면 안 된다.
; ==============================================================================

#Include TestHarness.ahk
#Include ..\src\domain\ReleaseJson.ahk
#Include ..\src\domain\UpdatePlan.ahk
#Include ..\src\ui\UpdateWindow.ahk

T.Init("UpdateWindow")

global WindowSrc := A_ScriptDir . "\..\src\ui\UpdateWindow.ahk"

; ------------------------------------------------------------------------------
; 가짜 업데이터와 설정
; ------------------------------------------------------------------------------

class StubManager {
    _state := ""
    _hasToken := false
    Checked := 0
    Prepared := 0
    HandedOff := ""

    __New(status := "unknown", version := "", hasToken := false) {
        this._state := { Status: status, LatestVersion: version
            , AssetName: (version != "" ? ("App08_OutlookTemplate-Setup_v" . version . ".exe") : "")
            , Sha256: "", Size: 1234567, AssetId: 0, SourcePath: "", ErrorMessage: "" }
        this._hasToken := hasToken
    }

    CurrentVersion => "1.0.1"
    EffectiveRepository := "Owner/Repo"
    State => this._state
    StatusText => UpdatePlan.StatusText(this._state)
    IsEnabled => true
    HasToken() => this._hasToken
    SetToken(t) => (this._hasToken := true)
    ClearToken() => (this._hasToken := false, true)
    CheckNow(force := false) => (this.Checked += 1, this._state)
    PrepareInstall(dir := "") => (this.Prepared += 1, "C:\nowhere\setup.exe")
    HandOffTo(path) => (this.HandedOff := path, true)
}

class StubSettings {
    _v := ""
    Saved := 0
    __New(channel := "Off") {
        this._v := Map()
        this._v.CaseSense := "Off"
        this._v["Channel"] := channel
        this._v["Repository"] := "Owner/Repo"
        this._v["SharePath"] := ""
        this._v["CheckIntervalHours"] := 24
    }
    Get(key) {
        if !this._v.Has(key)
            throw Error("알 수 없는 설정 키: " . key)
        return this._v[key]
    }
    Set(key, value) {
        this._v[key] := value
    }
    Save() {
        this.Saved += 1
    }
}

MakeWindow(status := "unknown", version := "", channel := "Off", hasToken := false) {
    mgr := StubManager(status, version, hasToken)
    settings := StubSettings(channel)
    win := UpdateWindow({ Manager: mgr, Settings: settings })
    win.Show(false)
    return { Win: win, Mgr: mgr, Settings: settings }
}

; ------------------------------------------------------------------------------
; 1. 창이 만들어진다
; ------------------------------------------------------------------------------

CaseBuildsWithoutShowing() {
    kit := MakeWindow()
    T.True(kit.Win.IsOpen, "창을 만들지 못했습니다")
    kit.Win.Destroy()
    T.False(kit.Win.IsOpen, "Destroy 뒤에도 열려 있다고 합니다")
}
T.Case("창을 띄우지 않고 만들 수 있다", "F-210", CaseBuildsWithoutShowing)

CaseShowTwiceIsSafe() {
    kit := MakeWindow()
    T.NoThrow(() => kit.Win.Show(false), "두 번 열면 던집니다")
    kit.Win.Destroy()
}
T.Case("두 번 열어도 괜찮다", "F-210", CaseShowTwiceIsSafe)

CaseDestroyTwiceIsSafe() {
    kit := MakeWindow()
    kit.Win.Destroy()
    T.NoThrow(() => kit.Win.Destroy(), "두 번 닫으면 던집니다")
}
T.Case("두 번 닫아도 괜찮다", "F-210", CaseDestroyTwiceIsSafe)

; ------------------------------------------------------------------------------
; 2. 상태를 보여준다
; ------------------------------------------------------------------------------

CaseShowsVersionWhenAvailable() {
    kit := MakeWindow("available", "1.0.2", "GitHub", true)
    T.Contains(kit.Win.StatusText, "1.0.2", "새 버전 번호를 보여주지 않습니다")
    T.Contains(kit.Win.StatusText, "App08_OutlookTemplate-Setup_v1.0.2.exe"
        , "무엇을 받는지 보여주지 않습니다")
    kit.Win.Destroy()
}
T.Case("새 버전이 있으면 무엇을 받는지 보여준다", "F-211", CaseShowsVersionWhenAvailable)

CaseShowsOffState() {
    kit := MakeWindow("off")
    T.Contains(kit.Win.StatusText, "꺼져")
    kit.Win.Destroy()
}
T.Case("꺼져 있으면 그렇게 말한다", "F-211", CaseShowsOffState)

CaseShowsTokenPresence() {
    kit := MakeWindow("unknown", "", "GitHub", false)
    T.Contains(kit.Win.TokenText, "아직", "토큰이 없는데 있다고 합니다")
    kit.Win.Destroy()

    kit2 := MakeWindow("unknown", "", "GitHub", true)
    T.Contains(kit2.Win.TokenText, "들어", "토큰이 있는데 없다고 합니다")
    kit2.Win.Destroy()
}
T.Case("토큰이 들어 있는지 보여준다", "F-211", CaseShowsTokenPresence)

; ★ 토큰 **값**을 화면에 되살리지 않는다. 자격 증명 관리자에서 읽어다 칸에
;   채워 넣는 코드가 생기면 어깨너머로 새어 나간다.
CaseNeverReadsTokenBack() {
    src := FileRead(WindowSrc, "UTF-8")
    code := ""
    for line in StrSplit(src, "`n") {
        if (SubStr(Trim(line), 1, 1) = ";")
            continue
        code .= line . "`n"
    }
    T.False(InStr(code, ".Read(") > 0, "★ 창이 토큰 값을 읽어 옵니다")
    T.Contains(code, "HasToken", "들어 있는지 여부로만 다뤄야 합니다")
    T.Contains(code, "Password", "토큰 입력 칸이 가려지지 않습니다")
}
T.Case("★ 토큰 값을 화면으로 되살리지 않는다", "F-211", CaseNeverReadsTokenBack)

; ------------------------------------------------------------------------------
; 3. 버튼이 언제 잠기는가
; ------------------------------------------------------------------------------

Ctrl(win, key) {
    return win._ctrls[key]
}

; ★ 받을 것이 없는데 [설치] 가 눌리면, 사용자는 눌렀는데 아무 일도 안 일어난다.
CaseInstallDisabledWithoutUpdate() {
    kit := MakeWindow("up_to_date", "1.0.1", "GitHub", true)
    T.False(Ctrl(kit.Win, "install").Enabled, "★ 설치할 것이 없는데 [설치] 가 열려 있습니다")
    kit.Win.Destroy()

    kit2 := MakeWindow("available", "1.0.2", "GitHub", true)
    T.True(Ctrl(kit2.Win, "install").Enabled, "새 버전이 있는데 [설치] 가 잠겨 있습니다")
    kit2.Win.Destroy()
}
T.Case("★ 설치할 것이 없으면 설치 버튼이 잠긴다", "F-212", CaseInstallDisabledWithoutUpdate)

CaseCheckDisabledWhenOff() {
    kit := MakeWindow("off", "", "Off")
    T.False(Ctrl(kit.Win, "check").Enabled, "꺼져 있는데 [지금 확인] 이 열려 있습니다")
    kit.Win.Destroy()
}
T.Case("꺼져 있으면 확인 버튼이 잠긴다", "F-212", CaseCheckDisabledWhenOff)

; 채널에 맞지 않는 칸은 잠근다. 고쳐도 반영되지 않는 칸을 열어 두면
; "고쳤는데 왜 안 되지" 를 겪는다.
CaseFieldsFollowChannel() {
    git := MakeWindow("unknown", "", "GitHub", true)
    T.True(Ctrl(git.Win, "Repository").Enabled, "GitHub 채널인데 저장소 칸이 잠겨 있습니다")
    T.False(Ctrl(git.Win, "SharePath").Enabled, "GitHub 채널인데 공유 폴더 칸이 열려 있습니다")
    T.True(Ctrl(git.Win, "token").Enabled, "GitHub 채널인데 토큰 버튼이 잠겨 있습니다")
    git.Win.Destroy()

    share := MakeWindow("unknown", "", "LocalShare")
    T.True(Ctrl(share.Win, "SharePath").Enabled, "공유 채널인데 폴더 칸이 잠겨 있습니다")
    T.False(Ctrl(share.Win, "Repository").Enabled, "공유 채널인데 저장소 칸이 열려 있습니다")
    T.False(Ctrl(share.Win, "token").Enabled
        , "공유 채널은 토큰이 필요 없는데 버튼이 열려 있습니다")
    share.Win.Destroy()
}
T.Case("채널에 맞지 않는 칸은 잠근다", "F-212", CaseFieldsFollowChannel)

CaseFillsSettingsFromStore() {
    kit := MakeWindow("unknown", "", "GitHub", true)
    T.Equal(String(Ctrl(kit.Win, "Repository").Value), "Owner/Repo"
        , "저장소 값을 칸에 채우지 않았습니다")
    T.Equal(String(Ctrl(kit.Win, "CheckIntervalHours").Value), "24")
    kit.Win.Destroy()
}
T.Case("설정값을 칸에 채운다", "F-212", CaseFillsSettingsFromStore)

; ------------------------------------------------------------------------------
; 3.5 설치 전 확인 · 트레이 알림 · 릴리즈 페이지 (1.4.0 재배선)
; ------------------------------------------------------------------------------

ThrowingBlocker(*) {
    throw Error("볼 수 없음")
}

; ★ 설치하면 앱이 닫힌다. 루트가 "잃을 것이 있다" 고 하면 막는다. 물어볼 수 없었으면
;   그것도 막는다 - 모르는 것을 "괜찮다" 로 읽지 않는다.
CaseInstallBlockerRules() {
    none := MakeWindow("available", "1.0.2")
    T.Equal(none.Win.InstallBlocker(), "", "콜백이 없는데 막습니다")
    none.Win.Destroy()

    mgr := StubManager("available", "1.0.2")
    win := UpdateWindow({ Manager: mgr, Settings: StubSettings("GitHub")
        , BeforeInstall: (*) => "설정 화면이 열려 있습니다." })
    T.Contains(win.InstallBlocker(), "설정 화면", "루트가 준 까닭을 버렸습니다")

    ok := UpdateWindow({ Manager: mgr, Settings: StubSettings("GitHub")
        , BeforeInstall: (*) => "" })
    T.Equal(ok.InstallBlocker(), "", "괜찮다는데 막습니다")

    bad := UpdateWindow({ Manager: mgr, Settings: StubSettings("GitHub")
        , BeforeInstall: ThrowingBlocker })
    T.True(bad.InstallBlocker() != "", "★ 확인이 실패했는데 설치를 허락합니다")

    ; 설치 버튼은 내려받기(PrepareInstall)보다 먼저 묻는다
    src := FileRead(WindowSrc, "UTF-8")
    iAsk := InStr(src, "blocker := this.InstallBlocker()")
    iPrep := InStr(src, "this._mgr.PrepareInstall()")
    T.True(iAsk > 0 && iAsk < iPrep, "★ 내려받은 뒤에야 막을지 묻습니다")
}
T.Case("★ 설치 전에 잃을 것이 있는지 묻는다", "F-212", CaseInstallBlockerRules)

; 확인한 결과가 트레이 글자에 반영되도록 루트에 알린다.
CaseCheckNotifiesRoot() {
    mgr := StubManager("available", "1.0.2")
    calls := []
    win := UpdateWindow({ Manager: mgr, Settings: StubSettings("GitHub")
        , OnChanged: (*) => calls.Push(1) })
    win.Show(false)
    win._OnCheck()
    T.Equal(mgr.Checked, 1, "확인하지 않았습니다")
    T.Equal(calls.Length, 1, "확인한 뒤 루트에 알리지 않았습니다")
    win.Destroy()
}
T.Case("확인하면 루트에 알린다", "F-212", CaseCheckNotifiesRoot)

class StubShell {
    Opened := ""
    OpenUrl(url) {
        this.Opened := url
    }
}

; ★ 저장소 칸이 비어 있어도(보통의 공개 사용자) 릴리즈 페이지가 열린다.
;   전에는 칸의 글자만 읽어서 이 경우에 실패했다.
CaseOpenReleaseUsesEffectiveRepository() {
    mgr := StubManager()
    mgr.EffectiveRepository := "KwangBeomPark/08_OutlookTemplate"
    settings := StubSettings("GitHub")
    settings.Set("Repository", "")
    shell := StubShell()
    win := UpdateWindow({ Manager: mgr, Settings: settings, Shell: shell })
    win._OnOpenRelease()
    T.Equal(shell.Opened, "https://github.com/KwangBeomPark/08_OutlookTemplate/releases"
        , "★ 저장소 칸이 비면 릴리즈 페이지를 열지 못합니다")
}
T.Case("★ 저장소 칸이 비어도 릴리즈 페이지가 열린다", "F-212", CaseOpenReleaseUsesEffectiveRepository)

; ------------------------------------------------------------------------------
; 4. 계층 규칙
; ------------------------------------------------------------------------------

CaseLayerRules() {
    src := FileRead(WindowSrc, "UTF-8")
    T.False(RegExMatch(src, "im)^\s*#Include") > 0, "L3 에 #Include 가 있습니다")
    T.False(RegExMatch(src, "im)^\s*global\s") > 0, "L3 에 전역 변수가 있습니다")
    ; 창은 판단하지 않는다. 네트워크도 자격증명도 직접 건드리지 않는다.
    for forbidden in ["WinHttp", "CredentialStore", "BCrypt", "ComObject"] {
        T.False(InStr(src, forbidden) > 0, "창이 경계를 직접 건드립니다: " . forbidden)
    }
    ; Run 은 ShellRunner 를 거친다
    T.False(RegExMatch(src, "i)(^|[^.\w])Run(Wait)?\s*\(") > 0
        , "창이 Run 을 직접 부릅니다")
}
T.Case("업데이트 창이 계층 규칙을 지킨다", "F-213", CaseLayerRules)

ExitApp T.Summary()
