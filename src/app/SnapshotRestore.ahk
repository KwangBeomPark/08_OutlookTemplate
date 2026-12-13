#Requires AutoHotkey v2.0

; ==============================================================================
; app/SnapshotRestore.ahk - 스냅샷 한 벌로 되돌리는 계획을 세운다
;
; 계층: L2 응용. 디스크를 **읽기만** 한다. 쓰는 것은 SettingsPublisher 뿐이다.
;
; ==============================================================================
; 왜 반영 길을 재사용하지 않는가
; ==============================================================================
;
; `SettingsWindow._AdoptParts` 는 `TableDiff.HasChanges` 가 거짓이면 일찍 빠진다.
; 그래서 **표는 같고 본문 HTML 만 다른 복원이 아무 일도 하지 않는다.**
;
;     양쪽 bodies 표    BODY1 -> approval.html     (같다)
;     지금 HTML         고쳐 쓴 글
;     스냅샷 HTML       그 전 글                   ← 되돌리고 싶은 것이 바로 이것
;
; 되돌리기는 표 네 장 + `bodies\` 를 **한 묶음**으로 보는 별개 동작이어야 한다.
; 발행에 반영 길을 재사용하면 안 되는 것과 같은 이유다.
;
; ==============================================================================
; 지키는 것 세 가지
; ==============================================================================
;
; ★★ 1. `bodies\` 를 **통째로 지우고 바꾸지 않는다.**
;
;       스냅샷에 없는 파일이 지금 폴더에 있을 수 있다 - 아직 표에서 참조하지 않는
;       새 본문이 그렇다. 통째로 갈면 그것이 **말없이 사라진다.** 스냅샷에 있는
;       파일만 제자리에 돌려놓고, 나머지는 **손대지 않는다.**
;
; ★★ 2. **가려짐(shadowing)을 알아본다.**
;
;       `BodyTemplate.PathCandidates` 는 `UserSetting\<파일>` 을
;       `UserSetting\bodies\<파일>` **보다 먼저** 본다. 그래서 설정 폴더 뿌리에
;       같은 이름이 있으면, `bodies\` 에 돌려놓은 파일이 **읽히지 않는다.**
;       복원했다고 말하면서 실제로는 옛 글이 계속 쓰이는 것이라, 조용히 틀린다.
;       그런 자리를 찾아 **이름을 대고 멈춘다.**
;
; ★ 3. 스냅샷을 **스냅샷 자신의 파일로** 검증한다. 모자란 HTML 을 지금 폴더에서
;      몰래 빌려 오지 않는다. 빌려 오면 "복원했다" 가 거짓이 된다.
; ==============================================================================

class SnapshotRestore {
    static BodiesFolder := "bodies"

    __New(opts := "") {
        this._csv := (IsObject(opts) && opts.HasProp("Csv")) ? opts.Csv : CsvStore
        this._hasher := (IsObject(opts) && opts.HasProp("Hasher")) ? opts.Hasher : FileHasher
    }

    ; ------------------------------------------------------------------------------
    ; 계획을 세운다. 아무것도 바꾸지 않는다.
    ;
    ; { Ok: true
    ; , Files: ["menuLevel_current.tsv", "bodies\x.html", ...]   들여놓을 것 (상대 경로)
    ; , Tables: [{ Name, Changed }]
    ; , Html:   { Changed: [], Added: [], Kept: [] }
    ; , HasChanges: true/false
    ; , Problem: "" }
    ;
    ; { Ok: false, Problem: "사람이 읽을 이유" }
    ; ------------------------------------------------------------------------------
    ; useLang: 화면 언어(Lang). 안 주면 한국어다.
    ; liveParts: 지금 돌고 있는 설정. 주면 받는 사람이 달라지는 메뉴(TableDiff.RecipientDiff)를 계획에 담고
    ;   (Summary 가 보여 준다), 이미 있는 주소 모양 그룹 이름을 거절하지 않는다 (CandidateCheck).
    ; stopped: 전달 기능이 꺼져 있는가. 안 주면 liveParts 의 검증 결과로 정한다.
    Plan(dataDir, snapshotDir, useLang := "", liveParts := "", stopped := "") {
        useLang := SnapshotRestore._LangOf(useLang)
        base := RTrim(String(dataDir), " `t\/")
        snap := RTrim(String(snapshotDir), " `t\/")
        if (base = "" || !DirExist(base))
            return { Ok: false, Problem: useLang.Tr("wb.snapNoDataDir") }
        if (snap = "" || !DirExist(snap))
            return { Ok: false, Problem: useLang.Tr("wb.snapNotFound", String(snapshotDir)) }

        ; --- 1. 스냅샷이 온전한가 -------------------------------------------------
        ; ★ 표 네 장이 **다 있어야** 한다. 모자란 한 벌로 되돌리면 섞인 설정이 된다.
        missing := []
        for name in AppPaths.NewTables {
            if (FileExist(snap . "\" . name) = "")
                missing.Push(name)
        }
        if (missing.Length > 0)
            return { Ok: false, Problem: useLang.Tr("wb.snapIncomplete", WorkbookSchema.JoinNames(missing), snap) }

        ; --- 2. 표 네 장 ----------------------------------------------------------
        files := []
        tables := []
        tablesChanged := false
        for name in AppPaths.NewTables {
            changed := !this._SameFile(snap . "\" . name, base . "\" . name)
            tables.Push({ Name: name, Changed: changed })
            if changed
                tablesChanged := true
            files.Push(name)            ; ★ 같아도 들여놓는다 - 한 묶음이어야 한다
        }

        ; --- 3. 본문 HTML ---------------------------------------------------------
        html := this._HtmlPlan(base, snap)
        for rel in html.Files
            files.Push(rel)

        ; --- 3b. ★★ 스냅샷의 표를 **실제로 읽어** 쓸 수 있는지 본다 --------------
        ;
        ;    전에는 파일 **이름 네 개**만 봤다. 그래서 망가진 표 네 장이 그대로
        ;    발행될 수 있었다. 통합문서 읽어오기는 이 검사를 지나는데 되돌리기는
        ;    지나지 않아서, 같은 위험이 한쪽에만 열려 있었다. 검토에서 짚었다.
        ;
        ;    ★ 본문 존재 검사는 **되돌린 뒤의 모습**으로 한다. 스냅샷이 가져다 놓을
        ;      본문은 지금 폴더에 없을 수 있는데, 그것을 "없다" 로 읽으면 멀쩡한
        ;      복원을 막는다.
        got := this._PartsFrom(snap, useLang)
        if !got.Ok
            return { Ok: false, Problem: got.Problem }
        refusal := ""
        try {
            ; ★ 이름 규칙의 "이미 있는 설정" 으로 **백업 자신**을 넘긴다. 주소 모양 · 보이지 않는 글자가 든 그룹 이름은
            ;   새로 만들 때만 막는다 - 백업에 든 이름은 그때 쓰던 것이다. 지금 설정을 넘기면, 그 이름을 바로잡은
            ;   뒤로는 그 전의 백업을 하나도 되돌릴 수 없다 (2묶음 솔 10라운드). 되돌린 뒤 검증이 경고한다.
            check := CandidateCheck.Check(base, got.Parts, html.Files, useLang, got.Parts)
            refusal := check.Refusal
        } catch as err {
            return { Ok: false, Problem: useLang.Tr("wb.snapCheckFailed", useLang.ErrText(err)) }
        }
        if (refusal != "")
            return { Ok: false, Problem: useLang.Tr("wb.snapUnusable", refusal) }

        ; --- 4. 가려짐 검사 -------------------------------------------------------
        shadowed := this._Shadowed(base, html.Files)
        if (shadowed.Length > 0) {
            list := ""
            for one in shadowed
                list .= useLang.Tr("wb.snapShadowLine", one.Shadow, one.Restored) . "`n"
            return { Ok: false, Problem: useLang.Tr("wb.snapShadowed", list) }
        }

        ; --- 5. 받는 사람이 달라지는 메뉴 (사람 단위로 보인다) -------------------
        ; ★ 파일이 백업과 같아도 전달 기능이 다른 설정을 쓰고 있으면 바꿀 것이 있다 (15라운드: "바꿀 것이 없습니다"
        ;   로 끝나고 메일은 계속 옛 사람에게 갔다).
        recipients := ""
        runningDiffers := false
        if IsObject(liveParts) {
            runningDiffers := TableDiff.Compare(liveParts, got.Parts, useLang).HasChanges
            restored := Map()
            for rel in html.Files
                restored[rel] := snap . "\" . rel
            recipients := TableDiff.RecipientDiff(liveParts, got.Parts, useLang
                , CandidateCheck.BodyFileProblems(base, liveParts.Bodies)
                , CandidateCheck.BodyFileProblems(base, got.Parts.Bodies, restored)
                , (stopped = "") ? CandidateCheck.EngineStopped(liveParts) : stopped)
        }

        filesChange := tablesChanged || html.Changed.Length > 0 || html.Added.Length > 0
        return { Ok: true, Files: files, Tables: tables, Html: html
            , HasChanges: (filesChange || runningDiffers)
            , FilesDiffer: false, FilesAhead: false, Retry: false     ; 부르는 쪽(SettingsChanges.PlanRestore)이 정한다
            , SnapshotDir: snap, Parts: got.Parts, Recipients: recipients, Warnings: check.Warnings }
    }

    ; 스냅샷의 네 표를 읽어 모델로 만든다. 못 읽으면 { Ok: false, Problem }.
    ;
    ; ★ 하이드레이트에 넘기는 자리를 **표 파일 이름**으로 둔다. 되돌릴 때 고칠
    ;   자리는 시트가 아니라 그 스냅샷의 파일이기 때문이다.
    _PartsFrom(snap, useLang := "") {
        useLang := SnapshotRestore._LangOf(useLang)
        parts := { Levels: [], Menus: [], Groups: [], Bodies: [] }
        menuHeaders := []
        jobs := [[ApprovalLevel, "Levels"], [MenuRow, "Menus"]
            , [RecipientEntry, "Groups"], [BodyTemplate, "Bodies"]]
        for job in jobs {
            cls := job[1]
            path := snap . "\" . cls.TableName
            table := ""
            try {
                table := this._csv.ReadTable(path)
            } catch as err {
                return { Ok: false, Problem: useLang.Tr("wb.snapTableUnreadable", cls.TableName, useLang.ErrText(err)) }
            }
            table.Path := cls.TableName
            if (cls = MenuRow)
                menuHeaders := table.Headers
            res := RowMapper.HydrateAll(cls, table, useLang)
            if (res.Errors.Length > 0) {
                text := useLang.Tr("wb.snapTableErrors", cls.TableName)
                for msg in res.Errors
                    text .= "`n  - " . msg
                return { Ok: false, Problem: text }
            }
            parts.%job[2]% := res.Rows
        }
        ; ★ 옛 판이 뜬 백업은 옛 모양 메뉴 표다 - 지금 설정과 같은 길로 주소를 옮겨 읽는다.
        mig := RecipientMigration.Normalize(parts, menuHeaders, useLang)
        if !mig.Ok
            return { Ok: false, Problem: useLang.Tr("wb.snapTableErrors", MenuRow.TableName) . "`n  - " . mig.Problem }
        return { Ok: true, Parts: mig.Parts }
    }

    ; 스냅샷의 본문 파일을 모아 지금 것과 대조한다.
    ;
    ; ★ 스냅샷에 **있는 것만** 본다. 지금 폴더에만 있는 파일은 `Kept` 로 적고
    ;   **건드리지 않는다** - 아직 표가 참조하지 않는 새 본문일 수 있다.
    _HtmlPlan(base, snap) {
        changed := []
        added := []
        same := []
        files := []

        ; ★★ 스냅샷에 **실제로 담긴 것 전부**를 되돌린다 (표 네 장 빼고).
        ;
        ;    전에는 `bodies\` 아래와 **뿌리의 *.htm\*** 두 갈래만 훑었다. 그런데
        ;    `CopyLiveSet` 은 `bodies\` 밖의 본문도 뜬다 - 옛 `bodies.csv` 의 File
        ;    열이 설정 폴더 기준이어서 `templates\emailBody01.html` 같은 이름이 아직
        ;    남아 있기 때문이다. 그런 한 벌은 **되돌려도 그 본문이 빠졌다.**
        ;    검토에서 짚은 자리다.
        ;
        ;    패턴 두 개를 맞춰 적는 대신 "담긴 것을 그대로" 로 바꾼다. 뜨는 쪽이
        ;    무엇을 담는지 바뀌어도 되돌리는 쪽이 따라온다.
        skip := Map()
        skip.CaseSense := "Off"
        for name in AppPaths.NewTables
            skip[name] := true

        loop files snap . "\*.*", "FR" {
            rel := SubStr(A_LoopFileFullPath, StrLen(snap) + 2)
            if skip.Has(rel)                    ; 표 네 장은 위에서 따로 담았다
                continue
            live := base . "\" . rel
            files.Push(rel)
            if (FileExist(live) = "")
                added.Push(rel)
            else if !this._SameFile(A_LoopFileFullPath, live)
                changed.Push(rel)
            else
                same.Push(rel)
        }

        ; 지금 폴더에만 있는 것 - 손대지 않는다는 것을 사람에게 보여 주기 위해 센다
        kept := []
        liveBodies := base . "\" . SnapshotRestore.BodiesFolder
        if DirExist(liveBodies) {
            have := Map()
            for rel in files
                have[BodyTemplate.PathKey(rel)] := true
            loop files liveBodies . "\*.*", "FR" {
                rel := SnapshotRestore.BodiesFolder . "\"
                    . SubStr(A_LoopFileFullPath, StrLen(liveBodies) + 2)
                if !have.Has(BodyTemplate.PathKey(rel))
                    kept.Push(rel)
            }
        }

        return { Files: files, Changed: changed, Added: added, Same: same, Kept: kept }
    }

    ; ★★ 뿌리의 파일이 `bodies\` 의 같은 이름을 가리는 자리를 찾는다.
    ;
    ;    PathCandidates 가 뿌리를 먼저 보기 때문이다. 되돌려 놓아도 읽히지 않으므로
    ;    "복원했다" 가 거짓이 된다.
    _Shadowed(base, restoredFiles) {
        out := []
        prefix := SnapshotRestore.BodiesFolder . "\"
        for rel in restoredFiles {
            if (StrLen(rel) <= StrLen(prefix))
                continue
            if (StrCompare(SubStr(rel, 1, StrLen(prefix)), prefix, false) != 0)
                continue
            bare := SubStr(rel, StrLen(prefix) + 1)
            ; ★★ 하위 폴더도 가려진다. 전에 여기서 `continue` 로 건너뛰었다.
            ;
            ;    "하위 폴더까지 들어간 것은 뿌리에 같은 이름이 생길 수 없다" 고 적어
            ;    두었는데 **틀렸다.** file_name 이 `team\a.html` 이면 후보는
            ;    `UserSetting\team\a.html` 과 `UserSetting\bodies\team\a.html` 이고,
            ;    앞쪽이 먼저 읽힌다. 즉 뿌리에 `team\` 폴더가 있으면 그대로 가린다.
            ;    검토에서 잡았다.
            shadow := base . "\" . bare
            ; 폴더는 본문 파일이 아니다 (다른 읽는 쪽과 같이 보통 파일만 센다).
            if CsvStore.IsRegularFile(shadow)
                out.Push({ Shadow: bare, Restored: rel })
        }
        return out
    }

    ; 두 파일이 같은가. 없으면 다르다.
    ; ★ 지문으로 본다. 크기와 시각만 보면 같은 크기의 다른 글을 같다고 한다.
    _SameFile(a, b) {
        if (FileExist(a) = "" || FileExist(b) = "")
            return false
        try {
            return StrCompare(this._hasher.Sha256(a), this._hasher.Sha256(b), false) = 0
        }
        return false
    }

    ; 사람에게 보여 줄 요약. 무엇이 바뀌고 무엇을 **그대로 두는지** 둘 다 말한다.
    ; useLang: 화면 언어(Lang). 안 주면 한국어다.
    static Summary(plan, useLang := "") {
        if !IsObject(plan) || !plan.Ok
            return ""
        useLang := SnapshotRestore._LangOf(useLang)
        changedTables := 0
        for t in plan.Tables {
            if t.Changed
                changedTables += 1
        }
        text := useLang.Tr("wb.sumTables", changedTables)
        if (plan.Html.Changed.Length > 0 || plan.Html.Added.Length > 0) {
            text .= "`n" . useLang.Tr("wb.sumBodies", plan.Html.Changed.Length + plan.Html.Added.Length)
            if (plan.Html.Added.Length > 0)
                text .= " " . useLang.Tr("wb.sumBodiesAdded", plan.Html.Added.Length)
            text .= "."
        } else {
            text .= "`n" . useLang.Tr("wb.sumNoBodies")
        }
        if (plan.Html.Kept.Length > 0)
            text .= "`n`n" . useLang.Tr("wb.sumKept", plan.Html.Kept.Length)
        if (plan.HasProp("Recipients") && IsObject(plan.Recipients) && plan.Recipients.Lines.Length > 0) {
            text .= "`n"
            for line in plan.Recipients.Lines
                text .= "`n" . line
        }
        if (plan.HasProp("FilesDiffer") && plan.FilesDiffer)
            text .= "`n`n" . useLang.Tr("wb.filesDiffer")
        if (plan.HasProp("FilesAhead") && plan.FilesAhead)
            text .= "`n`n" . useLang.Tr("wb.filesAhead")
        if (plan.HasProp("Retry") && plan.Retry)
            text .= "`n`n" . useLang.Tr("wb.retryStart")
        if plan.HasProp("Warnings") {
            for w in plan.Warnings
                text .= "`n★ " . w
        }
        if !plan.HasChanges
            text .= "`n`n" . useLang.Tr("wb.sumNoChange")
        return text
    }

    ; useLang 를 Lang 으로. 안 주거나 Lang 이 아니면 한국어.
    static _LangOf(useLang) {
        if (IsObject(useLang) && HasMethod(useLang, "Tr"))
            return useLang
        return Lang("ko")
    }
}
