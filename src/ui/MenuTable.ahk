#Requires AutoHotkey v2.0

; ==============================================================================
; src/ui/MenuTable.ahk - [메뉴 구성] 탭의 표 (L3)
; 설계: docs/design/menu-editor.md §2.1 (모양 · 누르는 법) · §4.4
;
; 메뉴 표를 위한 컨트롤이다. [수신자 그룹] 탭의 주소 표(GroupTable)가 물려받아 칸의 모양과 줄만 바꿔 끼운다
;   ("바꿔 끼우는 것" 아래의 몇 줄). 칸을 열고 · 확정하고 · 칠하는 법은 여기 하나다. 범용 표로 더 키우지 않는다.
;   - 무엇을 보일지는 MenuTableView, 무엇이 되는지는 MenuDraft 가 정한다. 여기는 그 답을 칠하고, 누른 것을 넘긴다
;   - 동작 이름 · 주소 모양 같은 규칙을 여기서 판단하지 않는다
;
; Windows 머리글은 모든 칸 사이에 구분선을 그린다. 우리는 세 곳에만 필요하므로 머리글 없는 목록(-Hdr) 위에 직접 그린다.
;   그래서 제목을 눌러 정렬하거나 칸 넓이를 끌어 바꿀 수 없다 - 줄 순서가 곧 메뉴 순서다.
;
; ★ 키는 전역 단축키(Hotkey · HotIf)가 아니라 **이 창에 온 메시지**(WM_KEYDOWN)로 받는다. 전역 단축키로 하면 설정 창이
;   열려 있는 동안 다른 프로그램에서 누르는 Enter · Tab 까지 모두 이 앱의 판단을 거친다 (앱이 바쁘면 그만큼 늦어진다).
; ★ 닫을 때 Destroy 로 OnMessage 수신자를 뗀다 - 닫힌 창을 가리키는 콜백이 남지 않게 (ARCHITECTURE §5).
; ==============================================================================

class MenuTable {
    ; 칸의 모양. 순서는 MenuTableView.Columns 하나에 있고, 여기는 이름으로 찾는다. 넓이의 합 = TotalWidth.
    static Look := Map(
        "order",     { W: 48,  Key: "settings.colNo", Center: true },
        "level1",    { W: 122, Key: "settings.colLevel1" },
        "level2",    { W: 118, Key: "settings.colLevel2" },
        "action",    { W: 98,  Key: "settings.colAction" },
        "to_groups", { W: 120, Key: "settings.colToGroups" },
        "to_emails", { W: 168, Key: "settings.colToEmails" },
        "cc_groups", { W: 120, Key: "settings.colCcGroups" },
        "cc_emails", { W: 168, Key: "settings.colCcEmails" },
        "run",       { W: 158, Key: "settings.colRun" },
        "enabled",   { W: 48,  Key: "settings.colEnabled", Center: true })

    ; 이 칸의 오른쪽에 세로선: 동작 | 받는 사람 | 참조 | 입력/실행
    static LineAfter := ["action", "to_emails", "cc_emails"]

    static HeadHeight := 28
    static RowHeight := 26
    static ScrollWidth := 20            ; 세로 스크롤 막대 자리

    ; 칸 색 (BGR - Win32 가 받는 순서)
    static Ink := 0x000000, Paper := 0xFFFFFF
    static RepeatInk := 0xA8A8A8        ; 위 줄과 같은 1단
    static OffInk := 0xB4B4B4           ; 꺼진 줄
    static BandInk := 0x808080, BandPaper := 0xEDEDED       ; 구분선
    static UnusedPaper := 0xF6F6F6      ; 이 동작이 쓰지 않는 칸
    static EditedPaper := 0xC8F4FF      ; 적용 안 한 칸 (노랑)
    static WrongInk := 0x0000A8, WrongPaper := 0xDCDCFF     ; 틀린 칸 (빨강)
    static PickedPaper := 0xF9EBD9      ; 고른 줄 (옅은 파랑)
    static CellFrame := 0xB0600F        ; 지금 칸의 테두리 (파랑)
    static LineInk := 0xC8C8C8
    ; 컨트롤 색 (RGB)
    static FrameColor := "A0A0A0", HeadLineColor := "707070", LineColor := "C8C8C8"

    ; ------------------------------------------------------------------ 바꿔 끼우는 것 (GroupTable)
    Columns => MenuTableView.Columns
    Look => MenuTable.Look
    LineAfter => MenuTable.LineAfter
    NewRowCol => "level2"               ; 새 줄에서 먼저 여는 칸. 사용 칸에서 Enter 를 눌러도 이 칸이 열린다
    _ReadRows() => MenuTableView.Rows(this._draft, this._seq, this._lang)
    _CanAdd() => this._draft.HasLevel(this._seq)        ; 표에 없는 누름 횟수에는 더할 수 없다 - 창도 단추를 꺼 둔다

    _draft := "", _seq := "", _view := [], _lang := "", _on := ""
    _gui := "", _lv := "", _ed := "", _dd := ""
    _heads := [], _headLines := []
    _editing := ""          ; { Row, Col, Name, Choices } 고치는 중인 칸 ("" = 아님)
    _lastCol := 3           ; 마지막으로 다룬 칸 - Enter · F2 가 여기를 연다
    _pressed := ""           ; 마지막으로 누른 자리 { X, Y } (목록 안의 좌표)
    _keys := ""

    static TotalWidth(looks := "") {
        total := 2 + MenuTable.ScrollWidth
        for name, look in (IsObject(looks) ? looks : MenuTable.Look)
            total += look.W
        return total
    }

    ; on: { Changed: (), Focused: (row, col), Refused: (text), Allowed: () -> true/false }
    ;   Changed : 편집 사본이 바뀌었다      Focused : 칸을 골랐다 (row 0 = 없음)
    ;   Refused : 할 수 없는 까닭           Allowed : 지금 고쳐도 되는가 (창이 다른 일을 하는 중이면 false)
    ; ★ 자리(x, y, h)는 논리 크기다. 부르는 쪽이 탭을 고른 뒤(UseTab) 만든다.
    __New(g, x, y, h, useLang, on) {
        this._gui := g, this._lang := useLang, this._on := on
        fw := MenuTable.TotalWidth(this.Look), hh := MenuTable.HeadHeight
        listH := h - hh - 3
        ; 테두리는 네 변의 선이다 - 큰 사각형으로 칠하면 목록을 덮는다
        this._Fill(x, y, fw, 1, MenuTable.FrameColor)
        this._Fill(x, y + h - 1, fw, 1, MenuTable.FrameColor)
        this._Fill(x, y, 1, h, MenuTable.FrameColor)
        this._Fill(x + fw - 1, y, 1, h, MenuTable.FrameColor)
        this._Fill(x + 1, y + 1, fw - 2, hh, "FFFFFF")
        this._Fill(x + 1, y + 1 + hh, fw - 2, 1, MenuTable.HeadLineColor)
        ; WS_CLIPSIBLINGS(0x4000000): 위에 띄우는 입력 칸을 목록이 덮어 그리지 않게. -E0x200: 목록 자체의 테두리 없음.
        names := []
        for name in this.Columns
            names.Push(this.ColumnTitle(A_Index))
        this._lv := g.Add("ListView", "x" . (x + 1) . " y" . (y + 2 + hh) . " w" . (fw - 2) . " h" . listH
            . " NoSort -Hdr -E0x200 +0x4000000 LV0x10000", names)
        g.SetFont("s9 bold c303030")
        for i, name in this.Columns {
            look := this.Look[name]
            centered := look.HasProp("Center")
            this._lv.ModifyCol(i, look.W . (centered ? " Center" : ""))
            this._heads.Push(g.Add("Text", "x" . x . " y" . y . " w10 h10 BackgroundTrans 0x200" . (centered ? " Center" : ""), names[i]))
        }
        g.SetFont("s9 norm c000000")
        for name in this.LineAfter
            this._headLines.Push(this._Fill(x, y, 1, hh, MenuTable.LineColor))
        this._SetRowHeight()
        this._lv.OnNotify(-12, (ctrl, lp) => this._OnDraw(ctrl, lp))        ; NM_CUSTOMDRAW
        this._lv.OnNotify(-180, (*) => this.CommitEdit())                   ; LVN_BEGINSCROLL
        this._lv.OnNotify(-2, (ctrl, lp) => this._Remember(lp))             ; NM_CLICK · NM_DBLCLK: 누른 자리
        this._lv.OnNotify(-3, (ctrl, lp) => this._Remember(lp))
        this._lv.OnEvent("Click", (*) => this._OnClick())
        this._lv.OnEvent("DoubleClick", (*) => this._OnDoubleClick())
        this._lv.OnEvent("ItemFocus", (ctrl, row) => this._Focused(row))

        ; 칸 위에 띄우는 입력 칸 둘 (글자 · 고르기)
        this._ed := g.Add("Edit", "x" . x . " y" . y . " w10 h10 Hidden -Multi")
        this._ed.OnEvent("LoseFocus", (ctrl, *) => this._LostFocus(ctrl))
        this._dd := g.Add("DropDownList", "x" . x . " y" . y . " w10 Hidden", [])
        this._dd.OnEvent("LoseFocus", (ctrl, *) => this._LostFocus(ctrl))
        ; CBN_SELENDOK: 목록에서 **골랐을 때만** 확정한다. Change 로 하면 화살표로 한 칸 내려갈 때마다 확정된다.
        ;   이 알림은 고른 값이 들어가기 직전에 올 수 있어 한 박자 뒤에 읽는다.
        this._dd.OnCommand(9, (*) => this._CommitSoon())

        this._PlaceHead()
        this._keys := ObjBindMethod(this, "_OnKey")
        OnMessage(0x100, this._keys)                 ; WM_KEYDOWN
        OnMessage(0x104, this._keys)                 ; WM_SYSKEYDOWN (Alt+↑↓)
    }

    ; 창이 닫히기 전에 부른다. 고치던 칸은 버린다.
    Destroy() {
        if IsObject(this._keys) {
            OnMessage(0x100, this._keys, 0)
            OnMessage(0x104, this._keys, 0)
        }
        this._keys := ""
        this._editing := ""
        this._view := []
        this._draft := ""
        this._on := ""
    }

    ; ------------------------------------------------------------------ 보이기

    RowCount => this._view.Length
    IsEditing => IsObject(this._editing)
    Seq => this._seq
    ColumnTitle(col) => this._lang.Tr(this.Look[this.Columns[col]].Key)
    ColumnIndex(name) {
        for i, one in this.Columns {
            if (one = name)
                return i
        }
        return 0
    }
    Control => this._lv

    ; 고치는 중인 칸의 글자가 사본과 다른가 (아직 확정하지 않은 입력이 있다)
    HasPendingText() {
        e := this._editing
        if !IsObject(e)
            return false
        value := this._EditValue()
        if (e.Name = "order")
            return value != "" && StrCompare(value, String(e.Row)) != 0
        return StrCompare(value, this._draft.CellText(this._seq, e.Row, e.Name), true) != 0
    }

    ; 편집 사본과 누름 횟수를 바꿔 처음부터 그린다. 고치던 칸은 버린다 (확정하려면 먼저 CommitEdit).
    SetDraft(draft, seq, selectRow := 1) {
        this._CloseEditor(false)
        this._draft := draft
        this._seq := seq
        this._Fill_(selectRow)
    }

    ; 사본이 밖에서 바뀌었다 (1단 이름 바꾸기 등). 고른 줄과 굴린 자리를 지킨다.
    Refresh(selectRow := 0) {
        if !IsObject(this._draft)
            return
        fresh := this._ReadRows()
        if (fresh.Length != this._view.Length || selectRow > 0) {
            this._Fill_(selectRow > 0 ? selectRow : this.FocusedRow())
            return
        }
        old := this._view
        this._view := fresh
        for i, row in fresh {
            for c, text in row.Cells {
                if (StrCompare(text, old[i].Cells[c], true) != 0)
                    this._lv.Modify(i, "Col" . c, text)
            }
        }
        DllCall("InvalidateRect", "Ptr", this._lv.Hwnd, "Ptr", 0, "Int", 1)
    }

    _Fill_(selectRow) {
        ctl := this._lv
        top := SendMessage(0x1027, 0, 0, ctl)                 ; LVM_GETTOPINDEX
        this._view := []                                      ; 채우는 동안 옛 줄로 칠하지 않는다
        fresh := this._ReadRows()
        ctl.Opt("-Redraw")
        try {
            ctl.Delete()
            for row in fresh
                ctl.Add("", row.Cells*)
            this._view := fresh
            n := fresh.Length
            if n {
                ctl.Modify(n, "Vis")
                ctl.Modify(Min(top + 1, n), "Vis")
                this._Select(Max(1, Min(selectRow, n)))
            }
        } finally
            ctl.Opt("+Redraw")
        if !fresh.Length
            this._Focused(0)
    }

    FocusedRow() {
        row := 0
        try row := this._lv.GetNext(0, "Focused")
        return row
    }

    FocusCell(row, col) {
        if (row < 1 || row > this._view.Length)
            return
        this._lastCol := col
        this._Select(row)
        this._lv.Focus()
        this._Focused(row)
    }

    _Select(row) {
        this._lv.Modify(0, "-Select")
        this._lv.Modify(row, "Select Focus Vis")
    }

    _Focused(row) {
        DllCall("InvalidateRect", "Ptr", this._lv.Hwnd, "Ptr", 0, "Int", 0)       ; 지금 칸의 테두리가 옮겨 간다
        if IsObject(this._on)
            this._on.Focused.Call(row, this._lastCol)
    }

    _Refused(text) {
        if IsObject(this._on)
            this._on.Refused.Call(text)
    }

    _MayEdit() => (IsObject(this._draft) && IsObject(this._on) && this._on.Allowed.Call())

    ; 사본을 고친 뒤: 다시 그리고 알린다
    _Changed(selectRow := 0) {
        this.Refresh(selectRow)
        if IsObject(this._on)
            this._on.Changed.Call()
        this._Focused(this.FocusedRow())
    }

    ; ------------------------------------------------------------------ 줄 단위

    ; 고른 줄 아래에 넣고 곧바로 첫 칸(NewRowCol)을 연다.
    AddRow() {
        this.CommitEdit()
        if !this._MayEdit()
            return
        if !this._CanAdd()
            return
        row := this._draft.AddRow(this._seq, this.FocusedRow())
        this._Changed(row)
        this.BeginEdit(row, this.ColumnIndex(this.NewRowCol))
    }

    AddSeparator() {
        this.CommitEdit()
        if !this._MayEdit()
            return
        if !this._CanAdd()
            return
        this._Changed(this._draft.AddSeparator(this._seq, this.FocusedRow()))
    }

    DeleteSelected() {
        this.CommitEdit()
        if !this._MayEdit()
            return
        picked := []
        row := 0
        while (row := this._lv.GetNext(row))
            picked.Push(row)
        if !picked.Length
            return
        this._draft.DeleteRows(this._seq, picked)
        this._Changed(Max(1, Min(picked[1], this._draft.RowCount(this._seq))))
        this._lv.Focus()
    }

    MoveBy(delta) {
        this.CommitEdit()
        row := this.FocusedRow()
        if (!row || !this._MayEdit() || row + delta < 1 || row + delta > this._view.Length)
            return
        this._draft.MoveBy(this._seq, row, delta)
        this._Changed(row + delta)
    }

    ToggleRow(row) {
        this.CommitEdit()
        if (row < 1 || row > this._view.Length || !this._MayEdit())
            return
        col := this.ColumnIndex("enabled")
        this._lastCol := col
        if !this._draft.CellSpec(this._seq, row, "enabled").Editable {
            this._Refused(this._WhyNot(row, col))
            return
        }
        this._draft.SetCell(this._seq, row, "enabled", this._draft.CellText(this._seq, row, "enabled") = "1" ? "0" : "1")
        this._Changed()
    }

    ; ------------------------------------------------------------------ 칸 고치기

    ; 그 칸을 고치는 상태로 연다. 고칠 수 없는 칸이면 까닭을 알리고 false.
    BeginEdit(row, col) {
        this.CommitEdit()
        if (row < 1 || row > this._view.Length || !this._MayEdit())
            return false
        name := this.Columns[col]
        isOrder := (name = "order")
        spec := isOrder ? { Editable: true, Input: "text", Choices: [] } : this._draft.CellSpec(this._seq, row, name)
        this._lastCol := col
        if !spec.Editable {
            this._Refused(this._WhyNot(row, col))
            return false
        }
        if (spec.Input = "toggle")
            return false                              ; 사용 칸은 한 번 누르기 · Space
        this._Select(row)
        value := isOrder ? String(row) : this._draft.CellText(this._seq, row, name)
        isList := (spec.Input = "choice")
        ctl := isList ? this._dd : this._ed
        if isList {
            this._dd.Delete()
            pick := 0
            for i, choice in spec.Choices {
                this._dd.Add([(name = "action") ? ActionRegistry.DisplayName(choice, this._lang) : choice])
                if (StrCompare(choice, value, false) = 0)
                    pick := i
            }
            this._dd.Value := pick                    ; 목록에 없는 값(지워진 본문)이면 아무것도 고르지 않은 채 연다
        } else {
            this._ed.Opt(isOrder ? "+Number" : "-Number")
            this._ed.Value := value
        }
        rc := this._CellRect(row, col)
        ; HWND_TOP + SWP_SHOWWINDOW. 고르기 칸의 높이는 펼친 목록까지다.
        DllCall("SetWindowPos", "Ptr", ctl.Hwnd, "Ptr", 0, "Int", rc.X, "Int", rc.Y, "Int", rc.W, "Int", isList ? rc.H * 9 : rc.H, "UInt", 0x40)
        ctl.Visible := true
        ctl.Focus()
        ; ★ 초점을 준 **다음에** 켠다 - 앞서 닫은 칸의 늦은 알림(_LostFocus)이 그 사이에 오면 막 연 칸을 닫는다
        this._editing := { Row: row, Col: col, Name: name, Choices: spec.Choices, IsList: isList }
        if isList
            SendMessage(0x14F, 1, 0, ctl)             ; CB_SHOWDROPDOWN
        else
            SendMessage(0xB1, 0, -1, ctl)             ; EM_SETSEL 전체
        this._Focused(row)
        return true
    }

    ; 고치던 칸을 확정한다. 틀린 값이어도 받아 빨간 칸으로 보인다 (적용이 막힌다).
    ;   backToTable: 초점을 표로 돌린다 (Enter · 목록에서 고름). 다른 곳을 눌러 확정할 때는 그 초점을 뺏지 않는다.
    ;   사본이 받지 않은 글이면 false.
    CommitEdit(backToTable := false) {
        e := this._editing
        if !IsObject(e)
            return true
        if (!IsObject(this._draft) || e.Row > this._draft.RowCount(this._seq)) {
            this._CloseEditor(backToTable)
            return true
        }
        value := this._EditValue()
        this._CloseEditor(backToTable)
        if (e.Name = "order") {
            to := this._draft.MoveTo(this._seq, e.Row, value)     ; 못 쓰는 글이면 제자리를 돌려준다
            if (to = e.Row)
                this._Focused(e.Row)
            else
                this._Changed(to)
            return true
        }
        changed := []
        try {
            changed := this._draft.SetCell(this._seq, e.Row, e.Name, value)
        } catch as err {
            this._Focused(e.Row)
            this._Refused(this._lang.ErrText(err))    ; [sep] 을 이름으로 적은 경우 등 - 옛 값 그대로다
            return false
        }
        if changed.Length
            this._Changed()
        else
            this._Focused(e.Row)
        return true
    }

    ; ★ 이 알림은 한 박자 늦게 올 수 있다. 그 사이 같은 입력 칸을 다른 자리에 다시 열었으면(Tab) 초점은 돌아와 있다 -
    ;   지금도 초점이 없을 때만 확정한다.
    _LostFocus(ctl) {
        e := this._editing
        if (IsObject(e) && (e.IsList ? this._dd : this._ed) == ctl && DllCall("GetFocus", "Ptr") != ctl.Hwnd)
            this.CommitEdit()
    }

    CancelEdit() {
        e := this._editing
        this._CloseEditor(true)
        if IsObject(e)
            this._Focused(e.Row)
    }

    _EditValue() {
        e := this._editing
        if !e.IsList
            return this._ed.Value
        pick := SendMessage(0x147, 0, 0, this._dd)            ; CB_GETCURSEL
        pick := (pick > 0x7FFFFFFF) ? -1 : pick               ; CB_ERR
        return (pick >= 0 && pick < e.Choices.Length) ? e.Choices[pick + 1] : this._draft.CellText(this._seq, e.Row, e.Name)
    }

    _CommitSoon() {
        e := this._editing
        if IsObject(e)
            SetTimer(() => (this._editing == e ? this.CommitEdit(true) : 0), -10)
    }

    ; ★ 먼저 "고치는 중" 을 끈다 - 숨기거나 초점을 옮기면 LoseFocus 가 다시 확정하러 온다.
    _CloseEditor(backToTable) {
        e := this._editing
        this._editing := ""
        if !IsObject(e)
            return
        if e.IsList
            SendMessage(0x14F, 0, 0, this._dd)        ; 펼친 목록을 접고 숨긴다 (CB_SHOWDROPDOWN)
        if backToTable
            this._lv.Focus()
        (e.IsList ? this._dd : this._ed).Visible := false
    }

    ; 확정하고 옆의 고칠 수 있는 칸으로. 사용 칸과 쓰지 않는 칸은 건너뛴다.
    _EditNext(dir) {
        e := this._editing
        if (!this.CommitEdit(true) || !IsObject(e) || !IsObject(this._draft))      ; 거절된 글이면 까닭을 남기고 멈춘다
            return
        ; 순서 칸에서 줄을 옮겼으면 옮겨 간 줄에서 잇는다
        row := (e.Name = "order") ? this.FocusedRow() : e.Row
        col := e.Col
        loop this._view.Length * this.Columns.Length {
            col += dir
            if (col > this.Columns.Length)
                row += 1, col := 1
            if (col < 1)
                row -= 1, col := this.Columns.Length
            if (row < 1 || row > this._view.Length)
                return
            name := this.Columns[col]
            if (name = "order")
                continue
            spec := this._draft.CellSpec(this._seq, row, name)
            if (spec.Editable && spec.Input != "toggle") {
                this.BeginEdit(row, col)
                return
            }
        }
    }

    _WhyNot(row, col) {
        if this._view[row].IsSeparator
            return this._lang.Tr("settings.cellSeparator")
        return this._lang.Tr(this._view[row].Used[col] ? "settings.cellLocked" : "settings.cellUnused", this.ColumnTitle(col))
    }

    ; ------------------------------------------------------------------ 누르기 · 키

    _OnClick() {
        if !this._HitTest(&row, &col)
            return
        this._lastCol := col
        if (this.Columns[col] = "enabled")
            this.ToggleRow(row)
        else
            this._Focused(row)
    }

    _OnDoubleClick() {
        if !this._HitTest(&row, &col)
            return
        ; 빠르게 두 번 누르면 첫 번째는 Click, 두 번째는 DoubleClick 으로 온다 - 사용 칸은 둘 다 바꾼다
        if (this.Columns[col] = "enabled")
            this.ToggleRow(row)
        else
            this.BeginEdit(row, col)
    }

    ; 돌려주는 0 은 "여기서 처리했다" (그 키를 컨트롤 · 창에 넘기지 않는다). 아무것도 안 돌려주면 그대로 간다.
    _OnKey(vk, lParam, msg, hwnd) {
        if !IsObject(this._draft)
            return
        e := this._editing
        if (IsObject(e) && hwnd = (e.IsList ? this._dd : this._ed).Hwnd) {
            if (msg != 0x100)
                return
            switch vk {
                case 0x0D: this.CommitEdit(true)                              ; Enter
                case 0x1B: this.CancelEdit()                                  ; Esc
                case 0x09: this._EditNext(GetKeyState("Shift") ? -1 : 1)      ; Tab
                default: return
            }
            return 0
        }
        if (hwnd != this._lv.Hwnd)
            return
        if (msg = 0x104) {
            if (vk != 0x26 && vk != 0x28)
                return
            this.MoveBy(vk = 0x26 ? -1 : 1)                                   ; Alt+↑ · Alt+↓
            return 0
        }
        if (vk = 0x20 && (GetKeyState("Ctrl") || GetKeyState("Shift")))       ; 여러 줄 고르기 - 표가 하던 대로
            return
        row := this.FocusedRow()
        switch vk {
            case 0x0D, 0x71:                                                  ; Enter · F2
                toggles := (this.Columns[this._lastCol] = "enabled")
                this.BeginEdit(row, toggles ? this.ColumnIndex(this.NewRowCol) : this._lastCol)
            case 0x20: this.ToggleRow(row)                                    ; Space
            case 0x25, 0x27:                                                  ; ← · → : 지금 칸을 옆으로
                this._lastCol := Max(1, Min(this._lastCol + (vk = 0x25 ? -1 : 1), this.Columns.Length))
                this._Focused(row)
            case 0x2E: this.DeleteSelected()                                  ; Delete
            default: return
        }
        return 0
    }

    ; ------------------------------------------------------------------ 칠하기

    _OnDraw(ctrl, lp) {
        stage := ListDraw.Stage(lp)
        if (stage = ListDraw.PrePaint)
            return ListDraw.WantItems
        if (stage = ListDraw.ItemPrePaint) {
            ; ★ Windows 가 고른 줄을 진한 파랑으로 덮으면 그 줄의 노란 칸 · 빨간 칸이 안 보인다 - "골랐다" 를 지우고 우리가 칠한다
            ListDraw.ForgetSelection(lp)
            return ListDraw.WantItems | ListDraw.WantItemPost
        }
        row := ListDraw.Item(lp)
        if (row < 1 || row > this._view.Length)
            return 0
        one := this._view[row]
        if (stage = ListDraw.CellPrePaint) {
            ListDraw.ForgetSelection(lp)
            color := MenuTable.CellColor(one, ListDraw.Cell(lp), this._IsPicked(row))
            ListDraw.SetColors(lp, color.Ink, color.Paper)
            return ListDraw.NewFont
        }
        if (stage = ListDraw.ItemPostPaint)
            this._DrawLines(ListDraw.Canvas(lp), row, one)
        return 0
    }

    _IsPicked(row) => (SendMessage(0x102C, row - 1, 2, this._lv) & 2) != 0        ; LVM_GETITEMSTATE · LVIS_SELECTED

    ; 칸의 글자색 · 바탕색. 틀림 > 바뀜 > 고른 줄 > 구분선 · 꺼짐 · 반복 · 안 씀 (순수 함수 - 시험이 부른다)
    static CellColor(one, col, picked := false) {
        ink := MenuTable.Ink, paper := MenuTable.Paper
        if one.IsSeparator {
            ink := MenuTable.BandInk, paper := MenuTable.BandPaper
        } else {
            if !one.Used[col]
                paper := MenuTable.UnusedPaper
            if one.IsOff
                ink := MenuTable.OffInk
            else if (one.GrayLevel1 && MenuTableView.Columns[col] = "level1")
                ink := MenuTable.RepeatInk
        }
        if picked
            paper := MenuTable.PickedPaper
        if (one.Changed[col] && (one.Used[col] || col = 1))
            paper := MenuTable.EditedPaper
        if (one.Errors[col] != "")
            ink := MenuTable.WrongInk, paper := MenuTable.WrongPaper
        return { Ink: ink, Paper: paper }
    }

    _DrawLines(hdc, row, one) {
        rc := Buffer(16, 0)
        SendMessage(0x100E, row - 1, rc.Ptr, this._lv)        ; LVM_GETITEMRECT (LVIR_BOUNDS)
        left := NumGet(rc, 0, "Int"), top := NumGet(rc, 4, "Int"), right := NumGet(rc, 8, "Int"), bottom := NumGet(rc, 12, "Int")
        pen := DllCall("CreatePen", "Int", 0, "Int", 1, "UInt", MenuTable.LineInk, "Ptr")
        old := DllCall("SelectObject", "Ptr", hdc, "Ptr", pen, "Ptr")
        line(x1, y1, x2, y2) => (DllCall("MoveToEx", "Ptr", hdc, "Int", x1, "Int", y1, "Ptr", 0)
            , DllCall("LineTo", "Ptr", hdc, "Int", x2, "Int", y2))
        if one.GroupTop
            line(left, top, right, top)
        if !one.IsSeparator {
            for name in this.LineAfter {
                x := this._ColumnRight(this.ColumnIndex(name)) + left - 1
                line(x, top, x, bottom)
            }
        }
        DllCall("SelectObject", "Ptr", hdc, "Ptr", old)
        DllCall("DeleteObject", "Ptr", pen)
        ; 지금 칸: Enter · F2 가 열 칸이다
        if (row = this.FocusedRow() && this._IsPicked(row)) {
            NumPut("Int", left + this._ColumnRight(this._lastCol - 1), "Int", top, "Int", left + this._ColumnRight(this._lastCol), "Int", bottom, rc)
            brush := DllCall("CreateSolidBrush", "UInt", MenuTable.CellFrame, "Ptr")
            DllCall("FrameRect", "Ptr", hdc, "Ptr", rc, "Ptr", brush)
            DllCall("DeleteObject", "Ptr", brush)
        }
    }

    ; 첫 칸부터 이 칸까지의 넓이 (실제 픽셀)
    _ColumnRight(col) {
        total := 0
        loop col
            total += SendMessage(0x101D, A_Index - 1, 0, this._lv)      ; LVM_GETCOLUMNWIDTH
        return total
    }

    ; ------------------------------------------------------------------ 자리

    _Fill(x, y, w, h, color) => this._gui.Add("Progress", "x" . x . " y" . y . " w" . w . " h" . h
        . " Smooth Disabled c" . color . " Background" . color, 100)

    ; 줄 높이는 작은 그림 목록의 높이를 따른다
    _SetRowHeight() {
        h := Round(MenuTable.RowHeight * A_ScreenDPI / 96)
        images := DllCall("comctl32\ImageList_Create", "Int", 1, "Int", h, "UInt", 0x20, "Int", 1, "Int", 1, "Ptr")
        SendMessage(0x1003, 1, images, this._lv)              ; LVM_SETIMAGELIST (목록이 없어질 때 함께 지운다)
    }

    ; 컨트롤의 부모 창 기준 좌표로. ★ Tab3 안의 컨트롤은 부모가 창이 아니라 탭의 속 창이다.
    _ToParent(&x, &y) {
        pt := Buffer(8, 0)
        NumPut("Int", x, "Int", y, pt)
        parent := DllCall("GetParent", "Ptr", this._lv.Hwnd, "Ptr")
        DllCall("MapWindowPoints", "Ptr", this._lv.Hwnd, "Ptr", parent, "Ptr", pt, "UInt", 1)
        x := NumGet(pt, 0, "Int"), y := NumGet(pt, 4, "Int")
    }

    ; 머리글 글자와 세로선을 목록의 실제 칸 넓이(픽셀)에 맞춘다
    _PlaceHead() {
        x := 0, y := 0
        this._ToParent(&x, &y)
        hh := Round(MenuTable.HeadHeight * A_ScreenDPI / 96)
        pad := Round(6 * A_ScreenDPI / 96)
        top := y - 1 - hh
        place(ctl, px, w) => DllCall("SetWindowPos", "Ptr", ctl.Hwnd, "Ptr", 0, "Int", px, "Int", top, "Int", w, "Int", hh, "UInt", 0x14)
        for i, ctl in this._heads
            place(ctl, x + this._ColumnRight(i - 1) + pad, this._ColumnRight(i) - this._ColumnRight(i - 1) - 2 * pad)
        for i, name in this.LineAfter
            place(this._headLines[i], x + this._ColumnRight(this.ColumnIndex(name)) - 1, 1)
    }

    ; 칸의 자리 (부모 창 기준, 실제 픽셀)
    _CellRect(row, col) {
        rc := Buffer(16, 0)
        SendMessage(0x100E, row - 1, rc.Ptr, this._lv)
        x := NumGet(rc, 0, "Int") + this._ColumnRight(col - 1), y := NumGet(rc, 4, "Int")
        h := NumGet(rc, 12, "Int") - y
        this._ToParent(&x, &y)
        return { X: x, Y: y, W: this._ColumnRight(col) - this._ColumnRight(col - 1), H: h }
    }

    ; ★ 누른 자리는 **누른 순간의 알림**(NMITEMACTIVATE.ptAction)에서 얻는다. Click 이벤트는 한 박자 늦게 오므로 그때의
    ;   마우스 자리를 보면, 누르고 바로 마우스를 뺀 사람의 옆 칸이 열리거나 다른 줄의 사용이 꺼진다.
    _Remember(lp) {
        at := 3 * A_PtrSize + 20
        this._pressed := { X: NumGet(lp, at, "Int"), Y: NumGet(lp, at + 4, "Int") }
    }

    _HitTest(&row, &col) {
        if !IsObject(this._pressed)
            return false
        hit := Buffer(24, 0)
        NumPut("Int", this._pressed.X, "Int", this._pressed.Y, hit)
        SendMessage(0x1039, 0, hit.Ptr, this._lv)             ; LVM_SUBITEMHITTEST
        row := NumGet(hit, 12, "Int") + 1
        col := NumGet(hit, 16, "Int") + 1
        return row >= 1 && row <= this._view.Length && col >= 1 && col <= this.Columns.Length
    }
}
