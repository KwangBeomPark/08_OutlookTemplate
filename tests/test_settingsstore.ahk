#Requires AutoHotkey v2.0

; ==============================================================================
; test_settingsstore.ahk - app/SettingsStore.ahk 검증
;
; 0.5.x 에는 [Automation] 섹션에 단계별 지연값이 전부 있었는데 1.0 재작성에서
; 하드코딩으로 후퇴했다. 이 파일이 그걸 되살린 것이다.
;
; ★ 안전 관련 핵심: ForwardKey 는 사용자가 settings.ini 를 손으로 고칠 수 있는 값이다.
;   거기에 발송 키를 적는 경로가 생기면 INV-01 이 무너진다.
;
; 계약 정본: step3b-settings 계약서 §5 (동작 계약 1~20)
; ==============================================================================

#Include TestHarness.ahk
#Include ..\src\infra\CsvStore.ahk
#Include ..\src\infra\WindowDriver.ahk
; SettingsStore 의 Channel 스키마가 UpdatePlan 의 정의를 읽는다 (먼저 포함해야 한다).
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
#Include ..\src\app\SettingsStore.ahk
#Include ..\src\domain\Models.ahk

T.Init("SettingsStore")

; INI 파일을 만들고 그걸 읽은 저장소를 돌려준다
LoadIni(text) {
    path := T.TempDir() . "\settings.ini"
    if (text != "")
        CsvStore.WriteTextAtomic(path, text)
    st := SettingsStore(path)
    st.Load()
    return st
}

HasWarningAbout(st, needle) {
    for w in st.Warnings {
        if InStr(w, needle)
            return true
    }
    return false
}

; ------------------------------------------------------------------------------
; 1. 기본값
; ------------------------------------------------------------------------------

CaseDefaultsWhenNoFile() {
    path := T.TempDir() . "\nope.ini"
    st := SettingsStore(path)
    st.Load()
    T.Equal(st.Get("TimingPreset"), "Balanced")
    T.Equal(st.Get("CcToBodyTabs"), 2)
    T.Equal(st.Get("ForwardKey"), "^f")
    T.Equal(st.Warnings.Length, 0, "파일이 없는 것은 경고 대상이 아닙니다")
    T.False(FileExist(path) != "", "Load 가 파일을 만들었습니다")
}
T.Case("파일이 없으면 전부 기본값이다", "F-110", CaseDefaultsWhenNoFile)

; 6단계에서 Engine 키가 사라졌다. 엔진이 하나뿐이라 고를 것이 없다.
CaseEngineKeyIsGone() {
    st := LoadIni("")
    T.False(st.Has("Engine"), "Engine 설정이 아직 스키마에 남아 있습니다")
    T.Throws(() => st.Get("Engine"), "", "사라진 Engine 키를 조용히 돌려줬습니다")
}
T.Case("Engine 설정은 더 이상 없다", "F-178", CaseEngineKeyIsGone)

; ★ 쓰던 PC 의 settings.ini 에는 Engine= 줄이 남아 있다. 그것 때문에 시작이
;   막히면 안 되고, 말없이 지워 버려도 안 된다 - 사용자가 쓴 줄은 보존한다.
CaseStaleEngineLineIsKeptAndIgnored() {
    st := LoadIni("[General]`nEngine=Legacy`nLanguage=ko`n[Automation]`nOutlookProfile=NewOutlook`nCcToBodyTabs=3`n")
    T.Equal(st.Get("CcToBodyTabs"), 3, "모르는 키 뒤에 오는 아는 키를 놓쳤습니다")
    T.Equal(st.Warnings.Length, 0, "모르는 키를 경고로 올렸습니다")
    text := st.ToIniText()
    T.Contains(text, "Engine=Legacy", "예전 Engine 줄을 지워 버렸습니다")
    ; ★ 1.4.2 에서 스키마에서 빠진 키도 옛 줄은 저장해도 남는다.
    ;   Language 는 화면 언어 기반(P0)에서 다시 스키마에 들어왔다 - 옛 Language=ko 는 이제 읽힌다.
    T.True(st.Has("Language"), "Language 가 스키마에 없습니다")
    T.Equal(st.Get("Language"), "ko", "옛 Language=ko 를 읽지 못했습니다")
    T.False(st.Has("OutlookProfile"), "OutlookProfile 이 아직 스키마에 남아 있습니다")
    T.Contains(text, "Language=ko", "예전 Language 줄을 지워 버렸습니다")
    T.Contains(text, "OutlookProfile=NewOutlook", "예전 OutlookProfile 줄을 지워 버렸습니다")
}
T.Case("예전 Engine= · Language= · OutlookProfile= 줄은 보존되고 무시된다", "F-178", CaseStaleEngineLineIsKeptAndIgnored)

CaseUnknownKeyThrows() {
    st := LoadIni("")
    T.Throws(() => st.Get("없는키"), "", "스키마에 없는 키를 조용히 돌려줬습니다")
}
T.Case("스키마에 없는 키를 읽으면 던진다", "F-110", CaseUnknownKeyThrows)

; ------------------------------------------------------------------------------
; 2. 값 검증 — 던지지 말고 되돌리고 경고
; ------------------------------------------------------------------------------

CaseIntClamped() {
    st := LoadIni("[Automation]`nCcToBodyTabs=99`n")
    ; 한도는 스키마에서 읽는다 (1.4.1 에 Bcc 보정을 합치며 6 -> 8 로 늘었다)
    T.Equal(st.Get("CcToBodyTabs"), SettingsStore.SpecFor("CcToBodyTabs").max
        , "범위를 벗어난 값을 클램핑하지 않았습니다")
    T.True(HasWarningAbout(st, "CcToBodyTabs"), "클램핑을 알리지 않았습니다")
}
T.Case("범위를 벗어난 정수는 클램핑하고 알린다", "F-111", CaseIntClamped)

CaseIntNonNumeric() {
    st := LoadIni("[Automation]`nCcToBodyTabs=둘`n")
    T.Equal(st.Get("CcToBodyTabs"), 2, "숫자가 아닌 값을 기본값으로 되돌리지 않았습니다")
    T.True(HasWarningAbout(st, "CcToBodyTabs"))
}
T.Case("숫자가 아닌 정수는 기본값으로 되돌린다", "F-111", CaseIntNonNumeric)

CaseEnumInvalid() {
    st := LoadIni("[Automation]`nTimingPreset=아주빠름`n")
    T.Equal(st.Get("TimingPreset"), "Balanced")
    T.True(HasWarningAbout(st, "TimingPreset"))
}
T.Case("목록 밖 enum 은 기본값으로 되돌린다", "F-111", CaseEnumInvalid)

; ★ 옛 채널 이름(GitHubPrivate)은 경고 없이 새 이름(GitHub)으로 읽는다 (1.4.0).
;   목록 밖이라고 기본값(Off)으로 떨어뜨리면 업데이트를 받던 PC 가 조용히 멈춘다.
CaseLegacyChannelAlias() {
    st := LoadIni("[Update]`nChannel=GitHubPrivate`n")
    T.Equal(st.Get("Channel"), "GitHub", "★ 옛 채널 이름이 새 이름으로 읽히지 않았습니다")
    T.False(HasWarningAbout(st, "Channel"), "사용자 잘못이 아닌데 경고를 올렸습니다")
    st2 := LoadIni("[Update]`nChannel=github`n")
    T.Equal(st2.Get("Channel"), "GitHub")
    ; ★ 1.4.1 에서 지운 사내 공유 폴더 채널은 꺼진 것으로 읽는다. 사용자 잘못이 아니다.
    st3 := LoadIni("[Update]`nChannel=LocalShare`nSharePath=\\server\share`nCheckIntervalHours=6`n")
    T.Equal(st3.Get("Channel"), "Off", "★ 지운 채널이 켜진 것으로 읽힙니다")
    T.False(HasWarningAbout(st3, "Channel"), "지운 채널 값에 경고를 올렸습니다")
}
T.Case("★ 옛 채널 이름을 새 이름으로 읽는다", "F-111", CaseLegacyChannelAlias)

CaseBoolForms() {
    T.True(LoadIni("[Automation]`nRestoreClipboard=1`n").Get("RestoreClipboard"))
    T.True(LoadIni("[Automation]`nRestoreClipboard=true`n").Get("RestoreClipboard"))
    T.True(LoadIni("[Automation]`nRestoreClipboard=yes`n").Get("RestoreClipboard"))
    T.False(LoadIni("[Automation]`nRestoreClipboard=0`n").Get("RestoreClipboard"))
    T.False(LoadIni("[Automation]`nRestoreClipboard=false`n").Get("RestoreClipboard"))
    T.False(LoadIni("[Automation]`nRestoreClipboard=no`n").Get("RestoreClipboard"))
}
T.Case("bool 은 여러 표기를 받는다", "F-111", CaseBoolForms)

CaseSetRejectsInvalid() {
    st := LoadIni("")
    T.Throws(() => st.Set("TimingPreset", "없는프리셋"))
    T.Throws(() => st.Set("CcToBodyTabs", "숫자아님"))
}
T.Case("Set 에 잘못된 값을 주면 던진다", "F-111", CaseSetRejectsInvalid)

; ------------------------------------------------------------------------------
; 3. ★★ ForwardKey — settings.ini 로 발송 키를 심는 경로를 막는다
; ------------------------------------------------------------------------------

RejectsKey(value) {
    st := LoadIni("[Automation]`nForwardKey=" . value . "`n")
    T.Equal(st.Get("ForwardKey"), "^f",
        "위험하거나 허용 목록 밖인 키를 받아들였습니다: " . value)
    T.True(HasWarningAbout(st, "ForwardKey"),
        "거부하면서 알리지 않았습니다: " . value)
}

CaseRejectsCtrlEnterInIni() {
    RejectsKey("^{Enter}")
}
T.Case("ForwardKey 에 Ctrl+Enter 를 적으면 거부한다", "F-112", CaseRejectsCtrlEnterInIni)

CaseRejectsAltSInIni() {
    RejectsKey("!s")
}
T.Case("ForwardKey 에 Alt+S 를 적으면 거부한다", "F-112", CaseRejectsAltSInIni)

CaseRejectsOutsideAllowlist() {
    RejectsKey("^n")
    RejectsKey("{Tab}")
}
T.Case("허용 목록 밖의 키는 거부한다", "F-112", CaseRejectsOutsideAllowlist)

CaseAcceptsAllowedForwardKeys() {
    T.Equal(LoadIni("[Automation]`nForwardKey=^f`n").Get("ForwardKey"), "^f")
    T.Equal(LoadIni("[Automation]`nForwardKey=^+f`n").Get("ForwardKey"), "^+f")
}
T.Case("허용 목록 안의 전달 키는 받는다", "F-112", CaseAcceptsAllowedForwardKeys)

; 설정에서 온 값도 발송 키 가드를 통과해야 한다는 것을 직접 확인
CaseGuardAgreesWithDriver() {
    st := LoadIni("")
    T.False(WindowDriver.IsSendKeystroke(st.Get("ForwardKey")),
        "기본 ForwardKey 가 발송 키로 판정됩니다")
}
T.Case("설정의 기본 전달 키는 발송 키가 아니다", "F-112", CaseGuardAgreesWithDriver)

; ------------------------------------------------------------------------------
; 4. 타이밍 프리셋
; ------------------------------------------------------------------------------

; 주의: 지역 변수를 't' 로 쓰면 테스트 클래스 'T' 와 충돌한다.
; AHK v2 는 변수명과 클래스명이 같은 이름공간이고 대소문자를 구분하지 않는다.
CasePresetFast() {
    tp := LoadIni("[Automation]`nTimingPreset=Fast`n").TimingProfile()
    T.Equal(tp.ForwardOpenMs, 600)
    T.Equal(tp.ClipboardRestoreMs, 500)
}
T.Case("Fast 프리셋 값", "F-113", CasePresetFast)

CasePresetSafe() {
    tp := LoadIni("[Automation]`nTimingPreset=Safe`n").TimingProfile()
    T.Equal(tp.ForwardOpenMs, 1500)
    T.Equal(tp.ClipboardRestoreMs, 1200)
}
T.Case("Safe 프리셋 값", "F-113", CasePresetSafe)

CasePresetBalancedIgnoresTimingSection() {
    st := LoadIni("[Automation]`nTimingPreset=Balanced`n[Timing]`nForwardOpenMs=55`n")
    T.Equal(st.TimingProfile().ForwardOpenMs, 900,
        "프리셋을 쓰는데 [Timing] 개별값이 끼어들었습니다")
}
T.Case("프리셋이면 [Timing] 섹션을 무시한다", "F-113", CasePresetBalancedIgnoresTimingSection)

CasePresetCustomUsesTimingSection() {
    st := LoadIni("[Automation]`nTimingPreset=Custom`n[Timing]`nForwardOpenMs=1234`nClipboardRestoreMs=777`n")
    tp := st.TimingProfile()
    T.Equal(tp.ForwardOpenMs, 1234, "Custom 인데 개별값을 안 썼습니다")
    T.Equal(tp.ClipboardRestoreMs, 777)
}
T.Case("Custom 이면 [Timing] 개별값을 쓴다", "F-113", CasePresetCustomUsesTimingSection)

CaseTimingClamped() {
    st := LoadIni("[Automation]`nTimingPreset=Custom`n[Timing]`nForwardOpenMs=999999`n")
    T.Equal(st.TimingProfile().ForwardOpenMs, 60000, "지연값 상한이 적용되지 않았습니다")
}
T.Case("지연값은 60000ms 로 제한된다", "F-113", CaseTimingClamped)

; ------------------------------------------------------------------------------
; 5. 저장과 왕복
; ------------------------------------------------------------------------------

CaseSaveLoadRoundTrip() {
    path := T.TempDir() . "\settings.ini"
    a := SettingsStore(path)
    a.Load()
    a.Set("TimingPreset", "Safe")
    a.Set("CcToBodyTabs", 3)
    a.Set("CcTabMs", 345)
    a.Save()

    b := SettingsStore(path)
    b.Load()
    T.Equal(b.Get("TimingPreset"), "Safe")
    T.Equal(b.Get("CcToBodyTabs"), 3)
    T.Equal(b.Get("CcTabMs"), 345)
    T.Equal(b.Warnings.Length, 0, "자기가 쓴 파일을 다시 읽는데 경고가 났습니다")
}
T.Case("저장하고 다시 읽으면 값이 보존된다", "F-114", CaseSaveLoadRoundTrip)

CaseUnknownKeysPreserved() {
    st := LoadIni("[Automation]`nTimingPreset=Fast`nMyOwnNote=건드리지마`n")
    text := st.ToIniText()
    T.Contains(text, "MyOwnNote", "손으로 적은 키가 저장 시 사라집니다")
    T.Contains(text, "건드리지마")
}
T.Case("모르는 키를 보존한다", "F-114", CaseUnknownKeysPreserved)

CaseWarningsIsCopy() {
    st := LoadIni("[Automation]`nCcToBodyTabs=99`n")
    n := st.Warnings.Length
    st.Warnings.Push("오염")
    T.Equal(st.Warnings.Length, n, "Warnings 가 내부 배열을 그대로 돌려줍니다")
}
T.Case("Warnings 는 사본이다", "F-114", CaseWarningsIsCopy)

; ------------------------------------------------------------------------------
; 6. 계층
; ------------------------------------------------------------------------------

CaseLayerRules() {
    src := FileRead(A_ScriptDir . "\..\src\app\SettingsStore.ahk", "UTF-8")
    T.False(RegExMatch(src, "im)^\s*#Include") > 0, "L2 에 #Include 가 있습니다")
    T.False(RegExMatch(src, "im)^\s*global\s") > 0, "전역 변수가 있습니다")
    T.False(RegExMatch(src, "i)(^|[^.\w])MsgBox\b") > 0, "L2 에 GUI 호출이 있습니다")
}
T.Case("L2 계층 규칙을 지킨다", "F-115", CaseLayerRules)

; ------------------------------------------------------------------------------
; 설정 범위를 두 번 적지 않는다 (F-115)
;
; ★ 1.4.1: 옛 settings.ini 를 이어받는다.
;   - 나눈 대기: 옛 FieldPasteMs · FieldCommitMs · TabTransitionMs 값이 새 이름들로 간다
;   - BccVisibleExtraTab 은 CcToBodyTabs 에 더하고 그 줄을 지운다. 지우지 않으면 저장 뒤
;     다시 읽을 때 또 더해져 Tab 이 계속 늘어난다
CaseLegacyTimingCarriesOver() {
    st := LoadIni("[Automation]`nTimingPreset=Custom`n[Timing]`nForwardOpenMs=700`nFieldPasteMs=40`nFieldCommitMs=300`nTabTransitionMs=333`n")
    T.Equal(st.Get("ForwardOpenMs"), 700)
    for key in ["ToPasteMs", "CcPasteMs", "BodyPasteMs"]
        T.Equal(st.Get(key), 40, "★ 옛 붙여넣기 대기를 이어받지 않았습니다: " . key)
    for key in ["ToCommitMs", "CcCommitMs"]
        T.Equal(st.Get(key), 300, "★ 옛 확정 대기를 이어받지 않았습니다: " . key)
    for key in ["CcTabMs", "BodyTabMs"]
        T.Equal(st.Get(key), 333, "★ 옛 칸 이동 대기를 이어받지 않았습니다: " . key)
    T.Equal(st.Warnings.Length, 0, "사용자 잘못이 아닌데 경고를 올렸습니다")

    ; 새 이름이 이미 있으면 옛 값으로 덮지 않는다
    st2 := LoadIni("[Timing]`nFieldPasteMs=40`nToPasteMs=77`n")
    T.Equal(st2.Get("ToPasteMs"), 77, "새 값을 옛 값으로 덮었습니다")
    T.Equal(st2.Get("CcPasteMs"), 40)
}
T.Case("★ 옛 대기 값을 단계별 새 이름으로 이어받는다", "F-151", CaseLegacyTimingCarriesOver)

CaseLegacyBccFoldsIntoTabCountOnce() {
    dir := T.TempDir() . "\bcc-fold"
    DirCreate(dir)
    path := dir . "\settings.ini"
    FileAppend("[Automation]`nCcToBodyTabs=2`nBccVisibleExtraTab=1`n", path, "UTF-8")
    st := SettingsStore(path)
    st.Load()
    T.Equal(st.Get("CcToBodyTabs"), 3, "★ Bcc 보정을 Tab 횟수에 더하지 않았습니다")
    st.Save()
    T.False(InStr(FileRead(path, "UTF-8"), "BccVisibleExtraTab") > 0, "★ 저장 뒤에도 옛 Bcc 줄이 남아 있습니다")
    again := SettingsStore(path)
    again.Load()
    T.Equal(again.Get("CcToBodyTabs"), 3, "★ 다시 읽을 때 Bcc 를 또 더했습니다")

    zero := LoadIni("[Automation]`nCcToBodyTabs=2`nBccVisibleExtraTab=0`n")
    T.Equal(zero.Get("CcToBodyTabs"), 2)
}
T.Case("★ 옛 Bcc 보정은 Tab 횟수에 한 번만 더해진다", "F-151", CaseLegacyBccFoldsIntoTabCountOnce)

; 프리셋마다 단계별 대기 10개가 다 있다. 하나라도 빠지면 그 단계가 0ms 로 돈다.
CasePresetsCoverEveryStep() {
    T.Equal(SettingsStore.TimingKeys.Length, 10)
    for name in ["fast", "balanced", "safe"] {
        p := SettingsStore.Presets[name]
        for key in SettingsStore.TimingKeys
            T.True(p.HasOwnProp(key), "★ 프리셋 " . name . " 에 " . key . " 가 없습니다")
    }
    T.False(IsObject(SettingsStore.SpecFor("BccVisibleExtraTab")), "지운 Bcc 설정이 스키마에 남아 있습니다")
}
T.Case("★ 프리셋은 단계별 대기를 전부 정한다", "F-151", CasePresetsCoverEveryStep)

; ------------------------------------------------------------------------------
; F-151. 문서가 **없는 설정**을 설명하지 않는다
;
; ★ SPEC.md §5.7 의 ini 예시에 적혀 있던 16개 키 중 **9개가 코드에 없었다**:
;   ComposeOpenTimeoutMs · RecipientDelimiter · ToEnter · ToTabDelay · CcEnter ·
;   CcTabDelay · CcEnterDelay · BodyPasteDelay · ClipboardRestoreDelay.
;   실제 스키마는 [Timing] 섹션에 **다른 이름 6개**를 쓴다. 그 문서를 읽고
;   settings.ini 에 그 줄을 적은 사람은 아무 일도 일어나지 않는 설정을 조정하면서
;   왜 안 되는지 모른다. 코드가 하지 않는 일을 문서가 말한 것이다
;   (문서와 코드가 어긋나는 결함이 문서 쪽에서 난 경우).
;
; ★ 그래서 **양방향**으로 못 박는다. 문서에만 있는 키도, 스키마에만 있는 키도 터진다.
;   섹션 이름까지 본다 - 맞는 키를 틀린 섹션에 적어 두면 똑같이 안 읽힌다.
; ------------------------------------------------------------------------------

; SPEC.md §5.7 의 ```ini 블록 본문
SpecIniBlock() {
    fence := Chr(96) . Chr(96) . Chr(96)
    text := FileRead(A_ScriptDir . "\..\docs\SPEC.md", "UTF-8")
    at := InStr(text, "### 5.7 ")
    if (!at)
        throw Error("SPEC.md 에서 §5.7 을 찾지 못했습니다")
    open := InStr(text, fence . "ini", , at)
    if (!open)
        throw Error("SPEC.md §5.7 에 ini 예시 블록이 없습니다")
    bodyAt := open + StrLen(fence . "ini")
    close := InStr(text, fence, , bodyAt)
    if (!close)
        throw Error("SPEC.md §5.7 의 ini 블록이 닫히지 않았습니다")
    return SubStr(text, bodyAt, close - bodyAt)
}

; 예시 블록 -> Map(키 -> 섹션 이름)
SpecIniKeys() {
    out := Map()
    out.CaseSense := "Off"
    section := ""
    loop parse SpecIniBlock(), "`n", "`r" {
        line := Trim(A_LoopField)
        if (line = "" || SubStr(line, 1, 1) = ";")
            continue
        if (SubStr(line, 1, 1) = "[") {
            section := Trim(line, "[]")
            continue
        }
        if (eq := InStr(line, "="))
            out[Trim(SubStr(line, 1, eq - 1))] := section
    }
    return out
}

CaseSpecIniMatchesSchema() {
    doc := SpecIniKeys()
    T.True(doc.Count > 0, "SPEC §5.7 의 ini 예시에서 키를 하나도 읽지 못했습니다")

    for key, section in doc {
        spec := SettingsStore.SpecFor(key)
        T.True(IsObject(spec),
            "★ SPEC §5.7 이 없는 설정을 설명합니다: " . key)
        if IsObject(spec)
            T.Equal(spec.section, section,
                "★ SPEC §5.7 의 " . key . " 가 틀린 섹션에 적혀 있습니다")
    }

    for s in SettingsStore.Schema {
        T.True(doc.Has(s.key),
            "★ SPEC §5.7 의 예시에 " . s.key . " 가 빠졌습니다")
    }
}
T.Case("SPEC §5.7 의 ini 예시가 스키마와 정확히 같다", "F-151", CaseSpecIniMatchesSchema)

CaseSpecDoesNotPromiseWorkspaceDir() {
    ; ★ WorkspaceDir 은 구현된 적이 없는데, SPEC §5.7 이 "설정 하나로 팀 공유
    ;   폴더로 옮길 수 있다" 고 적어 두었다. 그 한 줄이 공유 약속이 적힌 유일한
    ;   자리였다. 되살아나지 않게 못 박는다.
    T.True(SettingsStore.SpecFor("WorkspaceDir") = "",
        "스키마에 WorkspaceDir 이 생겼습니다 - 문서도 같이 고치세요")
    T.False(SpecIniKeys().Has("WorkspaceDir"),
        "★ SPEC §5.7 의 예시에 WorkspaceDir 이 다시 들어왔습니다")
}
T.Case("없는 WorkspaceDir 을 문서가 약속하지 않는다", "F-151",
    CaseSpecDoesNotPromiseWorkspaceDir)

; ★ 채널 허용 값 · 옛 이름 별칭의 정본은 UpdatePlan 하나다. 스키마가 따로 베껴 두면 어긋난다.
CaseChannelDefinitionHasOneSource() {
    spec := SettingsStore.SpecFor("Channel")
    T.ArrayEqual(spec.options, UpdatePlan.Channels)
    T.True(spec.aliases == UpdatePlan.ChannelAliases, "스키마가 별칭을 따로 들고 있습니다")
    st := LoadIni("[Update]`nChannel=GitHubPrivate`n")
    T.Equal(st.Get("Channel"), "GitHub")
    st := LoadIni("[Update]`nChannel=LocalShare`n")
    T.Equal(st.Get("Channel"), "Off")
    T.Equal(st.Warnings.Length, 0)
}
T.Case("채널 허용 값과 별칭은 UpdatePlan 한 곳에서 온다", "F-111", CaseChannelDefinitionHasOneSource)

ExitApp T.Summary()
