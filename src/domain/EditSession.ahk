#Requires AutoHotkey v2.0

; ==============================================================================
; src/domain/EditSession.ahk
; L1 순수 도메인: 설정을 고치는 모든 동작. 파일 · GUI · OS 를 부르지 않는다.
;
; 왜 이 파일이 따로 있나
; ---------------------------------------------------------------------------
; 1.0.1 의 설정 화면은 "엑셀을 열어 주는 버튼" 이었다. 고치는 판단(참조 중인
; 그룹을 지워도 되는가, 이름을 바꾸면 어디를 같이 바꿔야 하는가)이 전부
; 사람 머릿속에 있었고, 그래서 틀려도 아무도 막지 못했다.
;
; 이 파일은 그 판단을 전부 코드로 옮긴다. GUI 는 이 클래스를 부르고 결과
; 메시지를 띄우는 일만 한다. 그래서 Outlook 도 화면도 없이 테스트할 수 있고,
; 설정 화면을 다시 그려도 규칙은 그대로 남는다.
;
; 계약 (ARCHITECTURE.md §2.1)
;   - #Include 하지 않는다. Models.ahk / Catalog.ahk 와 같은 계층이다
;   - 모든 동작은 던지지 않고 EditResult 를 돌려준다. GUI 가 판단할 수 있어야 한다
;   - 모든 동작은 바꾸기 전에 되돌리기 스택에 현재 상태를 넣는다
;   - 저장 가능 여부는 Validate() 가 정한다. 이 클래스는 저장하지 않는다
;
; 쓰는 쪽: src/app/Repository.ahk (OpenDraft / SaveDraft), src/ui/SettingsWindow.ahk
; 정본: SPEC.md §5, §6
;
; ★ 이름 충돌 주의 (ARCHITECTURE.md §5-2)
;   AHK v2 는 변수명과 클래스명이 같은 이름공간이고 대소문자를 구분하지 않는다.
;   이 파일은 MenuRow / ApprovalLevel / RecipientEntry / BodyTemplate / Catalog /
;   RowMapper / ModelUtil 클래스를 직접 부르므로, 지역변수와 매개변수에 그 이름을
;   절대 쓰지 않는다. 그래서 아래에서 mrow / lvl / rcpt / bod / cat 을 쓴다.
; ==============================================================================

; ------------------------------------------------------------------------------
; EditResult - 동작 하나의 결과. 던지지 않는 이유는 GUI 가 메시지를 띄워야 하기 때문이다.
; ------------------------------------------------------------------------------
class EditResult {
    Ok := false
    Message := ""
    Index := 0          ; 추가·복제한 행의 위치 (해당 없으면 0)
    Added := 0
    Skipped := 0
    Changed := 0
    Details := []       ; 건너뛴 이유, 참조 위치 등 사람이 읽을 줄 목록

    ; true 면 "거부" 가 아니라 "확인이 필요하다" 는 뜻이다. 화면이 되묻고,
    ; 사용자가 그렇다고 하면 같은 동작을 명시적인 인자로 다시 부른다.
    ; (메시지 문구를 뒤져서 판단하면 문구를 고치는 순간 조용히 망가진다)
    NeedsConfirm := false

    static Fail(message, details := "") {
        r := EditResult()
        r.Ok := false
        r.Message := message
        if (details is Array)
            r.Details := details
        return r
    }

    static Confirm(message, details := "") {
        r := EditResult.Fail(message, details)
        r.NeedsConfirm := true
        return r
    }

    static Done(message := "", extras := "") {
        r := EditResult()
        r.Ok := true
        r.Message := message
        if IsObject(extras) {
            for k, v in extras.OwnProps()
                r.%k% := v
        }
        return r
    }
}

; ------------------------------------------------------------------------------
; RecipientText - Outlook 에서 복사한 수신자 문자열을 행으로 바꾼다 (순수 함수)
;
; 실제로 하는 일: Outlook 받는 사람 칸을 긁어서 Ctrl+C 하고 붙여넣는다.
; 그 문자열은 이런 모양이다.
;   홍길동 <a@corp.example>; "Kowalski, Jan" <b@corp.example>; c@corp.example;
; 사람 이름에 쉼표가 들어가므로 쉼표로 무조건 자르면 깨진다. 그래서 기본
; 구분자는 `;` 와 줄바꿈이고, 쉼표는 "모든 조각이 이메일로 보일 때만" 자른다.
; ------------------------------------------------------------------------------
class RecipientText {
    ; { Entries: [{Email, Name}], Invalid: [원본조각...] }
    ; 같은 주소가 여러 번 나오면 처음 것만 남긴다 (대소문자 무시).
    static Parse(text) {
        out := []
        bad := []
        seen := Map()
        seen.CaseSense := "Off"

        for chunk in this._Split(text) {
            piece := Trim(chunk, " `t`r`n")
            if (piece = "")
                continue

            one := this._ParseOne(piece)
            if (one.Email = "") {
                bad.Push(piece)
                continue
            }
            if seen.Has(one.Email)
                continue
            seen[one.Email] := true
            out.Push(one)
        }
        return { Entries: out, Invalid: bad }
    }

    ; 주소 하나를 정규화한다. 이메일이 아니면 "" 를 돌려준다.
    static NormalizeEmail(value) {
        v := Trim(value, " `t`r`n<>`"'" . Chr(59) . ",")
        if (StrLower(SubStr(v, 1, 7)) = "mailto:")
            v := Trim(SubStr(v, 8))
        v := Trim(v, " `t`r`n<>`"'" . Chr(59) . ",")
        return ModelUtil.IsBareEmail(v) ? v : ""
    }

    static _Split(text) {
        s := StrReplace(text, "`r`n", "`n")
        s := StrReplace(s, "`r", "`n")
        parts := StrSplit(s, [Chr(59), "`n"])

        ; `;` 도 줄바꿈도 없고 쉼표만 있으면서 모든 조각이 이메일이면 쉼표로 자른다.
        if (parts.Length = 1 && InStr(parts[1], ",") && !InStr(parts[1], "<")) {
            commaParts := StrSplit(parts[1], ",")
            allMail := true
            for c in commaParts {
                if (this.NormalizeEmail(c) = "") {
                    allMail := false
                    break
                }
            }
            if (allMail && commaParts.Length > 1)
                return commaParts
        }
        return parts
    }

    static _ParseOne(piece) {
        name := ""
        mail := ""

        ; "표시 이름 <주소>" 형태
        if RegExMatch(piece, "^(.*)<([^<>]+)>\s*$", &m) {
            name := Trim(m[1], " `t`r`n`"'")
            mail := this.NormalizeEmail(m[2])
        } else {
            mail := this.NormalizeEmail(piece)
        }

        ; 이름이 주소와 같으면 이름이 없는 것으로 본다
        if (mail != "" && StrCompare(name, mail, false) = 0)
            name := ""
        return { Email: mail, Name: name }
    }
}

; ------------------------------------------------------------------------------
; EditSession - 고치는 중인 설정 한 벌
;
; Catalog 는 비활성 행을 숨기는 읽기 전용 스냅샷이다. 고치는 동안에는 비활성
; 행도 보이고 고칠 수 있어야 하므로, 이 클래스는 **전체 행 배열**을 들고 있다.
; 검증이 필요할 때만 Snapshot() 으로 Catalog 를 만든다.
; ------------------------------------------------------------------------------
class EditSession {
    _levels := []
    _menus := []
    _groups := []
    _bodies := []

    _undo := []
    _maxUndo := 60

    ; 저장한 시점의 되돌리기 깊이. 0 은 "막 열었고 파일과 같다" 는 뜻이다.
    ; -1 은 "그 지점으로는 돌아갈 수 없다" — 되돌린 뒤 다른 것을 고쳐서
    ; 저장한 상태가 되돌리기 역사에서 사라진 경우다.
    ;
    ; 깊이로 세는 이유: 고친 것을 전부 되돌리면 파일과 같아지는데, 그때도
    ; "저장하지 않은 변경이 있습니다" 라고 말하면 사용자가 거짓말을 듣는다.
    _savedDepth := 0

    ; 네 배열은 전부 사본으로 들고 온다. 호출자가 나중에 원본을 바꿔도 흔들리지 않는다.
    __New(inLevels, inMenus, inGroups, inBodies) {
        this._levels := (inLevels is Array) ? inLevels.Clone() : []
        this._menus := (inMenus is Array) ? inMenus.Clone() : []
        this._groups := (inGroups is Array) ? inGroups.Clone() : []
        this._bodies := (inBodies is Array) ? inBodies.Clone() : []
    }

    ; --------------------------------------------------------------------------
    ; 읽기
    ; --------------------------------------------------------------------------
    Levels => this._levels.Clone()
    MenuRows => this._menus.Clone()
    Groups => this._groups.Clone()
    Bodies => this._bodies.Clone()

    IsDirty => (this._undo.Length != this._savedDepth)
    CanUndo => (this._undo.Length > 0)
    UndoDepth => this._undo.Length

    ; 네 표를 한 덩이로. TableDiff 가 비교할 때 쓰는 모양이다 (Repository.Parts 와 같다).
    Parts() {
        return {
            Levels: this._levels.Clone(),
            Menus: this._menus.Clone(),
            Groups: this._groups.Clone(),
            Bodies: this._bodies.Clone()
        }
    }

    ; 저장 직전 검증에 쓰는 읽기 전용 스냅샷
    Snapshot() {
        return Catalog(this._levels, this._menus, this._groups, this._bodies)
    }

    ; --------------------------------------------------------------------------
    ; 네 표를 통째로 갈아 끼운다.
    ;   - 엑셀에서 고친 저장본을 다시 읽을 때
    ;   - 스냅샷 한 벌로 되돌릴 때
    ;
    ; 되돌리기 스택에 쌓이므로 [되돌리기] 한 번으로 취소된다. 그래서 잘못 불러와도
    ; 잃는 것이 없다. 검증은 하지 않는다 — 저장할 때 Repository 가 막는다.
    ; 네 표 중 하나라도 배열이 아니면 **아무것도 바꾸지 않는다** (반쯤 갈아끼우지 않는다).
    ; --------------------------------------------------------------------------
    ReplaceAll(parts) {
        if !IsObject(parts)
            return EditResult.Fail("불러올 설정이 없습니다.")

        lvls := this._PartArray(parts, "Levels")
        menus := this._PartArray(parts, "Menus")
        grps := this._PartArray(parts, "Groups")
        bods := this._PartArray(parts, "Bodies")
        if (lvls = "" || menus = "" || grps = "" || bods = "")
            return EditResult.Fail("불러온 설정의 모양이 맞지 않습니다. 네 표가 모두 있어야 합니다.")

        this._Push()
        this._levels := lvls.Clone()
        this._menus := menus.Clone()
        this._groups := grps.Clone()
        this._bodies := bods.Clone()
        return EditResult.Done("단계 " . lvls.Length . "줄 · 메뉴 " . menus.Length
            . "줄 · 수신자 " . grps.Length . "줄 · 본문 " . bods.Length . "줄을 불러왔습니다.",
            { Changed: menus.Length })
    }

    _PartArray(parts, name) {
        try {
            v := parts.%name%
            return (v is Array) ? v : ""
        }
        return ""
    }

    Validate() {
        return this.Snapshot().Validate()
    }

    ; --------------------------------------------------------------------------
    ; 되돌리기
    ;   행 객체는 바꾸지 않고 **갈아 끼우므로**(_Replace) 배열만 복사하면 충분하다.
    ; --------------------------------------------------------------------------
    _Push() {
        ; 되돌린 뒤 다른 것을 고치면, 저장했던 지점은 다시 갈 수 없는 곳이 된다.
        ; 그때부터는 깊이가 같아져도 내용이 같다는 보장이 없으므로 표시를 버린다.
        if (this._savedDepth > this._undo.Length)
            this._savedDepth := -1

        this._undo.Push({
            Levels: this._levels.Clone(),
            Menus: this._menus.Clone(),
            Groups: this._groups.Clone(),
            Bodies: this._bodies.Clone()
        })

        ; 역사가 길어지면 앞에서 버린다. 깊이를 세고 있으므로 표시도 함께 당긴다.
        while (this._undo.Length > this._maxUndo) {
            this._undo.RemoveAt(1)
            if (this._savedDepth > 0)
                this._savedDepth--
            else if (this._savedDepth = 0)
                this._savedDepth := -1      ; 열었던 상태가 역사에서 밀려났다
        }
    }

    Undo() {
        if (this._undo.Length = 0)
            return EditResult.Fail("되돌릴 것이 없습니다.")
        st := this._undo.Pop()
        this._levels := st.Levels
        this._menus := st.Menus
        this._groups := st.Groups
        this._bodies := st.Bodies
        return EditResult.Done("되돌렸습니다.")
    }

    MarkSaved() {
        this._savedDepth := this._undo.Length
        return this
    }

    ; ==========================================================================
    ; 결재 단계 (menuLevel_current.tsv)
    ; ==========================================================================

    NextSeq() {
        maxSeq := 0
        for lvl in this._levels {
            n := lvl.SeqNumber
            if (n > maxSeq)
                maxSeq := n
        }
        return maxSeq + 1
    }

    LevelIndexBySeq(seq) {
        want := String(Trim(seq))
        for idx, lvl in this._levels {
            if (String(lvl.Seq) = want)
                return idx
        }
        return 0
    }

    ; 새 단계는 항상 최대+1 로 붙인다. 번호를 사람이 고르게 하면 빈 번호가 생긴다.
    AddLevel(name) {
        nm := Trim(name)
        if (nm = "")
            return EditResult.Fail("단계 이름을 입력하세요.")
        seq := this.NextSeq()
        this._Push()
        this._levels.Push(this._MakeLevel(seq, nm, "1"))
        return EditResult.Done(seq . "번 누름 단계를 추가했습니다: " . nm, { Index: this._levels.Length })
    }

    RenameLevel(seq, name) {
        nm := Trim(name)
        if (nm = "")
            return EditResult.Fail("단계 이름을 입력하세요.")
        idx := this.LevelIndexBySeq(seq)
        if (idx = 0)
            return EditResult.Fail(String(seq) . "번 누름 단계가 없습니다.")
        cur := this._levels[idx]
        this._Push()
        this._levels[idx] := this._MakeLevel(cur.Seq, nm, cur.Enabled, cur)
        return EditResult.Done("이름을 바꿨습니다: " . nm, { Index: idx })
    }

    SetLevelEnabled(seq, isOn) {
        idx := this.LevelIndexBySeq(seq)
        if (idx = 0)
            return EditResult.Fail(String(seq) . "번 누름 단계가 없습니다.")
        cur := this._levels[idx]
        this._Push()
        this._levels[idx] := this._MakeLevel(cur.Seq, cur.Name, isOn ? "1" : "0", cur)
        return EditResult.Done(isOn ? "다시 켰습니다." : "껐습니다. 파일에는 남고 메뉴에서만 숨습니다.", { Index: idx })
    }

    ; 단계를 지우면 그 번호의 메뉴 행은 열 방법이 없어진다. 그래서 행이 남아 있으면
    ; 거부하고, 함께 지울지는 호출자가 명시해야 한다 (withRows).
    DeleteLevel(seq, withRows := false) {
        idx := this.LevelIndexBySeq(seq)
        if (idx = 0)
            return EditResult.Fail(String(seq) . "번 누름 단계가 없습니다.")
        if (this._levels.Length <= 1)
            return EditResult.Fail("단계는 최소 하나 남아 있어야 합니다.")

        rows := this.RowsForSeq(seq)
        if (rows.Length > 0 && !withRows) {
            lines := []
            shown := 0
            for e in rows {
                if (shown >= 10) {
                    lines.Push("... 외 " . (rows.Length - shown) . "줄")
                    break
                }
                lines.Push(this.DescribeRow(e.Row))
                shown++
            }
            return EditResult.Confirm(String(seq) . "번 누름에 메뉴 " . rows.Length
                . "줄이 남아 있습니다. 함께 지울지 선택해야 합니다.", lines)
        }

        this._Push()
        removed := 0
        if (rows.Length > 0) {
            i := this._menus.Length
            while (i >= 1) {
                if (String(this._menus[i].Seq) = String(Trim(seq))) {
                    this._menus.RemoveAt(i)
                    removed++
                }
                i--
            }
        }
        this._levels.RemoveAt(idx)
        return EditResult.Done("단계를 지웠습니다. 메뉴 " . removed . "줄도 함께 지웠습니다.", { Changed: removed })
    }

    ; ==========================================================================
    ; 메뉴 (menus_current.tsv) - 중심 표
    ; ==========================================================================

    ; [{Index, Row}] - Index 는 전체 배열에서의 위치다. 화면이 걸러서 보여줘도
    ; 고칠 때 쓰는 번호는 이것 하나뿐이다.
    RowsForSeq(seq) {
        want := String(Trim(seq))
        out := []
        for idx, mrow in this._menus {
            if (String(mrow.Seq) = want)
                out.Push({ Index: idx, Row: mrow })
        }
        return out
    }

    SeqList() {
        out := []
        seen := Map()
        for lvl in this._levels {
            n := lvl.SeqNumber
            if (n > 0 && !seen.Has(n)) {
                seen[n] := true
                out.Push(n)
            }
        }
        ; 메뉴에만 있는 번호도 보여준다. 숨기면 고칠 수가 없다.
        for mrow in this._menus {
            n := mrow.SeqNumber
            if (n > 0 && !seen.Has(n)) {
                seen[n] := true
                out.Push(n)
            }
        }
        ; 삽입 정렬 (번호 몇 개뿐이다)
        loop out.Length {
            i := A_Index
            v := out[i]
            j := i - 1
            while (j >= 1 && out[j] > v) {
                out[j + 1] := out[j]
                j--
            }
            out[j + 1] := v
        }
        return out
    }

    DescribeRow(mrow) {
        if (mrow.IsGroupSeparator)
            return String(mrow.Seq) . "번 누름 · ---- 구분선 ----"
        if (mrow.IsItemSeparator)
            return String(mrow.Seq) . "번 누름 · " . mrow.Level1 . " > ---- 구분선 ----"
        return String(mrow.Seq) . "번 누름 · " . mrow.Level1 . " > " . mrow.Level2
    }

    ; fields: Map 또는 객체. menus_current.tsv 열 이름을 키로 쓴다.
    AddMenuRow(fields) {
        f := this._AsMap(fields)
        seq := Trim(f.Has("seq") ? f["seq"] : "")
        l1 := Trim(f.Has("level1") ? f["level1"] : "")
        if (!ModelUtil.IsPositiveInteger(seq))
            return EditResult.Fail("누름 횟수(seq)는 1 이상의 정수여야 합니다.")
        if (l1 = "")
            return EditResult.Fail("1단 메뉴 이름을 입력하세요.")

        dup := this._FindDuplicate(seq, l1, Trim(f.Has("level2") ? f["level2"] : ""), 0)
        if (dup > 0)
            return EditResult.Fail("같은 누름 횟수의 같은 1단 메뉴 안에 같은 이름이 이미 있습니다 ("
                . dup . "번째 줄).")

        this._Push()
        ; 같은 seq 의 마지막 줄 바로 뒤에 넣는다. 그래야 단계별로 뭉쳐 있다.
        at := this._LastIndexOfSeq(seq)
        mrow := this._MakeMenuRow(f)
        if (at = 0) {
            this._menus.Push(mrow)
            at := this._menus.Length
        } else {
            at++
            this._menus.InsertAt(at, mrow)
        }
        return EditResult.Done("메뉴 줄을 추가했습니다.", { Index: at })
    }

    ; 준 칸만 바꾼다. 주지 않은 칸은 그대로 둔다. 추가 열(ExtraColumns)도 보존한다.
    UpdateMenuRow(index, fields) {
        if (index < 1 || index > this._menus.Length)
            return EditResult.Fail("고칠 줄이 없습니다.")
        cur := this._menus[index]
        f := this._AsMap(fields)

        merged := RowMapper.Dehydrate(cur, MenuRow)
        for k, v in f
            merged[k] := v

        seq := Trim(merged["seq"])
        if (!ModelUtil.IsPositiveInteger(seq))
            return EditResult.Fail("누름 횟수(seq)는 1 이상의 정수여야 합니다.")
        if (Trim(merged["level1"]) = "")
            return EditResult.Fail("1단 메뉴 이름을 입력하세요.")

        dup := this._FindDuplicate(seq, merged["level1"], merged["level2"], index)
        if (dup > 0)
            return EditResult.Fail("같은 누름 횟수의 같은 1단 메뉴 안에 같은 이름이 이미 있습니다 ("
                . dup . "번째 줄).")

        this._Push()
        this._menus[index] := this._Rehydrate(MenuRow, merged, cur)
        return EditResult.Done("고쳤습니다.", { Index: index })
    }

    DeleteMenuRow(index) {
        if (index < 1 || index > this._menus.Length)
            return EditResult.Fail("지울 줄이 없습니다.")
        label := this.DescribeRow(this._menus[index])
        this._Push()
        this._menus.RemoveAt(index)
        return EditResult.Done("지웠습니다: " . label)
    }

    ; 복제는 바로 아래에 넣는다. 이름 뒤에 " (복사)" 를 붙여 중복 검증을 통과시킨다.
    DuplicateMenuRow(index) {
        if (index < 1 || index > this._menus.Length)
            return EditResult.Fail("복제할 줄이 없습니다.")
        cur := this._menus[index]
        merged := RowMapper.Dehydrate(cur, MenuRow)

        if (!cur.IsSeparator && Trim(merged["level2"]) != "") {
            base := merged["level2"]
            cand := base . " (복사)"
            n := 2
            while (this._FindDuplicate(merged["seq"], merged["level1"], cand, 0) > 0) {
                cand := base . " (복사 " . n . ")"
                n++
                if (n > 50)
                    return EditResult.Fail("복사본 이름을 정할 수 없습니다. 먼저 이름을 바꿔주세요.")
            }
            merged["level2"] := cand
        }

        this._Push()
        this._menus.InsertAt(index + 1, this._Rehydrate(MenuRow, merged, cur))
        return EditResult.Done("바로 아래에 복제했습니다.", { Index: index + 1 })
    }

    ; 같은 누름 횟수 안에서만 움직인다. 단계가 섞이면 순서의 뜻이 사라진다.
    MoveMenuRow(index, delta) {
        if (index < 1 || index > this._menus.Length)
            return EditResult.Fail("옮길 줄이 없습니다.")
        if (delta = 0)
            return EditResult.Fail("옮길 방향이 없습니다.")

        step := (delta > 0) ? 1 : -1
        seq := String(this._menus[index].Seq)
        target := 0
        i := index + step
        while (i >= 1 && i <= this._menus.Length) {
            if (String(this._menus[i].Seq) = seq) {
                target := i
                break
            }
            i += step
        }
        if (target = 0)
            return EditResult.Fail((step < 0 ? "이미 맨 위입니다." : "이미 맨 아래입니다.")
                . " (같은 누름 횟수 안에서만 움직입니다)")

        this._Push()
        tmp := this._menus[index]
        this._menus[index] := this._menus[target]
        this._menus[target] := tmp
        return EditResult.Done("옮겼습니다.", { Index: target })
    }

    ; 구분선. level1 을 비우면 1단 구분선, 주면 그 그룹 안의 2단 구분선이다.
    AddSeparator(seq, level1 := "") {
        s := Trim(seq)
        if (!ModelUtil.IsPositiveInteger(s))
            return EditResult.Fail("누름 횟수(seq)는 1 이상의 정수여야 합니다.")
        f := Map()
        f.CaseSense := "Off"
        f["seq"] := s
        if (Trim(level1) = "") {
            f["level1"] := MenuRow.SeparatorToken
        } else {
            f["level1"] := Trim(level1)
            f["level2"] := MenuRow.SeparatorToken
        }

        this._Push()
        at := this._LastIndexOfSeq(s)
        mrow := this._MakeMenuRow(f)
        if (at = 0) {
            this._menus.Push(mrow)
            at := this._menus.Length
        } else {
            at++
            this._menus.InsertAt(at, mrow)
        }
        return EditResult.Done("구분선을 넣었습니다.", { Index: at })
    }

    ; --------------------------------------------------------------------------
    ; DEC-10 이후 가장 많이 쓰이는 동작
    ;
    ; 물려받기가 없으므로 "2번 누름은 같은 메뉴에 결재자만 다르다" 를 손으로 하면
    ; 27줄을 베껴야 한다. 이 두 동작이 그 일을 네 번의 클릭으로 줄인다.
    ;   CloneLevel(1, "MenuGroup2")  -> 단계 추가 + 27줄 복사
    ;   SetSeqField(2, "to_groups", "EmailTo2")
    ; --------------------------------------------------------------------------

    ; fromSeq 의 모든 줄을 toSeq 로 베낀다. toSeq 에 이미 줄이 있으면 거부한다
    ; (두 벌이 섞이면 어느 쪽이 맞는지 알 수 없다).
    CopySeq(fromSeq, toSeq) {
        src := this.RowsForSeq(fromSeq)
        if (src.Length = 0)
            return EditResult.Fail(String(fromSeq) . "번 누름에 베낄 줄이 없습니다.")
        if (String(Trim(fromSeq)) = String(Trim(toSeq)))
            return EditResult.Fail("같은 번호로는 베낄 수 없습니다.")
        if (!ModelUtil.IsPositiveInteger(Trim(toSeq)))
            return EditResult.Fail("받을 누름 횟수(seq)는 1 이상의 정수여야 합니다.")
        if (this.RowsForSeq(toSeq).Length > 0)
            return EditResult.Fail(String(toSeq) . "번 누름에 이미 메뉴가 있습니다. 비우고 다시 하거나 다른 번호를 쓰세요.")
        if (this.LevelIndexBySeq(toSeq) = 0)
            return EditResult.Fail(String(toSeq) . "번 누름 단계가 menuLevel_current.tsv 에 없습니다. 먼저 단계를 추가하세요.")

        this._Push()
        made := 0
        for e in src {
            merged := RowMapper.Dehydrate(e.Row, MenuRow)
            merged["seq"] := String(Trim(toSeq))
            this._menus.Push(this._Rehydrate(MenuRow, merged, e.Row))
            made++
        }
        return EditResult.Done(String(fromSeq) . "번 누름의 " . made . "줄을 "
            . String(toSeq) . "번 누름으로 베꼈습니다.", { Added: made })
    }

    ; 단계 추가 + 그 단계로 베끼기를 한 번에. 되돌리기 한 번으로 둘 다 취소된다.
    CloneLevel(fromSeq, newName) {
        nm := Trim(newName)
        if (nm = "")
            return EditResult.Fail("새 단계 이름을 입력하세요.")
        src := this.RowsForSeq(fromSeq)
        if (src.Length = 0)
            return EditResult.Fail(String(fromSeq) . "번 누름에 베낄 줄이 없습니다.")

        seq := this.NextSeq()
        this._Push()
        this._levels.Push(this._MakeLevel(seq, nm, "1"))
        made := 0
        for e in src {
            merged := RowMapper.Dehydrate(e.Row, MenuRow)
            merged["seq"] := String(seq)
            this._menus.Push(this._Rehydrate(MenuRow, merged, e.Row))
            made++
        }
        return EditResult.Done(seq . "번 누름 단계를 만들고 " . made . "줄을 베꼈습니다. "
            . "이제 받는 사람과 본문만 바꾸면 됩니다.", { Index: seq, Added: made })
    }

    ; 한 누름 횟수의 전달 줄 전체에 같은 값을 넣는다. 구분선과 전달이 아닌 줄은 건너뛴다.
    ; column: to_groups / cc_groups / body_id
    SetSeqField(seq, column, value) {
        col := StrLower(Trim(column))
        if (col != "to_groups" && col != "cc_groups" && col != "body_id")
            return EditResult.Fail("한꺼번에 바꿀 수 있는 칸은 받는 사람 · 참조 · 본문입니다.")

        rows := this.RowsForSeq(seq)
        if (rows.Length = 0)
            return EditResult.Fail(String(seq) . "번 누름에 메뉴가 없습니다.")

        targets := []
        for e in rows {
            if (e.Row.IsSeparator || !e.Row.IsActionable)
                continue
            if (col != "body_id" && !e.Row.IsForward)
                continue        ; 메일을 만들지 않는 줄에는 수신자를 쓰지 않는다
            targets.Push(e)
        }
        if (targets.Length = 0)
            return EditResult.Fail("바꿀 줄이 없습니다.")

        this._Push()
        for e in targets {
            merged := RowMapper.Dehydrate(e.Row, MenuRow)
            merged[col] := Trim(value)
            this._menus[e.Index] := this._Rehydrate(MenuRow, merged, e.Row)
        }
        return EditResult.Done(targets.Length . "줄을 바꿨습니다.", { Changed: targets.Length })
    }

    ; 한 누름 횟수의 전달 줄 전체에 참조를 하나 더 붙인다 (이미 있으면 건너뛴다).
    AppendCcToSeq(seq, token) {
        tk := Trim(token)
        if (tk = "")
            return EditResult.Fail("붙일 그룹이나 주소를 입력하세요.")
        rows := this.RowsForSeq(seq)
        if (rows.Length = 0)
            return EditResult.Fail(String(seq) . "번 누름에 메뉴가 없습니다.")

        targets := []
        for e in rows {
            if (e.Row.IsSeparator || !e.Row.IsActionable || !e.Row.IsForward)
                continue
            if this._HasToken(e.Row.CcGroups, tk)
                continue
            targets.Push(e)
        }
        if (targets.Length = 0)
            return EditResult.Fail("붙일 줄이 없습니다 (이미 전부 들어 있거나 전달 줄이 없습니다).")

        this._Push()
        for e in targets {
            merged := RowMapper.Dehydrate(e.Row, MenuRow)
            cur := Trim(merged["cc_groups"])
            merged["cc_groups"] := (cur = "") ? tk : (cur . Chr(59) . tk)
            this._menus[e.Index] := this._Rehydrate(MenuRow, merged, e.Row)
        }
        return EditResult.Done(targets.Length . "줄의 참조에 " . tk . " 를 붙였습니다.", { Changed: targets.Length })
    }

    ; 칸에 적힌 토큰 중 그룹도 주소도 아닌 것을 돌려준다. 저장 전에 화면에서 바로
    ; 알려주기 위한 것이다 (Validate 가 막지만, 그때는 이미 다 입력한 뒤다).
    CheckTokens(cell) {
        cat := this.Snapshot()
        out := []
        for t in this._SplitTokens(cell) {
            if (t = "")
                continue
            if (ModelUtil.IsBareEmail(t) || cat.HasGroup(t))
                continue
            out.Push({ Token: t, Suggestion: cat.SuggestGroup(t) })
        }
        return out
    }

    ; ==========================================================================
    ; 수신자 그룹 (emailGroup_current.tsv)
    ; ==========================================================================

    ; 처음 나온 순서대로. 엑셀에서 정렬을 바꿔도 화면이 흔들리지 않는다.
    GroupIdList() {
        out := []
        seen := Map()
        seen.CaseSense := "Off"
        for rcpt in this._groups {
            gid := Trim(rcpt.GroupId)
            if (gid = "" || seen.Has(gid))
                continue
            seen[gid] := true
            out.Push(gid)
        }
        return out
    }

    GroupMembers(groupId) {
        want := Trim(groupId)
        out := []
        for idx, rcpt in this._groups {
            if (StrCompare(Trim(rcpt.GroupId), want, false) = 0)
                out.Push({ Index: idx, Row: rcpt })
        }
        return out
    }

    ; 그룹이 쓰이는 곳. 이름 바꾸기·삭제가 안전한지 판단하는 근거다.
    GroupUsage(groupId) {
        want := Trim(groupId)
        out := []
        for idx, mrow in this._menus {
            if mrow.IsGroupSeparator
                continue
            if this._HasToken(mrow.ToGroups, want)
                out.Push({ Index: idx, Row: mrow, Column: "to_groups" })
            if this._HasToken(mrow.CcGroups, want)
                out.Push({ Index: idx, Row: mrow, Column: "cc_groups" })
        }
        return out
    }

    AddGroupMember(groupId, email, personName := "", note := "") {
        gid := Trim(groupId)
        if (gid = "")
            return EditResult.Fail("그룹 ID 를 입력하세요.")
        mail := RecipientText.NormalizeEmail(email)
        if (mail = "")
            return EditResult.Fail("이메일 주소 형식이 아닙니다: " . Trim(email))

        for e in this.GroupMembers(gid) {
            if (StrCompare(Trim(e.Row.Email), mail, false) = 0)
                return EditResult.Fail("이 그룹에 이미 있는 주소입니다: " . mail)
        }

        this._Push()
        ; 같은 그룹의 마지막 줄 바로 뒤에 넣는다. 그래야 파일에서도 뭉쳐 있다.
        at := 0
        for e in this.GroupMembers(gid)
            at := e.Index
        rcpt := this._MakeRecipient(gid, mail, Trim(personName), Trim(note), "1")
        if (at = 0) {
            this._groups.Push(rcpt)
            at := this._groups.Length
        } else {
            at++
            this._groups.InsertAt(at, rcpt)
        }
        return EditResult.Done(gid . " 에 " . mail . " 을 넣었습니다.", { Index: at, Added: 1 })
    }

    DeleteGroupMember(index) {
        if (index < 1 || index > this._groups.Length)
            return EditResult.Fail("지울 주소가 없습니다.")
        rcpt := this._groups[index]
        gid := Trim(rcpt.GroupId)

        ; 그룹의 마지막 한 명을 지우면 그룹 자체가 사라진다. 참조가 남아 있으면
        ; 다음 실행에서 받는 사람이 비는데, 그건 조용히 일어나면 안 된다.
        if (this.GroupMembers(gid).Length = 1) {
            usage := this.GroupUsage(gid)
            if (usage.Length > 0) {
                return EditResult.Fail(gid . " 의 마지막 주소입니다. 지우면 그룹이 없어지는데 "
                    . usage.Length . "곳에서 쓰고 있습니다.", this._UsageLines(usage))
            }
        }

        this._Push()
        this._groups.RemoveAt(index)
        return EditResult.Done(rcpt.Email . " 을 뺐습니다.")
    }

    SetGroupMemberEnabled(index, isOn) {
        if (index < 1 || index > this._groups.Length)
            return EditResult.Fail("바꿀 주소가 없습니다.")
        cur := this._groups[index]
        this._Push()
        merged := RowMapper.Dehydrate(cur, RecipientEntry)
        merged["enabled"] := isOn ? "1" : "0"
        this._groups[index] := this._Rehydrate(RecipientEntry, merged, cur)
        return EditResult.Done(isOn ? "다시 켰습니다." : "껐습니다.", { Index: index })
    }

    UpdateGroupMember(index, fields) {
        if (index < 1 || index > this._groups.Length)
            return EditResult.Fail("고칠 주소가 없습니다.")
        cur := this._groups[index]
        f := this._AsMap(fields)
        merged := RowMapper.Dehydrate(cur, RecipientEntry)
        for k, v in f
            merged[k] := v

        mail := RecipientText.NormalizeEmail(merged["email"])
        if (mail = "")
            return EditResult.Fail("이메일 주소 형식이 아닙니다: " . Trim(merged["email"]))
        merged["email"] := mail
        if (Trim(merged["group_id"]) = "")
            return EditResult.Fail("그룹 ID 를 입력하세요.")

        for e in this.GroupMembers(merged["group_id"]) {
            if (e.Index != index && StrCompare(Trim(e.Row.Email), mail, false) = 0)
                return EditResult.Fail("이 그룹에 이미 있는 주소입니다: " . mail)
        }

        this._Push()
        this._groups[index] := this._Rehydrate(RecipientEntry, merged, cur)
        return EditResult.Done("고쳤습니다.", { Index: index })
    }

    ; 이름을 바꾸면 menus_current.tsv 의 모든 참조를 **같이** 바꾼다. 한쪽만 바뀌면
    ; 다음 실행에서 받는 사람이 빈다. 1.0.1 에서 실제로 났던 사고다.
    RenameGroup(oldId, newId) {
        src := Trim(oldId)
        dst := Trim(newId)
        if (src = "")
            return EditResult.Fail("바꿀 그룹을 고르세요.")
        if (dst = "")
            return EditResult.Fail("새 그룹 ID 를 입력하세요.")
        if (InStr(dst, Chr(59)) || InStr(dst, "`t"))
            return EditResult.Fail("그룹 ID 에는 세미콜론과 탭을 쓸 수 없습니다.")
        if (ModelUtil.IsBareEmail(dst))
            return EditResult.Fail("그룹 ID 를 이메일 주소 모양으로 지을 수 없습니다. 주소와 구별되지 않습니다.")
        if (this.GroupMembers(src).Length = 0)
            return EditResult.Fail("없는 그룹입니다: " . src)
        if (StrCompare(src, dst, true) = 0)
            return EditResult.Fail("같은 이름입니다.")
        if (StrCompare(src, dst, false) != 0 && this.GroupMembers(dst).Length > 0)
            return EditResult.Fail("이미 있는 그룹 ID 입니다: " . dst)

        this._Push()
        touched := 0
        for e in this.GroupMembers(src) {
            merged := RowMapper.Dehydrate(e.Row, RecipientEntry)
            merged["group_id"] := dst
            this._groups[e.Index] := this._Rehydrate(RecipientEntry, merged, e.Row)
            touched++
        }

        refs := 0
        for idx, mrow in this._menus {
            toNew := this._ReplaceToken(mrow.ToGroups, src, dst)
            ccNew := this._ReplaceToken(mrow.CcGroups, src, dst)
            if (toNew = mrow.ToGroups && ccNew = mrow.CcGroups)
                continue
            merged := RowMapper.Dehydrate(mrow, MenuRow)
            merged["to_groups"] := toNew
            merged["cc_groups"] := ccNew
            this._menus[idx] := this._Rehydrate(MenuRow, merged, mrow)
            refs++
        }
        return EditResult.Done(src . " -> " . dst . " 로 바꿨습니다. 주소 " . touched
            . "줄, 메뉴 참조 " . refs . "줄을 함께 고쳤습니다.", { Changed: refs })
    }

    ; 참조 중인 그룹은 지우지 않는다. 어디서 쓰는지 알려주고 멈춘다.
    DeleteGroup(groupId) {
        gid := Trim(groupId)
        members := this.GroupMembers(gid)
        if (members.Length = 0)
            return EditResult.Fail("없는 그룹입니다: " . gid)

        usage := this.GroupUsage(gid)
        if (usage.Length > 0) {
            return EditResult.Fail(gid . " 는 메뉴 " . usage.Length
                . "곳에서 쓰고 있어 지울 수 없습니다. 먼저 그 줄에서 빼주세요.", this._UsageLines(usage))
        }

        this._Push()
        i := this._groups.Length
        gone := 0
        while (i >= 1) {
            if (StrCompare(Trim(this._groups[i].GroupId), gid, false) = 0) {
                this._groups.RemoveAt(i)
                gone++
            }
            i--
        }
        return EditResult.Done(gid . " 그룹과 주소 " . gone . "줄을 지웠습니다.", { Changed: gone })
    }

    ; Outlook 에서 복사한 수신자 문자열을 한 번에 등록한다.
    ImportRecipientText(groupId, text) {
        gid := Trim(groupId)
        if (gid = "")
            return EditResult.Fail("넣을 그룹을 고르세요.")
        parsed := RecipientText.Parse(text)
        if (parsed.Entries.Length = 0 && parsed.Invalid.Length = 0)
            return EditResult.Fail("붙여넣은 내용에서 이메일 주소를 찾지 못했습니다.")

        lines := []
        for t in parsed.Invalid
            lines.Push("주소가 아님: " . t)

        ; 하나라도 넣을 것이 있을 때만 상태를 건드린다.
        toAdd := []
        for one in parsed.Entries {
            dupe := false
            for e in this.GroupMembers(gid) {
                if (StrCompare(Trim(e.Row.Email), one.Email, false) = 0) {
                    dupe := true
                    break
                }
            }
            for a in toAdd {
                if (StrCompare(a.Email, one.Email, false) = 0) {
                    dupe := true
                    break
                }
            }
            if dupe {
                lines.Push("이미 있음: " . one.Email)
                continue
            }
            toAdd.Push(one)
        }

        if (toAdd.Length = 0) {
            return EditResult.Fail("새로 넣을 주소가 없습니다.", lines)
        }

        this._Push()
        at := 0
        for e in this.GroupMembers(gid)
            at := e.Index
        for one in toAdd {
            rcpt := this._MakeRecipient(gid, one.Email, one.Name, "", "1")
            if (at = 0) {
                this._groups.Push(rcpt)
                at := this._groups.Length
            } else {
                at++
                this._groups.InsertAt(at, rcpt)
            }
        }
        return EditResult.Done(gid . " 에 " . toAdd.Length . "개를 넣었습니다."
            . (lines.Length > 0 ? " (" . lines.Length . "개는 건너뜀)" : ""),
            { Added: toAdd.Length, Skipped: lines.Length, Details: lines })
    }

    ; ==========================================================================
    ; 본문 (bodies_current.tsv)
    ; ==========================================================================

    BodyIndexById(bodyId) {
        want := Trim(bodyId)
        for idx, bod in this._bodies {
            if (StrCompare(Trim(bod.BodyId), want, false) = 0)
                return idx
        }
        return 0
    }

    BodyUsage(bodyId) {
        want := Trim(bodyId)
        out := []
        for idx, mrow in this._menus {
            if (StrCompare(Trim(mrow.BodyId), want, false) = 0)
                out.Push({ Index: idx, Row: mrow, Column: "body_id" })
        }
        return out
    }

    AddBody(bodyId, name, fileName, description := "") {
        bid := Trim(bodyId)
        if (bid = "")
            return EditResult.Fail("본문 ID 를 입력하세요.")
        if (StrCompare(bid, "NONE", false) = 0)
            return EditResult.Fail("NONE 은 '본문 없음' 을 뜻하는 예약어입니다. 다른 ID 를 쓰세요.")
        if (this.BodyIndexById(bid) > 0)
            return EditResult.Fail("이미 있는 본문 ID 입니다: " . bid)
        fn := Trim(fileName)
        if (fn = "")
            return EditResult.Fail("본문 파일 이름을 입력하세요.")

        bod := this._MakeBody(bid, Trim(name), fn, Trim(description), "1")
        if (!bod.IsSafeRelativePath)
            return EditResult.Fail("bodies 폴더 밖을 가리키는 파일 이름입니다: " . fn)

        this._Push()
        this._bodies.Push(bod)
        return EditResult.Done(bid . " 본문을 등록했습니다.", { Index: this._bodies.Length })
    }

    UpdateBody(bodyId, fields) {
        idx := this.BodyIndexById(bodyId)
        if (idx = 0)
            return EditResult.Fail("없는 본문 ID 입니다: " . Trim(bodyId))
        cur := this._bodies[idx]
        f := this._AsMap(fields)
        merged := RowMapper.Dehydrate(cur, BodyTemplate)
        for k, v in f
            merged[k] := v

        ; ID 는 여기서 바꾸지 않는다. RenameBodyId 가 참조까지 함께 바꾼다.
        merged["body_id"] := cur.BodyId
        if (Trim(merged["file_name"]) = "")
            return EditResult.Fail("본문 파일 이름을 입력하세요.")

        cand := this._Rehydrate(BodyTemplate, merged, cur)
        if (!cand.IsSafeRelativePath)
            return EditResult.Fail("bodies 폴더 밖을 가리키는 파일 이름입니다: " . Trim(merged["file_name"]))

        this._Push()
        this._bodies[idx] := cand
        return EditResult.Done("고쳤습니다.", { Index: idx })
    }

    RenameBodyId(oldId, newId) {
        src := Trim(oldId)
        dst := Trim(newId)
        if (dst = "")
            return EditResult.Fail("새 본문 ID 를 입력하세요.")
        if (StrCompare(dst, "NONE", false) = 0)
            return EditResult.Fail("NONE 은 '본문 없음' 을 뜻하는 예약어입니다. 다른 ID 를 쓰세요.")
        idx := this.BodyIndexById(src)
        if (idx = 0)
            return EditResult.Fail("없는 본문 ID 입니다: " . src)
        if (StrCompare(src, dst, true) = 0)
            return EditResult.Fail("같은 ID 입니다.")
        if (StrCompare(src, dst, false) != 0 && this.BodyIndexById(dst) > 0)
            return EditResult.Fail("이미 있는 본문 ID 입니다: " . dst)

        this._Push()
        cur := this._bodies[idx]
        merged := RowMapper.Dehydrate(cur, BodyTemplate)
        merged["body_id"] := dst
        this._bodies[idx] := this._Rehydrate(BodyTemplate, merged, cur)

        refs := 0
        for e in this.BodyUsage(src) {
            m2 := RowMapper.Dehydrate(e.Row, MenuRow)
            m2["body_id"] := dst
            this._menus[e.Index] := this._Rehydrate(MenuRow, m2, e.Row)
            refs++
        }
        return EditResult.Done(src . " -> " . dst . " 로 바꿨습니다. 메뉴 참조 " . refs
            . "줄을 함께 고쳤습니다.", { Changed: refs })
    }

    DeleteBody(bodyId) {
        bid := Trim(bodyId)
        idx := this.BodyIndexById(bid)
        if (idx = 0)
            return EditResult.Fail("없는 본문 ID 입니다: " . bid)

        usage := this.BodyUsage(bid)
        if (usage.Length > 0) {
            return EditResult.Fail(bid . " 는 메뉴 " . usage.Length
                . "곳에서 쓰고 있어 지울 수 없습니다. 먼저 그 줄의 본문을 바꿔주세요.", this._UsageLines(usage))
        }

        this._Push()
        this._bodies.RemoveAt(idx)
        return EditResult.Done(bid . " 본문 등록을 지웠습니다. HTML 파일은 그대로 남습니다.")
    }

    ; ==========================================================================
    ; 내부 도우미
    ; ==========================================================================

    ; 행 객체는 **고치지 않고 갈아 끼운다.** 그래서 되돌리기가 배열 복사만으로 된다.
    ; 추가 열(ExtraColumns)과 원본 위치는 그대로 물려준다.
    _Rehydrate(cls, merged, origin := "") {
        raw := Map()
        raw.CaseSense := "Off"
        for k, v in merged
            raw[k] := v
        if (IsObject(origin) && origin.HasProp("ExtraColumns") && origin.ExtraColumns is Map) {
            for k, v in origin.ExtraColumns {
                if !raw.Has(k)
                    raw[k] := v
            }
        }
        srcFile := cls.TableName
        if (IsObject(origin)) {
            try {
                if (origin.SourceFile != "")
                    srcFile := origin.SourceFile
            }
            try raw["__line"] := origin.SourceLine
        }
        return RowMapper.Hydrate(cls, raw, srcFile)
    }

    _MakeMenuRow(f) {
        raw := Map()
        raw.CaseSense := "Off"
        for field in MenuRow.Schema
            raw[field.col] := f.Has(field.col) ? Trim(f[field.col]) : field.default
        ; 스키마에 없는 칸도 넘겨준다 (손으로 추가한 메모 열)
        for k, v in f {
            if !raw.Has(k)
                raw[k] := v
        }
        if (Trim(raw["enabled"]) = "")
            raw["enabled"] := "1"
        return RowMapper.Hydrate(MenuRow, raw, MenuRow.TableName)
    }

    _MakeLevel(seq, name, enabled, origin := "") {
        merged := Map()
        merged.CaseSense := "Off"
        merged["seq"] := String(Trim(seq))
        merged["level_name"] := Trim(name)
        merged["enabled"] := (Trim(enabled) = "") ? "1" : Trim(enabled)
        return this._Rehydrate(ApprovalLevel, merged, origin)
    }

    _MakeRecipient(gid, email, personName, note, enabled) {
        merged := Map()
        merged.CaseSense := "Off"
        merged["group_id"] := gid
        merged["email"] := email
        merged["person_name"] := personName
        merged["note"] := note
        merged["enabled"] := enabled
        return this._Rehydrate(RecipientEntry, merged, "")
    }

    _MakeBody(bid, name, fileName, description, enabled) {
        merged := Map()
        merged.CaseSense := "Off"
        merged["body_id"] := bid
        merged["body_name"] := name
        merged["file_name"] := fileName
        merged["description"] := description
        merged["enabled"] := enabled
        return this._Rehydrate(BodyTemplate, merged, "")
    }

    _AsMap(fields) {
        m := Map()
        m.CaseSense := "Off"
        if (fields is Map) {
            for k, v in fields
                m[k] := v
        } else if IsObject(fields) {
            for k, v in fields.OwnProps()
                m[k] := v
        }
        return m
    }

    ; 같은 seq · 같은 level1 안의 같은 level2. skipIndex 는 자기 자신이다.
    _FindDuplicate(seq, level1, level2, skipIndex) {
        l2 := Trim(level2)
        if (l2 = "" || l2 = MenuRow.SeparatorToken)
            return 0
        if (Trim(level1) = MenuRow.SeparatorToken)
            return 0
        wantSeq := String(Trim(seq))
        for idx, mrow in this._menus {
            if (idx = skipIndex)
                continue
            if (String(mrow.Seq) != wantSeq)
                continue
            if (StrCompare(Trim(mrow.Level1), Trim(level1), false) != 0)
                continue
            if (StrCompare(Trim(mrow.Level2), l2, false) = 0)
                return idx
        }
        return 0
    }

    _LastIndexOfSeq(seq) {
        want := String(Trim(seq))
        at := 0
        for idx, mrow in this._menus {
            if (String(mrow.Seq) = want)
                at := idx
        }
        return at
    }

    _SplitTokens(cell) {
        out := []
        for part in StrSplit(Trim(cell), Chr(59)) {
            t := Trim(part)
            if (t != "")
                out.Push(t)
        }
        return out
    }

    _HasToken(cell, token) {
        want := Trim(token)
        if (want = "")
            return false
        for t in this._SplitTokens(cell) {
            if (StrCompare(t, want, false) = 0)
                return true
        }
        return false
    }

    ; 토큰 단위로만 바꾼다. 부분 문자열을 바꾸면 Team_A 를 고치다가
    ; Team_AX 까지 망가진다.
    _ReplaceToken(cell, oldToken, newToken) {
        parts := this._SplitTokens(cell)
        if (parts.Length = 0)
            return Trim(cell)
        out := []
        for t in parts
            out.Push((StrCompare(t, Trim(oldToken), false) = 0) ? Trim(newToken) : t)
        joined := ""
        for t in out
            joined .= (joined = "" ? "" : Chr(59)) . t
        return joined
    }

    _UsageLines(usage) {
        lines := []
        shown := 0
        for u in usage {
            if (shown >= 12) {
                lines.Push("... 외 " . (usage.Length - shown) . "곳")
                break
            }
            col := (u.Column = "to_groups") ? "받는 사람" : (u.Column = "cc_groups" ? "참조" : "본문")
            lines.Push(this.DescribeRow(u.Row) . "  [" . col . "]")
            shown++
        }
        return lines
    }
}
