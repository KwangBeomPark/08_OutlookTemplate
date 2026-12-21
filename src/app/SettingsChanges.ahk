#Requires AutoHotkey v2.0

; ==============================================================================
; src/app/SettingsChanges.ahk  (L2 응용)
; 설정을 바꾸는 일의 순서 - 발행 · 되돌리기 · 내보내기 · 가져오기 · 본문 HTML 쓰기
;
; 화면(창 · 질문 · 알림)을 모른다. MsgBox · Gui · ToolTip 이 없다. 판단과 파일 일과 순서를 하고
; **계획 · 결과 객체**를 돌려준다. 설정 창은 그것을 받아 사람에게 묻고(승인) 말한다 (SettingsWindow 는
; 보여주고 누르는 것뿐이다).
;
;   설정 내보내기      Export - 공유 파일(.otset) · 엑셀(.xlsx). 앱은 만든 파일을 기억하지 않는다
;   설정 가져오기      ReadCandidate -> (엑셀이면 창이 빈 본문 파일을 만들지 묻는다) -> PlanImport (거절 검사 + 차이)
;                       -> (창이 차이를 보여 주고 승인을 받는다) -> ApplyImport (승인된 계획을 적용)
;   되돌리기           PlanRestore -> (창이 요약을 보여 주고 승인) -> Restore
;   메뉴 적용 (앱)      PlanMenuEdit -> (창이 차이를 보여 주고 승인을 받는다) -> ApplyMenuEdit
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

class RestoreCopy {
    Dir := ""

    __New(base, source, ui) {
        files := AppPaths.NewTables.Clone()
        loop files source . "\*.*", "FR" {
            rel := SubStr(A_LoopFileFullPath, StrLen(source) + 2)
            if this._IsTable(rel)
                continue
            if !BodyTemplate.IsSafeRelative(rel)
                throw I18n.Err("data.changedFile", rel)
            files.Push(rel)
        }
        dir := SettingsPublisher.StateDirFor(base) . "\restore-" . SettingsPublisher.NewOperationId()
        if FileExist(dir)
            throw I18n.Err("data.writeBusy")
        DirCreate(dir)
        this.Dir := dir
        this.Stamp := SettingsPublisher.Stamps(source, files)
        SettingsChanges.CopyInto(files, source, dir, ui)
        SettingsPublisher.VerifyFiles(dir, this.Stamp)
    }

    _IsTable(rel) {
        for name in AppPaths.NewTables {
            if (name = rel)
                return true
        }
        return false
    }

    __Delete() {
        if (this.Dir != "")
            try DirDelete(this.Dir, true)
    }
}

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
        this._running := opts.HasProp("Running") ? opts.Running : ""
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
        try {
            this._repo.AssertLoaded()
            before := this._repo.LoadedStamp
            op := SettingsPublisher().LastOperation(this._dataDir)
            now := this._RunningNow()
            copy := RestoreCopy(this._dataDir, RTrim(snapshotDir, "\/"), this._lang)
            plan := SnapshotRestore().Plan(this._dataDir, copy.Dir, this._lang, now.Parts, now.Stopped)
            if !plan.Ok
                return plan
            for rel, sha in SettingsPublisher.Stamps(this._dataDir, plan.Html.Files)
                before[rel] := sha
            plan.Before := before
            plan.OperationId := op
            plan.Copy := copy
            plan.SnapshotDir := snapshotDir
            plan.SourceStamp := copy.Stamp
        } catch as err {
            return { Ok: false, Problem: this._lang.ErrText(err) }
        }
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
        try {
            if (plan.SnapshotDir != snapshotDir)
                throw I18n.Err("settings.changedMeanwhile")
            SettingsPublisher.VerifyFiles(snapshotDir, plan.SourceStamp)
        } catch as err {
            return { Ok: false, Problem: this._lang.ErrText(err) }
        }
        stage := (dir) => SettingsChanges.CopyInto(plan.Files, plan.Copy.Dir, dir, this._lang)
        return this.Publish(plan.Files, stage, src, "snapshot-restore", plan)
    }

    static SameApproval(a, b) {
        if (a.OperationId !== b.OperationId || !this._SameStamp(a.Before, b.Before))
            return false
        if a.HasProp("SourceStamp")
            return b.HasProp("SourceStamp") && this._SameStamp(a.SourceStamp, b.SourceStamp)
        if (a.HasProp("Fingerprint") != b.HasProp("Fingerprint") || (a.HasProp("Fingerprint") && a.Fingerprint != b.Fingerprint))
            return false
        return a.BodyProblems == b.BodyProblems && a.Same = b.Same
    }

    static _SameStamp(a, b) {
        if (a.Count != b.Count)
            return false
        for name, sha in a {
            if !b.Has(name) || b[name] != sha
                return false
        }
        return true
    }

    PublishParts(parts, source, operation, plan := "") {
        if !IsObject(plan)
            plan := { Before: this._repo.LoadedStamp, OperationId: SettingsPublisher().LastOperation(this._dataDir)
                , Parts: parts, Same: false, Put: Map() }
        files := AppPaths.NewTables.Clone()
        for rel in plan.Put
            files.Push(rel)
        stage := (dir) => this._StageParts(plan, dir)
        return this.Publish(files, stage, source, operation, plan)
    }

    _StageParts(plan, dir) {
        if plan.Same
            SettingsChanges.CopyInto(AppPaths.NewTables, this._dataDir, dir, this._lang)
        else
            this._repo.WriteParts(plan.Parts, dir)
        for rel, text in plan.Put {
            path := dir . "\" . rel
            SplitPath(path, , &parent)
            DirCreate(parent)
            CsvStore.WriteTextAtomic(path, text)
        }
    }

    _ValidateStage(plan, dir, staged) {
        if plan.HasProp("SourceStamp") {
            SettingsPublisher.VerifyFiles(dir, plan.SourceStamp)
        } else {
            for rel, want in plan.Put {
                text := CsvStore.ReadText(dir . "\" . rel)
                if (StrReplace(text, "`r`n", "`n") !== StrReplace(want, "`r`n", "`n"))
                    throw I18n.Err("data.changedFile", rel)
            }
        }
        repo := Repository(dir, "", this._lang)
        repo.LoadVerified(staged)
        parts := repo.Parts()
        html := []
        if plan.HasProp("Html")
            html := plan.Html.Files
        else
            for rel in plan.Put
                html.Push(rel)
        check := CandidateCheck.Check(this._dataDir, parts, html, this._lang, plan.Parts)
        if (check.Refusal != "")
            throw Error(check.Refusal)
        diff := TableDiff.Compare(plan.Parts, parts, this._lang)
        if (diff.HasChanges || diff.Recipients.Lines.Length)
            throw I18n.Err("settings.changedMeanwhile")
        return repo.MenuFormat
    }

    _VerifySource(plan) {
        if plan.HasProp("SourceStamp") {
            if SnapshotRestore()._Shadowed(this._dataDir, plan.Html.Files).Length
                throw I18n.Err("settings.changedMeanwhile")
            return
        }
        if !plan.HasProp("Absent")
            return
        if plan.HasProp("Fingerprint") {       ; 앱의 메뉴 편집에는 원본 파일이 없다
            if (plan.Kind = "xlsx" && ExcelBridge.InUse(plan.Path))
                throw I18n.Err("wb.openInExcel", plan.Path)
            if !SettingsChanges.SourceMatches(plan)
                throw I18n.Err("data.changedFile", plan.Path)
        }
        for path in plan.Absent {
            if CsvStore.IsRegularFile(path)
                throw I18n.Err("data.changedFile", path)
        }
        SettingsPublisher.VerifyFiles(this._dataDir, plan.Kept)
        overlay := Map()
        for rel in plan.Put
            overlay[rel] := ""
        now := CandidateCheck.BodyFileProblems(this._dataDir, plan.Parts.Bodies, overlay)
        if (SettingsChanges._BodyProblemKey(now) !== plan.BodyProblems)
            throw I18n.Err("settings.changedMeanwhile")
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
    Publish(files, stage, source, operation, plan) {
        pub := this._NewPublisher()
        snaps := this.Snapshots()
        guard := { Before: plan.Before, OperationId: plan.OperationId
            , ValidateStage: (dir, staged) => this._ValidateStage(plan, dir, staged)
            , VerifySource: () => this._VerifySource(plan) }
        res := pub.Publish(this._dataDir, files, stage
            , () => snaps.Live(files), source, operation, guard)
        if !res.Ok
            return { Ok: false, Problem: res.Problem }

        ; ★★ 갈아 끼우다 실패하면 **그 사실을 말한다.** 전에는 바깥을 빈 try 로
        ;    감싸 놓고 "바로 적용됩니다" 라고 말했다. 기록은 됐는데 적용이 안 된 것을
        ;    "됐다" 로 알려 주면, 사용자는 새 설정이 돌고 있다고 믿고 쓴다.
        activated := true
        problem := ""
        ses := ""
        try {
            if res.HasProp("Stamp")
                this._repo.LoadVerified(res.Stamp)
            else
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
    ; 내보내기 - 고른 자리에 새 파일을 만든다. 만든 파일은 기억하지 않는다.
    ; ==========================================================================

    Workbook() {
        if IsObject(this._workbook)
            return this._workbook
        return WorkbookService({ AppVersion: this._version })
    }

    ; path 의 종류: "otset" | "xlsx" | "" (모르는 파일)
    static KindOf(path) {
        ext := ""
        SplitPath(String(path), , , &ext)
        ext := StrLower(ext)
        return (ext = "otset" || ext = "xlsx") ? ext : ""
    }

    ; 쓰고 있는 설정을 path 에 쓴다. 종류는 확장자가 정한다. 있던 파일은 다 만든 뒤에 바꾼다 (창이 먼저 물었다).
    ;   { Ok: true, Path } | { Ok: false, Problem }
    Export(path) {
        ui := this._lang
        try {
            this._repo.AssertLoaded()              ; 손으로 고친 파일과 읽어 둔 설정이 다르면 무엇을 내보내는지 모른다
            parts := this._repo.Parts()
            kind := SettingsChanges.KindOf(path)
            if (kind = "")
                return { Ok: false, Problem: ui.Tr("settings.importUnknownType") }
            ; 본문 · 자동 백업 폴더에 두면 백업과 되돌리기가 그 파일까지 본문으로 다룬다
            if RegExMatch(SettingsPublisher.Relative(this._dataDir, path), "i)^(?:bodies|presets|\.ot-state)\\")
                return { Ok: false, Problem: ui.Tr("settings.exportInside") }
            if (kind = "otset") {
                ; ★ 받는 쪽에서 거절할 설정이면 만들지 않는다 - 준 뒤에 "안 된다" 는 말을 듣는 것보다 낫다
                refusal := CandidateCheck.Refusal(this._dataDir, parts, "", ui)
                if (refusal = "")
                    refusal := CandidateCheck.NewHiddenAddressProblem(parts, ui)
                if (refusal != "")
                    return { Ok: false, Problem: ui.Tr("settings.exportRefused", refusal) }
                return PackageService().Create(parts, this._dataDir, path, ui)
            }
            if (FileExist(path) = "")
                return this.Workbook().Create(parts, path, ui)
            if ExcelBridge.InUse(path)
                return { Ok: false, Problem: ui.Tr("wb.createOpenInExcel", path) }
            before := SettingsPublisher.FileStamp(path)
            if (before = "absent")
                throw I18n.Err("wb.exportTargetChanged", path)
            temp := ExcelBridge.TempNameFor(path)
            res := this.Workbook().Create(parts, temp, ui)
            if !res.Ok
                return res
            try {
                if ExcelBridge.InUse(path)
                    throw I18n.Err("wb.createOpenInExcel", path)
                if (SettingsPublisher.FileStamp(path) != before)
                    throw I18n.Err("wb.exportTargetChanged", path)
                CsvStore.CommitTemp(temp, path)
            } catch as err {
                if !ExcelBridge.RemoveTemp(temp)
                    throw I18n.Err("wb.createFailedTemp", path, ui.ErrText(err), temp)
                throw err
            }
            return { Ok: true, Path: path }
        } catch as err {
            return { Ok: false, Problem: ui.ErrText(err) }
        }
    }

    ; ==========================================================================
    ; 가져오기: 후보 읽기 -> 계획(거절 검사 + 차이) -> 적용. 언제나 한 벌을 통째로 바꾼다.
    ;
    ; 창이 사이에서 묻는다: (1) 빈 본문 파일을 만들지 (엑셀)  (2) 차이를 보여 주고 들여놓을지.
    ; ★ 검사나 차이 계산이 **실패하면 멈춘다** - 아래 PlanImport.
    ; ==========================================================================

    ; 고른 파일이 읽은 그대로인가.
    static SourceMatches(plan) {
        try return CsvStore.IsRegularFile(plan.Path) && FileHasher.Sha256(plan.Path) = plan.Fingerprint
        return false
    }

    ; 고른 파일을 읽어 후보를 만든다. 아무것도 쓰지 않는다.
    ;   { Ok: false, Problem }
    ;   { Ok: true, Kind, Path, Parts, Fingerprint, Missing: [{BodyId, FileName}...], Html: [{BodyId, FileName, Text}...] }
    ; Missing: HTML 파일이 없는 본문 (엑셀에는 본문 글이 없다). 창이 **빈 본문 파일을 만들어 주겠다고 묻는다.**
    ; Html   : 공유 파일이 가져온 본문 글. 엑셀이면 비어 있다.
    ReadCandidate(path) {
        kind := SettingsChanges.KindOf(path)
        if (kind = "")
            return { Ok: false, Problem: this._lang.Tr("settings.importUnknownType") }
        got := (kind = "otset" ? PackageService() : this.Workbook()).ReadCandidate(path, this._lang)
        if !got.Ok
            return { Ok: false, Problem: got.Problem }
        missing := []
        if (kind = "xlsx") {
            try missing := CandidateCheck.MissingBodyFiles(this._dataDir, got.Parts.Bodies)
        }
        return { Ok: true, Kind: kind, Path: path, Parts: got.Parts, Fingerprint: got.Fingerprint
            , Missing: missing, Html: (kind = "otset") ? got.Html : [] }
    }

    ; 후보를 들여놓을 수 있는지 보고 무엇이 달라지는지 계산한다. 아무것도 쓰지 않는다.
    ;   createMissing: 창이 [예] 를 받았다 = 빠진 본문 HTML 을 빈 파일로 만들어도 된다.
    ;   { Ok: false, Problem }
    ;   { Ok: true, Kind, Parts, Path, Fingerprint, Put, NewFiles, ChangedFiles, EmptyCount, CommandsOff, NewLinks, Diff, Same, Warnings }
    ;   Same: 표가 지금과 같다 (본문 파일은 다를 수 있다 - NewFiles · ChangedFiles).
    ; ★ 본문 파일은 **받아들이신 뒤에**(적용 때) 쓴다 - 차이 확인에서 [아니오] 하면 아무것도 남지 않는다.
    PlanImport(cand, createMissing) {
        ui := this._lang
        try {
            this._repo.AssertLoaded()
            before := this._repo.LoadedStamp
            op := SettingsPublisher().LastOperation(this._dataDir)
        } catch as err {
            return { Ok: false, Problem: ui.ErrText(err) }
        }
        absent := []
        put := Map()
        received := ""
        try {
            live := this._LiveParts()              ; 못 읽으면 "" - 그러면 모든 명령을 끄고, 아래 _Judge 가 멈춘다
            received := SettingsChanges._Received(cand.Parts, live, ui)
            lost := CandidateCheck.LostGroupProblem(received.Parts, ui, live)
            if (lost != "")
                return { Ok: false, Problem: ui.Tr("settings.refused", lost) }
        } catch as err {
            return { Ok: false, Problem: ui.Tr("settings.checkCrashed", ui.ErrText(err)) }
        }
        for one in cand.Html {
            places := BodyTemplate.PathCandidates(this._dataDir, one.FileName)
            ; ★ 엔진은 설정 폴더 바로 아래를 먼저 읽는다. 거기에 파일이 있으면 **그것을** 바꾼다 - bodies\ 에 놓으면
            ;   옛 글이 계속 전달된다. 없으면 bodies\ 에 놓고, 적용할 때까지 앞 자리가 비어 있는지 다시 본다.
            here := CsvStore.IsRegularFile(places[1])
            place := here ? places[1] : BodyTemplate.NewFilePlace(this._dataDir, one.FileName)
            if !here
                absent.Push(places[1])
            problem := this._PutFile(put, place, one.Text)
            if (problem != "")
                return { Ok: false, Problem: problem }
        }
        empties := 0
        if createMissing {
            for m in cand.Missing {
                places := BodyTemplate.PathCandidates(this._dataDir, m.FileName)
                ; ★ 빠졌다고 본 뒤로 사용자가 파일을 넣었으면 만들지 않는다 - 그 파일을 읽어 보고 판단한다.
                ;   "빈 파일이 생긴다" 고 치면, 읽을 수 없는 파일인데도 "이제 전달됩니다" 라고 한다 (16라운드).
                arrived := false
                for p in places
                    arrived := arrived || CsvStore.IsRegularFile(p)
                if (places.Length > 1 && !arrived) {
                    problem := this._PutFile(put, BodyTemplate.NewFilePlace(this._dataDir, m.FileName), HtmlTidy.EmptyDocument())
                    if (problem != "")
                        return { Ok: false, Problem: problem }
                    absent.Push(places*)
                }
            }
            empties := put.Count
        }

        plan := this._Judge(received.Parts, before, put, absent, op, "settings.refused")
        if plan.Ok {
            plan.Kind := cand.Kind
            plan.Path := cand.Path
            plan.Fingerprint := cand.Fingerprint
            plan.EmptyCount := empties
            plan.CommandsOff := received.CommandsOff
            plan.NewLinks := received.NewLinks
            if (cand.Kind = "xlsx" && plan.Same && IsObject(live)
                && WorkbookService.HasDifferentHeaders(live, received.Parts))
                plan.Warnings.Push(ui.Tr("wb.headerOnly"))
        }
        return plan
    }

    ; 받은 표에서 사람이 먼저 봐야 할 것을 가린다. cand 는 고치지 않는다.
    ;   명령 실행 줄은 **꺼서** 들인다 - 남이 적은 명령이 메뉴 한 번에 실행되지 않게. 지금 설정에 켜 둔 똑같은 명령은 그대로 둔다
    ;   (내 설정을 엑셀로 고쳐 다시 들일 때마다 꺼지지 않게).
    ;   URL 은 지금 설정에 없던 주소를 알린다 (http · https 인지는 검증이 본다).
    static _Received(parts, live, ui) {
        known := Map()                             ; 글자 그대로 비교한다 (대소문자가 다르면 다른 명령이다)
        running := Map()                           ; 켜진 누름 횟수 - 꺼 둔 곳의 명령은 지금 실행되지 않는다
        for level in (IsObject(live) ? live.Levels : [])
            running[Trim(level.Seq)] := level.IsEnabled
        for row in (IsObject(live) ? live.Menus : []) {
            if (row.IsEnabled && row.IsActionable && running.Get(Trim(row.Seq), false))
                known[row.ActionName . "`t" . Trim(row.Target)] := true
        }
        menus := [], off := [], links := []
        for row in parts.Menus {
            if (row.IsEnabled && !known.Has(row.ActionName . "`t" . Trim(row.Target))) {
                line := ModelUtil.ShowHidden(TableDiff._Describe("menus", row, ui) . "  ->  " . Trim(row.Target))
                if (row.ActionName = "runcommand") {
                    row := row.Clone()
                    row.Enabled := "0"
                    off.Push(line)
                } else if (row.ActionName = "openurl") {
                    links.Push(line)
                }
            }
            menus.Push(row)
        }
        return { Parts: { Levels: parts.Levels, Menus: menus, Groups: parts.Groups, Bodies: parts.Bodies
            , Warnings: parts.HasProp("Warnings") ? parts.Warnings : [] }, CommandsOff: off, NewLinks: links }
    }

    ; 쓸 본문 파일을 put(상대 경로 -> 글)에 더한다. 놓을 수 없는 자리면 사람이 읽을 이유, 아니면 "".
    ; ★ 두 본문이 HTML 하나를 함께 가리킬 수 있다 (file_name 이 같거나, 대소문자만 다른 폴란드어 ID). 두 번 적으면 발행이
    ;   도중에 멈춰 앞으로 아무것도 적용할 수 없다 - 파일 하나에 한 번만 적는다.
    ; ★ 그 이름의 폴더가 있거나, 폴더여야 할 자리에 파일이 있어도 거절한다. 발행하다 걸리면 끝나지 않은 적용으로 남는다.
    _PutFile(put, place, text) {
        base := RTrim(this._dataDir, " `t\/")
        if InStr(FileExist(place), "D")
            return this._lang.Tr("settings.bodyIsFolder", place)
        SplitPath(place, , &up)
        while (StrLen(up) > StrLen(base)) {
            if CsvStore.IsRegularFile(up)
                return this._lang.Tr("settings.bodyFolderIsFile", up)
            SplitPath(up, , &up)
        }
        rel := LTrim(SubStr(place, StrLen(base) + 1), "\")
        for had in put {
            if (BodyTemplate.PathKey(had) == BodyTemplate.PathKey(rel))
                return ""
        }
        put[rel] := text
        return ""
    }

    ; 들여놓을 표 한 벌(parts)을 판정하고 지금과 견준다 - 가져오기와 앱의 메뉴 편집이 **함께** 지난다.
    ;   before     : 지문을 확인한 디스크의 모습. 쓸 본문 파일은 여기서 지금 모습(없으면 "absent")을 더한다
    ;   put        : 쓸 본문 파일 (상대 경로 -> 글, _PutFile),  absent: 적용할 때까지 파일이 없어야 하는 자리
    ;   refusedKey : 쓸 수 없을 때의 글 ({1} = 이유)
    _Judge(parts, before, put, absent, op, refusedKey) {
        ui := this._lang
        ; 쓸 수 없는 설정이면 들여놓지 않는다 (본문 파일 누락 등).
        refusal := ""
        overlay := Map(), write := Map(), kept := Map()
        willExist := [], added := [], changed := []
        try {
            for rel, text in put {
                path := this._dataDir . "\" . rel
                stamp := SettingsPublisher.FileStamp(path)
                if (stamp != "absent" && SettingsChanges._SameText(path, text)) {
                    ; 글이 같다 - 쓰지 않는다. before 에 넣지 않는다: 그 목록은 백업에도 있어야 하는데, 쓰지 않는 파일은 백업에
                    ;   없을 수 있어 발행이 언제나 멈춘다. 그 사이 바뀌는지는 _VerifySource 가 본다.
                    kept[rel] := stamp
                    continue
                }
                before[rel] := stamp
                write[rel] := text
                willExist.Push(rel)
                overlay[rel] := ""             ; 앱이 쓴 파일이다 - 읽을 수 있다
                list := (stamp = "absent") ? added : changed
                list.Push(rel)
            }
            check := CandidateCheck.Check(this._dataDir, parts, willExist, ui, this._LiveParts())
            refusal := check.Refusal
            warnings := parts.HasProp("Warnings") ? parts.Warnings.Clone() : []
            warnings.Push(check.Warnings*)
            if (refusal = "")
                refusal := CandidateCheck.NewHiddenAddressProblem(parts, ui, this._LiveParts())
        } catch as err {
            return { Ok: false, Problem: ui.Tr("settings.checkCrashed", ui.ErrText(err)) }
        }
        if (refusal != "")
            return { Ok: false, Problem: ui.Tr(refusedKey, refusal) }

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
            badAfter := CandidateCheck.BodyFileProblems(this._dataDir, parts.Bodies, overlay)
            diff := TableDiff.Compare(live, parts, ui
                , CandidateCheck.BodyFileProblems(this._dataDir, live.Bodies)
                , badAfter
                , now.Stopped)
            ; "바꿀 것이 없다" 는 전달 기능과 **디스크의 파일** 둘 다 같을 때만이다. 기록한 뒤 다시 읽기에 실패했으면
            ;   저장소도 옛것이다 - 파일을 새로 읽어 본다 (못 읽으면 같다고 하지 않는다).
            unchanged := !diff.HasChanges && (this._DiskState(parts) = "same")
            ; 전달 기능이 시작되지 않았으면(단축키를 못 걸었다 등) 같은 설정이라도 다시 시작해 볼 길을 남긴다 - "바꿀 것이
            ;   없습니다" 로 끝내면 앱을 껐다 켜는 수밖에 없다 (16라운드).
            retry := unchanged && now.NoEngine
            same := unchanged && !retry
            ; 지금 파일이 전달 기능이 쓰는 것과 다르다 (파일을 손으로 고쳤거나, 적용한 뒤 다시 읽지 못했다). 승인하면
            ;   파일의 그 내용은 덮인다 - 비교가 전달 기능 기준이라 목록에는 나오지 않으므로 따로 말한다.
            if !same
                about := this._DiskAgainst(live, parts)
        } catch as err {
            return { Ok: false, Problem: ui.Tr("settings.diffCrashed", ui.ErrText(err)) }
        }
        return { Ok: true, Parts: parts
            , Put: write, NewFiles: added, ChangedFiles: changed, Diff: diff, Same: same
            , BodyProblems: SettingsChanges._BodyProblemKey(badAfter)
            , FilesDiffer: about.Overwritten, FilesAhead: about.Ahead, Retry: retry
            , Before: before, Kept: kept, OperationId: op, Absent: absent
            , Warnings: warnings }
    }

    ; 그 파일의 글이 text 와 같은가. 읽지 못하면 다르다.
    static _SameText(path, text) {
        try return StrReplace(CsvStore.ReadText(path), "`r`n", "`n") == StrReplace(text, "`r`n", "`n")
        return false
    }

    ; ==========================================================================
    ; 메뉴 편집 (앱의 표) 적용: 계획 -> (창이 보여 주고 승인) -> 발행
    ; ==========================================================================

    ; 편집 사본을 만들 때의 마지막 적용 번호. 사본의 기준 지문(BaseStamp)과 짝이다.
    ; ★ 못 읽으면 던진다 - 창은 편집을 시작하지 않는다 (무엇 위에서 고치는지 모르는 사본은 적용할 수 없다).
    BaseOperation() => SettingsPublisher().LastOperation(this._dataDir)

    ; 새 본문의 HTML 을 어떻게 할지: 지금 디스크에 같은 이름의 파일이 있는가.
    ;   없으면 { Kind: "create" }, 있으면 { Kind: "use", Path, Stamp }. 엔진이 읽을 자리(앞 자리 먼저)를 본다.
    BodyFilePlan(fileName) {
        for path in BodyTemplate.PathCandidates(this._dataDir, fileName) {
            if CsvStore.IsRegularFile(path)
                return { Kind: "use", Path: path, Stamp: SettingsPublisher.FileStamp(path) }
        }
        return { Kind: "create" }
    }

    ; 편집 사본(MenuDraft)을 들여놓을 수 있는지 보고 차이를 계산한다. 아무것도 쓰지 않는다.
    ;   { Ok: false, Problem }                      적용할 수 없다
    ;   { Ok: false, BodyId, BodyPlan, Problem }    새 본문의 파일 사정이 정할 때와 다르다 - 창이 다시 묻는다
    ;   { Ok: true, ... }                           PlanImport 와 같은 모양 (Path · Fingerprint 는 없다)
    ; ★ 그룹 표도 사본의 것이다. 사본은 저장소를 읽어 만들었고 아래에서 그 지문과 적용 번호를 다시 본다 - 그 사이 그룹이
    ;   바뀌었으면 여기서 멈추므로 새 그룹을 옛것으로 되돌리지 않는다 (설계 §3.2).
    PlanMenuEdit(draft, baseOperation) {
        ui := this._lang
        put := Map()
        absent := []
        try {
            this._repo.AssertLoaded()
            before := this._repo.LoadedStamp
            op := SettingsPublisher().LastOperation(this._dataDir)
            if (op !== baseOperation || !SettingsChanges._SameStamp(before, draft.BaseStamp))
                return { Ok: false, Problem: ui.Tr("settings.applyStale") }
            parts := draft.ToParts()
            ; ★ 견주는 쪽은 사본을 만든 **저장소의 것**이다 - 전달 기능이 옛것을 쥐고 있으면(기록 뒤 다시 읽기 실패) 이 편집이
            ;   지우지 않은 그룹 때문에 거절하거나, 지운 것을 놓친다.
            lost := CandidateCheck.LostGroupProblem(parts, ui, this._repo.Parts())
            if (lost != "")
                return { Ok: false, Problem: ui.Tr("settings.applyRefused", lost) }
            for bod in parts.Bodies {
                chosen := draft.BodyPlan(bod.BodyId)
                if !IsObject(chosen)
                    continue
                now := this.BodyFilePlan(bod.FileName)
                if (now.Kind != chosen.Kind || (now.Kind = "use" && (now.Path != chosen.Path || now.Stamp != chosen.Stamp)))
                    return { Ok: false, BodyId: Trim(bod.BodyId), BodyPlan: now
                        , Problem: ui.Tr("settings.applyBodyMoved", Trim(bod.BodyId)) }
                if (now.Kind = "create") {
                    places := BodyTemplate.PathCandidates(this._dataDir, bod.FileName)
                    problem := this._PutFile(put, BodyTemplate.NewFilePlace(this._dataDir, bod.FileName), HtmlTidy.EmptyDocument())
                    if (problem != "")
                        return { Ok: false, Problem: problem }
                    absent.Push(places*)
                }
            }
        } catch as err {
            ; 디스크의 표가 읽어 둔 것과 다르다 - 어느 파일인지보다 "편집한 것을 어떻게 하나" 를 말한다
            moved := err.HasProp("MsgKey") && err.MsgKey = "data.changedFile"
            return { Ok: false, Problem: moved ? ui.Tr("settings.applyStale") : ui.ErrText(err) }
        }
        return this._Judge(parts, before, put, absent, op, "settings.applyRefused")
    }

    ; 승인한 계획을 발행한다. 돌려주는 것은 Publish 의 결과다.
    ApplyMenuEdit(plan) {
        return this.PublishParts(plan.Parts, Map("kind", "app"), "menu-edit", plan)
    }

    ; 승인한 가져오기를 발행한다. 표가 같아도 본문이 달라지면 네 표와 본문을 한 번에 발행한다.
    ;   { Ok, Published, Publish: Publish 의 결과, Problem, Created: 만든 빈 본문 파일 수 }
    ; ★ 승인한 뒤 사정이 바뀌었으면 발행을 시작하지도 않는다 (Published: false) - 쓸데없는 백업 한 벌이 남지 않게.
    ApplyImport(plan) {
        try {
            this._VerifySource(plan)
            SettingsPublisher.VerifyFiles(this._dataDir, plan.Before)
            if (SettingsPublisher().LastOperation(this._dataDir) !== plan.OperationId)
                throw I18n.Err("data.changedFile", SettingsPublisher.AppliedName)
        } catch as err {
            res := { Ok: false, Problem: this._lang.ErrText(err) }
            return { Ok: false, Published: false, Publish: res, Problem: res.Problem, Created: 0 }
        }
        src := Map("kind", plan.Kind = "otset" ? "package" : "workbook"
            , "path", SettingsPublisher.Relative(this._dataDir, plan.Path), "sha256", plan.Fingerprint)
        res := this.PublishParts(plan.Parts, src, plan.Kind = "otset" ? "package-import" : "workbook-import", plan)
        return { Ok: res.Ok, Published: true, Publish: res, Problem: res.HasProp("Problem") ? res.Problem : "", Created: res.Ok ? plan.EmptyCount : 0 }
    }

    static _BodyProblemKey(problems) {
        out := ""
        for p in problems
            out .= p.BodyId . "`t" . p.FileName . "`t" . (p.Unreadable ? 1 : 0) . "`n"
        return out
    }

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
        base := RTrim(this._dataDir, "\/") . "\"
        rel := SubStr(full, StrLen(base) + 1)
        if (SubStr(full, 1, StrLen(base)) != base || !BodyTemplate.IsSafeRelative(rel))
            return { Ok: false, Problem: this._lang.Tr("dom.catUnsafePath", full) }
        try {
            lock := SettingsPublisher.Lock(this._dataDir)
            if this.HasPending()
                return { Ok: false, Blocked: true }
            ; 다시 읽지 않은 외부 변경도 확인하고, 백업부터 저장까지 연결 표를 고정한다.
            try held := this._repo.HoldBodyTable()
            catch
                return { Ok: false, Moved: true, Problem: this._lang.Tr("data.changedFile", BodyTemplate.TableName) }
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
