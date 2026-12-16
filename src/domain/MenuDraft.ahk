#Requires AutoHotkey v2.0

; ==============================================================================
; src/domain/MenuDraft.ahk
; L1 순수 도메인: 메뉴 표의 **편집 사본**. 파일 · GUI · OS 를 부르지 않는다.
; 설계: docs/design/menu-editor.md §4.1 (계약) · §2 (화면 규칙) · §3.4 (받는 사람 판정) · §3.11 (예시 줄)
;
; 하는 일
;   - 누름 횟수 · 메뉴 · 본문 표의 깊은 사본을 들고 고친다. 원본(돌고 있는 설정)은 건드리지 않는다
;   - 그룹 표의 사본(GroupDraft)을 함께 든다 - 메뉴와 그룹이 한 번에 검사되고 한 번에 적용된다
;   - 만들 때의 모습과 비교해 무엇이 바뀌었는지 답한다 (노란 칸 · 상태 줄 · 적용할 것이 있는가)
;   - 칸마다 틀린 곳을 찾는다 (빨간 칸)
; 하지 않는 일
;   - 저장 · 차이 확인 창 (L2 SettingsChanges · TableDiff), 무엇을 어떻게 보일지 (MenuTableView), 칠하기 (L3)
;
; 규칙은 새로 만들지 않고 나눠 쓴다: 항목 나누기 ModelUtil.SplitTokens, 받는 사람 칸 판정
; Catalog.ClassifyRecipientToken, 같은 메뉴 이름 Catalog.MenuNameSense, 중복 자리 Catalog.MenuSlotTaken,
; 동작이 쓰는 칸 ActionRegistry.UsesRecipients · UsesBody.
;
; ★ 이름 충돌 주의 (ARCHITECTURE.md §5 의 2번): 지역변수에 클래스 이름(Catalog · Lang …)을 쓰지 않는다.
; ★ AHK 의 = · == 는 **한쪽이라도 진짜 숫자면 숫자로** 비교한다 (1 == "01"). 화면은 번호를 숫자로 주기도 하므로
;   칸 글자 · 누름 횟수는 MenuDraft._Same (늘 글자로) 으로 본다.
; ==============================================================================

class MenuDraft {
    ; 칸 이름 -> MenuRow 속성. run 은 동작에 따라 BodyId 또는 Target 이다 (_FieldOf).
    ; 화면에 보이는 **순서**는 여기가 아니라 MenuTableView.Columns 하나에 있다.
    static Fields := Map("level1", "Level1", "level2", "Level2", "action", "Action"
        , "to_groups", "ToGroups", "to_emails", "ToEmails", "cc_groups", "CcGroups", "cc_emails", "CcEmails"
        , "run", "", "enabled", "Enabled")

    ; 화면에서 고를 수 없는 동작 (SPEC §6.3). 이미 있는 줄은 보이되 동작 · 입력/실행 칸을 고칠 수 없다.
    static LockedAction := "runcommand"
    static NoBody := "NONE"

    _levels := []           ; [ApprovalLevel]
    _items := []            ; 표에 적히는 순서. [{ Id, Row, Start, IsNew }]  Start = 만들 때의 모습
    _bodies := []           ; [BodyTemplate]
    _groups := ""           ; GroupDraft (그룹 표)
    _nextId := 1
    _base := Map()          ; Id -> { Seq, Pos }  (기준에 있던 줄)
    _baseLevels := []       ; 만들 때의 누름 횟수 · 본문 표 (비교용 사본)
    _baseBodies := []
    _baseText := ""         ; 만들 때의 세 표를 글자 하나로 (_TablesText) - 바뀐 것이 있는가의 기준. 그룹 표는 GroupDraft 가 따로 든다
    _bodyPlans := Map()     ; 본문 ID -> 부르는 쪽(L2 · L3)이 맡긴 HTML 파일 결정
    _touched := Map()       ; 사람이 직접 옮긴 줄 Id
    _seedId := 0
    _autoGroup := ""        ; 예시 줄에서 앱이 자동으로 뺀 그룹 칸의 글자 ("" = 없음)
    _rowCache := Map()      ; 누름 횟수 -> [_items 의 위치]
    _movedCache := Map()    ; 누름 횟수 -> Map(Id -> true)
    BaseStamp := ""

    ; 네 표와 baseStamp 는 **같은 읽기**에서 온 것이어야 한다.
    __New(inLevels, inMenus, inBodies, baseStamp := "", inGroups := "") {
        this.BaseStamp := (baseStamp is Map) ? baseStamp.Clone() : baseStamp
        this._groups := GroupDraft(inGroups is Array ? inGroups : [])
        this._bodyPlans.CaseSense := "Off"
        for lvl in inLevels {
            this._levels.Push(MenuDraft._CloneRow(lvl))
            this._baseLevels.Push(MenuDraft._CloneRow(lvl))
        }
        for bod in inBodies {
            this._bodies.Push(MenuDraft._CloneRow(bod))
            this._baseBodies.Push(MenuDraft._CloneRow(bod))
        }
        posOf := Map()
        for mrow in inMenus {
            item := this._NewItem(MenuDraft._CloneRow(mrow), false)
            this._items.Push(item)
            key := MenuDraft.SeqKey(mrow.Seq)
            posOf[key] := posOf.Get(key, 0) + 1
            this._base[item.Id] := { Seq: key, Pos: posOf[key] }
        }
        this._baseText := this._TablesText()
    }

    ; 누름 횟수의 열쇠. 표에는 글자로, 화면에서는 숫자로 온다.
    static SeqKey(seq) => Trim(String(seq))

    ; --------------------------------------------------------------------------
    ; 1. 읽기 (돌려주는 줄은 전부 사본)
    ; --------------------------------------------------------------------------

    ; 번호 순서. 누름 횟수 표에 없고 메뉴에만 있는 번호도 준다 - 숨기면 고칠 수가 없다 (EditSession.SeqList 와 같다).
    Seqs() {
        out := []
        for n in EditSession(this._levels, this._Rows(), [], []).SeqList()
            out.Push(String(n))
        return out
    }

    Levels() {
        out := []
        for lvl in this._levels
            out.Push(MenuDraft._CloneRow(lvl))
        return out
    }

    Bodies() {
        out := []
        for bod in this._bodies
            out.Push(MenuDraft._CloneRow(bod))
        return out
    }

    Groups => this._groups

    ; 그룹 목록 (왼쪽 표). 그룹 표의 이름들 다음에, 메뉴에만 적힌 이름 가운데 주소가 필요한 것.
    ;   [{ GroupId, Count, Active, UsedCount, Pending }]
    ;   UsedCount: 그 이름을 적은 **메뉴 줄 수** - 한 줄이 받는 사람과 참조에 다 써도 1, 구분선은 세지 않고 꺼진 줄은 센다.
    ;   Pending  : 켜진 주소가 없어서 그 그룹을 쓰는 메뉴가 전달되지 않는다 (Catalog.PendingGroups - 검증 경고와 같은 목록).
    GroupList() {
        rows := this._Published()
        uses := Map(), waiting := Map()
        uses.CaseSense := "Off", waiting.CaseSense := "Off"
        for mrow in rows {
            if mrow.IsSeparator
                continue
            inRow := Map()
            inRow.CaseSense := "Off"
            for cell in [mrow.ToGroups, mrow.CcGroups] {
                for one in ModelUtil.SplitTokens(cell)
                    inRow[one] := true
            }
            for name in inRow
                uses[name] := uses.Get(name, 0) + 1
        }
        pending := Catalog([], rows, this._groups.FilledRows(), []).PendingGroups()
        for one in pending
            waiting[one.GroupId] := true
        out := []
        for name in this._groups.Names()
            out.Push({ GroupId: name, Count: this._groups.RowCount(name), Active: this._groups.ActiveCount(name)
                , UsedCount: uses.Get(name, 0), Pending: waiting.Has(name) })
        for one in pending {
            if !this._groups.Has(one.GroupId)
                out.Push({ GroupId: one.GroupId, Count: 0, Active: 0, UsedCount: uses.Get(one.GroupId, 0), Pending: true })
        }
        return out
    }

    LevelName(seq) {
        i := this._LevelIndex(seq)
        return i ? this._levels[i].Name : ""
    }

    ; 누름 횟수 표에 있는 번호인가. Seqs() 는 메뉴에만 남은 번호도 주는데, 거기에는 줄을 더하거나 복사할 수 없다.
    HasLevel(seq) => (this._LevelIndex(seq) > 0)
    _NeedLevel(seq) {
        if !this.HasLevel(seq)
            throw ValueError("No such level.", -1, String(seq))
    }

    RowCount(seq) => this._At(seq).Length

    RowsOf(seq) {
        out := []
        for at in this._At(seq)
            out.Push(MenuDraft._CloneRow(this._items[at].Row))
        return out
    }

    Row(seq, i) => MenuDraft._CloneRow(this._Item(seq, i).Row)

    ; 줄의 번호표. 옮겨도 바뀌지 않으므로 화면이 고른 줄을 기억할 때 쓴다.
    IdOf(seq, i) => this._Item(seq, i).Id

    ; Id 의 지금 자리. 없으면 0.
    IndexOf(seq, id) {
        for i, at in this._At(seq) {
            if (this._items[at].Id = id)
                return i
        }
        return 0
    }

    ; 팝업이 1단을 보이는 순서 (그 1단의 켜진 줄 가운데 처음 나오는 줄의 자리). 셈은 엔진이 한다.
    Level1Order(seq) => Catalog([], this.RowsOf(seq), [], []).Level1Names(MenuDraft.SeqKey(seq))

    ; [1단 이름 바꾸기] 가 고르게 할 1단들. 팝업에 안 나오는 것(꺼진 줄 · 2단 구분선뿐인 1단)도 준다 - RenameLevel1 이
    ;   다루는 것과 같다. 같은 묶음의 철자가 여럿이면 처음 나온 것.
    Level1Choices(seq) {
        seen := Catalog.MenuNameMap()
        out := []
        for at in this._At(seq) {
            mrow := this._items[at].Row
            name := Trim(mrow.Level1)
            if (mrow.IsGroupSeparator || name = "" || seen.Has(name))
                continue
            seen[name] := true
            out.Push(name)
        }
        return out
    }

    ; 칸에 적힌 값. 동작은 정규화한 이름, 사용은 "1" · "0", 빈 본문은 NONE (같은 뜻이다).
    ; 동작이 쓰지 않는 칸은 "" 이다 - 값은 남아 있다 (동작을 되돌리면 다시 보인다).
    CellText(seq, i, col) => MenuDraft._Value(this._Item(seq, i).Row, col)

    ; 이 줄의 동작이 그 칸을 쓰는가. 1단 구분선은 아무 칸도, 2단 구분선은 1단만 쓴다.
    CellUsed(seq, i, col) => MenuDraft._Uses(this._Item(seq, i).Row, col)

    ; 칸마다 고칠 수 있는가 · 무엇으로 입력하는가. 화면은 이 답대로 입력 칸을 띄울 뿐 동작 이름을 보지 않는다.
    ; { Editable, Input: "text" | "choice" | "toggle" | "none", Choices } - Choices 는 저장되는 값이다.
    CellSpec(seq, i, col) {
        mrow := this._Item(seq, i).Row
        locked := (mrow.ActionName = MenuDraft.LockedAction && (col = "action" || col = "run"))
        if (locked || !MenuDraft._Uses(mrow, col))
            return { Editable: false, Input: "none", Choices: [] }
        if (col = "action")
            return { Editable: true, Input: "choice", Choices: MenuDraft.ActionChoices() }
        if (col = "run" && MenuDraft._FieldOf(mrow, "run") = "BodyId")
            return { Editable: true, Input: "choice", Choices: this.BodyChoices() }
        return { Editable: true, Input: (col = "enabled") ? "toggle" : "text", Choices: [] }
    }

    static ActionChoices() {
        out := []
        for name in ActionRegistry.Names() {
            if (name != MenuDraft.LockedAction)
                out.Push(name)
        }
        return out
    }

    ; 고를 수 있는 본문: 켜진 본문 + NONE
    BodyChoices() {
        out := []
        for bod in this._bodies {
            if (bod.IsEnabled && Trim(bod.BodyId) != "" && StrCompare(Trim(bod.BodyId), MenuDraft.NoBody, false) != 0)
                out.Push(Trim(bod.BodyId))
        }
        out.Push(MenuDraft.NoBody)
        return out
    }

    ; 화면에 보이는 줄 번호 01 02 … (100줄부터 세 자리). 저장하는 값이 아니다 (SPEC §5.8).
    static RowNo(i, total) => Format("{:0" . Max(2, StrLen(String(total))) . "}", i)

    ; --------------------------------------------------------------------------
    ; 2. 칸 고치기
    ; --------------------------------------------------------------------------

    ; 돌려주는 것: 바뀐 칸 이름 배열 (그대로면 빈 배열). 한 칸보다 많이 바뀌는 경우는 예시 줄 하나다 (§3.11 D19).
    ; 고칠 수 없는 칸 · 고를 수 없는 값은 던진다.
    SetCell(seq, i, col, text) {
        item := this._Item(seq, i)
        mrow := item.Row
        if !this.CellSpec(seq, i, col).Editable
            throw ValueError("This cell cannot be edited.", -1, col)
        value := ModelUtil.NormalizeToken(text)
        if ((col = "level1" || col = "level2") && StrCompare(value, MenuRow.SeparatorToken, false) = 0)
            throw I18n.Err("dom.drNameSep")
        if (col = "enabled")
            value := ModelUtil.ParseBool(value, true) ? "1" : "0"
        if (col = "action") {
            value := ActionRegistry.NormalizeName(value)
            if !MenuDraft._Has(MenuDraft.ActionChoices(), value)
                throw ValueError("This action cannot be chosen.", -1, value)
        }
        field := MenuDraft._FieldOf(mrow, col)
        if (field = "BodyId" && (value = "" || StrCompare(value, MenuDraft.NoBody, false) = 0))
            value := MenuDraft.NoBody
        if MenuDraft._Same(MenuDraft._Value(mrow, col), value)
            return []

        ; 뜻이 처음과 같아지면 처음 글자로 되돌린다 (TRUE -> 0 -> 1 이 "바뀜" 으로 남지 않게).
        ; ★ 처음 동작이 **그 칸을 쓰던 줄만** 견준다. 쓰지 않던 칸은 글자가 남아 있어도 _Value 가 "" 라서, 전달로 바꾼
        ;   URL 줄의 받는 사람을 비우면 "처음과 같다" 며 옛 받는 사람을 도로 넣었다 (네온 코드 5라운드).
        back := MenuDraft._Uses(item.Start, col) && MenuDraft._FieldOf(item.Start, col) = field
            && MenuDraft._Same(MenuDraft._Value(item.Start, col), value)
        mrow.%field% := back ? item.Start.%field% : value
        this._movedCache := Map()       ; 똑같은 줄끼리의 자리 나누기가 내용에 달려 있다 (_MovedIds)
        changed := [col]
        if (item.Id = this._seedId)
            this._FollowSeedRule(item, col, changed)
        return changed
    }

    ; 예시 줄(§3.11): 주소를 넣으면 자리 표시 그룹을 함께 빼고, 주소를 다시 비우면 되돌린다.
    ;   앱이 뺀 기록은 사람이 그룹 칸을 직접 고치면 지운다 - 사람이 지운 그룹을 앱이 되살리지 않게.
    ;   받는 사람을 쓰지 않는 동작으로 바꾼 동안은 기록을 두되 답하지 않는다 (AutoRemovedGroup) - 되돌리면 이어진다.
    _FollowSeedRule(item, col, changed) {
        mrow := item.Row
        if (col = "to_groups") {
            this._autoGroup := ""
            return
        }
        if (col != "to_emails")
            return
        groups := ModelUtil.SplitTokens(mrow.ToGroups)
        mails := ModelUtil.SplitTokens(mrow.ToEmails)
        if (mails.Length = 0) {
            if (groups.Length = 0 && this._autoGroup != "") {
                mrow.ToGroups := this._autoGroup
                this._autoGroup := ""
                changed.Push("to_groups")
            }
            return
        }
        for one in mails {
            if (this._Classify("emails", one).Class != "email")
                return
        }
        if (groups.Length = 1 && StrCompare(groups[1], FirstSetup.GroupId, false) = 0
            && this._Classify("groups", groups[1]).Class = "pending") {
            this._autoGroup := mrow.ToGroups
            mrow.ToGroups := ""
            changed.Push("to_groups")
        }
    }

    ; 첫 세팅 화면이 짚은 줄 하나 (FirstSetup.Target). 규칙은 이 Id 의 줄에만 걸린다 - 복사한 줄은 새 Id 다.
    MarkSeedRow(id) {
        this._seedId := this._base.Has(id) ? id : 0
        this._autoGroup := ""
    }
    SeedRowId() => this._seedId

    ; 예시 줄에서 앱이 자동으로 뺀 그룹 이름 ("" = 없음). [적용] 때 그 그룹에 주소가 생겼는지 다시 묻는 데 쓴다.
    ;   칸의 글자("FirstRecipient;")가 아니라 그룹 이름이다.
    AutoRemovedGroup() {
        for item in this._items {
            if (item.Id = this._seedId && !ActionRegistry.UsesRecipients(item.Row.ActionName))
                return ""
        }
        names := ModelUtil.SplitTokens(this._autoGroup)
        return names.Length ? names[1] : ""
    }

    ; (누름 횟수, 1단, 2단) 의 켜진 줄 Id. 팝업이 같은 이름을 합치면 뒤의 줄이 실행되므로 뒤의 것을 준다. 없으면 0.
    EnabledRowId(seq, level1, level2) {
        found := 0
        for at in this._At(seq) {
            mrow := this._items[at].Row
            if (mrow.IsEnabled && mrow.IsActionable && MenuDraft._SameName(mrow.Level1, level1) && MenuDraft._SameName(mrow.Level2, level2))
                found := this._items[at].Id
        }
        return found
    }

    ; --------------------------------------------------------------------------
    ; 3. 줄 더하기 · 지우기 · 옮기기
    ; --------------------------------------------------------------------------

    ; afterIndex 줄 아래에 넣는다. 0 이나 없는 자리면 끝. 돌려주는 것: 새 줄의 자리.
    ; 전달 줄이고, 바로 위에서 가장 가까운 1단 이름을 이어받는다.
    AddRow(seq, afterIndex := 0) {
        above := ""
        at := this._At(seq)
        i := this._InsertAfter(seq, afterIndex)
        while (i >= 1 && above = "") {
            mrow := this._items[at[i]].Row
            if !mrow.IsGroupSeparator
                above := Trim(mrow.Level1)
            i--
        }
        return this._Insert(seq, afterIndex, MenuDraft._MakeRow(seq, above, "", "forward", MenuDraft.NoBody))
    }

    AddSeparator(seq, afterIndex := 0) {
        return this._Insert(seq, afterIndex, MenuDraft._MakeRow(seq, MenuRow.SeparatorToken, "", "", ""))
    }

    ; 돌려주는 것: 지운 줄 수 (없는 번호 · 겹친 번호는 세지 않는다)
    DeleteRows(seq, indexes) {
        at := this._At(seq)
        gone := Map()
        for i in indexes {
            if (i >= 1 && i <= at.Length)
                gone[this._items[at[i]].Id] := true
        }
        this._Drop(gone)
        return gone.Count
    }

    ; 그 줄을 newIndex 자리로. 화면의 번호 그대로("02")도 받는다. 끝보다 크면 맨 끝, 1 이상의 정수가 아니면 그대로.
    ; 돌려주는 것: 옮긴 뒤의 자리.
    MoveTo(seq, i, newIndex) {
        item := this._Item(seq, i)
        if !RegExMatch(String(newIndex), "^\s*0*([1-9][0-9]*)\s*$", &hit)
            return i
        at := this._At(seq)
        want := hit[1]
        to := (StrLen(want) > 9) ? at.Length : Min(Integer(want), at.Length)
        if (to = i)
            return i
        ; 이 누름 횟수의 줄들이 차지한 자리(at)는 그대로 두고 그 안에서만 순서를 바꾼다 -
        ; 표에 섞여 있는 다른 누름 횟수의 줄은 움직이지 않는다.
        mine := []
        for pos in at
            mine.Push(this._items[pos])
        mine.RemoveAt(i)
        mine.InsertAt(to, item)
        for k, pos in at
            this._items[pos] := mine[k]
        this._touched[item.Id] := true
        this._Moved()
        return to
    }

    MoveBy(seq, i, delta) => this.MoveTo(seq, i, Max(1, i + delta))

    ; --------------------------------------------------------------------------
    ; 4. 누름 횟수
    ; --------------------------------------------------------------------------

    ; 마지막 누름 횟수의 번호 ("" = 하나도 없다). 아래 두 까닭의 글자와 [삭제] 확인에 쓴다.
    LastLevelSeq() {
        last := this._LastLevel()
        return last ? MenuDraft.SeqKey(this._levels[last].Seq) : ""
    }

    ; 누름 횟수를 더할 수 없는 까닭의 글자 키 ({1} = LastLevelSeq). 더할 수 있으면 "". 마지막 번호가 꺼져 있으면 그다음 번호를 더해도
    ;   켜진 번호가 이어지지 않아 적용이 거절된다 (검증 [오류 4]).
    AddLevelProblem() {
        last := this._LastLevel()
        return (!last || this._LevelOn(this._levels[last].Seq)) ? "" : "dom.drAddLevelOff"
    }

    ; 마지막 번호 + 1 을 더한다. 줄은 없다. 돌려주는 것: 새 번호.
    AddLevel(name) {
        value := MenuDraft._LevelNameOrThrow(name)
        last := this._LastLevel()
        why := this.AddLevelProblem()
        if (why != "")
            throw I18n.Err(why, this._levels[last].Seq)
        seq := String((last ? this._levels[last].SeqNumber : 0) + 1)
        this._levels.Push(RowMapper.Hydrate(ApprovalLevel, Map("seq", seq, "level_name", value, "enabled", "1"), ApprovalLevel.TableName))
        return seq
    }

    RenameLevel(seq, name) {
        value := MenuDraft._LevelNameOrThrow(name)
        i := this._LevelIndex(seq)
        if !i
            throw ValueError("No such level.", -1, String(seq))
        this._levels[i].Name := value
    }

    ; 마지막 누름 횟수를 지울 수 없는 까닭의 글자 키. 지울 수 있으면 "".
    ;   번호가 1부터 이어져야 하므로 마지막 것만 지운다. 지운 **뒤**의 사본에 켜진 누름 횟수와 실행할 메뉴가 남아야 한다.
    LastLevelProblem() {
        last := this._LastLevel()
        if !last
            return "dom.drLastLevel"
        open := Map()
        for lvl in this._levels {
            if (lvl.IsEnabled && lvl.SeqNumber != this._levels[last].SeqNumber)
                open[MenuDraft.SeqKey(lvl.Seq)] := true
        }
        if (open.Count = 0)
            return "dom.drLastLevel"
        for item in this._items {
            if (item.Row.IsEnabled && item.Row.IsActionable && open.Has(MenuDraft.SeqKey(item.Row.Seq)))
                return ""
        }
        return "dom.drLastMenu"
    }
    CanDeleteLastLevel() => (this.LastLevelProblem() = "")

    ; 돌려주는 것: 함께 지운 줄 수
    DeleteLastLevel() {
        why := this.LastLevelProblem()
        if (why != "")
            throw I18n.Err(why)
        last := this._LastLevel()
        seq := this._levels[last].Seq
        gone := Map()
        for at in this._At(seq)
            gone[this._items[at].Id] := true
        kept := []                      ; 같은 번호의 꺼진 줄이 따로 있으면 함께 지운다
        for lvl in this._levels {
            if !MenuDraft._Same(MenuDraft.SeqKey(lvl.Seq), MenuDraft.SeqKey(seq))
                kept.Push(lvl)
        }
        this._levels := kept
        this._Drop(gone)
        return gone.Count
    }

    ; --------------------------------------------------------------------------
    ; 5. 1단 이름 바꾸기 (§2.7)
    ;   같은 이름 = 팝업이 한 묶음으로 보이는 것 (Catalog.MenuNameSense). 꺼진 줄 · 2단 구분선도 함께 바꾼다 -
    ;   빼면 켤 때, 또는 구분선만, 옛 이름의 묶음에 홀로 남는다. 1단 구분선은 이름이 아니므로 건너뛴다.
    ; --------------------------------------------------------------------------

    ; 바꿀 수 없는 까닭의 글자 키. 바꿀 수 있으면 "". 대소문자만 바꾸는 것은 된다.
    static Level1NameProblem(oldName, newName) {
        value := ModelUtil.NormalizeToken(newName)
        if (value = "")
            return "dom.drNoLevel1"
        if (StrCompare(value, MenuRow.SeparatorToken, false) = 0)
            return "dom.drNameSep"
        if MenuDraft._Same(value, Trim(oldName))
            return "dom.drNameSame"
        if Catalog.MenuNameTooLong(value)
            return "dom.drNameLong"
        return ""
    }

    ; 대화상자가 그대로 보이는 셈.
    ;   Here · All     : 바뀌는 줄 수 (구분선은 빼고 센다) - 지금 누름 횟수 / 모든 누름 횟수
    ;   MergesWith     : 새 이름이 이미 있는 다른 1단이면 그 이름 ("" = 합쳐지지 않음)
    ;   NewDuplicates  : 바꾼 뒤 새로 겹치는 (빨간 칸이 되는) 줄 수
    ; 뒤의 둘은 바꿀 범위(allSeqs)에 따라 달라진다.
    Level1RenameScope(seq, oldName, newName, allSeqs := false) {
        key := MenuDraft.SeqKey(seq)
        value := ModelUtil.NormalizeToken(newName)
        out := { Here: 0, All: 0, MergesWith: "", NewDuplicates: 0 }
        touched := Map()
        for item in this._items {
            if !MenuDraft._IsLevel1(item.Row, oldName)
                continue
            mine := MenuDraft.SeqKey(item.Row.Seq)
            if (allSeqs || MenuDraft._Same(mine, key))
                touched[mine] := true
            if item.Row.IsSeparator
                continue
            out.All += 1
            if MenuDraft._Same(mine, key)
                out.Here += 1
        }
        ; 새 이름을 아직 안 적었다 - 줄 수만 답한다
        if (value = "" || StrCompare(value, MenuRow.SeparatorToken, false) = 0)
            return out
        before := Map(), after := Map()
        for item in this._items {
            mrow := item.Row
            mine := MenuDraft.SeqKey(mrow.Seq)
            if !touched.Has(mine)
                continue
            renamed := MenuDraft._IsLevel1(mrow, oldName)
            if (out.MergesWith = "" && !renamed && MenuDraft._IsLevel1(mrow, value))
                out.MergesWith := Trim(mrow.Level1)
            if (!mrow.IsEnabled || !mrow.IsActionable)
                continue
            if Catalog.MenuSlotTaken(before, { Seq: mine, Level1: mrow.Level1, Level2: mrow.Level2 })
                out.NewDuplicates -= 1
            if Catalog.MenuSlotTaken(after, { Seq: mine, Level1: renamed ? value : mrow.Level1, Level2: mrow.Level2 })
                out.NewDuplicates += 1
        }
        return out
    }

    ; 돌려주는 것: 글자가 실제로 바뀐 줄 수
    RenameLevel1(seq, oldName, newName, allSeqs := false) {
        why := MenuDraft.Level1NameProblem(oldName, newName)
        if (why != "")
            throw I18n.Err(why, Catalog.MenuNameLimit)
        key := MenuDraft.SeqKey(seq)
        value := ModelUtil.NormalizeToken(newName)
        n := 0
        for item in this._items {
            if (!MenuDraft._IsLevel1(item.Row, oldName) || MenuDraft._Same(item.Row.Level1, value))
                continue
            if (!allSeqs && !MenuDraft._Same(MenuDraft.SeqKey(item.Row.Seq), key))
                continue
            item.Row.Level1 := value
            n++
        }
        this._movedCache := Map()
        return n
    }

    ; --------------------------------------------------------------------------
    ; 6. 다른 누름 횟수에서 복사 (§2.3)
    ;   **적용될 모습**(_PublishedRow)을 복사한다 - 보이지 않는 칸에 적다 만 글자가 복사본을 타고 표에 들어가지 않게.
    ;   rules = { ToFrom, ToTo, CcAdd, BodyFrom, BodyTo } (없는 것은 안 쓴다). 왼쪽과 오른쪽이 같거나 비었으면 안 쓴다.
    ; --------------------------------------------------------------------------

    ; 줄마다 { Index, Row, Exists, Result, Changed }. Result = 규칙을 입힌 줄. 미리보기와 복사가 같은 계산을 쓴다.
    ;   Exists: 옮겨 갈 누름 횟수에 같은 (1단, 2단) 이 이미 있다 - 검증 [오류 6] 과 같은 조건.
    ;   옮겨 갈 누름 횟수가 표에 없으면 CopyFrom 과 똑같이 거절한다 (HasLevel 로 먼저 묻는다).
    CopyCandidates(srcSeq, dstSeq, rules := "") {
        this._NeedLevel(dstSeq)
        slots := Map()
        for at in this._At(dstSeq) {
            mrow := this._items[at].Row
            if (mrow.IsEnabled && mrow.IsActionable)
                Catalog.MenuSlotTaken(slots, { Seq: "dst", Level1: mrow.Level1, Level2: mrow.Level2 })
        }
        out := []
        for i, at in this._At(srcSeq) {
            mrow := this._PublishedRow(this._items[at])
            made := this._Copied(mrow, dstSeq, rules)
            exists := false
            if (made.IsEnabled && made.IsActionable)
                exists := MenuDraft._SlotHas(slots, "dst", made)
            out.Push({ Index: i, Row: MenuDraft._CloneRow(mrow), Exists: exists, Result: made
                , Changed: !(MenuDraft._Same(made.ToGroups, mrow.ToGroups) && MenuDraft._Same(made.CcGroups, mrow.CcGroups)
                    && MenuDraft._Same(made.BodyId, mrow.BodyId)) })
        }
        return out
    }

    ; 고른 줄을 원래 순서대로 afterIndex 줄 아래에 넣는다 (0 = 끝). 돌려주는 것: 새 줄들의 자리.
    CopyFrom(srcSeq, dstSeq, indexes, afterIndex := 0, rules := "") {
        want := Map()
        for i in indexes
            want[Integer(i)] := true
        made := []
        for i, at in this._At(srcSeq) {
            if want.Has(i)
                made.Push(this._Copied(this._PublishedRow(this._items[at]), dstSeq, rules))
        }
        out := []
        after := this._InsertAfter(dstSeq, afterIndex)
        for mrow in made {
            this._Insert(dstSeq, after, mrow, true)
            after++
            out.Push(after)
        }
        return out
    }

    ; "바꿔서 복사" 의 왼쪽을 미리 채우는 값 = 고른 줄에서 가장 많이 쓰인 것. 같은 수면 먼저 나온 것.
    ;   그 동작이 실제로 쓰는 칸만 센다. ToGroups · Bodies 는 많이 쓰인 순서의 전체 목록이다.
    CopyRuleDefaults(srcSeq, indexes) {
        want := Map()
        for i in indexes
            want[Integer(i)] := true
        groups := [], bodies := []
        for i, at in this._At(srcSeq) {
            mrow := this._items[at].Row
            if (!want.Has(i) || mrow.IsSeparator)
                continue
            if ActionRegistry.UsesRecipients(mrow.ActionName) {
                seen := Map()
                seen.CaseSense := "Off"
                for one in ModelUtil.SplitTokens(mrow.ToGroups) {
                    if !seen.Has(one)
                        groups.Push(one)
                    seen[one] := true
                }
            }
            if ActionRegistry.UsesBody(mrow.ActionName)
                bodies.Push(MenuDraft._BodyOf(mrow))
        }
        groups := MenuDraft._ByUse(groups)
        bodies := MenuDraft._ByUse(bodies)
        return { ToGroup: groups.Length ? groups[1] : "", Body: bodies.Length ? bodies[1] : ""
            , ToGroups: groups, Bodies: bodies }
    }

    _Copied(mrow, dstSeq, rules) {
        made := MenuDraft._CloneRow(mrow)
        made.Seq := MenuDraft.SeqKey(dstSeq)
        made.SourceLine := 0
        if !this._LevelOn(dstSeq)
            made.Enabled := "0"         ; _Insert 와 같다 - 미리보기가 실제와 같아야 한다
        if (!IsObject(rules) || mrow.IsSeparator)
            return made
        if ActionRegistry.UsesRecipients(mrow.ActionName) {
            made.ToGroups := MenuDraft._SwapToken(mrow.ToGroups, MenuDraft._Rule(rules, "ToFrom"), MenuDraft._Rule(rules, "ToTo"))
            made.CcGroups := MenuDraft._AddTokens(mrow.CcGroups, MenuDraft._Rule(rules, "CcAdd"))
        }
        from := MenuDraft._Rule(rules, "BodyFrom"), to := MenuDraft._Rule(rules, "BodyTo")
        if (ActionRegistry.UsesBody(mrow.ActionName) && from != "" && to != ""
            && StrCompare(from, to, false) != 0 && StrCompare(MenuDraft._BodyOf(mrow), from, false) = 0)
            made.BodyId := to
        return made
    }

    static _Rule(rules, name) => HasProp(rules, name) ? Trim(rules.%name%) : ""

    ; 항목 하나를 통째로 바꾼다 (eRole1 을 바꿔도 eRole10 은 그대로). 바뀌는 것이 없으면 글자 그대로.
    static _SwapToken(cell, from, to) {
        if (from = "" || ModelUtil.SplitTokens(to).Length = 0 || StrCompare(from, to, false) = 0)
            return cell
        hit := false
        out := []
        for one in ModelUtil.SplitTokens(cell) {
            if (StrCompare(one, from, false) = 0) {
                hit := true
                for t in ModelUtil.SplitTokens(to)
                    MenuDraft._PushNew(out, t)
            } else
                MenuDraft._PushNew(out, one)
        }
        return hit ? MenuDraft._Join(out) : cell
    }

    ; 없는 항목만 끝에 더한다. 더할 것이 없으면 글자 그대로.
    static _AddTokens(cell, more) {
        out := ModelUtil.SplitTokens(cell)
        n := out.Length
        for one in ModelUtil.SplitTokens(more)
            MenuDraft._PushNew(out, one)
        return (out.Length > n) ? MenuDraft._Join(out) : cell
    }

    static _PushNew(list, token) {
        if !MenuDraft._Has(list, token)
            list.Push(token)
    }

    static _Has(list, token) {
        for one in list {
            if (StrCompare(one, token, false) = 0)
                return true
        }
        return false
    }

    static _Join(list) {
        out := ""
        for one in list
            out .= (out = "" ? "" : Chr(59)) . one
        return out
    }

    ; 많이 나온 순서 (같은 수면 먼저 나온 것이 앞). 대소문자를 가리지 않고 처음 나온 철자를 쓴다.
    static _ByUse(list) {
        counts := Map()
        counts.CaseSense := "Off"
        names := []
        for one in list {
            if !counts.Has(one)
                names.Push(one)
            counts[one] := counts.Get(one, 0) + 1
        }
        out := []
        for one in names {
            k := out.Length + 1
            while (k > 1 && counts[out[k - 1]] < counts[one])
                k--
            out.InsertAt(k, one)
        }
        return out
    }

    ; --------------------------------------------------------------------------
    ; 7. 본문
    ; --------------------------------------------------------------------------

    ; fileName 을 비우면 BodyTemplate.DefaultFileName. HTML 파일은 만들지 않는다 (L2 가 발행 때 만든다).
    ; plan: 그 HTML 을 어떻게 할지 사람이 정한 것 - { Kind: "create" } 또는 { Kind: "use", Path, Stamp } (§2.5).
    ;   "create" 는 적용할 것으로 센다 (IsDirty). 파일을 찾고 다시 확인하는 것은 부르는 쪽이다.
    AddBody(id, name, fileName := "", plan := "") {
        made := this.NewBody(id, name, fileName)
        this._bodies.Push(made)
        this.SetBodyPlan(made.BodyId, plan)
    }

    ; 더할 수 있는 본문인지 보고 그 줄을 만들어 준다 (사본은 그대로다). 파일을 어떻게 할지 묻고 나서 AddBody 한다.
    NewBody(id, name, fileName := "") {
        key := ModelUtil.NormalizeToken(id)
        if (key = "" || StrCompare(key, MenuDraft.NoBody, false) = 0 || ModelUtil.HasHidden(key))
            throw I18n.Err("dom.drBodyId", ModelUtil.ShowHidden(key))
        for bod in this._bodies {
            if (StrCompare(Trim(bod.BodyId), key, false) = 0)
                throw I18n.Err("dom.drBodyDup", key)
        }
        made := RowMapper.Hydrate(BodyTemplate, Map("body_id", key, "body_name", name, "file_name", fileName), BodyTemplate.TableName)
        if !made.IsSafeRelativePath
            throw I18n.Err("dom.drBodyFile", ModelUtil.ShowHidden(made.FileName != "" ? made.FileName : key))
        ; 다른 본문이 쓰는 HTML 이면 하나를 고칠 때 둘 다 바뀐다
        for bod in this._bodies {
            if BodyTemplate.MayShareFile(bod.FileName, made.FileName)
                throw I18n.Err("dom.drBodyFileTaken", Trim(bod.BodyId), made.FileName)
        }
        return made
    }

    ; 맡긴 파일 결정. 없으면 "" (처음부터 있던 본문).
    BodyPlan(id) => this._bodyPlans.Get(Trim(id), "")
    SetBodyPlan(id, plan) {
        if IsObject(plan)
            this._bodyPlans[Trim(id)] := plan
        else if this._bodyPlans.Has(Trim(id))
            this._bodyPlans.Delete(Trim(id))
    }

    ; 그 본문 ID 를 적은 줄 수. **꺼진 줄 · 본문을 쓰지 않는 동작의 줄도 센다** - 지우고 나서 켜거나 동작을 되돌리면
    ;   없는 본문을 가리키게 되고, 검증 [오류 8] 은 동작을 가리지 않는다. 메뉴 칸의 NONE 은 "본문 없음" 이므로
    ;   옛 설정의 본문 표에 NONE 이라는 본문이 있어도 그 쓰임이 아니다 (지울 수 있어야 한다).
    BodyUses(id) {
        n := 0
        for mrow in this._Published() {
            if (!mrow.IsSeparator && mrow.HasBody && StrCompare(Trim(mrow.BodyId), Trim(id), false) = 0)
                n++
        }
        return n
    }

    DeleteBody(id) {
        n := this.BodyUses(id)
        if (n > 0)
            throw I18n.Err("dom.drBodyUsed", Trim(id), n)
        kept := []                      ; 같은 ID 의 꺼진 줄이 따로 있으면 함께 지운다
        for bod in this._bodies {
            if (StrCompare(Trim(bod.BodyId), Trim(id), false) != 0)
                kept.Push(bod)
        }
        if (kept.Length = this._bodies.Length)
            return false
        this._bodies := kept
        ; 쓰임이 0 이면 남은 것은 보이지 않는 칸에 적다 만 것뿐이다 - 동작을 되돌릴 때 지운 본문이 나타나지 않게 비운다
        for item in this._items {
            if (!item.Row.IsSeparator && item.Row.HasBody && StrCompare(Trim(item.Row.BodyId), Trim(id), false) = 0)
                item.Row.BodyId := MenuDraft.NoBody
        }
        this.SetBodyPlan(id, "")
        return true
    }

    ; --------------------------------------------------------------------------
    ; 8. 기준과 비교
    ; --------------------------------------------------------------------------

    IsNewRow(seq, i) => this._Item(seq, i).IsNew

    ; 새 줄은 모든 칸이 바뀐 것이다.
    CellChanged(seq, i, col) {
        item := this._Item(seq, i)
        return item.IsNew || MenuDraft._Differs(item, col)
    }

    ; 옮긴 줄 = 남은 옛 줄을 처음 순서대로 두었을 때 어긋나는 **가장 적은** 줄들. 줄 하나를 끼워 넣거나 지워도
    ;   아래 줄이 전부 "옮김" 이 되지 않는다.
    IsMoved(seq, i) => this._MovedIds(MenuDraft.SeqKey(seq)).Has(this._Item(seq, i).Id)

    ; 모든 누름 횟수를 합친 수. Cells 는 옛 줄에서 바뀐 칸, Levels · Bodies · Groups 는 더하거나 지우거나 내용이 바뀐 수
    ;   (Groups 는 그룹의 주소 줄). 적용할 표가 처음과 같으면 모두 0 이다 (똑같은 구분선을 지웠다 다시 넣은 것 등).
    Changes() {
        out := { Cells: 0, Added: 0, Removed: 0, Moved: 0, Levels: 0, Bodies: 0, Groups: this._groups.ChangedCount() }
        if !this.MenusDirty()
            return out
        seqs := Map()
        alive := 0
        for item in this._items {
            seqs[MenuDraft.SeqKey(item.Row.Seq)] := true
            if item.IsNew {
                out.Added += 1
                continue
            }
            alive += 1
            for col, _ in MenuDraft.Fields {
                if MenuDraft._Differs(item, col)
                    out.Cells += 1
            }
        }
        out.Removed := this._base.Count - alive
        for key, _ in seqs
            out.Moved += this._MovedIds(key).Count

        out.Levels := MenuDraft._CountChanged(ApprovalLevel, this._baseLevels, this._levels, (lvl) => MenuDraft.SeqKey(lvl.Seq))
        out.Bodies := MenuDraft._CountChanged(BodyTemplate, this._baseBodies, this._bodies, (bod) => Trim(bod.BodyId))
        ; 지웠다 똑같이 다시 더한 본문 · 누름 횟수는 순서나 HTML 만 다르다 - 내용을 견준 셈에는 안 잡힌다
        alike(targetClass, now, start) => MenuDraft._Same(MenuDraft._RowsText(targetClass, now), MenuDraft._RowsText(targetClass, start))
        out.Bodies := Max(out.Bodies, this.FilesToCreate().Length, alike(BodyTemplate, this._bodies, this._baseBodies) ? 0 : 1)
        out.Levels := Max(out.Levels, alike(ApprovalLevel, this._levels, this._baseLevels) ? 0 : 1)
        ; 보이는 칸은 그대로인데 보이지 않는 칸만 비었다 (동작을 바꿔 본문을 NONE 으로 하고 되돌린 줄)
        if (out.Cells + out.Added + out.Removed + out.Moved + out.Levels + out.Bodies = 0)
            out.Cells := 1
        return out
    }

    ; 적용할 것이 있는가 = 적용할 표가 처음과 다르거나, 만들 HTML 파일이 있다. 위의 셈이 아니라 표로 본다.
    IsDirty() => (this.MenusDirty() || this._groups.IsChanged())

    ; 그룹 표를 뺀 나머지(누름 횟수 · 메뉴 · 본문)에 적용할 것이 있는가
    MenusDirty() => (this.TablesChanged() || this.FilesToCreate().Length > 0)

    ; 누름 횟수 · 메뉴 · 본문 표가 처음 표와 다른가 - 차이 확인 창(TableDiff.Compare)과 같은 답이다. 그룹 표는 Groups.IsChanged().
    TablesChanged() => !MenuDraft._Same(this._TablesText(), this._baseText)

    ; 새로 만들기로 한 HTML 이 있는 본문 ID 들. 잃어버린 HTML 을 같은 본문으로 지웠다 다시 더해 만드는 경우처럼
    ;   **표는 그대로여도** 적용해야 파일이 생긴다.
    FilesToCreate() {
        out := []
        for bod in this._bodies {
            plan := this.BodyPlan(bod.BodyId)
            if (IsObject(plan) && plan.Kind = "create")
                out.Push(Trim(bod.BodyId))
        }
        return out
    }

    ; 열쇠(번호 · 본문 ID)가 같은 줄끼리 견준다. 내용이 바뀐 줄은 1, 더하거나 지운 줄도 1.
    static _CountChanged(targetClass, before, after, keyOf) {
        left := Map()                   ; 열쇠 -> Map(줄의 글자 -> 남은 수. 앞에는 있고 뒤에는 없으면 양수)
        left.CaseSense := "Off"
        for side in [{ Rows: before, By: 1 }, { Rows: after, By: -1 }] {
            for one in side.Rows {
                key := keyOf.Call(one)
                if !left.Has(key)
                    left[key] := Map()
                text := MenuDraft._RowText(targetClass, one)
                left[key][text] := left[key].Get(text, 0) + side.By
            }
        }
        total := 0
        for key, texts in left {
            gone := 0, came := 0
            for text, n in texts {
                gone += Max(0, n)
                came += Max(0, -n)
            }
            total += Max(gone, came)
        }
        return total
    }

    ; --------------------------------------------------------------------------
    ; 9. 검사 - 빨간 칸. [{ Seq, Index, Col, Message }]. 하나라도 있으면 [적용] 을 막는다.
    ;   칸 하나로 짚을 수 있는 것만 본다. 나머지(번호가 이어지는가 등)는 적용할 때 검증(Catalog.Validate)이 본다.
    ;   onlySeq 를 주면 그 누름 횟수만.
    ; --------------------------------------------------------------------------
    Problems(useLang := "", onlySeq := "") {
        ul := IsObject(useLang) ? useLang : Lang("ko")
        out := []
        bodyOn := Map()
        bodyOn.CaseSense := "Off"
        for bod in this._bodies {
            if bod.IsEnabled
                bodyOn[Trim(bod.BodyId)] := true
        }
        rows := this._Published()       ; 적용될 모습으로 본다 - 보이지 않는 칸은 처음 값이 들어간다
        for seq in this._SeqKeys() {
            if (onlySeq != "" && !MenuDraft._Same(seq, MenuDraft.SeqKey(onlySeq)))
                continue
            slots := Map()
            longNames := this._LongLevel1(seq, rows)
            for i, at in this._At(seq)
                this._CheckRow(seq, i, rows[at], slots, longNames, bodyOn, ul, out)
        }
        return out
    }

    ; 팝업에 넣을 수 없게 긴 1단 이름들 (글자 그대로). 어느 철자가 나오는지는 엔진이 정한다 (Level1Entries) -
    ;   같은 묶음의 철자가 여럿이면 먼저 나온 것이고(구분선의 것일 수도 있다), 실행 줄이 없는 1단은 나오지 않는다.
    _LongLevel1(seq, rows) {
        out := Map()
        mine := [], any := false
        for at in this._At(seq) {
            mine.Push(rows[at])
            any := any || Catalog.MenuNameTooLong(rows[at].Level1)
        }
        if !any
            return out
        for name in Catalog([], mine, [], []).Level1Entries(seq) {
            if Catalog.MenuNameTooLong(name)
                out[name] := true
        }
        return out
    }

    _CheckRow(seq, i, mrow, slots, longNames, bodyOn, ul, out) {
        add(col, message) {
            out.Push({ Seq: seq, Index: i, Col: col, Message: message })
        }
        ; 1단은 꺼진 줄도 비울 수 없다 - 비우면 표를 다시 읽지 못한다 (MenuRow.Schema 의 필수 열)
        if (Trim(mrow.Level1) = "")
            add("level1", ul.Tr("dom.drNoLevel1"))
        if !mrow.IsEnabled
            return
        if !this._LevelOn(seq)          ; 구분선도 본다 (검증 [오류 12b] 와 같다)
            add("enabled", ul.Tr("dom.drLevelOff", seq))
        if longNames.Has(mrow.Level1)
            add("level1", ul.Tr("dom.drNameLong", Catalog.MenuNameLimit))
        if mrow.IsSeparator
            return
        if Catalog.MenuNameTooLong(mrow.Level2)
            add("level2", ul.Tr("dom.drNameLong", Catalog.MenuNameLimit))
        if (Trim(mrow.Level2) = "")
            add("level2", ul.Tr("dom.drNoLevel2"))
        else if Catalog.MenuSlotTaken(slots, mrow)
            add("level2", ul.Tr("dom.drDupItem", this._FirstLike(seq, mrow)))

        act := mrow.ActionName
        if !ActionRegistry.Has(act) {
            add("action", ul.Tr("dom.drBadAction", mrow.Action))
            return
        }
        if ActionRegistry.UsesRecipients(act)
            this._CheckRecipients(mrow, ul, add)

        bodyId := MenuDraft._BodyOf(mrow)
        if (StrCompare(bodyId, MenuDraft.NoBody, false) != 0 && !bodyOn.Has(bodyId))
            ActionRegistry.UsesBody(act) ? add("run", ul.Tr("dom.drNoBody", bodyId))
                : add("action", ul.Tr(act = MenuDraft.LockedAction ? "dom.drLockedBody" : "dom.drHiddenBody", bodyId))
        else if (act = "pastesnippet" && !mrow.HasBody)
            add("run", ul.Tr("dom.drNeedBody"))
        if (act = "openurl") {
            url := Trim(mrow.Target)
            if (url = "")
                add("run", ul.Tr("dom.drNoUrl"))
            else if !RegExMatch(url, "i)^https?://")
                add("run", ul.Tr("dom.drBadUrl"))
        }
        if (act = MenuDraft.LockedAction && Trim(mrow.Target) = "")
            add("run", ul.Tr("dom.arNoCmd"))
    }

    ; §3.4. 한 칸에 틀린 항목이 여럿이면 하나씩 다 말한다.
    _CheckRecipients(mrow, ul, add) {
        usable := 0
        for cell in [["to_groups", "groups", mrow.ToGroups], ["to_emails", "emails", mrow.ToEmails]
            , ["cc_groups", "groups", mrow.CcGroups], ["cc_emails", "emails", mrow.CcEmails]] {
            for one in ModelUtil.SplitTokens(cell[3]) {
                c := this._Classify(cell[2], one)
                if (c.Class != "bad") {
                    if (SubStr(cell[1], 1, 2) = "to")
                        usable++
                    continue
                }
                shown := ModelUtil.ShowHidden(one)
                if (c.Reason = "notAnEmail")
                    add(cell[1], ul.Tr("dom.drNotEmail", shown))
                else if (c.Reason = "badGroupName")
                    add(cell[1], ul.Tr("dom.drBadGroup", shown) . " " . ul.Tr(ModelUtil.GroupIdProblemCode(one)))
                else
                    add(cell[1], ul.Tr("dom.drEmailInGroup", shown))
            }
        }
        if (usable = 0)
            add("to_groups", ul.Tr("dom.drNoTo"))
    }

    _Classify(kind, token) => Catalog.ClassifyRecipientToken(kind, token, (name) => (this._groups.ActiveCount(name) > 0))

    ; 같은 자리를 먼저 차지한 켜진 줄의 번호 (안내 글에 쓴다)
    _FirstLike(seq, mrow) {
        for i, at in this._At(seq) {
            other := this._items[at].Row
            if (other.IsEnabled && other.IsActionable && MenuDraft._SameName(other.Level1, mrow.Level1) && MenuDraft._SameName(other.Level2, mrow.Level2))
                return MenuDraft.RowNo(i, this.RowCount(seq))
        }
        return ""
    }

    ; --------------------------------------------------------------------------
    ; 10. 적용할 표 - 읽기와 같은 정규화(RowMapper)를 지난다. { Levels, Menus, Groups, Bodies }
    ;   1단이 빈 줄이나 주소가 빈 줄이 있으면 던진다 - Problems() 와 Groups.Problems() 를 먼저 본다.
    ; --------------------------------------------------------------------------
    ToParts() {
        return { Levels: MenuDraft._Remake(ApprovalLevel, this._levels)
            , Menus: MenuDraft._Remake(MenuRow, this._Published())
            , Groups: this._groups.ToRows()
            , Bodies: MenuDraft._Remake(BodyTemplate, this._bodies) }
    }

    static _Remake(targetClass, rows) {
        out := []
        for i, one in rows {
            raw := RowMapper.Dehydrate(one, targetClass)
            raw["__line"] := i + 1
            out.Push(RowMapper.Hydrate(targetClass, raw, targetClass.TableName))
        }
        return out
    }

    ; 적용할 메뉴 줄. **지금 동작이 쓰지 않는 칸**은 손대지 않았으면 처음 글자 그대로, 고쳤으면 비운다.
    ;   보이지 않는 칸에 적다 만 글자가 들어가도(URL 을 적었다가 전달로 되돌린 줄), 사람이 지운 값이 되살아나도
    ;   (본문을 NONE 으로 바꾸고 URL 열기로 바꾼 줄) 안 된다. 사본에는 남으므로 동작을 되돌리면 다시 보인다.
    _Published() {
        out := []
        for item in this._items
            out.Push(this._PublishedRow(item))
        return out
    }

    _PublishedRow(item) {
        mrow := MenuDraft._CloneRow(item.Row)
        if mrow.IsSeparator
            return mrow
        hidden := ActionRegistry.UsesRecipients(mrow.ActionName) ? [] : ["ToGroups", "ToEmails", "CcGroups", "CcEmails"]
        run := MenuDraft._FieldOf(mrow, "run")
        if (run != "Target")
            hidden.Push("Target")
        for field in hidden
            mrow.%field% := MenuDraft._Same(Trim(mrow.%field%), Trim(item.Start.%field%)) ? item.Start.%field% : ""
        if (run != "BodyId") {
            ; 처음부터 본문이 없던 줄은 고쳐도 비워도 "없음" 이다 - 처음 글자("" 또는 NONE)를 지킨다
            mrow.BodyId := (!item.Start.HasBody || MenuDraft._Same(MenuDraft._BodyOf(mrow), MenuDraft._BodyOf(item.Start)))
                ? item.Start.BodyId : MenuDraft.NoBody
        }
        return mrow
    }

    ; 세 표의 모든 칸(추가 열까지)을 글자 하나로. 값마다 길이를 앞에 붙여 이어 붙인 자리가 헷갈리지 않게 한다.
    ;   메뉴는 누름 횟수마다 모은다 - 서로 다른 누름 횟수의 줄이 표에서 어떻게 섞였는지는 뜻이 없다 (TableDiff 와 같다).
    _TablesText() {
        bySeq := Map()
        for mrow in this._Published() {
            key := "s" . MenuDraft.SeqKey(mrow.Seq)
            bySeq[key] := bySeq.Get(key, "") . MenuDraft._RowText(MenuRow, mrow) . "/"
        }
        menus := ""
        for key, text in bySeq
            menus .= key . "|" . text
        return MenuDraft._RowsText(ApprovalLevel, this._levels) . "|" . menus . "|" . MenuDraft._RowsText(BodyTemplate, this._bodies)
    }

    static _RowsText(targetClass, rows) {
        out := ""
        for one in rows
            out .= MenuDraft._RowText(targetClass, one) . "/"
        return out
    }

    ; 두 줄이 저장하면 같은 글인가 (추가 열까지)
    static SameRow(targetClass, a, b) => MenuDraft._Same(MenuDraft._RowText(targetClass, a), MenuDraft._RowText(targetClass, b))

    static _RowText(targetClass, one) {
        out := ""
        for col, value in RowMapper.Dehydrate(one, targetClass) {
            text := String(value)
            if (text = "")              ; 빈 추가 열과 없는 추가 열은 저장하면 같다
                continue
            out .= StrLen(col) . ":" . col . StrLen(text) . ":" . text
        }
        return out
    }

    ; --------------------------------------------------------------------------
    ; 안쪽 도움
    ; --------------------------------------------------------------------------

    ; 글자 그대로 같은가. == 는 한쪽이 진짜 숫자면 1 과 "01" 을 같다고 한다.
    static _Same(a, b) => (StrCompare(String(a), String(b), true) = 0)

    static _SameName(a, b) => (StrCompare(Trim(a), Trim(b), Catalog.MenuNameSense) = 0)

    static _IsLevel1(mrow, name) => (!mrow.IsGroupSeparator && Trim(name) != "" && MenuDraft._SameName(mrow.Level1, name))

    static _BodyOf(mrow) => mrow.HasBody ? Trim(mrow.BodyId) : MenuDraft.NoBody

    static _FieldOf(mrow, col) {
        if !MenuDraft.Fields.Has(col)
            throw ValueError("Unknown column.", -1, col)
        if (col != "run")
            return MenuDraft.Fields[col]
        if ActionRegistry.UsesBody(mrow.ActionName)
            return "BodyId"
        return ActionRegistry.Has(mrow.ActionName) ? "Target" : ""
    }

    static _Uses(mrow, col) {
        field := MenuDraft._FieldOf(mrow, col)
        if mrow.IsSeparator
            return (col = "level1" && mrow.IsItemSeparator)
        switch col {
            case "to_groups", "to_emails", "cc_groups", "cc_emails": return ActionRegistry.UsesRecipients(mrow.ActionName)
            case "run": return (field != "")
        }
        return true
    }

    static _Value(mrow, col) {
        field := MenuDraft._FieldOf(mrow, col)
        if !MenuDraft._Uses(mrow, col)
            return ""
        switch {
            case col = "action": return mrow.ActionName
            case col = "enabled": return mrow.IsEnabled ? "1" : "0"
            case field = "BodyId": return MenuDraft._BodyOf(mrow)
        }
        return Trim(mrow.%field%)
    }

    ; 처음과 다른가 (보이는 값으로). 동작이 바뀌어 입력/실행 칸의 뜻이 달라진 것도 글자가 다르면 바뀐 것이다.
    static _Differs(item, col) => !MenuDraft._Same(MenuDraft._Value(item.Row, col), MenuDraft._Value(item.Start, col))

    static _CloneRow(one) {
        made := one.Clone()
        if (HasProp(one, "ExtraColumns") && one.ExtraColumns is Map)
            made.ExtraColumns := one.ExtraColumns.Clone()
        return made
    }

    static _MakeRow(seq, level1, level2, act, bodyId) {
        raw := Map("seq", MenuDraft.SeqKey(seq), "level1", "-", "level2", level2, "action", act, "body_id", bodyId, "enabled", "1")
        made := RowMapper.Hydrate(MenuRow, raw, MenuRow.TableName)
        made.Level1 := level1           ; 첫 줄은 이어받을 1단이 없어 비어 있을 수 있다 (빨간 칸)
        return made
    }

    static _LevelNameOrThrow(name) {
        value := ModelUtil.NormalizeToken(name)
        if (value = "")
            throw I18n.Err("dom.drLevelName")
        return value
    }

    static _SlotHas(slots, key, mrow) {
        if !slots.Has(key)
            return false
        l1 := Trim(mrow.Level1)
        return slots[key].Has(l1) && slots[key][l1].Has(Trim(mrow.Level2))
    }

    _NewItem(mrow, isNew) {
        item := { Id: this._nextId, Row: mrow, Start: MenuDraft._CloneRow(mrow), IsNew: isNew }
        this._nextId += 1
        return item
    }

    _Rows() {
        out := []
        for item in this._items
            out.Push(item.Row)
        return out
    }

    ; 이 누름 횟수의 줄들이 _items 의 어디에 있는가 (순서대로)
    _At(seq) {
        key := MenuDraft.SeqKey(seq)
        if !this._rowCache.Has(key) {
            found := []
            for at, item in this._items {
                if MenuDraft._Same(MenuDraft.SeqKey(item.Row.Seq), key)
                    found.Push(at)
            }
            this._rowCache[key] := found
        }
        return this._rowCache[key]
    }

    _Item(seq, i) {
        at := this._At(seq)
        if (!IsInteger(i) || i < 1 || i > at.Length)
            throw ValueError("No such row.", -1, String(seq) . "/" . String(i))
        return this._items[at[i]]
    }

    ; 줄이 있는 누름 횟수들 (표에 나온 순서)
    _SeqKeys() {
        seen := Map(), out := []
        for item in this._items {
            key := MenuDraft.SeqKey(item.Row.Seq)
            if !seen.Has(key)
                out.Push(key)
            seen[key] := true
        }
        return out
    }

    ; 같은 번호가 둘이면(꺼진 줄 + 켜진 줄) 엔진이 쓰는 켜진 줄이다.
    _LevelIndex(seq) {
        found := 0
        for i, lvl in this._levels {
            if !MenuDraft._Same(MenuDraft.SeqKey(lvl.Seq), MenuDraft.SeqKey(seq))
                continue
            if lvl.IsEnabled
                return i
            if !found
                found := i
        }
        return found
    }

    _LevelOn(seq) {
        i := this._LevelIndex(seq)
        return i ? this._levels[i].IsEnabled : false
    }

    ; 번호가 가장 큰 누름 횟수의 자리. 없으면 0.
    _LastLevel() {
        best := 0
        for i, lvl in this._levels {
            if (lvl.SeqNumber > 0 && (!best || lvl.SeqNumber > this._levels[best].SeqNumber))
                best := i
        }
        return best
    }

    ; 1 .. 줄 수 사이의 자리. 그 밖은 끝.
    _InsertAfter(seq, afterIndex) {
        n := this._At(seq).Length
        return (IsInteger(afterIndex) && afterIndex >= 1 && afterIndex <= n) ? Integer(afterIndex) : n
    }

    _Insert(seq, afterIndex, mrow, exact := false) {
        this._NeedLevel(seq)
        at := this._At(seq)
        after := exact ? afterIndex : this._InsertAfter(seq, afterIndex)
        ; 꺼진 누름 횟수의 켜진 줄은 검증이 거절한다 [오류 12b] - 거기에는 꺼진 줄로 넣는다
        if !this._LevelOn(seq)
            mrow.Enabled := "0"
        pos := (after >= 1) ? at[after] + 1 : (at.Length ? at[1] : this._items.Length + 1)
        this._items.InsertAt(pos, this._NewItem(mrow, true))
        this._Moved()
        return after + 1
    }

    _Drop(gone) {
        if (gone.Count = 0)
            return
        kept := []
        for item in this._items {
            if !gone.Has(item.Id)
                kept.Push(item)
        }
        this._items := kept
        if gone.Has(this._seedId) {
            this._seedId := 0
            this._autoGroup := ""
        }
        this._Moved()
    }

    _Moved() {
        this._rowCache := Map()
        this._movedCache := Map()
    }

    ; 서로 바뀌어도 표가 같은 줄끼리 같은 열쇠: 처음 모습도, 적용할 모습도 같다
    _AlikeKey(item) => MenuDraft._RowText(MenuRow, item.Start) . "|" . MenuDraft._RowText(MenuRow, this._PublishedRow(item))

    ; 남은 옛 줄 가운데 처음 순서를 지키는 가장 긴 줄기를 찾고, 거기 들지 못한 줄을 준다 (Map(Id -> true)).
    ;   길이가 같은 줄기가 여럿이면 **사람이 옮기지 않은 줄**이 더 많이 남는 쪽 - 이웃한 두 줄을 바꿨을 때
    ;   옮긴 줄이 노랗게 보이게 한다. 무게 = 길이 하나에 (줄 수 + 1), 옮기지 않은 줄이면 1 더.
    ;   best[p] = 처음 자리 p 이하로 끝나는 줄기 가운데 가장 무거운 것 (펜윅 나무라 줄 1000개도 바로 끝난다).
    _MovedIds(key) {
        if this._movedCache.Has(key)
            return this._movedCache[key]
        old := [], size := 0
        for at in this._At(key) {
            id := this._items[at].Id
            if !this._base.Has(id)
                continue
            old.Push({ Id: id, Pos: this._base[id].Pos, Text: this._AlikeKey(this._items[at]), Sum: 0, Prev: 0 })
            size := Max(size, this._base[id].Pos)
        }
        ; 똑같은 줄들(구분선 등)은 서로 바뀌어도 표가 같다 - 처음 자리를 앞에서부터 다시 나눠 준다.
        ;   한쪽만 고쳤으면 구별되는 줄이므로 제자리를 그대로 쓴다 (_AlikeKey).
        alike := Map()
        for one in old {
            if !alike.Has(one.Text)
                alike[one.Text] := []
            spots := alike[one.Text]
            k := spots.Length + 1
            while (k > 1 && spots[k - 1] > one.Pos)
                k--
            spots.InsertAt(k, one.Pos)
        }
        for one in old
            one.Pos := alike[one.Text].RemoveAt(1)
        best := Map()
        top := 0
        for k, one in old {
            p := one.Pos - 1
            while (p > 0) {
                if (best.Has(p) && (!one.Prev || old[best[p]].Sum > old[one.Prev].Sum))
                    one.Prev := best[p]
                p -= p & -p
            }
            one.Sum := (one.Prev ? old[one.Prev].Sum : 0) + old.Length + 1 + (this._touched.Has(one.Id) ? 0 : 1)
            p := one.Pos
            while (p <= size) {
                if (!best.Has(p) || one.Sum > old[best[p]].Sum)
                    best[p] := k
                p += p & -p
            }
            if (!top || one.Sum > old[top].Sum)
                top := k
        }
        kept := Map()
        while top {
            kept[old[top].Id] := true
            top := old[top].Prev
        }
        out := Map()
        for one in old {
            if !kept.Has(one.Id)
                out[one.Id] := true
        }
        this._movedCache[key] := out
        return out
    }
}
