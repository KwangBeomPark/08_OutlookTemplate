#Requires AutoHotkey v2.0

; ==============================================================================
; src/app/SettingsChanges.ahk  (L2 응용)
; 설정을 바꾸는 일의 순서 - 발행 · 되돌리기 · 통합문서 읽어오기 · 본문 HTML 쓰기
;
; 화면(창 · 질문 · 알림)을 모른다. MsgBox · Gui · ToolTip 이 없다. 판단과 파일 일과 순서를 하고
; **계획 · 결과 객체**를 돌려준다. 설정 창은 그것을 받아 사람에게 묻고(승인) 말한다 (SettingsWindow 는
; 보여주고 누르는 것뿐이다).
;
;   통합문서 읽어오기   ReadCandidate -> (창이 빈 본문 파일을 만들지 묻는다) -> PlanImport (거절 검사 + 차이)
;                       -> (창이 차이를 보여 주고 승인을 받는다) -> ApplyImport (승인된 계획을 적용)
;   되돌리기           PlanRestore -> (창이 요약을 보여 주고 승인) -> Restore
;   본문 HTML 쓰기     WriteBody - [HTML 직접 수정] 과 [클립보드에서 본문 가져오기] 가 **함께** 지나는 하나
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
    ; opts: { Repo, DataDir, Version, Lang, Publisher, Workbook, Running }
    ;   Running   : 전달 기능이 **지금 쓰고 있는** 설정을 돌려주는 함수 (모델 배열 한 벌, 전달 기능이 없으면 0).
    ;               안 주면 저장소가 마지막으로 읽은 것을 쓴다 (설정 화면만 켠 경우).
    ;   Publisher : 시험이 끼워 넣는 발행기 (Publish(dataDir, tableNames, stage, snapshot, source, operation)).
    ;               안 주면 진짜 SettingsPublisher 다.
    ;   Workbook  : 시험이 끼워 넣는 통합문서 서비스 (ReadCandidate · Create). 안 주면 진짜 WorkbookService 다.
    __New(opts) {
        this._repo := opts.HasProp("Repo") ? opts.Repo : ""
        this._dataDir := opts.HasProp("DataDir") ? opts.DataDir : ""
        this._version := opts.HasProp("Version") ? String(opts.Version) : ""
        this._lang := (opts.HasProp("Lang") && IsObject(opts.Lang)) ? opts.Lang : Lang("ko")
        this._publisher := opts.HasProp("Publisher") ? opts.Publisher : ""
        this._workbook := opts.HasProp("Workbook") ? opts.Workbook : ""
        this._hasher := opts.HasProp("Hasher") ? opts.Hasher : FileHasher
        this._running := opts.HasProp("Running") ? opts.Running : ""
    }

    ; ==========================================================================
    ; 통합문서의 마지막 저장이 적용됐는가 (읽기만 한다 - 화면 없음, 던지지 않음)
    ; ==========================================================================

    ; "pending" | "restored" | "changed" | "applied" | "unknown"
    ;   restored: 마지막 적용이 자동 백업으로 되돌린 것이고 통합문서가 있다 (통합문서는 되돌리기 전 내용이다)
    ;   pending : 하던 적용이 남아 있다
    ;   changed : 통합문서가 있고, 마지막 적용 기록이 통합문서에서 온 것이며, 지금 파일의 SHA-256 이 다르다
    ;   applied : 같다
    ;   unknown : 통합문서 · 기록이 없거나, 마지막 기록이 통합문서에서 온 것이 아니거나, 읽기 · 해시가 실패했다
    ; ★ 해시는 (경로, 크기, 마지막 쓴 시각 FILETIME - 100 ns 단위) 이 바뀔 때만 다시 한다. 창이 활성이 될 때마다
    ;   느린 · 네트워크 드라이브의 파일을 읽느라 멈추지 않게. (FileGetTime 은 초 단위라 같은 초에 같은 크기로
    ;   바꿔치기한 파일을 놓친다 - 그래서 쓰지 않는다.)
    ; ★ 변경 없이 읽어온 통합문서(plan.Same)는 NoteWorkbookRead 가 적용 기록의 지문을 갱신해 둔다 -
    ;   엑셀이 내용은 같고 바이트만 바꿔 저장해도, 다시 시작한 뒤에도 changed 로 말하지 않게.
    WorkbookApplyState() {
        try {
            if this.HasPending()
                return "pending"
            path := this.WorkbookPath()
            if (path = "" || !CsvStore.IsRegularFile(path))
                return "unknown"
            sha := this._CachedSha(path)
            if (sha = "")
                return "unknown"
            pub := SettingsPublisher({ Lang: this._lang })
            rec := pub.ReadApplied(this._dataDir)
            if IsObject(rec) {
                ; 자동 백업으로 되돌린 뒤: 통합문서는 되돌리기 전의 내용일 수 있어 지금 설정과 다를 수 있다
                if (rec.Has("source.kind") && rec["source.kind"] = "snapshot")
                    return "restored"
                ; 통합문서에서 들여온 기록이 있으면 그것이 기준이다 (성공한 발행은 언제나 이쪽을 다시 정본으로 만든다)
                if (rec.Has("source.kind") && rec["source.kind"] = "workbook") {
                    if !(rec.Has("source.sha256") && Trim(rec["source.sha256"]) != "")
                        return "unknown"
                    return (StrUpper(Trim(rec["source.sha256"])) = StrUpper(sha)) ? "applied" : "changed"
                }
            }
            ; 적용 기록이 없거나 통합문서 것이 아니다 (새 설치): [엑셀에서 편집하기] 가 만든 · 읽어 본 파일의 지문이 기준선이다
            base := pub.ReadWorkbookBaseline(this._dataDir)
            if !IsObject(base)
                return "unknown"
            return (StrUpper(base.Sha) = StrUpper(sha)) ? "applied" : "changed"
        } catch {
            return "unknown"
        }
    }

    static _hashCache := Map()     ; 경로 -> { Stamp, Sha }

    ; "크기|마지막 쓴 시각(FILETIME)". 못 구하면 "".
    static StampOf(path) {
        buf := Buffer(36, 0)       ; WIN32_FILE_ATTRIBUTE_DATA
        if !DllCall("GetFileAttributesExW", "wstr", path, "int", 0, "ptr", buf, "int")
            return ""
        return (NumGet(buf, 32, "uint") + (NumGet(buf, 28, "uint") << 32)) . "|" . NumGet(buf, 20, "int64")
    }

    _CachedSha(path) {
        stamp := SettingsChanges.StampOf(path)
        cache := SettingsChanges._hashCache
        if (stamp != "" && cache.Has(path) && cache[path].Stamp = stamp)
            return cache[path].Sha
        sha := ""
        try sha := Trim(String(this._hasher.Sha256(path)))
        if (sha = "" || stamp = "")
            return sha
        cache[path] := { Stamp: stamp, Sha: sha }
        return sha
    }

    ; 시험용: 해시 기억을 비운다.
    static ClearMemory() {
        SettingsChanges._hashCache := Map()
    }

    ; 통합문서를 읽어 봤더니 지금 설정과 같았다 - 마지막 적용 기록(통합문서에서 온 것)의 지문을 이 파일의 것으로
    ; 고쳐 둔다. 던지지 않는다. 돌려주는 것: 기록을 고쳤는가.
    NoteWorkbookRead(path, fingerprint) {
        try {
            res := SettingsPublisher({ Lang: this._lang }).MarkWorkbookChecked(this._dataDir, fingerprint)
            return res.Ok
        } catch {
            return false
        }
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
    ;
    ; ★ 목록은 낡을 수 있다 (고르는 사이에 그 한 벌이 실패로 표시되거나 사라질 수 있다). 계획을 세울 때와
    ;   적용할 때 **둘 다** 그 폴더가 지금도 온전한 한 벌 후보인지(이름 · 실패 표시) 다시 본다.
    ; 지금 돌고 있는 설정 (저장소가 없거나 아직 못 읽었으면 ""). 되돌리기 계획이 받는 사람 변화를 셀 때,
    ; 읽어오기 · 되돌리기 검사가 "이미 있던 주소 모양 그룹 이름" 을 가릴 때 쓴다. 못 읽으면 "" - 그러면
    ; 검사는 그런 이름을 모두 거절한다 (닫히는 쪽).
    _LiveParts() {
        if !IsObject(this._repo)
            return ""
        try return this._repo.Parts()
        return ""
    }

    ; 승인 창이 "지금" 이라고 말하는 설정. { Parts, Stopped }
    ; ★ 저장소가 읽은 것이 아니라 **전달 기능이 쓰는 것**이 기준이다. 파일은 바뀌었는데 전달 기능이 옛 설정을 쥐고
    ;   있으면, 저장소와 비교한 승인 창은 "받는 사람 변화 없음" 이라고 하고 적용하면 바뀐다 (14라운드).
    _RunningNow() {
        if IsObject(this._running) {
            parts := this._running.Call()
            if IsObject(parts)
                return { Parts: parts, Stopped: CandidateCheck.EngineStopped(parts), NoEngine: false }
            return { Parts: this._LiveParts(), Stopped: true, NoEngine: true }       ; 전달 기능이 시작되지 않았다
        }
        live := this._LiveParts()
        return { Parts: live, Stopped: CandidateCheck.EngineStopped(live), NoEngine: false }
    }

    ; 디스크의 표 네 장이 이 설정과 같은가: "same" | "different" | "unreadable".
    ; ★ 못 읽은 것을 "다르다" 고 하지 않는다 (잠깐 잠긴 파일) - "같다" 고도 하지 않는다.
    _DiskState(parts) {
        try {
            disk := Repository(this._dataDir, "", this._lang)
            disk.Load()
            return TableDiff.Compare(disk.Parts(), parts, this._lang).HasChanges ? "different" : "same"
        }
        return "unreadable"
    }

    ; 디스크의 표가 전달 기능이 쓰는 것(live)과 다를 때, 들여놓을 것(cand)에 비추어 무엇을 말해야 하는가.
    ;   Overwritten: 디스크의 내용이 덮인다 (손으로 고친 것이 사라진다)
    ;   Ahead      : 디스크에는 이미 들여놓을 내용이 있다 - 전달 기능만 옛것을 쓴다 (사라지는 것은 없다)
    ; 읽지 못하면 둘 다 아니다.
    _DiskAgainst(live, cand) {
        differs := (this._DiskState(live) = "different")
        isCand := differs ? this._DiskState(cand) : ""
        return { Overwritten: differs && isCand = "different", Ahead: differs && isCand = "same" }
    }

    PlanRestore(snapshotDir) {
        if !AppPaths.IsRestorable(snapshotDir)
            return { Ok: false, Problem: this._lang.Tr("settings.restoreStale", String(snapshotDir)) }
        now := this._RunningNow()
        plan := SnapshotRestore().Plan(this._dataDir, snapshotDir, this._lang, now.Parts, now.Stopped)
        if (plan.Ok && IsObject(now.Parts)) {
            about := this._DiskAgainst(now.Parts, plan.Parts)
            plan.FilesDiffer := about.Overwritten
            plan.FilesAhead := about.Ahead
        }
        ; 전달 기능이 시작되지 않았으면 같은 한 벌로도 다시 시작해 볼 수 있어야 한다 (PlanImport 의 Retry 와 같다)
        if (plan.Ok && now.NoEngine && !plan.HasChanges) {
            plan.HasChanges := true
            plan.Retry := true
        }
        return plan
    }

    ; 계획대로 되돌린다. 표와 본문을 **한 묶음**으로 발행한다 - 표는 같고 HTML 만 달라도 한다.
    ; 돌려주는 것은 Publish 의 결과다.
    Restore(plan, snapshotDir) {
        if !AppPaths.IsRestorable(snapshotDir)
            return { Ok: false, Problem: this._lang.Tr("settings.restoreStale", String(snapshotDir)) }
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

    ; ==========================================================================
    ; 통합문서
    ; ==========================================================================

    Workbook() {
        if IsObject(this._workbook)
            return this._workbook
        return WorkbookService({ AppVersion: this._version })
    }

    ; 통합문서의 자리. 설정 폴더를 모르면 "".
    WorkbookPath() {
        return WorkbookService.PathFor(this._dataDir)
    }

    ; 1.3.0 이 만든 "설정.xlsx" 만 있고 "AppSetting.xlsx" 가 없으면 그 자리, 아니면 "".
    LegacyWorkbookPath() {
        return WorkbookService.LegacyPathFor(this._dataDir)
    }

    ; 옛 이름의 통합문서를 새 이름으로 바꾼다 (창이 먼저 물어 승인을 받은 뒤에 부른다).
    ;   { Ok, Problem }
    AdoptLegacyWorkbook() {
        return WorkbookService.AdoptLegacy(this._dataDir, this._lang)
    }

    ; 지금 돌고 있는 설정으로 통합문서를 만든다 (창이 먼저 물어 승인을 받은 뒤에 부른다).
    ;   { Ok, Problem }
    CreateWorkbook(path) {
        res := this.Workbook().Create(this._repo.Parts(), path, this._lang)
        ; 지금 설정에서 만들었으니 이 파일이 기준선이다 - 이후 엑셀에서 고쳐 저장하면 changed 로 알린다.
        if res.Ok {
            try {
                fp := res.HasProp("Fingerprint") ? res.Fingerprint : this._hasher.Sha256(path)
                this.NoteWorkbookRead(path, fp)
            }
        }
        return res
    }

    ; ==========================================================================
    ; 통합문서 읽어오기: 후보 읽기 -> 계획(거절 검사 + 차이) -> 적용
    ;
    ; 창이 사이에서 묻는다: (1) 빈 본문 파일을 만들지  (2) 차이를 보여 주고 들여놓을지.
    ; ★ 검사나 차이 계산이 **실패하면 멈춘다** - 아래 PlanImport.
    ; ==========================================================================

    ; 통합문서를 읽어 후보를 만든다. 아무것도 쓰지 않는다.
    ;   { Ok: false, Problem }
    ;   { Ok: true, Path, Parts, Fingerprint, Missing: [{BodyId, FileName}...] }
    ; Missing: HTML 파일이 없는 본문 (1.5). 새 본문을 더할 때 파일을 따로 만들어 넣던 번거로움을 없애려고
    ;   창이 **빈 본문 파일을 만들어 주겠다고 묻는다.**
    ReadCandidate() {
        path := WorkbookService.PathFor(this._dataDir)
        got := this.Workbook().ReadCandidate(path, this._lang)
        if !got.Ok
            return { Ok: false, Problem: got.Problem }
        missing := []
        try {
            missing := CandidateCheck.MissingBodyFiles(this._dataDir, got.Parts.Bodies)
        } catch {
            missing := []
        }
        return { Ok: true, Path: path, Parts: got.Parts, Fingerprint: got.Fingerprint, Missing: missing }
    }

    ; 후보를 들여놓을 수 있는지 보고 무엇이 달라지는지 계산한다. 아무것도 쓰지 않는다.
    ;   createMissing: 창이 [예] 를 받았다 = 빠진 본문 HTML 을 빈 파일로 만들어도 된다.
    ;   { Ok: false, Problem }
    ;   { Ok: true, Parts, Path, Fingerprint, ToCreate: [만들 빈 본문 파일의 절대 경로...], Diff, Same, Warnings }
    ;   Same: 표가 지금과 같다 (그래도 승인된 빈 본문 파일은 만든다 - 발행은 하지 않는다).
    ;     받는 사람은 이미 승인된 그대로이고 빈 파일을 만들지는 따로 물었으므로, 창은 차이 확인을 또 묻지 않는다.
    ;
    ; ★★ **검사가 터지는 것은 "문제 없음" 이 아니다.**
    ;
    ;    전에는 `try refusal := ...` 로 감싸 놓았다. 그러면 검사 자체가 던질 때
    ;    (예: `enabled` 칸에 `banana` 가 들어 있어 ParseBool 이 던진다) 예외가
    ;    삼켜지고 refusal 이 "" 로 남아 **그대로 발행된다.** 쓸 수 없는 설정이
    ;    디스크에 들어가고, 그다음 앱이 못 뜬다. 검토에서 잡았다.
    ;    검사는 **닫히는 쪽으로** 실패해야 한다.
    ; ★ CandidateCheck 가 **스냅샷 되돌리기와 같은 검사**다. 검사가 두 군데
    ;   있으면 어긋난다.
    ; ★ 새 본문 파일은 **받아들이신 뒤에**(적용 때) 만든다 - 차이 확인에서 [아니오] 하면 아무것도 남지 않는다.
    ;   [아니오] 면 아래 검사가 전과 같은 문구로 거절한다. 되돌리기(스냅샷)는 이 길이 아니다.
    PlanImport(cand, createMissing) {
        ui := this._lang
        toCreate := []
        if createMissing {
            for m in cand.Missing {
                ; ★ 후보의 둘째 자리(bodies 폴더 안)에 만든다. 첫째 자리는 설정 폴더 바로
                ;   아래라서 옛 bodies.csv 의 "templates/…" 이름용이다 - 새 본문까지 거기
                ;   만들면 설정 파일들 사이에 HTML 이 흩어진다. 어느 쪽이든 엔진 · 설정 창이
                ;   두 자리를 다 보므로 만든 파일은 찾아진다.
                places := BodyTemplate.PathCandidates(this._dataDir, m.FileName)
                ; ★ 빠졌다고 본 뒤로 사용자가 파일을 넣었으면 만들지 않는다 - 그 파일을 읽어 보고 판단한다.
                ;   "빈 파일이 생긴다" 고 치면, 읽을 수 없는 파일인데도 "이제 전달됩니다" 라고 한다 (16라운드).
                arrived := false
                for p in places
                    arrived := arrived || CsvStore.IsRegularFile(p)
                if (places.Length > 1 && !arrived)
                    toCreate.Push(places[2])
            }
        }

        ; 쓸 수 없는 설정이면 들여놓지 않는다 (본문 파일 누락 등).
        refusal := ""
        newFiles := Map()
        try {
            willExist := []
            for p in toCreate {
                rel := LTrim(SubStr(p, StrLen(RTrim(this._dataDir, " `t\/")) + 1), "\")
                willExist.Push(rel)
                newFiles[rel] := ""             ; 빈 파일로 생긴다
            }
            refusal := CandidateCheck.Refusal(this._dataDir, cand.Parts, willExist, ui, this._LiveParts())
            if (refusal = "")
                refusal := CandidateCheck.NewHiddenAddressProblem(cand.Parts, ui, this._LiveParts())
        } catch as err {
            return { Ok: false, Problem: ui.Tr("settings.checkCrashed", ui.ErrText(err)) }
        }
        if (refusal != "")
            return { Ok: false, Problem: ui.Tr("settings.refused", refusal) }

        ; ★ 차이를 못 내면 **보여줄 것이 없으므로 승인을 받을 수 없다.** 조용히
        ;   넘어가면 "무엇이 달라지는지 보여준다" 는 약속이 거짓이 된다.
        diff := ""
        badAfter := ""
        same := false
        about := { Overwritten: false, Ahead: false }
        retry := false
        try {
            now := this._RunningNow()
            live := IsObject(now.Parts) ? now.Parts : this._repo.Parts()
            badAfter := CandidateCheck.BodyFileProblems(this._dataDir, cand.Parts.Bodies, newFiles)
            diff := TableDiff.Compare(live, cand.Parts, ui
                , CandidateCheck.BodyFileProblems(this._dataDir, live.Bodies)
                , badAfter
                , now.Stopped)
            ; "바꿀 것이 없다" 는 전달 기능과 **디스크의 파일** 둘 다 같을 때만이다. 기록한 뒤 다시 읽기에 실패했으면
            ;   저장소도 옛것이다 - 파일을 새로 읽어 본다 (못 읽으면 같다고 하지 않는다).
            unchanged := !diff.HasChanges && (this._DiskState(cand.Parts) = "same")
            ; 전달 기능이 시작되지 않았으면(단축키를 못 걸었다 등) 같은 설정이라도 다시 시작해 볼 길을 남긴다 - "바꿀 것이
            ;   없습니다" 로 끝내면 앱을 껐다 켜는 수밖에 없다 (16라운드).
            retry := unchanged && now.NoEngine
            same := unchanged && !retry
            ; 지금 파일이 전달 기능이 쓰는 것과 다르다 (파일을 손으로 고쳤거나, 적용한 뒤 다시 읽지 못했다). 승인하면
            ;   파일의 그 내용은 덮인다 - 비교가 전달 기능 기준이라 목록에는 나오지 않으므로 따로 말한다.
            if !same
                about := this._DiskAgainst(live, cand.Parts)
        } catch as err {
            return { Ok: false, Problem: ui.Tr("settings.diffCrashed", ui.ErrText(err)) }
        }
        return { Ok: true, Parts: cand.Parts, Path: cand.Path, Fingerprint: cand.Fingerprint
            , ToCreate: toCreate, Diff: diff, Same: same
            , BodyProblems: SettingsChanges._BodyProblemKey(badAfter)
            , FilesDiffer: about.Overwritten, FilesAhead: about.Ahead, Retry: retry
            , Warnings: cand.Parts.Warnings }
    }

    ; 승인된 계획을 적용한다: 빈 본문 파일을 만들고, 표가 달라졌으면 발행한다.
    ;   { Ok: false, Problem }                         빈 본문 파일을 만들지 못했다 (만든 것은 지웠다)
    ;   { Ok: true, Published: false, Created: n }     표는 그대로다 - 승인된 빈 본문 파일 n 개만 만들었다
    ;   { Ok: <발행이 됐는가>, Published: true, Publish: <Publish 의 결과>, Created: n }
    ;       발행이 실패하면 만든 빈 파일을 지웠다 (pending 이 남았으면 두었다)
    ;
    ; ★ 순서: 빈 파일 만들기 -> 발행. 하나라도 못 만들면 표를 들여놓지 않는다 (파일 없는 본문을 가리키는
    ;   표가 되므로).
    ; ★ made 를 발행에 넘긴다: 직전 설정 백업은 **빈 파일이 생기기 전의 모습**이어야 한다.
    ;   백업에 빈 파일이 들어 있으면, 나중에 그 백업으로 되돌릴 때 그 사이 사용자가 채운
    ;   본문을 빈 파일로 덮어쓴다.
    ApplyImport(plan) {
        made := []
        failure := this._CreateEmptyBodies(plan.ToCreate, made)
        if (failure = "")
            failure := this._BodiesChangedSince(plan)
        if (failure != "") {
            this._RemoveCreatedBodies(made)
            return { Ok: false, Problem: failure }
        }
        if plan.Same {
            this.NoteWorkbookRead(plan.Path, plan.Fingerprint)
            return { Ok: true, Published: false, Created: made.Length }
        }

        src := Map()
        src["kind"] := "workbook"
        src["path"] := SettingsPublisher.Relative(this._dataDir, plan.Path)
        src["sha256"] := plan.Fingerprint
        res := ""
        try {
            res := this.PublishParts(plan.Parts, src, "workbook-import", made)
        } catch as err {
            this._CleanupAfterFailedImport(made)
            throw err
        }
        ; 발행이 실패하면 방금 만든 빈 파일을 남기지 않는다 (표는 그대로인데 파일만 남는다).
        if !res.Ok
            this._CleanupAfterFailedImport(made)
        return { Ok: res.Ok, Published: true, Publish: res, Created: made.Length }
    }

    ; ★ 발행이 실패했어도 **표가 이미 바뀌었을 수 있다.** 적용 기록을 못 쓰는 따위로 끝나면
    ;   하던 일(pending)이 남고, 다음 시작에 표를 다시 적용한다 - 그때 표는 방금 만든 파일을
    ;   가리킨다. 그러니 pending 이 남아 있으면 파일을 지우지 않는다.
    _CleanupAfterFailedImport(made) {
        if this.HasPending()
            return
        this._RemoveCreatedBodies(made)
    }

    ; 빈 본문 파일을 만든다. 만든 것만 created 에 담는다. 하나라도 못 만들면 사람에게 말할 글을 돌려준다
    ; (다 만들었으면 "").
    ;
    ; ★ **만들기는 덮어쓰지 않는다.** 임시 파일에 쓴 뒤 덮어쓰기 없는 이동으로 놓는다
    ;   (CsvStore.CreateTextIfAbsent). 사이에 사용자나 동기화가 만든 파일이 있으면 그
    ;   파일을 그대로 두고 건너뛴다 - 우리가 만든 것이 아니므로 created 에도 넣지 않는다.
    _CreateEmptyBodies(paths, created) {
        ui := this._lang
        empty := HtmlTidy.EmptyDocument()
        for p in paths {
            if CsvStore.IsRegularFile(p)
                continue
            if (FileExist(p) != "")
                return ui.Tr("settings.bodyIsFolder", p)
            try {
                if this._CreateNewBody(p, empty)
                    created.Push(p)
            } catch as err {
                return ui.Tr("settings.bodyCreateFailed", ui.ErrText(err))
            }
            ; ★ 만들지 못했으면(그 사이 같은 이름이 생겼다) 그것이 **파일**인지 다시 본다. 폴더가 생겼으면
            ;   본문 파일이 없는 채로 표를 들여놓게 된다 - 멈춘다.
            if !CsvStore.IsRegularFile(p)
                return ui.Tr("settings.bodyIsFolder", p)
        }
        return ""
    }

    ; 쓸 수 없는 본문의 모음을 한 글로 (계획 때와 적용 직전을 견준다).
    static _BodyProblemKey(problems) {
        out := ""
        for p in problems
            out .= p.BodyId . "`t" . p.FileName . "`t" . (p.Unreadable ? 1 : 0) . "`n"
        return out
    }

    ; 빈 파일까지 만든 지금, **전달할 때 실제로 읽을 본문**이 승인하신 계획과 같은가. 같으면 "".
    ; ★ 그 사이 들어온 파일이 읽을 수 없는 것이면(만들려던 자리든, 먼저 보는 다른 자리든) 승인하신 글은 "이제
    ;   전달됩니다" 인데 전달은 실패한다 - 표를 들여놓기 전에 멈춘다 (16 · 17라운드). 확인이 터져도 멈춘다.
    _BodiesChangedSince(plan) {
        try {
            now := CandidateCheck.BodyFileProblems(this._dataDir, plan.Parts.Bodies)
            if (SettingsChanges._BodyProblemKey(now) == plan.BodyProblems)
                return ""
        } catch as err {
            return this._lang.Tr("settings.checkCrashed", this._lang.ErrText(err))
        }
        return this._lang.Tr("settings.changedMeanwhile")
    }

    ; 이 읽어오기가 만든 파일을 지운다. **우리가 쓴 빈 문서 그대로일 때만** 지운다 -
    ; 그 사이 사용자가 채웠다면 그 글을 건드리지 않는다.
    _RemoveCreatedBodies(created) {
        empty := StrReplace(HtmlTidy.EmptyDocument(), "`r`n", "`n")
        for p in created {
            try {
                if (CsvStore.IsRegularFile(p)
                    && StrReplace(CsvStore.ReadText(p), "`r`n", "`n") == empty)
                    FileDelete(p)
            }
        }
    }

    ; ==========================================================================
    ; 본문 HTML
    ; ==========================================================================

    ; 본문 파일을 읽는다 (보여 주려고). 읽지 못하면(인코딩 등) 이유(화면 언어)를 Problem 에 담는다.
    ;   { Exists, Text, Problem }
    ReadBody(full) {
        exists := CsvStore.IsRegularFile(full)
        text := ""
        failure := ""
        if exists {
            try {
                text := CsvStore.ReadText(full)
            } catch as err {
                failure := this._lang.ErrText(err)
            }
        }
        return { Exists: exists, Text: text, Problem: failure }
    }

    ; 클립보드의 내용을 저장할 문서로 만든다 (아무것도 쓰지 않는다).
    ;   html : 클립보드의 HTML 조각 ("" 이면 서식이 없다 - plain 을 문서로 바꾼다)
    ;   돌려주는 것: { Doc: 저장될 문서, Tidy: HtmlTidy.Clean 의 결과 (글자만이면 ""), TextOnly }
    ;
    ; ★ 서식이 없으면 글자만이라도 가져온다 (1.5). 메모장 · 웹 · 엑셀에서 복사한 글은
    ;   HTML 이 없다. 줄바꿈만 살려 HtmlTidy.FromText 가 문서로 바꾸고, 같은 확인 창 · 백업 ·
    ;   쓰기 길을 지난다.
    ; ★ 메일에서 아무 일도 하지 않는 것만 걸러낸다 (HtmlTidy.Clean, 1.4.2). 웹 · 전자 앱에서
    ;   복사하면 화면용 계산값(CSS 변수 · 앱 전용 속성 · data-)이 통째로 딸려 온다.
    ;   서식(나머지 style · class)은 그대로다 - 버튼 이름이 "서식 그대로" 다.
    ;   머리를 붙여 IE7 호환 모드를 벗어나고 인코딩을 못 박는다 (SPEC §6.3)
    PrepareClipboardBody(html, plain := "") {
        if (Trim(html) = "")
            return { Doc: HtmlTidy.FromText(plain), Tidy: "", TextOnly: true }
        tidy := HtmlTidy.Clean(html)
        return { Doc: HtmlTidy.WrapDocument(tidy.Html), Tidy: tidy, TextOnly: false }
    }

    ; ★ 본문을 디스크에 쓰는 **유일한 자리**다. [HTML 직접 수정] 과 [★ 클립보드에서 본문 가져오기] 가
    ;   함께 이곳을 지난다. 그래서 여기서 한 번만 막으면 둘이 함께 막힌다.
    ;
    ; ★★ 이 주석은 **한동안 거짓이었다.** 클립보드 가져오기가 여기를 거치지 않고
    ;    CsvStore.WriteTextAtomic 을 직접 불렀다. 그래서 "유일한 자리" 를 막아 두고도 클립보드 본문
    ;    가져오기는 pending 중에 그대로 썼다. 불변을 적어 둔 주석이 틀리면, 다음 사람은
    ;    **확인하지 않고 믿는다.** 그래서 더 나쁘다. 지금은 두 길이 정말로 여기 하나를 지난다.
    ;
    ; 돌려주는 것:
    ;   { Ok: true }
    ;   { Ok: false, Blocked: true }              끝나지 않은 적용(pending)이 있다 - 아무것도 쓰지 않았다
    ;   { Ok: false, NeedsApproval: true, Reason } 덮어쓰기 전 한 벌을 남기지 못했다. 되돌릴 자리 없이 덮어써도
    ;                                              되는지 창이 묻고, [예] 면 allowUnbacked 를 true 로 다시 부른다
    ;   { Ok: false, Appeared: true }             새 파일을 쓰려는데 그 사이에 파일이 생겼다 - 덮어쓰지 않았다
    ;   { Ok: false, Problem }                    쓰다 실패했다
    ;
    ; ★★ **쓰기 직전에 다시 본다.** 창이 묻고 답을 받는 사이에(편집기를 열어 둔 동안, 확인 창을 띄운 동안)
    ;    사정이 바뀔 수 있다 - 끝나지 않은 적용이 생기거나, 파일이 생겼다(엑셀 · 다른 창 · 동기화 폴더).
    ;    그러니 열 때의 값을 믿지 않고 **여기서** pending 과 파일 존재를 다시 본다. 낡은 값을 믿으면
    ;    덮어쓰는데도 그물이 없다.
    ; ★ 본문 HTML 을 덮어쓰기 전에도 한 벌을 남긴다. .bak 이 여기를 지키고 있었으니, 그 그물을 조용히
    ;   없애지 않는다. full 을 넘긴다 - 표에 적혀 있든 없든 **이 파일은 반드시** 뜬다.
    WriteBody(full, text, allowUnbacked := false) {
        if this.HasPending()
            return { Ok: false, Blocked: true }
        try {
            dir := ""
            SplitPath(full, , &dir)
            if (dir != "" && !DirExist(dir))
                DirCreate(dir)
            if CsvStore.IsRegularFile(full) {
                snap := this.Snapshots().Live(full)
                if (!snap.Ok && !allowUnbacked)
                    return { Ok: false, NeedsApproval: true, Reason: snap.Reason }
                CsvStore.WriteTextAtomic(full, text)
            } else {
                ; ★★ 새 파일은 **덮어쓰지 않는** 만들기로 쓴다 (CsvStore.CreateTextIfAbsent). 위에서 "없다" 를 본 뒤
                ;    쓰는 사이에 파일이 생기면(엑셀 · 다른 창 · 동기화 폴더) 원자적 덮어쓰기는 그 파일을 한 벌도
                ;    남기지 않고 바꿔 버린다. 생겼으면 쓰지 않고 알린다 - 고친 글은 창에 그대로 있다.
                if !this._CreateNewBody(full, text)
                    return { Ok: false, Appeared: true }
            }
        } catch as err {
            return { Ok: false, Problem: this._lang.ErrText(err) }
        }
        return { Ok: true }
    }

    ; 새 본문 파일을 덮어쓰지 않고 만든다. 있으면 false. (시험이 "그 사이에 생긴" 경우를 만들려고 덮어쓴다)
    _CreateNewBody(full, text) {
        return CsvStore.CreateTextIfAbsent(full, text)
    }
}
