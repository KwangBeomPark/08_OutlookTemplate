#Requires AutoHotkey v2.0

; ==============================================================================
; test_updateplan.ahk - domain/UpdatePlan.ahk + domain/ReleaseJson.ahk 검증
;
; 업데이트에서 틀릴 수 있는 자리는 대부분 **판단**이다. 그 판단이 전부 L1 에 있으므로
; 네트워크도 토큰도 없이 문자열만으로 검증한다.
;
; ★ 여기 들어가는 문자열은 전부 "네트워크에서 왔다고 가정한" 것이다.
;   그래서 좋은 입력보다 **나쁜 입력**을 더 많이 넣는다 - 서명되지 않은 빌드,
;   다른 프로그램의 매니페스트, 자산이 둘인 릴리즈, 범위를 벗어난 크기.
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

T.Init("UpdatePlan")

; ------------------------------------------------------------------------------
; 도우미: 매니페스트와 릴리즈 응답 만들기
; ------------------------------------------------------------------------------

Manifest(opts := "") {
    app := (IsObject(opts) && opts.HasProp("App")) ? opts.App : "OutlookTemplate"
    ver := (IsObject(opts) && opts.HasProp("Version")) ? opts.Version : "1.0.2"
    signed := (IsObject(opts) && opts.HasProp("Signed")) ? opts.Signed : "true"
    name := (IsObject(opts) && opts.HasProp("Name"))
        ? opts.Name : ("App08_OutlookTemplate-Setup_v" . ver . ".exe")
    sha := (IsObject(opts) && opts.HasProp("Sha"))
        ? opts.Sha : "aa11bb22cc33dd44ee55ff66007788990011223344556677889900aabbccddee"
    bytes := (IsObject(opts) && opts.HasProp("Bytes")) ? opts.Bytes : "1234567"
    extra := (IsObject(opts) && opts.HasProp("Extra")) ? opts.Extra : ""

    return '{"schemaVersion":2,"application":"' . app . '","version":"' . ver . '"'
        . ',"signed":' . signed . ',"artifacts":[{"name":"' . name . '"'
        . ',"bytes":' . bytes . ',"sha256":"' . sha . '"}' . extra . ']}'
}

Release(opts := "") {
    tag := (IsObject(opts) && opts.HasProp("Tag")) ? opts.Tag : "v1.0.2"
    assets := (IsObject(opts) && opts.HasProp("Assets")) ? opts.Assets
        : '[{"id":11,"name":"build-manifest.json","size":900}'
        . ',{"id":12,"name":"App08_OutlookTemplate-Setup_v1.0.2.exe","size":1234567}'
        . ',{"id":13,"name":"SHA256SUMS.txt","size":90}]'
    return '{"tag_name":"' . tag . '","assets":' . assets . '}'
}

; ------------------------------------------------------------------------------
; 1. 버전
; ------------------------------------------------------------------------------

CaseNormalizeVersion() {
    T.Equal(UpdatePlan.NormalizeVersion("1.0.1"), "1.0.1")
    T.Equal(UpdatePlan.NormalizeVersion("v1.0.1"), "1.0.1")
    T.Equal(UpdatePlan.NormalizeVersion("  v2.10.3  "), "2.10.3")
}
T.Case("버전 표기를 받아들인다", "F-190", CaseNormalizeVersion)

; ★ 태그는 네트워크에서 온 문자열이고, 나중에 URL 과 파일 이름에 섞인다.
;   x.y.z 가 아닌 것은 전부 거부한다.
CaseRejectsUnsafeVersions() {
    ; ★ 루프 변수는 화살표 함수로 넘어가지 않는다 (TestHarness.Throws 주석).
    ;   복사하지 않으면 검증이 아니라 "변수를 못 읽어서" 통과한다.
    for bad in ["", "latest", "1.0", "1.0.1.2", "v1.0.1-beta", "../1.0.1"
        , "1.0.1/..", "1.0.1 && dir", "1.0.1`n2.0.0"] {
        one := bad
        T.Throws(() => UpdatePlan.NormalizeVersion(one), "지원하지 않는 버전"
            , "위험한 버전 표기를 통과시켰습니다: [" . one . "]")
    }
    T.False(UpdatePlan.IsVersion("latest"))
    T.True(UpdatePlan.IsVersion("v0.9.12"))
}
T.Case("★ 이상한 버전 표기를 전부 거부한다", "F-190", CaseRejectsUnsafeVersions)

; ★ 설치본이 자기 버전을 아는 **유일한** 길이다 (VERSION 파일은 설치되지 않는다).
;   여기서 "" 가 나오면 앱은 "1.0.0" 으로 떨어지고, 갱신 판단이 전부 틀어진다.
CaseVersionFromFileVersion() {
    ; Ahk2Exe 가 박는 네 자리
    T.Equal(UpdatePlan.VersionFromFileVersion("1.2.0.0"), "1.2.0")
    T.Equal(UpdatePlan.VersionFromFileVersion("0.5.15.0"), "0.5.15")
    T.Equal(UpdatePlan.VersionFromFileVersion("  1.10.3.0  "), "1.10.3")
    ; 네 번째 자리가 0 이 아니어도 버린다
    T.Equal(UpdatePlan.VersionFromFileVersion("1.2.0.7"), "1.2.0")
    ; 이미 세 자리면 그대로
    T.Equal(UpdatePlan.VersionFromFileVersion("1.2.0"), "1.2.0")

    ; 돌려준 것은 반드시 뒤쪽(Classify · NormalizeVersion)이 받는 모양이어야 한다
    T.True(UpdatePlan.IsVersion(UpdatePlan.VersionFromFileVersion("1.2.0.0")))

    ; ★ 못 읽으면 던지지 않고 "" 다. 시작 중이라 던지면 앱이 못 뜬다
    for bad in ["", "1.2", "v1.2.0.0", "1.2.0.0.0", "abc", "1.2.0-beta.0"] {
        one := bad
        T.Equal(UpdatePlan.VersionFromFileVersion(one), ""
            , "버전이 아닌 것을 버전으로 읽었습니다: [" . one . "]")
    }
}
T.Case("★ exe 의 네 자리 파일 버전을 x.y.z 로 읽는다", "F-190", CaseVersionFromFileVersion)

CaseClassify() {
    T.Equal(UpdatePlan.Classify("1.0.2", "1.0.1"), "available")
    T.Equal(UpdatePlan.Classify("1.0.1", "1.0.1"), "up_to_date")
    T.Equal(UpdatePlan.Classify("1.0.0", "1.0.1"), "local_newer")
    ; 자리수 비교가 문자열 비교로 새면 1.0.10 < 1.0.9 가 된다
    T.Equal(UpdatePlan.Classify("1.0.10", "1.0.9"), "available")
    T.Equal(UpdatePlan.Classify("1.2.0", "1.10.0"), "local_newer")
}
T.Case("버전 비교가 숫자로 된다", "F-190", CaseClassify)

; ------------------------------------------------------------------------------
; 2. 채널
; ------------------------------------------------------------------------------

CaseChannels() {
    T.True(UpdatePlan.IsChannel("Off"))
    T.True(UpdatePlan.IsChannel("github"), "대소문자를 가립니다")
    ; ★ 옛 이름은 별칭으로 받는다 (1.4.0 에서 GitHubPrivate -> GitHub)
    T.True(UpdatePlan.IsChannel("githubprivate"), "옛 채널 이름을 모릅니다")
    T.Equal(UpdatePlan.NormalizeChannel("GitHubPrivate"), "GitHub"
        , "★ 옛 이름이 새 이름으로 바뀌지 않았습니다. 업데이트를 받던 PC 가 Off 가 됩니다")
    T.Equal(UpdatePlan.NormalizeChannel("github"), "GitHub")
    T.False(UpdatePlan.IsChannel("Anything"))
    ; 1.4.1: 채널은 Off 와 GitHub 둘뿐이다 (자동 확인 끔 / 켬)
    T.Equal(UpdatePlan.Channels.Length, 2, "지운 채널이 남아 있습니다")
}
T.Case("채널 이름을 안다", "F-191", CaseChannels)

; ★ 모르는 값은 Off 다. "아마 이거겠지" 로 고르면 설정 오타 하나가
;   의도하지 않은 곳에서 내려받게 만든다.
CaseUnknownChannelIsOff() {
    T.Equal(UpdatePlan.NormalizeChannel("뭔가이상한값"), "Off")
    T.Equal(UpdatePlan.NormalizeChannel(""), "Off")
}
T.Case("★ 모르는 채널은 Off 로 떨어진다", "F-191", CaseUnknownChannelIsOff)

; ★ 1.4.1 에서 지운 사내 공유 폴더 채널(LocalShare)은 Off 로 읽는다. 가져올 곳이
;   없어졌는데 켜진 척하면 안 된다. 별칭이므로 경고 없이 받는다.
CaseRemovedShareChannelIsOff() {
    T.Equal(UpdatePlan.NormalizeChannel("LocalShare"), "Off", "★ 지운 채널이 켜진 것으로 읽힙니다")
    T.Equal(UpdatePlan.NormalizeChannel("localshare"), "Off")
    T.True(UpdatePlan.IsChannel("LocalShare"), "옛 값을 모르는 값으로 다룹니다 (경고가 뜹니다)")
}
T.Case("★ 지운 LocalShare 채널은 Off 로 읽는다", "F-191", CaseRemovedShareChannelIsOff)

; 자동 확인 간격은 설정이 아니라 고정값이다 (1.4.1). 인증 없는 확인의 횟수 제한
; (IP 당 시간당 60회)에 닿지 않을 만큼 길어야 한다.
CaseCheckIntervalIsFixed() {
    T.Equal(UpdatePlan.CheckIntervalHours, 24)
    T.False(UpdatePlan.ShouldCheck("20261113090000", "20261113180000", UpdatePlan.CheckIntervalHours)
        , "하루가 안 지났는데 확인합니다")
    T.True(UpdatePlan.ShouldCheck("20261112090000", "20261113090000", UpdatePlan.CheckIntervalHours))
}
T.Case("자동 확인 간격은 24시간 고정이다", "F-191", CaseCheckIntervalIsFixed)

CaseRepositoryShape() {
    got := UpdatePlan.ValidateRepository("KwangBeomPark/08_OutlookTemplate")
    T.Equal(got.Owner, "KwangBeomPark")
    T.Equal(got.Name, "08_OutlookTemplate")
    for bad in ["", "noslash", "a/b/c", "/name", "owner/", "own er/name"
        , "owner/na me", "owner/../name", "owner/name?x=1"] {
        one := bad
        T.Throws(() => UpdatePlan.ValidateRepository(one), "소유자/이름"
            , "이상한 저장소 이름을 통과시켰습니다: [" . one . "]")
    }
}
T.Case("저장소 이름 모양을 본다", "F-191", CaseRepositoryShape)

; ------------------------------------------------------------------------------
; 3. 언제 확인하는가
; ------------------------------------------------------------------------------

CaseShouldCheck() {
    T.False(UpdatePlan.ShouldCheck("20261108120000", "20261108130000", 24)
        , "한 시간 만에 또 확인합니다")
    T.True(UpdatePlan.ShouldCheck("20261107120000", "20261108130000", 24)
        , "하루가 지났는데 확인하지 않습니다")
    T.True(UpdatePlan.ShouldCheck("", "20261108130000", 24), "기록이 없으면 확인해야 합니다")
    T.True(UpdatePlan.ShouldCheck("망가진값", "20261108130000", 24)
        , "기록이 깨졌는데 영영 확인하지 않습니다")
    T.True(UpdatePlan.ShouldCheck("20261108120000", "20261108130000", 0)
        , "간격 0 은 열 때마다 확인입니다")
}
T.Case("확인 간격을 지킨다", "F-192", CaseShouldCheck)

; 시계를 되돌린 PC 에서 영영 확인하지 않게 되면 안 된다
CaseClockWentBackwards() {
    T.True(UpdatePlan.ShouldCheck("20271108120000", "20261108130000", 24)
        , "★ 마지막 확인이 미래면 영영 확인하지 않습니다")
}
T.Case("★ 시계가 거꾸로 가도 멈추지 않는다", "F-192", CaseClockWentBackwards)

; ------------------------------------------------------------------------------
; 4. 릴리즈 응답
; ------------------------------------------------------------------------------

CaseParseRelease() {
    rel := UpdatePlan.ParseRelease(Release())
    T.Equal(rel.Version, "1.0.2")
    T.Equal(rel.Assets.Length, 3)
    manifest := UpdatePlan.FindAsset(rel.Assets, "build-manifest.json")
    T.Equal(manifest.Id, 11)
    installer := UpdatePlan.FindInstallerAsset(rel.Assets, "1.0.2")
    T.Equal(installer.Id, 12)
}
T.Case("릴리즈에서 자산 번호를 꺼낸다", "F-193", CaseParseRelease)

; 비공개 저장소는 자산 **번호**로 받는다. 이름만 있고 번호가 없으면 못 받는다.
CaseAssetNeedsId() {
    bad := Release({ Assets: '[{"name":"build-manifest.json"}]' })
    T.Throws(() => UpdatePlan.ParseRelease(bad), "", "번호 없는 자산을 통과시켰습니다")
}
T.Case("자산에 번호가 없으면 거부한다", "F-193", CaseAssetNeedsId)

CaseDuplicateAssetRejected() {
    bad := Release({ Assets: '[{"id":1,"name":"a.exe"},{"id":2,"name":"a.exe"}]' })
    T.Throws(() => UpdatePlan.ParseRelease(bad), "", "같은 이름의 자산 둘을 통과시켰습니다")
}
T.Case("같은 이름의 자산이 둘이면 거부한다", "F-193", CaseDuplicateAssetRejected)

CaseMissingAsset() {
    rel := UpdatePlan.ParseRelease(Release({ Assets: '[{"id":1,"name":"other.txt"}]' }))
    T.Throws(() => UpdatePlan.FindAsset(rel.Assets, "build-manifest.json"), "")
    T.Throws(() => UpdatePlan.FindInstallerAsset(rel.Assets, "1.0.2"), "승인된 설치 파일")
}
T.Case("없는 자산을 달라고 하면 던진다", "F-193", CaseMissingAsset)

; 이름이 대소문자만 다른 자산을 우리 설치 파일로 받아들이면 안 된다
CaseAssetNameIsCaseSensitive() {
    rel := UpdatePlan.ParseRelease(Release({
        Assets: '[{"id":9,"name":"app08_outlooktemplate-setup_v1.0.2.exe"}]' }))
    T.Throws(() => UpdatePlan.FindInstallerAsset(rel.Assets, "1.0.2"), ""
        , "★ 대소문자만 다른 이름을 우리 설치 파일로 받았습니다")
}
T.Case("★ 자산 이름은 대소문자까지 같아야 한다", "F-193", CaseAssetNameIsCaseSensitive)

; ------------------------------------------------------------------------------
; 5. build-manifest.json
; ------------------------------------------------------------------------------

CaseParseManifest() {
    m := UpdatePlan.ParseManifest(Manifest(), "1.0.2")
    T.Equal(m.Version, "1.0.2")
    T.Equal(m.AssetName, "App08_OutlookTemplate-Setup_v1.0.2.exe")
    T.Equal(m.Size, 1234567)
    T.Equal(StrLen(m.Sha256), 64)
    T.Equal(m.Sha256, StrUpper(m.Sha256), "해시를 대문자로 통일하지 않았습니다")
}
T.Case("매니페스트에서 설치 파일을 고른다", "F-194", CaseParseManifest)

; 기대 버전 없이도 읽는다 (매니페스트가 말하는 버전을 쓴다)
CaseManifestWithoutExpectedVersion() {
    m := UpdatePlan.ParseManifest(Manifest({ Version: "2.3.4" }))
    T.Equal(m.Version, "2.3.4")
}
T.Case("기대 버전 없이도 읽는다", "F-194", CaseManifestWithoutExpectedVersion)

; ★ 서명되지 않은 빌드를 자동으로 설치하지 않는다. 개발 중 빌드가 실수로
;   올라가도 여기서 막힌다.
CaseUnsignedManifestRejected() {
    T.Throws(() => UpdatePlan.ParseManifest(Manifest({ Signed: "false" }), "1.0.2")
        , "서명되지 않은", "★ 서명되지 않은 릴리즈를 통과시켰습니다")
}
T.Case("★ 서명되지 않은 릴리즈는 설치하지 않는다", "F-194", CaseUnsignedManifestRejected)

; ★ 다른 앱의 매니페스트를 우리 것으로 읽으면 다른 프로그램을 설치하게 된다
CaseOtherApplicationRejected() {
    T.Throws(() => UpdatePlan.ParseManifest(Manifest({ App: "SwiftDeck" }), "1.0.2")
        , "다른 프로그램", "★ 다른 앱의 매니페스트를 받았습니다")
}
T.Case("★ 다른 프로그램의 매니페스트를 거부한다", "F-194", CaseOtherApplicationRejected)

; 태그와 매니페스트가 다르면 둘 중 하나가 거짓이다. 고르지 않고 거부한다.
CaseVersionMismatchRejected() {
    T.Throws(() => UpdatePlan.ParseManifest(Manifest({ Version: "9.9.9" }), "1.0.2")
        , "다릅니다", "태그와 매니페스트 버전이 달라도 통과했습니다")
}
T.Case("★ 태그와 매니페스트 버전이 다르면 거부한다", "F-194", CaseVersionMismatchRejected)

CaseNoApprovedArtifact() {
    T.Throws(() => UpdatePlan.ParseManifest(Manifest({ Name: "something-else.exe" }), "1.0.2")
        , "승인된 설치 파일", "승인되지 않은 자산 이름을 받았습니다")
}
T.Case("승인된 이름이 아니면 거부한다", "F-194", CaseNoApprovedArtifact)

; 두 표기(하이픈/밑줄)가 다 들어 있으면 어느 것이 진짜인지 알 수 없다
CaseAmbiguousInstallerRejected() {
    extra := ',{"name":"App08_OutlookTemplate_Setup_v1.0.2.exe","bytes":1234567'
        . ',"sha256":"bb11bb22cc33dd44ee55ff66007788990011223344556677889900aabbccddee"}'
    T.Throws(() => UpdatePlan.ParseManifest(Manifest({ Extra: extra }), "1.0.2")
        , "둘", "★ 설치 파일 후보가 둘인데 하나를 골랐습니다")
}
T.Case("★ 설치 파일 후보가 둘이면 거부한다", "F-194", CaseAmbiguousInstallerRejected)

CaseBadHashRejected() {
    for bad in ["", "zz11bb22cc33dd44ee55ff66007788990011223344556677889900aabbccddee"
        , "aa11bb22"] {
        one := bad
        T.Throws(() => UpdatePlan.ParseManifest(Manifest({ Sha: one }), "1.0.2"), "SHA-256"
            , "이상한 해시를 통과시켰습니다: [" . one . "]")
    }
}
T.Case("해시 모양이 틀리면 거부한다", "F-194", CaseBadHashRejected)

CaseSizeBounds() {
    T.Throws(() => UpdatePlan.ParseManifest(Manifest({ Bytes: "0" }), "1.0.2"), "크기")
    T.Throws(() => UpdatePlan.ParseManifest(Manifest({ Bytes: "900000000" }), "1.0.2"), "크기")
    T.NoThrow(() => UpdatePlan.ParseManifest(Manifest({ Bytes: "500000" }), "1.0.2"))
}
T.Case("설치 파일 크기 범위를 본다", "F-194", CaseSizeBounds)

CaseMalformedJsonRejected() {
    for bad in ["", "{", "not json", '{"application":"OutlookTemplate"'] {
        one := bad
        T.Throws(() => UpdatePlan.ParseManifest(one, "1.0.2"), ""
            , "깨진 JSON 을 통과시켰습니다: [" . one . "]")
    }
}
T.Case("깨진 JSON 을 거부한다", "F-194", CaseMalformedJsonRejected)

; ------------------------------------------------------------------------------
; 6. JSON 읽기 자체의 방어 (네트워크에서 온 바이트다)
; ------------------------------------------------------------------------------

CaseJsonGuards() {
    deep := ""
    loop 40
        deep .= "["
    loop 40
        deep .= "]"
    T.Throws(() => ReleaseJson.Parse(deep), "", "★ 깊은 중첩을 그대로 읽었습니다")
    T.Throws(() => ReleaseJson.Parse('{"a":1,"a":2}'), "", "중복 키를 읽었습니다")
    T.Throws(() => ReleaseJson.Parse('{"a":1} trailing'), "", "뒤에 붙은 쓰레기를 넘겼습니다")
}
T.Case("★ JSON 읽기가 폭탄 입력을 막는다", "F-195", CaseJsonGuards)

; ------------------------------------------------------------------------------
; 7. 사람 말로 보여주기
; ------------------------------------------------------------------------------

CaseStatusText() {
    T.Contains(UpdatePlan.StatusText({ Status: "available", LatestVersion: "1.0.2" }, Lang("ko")), "1.0.2")
    T.Contains(UpdatePlan.StatusText({ Status: "off" }, Lang("ko")), "꺼져")
    T.Contains(UpdatePlan.StatusText({ Status: "error", ErrorMessage: "연결 안 됨" }, Lang("ko")), "연결 안 됨")
    T.Contains(UpdatePlan.StatusText("", Lang("ko")), "아직")
}
T.Case("상태를 사람 말로 보여준다", "F-196", CaseStatusText)

CaseNeedsAttention() {
    T.True(UpdatePlan.NeedsAttention({ Status: "available" }))
    T.False(UpdatePlan.NeedsAttention({ Status: "auth" }), "지운 상태(토큰 권한)로 트레이를 어지럽힙니다")
    T.False(UpdatePlan.NeedsAttention({ Status: "up_to_date" }))
    T.False(UpdatePlan.NeedsAttention({ Status: "error" }), "네트워크 오류로 트레이를 어지럽힙니다")
    T.False(UpdatePlan.NeedsAttention(""))
}
T.Case("사람이 할 일이 있을 때만 표시한다", "F-196", CaseNeedsAttention)

; ------------------------------------------------------------------------------
; 8. 계층 규칙
; ------------------------------------------------------------------------------

CaseLayerRules() {
    for rel in ["domain\UpdatePlan.ahk", "domain\ReleaseJson.ahk"] {
        src := FileRead(A_ScriptDir . "\..\src\" . rel, "UTF-8")
        T.False(RegExMatch(src, "im)^\s*#Include") > 0, "L1 에 #Include 가 있습니다: " . rel)
        T.False(RegExMatch(src, "im)^\s*global\s") > 0, "L1 에 전역 변수가 있습니다: " . rel)
        for forbidden in ["FileRead", "FileAppend", "MsgBox", "Gui(", "Run(", "WinHttp"
            , "DllCall", "IniRead", "IniWrite"] {
            T.False(InStr(src, forbidden) > 0,
                "L1 이 " . forbidden . " 을 씁니다 (" . rel . ")")
        }
    }
}
T.Case("★ 업데이트 판단 계층은 I/O 를 하지 않는다", "F-197", CaseLayerRules)


; ------------------------------------------------------------------------------
; ReleasesUrl - 트레이의 [깃허브에서 새 버전 보기] 가 여는 주소 (F-203)
;
; ★ 설정에서 온 글자가 모양 검사도 없이 Run 으로 가면 안 된다. 여기를 통과한 것만
;   https://github.com/<소유자>/<이름>/releases 가 된다.
; ------------------------------------------------------------------------------

CaseReleasesUrlBuilds() {
    T.Equal(UpdatePlan.ReleasesUrl("owner/repo"),
        "https://github.com/owner/repo/releases")
    T.Equal(UpdatePlan.ReleasesUrl("  owner/repo  "),
        "https://github.com/owner/repo/releases", "앞뒤 공백을 다듬지 않았습니다")
}
T.Case("소유자/이름으로 릴리즈 주소를 만든다", "F-203", CaseReleasesUrlBuilds)

CaseReleasesUrlRefusesJunk() {
    ; ★ 모양이 틀리면 빈 주소다. 던지지 않는다 - 트레이 항목이 죽으면 안 된다.
    for one in ["", "   ", "owner", "owner/repo/extra", "../../etc/passwd"
        , "https://evil.example/x", "owner repo", "owner/re po"] {
        bad := one
        T.Equal(UpdatePlan.ReleasesUrl(bad), "",
            "★ 모양이 틀린 저장소로 주소를 만들었습니다: [" . bad . "]")
    }
}
T.Case("★ 모양이 틀린 저장소는 빈 주소를 준다", "F-203", CaseReleasesUrlRefusesJunk)

CaseReleasesUrlIsAlwaysGithubHttps() {
    ; 어떤 입력이 통과하든 호스트와 스킴은 고정이다
    got := UpdatePlan.ReleasesUrl("a-b/c.d_e")
    T.True(InStr(got, "https://github.com/") = 1,
        "★ github.com 이 아닌 곳을 가리킵니다: " . got)
    T.True(InStr(got, "/releases") > 0, "릴리즈 페이지가 아닙니다: " . got)
}
T.Case("★ 주소의 호스트와 스킴은 고정이다", "F-203", CaseReleasesUrlIsAlwaysGithubHttps)

; 트레이 글자 (1.4.0). 할 일이 있을 때만 말이 달라지고, 모르는 것은 말하지 않는다.
CaseTrayLabel() {
    T.Contains(UpdatePlan.TrayLabel({ Status: "available", LatestVersion: "1.4.1" }, Lang("ko")), "v1.4.1"
        , "새 버전이 있는데 트레이가 말하지 않습니다")
    for quiet in ["unknown", "off", "up_to_date", "local_newer", "error", "auth"] {
        st := quiet
        T.Equal(UpdatePlan.TrayLabel({ Status: st }, Lang("ko")), UpdatePlan.DefaultTrayLabel(Lang("ko"))
            , "★ 할 일이 없는데 트레이 글자가 바뀝니다: " . st)
    }
    T.Equal(UpdatePlan.TrayLabel("", Lang("ko")), UpdatePlan.DefaultTrayLabel(Lang("ko")), "상태가 없으면 던지면 안 됩니다")
    T.Equal(UpdatePlan.TrayLabel({}, Lang("ko")), UpdatePlan.DefaultTrayLabel(Lang("ko")))
}
T.Case("트레이 글자는 할 일이 있을 때만 바뀐다", "F-203", CaseTrayLabel)

ExitApp T.Summary()
