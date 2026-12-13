#Requires AutoHotkey v2.0

; ==============================================================================
; src/app/SettingsSnapshots.ahk  (L2 응용)
; 자동 스냅샷 - 덮어쓰기 **직전에, 디스크에 있는 것을** 한 벌로 남긴다
;
; 화면(창 · 질문 · 알림)을 모른다. 결과는 { Ok, Dir, Reason } 로 돌려준다. 설정 창이 이것을 받아
; 사람에게 말한다 (SettingsWindow 는 보여주고 누르는 것뿐이다).
;
; ★ .bak1~5 를 대신한다. 묻지 않는다 - 묻는 경고는 급할 때 눌러서 지나가게
;   되고, 그물은 바로 그때 가장 필요하다.
;
; ★★ 1.1.6 에서 두 가지를 바로잡았다. 둘 다 검수에서 지적받은 것이고, 둘 다
;    "그물이 있다고 말하면서 없었다" 는 같은 종류의 잘못이다.
;
;    1. **평소 [저장] 에는 스냅샷이 없었다.** _DoSave 는 완료 메시지에서
;       "직전 설정은 presets\_snapshots 에 한 벌 남겼습니다" 라고 말했지만
;       (없어진) 저장 길에는 스냅샷이 한 줄도 없었다. 프리셋을 불러올
;       때만 떴다. 즉 가장 흔한 덮어쓰기에 그물이 없었다
;
;    2. **화면을 떴다.** 작업 사본(= 화면 내용)을 써 냈으므로, 방금 잘못
;       고친 것이 스냅샷에도 들어갔다. 되돌리려고 여는 폴더에 틀린 것이 들어
;       있으면 그물이 아니라 함정이다
;
;    그래서 자리를 옮겼다: **디스크를 덮어쓰는 길 하나하나의 바로 앞**에서
;    **디스크에 있는 파일을 그대로 복사한다** (Repository.CopyLiveSet).
;    쓰는 곳이 표 발행(SettingsChanges.Publish) · 본문 쓰기(SettingsChanges.WriteBody) 둘이고,
;    둘 다 Live 하나를 지나간다.
;
; 되돌리기는 presets\_snapshots\<날짜시각>\ 의 파일을 설정 폴더로 복사하면
; 끝이다. 파일 이름이 같아서 이름을 바꿀 일이 없다. 그 방법은 그 폴더의
; README.txt 에 적혀 있다 - 정작 필요한 날에는 설명을 찾을 여유가 없다.
; ==============================================================================

class SettingsSnapshots {
    ; 남겨 둘 벌 수. 넘치면 오래된 것부터 휴지통으로 보낸다.
    static Keep := 10

    ; repo    : Repository (CopyLiveSet 을 가진 것)
    ; dataDir : 설정 폴더
    ; useLang : 화면 언어(Lang). 안 주면 한국어다 - Reason 글이 이 언어로 나온다.
    __New(repo, dataDir, useLang := "") {
        this._repo := repo
        this._dataDir := dataDir
        this._lang := IsObject(useLang) ? useLang : Lang("ko")
    }

    ; 디스크에 있는 지금 설정을 한 벌 남긴다.
    ; 돌려주는 것: { Ok: true/false, Dir: "폴더", Reason: "못 뜬 이유" }
    ;
    ; mustInclude: "이 파일을 지금 덮어쓸 참이다" 라고 알려 주는 설정 폴더 안의 경로
    ;   (하나 또는 여럿. **절대 경로든 설정 폴더 기준 상대 경로든** 받는다).
    ;   표에 적혀 있든 없든 반드시 뜬다.
    ; exclude: 뜬 한 벌에서 **빼야 하는** 파일 (절대 경로 배열). 이번 일이 방금 만든 빈 본문 파일이
    ;   그렇다 - 백업에 빈 파일이 들어 있으면, 나중에 그 백업으로 되돌릴 때 그 사이 사용자가 채운
    ;   본문을 빈 파일로 덮어쓴다.
    ;
    ; ★ 실패를 숨기지 않는다. 전에는 "" 를 돌려주고 "이어지는 저장도 같은 이유로
    ;   실패할 것이다" 라고 적어 두었는데, 그 추측이 틀렸다. _snapshots 폴더만
    ;   막혀 있고 설정 폴더는 멀쩡한 경우가 있다 - 그러면 그물 없이 조용히 덮어쓴다.
    ;
    ; ★★ **온전한 한 벌만 Ok 다.** 한 장이라도 못 떴으면(표가 빠졌든 본문 복사가
    ;    막혔든) false 다. 전에는 "하나라도 복사했으면 Ok" 였고, 그러면 표는 떴는데
    ;    본문이 빠진 벌을 들고 "남겼습니다" 라고 말했다. 되돌리는 날에야 본문이
    ;    없는 것을 알게 된다. 그런 벌은 **치우기(Prune)도 하지 않는다** - 온전한
    ;    옛 벌을 밀어내서는 안 된다.
    ;
    ; ★★ **exclude 의 파일을 빼지 못했으면 Ok 가 아니다.** 전에는 빼다 난 오류(다른 프로그램이
    ;    쥐고 있는 파일 등)를 삼키고 Ok 로 돌려줬다 - 빈 파일이 든 벌을 온전한 그물이라고 말했다.
    ;    빼기까지 끝난 **뒤에야** 치운다.
    Live(mustInclude := "", exclude := "") {
        ui := this._lang
        if (!IsObject(this._repo) || this._dataDir = "")
            return { Ok: false, Dir: "", Reason: ui.Tr("settings.noDataDir") }
        if !HasMethod(this._repo, "CopyLiveSet")
            return { Ok: false, Dir: "", Reason: ui.Tr("settings.snapNoWriter") }
        dir := this.FreeDir()
        if (dir = "")
            return { Ok: false, Dir: "", Reason: ui.Tr("settings.snapNoName") }
        res := ""
        try {
            res := this._repo.CopyLiveSet(dir, this._Absolute(mustInclude), ui)
        } catch as err {
            return this._Failed(dir, ui.ErrText(err))
        }
        if !IsObject(res)
            return this._Failed(dir, ui.Tr("settings.snapUnknown"))
        if (res.Copied.Length = 0) {
            why := (res.Incomplete.Length > 0)
                ? res.Incomplete[1]
                : ui.Tr("settings.snapNothing")
            return this._Failed(dir, why)
        }
        if (res.Incomplete.Length > 0) {
            ; 일부만 떴다. 쌓인 온전한 벌을 밀어내지 않도록 치우지 않는다.
            why := res.Incomplete[1]
            if (res.Incomplete.Length > 1)
                why .= ui.Tr("settings.snapMore", res.Incomplete.Length - 1)
            return this._Failed(dir, ui.Tr("settings.snapIncomplete", why))
        }
        stuck := this._Leave(dir, exclude)
        if (stuck != "")
            return this._Failed(dir, ui.Tr("settings.snapExcludeFailed", stuck))
        this.Prune()
        return { Ok: true, Dir: dir, Reason: "" }
    }

    ; 아직 쓰이지 않은 스냅샷 폴더 경로. 못 찾으면 "".
    ;
    ; ★ 같은 초에 두 번 뜰 수 있다. [저장] 과 [HTML 직접 수정] 이 연달아 일어나면
    ;   AppPaths.NewSnapshotStamp() 는 같은 이름을 준다. 그 자리에 그대로 쓰면
    ;   **먼저 뜬 한 벌이 사라진다** - 그물이 그물을 지운다.
    FreeDir() {
        stamp := AppPaths.NewSnapshotStamp()
        base := AppPaths.SnapshotDir(this._dataDir, stamp)
        if (base = "")
            return ""
        if !DirExist(base)
            return base
        i := 2
        while (i <= 99) {
            cand := AppPaths.SnapshotDir(this._dataDir, stamp . "-" . i)
            if !DirExist(cand)
                return cand
            i += 1
        }
        return ""
    }

    ; 오래된 벌을 휴지통으로 보낸다.
    ; ★ 바로 지우지 않는다. 이것이 마지막 그물이므로, 그물을 치우는 일조차
    ;   되돌릴 수 있어야 한다.
    Prune() {
        this._SweepIncomplete()
        sets := AppPaths.SnapshotSets(this._dataDir)
        i := SettingsSnapshots.Keep + 1
        while (i <= sets.Length) {
            try FileRecycle(sets[i].Path)
            i += 1
        }
    }

    ; --------------------------------------------------------------------------
    ; 내부
    ; --------------------------------------------------------------------------

    ; ★★ 실패한 백업은 **되돌릴 후보로 남기지 않는다.** 온전하지 않은 한 벌(빈 본문이 들어 있거나 본문이
    ;    빠진 것)로 나중에 되돌리면 그 사이 채운 본문을 덮어쓸 수 있다.
    ;    순서: 1) 먼저 **이름을 바꾼다** (_incomplete-…) - 한 벌의 이름 모양이 아니므로 목록 · 보존 개수 ·
    ;    되돌리기가 이름만으로 건너뛴다. 2) 그다음 지운다 (잠긴 파일이 있으면 지워지지 않아도 이미 후보가 아니다).
    ;    3) 이름조차 못 바꿨을 때만 폴더 안에 표시 파일을 둔다 (표시 파일 하나를 지우는 재귀 삭제가 지우다 만
    ;    폴더가 도로 후보가 되는 일이 없도록, 이름을 바꾸는 쪽이 먼저다).
    _Failed(dir, reason) {
        final := dir
        parent := "", leaf := ""
        SplitPath(dir, &leaf, &parent)
        renamed := parent . "\" . AppPaths.IncompletePrefix . leaf
        if DirExist(renamed)
            renamed .= "-" . A_TickCount
        if this._Rename(dir, renamed)
            final := renamed
        if (final = dir || !DirExist(final))
            try FileAppend("x", dir . "\" . AppPaths.IncompleteFlag)
        this._Remove(final)
        return { Ok: false, Dir: "", Reason: reason }
    }

    ; 폴더를 지워 본다 (못 지워도 던지지 않는다 - 잠긴 파일이 있을 수 있다. 시험이 이 자리를 막아 "못 지움" 을 흉내 낸다).
    _Remove(dir) {
        try DirDelete(dir, true)
    }

    ; 폴더 이름 바꾸기. 못 하면 false (시험이 이 자리를 막아 표시 파일 쪽 길을 본다).
    _Rename(from, to) {
        try {
            DirMove(from, to, "R")
            return true
        }
        return false
    }

    ; 이전에 못 지운 실패한 백업 폴더(_incomplete-…)를 다시 지워 본다. 못 지워도 상관없다 (후보가 아니다).
    _SweepIncomplete() {
        root := AppPaths.SnapshotsDir(this._dataDir)
        if (root = "" || !DirExist(root))
            return
        ; ★ 우리가 붙인 이름(_incomplete- + 백업 시각 모양)만 지운다. 사람이 _incomplete-로 시작하는
        ;   이름의 폴더를 따로 두었다면 건드리지 않는다 - 지우면 휴지통에도 남지 않는다.
        loop files root . "\" . AppPaths.IncompletePrefix . "*", "D" {
            rest := SubStr(A_LoopFileName, StrLen(AppPaths.IncompletePrefix) + 1)
            if AppPaths.IsSnapshotName(rest)
                this._Remove(A_LoopFileFullPath)
        }
    }

    ; 뜬 한 벌에서 exclude 의 파일을 뺀다. 빼지 못한 것의 이름(쉼표로 이은 글)을 돌려준다 - 다 뺐으면 "".
    ; ★ 지운 뒤에 **정말 없어졌는지** 본다. 지우다 난 오류는 삼켜도 되지만 결과는 삼키지 않는다.
    _Leave(dir, exclude) {
        if !IsObject(exclude)
            return ""
        root := RTrim(this._dataDir, " `t\/")
        stuck := ""
        for p in exclude {
            ; 설정 폴더 안의 것만 상대 경로로 바꾼다 (밖이면 이 한 벌 안의 어느 파일도 아니다)
            if (StrCompare(SubStr(p, 1, StrLen(root) + 1), root . "\", false) != 0)
                continue
            rel := LTrim(SubStr(p, StrLen(root) + 1), "\/")
            if (rel = "")
                continue
            target := dir . "\" . rel
            if !CsvStore.IsRegularFile(target)
                continue
            try FileDelete(target)
            if (FileExist(target) != "")
                stuck .= (stuck = "" ? "" : ", ") . rel
        }
        return stuck
    }

    ; CopyLiveSet 의 mustInclude 는 설정 폴더 안의 **절대 경로**를 받는다. 되돌리기는 설정 폴더 기준
    ; **상대 경로**(SnapshotRestore.Plan 의 Files)를 넘기므로 여기서 절대 경로로 바꾼다.
    ; ★ 전에는 상대 경로가 그대로 넘어가 CopyLiveSet 이 조용히 버렸다 - 표가 참조하지 않고 bodies\ 도
    ;   아닌 본문(옛 배치의 templates\…)을 복원이 덮어써도 되돌릴 자리가 없었다.
    ; 표 네 장은 CopyLiveSet 이 늘 뜨므로 뺀다. 안전하지 않은 이름(.. · 드라이브)은 따라가지 않는다.
    _Absolute(paths) {
        if (paths is Array) {
            out := []
            for one in paths {
                full := this._AbsoluteOne(one)
                if (full != "")
                    out.Push(full)
            }
            return out
        }
        return this._AbsoluteOne(paths)
    }

    _AbsoluteOne(path) {
        p := String(path)                     ; 실제 파일의 이름이다 - 앞 공백도 이름의 일부라 빼지 않는다
        if (Trim(p) = "")
            return ""
        r := StrReplace(p, "/", "\")
        ; 이미 절대 경로 (드라이브 · UNC · 루트)
        if (SubStr(r, 2, 1) = ":" || SubStr(r, 1, 1) = "\")
            return p
        if !SettingsPublisher.IsSafeRelative(r)
            return ""
        for name in AppPaths.NewTables {
            if (StrCompare(r, name, false) = 0)
                return ""
        }
        return RTrim(this._dataDir, " `t\/") . "\" . r
    }
}
