#Requires AutoHotkey v2.0

; ==============================================================================
; src/app/SettingsChanges.ahk  (L2 응용)
; 설정을 바꾸는 일의 순서 - 발행 · 되돌리기 (이어서 통합문서 읽어오기 · 본문 쓰기)
;
; 화면(창 · 질문 · 알림)을 모른다. MsgBox · Gui · ToolTip 이 없다. 판단과 파일 일과 순서를 하고
; **계획 · 결과 객체**를 돌려준다. 설정 창은 그것을 받아 사람에게 묻고(승인) 말한다 (SettingsWindow 는
; 보여주고 누르는 것뿐이다).
;
; ==============================================================================
; 발행 - 두 길이 같은 함수를 지난다
;
; ★ 길이 둘이면 어긋난다. 읽어오기와 되돌리기가 **같은** Publish 를 탄다 - 한쪽에만 스냅샷이 붙거나
;   한쪽만 pending 을 적는 일이 실제로 있었다.
;
; 순서는 pending -> 교체 -> applied -> 정리다 (SettingsPublisher). 끊기면 다음 시작 때
; SettingsPublisher.Recover 가 같은 자리에서 **앞으로** 마친다.
; ==============================================================================

class SettingsChanges {
    ; opts: { Repo, DataDir, Version, Lang, Publisher }
    ;   Publisher : 시험이 끼워 넣는 발행기 (Publish(dataDir, tableNames, stage, snapshot, source, operation)).
    ;               안 주면 진짜 SettingsPublisher 다.
    __New(opts) {
        this._repo := opts.HasProp("Repo") ? opts.Repo : ""
        this._dataDir := opts.HasProp("DataDir") ? opts.DataDir : ""
        this._version := opts.HasProp("Version") ? String(opts.Version) : ""
        this._lang := (opts.HasProp("Lang") && IsObject(opts.Lang)) ? opts.Lang : Lang("ko")
        this._publisher := opts.HasProp("Publisher") ? opts.Publisher : ""
    }

    ; ==========================================================================
    ; 끝나지 않은 적용 (pending)
    ; ==========================================================================

    ; 하던 일이 남아 있는가 (읽을 수 없는 것도 "남아 있다" 로 본다).
    HasPending() {
        return (this._dataDir != "" && SettingsPublisher.HasPending(this._dataDir))
    }

    ; 그 기록 파일의 자리 (사람에게 보여 준다).
    PendingPath() {
        return SettingsPublisher.PendingPathFor(this._dataDir)
    }

    ; ==========================================================================
    ; 자동 백업
    ; ==========================================================================

    Snapshots() {
        return SettingsSnapshots(this._repo, this._dataDir, this._lang)
    }

    ; 쌓인 자동 백업 (최신이 앞). 폴더를 못 읽으면 빈 배열.
    ListBackups() {
        sets := []
        try sets := AppPaths.SnapshotSets(this._dataDir)
        return sets
    }

    ; ==========================================================================
    ; 되돌리기: 계획 -> (창이 보여 주고 승인) -> 발행
    ; ==========================================================================

    ; 백업 한 벌로 되돌리는 계획. 아무것도 바꾸지 않는다 (SnapshotRestore.Plan).
    ;   { Ok, Files, Tables, Html, HasChanges, Problem }
    PlanRestore(snapshotDir) {
        return SnapshotRestore().Plan(this._dataDir, snapshotDir, this._lang)
    }

    ; 계획대로 되돌린다. 표와 본문을 **한 묶음**으로 발행한다 - 표는 같고 HTML 만 달라도 한다.
    ; 돌려주는 것은 Publish 의 결과다.
    Restore(plan, snapshotDir) {
        src := Map()
        src["kind"] := "snapshot"
        src["path"] := SettingsPublisher.Relative(this._dataDir, snapshotDir)
        return this.PublishFiles(plan.Files, snapshotDir, src, "snapshot-restore")
    }

    ; ==========================================================================
    ; 발행
    ; ==========================================================================

    ; 후보 한 벌(모델 배열)을 기록한다.
    ; justCreated: 이번 읽어오기가 막 만든 빈 본문 파일. 직전 설정 백업에서 뺀다.
    PublishParts(parts, source, operation, justCreated := "") {
        repo := this._repo
        stage := (dir) => repo.WriteParts(parts, dir)
        return this.Publish(AppPaths.NewTables, stage, source, operation, justCreated)
    }

    ; 백업의 파일들을 그대로 기록한다 (표 + 본문 HTML).
    PublishFiles(files, fromDir, source, operation) {
        ui := this._lang
        stage := (dir) => SettingsChanges.CopyInto(files, fromDir, dir, ui)
        return this.Publish(files, stage, source, operation)
    }

    static CopyInto(files, fromDir, toDir, useLang := 0) {
        for rel in files {
            src := RTrim(fromDir, "\/") . "\" . rel
            dst := RTrim(toDir, "\/") . "\" . rel
            if (FileExist(src) = "")
                throw Error((IsObject(useLang) ? useLang : Lang("ko")).Tr("settings.restoreFileMissing", rel))
            parent := ""
            SplitPath(dst, , &parent)
            if (parent != "" && !DirExist(parent))
                DirCreate(parent)
            FileCopy(src, dst, true)
        }
    }

    ; 돌려주는 것:
    ;   { Ok: false, Problem }                         기록하지 못했다 (아무것도 바뀌지 않았거나 Problem 이 말한다)
    ;   { Ok: true, Written, SnapshotDir, SnapshotName, Session, Activated, ActivateProblem }
    ;       기록이 끝났다. Activated 가 false 면 **디스크에는 들어갔지만 지금 돌고 있는 설정으로
    ;       갈아 끼우지 못했다** (ActivateProblem). Session 은 새 설정의 작업 사본이다.
    ;
    ; ★ 창은 기록이 끝난 **뒤에** 화면과 엔진을 갈아 끼운다. 먼저 바꿔 놓고 기록이 실패하면, 화면은
    ;   새 설정인데 디스크는 옛 설정이 된다. 그래서 여기서는 디스크 기록 + 저장소 다시 읽기까지만 하고,
    ;   화면 새로 고침과 OnApplied 는 창이 이 결과를 받아서 한다.
    Publish(files, stage, source, operation, justCreated := "") {
        ; ★★ **덮어쓸 파일을 전부 스냅샷에 알려 준다.**
        ;
        ;    전에는 스냅샷을 인자 없이 불렀다. 그러면 CopyLiveSet 은
        ;    표 네 장과 `bodies\` 와 **지금 표가 참조하는** 본문만 뜬다. 복원이
        ;    덮어쓰는 본문 중 표가 참조하지 않는 것(아직 안 쓰는 새 본문, 뿌리에 떠
        ;    있는 옛 본문)은 **되돌릴 자리 없이 사라진다.**
        ;
        ;    Repository.CopyLiveSet 의 주석이 이미 그 규칙을 적고 있었다 - "부르는
        ;    쪽이 이 파일을 지금 덮어쓸 참이라고 알려 주는 경로. 표에 적혀 있든 없든
        ;    반드시 뜬다." 발행 쪽이 그것을 지키지 않고 있었다. 검토에서 잡았다.
        pub := this._NewPublisher()
        snaps := this.Snapshots()
        res := pub.Publish(this._dataDir, files, stage
            , () => snaps.Live(files, justCreated), source, operation)
        if !res.Ok
            return { Ok: false, Problem: res.Problem }

        ; ★★ 갈아 끼우다 실패하면 **그 사실을 말한다.** 전에는 바깥을 빈 try 로
        ;    감싸 놓고 "바로 적용됩니다" 라고 말했다. 기록은 됐는데 적용이 안 된 것을
        ;    "됐다" 로 알려 주면, 사용자는 새 설정이 돌고 있다고 믿고 쓴다.
        activated := true
        problem := ""
        ses := ""
        try {
            this._repo.Load()
            ses := this._repo.OpenDraft()
        } catch as err {
            activated := false
            problem := this._lang.ErrText(err)
        }

        name := ""
        if (res.SnapshotDir != "")
            SplitPath(res.SnapshotDir, &name)
        return { Ok: true, Written: res.Written, SnapshotDir: res.SnapshotDir, SnapshotName: name
            , Session: ses, Activated: activated, ActivateProblem: problem }
    }

    _NewPublisher() {
        if IsObject(this._publisher)
            return this._publisher
        return SettingsPublisher({ AppVersion: this._version, Lang: this._lang })
    }
}
