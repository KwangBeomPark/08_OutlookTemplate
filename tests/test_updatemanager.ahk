#Requires AutoHotkey v2.0

; ==============================================================================
; test_updatemanager.ahk - app/UpdateManager.ahk + infra/HttpClient.ahk 검증
;
; 경계(네트워크 · 자격증명 · 해시 · 서명)를 전부 가짜로 바꿔 끼운다. 그래서
; 인터넷도 토큰도 서명된 빌드도 없이 **순서와 거부 조건**을 검증할 수 있다.
;
; ★ 여기서 지키려는 것은 세 가지다:
;   1. 토큰이 없거나 틀렸을 때 **네트워크로 나가지 않거나** 따로 구분된다
;   2. 검증 사슬(크기 → 해시 → 서명)이 **두 채널 모두** 같고, 하나라도 틀리면 멈춘다
;   3. 토큰이 **오류 메시지에 절대 섞이지 않는다** (그 메시지는 화면과 로그로 간다)
; ==============================================================================

#Include TestHarness.ahk
#Include ..\src\infra\CsvStore.ahk
#Include ..\src\infra\HttpClient.ahk
; 주입하지 않았을 때 UpdateManager 가 기본으로 쓰는 셋. 테스트는 가짜를 주입하지만,
; 그 기본값 줄이 코드에 있는 이상 여기서도 포함해야 한다 - 안 그러면 경고가 나고
; 빌드가 실패한다 (6단계에서 만든 가드).
#Include ..\src\infra\CredentialStore.ahk
#Include ..\src\infra\FileHasher.ahk
#Include ..\src\infra\SignatureVerifier.ahk
#Include ..\src\domain\ReleaseJson.ahk
#Include ..\src\domain\UpdatePlan.ahk
#Include ..\src\app\UpdateManager.ahk

T.Init("UpdateManager")

global SecretToken := "ghp_TESTONLYtoken0123456789abcdef"

; ------------------------------------------------------------------------------
; 가짜 경계
; ------------------------------------------------------------------------------

class FakeHttp {
    Calls := []
    Replies := Map()        ; url 조각 -> 응답 문자열
    FailWith := ""          ; 던질 오류 (있으면 모든 호출이 실패)
    AuthFail := false
    Downloads := []

    __New() {
        this.Calls := []
        this.Replies := Map()
        this.Downloads := []
    }

    Reply(urlPart, text) {
        this.Replies[urlPart] := text
        return this
    }

    GetText(url, headers := "") {
        this.Calls.Push({ Url: url, Headers: headers })
        this._MaybeFail()
        for part, text in this.Replies {
            if InStr(url, part)
                return text
        }
        throw Error("테스트가 준비하지 않은 주소입니다: " . url)
    }

    DownloadToFile(url, destPath, headers := "") {
        this.Calls.Push({ Url: url, Headers: headers })
        this.Downloads.Push(url)
        this._MaybeFail()
        FileAppend("fake installer bytes", destPath, "UTF-8-RAW")
        return FileGetSize(destPath)
    }

    _MaybeFail() {
        if this.AuthFail {
            err := Error("접근이 거부되었습니다 (HTTP 403).")
            err.IsAuthFailure := true
            throw err
        }
        if (this.FailWith != "")
            throw Error(this.FailWith)
    }

    LastUrl() {
        return this.Calls.Length ? this.Calls[this.Calls.Length].Url : ""
    }
}

class FakeCred {
    Token := ""
    __New(token := "") {
        this.Token := token
    }
    Read(name) {
        return this.Token
    }
    Has(name) {
        return (this.Token != "")
    }
    Write(name, secret) {
        this.Token := secret
        return true
    }
    Delete(name) {
        this.Token := ""
        return true
    }
}

class FakeHasher {
    Value := ""
    __New(value := "") {
        this.Value := value
    }
    Sha256(path) {
        return this.Value
    }
    Equal(a, b) {
        return (StrUpper(Trim(String(a))) = StrUpper(Trim(String(b))))
    }
}

class FakeVerifier {
    Reject := false
    Seen := ""
    Verify(installerPath, exePath := "") {
        this.Seen := installerPath
        if this.Reject
            throw Error("설치 파일의 서명이나 게시자를 확인하지 못했습니다.")
        return true
    }
}

class FakeSettings {
    _v := ""
    __New(values := "") {
        this._v := Map()
        this._v.CaseSense := "Off"
        this._v["Channel"] := "Off"
        this._v["Repository"] := "KwangBeomPark/08_OutlookTemplate"
        this._v["SharePath"] := ""
        this._v["CheckIntervalHours"] := 24
        if IsObject(values) {
            for k, val in values
                this._v[k] := val
        }
    }
    Get(key) {
        if !this._v.Has(key)
            throw Error("알 수 없는 설정 키: " . key)
        return this._v[key]
    }
    Set(key, value) {
        this._v[key] := value
    }
}

; ------------------------------------------------------------------------------
; 도우미
; ------------------------------------------------------------------------------

InstallerName := "App08_OutlookTemplate-Setup_v1.0.2.exe"
GoodSha := "AA11BB22CC33DD44EE55FF66007788990011223344556677889900AABBCCDDEE"

ManifestText(version := "1.0.2", bytes := 500000) {
    return '{"schemaVersion":2,"application":"OutlookTemplate","version":"' . version . '"'
        . ',"signed":true,"artifacts":[{"name":"App08_OutlookTemplate-Setup_v' . version . '.exe"'
        . ',"bytes":' . bytes . ',"sha256":"aa11bb22cc33dd44ee55ff66007788990011223344556677889900aabbccddee"}]}'
}

ReleaseText(version := "1.0.2") {
    return '{"tag_name":"v' . version . '","assets":['
        . '{"id":11,"name":"build-manifest.json","size":900},'
        . '{"id":12,"name":"App08_OutlookTemplate-Setup_v' . version . '.exe","size":500000},'
        . '{"id":13,"name":"SHA256SUMS.txt","size":90}]}'
}

; 완전히 배선된 GitHubPrivate 업데이터
MakeGit(opts := "") {
    http := (IsObject(opts) && opts.HasProp("Http")) ? opts.Http : FakeHttp()
    if !IsObject(opts) || !opts.HasProp("Http") {
        http.Reply("/releases/latest", ReleaseText())
        http.Reply("/releases/assets/11", ManifestText())
    }
    cred := (IsObject(opts) && opts.HasProp("Cred")) ? opts.Cred : FakeCred(SecretToken)
    hasher := (IsObject(opts) && opts.HasProp("Hasher")) ? opts.Hasher : FakeHasher(GoodSha)
    verifier := (IsObject(opts) && opts.HasProp("Verifier")) ? opts.Verifier : FakeVerifier()
    settings := (IsObject(opts) && opts.HasProp("Settings")) ? opts.Settings
        : FakeSettings(Map("Channel", "GitHubPrivate"))

    mgr := UpdateManager({
        Settings: settings, CurrentVersion: "1.0.1",
        StatePath: T.TempDir() . "\UpdateState.ini",
        ExePath: A_ScriptFullPath,
        Http: http, Cred: cred, Hasher: hasher, Verifier: verifier,
        Launch: (path) => 0
    })
    return { Mgr: mgr, Http: http, Cred: cred, Hasher: hasher
        , Verifier: verifier, Settings: settings }
}

; ------------------------------------------------------------------------------
; 1. 꺼져 있을 때
; ------------------------------------------------------------------------------

; ★ Off 면 네트워크로 **한 번도** 나가지 않는다. 기본값이 Off 이므로,
;   이것이 깨지면 아무것도 설정하지 않은 PC 가 바깥으로 나가게 된다.
CaseOffNeverTouchesNetwork() {
    kit := MakeGit({ Settings: FakeSettings(Map("Channel", "Off")) })
    state := kit.Mgr.CheckNow(true)
    T.Equal(state.Status, "off")
    T.Equal(kit.Http.Calls.Length, 0, "★ 꺼져 있는데 네트워크로 나갔습니다")
    T.False(kit.Mgr.IsEnabled)
    T.False(kit.Mgr.ShouldCheckNow(), "꺼져 있는데 확인할 때라고 합니다")
}
T.Case("★ Off 면 네트워크로 나가지 않는다", "F-200", CaseOffNeverTouchesNetwork)

CaseUnknownChannelBehavesAsOff() {
    kit := MakeGit({ Settings: FakeSettings(Map("Channel", "뭔가이상한값")) })
    T.Equal(kit.Mgr.Channel, "Off")
    T.Equal(kit.Mgr.CheckNow(true).Status, "off")
    T.Equal(kit.Http.Calls.Length, 0, "모르는 채널인데 네트워크로 나갔습니다")
}
T.Case("모르는 채널은 꺼진 것으로 다룬다", "F-200", CaseUnknownChannelBehavesAsOff)

; ------------------------------------------------------------------------------
; 2. 토큰
; ------------------------------------------------------------------------------

; ★ 토큰이 없으면 나가지 않는다. 어차피 401 을 받을 요청을 보낼 이유가 없고,
;   "네트워크 오류" 로 뭉뚱그려지면 토큰 문제인 것을 모른다.
CaseNoTokenStopsBeforeNetwork() {
    kit := MakeGit({ Cred: FakeCred("") })
    state := kit.Mgr.CheckNow(true)
    T.Equal(state.Status, "auth", "토큰이 없는데 auth 로 구분하지 않습니다")
    T.Equal(kit.Http.Calls.Length, 0, "★ 토큰도 없이 네트워크로 나갔습니다")
    T.False(kit.Mgr.HasToken())
}
T.Case("★ 토큰이 없으면 나가기 전에 멈춘다", "F-201", CaseNoTokenStopsBeforeNetwork)

CaseAuthFailureIsDistinct() {
    http := FakeHttp()
    http.AuthFail := true
    kit := MakeGit({ Http: http })
    state := kit.Mgr.CheckNow(true)
    T.Equal(state.Status, "auth", "403 을 그냥 오류로 묻었습니다")
    T.Contains(UpdatePlan.StatusText(state), "권한")
}
T.Case("권한 거부를 따로 구분한다", "F-201", CaseAuthFailureIsDistinct)

; ★★ 가장 중요한 검사. 토큰이 어떤 상태 메시지에도 섞이면 안 된다 -
;     그 메시지는 화면에 뜨고 사용자가 복사해서 보낸다.
CaseTokenNeverLeaks() {
    kit := MakeGit()
    kit.Mgr.CheckNow(true)
    T.False(InStr(kit.Mgr.StatusText, SecretToken) > 0, "★ 정상 상태 글에 토큰이 들어 있습니다")

    http := FakeHttp()
    http.FailWith := "연결 실패"
    bad := MakeGit({ Http: http })
    state := bad.Mgr.CheckNow(true)
    T.False(InStr(state.ErrorMessage, SecretToken) > 0, "★ 오류 메시지에 토큰이 들어 있습니다")
    T.False(InStr(bad.Mgr.StatusText, SecretToken) > 0, "★ 상태 글에 토큰이 들어 있습니다")

    noToken := MakeGit({ Cred: FakeCred("") })
    s2 := noToken.Mgr.CheckNow(true)
    T.False(InStr(s2.ErrorMessage, SecretToken) > 0)
}
T.Case("★★ 토큰은 어떤 메시지에도 새지 않는다", "F-201", CaseTokenNeverLeaks)

CaseSetTokenRejectsJunk() {
    kit := MakeGit({ Cred: FakeCred("") })
    ; ★ 루프 변수는 화살표 함수로 넘어가지 않는다 (TestHarness.Throws 주석).
    for bad in ["", "   ", "short", "has space inside here okay", "with`nnewline123456789"] {
        one := bad
        T.Throws(() => kit.Mgr.SetToken(one), "", "이상한 토큰을 저장했습니다")
    }
    T.True(kit.Mgr.SetToken(SecretToken))
    T.True(kit.Mgr.HasToken())
    T.True(kit.Mgr.ClearToken())
    T.False(kit.Mgr.HasToken())
}
T.Case("토큰 모양을 보고 받는다", "F-201", CaseSetTokenRejectsJunk)

; 토큰 거부 메시지에도 토큰이 들어가면 안 된다
CaseSetTokenErrorHidesValue() {
    kit := MakeGit({ Cred: FakeCred("") })
    caught := ""
    try kit.Mgr.SetToken("bad token with spaces")
    catch as err
        caught := err.Message
    T.True(caught != "", "거부하지 않았습니다")
    T.False(InStr(caught, "bad token with spaces") > 0, "★ 거부 메시지가 값을 되풀이합니다")
}
T.Case("★ 토큰 거부 메시지가 값을 되풀이하지 않는다", "F-201", CaseSetTokenErrorHidesValue)

; ------------------------------------------------------------------------------
; 3. GitHubPrivate 확인 경로
; ------------------------------------------------------------------------------

CaseGitHubHappyPath() {
    kit := MakeGit()
    state := kit.Mgr.CheckNow(true)
    T.Equal(state.Status, "available")
    T.Equal(state.LatestVersion, "1.0.2")
    T.Equal(state.AssetName, "App08_OutlookTemplate-Setup_v1.0.2.exe")
    T.Equal(state.AssetId, 12, "설치 파일의 자산 번호를 못 찾았습니다")
    T.Equal(state.Size, 500000)
    T.Equal(StrLen(state.Sha256), 64)
}
T.Case("새 버전을 찾는다", "F-202", CaseGitHubHappyPath)

; ★ 비공개 저장소는 browser_download_url 로 받을 수 없다. **API 자산 URL** 이어야 한다.
CaseUsesApiAssetUrls() {
    kit := MakeGit()
    kit.Mgr.CheckNow(true)
    manifestCall := kit.Http.Calls[2]
    T.Contains(manifestCall.Url, "/releases/assets/11",
        "★ 매니페스트를 자산 API 로 받지 않습니다. 비공개 저장소에서는 실패합니다")
    T.False(InStr(manifestCall.Url, "github.com/KwangBeomPark") > 0,
        "★ 브라우저용 주소를 씁니다")
    T.Equal(manifestCall.Headers["Accept"], "application/octet-stream",
        "자산을 받을 때 octet-stream 을 요구하지 않습니다")
    T.Contains(manifestCall.Headers["Authorization"], "Bearer ")
}
T.Case("★ 자산은 API 주소로 받는다 (비공개 저장소)", "F-202", CaseUsesApiAssetUrls)

CaseUpToDateAndNewer() {
    kit := MakeGit()
    kit.Http.Replies := Map()
    kit.Http.Reply("/releases/latest", ReleaseText("1.0.1"))
    kit.Http.Reply("/releases/assets/11", ManifestText("1.0.1"))
    T.Equal(kit.Mgr.CheckNow(true).Status, "up_to_date")

    kit2 := MakeGit()
    kit2.Http.Replies := Map()
    kit2.Http.Reply("/releases/latest", ReleaseText("0.9.9"))
    kit2.Http.Reply("/releases/assets/11", ManifestText("0.9.9"))
    T.Equal(kit2.Mgr.CheckNow(true).Status, "local_newer")
}
T.Case("최신이거나 이 PC 가 더 새것인 경우", "F-202", CaseUpToDateAndNewer)

; ★ 확인이 실패해도 **던지지 않는다.** 업데이트 확인 때문에 프로그램이 멈추면 안 된다.
CaseCheckNeverThrows() {
    http := FakeHttp()
    http.FailWith := "네트워크가 끊겼습니다"
    kit := MakeGit({ Http: http })
    T.NoThrow(() => kit.Mgr.CheckNow(true), "★ 확인 실패가 밖으로 던져집니다")
    T.Equal(kit.Mgr.State.Status, "error")
    T.Contains(kit.Mgr.State.ErrorMessage, "네트워크")
}
T.Case("★ 확인은 실패해도 던지지 않는다", "F-202", CaseCheckNeverThrows)

CaseGarbageResponseIsAnError() {
    http := FakeHttp()
    http.Reply("/releases/latest", "<html>not json</html>")
    kit := MakeGit({ Http: http })
    T.NoThrow(() => kit.Mgr.CheckNow(true))
    T.Equal(kit.Mgr.State.Status, "error")
}
T.Case("응답이 쓰레기면 오류로 둔다", "F-202", CaseGarbageResponseIsAnError)

; ------------------------------------------------------------------------------
; 4. LocalShare 확인 경로
; ------------------------------------------------------------------------------

MakeShare(opts := "") {
    dir := T.TempDir() . "\share"
    DirCreate(dir)
    version := (IsObject(opts) && opts.HasProp("Version")) ? opts.Version : "1.0.2"
    CsvStore.WriteTextAtomic(dir . "\build-manifest.json", ManifestText(version))
    if (!IsObject(opts) || !opts.HasProp("NoInstaller"))
        FileAppend("fake", dir . "\App08_OutlookTemplate-Setup_v" . version . ".exe", "UTF-8-RAW")

    settings := FakeSettings(Map("Channel", "LocalShare", "SharePath", dir))
    http := FakeHttp()
    mgr := UpdateManager({
        Settings: settings, CurrentVersion: "1.0.1",
        StatePath: T.TempDir() . "\UpdateState2.ini",
        Http: http, Cred: FakeCred(""), Hasher: FakeHasher(GoodSha),
        Verifier: FakeVerifier(), Launch: (path) => 0
    })
    return { Mgr: mgr, Dir: dir, Http: http }
}

; ★ 공유 폴더 채널은 토큰이 없어도 되고, 네트워크로 나가지도 않는다.
CaseShareNeedsNoToken() {
    kit := MakeShare()
    state := kit.Mgr.CheckNow(true)
    T.Equal(state.Status, "available")
    T.Equal(state.LatestVersion, "1.0.2")
    T.True(state.SourcePath != "", "공유 폴더의 설치 파일 경로를 안 들고 있습니다")
    T.Equal(kit.Http.Calls.Length, 0, "★ 공유 폴더 채널이 네트워크로 나갔습니다")
}
T.Case("★ 공유 폴더 채널은 토큰도 네트워크도 쓰지 않는다", "F-203", CaseShareNeedsNoToken)

CaseShareMissingFiles() {
    kit := MakeShare({ NoInstaller: true })
    T.Equal(kit.Mgr.CheckNow(true).Status, "error")
    T.Contains(kit.Mgr.State.ErrorMessage, "설치 파일")
}
T.Case("공유 폴더에 설치 파일이 없으면 오류다", "F-203", CaseShareMissingFiles)

; ------------------------------------------------------------------------------
; 5. ★ 검증 사슬 — 두 채널이 같은 문을 지난다
; ------------------------------------------------------------------------------

CaseSizeMismatchStops() {
    kit := MakeGit()
    kit.Mgr.CheckNow(true)
    state := kit.Mgr.State
    path := T.TempDir() . "\small.exe"
    FileAppend("tiny", path, "UTF-8-RAW")
    T.Throws(() => kit.Mgr.VerifyFile(path, state), "크기"
        , "★ 크기가 다른 파일을 통과시켰습니다")
}
T.Case("★ 크기가 다르면 멈춘다", "F-204", CaseSizeMismatchStops)

CaseHashMismatchStops() {
    kit := MakeGit({ Hasher: FakeHasher("00000000000000000000000000000000000000000000000000000000DEADBEEF") })
    kit.Mgr.CheckNow(true)
    state := kit.Mgr.State
    state.Size := 4
    path := T.TempDir() . "\h.exe"
    FileAppend("fake", path, "UTF-8-RAW")
    T.Throws(() => kit.Mgr.VerifyFile(path, state), "SHA-256"
        , "★ 해시가 다른 파일을 통과시켰습니다")
}
T.Case("★ 해시가 다르면 멈춘다", "F-204", CaseHashMismatchStops)

; ★ 해시가 맞아도 **서명이 틀리면 멈춘다.** 매니페스트와 설치 파일을 같은 곳에서
;   받으므로, 둘 다 바꾼 공격자는 해시를 맞춰 놓는다. 서명은 그렇게 못 한다.
CaseSignatureRejectionStops() {
    verifier := FakeVerifier()
    verifier.Reject := true
    kit := MakeGit({ Verifier: verifier })
    kit.Mgr.CheckNow(true)
    state := kit.Mgr.State
    state.Size := 4
    path := T.TempDir() . "\s.exe"
    FileAppend("fake", path, "UTF-8-RAW")
    T.Throws(() => kit.Mgr.VerifyFile(path, state), "서명"
        , "★ 해시만 맞으면 서명을 안 보고 통과시킵니다")
}
T.Case("★ 해시가 맞아도 서명이 틀리면 멈춘다", "F-204", CaseSignatureRejectionStops)

; 검증 순서: 크기 → 해시 → 서명. 서명 확인은 가장 비싸므로 마지막이다.
CaseVerifierNotCalledWhenHashFails() {
    verifier := FakeVerifier()
    kit := MakeGit({ Hasher: FakeHasher("DEADBEEF"), Verifier: verifier })
    kit.Mgr.CheckNow(true)
    state := kit.Mgr.State
    state.Size := 4
    path := T.TempDir() . "\o.exe"
    FileAppend("fake", path, "UTF-8-RAW")
    try kit.Mgr.VerifyFile(path, state)
    T.Equal(verifier.Seen, "", "해시가 틀렸는데 서명 확인까지 갔습니다")
}
T.Case("해시가 틀리면 서명 확인까지 가지 않는다", "F-204", CaseVerifierNotCalledWhenHashFails)

CaseInstallNeedsAnUpdate() {
    kit := MakeGit()
    kit.Http.Replies := Map()
    kit.Http.Reply("/releases/latest", ReleaseText("1.0.1"))
    kit.Http.Reply("/releases/assets/11", ManifestText("1.0.1"))
    kit.Mgr.CheckNow(true)
    T.Throws(() => kit.Mgr.PrepareInstall(), "새 버전이 없"
        , "최신인데 설치를 준비했습니다")
}
T.Case("설치할 것이 없으면 준비하지 않는다", "F-204", CaseInstallNeedsAnUpdate)

; ★ 내려받을 때도 API 자산 URL 을 쓴다 (확인할 때만 맞고 받을 때 틀리면 소용없다)
CaseDownloadUsesAssetApi() {
    kit := MakeGit({ Hasher: FakeHasher(GoodSha) })
    kit.Mgr.CheckNow(true)
    ; 가짜 다운로드가 만드는 파일 크기에 맞춰 둔다
    dir := T.TempDir() . "\dl"
    try kit.Mgr.PrepareInstall(dir)      ; 크기 검사에서 멈춰도 URL 은 이미 쓰였다
    T.True(kit.Http.Downloads.Length >= 1, "내려받기를 하지 않았습니다")
    T.Contains(kit.Http.Downloads[1], "/releases/assets/12",
        "★ 설치 파일을 자산 API 로 받지 않습니다")
}
T.Case("★ 내려받기도 자산 API 를 쓴다", "F-204", CaseDownloadUsesAssetApi)

; ------------------------------------------------------------------------------
; 6. 상태 기록은 UserSetting 밖에
; ------------------------------------------------------------------------------

; ★ 업데이트가 설정 폴더에 쓰면 "업데이트 전후로 설정이 같다" 를 확인할 수 없다.
CaseStateFileIsOutsideUserSetting() {
    kit := MakeGit()
    kit.Mgr.CheckNow(true)
    src := FileRead(A_ScriptDir . "\..\src\app\UpdateManager.ahk", "UTF-8")
    code := ""
    for line in StrSplit(src, "`n") {
        if (SubStr(Trim(line), 1, 1) = ";")
            continue
        code .= line . "`n"
    }
    T.False(InStr(code, "UserSetting") > 0,
        "★ 업데이터가 설정 폴더 이름을 입에 올립니다")
    T.Contains(code, "A_AppData", "상태 기록이 %APPDATA% 로 가지 않습니다")
}
T.Case("★ 업데이터는 UserSetting 에 쓰지 않는다", "F-205", CaseStateFileIsOutsideUserSetting)

; ------------------------------------------------------------------------------
; 7. HttpClient — 토큰을 흘리지 않는 두 가지 장치
; ------------------------------------------------------------------------------

; ★ 이 프로젝트에서 가장 미묘한 보안 줄. GitHub 자산 API 는 스토리지 서버로
;   302 를 보내는데, Authorization 을 같이 들고 가면 거부된다(그리고 토큰이
;   엉뚱한 서버로 간다). 2단계 요청에서 그 헤더를 **반드시** 떼야 한다.
CaseRedirectDropsAuthorization() {
    client := HttpClient()
    headers := Map("Accept", "application/octet-stream"
        , "Authorization", "Bearer " . SecretToken
        , "X-GitHub-Api-Version", "2022-11-28")
    stripped := client._WithoutAuthorization(headers)

    T.False(stripped.Has("Authorization"), "★ 되돌림 요청이 토큰을 그대로 들고 갑니다")
    T.True(stripped.Has("Accept"), "다른 헤더까지 지웠습니다")
    T.Equal(stripped["X-GitHub-Api-Version"], "2022-11-28")

    ; 대소문자를 바꾼 이름도 떼야 한다
    mixed := Map("authorization", "Bearer " . SecretToken)
    T.Equal(client._WithoutAuthorization(mixed).Count, 0,
        "★ 소문자 authorization 을 남겼습니다")
}
T.Case("★★ 되돌림 요청에서 Authorization 을 뗀다", "F-206", CaseRedirectDropsAuthorization)

CaseRedirectCodes() {
    client := HttpClient()
    for code in [301, 302, 303, 307, 308]
        T.True(client._IsRedirect(code), "되돌림 " . code . " 를 못 알아봅니다")
    for code in [200, 404, 500]
        T.False(client._IsRedirect(code))
}
T.Case("되돌림 상태를 알아본다", "F-206", CaseRedirectCodes)

; ★ http 로 받은 설치 파일은 중간에서 바꿔칠 수 있다
CaseHttpsOnly() {
    for bad in ["http://example.invalid/x", "ftp://x/y", "file://x/y", "", "x"] {
        one := bad
        T.Throws(() => HttpClient.AssertHttps(one), "https"
            , "★ https 가 아닌 주소를 통과시켰습니다: " . one)
    }
    T.Equal(HttpClient.AssertHttps("https://api.github.com/x"), "https://api.github.com/x")
}
T.Case("★ https 만 나간다", "F-206", CaseHttpsOnly)

; 자동 리다이렉트를 끄는 줄이 사라지면 토큰이 샌다. 소스로 못 박는다.
CaseAutoRedirectIsDisabled() {
    src := FileRead(A_ScriptDir . "\..\src\infra\HttpClient.ahk", "UTF-8")
    T.Contains(src, "OptEnableRedirects",
        "★ 자동 리다이렉트를 끄지 않습니다. 토큰이 스토리지 서버로 갑니다")
    T.Contains(src, "_WithoutAuthorization", "2단계 요청에서 토큰을 떼지 않습니다")
}
T.Case("★ 자동 리다이렉트가 꺼져 있다", "F-206", CaseAutoRedirectIsDisabled)

; ------------------------------------------------------------------------------
; 8. 계층 규칙
; ------------------------------------------------------------------------------

CaseLayerRules() {
    mgrSrc := FileRead(A_ScriptDir . "\..\src\app\UpdateManager.ahk", "UTF-8")
    T.False(RegExMatch(mgrSrc, "im)^\s*#Include") > 0, "L2 에 #Include 가 있습니다")
    for forbidden in ["MsgBox", "Gui(", "A_TrayMenu"] {
        T.False(InStr(mgrSrc, forbidden) > 0, "L2 가 화면을 압니다: " . forbidden)
    }

    httpSrc := FileRead(A_ScriptDir . "\..\src\infra\HttpClient.ahk", "UTF-8")
    T.False(RegExMatch(httpSrc, "im)^\s*#Include") > 0, "L0 에 #Include 가 있습니다")
    T.False(InStr(httpSrc, "MsgBox") > 0, "L0 이 화면을 압니다")
}
T.Case("업데이트 계층 규칙을 지킨다", "F-207", CaseLayerRules)


; ==============================================================================
; 리다이렉트에서 토큰이 떨어지는가 — 실제로 통과시켜 본다 (F-230)
;
; ★ 예전에는 이 불변식을 지키는 것이 "소스에 이 글자가 있나" 검사뿐이었다.
;   _WithoutAuthorization 의 **정의**만 있어도 통과하므로, 그것을 부르는 줄을
;   지워도 초록이었다. 보호 장치가 꺼진 것을 아무도 모르는 모양이다.
;
;   그래서 _Open / _Send 를 바꿔 끼워 가짜 302 를 통과시키고, **2단계 요청이
;   실제로 들고 간 헤더**를 들여다본다.
; ==============================================================================

; 가짜 응답. _Fetch 가 GetResponseHeader("Location") 을 부르므로 메서드가 필요하다.
; ★ 이것이 없으면 _Fetch 의 try 가 조용히 삼켜서, 테스트가 원하는 길로
;   가지도 않고 엉뙡한 곳에서 실패한다.
class FakeResponse {
    Index := 0
    Status := 0
    Location := ""

    __New(index, location) {
        this.Index := index
        this.Location := location
    }

    GetResponseHeader(name) {
        if (StrCompare(name, "Location", false) = 0)
            return this.Location
        return ""
    }
}

class RedirectProbe extends HttpClient {
    Calls := []          ; {Url, Headers} 를 요청 순서대로
    _plan := []          ; 각 요청이 돌려줄 상태 코드
    _location := ""

    __New(plan, location := "") {
        super.__New("test-agent")
        this._plan := plan
        this._location := location
        this.Calls := []
    }

    _Open(url, headers, binary) {
        copy := Map()
        copy.CaseSense := "Off"
        if IsObject(headers) {
            for k, v in headers
                copy[k] := v
        }
        this.Calls.Push({ Url: url, Headers: copy })
        return FakeResponse(this.Calls.Length, this._location)
    }

    _Send(req) {
        req.Status := this._plan[req.Index]
    }
}


CaseRedirectActuallyDropsTheToken() {
    hdr := Map()
    hdr.CaseSense := "Off"
    hdr["Authorization"] := "Bearer SECRET-TOKEN"
    hdr["Accept"] := "application/json"

    c := RedirectProbe([302, 200], "https://objects.example.com/asset?sig=abc")
    c._Fetch("https://api.example.com/thing", hdr, false)

    T.Equal(c.Calls.Length, 2, "두 번 요청했어야 합니다 (원래 + 리다이렉트)")
    T.True(c.Calls[1].Headers.Has("Authorization"), "1단계에는 토큰이 있어야 합니다")
    T.False(c.Calls[2].Headers.Has("Authorization"),
        "★★ 리다이렉트 뒤에도 토큰을 들고 갔습니다. 토큰이 스토리지 서버로 샙니다")
    T.True(c.Calls[2].Headers.Has("Accept"),
        "토큰이 아닌 헤더까지 떨어졌습니다")
    T.Contains(c.Calls[2].Url, "objects.example.com", "리다이렉트 주소로 가지 않았습니다")
}
T.Case("★★ 리다이렉트 2단계는 토큰 없이 간다", "F-230", CaseRedirectActuallyDropsTheToken)

CaseNoRedirectKeepsOneCall() {
    hdr := Map()
    hdr.CaseSense := "Off"
    hdr["Authorization"] := "Bearer SECRET-TOKEN"

    c := RedirectProbe([200])
    c._Fetch("https://api.example.com/thing", hdr, false)
    T.Equal(c.Calls.Length, 1, "리다이렉트가 없으면 한 번만 가야 합니다")
    T.True(c.Calls[1].Headers.Has("Authorization"), "평소 요청에는 토큰이 있어야 합니다")
}
T.Case("리다이렉트가 없으면 한 번만 간다", "F-230", CaseNoRedirectKeepsOneCall)

CaseSecondRedirectIsRefused() {
    hdr := Map()
    hdr.CaseSense := "Off"
    c := RedirectProbe([302, 302], "https://objects.example.com/a")
    T.Throws(() => c._Fetch("https://api.example.com/t", hdr, false), "계속 다른 곳",
        "★ 되돌림을 끝없이 따라갑니다")
    T.Equal(c.Calls.Length, 2, "두 번까지만 가야 합니다")
}
T.Case("★ 두 번째 되돌림은 거부한다", "F-230", CaseSecondRedirectIsRefused)

ExitApp T.Summary()
