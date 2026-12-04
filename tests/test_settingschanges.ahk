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
#Include ..\src\domain\EditSession.ahk
#Include ..\src\app\Repository.ahk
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
    Publish(dataDir, tableNames, stage, snapshot, source := "", operation := "") {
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

CasePublishFailureReturnsProblemAndKeepsTables() {
    dir := NewDir()
    repo := Repository(dir)
    repo.Load()
    before := TablesText(dir)
    ; 표 한 장이 없으면 온전한 한 벌을 뜰 수 없다 -> 발행이 시작되지 않는다
    FileDelete(dir . "\" . BodyTemplate.TableName)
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

ExitApp T.Summary()
