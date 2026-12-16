#Requires AutoHotkey v2.0

; ==============================================================================
; src/ui/GroupTable.ahk - [수신자 그룹] 탭 오른쪽의 주소 표 (L3)
; 설계: docs/design/menu-editor.md §2.4
;
; 메뉴 표(MenuTable)를 물려받는다 - 칸을 고치는 법 · 노란 칸 · 빨간 칸이 두 탭에서 같아야 하기 때문이다.
; 다른 것은 칸의 모양과 줄뿐이다. 편집 사본은 GroupDraft, 메뉴 표의 "누름 횟수" 자리에는 고른 그룹의 이름이 들어간다.
; ==============================================================================

class GroupTable extends MenuTable {
    static Look := Map(
        "email",   { W: 290, Key: "settings.colEmail" },
        "person",  { W: 150, Key: "settings.colName" },
        "note",    { W: 222, Key: "settings.colNote" },
        "enabled", { W: 48,  Key: "settings.colEnabled", Center: true })

    Columns => GroupDraft.Columns
    Look => GroupTable.Look
    LineAfter => []
    NewRowCol => "email"
    _lastCol := 1
    _ReadRows() => this._draft.ViewOf(this._seq, this._lang)
    _CanAdd() => this._draft.CanAddTo(this._seq)

    MoveBy(delta) => 0                  ; 주소의 순서는 뜻이 없다
    AddSeparator() => 0
}
