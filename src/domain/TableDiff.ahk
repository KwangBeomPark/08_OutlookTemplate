#Requires AutoHotkey v2.0

; ==============================================================================
; src/domain/TableDiff.ahk
; L1 순수 도메인: 두 설정을 비교해 **무엇이 달라졌는지** 사람 말로 적어 준다.
;
; 왜 이것이 필요한가
; ---------------------------------------------------------------------------
; 설정을 바깥에서 고치는 길이 두 개 생긴다.
;   1. 엑셀로 열어 고치고 저장한 뒤 다시 불러오기
;   2. 스냅샷 한 벌로 되돌리기
;
; 둘 다 "불러왔습니다" 만 말하면 위험하다. 엑셀은 시키지 않은 일을 한다
; (셀 서식, 자동 변환, 인코딩) 그리고 백업은 **언제 것인지** 로는 내용을 알 수 없다.
; 사용자가 받아들이기 전에 바뀌는 줄을 눈으로 보게 하는 것이 이 파일의 전부다.
;
; 계약 (ARCHITECTURE.md §2.1)
;   - #Include 하지 않는다. 파일 · GUI · OS 를 부르지 않는다
;   - 입력을 바꾸지 않는다. 읽고 새 목록을 만들어 돌려준다
;   - 행을 **키로 짝지어** 비교한다. 순서가 바뀐 것과 내용이 바뀐 것을 구별해야 한다
;
; 쓰는 쪽: src/ui/SettingsWindow.ahk (엑셀 다시 불러오기 · 백업 되돌리기)
; ==============================================================================

class TableDiff {
    ; 화면에 보여줄 열 이름. 영어 열 이름을 그대로 띄우면 비 IT 팀원이 읽지 못한다.
    ; (열 이름 -> StringsDomain 키. 글자는 표에 있다)
    static ColumnLabels := Map(
        "seq", "dom.colSeq",
        "level_name", "dom.colLevelName",
        "level1", "dom.colLevel1",
        "level2", "dom.colLevel2",
        "to_groups", "dom.colToGroups",
        "to_emails", "dom.colToEmails",
        "cc_groups", "dom.colCcGroups",
        "cc_emails", "dom.colCcEmails",
        "body_id", "dom.colBodyId",
        "action", "dom.colAction",
        "target", "dom.colTarget",
        "enabled", "dom.colEnabled",
        "note", "dom.colNote",
        "group_id", "dom.colGroupId",
        "email", "dom.colEmail",
        "person_name", "dom.colName",
        "body_name", "dom.colName",
        "file_name", "dom.colFileName",
        "description", "dom.colDescription"
    )

    static TableLabels := Map(
        "levels", "dom.tblLevels",
        "menus", "dom.tblMenus",
        "groups", "dom.tblGroups",
        "bodies", "dom.tblBodies"
    )

    ; 언어를 안 주면 한국어 (예전 부르는 곳 · 시험은 그대로 한국어를 받는다)
    static _L(useLang) {
        return IsObject(useLang) ? useLang : Lang("ko")
    }

    static ColumnLabel(col, useLang := "") {
        c := Trim(col)
        return TableDiff.ColumnLabels.Has(c) ? TableDiff._L(useLang).Tr(TableDiff.ColumnLabels[c]) : c
    }

    static TableLabel(name, useLang := "") {
        return TableDiff.TableLabels.Has(name) ? TableDiff._L(useLang).Tr(TableDiff.TableLabels[name]) : name
    }

    ; --------------------------------------------------------------------------
    ; 두 설정을 비교한다.
    ;   before / after: { Levels, Menus, Groups, Bodies }  (Repository.Parts 모양)
    ;
    ; 돌려주는 값:
    ;   { HasChanges, Added[], Removed[], Changed[], Moved, Summary, Lines[], Flags[] }
    ;     Added/Removed:  { Table, Key, Label }
    ;     Changed:        { Table, Key, Label, Fields: [{ Column, From, To }] }
    ;     Moved:          키는 같지만 순서가 달라진 표 이름 목록
    ;     Lines:          화면에 그대로 뿌릴 줄 목록
    ;     Flags:          "이건 실수로 보입니다" 수준의 경고 (빈 수신자, 깨진 이메일 등)
    ;     Recipients:     받는 사람이 달라지는 메뉴 (RecipientDiff). 그 줄들은 Lines 에도 들어간다
    ;   badBefore · badAfter: RecipientDiff 참고 (HTML 파일이 없거나 읽을 수 없는 본문)
    ; --------------------------------------------------------------------------
    static Compare(before, after, useLang := "", badBefore := "", badAfter := "", stoppedBefore := false) {
        ul := TableDiff._L(useLang)
        out := {
            HasChanges: false,
            Added: [], Removed: [], Changed: [], Moved: [],
            Summary: "", Lines: [], Flags: []
        }

        jobs := [
            { Name: "levels", Cls: ApprovalLevel, A: TableDiff._Rows(before, "Levels"), B: TableDiff._Rows(after, "Levels") },
            { Name: "menus", Cls: MenuRow, A: TableDiff._Rows(before, "Menus"), B: TableDiff._Rows(after, "Menus") },
            { Name: "groups", Cls: RecipientEntry, A: TableDiff._Rows(before, "Groups"), B: TableDiff._Rows(after, "Groups") },
            { Name: "bodies", Cls: BodyTemplate, A: TableDiff._Rows(before, "Bodies"), B: TableDiff._Rows(after, "Bodies") }
        ]

        for job in jobs
            TableDiff._CompareTable(job, out, ul)

        ; 표 차이와 따로, 사람 단위로 (그룹 이름 오타 · 모양은 맞는 틀린 주소는 검증이 못 잡는다).
        out.Recipients := TableDiff.RecipientDiff(before, after, ul, badBefore, badAfter, stoppedBefore)

        out.HasChanges := (out.Added.Length > 0 || out.Removed.Length > 0
            || out.Changed.Length > 0 || out.Moved.Length > 0)
        out.Summary := TableDiff._Summarize(out, ul)
        out.Flags := TableDiff._VisibleLines(out.Flags)      ; 확인 창이 이 목록을 따로 한 번 더 보인다
        out.Lines := TableDiff._BuildLines(out, ul)
        return out
    }

    ; 한 표를 비교한다.
    static _CompareTable(job, out, ul) {
        paired := TableDiff._PairRows(job.A, job.B, job.Name, job.Cls)
        keysA := paired.A
        keysB := paired.B

        ; 없어진 행 (앞에만 있다)
        for key, entA in keysA.Map {
            if !keysB.Map.Has(key) {
                out.Removed.Push({ Table: job.Name, Key: key,
                    Label: TableDiff._Describe(job.Name, entA.Row, ul) })
            }
        }

        ; 새로 생긴 행 (뒤에만 있다)
        for key, entB in keysB.Map {
            if !keysA.Map.Has(key) {
                out.Added.Push({ Table: job.Name, Key: key,
                    Label: TableDiff._Describe(job.Name, entB.Row, ul) })
                TableDiff._FlagRow(job.Name, entB.Row, out, ul)
            }
        }

        ; 양쪽에 있는 행: 칸별로 비교
        for key, entA in keysA.Map {
            if !keysB.Map.Has(key)
                continue
            entB := keysB.Map[key]
            fields := TableDiff._FieldDiff(entA.Row, entB.Row, job.Cls)
            if (fields.Length > 0) {
                out.Changed.Push({ Table: job.Name, Key: key,
                    Label: TableDiff._Describe(job.Name, entB.Row, ul), Fields: fields })
                TableDiff._FlagRow(job.Name, entB.Row, out, ul)
            }
        }

        ; 순서가 달라졌는가. 메뉴에서는 순서가 곧 화면 순서라 내용 변화만큼 중요하다.
        if paired.Moved
            out.Moved.Push(job.Name)
    }

    ; 행 하나의 칸별 차이. 추가 열(ExtraColumns)도 비교한다 — 손으로 넣은 메모가
    ; 엑셀에서 사라지는 것도 변화다.
    static _FieldDiff(rowA, rowB, cls) {
        mapA := RowMapper.Dehydrate(rowA, cls)
        mapB := RowMapper.Dehydrate(rowB, cls)

        cols := []
        seen := Map()
        seen.CaseSense := "Off"
        for field in cls.Schema {
            cols.Push(field.col)
            seen[field.col] := true
        }
        for col, _ in mapA {
            if !seen.Has(col) {
                seen[col] := true
                cols.Push(col)
            }
        }
        for col, _ in mapB {
            if !seen.Has(col) {
                seen[col] := true
                cols.Push(col)
            }
        }

        out := []
        for col in cols {
            va := Trim(mapA.Has(col) ? mapA[col] : "")
            vb := Trim(mapB.Has(col) ? mapB[col] : "")
            if (va == vb)
                continue
            out.Push({ Column: col, From: va, To: vb })
        }
        return out
    }

    ; --------------------------------------------------------------------------
    ; 행을 짝지을 키
    ;   levels  seq
    ;   menus   seq | level1 | level2
    ;   groups  group_id | email
    ;   bodies  body_id
    ;
    ; 같은 키가 여러 줄일 수 있다 (구분선, 꺼진 줄). 그때 어느 줄끼리 짝지을지와 "순서가 바뀌었나" 는
    ; **한 가지 기준**으로 정한다:
    ;   ★★ 칸(Part)마다, 같은 키끼리 **순서를 지키며** 가장 많이 짝짓는다 (최장 공통 부분열).
    ;      그 수가 같으면 내용이 똑같은 짝이 많은 쪽을 고른다.
    ;      양쪽에 다 있는 줄(키별 min(앞 수, 뒤 수))을 다 짝짓지 못하면 - 어떻게 짝지어도 어딘가
    ;      순서가 뒤집힌다 - 그것이 "순서 바뀜" 이다. 그때는 맞춰 본 짝을 버리고 **수정이 가장 적은
    ;      읽기**(내용이 같은 줄 먼저, 그다음 나온 순서)로 짝짓는다.
    ;   예: [A, S, S, B, C] → [A, B, S, C]  어느 S 를 지웠든 남은 S 는 B 뒤로 갔다 → 순서 바뀜
    ;       [A, S, B, S, C] → [A, B, S, C]  뒤 S 만 지운 것으로 읽힌다 → 삭제 1, 순서 그대로
    ;       [A, S1, B, S2, C] → [A, S2, B, S2, C]  앞 메모를 고친 것으로 읽힌다 → 수정 1
    ;       [A, S1, B, S2, C] → [A, S2, B, S1, C]  두 줄을 맞바꾼 것과 두 메모를 맞바꾼 것은
    ;           저장된 표가 같아 구별할 수 없다 → 순서를 지키는 읽기(수정 2)로 보인다
    ; ★★ 전에는 (1) "몇 번째" 로만, 다음에는 (2) 내용 먼저 짝짓고 개수가 맞는 짝만 순서를 봤다.
    ;    (2) 는 위 첫째 예의 이동을 놓치고, 셋째 예에 거짓 "순서 바뀜" 을 냈다 (솔 3라운드).
    ;
    ; 칸이 아주 크면(맞춰 볼 칸 수 > AlignCellLimit) 최장 공통 부분열을 건너뛴다. 키 차례가 양쪽 똑같으면
    ; 자리대로 짝짓고(맞춰 본 것과 같은 읽기), 아니면 수정이 가장 적은 읽기로 짝지은 뒤 그 짝의 순서로
    ; "순서 바뀜" 을 본다 - 이때는 순서 판단과 수정 · 이동의 나눔이 대략이다 (빠지는 변화는 없다).
    ; 키가 다 하나씩인 칸(가장 흔함)은 짝이 정해져 있어 맞춰 보기 없이 바로 본다.
    ;
    ; 돌려주는 값: { A: { Map, Order }, B: { Map, Order }, Moved }
    ;   Map: 키 -> { Row, Part }.  짝지은 줄은 양쪽이 같은 키다.
    ;   ★ 키가 여러 줄이면 뒤에 Chr(31) . 번호를 붙인다. 키 자체는 "|" 로 끝나므로(ModelUtil.KeyOf)
    ;   겹치지 않는다. (이 키는 짝짓기에만 쓰고 화면에는 나오지 않는다 - 화면은 Label 이다.)
    ; --------------------------------------------------------------------------
    static AlignCellLimit := 1000000

    static _PairRows(rowsA, rowsB, tableName, cls) {
        ; 메뉴 이름의 대표 글자 (양쪽이 함께 쓴다). 팝업이 한 항목으로 보는 이름은 같은 키가 된다 - _BaseKey.
        names := Catalog.MenuNameMap()
        infoA := TableDiff._RowInfo(rowsA, tableName, cls, names)
        infoB := TableDiff._RowInfo(rowsB, tableName, cls, names)

        ; 칸별 줄 번호 (나온 순서)
        partsA := TableDiff._ByPart(infoA)
        partsB := TableDiff._ByPart(infoB)
        allParts := Map()
        allParts.CaseSense := "Off"
        for p, _ in partsA
            allParts[p] := true
        for p, _ in partsB
            allParts[p] := true

        pairOfA := Map(), pairOfB := Map()      ; A 줄 번호 -> B 줄 번호, 그 반대
        moved := false
        for p, _ in allParts {
            a := partsA.Has(p) ? partsA[p] : []
            b := partsB.Has(p) ? partsB[p] : []
            if TableDiff._PairPart(a, b, infoA, infoB, pairOfA, pairOfB)
                moved := true
        }

        ; 키 붙이기. 양쪽 다 한 줄 이하인 키는 그대로, 아니면 번호를 붙인다.
        cntA := TableDiff._CountBase(infoA), cntB := TableDiff._CountBase(infoB)
        keyA := Map(), keyB := Map(), n := 0
        for i, inf in infoA {
            bk := inf.BaseKey
            if (cntA[bk] <= 1 && (!cntB.Has(bk) || cntB[bk] <= 1)) {
                keyA[i] := bk
                if pairOfA.Has(i)
                    keyB[pairOfA[i]] := bk
                continue
            }
            n++
            if pairOfA.Has(i) {
                keyA[i] := bk . Chr(31) . n
                keyB[pairOfA[i]] := keyA[i]
            } else {
                keyA[i] := bk . Chr(31) . "a" . n
            }
        }
        for j, inf in infoB {
            if keyB.Has(j)
                continue
            bk := inf.BaseKey
            if (cntB[bk] <= 1 && (!cntA.Has(bk) || cntA[bk] <= 1)) {
                keyB[j] := bk
                continue
            }
            n++
            keyB[j] := bk . Chr(31) . "b" . n
        }
        return {
            A: TableDiff._Keyed(rowsA, keyA, infoA),
            B: TableDiff._Keyed(rowsB, keyB, infoB),
            Moved: moved
        }
    }

    ; 한 칸의 줄을 짝짓고, 순서가 바뀌었는지 돌려준다.
    ;   ★★ 고르는 읽기: 순서가 그대로인 읽기가 있으면 그것(그 가운데 내용이 같은 짝이 많은 것),
    ;      어떻게 읽어도 옮겨졌으면 **수정이 가장 적은 읽기**(내용이 같은 줄 먼저, 그다음 나온 순서).
    ;      전에는 옮겨진 경우에도 맞춰 본 짝을 그대로 써서, 동점 짝 가운데 어느 것을 골랐느냐에 따라
    ;      수정 수가 달라졌다 (솔 4라운드: S1 S2 S3 A B → S3 S1 A S2 B 가 수정 3).
    static AlignFallbacks := 0          ; 맞춰 보기 한도를 넘은 횟수 (시험이 본다)

    static _PairPart(a, b, infoA, infoB, pairOfA, pairOfB) {
        ; 키가 다 하나씩이면 짝이 정해져 있다 (가장 흔함)
        if !(TableDiff._HasDupBase(a, infoA) || TableDiff._HasDupBase(b, infoB)) {
            TableDiff._PairLeftovers(a, b, infoA, infoB, pairOfA, pairOfB)
            return TableDiff._OutOfOrder(a, pairOfA)
        }
        aligned := TableDiff._Align(a, b, infoA, infoB)
        if (aligned = "") {
            ; 너무 크다. 키 차례가 양쪽 똑같으면 자리대로 짝짓는다 - 맞춰 보기를 했어도 같은 읽기다
            ; (솔 4라운드: S1, 999줄, S2 → S2, 999줄, S1 이 한도를 넘으면 "순서 바뀜" 이 되었다).
            ; 그 밖에는 수정이 가장 적은 읽기로 짝짓고 그 짝의 순서를 본다 (순서 판단만 대략).
            TableDiff.AlignFallbacks++
            if TableDiff._SameBaseOrder(a, b, infoA, infoB) {
                for k, i in a
                    pairOfA[i] := b[k], pairOfB[b[k]] := i
                return false
            }
            TableDiff._PairLeftovers(a, b, infoA, infoB, pairOfA, pairOfB)
            return TableDiff._OutOfOrder(a, pairOfA)
        }
        ; 순서를 지키며 다 짝지을 수 있나 - 맞춰 본 짝에 남은 줄을 붙여 본다
        tryA := Map(), tryB := Map()
        for pr in aligned
            tryA[pr[1]] := pr[2], tryB[pr[2]] := pr[1]
        if (TableDiff._PairLeftovers(a, b, infoA, infoB, tryA, tryB) = 0) {
            for i, j in tryA
                pairOfA[i] := j, pairOfB[j] := i
            return false
        }
        ; 순서를 지키며 다 짝짓지 못했다 = 어떻게 읽어도 옮겨졌다 → 수정이 가장 적은 읽기
        TableDiff._PairLeftovers(a, b, infoA, infoB, pairOfA, pairOfB)
        return true
    }

    ; a 순서로 본 짝의 B 줄 번호가 줄어드는 곳이 있으면 옮겨진 것이다.
    static _OutOfOrder(a, pairOfA) {
        last := 0
        for i in a {
            if !pairOfA.Has(i)
                continue
            if (pairOfA[i] < last)
                return true
            last := pairOfA[i]
        }
        return false
    }

    static _SameBaseOrder(a, b, infoA, infoB) {
        if (a.Length != b.Length)
            return false
        for k, i in a {
            if (infoA[i].BaseKey != infoB[b[k]].BaseKey)
                return false
        }
        return true
    }

    ; 같은 키끼리 순서를 지키며 가장 많이 짝짓는다 (같은 수면 내용이 같은 짝이 많은 쪽).
    ; 돌려주는 값: [[A 줄 번호, B 줄 번호], ...]  또는 너무 크면 "".
    static _Align(a, b, infoA, infoB) {
        pairs := []
        n := a.Length, m := b.Length
        ; 앞뒤의 똑같은 줄은 그대로 짝짓는다 (언제나 최선의 짝에 들어간다). 다시 읽기는 대개 여기서 끝난다.
        s := 1
        while (s <= n && s <= m && infoA[a[s]].Sig == infoB[b[s]].Sig) {
            pairs.Push([a[s], b[s]])
            s++
        }
        e1 := n, e2 := m
        while (e1 >= s && e2 >= s && infoA[a[e1]].Sig == infoB[b[e2]].Sig) {
            pairs.Push([a[e1], b[e2]])
            e1--, e2--
        }
        rows := e1 - s + 1, cols := e2 - s + 1
        if (rows <= 0 || cols <= 0)
            return pairs
        if (rows * cols > TableDiff.AlignCellLimit)
            return ""

        ba := [], sa := [], bb := [], sb := []
        Loop rows
            ba.Push(infoA[a[s + A_Index - 1]].BaseKey), sa.Push(infoA[a[s + A_Index - 1]].Sig)
        Loop cols
            bb.Push(infoB[b[s + A_Index - 1]].BaseKey), sb.Push(infoB[b[s + A_Index - 1]].Sig)
        big := Min(rows, cols) + 1           ; 짝 하나 > 내용 같은 짝 전부

        ; dp[i + 1][j + 1] = A 앞 i 줄과 B 앞 j 줄의 최선 점수
        dp := []
        first := []
        Loop cols + 1
            first.Push(0)
        dp.Push(first)
        Loop rows {
            i := A_Index
            prev := dp[i]
            cur := [0]
            bi := ba[i], si := sa[i]
            Loop cols {
                j := A_Index
                best := prev[j + 1]
                if (cur[j] > best)
                    best := cur[j]
                if (bi = bb[j]) {
                    v := prev[j] + big + (si == sb[j] ? 1 : 0)
                    if (v > best)
                        best := v
                }
                cur.Push(best)
            }
            dp.Push(cur)
        }
        ; 거꾸로 따라가며 짝을 꺼낸다
        i := rows, j := cols
        while (i > 0 && j > 0) {
            if (ba[i] = bb[j] && dp[i + 1][j + 1] = dp[i][j] + big + (sa[i] == sb[j] ? 1 : 0)) {
                pairs.Push([a[s + i - 1], b[s + j - 1]])
                i--, j--
            } else if (dp[i + 1][j + 1] = dp[i][j + 1]) {
                i--
            } else {
                j--
            }
        }
        return pairs
    }

    ; 아직 짝이 없는 줄을 같은 키끼리 짝짓는다: 내용이 같은 줄 먼저, 그다음 나온 순서. 짝지은 수를 돌려준다.
    static _PairLeftovers(a, b, infoA, infoB, pairOfA, pairOfB) {
        restB := Map()
        restB.CaseSense := "Off"
        for j in b {
            if pairOfB.Has(j)
                continue
            bk := infoB[j].BaseKey
            if !restB.Has(bk)
                restB[bk] := []
            restB[bk].Push(j)
        }
        if (restB.Count = 0)
            return 0
        restA := Map()
        restA.CaseSense := "Off"
        order := []
        for i in a {
            if pairOfA.Has(i)
                continue
            bk := infoA[i].BaseKey
            if !restB.Has(bk)
                continue
            if !restA.Has(bk)
                restA[bk] := [], order.Push(bk)
            restA[bk].Push(i)
        }
        made := 0
        for bk in order {
            la := restA[bk], lb := restB[bk]
            ; 1. 내용이 같은 줄
            ; 지문별 B 줄 목록과 다음에 꺼낼 자리. ★ 앞에서 지우지 않는다 - 같은 줄이 많으면
            ;   지울 때마다 배열을 당겨 줄 수의 제곱만큼 걸렸다 (솔 4라운드).
            bySig := Map()                  ; 대소문자를 가린다 (_FieldDiff 와 같게)
            for j in lb {
                sg := infoB[j].Sig
                if !bySig.Has(sg)
                    bySig[sg] := { List: [], Next: 1 }
                bySig[sg].List.Push(j)
            }
            for i in la {
                sg := infoA[i].Sig
                if !bySig.Has(sg)
                    continue
                q := bySig[sg]
                if (q.Next <= q.List.Length) {
                    j := q.List[q.Next]
                    q.Next++
                    pairOfA[i] := j, pairOfB[j] := i, made++
                }
            }
            ; 2. 남은 줄은 나온 순서대로
            k := 1
            for i in la {
                if pairOfA.Has(i)
                    continue
                while (k <= lb.Length && pairOfB.Has(lb[k]))
                    k++
                if (k > lb.Length)
                    break
                pairOfA[i] := lb[k], pairOfB[lb[k]] := i, made++
            }
        }
        return made
    }

    ; 줄마다 한 번만 계산한다: 키, 칸, 내용 지문.
    static _RowInfo(rows, tableName, cls, names) {
        out := []
        for row in rows
            out.Push({ BaseKey: TableDiff._BaseKey(tableName, row, names),
                Part: TableDiff._OrderPart(tableName, row),
                Sig: TableDiff._Signature(row, cls) })
        return out
    }

    ; 내용 지문: 두 줄의 _FieldDiff 가 비었다 <=> 지문이 같다 (== 로 비교).
    ;   칸 이름은 _FieldDiff 의 Map(CaseSense "Off")과 같이 **영문자만** 대소문자 없이,
    ;   값은 앞뒤 공백을 빼고, 빈 값은 칸이 없는 것과 같게.
    ;   ★ StrLower 는 쓰지 않는다 - "ä" 와 "Ä" 를 같게 만들지만 CaseSense "Off" 는 다르게 본다 (솔 4라운드).
    static _Signature(row, cls) {
        src := RowMapper.Dehydrate(row, cls)
        norm := Map()                       ; 칸 이름(A-Z 만 소문자로) -> 값. 이름 순으로 나온다
        for col, v in src {
            tv := Trim(v)
            if (tv != "")
                norm[RegExReplace(col, "[A-Z]+", "$L0")] := tv
        }
        parts := []
        for col, tv in norm
            parts.Push(col, tv)
        return ModelUtil.KeyOf(parts*)
    }

    static _ByPart(info) {
        out := Map()
        out.CaseSense := "Off"
        for i, inf in info {
            if !out.Has(inf.Part)
                out[inf.Part] := []
            out[inf.Part].Push(i)
        }
        return out
    }

    static _CountBase(info) {
        out := Map()
        out.CaseSense := "Off"
        for inf in info
            out[inf.BaseKey] := (out.Has(inf.BaseKey) ? out[inf.BaseKey] : 0) + 1
        return out
    }

    static _HasDupBase(idx, info) {
        seen := Map()
        seen.CaseSense := "Off"
        for i in idx {
            if seen.Has(info[i].BaseKey)
                return true
            seen[info[i].BaseKey] := true
        }
        return false
    }

    static _Keyed(rows, keys, info) {
        m := Map()
        m.CaseSense := "Off"
        order := []
        for i, row in rows {
            key := keys[i]
            m[key] := { Row: row, Part: info[i].Part }
            order.Push(key)
        }
        return { Map: m, Order: order }
    }

    ; ★ 키는 ModelUtil.KeyOf (칸마다 "길이:값|"). 전에는 "||" 로 이어서 (1단 "A||B", 2단 "C") 와
    ;   (1단 "A", 2단 "B||C") 가 같은 키가 되었다 - 그러면 서로 다른 두 줄이 "같은 줄의 첫째 · 둘째"
    ;   로 짝지어져 엉뚱한 줄이 바뀐 것으로 보인다. 키는 "|" 로 끝나므로 순번(Chr(31) . n)을 붙인
    ;   키가 진짜 키와 겹치지도 않는다.
    ; ★ 메뉴의 1단 · 2단 이름은 팝업과 같은 규칙(Catalog.MenuNameSense)으로 같다/다르다를 본다. 키에는 길이가
    ;   들어가 Straße 와 STRASSE 가 갈리므로, names 에서 먼저 나온 글자를 대표로 쓴다. 그래야 이름의 철자만
    ;   바꾼 줄이 받는 사람 변화(RecipientDiff)와 똑같이 "같은 줄의 칸 변경" 이 된다 (2묶음 솔 3라운드).
    static _BaseKey(tableName, row, names) {
        if (tableName = "levels")
            return ModelUtil.KeyOf("seq", String(row.Seq))
        if (tableName = "menus")
            return ModelUtil.KeyOf(String(row.Seq), TableDiff._CanonName(names, row.Level1), TableDiff._CanonName(names, row.Level2))
        if (tableName = "groups")
            return ModelUtil.KeyOf(Trim(row.GroupId), StrLower(Trim(row.Email)))
        return ModelUtil.KeyOf(Trim(row.BodyId))
    }

    static _CanonName(names, text) {
        t := Trim(text)
        if !names.Has(t)
            names[t] := t
        return names[t]
    }

    ; 순서를 따로 보는 칸. 메뉴는 누름 횟수, 나머지 표는 표 전체가 한 칸이다.
    ; ★ 메뉴 키에 들어간 seq 와 **같은 글자**를 쓴다 - 그래야 양쪽에 다 있는 키는 언제나 같은 칸이다.
    static _OrderPart(tableName, row) {
        return (tableName = "menus") ? String(row.Seq) : ""
    }

    ; --------------------------------------------------------------------------
    ; 사람이 읽는 줄
    ; --------------------------------------------------------------------------
    static _Describe(tableName, row, ul) {
        if (tableName = "levels")
            return ul.Tr("dom.descPress", String(row.Seq)) . " - " . row.Name
        if (tableName = "menus") {
            press := ul.Tr("dom.descPress", String(row.Seq))
            if (row.IsGroupSeparator)
                return press . " · ---- " . ul.Tr("dom.descSep") . " ----"
            if (row.IsItemSeparator)
                return press . " · " . row.Level1 . " > ---- " . ul.Tr("dom.descSep") . " ----"
            return press . " · " . row.Level1 . " > " . row.Level2
        }
        if (tableName = "groups") {
            who := Trim(row.PersonName)
            return Trim(row.GroupId) . " / " . Trim(row.Email)
                . ((who != "") ? " (" . who . ")" : "")
        }
        return Trim(row.BodyId) . (Trim(row.Name) != "" ? " - " . Trim(row.Name) : "")
    }

    static _Summarize(out, ul) {
        counts := Map()
        counts.CaseSense := "Off"
        for name in ["levels", "menus", "groups", "bodies"]
            counts[name] := { Add: 0, Del: 0, Mod: 0 }

        for e in out.Added
            counts[e.Table].Add++
        for e in out.Removed
            counts[e.Table].Del++
        for e in out.Changed
            counts[e.Table].Mod++

        parts := []
        for name in ["levels", "menus", "groups", "bodies"] {
            c := counts[name]
            if (c.Add = 0 && c.Del = 0 && c.Mod = 0)
                continue
            bits := []
            if (c.Add > 0)
                bits.Push(ul.Tr("dom.sumAdd", c.Add))
            if (c.Del > 0)
                bits.Push(ul.Tr("dom.sumDel", c.Del))
            if (c.Mod > 0)
                bits.Push(ul.Tr("dom.sumMod", c.Mod))
            txt := ""
            for b in bits
                txt .= (txt = "" ? "" : " · ") . b
            parts.Push(TableDiff.TableLabel(name, ul) . " " . txt)
        }

        for name in out.Moved
            parts.Push(ul.Tr("dom.sumMoved", TableDiff.TableLabel(name, ul)))

        if (parts.Length = 0)
            return ul.Tr("dom.sumNone")
        joined := ""
        for p in parts
            joined .= (joined = "" ? "" : "   |   ") . p
        return joined
    }

    static _BuildLines(out, ul) {
        lines := []
        if (out.Removed.Length > 0) {
            lines.Push(ul.Tr("dom.hdrRemoved"))
            for e in out.Removed
                lines.Push("  - " . TableDiff.TableLabel(e.Table, ul) . "  " . e.Label)
            lines.Push("")
        }
        if (out.Added.Length > 0) {
            lines.Push(ul.Tr("dom.hdrAdded"))
            for e in out.Added
                lines.Push("  + " . TableDiff.TableLabel(e.Table, ul) . "  " . e.Label)
            lines.Push("")
        }
        if (out.Changed.Length > 0) {
            lines.Push(ul.Tr("dom.hdrChanged"))
            for e in out.Changed {
                lines.Push("  ~ " . TableDiff.TableLabel(e.Table, ul) . "  " . e.Label)
                for f in e.Fields {
                    lines.Push("      " . TableDiff.ColumnLabel(f.Column, ul) . ": "
                        . TableDiff._Show(f.From, ul) . "  ->  " . TableDiff._Show(f.To, ul))
                }
            }
            lines.Push("")
        }
        if (out.Moved.Length > 0) {
            for name in out.Moved
                lines.Push(ul.Tr("dom.hdrMoved", TableDiff.TableLabel(name, ul)))
            lines.Push("  " . ul.Tr("dom.moveNote"))
            lines.Push("")
        }
        ; ★ 표시는 **한 번만** 한다. 받는 사람 변화(RecipientDiff)와 주의 목록(Flags)은 이미 표시한 줄이다 - 다시 걸면
        ;   [U+200B] 의 [ 가 [U+005B] 로 또 바뀐다 (2묶음 솔 27라운드). 여기서 만든 줄에만 건다.
        lines := TableDiff._VisibleLines(lines)
        for line in out.Recipients.Lines
            lines.Push(line)
        if (out.Flags.Length > 0) {
            lines.Push(ul.Tr("dom.hdrFlags"))
            for f in out.Flags
                lines.Push("  ! " . f)
            lines.Push("")
        }
        if (lines.Length = 0)
            lines.Push(ul.Tr("dom.sumNone"))
        return lines
    }

    ; 보이지 않는 글자를 표시한다. 그것만 다른 두 값이 똑같이 보이면 무엇이 바뀌는지 알 수 없다.
    ; ★ 값이 나오는 자리(줄 이름 · 칸 값 · 사람 목록 · 주의)가 여럿이므로 자리마다가 아니라 **다 만든 줄**에 건다.
    static _VisibleLines(lines) {
        out := []
        for line in lines
            out.Push(ModelUtil.ShowHidden(line))
        return out
    }

    static _Show(value, ul) {
        v := Trim(value)
        return (v = "") ? ul.Tr("dom.showEmpty") : v
    }

    ; --------------------------------------------------------------------------
    ; "이건 실수로 보입니다" — 검증이 막는 것과 별개로, 사람이 바로 알아볼 신호
    ;
    ; 검증(Catalog.Validate)은 저장을 막는다. 여기서 보는 것은 **막히지는 않지만
    ; 거의 틀림없이 의도가 아닌 것**이다. 엑셀이 조용히 하는 일이 주로 여기 걸린다.
    ; --------------------------------------------------------------------------
    static _FlagRow(tableName, row, out, ul) {
        if (tableName = "groups") {
            if (!row.IsValidEmail)
                out.Flags.Push(ul.Tr("dom.flagEmail", Trim(row.GroupId), Trim(row.Email)))
            if (RegExMatch(Trim(row.Email), "^['=+]"))
                out.Flags.Push(ul.Tr("dom.flagExcelPrefix", Trim(row.Email)))
            return
        }
        if (tableName = "menus") {
            if (row.IsSeparator)
                return
            ; 받는 사람 = 받는 사람 그룹 + 받는 사람 주소 (두 칸 다 본다)
            hasTo := (Trim(row.ToGroups) != "" || Trim(row.ToEmails) != "")
            if (row.IsEnabled && row.IsForward && !hasTo)
                out.Flags.Push(ul.Tr("dom.flagFwdNoTo", TableDiff._Describe("menus", row, ul)))
            ; 주소 칸도 그룹 표의 주소와 같이 본다 (엑셀이 앞에 붙인 기호)
            if row.IsForward {
                for t in ModelUtil.SplitTokens(row.ToEmails . ";" . row.CcEmails) {
                    if RegExMatch(t, "^['=+]")
                        out.Flags.Push(ul.Tr("dom.flagExcelPrefix", t))
                }
            }
            hasCc := (Trim(row.CcGroups) != "" || Trim(row.CcEmails) != "")
            if (!row.IsForward && (hasTo || hasCc))
                out.Flags.Push(ul.Tr("dom.flagNoFwdTo", TableDiff._Describe("menus", row, ul)))
            if (!ModelUtil.IsPositiveInteger(Trim(row.Seq)))
                out.Flags.Push(ul.Tr("dom.flagSeq", Trim(row.Seq)))
            return
        }
        if (tableName = "bodies") {
            if (!row.IsSafeRelativePath)
                out.Flags.Push(Trim(row.FileName) = ""
                    ? ul.Tr("dom.flagFileEmpty", Trim(row.BodyId))
                    : ul.Tr("dom.flagFileOutside", Trim(row.FileName)))
            return
        }
    }

    ; --------------------------------------------------------------------------
    ; 받는 사람이 달라지는 메뉴 (docs/design/menu-editor.md §3.4)
    ;
    ; 앞 · 뒤 설정 각각에서 **실행되는 전달 줄**마다 엔진과 같은 BuildComposeDraft 로 (전달 가능, To, Cc,
    ; 막는 항목)을 만들고 (누름 횟수, 1단, 2단) 키로 짝짓는다. 표 차이는 "칸 글자" 를 보이지만 이것은
    ; "누구에게 가는가" 를 보인다 - 그룹 표만 바뀌어도, 옛 통합문서가 주소를 빠뜨려도 여기 나온다.
    ;
    ; 돌려주는 것: { NowSends[], Changed[], Blocked[], Gone[], Lines[] }
    ;   NowSends : 이제 전달되는 줄 (전엔 막혔거나 없던 줄)       { Label, After }
    ;   Changed  : 둘 다 전달되는데 To · Cc 모음이 다른 줄       { Label, Before, After }
    ;   Blocked  : 이제 막히는 줄 (전엔 전달됐거나 새로 생긴 줄)  { Label, After }
    ;   Gone     : 뒤에는 없는 전달 줄 (지웠거나 이름 · 동작을 바꿈) { Label, Before }
    ; ★ 이름만 바꾼 줄은 Gone + NowSends 로 나온다 - 누구에게 가던 것이 누구에게 가는지 둘 다 보인다.
    ; --------------------------------------------------------------------------
    ; badBefore · badAfter: 앞 · 뒤에서 HTML 파일이 없거나 읽을 수 없는 본문 ({BodyId, Unreadable} 배열 -
    ;   CandidateCheck.BodyFileProblems). 그런 본문을 쓰는 줄은 전달이 안 된다 (BodyLoader 가 던진다). 읽어오기가
    ;   빈 파일을 만들거나 백업이 파일을 되돌리면 그 줄이 다시 전달된다 - 표만 봐서는 보이지 않는다
    ;   (2묶음 솔 4 · 6라운드).
    ; stoppedBefore: 앞 설정에 검증 오류가 있어 **전달 기능이 통째로 꺼져 있다** (CandidateCheck.EngineStopped). 그러면 앞에서는
    ;   어느 메뉴도 전달되지 않았다 - 백업이나 엑셀로 고치면 다시 전달되는 메뉴와 사람을 모두 보여야 한다 (11라운드).
    static RecipientDiff(before, after, useLang := "", badBefore := "", badAfter := "", stoppedBefore := false) {
        ul := TableDiff._L(useLang)
        out := { NowSends: [], Changed: [], Blocked: [], Gone: [], Lines: [], Stopped: stoppedBefore }
        a := "", b := ""
        try {
            a := TableDiff._SendMap(before, ul, badBefore)
            b := TableDiff._SendMap(after, ul, badAfter)
        } catch as err {
            out.Lines := TableDiff._VisibleLines([ul.Tr("dom.rdFailed", ul.ErrText(err)), ""])   ; 오류 글에도 표시를 한 번 건다 (2묶음 네온 28라운드)
            return out
        }
        if stoppedBefore {
            for na in a.Order {
                na.Sendable := false
                na.Blocked.InsertAt(1, ul.Tr("dom.rdStopped"))
            }
        }
        for nb in b.Order {
            na := TableDiff._SlotOf(a.Slots, nb)
            if !IsObject(na) {
                if nb.Sendable
                    out.NowSends.Push({ Label: nb.Label, After: nb })
                else
                    out.Blocked.Push({ Label: nb.Label, After: nb })
                continue
            }
            peopleChanged := !ModelUtil.SameSet(na.To, nb.To) || !ModelUtil.SameSet(na.Cc, nb.Cc)
            if (na.Sendable && !nb.Sendable)
                out.Blocked.Push({ Label: nb.Label, Before: na, After: nb })
            else if (!na.Sendable && nb.Sendable)
                out.NowSends.Push({ Label: nb.Label, After: nb })
            else if (peopleChanged || (!nb.Sendable && !ModelUtil.SameSet(na.BlockedKeys, nb.BlockedKeys)))
                ; ★ 막힌 채인 줄도 받는 사람이 바뀌면 보인다 (그 그룹에 주소를 넣는 순간 그 사람들에게 간다).
                ;   막는 이유만 바뀐 것도 (예: 다른 주소 필요 그룹) 여기 - 줄에 "아직 막혀 있음" 을 붙인다.
                out.Changed.Push({ Label: nb.Label, Before: na, After: nb })
        }
        for na in a.Order {
            if !IsObject(TableDiff._SlotOf(b.Slots, na))
                out.Gone.Push({ Label: na.Label, Before: na })
        }
        out.Lines := TableDiff._RecipientLines(out, ul)
        return out
    }

    ; 전달 줄이 하나도 전달되지 않던 설정이 전달되기 시작했는가 (§3.11 D20 - 쓰는 법을 한 번 알린다).
    ;   인자는 RecipientDiff 와 같다. 앞에서 0줄(기능이 꺼져 있었으면 0줄로 본다) · 뒤에서 1줄 이상이면 그 가운데
    ;   맨 위 줄 { Seq, L1, L2, Label, Presses }, 아니면 "".
    ;   맨 위 = 누름 횟수가 적은 것부터, 그 안에서는 표의 순서.
    ; ★ Presses 는 seq 값이 아니라 **켜진 누름 횟수 가운데 몇 번째인가**다. 팝업은 켜진 것만 세므로
    ;   1번이 꺼지고 2 · 3번이 켜졌으면 seq=2 는 Z 한 번이다.
    static FirstSendable(before, after, useLang := "", badBefore := "", badAfter := "", stoppedBefore := false) {
        if !stoppedBefore {
            for one in TableDiff.SendRows(before, badBefore, useLang) {
                if one.Sendable
                    return ""
            }
        }
        rows := TableDiff.SendRows(after, badAfter, useLang)
        for n, lvl in Catalog(TableDiff._Rows(after, "Levels"), [], [], []).Levels {
            for one in rows {
                if (one.Sendable && StrCompare(one.Seq, String(lvl.Seq), false) = 0)
                    return { Seq: one.Seq, L1: TableDiff._ShownLevel1(after, one), L2: one.L2, Label: one.Label, Presses: n }
            }
        }
        return ""
    }

    ; 그 줄의 1단이 팝업에 나오는 철자 (같은 묶음의 철자가 여럿이면 먼저 나온 것). 찾아 누르라고 알리는 이름이다.
    static _ShownLevel1(parts, one) {
        for name in Catalog([], TableDiff._Rows(parts, "Menus"), [], []).Level1Entries(one.Seq) {
            if (StrCompare(name, one.L1, Catalog.MenuNameSense) = 0)
                return name
        }
        return one.L1
    }

    ; 실행되는 전달 줄들과 전달할 수 있는지 (표의 순서). 전달 조건은 아래 _SendMap 하나다.
    static SendRows(parts, badFiles := "", useLang := "") => TableDiff._SendMap(parts, TableDiff._L(useLang), badFiles).Order

    ; 실행되는 전달 줄 -> 받는 사람. { Order: [항목], Slots: seq -> 1단 -> 2단 -> 항목 }
    ;   항목 = { Seq, L1, L2, Label, To, Cc, Blocked, BlockedKeys, Waits(주소 없는 그룹이 있다), Sendable }
    ;   Blocked 는 화면 글자, BlockedKeys 는 비교용 (종류 + 값 - 이름이 "없는 본문 B99" 인 그룹과 진짜 없는
    ;   본문 B99 는 글자가 같아도 다른 이유다).
    ; ★ 같은 줄인지는 검증 [오류 6] · 팝업과 같은 규칙으로 본다 (Catalog.MenuNameSense, "Locale").
    ; ★ 팝업에서 한 항목으로 합쳐지는 줄이 여럿이면 **뒤의 것**이 실행된다 (Menu.Add 가 앞 항목의 동작을
    ;   바꾼다). 후보는 검증이 중복으로 막지만, 지금 돌고 있는 옛 설정에는 있을 수 있다 - 앞의 것을 보면
    ;   실제로 받던 사람이 바뀌는데도 "변화 없음" 이 되었다 (2묶음 솔 3라운드). 뒤의 것이 전달이 아니면
    ;   그 자리는 전달하지 않는 것이다.
    ; ★ 전달을 막는 것은 ComposeAdapter.CheckSupported 와 같다: To 없음 · 칸에 맞지 않는 글자 ·
    ;   주소 필요 그룹 · 없는 본문. 없는 본문을 빼면, 본문을 고쳐 전달이 풀리는 줄이 "변화 없음" 으로 보였다.
    ; ★ 켜진 누름 횟수의 줄만 본다 - 꺼진 횟수의 메뉴는 열 수 없으므로 전달되지 않는다 (횟수만 다시 켜도
    ;   "이제 전달됩니다" 로 나와야 한다). 막는 항목은 받는 사람 · 참조 어느 쪽인지까지 본다 - 주소 없는 그룹을
    ;   받는 사람에서 참조로 옮기면 주소를 넣은 뒤 가는 자리가 달라진다 (2묶음 솔 5라운드).
    ; ★ 주소 없는 같은 그룹이 양쪽에 있으면 받는 사람 쪽 하나로 본다 - 주소가 생기면 모두 받는 사람에 들고
    ;   참조에서는 빠지므로(To 우선), 참조에 또 적은 것은 누구에게 가는지를 바꾸지 않는다.
    static _SendMap(parts, ul, badFiles := "") {
        badFile := Map()
        badFile.CaseSense := "Off"
        if IsObject(badFiles) {
            for b in badFiles
                badFile[Trim(String(b.BodyId))] := (HasProp(b, "Unreadable") && b.Unreadable) ? "unreadable" : "file"
        }
        cat := Catalog(TableDiff._Rows(parts, "Levels"), TableDiff._Rows(parts, "Menus")
            , TableDiff._Rows(parts, "Groups"), TableDiff._Rows(parts, "Bodies"))
        openSeq := Map()
        for lvl in cat.Levels
            openSeq[String(lvl.Seq)] := true
        shown := [], shownSlots := Map()
        for row in TableDiff._Rows(parts, "Menus") {
            if (!row.IsEnabled || !row.IsActionable || !openSeq.Has(String(row.Seq)))
                continue
            probe := { Seq: String(row.Seq), L1: Trim(row.Level1), L2: Trim(row.Level2), Row: row }
            prev := TableDiff._SlotOf(shownSlots, probe)
            if IsObject(prev) {
                prev.Row := row
                continue
            }
            TableDiff._SlotOf(shownSlots, probe, true)
            shown.Push(probe)
        }

        order := []
        slots := Map()
        for probe in shown {
            row := probe.Row
            if !Catalog.SendsMail(row)
                continue
            d := cat.BuildComposeDraft(row)
            blocked := [], keys := []
            waitsInTo := Map()
            waitsInTo.CaseSense := "Off"
            for side in [["To", row.ToGroups, row.ToEmails], ["Cc", row.CcGroups, row.CcEmails]] {
                cell := cat.ExpandRecipients(side[2], side[3])
                for kind, names in Map("token", cell.Unknown, "group", cell.Pending) {
                    for one in names {
                        if (kind = "group") {
                            if (side[1] = "Cc" && waitsInTo.Has(one))
                                continue
                            waitsInTo[one] := true
                        }
                        blocked.Push(side[1] = "To" ? ul.Tr("dom.rdSideTo", one) : ul.Tr("dom.rdSideCc", one))
                        keys.Push(ModelUtil.KeyOf(kind, side[1], one))
                    }
                }
            }
            bodyId := Trim(d.MissingBodyId)
            if (bodyId != "") {
                blocked.Push(ul.Tr("dom.rdNoBody", bodyId))
                keys.Push(ModelUtil.KeyOf("body", bodyId))
            }
            else if (Trim(d.BodyFileName) != "" && badFile.Has(Trim(d.BodyId))) {       ; NONE · 빈 칸은 파일이 필요 없다
                kind := badFile[Trim(d.BodyId)]
                blocked.Push(kind = "file" ? ul.Tr("dom.rdNoBodyFile", Trim(d.BodyId)) : ul.Tr("dom.rdBadBodyFile", Trim(d.BodyId)))
                keys.Push(ModelUtil.KeyOf(kind, Trim(d.BodyId)))
            }
            entry := { Seq: probe.Seq, L1: probe.L1, L2: probe.L2, Label: TableDiff._Describe("menus", row, ul)
                , To: d.To, Cc: d.Cc, Blocked: blocked, BlockedKeys: keys, Waits: (d.PendingGroups.Length > 0)
                , Sendable: (d.To.Length > 0 && blocked.Length = 0) }
            TableDiff._SlotOf(slots, entry, true)
            order.Push(entry)
        }
        return { Order: order, Slots: slots }
    }

    ; 자리 지도에서 (Seq, L1, L2) 항목을 찾는다. put 이면 그 자리에 넣는다. 없으면 "".
    static _SlotOf(slots, e, put := false) {
        if !slots.Has(e.Seq) {
            if !put
                return ""
            slots[e.Seq] := Catalog.MenuNameMap()
        }
        byL1 := slots[e.Seq]
        if !byL1.Has(e.L1) {
            if !put
                return ""
            byL1[e.L1] := Catalog.MenuNameMap()
        }
        if put {
            byL1[e.L1][e.L2] := e
            return e
        }
        return byL1[e.L1].Has(e.L2) ? byL1[e.L1][e.L2] : ""
    }

    static _RecipientLines(rd, ul) {
        lines := []
        if (rd.NowSends.Length + rd.Changed.Length + rd.Blocked.Length + rd.Gone.Length = 0)
            return lines
        lines.Push(ul.Tr("dom.rdHeader"))
        if rd.Stopped
            lines.Push("  " . ul.Tr("dom.rdStoppedNote"))
        if (rd.NowSends.Length > 0) {
            lines.Push("  " . ul.Tr("dom.rdNowSends"))
            for e in rd.NowSends {
                lines.Push("    · " . e.Label)
                lines.Push("        " . ul.Tr("dom.rdTo", TableDiff._People(e.After.To, ul)))
                if (e.After.Cc.Length > 0)
                    lines.Push("        " . ul.Tr("dom.rdCc", TableDiff._People(e.After.Cc, ul)))
            }
        }
        if (rd.Changed.Length > 0) {
            lines.Push("  " . ul.Tr("dom.rdChanged"))
            for e in rd.Changed {
                lines.Push("    · " . e.Label)
                d := TableDiff._Delta(e.Before.To, e.After.To, ul)
                if (d != "")
                    lines.Push("        " . ul.Tr("dom.rdTo", d))
                d := TableDiff._Delta(e.Before.Cc, e.After.Cc, ul)
                if (d != "")
                    lines.Push("        " . ul.Tr("dom.rdCc", d))
                if !e.After.Sendable {
                    why := TableDiff._People(e.After.Blocked, ul)
                    lines.Push("        " . (ModelUtil.SameSet(e.Before.BlockedKeys, e.After.BlockedKeys)
                        ? ul.Tr("dom.rdStillBlocked", why)
                        : ul.Tr("dom.rdStillBlockedWas", TableDiff._People(e.Before.Blocked, ul), why)))
                    if e.After.Waits
                        lines.Push("        " . ul.Tr("dom.rdMayGrow"))
                }
            }
        }
        if (rd.Blocked.Length > 0) {
            lines.Push("  " . ul.Tr("dom.rdBlocked"))
            for e in rd.Blocked {
                lines.Push("    · " . e.Label)
                why := (e.After.Blocked.Length > 0) ? TableDiff._People(e.After.Blocked, ul) : ul.Tr("dom.rdNone")
                lines.Push("        " . ul.Tr("dom.rdWhy", why))
                ; 지금까지 받던 사람. 그룹의 마지막 주소를 끈 경우 막는 항목에는 그룹 이름만 나온다.
                was := HasProp(e, "Before") ? e.Before : ""
                if IsObject(was) {
                    lines.Push("        " . ul.Tr("dom.rdUntilNow", TableDiff._People(was.To, ul)))
                    if (was.Cc.Length > 0)
                        lines.Push("        " . ul.Tr("dom.rdUntilNowCc", TableDiff._People(was.Cc, ul)))
                }
                ; 막힘이 풀리는 순간 갈 사람. 전과 같으면 되풀이하지 않는다 (2묶음 솔 4라운드: To 를 다른
                ;   사람으로 바꾸면서 막히면, 새 사람이 어디에도 안 보인 채 승인되었다).
                told := lines.Length
                ;   ★ 새로 정해진 사람이 0명이 된 것도 말한다 - 안 그러면 "받던 사람은 남고 그룹만 더한" 것과 똑같이 보인다
                ;   (13라운드: alice 가 빠지는 복원과 남는 복원의 글이 같았다).
                if (IsObject(was) ? !ModelUtil.SameSet(was.To, e.After.To) : e.After.To.Length > 0)
                    lines.Push("        " . ul.Tr("dom.rdOnceFixed", TableDiff._People(e.After.To, ul)))
                if (IsObject(was) ? !ModelUtil.SameSet(was.Cc, e.After.Cc) : e.After.Cc.Length > 0)
                    lines.Push("        " . ul.Tr("dom.rdOnceFixedCc", TableDiff._People(e.After.Cc, ul)))
                if (lines.Length > told && e.After.Waits)
                    lines.Push("        " . ul.Tr("dom.rdMayGrow"))
            }
        }
        if (rd.Gone.Length > 0) {
            lines.Push("  " . ul.Tr("dom.rdGone"))
            for e in rd.Gone {
                lines.Push("    · " . e.Label)
                lines.Push("        " . ul.Tr("dom.rdTo", TableDiff._People(e.Before.To, ul)))
                if (e.Before.Cc.Length > 0)
                    lines.Push("        " . ul.Tr("dom.rdCc", TableDiff._People(e.Before.Cc, ul)))
                ; 이미 막혀 있던 줄이면 그렇게 말한다 - 위 사람들에게 실제로 가던 것이 아니다
                if !e.Before.Sendable {
                    why := (e.Before.Blocked.Length > 0) ? TableDiff._People(e.Before.Blocked, ul) : ul.Tr("dom.rdNone")
                    lines.Push("        " . ul.Tr("dom.rdWasBlocked", why))
                }
            }
        }
        lines.Push("")
        return TableDiff._VisibleLines(lines)
    }

    ; 사람 목록 글자. ★ 줄이지 않는다 - 승인하기 전에 누구에게 가는지 모두 볼 수 있어야 한다
    ;   (확인 창은 스크롤된다. 앞의 10명만 보이면 11번째부터는 확인 없이 승인된다).
    static _People(list, ul) {
        if (list.Length = 0)
            return ul.Tr("dom.rdNone")
        out := ""
        for x in list
            out .= (out = "" ? "" : ", ") . x
        return out
    }

    ; "+ 새로 받는 사람  - 빠지는 사람". 같으면 "".
    static _Delta(beforeList, afterList, ul) {
        added := TableDiff._Missing(afterList, beforeList)
        removed := TableDiff._Missing(beforeList, afterList)
        text := ""
        if (added.Length > 0)
            text .= "+ " . TableDiff._People(added, ul)
        if (removed.Length > 0)
            text .= (text = "" ? "" : "   ") . "- " . TableDiff._People(removed, ul)
        return text
    }

    ; list 에 있고 other 에 없는 것 (대소문자 무시)
    static _Missing(list, other) {
        have := Map()
        have.CaseSense := "Off"
        for x in other
            have[Trim(x)] := true
        out := []
        for x in list {
            if !have.Has(Trim(x))
                out.Push(x)
        }
        return out
    }

    static _Rows(parts, name) {
        if (!IsObject(parts))
            return []
        try {
            v := parts.%name%
            return (v is Array) ? v : []
        }
        return []
    }
}
