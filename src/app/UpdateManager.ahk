#Requires AutoHotkey v2.0

; ==============================================================================
; app/UpdateManager.ahk - 업데이트 확인과 설치의 배선
;
; 계층: L2 응용. #Include 를 쓰지 않는다 (조립 루트가 UpdatePlan · ReleaseJson ·
;       HttpClient · FileHasher · SignatureVerifier 를 먼저 포함한다).
;       UI 를 참조하지 않는다. 판단은 전부 UpdatePlan(L1)에 있고, 여기는 **순서**만 안다.
;
; 경계는 전부 주입받는다. 그래서 네트워크·서명 없이 가짜로 검증할 수 있다.
;
; ★ 가져오는 곳은 이 앱이 사는 **공개 GitHub 저장소 하나**다 (1.4.1). 전에는 사내
;   공유 폴더(LocalShare) 채널과 비공개 저장소용 토큰이 있었는데, 저장소가 공개되자
;   쓸 일이 없어져 화면과 함께 지웠다. 검증 사슬 — 크기 → SHA-256 → Authenticode
;   서명 → 설치 — 은 그대로다.
;
; ★ 확인(Check)과 설치(Install)는 분리한다. 확인은 저절로 돌 수 있지만
;   설치는 **사용자가 고른다.** 새 버전을 찾았다고 바꿔치지 않는다.
;
; ★ UserSetting 에는 한 글자도 쓰지 않는다. 마지막 확인 시각 같은 것은
;   %APPDATA%\OutlookTemplate\UpdateState.ini 로 간다. 설정 폴더를 업데이트가
;   건드리면 "업데이트 전후로 설정이 같다" 를 확인할 수 없게 된다 (SPEC §7.0-6).
; ==============================================================================

class UpdateManager {
    static UserAgent := "OutlookTemplate-Updater"
    static ApiVersion := "2022-11-28"

    _settings := ""
    _http := ""
    _hasher := ""
    _verifier := ""
    _launch := ""
    _appDir := ""
    _appDirGiven := false
    _version := ""
    _statePath := ""
    _exePath := ""
    _state := ""
    _defaultRepo := ""

    ; opts: { Settings, CurrentVersion, StatePath?, ExePath?, DefaultRepository?,
    ;         Http?, Hasher?, Verifier?, Launch? }
    __New(opts) {
        if !IsObject(opts)
            throw Error("UpdateManager: settings are required.")

        this._settings := opts.HasProp("Settings") ? opts.Settings : 0
        this._version := opts.HasProp("CurrentVersion") ? Trim(String(opts.CurrentVersion)) : ""
        this._exePath := opts.HasProp("ExePath") ? String(opts.ExePath) : A_ScriptFullPath
        this._statePath := opts.HasProp("StatePath") && Trim(String(opts.StatePath)) != ""
            ? String(opts.StatePath)
            : (A_AppData . "\OutlookTemplate\UpdateState.ini")

        this._http := opts.HasProp("Http") ? opts.Http : HttpClient(UpdateManager.UserAgent)
        this._hasher := opts.HasProp("Hasher") ? opts.Hasher : FileHasher
        this._verifier := opts.HasProp("Verifier") ? opts.Verifier : SignatureVerifier
        this._launch := opts.HasProp("Launch") ? opts.Launch : ""
        ; AppDir: 지금 설치된 폴더 (시험이 준다). 없으면 넘기는 순간 InstalledAppDir() 가 찾는다 -
        ;   앱을 켠 뒤 제거 기록이 바뀔 수 있으므로 미리 정해 두지 않는다.
        this._appDir := opts.HasProp("AppDir") ? opts.AppDir : ""
        this._appDirGiven := opts.HasProp("AppDir")
        ; 확인하러 가는 저장소 (조립 루트의 DefaultRepository - 이 앱이 사는 곳).
        ; 설정으로 바꾸지 않는다. 다른 저장소를 보는 것은 포크가 상수를 바꿔 빌드할 일이다.
        this._defaultRepo := opts.HasProp("DefaultRepository")
            ? Trim(String(opts.DefaultRepository)) : ""

        this._state := this._Blank("unknown")
    }

    ; ==========================================================================
    ; 1. 읽기 전용 상태
    ; ==========================================================================

    State => this._CloneState()
    NeedsAttention => UpdatePlan.NeedsAttention(this._state)
    CurrentVersion => this._version

    Channel {
        get {
            if !IsObject(this._settings)
                return "Off"
            try return UpdatePlan.NormalizeChannel(this._settings.Get("Channel"))
            catch
                return "Off"
        }
    }

    ; 자동 확인이 켜져 있는가 (settings.ini [Update] Channel=GitHub).
    ; 꺼져 있어도 사람이 [지금 확인] 을 누르면 확인한다 - CheckNow(true).
    IsEnabled => (this.Channel = "GitHub")

    ; 확인하러 가는 저장소 "소유자/이름"
    Repository => this._defaultRepo

    ; 자동 확인을 켜고 끈다 (업데이트 창의 체크박스). 저장까지 한다 - 실패하면 던진다.
    ; ★ 끌 때 마지막 확인 결과는 지우지 않는다. 새 버전이 있다는 것을 이미 알았다면
    ;   그 사실은 꺼도 그대로다.
    SetAutoCheck(on) {
        if !IsObject(this._settings)
            throw UpdateManager.Fail("err.settingsUnavailable", "설정을 읽지 못해 바꿀 수 없습니다.")  ; i18n-keep
        this._settings.Set("Channel", on ? "GitHub" : "Off")
        this._settings.Save()
        return this.IsEnabled
    }

    ; ==========================================================================
    ; 2. 확인
    ; ==========================================================================

    ; 간격(UpdatePlan.CheckIntervalHours)이 지났는가. 기록이 없거나 깨졌으면 "지금" 이다.
    ShouldCheckNow() {
        if !this.IsEnabled
            return false
        return UpdatePlan.ShouldCheck(this._ReadState("LastCheck"), A_Now
            , UpdatePlan.CheckIntervalHours)
    }

    ; ★ 절대 던지지 않는다. 결과는 상태에 적는다 - 업데이트 확인이 실패했다고
    ;   프로그램이 멈추거나 단축키가 막히면 안 된다.
    ;
    ; force = false : 자동 확인. 꺼져 있으면 나가지 않고, 간격이 안 지났으면 기록만 읽는다
    ; force = true  : 사람이 [지금 확인] 을 눌렀다. **자동 확인이 꺼져 있어도** 확인한다 -
    ;                 끄는 것은 "저절로 나가지 마라" 이지 "물어도 답하지 마라" 가 아니다
    CheckNow(force := false) {
        if (!force && !this.IsEnabled) {
            this._state := this._Blank("off")
            return this.State
        }
        if (!force && !this.ShouldCheckNow()) {
            this._LoadCachedState()
            return this.State
        }

        try {
            found := this._CheckGitHub()
            found.Status := UpdatePlan.Classify(found.LatestVersion, this._RequireVersion())
            found.ErrorMessage := ""
            this._state := found
            this._SaveCheck()
        } catch as err {
            state := this._Blank("error")
            state.ErrorMessage := err.Message
            state.ErrorKey := HasProp(err, "MsgKey") ? err.MsgKey : ""
            state.ErrorArgs := HasProp(err, "MsgArgs") ? err.MsgArgs : []
            this._state := state
        }
        return this.State
    }

    ; 릴리즈 → 매니페스트 자산 → 설치 파일 자산. 셋 다 API 자산 URL 로 받는다 (SPEC §7.0).
    ; 공개 저장소이므로 인증 없이 간다 - Authorization 을 달지 않는다.
    _CheckGitHub() {
        repo := UpdatePlan.ValidateRepository(this.Repository)

        latestUrl := "https://api.github.com/repos/" . repo.Owner . "/" . repo.Name . "/releases/latest"
        relText := ""
        try {
            relText := this._http.GetText(latestUrl, this._JsonHeaders())
        } catch as err {
            throw this._ExplainReleaseFailure(err, repo)
        }
        release := UpdatePlan.ParseRelease(relText)

        manifestAsset := UpdatePlan.FindAsset(release.Assets, UpdatePlan.ManifestAssetName)
        manifestText := this._http.GetText(this._AssetUrl(repo, manifestAsset.Id)
            , this._BinaryHeaders())
        manifest := UpdatePlan.ParseManifest(manifestText, release.Version)

        installer := UpdatePlan.FindAsset(release.Assets, manifest.AssetName)

        return { Status: "", LatestVersion: manifest.Version, AssetName: manifest.AssetName
            , Sha256: manifest.Sha256, Size: manifest.Size, AssetId: installer.Id
            , ErrorMessage: "", ErrorKey: "", ErrorArgs: [] }
    }

    ; ==========================================================================
    ; 3. 내려받고 검증하기
    ; ==========================================================================

    ; 검증까지 끝난 설치 파일의 경로를 돌려준다. 어느 단계든 실패하면 던진다.
    PrepareInstall(workDir := "") {
        state := this._state

        ; 캐시에서 복원한 상태에는 해시도 자산 번호도 없다 (간격이 안 지나
        ; 확인을 건너뛴 경우다). 그때는 설치 직전에 한 번 다시 확인한다 -
        ; 검증할 해시 없이 설치 파일을 받는 일이 없어야 한다.
        if (state.Status = "available" && state.Sha256 = "")
            state := this.CheckNow(true)

        if (state.Status != "available")
            throw UpdateManager.Fail("err.noUpdate", "설치할 새 버전이 없습니다. 먼저 확인해 주세요.")  ; i18n-keep
        if (state.Sha256 = "")
            throw UpdateManager.Fail("err.noHash", "설치 파일의 검증값을 얻지 못했습니다. 설치하지 않았습니다.")  ; i18n-keep

        dir := Trim(String(workDir))
        if (dir = "")
            dir := A_Temp . "\OutlookTemplate-update-" . DllCall("GetCurrentProcessId") . "-" . A_Now
        if !DirExist(dir)
            DirCreate(dir)

        dest := dir . "\" . state.AssetName
        if (FileExist(dest) != "")
            FileDelete(dest)

        repo := UpdatePlan.ValidateRepository(this.Repository)
        this._http.DownloadToFile(this._AssetUrl(repo, state.AssetId), dest, this._BinaryHeaders())

        this.VerifyFile(dest, state)
        return dest
    }

    ; 받은 설치 파일을 검증한다. 크기 → 해시 → 서명 순서다 (서명 확인이 가장 비싸다).
    VerifyFile(path, state) {
        if (FileExist(path) = "")
            throw UpdateManager.Fail("err.fileMissing", "받은 설치 파일이 없습니다: " . path, path)  ; i18n-keep

        size := FileGetSize(path)
        if (size != state.Size)
            throw UpdateManager.Fail("err.sizeMismatch", "설치 파일 크기가 다릅니다. 받은 " . size  ; i18n-keep
                . " 바이트, 기대한 " . state.Size . " 바이트.", size, state.Size)  ; i18n-keep

        got := this._hasher.Sha256(path)
        if !this._hasher.Equal(got, state.Sha256)
            throw UpdateManager.Fail("err.hashMismatch", "설치 파일의 SHA-256 이 매니페스트와 다릅니다. 설치하지 않았습니다.")  ; i18n-keep

        ; 해시는 파일이 그 파일인지만 말한다. 출처는 서명이 말한다.
        this._verifier.Verify(path, this._exePath)
        return true
    }

    ; ==========================================================================
    ; 4. 설치 넘기기
    ;
    ; 설치 프로그램을 띄우고 **우리는 즉시 비켜선다.** 설치 프로그램이
    ; CloseApplications 로 우리를 닫으려고 기다리는 것보다, 우리가 먼저 빠지는 편이
    ; 파일 잠금 간극을 줄인다. 설치가 끝나면 설치 프로그램의 [Run] 항목이 앱을
    ; 다시 띄운다 (installer/setup.iss).
    ;
    ; SPEC §7.0 은 "분리된 워커" 를 적어 두었는데, 그것은 exe 를 직접 바꿔치던
    ; 설계의 잔재다. 자산이 설치 프로그램 하나뿐인 지금은 워커가 안전을 더하지 않고
    ; 움직이는 부품만 하나 늘린다. 대신 setup.iss 의 잠금 검사에 재시도를 넣었다.
    ; ==========================================================================

    ; 설치 프로그램에 주는 인자 (1.4.0).
    ;
    ;   /SILENT     마법사 없이 진행 막대만 보인다. 오류는 그대로 창으로 뜬다
    ;   /NOCANCEL   중간에 취소하지 못한다. ★ 우리는 이미 끝났으므로, 취소하면 앱이
    ;               꺼진 채로 남는다 - 다시 켜 줄 것이 없다
    ;   /NORESTART  윈도우를 다시 시작하지 않는다
    ;   /UPDATE=1   setup.iss 의 [Run] 이 이것을 보고 끝난 뒤 앱을 **한 번** 다시 띄운다.
    ;               사람이 손으로 /SILENT 설치할 때(배포 스크립트 등)는 띄우지 않는다
    ;
    ; 전에는 인자 없이 마법사를 띄웠다. 마법사에서 [취소] 를 누르면 앱이 꺼진 채였다.
    static InstallerArgs := "/SILENT /NOCANCEL /NORESTART /UPDATE=1"

    ; 설치 프로그램에 넘길 인자. appDir 가 있으면 /DIR="..." 로 **지금 설치된 폴더**를 준다.
    ;   설치 프로그램은 보통 Windows 의 제거 기록에서 지난 폴더를 찾는다(UsePreviousAppDir). 그 기록이
    ;   사라지면 기본 폴더에 새로 깔아, 지난 폴더의 UserSetting(설정 · 본문)을 못 찾는 앱이 켜졌다.
    static InstallerArgsFor(appDir := "") {
        dir := RTrim(Trim(String(appDir)), "\/")
        if (dir = "" || InStr(dir, '"'))
            return UpdateManager.InstallerArgs
        return UpdateManager.InstallerArgs . ' /DIR="' . dir . '"'
    }

    ; 지금 설치된 폴더 - **설치 프로그램이 만든 폴더일 때만** (제거 프로그램 unins*.exe 가 옆에 있다).
    ;   ★ 소스로 돌릴 때는 저장소 폴더이고, 설치본을 다른 곳(내려받기 폴더 등)에 복사해 켰을 때는
    ;     그 복사본 자리다. 그런 곳을 /DIR 로 주면 업데이트가 거기에 새로 설치된다 - 그래서 넘기지 않는다
    ;     (설치 프로그램이 제거 기록의 지난 폴더를 쓴다).
    ;   ★ 그리고 **제거 기록이 없을 때만**이다. 기록이 있으면 설치 프로그램이 그 폴더를 쓰므로 넘길 까닭이
    ;     없다 - 넘기면 오히려 (다른 앱의 unins000.exe 가 있는 폴더로 복사한 exe 처럼) 엉뚱한 자리가 이긴다.
    ;     exe 이름도 우리 것(OutlookTemplate.exe)이어야 한다.
    static UninstallKey := "HKCU\Software\Microsoft\Windows\CurrentVersion\Uninstall\{20A6D8AC-9FED-4282-9292-31F27A293EAE}_is1"

    static InstalledAppDir(exeDir := "", compiled := "", exeName := "", hasUninstallKey := "") {
        if (compiled = "")
            compiled := A_IsCompiled
        if (exeDir = "")
            exeDir := A_ScriptDir
        if (exeName = "")
            exeName := A_ScriptName
        if !compiled || (StrLower(exeName) != "outlooktemplate.exe")
            return ""
        ; Inno 가 지난 폴더를 찾는 것은 이 키의 "Inno Setup: App Path" 값이다 - 키가 남아 있어도
        ; 그 값이 비면 기본 폴더에 깐다. 그래서 키가 아니라 그 값을 본다.
        if (hasUninstallKey = "")
            hasUninstallKey := UpdateManager.RecordedAppPath() != ""
        if hasUninstallKey
            return ""
        loop files RTrim(exeDir, "\/") . "\unins*.exe"
            return exeDir
        return ""
    }

    ; 제거 기록에 적힌 설치 폴더 (Inno 가 업데이트 때 쓰는 값). 없으면 "".
    static RecordedAppPath() {
        try return Trim(RegRead(UpdateManager.UninstallKey, "Inno Setup: App Path"))
        return ""
    }

    ; 넘겼으면 true. 호출한 쪽이 곧바로 앱을 끝내야 한다.
    HandOffTo(installerPath) {
        if (FileExist(installerPath) = "")
            throw UpdateManager.Fail("err.installerMissing", "설치 파일이 없습니다: " . installerPath, installerPath)  ; i18n-keep
        args := UpdateManager.InstallerArgsFor(this._appDirGiven ? this._appDir : UpdateManager.InstalledAppDir())
        if IsObject(this._launch) {
            this._launch.Call(installerPath, args)
            return true
        }
        Run('"' . installerPath . '" ' . args)
        return true
    }

    ; ==========================================================================
    ; 5. 내부
    ; ==========================================================================

    ; 사람 말로 옮길 수 있는 오류. 메시지(Message)는 로그용 한국어 그대로 두고, 화면은
    ; MsgKey(StringsCore 의 키)와 MsgArgs 로 사용자 언어의 글자를 만든다.
    static Fail(key, message, args*) {
        out := Error(message)
        out.MsgKey := key
        out.MsgArgs := args
        return out
    }

    _RequireVersion() {
        if !UpdatePlan.IsVersion(this._version)
            throw UpdateManager.Fail("err.versionUnknown", "이 빌드의 버전을 알 수 없어 비교할 수 없습니다.")  ; i18n-keep
        return UpdatePlan.NormalizeVersion(this._version)
    }

    _JsonHeaders() {
        return Map("Accept", "application/vnd.github+json"
            , "X-GitHub-Api-Version", UpdateManager.ApiVersion)
    }

    _BinaryHeaders() {
        return Map("Accept", "application/octet-stream"
            , "X-GitHub-Api-Version", UpdateManager.ApiVersion)
    }

    ; 최신 릴리즈를 못 읽었을 때, 무슨 뜻인지 사람 말로 바꾼다.
    ;
    ; ★ 404 는 대개 **릴리즈가 아직 없다**는 뜻이다 (깃허브는 릴리즈가 없는 저장소에도 404).
    ; ★ 401 · 403 은 대개 **횟수 제한**이다. 인증 없는 요청은 IP 당 시간당 60회다.
    ;   회사처럼 여러 PC 가 주소 하나로 나가면 닿을 수 있다.
    _ExplainReleaseFailure(err, repo) {
        status := 0
        try status := HasProp(err, "Status") ? Integer(err.Status) : 0
        where := repo.Owner . "/" . repo.Name
        if (status = 404) {
            out := UpdateManager.Fail("err.releaseNotFound", "릴리즈를 찾지 못했습니다 (" . where . ")."  ; i18n-keep
                . "`n`n아직 공개된 릴리즈가 없을 수 있습니다.", where)  ; i18n-keep
            out.Status := 404
            return out
        }
        if (status = 401 || status = 403) {
            out := UpdateManager.Fail("err.rateLimit", "깃허브가 요청을 거절했습니다 (HTTP " . status . ")."  ; i18n-keep
                . "`n`n시간당 확인 횟수 제한에 걸렸을 수 있습니다. 잠시 뒤 다시 확인해 주세요.", status)  ; i18n-keep
            out.Status := status
            return out
        }
        return err
    }

    _AssetUrl(repo, assetId) {
        if !IsInteger(assetId) || (assetId <= 0)
            throw UpdateManager.Fail("err.badAssetId", "자산 번호가 올바르지 않습니다.")  ; i18n-keep
        return "https://api.github.com/repos/" . repo.Owner . "/" . repo.Name
            . "/releases/assets/" . assetId
    }

    _Blank(status) {
        return { Status: status, LatestVersion: "", AssetName: "", Sha256: ""
            , Size: 0, AssetId: 0, ErrorMessage: "", ErrorKey: "", ErrorArgs: [] }
    }

    _CloneState() {
        s := this._state
        return { Status: s.Status, LatestVersion: s.LatestVersion, AssetName: s.AssetName
            , Sha256: s.Sha256, Size: s.Size, AssetId: s.AssetId
            , ErrorMessage: s.ErrorMessage, ErrorKey: s.ErrorKey, ErrorArgs: s.ErrorArgs.Clone() }
    }

    ; --- 마지막 확인 기록 (UserSetting 이 아니라 %APPDATA%) ---------------------

    _ReadState(key) {
        if (FileExist(this._statePath) = "")
            return ""
        try return IniRead(this._statePath, "Update", key, "")
        catch
            return ""
    }

    _SaveCheck() {
        dir := ""
        SplitPath(this._statePath, , &dir)
        try {
            if (dir != "" && !DirExist(dir))
                DirCreate(dir)
            IniWrite(A_Now, this._statePath, "Update", "LastCheck")
            IniWrite(this._state.LatestVersion, this._statePath, "Update", "LatestVersion")
        }
    }

    ; 간격이 안 지났을 때 쓴다. 버전만 기억했다가 지금 버전과 다시 견준다 -
    ; 사람이 그 사이에 수동으로 설치했을 수 있기 때문이다.
    _LoadCachedState() {
        latest := this._ReadState("LatestVersion")
        if !UpdatePlan.IsVersion(latest) {
            this._state := this._Blank("unknown")
            return
        }
        try {
            status := UpdatePlan.Classify(latest, this._RequireVersion())
        } catch {
            this._state := this._Blank("unknown")
            return
        }
        state := this._Blank(status)
        state.LatestVersion := UpdatePlan.NormalizeVersion(latest)
        ; 캐시에는 해시·자산 정보가 없다. 설치하려면 force 로 다시 확인해야 한다.
        this._state := state
    }
}
