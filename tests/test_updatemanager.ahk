#Requires AutoHotkey v2.0

; ==============================================================================
; test_updatemanager.ahk - app/UpdateManager.ahk + infra/HttpClient.ahk 검증
;
; 경계(네트워크 · 해시 · 서명)를 전부 가짜로 바꿔 끼운다. 그래서 인터넷도
; 서명된 빌드도 없이 **순서와 거부 조건**을 검증할 수 있다.
;
; ★ 여기서 지키려는 것은 세 가지다:
;   1. 공개 저장소 하나를 **인증 없이** 본다 - Authorization 을 달지 않는다 (1.4.1:
;      토큰과 사내 공유 폴더 채널을 지웠다)
;   2. 검증 사슬(크기 → 해시 → 서명)에서 하나라도 틀리면 멈춘다
;   3. 자동 확인이 꺼져 있으면 저절로는 나가지 않지만, 사람이 [지금 확인] 을
;      누르면 확인한다
; ==============================================================================

#Include TestHarness.ahk
#Include ..\src\infra\CsvStore.ahk
#Include ..\src\infra\HttpClient.ahk
; 주입하지 않았을 때 UpdateManager 가 기본으로 쓰는 둘. 테스트는 가짜를 주입하지만,
; 그 기본값 줄이 코드에 있는 이상 여기서도 포함해야 한다 - 안 그러면 경고가 나고
; 빌드가 실패한다 (6단계에서 만든 가드).
#Include ..\src\infra\FileHasher.ahk
#Include ..\src\infra\SignatureVerifier.ahk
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
#Include ..\src\app\UpdateManager.ahk

T.Init("UpdateManager")

; HttpClient 의 되돌림 장치를 시험할 때 다는 가짜 헤더 값 (업데이터는 이제 달지 않는다)
global SecretToken := "ghp_TESTONLYtoken0123456789abcdef"

; ------------------------------------------------------------------------------
; 가짜 경계
; ------------------------------------------------------------------------------

class FakeHttp {
    Calls := []
    Replies := Map()        ; url 조각 -> 응답 문자열
    FailWith := ""          ; 던질 오류 (있으면 모든 호출이 실패)
    AuthFail := false
    FailStatus := 0         ; 0 이 아니면 그 HTTP 상태로 실패 (진짜 HttpClient 처럼 .Status 를 단다)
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
            err := Error("서버가 요청을 거절했습니다 (HTTP 403).")
            err.Status := 403
            throw err
        }
        if (this.FailStatus != 0) {
            err := Error("서버가 HTTP " . this.FailStatus . " 를 돌려줬습니다.")
            err.Status := this.FailStatus
            throw err
        }
        if (this.FailWith != "")
            throw Error(this.FailWith)
    }

    LastUrl() {
        return this.Calls.Length ? this.Calls[this.Calls.Length].Url : ""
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
    Saved := 0
    __New(values := "") {
        this._v := Map()
        this._v.CaseSense := "Off"
        this._v["Channel"] := "Off"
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
    Save() {
        this.Saved += 1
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

; 완전히 배선된 GitHub 업데이터
MakeGit(opts := "") {
    http := (IsObject(opts) && opts.HasProp("Http")) ? opts.Http : FakeHttp()
    if !IsObject(opts) || !opts.HasProp("Http") {
        http.Reply("/releases/latest", ReleaseText())
        http.Reply("/releases/assets/11", ManifestText())
    }
    hasher := (IsObject(opts) && opts.HasProp("Hasher")) ? opts.Hasher : FakeHasher(GoodSha)
    verifier := (IsObject(opts) && opts.HasProp("Verifier")) ? opts.Verifier : FakeVerifier()
    settings := (IsObject(opts) && opts.HasProp("Settings")) ? opts.Settings
        : FakeSettings(Map("Channel", "GitHub"))
    defRepo := (IsObject(opts) && opts.HasProp("DefaultRepository")) ? opts.DefaultRepository
        : "KwangBeomPark/08_OutlookTemplate"

    mgr := UpdateManager({
        Settings: settings, CurrentVersion: "1.0.1",
        StatePath: T.TempDir() . "\UpdateState.ini",
        ExePath: A_ScriptFullPath,
        DefaultRepository: defRepo,
        Http: http, Hasher: hasher, Verifier: verifier,
        Launch: (path, args := "") => 0
    })
    return { Mgr: mgr, Http: http, Hasher: hasher
        , Verifier: verifier, Settings: settings }
}

; ------------------------------------------------------------------------------
; 1. 꺼져 있을 때
; ------------------------------------------------------------------------------

; ★ 자동 확인이 꺼져 있으면 **저절로는** 네트워크로 나가지 않는다. 기본값이 Off
;   이므로, 이것이 깨지면 아무것도 고르지 않은 PC 가 바깥으로 나가게 된다.
CaseOffNeverTouchesNetworkByItself() {
    kit := MakeGit({ Settings: FakeSettings(Map("Channel", "Off")) })
    state := kit.Mgr.CheckNow(false)
    T.Equal(state.Status, "off")
    T.Equal(kit.Http.Calls.Length, 0, "★ 꺼져 있는데 저절로 네트워크로 나갔습니다")
    T.False(kit.Mgr.IsEnabled)
    T.False(kit.Mgr.ShouldCheckNow(), "꺼져 있는데 확인할 때라고 합니다")
}
T.Case("★ 꺼져 있으면 저절로는 나가지 않는다", "F-200", CaseOffNeverTouchesNetworkByItself)

; ★ 1.4.1: 꺼 둔 것은 "저절로 나가지 마라" 이지 "물어도 답하지 마라" 가 아니다.
;   사람이 [지금 확인] 을 누르면(force) 확인한다. 전에는 버튼이 잠겼다.
CaseManualCheckWorksWhenOff() {
    kit := MakeGit({ Settings: FakeSettings(Map("Channel", "Off")) })
    state := kit.Mgr.CheckNow(true)
    T.Equal(state.Status, "available", "★ 꺼져 있다고 사람이 누른 확인도 거절합니다")
    T.True(kit.Http.Calls.Length >= 2)
    T.False(kit.Mgr.IsEnabled, "확인했다고 자동 확인이 켜졌습니다")
}
T.Case("★ 꺼져 있어도 [지금 확인] 은 확인한다", "F-200", CaseManualCheckWorksWhenOff)

CaseUnknownChannelBehavesAsOff() {
    kit := MakeGit({ Settings: FakeSettings(Map("Channel", "뭔가이상한값")) })
    T.Equal(kit.Mgr.Channel, "Off")
    T.Equal(kit.Mgr.CheckNow(false).Status, "off")
    T.Equal(kit.Http.Calls.Length, 0, "모르는 채널인데 네트워크로 나갔습니다")
}
T.Case("모르는 채널은 꺼진 것으로 다룬다", "F-200", CaseUnknownChannelBehavesAsOff)

; ★ 1.4.1 에서 지운 사내 공유 폴더 채널은 꺼진 것이다. 가져올 곳이 없다.
CaseRemovedShareChannelIsOff() {
    kit := MakeGit({ Settings: FakeSettings(Map("Channel", "LocalShare")) })
    T.Equal(kit.Mgr.Channel, "Off")
    T.False(kit.Mgr.IsEnabled)
    T.Equal(kit.Mgr.CheckNow(false).Status, "off")
    T.Equal(kit.Http.Calls.Length, 0, "★ 지운 채널로 어딘가에 나갔습니다")
}
T.Case("★ 지운 LocalShare 채널은 꺼진 것이다", "F-200", CaseRemovedShareChannelIsOff)

; ★ 옛 채널 이름(GitHubPrivate)이 적힌 설정도 그대로 GitHub 로 돈다.
CaseLegacyChannelNameStillWorks() {
    kit := MakeGit({ Settings: FakeSettings(Map("Channel", "GitHubPrivate")) })
    T.Equal(kit.Mgr.Channel, "GitHub", "★ 옛 이름이 Off 로 떨어졌습니다. 업데이트를 받던 PC 가 조용히 멈춥니다")
    T.True(kit.Mgr.IsEnabled)
    T.Equal(kit.Mgr.CheckNow(true).Status, "available")
}
T.Case("★ 옛 채널 이름도 그대로 돈다", "F-200", CaseLegacyChannelNameStillWorks)

; 업데이트 창의 체크박스. 켜고 끄는 것이 settings.ini 에 저장된다.
CaseSetAutoCheckSaves() {
    settings := FakeSettings(Map("Channel", "Off"))
    kit := MakeGit({ Settings: settings })
    T.True(kit.Mgr.SetAutoCheck(true), "켰는데 꺼져 있습니다")
    T.Equal(settings.Get("Channel"), "GitHub")
    T.Equal(settings.Saved, 1, "★ 켠 것을 저장하지 않았습니다. 다시 켜면 꺼져 있습니다")
    T.False(kit.Mgr.SetAutoCheck(false))
    T.Equal(settings.Get("Channel"), "Off")
    T.Equal(settings.Saved, 2)
    T.Equal(kit.Http.Calls.Length, 0, "켜고 끄는 것만으로 네트워크로 나갔습니다")
}
T.Case("자동 확인을 켜고 끄면 저장된다", "F-200", CaseSetAutoCheckSaves)

; ------------------------------------------------------------------------------
; 2. 인증 없이 · 오류를 사람 말로 · 저장소는 하나
; ------------------------------------------------------------------------------

HasAuthHeader(call) {
    h := call.Headers
    return (h is Map) && h.Has("Authorization")
}

; ★★ 공개 저장소이므로 Authorization 을 **아예 달지 않는다.** 빈 "Bearer " 는
;    공개 저장소도 401 로 거절한다. 확인부터 내려받기까지 어느 요청에도 없어야 한다.
CaseNoAuthorizationAnywhere() {
    kit := MakeGit()
    state := kit.Mgr.CheckNow(true)
    T.Equal(state.Status, "available")
    try kit.Mgr.PrepareInstall(T.TempDir())
    T.True(kit.Http.Calls.Length >= 3, "확인 · 매니페스트 · 내려받기를 다 가지 않았습니다")
    for c in kit.Http.Calls
        T.False(HasAuthHeader(c), "★ Authorization 을 달았습니다: " . c.Url)

    src := FileRead(A_ScriptDir . "\..\src\app\UpdateManager.ahk", "UTF-8")
    code := ""
    for line in StrSplit(src, "`n") {
        if (SubStr(Trim(line), 1, 1) = ";")
            continue
        code .= line . "`n"
    }
    for gone in ["Authorization", "Bearer", "CredentialStore", "_cred", "SharePath"]
        T.False(InStr(code, gone) > 0, "★ 지운 토큰 · 공유 폴더 코드가 남아 있습니다: " . gone)
}
T.Case("★★ 어느 요청에도 Authorization 을 달지 않는다", "F-201", CaseNoAuthorizationAnywhere)

; ★ 인증 없이 받은 403 은 대개 **횟수 제한**이다 (IP 당 시간당 60회).
CaseRefusalIsExplainedAsRateLimit() {
    http := FakeHttp()
    http.AuthFail := true
    kit := MakeGit({ Http: http })
    state := kit.Mgr.CheckNow(true)
    T.Equal(state.Status, "error")
    T.Contains(state.ErrorMessage, "횟수 제한", "403 이 무슨 뜻인지 말하지 않습니다")
    ; 화면은 오류 키 + 인자로 사용자 언어의 글자를 만든다 (원문은 로그용 한국어로 남는다)
    T.Equal(state.ErrorKey, "err.rateLimit", "화면이 옮길 오류 키가 없습니다")
    T.Equal(state.ErrorArgs[1], 403)
    T.Contains(UpdatePlan.StatusText(state, Lang("en")), "GitHub refused the request (HTTP 403)")
    T.False(InStr(state.ErrorMessage, "토큰") > 0, "★ 토큰이 없는 앱이 토큰 이야기를 합니다")
}
T.Case("★ 거절(403)은 횟수 제한으로 알린다", "F-201", CaseRefusalIsExplainedAsRateLimit)

; ★ 404 는 대개 릴리즈가 아직 없다는 뜻이다.
Case404IsExplained() {
    http := FakeHttp()
    http.FailStatus := 404
    kit := MakeGit({ Http: http })
    state := kit.Mgr.CheckNow(true)
    T.Equal(state.Status, "error")
    T.Contains(state.ErrorMessage, "릴리즈를 찾지 못했습니다")
    T.Equal(state.ErrorKey, "err.releaseNotFound", "화면이 옮길 오류 키가 없습니다")
    T.Contains(UpdatePlan.StatusText(state, Lang("pl")), "KwangBeomPark/08_OutlookTemplate", "pl 상태 글에 저장소 이름이 없습니다")
    T.Contains(state.ErrorMessage, "KwangBeomPark/08_OutlookTemplate", "어디를 봤는지 말하지 않습니다")
    T.False(InStr(state.ErrorMessage, "토큰") > 0, "★ 토큰이 없는 앱이 토큰을 넣으라고 합니다")
}
T.Case("★ 404 를 사람 말로 바꾼다", "F-201", Case404IsExplained)

; 저장소는 조립 루트가 준 하나다. 설정으로 바꾸지 않는다 (1.4.1).
CaseRepositoryComesFromRoot() {
    kit := MakeGit({ DefaultRepository: "Default/Repo" })
    kit.Mgr.CheckNow(true)
    T.Contains(kit.Http.Calls[1].Url, "/repos/Default/Repo/releases/latest")
    T.Equal(kit.Mgr.Repository, "Default/Repo")

    ; 옛 settings.ini 에 남은 Repository 줄은 읽지 않는다
    stale := MakeGit({ Settings: FakeSettings(Map("Channel", "GitHub", "Repository", "Owner/Other"))
        , DefaultRepository: "Default/Repo" })
    stale.Mgr.CheckNow(true)
    T.Contains(stale.Http.Calls[1].Url, "/repos/Default/Repo/", "★ 지운 저장소 설정을 아직 읽습니다")

    none := MakeGit({ DefaultRepository: "" })
    T.Equal(none.Mgr.CheckNow(true).Status, "error", "저장소를 모르는데 오류로 두지 않았습니다")
    T.Equal(none.Http.Calls.Length, 0, "저장소를 모르는데 네트워크로 나갔습니다")
}
T.Case("★ 저장소는 루트가 준 하나다", "F-202", CaseRepositoryComesFromRoot)

; ------------------------------------------------------------------------------
; 3. GitHub 확인 경로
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

; 자산은 **API 자산 URL** 로 받는다 (SPEC §7.0 - 길을 하나로 둔다).
CaseUsesApiAssetUrls() {
    kit := MakeGit()
    kit.Mgr.CheckNow(true)
    manifestCall := kit.Http.Calls[2]
    T.Contains(manifestCall.Url, "/releases/assets/11",
        "★ 매니페스트를 자산 API 로 받지 않습니다")
    T.False(InStr(manifestCall.Url, "https://github.com/") = 1,
        "★ 브라우저용 주소를 씁니다")
    T.Equal(manifestCall.Headers["Accept"], "application/octet-stream",
        "자산을 받을 때 octet-stream 을 요구하지 않습니다")
}
T.Case("★ 자산은 API 주소로 받는다", "F-202", CaseUsesApiAssetUrls)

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
; 4. ★ 검증 사슬 — 크기 → 해시 → 서명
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
    ; 화면은 MsgKey 로 옮긴다
    key := ""
    try kit.Mgr.PrepareInstall()
    catch as err
        key := HasProp(err, "MsgKey") ? err.MsgKey : ""
    T.Equal(key, "err.noUpdate", "설치 준비 실패에 화면이 옮길 오류 키가 없습니다")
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
; 5. 상태 기록은 UserSetting 밖에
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
; 6. HttpClient — 헤더를 다른 서버로 흘리지 않는 두 가지 장치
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
; 7. 계층 규칙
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

; ★ 설치 프로그램을 마법사 없이, 취소 없이 띄우고, 끝나면 앱을 다시 켜 달라고 한다 (1.4.0).
;   인자가 빠지면 마법사에서 [취소] 를 눌렀을 때 앱이 꺼진 채로 남는다.
CaseHandOffPassesSilentRelaunchArgs() {
    got := []
    mgr := UpdateManager({
        Settings: FakeSettings(Map("Channel", "GitHub")), CurrentVersion: "1.0.1",
        StatePath: T.TempDir() . "\UpdateState3.ini",
        Http: FakeHttp(), Hasher: FakeHasher(GoodSha),
        Verifier: FakeVerifier(), Launch: (path, args := "") => got.Push(path, args)
    })
    exe := T.TempDir() . "\handoff-setup.exe"
    FileAppend("fake", exe, "UTF-8-RAW")
    T.True(mgr.HandOffTo(exe), "넘기지 못했습니다")
    T.Equal(got.Length, 2, "설치 프로그램을 띄우지 않았습니다")
    T.Equal(got[1], exe)
    T.Equal(got[2], UpdateManager.InstallerArgs, "★ 설치 인자를 넘기지 않았습니다")
    for one in ["/SILENT", "/NOCANCEL", "/NORESTART", "/UPDATE=1"]
        T.True(InStr(got[2], one) > 0, "★ 설치 인자에 " . one . " 가 없습니다")
    T.Throws(() => mgr.HandOffTo(T.TempDir() . "\nope.exe"), "", "없는 파일을 넘겼습니다")
}
T.Case("★ 설치는 조용히, 취소 없이, 끝나면 다시 켠다", "F-214", CaseHandOffPassesSilentRelaunchArgs)

; ★ 앱 안 업데이트는 지금 설치된 폴더를 /DIR 로 넘긴다 - 제거 기록이 사라져도 엉뚱한 폴더에 새로
;   깔려 설정(UserSetting)을 못 찾는 일이 없게. 소스로 돌릴 때(시험 포함)는 넘기지 않는다.
CaseInstallerArgsKeepInstallFolder() {
    T.Equal(UpdateManager.InstallerArgsFor(""), UpdateManager.InstallerArgs, "폴더가 없는데 /DIR 을 붙였습니다")
    got := UpdateManager.InstallerArgsFor("D:\Apps\Outlook Template\")
    T.True(InStr(got, UpdateManager.InstallerArgs) = 1, "기본 인자가 빠졌습니다")
    T.True(InStr(got, '/DIR="D:\Apps\Outlook Template"') > 0, "★ 설치 폴더를 넘기지 않았습니다 (공백 · 끝의 \ 처리): " . got)
    T.Equal(UpdateManager.InstallerArgsFor('C:\bad"dir'), UpdateManager.InstallerArgs, "따옴표가 든 경로를 그대로 넘겼습니다")
    T.Equal(UpdateManager.InstalledAppDir(), "", "소스 실행에서 저장소 폴더를 설치 폴더로 넘깁니다")
    ; 설치 폴더 = 제거 프로그램이 옆에 있는 폴더만. 복사본(내려받기 폴더 등)은 넘기지 않는다
    inst := T.TempDir(), copy := T.TempDir()
    FileAppend("x", inst . "\unins000.exe", "UTF-8-RAW")
    T.Equal(UpdateManager.InstalledAppDir(inst, true, "OutlookTemplate.exe", false), inst, "★ 제거 기록이 없을 때 설치 폴더를 알아보지 못했습니다")
    T.Equal(UpdateManager.InstalledAppDir(copy, true, "OutlookTemplate.exe", false), "", "★ 복사본 자리를 설치 폴더로 넘깁니다 (거기에 새로 설치됩니다)")
    T.Equal(UpdateManager.InstalledAppDir(inst, false, "OutlookTemplate.exe", false), "", "소스 실행인데 넘겼습니다")
    ; 제거 기록이 있으면 넘기지 않는다 - 설치 프로그램이 그 폴더를 쓴다 (다른 앱 폴더의 복사본이 이기지 않게)
    T.Equal(UpdateManager.InstalledAppDir(inst, true, "OutlookTemplate.exe", true), "", "★ 제거 기록이 있는데 /DIR 을 넘깁니다")
    T.Equal(UpdateManager.InstalledAppDir(inst, true, "Other.exe", false), "", "우리 exe 가 아닌데 넘깁니다")
    ; 제거 기록 판단은 Inno 가 읽는 값(Inno Setup: App Path)으로 한다 - 키만 남고 값이 빠진 경우도 "없음"
    src := FileRead(A_ScriptDir . "\..\src\app\UpdateManager.ahk", "UTF-8")
    T.True(InStr(src, 'RegRead(UpdateManager.UninstallKey, "Inno Setup: App Path")') > 0
        , "★ 제거 기록을 Inno 가 쓰는 값이 아닌 것으로 판단합니다")
    T.True(InStr(src, "this._appDirGiven ? this._appDir : UpdateManager.InstalledAppDir()") > 0
        , "★ 설치 폴더를 넘기는 순간이 아니라 미리 정해 둡니다 (켠 뒤 기록이 바뀌면 틀린다)")
    iss := FileRead(A_ScriptDir . "\..\installer\setup.iss", "UTF-8")
    T.True(InStr(UpdateManager.UninstallKey, "{20A6D8AC-9FED-4282-9292-31F27A293EAE}_is1")
        && InStr(iss, "AppId={{20A6D8AC-9FED-4282-9292-31F27A293EAE}"), "★ 제거 기록 키가 setup.iss 의 AppId 와 다릅니다")
    ; ★ HandOffTo 가 실제로 그 폴더를 설치 프로그램에 넘긴다 (인자 만들기만 보면 고정 인자로 돌아가도 통과했다)
    got := []
    mgr := UpdateManager({ Settings: FakeSettings(Map("Channel", "GitHub")), CurrentVersion: "1.0.1",
        StatePath: T.TempDir() . "\UpdateState-dir.ini", Http: FakeHttp(), Hasher: FakeHasher(GoodSha),
        Verifier: FakeVerifier(), Launch: (path, args := "") => got.Push(path, args), AppDir: "D:\Apps\Outlook Template" })
    exe := T.TempDir() . "\handoff-dir-setup.exe"
    FileAppend("fake", exe, "UTF-8-RAW")
    mgr.HandOffTo(exe)
    T.True(got.Length = 2 && InStr(got[2], '/DIR="D:\Apps\Outlook Template"'), "★ 설치 폴더가 설치 프로그램에 가지 않았습니다")
    ; 설치 스크립트: 앱 안 업데이트는 처음 설치처럼 보여도 자동 실행을 지금 상태대로 둔다
    iss := FileRead(A_ScriptDir . "\..\installer\setup.iss", "UTF-8")
    T.True(InStr(iss, "if StartupStateKnown and (WasInstalled or IsInAppUpdate) then") > 0
        , "★ 앱 안 업데이트가 꺼 둔 자동 실행을 다시 켤 수 있습니다")
}
T.Case("★ 앱 안 업데이트는 설치 폴더 · 자동 실행을 지금 그대로 둔다", "F-214", CaseInstallerArgsKeepInstallFolder)

ExitApp T.Summary()
