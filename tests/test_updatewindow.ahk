#Requires AutoHotkey v2.0

; ==============================================================================
; test_updatewindow.ahk - ui/UpdateWindow.ahk 검증
;
; Show(false) 로 **창을 띄우지 않고** 컨트롤을 전부 만들고 자료까지 채운다.
; 설정 화면(test_manager_window.ahk)과 같은 방식이다 - 화면 없이 검증할 수 있는
; 최대치가 이것이고, 좌표 오타와 자료 채우기 오류는 여기서 전부 잡힌다.
;
; 누르는 것(확인 · 설치)은 사람이 봐야 하지만, **버튼이 언제 잠기는지**는
; 여기서 못 박는다 - 설치할 것이 없는데 [설치] 가 눌리면 안 된다.
;
; 1.4.1: 창이 단순해졌다. 버전 · 상태 · [지금 확인] · [내려받아 설치] ·
; [릴리즈 페이지 열기] · "하루에 한 번 자동으로 확인" 체크박스 하나.
; ==============================================================================

#Include TestHarness.ahk
#Include ..\src\domain\ReleaseJson.ahk
#Include ..\src\domain\I18n.ahk
#Include ..\src\domain\StringsCore.ahk
#Include ..\src\domain\StringsSettings.ahk
#Include ..\src\domain\StringsPreview.ahk
#Include ..\src\domain\StringsRoot.ahk
#Include ..\src\domain\StringsWorkbook.ahk
#Include ..\src\domain\StringsData.ahk
#Include ..\src\domain\StringsDomain.ahk
#Include ..\src\domain\UpdatePlan.ahk
#Include ..\src\ui\AskDialog.ahk
#Include ..\src\ui\UpdateWindow.ahk

T.Init("UpdateWindow")

global WindowSrc := A_ScriptDir . "\..\src\ui\UpdateWindow.ahk"

; ------------------------------------------------------------------------------
; 가짜 업데이터
; ------------------------------------------------------------------------------

class StubManager {
    _state := ""
    Checked := 0
    LastForce := ""
    Prepared := 0
    HandedOff := ""
    AutoSet := []
    Enabled := false
    Repository := "Owner/Repo"

    __New(status := "unknown", version := "", enabled := false) {
        this._state := { Status: status, LatestVersion: version
            , AssetName: (version != "" ? ("App08_OutlookTemplate-Setup_v" . version . ".exe") : "")
            , Sha256: "", Size: 1234567, AssetId: 0, ErrorMessage: "" }
        this.Enabled := enabled
        this.AutoSet := []
    }

    CurrentVersion => "1.0.1"
    State => this._state
    IsEnabled => this.Enabled
    CheckNow(force := false) => (this.Checked += 1, this.LastForce := force, this._state)
    PrepareInstall(dir := "") => (this.Prepared += 1, "C:\nowhere\setup.exe")
    HandOffTo(path) => (this.HandedOff := path, true)
    SetAutoCheck(on) {
        this.AutoSet.Push(!!on)
        this.Enabled := !!on
        return this.Enabled
    }
}

MakeWindow(status := "unknown", version := "", enabled := false, opts := "") {
    mgr := StubManager(status, version, enabled)
    o := { Manager: mgr }
    if IsObject(opts) {
        for k, v in opts.OwnProps()
            o.%k% := v
    }
    win := UpdateWindow(o)
    win.Show(false)
    return { Win: win, Mgr: mgr }
}

Ctrl(win, key) {
    return win._ctrls[key]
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

; ★ 1.4.1: 고를 것이 없는 칸은 화면에 없다. 공개 저장소 하나에서만 받으므로
;   확인 방식 · 저장소 · 공유 폴더 · 확인 간격 · 토큰은 지웠다 ("너무 과하다").
CaseHasOnlyWhatIsNeeded() {
    kit := MakeWindow()
    for key in ["check", "install", "open", "auto"]
        T.True(kit.Win._ctrls.Has(key), "필요한 컨트롤이 없습니다: " . key)
    for gone in ["Channel", "Repository", "SharePath", "CheckIntervalHours", "token", "forget"]
        T.False(kit.Win._ctrls.Has(gone), "★ 지운 칸이 남아 있습니다: " . gone)
    kit.Win.Destroy()

    src := FileRead(WindowSrc, "UTF-8")
    code := ""
    for line in StrSplit(src, "`n") {
        if (SubStr(Trim(line), 1, 1) = ";")
            continue
        code .= line . "`n"
    }
    for word in ["토큰", "Token", "SharePath", "공유 폴더", "InputBox"]
        T.False(InStr(code, word) > 0, "★ 창에 지운 기능이 남아 있습니다: " . word)
}
T.Case("★ 창에는 필요한 것만 있다", "F-210", CaseHasOnlyWhatIsNeeded)

; ------------------------------------------------------------------------------
; 1.5 정보 (1.4.1: 옛 [ℹ 정보] MsgBox 를 이 창으로 합쳤다)
; ------------------------------------------------------------------------------

; ★ 사용법은 앱이 하는 일을 일반적인 말로 적는다. 결재 · 승인은 사용자의 설정 안에만
;   있는 의미다 (INV-08). 옛 정보 창은 "승인 메일 전달", "결재 단계" 라고 적었다.
CaseUsageIsGeneric() {
    usage := UpdateWindow.UsageText()
    T.Contains(usage, "Win + Shift + Z", "단축키를 말하지 않습니다")
    T.Contains(usage, "Z 를 한 번 더", "Z 누름 횟수가 그룹을 바꾼다는 것을 말하지 않습니다")
    T.Contains(usage, "메뉴 그룹")
    T.Contains(usage, "전달 초안")
    T.Contains(usage, "보내지 않습니다", "앱이 메일을 보내지 않는다는 것을 말하지 않습니다")
    for word in ["결재", "승인", "팀장", "임원", "PLN"]
        T.False(InStr(usage, word) > 0, "★ 사용법이 특정 업무를 압니다: " . word)

    src := FileRead(WindowSrc, "UTF-8")
    code := ""
    for line in StrSplit(src, "`n") {
        if (SubStr(Trim(line), 1, 1) = ";")
            continue
        code .= line . "`n"
    }
    for word in ["결재", "승인"]
        T.False(InStr(code, word) > 0, "★ 창 코드에 업무 용어가 있습니다: " . word)
}
T.Case("★ 사용법은 업무를 모른다", "F-210", CaseUsageIsGeneric)

; 지금 설정된 메뉴 그룹을 "Z n번 → 이름" 으로 보여준다. 이름은 사용자의 것이다.
CaseGroupsText() {
    ; ★ 변수 이름을 t 로 짓지 않는다 - AHK 는 대소문자를 가리지 않아 T(시험 도구)를 가린다
    txt := UpdateWindow.GroupsText(["첫 그룹", "둘째 그룹"])
    T.Contains(txt, "Z 1번 → 첫 그룹")
    T.Contains(txt, "Z 2번 → 둘째 그룹")
    T.Contains(UpdateWindow.GroupsText(""), "읽지 못해", "설정을 못 읽었는데 그렇게 말하지 않습니다")
    T.Contains(UpdateWindow.GroupsText([]), "없습니다")
}
T.Case("메뉴 그룹을 Z 누름 횟수와 함께 보여준다", "F-210", CaseGroupsText)

ThrowingLevelNames(*) {
    throw Error("설정 없음")
}

; 창에 실제로 들어가는지, 그리고 그룹 이름을 못 읽어도 창은 열리는지.
CaseAboutSectionIsShown() {
    kit := MakeWindow("unknown", "", false, { AppName: "Outlook Template"
        , DataDir: "C:\예시\UserSetting", LevelNames: (*) => ["가", "나", "다"] })
    T.Contains(kit.Win.UsageShown, "Win + Shift + Z")
    T.Contains(kit.Win.GroupsShown, "Z 3번 → 다")
    T.Contains(kit.Win._gui.Title, "Outlook Template", "창 제목에 앱 이름이 없습니다")
    kit.Win.Destroy()

    bad := MakeWindow("unknown", "", false, { LevelNames: ThrowingLevelNames })
    T.True(bad.Win.IsOpen, "★ 메뉴 그룹을 못 읽으면 창이 열리지 않습니다 (업데이트까지 막힙니다)")
    T.Contains(bad.Win.GroupsShown, "읽지 못해")
    bad.Win.Destroy()
}
T.Case("★ 정보가 창에 나오고, 설정을 못 읽어도 창은 열린다", "F-210", CaseAboutSectionIsShown)

; ------------------------------------------------------------------------------
; 2. 상태를 보여준다
; ------------------------------------------------------------------------------

CaseShowsVersionWhenAvailable() {
    kit := MakeWindow("available", "1.0.2", true)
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

; 체크 표시는 실제 상태를 따른다. 표시와 실제가 어긋난 체크박스는 없느니만 못하다.
CaseAutoCheckboxFollowsManager() {
    off := MakeWindow("unknown", "", false)
    T.Equal(Ctrl(off.Win, "auto").Value, 0, "꺼져 있는데 체크돼 있습니다")
    off.Win.Destroy()

    on := MakeWindow("unknown", "", true)
    T.Equal(Ctrl(on.Win, "auto").Value, 1, "켜져 있는데 체크가 비어 있습니다")
    on.Win.Destroy()
}
T.Case("자동 확인 체크박스는 실제 상태를 보여준다", "F-211", CaseAutoCheckboxFollowsManager)

; ------------------------------------------------------------------------------
; 3. 버튼이 언제 잠기는가
; ------------------------------------------------------------------------------

; ★ 받을 것이 없는데 [설치] 가 눌리면, 사용자는 눌렀는데 아무 일도 안 일어난다.
CaseInstallDisabledWithoutUpdate() {
    kit := MakeWindow("up_to_date", "1.0.1", true)
    T.False(Ctrl(kit.Win, "install").Enabled, "★ 설치할 것이 없는데 [설치] 가 열려 있습니다")
    kit.Win.Destroy()

    kit2 := MakeWindow("available", "1.0.2", true)
    T.True(Ctrl(kit2.Win, "install").Enabled, "새 버전이 있는데 [설치] 가 잠겨 있습니다")
    kit2.Win.Destroy()
}
T.Case("★ 설치할 것이 없으면 설치 버튼이 잠긴다", "F-212", CaseInstallDisabledWithoutUpdate)

; ★ 자동 확인을 꺼도 사람이 묻는 것은 막지 않는다 (1.4.1). 전에는 꺼 두면
;   [지금 확인] 이 잠겨서, 확인하려면 먼저 설정을 바꿔야 했다.
CaseCheckWorksWhenAutoIsOff() {
    kit := MakeWindow("off", "", false)
    T.True(Ctrl(kit.Win, "check").Enabled, "★ 자동 확인이 꺼져 있다고 [지금 확인] 이 잠깁니다")
    T.True(Ctrl(kit.Win, "open").Enabled, "[릴리즈 페이지 열기] 가 잠겨 있습니다")
    kit.Win._OnCheck()
    T.Equal(kit.Mgr.Checked, 1, "확인하지 않았습니다")
    T.Equal(kit.Mgr.LastForce, true, "★ 사람이 누른 확인을 간격 규칙으로 막습니다")
    kit.Win.Destroy()
}
T.Case("★ 자동 확인을 꺼도 [지금 확인] 은 된다", "F-212", CaseCheckWorksWhenAutoIsOff)

; ------------------------------------------------------------------------------
; 4. 자동 확인 체크박스
; ------------------------------------------------------------------------------

; 누르면 바로 저장하고 루트에 알린다 (트레이 글자가 따라온다). [저장] 버튼은 없다.
CaseAutoCheckboxSavesAndNotifies() {
    calls := []
    kit := MakeWindow("unknown", "", false, { OnChanged: (*) => calls.Push(1) })
    box := Ctrl(kit.Win, "auto")

    box.Value := 1
    kit.Win._OnAutoClicked()
    T.Equal(kit.Mgr.AutoSet.Length, 1, "켠 것을 저장하지 않았습니다")
    T.Equal(kit.Mgr.AutoSet[1], true)
    T.Equal(box.Value, 1)
    T.Equal(calls.Length, 1, "켠 뒤 루트에 알리지 않았습니다")

    box.Value := 0
    kit.Win._OnAutoClicked()
    T.Equal(kit.Mgr.AutoSet[2], false, "끈 것을 저장하지 않았습니다")
    T.Equal(box.Value, 0)
    T.Equal(calls.Length, 2)
    kit.Win.Destroy()
}
T.Case("자동 확인 체크박스는 바로 저장하고 알린다", "F-212", CaseAutoCheckboxSavesAndNotifies)

; ------------------------------------------------------------------------------
; 5. 설치 전 확인 · 트레이 알림 · 릴리즈 페이지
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
    win := UpdateWindow({ Manager: mgr, BeforeInstall: (*) => "설정 화면이 열려 있습니다." })
    T.Contains(win.InstallBlocker(), "설정 화면", "루트가 준 까닭을 버렸습니다")

    ok := UpdateWindow({ Manager: mgr, BeforeInstall: (*) => "" })
    T.Equal(ok.InstallBlocker(), "", "괜찮다는데 막습니다")

    bad := UpdateWindow({ Manager: mgr, BeforeInstall: ThrowingBlocker })
    T.True(bad.InstallBlocker() != "", "★ 확인이 실패했는데 설치를 허락합니다")

    ; 설치 버튼은 내려받기(PrepareInstall)보다 먼저 묻는다
    src := FileRead(WindowSrc, "UTF-8")
    iAsk := InStr(src, "blocker := this.InstallBlocker()")
    iPrep := InStr(src, "this._mgr.PrepareInstall()")
    T.True(iAsk > 0 && iAsk < iPrep, "★ 내려받은 뒤에야 막을지 묻습니다")
    ; ★ 넘기기(HandOffTo) 직전에도 한 번 더 본다 - 묻는 동안 · 내려받는 동안 설정 창을 열 수 있다
    iAgain := InStr(src, "blocker := this.InstallBlocker()", , iAsk + 1)
    iHand := InStr(src, "this._mgr.HandOffTo(")
    T.True(iAgain > iPrep && iAgain < iHand, "★ 설치로 넘기기 직전에 다시 확인하지 않습니다 (저장 안 한 설정이 사라질 수 있습니다)")
}
T.Case("★ 설치 전에 잃을 것이 있는지 묻는다", "F-212", CaseInstallBlockerRules)

; 확인한 결과가 트레이 글자에 반영되도록 루트에 알린다.
CaseCheckNotifiesRoot() {
    calls := []
    kit := MakeWindow("available", "1.0.2", true, { OnChanged: (*) => calls.Push(1) })
    kit.Win._OnCheck()
    T.Equal(kit.Mgr.Checked, 1, "확인하지 않았습니다")
    T.Equal(calls.Length, 1, "확인한 뒤 루트에 알리지 않았습니다")
    kit.Win.Destroy()
}
T.Case("확인하면 루트에 알린다", "F-212", CaseCheckNotifiesRoot)

class StubShell {
    Opened := ""
    OpenUrl(url) {
        this.Opened := url
    }
}

; 업데이터가 확인하는 바로 그 저장소의 릴리즈 페이지를 연다.
CaseOpenReleaseUsesManagerRepository() {
    mgr := StubManager()
    mgr.Repository := "KwangBeomPark/08_OutlookTemplate"
    shell := StubShell()
    win := UpdateWindow({ Manager: mgr, Shell: shell })
    win._OnOpenRelease()
    T.Equal(shell.Opened, "https://github.com/KwangBeomPark/08_OutlookTemplate/releases"
        , "★ 업데이터가 보는 저장소의 릴리즈 페이지를 열지 않습니다")
}
T.Case("★ 릴리즈 페이지는 업데이터가 보는 저장소다", "F-212", CaseOpenReleaseUsesManagerRepository)

; ------------------------------------------------------------------------------
; 6. 계층 규칙
; ------------------------------------------------------------------------------

CaseLayerRules() {
    src := FileRead(WindowSrc, "UTF-8")
    T.False(RegExMatch(src, "im)^\s*#Include") > 0, "L3 에 #Include 가 있습니다")
    T.False(RegExMatch(src, "im)^\s*global\s") > 0, "L3 에 전역 변수가 있습니다")
    ; 창은 판단하지 않는다. 네트워크도 설정 파일도 직접 건드리지 않는다.
    for forbidden in ["WinHttp", "CredentialStore", "BCrypt", "ComObject", "IniWrite", "_settings"] {
        T.False(InStr(src, forbidden) > 0, "창이 경계를 직접 건드립니다: " . forbidden)
    }
    ; Run 은 ShellRunner 를 거친다
    T.False(RegExMatch(src, "i)(^|[^.\w])Run(Wait)?\s*\(") > 0
        , "창이 Run 을 직접 부릅니다")
}
T.Case("업데이트 창이 계층 규칙을 지킨다", "F-213", CaseLayerRules)

ExitApp T.Summary()
