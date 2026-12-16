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
    DirCopy(A_ScriptDir . "\..\templates\default_data", dir, true)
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
    got := NewImportChanges(dir, repo, NewBodiesCandidate(repo)).ReadCandidate()
    T.True(got.Ok)
    T.Equal(got.Path, WorkbookService.PathFor(dir))
    T.Equal(got.Missing.Length, 1)
    T.Equal(got.Missing[1].BodyId, "BODY9")
    bad := NewImportChanges(dir, repo, "", false).ReadCandidate()
    T.False(bad.Ok)
    T.Equal(bad.Problem, "읽지 못했습니다")
}
T.Case("읽어온 후보에서 HTML 이 없는 본문을 알려 주고, 못 읽으면 이유를 돌려준다", "CHG-07", CaseReadCandidateReportsMissingBodiesAndProblems)

CasePlanImportRefusesOrPlansTheEmptyFile() {
    dir := NewDir()
    repo := Repository(dir)
    repo.Load()
    ch := NewImportChanges(dir, repo, NewBodiesCandidate(repo))
    cand := ch.ReadCandidate()
    no := ch.PlanImport(cand, false)
    T.False(no.Ok, "★ 만들지 않겠다고 했는데 HTML 없는 본문을 허락했습니다")
    T.Contains(no.Problem, "BODY9", "무엇이 없는지 말하지 않습니다")
    yes := ch.PlanImport(cand, true)
    T.True(yes.Ok, yes.HasProp("Problem") ? yes.Problem : "")
    T.Equal(yes.ToCreate.Length, 1)
    T.Equal(yes.ToCreate[1], dir . "\bodies\body9.html", "빈 본문은 bodies 폴더 안에 만듭니다")
    T.False(yes.Same, "본문이 하나 늘었는데 같다고 합니다")
    T.True(yes.Diff.HasChanges)
    T.True(yes.Warnings.Length > 0, "사용하지 않는 새 본문의 경고가 빠졌습니다")
    ; 후보가 지금과 똑같으면 Same
    sameParts := repo.Parts()
    sameParts.Warnings := []
    same := NewImportChanges(dir, repo, sameParts)
    T.True(same.PlanImport(same.ReadCandidate(), false).Same)
}
T.Case("★ 계획: [아니요] 면 거절하고, [예] 면 만들 파일을 정하며, 같으면 Same", "CHG-07", CasePlanImportRefusesOrPlansTheEmptyFile)

CaseApplyImportCreatesPublishesAndKeepsEmptyFilesOutOfTheBackup() {
    dir := NewDir()
    repo := Repository(dir)
    repo.Load()
    ch := NewImportChanges(dir, repo, NewBodiesCandidate(repo))
    plan := ch.PlanImport(ch.ReadCandidate(), true)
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
        plan := ch.PlanImport(ch.ReadCandidate(), true)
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
    plan := ch.PlanImport(ch.ReadCandidate(), true)
    T.True(plan.Same)
    T.Equal(plan.ToCreate.Length, 1)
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
    plan := ch.PlanImport(ch.ReadCandidate(), true)
    T.Equal(plan.ToCreate.Length, 1, "전제가 깨졌습니다")
    DirCreate(plan.ToCreate[1])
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
        plan := ch.PlanImport(ch.ReadCandidate(), true)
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

; ------------------------------------------------------------------------------
; 통합문서의 마지막 저장이 적용됐는가 (WorkbookApplyState)
; ------------------------------------------------------------------------------

; 설정 폴더에 가짜 통합문서(아무 바이트)와 마지막 적용 기록을 둔다. 엑셀은 필요 없다 - 지문만 본다.
WriteFakeWorkbook(dir, text) {
    path := WorkbookService.PathFor(dir)
    f := FileOpen(path, "w", "UTF-8-RAW")
    f.Write(text)
    f.Close()
    return path
}

WriteApplied(dir, kind, sha) {
    DirCreate(SettingsPublisher.StateDirFor(dir))
    rec := Map()
    rec["recordVersion"] := "1"
    if (kind != "")
        rec["source.kind"] := kind
    if (sha != "")
        rec["source.sha256"] := sha
    SettingsPublisher()._WriteRecord(SettingsPublisher.AppliedPathFor(dir), rec)
}

class CountingHasher {
    Calls := 0
    Fail := false
    Sha256(path) {
        this.Calls++
        if this.Fail
            throw Error("hash failed")
        return FileHasher.Sha256(path)
    }
}

CaseApplyStateAppliedChangedUnknown() {
    dir := NewDir()
    hs := CountingHasher()
    ch := SettingsChanges({ Repo: "", DataDir: dir, Version: "9.9.9", Hasher: hs })
    ; 통합문서도 기록도 없다
    T.Equal(ch.WorkbookApplyState(), "unknown", "아무것도 없는데 unknown 이 아닙니다")
    wb := WriteFakeWorkbook(dir, "version one")
    T.Equal(ch.WorkbookApplyState(), "unknown", "기록이 없는데 unknown 이 아닙니다")
    ; 기록이 통합문서에서 온 것이 아니다
    WriteApplied(dir, "snapshot", FileHasher.Sha256(wb))
    T.Equal(ch.WorkbookApplyState(), "restored", "백업으로 되돌린 기록인데 restored 가 아닙니다")
    ; 통합문서에서도 백업에서도 오지 않은 기록은 말할 것이 없다
    WriteApplied(dir, "other", FileHasher.Sha256(wb))
    T.Equal(ch.WorkbookApplyState(), "unknown", "알 수 없는 출처인데 unknown 이 아닙니다")
    ; 같은 지문 -> applied
    WriteApplied(dir, "workbook", FileHasher.Sha256(wb))
    T.Equal(ch.WorkbookApplyState(), "applied")
    ; 지문이 비어 있는 기록
    WriteApplied(dir, "workbook", "")
    T.Equal(ch.WorkbookApplyState(), "unknown", "지문 없는 기록은 unknown 입니다")
    ; 엑셀에서 고쳐 저장했다 (바이트가 달라진다) -> changed
    WriteApplied(dir, "workbook", FileHasher.Sha256(wb))
    WriteFakeWorkbook(dir, "version two, longer")
    T.Equal(ch.WorkbookApplyState(), "changed", "★ 바이트가 바뀌었는데 changed 가 아닙니다")
    ; 통합문서를 지웠다
    FileDelete(wb)
    T.Equal(ch.WorkbookApplyState(), "unknown", "통합문서가 없는데 unknown 이 아닙니다")
}
T.Case("★ 통합문서 적용 상태: applied · changed · unknown", "CHG-07", CaseApplyStateAppliedChangedUnknown)

CaseApplyStatePendingAndErrors() {
    dir := NewDir()
    hs := CountingHasher()
    ch := SettingsChanges({ Repo: "", DataDir: dir, Version: "9.9.9", Hasher: hs })
    wb := WriteFakeWorkbook(dir, "abc")
    WriteApplied(dir, "workbook", "0000")
    T.Equal(ch.WorkbookApplyState(), "changed")
    ; pending 이 있으면 다른 것보다 먼저
    pend := Map()
    pend["operationId"] := "x"
    SettingsPublisher()._WriteRecord(SettingsPublisher.PendingPathFor(dir), pend)
    T.Equal(ch.WorkbookApplyState(), "pending", "★ 끝나지 않은 적용이 있는데 pending 이 아닙니다")
    FileDelete(SettingsPublisher.PendingPathFor(dir))
    ; 해시가 실패하면 던지지 않고 unknown (새 파일 - 기억에 없다)
    WriteFakeWorkbook(dir, "abc, but changed so nothing is cached for it")
    hs.Fail := true
    got := ""
    T.NoThrow(() => (got := ch.WorkbookApplyState()), "해시 오류가 밖으로 나왔습니다")
    T.Equal(got, "unknown", "★ 해시 오류인데 unknown 이 아닙니다")
    ; 읽을 수 없는 기록 (빈 파일) -> unknown, 던지지 않는다
    hs.Fail := false
    f := FileOpen(SettingsPublisher.AppliedPathFor(dir), "w")
    f.Close()
    T.NoThrow(() => (got := ch.WorkbookApplyState()))
    T.Equal(got, "unknown", "★ 못 읽는 기록인데 unknown 이 아닙니다")
}
T.Case("★ 끝나지 않은 적용은 pending, 읽기 · 해시 오류는 던지지 않고 unknown", "CHG-07", CaseApplyStatePendingAndErrors)

CaseApplyStateDetectsSameSizeSameSecondReplacement() {
    dir := NewDir()
    ch := SettingsChanges({ Repo: "", DataDir: dir, Version: "9.9.9" })
    wb := WriteFakeWorkbook(dir, "AAAA bytes")
    WriteApplied(dir, "workbook", FileHasher.Sha256(wb))
    T.Equal(ch.WorkbookApplyState(), "applied")
    ; 같은 크기 · 같은 수정 시각으로 바꿔치기한다 (동기화 도구)
    stamp := FileGetTime(wb, "M")
    WriteFakeWorkbook(dir, "BBBB bytes")
    FileSetTime(stamp, wb, "M")
    T.Equal(ch.WorkbookApplyState(), "changed", "★ 같은 크기 · 같은 초의 교체를 놓칩니다")
}
T.Case("★ 같은 크기 · 같은 초에 바꿔치기한 통합문서도 changed 로 본다", "CHG-07", CaseApplyStateDetectsSameSizeSameSecondReplacement)

CaseSameReadPersistsAcrossInstances() {
    dir := NewDir()
    ch := SettingsChanges({ Repo: "", DataDir: dir, Version: "9.9.9" })
    wb := WriteFakeWorkbook(dir, "saved again without edits")
    WriteApplied(dir, "workbook", "0000")
    SettingsPublisher()._WriteRecord(SettingsPublisher.AppliedPathFor(dir), Map("recordVersion", "1"
        , "source.kind", "workbook", "source.sha256", "0000", "operation", "workbook-import"))
    T.Equal(ch.WorkbookApplyState(), "changed")
    T.True(ch.NoteWorkbookRead(wb, FileHasher.Sha256(wb)), "기록을 고치지 못했습니다")
    ; 다시 시작한 것과 같다: 새 인스턴스
    ch2 := SettingsChanges({ Repo: "", DataDir: dir, Version: "9.9.9" })
    T.Equal(ch2.WorkbookApplyState(), "applied", "★ 변경 없이 읽어 온 통합문서를 다시 시작하면 changed 라고 합니다")
    rec := SettingsPublisher().ReadApplied(dir)
    T.Equal(rec["operation"], "workbook-import", "다른 칸이 바뀌었습니다")
    T.Equal(rec["source.sha256"], "0000")
    T.Equal(rec["checked.sha256"], FileHasher.Sha256(wb))
    T.True(rec.Has("checked.atUtc"), "확인 시각이 없습니다")
    ; 엑셀에서 또 고쳤다 -> 다시 changed
    WriteFakeWorkbook(dir, "saved again, edited this time")
    T.Equal(ch2.WorkbookApplyState(), "changed")
}
T.Case("★ 변경 없이 읽어 온 통합문서는 적용 기록에 남아 새 인스턴스에서도 applied", "CHG-07", CaseSameReadPersistsAcrossInstances)

CaseSameReadLeavesOtherRecordsAlone() {
    dir := NewDir()
    ch := SettingsChanges({ Repo: "", DataDir: dir, Version: "9.9.9" })
    wb := WriteFakeWorkbook(dir, "x")
    ; 기록이 통합문서에서 온 것이 아니면 고치지 않는다
    WriteApplied(dir, "snapshot", "0000")
    T.False(ch.NoteWorkbookRead(wb, "ABCD"), "스냅샷 기록을 고쳤습니다")
    T.Equal(SettingsPublisher().ReadApplied(dir)["source.sha256"], "0000")
    ; pending 이 있으면 손대지 않는다
    WriteApplied(dir, "workbook", "0000")
    SettingsPublisher()._WriteRecord(SettingsPublisher.PendingPathFor(dir), Map("operationId", "x"))
    T.False(ch.NoteWorkbookRead(wb, "ABCD"), "★ pending 이 있는데 기록을 고쳤습니다")
    T.Equal(SettingsPublisher().ReadApplied(dir)["source.sha256"], "0000")
    T.True(FileExist(SettingsPublisher.PendingPathFor(dir)) != "", "pending 이 사라졌습니다")
    ; 기록이 없으면 만들지 않는다
    FileDelete(SettingsPublisher.PendingPathFor(dir))
    FileDelete(SettingsPublisher.AppliedPathFor(dir))
    T.False(ch.NoteWorkbookRead(wb, "ABCD"))
    T.True(FileExist(SettingsPublisher.AppliedPathFor(dir)) = "", "없던 기록을 만들었습니다")
}
T.Case("변경 없음 기록은 통합문서 기록에만, pending 이 없을 때만 고친다", "CHG-07", CaseSameReadLeavesOtherRecordsAlone)

CaseApplyStateCachesByPathSizeFileTime() {
    dir := NewDir()
    hs := CountingHasher()
    ch := SettingsChanges({ Repo: "", DataDir: dir, Version: "9.9.9", Hasher: hs })
    wb := WriteFakeWorkbook(dir, "cache me")
    WriteApplied(dir, "workbook", FileHasher.Sha256(wb))
    loop 3
        T.Equal(ch.WorkbookApplyState(), "applied")
    T.Equal(hs.Calls, 1, "★ 바뀌지 않은 파일을 매번 다시 해시합니다: " . hs.Calls)
    WriteFakeWorkbook(dir, "cache me, now a different size")
    T.Equal(ch.WorkbookApplyState(), "changed")
    T.Equal(hs.Calls, 2, "크기가 바뀐 파일은 다시 해시해야 합니다")
    ; 같은 크기로 바꿔치기하고 초 단위 수정 시각을 되돌려도 FILETIME(100 ns)이 달라 다시 해시한다
    stamp := FileGetTime(wb, "M")
    WriteFakeWorkbook(dir, "cache me, now a DIFFERENT size")
    FileSetTime(stamp, wb, "M")
    ch.WorkbookApplyState()
    T.Equal(hs.Calls, 3, "★ 같은 크기 · 같은 초의 교체에 기억을 썼습니다")
}
T.Case("★ 바뀌지 않은 통합문서는 다시 해시하지 않는다 (경로 · 크기 · FILETIME)", "CHG-07", CaseApplyStateCachesByPathSizeFileTime)

CaseApplyStateRestoredAfterBackupRestore() {
    dir := NewDir()
    ch := SettingsChanges({ Repo: "", DataDir: dir, Version: "9.9.9" })
    ; 통합문서가 없으면 말할 것이 없다
    WriteApplied(dir, "snapshot", "")
    T.Equal(ch.WorkbookApplyState(), "unknown")
    WriteFakeWorkbook(dir, "workbook from before the restore")
    T.Equal(ch.WorkbookApplyState(), "restored", "★ 백업 복원 뒤인데 restored 가 아닙니다")
    ; 통합문서를 읽어 오면(기록이 workbook 이 된다) restored 가 아니다
    WriteApplied(dir, "workbook", "0000")
    T.Equal(ch.WorkbookApplyState(), "changed")
}
T.Case("★ 자동 백업으로 되돌린 뒤에는 restored", "CHG-07", CaseApplyStateRestoredAfterBackupRestore)

CaseMarkCheckedRefusesWhenRecordReplaced() {
    dir := NewDir()
    wb := WriteFakeWorkbook(dir, "x")
    SettingsPublisher()._WriteRecord(SettingsPublisher.AppliedPathFor(dir), Map("operationId", "op-1"
        , "source.kind", "workbook", "source.sha256", "0000", "table.1.sha256", "AAAA"))
    ; 읽은 뒤 쓰기 전에 다른 적용이 applied 를 새로 썼다
    swap := () => SettingsPublisher()._WriteRecord(SettingsPublisher.AppliedPathFor(dir), Map("operationId", "op-2"
        , "source.kind", "workbook", "source.sha256", "1111", "table.1.sha256", "BBBB"))
    pub := SettingsPublisher({ BeforeMarkWrite: swap })
    res := pub.MarkWorkbookChecked(dir, "ABCD")
    T.False(res.Ok, "★ 그 사이 바뀐 기록을 덮어썼습니다")
    rec := SettingsPublisher().ReadApplied(dir)
    T.Equal(rec["operationId"], "op-2")
    T.Equal(rec["source.sha256"], "1111", "새 기록의 지문이 바뀌었습니다")
    T.False(rec.Has("checked.atUtc"), "새 기록에 확인 시각을 적었습니다")
    ; 바뀌지 않았으면 쓴다
    res := SettingsPublisher().MarkWorkbookChecked(dir, "ABCD")
    T.True(res.Ok)
    T.Equal(SettingsPublisher().ReadApplied(dir)["checked.sha256"], "ABCD")
}
T.Case("★ 확인 기록은 읽은 뒤 applied 가 바뀌었으면 쓰지 않는다", "CHG-07", CaseMarkCheckedRefusesWhenRecordReplaced)

; [엑셀에서 편집하기] 가 통합문서를 만드는 일을 흉내 낸다 (엑셀 없이). 진짜 Create 처럼 지문을 돌려준다.
class FakeWorkbookMaker {
    Create(parts, path, useLang) {
        f := FileOpen(path, "w", "UTF-8-RAW")
        f.Write("created from current settings")
        f.Close()
        return { Ok: true, Path: path, Fingerprint: FileHasher.Sha256(path) }
    }
}
class FakePartsRepo {
    Parts() => ""
}

CaseFreshInstallBaselineFromCreatedWorkbook() {
    dir := T.TempDir()          ; 새 설치: 표도 applied 기록도 없다
    opts := { Repo: FakePartsRepo(), DataDir: dir, Version: "9.9.9", Workbook: FakeWorkbookMaker() }
    ch := SettingsChanges(opts)
    path := ch.WorkbookPath()
    T.Equal(ch.WorkbookApplyState(), "unknown", "통합문서가 없는데 unknown 이 아닙니다")
    T.True(ch.CreateWorkbook(path).Ok)
    T.True(FileExist(SettingsPublisher.AppliedPathFor(dir)) = "", "시험 전제: applied 기록이 없어야 합니다")
    T.Equal(ch.WorkbookApplyState(), "applied", "★ 갓 만든 통합문서가 applied 가 아닙니다")
    ; 엑셀에서 고쳐 저장한다 -> 새 인스턴스(다시 시작)에서도 changed
    f := FileOpen(path, "w", "UTF-8-RAW")
    f.Write("recipients edited in Excel and saved")
    f.Close()
    ch2 := SettingsChanges(opts)
    T.Equal(ch2.WorkbookApplyState(), "changed", "★ 새 설치에서 고쳐 저장한 통합문서를 알리지 않습니다")
    ; 변경 없이 읽어 왔다 -> 기준선이 새 지문으로
    T.True(ch2.NoteWorkbookRead(path, FileHasher.Sha256(path)), "새 설치에서 기준을 남기지 않았습니다")
    T.Equal(SettingsChanges(opts).WorkbookApplyState(), "applied", "★ 읽어 본 파일이 기준선이 되지 않았습니다")
    ; 성공한 통합문서 발행은 applied 기록을 정본으로 되돌린다 (기준선과 달라도 applied 기록을 따른다)
    f := FileOpen(path, "w", "UTF-8-RAW")
    f.Write("published later")
    f.Close()
    WriteApplied(dir, "workbook", FileHasher.Sha256(path))
    T.Equal(ch2.WorkbookApplyState(), "applied", "★ 발행 뒤에 applied 기록이 이기지 않습니다")
    f := FileOpen(path, "w", "UTF-8-RAW")
    f.Write("published later, then edited again")
    f.Close()
    T.Equal(ch2.WorkbookApplyState(), "changed")
}
T.Case("★ 새 설치: 만든 통합문서가 기준선이 되어, 고쳐 저장하면 알린다 (발행 뒤에는 applied 기록이 정본)", "CHG-07", CaseFreshInstallBaselineFromCreatedWorkbook)

CaseCreateRefreshesWorkbookAppliedRecord() {
    ; applied 기록이 통합문서 것인데 통합문서를 새로 만들었다 (지웠다가 다시) - 새 파일은 지금 설정 그대로다
    dir := T.TempDir()
    opts := { Repo: FakePartsRepo(), DataDir: dir, Version: "9.9.9", Workbook: FakeWorkbookMaker() }
    ch := SettingsChanges(opts)
    WriteApplied(dir, "workbook", "OLD0")
    T.True(ch.CreateWorkbook(ch.WorkbookPath()).Ok)
    T.Equal(ch.WorkbookApplyState(), "applied", "★ 새로 만든 통합문서를 옛 기록과 달라 changed 라고 합니다")
}
T.Case("통합문서 기록이 있는데 새로 만들면 그 기록의 지문도 새 파일로", "CHG-07", CaseCreateRefreshesWorkbookAppliedRecord)

; 지금 본문 파일이 없어 막혀 있던 메뉴는, 빈 파일을 만들며 읽어오면 이제 전달된다 - 확인 창이 그것을 말해야 한다
CasePlanImportKnowsMissingLiveBody() {
    dir := NewDir()
    repo := Repository(dir)
    repo.Load()
    FileDelete(dir . "\bodies\body1.html")
    ch := NewImportChanges(dir, repo, NewBodiesCandidate(repo))
    plan := ch.PlanImport(ch.ReadCandidate(), true)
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
    plan := ch.PlanImport(ch.ReadCandidate(), true)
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
    plan := ch.PlanImport(ch.ReadCandidate(), true)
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
    got := { Ok: true, Parts: repo.Parts(), Path: "", Fingerprint: "", Missing: [] }
    got.Parts.Warnings := []
    plan := SettingsChanges({ Repo: repo, DataDir: dir, Running: () => old }).PlanImport(got, false)
    T.True(plan.Ok, plan.Ok ? "" : plan.Problem)
    T.False(plan.Same, "★ 전달 기능은 옛 설정인데 바꿀 것이 없다고 합니다")
    text := ""
    for l in plan.Diff.Lines
        text .= l . "`n"
    T.Contains(text, "alice@corp.internal", "★ 빠지는 사람이 보이지 않습니다")
    ; 전달 기능과는 같아도 저장된 파일이 다르면 "같다" 고 하지 않는다
    back := { Ok: true, Parts: { Levels: old.Levels, Menus: old.Menus, Groups: old.Groups, Bodies: old.Bodies, Warnings: [] }, Path: "", Fingerprint: "", Missing: [] }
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
    back := { Ok: true, Parts: repo.Parts(), Path: "", Fingerprint: "", Missing: [] }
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
    got := { Ok: true, Parts: LateCandidate(repo), Path: "", Fingerprint: "", Missing: [] }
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
    got := { Ok: true, Parts: repo.Parts(), Path: "", Fingerprint: "", Missing: [] }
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
    cand := ch.ReadCandidate()
    plan := ch.PlanImport(cand, true)
    T.True(plan.Ok && plan.ToCreate.Length = 1 && plan.Diff.Recipients.NowSends.Length > 0, "시험 준비: 빈 파일로 전달이 풀려야 합니다")
    FileAppend("<p>za" . Chr(0x17C) . Chr(0xF3) . Chr(0x142) . "</p>", body, "CP1250")
    late := ch.PlanImport(cand, true)
    T.True(late.Ok, late.Ok ? "" : late.Problem)
    T.Equal(late.ToCreate.Length, 0, "★ 이미 있는 파일을 만들겠다고 합니다")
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
    got := { Ok: true, Parts: repo.Parts(), Path: "", Fingerprint: "", Missing: [] }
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
    got := { Ok: true, Parts: cand, Path: "", Fingerprint: "", Missing: [] }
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
        plan := NewImportChanges(dir, repo, parts).PlanImport({ Ok: true, Parts: parts, Path: "", Fingerprint: "", Missing: [] }, false)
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
        plan := ch.PlanImport(ch.ReadCandidate(), true)
        T.True(plan.Ok && plan.Same = same)
        before := TablesText(dir)
        CsvStore.WriteTextAtomic(plan.Path, "new workbook")
        T.False(ch.ApplyImport(plan).Ok)
        T.Equal(TablesText(dir), before)
        T.False(IsObject(SettingsPublisher().ReadWorkbookBaseline(dir)))
        T.False(SettingsPublisher.HasPending(dir))
        T.Equal(FileExist(dir . "\bodies\body9.html"), "")
    }
}
T.Case("변경 0건도 승인 뒤 엑셀 원본을 다시 대조한다", "CHG-12", CaseWorkbookBytesChangedAfterRead)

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

ExitApp T.Summary()
