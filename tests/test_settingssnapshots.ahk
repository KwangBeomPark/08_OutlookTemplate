#Requires AutoHotkey v2.0

; ==============================================================================
; test_settingssnapshots.ahk - app/SettingsSnapshots.ahk 검증
;
; 덮어쓰기 직전에 디스크에 있는 설정을 한 벌 남기는 그물. 설정 창 안에 있던 것을 L2 로 옮겼다
; (창 시험에 있던 보존 개수 · 온전하지 않은 벌 · 같은 초 이름 충돌 시험이 여기로 왔다).
;
; ★ 중심은 둘이다 - 둘 다 "그물이 있다고 말하면서 없었다" 는 같은 종류의 결함이다.
;    1. 덮어쓸 파일 목록이 **설정 폴더 기준 상대 경로**로 오면(되돌리기) 조용히 버려져, 표가 참조하지
;       않는 본문이 되돌릴 자리 없이 덮였다
;    2. 방금 만든 빈 본문 파일을 한 벌에서 빼다 난 오류를 삼키고 Ok 로 돌려줬다
;
; 실행: AutoHotkey64.exe tests\test_settingssnapshots.ahk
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
#Include ..\src\infra\CsvStore.ahk
#Include ..\src\infra\FileHasher.ahk
#Include ..\src\infra\AppPaths.ahk
#Include ..\src\domain\Models.ahk
#Include ..\src\domain\ActionRegistry.ahk
#Include ..\src\domain\Catalog.ahk
#Include ..\src\domain\RecipientMigration.ahk
#Include ..\src\domain\EditSession.ahk
#Include ..\src\app\Repository.ahk
#Include ..\src\app\SettingsPublisher.ahk
#Include ..\src\app\SettingsSnapshots.ahk

T.Init("SettingsSnapshots")

; 공장 시드(진짜 표 네 장 + bodies\)를 베낀 설정 폴더
NewDir() {
    dir := T.TempDir()
    DirCopy(A_ScriptDir . "\..\templates\default_data", dir, true)
    return dir
}

NewSnaps(dir, useLang := "") {
    repo := Repository(dir)
    repo.Load()
    return SettingsSnapshots(repo, dir, useLang)
}

; 날짜를 오늘과 다르게 둔 옛 벌 n 개 (새로 만들어진 폴더와 섞이지 않고 셀 수 있다)
MakeOldSets(dir, n, year := "2020") {
    loop n {
        d := AppPaths.SnapshotDir(dir, Format(year . "0101-0000{:02}", A_Index))
        DirCreate(d)
        FileAppend("x", d . "\" . MenuRow.TableName, "UTF-8")
    }
}

CountOld(dir, year := "2020") {
    left := 0
    for st in AppPaths.SnapshotSets(dir) {
        if (SubStr(st.Stamp, 1, 4) = year)
            left += 1
    }
    return left
}

CaseLiveCopiesTheWholeSet() {
    dir := NewDir()
    r := NewSnaps(dir).Live()
    T.True(r.Ok, "온전한 설정인데 한 벌을 못 떴습니다: " . r.Reason)
    T.True(DirExist(r.Dir) != "", "한 벌의 폴더가 없습니다")
    for name in AppPaths.NewTables
        T.True(FileExist(r.Dir . "\" . name) != "", "표가 빠졌습니다: " . name)
    T.True(FileExist(r.Dir . "\bodies\body1.html") != "", "본문 HTML 이 빠졌습니다")
}
T.Case("디스크의 지금 설정을 표 네 장과 본문까지 한 벌로 뜬다", "SNAP-01", CaseLiveCopiesTheWholeSet)

CaseWithoutDataDirIsNotOk() {
    r := SettingsSnapshots("", "").Live()
    T.False(r.Ok)
    T.Equal(r.Reason, Lang("ko").Tr("settings.noDataDir"))
    pl := SettingsSnapshots("", "", Lang("pl")).Live()
    T.Equal(pl.Reason, Lang("pl").Tr("settings.noDataDir"), "사유가 화면 언어를 따르지 않습니다")
}
T.Case("설정 폴더 · 저장소를 모르면 Ok 가 아니고 이유를 화면 언어로 말한다", "SNAP-01", CaseWithoutDataDirIsNotOk)

CaseIncompleteSnapshotIsNotOk() {
    ; ★★ 전에는 "한 장이라도 복사했으면 Ok" 였다. 그러면 표는 떴는데 본문이
    ;    빠진 벌을 들고 "남겼습니다" 라고 말한다. 되돌리는 날에야 알게 된다.
    dir := NewDir()
    snaps := NewSnaps(dir)
    FileDelete(dir . "\" . BodyTemplate.TableName)      ; 표 한 장을 없애면 온전한 한 벌을 뜰 수 없다
    r := snaps.Live()
    T.False(r.Ok, "★ 한 장이 빠졌는데 온전히 떴다고 합니다")
    T.Contains(r.Reason, "온전하지", "무엇이 문제인지 말하지 않습니다")
}
T.Case("★ 일부만 뜬 한 벌은 Ok 가 아니다", "SNAP-02", CaseIncompleteSnapshotIsNotOk)

CaseIncompleteSnapshotDoesNotPruneTheGoodOnes() {
    ; ★ 온전하지 않은 벌이 보존 개수를 먹고 **온전한 옛 벌을 밀어내서는** 안 된다.
    dir := NewDir()
    snaps := NewSnaps(dir)
    MakeOldSets(dir, SettingsSnapshots.Keep)
    T.Equal(AppPaths.SnapshotSets(dir).Length, SettingsSnapshots.Keep, "전제가 깨졌습니다")
    FileDelete(dir . "\" . BodyTemplate.TableName)
    T.False(snaps.Live().Ok, "전제가 깨졌습니다 - 온전하지 않아야 합니다")
    T.Equal(CountOld(dir), SettingsSnapshots.Keep, "★ 온전하지 않은 벌이 온전한 옛 벌을 밀어냈습니다")
}
T.Case("★ 온전하지 않은 벌은 옛 벌을 밀어내지 않는다", "SNAP-02", CaseIncompleteSnapshotDoesNotPruneTheGoodOnes)

CasePruneKeepsTheNewest() {
    dir := NewDir()
    snaps := NewSnaps(dir)
    n := SettingsSnapshots.Keep + 2
    loop n {
        d := AppPaths.SnapshotDir(dir, Format("202611{:02}-0000{:02}", A_Index, A_Index))
        DirCreate(d)
        FileAppend("x", d . "\" . MenuRow.TableName, "UTF-8")
    }
    T.Equal(AppPaths.SnapshotSets(dir).Length, n, "전제가 깨졌습니다")
    snaps.Prune()
    left := AppPaths.SnapshotSets(dir)
    T.Equal(left.Length, SettingsSnapshots.Keep, "오래된 벌을 치우지 않았습니다")
    T.Equal(left[1].Stamp, Format("202611{:02}-0000{:02}", n, n), "★ 최신 벌을 치웠습니다. 치우는 순서가 거꾸로입니다")
}
T.Case("★ 쌓이면 오래된 것부터 치운다", "SNAP-03", CasePruneKeepsTheNewest)

CaseSuccessfulLivePrunes() {
    dir := NewDir()
    snaps := NewSnaps(dir)
    MakeOldSets(dir, SettingsSnapshots.Keep + 2)
    r := snaps.Live()
    T.True(r.Ok, r.Reason)
    ; 새 한 벌이 생기고 가장 오래된 것부터 휴지통으로 간다 (보존 개수는 새 벌을 포함한다)
    T.Equal(AppPaths.SnapshotSets(dir).Length, SettingsSnapshots.Keep, "온전한 한 벌을 뜬 뒤에는 보존 개수만 남아야 합니다")
}
T.Case("온전한 한 벌을 뜬 뒤에만 오래된 것을 치운다", "SNAP-03", CaseSuccessfulLivePrunes)

CaseFreeDirAvoidsAnExistingName() {
    ; ★ 같은 초 충돌을 **결정적으로** 본다. 두 번 떠서 초가 바뀌기를 기다리는
    ;   시험은 초 경계를 지나면 충돌 수정이 빠져도 통과한다.
    dir := NewDir()
    snaps := NewSnaps(dir)
    first := snaps.FreeDir()
    T.NotEqual(first, "", "폴더 이름을 만들지 못했습니다")
    DirCreate(first)
    second := snaps.FreeDir()
    T.NotEqual(second, first, "★ 이미 있는 폴더 이름을 또 줍니다. 먼저 뜬 한 벌이 지워집니다")
}
T.Case("★ 이미 쓰인 스냅샷 이름을 다시 주지 않는다", "SNAP-04", CaseFreeDirAvoidsAnExistingName)

CaseTwoLivesInTheSameSecondKeepBoth() {
    dir := NewDir()
    snaps := NewSnaps(dir)
    a := snaps.Live()
    b := snaps.Live()
    T.True(a.Ok && b.Ok, "두 번 다 떠야 합니다")
    T.NotEqual(a.Dir, b.Dir, "★ 같은 초에 두 번 떴는데 같은 폴더를 썼습니다. 그물이 그물을 지웠습니다")
    T.Equal(AppPaths.SnapshotSets(dir).Length, 2)
}
T.Case("★ 같은 초에 두 번 떠도 서로 지우지 않는다", "SNAP-04", CaseTwoLivesInTheSameSecondKeepBoth)

; ★★ 결함 1: 되돌리기는 덮어쓸 파일을 설정 폴더 기준 **상대 경로**로 넘긴다 (SnapshotRestore.Plan 의 Files).
;    CopyLiveSet 은 절대 경로만 알아서 상대 경로를 조용히 버렸고, 표가 참조하지 않고 bodies\ 도 아닌 본문은
;    되돌릴 자리 없이 덮였다.
CaseRelativeMustIncludeIsBackedUp() {
    dir := NewDir()
    DirCreate(dir . "\extra")
    FileAppend("<html>지금 글</html>", dir . "\extra\loose.html", "UTF-8")
    snaps := NewSnaps(dir)

    ; 복원이 넘기는 모양: 표 이름과 본문이 설정 폴더 기준 상대 경로로 섞여 있다
    r := snaps.Live(["menuLevel_current.tsv", "bodies\body1.html", "extra\loose.html"])
    T.True(r.Ok, r.Reason)
    T.True(FileExist(r.Dir . "\extra\loose.html") != ""
        , "★★ 상대 경로로 알려 준 파일이 한 벌에 없습니다 - 덮어쓰면 되돌릴 자리가 없습니다")
    T.Contains(CsvStore.ReadText(r.Dir . "\extra\loose.html"), "지금 글", "★ 뜬 것이 지금 내용이 아닙니다")

    ; 절대 경로 한 개(본문 직접 수정이 넘기는 모양)도 그대로 된다
    r2 := snaps.Live(dir . "\extra\loose.html")
    T.True(r2.Ok, r2.Reason)
    T.True(FileExist(r2.Dir . "\extra\loose.html") != "", "절대 경로로 알려 준 파일이 한 벌에 없습니다")
}
T.Case("★★ 설정 폴더 기준 상대 경로로 알려 준 덮어쓸 파일도 한 벌에 들어간다", "SNAP-05", CaseRelativeMustIncludeIsBackedUp)

CaseUnsafeRelativeNamesAreNotFollowed() {
    dir := NewDir()
    snaps := NewSnaps(dir)
    ; 폴더 밖을 가리키는 이름은 따라가지 않는다 (던지지도, 밖의 파일을 복사하지도 않는다)
    r := snaps.Live(["..\outside.txt", "C:\Windows\win.ini", "\\server\share\x.html"])
    T.True(r.Ok, "안전하지 않은 이름 때문에 한 벌이 막혔습니다: " . r.Reason)
    T.Equal(FileExist(r.Dir . "\outside.txt"), "", "폴더 밖 이름을 따라갔습니다")
    T.Equal(FileExist(r.Dir . "\win.ini"), "", "설정 폴더 밖의 절대 경로를 복사했습니다")
}
T.Case("폴더 밖을 가리키는 이름은 따라가지 않는다", "SNAP-05", CaseUnsafeRelativeNamesAreNotFollowed)

; ★★ 결함 2: 이번에 방금 만든 빈 본문은 한 벌에서 **빠져야** 하고, 빼지 못했으면 Ok 가 아니다.
CaseExcludedFileIsLeftOutOfTheSet() {
    dir := NewDir()
    fresh := dir . "\bodies\fresh.html"
    FileAppend("<html></html>", fresh, "UTF-8")
    r := NewSnaps(dir).Live("", [fresh])
    T.True(r.Ok, r.Reason)
    T.Equal(FileExist(r.Dir . "\bodies\fresh.html"), "", "★ 방금 만든 빈 본문이 한 벌에 들어 있습니다")
    T.True(FileExist(r.Dir . "\bodies\body1.html") != "", "다른 본문까지 뺐습니다")
    T.True(FileExist(fresh) != "", "★ 원본(디스크의 파일)을 지웠습니다")
}
T.Case("방금 만든 파일은 한 벌에서 빼고 원본은 그대로 둔다", "SNAP-06", CaseExcludedFileIsLeftOutOfTheSet)

CaseExcludeThatCannotHoldIsNotOkAndDoesNotPrune() {
    dir := NewDir()
    fresh := dir . "\bodies\fresh.html"
    FileAppend("<html></html>", fresh, "UTF-8")
    ; 읽기 전용이면 복사본도 읽기 전용이 되어 FileDelete 가 실패한다 (다른 프로그램이 쥔 파일을 흉내 낸다)
    FileSetAttrib("+R", fresh)
    snaps := NewSnaps(dir)
    MakeOldSets(dir, SettingsSnapshots.Keep)
    try {
        r := snaps.Live("", [fresh])
        T.False(r.Ok, "★★ 빈 본문을 빼지 못했는데 온전한 그물이라고 합니다")
        T.Contains(r.Reason, "bodies\fresh.html", "무엇을 못 뺐는지 말하지 않습니다")
        T.Equal(CountOld(dir), SettingsSnapshots.Keep, "★ 빼지 못한 벌이 온전한 옛 벌을 밀어냈습니다")
        ; ★★ 실패한 벌은 되돌릴 후보가 아니다 (치우지 못해도 목록 · 보존 개수에서 빠진다)
        T.Equal(AppPaths.SnapshotSets(dir).Length, SettingsSnapshots.Keep, "★★ 실패한 백업이 되돌릴 후보로 남았습니다")
    } finally {
        try FileSetAttrib("-R", fresh)
        loop files AppPaths.SnapshotsDir(dir) . "\*", "FR"
            try FileSetAttrib("-R", A_LoopFileFullPath)
    }
}

; 지워지지 않는 실패한 벌을 만든다: 빈 본문을 뺄 수 없게 읽기 전용으로 두고(빼기 실패), 폴더 지우기는 막는다
; (잠긴 파일이 있는 경우를 흉내 낸다 - SettingsSnapshots._Remove 를 아무것도 안 하게 바꾼 하위 클래스).
class UndeletableSnapshots extends SettingsSnapshots {
    _Remove(dir) {
    }
}
class UndeletableRenameBlockedSnapshots extends UndeletableSnapshots {
    _Rename(from, to) {
        return false
    }
}
FailedSetWithLockedFile(dir, snaps) {
    fresh := dir . "\bodies\fresh.html"
    FileAppend("<html></html>", fresh, "UTF-8")
    FileSetAttrib("+R", fresh)
    r := snaps.Live("", [fresh])
    return { Result: r, Fresh: fresh }
}
UnlockAll(dir, fresh) {
    try FileSetAttrib("-R", fresh)
    loop files AppPaths.SnapshotsDir(dir) . "\*", "FR"
        try FileSetAttrib("-R", A_LoopFileFullPath)
}
IncompleteDirs(dir) {
    out := []
    loop files AppPaths.SnapshotsDir(dir) . "\" . AppPaths.IncompletePrefix . "*", "D"
        out.Push(A_LoopFileFullPath)
    return out
}

; 이름을 바꾸는 길: 못 지워도 이름이 한 벌의 이름 모양이 아니라 후보 · 보존 개수 · 되돌리기에서 빠진다
CaseFailedSetIsRenamedAwayFromTheRestoreList() {
    dir := NewDir()
    repo := Repository(dir)
    repo.Load()
    snaps := UndeletableSnapshots(repo, dir)
    MakeOldSets(dir, SettingsSnapshots.Keep)
    f := FailedSetWithLockedFile(dir, snaps)
    try {
        T.False(f.Result.Ok)
        left := IncompleteDirs(dir)
        T.Equal(left.Length, 1, "못 지운 실패한 벌이 이름을 바꾼 채 남아야 합니다")
        T.False(AppPaths.IsSnapshotName(SubStr(left[1], InStr(left[1], "\", , -1) + 1)), "바뀐 이름이 한 벌의 이름 모양입니다")
        T.False(AppPaths.IsRestorable(left[1]), "★★ 이름을 바꾼 실패한 벌이 되돌릴 수 있다고 나옵니다")
        T.Equal(AppPaths.SnapshotSets(dir).Length, SettingsSnapshots.Keep, "★★ 실패한 벌이 목록 · 보존 개수에 들어갔습니다")
        T.Equal(CountOld(dir), SettingsSnapshots.Keep)
        ; 실패 표시 파일은 필요 없다 (이름으로 가렸다)
        T.Equal(FileExist(left[1] . "\" . AppPaths.IncompleteFlag), "")
    } finally {
        UnlockAll(dir, f.Fresh)
    }
}
T.Case("★★ 실패한 벌은 먼저 이름을 바꿔 목록 · 보존 개수에서 이름만으로 빠진다", "SNAP-08", CaseFailedSetIsRenamedAwayFromTheRestoreList)

; 이름조차 못 바꾸는 마지막 경우: 표시 파일(본문 · 표 이름이 될 수 없는 이름)이 후보에서 뺀다
CaseFailedSetFallsBackToTheFlagWhenRenameFails() {
    dir := NewDir()
    repo := Repository(dir)
    repo.Load()
    snaps := UndeletableRenameBlockedSnapshots(repo, dir)
    f := FailedSetWithLockedFile(dir, snaps)
    try {
        T.False(f.Result.Ok)
        T.Equal(IncompleteDirs(dir).Length, 0, "이름 바꾸기를 막았는데 바뀌었습니다")
        T.Equal(AppPaths.SnapshotSets(dir).Length, 0, "★★ 이름을 못 바꾼 실패한 벌이 후보로 남았습니다")
        found := 0
        loop files AppPaths.SnapshotsDir(dir) . "\*", "D" {
            found++
            T.False(AppPaths.IsRestorable(A_LoopFileFullPath))
            T.True(FileExist(A_LoopFileFullPath . "\" . AppPaths.IncompleteFlag) != "", "표시 파일이 없습니다")
        }
        T.Equal(found, 1)
        ; 표시 파일 이름은 본문 · 표 파일 이름이 될 수 없다
        T.True(InStr(AppPaths.IncompleteFlag, "~") > 0)
    } finally {
        UnlockAll(dir, f.Fresh)
    }
}
T.Case("★★ 이름을 못 바꾸면 표시 파일로 후보에서 뺀다", "SNAP-08", CaseFailedSetFallsBackToTheFlagWhenRenameFails)

CaseSnapshotNamePatternAndBodyNamedLikeAMarker() {
    for ok in ["20261111-063045", "20261111-063045-2", "20261111-063045-12"]
        T.True(AppPaths.IsSnapshotName(ok), ok)
    for bad in ["_incomplete-20261111-063045", "x", "20261111-06304", "20261111-063045-", "20261111-063045.bak", ""]
        T.False(AppPaths.IsSnapshotName(bad), "한 벌의 이름이 아닌데 받습니다: " . bad)
    ; 본문 파일 이름이 ".incomplete" 이어도 좋은 백업을 가리지 않는다 (표시는 폴더 이름과 전용 파일 이름이다)
    dir := NewDir()
    FileAppend("x", dir . "\bodies\.incomplete", "UTF-8")
    r := NewSnaps(dir).Live()
    T.True(r.Ok, r.Reason)
    T.Equal(AppPaths.SnapshotSets(dir).Length, 1, "★ 이름이 .incomplete 인 본문 때문에 좋은 백업이 가려졌습니다")
}
T.Case("한 벌의 이름 모양만 받고, .incomplete 라는 본문이 좋은 백업을 가리지 않는다", "SNAP-08", CaseSnapshotNamePatternAndBodyNamedLikeAMarker)

CaseFailedLiveLeavesNoRestoreCandidate() {
    ; 어떤 실패든(여기서는 표 한 장 없음) 실패한 벌의 폴더를 치운다
    dir := NewDir()
    snaps := NewSnaps(dir)
    FileDelete(dir . "\" . BodyTemplate.TableName)
    r := snaps.Live()
    T.False(r.Ok)
    T.Equal(AppPaths.SnapshotSets(dir).Length, 0, "★★ 실패한 백업이 되돌릴 후보로 남았습니다")
    leftDirs := 0
    loop files AppPaths.SnapshotsDir(dir) . "\*", "D"
        leftDirs++
    T.Equal(leftDirs, 0, "실패한 백업 폴더를 치우지 않았습니다 (이름을 바꾼 뒤 지워야 합니다)")
}
T.Case("★★ 실패한 백업은 폴더를 치우고, 못 치워도 되돌릴 후보에서 빠진다", "SNAP-07", CaseFailedLiveLeavesNoRestoreCandidate)
T.Case("★★ 빼지 못했으면 Ok 가 아니고, 옛 벌을 밀어내지도 않는다", "SNAP-06", CaseExcludeThatCannotHoldIsNotOkAndDoesNotPrune)

; ★★ 치우기는 **우리가 이름을 바꾼** 실패한 벌(_incomplete- + 백업 시각)만 지운다. 사람이 _incomplete- 로
;   시작하는 이름으로 따로 둔 폴더는 그대로 둔다 - 지우면 휴지통에도 남지 않는다 (3라운드 리뷰).
CaseSweepLeavesFoldersItDidNotName() {
    dir := NewDir()
    snaps := NewSnaps(dir)
    root := AppPaths.SnapshotsDir(dir)
    ours := root . "\" . AppPaths.IncompletePrefix . "20261204-143025"
    users := root . "\" . AppPaths.IncompletePrefix . "manual"
    DirCreate(ours), DirCreate(users)
    FileAppend("kept body", users . "\body1.html", "UTF-8")
    snaps.Prune()
    T.False(DirExist(ours) != "", "우리가 이름을 바꾼 실패한 벌을 치우지 않았습니다")
    T.True(DirExist(users) != "" && FileExist(users . "\body1.html") != "", "★★ 사람이 둔 폴더를 지웠습니다")
}
T.Case("★★ 치우기는 우리가 이름 붙인 실패한 벌만 지운다", "SNAP-09", CaseSweepLeavesFoldersItDidNotName)

; ★ 앞 공백이 있는 이름은 다른 파일이다. 덮어쓸 파일로 알려 준 " a.html" 대신 "a.html" 을 뜨면 되돌릴 자리가 없다.
CaseLeadingSpaceFileIsBackedUp() {
    dir := NewDir()
    FileAppend("공백 있는 글", dir . "\ a.html", "UTF-8")
    for one in [[" a.html"], dir . "\ a.html"] {
        r := NewSnaps(dir).Live(one)
        T.True(r.Ok, r.Reason)
        T.True(FileExist(r.Dir . "\ a.html") != "", "★ 앞 공백이 있는 덮어쓸 파일이 백업에 없습니다")
    }
}
T.Case("★ 앞 공백이 있는 덮어쓸 파일도 한 벌에 들어간다", "SNAP-05", CaseLeadingSpaceFileIsBackedUp)

ExitApp T.Summary()
