#Requires AutoHotkey v2.0

; ==============================================================================
; test_settingschanges.ahk - app/SettingsChanges.ahk 검증
;
; 설정을 바꾸는 일의 순서 (발행 · 되돌리기). 설정 창 안에 있던 것을 L2 로 옮겼다 - 창 없이 진짜 파일로 본다.
;
; ★ 지키는 것
;    1. 순서: pending -> 교체 -> applied -> 정리, 덮어쓰기 **전에** 디스크의 한 벌 (되돌리기도 같은 발행)
;    2. 덮어쓸 파일을 **전부** 백업에 알린다 - 표가 참조하지 않는 본문도
;    3. 기록은 됐는데 저장소를 다시 읽지 못했으면 Ok 이되 Activated=false 로 따로 알린다
;    4. 끝나지 않은 적용(pending)이 있으면 시작하지 않는다
;    5. 이 클래스는 화면을 모른다 (MsgBox · Gui · ToolTip 이 없다)
;
; 실행: AutoHotkey64.exe tests\test_settingschanges.ahk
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
#Include ..\src\domain\WorkbookSchema.ahk
#Include ..\src\domain\ActionRegistry.ahk
#Include ..\src\domain\Catalog.ahk
#Include ..\src\domain\RecipientMigration.ahk
#Include ..\src\domain\EditSession.ahk
#Include ..\src\domain\TableDiff.ahk
#Include ..\src\domain\HtmlTidy.ahk
#Include ..\src\infra\ExcelBridge.ahk
#Include ..\src\app\Repository.ahk
#Include ..\src\app\WorkbookService.ahk
#Include ..\src\app\PackageService.ahk
#Include ..\src\app\CandidateCheck.ahk
#Include ..\src\app\SettingsPublisher.ahk
#Include ..\src\app\SnapshotRestore.ahk
#Include ..\src\app\SettingsSnapshots.ahk
#Include ..\src\app\SettingsChanges.ahk
#Include fixtures\CatalogFixture.ahk

T.Init("SettingsChanges")

; 공장 시드(진짜 표 네 장 + bodies\)를 베낀 설정 폴더
NewDir() {
    dir := T.TempDir()
    DirCopy(A_ScriptDir . "\fixtures\full_example", dir, true)
    return dir
}

; 다시 읽기(Load)를 일부러 실패시킬 수 있는 저장소
class LoadFailsRepo extends Repository {
    Fail := false
    Load() {
        if this.Fail
            throw Error("설정을 다시 읽지 못했습니다")
        return super.Load()
    }
}

NewChanges(dir, repo := "", publisher := "") {
    if !IsObject(repo) {
        repo := Repository(dir)
        repo.Load()
    }
    opts := { Repo: repo, DataDir: dir, Version: "9.9.9" }
    if IsObject(publisher)
        opts.Publisher := publisher
    return SettingsChanges(opts)
}

; 발행기 대신 정해 둔 결과를 돌려주는 가짜
class FakePublisher {
    __New(result) {
        this.Result := result
        this.Calls := 0
    }
    Publish(dataDir, tableNames, stage, snapshot, source := "", operation := "", plan := "") {
        this.Calls++
        return this.Result
    }
}

TablesText(dir) {
    out := ""
    for name in AppPaths.NewTables
        out .= CsvStore.ReadText(dir . "\" . name) . "`n--`n"
    return out
}

; 지금 표에 그룹 하나를 더한 후보
LateCandidate(repo) {
    cand := repo.Parts()
    cand.Groups.Push(Fx.Rcpt("Late_1", "late@corp.internal", "늦게"))
    return cand
}

CasePublishPartsGoesPendingAppliedWithSnapshot() {
    dir := NewDir()
    repo := Repository(dir)
    repo.Load()
    ch := NewChanges(dir, repo)
    src := Map()
    src["kind"] := "workbook"
    res := ch.PublishParts(LateCandidate(repo), src, "workbook-import")
    T.True(res.Ok, "발행이 끝나지 않았습니다: " . (res.HasProp("Problem") ? res.Problem : ""))
    T.Contains(CsvStore.ReadText(dir . "\" . RecipientEntry.TableName), "late@corp.internal", "새 표가 디스크에 없습니다")
    T.True(FileExist(SettingsPublisher.AppliedPathFor(dir)) != "", "★ applied 기록이 없습니다")
    T.False(ch.HasPending(), "★ 끝났는데 pending 이 남았습니다")
    sets := AppPaths.SnapshotSets(dir)
    T.Equal(sets.Length, 1, "★ 덮어쓰기 전에 한 벌을 남기지 않았습니다")
    T.False(InStr(CsvStore.ReadText(sets[1].Path . "\" . RecipientEntry.TableName), "late@corp.internal") > 0
        , "★ 한 벌에 새 내용이 들어갔습니다 (고치기 전이어야 합니다)")
    T.Equal(res.SnapshotDir, sets[1].Path)
    T.Equal(res.SnapshotName, sets[1].Stamp, "화면이 말할 한 벌의 이름이 폴더 이름과 다릅니다")
    T.Equal(res.Written.Length, 4, "표 네 장을 썼다고 해야 합니다")
    ; 기록 뒤 저장소를 다시 읽어 새 작업 사본을 준다
    T.True(res.Activated, "갈아 끼우지 못했다고 합니다: " . res.ActivateProblem)
    found := false
    for g in res.Session.Parts().Groups {
        if (g.GroupId = "Late_1")
            found := true
    }
    T.True(found, "★ 돌려준 작업 사본이 새 설정이 아닙니다")
}
T.Case("★★ 발행은 pending 을 거쳐 applied 를 남기고, 덮어쓰기 전에 한 벌을 남긴다", "CHG-01", CasePublishPartsGoesPendingAppliedWithSnapshot)

; ★★ 순서를 **중간 상태에서** 본다: 끝 상태만 보면 pending 을 안 쓰거나 발행기를 건너뛰어도 통과한다.
;   발행기가 쓰는 지문 계산기를 가로채, 부를 때마다 그 순간의 디스크를 기록한다:
;   설정 표가 이미 바뀐 순간에는 pending 이 있어야 하고 applied 는 아직 없어야 한다.
class SpyHasher {
    __New(dir, before) {
        this.Dir := dir
        this.Before := before
        this.Seen := []
    }
    Sha256(path) {
        this.Seen.Push({ Changed: (TablesText(this.Dir) != this.Before)
            , Pending: FileExist(SettingsPublisher.PendingPathFor(this.Dir)) != ""
            , Applied: FileExist(SettingsPublisher.AppliedPathFor(this.Dir)) != "" })
        return FileHasher.Sha256(path)
    }
}

AssertPendingBeforeFirstReplace(spy, label) {
    changed := 0
    for obs in spy.Seen {
        if obs.Changed {
            changed++
            T.True(obs.Pending, "★★ " . label . ": 표가 바뀌었는데 pending 기록이 없습니다 (교체 전에 적어야 합니다)")
            T.False(obs.Applied, "★★ " . label . ": 확인이 끝나기 전에 applied 가 있습니다")
        }
    }
    T.True(changed > 0, "★★ " . label . ": 교체 뒤 확인(지문 계산)을 한 번도 보지 못했습니다 - 발행기를 건너뛰었습니다")
    T.True(spy.Seen.Length > changed, label . ": 교체 전 확인이 없습니다")
}

CasePublishWritesPendingBeforeTheFirstReplace() {
    dir := NewDir()
    repo := Repository(dir)
    repo.Load()
    spy := SpyHasher(dir, TablesText(dir))
    ch := NewChanges(dir, repo, SettingsPublisher({ Hasher: spy }))
    res := ch.PublishParts(LateCandidate(repo), Map(), "workbook-import")
    T.True(res.Ok)
    AssertPendingBeforeFirstReplace(spy, "읽어오기 발행")
    T.True(FileExist(SettingsPublisher.AppliedPathFor(dir)) != "")
    T.False(ch.HasPending())
}
T.Case("★★ 발행: 첫 교체 전에 pending 이 있고, 확인이 끝난 뒤에야 applied 가 생긴다 (중간 상태)", "CHG-01", CasePublishWritesPendingBeforeTheFirstReplace)

CaseRestoreWritesPendingBeforeTheFirstReplace() {
    dir := NewDir()
    repo := Repository(dir)
    repo.Load()
    snapPlain := NewChanges(dir, repo).Snapshots().Live()
    T.True(snapPlain.Ok)
    ; 표를 하나 바꿔 둔다 (복원이 되돌릴 것)
    cand := LateCandidate(repo)
    T.True(NewChanges(dir, repo).PublishParts(cand, Map(), "workbook-import").Ok)
    DirDelete(dir . "\.ot-state", true)
    before := TablesText(dir)
    spy := SpyHasher(dir, before)
    ch := NewChanges(dir, repo, SettingsPublisher({ Hasher: spy }))
    plan := ch.PlanRestore(snapPlain.Dir)
    T.True(plan.Ok && plan.HasChanges)
    T.True(ch.Restore(plan, snapPlain.Dir).Ok)
    AssertPendingBeforeFirstReplace(spy, "되돌리기 발행")
}
T.Case("★★ 되돌리기: 첫 교체 전에 pending 이 있다 (중간 상태)", "CHG-04", CaseRestoreWritesPendingBeforeTheFirstReplace)

CasePublishFailureReturnsProblemAndKeepsTables() {
    dir := NewDir()
    repo := Repository(dir)
    repo.Load()
    before := TablesText(dir)
    ; 표 한 장이 없으면 온전한 한 벌을 뜰 수 없다 -> 발행이 시작되지 않는다
    FileDelete(dir . "\" . ApprovalLevel.TableName)
    ch := NewChanges(dir, repo)
    res := ch.PublishParts(LateCandidate(repo), Map(), "workbook-import")
    T.False(res.Ok, "★ 백업을 못 떴는데 발행했습니다")
    T.True(res.Problem != "", "이유를 말하지 않습니다")
    T.False(SettingsPublisher.HasPending(dir), "발행이 시작되지 않았는데 pending 이 있습니다")
    T.False(InStr(CsvStore.ReadText(dir . "\" . RecipientEntry.TableName), "late@corp.internal") > 0
        , "★ 발행이 거절됐는데 새 표가 들어갔습니다")
}
T.Case("★ 백업을 못 떠서 거절되면 아무것도 쓰지 않고 이유를 돌려준다", "CHG-01", CasePublishFailureReturnsProblemAndKeepsTables)

CasePendingBlocksANewPublish() {
    dir := NewDir()
    repo := Repository(dir)
    repo.Load()
    ch := NewChanges(dir, repo)
    T.False(ch.HasPending(), "전제가 깨졌습니다")
    CsvStore.WriteTextAtomic(SettingsPublisher.PendingPathFor(dir), "operationId`tx`n")
    T.True(ch.HasPending(), "끝나지 않은 적용을 보지 못합니다")
    T.Equal(ch.PendingPath(), SettingsPublisher.PendingPathFor(dir))
    before := TablesText(dir)
    res := ch.PublishParts(LateCandidate(repo), Map(), "workbook-import")
    T.False(res.Ok, "★★ 끝나지 않은 적용이 있는데 새 발행을 시작했습니다")
    T.Equal(TablesText(dir), before, "★★ pending 중에 표가 바뀌었습니다")
    T.Equal(AppPaths.SnapshotSets(dir).Length, 0, "★ 시작하지도 않았는데 백업을 떴습니다")
}
T.Case("★★ 끝나지 않은 적용(pending)이 있으면 새 발행을 시작하지 않는다", "CHG-02", CasePendingBlocksANewPublish)

CaseActivationFailureIsOkButNotActivated() {
    dir := NewDir()
    repo := LoadFailsRepo(dir)
    repo.Load()
    ch := NewChanges(dir, repo)
    cand := LateCandidate(repo)
    repo.Fail := true
    res := ch.PublishParts(cand, Map(), "workbook-import")
    T.True(res.Ok, "★ 기록은 됐는데 실패로 돌려줍니다")
    T.Contains(CsvStore.ReadText(dir . "\" . RecipientEntry.TableName), "late@corp.internal", "기록은 디스크에 되어 있어야 합니다")
    T.True(FileExist(SettingsPublisher.AppliedPathFor(dir)) != "", "applied 기록이 없습니다")
    T.False(res.Activated, "★★ 다시 읽지 못했는데 갈아 끼웠다고 합니다")
    T.Contains(res.ActivateProblem, "설정을 다시 읽지 못했습니다", "이유를 알리지 않습니다")
    T.False(IsObject(res.Session), "갈아 끼우지 못했는데 새 작업 사본을 줍니다")
}
T.Case("★★ 기록은 됐는데 다시 읽지 못하면 Ok 이되 Activated=false 와 이유를 돌려준다", "CHG-03", CaseActivationFailureIsOkButNotActivated)

CasePublisherRefusalIsPassedThrough() {
    dir := NewDir()
    pub := FakePublisher({ Ok: false, Problem: "가짜 거절" })
    repo := Repository(dir)
    repo.Load()
    ch := NewChanges(dir, repo, pub)
    res := ch.PublishParts(LateCandidate(repo), Map(), "workbook-import")
    T.Equal(pub.Calls, 1)
    T.False(res.Ok)
    T.Equal(res.Problem, "가짜 거절")
    ; 성공이면 다시 읽고 이름을 풀어 준다
    pub2 := FakePublisher({ Ok: true, Written: ["a", "b"], SnapshotDir: dir . "\presets\_snapshots\20261101-120000" })
    res2 := NewChanges(dir, repo, pub2).PublishParts(Fx.StandardParts(), Map(), "workbook-import")
    T.True(res2.Ok)
    T.Equal(res2.SnapshotName, "20261101-120000")
    T.Equal(res2.Written.Length, 2)
}
T.Case("끼워 넣은 발행기의 거절 · 성공이 그대로 전해진다", "CHG-03", CasePublisherRefusalIsPassedThrough)

; ★★ 되돌리기도 같은 발행이다. 덮어쓸 파일을 **전부** 백업에 알려 준다 - 표가 참조하지 않는 본문도.
;   (설정 창 시험에서는 소스에서 "_SnapshotLiveWithout(files, 가 있다" 로 보았다.)
CaseRestoreBacksUpEveryFileItOverwrites() {
    dir := NewDir()
    ; 표가 참조하지 않는 본문 둘: bodies\ 안과 밖(옛 배치). 밖의 것은 알려 줘야만 한 벌에 들어간다.
    FileAppend("<html>복원될 글</html>", dir . "\bodies\loose.html", "UTF-8")
    DirCreate(dir . "\extra")
    FileAppend("<html>복원될 글</html>", dir . "\extra\loose.html", "UTF-8")
    ch := NewChanges(dir)
    snap := ch.Snapshots().Live("extra\loose.html")
    T.True(snap.Ok, snap.Reason)
    ; 그 사이 고쳤다
    CsvStore.WriteTextAtomic(dir . "\bodies\loose.html", "<html>지금 글</html>")
    CsvStore.WriteTextAtomic(dir . "\extra\loose.html", "<html>지금 글</html>")
    CsvStore.WriteTextAtomic(dir . "\bodies\body1.html", "<html>지금 본문</html>")

    plan := ch.PlanRestore(snap.Dir)
    T.True(plan.Ok, "계획을 세우지 못했습니다: " . (plan.HasProp("Problem") ? plan.Problem : ""))
    T.True(plan.HasChanges, "★ 표는 같고 HTML 만 달라도 되돌려야 합니다")
    res := ch.Restore(plan, snap.Dir)
    T.True(res.Ok, "되돌리지 못했습니다: " . (res.HasProp("Problem") ? res.Problem : ""))

    for rel in ["bodies\loose.html", "extra\loose.html"]
        T.Contains(CsvStore.ReadText(dir . "\" . rel), "복원될 글", rel . ": 복원이 되지 않았습니다")
    T.True(FileExist(SettingsPublisher.AppliedPathFor(dir)) != "", "★ applied 기록이 없습니다")
    ; 덮어쓰기 전 한 벌이 새로 생겼고 (처음 뜬 것 + 이것), 덮어쓴 파일이 고치기 전 내용으로 들어 있다
    sets := AppPaths.SnapshotSets(dir)
    T.Equal(sets.Length, 2, "★ 되돌리기 전에 한 벌을 남기지 않았습니다")
    before := res.SnapshotDir
    T.NotEqual(before, snap.Dir, "새 한 벌이 처음 뜬 한 벌 자리를 덮었습니다")
    for rel in ["bodies\loose.html", "extra\loose.html"] {
        T.True(FileExist(before . "\" . rel) != ""
            , "★★ 덮어쓴 파일이 되돌릴 자리 없이 사라졌습니다 (표가 참조하지 않는 본문): " . rel)
        T.Contains(CsvStore.ReadText(before . "\" . rel), "지금 글", "★ 뜬 것이 덮어쓰기 전 내용이 아닙니다: " . rel)
    }
    T.Contains(CsvStore.ReadText(before . "\bodies\body1.html"), "지금 본문", "★ 표가 참조하는 본문이 덮어쓰기 전 내용이 아닙니다")
    ; 기록의 출처는 설정 폴더 기준 상대 경로다
    T.Equal(SettingsPublisher().ReadApplied(dir)["source.kind"], "snapshot")
    T.Equal(SettingsPublisher().ReadApplied(dir)["operation"], "snapshot-restore")
}
T.Case("★★ 되돌리기: 덮어쓸 파일 전부(참조되지 않는 본문까지)를 백업에 넘기고 같은 발행을 지난다", "CHG-04", CaseRestoreBacksUpEveryFileItOverwrites)

CasePlanRestoreRefusesMissingSnapshotAndReportsNoChange() {
    dir := NewDir()
    ch := NewChanges(dir)
    bad := ch.PlanRestore(dir . "\presets\_snapshots\nope")
    T.False(bad.Ok, "없는 백업으로 계획을 세웠습니다")
    T.True(bad.Problem != "")
    snap := ch.Snapshots().Live()
    same := ch.PlanRestore(snap.Dir)
    T.True(same.Ok, same.HasProp("Problem") ? same.Problem : "")
    T.False(same.HasChanges, "지금과 똑같은 한 벌인데 바뀔 것이 있다고 합니다")
}
T.Case("없는 백업은 계획을 세우지 않고, 똑같은 한 벌은 바뀔 것이 없다고 한다", "CHG-04", CasePlanRestoreRefusesMissingSnapshotAndReportsNoChange)

; ★★ 목록은 낡을 수 있다: 고른 뒤에 그 한 벌이 실패로 표시되면 계획 · 적용 둘 다 거절한다.
CaseStaleListIsRefusedAtPlanAndApply() {
    dir := NewDir()
    ch := NewChanges(dir)
    snap := ch.Snapshots().Live()
    T.True(snap.Ok)
    CsvStore.WriteTextAtomic(dir . "\bodies\body1.html", "<html>지금 본문</html>")
    plan := ch.PlanRestore(snap.Dir)
    T.True(plan.Ok && plan.HasChanges, "전제: 계획이 서야 합니다")
    ; 목록을 만든 뒤에 표시 파일이 생겼다
    FileAppend("x", snap.Dir . "\" . AppPaths.IncompleteFlag)
    res := ch.Restore(plan, snap.Dir)
    T.False(res.Ok, "★★ 표시된 한 벌을 적용 단계에서 되돌렸습니다")
    T.Equal(res.Problem, Lang("ko").Tr("settings.restoreStale", snap.Dir))
    T.Contains(CsvStore.ReadText(dir . "\bodies\body1.html"), "지금 본문", "★★ 거절했는데 파일이 바뀌었습니다")
    T.Equal(FileExist(SettingsPublisher.AppliedPathFor(dir)), "", "거절했는데 발행 기록이 있습니다")
    again := ch.PlanRestore(snap.Dir)
    T.False(again.Ok, "★★ 표시된 한 벌로 계획을 세웠습니다")
    T.Equal(again.Problem, Lang("ko").Tr("settings.restoreStale", snap.Dir))
    ; 이름이 한 벌의 이름이 아닌 폴더(실패해 이름을 바꾼 것)도 같다
    renamed := AppPaths.SnapshotsDir(dir) . "\" . AppPaths.IncompletePrefix . "20261111-063045"
    DirCreate(renamed)
    for name in AppPaths.NewTables
        FileCopy(dir . "\" . name, renamed . "\" . name)
    T.False(ch.PlanRestore(renamed).Ok, "★★ 이름을 바꾼 실패한 벌로 계획을 세웠습니다")
    T.False(ch.Restore(plan, renamed).Ok, "★★ 이름을 바꾼 실패한 벌을 되돌렸습니다")
    T.False(ch.PlanRestore(AppPaths.SnapshotsDir(dir) . "\사라진").Ok)
}
T.Case("★★ 낡은 목록: 실패로 표시된 한 벌은 계획 · 적용 둘 다 거절한다", "CHG-10", CaseStaleListIsRefusedAtPlanAndApply)

CaseListBackupsIsNewestFirstAndSafe() {
    dir := NewDir()
    ch := NewChanges(dir)
    T.Equal(ch.ListBackups().Length, 0)
    for stamp in ["20200101-000001", "20200101-000003", "20200101-000002"] {
        d := AppPaths.SnapshotDir(dir, stamp)
        DirCreate(d)
        FileAppend("x", d . "\" . MenuRow.TableName, "UTF-8")
    }
    sets := ch.ListBackups()
    T.Equal(sets.Length, 3)
    T.Equal(sets[1].Stamp, "20200101-000003", "최신이 앞이어야 합니다")
    ; 폴더를 모르면 던지지 않고 빈 목록
    T.Equal(SettingsChanges({ Repo: "", DataDir: "" }).ListBackups().Length, 0)
}
T.Case("백업 목록은 최신이 앞이고 폴더를 몰라도 던지지 않는다", "CHG-04", CaseListBackupsIsNewestFirstAndSafe)

CaseCopyIntoCopiesAndNamesWhatIsMissing() {
    from := T.TempDir()
    to := T.TempDir()
    DirCreate(from . "\bodies\sub")
    FileAppend("a", from . "\bodies\sub\a.html", "UTF-8")
    SettingsChanges.CopyInto(["bodies\sub\a.html"], from, to)
    T.Equal(FileRead(to . "\bodies\sub\a.html", "UTF-8"), "a", "하위 폴더까지 복사해야 합니다")
    T.Throws(() => SettingsChanges.CopyInto(["nope.tsv"], from, to), "되돌릴 파일이 없습니다: nope.tsv")
    T.Throws(() => SettingsChanges.CopyInto(["nope.tsv"], from, to, Lang("pl")), "Nie znaleziono pliku do przywrócenia: nope.tsv")
}
T.Case("CopyInto 는 하위 폴더까지 복사하고, 없는 파일은 화면 언어로 말하며 던진다", "CHG-05", CaseCopyIntoCopiesAndNamesWhatIsMissing)

; --- 통합문서 읽어오기: 후보 읽기 -> 계획 -> 적용 -------------------------------------------

; 시험이 "고른 엑셀 파일" 로 쓰는 경로
XlsxIn(dir) => dir . "\AppSetting.xlsx"

; 통합문서 대신 정해 둔 후보를 돌려주는 가짜
class FakeWorkbook {
    __New(parts, ok := true) {
        this.P := parts
        this.OkFlag := ok
    }
    ReadCandidate(path, useLang := "") {
        if !FileExist(path)
            CsvStore.WriteTextAtomic(path, "fixture")
        return this.OkFlag ? { Ok: true, Parts: this.P, Fingerprint: FileHasher.Sha256(path) } : { Ok: false, Problem: "읽지 못했습니다" }
    }
}

NewBodiesCandidate(repo) {
    cand := repo.Parts()
    cand.Bodies.Push(RowMapper.Hydrate(BodyTemplate, Map("body_id", "BODY9", "body_name", "새 본문"
        , "file_name", "", "description", "", "enabled", "1"), "bodies_current.tsv"))
    cand.Warnings := []
    return cand
}

NewImportChanges(dir, repo, parts, ok := true) {
    return SettingsChanges({ Repo: repo, DataDir: dir, Workbook: FakeWorkbook(parts, ok) })
}

CaseReadCandidateReportsMissingBodiesAndProblems() {
    dir := NewDir()
    repo := Repository(dir)
    repo.Load()
    got := NewImportChanges(dir, repo, NewBodiesCandidate(repo)).ReadCandidate(XlsxIn(dir))
    T.True(got.Ok)
    T.Equal(got.Path, XlsxIn(dir))
    T.Equal(got.Missing.Length, 1)
    T.Equal(got.Missing[1].BodyId, "BODY9")
    bad := NewImportChanges(dir, repo, "", false).ReadCandidate(XlsxIn(dir))
    T.False(bad.Ok)
    T.Equal(bad.Problem, "읽지 못했습니다")
}
T.Case("읽어온 후보에서 HTML 이 없는 본문을 알려 주고, 못 읽으면 이유를 돌려준다", "CHG-07", CaseReadCandidateReportsMissingBodiesAndProblems)

CasePlanImportRefusesOrPlansTheEmptyFile() {
    dir := NewDir()
    repo := Repository(dir)
    repo.Load()
    ch := NewImportChanges(dir, repo, NewBodiesCandidate(repo))
    cand := ch.ReadCandidate(XlsxIn(dir))
    no := ch.PlanImport(cand, false)
    T.False(no.Ok, "★ 만들지 않겠다고 했는데 HTML 없는 본문을 허락했습니다")
    T.Contains(no.Problem, "BODY9", "무엇이 없는지 말하지 않습니다")
    yes := ch.PlanImport(cand, true)
    T.True(yes.Ok, yes.HasProp("Problem") ? yes.Problem : "")
    T.Equal(yes.NewFiles.Length, 1)
    T.Equal(yes.NewFiles[1], "bodies\body9.html", "빈 본문은 bodies 폴더 안에 만듭니다")
    T.False(yes.Same, "본문이 하나 늘었는데 같다고 합니다")
    T.True(yes.Diff.HasChanges)
    T.True(yes.Warnings.Length > 0, "사용하지 않는 새 본문의 경고가 빠졌습니다")
    ; 후보가 지금과 똑같으면 Same
    sameParts := repo.Parts()
    sameParts.Warnings := []
    same := NewImportChanges(dir, repo, sameParts)
    T.True(same.PlanImport(same.ReadCandidate(XlsxIn(dir)), false).Same)
}
T.Case("★ 계획: [아니요] 면 거절하고, [예] 면 만들 파일을 정하며, 같으면 Same", "CHG-07", CasePlanImportRefusesOrPlansTheEmptyFile)

CaseApplyImportCreatesPublishesAndKeepsEmptyFilesOutOfTheBackup() {
    dir := NewDir()
    repo := Repository(dir)
    repo.Load()
    ch := NewImportChanges(dir, repo, NewBodiesCandidate(repo))
    plan := ch.PlanImport(ch.ReadCandidate(XlsxIn(dir)), true)
    res := ch.ApplyImport(plan)
    T.True(res.Ok && res.Published, "발행되지 않았습니다")
    T.Equal(res.Created, 1)
    T.True(FileExist(dir . "\bodies\body9.html") != "", "빈 본문 파일을 만들지 않았습니다")
    sets := AppPaths.SnapshotSets(dir)
    T.Equal(sets.Length, 1)
    T.Equal(FileExist(sets[1].Path . "\bodies\body9.html"), "", "★ 백업에 방금 만든 빈 본문이 들어 있습니다")
    T.Equal(SettingsPublisher().ReadApplied(dir)["source.sha256"], plan.Fingerprint, "통합문서 지문을 기록에 남기지 않았습니다")
}
T.Case("★ 적용: 빈 파일을 만들고 발행하되 백업에는 빈 파일이 없다", "CHG-08", CaseApplyImportCreatesPublishesAndKeepsEmptyFilesOutOfTheBackup)

CaseTwoImportedBodiesShareOneMissingFile() {
    ; ★ 1.5.2 까지: 두 줄이 아직 없는 HTML 하나를 가리키면 적용이 도중에 멈추고 앱을 다시 켜도 풀리지 않았다
    for names in [["team.html", "team.html"], ["Team.html", "bodies\team.HTML"], ["", ""]] {
        dir := NewDir()
        repo := Repository(dir)
        repo.Load()
        parts := repo.Parts()
        parts.Warnings := []
        ids := (names[1] = "") ? ["ŁÓDŹ", "łódź"] : ["BODY8", "BODY9"]
        for i, id in ids
            parts.Bodies.Push(RowMapper.Hydrate(BodyTemplate, Map("body_id", id, "file_name", names[i]), BodyTemplate.TableName))
        ch := NewImportChanges(dir, repo, parts)
        plan := ch.PlanImport(ch.ReadCandidate(XlsxIn(dir)), true)
        T.True(plan.Ok, plan.HasProp("Problem") ? plan.Problem : "")
        res := ch.ApplyImport(plan)
        T.False(SettingsPublisher.HasPending(dir), "★★ 적용이 도중에 멈췄습니다 (" . ids[1] . " " . names[2] . ")")
        T.True(res.Ok, res.HasProp("Problem") ? res.Problem : "")
        T.Equal(res.Created, 1, "파일 하나에 한 번만 만듭니다 (" . names[2] . ")")
        T.Equal(DirExist(dir . "\bodies\bodies"), "", "★ 쓰이지 않는 자리에 파일을 만들었습니다")
    }
}
T.Case("★★ 읽어온 두 본문이 없는 HTML 하나를 함께 가리켜도 적용이 막히지 않는다", "CHG-08", CaseTwoImportedBodiesShareOneMissingFile)

CaseApplyImportSameTablesOnlyCreatesFiles() {
    dir := NewDir()
    repo := Repository(dir)
    repo.Load()
    FileDelete(dir . "\bodies\body1.html")
    sameParts := repo.Parts()
    sameParts.Warnings := []
    ch := NewImportChanges(dir, repo, sameParts)
    plan := ch.PlanImport(ch.ReadCandidate(XlsxIn(dir)), true)
    T.True(plan.Same)
    T.Equal(plan.NewFiles.Length, 1)
    res := ch.ApplyImport(plan)
    T.True(res.Ok)
    T.True(res.Published, "본문 추가도 발행을 거쳐야 합니다")
    T.Equal(res.Created, 1)
    T.True(FileExist(dir . "\bodies\body1.html") != "")
    T.Equal(AppPaths.SnapshotSets(dir).Length, 1)
    T.Equal(SettingsPublisher().ReadApplied(dir)["table.5.before"], "absent")
}
T.Case("★ 적용: 표가 같아도 승인된 빈 파일을 함께 발행한다", "CHG-08", CaseApplyImportSameTablesOnlyCreatesFiles)

; ★★ 빈 본문을 만드는 사이에 같은 이름의 **폴더**가 생기면 멈춘다 - 파일이 이미 있는 것처럼 넘어가면
;   본문 파일 없는 표를 들여놓는다 (3라운드 리뷰).
CaseApplyImportStopsWhenAFolderTakesTheBodyName() {
    dir := NewDir()
    repo := Repository(dir)
    repo.Load()
    FileDelete(dir . "\bodies\body1.html")
    sameParts := repo.Parts()
    sameParts.Warnings := []
    ch := SettingsChanges({ Repo: repo, DataDir: dir, Workbook: FakeWorkbook(sameParts, true) })
    plan := ch.PlanImport(ch.ReadCandidate(XlsxIn(dir)), true)
    T.Equal(plan.NewFiles.Length, 1, "전제가 깨졌습니다")
    DirCreate(dir . "\" . plan.NewFiles[1])
    res := ch.ApplyImport(plan)
    T.False(res.Ok, "★★ 본문 자리에 폴더가 생겼는데 적용을 계속했습니다")
    T.False(res.HasProp("Published") && res.Published, "★★ 본문 파일 없이 발행했습니다")
    T.True(DirExist(dir . "\bodies\body1.html") != "", "전제: 폴더가 생겼어야 합니다")
}
T.Case("★★ 적용: 빈 본문 자리에 폴더가 생기면 멈춘다", "CHG-11", CaseApplyImportStopsWhenAFolderTakesTheBodyName)

CaseApplyImportFailureCleansOnlyWithoutPending() {
    for pending in [false, true] {
        withPending := pending
        dir := NewDir()
        repo := Repository(dir)
        repo.Load()
        pubFn := () => CsvStore.WriteTextAtomic(SettingsPublisher.PendingPathFor(dir), "operationId`tx`n")
        pub := RefusingPublisher(withPending ? pubFn : "")
        ch := SettingsChanges({ Repo: repo, DataDir: dir, Workbook: FakeWorkbook(NewBodiesCandidate(repo)), Publisher: pub })
        plan := ch.PlanImport(ch.ReadCandidate(XlsxIn(dir)), true)
        res := ch.ApplyImport(plan)
        T.False(res.Ok)
        T.True(res.Published)
        T.Equal(FileExist(dir . "\bodies\body9.html"), "", "실제 폴더에 빈 파일이 먼저 생겼습니다")
    }
}
class RefusingPublisher {
    __New(onPublish := "") {
        this.OnPublish := onPublish
    }
    Publish(dataDir, tableNames, stage, snapshot, source := "", operation := "", plan := "") {
        if IsObject(this.OnPublish)
            this.OnPublish.Call()
        return { Ok: false, Problem: "거절" }
    }
}
T.Case("★ 적용: 발행기가 거절하면 빈 파일을 만들지 않는다", "CHG-08", CaseApplyImportFailureCleansOnlyWithoutPending)

; --- 본문 HTML 쓰기 ---------------------------------------------------------------------

CaseWriteBodyChecksPendingAndBacksUpOrAsks() {
    dir := NewDir()
    ch := NewChanges(dir)
    full := dir . "\bodies\body1.html"
    ; 덮어쓰면 한 벌이 남는다
    T.True(ch.WriteBody(full, "<html>새</html>").Ok)
    T.Equal(AppPaths.SnapshotSets(dir).Length, 1)
    ; 새 파일(하위 폴더 포함)은 덮어쓰는 것이 아니므로 한 벌이 늘지 않는다
    T.True(ch.WriteBody(dir . "\bodies\sub\new.html", "<html>n</html>").Ok)
    T.Equal(AppPaths.SnapshotSets(dir).Length, 1)
    ; 한 벌을 못 뜨면 재승인을 요구하고, 승인하면 쓴다
    FileDelete(dir . "\" . ApprovalLevel.TableName)
    r := ch.WriteBody(full, "<html>셋째</html>")
    T.False(r.Ok)
    T.True(r.HasProp("NeedsApproval"), "한 벌을 못 떴는데 묻지 않고 막았거나 썼습니다")
    T.Contains(CsvStore.ReadText(full), "새", "묻기 전에 썼습니다")
    T.True(ch.WriteBody(full, "<html>셋째</html>", true).Ok)
    T.Contains(CsvStore.ReadText(full), "셋째")
    ; pending 이 있으면 아무것도 쓰지 않는다
    CsvStore.WriteTextAtomic(SettingsPublisher.PendingPathFor(dir), "operationId`tx`n")
    b := ch.WriteBody(full, "<html>넷째</html>", true)
    T.True(b.HasProp("Blocked") && !b.Ok)
    T.Contains(CsvStore.ReadText(full), "셋째")
}
T.Case("★★ WriteBody: pending 이면 막고, 덮어쓰면 한 벌을 남기고, 못 남기면 재승인을 요구한다", "CHG-09", CaseWriteBodyChecksPendingAndBacksUpOrAsks)

; "없다" 를 본 뒤 쓰는 사이에 파일이 생긴 경우를 만든다 (새 파일 길의 만들기 직전에 먼저 써 둔다)
class RacingChanges extends SettingsChanges {
    _CreateNewBody(full, text) {
        CsvStore.WriteTextAtomic(full, "<html>먼저 온 글</html>")
        return super._CreateNewBody(full, text)
    }
}

CaseWriteBodyNewFilePathNeverOverwritesAFileThatAppeared() {
    dir := NewDir()
    repo := Repository(dir)
    repo.Load()
    ch := RacingChanges({ Repo: repo, DataDir: dir })
    full := dir . "\bodies\arrives.html"
    res := ch.WriteBody(full, "<html>내 글</html>")
    T.False(res.Ok, "★★ 그 사이 생긴 파일을 덮어썼습니다")
    T.True(res.HasProp("Appeared"), "생겼다고 알리지 않았습니다")
    T.Contains(CsvStore.ReadText(full), "먼저 온 글", "★★ 있던 파일이 바뀌었습니다")
    T.Equal(AppPaths.SnapshotSets(dir).Length, 0)
    ; 정말 새 파일이면 쓰인다
    ok := NewChanges(dir, repo).WriteBody(dir . "\bodies\fresh2.html", "<html>새</html>")
    T.True(ok.Ok)
    T.Contains(CsvStore.ReadText(dir . "\bodies\fresh2.html"), "새")
}
T.Case("★★ 새 파일 쓰기는 그 사이 생긴 파일을 덮어쓰지 않고 알린다", "CHG-09", CaseWriteBodyNewFilePathNeverOverwritesAFileThatAppeared)

CasePrepareClipboardBodyTextOnlyAndHtml() {
    ch := NewChanges(NewDir())
    txt := ch.PrepareClipboardBody("", "첫 줄`r`n둘째 <줄>")
    T.True(txt.TextOnly)
    T.Contains(txt.Doc, "&lt;줄&gt;")
    h := ch.PrepareClipboardBody('<p data-x="1">안녕</p>')
    T.False(h.TextOnly)
    T.False(InStr(h.Doc, "data-x") > 0, "걸러낼 것을 걸러내지 않았습니다")
    T.Contains(h.Doc, "<html>")
    r := ch.ReadBody(A_ScriptDir . "\nope.html")
    T.False(r.Exists)
    T.Equal(r.Problem, "")
}
T.Case("클립보드 본문은 글자만이면 HTML 로 바꾸고, 서식이면 걸러 머리를 붙인다", "CHG-09", CasePrepareClipboardBodyTextOnlyAndHtml)

; ★ L2 는 화면을 모른다. (소스를 읽는 구조 검사다 - 이 규칙은 동작으로 볼 수 없다)
CaseL2ClassesShowNothing() {
    for name in ["SettingsChanges.ahk", "SettingsSnapshots.ahk"] {
        code := ""
        for line in StrSplit(FileRead(A_ScriptDir . "\..\src\app\" . name, "UTF-8"), "`n") {
            if (SubStr(Trim(line), 1, 1) = ";")
                continue
            code .= line . "`n"
        }
        for banned in ["MsgBox(", "Gui(", "ToolTip(", "InputBox(", "TrayTip(", "FileSelect(", "DirSelect("]
            T.False(InStr(code, banned) > 0, name . " 이 화면을 띄웁니다: " . banned)
    }
}
T.Case("★ SettingsChanges · SettingsSnapshots 는 화면을 띄우지 않는다 (L2)", "CHG-06", CaseL2ClassesShowNothing)

; 지금 본문 파일이 없어 막혀 있던 메뉴는, 빈 파일을 만들며 읽어오면 이제 전달된다 - 확인 창이 그것을 말해야 한다
CasePlanImportKnowsMissingLiveBody() {
    dir := NewDir()
    repo := Repository(dir)
    repo.Load()
    FileDelete(dir . "\bodies\body1.html")
    ch := NewImportChanges(dir, repo, NewBodiesCandidate(repo))
    plan := ch.PlanImport(ch.ReadCandidate(XlsxIn(dir)), true)
    T.True(plan.Ok, plan.HasProp("Problem") ? plan.Problem : "")
    text := ""
    for l in plan.Diff.Lines
        text .= l . "`n"
    T.Contains(text, "이제 전달됩니다", "★ 본문 파일이 없던 메뉴가 전달되기 시작하는 것을 말하지 않습니다: " . text)
    T.Contains(text, "approver1@", "누구에게 가는지 보여야 합니다")
}
T.Case("★ 계획: 본문 파일이 없던 메뉴가 이제 전달되는 것을 보인다", "CHG-07", CasePlanImportKnowsMissingLiveBody)

; 읽어오기가 실제로 그 검사를 지나는가, 그리고 고친 뒤의 차이가 눈에 보이는가
CasePlanImportRefusesHiddenAddress() {
    dir := NewDir()
    repo := Repository(dir)
    repo.Load()
    cand := NewBodiesCandidate(repo)
    g := cand.Groups[1]          ; 새 줄로 넣는다 - 후보의 줄은 지금 설정의 줄과 같은 객체다
    cand.Groups.Push(Fx.Rcpt(g.GroupId, "anna@corp.internal" . Chr(0x200B)))
    ch := NewImportChanges(dir, repo, cand)
    plan := ch.PlanImport(ch.ReadCandidate(XlsxIn(dir)), true)
    T.False(plan.Ok, "★ 보이지 않는 글자가 든 주소를 받았습니다")
    T.Contains(plan.HasProp("Problem") ? plan.Problem : "", "anna@corp.internal[U+200B]", "어느 주소인지 말해야 합니다")
}
T.Case("★ 계획: 보이지 않는 글자가 든 새 주소를 거절한다", "CHG-07", CasePlanImportRefusesHiddenAddress)

CasePlanImportFromStoppedEngineShowsWhoReceives() {
    dir := NewDir()
    repo := Repository(dir)
    repo.Load()
    good := repo.Parts()
    good.Warnings := []
    repo._menuRows.Push(Fx.ItemExtra("1", "Broken", "Link", Map("action", "openurl", "target", "")))
    ch := NewImportChanges(dir, repo, good)
    plan := ch.PlanImport(ch.ReadCandidate(XlsxIn(dir)), true)
    T.True(plan.Ok, plan.HasProp("Problem") ? plan.Problem : "")
    T.True(plan.Diff.Recipients.NowSends.Length > 0, "★ 엑셀로 고쳐 다시 전달되는 메뉴를 보이지 않습니다")
}
T.Case("★ 계획: 전달 기능이 꺼져 있었으면 다시 전달되는 메뉴를 보인다", "CHG-07", CasePlanImportFromStoppedEngineShowsWhoReceives)

; ★ 파일은 새 설정인데 전달 기능이 옛 설정을 쥐고 있으면, 승인 창은 전달 기능을 기준으로 말한다
CasePlanImportComparesWithWhatRuns() {
    dir := NewDir()
    repo := Repository(dir)
    repo.Load()
    old := repo.Parts()
    old.Menus := old.Menus.Clone()
    row := ""
    for i, m in old.Menus {
        if (m.IsForward && row = "") {
            row := m.Clone()
            row.ToEmails := "alice@corp.internal"
            old.Menus[i] := row
        }
    }
    T.True(row != "", "시험 자료에 전달 메뉴가 없습니다")
    got := { Ok: true, Parts: repo.Parts(), Path: "", Fingerprint: "", Missing: [], Html: [], Kind: "xlsx" }
    got.Parts.Warnings := []
    plan := SettingsChanges({ Repo: repo, DataDir: dir, Running: () => old }).PlanImport(got, false)
    T.True(plan.Ok, plan.Ok ? "" : plan.Problem)
    T.False(plan.Same, "★ 전달 기능은 옛 설정인데 바꿀 것이 없다고 합니다")
    text := ""
    for l in plan.Diff.Lines
        text .= l . "`n"
    T.Contains(text, "alice@corp.internal", "★ 빠지는 사람이 보이지 않습니다")
    ; 전달 기능과는 같아도 저장된 파일이 다르면 "같다" 고 하지 않는다
    back := { Ok: true, Parts: { Levels: old.Levels, Menus: old.Menus, Groups: old.Groups, Bodies: old.Bodies, Warnings: [] }, Path: "", Fingerprint: "", Missing: [], Html: [], Kind: "xlsx" }
    plan := SettingsChanges({ Repo: repo, DataDir: dir, Running: () => old }).PlanImport(back, false)
    T.True(plan.Ok, plan.Ok ? "" : plan.Problem)
    T.False(plan.Same, "★ 저장된 파일이 다른데 바꿀 것이 없다고 합니다 - 다시 켜면 다른 설정이 됩니다")
    ; 둘 다 같으면 같다
    plan := SettingsChanges({ Repo: repo, DataDir: dir, Running: () => repo.Parts() }).PlanImport(got, false)
    T.True(plan.Ok && plan.Same)
    ; 전달 기능이 시작되지 않았으면 그렇게 말한다
    plan := SettingsChanges({ Repo: repo, DataDir: dir, Running: () => 0 }).PlanImport(back, false)
    text := ""
    for l in plan.Diff.Lines
        text .= l . "`n"
    T.Contains(text, "꺼져 있어", "★ 전달 기능이 꺼져 있다는 말이 없습니다")
}
T.Case("★ 읽어오기 승인은 전달 기능이 쓰는 설정과 비교한다", "CHG-07", CasePlanImportComparesWithWhatRuns)

; ★ 기록한 뒤 다시 읽기에 실패하면 저장소도 전달 기능도 옛것이다. 옛 통합문서를 다시 읽어와도 "같다" 고 하지 않는다.
CaseSameLooksAtTheDisk() {
    dir := NewDir()
    repo := LoadFailsRepo(dir)
    repo.Load()
    old := repo.Parts()
    ch := SettingsChanges({ Repo: repo, DataDir: dir, Running: () => old })
    cand := LateCandidate(repo)
    src := Map()
    src["kind"] := "workbook"
    repo.Fail := true
    res := ch.PublishParts(cand, src, "import")
    T.True(res.Ok && !res.Activated, "시험 준비: 기록은 되고 다시 읽기는 실패해야 합니다")
    back := { Ok: true, Parts: repo.Parts(), Path: "", Fingerprint: "", Missing: [], Html: [], Kind: "xlsx" }
    back.Parts.Warnings := []
    T.False(ch.PlanImport(back, false).Ok, "다시 읽지 못한 설정으로 계획했습니다")
    FileDelete(dir . "\" . MenuRow.TableName)
    T.False(ch.PlanImport(back, false).Ok, "표가 없는데 계획했습니다")
}
T.Case("★ 바꿀 것이 없다고 하기 전에 디스크를 본다", "CHG-07", CaseSameLooksAtTheDisk)

; ★ 파일은 백업과 같아도 전달 기능이 다른 설정을 쓰고 있으면 되돌릴 것이 있다
CaseRestoreLooksAtWhatRuns() {
    dir := NewDir()
    repo := Repository(dir)
    repo.Load()
    set_ := dir . "\presets\_snapshots\20261201-090000"
    DirCreate(set_)
    for name in AppPaths.NewTables
        FileCopy(dir . "\" . name, set_ . "\" . name)
    old := repo.Parts()
    old.Menus := old.Menus.Clone()
    for i, m in old.Menus {
        if m.IsForward {
            old.Menus[i] := m.Clone()
            old.Menus[i].ToEmails := "alice@corp.internal"
            break
        }
    }
    plan := SettingsChanges({ Repo: repo, DataDir: dir, Running: () => old }).PlanRestore(set_)
    T.True(plan.Ok, plan.Ok ? "" : plan.Problem)
    T.True(plan.HasChanges, "★ 전달 기능이 옛 사람에게 보내는데 바꿀 것이 없다고 합니다")
    T.Contains(SnapshotRestore.Summary(plan), "alice@corp.internal")
    T.Contains(SnapshotRestore.Summary(plan), "이미 이 내용이", "★ 파일은 이미 같은데 왜 되돌리는지 말하지 않습니다")
    T.False(InStr(SnapshotRestore.Summary(plan), "서로 다릅니다") > 0, "★ 덮이는 것이 없는데 덮인다고 합니다")
    plan := SettingsChanges({ Repo: repo, DataDir: dir, Running: () => repo.Parts() }).PlanRestore(set_)
    T.False(plan.HasChanges, "같은데 바뀐다고 합니다")
}
T.Case("★ 되돌리기도 전달 기능이 쓰는 설정을 본다", "CHG-07", CaseRestoreLooksAtWhatRuns)

; ★ 파일을 손으로 고쳐 두었으면(아직 다시 읽지 않았다) 승인 창이 그것을 말한다 - 받아들이면 덮인다
CaseHandEditedFilesAreMentioned() {
    dir := NewDir()
    repo := Repository(dir)
    repo.Load()
    running := repo.Parts()
    ch := SettingsChanges({ Repo: repo, DataDir: dir, Running: () => running })
    T.True(ch.Snapshots().Live().Ok)
    got := { Ok: true, Parts: LateCandidate(repo), Path: "", Fingerprint: "", Missing: [], Html: [], Kind: "xlsx" }
    got.Parts.Warnings := []
    T.False(ch.PlanImport(got, false).FilesDiffer, "같은데 다르다고 합니다")
    FileAppend("Hand_1`thand@corp.internal`t`t1`n", dir . "\" . RecipientEntry.TableName, "UTF-8-RAW")
    again := Repository(dir)
    again.Load()
    T.Equal(again.Parts().Groups.Length, running.Groups.Length + 1, "시험 준비: 손으로 고친 줄이 읽혀야 합니다")
    T.False(ch.PlanImport(got, false).Ok)
    T.False(ch.PlanRestore(ch.ListBackups()[1].Path).Ok)
    repo.Reload()
    T.True(ch.PlanImport(got, false).FilesDiffer, "★ 손으로 고친 줄이 덮이는데 말하지 않습니다 (읽어오기)")
    plan := ch.PlanRestore(ch.ListBackups()[1].Path)
    T.True(plan.Ok && plan.HasChanges && plan.FilesDiffer, "★ 손으로 고친 줄이 덮이는데 말하지 않습니다 (되돌리기)")
}
T.Case("★ 손으로 고친 파일이 덮이면 승인 창이 말한다", "CHG-07", CaseHandEditedFilesAreMentioned)

; 파일이 잠깐 잠겨 읽지 못한 것은 "다르다" 도 "같다" 도 아니다
CaseLockedFileIsNeitherSameNorDifferent() {
    dir := NewDir()
    repo := Repository(dir)
    repo.Load()
    ch := SettingsChanges({ Repo: repo, DataDir: dir, Running: () => repo.Parts() })
    got := { Ok: true, Parts: repo.Parts(), Path: "", Fingerprint: "", Missing: [], Html: [], Kind: "xlsx" }
    got.Parts.Warnings := []
    lock := FileOpen(dir . "\" . MenuRow.TableName, "rw-rwd")
    plan := ch.PlanImport(got, false)
    lock.Close()
    T.False(plan.Ok, "잠긴 파일로 계획했습니다")
}
T.Case("잠긴 파일을 다르다고도 같다고도 하지 않는다", "CHG-07", CaseLockedFileIsNeitherSameNorDifferent)

; ★ 빠진 본문이라고 본 뒤에 사용자가 읽을 수 없는 파일(ANSI)을 넣었다 - "빈 파일이 생긴다" 고 치고 전달된다고 하지 않는다
CaseBodyThatArrivesMeanwhileIsRead() {
    dir := NewDir()
    repo := Repository(dir)
    repo.Load()
    body := dir . "\bodies\body1.html"
    FileDelete(body)
    parts := LateCandidate(repo)
    parts.Warnings := []
    ch := NewImportChanges(dir, repo, parts)
    cand := ch.ReadCandidate(XlsxIn(dir))
    plan := ch.PlanImport(cand, true)
    T.True(plan.Ok && plan.NewFiles.Length = 1 && plan.Diff.Recipients.NowSends.Length > 0, "시험 준비: 빈 파일로 전달이 풀려야 합니다")
    FileAppend("<p>za" . Chr(0x17C) . Chr(0xF3) . Chr(0x142) . "</p>", body, "CP1250")
    late := ch.PlanImport(cand, true)
    T.True(late.Ok, late.Ok ? "" : late.Problem)
    T.Equal(late.NewFiles.Length, 0, "★ 이미 있는 파일을 만들겠다고 합니다")
    T.Equal(late.Diff.Recipients.NowSends.Length, 0, "★ 읽지 못하는 본문인데 이제 전달된다고 합니다")
    ; 계획과 적용 사이에 들어와도 표를 들여놓지 않는다
    res := ch.ApplyImport(plan)
    T.False(res.Ok, "★ 읽지 못하는 본문을 가리키는 표를 들여놓았습니다")
    T.Contains(res.Problem, "body1.html")
    T.True(FileExist(body) != "", "★ 사용자가 넣은 파일을 지웠습니다")
    T.False(InStr(CsvStore.ReadText(dir . "\" . RecipientEntry.TableName), "late@corp.internal") > 0)
    ; 먼저 보는 다른 자리(설정 폴더 바로 아래)에 들어와도 같다 - 만든 빈 파일은 쓰이지 않으므로 지운다
    FileMove(body, dir . "\body1.html")
    T.False(ch.ApplyImport(plan).Ok, "★ 전달은 읽지 못하는 파일을 먼저 보는데 표를 들여놓았습니다")
    T.Equal(FileExist(body), "", "멈췄는데 만든 빈 파일이 남았습니다")
    T.False(InStr(CsvStore.ReadText(dir . "\" . RecipientEntry.TableName), "late@corp.internal") > 0)
    FileDelete(dir . "\body1.html")
    ; 읽을 수 있는 파일이면 그대로 쓴다
    FileAppend("<p>ok</p>", body, "UTF-8")
    T.False(ch.ApplyImport(plan).Ok)
    T.True(ch.ApplyImport(ch.PlanImport(cand, true)).Ok)
    T.Contains(CsvStore.ReadText(body), "<p>ok</p>", "★ 사용자가 넣은 파일을 덮었습니다")
}
T.Case("★ 그 사이 들어온 본문 파일은 읽어 보고 판단한다", "CHG-07", CaseBodyThatArrivesMeanwhileIsRead)

; ★ 전달 기능이 시작되지 않았으면(단축키를 못 걸었다 등) 같은 설정으로도 다시 시작해 볼 수 있다
CaseSameSettingsCanRetryTheStart() {
    dir := NewDir()
    repo := Repository(dir)
    repo.Load()
    got := { Ok: true, Parts: repo.Parts(), Path: "", Fingerprint: "", Missing: [], Html: [], Kind: "xlsx" }
    got.Parts.Warnings := []
    ch := SettingsChanges({ Repo: repo, DataDir: dir, Running: () => 0 })
    T.True(ch.Snapshots().Live().Ok)
    snap := ch.ListBackups()[1].Path
    plan := ch.PlanImport(got, false)
    T.True(plan.Ok && !plan.Same && plan.Retry, "★ 전달 기능이 꺼져 있는데 바꿀 것이 없다고 끝냅니다 (읽어오기)")
    back := ch.PlanRestore(snap)
    T.True(back.Ok && back.HasChanges && back.Retry, "★ 전달 기능이 꺼져 있는데 바꿀 것이 없다고 끝냅니다 (되돌리기)")
    T.Contains(SnapshotRestore.Summary(back), "다시 시작해")
    res := ch.Restore(back, snap)
    T.True(res.Ok && res.Activated, "같은 한 벌을 다시 적용하지 못했습니다")
    ; 전달 기능이 돌고 있거나, 전달 기능을 모르는 창(--manager)이면 같은 것은 같은 것이다
    for opts in [{ Repo: repo, DataDir: dir, Running: () => repo.Parts() }, { Repo: repo, DataDir: dir }] {
        calm := SettingsChanges(opts)
        T.True(calm.PlanImport(got, false).Same)
        T.False(calm.PlanRestore(snap).HasChanges)
    }
}
T.Case("★ 전달 기능이 꺼져 있으면 같은 설정으로 다시 시작해 볼 수 있다", "CHG-07", CaseSameSettingsCanRetryTheStart)

; ★ 파일에는 이미 들여놓을 내용이 있으면(적용한 뒤 다시 읽기에 실패했다) "덮인다" 고 하지 않는다
CaseFilesAlreadyThereAreNotOverwritten() {
    dir := NewDir()
    repo := Repository(dir)
    repo.Load()
    old := repo.Parts()
    cand := LateCandidate(repo)
    cand.Warnings := []
    ch := SettingsChanges({ Repo: repo, DataDir: dir, Running: () => old })
    got := { Ok: true, Parts: cand, Path: "", Fingerprint: "", Missing: [], Html: [], Kind: "xlsx" }
    repo.WriteParts(cand, dir)
    stale := ch.PlanImport(got, false)
    T.False(stale.Ok, "다시 읽지 않은 설정으로 적용을 계획했습니다")
    T.Contains(stale.Problem, Trim(Lang("ko").Tr("data.changedFile", "")))
    T.True(repo.Reload(), "디스크의 설정을 다시 읽지 못했습니다")
    plan := ch.PlanImport(got, false)
    T.True(plan.Ok, plan.Ok ? "" : plan.Problem)
    T.False(plan.Same, "전달 기능이 아직 옛 설정을 사용합니다")
    T.True(plan.FilesAhead, "★ 파일에는 이미 있다는 말이 없습니다")
    T.False(plan.FilesDiffer, "★ 사라지는 것이 없는데 덮인다고 합니다")
}
T.Case("★ 파일에 이미 있는 내용을 덮인다고 하지 않는다", "CHG-07", CaseFilesAlreadyThereAreNotOverwritten)

; 막는 실수(확인 창 전에 거절)와 짚어만 주는 실수
CaseWhatIsRefusedAndWhatIsOnlyFlagged() {
    for how in ["noTo", "badEmail", "noForward", "prefix"] {
        dir := NewDir()
        repo := Repository(dir)
        repo.Load()
        parts := LateCandidate(repo)
        parts.Warnings := []
        for i, m in parts.Menus {
            if !m.IsForward
                continue
            m := parts.Menus[i] := m.Clone()
            if (how = "noTo")
                m.ToGroups := "", m.ToEmails := ""
            else if (how = "badEmail")
                m.ToEmails := "kim@corp"
            else if (how = "noForward")
                m.Action := "pastesnippet"
            else
                m.ToEmails := "'kim@corp.internal"
            break
        }
        plan := NewImportChanges(dir, repo, parts).PlanImport({ Ok: true, Parts: parts, Path: "", Fingerprint: "", Missing: [], Html: [], Kind: "xlsx" }, false)
        refused := (how = "noTo" || how = "badEmail")
        T.Equal(plan.Ok ? 0 : 1, refused ? 1 : 0, how . ": " . (plan.Ok ? "거절하지 않았습니다" : plan.Problem))
        if plan.Ok
            T.True(plan.Diff.Flags.Length > 0, "실수로 보이는 것을 짚지 않습니다: " . how)
    }
}
T.Case("받는 사람이 비었거나 틀리면 거절하고, 덜 중한 실수는 짚는다", "CHG-07", CaseWhatIsRefusedAndWhatIsOnlyFlagged)


CaseBodyMappingChangedOnDisk() {
    dir := NewDir()
    ch := NewChanges(dir)
    path := dir . "\" . BodyTemplate.TableName
    full := dir . "\bodies\body1.html"
    before := FileHasher.Sha256(full)
    CsvStore.WriteTextAtomic(path, StrReplace(CsvStore.ReadText(path), "body1.html", "other.html"))
    T.True(ch.WriteBody(full, "wrong", true).HasProp("Moved"))
    T.Equal(FileHasher.Sha256(full), before)
    T.False(ch.WriteBody(dir . "\menus_current.tsv", "wrong", true).Ok)
}
T.Case("트레이 다시 읽기 전에도 본문 연결 변경을 확인한다", "CHG-09", CaseBodyMappingChangedOnDisk)


CaseWorkbookBytesChangedAfterRead() {
    for same in [false, true] {
        dir := NewDir()
        repo := Repository(dir)
        repo.Load()
        parts := same ? repo.Parts() : NewBodiesCandidate(repo)
        parts.Warnings := []
        ch := NewImportChanges(dir, repo, parts)
        plan := ch.PlanImport(ch.ReadCandidate(XlsxIn(dir)), true)
        T.True(plan.Ok && plan.Same = same)
        before := TablesText(dir)
        CsvStore.WriteTextAtomic(plan.Path, "new workbook")
        T.False(ch.ApplyImport(plan).Ok)
        T.Equal(TablesText(dir), before)
        T.False(SettingsPublisher.HasPending(dir))
        T.Equal(FileExist(dir . "\bodies\body9.html"), "")
    }
}
T.Case("변경 0건도 승인 뒤 엑셀 원본을 다시 대조한다", "CHG-12", CaseWorkbookBytesChangedAfterRead)

CaseWorkbookReopenedAfterPreview() {
    dir := NewDir(), repo := Repository(dir), repo.Load()
    ch := NewImportChanges(dir, repo, NewBodiesCandidate(repo))
    plan := ch.PlanImport(ch.ReadCandidate(XlsxIn(dir)), true)
    T.True(plan.Ok)
    before := TablesText(dir)
    holder := FileOpen(plan.Path, "rw-w")
    try {
        T.True(SettingsChanges.SourceMatches(plan), "전제: 저장된 바이트는 같아야 한다")
        res := ch.ApplyImport(plan)
        T.False(res.Ok)
        T.Contains(res.Problem, "엑셀에서 열려 있습니다")
        T.Equal(TablesText(dir), before)
        T.Equal(ch.ListBackups().Length, 0)
    } finally {
        holder.Close()
    }
    T.True(ch.ApplyImport(plan).Ok, "파일을 닫았고 지문도 같으므로 적용할 수 있어야 한다")
}
T.Case("미리보기 후 다시 연 엑셀은 적용을 중단한다", "CHG-12", CaseWorkbookReopenedAfterPreview)

CaseRestorePinnedToApprovedCopy() {
    for target in ["original", "copy", "live"] {
        dir := NewDir()
        ch := NewChanges(dir)
        snap := ch.Snapshots().Live()
        body := "\bodies\body1.html"
        CsvStore.WriteTextAtomic(dir . body, "live")
        plan := ch.PlanRestore(snap.Dir)
        T.True(plan.Ok && plan.HasChanges)
        folder := target = "copy" ? plan.Copy.Dir : (target = "original" ? snap.Dir : dir)
        CsvStore.WriteTextAtomic(folder . body, "new bytes")
        res := ch.Restore(plan, snap.Dir)
        T.False(res.Ok, target)
        T.Equal(CsvStore.ReadText(dir . body), target = "live" ? "new bytes" : "live")
        T.False(ch.HasPending())
    }
}
T.Case("되돌릴 원본 · 준비 사본 · 덮어쓸 본문이 바뀌면 멈춘다", "CHG-12", CaseRestorePinnedToApprovedCopy)

class AlteredStageRepo extends Repository {
    WriteParts(parts, dir) {
        super.WriteParts(parts, dir)
        FileAppend("Other_1`tother@example.com`t`t1`n", dir . "\" . RecipientEntry.TableName, "UTF-8-RAW")
    }
}

CaseDifferentValidStageIsRejected() {
    dir := NewDir()
    repo := AlteredStageRepo(dir)
    repo.Load()
    ch := NewChanges(dir, repo)
    before := TablesText(dir)
    T.False(ch.PublishParts(LateCandidate(repo), Map(), "import").Ok)
    T.Equal(TablesText(dir), before)
    T.Equal(ch.ListBackups().Length, 0)
    T.False(ch.HasPending())
}
T.Case("유효한 표라도 승인한 후보와 다르면 백업 전에 거절한다", "CHG-12", CaseDifferentValidStageIsRejected)

CaseMenuFormatAndActivationStamp() {
    dir := NewDir()
    repo := Repository(dir)
    repo.Load()
    ch := NewChanges(dir, repo)
    old := repo.LoadedStamp
    res := ch.PublishParts(LateCandidate(repo), Map(), "import")
    T.True(res.Ok && res.Activated)
    T.Equal(SettingsPublisher().ReadApplied(dir)["menus.format"], "2")
    current := repo.Current
    T.Throws(() => repo.LoadVerified(old), "")
    T.True(repo.Current = current)
    FileCopy(A_ScriptDir . "\fixtures\format1\" . MenuRow.TableName, dir . "\" . MenuRow.TableName, true)
    T.Throws(() => repo.Load(), "")
    T.True(repo.Current = current)
}
T.Case("승인한 지문과 다르거나 주소 열이 사라지면 엔진을 유지한다", "CHG-12", CaseMenuFormatAndActivationStamp)

; ==============================================================================
; 공유 파일 (.otset) - 내보낸 것을 다른 PC 의 설정 폴더에 들여놓는다
; ==============================================================================

OneRow(seq, l1, l2, action, target, on := "1") => RowMapper.Hydrate(MenuRow, Map("seq", seq, "level1", l1, "level2", l2
    , "action", action, "target", target, "enabled", on), MenuRow.TableName)

; dir 의 설정에 메뉴 줄을 더해 공유 파일로 만든다
ShareWith(rows*) {
    dir := NewDir(), repo := Repository(dir)
    repo.Load()
    parts := repo.Parts()
    parts.Groups.Push(Fx.Rcpt("Late_1", "late@corp.internal", "늦게"))
    parts.Menus.Push(rows*)
    repo.WriteParts(parts, dir)
    CsvStore.WriteTextAtomic(dir . "\bodies\body1.html", "<p>보낸 사람의 글</p>")
    path := T.TempDir() . "\share.otset"
    res := NewChanges(dir).Export(path)
    T.True(res.Ok, res.Ok ? "" : res.Problem)
    return { Dir: dir, Path: path }
}
Planned(ch, path, createMissing := false) {
    cand := ch.ReadCandidate(path)
    T.True(cand.Ok, cand.Ok ? "" : cand.Problem)
    plan := ch.PlanImport(cand, createMissing)
    T.True(plan.Ok, plan.Ok ? "" : plan.Problem)
    return plan
}

CaseShareReachesAnotherPc() {
    from := ShareWith(), dir := NewDir(), ch := NewChanges(dir)
    FileAppend("[App]`nMine=1`n", dir . "\settings.ini", "UTF-8")
    ini := FileRead(dir . "\settings.ini", "UTF-8"), old := TablesText(dir)
    plan := Planned(ch, from.Path)
    T.Equal(TablesText(dir), old, "★ 승인 전에 썼습니다")
    T.Equal(plan.ChangedFiles.Length, 1), T.Equal(plan.ChangedFiles[1], "bodies\body1.html")
    T.Equal(plan.Put.Count, 1, "글이 같은 본문까지 다시 씁니다")
    res := ch.ApplyImport(plan)
    T.True(res.Ok, res.Ok ? "" : res.Publish.Problem)
    T.Equal(TablesText(dir), TablesText(from.Dir), "★★ 받은 설정이 보낸 설정과 다릅니다")
    T.Equal(CsvStore.ReadText(dir . "\bodies\body1.html"), "<p>보낸 사람의 글</p>", "★★ 본문 글이 오지 않았습니다")
    T.Equal(FileRead(dir . "\settings.ini", "UTF-8"), ini, "★ 이 PC 설정을 건드렸습니다")
    sets := AppPaths.SnapshotSets(dir)
    T.Equal(sets.Length, 1, "★ 들여놓기 전의 한 벌이 없습니다")
    T.False(InStr(CsvStore.ReadText(sets[1].Path . "\bodies\body1.html"), "보낸 사람의") > 0, "★ 백업의 본문이 이미 새 글입니다")
    T.Equal(SettingsPublisher().ReadApplied(dir)["source.kind"], "package")
    again := Planned(NewChanges(dir), from.Path)
    T.True(again.Same && !again.Put.Count, "★ 같은 파일을 또 골랐는데 바꿀 것이 있다고 합니다")
}
T.Case("★★ 공유: 다른 폴더에 표와 본문이 그대로 들어가고 되돌릴 한 벌이 남는다", "SHR-01", CaseShareReachesAnotherPc)

CaseOnlyTheBodyDiffers() {
    dir := NewDir(), ch := NewChanges(dir), path := T.TempDir() . "\s.otset"
    T.True(ch.Export(path).Ok)
    CsvStore.WriteTextAtomic(dir . "\bodies\body1.html", "<p>내가 망친 글</p>")
    plan := Planned(ch, path)
    T.True(plan.Same), T.Equal(plan.Put.Count, 1, "★ 본문만 다른 것을 같다고 합니다")
    T.True(ch.ApplyImport(plan).Ok)
    T.False(InStr(CsvStore.ReadText(dir . "\bodies\body1.html"), "망친") > 0, "★ 본문이 바뀌지 않았습니다")
}
T.Case("★ 본문 글만 달라도 들여놓는다", "SHR-01", CaseOnlyTheBodyDiffers)

CaseBodyGoesWhereThisPcReads() {
    from := ShareWith(), dir := NewDir(), ch := NewChanges(dir)
    CsvStore.WriteTextAtomic(dir . "\body1.html", "<p>설정 폴더 바로 아래의 옛 글</p>")
    plan := Planned(ch, from.Path)
    T.Equal(plan.ChangedFiles[1], "body1.html")
    T.True(ch.ApplyImport(plan).Ok)
    T.Contains(CsvStore.ReadText(dir . "\body1.html"), "보낸 사람의", "★★ 전달할 때 읽는 파일에는 옛 글이 남았습니다")
    ; 계획 뒤에 그 앞자리에 파일이 생기면 멈춘다
    dir := NewDir(), ch := NewChanges(dir), plan := Planned(ch, from.Path)
    CsvStore.WriteTextAtomic(dir . "\body1.html", "끼어든 글")
    T.False(ch.ApplyImport(plan).Ok, "★★ 들여놓아도 옛 글이 전달되는 자리를 놓쳤습니다")
}
T.Case("★★ 본문은 이 PC 가 읽는 자리에 놓는다", "SHR-02", CaseBodyGoesWhereThisPcReads)

; 설정 폴더 바로 아래에 글이 같은 파일이 있으면 쓸 것이 없다. 지금 표가 그 파일을 쓰지 않으면 백업에도 없다 - 그래서
;   발행이 언제나 멈췄다 (8묶음 네온 1라운드, 중대).
CaseSameBodyAlreadyThere() {
    from := ShareWith(), dir := NewDir(), ch := NewChanges(dir)
    repo := Repository(dir), repo.Load()
    parts := repo.Parts()
    parts.Bodies := [RowMapper.Hydrate(BodyTemplate, Map("body_id", "MINE", "file_name", "mine.html"), BodyTemplate.TableName)]
    CsvStore.WriteTextAtomic(dir . "\bodies\mine.html", "x")
    for row in parts.Menus
        row.BodyId := (row.BodyId = "NONE" || row.BodyId = "") ? row.BodyId : "MINE"
    repo.WriteParts(parts, dir)
    for one in ch.ReadCandidate(from.Path).Html
        CsvStore.WriteTextAtomic(dir . "\" . one.FileName, one.Text)
    ch := NewChanges(dir), plan := Planned(ch, from.Path)
    T.True(plan.Put.Count = 0 && plan.Kept.Count > 0, "시험 준비: 쓸 본문이 없어야 합니다")
    res := ch.ApplyImport(plan)
    T.True(res.Ok, "★★ 글이 같은 파일이 있으면 들여놓을 수 없습니다: " . res.Problem)
    ; 승인한 뒤 그 파일이 바뀌면 멈춘다
    repo.WriteParts(parts, dir), ch := NewChanges(dir), plan := Planned(ch, from.Path)
    for rel in plan.Kept
        CsvStore.WriteTextAtomic(dir . "\" . rel, "그 사이 바뀐 글")
    T.False(ch.ApplyImport(plan).Ok, "★★ 확인 창에 없던 글이 전달됩니다")
}
T.Case("★★ 글이 같은 본문이 이미 있어도 들여놓는다", "SHR-02", CaseSameBodyAlreadyThere)

CaseCommandsComeInOff() {
    cmd := "notepad.exe C:\x.txt", other := "calc.exe"
    from := ShareWith(OneRow("1", "Tools", "Run it", "runcommand", cmd), OneRow("1", "Tools", "Already off", "runcommand", other, "0")
        , OneRow("1", "Tools", "Site", "openurl", "https://intranet.corp.internal/"))
    dir := NewDir(), ch := NewChanges(dir), plan := Planned(ch, from.Path)
    T.Equal(plan.CommandsOff.Length, 1), T.Contains(plan.CommandsOff[1], cmd), T.Contains(plan.CommandsOff[1], "Run it")
    T.Equal(plan.NewLinks.Length, 1), T.Contains(plan.NewLinks[1], "https://intranet.corp.internal/")
    T.True(ch.ApplyImport(plan).Ok)
    repo := Repository(dir)
    repo.Load()
    for row in repo.Parts().Menus {
        if (row.ActionName = "runcommand")
            T.False(row.IsEnabled, "★★ 남의 명령이 켜진 채로 들어왔습니다: " . row.Level2)
    }
    ; 내가 이미 켜 둔 같은 명령은 그대로 - 글자 하나라도 다르면 끈다
    for mine, off in Map(cmd, 0, "NOTEPAD.exe C:\x.txt", 1) {
        dir := NewDir(), repo := Repository(dir), repo.Load()
        parts := repo.Parts(), parts.Menus.Push(OneRow("1", "Mine", "Old", "runcommand", mine))
        repo.WriteParts(parts, dir)
        T.Equal(Planned(NewChanges(dir), from.Path).CommandsOff.Length, off, "★ " . mine)
    }
    ; 꺼 둔 누름 횟수의 줄은 지금 실행되지 않는다 - 허락한 명령으로 보지 않는다
    dir := NewDir(), repo := Repository(dir), repo.Load()
    parts := repo.Parts(), parts.Menus.Push(OneRow("9", "Mine", "Old", "runcommand", cmd))
    parts.Levels.Push(RowMapper.Hydrate(ApprovalLevel, Map("seq", "9", "level_name", "Off", "enabled", "0"), ApprovalLevel.TableName))
    T.Equal(SettingsChanges._Received(PackageService().ReadCandidate(from.Path, Lang("ko")).Parts, parts, Lang("ko")).CommandsOff.Length, 1
        , "★★ 꺼 둔 곳에 있던 명령이라고 켜서 들입니다")
    ; 보이지 않는 글자는 드러내 보인다
    sly := ShareWith(OneRow("1", "Tools", "Site" . Chr(0x202E), "openurl", "https://a.corp.internal/" . Chr(0x202E) . "x"))
    seen := Planned(NewChanges(NewDir()), sly.Path).NewLinks[1]
    T.True(InStr(seen, "Site[U+202E]") && InStr(seen, "/[U+202E]x"), "★ 숨은 글자가 그대로 보입니다: " . seen)
}
T.Case("★★ 명령을 실행하는 줄은 꺼서 들이고, 새 웹 주소를 알린다", "SHR-03", CaseCommandsComeInOff)

CaseShareFileChangedAfterApproval() {
    from := ShareWith(), dir := NewDir(), ch := NewChanges(dir), plan := Planned(ch, from.Path), old := TablesText(dir)
    FileCopy(ShareWith(OneRow("1", "Tools", "Site", "openurl", "https://other.corp.internal/")).Path, from.Path, true)
    T.False(ch.ApplyImport(plan).Ok, "★ 승인한 파일이 아닌데 들여놓았습니다")
    T.Equal(TablesText(dir), old), T.False(SettingsPublisher.HasPending(dir))
}
; 쓰이는 그룹의 주소가 통째로 빠진 파일 (엑셀에서 줄을 지웠다) 은 거절한다. 전부터 주소가 없던 그룹은 막지 않는다 (설계 §3.4)
CaseImportThatEmptiesAUsedGroup() {
    from := NewDir(), repo := Repository(from), repo.Load()
    parts := repo.Parts(), name := parts.Groups[1].GroupId, left := []
    for row in parts.Groups {
        if (row.GroupId != name)
            left.Push(row)
    }
    parts.Groups := left
    repo.WriteParts(parts, from)
    path := T.TempDir() . "\s.otset"
    T.True(NewChanges(from).Export(path).Ok, "시험 준비")
    ch := NewChanges(NewDir()), plan := ch.PlanImport(ch.ReadCandidate(path), false)
    T.False(plan.Ok, "★ 쓰이는 그룹의 주소가 모두 사라지는데 받았습니다")
    T.Contains(plan.Problem, name)
    ch := NewChanges(from), plan := ch.PlanImport(ch.ReadCandidate(path), false)
    T.True(plan.Ok, "★ 전부터 주소가 없던 그룹 때문에 막았습니다: " . (plan.Ok ? "" : plan.Problem))
}
T.Case("★ 쓰이는 그룹의 주소가 모두 사라지는 파일은 거절한다", "SHR-04", CaseImportThatEmptiesAUsedGroup)

T.Case("★ 승인한 뒤 공유 파일이 바뀌면 들여놓지 않는다", "SHR-04", CaseShareFileChangedAfterApproval)

CaseBodyFolderBlockedByAFile() {
    dir := NewDir(), repo := Repository(dir), repo.Load()
    parts := repo.Parts(), parts.Bodies.Push(RowMapper.Hydrate(BodyTemplate, Map("body_id", "SUB", "file_name", "sub\a.html"), BodyTemplate.TableName))
    CsvStore.WriteTextAtomic(dir . "\bodies\sub\a.html", "<p>a</p>"), repo.WriteParts(parts, dir)
    path := T.TempDir() . "\s.otset"
    T.True(NewChanges(dir).Export(path).Ok)
    to := NewDir(), ch := NewChanges(to)
    CsvStore.WriteTextAtomic(to . "\bodies\sub", "폴더가 아니라 파일")
    plan := ch.PlanImport(ch.ReadCandidate(path), false)
    T.False(plan.Ok, "★★ 놓을 수 없는 자리인데 시작합니다 - 끝나지 않은 적용으로 남습니다")
}
T.Case("★★ 본문을 놓을 수 없으면 시작하기 전에 거절한다", "SHR-04", CaseBodyFolderBlockedByAFile)

CaseExportRefusesWhatCannotBeUsed() {
    dir := NewDir(), ch := NewChanges(dir), path := T.TempDir() . "\s.otset"
    menus := dir . "\menus_current.tsv"
    CsvStore.WriteTextAtomic(menus, RTrim(CsvStore.ReadText(menus), "`r`n") . "`n1`tX`tY`t`t`t`t`t`tforward`t`t1`t`n")
    T.False(ch.Export(path).Ok, "★ 읽어 둔 것과 파일이 다른데 내보냈습니다")
    dir := NewDir(), ch := NewChanges(dir)
    FileDelete(dir . "\bodies\body1.html")
    res := ch.Export(path)
    T.False(res.Ok, "★ 본문 글이 없는 설정을 공유 파일로 만들었습니다")
    T.Contains(res.Problem, "공유 파일을 만들지")
    T.Equal(FileExist(path), "")
    ; 파일은 다 있어도 검증에 걸리는 설정 - 받는 쪽이 거절할 것을 미리 말한다
    dir := NewDir(), repo := Repository(dir), repo.Load()
    parts := repo.Parts(), parts.Groups.Push(Fx.Rcpt("Late_1", "not-an-address", "x"))
    repo.WriteParts(parts, dir)
    T.False(NewChanges(dir).Export(path).Ok, "★ 검증에 걸리는 설정을 공유 파일로 만들었습니다")
    parts.Groups[parts.Groups.Length] := Fx.Rcpt("Late_1", "late" . Chr(0x200B) . "@corp.internal", "x")
    repo.WriteParts(parts, dir)
    T.False(NewChanges(dir).Export(path).Ok, "★ 숨은 글자가 든 주소 - 받는 쪽이 거절할 것을 만들었습니다")
    T.Equal(FileExist(path), "")
}
T.Case("★ 받는 쪽이 못 쓸 설정은 공유 파일로 만들지 않는다", "SHR-05", CaseExportRefusesWhatCannotBeUsed)

CaseExportStaysOutOfTheAppsFolders() {
    dir := NewDir(), ch := NewChanges(dir)
    for rel in ["bodies\s.otset", "presets\_snapshots\s.otset", ".ot-state\s.xlsx", "menus_current.tsv", "bodies\body1.html"]
        T.False(ch.Export(dir . "\" . rel).Ok, "★ " . rel)
    T.Equal(FileExist(dir . "\bodies\s.otset"), "")
    T.True(ch.Export(dir . "\s.otset").Ok)
    T.Equal(SettingsPublisher.Relative("C:\OT", "C:\OTbodies\a.otset"), "C:\OTbodies\a.otset", "★ 이름만 비슷한 폴더를 안쪽으로 봅니다")
    T.Equal(SettingsPublisher.Relative("C:\OT", "c:\ot\bodies\a"), "bodies\a")
}
T.Case("★ 본문 · 백업 폴더와 설정 표에는 내보내지 않는다", "SHR-05", CaseExportStaysOutOfTheAppsFolders)

; 엑셀 없이: 만들기에 성공하거나 실패하는 가짜
class BookMaker {
    __New(ok) {
        this.OkFlag := ok
    }
    Create(parts, path, useLang) {
        T.Equal(FileExist(path), "", "★ 있는 파일 위에 바로 만듭니다")
        if this.OkFlag
            FileAppend("new", path, "UTF-8-RAW")
        return this.OkFlag ? { Ok: true, Path: path } : { Ok: false, Problem: "엑셀이 없습니다" }
    }
}
CaseExcelExportReplacesOnlyWhenDone() {
    for ok in [true, false] {
        dir := NewDir(), repo := Repository(dir), repo.Load()
        folder := T.TempDir(), path := folder . "\mine.XLSX"
        FileAppend("old", path, "UTF-8-RAW")
        res := SettingsChanges({ Repo: repo, DataDir: dir, Workbook: BookMaker(ok) }).Export(path)
        T.Equal(res.Ok ? 1 : 0, ok), T.Equal(FileRead(path), ok ? "new" : "old", "★ 있던 파일")
        n := 0
        loop files folder . "\*.*"
            n++
        T.Equal(n, 1, "★ 임시 파일이 남았습니다")
    }
    got := NewChanges(NewDir()).ReadCandidate("C:\x\notes.txt")
    T.False(got.Ok), T.Contains(got.Problem, ".otset")
}
T.Case("★ 엑셀 파일은 다 만든 뒤에 바꿔 놓고, 모르는 파일은 고르라고 말한다", "SHR-05", CaseExcelExportReplacesOnlyWhenDone)

CaseExcelExportProtectsChangedTarget() {
    dir := NewDir(), repo := Repository(dir), repo.Load()
    for replacement in ["동기화가 새로 쓴 파일", ""] {
        folder := T.TempDir(), path := folder . "\mine.xlsx"
        CsvStore.WriteTextAtomic(path, "old")
        incoming := replacement
        maker := { Create: (this_, parts, temp, ui) => ReplaceWhileMaking(path, temp, incoming) }
        res := SettingsChanges({ Repo: repo, DataDir: dir, Workbook: maker }).Export(path)
        T.False(res.Ok)
        T.Contains(res.Problem, "대상 파일이 바뀌었습니다")
        T.Equal(FileExist(path) ? CsvStore.ReadText(path) : "", replacement)
        n := 0
        loop files folder . "\*.*"
            n++
        T.Equal(n, replacement != "" ? 1 : 0, "임시 파일이 남았습니다")
    }
}
ReplaceWhileMaking(target, temp, replacement) {
    CsvStore.WriteTextAtomic(temp, "export")
    FileDelete(target)
    if (replacement != "")
        CsvStore.WriteTextAtomic(target, replacement)
    return { Ok: true, Path: temp }
}
T.Case("엑셀을 만드는 동안 바뀌거나 사라진 덮어쓰기 대상은 그대로 둔다", "SHR-05", CaseExcelExportProtectsChangedTarget)

ExitApp T.Summary()
