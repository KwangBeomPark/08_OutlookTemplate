#Requires AutoHotkey v2.0

; ==============================================================================
; src/domain/MenuTableView.ahk
; L1 순수 도메인: 메뉴 표의 줄마다 **무엇을** 보일지. 설계: docs/design/menu-editor.md §4.2
;
; 어느 1단이 반복이라 흐린가, 어느 줄 위에 묶음 선이 있나, 어느 칸을 이 동작이 쓰지 않나, 어느 칸이
; 바뀌었고(노랑) 틀렸나(빨강) 를 여기 한 곳에서 정한다. 색 값 · 넓이 · 칠하는 법은 화면(L3)에 있다.
; ==============================================================================

class MenuTableView {
    ; 칸의 순서와 이름. ★ 순서는 **여기 한 곳**이다 - 화면은 이 이름으로 넓이 · 머리글을 찾는다.
    static Columns := ["order", "level1", "level2", "action", "to_groups", "to_emails", "cc_groups", "cc_emails", "run", "enabled"]

    static ColumnIndex(name) {
        for i, one in MenuTableView.Columns {
            if (one = name)
                return i
        }
        return 0
    }

    ; 그 누름 횟수의 줄들. 줄마다:
    ;   Cells[10]   보이는 글자           Used[10]    이 줄이 쓰는 칸인가 (아니면 옅은 바탕)
    ;   Changed[10] 적용하지 않은 변경    Errors[10]  틀린 까닭 ("" = 맞음). 순서 칸의 Changed = 옮긴 줄
    ;   GrayLevel1  바로 위 줄과 같은 1단 GroupTop    1단이 바뀌는 줄 (위에 옅은 선)
    ;   IsSeparator 구분선                IsOff       꺼진 줄
    static Rows(draft, seq, useLang := "") {
        ul := IsObject(useLang) ? useLang : Lang("ko")
        errors := Map()
        for one in draft.Problems(ul, seq) {
            key := one.Index . "/" . one.Col
            errors[key] := errors.Has(key) ? errors[key] . "`n" . one.Message : one.Message
        }
        rows := draft.RowsOf(seq)
        dirty := draft.TablesChanged()          ; 적용할 표가 처음과 같으면 노란 칸도 없다
        out := []
        prev := ""
        for i, mrow in rows {
            view := { Cells: [], Used: [], Changed: [], Errors: [], GrayLevel1: false, GroupTop: false
                , IsSeparator: mrow.IsSeparator, IsOff: !mrow.IsEnabled }
            for col in MenuTableView.Columns {
                isOrder := (col = "order")
                view.Cells.Push(isOrder ? MenuDraft.RowNo(i, rows.Length) : MenuTableView._Text(draft, seq, i, col, mrow, ul))
                view.Used.Push(isOrder || draft.CellUsed(seq, i, col))
                view.Changed.Push(dirty && (isOrder ? (draft.IsNewRow(seq, i) || draft.IsMoved(seq, i)) : draft.CellChanged(seq, i, col)))
                view.Errors.Push(errors.Get(i . "/" . col, ""))
            }
            ; 1단 구분선은 그 자체가 나누는 띠다 - 그 아래 줄은 이름이 같아도 다시 진하게 쓰고 선은 긋지 않는다
            if (IsObject(prev) && !prev.IsGroupSeparator && !mrow.IsGroupSeparator) {
                same := (StrCompare(Trim(prev.Level1), Trim(mrow.Level1), Catalog.MenuNameSense) = 0)
                view.GrayLevel1 := same
                view.GroupTop := !same
            }
            prev := mrow
            out.Push(view)
        }
        return out
    }

    static _Text(draft, seq, i, col, mrow, ul) {
        if (mrow.IsGroupSeparator && col = "level1") || (mrow.IsItemSeparator && col = "level2")
            return ul.Tr("settings.sepText")
        value := draft.CellText(seq, i, col)
        if (col = "enabled")
            return (value = "1") ? "✓" : ""
        if (col != "action" || value = "")
            return value
        shown := ActionRegistry.DisplayName(value, ul)
        return (value = MenuDraft.LockedAction) ? ul.Tr("dom.drRunCommand", shown) : shown
    }
}
