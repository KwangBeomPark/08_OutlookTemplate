#Requires AutoHotkey v2.0

; ==============================================================================
; test_apppaths.ahk - infra/AppPaths.ahk 검증
;
; 둘 다 **첫 실행에만 도는 코드**다. 그래서 평소에는 아무도 보지 않고, 틀려도
; 한참 뒤에야 드러난다. 실제로 둘 다 조용히 틀려 있었다:
;
;   - AppPaths 의 전신(AppConfig.CopyDirectoryContents)은 시드 경로에 "..\" 가
;     들어가면 파일 이름 앞을 잘라서 복사했다. 실제 UserSetting 폴더에
;     csv · sv · nts.csv · es\ 라는 고아 파일이 그렇게 생겼다.
;   - v0.5 INI 이관은 아무 데서도 불리지 않았고, 그래서 **형식을 잘못 읽는다는 것이
;     드러난 적이 없었다.** 6단계에서 배선한 순간 첫 설치를 망가뜨렸고 1.1.1 에서
;     제거했다. 다시 붙지 않도록 §5 가 지킨다.
;
; 어느 테스트도 실제 UserSetting 을 보지 않는다. 전부 T.TempDir() 안에서 논다.
; ==============================================================================

#Include TestHarness.ahk
#Include ..\src\infra\CsvStore.ahk
#Include ..\src\domain\I18n.ahk
#Include ..\src\domain\StringsCore.ahk
#Include ..\src\domain\StringsSettings.ahk
#Include ..\src\domain\StringsPreview.ahk
#Include ..\src\domain\StringsRoot.ahk
#Include ..\src\domain\StringsWorkbook.ahk
#Include ..\src\domain\StringsData.ahk
#Include ..\src\domain\StringsDomain.ahk
#Include ..\src\infra\AppPaths.ahk

T.Init("AppPaths")

global AppPathsSrc := A_ScriptDir . "\..\src\infra\AppPaths.ahk"

; 시드 폴더 하나를 만든다. 이름이 긴 파일을 섞어야 앞이 잘리는 것이 드러난다.
MakeSeed(dir) {
    if !DirExist(dir)
        DirCreate(dir)
    DirCreate(dir . "\bodies")
    ; ★ 표 이름을 여기 박지 않는다. AppPaths 자신이 아는 목록을 쓴다 -
    ;   이름이 또 바뀔 때 이 파일을 고치는 것을 잊어버리지 않게.
    for name in AppPaths.NewTables
        FileAppend("seq`tname", dir . "\" . name, "UTF-8")
    FileAppend("<html></html>", dir . "\bodies\BODY1.html", "UTF-8")
    return dir
}

; 주석을 걷어낸 코드만. 주석에 적힌 이름 때문에 계층 검사가 거짓으로 실패하면,
; 다음 사람은 주석을 지워서 테스트를 통과시키게 된다 - 설명을 잃는 쪽이 더 나쁘다.
CodeOnly(src) {
    out := ""
    for line in StrSplit(src, "`n") {
        if (SubStr(Trim(line), 1, 1) = ";")
            continue
        out .= line . "`n"
    }
    return out
}

; ------------------------------------------------------------------------------
; 1. 경로 정규화
; ------------------------------------------------------------------------------

CaseCanonResolvesDotDot() {
    base := T.TempDir()
    DirCreate(base . "\a")
    got := AppPaths.Canon(base . "\a\..\b")
    T.Equal(got, base . "\b", "..\ 가 풀리지 않았습니다")
}
T.Case("Canon 이 ..\ 를 푼다", "F-180", CaseCanonResolvesDotDot)

CaseCanonWorksOnMissingPath() {
    ; 디스크를 보지 않으므로 없는 경로에도 쓸 수 있어야 한다
    ; (설정 폴더는 아직 만들어지기 전에 경로부터 정한다).
    base := T.TempDir()
    T.NoThrow(() => AppPaths.Canon(base . "\nope\..\nope2"),
        "없는 경로에서 Canon 이 던집니다")
}
T.Case("Canon 은 없는 경로에도 쓸 수 있다", "F-180", CaseCanonWorksOnMissingPath)

; ------------------------------------------------------------------------------
; 2. ★ 시드 복사 - 파일 이름이 잘리지 않는다
; ------------------------------------------------------------------------------

; ★ 이것이 이 파일의 핵심이다.
;   loop files 가 주는 A_LoopFileFullPath 는 "..\" 가 **이미 풀린** 경로다.
;   정규화하지 않은 sourceDir 의 길이로 잘라내면 그 차이만큼 이름 앞이 잘린다.
;   소스 트리에서 시드 경로가 "...\src\..\templates\default_data" 였을 때
;   딱 7글자가 밀려서 menus.csv 가 sv 로, templates\ 가 es\ 로 복사됐다.
CaseCopySurvivesDotDotInSourcePath() {
    base := T.TempDir()
    MakeSeed(base . "\seed")
    DirCreate(base . "\src")
    dest := base . "\UserSetting"

    ; 실제로 겪은 모양 그대로: 중간에 "src\..\" 가 끼어 있는 시드 경로
    AppPaths.CopyMissingFiles(base . "\src\..\seed", dest)

    for name in AppPaths.NewTables {
        T.True(FileExist(dest . "\" . name) != "",
            "★ 복사된 파일 이름이 잘렸습니다. " . name . " 가 없습니다")
    }
    T.True(FileExist(dest . "\bodies\BODY1.html") != "",
        "★ 하위 폴더 이름이 잘렸습니다")

    ; 잘린 이름으로 생긴 고아가 없어야 한다 (실제로 남아 있던 것들)
    for orphan in ["sv", "csv", "nts.csv", "es"] {
        T.True(FileExist(dest . "\" . orphan) = "",
            "★ 이름이 잘린 고아 파일이 생겼습니다: " . orphan)
    }
}
T.Case("★ 시드 경로에 ..\ 가 있어도 파일 이름이 안 잘린다", "F-180", CaseCopySurvivesDotDotInSourcePath)

CaseCopyKeepsExistingFiles() {
    base := T.TempDir()
    seed := MakeSeed(base . "\seed")
    dest := base . "\UserSetting"
    DirCreate(dest)
    FileAppend("사용자가 고친 것", dest . "\" . AppPaths.NewTables[2], "UTF-8")

    AppPaths.CopyMissingFiles(seed, dest)

    T.Contains(FileRead(dest . "\" . AppPaths.NewTables[2], "UTF-8"), "사용자가 고친 것",
        "★ 시드가 사용자의 설정을 덮어썼습니다")
    T.True(FileExist(dest . "\" . AppPaths.NewTables[4]) != "", "없는 파일은 채웠어야 합니다")
}
T.Case("★ 이미 있는 파일은 덮어쓰지 않는다", "F-180", CaseCopyKeepsExistingFiles)

CaseCopyCountsOnlyWhatItWrote() {
    base := T.TempDir()
    seed := MakeSeed(base . "\seed")
    dest := base . "\UserSetting"

    first := AppPaths.CopyMissingFiles(seed, dest)
    ; ★ 개수를 박지 않는다. 시드에 있는 만큼 복사되었는지를 본다 -
    ;   시드 구성이 바뀔 때마다 이 숫자를 고치게 되면 언젠가 빼먹는다.
    seedCount := 0
    loop files seed . "\*.*", "R"
        seedCount++
    T.True(seedCount > 0, "시드가 비어 있습니다")
    T.Equal(first, seedCount, "시드에 있는 만큼 복사되지 않았습니다")

    second := AppPaths.CopyMissingFiles(seed, dest)
    T.Equal(second, 0, "두 번째 복사가 파일을 또 썼습니다")
}
T.Case("두 번 돌려도 같은 결과다", "F-180", CaseCopyCountsOnlyWhatItWrote)

CaseCopyRejectsMissingSeed() {
    base := T.TempDir()
    T.Throws(() => AppPaths.CopyMissingFiles(base . "\없는폴더", base . "\dest"),
        "예시 파일이 없습니다", "없는 시드 폴더를 조용히 넘어갔습니다")
}
T.Case("없는 시드 폴더는 던진다", "F-180", CaseCopyRejectsMissingSeed)

; ------------------------------------------------------------------------------
; 3. 설정 폴더가 "채워져 있다" 는 판단
; ------------------------------------------------------------------------------

CaseLooksPopulatedAcceptsBothFormats() {
    base := T.TempDir()
    DirCreate(base . "\csvOnly")
    FileAppend("x", base . "\csvOnly\menus.csv", "UTF-8")
    DirCreate(base . "\oneTable")
    FileAppend("x", base . "\oneTable\menus_current.tsv", "UTF-8")
    DirCreate(base . "\allFour")
    for name in AppPaths.NewTables
        FileAppend("x", base . "\allFour\" . name, "UTF-8")
    DirCreate(base . "\empty")

    ; ★ 1.1.5 부터 .csv 는 표식이 아니다. 옛 형식만 있는 폴더는 비어 있는 것으로
    ;   보고 시드를 깔아 준다. 그래야 새로 설치한 사람이 빈 화면을 만나지 않는다.
    T.False(AppPaths.LooksPopulated(base . "\csvOnly"),
        "★ 옛 .csv 만 있는 폴더를 채워졌다고 봅니다. 이제 .tsv 만 표식입니다")

    ; ★★ **네 장이 다 있어야 채워진 것이다.** 한 장만 보면 반쯤 채워진 폴더가
    ;    통과하고, Repository 는 네 장을 요구하므로 열리지 않는다. 시드에서 빠진
    ;    한 장을 채워 주는 쪽이 맞다.
    T.False(AppPaths.LooksPopulated(base . "\oneTable"),
        "★ 한 장만 있는 폴더를 채워졌다고 봅니다. 반쯤 채워진 폴더는 열리지 않습니다")
    T.True(AppPaths.LooksPopulated(base . "\allFour"), "새 .tsv 네 장을 못 알아봅니다")
    T.False(AppPaths.LooksPopulated(base . "\empty"), "빈 폴더를 채워진 것으로 봤습니다")
}
T.Case("★ 설정 폴더 판단은 .tsv 네 장을 다 본다", "F-180",
    CaseLooksPopulatedAcceptsBothFormats)

CaseMarkersMatchTheLiveTables() {
    ; ★ 표식 목록과 라이브 표 목록이 어긋나면, 한쪽은 "채워졌다" 고 하고
    ;   다른 쪽은 "파일이 없다" 고 한다. 같아야 한다.
    T.ArrayEqual(AppPaths.Markers, AppPaths.NewTables,
        "★ 표식 목록이 라이브 표 목록과 다릅니다")
}
T.Case("표식 목록은 라이브 표 목록과 같다", "F-180", CaseMarkersMatchTheLiveTables)

; ------------------------------------------------------------------------------
; 4. 계층 규칙 (L0: #Include 금지, 전역 금지, 설정 내용 모름)
; ------------------------------------------------------------------------------

CaseAppPathsLayerRules() {
    src := FileRead(AppPathsSrc, "UTF-8")
    T.False(RegExMatch(src, "im)^\s*#Include") > 0, "L0 에 #Include 가 있습니다")
    T.False(RegExMatch(src, "im)^\s*global\s") > 0, "L0 에 전역 변수가 있습니다")

    ; 폴더와 파일 복사까지만 한다. 설정을 해석하거나 사람에게 말을 걸면
    ; 그것은 위 계층의 일을 가져온 것이다.
    code := CodeOnly(src)
    for name in ["Catalog", "MenuRow", "Repository", "MsgBox", "Gui("] {
        T.False(InStr(code, name) > 0,
            "AppPaths 가 제 일이 아닌 것을 압니다: " . name)
    }
}
T.Case("AppPaths 는 L0 규칙을 지킨다", "F-180", CaseAppPathsLayerRules)

; ------------------------------------------------------------------------------
; 5. ★ v0.5 INI 이관은 제거됐다 (1.1.1). 다시 붙이지 못하게 막는다.
;
;    그 변환기는 실제 v0.5 파일 형식을 잘못 읽었다. 진짜 파일에서 메뉴 항목은
;    "규칙ID|사람이름" 이고 진짜 수신자는 [Rule.*] 섹션에 있는데, 변환기는 그것을
;    "이메일|그룹" 으로 읽고 [Rule.*] 은 보지도 않았다. 결과는 존재하지 않는
;    토큰만 가득한 설정이었고, 첫 설치에서 전달 기능이 아예 뜨지 못했다.
;
;    아무도 부르지 않아 틀린 채로 오래 버텼다. 배선한 순간 사고가 났으므로,
;    "쓰이지 않는 코드를 살려 두면 언젠가 누가 켠다" 는 사례로 남긴다.
; ------------------------------------------------------------------------------

CaseLegacyImportIsGone() {
    T.True(FileExist(A_ScriptDir . "\..\src\app\LegacyImport.ahk") = "",
        "★ v0.5 이관 파일이 돌아왔습니다. 그 변환기는 형식을 잘못 읽습니다")
}
T.Case("★ v0.5 이관 파일이 없다", "F-5", CaseLegacyImportIsGone)

; 소스 어디에서도 부르지 않아야 한다. 파일만 지우고 호출이 남으면 로드가 깨진다.
CaseNothingCallsTheImport() {
    hits := []
    loop files A_ScriptDir . "\..\src\*.ahk", "R" {
        text := FileRead(A_LoopFileFullPath, "UTF-8")
        if InStr(CodeOnly(text), "LegacyImport")
            hits.Push(A_LoopFileName)
    }
    T.Equal(hits.Length, 0,
        "★ 아직 이관을 부르는 곳이 있습니다: " . (hits.Length ? hits[1] : ""))
}
T.Case("★ 아무 데서도 이관을 부르지 않는다", "F-5", CaseNothingCallsTheImport)

; ★ 이것이 사고의 핵심이었다. 이관이 먼저 돌아 설정 파일을 만들어 버리면
;   AppPaths 는 "이미 채워져 있다" 고 판단하고 **멀쩡한 기본값을 쓰지 않는다.**
;   이제 빈 폴더는 언제나 시드로 채워진다.
CaseEmptyFolderAlwaysGetsSeeded() {
    base := T.TempDir()
    seed := MakeSeed(base . "\seed")
    dest := base . "\UserSetting"

    T.False(AppPaths.LooksPopulated(dest), "전제가 깨졌습니다 - 폴더가 비어 있어야 합니다")
    AppPaths.CopyMissingFiles(seed, dest)
    T.True(AppPaths.LooksPopulated(dest), "★ 빈 폴더가 시드로 채워지지 않았습니다")
    T.Contains(CsvStore.ReadText(dest . "\" . AppPaths.NewTables[2]), "seq",
        "시드 내용이 들어가지 않았습니다")
}
T.Case("★ 빈 설정 폴더는 언제나 시드로 채워진다", "F-5", CaseEmptyFolderAlwaysGetsSeeded)


; ------------------------------------------------------------------------------
; LeftoverLegacyFiles - 치워도 되는 옛 .csv 찾기 (APP-05)
;
; ★ 읽히는 파일을 치우면 설정이 통째로 사라진다. 네 장이 다 있을 때만 고른다.
; ------------------------------------------------------------------------------

SeedTables(dir, names) {
    for n in names
        FileAppend("x`r`n", dir . "\" . n, "UTF-8")
}

CaseLeftoverNeedsAllFourTsv() {
    dir := T.TempDir()
    SeedTables(dir, ["menus.csv", "recipients.csv", "bodies.csv"])
    T.Equal(AppPaths.LeftoverLegacyFiles(dir).Length, 0,
        "★ .tsv 가 하나도 없는데 치우려 합니다")

    SeedTables(dir, ["menuLevel_current.tsv", "menus_current.tsv", "emailGroup_current.tsv"])
    T.Equal(AppPaths.LeftoverLegacyFiles(dir).Length, 0,
        "★ .tsv 가 세 장뿐인데 치우려 합니다")

    SeedTables(dir, ["bodies_current.tsv"])
    T.Equal(AppPaths.LeftoverLegacyFiles(dir).Length, 3,
        "네 장이 다 있는데 옛 파일을 못 찾았습니다")
}
T.Case("★ .tsv 네 장이 다 있을 때만 옛 파일을 고른다", "APP-05", CaseLeftoverNeedsAllFourTsv)

CaseLeftoverSkipsSubfolders() {
    ; 본문 HTML 은 templates\ 안에 있다. 하위 폴더까지 쓸면 본문이 날아간다.
    dir := T.TempDir()
    SeedTables(dir, ["menuLevel_current.tsv", "menus_current.tsv", "emailGroup_current.tsv", "bodies_current.tsv", "menus.csv"])
    DirCreate(dir . "\templates")
    FileAppend("<p>x</p>", dir . "\templates\emailBody01.html", "UTF-8")
    FileAppend("a,b`r`n", dir . "\templates\nested.csv", "UTF-8")

    got := AppPaths.LeftoverLegacyFiles(dir)
    T.Equal(got.Length, 1, "바로 아래의 .csv 하나만 골라야 합니다")
    T.Contains(got[1], "menus.csv")
    T.NotEqual(FileExist(dir . "\templates\nested.csv"), "",
        "★ 하위 폴더의 파일을 목록에 넣었습니다")
}
T.Case("★ 하위 폴더는 보지 않는다", "APP-05", CaseLeftoverSkipsSubfolders)

CaseLeftoverEmptyWhenNothingOld() {
    dir := T.TempDir()
    SeedTables(dir, ["menuLevel_current.tsv", "menus_current.tsv", "emailGroup_current.tsv", "bodies_current.tsv"])
    T.Equal(AppPaths.LeftoverLegacyFiles(dir).Length, 0, "치울 것이 없어야 합니다")
    T.Equal(AppPaths.LeftoverLegacyFiles("").Length, 0)
    T.Equal(AppPaths.LeftoverLegacyFiles(dir . "\없는폴더").Length, 0)
}
T.Case("치울 것이 없으면 빈 목록이다", "APP-05", CaseLeftoverEmptyWhenNothingOld)


; ------------------------------------------------------------------------------
; 표 이름 바뀜: 옛 이름 설정을 조용히 옮긴다 (APP-06)
;
; ★ 쓰던 설정이 묻히면 안 된다. 이름을 바꾼 것은 우리 사정이지 사용자 잘못이 아니다.
; ------------------------------------------------------------------------------

CaseOldNamesAreMovedToNew() {
    dir := T.TempDir()
    for old in ["levels.tsv", "menus.tsv", "groups.tsv", "bodies.tsv"]
        FileAppend("x`r`n", dir . "\" . old, "UTF-8")

    T.Equal(AppPaths.MigrateTableNames(dir), 4, "네 장이 다 옮겨져야 합니다")
    for fresh in AppPaths.NewTables
        T.NotEqual(FileExist(dir . "\" . fresh), "", fresh . " 이 없습니다")
    for old in ["levels.tsv", "menus.tsv", "groups.tsv", "bodies.tsv"]
        T.Equal(FileExist(dir . "\" . old), "", "★ 옛 이름이 남아 있습니다: " . old)
}
T.Case("★ 옛 이름 설정이 새 이름으로 옮겨진다", "APP-06", CaseOldNamesAreMovedToNew)

CaseNewNameIsNeverOverwritten() {
    ; ★ 둘 다 있으면 새 이름이 진짜다. 덮어쓰면 설정이 사라진다.
    dir := T.TempDir()
    FileAppend("옛것`r`n", dir . "\menus.tsv", "UTF-8")
    FileAppend("새것`r`n", dir . "\menus_current.tsv", "UTF-8")

    AppPaths.MigrateTableNames(dir)
    body := FileRead(dir . "\menus_current.tsv", "UTF-8")
    T.Contains(body, "새것", "★ 옛 파일이 새 파일을 덮어썼습니다")
    T.NotEqual(FileExist(dir . "\menus.tsv"), "", "덮어쓰지 못했으면 옛것은 그대로 둬야 합니다")
}
T.Case("★ 새 이름이 이미 있으면 덮어쓰지 않는다", "APP-06", CaseNewNameIsNeverOverwritten)

CaseMigrateIsSafeOnEmptyFolder() {
    dir := T.TempDir()
    T.Equal(AppPaths.MigrateTableNames(dir), 0, "옮길 것이 없어야 합니다")
    T.Equal(AppPaths.MigrateTableNames(""), 0)
    T.Equal(AppPaths.MigrateTableNames(dir . "\없는폴더"), 0)
}
T.Case("옮길 것이 없으면 아무 일도 하지 않는다", "APP-06", CaseMigrateIsSafeOnEmptyFolder)

CaseResolveFindsOldNamedSettings() {
    ; ★ Resolve 가 이름을 옮긴 뒤에 "비어 있나" 를 봐야 한다. 순서가 반대면
    ;   쓰던 설정을 놔두고 시드를 덮어 깐다.
    src := FileRead(A_ScriptDir . "\..\src\infra\AppPaths.ahk", "UTF-8")
    pos := InStr(src, "static Prepare(target, seed) {")
    T.True(pos > 0, "Resolve 를 찾지 못했습니다")
    body := SubStr(src, pos, 2600)
    mPos := InStr(body, "MigrateTableNames(")
    lPos := InStr(body, "LooksPopulated(")
    T.True(mPos > 0, "★ Resolve 가 이름을 옮기지 않습니다")
    T.True(mPos < lPos, "★ 비어 있나 보기 전에 이름부터 옮겨야 합니다")
}
T.Case("★ Resolve 는 이름을 먼저 옮긴다", "APP-06", CaseResolveFindsOldNamedSettings)


; ------------------------------------------------------------------------------
; 프리셋 찾기 (APP-07)
;
; 폴더 이름 = 표 이름에서 "_" 앞부분. 파일을 어디에 둘지 외울 것이 없어야 한다.
; ------------------------------------------------------------------------------

CasePresetKindComesFromTableName() {
    T.Equal(AppPaths.PresetKindFor("emailGroup_current.tsv"), "emailGroup")
    T.Equal(AppPaths.PresetKindFor("menuLevel_current.tsv"), "menuLevel")
    T.Equal(AppPaths.PresetKindFor("menus_current.tsv"), "menus")
    T.Equal(AppPaths.PresetKindFor("bodies_current.tsv"), "bodies")
    ; "_" 가 없으면 확장자만 뗀다
    T.Equal(AppPaths.PresetKindFor("menus.tsv"), "menus")
    T.Equal(AppPaths.PresetKindFor(""), "")
}
T.Case("표 이름에서 폴더 이름을 뽑는다", "APP-07", CasePresetKindComesFromTableName)

CasePresetFilesAreListedByName() {
    dir := T.TempDir()
    kindDir := dir . "\presets\emailGroup"
    DirCreate(kindDir)
    for n in ["emailGroup_zulu.tsv", "emailGroup_alpha.tsv", "emailGroup_mike.tsv"]
        FileAppend("group_id`temail`r`n", kindDir . "\" . n, "UTF-8")
    FileAppend("x", kindDir . "\readme.txt", "UTF-8")      ; .tsv 아닌 것은 무시

    got := AppPaths.PresetFiles(dir, "emailGroup_current.tsv")
    T.Equal(got.Length, 3, ".tsv 세 개만 나와야 합니다")
    ; ★ 차례가 안정적이어야 한다. 폴더 순서는 OS 가 정하므로 믿지 않는다.
    T.Equal(got[1].Name, "emailGroup_alpha")
    T.Equal(got[2].Name, "emailGroup_mike")
    T.Equal(got[3].Name, "emailGroup_zulu")
    T.NotEqual(FileExist(got[1].Path), "", "경로가 실제 파일을 가리켜야 합니다")
}
T.Case("프리셋 파일을 이름순으로 돌려준다", "APP-07", CasePresetFilesAreListedByName)

CasePresetFolderIsOptional() {
    dir := T.TempDir()
    T.Equal(AppPaths.PresetFiles(dir, "menus_current.tsv").Length, 0,
        "폴더가 없으면 빈 목록이어야 합니다")
    T.Equal(AppPaths.PresetFiles("", "menus_current.tsv").Length, 0)
    T.Equal(AppPaths.PresetFiles(dir, "").Length, 0)
}
T.Case("프리셋 폴더는 없어도 된다", "APP-07", CasePresetFolderIsOptional)

CasePresetDirsDoNotCollide() {
    ; 표마다 다른 폴더를 봐야 한다. 섞이면 엉뚱한 표를 읽는다.
    dir := T.TempDir()
    seen := Map()
    for name in AppPaths.NewTables {
        one := name
        d := AppPaths.PresetDirFor(dir, one)
        T.False(seen.Has(d), "★ 두 표가 같은 프리셋 폴더를 가리킵니다: " . d)
        seen[d] := true
    }
}
T.Case("★ 표마다 프리셋 폴더가 다르다", "APP-07", CasePresetDirsDoNotCollide)


; ------------------------------------------------------------------------------
; 8. 프리셋 이름 규칙 (APP-08)
; ------------------------------------------------------------------------------

CasePresetNameRejectsUnusable() {
    T.False(AppPaths.PresetNameProblem("재무매니저") != "",
        "멀쩡한 이름을 거부했습니다")

    T.True(AppPaths.PresetNameProblem("") != "", "빈 이름을 받았습니다")
    T.True(AppPaths.PresetNameProblem("   ") != "", "공백만 있는 이름을 받았습니다")

    ; 윈도우가 못 쓰는 글자 — 하나하나 다 본다. 하나라도 새면 파일이 안 만들어진다.
    for ch in StrSplit("\/:*?<>|", "") {
        T.True(AppPaths.PresetNameProblem("영업" . ch . "관리") != "",
            "파일 이름에 못 쓰는 글자를 받았습니다: " . ch)
    }
    T.True(AppPaths.PresetNameProblem('영업"관리') != "", "따옴표를 받았습니다")

    ; 앞뒤 점은 윈도우가 조용히 지운다. 지운 뒤 이름이 달라지면 사용자가 혼란스럽다.
    T.True(AppPaths.PresetNameProblem(".영업") != "", "앞에 점이 있는 이름을 받았습니다")
    T.True(AppPaths.PresetNameProblem("영업.") != "", "뒤에 점이 있는 이름을 받았습니다")

    T.True(AppPaths.PresetNameProblem(StrReplace(Format("{:41}", ""), " ", "가")) != "",
        "너무 긴 이름을 받았습니다")
}
T.Case("프리셋 이름: 파일로 쓸 수 없는 것을 거부한다", "APP-08", CasePresetNameRejectsUnusable)

CasePresetNameRejectsReserved() {
    ; ★ 앱이 직접 쓰는 이름이다. 사람이 이것으로 지으면 나중에 앱이 덮어쓴다.
    for word in AppPaths.ReservedPresetNames {
        T.True(AppPaths.PresetNameProblem(word) != "",
            "예약된 이름을 받았습니다: " . word)
        T.True(AppPaths.PresetNameProblem(StrUpper(word)) != "",
            "예약된 이름을 대문자로 적으면 통과합니다: " . word)
    }
    ; 예약어가 **들어 있는** 것은 괜찮다. 같을 때만 막는다.
    T.Equal(AppPaths.PresetNameProblem("current설정"), "",
        "예약어를 품은 이름까지 막았습니다")
}
T.Case("★ 프리셋 이름: 앱이 쓰는 이름을 막는다", "APP-08", CasePresetNameRejectsReserved)

CasePresetFileNameAddsPrefixOnce() {
    T.Equal(AppPaths.PresetFileName("emailGroup_current.tsv", "재무매니저"),
        "emailGroup_재무매니저.tsv", "접두어를 붙이지 못했습니다")

    ; ★ 사용자가 접두어까지 적어도 두 번 붙지 않는다.
    T.Equal(AppPaths.PresetFileName("emailGroup_current.tsv", "emailGroup_재무매니저"),
        "emailGroup_재무매니저.tsv", "접두어가 두 번 붙었습니다")

    ; 대소문자가 달라도 같은 접두어로 본다.
    T.Equal(AppPaths.PresetFileName("emailGroup_current.tsv", "EMAILGROUP_재무"),
        "emailGroup_재무.tsv", "대소문자가 다른 접두어를 못 알아봤습니다")

    ; 접두어만 적으면 남는 이름이 없다.
    T.Equal(AppPaths.PresetFileName("emailGroup_current.tsv", "emailGroup_"), "",
        "이름이 비는데도 파일 이름을 만들었습니다")
    T.Equal(AppPaths.PresetFileName("emailGroup_current.tsv", ""), "",
        "빈 이름으로 파일 이름을 만들었습니다")
}
T.Case("★ 프리셋 파일 이름: 접두어는 한 번만", "APP-08", CasePresetFileNameAddsPrefixOnce)

; ------------------------------------------------------------------------------
; 9. 자동 스냅샷 (APP-09)
; ------------------------------------------------------------------------------

CaseSnapshotStampIsSortableToTheSecond() {
    s := AppPaths.NewSnapshotStamp()
    T.Equal(StrLen(s), 15, "날짜시각 꼴이 yyyyMMdd-HHmmss 가 아닙니다: " . s)
    T.True(RegExMatch(s, "^\d{8}-\d{6}$") > 0, "숫자와 하이픈만 있어야 합니다: " . s)
}
T.Case("스냅샷 이름은 초까지 넣어 겹치지 않는다", "APP-09", CaseSnapshotStampIsSortableToTheSecond)

CaseSnapshotPathsSitUnderPresets() {
    base := T.TempDir()
    T.Equal(AppPaths.SnapshotsDir(base), base . "\presets\_snapshots",
        "스냅샷 폴더 자리가 다릅니다")
    T.Equal(AppPaths.SnapshotDir(base, "20261111-063045"),
        base . "\presets\_snapshots\20261111-063045", "한 벌 폴더 자리가 다릅니다")
    T.Equal(AppPaths.AsInstalledDir(base), base . "\presets\_asinstalled",
        "공장 상태 폴더 자리가 다릅니다")

    T.Equal(AppPaths.SnapshotsDir(""), "", "빈 폴더로 경로를 만들었습니다")
    T.Equal(AppPaths.SnapshotDir(base, ""), "", "빈 날짜시각으로 경로를 만들었습니다")
}
T.Case("스냅샷 경로는 presets 아래에 있다", "APP-09", CaseSnapshotPathsSitUnderPresets)

CaseSnapshotSetsNewestFirst() {
    base := T.TempDir()
    T.Equal(AppPaths.SnapshotSets(base).Length, 0, "폴더가 없는데 목록이 나왔습니다")

    for stamp in ["20261101-010101", "20261115-091203", "20261111-063045"]
        DirCreate(AppPaths.SnapshotDir(base, stamp))

    got := AppPaths.SnapshotSets(base)
    T.Equal(got.Length, 3, "한 벌 개수가 다릅니다")
    T.Equal(got[1].Stamp, "20261115-091203", "최신이 맨 앞에 오지 않습니다")
    T.Equal(got[3].Stamp, "20261101-010101", "가장 오래된 것이 맨 뒤에 오지 않습니다")
}
T.Case("★ 스냅샷 한 벌은 최신이 먼저다", "APP-09", CaseSnapshotSetsNewestFirst)

; ★ 이것이 이 설계가 돌아가는 이유다. 자동 스냅샷이 수십 개 쌓여도 고르는 목록은
;   깨끗하게 유지된다 - PresetFiles 가 presets\<표>\ 만 훑기 때문이다.
CaseSnapshotsAreInvisibleToThePicker() {
    base := T.TempDir()
    kindDir := AppPaths.PresetDirFor(base, "menus_current.tsv")
    DirCreate(kindDir)
    FileAppend("seq`tlevel1", kindDir . "\menus_영업관리.tsv", "UTF-8")

    ; 스냅샷 세 벌과 공장 상태 한 벌을 깔아 둔다
    for stamp in ["20261101-010101", "20261111-063045", "20261115-091203"] {
        d := AppPaths.SnapshotDir(base, stamp)
        DirCreate(d)
        FileAppend("seq`tlevel1", d . "\menus_current.tsv", "UTF-8")
    }
    DirCreate(AppPaths.AsInstalledDir(base))
    FileAppend("seq`tlevel1", AppPaths.AsInstalledDir(base) . "\menus_current.tsv", "UTF-8")

    files := AppPaths.PresetFiles(base, "menus_current.tsv")
    T.Equal(files.Length, 1,
        "고르는 목록에 앱이 관리하는 파일이 섞였습니다")
    T.Equal(files[1].Name, "menus_영업관리",
        "사람이 넣은 파일이 목록에 없습니다")
}
T.Case("★ 자동 스냅샷은 고르는 목록에 보이지 않는다", "APP-09", CaseSnapshotsAreInvisibleToThePicker)

; ------------------------------------------------------------------------------
; 프리셋 뼈대: 첫 실행에 폴더와 공장 상태를 깐다 (APP-10)
;
; ★ 없는 것만 만든다. 사용자가 넣은 파일이나 고친 파일을 건드리면 안 되고,
;   만들지 못해도 앱은 떠야 한다.
; ------------------------------------------------------------------------------

; 파일의 앞 n 바이트를 16진수로. FileOpen "r" 은 BOM 을 건너뛰므로 Pos 를 되돌린다.
HeadBytes(path, n := 6) {
    f := FileOpen(path, "r")
    f.Pos := 0
    buf := Buffer(n, 0)
    got := f.RawRead(buf, n)
    f.Close()
    out := ""
    loop got
        out .= Format("{:02X}", NumGet(buf, A_Index - 1, "UChar"))
    return out
}

CaseScaffoldMakesOneFolderPerKind() {
    base := T.TempDir()
    dest := base . "\UserSetting"
    DirCreate(dest)
    AppPaths.EnsurePresetScaffold(dest, "")
    ; ★ 이름을 박지 않고 NewTables 에서 뽑는다 - 표 이름은 이미 두 번 바뀌었다.
    for name in AppPaths.NewTables
        T.NotEqual(DirExist(AppPaths.PresetDirFor(dest, name)), "", "종류 폴더가 없습니다: " . name)
    T.NotEqual(DirExist(AppPaths.SnapshotsDir(dest)), "", "_snapshots 폴더가 없습니다")
    T.Equal(DirExist(AppPaths.AsInstalledDir(dest)), "",
        "시드가 없는데 _asinstalled 를 만들었습니다")
}
T.Case("★ 표 종류마다 빈 프리셋 폴더가 생긴다", "APP-10", CaseScaffoldMakesOneFolderPerKind)

CaseAsInstalledComesFromSeedNotLive() {
    base := T.TempDir()
    seed := MakeSeed(base . "\seed")
    dest := base . "\UserSetting"
    DirCreate(dest)
    ; 사용자가 이미 고쳐 놓은 설정 - 이것이 "공장 상태" 로 들어가면 안 된다
    for name in AppPaths.NewTables
        FileAppend("EDITED", dest . "\" . name, "UTF-8")

    AppPaths.EnsurePresetScaffold(dest, seed)
    ai := AppPaths.AsInstalledDir(dest)
    for name in AppPaths.NewTables {
        T.NotEqual(FileExist(ai . "\" . name), "", "공장 상태에 없습니다: " . name)
        T.Contains(FileRead(ai . "\" . name, "UTF-8"), "seq",
            "★ 공장 상태가 시드가 아니라 설정 폴더에서 왔습니다: " . name)
    }
}
T.Case("★ _asinstalled 는 시드에서 복사한다", "APP-10", CaseAsInstalledComesFromSeedNotLive)

CaseScaffoldNeverOverwritesAndIsIdempotent() {
    base := T.TempDir()
    seed := MakeSeed(base . "\seed")
    dest := base . "\UserSetting"
    DirCreate(dest)
    AppPaths.EnsurePresetScaffold(dest, seed)

    ; 사람이 넣은 프리셋, 고친 공장 파일, 고친 README
    kind := AppPaths.PresetDirFor(dest, AppPaths.NewTables[2])
    FileAppend("MINE", kind . "\menus_mine.tsv", "UTF-8")
    ai := AppPaths.AsInstalledDir(dest) . "\" . AppPaths.NewTables[1]
    FileDelete(ai)
    FileAppend("KEEP1", ai, "UTF-8")
    readme := AppPaths.SnapshotsDir(dest) . "\README.txt"
    FileDelete(readme)
    FileAppend("KEEP2", readme, "UTF-8")

    AppPaths.EnsurePresetScaffold(dest, seed)
    AppPaths.EnsurePresetScaffold(dest, seed)
    T.Equal(FileRead(kind . "\menus_mine.tsv", "UTF-8"), "MINE", "★ 사람이 넣은 프리셋이 바뀌었습니다")
    T.Equal(FileRead(ai, "UTF-8"), "KEEP1", "★ 이미 있는 공장 파일을 덮어썼습니다")
    T.Equal(FileRead(readme, "UTF-8"), "KEEP2", "★ 이미 있는 README 를 덮어썼습니다")
    T.Equal(AppPaths.PresetFiles(dest, AppPaths.NewTables[2]).Length, 1, "프리셋 개수가 달라졌습니다")
}
T.Case("★ 이미 있는 것은 덮어쓰지 않고, 반복해도 같다", "APP-10", CaseScaffoldNeverOverwritesAndIsIdempotent)

CaseSnapshotsReadmeHasExactlyOneBom() {
    base := T.TempDir()
    dest := base . "\UserSetting"
    DirCreate(dest)
    AppPaths.EnsurePresetScaffold(dest, "")
    readme := AppPaths.SnapshotsDir(dest) . "\README.txt"
    T.NotEqual(FileExist(readme), "", "README.txt 가 없습니다")
    T.Equal(HeadBytes(readme, 3), "EFBBBF", "★ BOM 이 없습니다 - 메모장에서 한글이 깨집니다")
    T.NotEqual(HeadBytes(readme, 6), "EFBBBFEFBBBF", "★ BOM 이 두 번 들어갔습니다")
    ; 본문 첫 글자("이") 가 BOM 바로 뒤에 와야 한다
    T.Equal(HeadBytes(readme, 6), "EFBBBFEC9DB4", "본문이 BOM 바로 뒤에서 시작해야 합니다")
    T.Contains(CsvStore.ReadText(readme), "이 폴더는 앱이 자동으로 남기는 것입니다")
    T.Contains(CsvStore.ReadText(readme), "_asinstalled 폴더는 무엇인가요")
}
T.Case("★ 스냅샷 안내문은 BOM 이 정확히 한 번 붙는다", "APP-10", CaseSnapshotsReadmeHasExactlyOneBom)

CaseScaffoldDoesNotThrowWhenItCannotWrite() {
    base := T.TempDir()
    ; 폴더 자리에 파일이 있으면 아래에 아무것도 만들 수 없다
    blocker := base . "\UserSetting"
    FileAppend("not a folder", blocker, "UTF-8")
    seed := MakeSeed(base . "\seed")
    threw := false
    try {
        AppPaths.EnsurePresetScaffold(blocker, seed)
    } catch {
        threw := true
    }
    T.False(threw, "★ 폴더를 못 만들었다고 앱이 멈춥니다")
    threw := false
    try {
        AppPaths.EnsurePresetScaffold("", "")
        AppPaths.EnsurePresetScaffold(base . "\없는폴더\깊이", "")
    } catch {
        threw := true
    }
    T.False(threw, "★ 빈 경로나 없는 경로에서 멈춥니다")
}
T.Case("★ 만들지 못해도 던지지 않는다", "APP-10", CaseScaffoldDoesNotThrowWhenItCannotWrite)

CaseManagedFoldersStayOutOfThePicker() {
    base := T.TempDir()
    seed := MakeSeed(base . "\seed")
    dest := base . "\UserSetting"
    DirCreate(dest)
    AppPaths.EnsurePresetScaffold(dest, seed)
    for name in AppPaths.NewTables
        T.Equal(AppPaths.PresetFiles(dest, name).Length, 0, "고르는 목록에 앱 파일이 섞였습니다: " . name)
    T.Equal(AppPaths.SnapshotSets(dest).Length, 0, "README 가 스냅샷 한 벌로 잡혔습니다")
}
T.Case("★ 앱이 만든 폴더와 README 는 고르는 목록에 나오지 않는다", "APP-10", CaseManagedFoldersStayOutOfThePicker)

CaseResolveBuildsScaffoldAfterMigrating() {
    src := FileRead(A_ScriptDir . "\..\src\infra\AppPaths.ahk", "UTF-8")
    pos := InStr(src, "static Prepare(target, seed) {")
    end := InStr(src, "static EnsurePresetScaffold(", false, pos)
    body := SubStr(src, pos, end - pos)
    T.True(InStr(body, "EnsurePresetScaffold(") > 0, "★ Resolve 가 프리셋 뼈대를 만들지 않습니다")
    T.True(InStr(body, "EnsurePresetScaffold(") > InStr(body, "MigrateTableNames("),
        "이름 이관보다 뼈대가 먼저입니다")
}
T.Case("Resolve 는 설정이 채워진 뒤에 프리셋 뼈대를 만든다", "APP-10", CaseResolveBuildsScaffoldAfterMigrating)


; ------------------------------------------------------------------------------
; 옛 이름 .tsv 도 치울 대상이다 (APP-05)
;
; ★ MigrateTableNames 는 새 이름이 있으면 옛 파일을 그대로 둔다. 아무도 읽지 않는
;   파일을 사람이 고치고 "왜 안 바뀌지" 하게 된다.
; ------------------------------------------------------------------------------

CaseLeftoverIncludesOldTsvNames() {
    dir := T.TempDir()
    SeedTables(dir, AppPaths.NewTables)
    for old in AppPaths.OldTableNames()
        SeedTables(dir, [old])
    got := AppPaths.LeftoverLegacyFiles(dir)
    T.Equal(got.Length, AppPaths.OldTableNames().Length,
        "★ 새 이름과 함께 남은 옛 .tsv 를 못 찾았습니다")
    joined := ""
    for p in got
        joined .= p . "|"
    for old in AppPaths.OldTableNames()
        T.Contains(joined, "\" . old . "|", old . " 이 목록에 없습니다")
}
T.Case("★ 새 이름과 함께 남은 옛 .tsv 도 고른다", "APP-05", CaseLeftoverIncludesOldTsvNames)

CaseLeftoverLeavesOtherTsvAlone() {
    ; ★ 이 목록은 삭제로 이어진다. 사람이 둔 notes.tsv 는 절대 들어가면 안 된다.
    dir := T.TempDir()
    SeedTables(dir, AppPaths.NewTables)
    SeedTables(dir, ["notes.tsv", "menus_old.tsv", "내메모.tsv", "menus.tsv"])
    got := AppPaths.LeftoverLegacyFiles(dir)
    T.Equal(got.Length, 1, "알려진 옛 이름 하나만 골라야 합니다")
    T.Contains(got[1], "\menus.tsv")
    T.NotEqual(FileExist(dir . "\notes.tsv"), "", "notes.tsv 가 사라졌습니다")
}
T.Case("★ 알려진 옛 이름이 아닌 .tsv 는 건드리지 않는다", "APP-05", CaseLeftoverLeavesOtherTsvAlone)

CaseLeftoverOldTsvNeedsAllFourNew() {
    ; 새 이름이 하나라도 빠졌으면 옛 이름이 아직 진짜 설정일 수 있다
    dir := T.TempDir()
    SeedTables(dir, ["levels.tsv", "menus.tsv", "groups.tsv", "bodies.tsv"])
    SeedTables(dir, ["menuLevel_current.tsv", "menus_current.tsv", "emailGroup_current.tsv"])
    T.Equal(AppPaths.LeftoverLegacyFiles(dir).Length, 0,
        "★ 새 이름이 세 장뿐인데 옛 .tsv 를 치우려 합니다")
}
T.Case("★ 새 이름 네 장이 다 있을 때만 옛 .tsv 를 고른다", "APP-05", CaseLeftoverOldTsvNeedsAllFourNew)

CaseLeftoverIgnoresFolderWithOldName() {
    dir := T.TempDir()
    SeedTables(dir, AppPaths.NewTables)
    DirCreate(dir . "\menus.tsv")
    T.Equal(AppPaths.LeftoverLegacyFiles(dir).Length, 0, "★ 폴더를 파일로 골랐습니다")
}
T.Case("옛 이름과 같은 이름의 폴더는 고르지 않는다", "APP-05", CaseLeftoverIgnoresFolderWithOldName)


; ------------------------------------------------------------------------------
; 11. 이름 이관: 두 세대를 한 번에 (APP-11)
;
; 이 표들은 이름이 세 번 바뀌었다.
;   menus.csv -> menus.tsv -> menus_default.tsv -> menus_current.tsv
; 홉마다 남의 설정을 잃을 기회가 생기므로, **연쇄하지 않고 한 번에** 보낸다.
; ------------------------------------------------------------------------------

CaseMigrationCollapsesBothGenerations() {
    ; v1.1.4 이전 이름에서 바로
    a := T.TempDir()
    for old, fresh in Map("levels.tsv", "menuLevel_current.tsv", "menus.tsv", "menus_current.tsv"
        , "groups.tsv", "emailGroup_current.tsv", "bodies.tsv", "bodies_current.tsv")
        FileAppend("seq`tname", a . "\" . old, "UTF-8")
    T.Equal(AppPaths.MigrateTableNames(a), 4, "옛 이름 네 장을 한 번에 옮기지 않았습니다")
    for name in AppPaths.NewTables {
        T.NotEqual(FileExist(a . "\" . name), "",
            "★ 한 번에 최종 이름이 되지 않았습니다: " . name)
    }

    ; 1.1.5 의 _default 이름에서도 바로
    b := T.TempDir()
    for kind in ["menuLevel", "menus", "emailGroup", "bodies"]
        FileAppend("seq`tname", b . "\" . kind . "_default.tsv", "UTF-8")
    T.Equal(AppPaths.MigrateTableNames(b), 4, "_default 네 장을 한 번에 옮기지 않았습니다")
    for name in AppPaths.NewTables {
        T.NotEqual(FileExist(b . "\" . name), "",
            "★ _default 에서 한 번에 최종 이름이 되지 않았습니다: " . name)
    }
}
T.Case("★ 이름 이관은 두 세대를 한 홉으로 끝낸다", "APP-11",
    CaseMigrationCollapsesBothGenerations)

CaseMigrationNeverOverwritesTheLiveFile() {
    ; 둘 다 있으면 쓰고 있는 쪽(최종 이름)을 지킨다
    d := T.TempDir()
    FileAppend("old`tcontent", d . "\menus_default.tsv", "UTF-8")
    FileAppend("live`tcontent", d . "\menus_current.tsv", "UTF-8")

    AppPaths.MigrateTableNames(d)

    T.Contains(CsvStore.ReadText(d . "\menus_current.tsv"), "live",
        "★ 쓰고 있는 설정을 옛 파일로 덮었습니다")
    T.NotEqual(FileExist(d . "\menus_default.tsv"), "",
        "옮기지 않은 옛 파일을 말없이 지웠습니다")
}
T.Case("★ 새 이름이 있으면 덮지 않는다", "APP-11", CaseMigrationNeverOverwritesTheLiveFile)

CaseLeftoverSweepsTheDefaultNamesToo() {
    d := T.TempDir()
    for name in AppPaths.NewTables
        FileAppend("seq`tname", d . "\" . name, "UTF-8")
    ; 이관이 건너뛴 옛 파일. 아무도 읽지 않는다.
    FileAppend("x", d . "\menus_default.tsv", "UTF-8")
    FileAppend("x", d . "\notes.tsv", "UTF-8")

    got := AppPaths.LeftoverLegacyFiles(d)
    names := ""
    for pth in got {
        SplitPath(pth, &leaf)
        names .= leaf . "|"
    }
    T.Contains(names, "menus_default.tsv",
        "★ 아무도 읽지 않는 옛 이름을 치울 대상에 넣지 않았습니다")
    T.False(InStr(names, "notes.tsv") > 0,
        "★ 사람이 둔 다른 .tsv 를 치우려 합니다. 이 목록은 삭제로 이어집니다")
}
T.Case("★ 찌꺼기 고르기가 _default 까지 본다", "APP-11",
    CaseLeftoverSweepsTheDefaultNamesToo)


; ★ 두 세대가 동시에 있을 수 있다 (옛 백업을 손으로 되살린 경우 등).
;   그때 **새 세대가 이겨야** 한다. 뒤바뀌면 사용자는 더 오래된 설정으로
;   조용히 돌아간다 - 오류도 안 나고 알림도 없다.
;   전에는 Map 을 순회해서 어느 쪽이 이기는지 보장되지 않았다.
CaseNewerGenerationWinsWhenBothExist() {
    d := T.TempDir()
    FileAppend("seq`tlevel1`r`nOLD-GEN", d . "\menus.tsv", "UTF-8")
    FileAppend("seq`tlevel1`r`nNEW-GEN", d . "\menus_default.tsv", "UTF-8")

    AppPaths.MigrateTableNames(d)

    live := CsvStore.ReadText(d . "\menus_current.tsv")
    T.Contains(live, "NEW-GEN",
        "★ 두 세대가 있을 때 더 오래된 쪽이 라이브가 됐습니다")
    T.False(InStr(live, "OLD-GEN") > 0, "옛 세대 내용이 들어왔습니다")

    ; 진 쪽은 지워지지 않고 남는다. 찌꺼기 고르기가 나중에 안내한다.
    T.NotEqual(FileExist(d . "\menus.tsv"), "",
        "옮기지 않은 파일을 말없이 지웠습니다")
}
T.Case("★ 두 세대가 다 있으면 새 쪽이 이긴다", "APP-11",
    CaseNewerGenerationWinsWhenBothExist)

; ==============================================================================
; 이관이 막혔을 때 (APP-12)
;
; ★★ 검수에서 두 모델이 따로 짚은 길이다. 엑셀이 menus.tsv 를 열어 둔 채 앱을
;    켜면 FileMove 가 실패한다. 전에는 catch 조차 없는 try 가 그것을 먹고,
;    Resolve 가 "비어 있다" 고 보고 **시드(공장 기본값)를 깔아 라이브로 올려놓았다.**
;    다음 실행에는 새 이름이 있으니 이관을 건너뛰고, 찌꺼기 쓸이가 사용자의
;    **원본을** 휴지통으로 권했다. 오류 한 번 없이.
; ==============================================================================

CaseMigrationReportsWhyItCouldNotMove() {
    dir := T.TempDir()
    ; 옛 이름과 새 이름이 다 있으면 건드리지 않는다 - 그건 실패가 아니다
    FileAppend("old", dir . "\menus.tsv", "UTF-8")
    FileAppend("new", dir . "\menus_current.tsv", "UTF-8")
    failures := []
    T.Equal(AppPaths.MigrateTableNames(dir, &failures), 0, "옮길 것이 없어야 합니다")
    T.Equal(failures.Length, 0, "옮기지 않은 것을 실패로 셌습니다")
}
T.Case("새 이름이 이미 있으면 실패가 아니다", "APP-12",
    CaseMigrationReportsWhyItCouldNotMove)

CaseMigrationFailureIsNotSwallowed() {
    ; ★ 엑셀이 열어 둔 것과 **같은 상태**를 만든다: 읽기로 열고 남의 읽기·쓰기·
    ;   삭제를 모두 거부한다. 그러면 FileMove 가 공유 위반으로 던진다.
    dir := T.TempDir()
    src := dir . "\menus.tsv"
    FileAppend("내 설정", src, "UTF-8")
    lock := FileOpen(src, "r-rwd")
    T.True(IsObject(lock), "전제가 깨졌습니다 - 파일을 잠그지 못했습니다")

    failures := []
    moved := AppPaths.MigrateTableNames(dir, &failures)
    lock.Close()

    T.Equal(moved, 0, "옮기지 못했는데 옮겼다고 셉니다")
    T.True(failures.Length > 0,
        "★ 옮기지 못한 까닭을 삼켰습니다. 이 침묵이 설정을 잃게 만들었습니다")
    T.NotEqual(FileExist(src), "",
        "잠긴 파일이 사라졌습니다 - 사용자 설정입니다")
}
T.Case("★ 이관 실패를 삼키지 않는다", "APP-12", CaseMigrationFailureIsNotSwallowed)

CaseLegacyTablesPresentSeesTheBlockedFile() {
    dir := T.TempDir()
    T.Equal(AppPaths.LegacyTablesPresent(dir).Length, 0, "빈 폴더에서 찾아냈습니다")
    FileAppend("내 설정", dir . "\menus.tsv", "UTF-8")
    T.Equal(AppPaths.LegacyTablesPresent(dir).Length, 1,
        "★ 옛 이름의 표가 있는데 못 봤습니다")
}
T.Case("옛 이름의 표가 남아 있으면 그것을 본다", "APP-12",
    CaseLegacyTablesPresentSeesTheBlockedFile)

CaseResolveRefusesToSeedOverBlockedSettings() {
    ; ★ 소스를 읽어 **순서와 조건**을 못 박는다. Resolve 는 실제 폴더
    ;   (UserSetting)를 보므로 테스트에서 통째로 돌릴 수 없다.
    src := FileRead(A_ScriptDir . "\..\src\infra\AppPaths.ahk", "UTF-8")
    pos := InStr(src, "static Prepare(target, seed) {")
    T.True(pos > 0, "Resolve 를 찾지 못했습니다")
    body := SubStr(src, pos, 2600)
    gate := InStr(body, "MigrationBlocked(")
    seed := InStr(body, "CopyMissingFiles(")
    T.True(gate > 0,
        "★ 이관이 막혔는지 보지 않습니다. 사용자 설정 위에 시드를 깔 수 있습니다")
    T.True(seed > 0, "전제가 깨졌습니다 - 시드 복사를 찾지 못했습니다")
    T.True(gate < seed,
        "★ 시드를 깐 뒤에 막힌 것을 봅니다. 순서가 거꾸로면 설정이 묻힙니다")
}
T.Case("★ 이관이 막힌 폴더에는 시드를 깔지 않는다", "APP-12",
    CaseResolveRefusesToSeedOverBlockedSettings)

CaseSnapshotReadmeTellsTheRealNames() {
    ; ★ 되돌리려고 읽는 문서가 틀려 있으면 그 문서는 없는 것보다 나쁘다.
    ;   전에는 옛 이름(_default.tsv)으로 안내하고 bodies 폴더를 빼먹었다.
    txt := AppPaths.SnapshotsReadmeText()
    for name in AppPaths.NewTables
        T.Contains(txt, name, "★ README 가 지금 쓰는 표 이름을 말하지 않습니다: " . name)
    for old in AppPaths.OldTableNames()
        T.False(InStr(txt, old) > 0, "★ README 가 옛 이름으로 안내합니다: " . old)
    T.Contains(txt, "bodies", "★ README 가 본문 폴더를 말하지 않습니다")
    ; ★ [저장] 은 이 판에 없다. 스냅샷이 남는 자리를 지금 이름으로 말해야 한다.
    T.Contains(txt, "[설정 가져오기…]", "★ 언제 남는지를 지금 이름으로 말하지 않습니다")
    T.False(InStr(txt, "[저장]") > 0
        , "★ README 가 사라진 [저장] 버튼으로 안내합니다")
    ; ★ 손으로 되돌릴 때 끝나지 않은 적용을 먼저 보라고 해야 한다 - 안 그러면
    ;   되돌린 것이 나중에 다시 덮인다.
    T.Contains(txt, "pending", "★ 끝나지 않은 적용을 먼저 보라고 말하지 않습니다")
    ; ★ 전에 내보낸 파일은 되돌려도 그대로라는 것. 사라진 고정 통합문서(1.5 까지)는 말하지 않는다
    T.Contains(txt, "전에 내보내 둔", "★ 되돌리기와 내보낸 파일의 관계를 말하지 않습니다")
    for gone in [".xlsx", "엑셀에서 편집하기", "엑셀에서 읽어오기", "통합문서"]
        T.False(InStr(txt, gone) > 0, "★ README 가 사라진 것으로 안내합니다: " . gone)
    ; 앱이 쓴 문서라는 표시가 있어야 다음 판이 그것을 알아보고 고쳐 쓴다
    T.Contains(txt, AppPaths.ReadmeSignature, "★ README 에 앱이 쓴 문서라는 첫 줄이 없습니다")
}
T.Case("★ 스냅샷 README 가 지금 이름으로 안내한다", "APP-12",
    CaseSnapshotReadmeTellsTheRealNames)

; ★★ 앱이 쓴 **옛** README 는 다시 쓴다 - 옛 표 이름이 없어도.
;
;    전에는 "옛 표 이름이 적혀 있는가" 로만 가려서, 1.2.0 의 README(사라진 [저장] 으로
;    안내)와 1.3.0 의 README(설정.xlsx 라고 함)가 판을 올려도 그대로 남았다.
;    되돌려야 하는 날 읽는 문서다. 사람이 적은 글은 여전히 건드리지 않는다.
CaseReadmeStalenessFollowsTheAppsOwnText() {
    dir := T.TempDir()
    p := dir . "\README.txt"
    write(text) {
        if FileExist(p)
            FileDelete(p)
        FileAppend(Chr(0xFEFF) . text, p, "UTF-8-RAW")
    }

    write(AppPaths.SnapshotsReadmeText())
    T.False(AppPaths.ReadmeIsStale(p), "지금 판의 README 를 옛것으로 봅니다 (매번 다시 쓰게 됩니다)")

    write(StrReplace(AppPaths.SnapshotsReadmeText(), "`n", "`r`n"))
    T.False(AppPaths.ReadmeIsStale(p), "줄바꿈만 다른 README 를 옛것으로 봅니다")

    old13 := StrReplace(AppPaths.SnapshotsReadmeText(), "[설정 가져오기…]", "[엑셀에서 읽어오기]")
    write(old13)
    T.True(AppPaths.ReadmeIsStale(p), "★★ 1.5 의 README(엑셀에서 읽어오기)를 그대로 둡니다")

    write(AppPaths.ReadmeSignature . "`n=====`n`n[저장] 을 누르기 직전에 한 벌을 남깁니다.`n")
    T.True(AppPaths.ReadmeIsStale(p), "★★ 1.2.0 의 README([저장])를 그대로 둡니다")

    write("우리 팀 메모: 되돌릴 때는 담당자에게 먼저 물어볼 것`n")
    T.False(AppPaths.ReadmeIsStale(p), "★ 사람이 적은 글을 옛 README 로 봅니다. 지워 버립니다")
}
T.Case("★★ 앱이 쓴 옛 README 는 판마다 다시 쓴다", "APP-12",
    CaseReadmeStalenessFollowsTheAppsOwnText)


; ==============================================================================
; 이관이 막혔을 때, 두 번째 판 (APP-13)
;
; ★★ 재검토에서 나온 두 건이다. 둘 다 "조용히 더 나쁜 상태로 간다" 는 같은 모양이다.
; ==============================================================================

CaseMigrationBlockedOnlyCountsWhatIsNotLiveYet() {
    dir := T.TempDir()
    T.Equal(AppPaths.MigrationBlocked(dir).Length, 0, "빈 폴더에서 찾아냈습니다")

    ; 옛 이름만 있다 = 아직 라이브가 되지 못한 사용자 설정이다
    FileAppend("내 설정", dir . "\menus.tsv", "UTF-8")
    T.Equal(AppPaths.MigrationBlocked(dir).Length, 1,
        "★ 라이브가 되지 못한 표를 못 봤습니다")

    ; 새 이름이 생기면 옛 파일은 아무도 읽지 않는 찌꺼기일 뿐이다.
    ; 그것 때문에 멀쩡한 설치를 막아서는 안 된다.
    FileAppend("라이브", dir . "\menus_current.tsv", "UTF-8")
    T.Equal(AppPaths.MigrationBlocked(dir).Length, 0,
        "★ 이미 라이브가 있는데 막혔다고 합니다. 멀쩡한 설치가 열리지 않습니다")
    T.Equal(AppPaths.LegacyTablesPresent(dir).Length, 1,
        "찌꺼기 판정은 그대로여야 합니다")
}
T.Case("★ '막혔다' 는 라이브가 되지 못한 표만 센다", "APP-13",
    CaseMigrationBlockedOnlyCountsWhatIsNotLiveYet)

CasePartialMigrationDoesNotLookPopulated() {
    ; ★★ 엑셀이 emailGroup 한 장만 잠고 있는 경우다. 메뉴·단계는 옮겨지므로
    ;    표식 한 장만 보던 전에는 "채워졌다" 로 통과했다. 그러면 수신자 표 없이
    ;    열리고, 없는 표는 빈 목록이 되고, 저장 한 번이 **빈
    ;    emailGroup_current.tsv** 를 만들어 원본이 영영 옮겨지지 못하게 한다.
    dir := T.TempDir()
    for name in ["menuLevel_current.tsv", "menus_current.tsv", "bodies_current.tsv"]
        FileAppend("x", dir . "\" . name, "UTF-8")
    FileAppend("내 수신자", dir . "\emailGroup_default.tsv", "UTF-8")

    T.False(AppPaths.LooksPopulated(dir),
        "★ 세 장만 있는데 채워졌다고 합니다")
    T.Equal(AppPaths.MigrationBlocked(dir).Length, 1,
        "★ 옮겨지지 못한 수신자 표를 못 봤습니다")
}
T.Case("★ 반쯤 옮겨진 폴더는 채워진 것이 아니다", "APP-13",
    CasePartialMigrationDoesNotLookPopulated)

CaseResolveChecksBlockedBeforePopulated() {
    ; ★ 순서가 중요하다. LooksPopulated 를 먼저 보면 반쯤 옮겨진 폴더가 통과한다.
    src := FileRead(A_ScriptDir . "\..\src\infra\AppPaths.ahk", "UTF-8")
    pos := InStr(src, "static Prepare(target, seed) {")
    T.True(pos > 0, "Resolve 를 찾지 못했습니다")
    body := SubStr(src, pos, 2600)
    blocked := InStr(body, "MigrationBlocked(")
    looks := InStr(body, "LooksPopulated(")
    T.True(blocked > 0, "★ Resolve 가 이관이 막혔는지 보지 않습니다")
    T.True(looks > 0, "전제가 깨졌습니다 - LooksPopulated 호출을 찾지 못했습니다")
    T.True(blocked < looks,
        "★ 채워졌나를 먼저 봅니다. 반쯤 옮겨진 폴더가 정상으로 통과합니다")
}
T.Case("★ Resolve 는 막혔나를 채워졌나보다 먼저 본다", "APP-13",
    CaseResolveChecksBlockedBeforePopulated)

CaseOlderGenerationDoesNotTakeTheSpotAfterAFailedMove() {
    ; ★★ 재검토에서 나온 것이다. menus_default.tsv(새 세대)와 menus.tsv(옛 세대)가
    ;    함께 있고 **새 세대만 잠겨** 있으면, 전에는 옛 세대가 menus_current.tsv
    ;    자리를 차지했다. 사용자는 **더 오래된 설정으로 조용히 돌아가고**, 다음
    ;    실행부터 최신 원본은 영영 건너뛰어지고 찌꺼기 정리 대상으로까지 잡힌다.
    dir := T.TempDir()
    newer := dir . "\menus_default.tsv"
    older := dir . "\menus.tsv"
    FileAppend("새 세대", newer, "UTF-8")
    FileAppend("옛 세대", older, "UTF-8")

    lock := FileOpen(newer, "r-rwd")
    T.True(IsObject(lock), "전제가 깨졌습니다 - 파일을 잠그지 못했습니다")
    failures := []
    AppPaths.MigrateTableNames(dir, &failures)
    lock.Close()

    T.True(failures.Length >= 1, "옮기지 못한 까닭을 말하지 않습니다")
    if (FileExist(dir . "\menus_current.tsv") != "") {
        T.Contains(CsvStore.ReadText(dir . "\menus_current.tsv"), "새 세대",
            "★ 더 오래된 세대가 라이브 자리를 차지했습니다")
    }
    T.NotEqual(FileExist(older), "",
        "★ 옛 세대 파일이 사라졌습니다 - 사용자 설정입니다")
    T.NotEqual(FileExist(newer), "",
        "★ 잠긴 최신 원본이 사라졌습니다")
}
T.Case("★ 새 세대를 못 옮겼으면 옛 세대가 그 자리를 차지하지 않는다", "APP-13",
    CaseOlderGenerationDoesNotTakeTheSpotAfterAFailedMove)

CaseStaleReadmeIsRewritten() {
    ; ★★ SnapshotsReadmeText() 만 고쳐도, 이미 만들어진 README.txt 는 그대로
    ;    남는다 (있으면 생성 경로를 건너뛰므로). 업데이트한 사람은 **옛 이름으로
    ;    안내하는 문서**를 되돌려야 하는 날에 읽는다.
    dir := T.TempDir()
    snapDir := AppPaths.SnapshotsDir(dir)
    DirCreate(snapDir)
    stale := snapDir . "\README.txt"
    FileAppend("이 폴더는 앱이 자동으로 남기는 것입니다`n`n    menuLevel_default.tsv`n",
        stale, "UTF-8")

    AppPaths.EnsurePresetScaffold(dir, "")

    txt := CsvStore.ReadText(stale)
    T.False(InStr(txt, "menuLevel_default.tsv") > 0,
        "★ 옛 이름으로 안내하는 README 가 그대로 남았습니다")
    T.Contains(txt, "menuLevel_current.tsv", "지금 이름으로 고쳐지지 않았습니다")
}
T.Case("★ 옛 내용의 README 는 다시 쓴다", "APP-13", CaseStaleReadmeIsRewritten)

CaseUserWrittenReadmeIsLeftAlone() {
    ; ★ 사람이 적어 둔 메모는 건드리지 않는다. 앱이 쓴 옛 문서인지는
    ;   옛 표 이름이 적혀 있는지로 가린다.
    dir := T.TempDir()
    snapDir := AppPaths.SnapshotsDir(dir)
    DirCreate(snapDir)
    mine := snapDir . "\README.txt"
    FileAppend("사용자 메모: 11월 백업은 여기 있다", mine, "UTF-8")

    AppPaths.EnsurePresetScaffold(dir, "")

    T.Contains(CsvStore.ReadText(mine), "사용자 메모",
        "★ 사람이 적어 둔 글을 덮어썼습니다")
}
T.Case("사람이 적어 둔 README 는 덮어쓰지 않는다", "APP-13",
    CaseUserWrittenReadmeIsLeftAlone)

; ------------------------------------------------------------------------------
; APP-14. 인코딩 거부 문구가 가리키는 폴더가 실제 폴더와 같다
;
; ★ CsvStore 는 L0 이고 AppPaths 를 #Include 하지 않는다 (서로를 모른다). 그래서
;   거부 문구는 "presets\_snapshots" 를 **글자로** 적는다. 폴더 이름을 나중에
;   바꾸면 문구가 **없는 폴더로 사람을 보낸다** - 되돌려야 하는 날에.
;   두 파일을 다 아는 이 시험이 그 어긋남을 잡는다.
; ------------------------------------------------------------------------------

CaseRefusalPointsAtTheRealSnapshotsFolder() {
    ; ★ Contains 로는 안 된다. "_snapshots" 를 "_snaps" 로 바꿔도 문구에 적힌
    ;   "presets\_snapshots" 가 "presets\_snaps" 를 **품고 있어서** 통과한다.
    ;   앞자리만 같아도 넘어가는 시험은 아무것도 지키지 않는다. 그래서 문구에서
    ;   폴더 이름을 **끊어 내어 똑같은지** 본다.
    msg := CsvStore.EncodingRefusalText("x.tsv")
    head := AppPaths.PresetsFolderName . "\"
    at := InStr(msg, head)
    T.True(at > 0, "★ 인코딩 거부 문구가 presets 폴더를 가리키지 않습니다")
    if (!at)
        return

    name := ""
    loop parse SubStr(msg, at + StrLen(head)) {
        if InStr(" `t`r`n,", A_LoopField)
            break
        name .= A_LoopField
    }
    T.Equal(name, AppPaths.SnapshotsFolderName,
        "★ 인코딩 거부 문구가 가리키는 폴더가 실제 스냅샷 폴더와 다릅니다")
}
T.Case("인코딩 거부 문구가 실제 스냅샷 폴더를 가리킨다", "APP-14",
    CaseRefusalPointsAtTheRealSnapshotsFolder)

; ==============================================================================
; 설정 폴더 채우기 (Prepare) - 하나도 없을 때만 시드로, 일부만 없으면 손대지 않는다
; ==============================================================================

SeedDir(suffix := "") => A_ScriptDir . "\..\templates\default_data" . suffix

CasePrepareFillsOnlyAnEmptyFolder() {
    dir := T.TempDir() . "\UserSetting"
    T.Equal(AppPaths.Prepare(dir, SeedDir()), dir)
    for name in AppPaths.Markers
        T.Equal(CsvStore.ReadText(dir . "\" . name), CsvStore.ReadText(SeedDir() . "\" . name), name)
    T.True(DirExist(dir . "\presets\menus") != "", "프리셋 뼈대가 없습니다")
}
T.Case("★ 빈 설정 폴더는 한 줄 예시로 채운다", "APP-15", CasePrepareFillsOnlyAnEmptyFolder)

CasePrepareNeverPatchesAUsedFolder() {
    for gone in AppPaths.Markers {
        dir := T.TempDir() . "\UserSetting"
        AppPaths.CopyMissingFiles(A_ScriptDir . "\fixtures\full_example", dir)
        FileDelete(dir . "\" . gone)
        T.Equal(AppPaths.Prepare(dir, SeedDir()), dir)
        T.Equal(FileExist(dir . "\" . gone), "", "★ 사라진 " . gone . " 을 예시로 조용히 메웠습니다")
    }
}
T.Case("★ 표가 일부만 사라졌으면 예시로 메우지 않는다", "APP-15", CasePrepareNeverPatchesAUsedFolder)

CasePrepareDoesNotFallBackToTheSeed() {
    base := T.TempDir()
    FileAppend("x", base . "\UserSetting")          ; 같은 이름의 파일이 있어 폴더를 만들 수 없다
    T.Throws(() => AppPaths.Prepare(base . "\UserSetting", SeedDir()), "처음 쓸 파일을 만들지 못했습니다")
}
T.Case("★ 설정 폴더를 만들지 못하면 설치 폴더의 예시로 대신 돌지 않는다", "APP-15", CasePrepareDoesNotFallBackToTheSeed)

; 복사하다 멈추면 방금 만든 표를 도로 지운다. 남기면 까닭을 풀고 다시 켜도 "일부가 사라진 설정" 으로 멈춘다.
CasePrepareRecoversAfterAHalfCopy() {
    seed := T.TempDir(), dir := T.TempDir() . "\UserSetting"
    AppPaths.CopyMissingFiles(SeedDir(), seed)
    FileSetAttrib("+R", seed . "\bodies_current.tsv")           ; 읽기 전용까지 베껴도 지워져야 한다
    held := FileOpen(seed . "\menus_current.tsv", "r-rwd")       ; 혼자 쥐고 있어 복사할 수 없다
    T.Throws(() => AppPaths.Prepare(dir, seed), "처음 쓸 파일을 만들지 못했습니다")
    for name in AppPaths.Markers
        T.Equal(FileExist(dir . "\" . name), "", "★ 반만 복사한 표가 남아 다시 켜도 멈춥니다: " . name)
    held.Close()
    T.Equal(AppPaths.Prepare(dir, seed), dir)
    for name in AppPaths.Markers
        T.True(FileExist(dir . "\" . name) != "", "다시 켰는데 채우지 않았습니다: " . name)
    FileSetAttrib("-R", seed . "\bodies_current.tsv")
    FileSetAttrib("-R", dir . "\*.tsv", "R")                    ; 시험 폴더를 치울 수 있게
}
T.Case("★ 처음 채우다 실패해도 다시 켜면 채운다", "APP-15", CasePrepareRecoversAfterAHalfCopy)

CasePrepareSaysWhenThereIsNoSeed() {
    T.Throws(() => AppPaths.Prepare(T.TempDir() . "\UserSetting", ""), "다시 설치하세요")
}
T.Case("예시 파일이 없으면 그렇다고 말하고 멈춘다", "APP-15", CasePrepareSaysWhenThereIsNoSeed)

; 엑셀이 옛 이름의 표를 열고 있어 옮기지 못한 폴더. 새 이름의 표가 하나도 없어 보여도 시드를 깔지 않는다.
CasePrepareLeavesABlockedMigrationAlone() {
    dir := T.TempDir()
    CsvStore.WriteTextAtomic(dir . "\menus.tsv", "my menus")
    held := FileOpen(dir . "\menus.tsv", "r-rwd")
    T.Equal(AppPaths.Prepare(dir, SeedDir()), dir)
    for name in AppPaths.Markers
        T.Equal(FileExist(dir . "\" . name), "", "★ 옮기지 못한 설정 위에 예시를 깔았습니다: " . name)
    held.Close()
}
T.Case("★ 이름을 옮기지 못한 설정에는 예시를 깔지 않는다", "APP-15", CasePrepareLeavesABlockedMigrationAlone)

; 세 언어의 예시는 이름만 다르다. 설치 프로그램은 고른 언어의 것 하나만 깐다.
CaseSeedsMatchAcrossLanguages() {
    norm := (dir, name, l1, l2) => StrReplace(StrReplace(CsvStore.ReadText(dir . "\" . name), l1, "<1>", true), l2, "<2>", true)
    iss := FileExist(A_ScriptDir . "\..\installer\setup.iss") ? FileRead(A_ScriptDir . "\..\installer\setup.iss", "UTF-8") : ""
    for one in [["", "Forward", "Default", "english"], ["_ko", "전달", "기본", "korean"], ["_pl", "Przekaż", "Domyślne", "polish"]] {
        for name in AppPaths.Markers {
            T.Equal(norm(SeedDir(one[1]), name, one[2], one[3]), norm(SeedDir(), name, "Forward", "Default"), one[1] . " " . name)
            T.Contains(CsvStore.ReadText(SeedDir(one[1]) . "\menus_current.tsv"), one[2] . "`t" . one[3] . "`tFirstRecipient")
        }
        count := 0
        loop files SeedDir(one[1]) . "\*.*", "FDR"
            count++
        T.Equal(count, 4, "예시 폴더에 표 네 장 말고 다른 것이 있습니다: " . one[1])
        if (iss != "")
            T.Contains(iss, 'default_data' . one[1] . '\*"; DestDir: "{app}\data"; Languages: ' . one[4] . '; Flags: onlyifdoesntexist')
    }
}
T.Case("★ 세 언어의 예시는 이름만 다르다", "APP-15", CaseSeedsMatchAcrossLanguages)

ExitApp T.Summary()
