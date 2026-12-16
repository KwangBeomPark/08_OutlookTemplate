#Requires AutoHotkey v2.0

; ==============================================================================
; src/domain/GroupDraft.ahk
; L1 순수 도메인: 편집 사본의 **그룹 표** (emailGroup_current.tsv). 설계: docs/design/menu-editor.md §2.4
;
; 메뉴 편집 사본(MenuDraft)이 하나 들고 있고, 같은 [적용] 으로 함께 기록된다. 줄을 베끼고 견주는 도움은 MenuDraft 의 것이다.
; 줄은 (그룹 이름, 그 그룹 안의 몇 번째) 로 가리킨다. 화면의 주소 표(GroupTable)가 메뉴 표와 같은 이름의 함수를 부르므로
;   CellText · CellSpec · SetCell · RowCount · AddRow · DeleteRows 의 뜻은 MenuDraft 의 것과 같다.
;
; 주소가 한 줄도 없는 그룹은 표에 적을 수 없다. [그룹 추가] 는 주소 칸이 빈 줄 하나를 만든다 - 주소를 적을 때까지 빨간 칸이다.
; ==============================================================================

class GroupDraft {
    ; 화면의 칸 순서와 이름
    static Columns := ["email", "person", "note", "enabled"]
    static Fields := Map("email", "Email", "person", "PersonName", "note", "Note", "enabled", "Enabled")

    _items := []            ; 표에 적히는 순서. [{ Row, Start, IsNew }]
    _base := []             ; 만들 때의 표 (비교용 사본)
    _baseText := ""
    _atCache := ""          ; 그룹 이름 -> [_items 의 위치]
    _text := ""             ; 지금 표의 글자 ("" = 다시 만들어야 한다)
    _active := ""           ; 그룹 이름 -> 켜진 주소 수 ("" = 다시 세어야 한다)

    __New(rows) {
        for one in rows {
            this._items.Push({ Row: MenuDraft._CloneRow(one), Start: MenuDraft._CloneRow(one), IsNew: false })
            this._base.Push(MenuDraft._CloneRow(one))
        }
        this._baseText := MenuDraft._RowsText(RecipientEntry, this._base)
    }

    ; ------------------------------------------------------------------ 읽기

    ; 표에 있는 그룹 이름. 처음 나온 순서, 처음 나온 철자. 꺼진 주소만 있는 그룹도 준다.
    Names() {
        out := []
        for name, spots in this._Index()
            out.Push({ Name: Trim(this._items[spots[1]].Row.GroupId), At: spots[1] })
        names := []
        for one in out {                        ; Map 은 이름순으로 준다 - 표의 순서로 되돌린다
            k := names.Length + 1
            while (k > 1 && names[k - 1].At > one.At)
                k--
            names.InsertAt(k, one)
        }
        for i, one in names
            names[i] := one.Name
        return names
    }

    Has(name) => this._At(name).Length > 0
    RowCount(name) => this._At(name).Length

    RowsOf(name) {
        out := []
        for at in this._At(name)
            out.Push(MenuDraft._CloneRow(this._items[at].Row))
        return out
    }

    ; 켜진 주소 수. 엔진(Catalog)이 그룹을 세는 규칙 그대로다. 주소를 아직 안 적은 줄은 세지 않는다.
    ActiveCount(name) {
        if !IsObject(this._active) {
            this._active := Map()
            this._active.CaseSense := "Off"
            cat := Catalog([], [], this.FilledRows(), [])
            for gid in cat.GroupIds
                this._active[gid] := cat.GroupEmails(gid).Length
        }
        return this._active.Get(Trim(name), 0)
    }

    ; 주소를 적은 줄들 (사본)
    FilledRows() {
        out := []
        for item in this._items {
            if (Trim(item.Row.Email) != "")
                out.Push(MenuDraft._CloneRow(item.Row))
        }
        return out
    }

    CellText(name, i, col) => GroupDraft._Value(this._Item(name, i).Row, col)

    CellSpec(name, i, col) {
        this._Item(name, i)
        if !GroupDraft.Fields.Has(col)
            throw ValueError("Unknown column.", -1, col)
        return { Editable: true, Input: (col = "enabled") ? "toggle" : "text", Choices: [] }
    }

    ; ------------------------------------------------------------------ 고치기

    ; 돌려주는 것: 바뀐 칸 이름 배열 (그대로면 빈 배열)
    SetCell(name, i, col, text) {
        item := this._Item(name, i)
        this.CellSpec(name, i, col)
        value := ModelUtil.NormalizeToken(text)
        if (col = "enabled")
            value := ModelUtil.ParseBool(value, true) ? "1" : "0"
        if MenuDraft._Same(GroupDraft._Value(item.Row, col), value)
            return []
        field := GroupDraft.Fields[col]
        ; 뜻이 처음과 같아지면 처음 글자로 되돌린다 (TRUE -> 0 -> 1 이 "바뀜" 으로 남지 않게)
        item.Row.%field% := MenuDraft._Same(GroupDraft._Value(item.Start, col), value) ? item.Start.%field% : value
        this._Touched()
        return [col]
    }

    ; 주소를 더할 수 있는 이름인가. 메뉴에만 있는 그룹(주소 필요)에 더하면 그때 그룹이 된다.
    CanAddTo(name) => (Trim(name) != "" && ModelUtil.GroupIdProblemCode(name) = "") || this.Has(name)

    ; 그 그룹의 afterIndex 줄 아래에 주소가 빈 줄을 넣는다 (0 = 그 그룹의 끝). 돌려주는 것: 새 줄의 자리.
    AddRow(name, afterIndex := 0) {
        if !this.CanAddTo(name)
            throw ValueError("This group cannot take an address.", -1, name)
        at := this._At(name)
        after := (IsInteger(afterIndex) && afterIndex >= 1 && afterIndex <= at.Length) ? Integer(afterIndex) : at.Length
        gid := at.Length ? Trim(this._items[at[1]].Row.GroupId) : Trim(name)       ; 표에 있는 철자를 따른다
        made := RowMapper.Hydrate(RecipientEntry, Map("group_id", gid, "email", "-", "enabled", "1"), RecipientEntry.TableName)
        made.Email := ""
        this._items.InsertAt(at.Length ? at[after] + 1 : this._items.Length + 1
            , { Row: made, Start: MenuDraft._CloneRow(made), IsNew: true })
        this._Moved()
        return after + 1
    }

    ; 새 그룹. 돌려주는 것: 그룹 이름 (주소가 빈 줄 하나가 생긴다).
    AddGroup(name) {
        value := ModelUtil.NormalizeToken(name)
        if (value = "")
            throw I18n.Err("dom.drGroupName")
        why := ModelUtil.GroupIdProblemCode(value)
        if (why != "")
            throw I18n.Err(why)
        if this.Has(value)
            throw I18n.Err("dom.drGroupDup", value)
        this.AddRow(value)
        return value
    }

    ; 돌려주는 것: 지운 줄 수. 마지막 주소까지 지우면 그룹이 표에서 없어진다.
    DeleteRows(name, indexes) {
        at := this._At(name)
        gone := Map()
        for i in indexes {
            if (i >= 1 && i <= at.Length)
                gone[at[i]] := true
        }
        kept := []
        for pos, item in this._items {
            if !gone.Has(pos)
                kept.Push(item)
        }
        this._items := kept
        this._Moved()
        return gone.Count
    }

    ; ------------------------------------------------------------------ 처음과 견주기

    Text() {
        if (this._text = "") {
            rows := []
            for item in this._items
                rows.Push(item.Row)
            this._text := MenuDraft._RowsText(RecipientEntry, rows)
        }
        return this._text
    }
    IsChanged() => !MenuDraft._Same(this.Text(), this._baseText)

    ; 더하거나 지우거나 고친 주소 줄의 수. 순서만 다르면 1 이다 (지웠다 똑같이 다시 넣은 줄).
    ChangedCount() {
        if !this.IsChanged()
            return 0
        rows := []
        for item in this._items
            rows.Push(item.Row)
        return Max(1, MenuDraft._CountChanged(RecipientEntry, this._base, rows, (one) => Trim(one.GroupId)))
    }

    ; 그 그룹의 줄이 처음과 다른가 (왼쪽 목록의 노란 줄)
    GroupChanged(name) {
        was := []
        for one in this._base {
            if (StrCompare(Trim(one.GroupId), Trim(name), false) = 0)
                was.Push(one)
        }
        return !MenuDraft._Same(MenuDraft._RowsText(RecipientEntry, this.RowsOf(name)), MenuDraft._RowsText(RecipientEntry, was))
    }

    ; ------------------------------------------------------------------ 검사 - 빨간 칸. [{ Group, Index, Col, Message }]

    Problems(useLang := "", onlyName := "") {
        ul := IsObject(useLang) ? useLang : Lang("ko")
        out := []
        for name in (onlyName != "" ? [onlyName] : this.Names()) {
            seen := Map()
            seen.CaseSense := "Off"
            for i, at in this._At(name) {
                why := this._WhyWrong(this._items[at], seen, ul)
                if (why != "")
                    out.Push({ Group: name, Index: i, Col: "email", Message: why })
            }
        }
        return out
    }

    _WhyWrong(item, seen, ul) {
        mail := Trim(item.Row.Email)
        if (mail = "")                          ; 꺼진 줄도 비울 수 없다 - 비우면 표를 다시 읽지 못한다 (RecipientEntry.Schema)
            return ul.Tr("dom.drNoAddress")
        if !item.Row.IsEnabled
            return ""
        if !item.Row.IsValidEmail
            return ul.Tr("dom.drNotEmail", ModelUtil.ShowHidden(mail))
        ; 쓰던 설정에서 **켜져 있던** 주소는 봐준다 (CandidateCheck.NewHiddenAddressProblem 과 같은 뜻)
        if (ModelUtil.HasHidden(mail) && (item.IsNew || !item.Start.IsEnabled || !MenuDraft._Same(mail, Trim(item.Start.Email))))
            return ul.Tr("dom.drHiddenEmail", ModelUtil.ShowHidden(mail))
        if seen.Has(mail)
            return ul.Tr("dom.drDupEmail")
        seen[mail] := true
        return ""
    }

    ; ------------------------------------------------------------------ 화면 · 적용

    ; 주소 표의 줄마다 무엇을 보일지. 모양은 MenuTableView.Rows 와 같다 (칠하는 쪽이 하나다).
    ViewOf(name, useLang := "") {
        wrong := Map()
        for one in this.Problems(useLang, name)
            wrong[one.Index . "/" . one.Col] := one.Message
        changed := this.GroupChanged(name)      ; 왼쪽 목록의 노란 줄과 같은 답
        out := []
        for i, at in this._At(name) {
            item := this._items[at]
            view := { Cells: [], Used: [], Changed: [], Errors: [], GrayLevel1: false, GroupTop: false
                , IsSeparator: false, IsOff: !item.Row.IsEnabled }
            for col in GroupDraft.Columns {
                value := GroupDraft._Value(item.Row, col)
                view.Cells.Push(col != "enabled" ? value : value = "1" ? "✓" : "")
                view.Used.Push(true)
                view.Changed.Push(changed && (item.IsNew || !MenuDraft._Same(value, GroupDraft._Value(item.Start, col))))
                view.Errors.Push(wrong.Get(i . "/" . col, ""))
            }
            out.Push(view)
        }
        return out
    }

    ; 적용할 표. 주소가 빈 줄이 있으면 던진다 - Problems() 를 먼저 본다.
    ToRows() {
        rows := []
        for item in this._items
            rows.Push(item.Row)
        return MenuDraft._Remake(RecipientEntry, rows)
    }

    ; ------------------------------------------------------------------ 안쪽 도움

    static _Value(row, col) => (col = "enabled") ? (row.IsEnabled ? "1" : "0") : Trim(row.%GroupDraft.Fields[col]%)

    _Index() {
        if !IsObject(this._atCache) {
            this._atCache := Map()
            this._atCache.CaseSense := "Off"
            for at, item in this._items {
                key := Trim(item.Row.GroupId)
                if !this._atCache.Has(key)
                    this._atCache[key] := []
                this._atCache[key].Push(at)
            }
        }
        return this._atCache
    }
    _At(name) => this._Index().Get(Trim(name), [])

    _Item(name, i) {
        at := this._At(name)
        if (!IsInteger(i) || i < 1 || i > at.Length)
            throw ValueError("No such row.", -1, String(name) . "/" . String(i))
        return this._items[at[i]]
    }

    _Touched() {
        this._text := ""
        this._active := ""
    }
    _Moved() {
        this._atCache := ""
        this._Touched()
    }
}
