#Requires AutoHotkey v2.0

; ==============================================================================
; test_menutableview.ahk - domain/MenuTableView.ahk (메뉴 표의 줄마다 무엇을 보일지) 검증
;
; 설계: docs/design/menu-editor.md §4.2 · §2.1. 색 값 · 넓이는 화면(L3)의 일이라 여기서 보지 않는다.
; ==============================================================================

#Include TestHarness.ahk
#Include ..\src\domain\I18n.ahk
#Include ..\src\domain\StringsCore.ahk
#Include ..\src\domain\StringsSettings.ahk
#Include ..\src\domain\StringsPreview.ahk
#Include ..\src\domain\StringsRoot.ahk
#Include ..\src\domain\StringsWorkbook.ahk
#Include ..\src\domain\StringsData.ahk
#Include ..\src\domain\StringsDomain.ahk
#Include ..\src\domain\Models.ahk
#Include ..\src\domain\ActionRegistry.ahk
#Include ..\src\domain\Catalog.ahk
#Include ..\src\domain\EditSession.ahk
#Include ..\src\domain\TableDiff.ahk
#Include ..\src\domain\FirstSetup.ahk
#Include ..\src\domain\GroupDraft.ahk
#Include ..\src\domain\MenuDraft.ahk
#Include ..\src\domain\MenuTableView.ahk
#Include fixtures\CatalogFixture.ahk

T.Init("MenuTableView")

; 01 A/a1  02 A/[sep]  03 a/a2(꺼짐)  04 B/b1  05 ---  06 B/url  07 Tools/snip  08 Tools/cmd
Make() {
    rows := [Fx.Item("1", "A", "a1", "G1", "G2", "", "1", "x@corp.example", "y@corp.example")
        , Fx.ItemSep("1", "A")
        , Fx.Item("1", "a", "a2", "G1", "", "BODY1", "0")
        , Fx.Item("1", "B", "b1", "G1")
        , Fx.GroupSep("1")
        , Fx.Act("1", "B", "url", "openurl", "https://example.com/a")
        , Fx.Act("1", "Tools", "snip", "pastesnippet", "", "BODY1")
        , Fx.Act("1", "Tools", "cmd", "runcommand", "calc.exe")
        , Fx.Item("2", "Z", "z", "G1")]
    rows[6].ToGroups := "G1"                                ; URL 열기 줄에 남은 받는 사람 - 보이지 않아야 한다
    groups := [Fx.Rcpt("G1", "g1@corp.example"), Fx.Rcpt("G2", "g2@corp.example")]
    return MenuDraft([Fx.Level("1", "L1"), Fx.Level("2", "L2")], rows, [Fx.Body("BODY1", "One", "b.html")], "", groups)
}

View(d, seq := "1", code := "ko") => MenuTableView.Rows(d, seq, Lang(code))
At(view, col) => view[MenuTableView.ColumnIndex(col)]
Marks(list) {
    out := ""
    for one in list
        out .= (one is Number) ? (one ? "1" : "0") : (one != "" ? "1" : "0")
    return out
}

CaseColumnsMatchTheDraft() {
    T.Equal(T.Join(MenuTableView.Columns, " "), "order level1 level2 action to_groups to_emails cc_groups cc_emails run enabled")
    T.Equal(MenuTableView.Columns.Length, MenuDraft.Fields.Count + 1, "순서 칸을 뺀 나머지는 편집 사본의 칸과 같습니다")
    for i, col in MenuTableView.Columns {
        if (i > 1)
            T.True(MenuDraft.Fields.Has(col), "★ 편집 사본이 모르는 칸: " . col)
    }
    T.Equal(MenuTableView.ColumnIndex("run"), 9)
    T.Equal(MenuTableView.ColumnIndex("nope"), 0)
}
T.Case("칸 목록은 편집 사본의 칸과 짝이 맞는다", "MV-01", CaseColumnsMatchTheDraft)

CaseCells() {
    v := View(Make())
    T.Equal(v.Length, 8, "그 누름 횟수의 줄만")
    T.Equal(T.Join(v[1].Cells, "|"), "01|A|a1|전달|G1|x@corp.example|G2|y@corp.example|NONE|✓")
    T.Equal(T.Join(v[3].Cells, "|"), "03|a|a2|전달|G1||||BODY1|")
    T.Equal(At(v[6].Cells, "run"), "https://example.com/a")
    T.Equal(At(v[6].Cells, "to_groups"), "", "★ 쓰지 않는 받는 사람을 보이면 그 사람에게 간다고 읽습니다")
    T.Equal(At(v[7].Cells, "run"), "BODY1")
    T.Contains(At(v[8].Cells, "action"), "화면에서 새로 만들 수 없음")
    T.Equal(At(v[8].Cells, "run"), "calc.exe")
    sep := Lang("ko").Tr("settings.sepText")
    T.Equal(At(v[5].Cells, "level1"), sep)
    T.Equal(At(v[2].Cells, "level1"), "A", "2단 구분선은 어느 1단의 것인지 보입니다")
    T.Equal(At(v[2].Cells, "level2"), sep)
    T.Equal(At(v[2].Cells, "action"), "")
    en := View(Make(), "1", "en")
    T.Contains(At(en[8].Cells, "action"), "cannot be created here")
    T.Equal(At(en[1].Cells, "action"), Lang("en").Tr("action.forward"))
}
T.Case("★ 칸에 보이는 글자", "MV-02", CaseCells)

CaseRowNumbers() {
    d := Make()
    loop 92
        d.AddRow("1")
    v := View(d)
    T.Equal(StrLen(At(v[1].Cells, "order")), 3, "100줄부터 세 자리로 맞춥니다")
    T.Equal(v[100].Cells[1], "100")
}
T.Case("줄 번호는 자리를 맞춘다", "MV-02", CaseRowNumbers)

CaseUsed() {
    v := View(Make())
    T.Equal(Marks(v[1].Used), "1111111111")
    T.Equal(Marks(v[6].Used), "1111000011", "URL 열기")
    T.Equal(Marks(v[7].Used), "1111000011", "상용구 넣기")
    T.Equal(Marks(v[8].Used), "1111000011", "명령 실행")
    T.Equal(Marks(v[5].Used), "1000000000", "1단 구분선")
    T.Equal(Marks(v[2].Used), "1100000000", "2단 구분선")
}
T.Case("★ 동작이 쓰지 않는 칸", "MV-03", CaseUsed)

CaseGroups() {
    v := View(Make())
    gray := "", top := "", sep := "", off := ""
    for one in v
        gray .= one.GrayLevel1, top .= one.GroupTop, sep .= one.IsSeparator, off .= one.IsOff
    T.True(StrCompare(gray, "01100001") = 0, "반복되는 1단 (대소문자만 달라도 같은 묶음): " . gray)
    T.True(StrCompare(top, "00010010") = 0, "1단이 바뀌는 줄 위의 선: " . top)
    T.True(StrCompare(sep, "01001000") = 0, "구분선: " . sep)
    T.True(StrCompare(off, "00100000") = 0, "꺼진 줄: " . off)
}
T.Case("★ 반복 1단은 흐리게, 1단이 바뀌면 선, 구분선 아래는 다시 진하게", "MV-04", CaseGroups)

CaseChangedAndErrors() {
    d := Make()
    d.SetCell("1", 1, "level2", "new")
    d.SetCell("1", 4, "to_emails", "kim@corp, lee@corp")
    d.MoveTo("1", 7, 1)
    v := View(d)
    T.Equal(At(v[1].Cells, "level2"), "snip")
    T.Equal(Marks(v[1].Changed), "1000000000", "옮긴 줄은 순서 칸만")
    T.Equal(Marks(v[2].Changed), "0010000000")
    T.Equal(Marks(v[3].Changed), "0000000000")
    T.Equal(Marks(v[5].Errors), "0000010000")
    msg := At(v[5].Errors, "to_emails")
    T.Contains(msg, "kim@corp")
    T.Contains(msg, "lee@corp", "★ 한 칸에 틀린 것이 둘이면 둘 다 말해야 합니다")
    added := d.AddRow("1", 1)
    v := View(d)
    T.Equal(Marks(v[added].Changed), "1111111111", "새 줄은 줄 전체")
    T.Equal(Marks(v[added].Errors), "0010100000", "새 줄은 2단과 받는 사람이 아직 비었습니다")
    T.Equal(Marks(View(d, "2")[1].Errors), "0000000000", "다른 누름 횟수의 틀림이 섞이지 않습니다")
}
T.Case("★ 노란 칸 · 빨간 칸", "MV-05", CaseChangedAndErrors)

; 지웠다 똑같이 다시 넣은 구분선: 적용할 것이 없는데 노랗게 보이면 [적용] 이 왜 꺼져 있는지 알 수 없다
CaseNothingToApplyShowsNoYellow() {
    d := Make()
    d.DeleteRows("1", [5])
    d.AddSeparator("1", 4)
    T.False(d.IsDirty())
    T.Equal(Marks(View(d)[5].Changed), "0000000000", "★ 적용할 것이 없는데 노란 칸이 있습니다")
    d.SetCell("1", 1, "level2", "new")
    T.Equal(Marks(View(d)[1].Changed), "0010000000")
}
T.Case("★ 적용할 것이 없으면 노란 칸도 없다", "MV-05", CaseNothingToApplyShowsNoYellow)

T.Case("줄이 없는 누름 횟수는 빈 목록이다", "MV-05", (*) => T.Equal(View(Make(), "9").Length, 0))

ExitApp T.Summary()
