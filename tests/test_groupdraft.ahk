#Requires AutoHotkey v2.0

; ==============================================================================
; test_groupdraft.ahk - domain/GroupDraft.ahk (편집 사본의 그룹 표) 검증
;   메뉴 편집 사본과 이어지는 것(그룹 목록 · 빨간 메뉴 칸 · 한 번의 적용)은 뒤쪽에서 MenuDraft 로 본다.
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
#Include ..\src\domain\RecipientMigration.ahk
#Include ..\src\domain\EditSession.ahk
#Include ..\src\domain\TableDiff.ahk
#Include ..\src\domain\FirstSetup.ahk
#Include ..\src\domain\GroupDraft.ahk
#Include ..\src\domain\MenuDraft.ahk
#Include fixtures\CatalogFixture.ahk

T.Init("GroupDraft")

; G1: kim · lee(꺼짐) · G2: park · G1: choi  (한 그룹의 줄이 떨어져 있다)
Rows() => [Fx.Rcpt("G1", "kim@corp.example", "Kim"), Fx.Rcpt("G1", "lee@corp.example", "Lee", "0")
    , Fx.Rcpt("G2", "park@corp.example", "Park"), Fx.Rcpt("g1", "choi@corp.example", "Choi")]
Mails(list) {
    out := ""
    for one in list
        out .= (out = "" ? "" : " ") . StrReplace(one.Email, "@corp.example")
    return out
}
Full(rows, menus) => MenuDraft([Fx.Level("1", "L")], menus, [], "", rows)

; ------------------------------------------------------------------------------
; 1. 읽기
; ------------------------------------------------------------------------------
CaseReading() {
    z := [Fx.Rcpt("Zeta", "z@corp.example"), Fx.Rcpt("Alpha", "a@corp.example")]
    T.Equal(T.Join(GroupDraft(z).Names(), " "), "Zeta Alpha", "★ 표에 처음 나온 순서여야 합니다 (이름순이 아니다)")
    d := GroupDraft(Rows())
    T.Equal(T.Join(d.Names(), " "), "G1 G2", "대소문자만 다른 이름은 한 그룹입니다")
    T.Equal(d.RowCount("g1"), 3), T.Equal(Mails(d.RowsOf("G1")), "kim lee choi")
    T.Equal(d.ActiveCount("G1"), 2, "꺼진 주소를 세었습니다"), T.Equal(d.ActiveCount("none"), 0)
    T.Equal(d.CellText("G1", 2, "enabled"), "0"), T.Equal(d.CellText("G1", 3, "person"), "Choi")
    d.RowsOf("G1")[1].Email := "x"
    T.Equal(d.CellText("G1", 1, "email"), "kim@corp.example", "★ 준 줄을 고치자 사본이 바뀌었습니다")
    src := Rows(), d := GroupDraft(src)
    d.SetCell("G1", 1, "email", "new@corp.example")
    T.Equal(src[1].Email, "kim@corp.example", "★★ 원본(돌고 있는 설정)을 고쳤습니다")
}
T.Case("그룹과 그 주소를 표의 순서로 준다", "GD-01", CaseReading)

; ------------------------------------------------------------------------------
; 2. 고치기와 되돌리기
; ------------------------------------------------------------------------------
CaseEditing() {
    d := GroupDraft(Rows())
    T.False(d.IsChanged()), T.Equal(d.ChangedCount(), 0)
    T.Equal(d.SetCell("G1", 1, "email", " kim@corp.example ").Length, 0, "빈칸만 다른 글은 같은 글입니다")
    T.Equal(T.Join(d.SetCell("G1", 1, "email", "han@corp.example"), " "), "email")
    T.True(d.IsChanged()), T.Equal(d.ChangedCount(), 1), T.True(d.GroupChanged("g1")), T.False(d.GroupChanged("G2"))
    d.SetCell("G1", 1, "note", "메모")
    T.Equal(d.ChangedCount(), 1, "한 사람의 두 칸은 한 줄입니다")
    T.Equal(d.ToRows()[1].Email, "han@corp.example")
    d.SetCell("G1", 1, "email", "kim@corp.example"), d.SetCell("G1", 1, "note", "")
    T.False(d.IsChanged(), "★ 처음 글로 되돌렸는데 바뀐 것으로 남습니다")
    T.Throws((*) => d.SetCell("G1", 1, "group_id", "x"), "Unknown column")
    T.Throws((*) => d.CellText("G1", 9, "email"), "No such row")
}
T.Case("칸을 고치고 되돌리면 바뀐 것이 없다", "GD-02", CaseEditing)

CaseSwitching() {
    raw := [Fx.Rcpt("G", "a@corp.example", "", "TRUE")]
    d := GroupDraft(raw)
    d.SetCell("G", 1, "enabled", "0")
    T.Equal(d.ActiveCount("G"), 0, "★ 끈 주소를 아직 셉니다")
    d.SetCell("G", 1, "enabled", "1")
    T.Equal(d.ActiveCount("G"), 1)
    T.False(d.IsChanged(), "TRUE 를 껐다 켠 것이 바뀜으로 남습니다")
    T.Equal(d.CellSpec("G", 1, "enabled").Input, "toggle")
}
T.Case("사용 칸을 껐다 켜면 처음 글자로 돌아온다", "GD-02", CaseSwitching)

CaseAddDelete() {
    d := GroupDraft(Rows())
    T.Equal(d.AddRow("G1", 1), 2, "고른 줄 아래에 넣지 않았습니다")
    d.SetCell("G1", 2, "email", "new@corp.example")
    T.Equal(Mails(d.RowsOf("G1")), "kim new lee choi")
    T.Equal(d.AddRow("g1"), 5), d.SetCell("G1", 5, "email", "last@corp.example")
    T.Equal(d.RowsOf("G1")[5].GroupId, "G1", "★ 표에 있는 철자를 따르지 않으면 이름이 둘로 적힙니다")
    T.Equal(d.ChangedCount(), 2)
    T.Equal(d.DeleteRows("G1", [2, 5, 2, 99]), 2, "겹친 번호 · 없는 번호를 세었습니다")
    T.False(d.IsChanged(), "넣은 줄을 지웠는데 바뀐 것이 남습니다")
    d.DeleteRows("G2", [1])
    T.Equal(T.Join(d.Names(), " "), "G1", "★ 주소를 다 지운 그룹이 남아 있습니다")
    T.Equal(Mails(d.ToRows()), "kim lee choi"), T.Equal(d.ChangedCount(), 1)
    T.True(d.GroupChanged("G2"))
}
T.Case("주소를 넣고 지운다", "GD-03", CaseAddDelete)

CaseReAdded() {
    ; 지웠다 똑같이 다시 넣으면 순서만 다르다 - 적용할 것이 있다면서 0 건이라고 하지 않는다
    d := GroupDraft(Rows())
    d.DeleteRows("G1", [1]), d.AddRow("G1")
    for col, text in Map("email", "kim@corp.example", "person", "Kim")
        d.SetCell("G1", 3, col, text)
    T.True(d.IsChanged()), T.Equal(d.ChangedCount(), 1)
}
T.Case("순서만 달라져도 바뀐 것이 0 건은 아니다", "GD-03", CaseReAdded)

CaseAddGroup() {
    d := GroupDraft(Rows())
    T.Equal(d.AddGroup("  Team_A "), "Team_A")
    T.Equal(T.Join(d.Names(), " "), "G1 G2 Team_A"), T.Equal(d.RowCount("team_a"), 1)
    T.Equal(d.ActiveCount("Team_A"), 0, "★ 주소를 안 적은 줄을 주소로 셉니다")
    T.Equal(d.Problems()[1].Group, "Team_A", "주소가 빈 줄은 틀린 칸입니다")
    T.Throws((*) => d.ToRows(), "email")
    for bad in [["", "비어"], ["g2", "이미 있습니다"], ["a;b", "세미콜론"], ["a,b", "쉼표"], ["kim@corp.example", "이메일 주소 모양"], ["A" . Chr(0x200B), "보이지 않는"]]
        T.Throws(((name) => (*) => d.AddGroup(name))(bad[1]), bad[2])
    T.Equal(d.Names().Length, 3, "거절한 이름이 들어갔습니다")
    T.False(d.CanAddTo("")), T.False(d.CanAddTo("a;b")), T.True(d.CanAddTo("OnlyInMenu")), T.True(d.CanAddTo("G1"))
    T.Throws((*) => d.AddRow(""), "cannot take")
}
T.Case("★ 새 그룹을 만들고, 못 쓰는 이름은 까닭을 말한다", "GD-04", CaseAddGroup)

; ------------------------------------------------------------------------------
; 3. 틀린 칸
; ------------------------------------------------------------------------------
CaseProblems() {
    why(email, on := "1", change := "") {
        d := GroupDraft([Fx.Rcpt("G", "kim@corp.example"), Fx.Rcpt("G", "a@corp.example", "", on)])
        d.SetCell("G", 2, "email", email)
        list := d.Problems()
        T.True(list.Length <= 1)
        return list.Length ? list[1].Index . "/" . list[1].Col . " " . list[1].Message : ""
    }
    T.Equal(why("lee@corp.example"), "")
    T.Contains(why(""), "2/email 이메일 주소를 적으세요")
    T.Contains(why("", "0"), "적으세요", "★ 꺼진 줄도 주소가 비면 표를 다시 읽지 못합니다")
    T.Contains(why("lee@corp"), "주소 모양이 아닙니다")
    T.Equal(why("lee@corp", "0"), "", "꺼진 줄의 주소 모양은 엔진도 보지 않습니다")
    T.Contains(why("KIM@corp.example"), "이미 있는 주소"), T.Equal(why("KIM@corp.example", "0"), "")
    T.Contains(why("lee" . Chr(0x200B) . "@corp.example"), "보이지 않는 글자")
    ; 쓰던 설정에 이미 있던 숨은 글자는 막지 않는다 - 상관없는 편집까지 못 한다
    d := GroupDraft([Fx.Rcpt("G", "lee" . Chr(0x200B) . "@corp.example")])
    T.Equal(d.Problems().Length, 0)
    ; 꺼져 있던 것을 켜면 새로 쓰는 주소다 (CandidateCheck 도 켜진 줄만 "쓰던 주소" 로 친다)
    d := GroupDraft([Fx.Rcpt("G", "lee" . Chr(0x200B) . "@corp.example", "", "0")])
    T.Equal(d.Problems().Length, 0)
    d.SetCell("G", 1, "enabled", "1")
    T.Equal(d.Problems().Length, 1, "★ 빨간 칸 없이 [적용] 에서야 거절됩니다")
    d := GroupDraft(Rows())
    d.SetCell("G1", 1, "email", "x"), d.SetCell("G2", 1, "email", "y")
    T.Equal(d.Problems().Length, 2), T.Equal(d.Problems("", "g2").Length, 1)
}
T.Case("★ 틀린 주소를 칸마다 짚는다", "GD-05", CaseProblems)

CaseProblemsAgreeWithTheEngine() {
    ; 빨간 칸이 없으면 엔진의 검증도 그룹 표에서 오류를 내지 않는다
    for email in ["kim@corp.example", "new@corp.example", "bad", "NEW@corp.example", "a@b", "한글@corp.example"] {
        for on in ["1", "0"] {
            rows := [Fx.Rcpt("G", "kim@corp.example"), Fx.Rcpt("G", "new@corp.example"), Fx.Rcpt("G", email, "", on)]
            T.Equal(GroupDraft(rows).Problems().Length = 0, Catalog([Fx.Level("1", "L")], [Fx.Item("1", "A", "a", "G")], rows, []).Validate().IsValid
                , "★ 화면과 검증의 판단이 다릅니다: " . email . " " . on)
        }
    }
}
T.Case("★ 빨간 칸의 판단은 엔진의 검증과 같다", "GD-05", CaseProblemsAgreeWithTheEngine)

CaseView() {
    d := GroupDraft(Rows())
    v := d.ViewOf("G1")
    T.Equal(T.Join(v[1].Cells, "|"), "kim@corp.example|Kim||✓"), T.Equal(v[2].Cells[4], ""), T.True(v[2].IsOff)
    d.SetCell("G1", 1, "person", "Kim 2"), d.SetCell("G1", 1, "email", "x"), d.AddRow("G1", 1)
    v := d.ViewOf("G1")
    T.Equal(T.Join([v[1].Changed[1], v[1].Changed[2], v[1].Changed[3]], ""), "110"), T.NotEqual(v[1].Errors[1], "")
    T.Equal(T.Join(v[2].Changed, ""), "1111", "새 줄은 모든 칸이 바뀐 것입니다"), T.NotEqual(v[2].Errors[1], "")
    T.Equal(T.Join(v[3].Changed, ""), "0000", "★ 옆 줄까지 노랗습니다")
    T.Equal(d.ViewOf("").Length, 0)
    ; 지웠다 똑같이 넣은 그룹은 다른 그룹이 바뀌어도 노랗지 않다 (왼쪽 목록과 같은 답)
    d := GroupDraft([Fx.Rcpt("A", "a@corp.example"), Fx.Rcpt("B", "b@corp.example")])
    d.DeleteRows("A", [1]), d.AddRow("A"), d.SetCell("A", 1, "email", "a@corp.example"), d.SetCell("B", 1, "person", "B")
    T.False(d.GroupChanged("A")), T.Equal(T.Join(d.ViewOf("A")[1].Changed, ""), "0000", "왼쪽은 흰데 오른쪽은 노랗습니다")
}
T.Case("주소 표의 줄마다 보일 것", "GD-06", CaseView)

; ------------------------------------------------------------------------------
; 4. 메뉴 편집 사본과 함께
; ------------------------------------------------------------------------------
Line(one) => one.GroupId . " " . one.Active . "/" . one.Count . " " . one.UsedCount . (one.Pending ? " !" : "")
Lines(d) {
    out := []
    for one in d.GroupList()
        out.Push(Line(one))
    return T.Join(out, ", ")
}

CaseGroupList() {
    menus := [Fx.Item("1", "A", "a1", "G1", "g1"), Fx.Item("1", "A", "a2", "G1,Wait", ""), Fx.Item("1", "A", "[sep]", "G1")
        , Fx.Item("1", "A", "a3", "G10", "", "", "0"), Fx.Act("1", "T", "u", "openurl", "https://example.com")]
    d := Full(Rows(), menus)
    T.Equal(Lines(d), "G1 2/3 2, G2 1/1 0, Wait 0/0 1 !"
        , "★ 쓰임은 메뉴 줄 수입니다 - 쉼표도 나누고, 한 줄은 한 번, 구분선은 빼고, G10 은 G1 이 아닙니다")
    ; 메뉴에서 새 이름을 적으면 바로 나오고, 주소를 넣으면 그룹이 된다
    d.SetCell("1", 1, "to_groups", "Later")
    T.Contains(Lines(d), "Later 0/0 1 !")
    d.Groups.AddRow("Wait")
    T.Contains(Lines(d), "Wait 0/1 1 !", "★ 주소가 빈 줄만 있는데 주소가 있다고 합니다")
    d.Groups.SetCell("Wait", 1, "email", "w@corp.example")
    T.Contains(Lines(d), "Wait 1/1 1,", "주소를 넣었는데 아직 필요하다고 합니다")
    ; 마지막 주소를 지우면 쓰는 메뉴가 있는 그룹은 주소 필요로 남고, 쓰지 않는 그룹은 없어진다
    d.Groups.DeleteRows("Wait", [1]), d.Groups.DeleteRows("G2", [1])
    T.Contains(Lines(d), "Wait 0/0 1 !"), T.False(InStr(Lines(d), "G2"))
    d.Groups.SetCell("G1", 1, "enabled", "0"), d.Groups.SetCell("G1", 3, "enabled", "0")
    T.Contains(Lines(d), "G1 0/3 2 !", "★ 모두 껐는데 주소가 필요하다고 하지 않습니다")
}
T.Case("★ 그룹 목록: 주소 수 · 쓰임 · 주소 필요", "GD-07", CaseGroupList)

CaseOneDraft() {
    d := Full(Rows(), [Fx.Item("1", "A", "a1", "G1")])
    T.False(d.IsDirty())
    d.Groups.SetCell("G1", 1, "email", "han@corp.example")
    T.True(d.IsDirty(), "★ 그룹만 고치면 적용할 것이 없다고 합니다")
    T.False(d.MenusDirty()), T.False(d.TablesChanged(), "그룹을 고쳤는데 메뉴 표가 바뀌었다고 합니다")
    n := d.Changes()
    T.Equal(n.Groups, 1), T.Equal(n.Cells + n.Added + n.Removed + n.Moved + n.Levels + n.Bodies, 0, "★ 메뉴의 변경으로 셌습니다")
    d.SetCell("1", 1, "level2", "a9")
    n := d.Changes()
    T.Equal(n.Groups . "/" . n.Cells, "1/1")
    p := d.ToParts()
    T.Equal(p.Groups[1].Email, "han@corp.example"), T.Equal(p.Groups.Length, 4), T.Equal(p.Menus[1].Level2, "a9")
    d.SetCell("1", 1, "level2", "a1")
    T.True(d.IsDirty()), T.False(d.MenusDirty())
}
T.Case("★ 메뉴와 그룹은 한 사본이다", "GD-08", CaseOneDraft)

CaseExtraColumnsSurvive() {
    raw := Fx.Raw(Map("group_id", "G1", "email", "kim@corp.example", "enabled", "1", "부서", "영업"))
    one := RowMapper.Hydrate(RecipientEntry, raw, RecipientEntry.TableName)
    d := Full([one], [Fx.Item("1", "A", "a1", "G1")])
    d.Groups.SetCell("G1", 1, "email", "han@corp.example")
    T.Equal(d.ToParts().Groups[1].ExtraColumns["부서"], "영업", "★ 손으로 더한 열이 사라집니다")
}
T.Case("손으로 더한 열은 그대로 남는다", "GD-08", CaseExtraColumnsSurvive)

CaseMenuCellsFollow() {
    ; 주소 모양 그룹 이름은 주소가 있는 동안만 그룹이다 (ClassifyRecipientToken) - 주소를 다 지우면 메뉴 칸이 틀린다
    d := Full([Fx.Rcpt("team@corp.example", "kim@corp.example"), Fx.Rcpt("G1", "lee@corp.example")], [Fx.Item("1", "A", "a1", "team@corp.example;G1")])
    T.Equal(d.Problems().Length, 0)
    d.Groups.DeleteRows("team@corp.example", [1])
    T.Equal(d.Problems().Length, 1, "★ 메뉴 칸의 판단이 처음 그룹 표에 머뭅니다")
}
T.Case("★ 메뉴 칸의 판단은 지금 그룹 표를 본다", "GD-08", CaseMenuCellsFollow)

CaseManyRows() {
    rows := [], menus := []
    loop 1000
        rows.Push(Fx.Rcpt("G" . Mod(A_Index, 100), "p" . A_Index . "@corp.example")), menus.Push(Fx.Item("1", "M" . (A_Index // 20), "r" . A_Index, "G" . Mod(A_Index, 100), "G1"))
    d := Full(rows, menus)
    start := A_TickCount
    d.Groups.SetCell("G5", 1, "email", "new@corp.example")
    d.GroupList(), d.Groups.Problems(), d.Groups.ViewOf("G5"), d.Changes()
    for one in d.GroupList()
        d.Groups.GroupChanged(one.GroupId)
    took := A_TickCount - start
    T.True(took < 3000, "주소 1000줄에서 한 번 고치는 셈이 " . took . "ms 걸립니다")
}
T.Case("주소 1000줄에서도 바로 답한다", "GD-09", CaseManyRows)

ExitApp T.Summary()
