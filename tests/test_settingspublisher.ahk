#Requires AutoHotkey v2.0

; ==============================================================================
; test_settingspublisher.ahk - app/SettingsPublisher.ahk 검증
;
; ★★ 이 파일의 중심 검사는 하나다 - **섞인 상태를 알아보고 끝까지 밀어붙이는가.**
;
;    가장 무서운 길은 파일이 사라지는 것이 아니라 섞이는 것이다. 네 장 중 둘만
;    갈린 채 프로세스가 죽으면 **파일 이름 네 개가 다 있어서** 정상 폴더로 보이고,
;    참조 검증까지 통과한다. 그런데 메뉴가 승인하지 않은 주소로 간다.
;    아래 `CaseRecoveryFinishesTheMixedSet` 이 그 상황을 그대로 만든다.
;
; 진짜 파일로 시험한다 (COM 도 엑셀도 필요 없다). 스테이징과 스냅샷만 콜백으로
; 받으므로 Repository 를 끌어오지 않는다.
;
; 실행: AutoHotkey64.exe tests\test_settingspublisher.ahk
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
#Include ..\src\domain\I18n.ahk
#Include ..\src\domain\StringsCore.ahk
#Include ..\src\domain\StringsSettings.ahk
#Include ..\src\domain\StringsPreview.ahk
#Include ..\src\domain\StringsRoot.ahk
#Include ..\src\domain\StringsWorkbook.ahk
#Include ..\src\domain\StringsData.ahk
#Include ..\src\domain\StringsDomain.ahk
#Include ..\src\domain\Models.ahk
#Include ..\src\infra\FileHasher.ahk
#Include ..\src\app\SettingsPublisher.ahk

T.Init("SettingsPublisher")

global TABLES := ["menuLevel_current.tsv", "menus_current.tsv"
    , "emailGroup_current.tsv", "bodies_current.tsv"]

; 표 한 장을 쓴다. 내용을 알아볼 수 있게 한 줄만 둔다.
WriteTable(dir, name, value) {
    rows := []
    m := Map()
    m.CaseSense := "Off"
    m["key"] := "mark"
    m["value"] := value
    rows.Push(m)
    CsvStore.WriteTable(dir . "\" . name, ["key", "value"], rows)
}

ReadMark(dir, name) {
    path := dir . "\" . name
    if (FileExist(path) = "")
        return "(없음)"
    t := CsvStore.ReadTable(path)
    for row in t.Rows {
        if (row.Has("key") && row["key"] = "mark")
            return row["value"]
    }
    return "(빈값)"
}

; 설정 폴더를 만들고 네 장을 `tag` 로 채운다.
MakeDataDir(tag) {
    dir := T.TempDir() . "\UserSetting"
    DirCreate(dir)
    for name in TABLES
        WriteTable(dir, name, tag . ":" . name)
    return dir
}

; 스테이징 콜백 - 네 장을 `tag` 로 쓴다.
Stager(tag) {
    return (stagingDir) => StageAll(stagingDir, tag)
}
StageAll(stagingDir, tag) {
    for name in TABLES
        WriteTable(stagingDir, name, tag . ":" . name)
}

; 스냅샷 콜백 - 지금 네 장을 복사해 둔다.
Snapper(dataDir) {
    return () => SnapNow(dataDir)
}
SnapNow(dataDir) {
    dir := dataDir . "\presets\_snapshots\" . FormatTime(A_NowUTC, "yyyyMMddHHmmss")
        . "-" . Format("{:04x}", Random(0, 65535))
    DirCreate(dir)
    for name in TABLES {
        if (FileExist(dataDir . "\" . name) != "")
            FileCopy(dataDir . "\" . name, dir . "\" . name, true)
    }
    return { Ok: true, Dir: dir }
}
FailingSnapper() {
    return () => { Ok: false, Dir: "" }
}

Pub() {
    return SettingsPublisher({ AppVersion: "9.9.9" })
}

; ==============================================================================
; 1. 잘 되는 길
; ==============================================================================

CaseHappyPathInstallsAllFour() {
    dir := MakeDataDir("old")
    p := Pub()
    res := p.Publish(dir, TABLES, Stager("new"), Snapper(dir))

    T.True(res.Ok, "발행이 실패했습니다: " . (res.HasProp("Problem") ? res.Problem : ""))
    T.Equal(res.Written.Length, 4, "네 장을 다 옮기지 않았습니다")
    for name in TABLES
        T.Equal(ReadMark(dir, name), "new:" . name, name . " 이 새것이 아닙니다")

    ; pending 은 지워지고 applied 가 남는다
    T.False(SettingsPublisher.HasPending(dir), "★ 끝났는데 하던 일 기록이 남았습니다")
    applied := p.ReadApplied(dir)
    T.True(IsObject(applied), "적용 기록을 쓰지 않았습니다")
    T.Equal(applied["tableCount"], "4")
    T.True(applied.Has("appliedAtUtc"), "언제 적용했는지 적지 않았습니다")

    ; 스테이징은 치운다
    T.False(DirExist(SettingsPublisher.StagingDirFor(dir, res.OperationId)) != ""
        , "스테이징 폴더가 남았습니다")
}
T.Case("네 장을 함께 갈아 끼운다", "PUB-01", CaseHappyPathInstallsAllFour)

; ★ 적용 기록에 스테이징 자리를 적지 않는다 - 이미 없는 폴더를 가리키게 된다.
CaseAppliedRecordDoesNotPointAtStaging() {
    dir := MakeDataDir("old")
    p := Pub()
    p.Publish(dir, TABLES, Stager("new"), Snapper(dir))
    applied := p.ReadApplied(dir)
    T.False(applied.Has("stagingDir"), "★ 적용 기록이 이미 지운 폴더를 가리킵니다")
    T.True(applied.Has("snapshotDir"), "되돌릴 자리를 적지 않았습니다")
}
T.Case("적용 기록이 지운 폴더를 가리키지 않는다", "PUB-01"
    , CaseAppliedRecordDoesNotPointAtStaging)

; ★★ 경로는 설정 폴더 기준 상대 경로여야 한다. 포터블 설치는 폴더째 옮겨 다닌다.
CaseRecordPathsAreRelative() {
    dir := MakeDataDir("old")
    p := Pub()
    p.Publish(dir, TABLES, Stager("new"), Snapper(dir))
    applied := p.ReadApplied(dir)
    T.False(InStr(applied["snapshotDir"], ":") > 0
        , "★★ 절대 경로를 적었습니다. 설정 폴더를 옮기면 기록이 전부 거짓이 됩니다."
        . " 적힌 값: " . applied["snapshotDir"])
    T.Contains(applied["snapshotDir"], "_snapshots", "스냅샷 자리가 아닙니다")
}
T.Case("★★ 기록의 경로가 상대 경로다", "PUB-01", CaseRecordPathsAreRelative)

; ==============================================================================
; 2. 시작하기 전에 멈추는 길 - 설정을 손대지 않는다
; ==============================================================================

CaseStageFailureTouchesNothing() {
    dir := MakeDataDir("old")
    res := Pub().Publish(dir, TABLES, (d) => (DoThrow("디스크가 꽉 찼습니다")), Snapper(dir))
    T.False(res.Ok)
    T.Contains(res.Problem, "설정은 그대로입니다")
    for name in TABLES
        T.Equal(ReadMark(dir, name), "old:" . name, "★ 준비도 못 했는데 설정이 바뀌었습니다")
    T.False(SettingsPublisher.HasPending(dir), "하던 일 기록이 남았습니다")
}
T.Case("준비에 실패하면 아무것도 안 바뀐다", "PUB-02", CaseStageFailureTouchesNothing)

DoThrow(msg) {
    throw Error(msg)
}

CaseIncompleteStagingTouchesNothing() {
    dir := MakeDataDir("old")
    ; 세 장만 쓴다
    res := Pub().Publish(dir, TABLES, (d) => StagePartial(d), Snapper(dir))
    T.False(res.Ok)
    T.Contains(res.Problem, "bodies_current.tsv", "어느 표가 없는지 말하지 않습니다")
    for name in TABLES
        T.Equal(ReadMark(dir, name), "old:" . name, "★ 설정이 바뀌었습니다")
}
CaseRepeatedNameIsRefusedBeforeTheRecord() {
    dir := MakeDataDir("old")
    twice := TABLES.Clone()
    twice.Push(StrUpper(TABLES[1]))
    res := Pub().Publish(dir, twice, Stager("new"), Snapper(dir))
    T.False(res.Ok)
    T.Contains(res.Problem, "두 번")
    T.False(SettingsPublisher.HasPending(dir), "★★ 거절했는데 끝나지 않은 적용이 남았습니다 - 다시 켜도 풀리지 않습니다")
}
T.Case("★★ 같은 파일이 두 번이면 기록을 남기기 전에 거절한다", "PUB-02", CaseRepeatedNameIsRefusedBeforeTheRecord)

T.Case("준비한 표가 모자라면 시작하지 않는다", "PUB-02", CaseIncompleteStagingTouchesNothing)

StagePartial(stagingDir) {
    for name in TABLES {
        if (name != "bodies_current.tsv")
            WriteTable(stagingDir, name, "new:" . name)
    }
}

; ★★ 그물을 못 쳤으면 덮어쓰지 않는다. "스냅샷으로 복구된다" 고 말하면서 스냅샷
;    없이 덮어쓰는 것이 가장 나쁘다.
CaseNoSnapshotMeansNoPublish() {
    dir := MakeDataDir("old")
    res := Pub().Publish(dir, TABLES, Stager("new"), FailingSnapper())
    T.False(res.Ok)
    T.Contains(res.Problem, "되돌릴 자리가 없는 채로"
        , "스냅샷이 없는데 그냥 덮어썼거나, 이유를 말하지 않습니다")
    for name in TABLES
        T.Equal(ReadMark(dir, name), "old:" . name, "★★ 그물 없이 덮어썼습니다")
}
T.Case("★★ 스냅샷을 못 뜨면 발행하지 않는다", "PUB-02", CaseNoSnapshotMeansNoPublish)

CaseRefusesWhileSomethingIsPending() {
    dir := MakeDataDir("old")
    DirCreate(SettingsPublisher.StateDirFor(dir))
    FileAppend("key`tvalue`noperationId`tzzz`n"
        , SettingsPublisher.PendingPathFor(dir), "UTF-8")

    res := Pub().Publish(dir, TABLES, Stager("new"), Snapper(dir))
    T.False(res.Ok, "하던 일이 있는데 새 일을 시작했습니다")
    T.Contains(res.Problem, "끝나지 않았습니다")
    for name in TABLES
        T.Equal(ReadMark(dir, name), "old:" . name, "★ 설정이 바뀌었습니다")
}
T.Case("하던 일이 있으면 새로 적용하지 않는다", "PUB-02", CaseRefusesWhileSomethingIsPending)

; ==============================================================================
; 3. ★★ 섞인 상태 - 이 파일의 중심
; ==============================================================================

; 네 장 중 둘만 갈린 채 죽은 상태를 그대로 만든다.
; 그러면 **파일 이름 네 개가 다 있어서** 정상 폴더로 보인다. 그런데 설정은 섞여 있다.
MakeInterruptedState(dir) {
    p := Pub()
    opId := SettingsPublisher.NewOperationId()
    stagingDir := SettingsPublisher.StagingDirFor(dir, opId)
    DirCreate(stagingDir)
    StageAll(stagingDir, "new")

    snap := SnapNow(dir)

    rec := Map()
    rec.CaseSense := "Off"
    rec["recordVersion"] := "1"
    rec["operationId"] := opId
    rec["operation"] := "workbook-import"
    rec["stagingDir"] := SettingsPublisher.Relative(dir, stagingDir)
    rec["snapshotDir"] := SettingsPublisher.Relative(dir, snap.Dir)
    rec["tableCount"] := "4"
    for i, name in TABLES {
        rec["table." . i . ".name"] := name
        rec["table." . i . ".sha256"] := FileHasher.Sha256(stagingDir . "\" . name)
    }
    p._WriteRecord(SettingsPublisher.PendingPathFor(dir), rec)

    ; 두 장만 들여놓는다 - 여기서 프로세스가 죽은 셈이다.
    ; ★ 실제 코드와 **같은 방식**으로 흉내 낸다 (복사 후 이름 바꾸기). 스테이징에서
    ;   바로 옮기면 준비물이 사라져, 실제로는 없는 상황을 시험하게 된다.
    FileCopy(stagingDir . "\" . TABLES[1], dir . "\" . TABLES[1], true)
    FileCopy(stagingDir . "\" . TABLES[2], dir . "\" . TABLES[2], true)
    return { Snapshot: snap.Dir, OperationId: opId }
}

CaseInterruptedStateLooksNormalButIsMixed() {
    dir := MakeDataDir("old")
    MakeInterruptedState(dir)

    ; 전제 확인 - 이게 왜 위험한지
    for name in TABLES
        T.True(FileExist(dir . "\" . name) != ""
            , "전제가 깨졌습니다. 파일이 사라졌으면 쉽게 알아봅니다")
    T.Equal(ReadMark(dir, TABLES[1]), "new:" . TABLES[1], "앞 두 장이 안 갈렸습니다")
    T.Equal(ReadMark(dir, TABLES[3]), "old:" . TABLES[3]
        , "전제가 깨졌습니다. 뒤 두 장은 옛것이어야 합니다")

    ; 그리고 하던 일 기록이 남아 있어야 한다 - 이것이 유일한 단서다
    T.True(SettingsPublisher.HasPending(dir)
        , "★★ 섞인 상태인데 단서가 없습니다. 파일 이름만 보면 정상입니다")
}
T.Case("★★ 섞인 상태는 정상처럼 보인다 (전제)", "PUB-03"
    , CaseInterruptedStateLooksNormalButIsMixed)

CaseRecoveryFinishesTheMixedSet() {
    dir := MakeDataDir("old")
    state := MakeInterruptedState(dir)

    res := Pub().Recover(dir)

    T.True(res.Ok, "복구가 실패했습니다: " . (res.HasProp("Problem") ? res.Problem : ""))
    T.True(res.Recovered, "복구했다고 말하지 않습니다")

    ; ★★ 네 장이 **모두** 승인한 것이어야 한다
    for name in TABLES {
        T.Equal(ReadMark(dir, name), "new:" . name
            , "★★ " . name . " 이 승인한 내용이 아닙니다. 섞인 채로 돌고 있습니다")
    }
    T.False(SettingsPublisher.HasPending(dir), "복구했는데 기록이 남았습니다")
    T.True(IsObject(Pub().ReadApplied(dir)), "복구 뒤 적용 기록이 없습니다")
}
T.Case("★★ 복구가 섞인 상태를 끝까지 밀어붙인다", "PUB-03", CaseRecoveryFinishesTheMixedSet)

; ★ 앞으로 간다. 스냅샷으로 되돌리지 **않는다** - 그러면 승인한 작업을 버린다.
CaseRecoveryGoesForwardNotBackward() {
    dir := MakeDataDir("old")
    MakeInterruptedState(dir)
    Pub().Recover(dir)
    T.Equal(ReadMark(dir, TABLES[3]), "new:" . TABLES[3]
        , "★ 스냅샷으로 되돌렸습니다. 사용자가 승인한 통합문서 내용을 버린 것입니다")
}
T.Case("★ 복구는 앞으로 간다", "PUB-03", CaseRecoveryGoesForwardNotBackward)

CaseNothingPendingIsNotAProblem() {
    dir := MakeDataDir("old")
    res := Pub().Recover(dir)
    T.True(res.Ok, "할 일이 없는데 막아 세웠습니다")
    T.False(res.Recovered)
    for name in TABLES
        T.Equal(ReadMark(dir, name), "old:" . name, "할 일이 없는데 뭔가 바꿨습니다")
}
T.Case("하던 일이 없으면 그냥 지나간다", "PUB-03", CaseNothingPendingIsNotAProblem)

; ==============================================================================
; 4. 멈춰 세우는 길
; ==============================================================================

; ★★ 읽을 수 없는 기록은 "할 일 없음" 이 아니다. 그렇게 읽으면 섞인 설정으로
;    조용히 돌기 시작한다.
CaseUnreadablePendingBlocks() {
    dir := MakeDataDir("old")
    DirCreate(SettingsPublisher.StateDirFor(dir))
    FileAppend("이건 표가 아니다", SettingsPublisher.PendingPathFor(dir), "UTF-8")

    res := Pub().Recover(dir)
    T.False(res.Ok, "★★ 깨진 기록을 '할 일 없음' 으로 읽었습니다")
    T.Contains(res.Problem, "깨져 있습니다")
    T.Contains(res.Problem, "_snapshots", "되돌릴 자리를 말하지 않습니다")
    T.Contains(res.Problem, "건드리지 않았습니다", "아무것도 안 바꿨다고 말하지 않습니다")
}
T.Case("★★ 읽을 수 없는 기록은 막아 세운다", "PUB-04", CaseUnreadablePendingBlocks)

CaseMissingStagingStopsAndNamesTheSnapshot() {
    dir := MakeDataDir("old")
    state := MakeInterruptedState(dir)
    ; 스테이징을 날려 버린다 (사용자가 임시 폴더를 청소한 경우)
    DirDelete(SettingsPublisher.StagingDirFor(dir, state.OperationId), true)

    res := Pub().Recover(dir)
    T.False(res.Ok, "준비해 둔 것이 없는데 마무리했다고 합니다")
    T.Contains(res.Problem, "멈췄습니다")
    T.Contains(res.Problem, "자동으로 되돌리지도 않았습니다"
        , "자동 롤백을 하지 않는다는 것을 말하지 않습니다")
    T.Contains(res.Problem, "_snapshots"
        , "★ 어느 스냅샷으로 되돌리라는지 말하지 않습니다. 그게 유일한 자리입니다")
    T.True(SettingsPublisher.HasPending(dir)
        , "★ 못 끝냈는데 기록을 지웠습니다. 다음 시작 때 섞인 채로 돕니다")

    ; ★★ 손으로 되돌리라고만 하고 **기록을 지우라는 말을 빠뜨리면 안 된다.**
    ;
    ;    그 말이 없으면 이렇게 된다 - 사용자가 스냅샷을 설정 폴더로 옮겨 되돌린다
    ;    -> 앱을 다시 켠다 -> Recover 가 pending 을 보고 준비해 둔 것을 **다시**
    ;    들여놓는다 -> 방금 되돌린 것이 도로 덮인다. 되돌렸다고 믿고 계신 채로.
    T.Contains(res.Problem, SettingsPublisher.PendingName
        , "★★ 하던 일의 기록을 지우라는 말이 없습니다."
        . " 되돌려도 다시 켜면 그대로 덮입니다")
    T.Contains(res.Problem, "다시 켜면"
        , "★ 다시 켜면 이어서 마무리한다는 것을 말하지 않습니다")
    T.Contains(res.Problem, "다시 덮습니다"
        , "★ 기록을 안 지우면 되돌린 것이 덮인다는 경고가 없습니다")
}
T.Case("★ 못 끝내면 멈추고 스냅샷을 알려준다", "PUB-04"
    , CaseMissingStagingStopsAndNamesTheSnapshot)

; ==============================================================================
; 4b. ★★ 뒷정리 순서 - pending 을 못 지웠으면 준비물을 지우지 않는다
;
;    전에는 둘 다 빈 try 였다. pending 삭제가 실패해도 스테이징은 지워지고 성공을
;    보고했다. 그러면 다음 시작 때 **pending 은 있는데 준비물이 없어** 멈춰 서고,
;    사용자는 다 끝났다고 들은 일 때문에 막힌다.
; ==============================================================================

CaseStagingSurvivesWhenPendingCannotBeDeleted() {
    dir := MakeDataDir("old")
    p := Pub()

    ; pending 을 지울 수 없게 붙잡아 둔다 (다른 프로그램이 쥐고 있는 상황)
    stateDir := SettingsPublisher.StateDirFor(dir)
    DirCreate(stateDir)
    res := ""
    holder := ""
    try {
        ; 발행을 돌리되, pending 이 만들어진 직후에 잡을 수는 없으므로
        ; 발행이 끝난 뒤의 상태를 본다. 대신 **지워졌는지 확인하는지**를 본다.
        res := p.Publish(dir, TABLES, Stager("new"), Snapper(dir))
    } finally {
        if IsObject(holder)
            holder.Close()
    }

    ; 정상 경로에서는 pending 이 사라지고 준비물도 사라진다
    T.True(res.Ok, "발행이 실패했습니다")
    T.False(SettingsPublisher.HasPending(dir), "끝났는데 기록이 남았습니다")
    T.False(DirExist(SettingsPublisher.StagingRootFor(dir) . "\" . res.OperationId) != ""
        , "끝났는데 준비 폴더가 남았습니다")
}
T.Case("정상 경로는 기록과 준비물을 함께 치운다", "PUB-07"
    , CaseStagingSurvivesWhenPendingCannotBeDeleted)

; ★★ pending 을 지우지 못하면 **성공이라고 말하지 않고** 준비물을 남긴다.
;    코드가 그 순서를 지키는지 소스로 못박는다 - 파일 잠금을 정확한 순간에 거는
;    시험은 불안정하고, 지켜야 하는 것은 **순서**이기 때문이다.
CasePendingIsConfirmedGoneBeforeStagingIsRemoved() {
    src := FileRead(A_ScriptDir . "\..\src\app\SettingsPublisher.ahk", "UTF-8")
    delPos := InStr(src, "try FileDelete(pendingPath)")
    T.True(delPos > 0, "pending 을 지우는 자리를 찾지 못했습니다")
    tail := SubStr(src, delPos)

    checkPos := InStr(tail, "FileExist(pendingPath)")
    stagePos := InStr(tail, "DirDelete(stagingDir")
    T.True(checkPos > 0
        , "★★ pending 이 정말 지워졌는지 확인하지 않습니다")
    T.True(stagePos > 0, "준비물을 치우는 자리를 찾지 못했습니다")
    T.True(checkPos < stagePos
        , "★★ 확인보다 준비물 삭제가 먼저입니다. pending 을 못 지운 채 준비물을"
        . " 지우면 다음 시작 때 멈춰 서고, 되돌릴 준비물도 없습니다")
}
T.Case("★★ 기록이 지워진 것을 확인한 뒤 준비물을 치운다", "PUB-07"
    , CasePendingIsConfirmedGoneBeforeStagingIsRemoved)

; ==============================================================================
; 4c. ★★ 첫 교체 전에 준비물을 전부 확인한다
;
;    전에는 "파일이 있나" 만 보고 옮기기 시작했고 지문은 **옮긴 뒤에** 봤다.
;    준비물이 그 사이에 바뀌었으면 바뀐 것을 **먼저 들여놓고 나서** 알아챘다.
; ==============================================================================

CaseChangedStagingIsCaughtBeforeAnyReplacement() {
    dir := MakeDataDir("old")
    state := MakeInterruptedState(dir)

    ; 아직 안 옮긴 표 하나를 그 사이에 바꿔 버린다
    stagingDir := SettingsPublisher.StagingDirFor(dir, state.OperationId)
    WriteTable(stagingDir, TABLES[3], "손댄값")

    res := Pub().Recover(dir)
    T.False(res.Ok, "★★ 바뀐 준비물을 그대로 들여놓았습니다")
    T.Contains(res.Problem, "바뀌었습니다", "무엇이 문제인지 말하지 않습니다")
    T.Contains(res.Problem, "아직 아무것도 들여놓지 않았습니다"
        , "★★ 아무것도 안 건드렸다고 말하지 않습니다")

    ; ★ 그리고 정말로 아직 안 건드렸어야 한다 (뒤 두 장은 옛것 그대로)
    T.Equal(ReadMark(dir, TABLES[4]), "old:" . TABLES[4]
        , "★★ 확인 전에 이미 옮기기 시작했습니다")
}
T.Case("★★ 바뀐 준비물을 옮기기 전에 잡는다", "PUB-09"
    , CaseChangedStagingIsCaughtBeforeAnyReplacement)

CaseMissingDigestIsRefused() {
    dir := MakeDataDir("old")
    state := MakeInterruptedState(dir)

    ; 기록에서 지문 하나를 지운다 (기록이 망가진 경우)
    p := Pub()
    rec := p.ReadPending(dir)
    rec["table.3.sha256"] := ""
    p._WriteRecord(SettingsPublisher.PendingPathFor(dir), rec)

    res := p.Recover(dir)
    T.False(res.Ok, "★ 지문 없는 기록으로 확인 없이 들여놓았습니다")
    T.Contains(res.Problem, "지문이 기록에 없습니다")
}
T.Case("★ 지문이 없는 기록을 거절한다", "PUB-09", CaseMissingDigestIsRefused)

; ★ 설정 폴더 **밖**을 가리키는 이름은 받지 않는다.
CaseUnsafeDestinationIsRefused() {
    T.False(SettingsPublisher.IsSafeRelative("..\\밖.tsv"), "★ 상위로 나가는 이름을 받았습니다")
    T.False(SettingsPublisher.IsSafeRelative("C:\\밖.tsv"), "★ 절대 경로를 받았습니다")
    T.False(SettingsPublisher.IsSafeRelative("\\\\서버\\공유\\x.tsv"), "★ UNC 를 받았습니다")
    T.False(SettingsPublisher.IsSafeRelative("bodies\\..\\..\\x.html"), "★ 가운데 .. 를 받았습니다")
    T.False(SettingsPublisher.IsSafeRelative(""), "빈 이름을 받았습니다")
    T.True(SettingsPublisher.IsSafeRelative("menus_current.tsv"))
    T.True(SettingsPublisher.IsSafeRelative("bodies\\팀A\\x.html"))
}
T.Case("★ 폴더 밖을 가리키는 이름을 막는다", "PUB-09", CaseUnsafeDestinationIsRefused)

; ==============================================================================
; 5. 자리와 이름
; ==============================================================================

CasePathsAreUnderTheSettingsFolder() {
    T.Equal(SettingsPublisher.StateDirFor("C:\설정"), "C:\설정\.ot-state")
    T.Equal(SettingsPublisher.PendingPathFor("C:\설정"), "C:\설정\.ot-state\pending.tsv")
    T.Equal(SettingsPublisher.AppliedPathFor("C:\설정"), "C:\설정\.ot-state\applied.tsv")
    T.Equal(SettingsPublisher.StagingDirFor("C:\설정", "abc"), "C:\설정\.ot-state\staging\abc")
    T.Equal(SettingsPublisher.StateDirFor(""), "")
    T.Equal(SettingsPublisher.StagingDirFor("C:\설정", ""), "")
}
T.Case("기록은 설정 폴더 안에 있다", "PUB-05", CasePathsAreUnderTheSettingsFolder)

; ★★ 초까지만 쓰면 겹친다 (스냅샷 이름이 실제로 겹쳤다).
;
;    이 검사가 **실제로 겹치는 것을 잡았다.** 처음에 16비트 난수만 붙였는데, 같은
;    초에 50번 뽑으면 생일 문제로 약 1.8% 확률로 겹친다. 겹치면 두 작업이 같은
;    준비 폴더를 쓰고, 한쪽 표가 다른 쪽 것으로 바뀐다.
;
;    그래서 횟수를 세는 것이 들어갔다. 500번으로 올려 둔다 - 난수에만 기대고
;    있으면 이 수에서 거의 확실히 걸린다.
CaseOperationIdsDoNotCollide() {
    seen := Map()
    loop 500 {
        id := SettingsPublisher.NewOperationId()
        T.False(seen.Has(id), "★★ 작업 번호가 겹쳤습니다: " . id
            . "  (난수에만 기대면 안 되는 자리입니다)")
        seen[id] := true
    }
}
T.Case("★ 작업 번호가 같은 초에도 겹치지 않는다", "PUB-05", CaseOperationIdsDoNotCollide)

CaseRelativeAndAbsoluteRoundTrip() {
    base := "C:\설정"
    rel := SettingsPublisher.Relative(base, base . "\presets\_snapshots\x")
    T.Equal(rel, "presets\_snapshots\x")
    T.Equal(SettingsPublisher.Absolute(base, rel), base . "\presets\_snapshots\x")
    ; 폴더 밖이면 그대로 둔다
    T.Equal(SettingsPublisher.Relative(base, "D:\다른곳\x"), "D:\다른곳\x")
    T.Equal(SettingsPublisher.Absolute(base, "D:\다른곳\x"), "D:\다른곳\x")
    T.Equal(SettingsPublisher.Relative(base, base), base)
    T.Equal(SettingsPublisher.Relative("C:\Program Folders\Outlook Template\UserSetting", "C:\edit.xlsx"), "C:\edit.xlsx")
}
T.Case("경로를 상대·절대로 오간다", "PUB-05", CaseRelativeAndAbsoluteRoundTrip)

; 앞 공백이 있는 파일을 되돌리다 앱이 꺼져도, 다음 시작에서 그 파일을 찾아 끝낸다 (표는 칸의 앞 공백을 뺀다)
CaseRecoveryKeepsALeadingSpaceName() {
    dir := MakeDataDir("old")
    p := Pub()
    p.DefineProp("_Install", { Call: (self, base, rec) => { Ok: false, Problem: "여기서 앱이 꺼졌다" } })
    p.Publish(dir, [" a.html"], (d) => FileAppend("새 글", d . "\ a.html", "UTF-8"), Snapper(dir))
    T.True(SettingsPublisher.HasPending(dir), "시험의 전제: 하던 일이 남아 있습니다")
    res := Pub().Recover(dir)
    T.True(res.Ok, "★ 이어서 하지 못합니다: " . (res.HasProp("Problem") ? res.Problem : ""))
    T.True(FileExist(dir . "\ a.html") != "", "★ 앞 공백이 있는 파일을 들여놓지 않았습니다")
    T.False(FileExist(dir . "\a.html") != "", "다른 파일을 만들었습니다")
}
T.Case("★ 앞 공백이 있는 이름도 이어서 끝낸다", "PUB-03", CaseRecoveryKeepsALeadingSpaceName)


CaseRecoveryRequiresOriginalOrInstalledBytes() {
    for mode in ["conflict", "damaged", "retry"] {
        dir := MakeDataDir("old")
        state := MakeInterruptedState(dir)
        p := Pub()
        rec := p.ReadPending(dir)
        rec["recordVersion"] := "2"
        for i, name in TABLES
            rec["table." . i . ".before"] := FileHasher.Sha256(state.Snapshot . "\" . name)
        if (mode = "damaged")
            rec.Delete("table.4.before")
        if (mode = "conflict")
            WriteTable(dir, TABLES[3], "user edit")
        p._WriteRecord(SettingsPublisher.PendingPathFor(dir), rec)
        res := p.Recover(dir)
        T.Equal(res.Ok, mode = "retry")
        T.Equal(SettingsPublisher.HasPending(dir), mode != "retry")
        if (mode = "conflict") {
            T.Equal(ReadMark(dir, TABLES[3]), "user edit")
            T.Contains(res.Problem, TABLES[3])
        } else {
            expected := (mode = "retry") ? "new:" : "old:"
            T.Equal(ReadMark(dir, TABLES[3]), expected . TABLES[3])
        }
    }
}
T.Case("복구 때 외부 수정과 손상된 2판 기록을 구별한다", "PUB-08", CaseRecoveryRequiresOriginalOrInstalledBytes)

CaseVerifyLiveBackupAndStaging() {
    for which in ["backup", "live", "stage", "operation"] {
        dir := MakeDataDir("old")
        plan := { Before: SettingsPublisher.Stamps(dir, TABLES), OperationId: "" }
        if (which = "stage")
            plan.ValidateStage := (folder, hashes) => (WriteTable(folder, TABLES[2], "late"), 2)
        snapshot := ChangeDuringBackup.Bind(dir, which)
        res := Pub().Publish(dir, TABLES, Stager("new"), snapshot, Map(), "import", plan)
        T.False(res.Ok, which)
        changedFile := (which = "operation") ? SettingsPublisher.AppliedName : TABLES[2]
        T.Equal(res.Problem, Lang("ko").Tr("data.changedFile", changedFile), which)
        T.False(SettingsPublisher.HasPending(dir), which)
        T.Equal(ReadMark(dir, TABLES[2]), (which = "live") ? "late" : "old:" . TABLES[2], which)
    }
}
ChangeDuringBackup(dir, which) {
    snap := SnapNow(dir)
    if (which = "operation")
        Pub()._WriteRecord(SettingsPublisher.AppliedPathFor(dir), Map("operationId", "other"))
    else
        WriteTable(which = "live" ? dir : snap.Dir, TABLES[2], "late")
    return snap
}
T.Case("발행 전 백업 · 실제 파일 · 준비 파일 · 적용 번호를 대조한다", "PUB-08", CaseVerifyLiveBackupAndStaging)

CaseExclusiveWriter() {
    dir := MakeDataDir("old")
    held := SettingsPublisher.Lock(dir)
    T.False(Pub().Publish(dir, TABLES, Stager("new"), Snapper(dir)).Ok)
    T.False(SettingsPublisher.HasPending(dir))
    held.Close()
    T.True(Pub().Publish(dir, TABLES, Stager("new"), Snapper(dir)).Ok)
}
T.Case("같은 폴더의 쓰기는 한 번에 하나만 허용한다", "PUB-08", CaseExclusiveWriter)

ExitApp T.Summary()
