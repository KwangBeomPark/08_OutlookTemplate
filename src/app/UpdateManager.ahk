#Requires AutoHotkey v2.0

; ==============================================================================
; app/UpdateManager.ahk - 업데이트 확인과 설치의 배선
;
; 계층: L2 응용. #Include 를 쓰지 않는다 (조립 루트가 UpdatePlan · ReleaseJson ·
;       HttpClient · CredentialStore · FileHasher · SignatureVerifier 를 먼저 포함한다).
;       UI 를 참조하지 않는다. 판단은 전부 UpdatePlan(L1)에 있고, 여기는 **순서**만 안다.
;
; 경계는 전부 주입받는다. 그래서 네트워크·자격증명·서명 없이 가짜로 검증할 수 있다.
;
; ★ 두 채널의 차이는 "파일을 어디서 가져오는가" 뿐이다 (SPEC §7.0 / DEC-07).
;   검증 사슬 — 크기 → SHA-256 → Authenticode 서명 → 설치 — 은 **완전히 같다.**
;   한쪽만 느슨해지는 일이 없도록 검증은 한 함수에 모아 두고 둘 다 그것을 부른다.
;
; ★ 확인(Check)과 설치(Install)는 분리한다. 확인은 저절로 돌 수 있지만
;   설치는 **사용자가 고른다.** 새 버전을 찾았다고 바꿔치지 않는다.
;
; ★ UserSetting 에는 한 글자도 쓰지 않는다. 마지막 확인 시각 같은 것은
;   %APPDATA%\OutlookTemplate\UpdateState.ini 로 간다. 설정 폴더를 업데이트가
;   건드리면 "업데이트 전후로 설정이 같다" 를 확인할 수 없게 된다 (SPEC §7.0-6).
; ==============================================================================

class UpdateManager {
    ; 자격 증명 관리자에 들어가는 이름. 토큰 자체는 소스 어디에도 없다.
    static TokenName := "GitHubToken"
    static UserAgent := "OutlookTemplate-Updater"
    static ApiVersion := "2022-11-28"

    _settings := ""
    _http := ""
    _cred := ""
    _hasher := ""
    _verifier := ""
    _launch := ""
    _version := ""
    _statePath := ""
    _exePath := ""
    _state := ""

    ; opts: { Settings, CurrentVersion, StatePath?, ExePath?,
    ;         Http?, Cred?, Hasher?, Verifier?, Launch? }
    __New(opts) {
        if !IsObject(opts)
            throw Error("UpdateManager: 설정이 필요합니다.")

        this._settings := opts.HasProp("Settings") ? opts.Settings : 0
        this._version := opts.HasProp("CurrentVersion") ? Trim(String(opts.CurrentVersion)) : ""
        this._exePath := opts.HasProp("ExePath") ? String(opts.ExePath) : A_ScriptFullPath
        this._statePath := opts.HasProp("StatePath") && Trim(String(opts.StatePath)) != ""
            ? String(opts.StatePath)
            : (A_AppData . "\OutlookTemplate\UpdateState.ini")

        this._http := opts.HasProp("Http") ? opts.Http : HttpClient(UpdateManager.UserAgent)
        this._cred := opts.HasProp("Cred") ? opts.Cred : CredentialStore
        this._hasher := opts.HasProp("Hasher") ? opts.Hasher : FileHasher
        this._verifier := opts.HasProp("Verifier") ? opts.Verifier : SignatureVerifier
        this._launch := opts.HasProp("Launch") ? opts.Launch : ""

        this._state := { Status: "unknown", LatestVersion: "", AssetName: ""
            , Sha256: "", Size: 0, AssetId: 0, SourcePath: "", ErrorMessage: "" }
    }

    ; ==========================================================================
    ; 1. 읽기 전용 상태
    ; ==========================================================================

    State => this._CloneState()
    StatusText => UpdatePlan.StatusText(this._state)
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

    IsEnabled => (this.Channel != "Off")

    ; GitHubPrivate 채널에서 토큰이 들어 있는가. **값은 돌려주지 않는다.**
    HasToken() {
        try return !!this._cred.Has(UpdateManager.TokenName)
        catch
            return false
    }

    ; 사람이 넣는다. 이 앱은 토큰을 만들지도, 어디서 났는지도 모른다.
    SetToken(token) {
        t := Trim(String(token))
        if (t = "")
            throw Error("토큰이 비어 있습니다.")
        ; 토큰을 메시지에 넣지 않는다. 모양만 본다.
        if !RegExMatch(t, "^[A-Za-z0-9_.-]{20,255}$")
            throw Error("토큰 모양이 맞지 않습니다. 복사할 때 공백이나 줄바꿈이 섞이지 않았는지 보세요.")
        this._cred.Write(UpdateManager.TokenName, t)
        return true
    }

    ClearToken() {
        try return !!this._cred.Delete(UpdateManager.TokenName)
        catch
            return false
    }

    ; ==========================================================================
    ; 2. 확인
    ; ==========================================================================

    ; 간격이 지났는가. 기록이 없거나 깨졌으면 "지금" 이다.
    ShouldCheckNow() {
        if !this.IsEnabled
            return false
        hours := 24
        try hours := Integer(this._settings.Get("CheckIntervalHours"))
        return UpdatePlan.ShouldCheck(this._ReadState("LastCheck"), A_Now, hours)
    }

    ; ★ 절대 던지지 않는다. 결과는 상태에 적는다 - 업데이트 확인이 실패했다고
    ;   프로그램이 멈추거나 단축키가 막히면 안 된다.
    CheckNow(force := false) {
        if !this.IsEnabled {
            this._state := this._Blank("off")
            return this.State
        }
        if (!force && !this.ShouldCheckNow()) {
            this._LoadCachedState()
            return this.State
        }

        try {
            found := (this.Channel = "GitHubPrivate") ? this._CheckGitHub() : this._CheckShare()
            found.Status := UpdatePlan.Classify(found.LatestVersion, this._RequireVersion())
            found.ErrorMessage := ""
            this._state := found
            this._SaveCheck()
        } catch as err {
            state := this._Blank(this._IsAuthFailure(err) ? "auth" : "error")
            state.ErrorMessage := err.Message
            this._state := state
        }
        return this.State
    }

    ; 비공개 저장소: 릴리즈 → 매니페스트 자산 → 설치 파일 자산.
    ; 셋 다 API 자산 URL 과 토큰이 필요하다 (SPEC §7.0).
    _CheckGitHub() {
        repo := UpdatePlan.ValidateRepository(this._Setting("Repository"))
        token := this._RequireToken()
        headers := this._JsonHeaders(token)

        relText := this._http.GetText("https://api.github.com/repos/" . repo.Owner . "/"
            . repo.Name . "/releases/latest", headers)
        release := UpdatePlan.ParseRelease(relText)

        manifestAsset := UpdatePlan.FindAsset(release.Assets, UpdatePlan.ManifestAssetName)
        manifestText := this._http.GetText(this._AssetUrl(repo, manifestAsset.Id)
            , this._BinaryHeaders(token))
        manifest := UpdatePlan.ParseManifest(manifestText, release.Version)

        installer := UpdatePlan.FindAsset(release.Assets, manifest.AssetName)

        return { Status: "", LatestVersion: manifest.Version, AssetName: manifest.AssetName
            , Sha256: manifest.Sha256, Size: manifest.Size, AssetId: installer.Id
            , SourcePath: "", ErrorMessage: "" }
    }

    ; 공유 폴더: 릴리즈 출력 폴더를 그대로 복사해 둔 모양을 기대한다
    ; (설치 파일 · build-manifest.json · SHA256SUMS.txt 가 나란히).
    _CheckShare() {
        share := UpdatePlan.ValidateSharePath(this._Setting("SharePath"))
        manifestPath := share . "\" . UpdatePlan.ManifestAssetName
        if (FileExist(manifestPath) = "")
            throw Error("공유 폴더에 " . UpdatePlan.ManifestAssetName . " 이 없습니다.`n`n" . share)

        manifest := UpdatePlan.ParseManifest(CsvStore.ReadText(manifestPath))
        installerPath := share . "\" . manifest.AssetName
        if (FileExist(installerPath) = "")
            throw Error("공유 폴더에 설치 파일이 없습니다: " . manifest.AssetName)

        return { Status: "", LatestVersion: manifest.Version, AssetName: manifest.AssetName
            , Sha256: manifest.Sha256, Size: manifest.Size, AssetId: 0
            , SourcePath: installerPath, ErrorMessage: "" }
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
            throw Error("설치할 새 버전이 없습니다. 먼저 확인해 주세요.")
        if (state.Sha256 = "")
            throw Error("설치 파일의 검증값을 얻지 못했습니다. 설치하지 않았습니다.")

        dir := Trim(String(workDir))
        if (dir = "")
            dir := A_Temp . "\OutlookTemplate-update-" . DllCall("GetCurrentProcessId") . "-" . A_Now
        if !DirExist(dir)
            DirCreate(dir)

        dest := dir . "\" . state.AssetName
        if (FileExist(dest) != "")
            FileDelete(dest)

        if (state.SourcePath != "") {
            FileCopy(state.SourcePath, dest, true)        ; LocalShare
        } else {
            repo := UpdatePlan.ValidateRepository(this._Setting("Repository"))
            this._http.DownloadToFile(this._AssetUrl(repo, state.AssetId), dest
                , this._BinaryHeaders(this._RequireToken()))
        }

        this.VerifyFile(dest, state)
        return dest
    }

    ; ★ 두 채널이 **같은 검증**을 지난다. 여기를 한 군데로 모아 둔 이유다.
    VerifyFile(path, state) {
        if (FileExist(path) = "")
            throw Error("받은 설치 파일이 없습니다: " . path)

        size := FileGetSize(path)
        if (size != state.Size)
            throw Error("설치 파일 크기가 다릅니다. 받은 " . size
                . " 바이트, 기대한 " . state.Size . " 바이트.")

        got := this._hasher.Sha256(path)
        if !this._hasher.Equal(got, state.Sha256)
            throw Error("설치 파일의 SHA-256 이 매니페스트와 다릅니다. 설치하지 않았습니다.")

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

    ; 넘겼으면 true. 호출한 쪽이 곧바로 앱을 끝내야 한다.
    HandOffTo(installerPath) {
        if (FileExist(installerPath) = "")
            throw Error("설치 파일이 없습니다: " . installerPath)
        if IsObject(this._launch) {
            this._launch.Call(installerPath)
            return true
        }
        Run('"' . installerPath . '"')
        return true
    }

    ; ==========================================================================
    ; 5. 내부
    ; ==========================================================================

    _Setting(key) {
        if !IsObject(this._settings)
            return ""
        try return String(this._settings.Get(key))
        catch
            return ""
    }

    _RequireVersion() {
        if !UpdatePlan.IsVersion(this._version)
            throw Error("이 빌드의 버전을 알 수 없어 비교할 수 없습니다.")
        return UpdatePlan.NormalizeVersion(this._version)
    }

    _RequireToken() {
        token := ""
        try token := this._cred.Read(UpdateManager.TokenName)
        if (Trim(String(token)) = "") {
            err := Error("업데이트 토큰이 없습니다."
                . "`n`n[업데이트] 창에서 읽기 전용 토큰을 한 번 넣어 주세요."
                . " 토큰은 Windows 자격 증명 관리자에 보관되고 설정 파일에는 저장되지 않습니다.")
            err.IsAuthFailure := true
            throw err
        }
        return token
    }

    _JsonHeaders(token) {
        return Map("Accept", "application/vnd.github+json"
            , "Authorization", "Bearer " . token
            , "X-GitHub-Api-Version", UpdateManager.ApiVersion)
    }

    _BinaryHeaders(token) {
        return Map("Accept", "application/octet-stream"
            , "Authorization", "Bearer " . token
            , "X-GitHub-Api-Version", UpdateManager.ApiVersion)
    }

    _AssetUrl(repo, assetId) {
        if !IsInteger(assetId) || (assetId <= 0)
            throw Error("자산 번호가 올바르지 않습니다.")
        return "https://api.github.com/repos/" . repo.Owner . "/" . repo.Name
            . "/releases/assets/" . assetId
    }

    _IsAuthFailure(err) {
        try {
            if (HasProp(err, "IsAuthFailure") && err.IsAuthFailure)
                return true
        }
        return false
    }

    _Blank(status) {
        return { Status: status, LatestVersion: "", AssetName: "", Sha256: ""
            , Size: 0, AssetId: 0, SourcePath: "", ErrorMessage: "" }
    }

    _CloneState() {
        s := this._state
        return { Status: s.Status, LatestVersion: s.LatestVersion, AssetName: s.AssetName
            , Sha256: s.Sha256, Size: s.Size, AssetId: s.AssetId
            , SourcePath: s.SourcePath, ErrorMessage: s.ErrorMessage }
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
