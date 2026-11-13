#Requires AutoHotkey v2.0

; ==============================================================================
; app/SettingsPublisher.ahk - 네 표를 **함께** 갈아 끼우고, 끊기면 알아본다
;
; 계층: L2 응용. CsvStore · FileHasher(L0)를 쓴다. 화면을 모른다.
;
; ==============================================================================
; 왜 이 파일이 있는가
; ==============================================================================
;
; `Repository._WriteTables` 는 **파일 하나씩** 원자적으로 교체한다. 네 장 전체가
; 원자적인 것은 아니다 - 그 함수의 주석이 직접 그렇게 적고 있다. 세 번째에서
; 막히면 새 것 둘 + 옛 것 둘이 남는다.
;
; 지금까지는 그래도 됐다. 앱에 편집 화면이 있어서 사람이 고칠 수 있었다.
; 통합문서로 넘어가면 그 도구가 없어지므로, **끊긴 상태를 앱이 알아보고 스스로
; 끝내거나 멈춰 세워야** 한다.
;
; ★★ 가장 무서운 길은 "파일이 사라지는 것" 이 아니다. **섞이는 것**이다.
;
;    1. 지금 설정 A 에서 `APPROVER` 가 alice 다
;    2. 통합문서 B 가 그걸 bob 으로 바꾸고, 그 그룹을 쓰는 메뉴를 하나 더한다
;    3. 네 장을 스테이징에 쓰고, 스냅샷 S 가 A 를 보존한다
;    4. menuLevel · menus 를 갈아 끼운다
;    5. emailGroup 을 갈기 **전에** 프로세스가 죽는다
;    6. 다시 켜면 **파일 이름 네 개가 다 있다.** AppPaths 는 정상 폴더로 본다
;    7. 검증도 통과한다 - `APPROVER` 가 **있기** 때문이다 (주소만 옛것이다)
;    8. 새 메뉴가 bob 이 아니라 **alice** 로 간다. 조용히
;
;    빠진 파일만 찾아서는 이것을 탐지할 수 없다. 그래서 **의도 기록**을 남긴다.
;
; ==============================================================================
; 설계
; ==============================================================================
;
;   UserSetting\
;     .ot-state\
;       pending.tsv            하던 일. 있으면 **끝나지 않은 것**이다
;       applied.tsv            마지막으로 성공한 적용 기록
;       staging\<작업id>\      검증까지 끝난 네 장
;
; 순서가 전부다.
;
;   1. 스테이징에 네 장을 쓰고 해시를 구한다        (아직 디스크의 설정은 그대로)
;   2. 지금 디스크의 네 장을 스냅샷으로 뜬다        (아직 그대로)
;   3. pending.tsv 를 **원자적으로** 발행한다       ← 여기서부터 되돌릴 일이 생긴다
;   4. 네 장을 하나씩 옮긴다
;   5. 옮긴 것들의 해시가 의도와 같은지 확인한다
;   6. applied.tsv 를 발행한다
;   7. pending.tsv 를 지운다 (마지막)
;
; ★ 3번보다 앞에서 죽으면 **설정은 손대지 않은 상태**다. 스테이징만 남는다.
; ★ 3~7 사이에서 죽으면 pending.tsv 가 남아 다음 시작 때 걸린다.
; ★ pending.tsv 를 **읽을 수 없는** 것은 "할 일 없음" 이 아니다. 막아 세운다.
;
; ★★ **자동 롤백은 하지 않는다.** 복구는 **앞으로** 간다 - 스테이징의 네 장은 이미
;    검증됐고 사람이 승인한 것이다. 뒤로 돌리면 그 승인을 버리는 것이다.
;    스테이징이 깨져 있을 때만 멈춰 서서 어느 스냅샷을 되돌리라고 말한다.
;    (롤백도 실패할 수 있고, 실패한 롤백은 아무도 수습할 수 없다)
;
; ★ 경로는 **설정 폴더 기준 상대 경로**로 적는다. 포터블 설치는 폴더가 통째로
;   옮겨 다니므로 절대 경로를 적으면 이사 한 번에 전부 거짓이 된다.
;
; ★ 기록은 tsv 다. JSON 을 손으로 쓰면 따옴표 escape 에서 틀리고, 이 저장소에는
;   JSON 을 **쓰는** 코드가 없다 (ReleaseJson 은 읽기만 한다). CsvStore 는 임시
;   파일에 쓰고 ReplaceFileW 로 교체하는 길을 이미 갖고 있고 시험도 49개 있다.
; ==============================================================================

class SettingsPublisher {
    static StateFolderName := ".ot-state"
    static PendingName := "pending.tsv"
    static AppliedName := "applied.tsv"
    static StagingFolderName := "staging"
    static RecordVersion := "1"

    ; 기록의 모양. key/value 두 열이면 뒤에 항목이 늘어도 옛 기록을 계속 읽는다.
    static RecordHeaders := ["key", "value"]

    __New(opts := "") {
        this._csv := (IsObject(opts) && opts.HasProp("Csv")) ? opts.Csv : CsvStore
        this._hasher := (IsObject(opts) && opts.HasProp("Hasher")) ? opts.Hasher : FileHasher
        this._version := (IsObject(opts) && opts.HasProp("AppVersion"))
            ? String(opts.AppVersion) : ""
    }

    ; ------------------------------------------------------------------------------
    ; 자리
    ; ------------------------------------------------------------------------------
    static StateDirFor(dataDir) {
        base := RTrim(String(dataDir), " `t\/")
        return (base = "") ? "" : base . "\" . SettingsPublisher.StateFolderName
    }
    static PendingPathFor(dataDir) {
        d := SettingsPublisher.StateDirFor(dataDir)
        return (d = "") ? "" : d . "\" . SettingsPublisher.PendingName
    }
    static AppliedPathFor(dataDir) {
        d := SettingsPublisher.StateDirFor(dataDir)
        return (d = "") ? "" : d . "\" . SettingsPublisher.AppliedName
    }
    static StagingRootFor(dataDir) {
        d := SettingsPublisher.StateDirFor(dataDir)
        return (d = "") ? "" : d . "\" . SettingsPublisher.StagingFolderName
    }
    static StagingDirFor(dataDir, operationId) {
        r := SettingsPublisher.StagingRootFor(dataDir)
        return (r = "" || Trim(String(operationId)) = "")
            ? "" : r . "\" . Trim(String(operationId))
    }

    ; ★ 초까지만 넣으면 겹친다 (스냅샷 이름이 그래서 겹쳤다 - AppPaths 주석 참고).
    ;   임의 꼬리를 붙인다.
    ; 설정 폴더 **안**을 가리키는 상대 경로인가.
    ; ★ `..` 과 드라이브 문자와 UNC 를 막는다. 기록이 망가졌거나 남이 손댄 경우
    ;   들여놓기가 폴더 밖 파일을 덮어쓰는 것을 막는 마지막 관문이다.
    static IsSafeRelative(name) {
        p := Trim(StrReplace(String(name), "/", "\"), " `t")
        if (p = "")
            return false
        if (SubStr(p, 2, 1) = ":" || SubStr(p, 1, 2) = "\\" || SubStr(p, 1, 1) = "\")
            return false
        for part in StrSplit(p, "\") {
            if (Trim(part) = ".." )
                return false
        }
        return true
    }

    ; 그 파일의 상위 폴더를 보장한다. 이름에 하위 폴더가 섞인 경우에 쓴다.
    static _EnsureParent(path) {
        dir := ""
        SplitPath(String(path), , &dir)
        if (dir != "" && !DirExist(dir))
            DirCreate(dir)
    }

    ; 한 프로세스 안에서 몇 번째 작업인가. 아래 주석이 왜 필요한지 말한다.
    static _opSeq := 0

    ; ★★ 초까지만 넣으면 겹친다 (스냅샷 이름이 실제로 그래서 겹쳤다 - AppPaths 주석).
    ;
    ;    처음에 16비트 난수 꼬리만 붙였는데 **시험이 실제로 겹치는 것을 잡았다.**
    ;    같은 초에 50번 뽑으면 생일 문제로 약 1.8% 확률로 겹친다. 겹치면 두 작업이
    ;    **같은 준비 폴더**를 쓰게 되고, 그건 한쪽의 표가 다른 쪽 것으로 바뀌는 길이다.
    ;    난수에 기대서는 안 되는 자리였다.
    ;
    ;    그래서 **프로세스 안에서는 세어서** 못 겹치게 하고(실제로 겹칠 수 있는 경우는
    ;    거의 전부 한 앱 안이다), 프로세스끼리는 32비트 난수로 가린다.
    static NewOperationId() {
        SettingsPublisher._opSeq += 1
        return FormatTime(A_NowUTC, "yyyyMMdd-HHmmss")
            . "-" . Format("{:04x}", Mod(SettingsPublisher._opSeq, 65536))
            . Format("{:04x}{:04x}", Random(0, 65535), Random(0, 65535))
    }

    ; 설정 폴더 기준 상대 경로로. 폴더 밖이면 그대로 둔다 (그런 일은 없어야 하지만
    ; 조용히 틀린 경로를 적는 것보다 낫다).
    static Relative(dataDir, path) {
        base := RTrim(String(dataDir), " `t\/")
        p := String(path)
        if (base = "" || p = "")
            return p
        if (StrLen(p) > StrLen(base) && StrCompare(SubStr(p, 1, StrLen(base)), base, false) = 0)
            return LTrim(SubStr(p, StrLen(base) + 1), "\/")
        return p
    }
    static Absolute(dataDir, rel) {
        base := RTrim(String(dataDir), " `t\/")
        r := String(rel)
        if (r = "")
            return ""
        ; 이미 절대 경로면 그대로
        if (SubStr(r, 2, 1) = ":" || SubStr(r, 1, 2) = "\\")
            return r
        return (base = "") ? r : base . "\" . r
    }

    ; ------------------------------------------------------------------------------
    ; 기록 읽기 / 쓰기
    ; ------------------------------------------------------------------------------

    ; Map(key -> value) 를 tsv 로 **원자적으로** 쓴다.
    _WriteRecord(path, rec) {
        rows := []
        for key, value in rec {
            m := Map()
            m.CaseSense := "Off"
            m["key"] := String(key)
            m["value"] := String(value)
            rows.Push(m)
        }
        this._csv.WriteTable(path, SettingsPublisher.RecordHeaders, rows)
    }

    ; 없으면 "", 읽을 수 없으면 **던진다** (조용히 "없음" 으로 읽으면 안 된다).
    _ReadRecord(path) {
        if (FileExist(path) = "")
            return ""
        table := this._csv.ReadTable(path)
        out := Map()
        out.CaseSense := "Off"
        for row in table.Rows {
            k := row.Has("key") ? Trim(String(row["key"])) : ""
            if (k = "")
                continue
            out[k] := row.Has("value") ? String(row["value"]) : ""
        }
        if (out.Count = 0)
            throw Error("기록이 비어 있습니다: " . path)
        return out
    }

    ReadPending(dataDir) {
        return this._ReadRecord(SettingsPublisher.PendingPathFor(dataDir))
    }
    ReadApplied(dataDir) {
        return this._ReadRecord(SettingsPublisher.AppliedPathFor(dataDir))
    }

    ; ------------------------------------------------------------------------------
    ; 발행
    ;
    ; tableNames : 갈아 끼울 네 장의 파일 이름
    ; stage      : (stagingDir) => 그 폴더에 네 장을 쓴다. 던지면 발행을 멈춘다
    ; snapshot   : () => { Ok, Dir }  디스크의 지금 네 장을 뜬다
    ; source     : Map(key -> value). 무엇에서 왔는지 (통합문서 지문 등)
    ; ------------------------------------------------------------------------------
    Publish(dataDir, tableNames, stage, snapshot, source := "", operation := "workbook-import") {
        base := RTrim(String(dataDir), " `t\/")
        if (base = "" || !DirExist(base))
            return { Ok: false, Problem: "설정 폴더를 찾을 수 없습니다." }
        if !(tableNames is Array) || tableNames.Length = 0
            return { Ok: false, Problem: "갈아 끼울 표가 없습니다." }

        ; 이미 끝나지 않은 일이 있으면 새 일을 시작하지 않는다.
        try {
            if IsObject(this.ReadPending(base))
                return { Ok: false, Problem: SettingsPublisher.PendingMessage(base) }
        } catch as err {
            return { Ok: false, Problem: "하던 일의 기록을 읽을 수 없습니다."
                . "`n`n" . err.Message }
        }

        opId := SettingsPublisher.NewOperationId()
        stagingDir := SettingsPublisher.StagingDirFor(base, opId)

        ; --- 1. 스테이징 ----------------------------------------------------------
        try {
            if !DirExist(stagingDir)
                DirCreate(stagingDir)
            stage.Call(stagingDir)
        } catch as err {
            return { Ok: false, Problem: "새 설정을 준비하지 못했습니다. 설정은 그대로입니다."
                . "`n`n" . err.Message }
        }

        staged := Map()
        staged.CaseSense := "Off"
        for name in tableNames {
            p := stagingDir . "\" . name
            if (FileExist(p) = "") {
                return { Ok: false, Problem: "준비한 설정에 " . name . " 이 없습니다."
                    . " 설정은 그대로입니다." }
            }
            try {
                staged[name] := this._hasher.Sha256(p)
            } catch as err {
                return { Ok: false, Problem: name . " 의 지문을 구하지 못했습니다."
                    . " 설정은 그대로입니다.`n`n" . err.Message }
            }
        }

        ; --- 2. 스냅샷 ------------------------------------------------------------
        ; ★ 그물을 못 쳤으면 **시작하지 않는다.** 스냅샷으로 복구한다고 말하면서
        ;   스냅샷 없이 덮어쓰는 것이 가장 나쁘다.
        snapDir := ""
        try {
            snap := snapshot.Call()
            if (IsObject(snap) && snap.HasProp("Ok") && snap.Ok && snap.HasProp("Dir"))
                snapDir := snap.Dir
        } catch as err {
            return { Ok: false, Problem: "직전 설정을 남기지 못해 멈췄습니다."
                . " 설정은 그대로입니다.`n`n" . err.Message }
        }
        if (snapDir = "" || !DirExist(snapDir)) {
            return { Ok: false, Problem: "직전 설정을 남기지 못해 멈췄습니다."
                . " 되돌릴 자리가 없는 채로 덮어쓰지 않습니다. 설정은 그대로입니다." }
        }

        ; --- 3. pending 발행 ------------------------------------------------------
        rec := Map()
        rec.CaseSense := "Off"
        rec["recordVersion"] := SettingsPublisher.RecordVersion
        rec["operationId"] := opId
        rec["operation"] := String(operation)
        rec["createdAtUtc"] := FormatTime(A_NowUTC, "yyyy-MM-dd HH:mm:ss")
        rec["appVersion"] := this._version
        rec["stagingDir"] := SettingsPublisher.Relative(base, stagingDir)
        rec["snapshotDir"] := SettingsPublisher.Relative(base, snapDir)
        rec["tableCount"] := String(tableNames.Length)
        for i, name in tableNames {
            rec["table." . i . ".name"] := name
            rec["table." . i . ".sha256"] := staged[name]
        }
        if (source is Map) {
            for k, v in source
                rec["source." . k] := String(v)
        }
        try {
            this._WriteRecord(SettingsPublisher.PendingPathFor(base), rec)
        } catch as err {
            return { Ok: false, Problem: "하던 일을 적어 두지 못해 멈췄습니다."
                . " 설정은 그대로입니다.`n`n" . err.Message }
        }

        ; --- 4~7 ------------------------------------------------------------------
        return this._Install(base, rec)
    }

    ; 기록대로 옮기고, 확인하고, applied 를 발행하고, pending 을 지운다.
    ; ★ 발행과 복구가 **같은 함수**를 탄다. 길이 둘이면 어긋난다.
    _Install(base, rec) {
        stateDir := SettingsPublisher.StateDirFor(base)
        stagingDir := SettingsPublisher.Absolute(base, rec.Has("stagingDir") ? rec["stagingDir"] : "")
        snapDir := SettingsPublisher.Absolute(base, rec.Has("snapshotDir") ? rec["snapshotDir"] : "")
        count := rec.Has("tableCount") ? Integer(rec["tableCount"]) : 0
        if (count <= 0)
            return { Ok: false, Problem: this._Stuck(base, snapDir, "기록이 비어 있습니다.") }

        ; ★★ **첫 교체를 하기 전에 준비물을 전부 확인한다.**
        ;
        ;    전에는 "파일이 있나" 만 보고 옮기기 시작했고, 지문은 **옮긴 뒤에** 봤다.
        ;    그래서 준비물이 그 사이에 바뀌었으면(동기화 폴더, 손댄 경우) 바뀐 것을
        ;    **먼저 들여놓고 나서** 어긋난 것을 알아챘다. 그때는 이미 늦다.
        ;    검토에서 짚은 자리다.
        ;
        ;    지문이 기록에 **없는 것도 거절한다.** 전에는 없으면 확인을 건너뛰었는데,
        ;    그러면 기록이 망가졌을 때 확인 없이 들여놓는다.
        seen := Map()
        seen.CaseSense := "Off"
        i := 1
        while (i <= count) {
            name := rec.Has("table." . i . ".name") ? rec["table." . i . ".name"] : ""
            if (name = "") {
                return { Ok: false, Pending: true
                    , Problem: this._Stuck(base, snapDir, "기록에 이름 없는 표가 있습니다.") }
            }
            ; ★ 설정 폴더 밖을 가리키는 이름은 받지 않는다. 기록이 망가졌거나
            ;   남이 손댄 경우, 들여놓기가 폴더 밖 파일을 덮어쓸 수 있다.
            if !SettingsPublisher.IsSafeRelative(name) {
                return { Ok: false, Pending: true
                    , Problem: this._Stuck(base, snapDir
                        , "들여놓을 수 없는 이름입니다: " . name) }
            }
            if seen.Has(name) {
                return { Ok: false, Pending: true
                    , Problem: this._Stuck(base, snapDir
                        , "기록에 같은 이름이 두 번 있습니다: " . name) }
            }
            seen[name] := true

            src := stagingDir . "\" . name
            if (FileExist(src) = "") {
                return { Ok: false, Pending: true
                    , Problem: this._Stuck(base, snapDir
                        , "준비해 둔 " . name . " 가 없습니다.") }
            }

            want := rec.Has("table." . i . ".sha256") ? Trim(rec["table." . i . ".sha256"]) : ""
            if (want = "") {
                return { Ok: false, Pending: true
                    , Problem: this._Stuck(base, snapDir
                        , name . " 의 지문이 기록에 없습니다.") }
            }
            got := ""
            try got := this._hasher.Sha256(src)
            if (StrCompare(got, want, false) != 0) {
                return { Ok: false, Pending: true
                    , Problem: this._Stuck(base, snapDir
                        , "준비해 둔 " . name . " 가 그 사이에 바뀌었습니다."
                        . " 아직 아무것도 들여놓지 않았습니다.") }
            }
            i++
        }

        ; ★★ **복사한 뒤 이름만 바꾼다.** 스테이징에서 바로 옮기면 안 된다.
        ;
        ;    처음에 `FileMove(스테이징 -> 설정폴더)` 로 썼다가 시험에 걸렸다.
        ;    옮기면 **스테이징의 그 파일이 사라진다.** 그래서 두 장을 옮긴 뒤 죽으면
        ;    복구가 "준비해 둔 것이 없다" 며 멈춰 섰다 - 섞인 상태를 끝낼 수가
        ;    없었다. 복구가 여러 번 돌아도 같은 결과여야 한다.
        ;
        ;    그러면서도 교체 자체는 원자적이어야 한다 (반쯤 쓰인 표가 보이면 안 된다).
        ;    그래서 두 걸음으로 간다 - 같은 볼륨의 임시 자리로 **복사**하고(아무도
        ;    읽지 않는 파일이므로 중간에 죽어도 무해하다), 거기서 **이름만 바꾼다**
        ;    (같은 볼륨의 이름 바꾸기는 원자적이다). CsvStore.WriteTextAtomic 과
        ;    같은 생각이다.
        ;
        ;    ★ "지우고 옮기기" 는 절대 하지 않는다. 지운 직후에 죽으면 그 표가 없다.
        commitDir := stateDir . "\commit"
        moved := []
        i := 1
        while (i <= count) {
            name := rec["table." . i . ".name"]
            src := stagingDir . "\" . name
            tmp := commitDir . "\" . name
            dst := base . "\" . name
            try {
                ; ★ 이름에 하위 폴더가 섞일 수 있다 (`bodies\x.html`). 복원이 본문
                ;   파일까지 들여놓으므로, 임시 자리와 목적지 양쪽의 상위 폴더를
                ;   먼저 만든다.
                SettingsPublisher._EnsureParent(tmp)
                SettingsPublisher._EnsureParent(dst)
                FileCopy(src, tmp, true)
                FileMove(tmp, dst, true)
                moved.Push(name)
            } catch as err {
                return { Ok: false, Pending: true
                    , Problem: this._Stuck(base, snapDir
                        , name . " 을 들여놓지 못했습니다: " . err.Message) }
            }
            i++
        }

        ; --- 5. 확인 --------------------------------------------------------------
        i := 1
        while (i <= count) {
            name := rec["table." . i . ".name"]
            want := rec.Has("table." . i . ".sha256") ? rec["table." . i . ".sha256"] : ""
            got := ""
            try got := this._hasher.Sha256(base . "\" . name)
            if (want != "" && StrCompare(got, want, false) != 0) {
                return { Ok: false, Pending: true
                    , Problem: this._Stuck(base, snapDir
                        , name . " 이 준비한 것과 다릅니다.") }
            }
            i++
        }

        ; --- 6. applied 발행 ------------------------------------------------------
        applied := Map()
        applied.CaseSense := "Off"
        for k, v in rec {
            if (SubStr(k, 1, 8) = "staging" || k = "stagingDir")
                continue
            applied[k] := v
        }
        applied["appliedAtUtc"] := FormatTime(A_NowUTC, "yyyy-MM-dd HH:mm:ss")
        try {
            this._WriteRecord(SettingsPublisher.AppliedPathFor(base), applied)
        } catch as err {
            ; 표는 다 들어갔다. 기록만 못 썼으므로 pending 을 남겨 두면 다음 시작에
            ; 다시 마무리한다 (옮기기는 같은 내용이라 여러 번 해도 같다).
            return { Ok: false, Pending: true
                , Problem: this._Stuck(base, snapDir
                    , "적용 기록을 쓰지 못했습니다: " . err.Message) }
        }

        ; --- 7. pending 지우기 (마지막) -------------------------------------------
        ; ★★ 순서가 중요하다. pending 을 먼저 지우고, **정말 지워졌는지 확인한 뒤에만**
        ;    스테이징을 지운다.
        ;
        ;    전에는 둘 다 빈 try 였다. pending 삭제가 실패해도(다른 프로그램이 쥐고
        ;    있거나 권한 문제) 스테이징은 그대로 지워지고 성공을 보고했다. 그러면
        ;    다음 시작 때 **pending 은 있는데 준비물이 없어** 멈춰 서고, 사용자는
        ;    다 끝났다고 들은 일 때문에 막힌다. 검토에서 잡았다.
        pendingPath := SettingsPublisher.PendingPathFor(base)
        try FileDelete(pendingPath)
        if (FileExist(pendingPath) != "") {
            return { Ok: false, Pending: true
                , Problem: "설정은 다 들여놓았습니다. 그런데 하던 일의 기록을 지우지"
                    . " 못했습니다." . "`n`n" . "    " . pendingPath . "`n`n"
                    . "준비해 둔 파일은 그대로 두었습니다. 앱을 다시 켜면 같은 내용으로"
                    . " 한 번 더 마무리하고 기록을 지웁니다 (여러 번 해도 결과는"
                    . " 같습니다). 계속 안 되면 그 파일을 손으로 지워 주세요." }
        }
        try DirDelete(stagingDir, true)
        try DirDelete(commitDir, true)

        return { Ok: true, OperationId: rec.Has("operationId") ? rec["operationId"] : ""
            , SnapshotDir: snapDir, Written: moved }
    }

    ; ------------------------------------------------------------------------------
    ; 복구 - 시작할 때 **시드보다 먼저** 부른다
    ;
    ; { Ok: true }                         할 일이 없거나, 마무리했다
    ; { Ok: false, Problem: "..." }        멈춰 세워야 한다. 시드도 하지 않는다
    ; ------------------------------------------------------------------------------
    Recover(dataDir) {
        base := RTrim(String(dataDir), " `t\/")
        if (base = "" || !DirExist(base))
            return { Ok: true, Recovered: false }

        rec := ""
        try {
            rec := this.ReadPending(base)
        } catch as err {
            ; ★★ 읽을 수 없는 pending 은 "할 일 없음" 이 **아니다.**
            return { Ok: false, Recovered: false
                , Problem: "하던 일의 기록이 깨져 있습니다. 설정을 건드리지 않았습니다."
                    . "`n`n" . SettingsPublisher.PendingPathFor(base)
                    . "`n`n" . err.Message
                    . "`n`n" . "presets\_snapshots 에서 가장 최근 한 벌을 설정 폴더로"
                    . " 옮겨 되돌리신 뒤, 그 기록 파일을 지워 주세요." }
        }
        if !IsObject(rec)
            return { Ok: true, Recovered: false }

        ; ★ 앞으로 간다. 스테이징의 네 장은 이미 검증되고 승인된 것이다.
        res := this._Install(base, rec)
        if res.Ok
            return { Ok: true, Recovered: true, OperationId: res.OperationId
                , Written: res.Written }
        return { Ok: false, Recovered: false, Problem: res.Problem }
    }

    ; 하던 일이 남아 있는가 (읽을 수 없는 것도 "남아 있다" 로 본다).
    static HasPending(dataDir) {
        p := SettingsPublisher.PendingPathFor(dataDir)
        return (p != "" && FileExist(p) != "")
    }

    ; ------------------------------------------------------------------------------
    ; 사람에게 보여 줄 글
    ; ------------------------------------------------------------------------------
    static PendingMessage(dataDir) {
        return "앞서 하던 설정 적용이 끝나지 않았습니다." . "`n`n"
            . "앱을 다시 켜면 이어서 마무리합니다. 그 전에는 새로 적용하지 않습니다."
            . "`n`n" . SettingsPublisher.PendingPathFor(dataDir)
    }
    ; * _Install 안에서만 쓴다. 모든 멈춤에
    ;   **하던 일의 기록 자리**를 같이 달아 준다.
    _Stuck(base, snapshotDir, why) {
        return SettingsPublisher.StuckMessage(snapshotDir, why
            , SettingsPublisher.PendingPathFor(base))
    }


    ; ★ 멈춰 설 때는 **어느 스냅샷인지** 반드시 말한다. 그것이 유일한 되돌릴 자리다.
    ;
    ; ★★ 그리고 **하던 일의 기록이 아직 남아 있다는 것**도 말해야 한다.
    ;
    ;    전에는 "스냅샷의 파일을 설정 폴더로 옮기시면 돌아갑니다" 로 끝났다. 그대로
    ;    따르면 이렇게 된다 - 손으로 되돌린다 -> 앱을 다시 켠다 -> Recover 가
    ;    pending 을 보고 **준비해 둔 것을 다시 들여놓는다** -> 방금 되돌린 것이
    ;    도로 덮인다. 사용자는 되돌렸다고 믿고 있다.
    ;
    ;    그래서 두 길을 다 적는다. 이어서 마무리하는 길(다시 켜기)과 그만두는
    ;    길(되돌리고 **기록을 지우기**). 순서도 적는다 - 기록을 먼저 지우고 되돌리기
    ;    전에 죽으면, 섞인 표를 붙잡아 줄 것이 아무것도 없다.
    static StuckMessage(snapshotDir, why, pendingPath := "") {
        msg := "설정을 바꾸는 중에 멈췄습니다." . "`n`n" . "    " . String(why) . "`n`n"
            . "표 네 장이 섞여 있을 수 있으므로 **아무것도 더 건드리지 않았습니다.**"
            . " 자동으로 되돌리지도 않았습니다 - 되돌리다 실패하면 수습할 자리가"
            . " 없어지기 때문입니다." . "`n`n"
            . "**앱을 다시 켜면 하던 일을 이어서 마무리합니다.** 먼저 그렇게 해"
            . " 보십시오." . "`n`n" . "그만두고 직전 설정으로 돌아가시려면:" . "`n`n"
        if (Trim(String(snapshotDir)) != "") {
            msg .= "    1. 이 폴더의 파일을 설정 폴더로 옮기십시오." . "`n`n"
                . "    " . String(snapshotDir)
        } else {
            msg .= "    1. presets\_snapshots 에서 가장 최근 한 벌을 설정 폴더로"
                . " 옮기십시오."
        }
        msg .= "`n`n" . "    2. 그다음 이 파일을 지우십시오."
        if (Trim(String(pendingPath)) != "")
            msg .= "`n`n" . "    " . String(pendingPath)
        else
            msg .= "`n`n" . "    설정 폴더\" . SettingsPublisher.StateFolderName . "\"
                . SettingsPublisher.PendingName
        msg .= "`n`n" . "★ 2번을 하지 않으면, 다시 켤 때 앱이 하던 일을 이어서"
            . " **방금 되돌리신 것을 다시 덮습니다.** 1번보다 먼저 지우지도"
            . " 마십시오 - 그 사이에 멈추면 섞인 표를 붙잡아 줄 것이 없습니다."
        return msg
    }
}
