#Requires AutoHotkey v2.0

; ==============================================================================
; test_entrypoint.ahk - 조립 루트(src/OutlookTemplate.ahk)의 배선 계약 검증
;
; 이 파일은 조립 루트를 #Include 하지 않는다. 포함하면 앱이 실제로 떠서
; 단축키와 트레이가 등록되고, 테스트가 사용자 화면을 건드린다.
; 대신 **소스를 읽어** 배선 규칙이 지켜졌는지 본다.
;
; 소스 검사는 약한 검증이다. 그래서 여기서는 "코드가 어떻게 생겼는지"가 아니라
; 깨지면 실제로 사고가 나는 것만 본다:
;
;   - 옛 엔진은 **없다**. 돌아갈 곳이 없으므로 대신 고칠 자리로 데려간다 (6단계).
;   - 설정 검증을 통과하기 전에는 단축키 주인을 만들지 않는다.
;   - 단축키와 트레이의 주인은 MenuPresenter 하나다.
;   - v0.5 이관은 시드 복사보다 **먼저** 돈다 (F-5).
;   - 자기검사는 실제 설정 폴더를 보지도 쓰지도 않는다.
;   - 조립 루트는 판단을 담지 않는다 (담으면 테스트가 닿지 못한다).
;
; 동작 자체는 tests/test_wiring.ahk 가 가짜 OS 로 검증한다.
; ==============================================================================

#Include TestHarness.ahk
#Include ..\src\domain\I18n.ahk
#Include ..\src\domain\StringsCore.ahk
#Include ..\src\domain\StringsSettings.ahk
#Include ..\src\domain\StringsPreview.ahk
#Include ..\src\domain\StringsRoot.ahk
#Include ..\src\domain\StringsWorkbook.ahk
#Include ..\src\domain\StringsData.ahk
#Include ..\src\domain\StringsDomain.ahk

T.Init("EntryPoint")

global RootPath := A_ScriptDir . "\..\src\OutlookTemplate.ahk"
; ★ 읽으면서 줄 끝을 하나로 맞춘다.
;
;   이 파일의 여러 검사가 "`n이름()`n" 처럼 **줄 경계**를 바늘로 삼는다.
;   그런데 작업 사본은 CRLF 로 놓여 있다(.gitattributes 는 LF 라고 적혀
;   있고 core.autocrlf 는 true 다 — 둘이 어긋나 있다). 그러면 바늘이
;   영원히 안 맞아 **생산 코드는 멀쩡한데 테스트가 실패한다.**
;   실제로 두 건(F-160 · F-214)이 그렇게 실패했다.
;
;   줄 끝은 원래 검사 대상이 아니다. 한 번 걷어내고 본다.
global RootSource := StrReplace(FileRead(RootPath, "UTF-8"), "`r`n", "`n")
global SrcDir := A_ScriptDir . "\..\src"

; 함수 하나의 본문만 떼어낸다 (여는 중괄호부터 짝이 맞는 곳까지, 중첩 깊이로 센다).
; ★ 정의만 찾는다. 같은 이름의 "호출"(줄 맨 앞의 StartEngine() 등)에 걸리면
;   엉뚱한 함수의 본문을 떼어와 테스트가 조용히 거짓말을 한다.
FuncBody(name) {
    pos := RegExMatch(RootSource, "m)^" . name . "\([^)\r\n]*\)\s*\{", &m)
    if (!pos)
        throw Error("조립 루트에 함수 정의가 없습니다: " . name)

    open := InStr(RootSource, "{", , pos)
    if (!open)
        throw Error("함수 본문을 찾을 수 없습니다: " . name)

    depth := 0
    i := open
    while (i <= StrLen(RootSource)) {
        ch := SubStr(RootSource, i, 1)
        if (ch = "{")
            depth += 1
        else if (ch = "}") {
            depth -= 1
            if (depth = 0)
                return SubStr(RootSource, open, i - open + 1)
        }
        i += 1
    }
    throw Error("함수의 끝을 찾을 수 없습니다: " . name)
}

; ==============================================================================
; 0. 도우미 자기 검사
;    FuncBody 가 호출 지점에 걸리면 아래 모든 검사가 엉뚱한 함수를 보면서
;    조용히 통과해버린다. 그러면 테스트가 있는데도 사고가 난다.
; ==============================================================================

CaseFuncBodyFindsDefinition() {
    ; StartEngine 은 정의(아래쪽)보다 호출(줄 맨 앞, 위쪽)이 먼저 나온다
    T.True(InStr(RootSource, "`nStartEngine()`n") > 0,
        "전제가 깨졌습니다. 줄 맨 앞의 StartEngine() 호출이 없습니다")

    body := FuncBody("StartEngine")
    T.Contains(body, "BuildEngine()",
        "FuncBody 가 호출 지점에 걸려 다른 함수의 본문을 떼어왔습니다")
    T.False(InStr(body, "ShellRunner(") > 0,
        "FuncBody 가 엉뚱한 함수(BuildEngine 등)의 본문을 떼어왔습니다")

    T.Throws(() => FuncBody("NoSuchFunctionHere"), "정의가 없습니다",
        "없는 함수를 조용히 통과시켰습니다")
}
T.Case("도우미: 호출이 아니라 정의를 찾는다", "F-160", CaseFuncBodyFindsDefinition)

; ==============================================================================
; 1. 스택이 조립 루트에 한 번씩만 포함되고, 계층 순서를 지키는가
; ==============================================================================

; 조립 루트의 #Include 목록이 **디스크에 있는 파일과 정확히 일치**해야 한다.
;
; ★ 전에는 28개 경로를 배열에 박아 두고 "각각 한 번 나오는가" 만 봤다. 그러면:
;
;   - 모듈을 새로 만들고 #Include 를 깜빡하면 **아무도 못 잡았다.** 박아 둔
;     목록에 없는 파일은 이 테스트에 보이지도 않는다. 이 저장소에서 그 실수를
;     잡는 장치는 하나도 없었다 (test_wiring 도, static-check 도, 자체 시험도).
;   - 정당하게 파일을 추가하면 배열을 고칠 때까지 실패했다. 배선은 멀쩡한데.
;   - 주석 처리한 `; #Include ...` 도 글자로는 들어 있으니 "포함됨" 으로 셌다.
;
; 그래서 목록을 사람이 관리하지 않는다. **양쪽을 다 디스크에서 읽어 비교한다.**
; 계층 이름 네 개만 적어 둔다 — 그것은 아키텍처의 계약이고(ARCHITECTURE §2.1),
; 파일 목록은 계약이 아니다.
CaseIncludesMatchDiskExactly() {
    layers := ["infra", "domain", "app", "ui"]

    ; 1) 조립 루트가 실제로 #Include 하는 것. 주석 줄은 세지 않는다.
    included := Map()
    dupes := []
    for line in StrSplit(RootSource, "`n") {
        if !RegExMatch(Trim(line, " `t`r"), "^#Include\s+(\S+)$", &m)
            continue
        rel := StrReplace(m[1], "/", "\")
        if included.Has(rel)
            dupes.Push(rel)
        included[rel] := true
    }
    T.Equal(dupes.Length, 0,
        "같은 파일을 두 번 #Include 합니다: " . (dupes.Length ? dupes[1] : ""))

    ; 2) 디스크에 있는 계층 파일. 경로를 잘라 쓰지 않고 폴더별로 훑는다 —
    ;    SrcDir 에 "..\" 가 들어 있어서 길이로 잘라내면 이름 앞이 밀린다
    ;    (AppPaths.CopyMissingFiles 가 바로 그 버그로 파일을 "sv" 로 복사했다).
    onDisk := Map()
    for layer in layers {
        loop files SrcDir . "\" . layer . "\*.ahk"
            onDisk[layer . "\" . A_LoopFileName] := true
    }
    T.True(onDisk.Count > 0, "계층 파일을 하나도 찾지 못했습니다")

    ; 3) src\ 아래의 폴더가 그 네 개뿐인지. 새 폴더가 생기면 위 훑기가
    ;    눈을 감으므로, 이 테스트가 조용히 헛돌지 않게 여기서 막는다.
    unknown := []
    loop files SrcDir . "\*", "D" {
        found := false
        for layer in layers {
            if (StrCompare(A_LoopFileName, layer, false) = 0)
                found := true
        }
        if !found
            unknown.Push(A_LoopFileName)
    }
    T.Equal(unknown.Length, 0,
        "★ src\ 에 계층이 아닌 폴더가 있습니다. 이 테스트가 그 안을 보지 못합니다: "
        . (unknown.Length ? unknown[1] : ""))

    ; 4) 양쪽이 같아야 한다
    missing := []
    for rel in onDisk {
        if !included.Has(rel)
            missing.Push(rel)
    }
    T.Equal(missing.Length, 0,
        "★ src\ 에 있는데 조립 루트가 #Include 하지 않는 파일이 있습니다: "
        . (missing.Length ? missing[1] : ""))

    extra := []
    for rel in included {
        if !onDisk.Has(rel)
            extra.Push(rel)
    }
    T.Equal(extra.Length, 0,
        "★ 없는 파일을 #Include 합니다: " . (extra.Length ? extra[1] : ""))

    ; src\ 바로 아래에는 조립 루트 하나만 남아야 한다. 나머지는 전부 계층 폴더 안이다.
    loose := []
    loop files SrcDir . "\*.ahk" {
        if (A_LoopFileName != "OutlookTemplate.ahk")
            loose.Push(A_LoopFileName)
    }
    T.Equal(loose.Length, 0,
        "src\ 바로 아래에 계층 밖 파일이 있습니다: " . (loose.Length ? loose[1] : ""))
}
T.Case("★ #Include 목록이 디스크와 정확히 일치한다", "F-160", CaseIncludesMatchDiskExactly)

CaseIncludeLayerOrder() {
    order := []
    for line in StrSplit(RootSource, "`n") {
        if RegExMatch(Trim(line), "^#Include\s+(infra|domain|app|ui)\\", &m)
            order.Push(m[1])
    }
    T.True(order.Length > 0, "계층별 #Include 를 찾지 못했습니다")
    ; 개수가 맞는지는 CaseIncludesMatchDiskExactly 가 디스크와 대조해 본다.

    rank := Map("infra", 1, "domain", 2, "app", 3, "ui", 4)
    prev := 0
    for layer in order {
        now := rank[layer]
        T.True(now >= prev,
            "#Include 가 계층 순서를 거슬러 올라갑니다 (L0 -> L1 -> L2 -> L3): " . layer)
        prev := now
    }
}
T.Case("#Include 는 L0 -> L1 -> L2 -> L3 순서다", "F-160", CaseIncludeLayerOrder)

; 조립 루트가 HtmlClipboard 를 ClipboardService 보다 먼저 포함해야 한다.
; 예전에는 Config.ahk 가 대신 끌어왔는데, 그 파일이 6단계에서 사라졌다.
CaseHtmlClipboardComesFirst() {
    iHtml := InStr(RootSource, "#Include infra\HtmlClipboard.ahk")
    iSvc := InStr(RootSource, "#Include infra\ClipboardService.ahk")
    T.True(iHtml > 0 && iSvc > iHtml,
        "★ ClipboardService 가 감싸는 HtmlClipboard 보다 먼저 포함됩니다")
}
T.Case("HtmlClipboard 가 ClipboardService 보다 먼저다", "F-160", CaseHtmlClipboardComesFirst)

; ==============================================================================
; 2. ★ 옛 엔진은 없다 (6단계)
; ==============================================================================

CaseLegacyFilesAreDeleted() {
    for rel in ["Config.ahk", "CsvReader.ahk", "AtomicSettings.ahk", "MenuBuilder.ahk"
        , "OutlookForwarder.ahk", "ActionDispatcher.ahk", "ManagerGui.ahk"] {
        T.True(FileExist(SrcDir . "\" . rel) = "",
            "옛 엔진 파일이 아직 있습니다: src\" . rel)
    }
    T.True(DirExist(SrcDir . "\legacy") = "",
        "src\legacy 가 아직 있습니다. v0.5 원본은 git 기록에 남아 있습니다")
}
T.Case("★ 옛 엔진 파일이 지워졌다", "F-178", CaseLegacyFilesAreDeleted)

CaseNoLegacyReferences() {
    for name in ["AppConfig", "MenuBuilder", "OutlookForwarder", "ActionDispatcher"
        , "ManagerGui", "CsvReader", "AtomicSettings"] {
        T.False(RegExMatch(RootSource, "m)^\s*#Include\s+.*" . name) > 0,
            "조립 루트가 지워진 파일을 포함합니다: " . name)
        T.False(RegExMatch(RootSource, "m)^[^;]*\b" . name . "\.") > 0,
            "조립 루트가 지워진 클래스를 부릅니다: " . name)
    }
}
T.Case("★ 조립 루트에 옛 엔진 호출이 남아 있지 않다", "F-178", CaseNoLegacyReferences)

; 엔진이 하나뿐이면 고를 것이 없다. 분기가 남아 있으면 읽는 사람이 헷갈린다.
CaseNoEngineSetting() {
    T.False(InStr(RootSource, 'Get("Engine")') > 0,
        "사라진 Engine 설정을 아직 읽습니다")
    T.False(InStr(RootSource, 'Set("Engine"') > 0,
        "사라진 Engine 설정을 아직 씁니다")
    T.False(RegExMatch(RootSource, "m)^ToggleEngine\(") > 0,
        "엔진 전환 함수가 아직 있습니다")
}
T.Case("★ Engine 설정과 전환 경로가 사라졌다", "F-178", CaseNoEngineSetting)

; ==============================================================================
; 3. ★ 실패해도 사용자를 막다른 길에 두지 않는다
;
;    6단계 이전에는 설정이 깨지면 옛 엔진으로 내려갔다. 이제 내려갈 곳이 없다.
;    그래서 (1) 무엇이 잘못됐는지 말하고 (2) 고칠 화면을 열어 주고
;    (3) 그 상태로 단축키를 등록하지 않는다.
; ==============================================================================

CaseStartupFailureDoesNotInstallHotkey() {
    body := FuncBody("StartEngine")
    iCatch := InStr(body, "catch")
    iInstall := InStr(body, "Presenter.Install()")
    T.True(iCatch > 0, "조립 실패를 잡지 않습니다")
    T.True(iInstall > iCatch, "실패 처리보다 단축키 등록이 먼저입니다")

    iReturn := InStr(body, "return", , iCatch)
    T.True(iReturn > iCatch && iReturn < iInstall,
        "★ 조립에 실패한 뒤에도 단축키 등록으로 흘러갑니다. 깨진 설정으로 키를 보내게 됩니다")
    T.Contains(body, "Engine := 0",
        "실패했을 때 Engine 을 되돌리지 않습니다. 반쯤 켜진 상태가 남습니다")
}
T.Case("★ 조립에 실패하면 단축키를 등록하지 않는다", "F-162", CaseStartupFailureDoesNotInstallHotkey)

CaseStartupFailureOffersRepair() {
    body := FuncBody("ShowStartupFailure")
    T.Contains(body, "SettingsWindow(",
        "★ 고칠 화면을 열어 주지 않습니다. 되돌아갈 옛 엔진이 이제 없습니다")
    T.Contains(body, "AppDataDir",
        "설정 폴더가 어디인지 말해 주지 않습니다. 손으로 고칠 길까지 막힙니다")
    ; ★ .bak1~5 는 1.1.6 에서 없어졌다. 되돌리는 길은 이제
    ;   presets\_snapshots 의 날짜 폴더다. 길을 **안내하는지**를 보는 만큼
    ;   여기에 주소가 주송하다.
    ;   글자는 StringsRoot 표(root.startFolderHint)에 있고, 함수는 그 키를 부른다.
    T.Contains(body, "root.startFolderHint",
        "이전 설정으로 되돌리는 길을 알려주지 않습니다")
    table := StrReplace(FileRead(SrcDir . "\domain\StringsRoot.ahk", "UTF-8"), "`r`n", "`n")
    T.Contains(table, "_snapshots",
        "이전 설정으로 되돌리는 길을 알려주지 않습니다")
    T.Contains(table, "README",
        "어떻게 되돌리는지 찾을 자리를 알려주지 않습니다")
}
T.Case("★ 실패하면 고칠 화면과 폴더를 알려준다", "F-162", CaseStartupFailureOffersRepair)

; 단축키가 하나도 등록되지 않으면 AHK 는 스크립트를 그냥 끝낸다.
; 그러면 트레이도 설정 화면도 같이 사라져서 고칠 방법이 없어진다.
CaseStaysAliveWithoutHotkey() {
    T.Contains(RootSource, "Persistent(true)",
        "★ 단축키 등록에 실패하면 앱이 조용히 종료됩니다")
}
T.Case("★ 단축키가 없어도 앱이 살아 있다", "F-162", CaseStaysAliveWithoutHotkey)

CaseBuildValidatesBeforeHotkeyOwner() {
    body := FuncBody("BuildEngine")
    ; (P2 부터 Validate(AppLang) - 화면 언어를 넘긴다. 인자가 있든 없든 검증 호출이면 된다)
    T.True(RegExMatch(body, "\.Validate\(") > 0,
        "검증 없이 엔진을 켭니다. 깨진 설정으로 Outlook 에 키를 보낼 수 있습니다")

    iValidate := RegExMatch(body, "\.Validate\(")
    iPresenter := InStr(body, "MenuPresenter(")
    T.True(iValidate > 0 && iPresenter > iValidate,
        "★ 설정 검증보다 단축키 주인(MenuPresenter)을 먼저 만듭니다")
}
T.Case("★ 설정 검증을 통과해야 엔진을 켠다", "F-162", CaseBuildValidatesBeforeHotkeyOwner)

CaseBuildDoesNotInstall() {
    body := FuncBody("BuildEngine")
    T.False(InStr(body, ".Install()") > 0,
        "BuildEngine 이 단축키를 등록합니다. 등록은 StartEngine 한 곳이어야 합니다")
}
T.Case("조립과 등록을 분리한다", "F-162", CaseBuildDoesNotInstall)

; ==============================================================================
; 4. ★ 단축키와 트레이의 주인은 MenuPresenter 하나다
; ==============================================================================

CasePresenterOwnsTray() {
    T.False(InStr(RootSource, "A_TrayMenu") > 0,
        "★ 조립 루트가 트레이를 직접 만듭니다. 주인은 MenuPresenter 하나여야 합니다")
    body := FuncBody("StartEngine")
    T.Contains(body, "Presenter.Install()",
        "프레젠터에게 트레이와 단축키를 넘기지 않습니다")
}
T.Case("★ 트레이의 주인은 프레젠터 하나다", "F-163", CasePresenterOwnsTray)

CaseRootDefinesNoHotkeys() {
    for line in StrSplit(RootSource, "`n") {
        t := Trim(line)
        if (SubStr(t, 1, 1) = ";")
            continue
        if RegExMatch(t, "^[\+\^!#<>*~$]*[A-Za-z0-9]::")
            throw Error("★ 조립 루트가 단축키를 직접 정의합니다: " . t)
    }
}
T.Case("★ 조립 루트는 단축키를 정의하지 않는다", "F-163", CaseRootDefinesNoHotkeys)

; 트레이에서 쓰는 콜백이 전부 배선돼 있는가.
; 1.0 재작성에서 기능이 조용히 빠진 전례가 있어서(CHANGELOG),
; 옛 트레이에 있던 것이 이사 중에 사라지지 않았는지 여기서 못 박는다.
CaseTrayCallbacksAllWired() {
    body := FuncBody("BuildEngine")
    for cb in ["OnSelect", "OnOpenManager", "OnPreview", "OnReload", "OnOpenDataDir"
        , "OnToggleAutoStart", "IsAutoStart", "OnUpdate", "UpdateLabel", "OnExit"] {
        T.Contains(body, cb . ":",
            "트레이 콜백이 배선되지 않았습니다: " . cb)
    }
    ; 1.4.1: [ℹ 정보] 는 [정보 · 업데이트] 창으로 합쳤다. 따로 배선하지 않는다.
    T.False(InStr(body, "OnAbout") > 0, "★ 합친 [ℹ 정보] 항목이 다시 배선돼 있습니다")
    T.False(InStr(RootSource, "`nShowAbout(") > 0, "★ 옛 정보 MsgBox 가 남아 있습니다")
}
T.Case("★ 트레이 콜백이 전부 배선된다", "F-163", CaseTrayCallbacksAllWired)

; 자동 실행 토글은 옛 트레이에 있던 기능이다. 새 쪽에 없으면 기능이 빠진 것이다.
CaseAutoStartSurvived() {
    body := FuncBody("ToggleAutoStart")
    T.Contains(body, "StartupManager", "자동 실행을 실제로 바꾸지 않습니다")
    T.Contains(body, "RefreshTray",
        "토글한 뒤 트레이를 다시 그리지 않습니다. 체크 표시가 실제와 어긋납니다")
}
T.Case("자동 실행 토글이 트레이에 남아 있다", "F-163", CaseAutoStartSurvived)

; ==============================================================================
; 5. ★ 설정 폴더 준비: 시드 말고는 아무것도 끼어들지 않는다
;
;    1.1.0 에서 v0.5 INI 이관을 배선했다가 첫 설치를 망가뜨렸다. 그 변환기는 실제
;    v0.5 형식을 잘못 읽어(진짜 수신자는 [Rule.*] 에 있는데 보지 않았다) 존재하지
;    않는 토큰만 가득한 설정을 만들었고, **시드보다 먼저 돌기 때문에** 멀쩡한
;    기본값이 쓰이지도 못했다. 1.1.1 에서 제거했다.
;
;    여기서 못 박는 것: 설정 폴더를 준비하는 길은 **시드 하나뿐**이다.
; ==============================================================================

CaseOnlySeedingPreparesTheFolder() {
    body := FuncBody("EnsureDataDir")
    T.Contains(body, "AppPaths.Resolve()", "설정 폴더를 준비하지 않습니다")
    for forbidden in ["LegacyImport", "Import", "ConvertIni", "WriteTextAtomic", "FileAppend"] {
        T.False(InStr(body, forbidden) > 0,
            "★ 설정 폴더 준비에 시드 말고 다른 것이 끼어듭니다: " . forbidden)
    }
}
T.Case("★ 설정 폴더는 시드로만 준비된다", "F-5", CaseOnlySeedingPreparesTheFolder)

; 지운 파일을 부르는 곳이 남아 있으면 로드 자체가 깨진다
CaseNoLegacyImportAnywhere() {
    T.False(InStr(RootSource, "LegacyImport") > 0,
        "★ 조립 루트가 지워진 v0.5 이관을 아직 참조합니다")
    T.True(FileExist(SrcDir . "\app\LegacyImport.ahk") = "",
        "★ v0.5 이관 파일이 돌아왔습니다")
}
T.Case("★ v0.5 이관의 흔적이 남아 있지 않다", "F-5", CaseNoLegacyImportAnywhere)

; ==============================================================================
; 6. 미리보기 · 저장 반영
; ==============================================================================

CasePreviewOpensEvenWithoutEngine() {
    body := FuncBody("ShowPreviewWindow")
    T.Contains(body, "Repository(",
        "엔진이 꺼진 상태에서 설정을 직접 읽지 않습니다. 미리보기가 안 열립니다")
    T.Contains(body, "catch", "미리보기 실패가 앱으로 번집니다")
}
T.Case("전달 미리보기는 엔진이 없어도 열린다", "F-165", CasePreviewOpensEvenWithoutEngine)

CaseApplyDoesNotRereadFiles() {
    ; Repository.SaveDraft 가 이미 검증하고 Current 를 바꿔 두었다.
    ; 여기서 파일을 다시 읽으면 방금 쓴 것을 또 읽는 군더더기이고,
    ; 그 사이에 누가 파일을 건드리면 화면과 엔진이 어긋난다.
    body := FuncBody("ApplyManagerChanges") . FuncBody("UseRepoSettings")
    T.Contains(body, "Repo.Current", "Current 스냅샷을 쓰지 않습니다")
    T.False(InStr(body, ".Load()") > 0, "★ 저장 직후에 파일을 다시 읽습니다")
    T.False(InStr(body, ".Reload()") > 0, "★ 저장 직후에 파일을 다시 읽습니다")
    T.Contains(body, "Presenter.UpdateCatalog", "메뉴가 새 설정을 보지 못합니다")
}
T.Case("★ 저장 직후에 파일을 다시 읽지 않는다", "F-167", CaseApplyDoesNotRereadFiles)

; ==============================================================================
; 7. 조립 루트는 배선만 한다 (판단은 테스트가 닿는 곳에)
; ==============================================================================

CaseRootHoldsNoLogicClasses() {
    for name in ["ComposerBridge", "ShellRunner", "BodyLoader", "AppPaths"] {
        T.False(RegExMatch(RootSource, "m)^class\s+" . name) > 0,
            "조립 루트가 " . name . " 을 정의합니다. 테스트가 #Include 할 수 없습니다")
    }
    for needle in ["ComposerBridge(", "ShellRunner(", "BodyLoader.", "AppPaths."] {
        T.Contains(RootSource, needle,
            "조립 루트가 " . needle . " 를 쓰지 않습니다. 배선이 끊겼습니다")
    }
}
T.Case("판단은 계층에 있고 루트는 배선만 한다", "F-166", CaseRootHoldsNoLogicClasses)

CaseRootSendsNoKeys() {
    T.False(RegExMatch(RootSource, 'i)(^|[^.\w])Send(Input|Play|Event|Text)?\s*[\("]') > 0,
        "★ 조립 루트가 키를 직접 보냅니다. OS 경계는 WindowDriver 하나여야 합니다")
}
T.Case("★ 조립 루트는 키를 직접 보내지 않는다", "F-166", CaseRootSendsNoKeys)

; Run 을 부르는 자리는 ShellRunner 하나다. 루트가 직접 부르면 경로 검사를 건너뛴다.
CaseRootDoesNotRunDirectly() {
    T.False(RegExMatch(RootSource, 'i)(^|[^.\w])Run(Wait)?\s*[\("]') > 0,
        "★ 조립 루트가 Run 을 직접 부릅니다. 경로 검사가 있는 ShellRunner 를 거쳐야 합니다")
    body := FuncBody("OpenDataDir")
    T.Contains(body, "OpenPath(", "설정 폴더를 ShellRunner 를 거치지 않고 엽니다")
}
T.Case("★ 조립 루트는 Run 을 직접 부르지 않는다", "F-166", CaseRootDoesNotRunDirectly)

CaseRunCommandNeedsConfirm() {
    T.Contains(RootSource, "ShellRunner(ConfirmRunCommand)",
        "ShellRunner 에 확인 절차를 주입하지 않습니다")
    body := FuncBody("ConfirmRunCommand")
    ; 번역한 단추 창(AskDialog)으로 묻고, 넷째 인자 true = Enter 가 [아니요] 다
    T.True(RegExMatch(StripCommentLines(body), "AskDialog\.YesNo\(AppLang,.*,\s*AppName,\s*true\)") > 0
        , "★ 확인 창이 번역 단추의 예/아니요가 아니거나, 기본 선택이 [아니요] 가 아닙니다")
}

; ★ 조립 루트의 질문은 MsgBox YesNo 가 아니다 - 그 단추는 Windows 언어를 따라 질문 언어와 어긋난다
CaseRootQuestionsUseTranslatedButtons() {
    ; MsgBox 의 선택 글은 따옴표로 시작한다: "YesNo ..." - AskDialog.YesNo 는 걸리지 않는다
    T.False(RegExMatch(StripCommentLines(RootSource), '"YesNo') > 0
        , "★ MsgBox YesNo 가 남아 있습니다 (단추가 Windows 언어로 나옵니다) - AskDialog.YesNo 를 쓰세요")
    for fn in ["OfferLegacyTidy", "OfferUpdateCheck", "ShowStartupFailure"]
        T.Contains(StripCommentLines(FuncBody(fn)), "AskDialog.YesNo(AppLang", fn . " 의 질문이 번역 단추 창이 아닙니다")
}
T.Case("★ 조립 루트의 예/아니요 질문은 번역한 단추 창이다", "I18N-P2", CaseRootQuestionsUseTranslatedButtons)
T.Case("★ runcommand 는 확인 창을 거친다", "F-166", CaseRunCommandNeedsConfirm)

; ==============================================================================
; 8. 설정 화면 배선
; ==============================================================================

CaseSettingsWindowIsWired() {
    T.Contains(RootSource, "SettingsWindow({",
        "설정 화면을 조립하지 않습니다")
    ; ★ 한 줄의 철자가 아니라 "그 이름이 쓰였는가" 만 본다.
    ;   정확한 표기까지 박아두면 이름을 바꿀 때마다 버그 없이 테스트만 깨진다.
    body := FuncBody("BuildEngine")
    for needle in ["ShowSettingsWindow", "ApplyManagerChanges", "AppSettings", "composer"] {
        T.Contains(body, needle,
            "설정 화면 배선에서 " . needle . " 가 빠졌습니다")
    }
}
T.Case("설정 화면이 트레이와 저장 경로에 연결된다", "F-167", CaseSettingsWindowIsWired)

; 트레이에서 본문을 건드리는 길은 없앴다. 서식 가져오기는 설정 화면에만 있다
; — 트레이 항목은 누르면 바로 저장되는 것처럼 읽혀 오해를 샀고, 같은 기능이
; 두 군데 있을 이유도 없다.
CaseNoClipboardBodyItemInTray() {
    body := FuncBody("BuildEngine")
    T.False(InStr(body, "OnImportBody") > 0,
        "★ 트레이의 클립보드 본문 항목이 되살아났습니다")
    T.False(InStr(RootSource, "OnImportBody") > 0,
        "★ 조립 루트에 OnImportBody 배선이 남아 있습니다")
}
T.Case("★ 트레이에 클립보드 본문 항목이 없다", "F-167", CaseNoClipboardBodyItemInTray)

CaseNoSettingsHotkey() {
    ; DEC-08: 설정 화면은 트레이 오른쪽 클릭으로만 연다.
    ; v0.5 의 Win+Shift+E 는 복원하지 않는다 (SPEC §4.1).
    for line in StrSplit(RootSource, "`n") {
        t := Trim(line)
        if (SubStr(t, 1, 1) = ";")
            continue
        if RegExMatch(t, "^[\+\^!#]*#[\+\^!]*e::")
            throw Error("★ 설정 화면용 전역 단축키가 생겼습니다 (DEC-08 위반): " . t)
    }
}
T.Case("★ 설정 화면용 전역 단축키를 만들지 않는다", "F-167", CaseNoSettingsHotkey)

; ==============================================================================
; 8.5 업데이트 배선 (7단계)
; ==============================================================================

; ★ 업데이터는 **엔진과 따로** 만든다. 설정이 깨져 엔진이 뜨지 못한 상태에서도
;   업데이트는 되어야 한다 - 고칠 내용이 새 버전에 들어 있을 수 있다.
CaseUpdaterIsIndependentOfEngine() {
    iUpdater := InStr(RootSource, "`nStartUpdater()`n")
    iEngine := InStr(RootSource, "`nStartEngine()`n")
    T.True(iUpdater > 0, "업데이터를 시작하지 않습니다")
    T.True(iEngine > iUpdater,
        "★ 엔진을 먼저 세웁니다. 엔진이 실패하면 업데이터까지 못 뜹니다")

    body := FuncBody("StartUpdater")
    T.False(InStr(body, "Catalog") > 0, "업데이터가 카탈로그를 봅니다")
    T.False(InStr(body, "Repository(") > 0, "업데이터가 설정을 읽습니다")
    T.Contains(body, "catch", "업데이터 조립 실패가 앱을 멈춥니다")
}
T.Case("★ 업데이터는 엔진과 따로 뜬다", "F-214", CaseUpdaterIsIndependentOfEngine)

; ★ 시작하자마자 네트워크를 건드리지 않는다. 확인은 뒤로 미루고, 실패해도
;   단축키가 막히지 않는다 (SPEC §7.0: 확인과 설치를 분리한다).
CaseStartupCheckIsDeferred() {
    body := FuncBody("ScheduleUpdateChecks")
    T.Contains(body, "SetTimer(RunUpdateCheck, -5000)", "★ 시작하면서 바로 확인합니다")
    T.False(InStr(body, "CheckNow") > 0, "일정만 걸어야 하는데 바로 확인합니다")

    run := FuncBody("RunUpdateCheck")
    T.Contains(run, "IsEnabled", "꺼져 있어도 네트워크로 나갑니다")
    T.Contains(run, "CheckNow(false)", "간격을 무시하고 매번 확인합니다")
    T.False(InStr(run, "CheckNow(true)") > 0, "★ 한 시간마다 간격을 무시하고 나갑니다")
    T.False(InStr(run, "MsgBox") > 0,
        "★ 확인이 창을 띄웁니다. 일하는 중에 끼어들면 안 됩니다")

    ; ★ 1.4.0: 시작할 때 한 번이 아니라 **계속** 본다. 앱은 하루 종일 떠 있다.
    ;   다음 차례는 맨 먼저 건다 - 아래에서 무슨 일이 있어도 일정이 끊기지 않게.
    iRearm := InStr(run, "SetTimer(RunUpdateCheck, UpdateCheckPeriodMs)")
    T.True(iRearm > 0, "★ 시작할 때 한 번만 확인합니다")
    T.True(iRearm < InStr(run, "return"), "★ 꺼져 있으면 일정이 끊깁니다")
    T.Contains(run, "UpdateWin.IsOpen", "사람이 업데이트 창을 보는 중에 끼어듭니다")
}
T.Case("★ 시작 확인은 미뤄서 조용히 한다", "F-214", CaseStartupCheckIsDeferred)

; 끝나는 다른 길은 **하나의 정리**를 지나야 한다.
;
; ★ 전엔 설치로 넘어가는 길에만 정리가 있었고, 트레이의 [종료] 는 맨 ExitApp() 이었다.
;   AHK 는 살아 있는 Gui 를 여러 개 남긴 상태로 끝나면 간헐적으로 0xC0000005 로 죽는다.
;   사용자가 매일 주로 닫는 길이 정리 없는 쪽이었다. 그러지 않은지 본다.
CaseEveryExitPathTearsDown() {
    for name in ["FinishForInstall", "QuitApp"] {
        body := FuncBody(name)
        T.Contains(body, "CloseAllWindows()",
            name . " 가 창을 정리하지 않고 끝냅니다")
        T.Contains(body, "ExitApp", name . " 가 종료하지 않습니다")
    }

    ; ★ 적용하지 않은 메뉴 편집이 있으면 창을 치우기 **전에** 묻는다 (설정 화면만 켠 복구 창도)
    quit := FuncBody("QuitApp")
    T.True(InStr(quit, "ConfirmDiscard()") > 0 && InStr(quit, "ConfirmDiscard()") < InStr(quit, "CloseAllWindows()")
        , "★ 트레이 [종료] 가 적용하지 않은 메뉴 편집을 말없이 버립니다")
    T.True(InStr(quit, "win.IsBusy || win.IsApplying") > 0 && InStr(quit, "win.IsBusy") < InStr(quit, "ConfirmDiscard()")
        , "★ 설정을 적용하거나 HTML 을 고치는 도중에 [종료] 됩니다")
    T.True(InStr(quit, 'Critical "On"') > InStr(quit, "ConfirmDiscard()") && InStr(quit, "!win.LetGoStands") > InStr(quit, 'Critical "On"')
        , "★ 답을 받은 뒤에 시작한 일이나 새 편집이 있는데 끝냅니다")
    T.Contains(quit, "RepairManager.Win", "복구용 설정 창의 편집은 묻지 않습니다")

    T.Contains(FuncBody("BuildEngine"), "OnExit: (*) => QuitApp()",
        "★ 트레이 [종료] 가 정리를 건너뜁니다")

    teardown := FuncBody("CloseAllWindows")
    T.Contains(teardown, "Presenter.Uninstall()", "단축키를 내리지 않습니다")
    T.Contains(teardown, "Manager.Destroy()", "설정 창을 닫지 않습니다")
    T.Contains(teardown, "PreviewWin.Close()", "미리보기 창을 닫지 않습니다")
    T.Contains(teardown, "UpdateWin.Destroy()", "업데이트 창을 닫지 않습니다")

    ; 정리 자신은 끝내지 않는다. 끝내는 것은 부르는 쪽의 일이다 —
    ; 그렇게 나눠 두어야 설치 경로와 종료 경로가 같은 정리를 쓸 수 있다.
    T.False(InStr(teardown, "ExitApp") > 0,
        "정리 함수가 스스로 종료합니다")
}
T.Case("★ 끝나는 모든 길이 창을 정리한다", "F-214", CaseEveryExitPathTearsDown)

; ★ 1.4.0: 트레이의 [업데이트] 가 다시 업데이트 창을 연다 (1.1.4 ~ 1.3.x 는 릴리즈
;   페이지만 열어서 창이 **아무도 부르지 않는 코드**였다 - CODE_MAP 의 FROZEN).
CaseUpdateItemOpensUpdateWindow() {
    body := FuncBody("BuildEngine")
    T.Contains(body, "OnUpdate: (*) => ShowUpdateWindow()",
        "★ 트레이 [업데이트] 가 업데이트 창을 열지 않습니다")
    T.Contains(body, "UpdateLabel: (*) => UpdateTrayLabel()",
        "트레이 글자를 루트가 주지 않습니다")

    ; 글자의 판단은 L1 에 있다
    T.Contains(FuncBody("UpdateTrayLabel"), "UpdatePlan.TrayLabel",
        "트레이 글자를 루트가 직접 만듭니다")

    ; 업데이터가 못 떴으면 릴리즈 페이지로 보낸다 - 막다른 창을 띄우지 않는다
    show := FuncBody("ShowUpdateWindow")
    T.Contains(show, "OpenReleasesPage()", "★ 업데이터가 없을 때 갈 곳이 없습니다")
    T.Contains(show, "BeforeInstall: (*) => InstallBlocker()",
        "★ 설치 전에 잃을 것이 있는지 묻지 않습니다")
    T.Contains(show, "OnChanged: (*) => RefreshUpdateTray()",
        "창에서 확인한 결과가 트레이에 반영되지 않습니다")
    ; 1.4.1: 이 창이 앱 정보도 보여준다 - 메뉴 그룹 이름은 지금 설정에서 받는다
    T.Contains(show, "LevelNames: (*) => CurrentLevelNames()",
        "★ 정보 창이 지금 메뉴 그룹을 모릅니다")
    T.Contains(show, "DataDir: AppDataDir", "정보 창이 설정 폴더를 모릅니다")
    T.Contains(FuncBody("CurrentLevelNames"), "Engine.Catalog.Levels",
        "메뉴 그룹 이름을 지금 설정에서 읽지 않습니다")

    ; 주소를 직접 이어 붙이지 않는다. 모양 검사를 거친 것만 Run 으로 간다.
    fn := FuncBody("OpenReleasesPage")
    T.Contains(fn, "UpdatePlan.ReleasesUrl", "★ 주소를 L1 을 거쳐 만들지 않습니다")
    T.Contains(fn, "OpenUrl", "ShellRunner.OpenUrl 을 쓰지 않습니다")
}
T.Case("★ 트레이 [업데이트] 는 업데이트 창을 연다", "F-214", CaseUpdateItemOpensUpdateWindow)

; ★ 설치하면 앱이 닫힌다. 설정 화면이 열려 있으면 고치던 것이 말없이 사라지므로 막는다.
CaseInstallWaitsForSettingsWindow() {
    body := FuncBody("InstallBlocker")
    T.Contains(body, "Engine.Manager.IsOpen", "★ 설정 화면이 열려 있어도 설치합니다")
    T.False(InStr(body, "MsgBox") > 0, "까닭은 돌려주고, 보여주는 것은 창의 일입니다")
}
T.Case("★ 설정 화면이 열려 있으면 설치하지 않는다", "F-214", CaseInstallWaitsForSettingsWindow)

; ★ 처음 한 번 묻는다. 기본값(Off)을 바꾸지 않고, 고른 것을 덮지 않으며, 다시 묻지 않는다.
CaseUpdateQuestionIsAskedOnce() {
    body := FuncBody("OfferUpdateCheck")
    T.Contains(body, "Updater.IsEnabled", "★ 이미 켜 둔 PC 에도 묻습니다")
    T.Contains(body, "UpdateAsked", "물어봤는지 기억하지 않습니다")
    T.Contains(body, 'AppSettings.Set("UpdateAsked", true)', "★ 매번 묻습니다")
    T.Contains(body, "A_IsCompiled", "소스로 돌릴 때도 묻습니다")
    T.Contains(body, 'Set("Channel", "GitHub")', "그렇다고 답해도 켜지지 않습니다")
    ; Yes 일 때만 켠다 - 답을 보지 않고 켜면 안 된다
    iYes := InStr(body, '(ans = "Yes")')
    iSet := InStr(body, 'Set("Channel", "GitHub")')
    T.True(iYes > 0 && iSet > iYes, "★ 답을 보지 않고 채널을 켭니다")
    T.False(InStr(body, "CheckNow") > 0, "★ 묻는 자리에서 네트워크로 나갑니다")

    ; 첫 세팅 창을 연 실행에서는 묻지 않는다 - 주소부터 넣는 사람에게 질문을 겹치지 않는다
    iFirst := InStr(body, "if FirstSetupShown")
    T.True(iFirst > 0 && iFirst < InStr(body, "AskDialog."), "★ 첫 세팅 창 위에 업데이트 질문이 뜹니다")
    T.True(InStr(RootSource, "`nFirstSetupShown := OpenFirstSetup()`nOfferUpdateCheck()`n") > 0, "첫 세팅을 먼저 보지 않습니다")

    ; 묻는 것은 업데이터가 뜬 뒤, 일정을 걸기 전이다
    iOffer := InStr(RootSource, "`nOfferUpdateCheck()`n")
    iUpdater := InStr(RootSource, "`nStartUpdater()`n")
    iSchedule := InStr(RootSource, "`nScheduleUpdateChecks()`n")
    T.True(iOffer > iUpdater, "업데이터가 뜨기 전에 묻습니다")
    T.True(iSchedule > iOffer, "★ 답을 듣기 전에 확인 일정을 겁니다")
}
T.Case("★ 업데이트 확인은 처음 한 번만 묻는다", "F-214", CaseUpdateQuestionIsAskedOnce)

; ★ 설치 프로그램에 주는 인자. /UPDATE=1 이 빠지면 업데이트 뒤 앱이 다시 켜지지 않고,
;   /NOCANCEL 이 빠지면 진행 중에 취소했을 때 앱이 꺼진 채로 남는다.
;   setup.iss 쪽 짝(/UPDATE=1 을 읽는 [Run] 항목)은 static-check.ps1 이 본다 -
;   빌드의 시험용 사본에는 installer\ 가 없다.
CaseInstallerRelaunchContract() {
    mgr := FileRead(SrcDir . "\app\UpdateManager.ahk", "UTF-8")
    for one in ["/SILENT", "/NOCANCEL", "/NORESTART", "/UPDATE=1"]
        T.True(InStr(mgr, one) > 0, "★ 설치 인자에 " . one . " 가 없습니다")
}
T.Case("★ 설치 인자가 다시 켜기를 요청한다", "F-214", CaseInstallerRelaunchContract)

; ★ 토큰은 소스 어디에도 없다. 이 저장소를 복사해 공개할 때 지울 것이
;   아예 없어야 한다 (DEC-09).
CaseNoSecretsInRoot() {
    for needle in ["ghp_", "github_pat_", "Bearer ey", "Authorization: "] {
        T.False(InStr(RootSource, needle) > 0,
            "★ 조립 루트에 비밀처럼 보이는 것이 있습니다: " . needle)
    }
    T.False(RegExMatch(RootSource, "i)https://api\.github\.com") > 0,
        "저장소 주소를 루트에 박았습니다. 설정값이어야 합니다")
}
T.Case("★ 루트에 토큰도 저장소 주소도 없다", "F-214", CaseNoSecretsInRoot)

; ==============================================================================
; 9. ★ 자기검사(--self-test)는 실제 설정을 건드리지 않는다
;
;    릴리즈 파이프라인이 서명된 exe 에 대고 돌린다. 그때 사용자의 UserSetting 을
;    읽거나 만들면, 검사 한 번이 실무 설정을 바꿔 놓을 수 있다.
; ==============================================================================

CaseSelfTestUsesNeutralSeedsOnly() {
    body := FuncBody("RunSelfTest")
    T.Contains(body, "default_data", "중립 시드를 쓰지 않습니다")
    T.False(InStr(body, "UserSetting") > 0,
        "★ 자기검사가 실제 설정 폴더 이름을 입에 올립니다")
    T.False(InStr(body, "AppPaths.Resolve") > 0,
        "★ 자기검사가 설정 폴더를 만들 수 있습니다")
    T.False(InStr(body, "AppDataDir") > 0,
        "★ 자기검사가 실제 설정 폴더를 봅니다")
    T.False(InStr(body, "SaveDraft") > 0, "★ 자기검사가 설정 파일을 씁니다")
}
T.Case("★ 자기검사는 중립 시드만 본다", "F-168", CaseSelfTestUsesNeutralSeedsOnly)

CaseSelfTestChecksWhatMatters() {
    body := FuncBody("RunSelfTest")
    T.Contains(body, "Validate()", "자기검사가 설정 검증을 돌리지 않습니다")
    T.Contains(body, "BuildComposeDraft",
        "자기검사가 초안을 만들어 보지 않습니다. 수신자 해석이 깨져도 통과합니다")
    T.Contains(body, "BuildPopup",
        "자기검사가 메뉴를 지어 보지 않습니다")
}
T.Case("자기검사가 검증·초안·메뉴를 모두 돌린다", "F-168", CaseSelfTestChecksWhatMatters)

; 자기검사도 Outlook 을 건드리지 않는다. 초안을 만들어 볼 뿐 키는 보내지 않는다.
CaseSelfTestSendsNothing() {
    body := FuncBody("RunSelfTest")
    T.False(InStr(body, "ComposeService") > 0,
        "★ 자기검사가 전달 서비스를 만듭니다. Outlook 에 키가 나갈 수 있습니다")
    T.False(InStr(body, "WindowDriver(") > 0,
        "★ 자기검사가 키 입력 경계를 만듭니다")
}
T.Case("★ 자기검사는 Outlook 을 건드리지 않는다", "F-168", CaseSelfTestSendsNothing)

; ==============================================================================
; 6b. 설정 폴더를 덮어쓰는 주인은 하나다
;
; ★★ `--manager` 가 **단일 인스턴스 뮤텍스보다 먼저** 돌면서 `return` 하고 있었다.
;    즉 단독 설정 화면은 그 검사를 건너뛰었다. 읽기만 할 때는 티가 안 났지만,
;    [읽어오기] 가 표 네 장을 덮어쓰는 동작이 되면 **둘이 동시에 덮어쓸 수 있다.**
;    섞인 설정이 생기는 길이 하나 더 있는 셈이다.
; ==============================================================================

CaseStandaloneManagerWaitsForTheMutex() {
    argBlock := ""
    pos := InStr(RootSource, "`nfor _, arg in A_Args")
    T.True(pos > 0, "전제가 깨졌습니다. 인자 처리 루프를 찾지 못했습니다")
    mutexPos := InStr(RootSource, "CreateMutexW")
    T.True(mutexPos > 0, "전제가 깨졌습니다. 뮤텍스를 찾지 못했습니다")
    argBlock := SubStr(RootSource, pos, mutexPos - pos)

    T.False(InStr(argBlock, "ShowStandaloneManager()") > 0
        , "★★ 뮤텍스 전에 단독 설정 화면을 띄웁니다. 그러면 설정 폴더를 덮어쓰는"
        . " 주인이 둘이 될 수 있습니다")

    ; 뮤텍스 뒤에서는 띄워야 한다
    after := SubStr(RootSource, mutexPos)
    T.Contains(after, "ShowStandaloneManager()"
        , "뮤텍스 뒤에서 단독 설정 화면을 띄우지 않습니다 - --manager 가 죽습니다")

    ; --self-test 는 그대로 앞에 있어야 한다 (설정 폴더를 보지 않으므로 안전하고,
    ; 빌드 중에 돌고 있는 앱과 겹칠 수 있다)
    T.Contains(argBlock, "RunSelfTest()"
        , "자기검사가 뮤텍스 뒤로 갔습니다. 빌드가 돌고 있는 앱에 막힙니다")
}
T.Case("★★ 단독 설정 화면도 단일 인스턴스 규칙을 따른다", "PUB-06"
    , CaseStandaloneManagerWaitsForTheMutex)

; ==============================================================================
; 6c. 끊긴 설정 적용을 **시드보다 먼저** 수습한다
;
; ★★ Resolve 는 이름을 바꾸고(MigrateTableNames), 빠진 표를 공장 기본값으로
;    메우고(CopyMissingFiles), 실패하면 시드 폴더를 돌려준다. 셋 다 끊긴 상태를
;    지워 버린다. 그래서 수습이 **Resolve 보다 앞**이어야 한다.
; ==============================================================================

CaseRecoveryRunsBeforeResolve() {
    body := FuncBody("EnsureDataDir")
    T.Contains(body, "SettingsPublisher"
        , "★★ 끊긴 설정 적용을 수습하지 않습니다")
    T.Contains(body, "HasPending", "하던 일이 있는지 보지 않습니다")

    recoverPos := InStr(body, "Recover(")
    resolvePos := InStr(body, "AppPaths.Resolve()")
    T.True(recoverPos > 0, "수습을 부르지 않습니다")
    T.True(resolvePos > 0, "Resolve 를 부르지 않습니다")
    T.True(recoverPos < resolvePos
        , "★★ Resolve 뒤에 수습합니다. 그때는 이미 이름이 바뀌고 빠진 표가 공장"
        . " 기본값으로 메워져 있습니다 - 사용자 표와 공장 표가 섞입니다")

    ; ★ 수습하지 못하면 Resolve 로 넘어가지 않아야 한다
    T.Contains(body, "throw"
        , "★ 수습에 실패해도 그냥 진행합니다. 시드가 섞는 것을 막지 못합니다")
}
T.Case("★★ 수습이 Resolve 보다 먼저다", "PUB-06", CaseRecoveryRunsBeforeResolve)

; ==============================================================================
; 6d. 끊긴 적용이 있으면 **돌고 있는 엔진에 넣지 않는다**
;
; ★★ 네 장 중 둘만 갈린 채 막히면 파일 이름은 네 개가 다 있고 검증도 통과한다 -
;    그룹 이름이 **있긴** 하기 때문이다. 주소만 옛것이어서 새 메뉴가 엉뚱한 사람에게
;    간다. 시작할 때는 EnsureDataDir 이 수습하지만, 켜 둔 채로 다시 읽는 길에는
;    그 관문이 없었다.
; ==============================================================================

CaseReloadRefusesWhilePending() {
    body := FuncBody("ReloadEngine")
    T.Contains(body, "HasPending"
        , "★★ 다시 읽기가 끝나지 않은 적용을 보지 않습니다. 섞인 설정이 돌기 시작합니다")

    ; 보기만 하고 지나가면 안 된다 - 막고 돌아와야 한다
    pos := InStr(body, "HasPending")
    T.True(InStr(SubStr(body, pos, 400), "return") > 0
        , "★★ 끝나지 않은 적용을 보고도 그대로 읽습니다")

    ; 그리고 이전 설정을 그대로 쓴다고 말해야 한다
    ;   글자는 StringsRoot 표(root.pendingNoReload)에 있다.
    T.Contains(body, "root.pendingNoReload", "무엇이 돌고 있는지 말하지 않습니다")
    table := StrReplace(FileRead(SrcDir . "\domain\StringsRoot.ahk", "UTF-8"), "`r`n", "`n")
    T.Contains(table, "이전 설정을 그대로 씁니다", "무엇이 돌고 있는지 말하지 않습니다")
}
T.Case("★★ 끝나지 않은 적용 중에는 엔진을 다시 읽지 않는다", "PUB-08"
    , CaseReloadRefusesWhilePending)

; ==============================================================================
; 7. 설치본은 자기 버전을 안다
;
; ★ 설치본에는 VERSION 파일이 **없다** - installer/setup.iss 는 exe · data ·
;   assets 만 깐다. 그래서 파일만 보던 때에는 설치해 쓰시는 분 모두가 설정 창에서
;   "(v1.0.0)" 을 보셨고, 갱신 판단도 1.0.0 으로 했다. 눈에 보이는 것은 제목
;   한 줄이지만 고장은 그게 아니다.
;
;   이 검사는 그 길이 **다시 사라지지 않게** 지킨다. 설치본에서만 드러나는
;   고장이라 개발 중에는 아무도 모른다.
; ==============================================================================

CaseCompiledBuildReadsItsOwnVersion() {
    body := FuncBody("ReadAppVersion")
    T.Contains(body, "A_IsCompiled",
        "★ 설치본과 소스를 가르지 않습니다. 설치본에는 VERSION 파일이 없습니다")
    T.Contains(body, "FileGetVersion",
        "★ exe 의 자기 버전 자원을 읽지 않습니다. 설치본이 1.0.0 으로 떨어집니다")
    T.Contains(body, "VersionFromFileVersion",
        "네 자리 파일 버전을 x.y.z 로 줄이지 않습니다")

    ; 자원을 먼저 본다. 파일이 먼저면 어긋난 VERSION 이 exe 를 이긴다
    T.True(InStr(body, "FileGetVersion") < InStr(body, "FileRead"),
        "★ VERSION 파일을 exe 자원보다 먼저 믿습니다")
}
T.Case("★ 설치본은 exe 자원에서 버전을 읽는다", "F-190",
    CaseCompiledBuildReadsItsOwnVersion)

; 버전은 static-check 가 지키는 한 곳(`;@Ahk2Exe-SetVersion`)에서만 온다.
CaseRootStampsCompiledVersion() {
    T.True(RegExMatch(RootSource, "m)^;@Ahk2Exe-SetVersion\s+[0-9]+\.[0-9]+\.[0-9]+\.0\s*$") > 0,
        "★ 컴파일 버전 지시가 없거나 모양이 다릅니다. 그러면 exe 가 버전을 안 들고 갑니다")
}
T.Case("★ 컴파일 버전 지시가 네 자리로 박혀 있다", "F-190", CaseRootStampsCompiledVersion)

; ==============================================================================
; 화면 언어 배선 (P0). 소스 구조 검사다 - 루트는 #Include 할 수 없어서 실제로 돌려 볼 수 없다.
; 주석 줄을 걷어 낸 코드만 본다 (주석에 적힌 호출 이름이 통과시키지 않게).
; ==============================================================================

StripCommentLines(text) {
    out := ""
    for line in StrSplit(text, "`n", "`r") {
        if (SubStr(Trim(line), 1, 1) = ";")
            continue
        out .= line . "`n"
    }
    return out
}

CaseLanguageIsResolvedBeforeAnyWindow() {
    code := StripCommentLines(RootSource)
    iSelf := InStr(code, "ExitApp RunSelfTest()")
    iEarly := RegExMatch(code, "m)^AppLang := ResolveAppLang\(\)\s*$")
    iMutex := InStr(code, "CreateMutexW")
    iNotice := InStr(code, 'AppLang.Tr("root.alreadyRunning"')
    iManager := RegExMatch(code, "m)^\s+ShowStandaloneManager\(\)\s*$")
    iEnsure := InStr(code, "AppDataDir := EnsureDataDir()")
    iLoad := InStr(code, "AppSettings := LoadSettings(AppDataDir)")
    iFinal := InStr(code, "AppLang := ResolveAppLang(AppSettings")
    iUpdater := RegExMatch(code, "m)^StartUpdater\(\)\s*$")
    iEngine := RegExMatch(code, "m)^StartEngine\(\)\s*$")
    for name, pos in Map("self-test", iSelf, "이른 언어 결정", iEarly, "뮤텍스", iMutex
        , "이미 실행 중 알림", iNotice, "단독 설정 화면", iManager, "EnsureDataDir", iEnsure
        , "LoadSettings", iLoad, "최종 언어 결정", iFinal, "StartUpdater", iUpdater, "StartEngine", iEngine)
        T.True(pos > 0, "루트에서 못 찾았습니다: " . name)

    ; --self-test 는 사용자 ini 와 무관하다: 언어 결정보다 앞에서 끝난다
    T.True(iSelf < iEarly, "★ --self-test 가 언어 결정 뒤에 있습니다 (사용자 ini 를 읽게 됩니다)")
    ; 뮤텍스를 만들기 전, 곧 "이미 실행 중" 알림보다도 앞이다 (위치를 직접 비교한다)
    T.True(iSelf < iEarly && iEarly < iMutex, "★ 언어 결정이 self-test 뒤, 뮤텍스 앞에 있지 않습니다")
    ; 어떤 창보다 앞: 이미 실행 중 알림 · 단독 설정 화면 · 복구 창이 있는 EnsureDataDir
    T.True(iEarly < iNotice, "★ 이미 실행 중 알림이 언어를 정하기 전에 뜹니다")
    T.True(iEarly < iManager, "★ 단독 설정 화면이 언어를 정하기 전에 열립니다")
    T.True(iEarly < iEnsure, "★ 복구 창이 뜰 수 있는 EnsureDataDir 가 언어를 정하기 전에 돕니다")
    ; 설정을 읽은 뒤 최종 설정으로 다시 정하고, 그 값으로 트레이 · 창을 만든다
    T.True(iLoad < iFinal, "★ 최종 설정으로 언어를 다시 정하지 않습니다 (시드 복사 뒤 값이 다를 수 있습니다)")
    T.True(iFinal < iUpdater && iFinal < iEngine, "★ 트레이 · 창을 만든 뒤에야 언어를 다시 정합니다")
    ; 알림은 특정 메뉴 항목 이름을 적지 않는다 (떠 있는 앱의 트레이는 다른 언어일 수 있다)
    notice := SubStr(code, iNotice, InStr(code, '"Iconi")', , iNotice) - iNotice)
    T.False(InStr(notice, "tray.") > 0, "★ 알림이 트레이 항목 이름을 끼워 넣습니다")
    T.False(InStr(notice, "AppLang.Tr(", , 1, 2) > 0, "★ 알림이 번역 호출을 하나 더 끼워 넣습니다")
    T.False(InStr(code, "[설정 열기]") > 0, "★ 한국어 메뉴 이름이 알림에 박혀 있습니다")
    T.Contains(StripCommentLines(FuncBody("ShowStandaloneManager")), "ResolveAppLang(settings",
        "단독 설정 화면이 최종 설정으로 언어를 다시 정하지 않습니다")
}
T.Case("★ 언어는 어떤 창보다 먼저 정하고, 설정을 읽은 뒤 다시 정한다", "F-235", CaseLanguageIsResolvedBeforeAnyWindow)

CaseResolveAppLangUsesPeekAndResolve() {
    body := StripCommentLines(FuncBody("ResolveAppLang"))
    T.Contains(body, "SettingsStore.PeekLanguage", "★ 설정을 읽기 전의 언어를 ini 에서 먼저 보지 않습니다")
    T.Contains(body, "I18n.Resolve", "★ auto 를 OS 언어로 푸는 판단을 L1 에 맡기지 않습니다")
    T.Contains(body, "GetUserDefaultUILanguage", "OS 화면 언어를 읽지 않습니다")
    T.Contains(body, 'settings.Get("Language")', "★ 최종 설정의 Language 를 쓰지 않습니다")
    ; 읽기 전용이다: 폴더 · 파일을 만들거나 쓰지 않는다
    for forbidden in ["DirCreate", "FileAppend", "FileOpen", ".Save(", ".Set("]
        T.False(InStr(body, forbidden) > 0, "★ 언어 결정이 쓰기를 합니다: " . forbidden)
}
T.Case("★ ResolveAppLang 은 PeekLanguage 와 I18n.Resolve 를 쓴다 (읽기 전용)", "F-235", CaseResolveAppLangUsesPeekAndResolve)

CaseAppLangReachesTrayAndWindow() {
    build := StripCommentLines(FuncBody("BuildEngine"))
    iPresenter := InStr(build, "MenuPresenter(cat")
    iManager := InStr(build, "eng.Manager :=")
    T.True(iPresenter > 0 && iManager > iPresenter, "BuildEngine 에서 프레젠터 생성부를 찾지 못했습니다")
    T.Contains(SubStr(build, iPresenter, iManager - iPresenter), "}, AppLang)"
        , "★ MenuPresenter 에 화면 언어를 넘기지 않습니다 (트레이가 한국어로 고정됩니다)")
    T.Contains(StripCommentLines(FuncBody("ShowUpdateWindow")), "Lang: AppLang"
        , "★ 정보 · 업데이트 창에 화면 언어를 넘기지 않습니다")
    ; 설정 창(세 곳: 엔진 조립 · 시작 실패 때 · --manager)과 미리보기 창도 같은 화면 언어를 받는다
    mgrCalls := 0, withLang := 0
    srcAll := StripCommentLines(RootSource)
    pos := 1
    while RegExMatch(srcAll, "s)SettingsWindow\(\{(.*?)\}\)", &mm, pos) {
        mgrCalls += 1
        if InStr(mm[1], "Lang: AppLang")
            withLang += 1
        pos := mm.Pos + mm.Len
    }
    T.Equal(mgrCalls, 3, "SettingsWindow 생성이 세 곳이 아닙니다")
    T.Equal(withLang, mgrCalls, "★ 설정 창에 화면 언어를 넘기지 않는 생성이 있습니다")
    ; 화면 언어를 바꾼 뒤 [예] = 다시 시작: 일반 모드의 두 곳(엔진 조립 · 시작 실패)은 OnRestart 를 주고,
    ; ★ 단독 설정 창(--manager)은 주지 않는다 - Reload 는 명령줄 인자를 넘기지 않아 일반 모드로 다시 뜬다.
    T.Contains(StripCommentLines(FuncBody("BuildEngine")), "OnRestart: (*) => RestartApp()"
        , "★ 설정 창(엔진)에 다시 시작 콜백이 없습니다")
    T.Contains(StripCommentLines(FuncBody("ShowStartupFailure")), "OnRestart: (*) => RestartApp()"
        , "★ 시작 실패 때 설정 창에 다시 시작 콜백이 없습니다")
    T.False(InStr(StripCommentLines(FuncBody("ShowStandaloneManager")), "OnRestart") > 0
        , "★ 단독 설정 창(--manager)이 다시 시작합니다 - 인자 없이 일반 모드로 뜹니다")
    rb := StripCommentLines(FuncBody("RestartApp"))
    T.True(InStr(rb, "CloseHandle") > 0 && InStr(rb, "Reload()") > InStr(rb, "CloseHandle")
        , "★ RestartApp 이 뮤텍스를 놓기 전에 Reload 합니다 (새 인스턴스가 '이미 실행 중' 으로 꺼집니다)")
    T.Contains(StripCommentLines(FuncBody("ShowPreviewWindow")), "PreviewWindow(cat, AppSettings, AppLang)"
        , "★ 미리보기 창에 화면 언어를 넘기지 않습니다")
    T.Contains(StripCommentLines(FuncBody("UpdateTrayLabel")), "AppLang"
        , "★ 트레이 업데이트 글자가 화면 언어를 쓰지 않습니다")
    T.Contains(StripCommentLines(FuncBody("InstallBlocker")), "AppLang.Tr("
        , "설치 막힘 알림이 화면 언어를 쓰지 않습니다")
}
T.Case("★ AppLang 이 트레이와 정보 · 업데이트 창에 전달된다", "F-235", CaseAppLangReachesTrayAndWindow)

; ★ 시작에 실패한 뒤 연 설정 화면에서 고쳐 적용하면 전달 기능이 시작된다. 이 연결이 없어서 창은 "바로 적용됩니다" 라고
;   하는데 단축키는 앱을 다시 켤 때까지 죽어 있었다 (1.5.0 까지).
CaseRepairWindowStartsTheEngine() {
    body := FuncBody("ShowStartupFailure")
    T.Contains(body, "OnApplied: StartRepairedEngine", "★ 복구용 설정 화면이 적용을 알리지 않습니다")
    T.Contains(body, "RepairManager := { Repo: repo, Win: win }")
    start := FuncBody("StartRepairedEngine")
    T.Contains(start, "BuildEngine(RepairManager)", "★ 고친 저장소로 엔진을 만들지 않습니다")
    T.Contains(start, "Presenter.Install()", "★ 단축키를 걸지 않습니다")
    T.Contains(start, "throw err", "★ 시작하지 못한 것을 삼키면 창이 적용됐다고 말합니다")
    T.Contains(FuncBody("BuildEngine"), "repo := repair.Repo", "★ 저장소가 둘이면 그 창의 다음 적용이 엔진에 닿지 않습니다")
}
T.Case("★ 시작 실패 뒤 설정을 고치면 전달 기능이 시작된다", "F-160", CaseRepairWindowStartsTheEngine)

; ★ 전달 기능도 창도 없는 프로세스가 남으면, 다음에 켜는 앱이 "이미 실행 중" 으로 보고 말없이 꺼진다.
CaseNothingIsLeftBehindWithoutAnEngine() {
    T.Contains(FuncBody("ShowStandaloneManager"), "OnClosed: LeaveWithoutEngine", "★ --manager 창을 닫아도 프로세스가 남습니다")
    body := FuncBody("ShowStartupFailure")
    T.Contains(body, "OnClosed: LeaveWithoutEngine", "★ 복구용 창을 닫아도 프로세스가 남습니다")
    n := 0
    StrReplace(body, "`n        LeaveWithoutEngine()", "", , &n)
    T.Equal(n, 3, "★ 고치지 않겠다고 하거나 창을 못 연 길에서 프로세스가 남습니다")
    leave := FuncBody("LeaveWithoutEngine")
    T.Contains(leave, "if (Engine = 0)", "★ 전달 기능이 도는 앱을 끕니다")
    T.Contains(leave, "QuitApp()")
}
T.Case("★ 전달 기능 없이 남은 앱이 다음 실행을 막지 않는다", "F-160", CaseNothingIsLeftBehindWithoutAnEngine)

; ★ 설정 화면의 승인 창은 전달 기능이 **지금 쓰는** 설정과 비교한다. 바꾸는 자리는 UseRepoSettings 하나다.
CaseRunningSettingsAreTrackedInOnePlace() {
    T.Contains(FuncBody("BuildEngine"), "Running: repo.Parts()")
    T.Contains(FuncBody("BuildEngine"), "Running: RunningParts")
    T.Contains(FuncBody("ShowStartupFailure"), "Running: RunningParts")
    T.Contains(FuncBody("ApplyManagerChanges"), "UseRepoSettings()")
    T.Contains(FuncBody("ReloadEngine"), "Engine.Manager.ShowReloaded()", "★ 다시 읽은 뒤 설정 창이 옛 표를 보입니다")
    T.Contains(FuncBody("ReloadEngine"), "UseRepoSettings()", "★ 트레이에서 다시 읽은 뒤 승인 창이 옛 설정과 비교합니다")
    body := FuncBody("ReloadEngine")
    T.True(InStr(body, "if (Engine.Manager.IsApplying || Engine.Manager.IsBusy || !Engine.Manager.LetGoStands)") > 0 && InStr(body, "if (Engine.Manager.IsApplying") < InStr(body, "Engine.Repo.Reload()")
        , "★ 설정을 적용하는 도중에 트레이에서 다시 읽습니다")
    ; 적용하지 않은 메뉴 편집은 끊기지 않는 구간에 들어가기 **전에** 묻는다 (그 안에서는 창을 띄울 수 없다).
    ask := InStr(body, "Engine.Manager.ConfirmDiscard(")
    T.True(ask > 0 && ask < InStr(body, 'Critical "On"'), "★ 다시 읽기가 적용하지 않은 메뉴 편집을 말없이 버립니다")
    T.True(InStr(body, "Engine.Manager.IsBusy") > 0 && InStr(body, "Engine.Manager.IsBusy") < ask, "★ 설정 창이 묻고 있는 동안에도 다시 읽습니다")
    ; 보는 것(적용 중 · 끝나지 않은 적용)부터 전달 기능을 바꾸기까지 한 구간이다
    on := InStr(body, 'Critical "On"')
    T.True(on > 0 && on < InStr(body, "if (Engine.Manager.IsApplying") && on < InStr(body, "SettingsPublisher.HasPending(")
        , "★ 확인한 뒤에 끊길 수 있습니다 - 섞인 표를 읽습니다")
    pass := SubStr(body, InStr(body, "Engine.Repo.Reload()"))
    T.True(InStr(pass, 'Critical "Off"') > InStr(pass, "UseRepoSettings()"), "★ 다시 읽는 도중에 설정 창의 적용이 끼어듭니다")
    ; 네 갈래(적용 중 · 끝나지 않은 적용 · 성공 · 실패) 모두에서 푼다
    StrReplace(body, 'Critical "Off"', "", , &offs)
    T.Equal(offs, 4, "★ 풀지 않는 갈래가 있습니다")
    use := FuncBody("UseRepoSettings")
    T.Contains(use, "Engine.Running := running")
    ; 꺼내서 얹기까지 끊기지 않고, 부른 쪽이 켜 둔 Critical 은 그대로 둔다
    T.True(InStr(use, 'Critical "On"') && InStr(use, 'Critical "On"') < InStr(use, "Engine.Repo.Current"), "★ 저장소에서 꺼낸 뒤 다시 읽기가 끼어듭니다")
    T.True(InStr(use, "Critical was") > InStr(use, "Engine.Running := running"), "★ 다 얹기 전에 풀거나 풀지 않습니다")
    T.Contains(use, "try PreviewWin.UpdateCatalog", "★ 미리보기 창 때문에 적용이 실패했다고 말합니다")
    ; 미리보기도 같은 구간에서 바꾼다 - 밖이면 적용 쪽이 다시 읽기보다 옛 설정을 나중에 얹는다 (21라운드, 솔)
    T.True(InStr(use, "PreviewWin.UpdateCatalog") > InStr(use, 'Critical "On"') && InStr(use, "PreviewWin.UpdateCatalog") < InStr(use, "Critical was")
        , "★ 미리보기를 끊길 수 있는 곳에서 바꿉니다 - 옛 받는 사람이 남습니다")
    show := FuncBody("ShowPreviewWindow")
    T.True(InStr(show, 'Critical "On"') && InStr(show, 'Critical "On"') < InStr(show, "Engine.Catalog")
        && InStr(show, "Critical was") > InStr(show, "PreviewWin.Show()"), "★ 미리보기를 열다 끊기면 옛 설정을 도로 얹습니다")
    T.True(InStr(show, "Critical was") < InStr(show, "MsgBox("), "오류 창을 끊기지 않는 구간에서 띄웁니다")
    T.Contains(FuncBody("RunningParts"), "Engine.Running : 0")
}
T.Case("★ 승인 창은 전달 기능이 쓰는 설정과 비교한다", "F-160", CaseRunningSettingsAreTrackedInOnePlace)


CaseSelectRequiresCompleteSettings() {
    body := FuncBody("EngineSelect")
    for guard in ["HasPending(", "IsApplying", "ActivationRequired", "current != menuRow"] {
        pos := InStr(body, guard)
        T.True(pos > 0 && pos < InStr(body, "BodyLoader.Fill("), guard)
    }
}
T.Case("설정 교체 도중이나 복구 전에는 초안을 만들지 않는다", "F-160", CaseSelectRequiresCompleteSettings)

; 1.5.2 까지: 다시 읽기에서 저장소만 새 설정이 되고 전달 기능이 옛것을 쥔 채 실패하면, 화면은 새 사람인데
;   메일은 옛 사람에게 갔다. 저장소를 읽자마자 막고 UseRepoSettings 가 끝까지 가야 푼다.
CaseReloadBlocksUntilTheEngineFollows() {
    body := FuncBody("ReloadEngine")
    iRead := InStr(body, "Repo.Reload()"), iBlock := InStr(body, "ActivationRequired := true"), iUse := InStr(body, "UseRepoSettings()")
    T.True(iRead > 0 && iRead < iBlock && iBlock < iUse, "★ 새 설정을 얹기 전에 전달을 막지 않습니다")
    T.Contains(body, "root.reloadNotActive", "전달을 멈췄다고 말하지 않습니다")
    iStopped := InStr(body, "if (!wasRead && Engine.Manager.ActivationRequired)")
    T.True(iStopped > 0 && iStopped < InStr(body, "root.reloadStillStopped") && InStr(body, "root.reloadStillStopped") < InStr(body, "root.reloadFailed")
        , "★ 전부터 멈춰 있었는데 이전 설정을 쓴다고 합니다")
    use := FuncBody("UseRepoSettings")
    T.True(InStr(use, "ActivationRequired := false") > InStr(use, "Engine.Running := running"), "★ 다 얹기 전에 풀었습니다")
}
T.Case("★ 다시 읽기가 반만 되면 전달을 막는다", "F-160", CaseReloadBlocksUntilTheEngineFollows)

; 주소가 없는 그룹은 본문을 읽거나 Outlook 창을 보기 전에 가른다 - 어디서 눌러도 고칠 자리로 데려간다.
CaseWaitingGroupsComeFirst() {
    body := FuncBody("EngineSelect")
    iWait := InStr(body, "PendingGroups")
    T.True(iWait > 0 && iWait < InStr(body, "BodyLoader.Fill("), "★ 본문을 읽은 뒤에야 주소가 없다고 합니다")
    iShow := InStr(body, "ShowWaitingGroups(")
    T.True(iShow > InStr(body, "Critical was") && iShow < InStr(body, "spec.Execute("), "★ 주소가 없는데 실행합니다")
    T.True(RegExMatch(body, "ShowWaitingGroups\(waiting\)\s+return\s") > 0, "★ 안내만 하고 그대로 실행합니다")
    show := FuncBody("ShowWaitingGroups")
    T.Contains(show, "if !(first && Engine.Manager.NeedsFirstSetup)", "★ 창을 여는 동안 세팅이 끝났으면 아무것도 열지 않습니다")
    T.Contains(show, "root.settingsWinOpenFailed", "창을 못 열었는데 말하지 않습니다")
    for needle in ["ShowFirstSetup()", "SettingsWindow.TabGroups", "root.pendingGroups"]
        T.Contains(show, needle)
}
T.Case("★ 주소 없는 그룹 안내는 고칠 자리를 연다", "F-160", CaseWaitingGroupsComeFirst)

; 1.6.7 까지: 건너뛴 본문 · 되돌리지 못한 클립보드를 어댑터가 알아도 여기서 버렸다.
CaseSelectShowsNotice() {
    body := FuncBody("EngineSelect")
    T.True(RegExMatch(body, "notice := ComposeNoticeView\(spec\.Execute\(.*\), AppLang\)\s+if \(notice != `"`"\)\s+MsgBox\(notice,") > 0
        , "★ 실행 결과의 알릴 것을 보이지 않습니다")
}
T.Case("★ 실행이 끝나고 알릴 것이 있으면 보인다", "F-160", CaseSelectShowsNotice)

; 진단 글은 사람이 단추를 눌렀을 때만 클립보드로 간다. 파일이나 네트워크로는 가지 않는다.
CaseFailureTraceOnlyOnRequest() {
    show := StripCommentLines(FuncBody("ShowActionFailure"))
    T.True(RegExMatch(show, 'case "trace": CopyFailureTrace\(trace\)') > 0, "★ 단추가 진단을 복사하지 않습니다")
    T.False(InStr(show, "CopyText") > 0, "★ 단추를 누르기 전에 복사합니다")
    T.Contains(show, "labels, labels.Length, labels.Length)", "★ Enter 나 Esc 가 [닫기] 가 아닙니다")
    copy := StripCommentLines(FuncBody("CopyFailureTrace"))
    T.True(InStr(copy, "clip.CopyText(text)") > 0)
    T.True(RegExMatch(copy, 'traceCopied"\) \. "``n``n" \. text') > 0, "★ 무엇을 복사했는지 보여 주지 않습니다")
    T.Contains(copy, "root.traceCopyFailed", "복사하지 못했는데 말하지 않습니다")
    for bad in ["FileAppend", "FileOpen", "Http", "Run("]
        T.False(InStr(copy, bad) > 0, "★ 진단 글이 클립보드 밖으로 나갑니다: " . bad)
}
T.Case("★ 진단 내용은 단추를 눌렀을 때만 복사하고 그대로 보여 준다", "F-160", CaseFailureTraceOnlyOnRequest)

ExitApp T.Summary()
