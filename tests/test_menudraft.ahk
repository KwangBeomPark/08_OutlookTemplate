#Requires AutoHotkey v2.0

; ==============================================================================
; test_menudraft.ahk - domain/MenuDraft.ahk (메뉴 표의 편집 사본) 검증
;
; 설계: docs/design/menu-editor.md §4.1 · §2.3 · §2.7 · §3.4 · §3.11 (D19)
;
; 여기서 꼭 지켜야 하는 것:
;   1. 사본을 고쳐도 원본(돌고 있는 설정)은 그대로다
;   2. 무엇이 바뀌었는지(칸 · 새 줄 · 지운 줄 · 옮긴 줄)를 사람이 한 일 그대로 센다
;   3. 빨간 칸이 없으면 엔진 검증도 통과하고, 엔진이 막는 칸은 빨갛다 (두 판정이 어긋나지 않는다)
;   4. 예시 줄의 자리 표시 그룹은 그 줄에서만, 온전한 주소를 넣었을 때만 빠진다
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
#Include fixtures\CatalogFixture.ahk

T.Init("MenuDraft")

; ------------------------------------------------------------------------------
; 도우미
; ------------------------------------------------------------------------------
Draft(p) => MenuDraft(p.Levels, p.Menus, p.Bodies, "stamp", p.Groups)

; 1번: A/a1 A/a2 [sep] B/b1 · Tools/url · Tools/snip,  2번: A/a1 B/b1
Parts() {
    return {
        Levels: [Fx.Level("1", "First"), Fx.Level("2", "Second")],
        Menus: [
            Fx.Item("1", "A", "a1", "G1", "G2", "BODY1"),
            Fx.Item("1", "A", "a2", "G1;G10", "", "BODY1"),
            Fx.GroupSep("1"),
            Fx.Item("1", "B", "b1", "G2", "", "BODY2", "1", "x@corp.example"),
            Fx.Act("1", "Tools", "url", "openurl", "https://example.com/a"),
            Fx.Act("1", "Tools", "snip", "pastesnippet", "", "BODY1"),
            Fx.Item("2", "A", "a1", "G2", "", "NONE"),
            Fx.Item("2", "B", "b1", "G2", "", "NONE")],
        Groups: [Fx.Rcpt("G1", "g1@corp.example"), Fx.Rcpt("G2", "g2@corp.example"), Fx.Rcpt("G10", "g10@corp.example")],
        Bodies: [Fx.Body("BODY1", "One", "body1.html"), Fx.Body("BODY2", "Two", "body2.html")]
    }
}

; "A/a1 A/a2 ..." - 순서를 한눈에 견준다
Order(d, seq) {
    out := ""
    for mrow in d.RowsOf(seq)
        out .= (out = "" ? "" : " ") . (mrow.IsGroupSeparator ? "---" : mrow.Level1 . "/" . mrow.Level2)
    return out
}

Cols(list) => T.Join(list, ", ")

ProblemCols(d, seq := "") {
    out := ""
    for one in d.Problems(, seq)
        out .= (out = "" ? "" : " ") . one.Seq . ":" . one.Index . ":" . one.Col
    return out
}

Moved(d, seq) {
    out := ""
    for i, mrow in d.RowsOf(seq) {
        if d.IsMoved(seq, i)
            out .= (out = "" ? "" : " ") . mrow.Level2
    }
    return out
}

; 사본을 적용할 표 + 그룹 표로 엔진 검증을 돌린다
EngineErrors(d, groups) {
    p := d.ToParts()
    return Catalog(p.Levels, p.Menus, groups, p.Bodies).Validate().Errors
}

; ------------------------------------------------------------------------------
; 1. 사본 · 읽기
; ------------------------------------------------------------------------------

CaseDraftNeverTouchesTheSource() {
    p := Parts()
    p.Menus[1].ExtraColumns["my_note"] := "keep"
    d := Draft(p)
    d.SetCell("1", 1, "level2", "changed")
    d.RenameLevel("1", "Renamed")
    d.Row("1", 2).Level2 := "from outside"
    d.Row("1", 1).ExtraColumns["my_note"] := "from outside"
    T.Equal(p.Menus[1].Level2, "a1", "★ 원본 줄이 바뀌었습니다")
    T.Equal(p.Levels[1].Name, "First", "★ 원본 누름 횟수가 바뀌었습니다")
    T.Equal(d.Row("1", 2).Level2, "a2", "★ 돌려준 줄을 고쳤더니 사본이 바뀌었습니다")
    T.Equal(d.Row("1", 1).ExtraColumns["MY_NOTE"], "keep", "추가 열까지 사본이어야 하고 열 이름은 대소문자를 가리지 않습니다")
    p.Menus.RemoveAt(1)
    T.Equal(d.RowCount("1"), 6)
}
T.Case("★ 사본을 고쳐도 원본은 그대로다 (추가 열 포함)", "MD-01", CaseDraftNeverTouchesTheSource)

CaseReads() {
    p := Parts()
    p.Menus.Push(Fx.Item("7", "Lost", "row", "G1"))         ; 누름 횟수 표에 없는 번호
    d := Draft(p)
    T.Equal(Cols(d.Seqs()), "1, 2, 7", "메뉴에만 있는 번호도 보여야 고칠 수 있습니다")
    T.Equal(Cols(d.Level1Order("1")), "A, B, Tools")
    T.Equal(d.LevelName("2"), "Second")
    T.Equal(d.RowCount(1), 6, "숫자로 물어도 같습니다")
    id := d.IdOf("1", 4)
    d.DeleteRows("1", [1])
    T.Equal(d.IndexOf("1", id), 3, "번호표는 옮겨도 그 줄을 가리킵니다")
    T.Equal(d.IndexOf("2", id), 0)
    T.Throws(() => d.Row("1", 99), "No such row")
    T.Throws(() => d.Row("1", 0), "No such row")
    T.Equal(d.BaseStamp, "stamp")
}
T.Case("읽기: 누름 횟수 · 1단 순서 · 번호표", "MD-01", CaseReads)

; 1단 순서는 켜진 실행 줄이 처음 나오는 자리로 정해진다 (팝업과 같다)
CaseLevel1OrderFollowsEnabledRows() {
    d := Draft(Parts())
    d.SetCell("1", 1, "enabled", "0")
    d.SetCell("1", 2, "enabled", "0")
    T.Equal(Cols(d.Level1Order("1")), "B, Tools", "꺼진 줄만 남은 1단은 팝업에 없습니다")
    d.SetCell("1", 2, "enabled", "1")
    d.MoveTo("1", 2, 6)
    T.Equal(Cols(d.Level1Order("1")), "B, Tools, A")
}
T.Case("1단 순서 줄은 팝업의 순서다", "MD-01", CaseLevel1OrderFollowsEnabledRows)

; ------------------------------------------------------------------------------
; 2. 칸 고치기
; ------------------------------------------------------------------------------

CaseSetCell() {
    d := Draft(Parts())
    T.Equal(Cols(d.SetCell("1", 1, "level2", "  new name  ")), "level2")
    T.Equal(d.CellText("1", 1, "level2"), "new name", "앞뒤 공백을 다듬습니다")
    T.Equal(d.SetCell("1", 1, "level2", "new name").Length, 0, "같은 값은 바뀐 것이 아닙니다")
    T.True(d.CellChanged("1", 1, "level2"))
    T.False(d.CellChanged("1", 1, "level1"))
    T.True(d.IsDirty())
    T.Equal(d.Changes().Cells, 1)
    d.SetCell("1", 1, "level2", "a1")
    T.False(d.IsDirty(), "처음 값으로 되돌리면 바뀐 것이 없어야 합니다")
    ; ★ 화면이 번호를 진짜 숫자로 주면 AHK 의 == 는 1 과 "01" 을 같다고 한다
    d.SetCell("1", 1, "level2", "1")
    T.Equal(Cols(d.SetCell("1", 1, "level2", "01")), "level2", "★ 01 과 1 은 다른 이름입니다")
    T.Equal(StrLen(d.CellText("1", 1, "level2")), 2)
    T.Equal(Cols(d.SetCell("1", 1, "level2", 1)), "level2", "★ 숫자 1 을 주면 01 과 같다고 봅니다")
}
T.Case("★ 칸 고치기: 다듬기 · 되돌리면 안 바뀐 것 · 01 과 1", "MD-02", CaseSetCell)

CaseRunCellFollowsTheAction() {
    d := Draft(Parts())
    d.SetCell("1", 1, "run", "BODY2")
    T.Equal(d.Row("1", 1).BodyId, "BODY2")
    d.SetCell("1", 5, "run", "https://example.com/b")
    T.Equal(d.Row("1", 5).Target, "https://example.com/b", "URL 열기 줄의 입력/실행 칸은 target 입니다")
    T.Equal(d.Row("1", 5).BodyId, "")
    ; 빈 본문과 NONE 은 같은 뜻이다
    p := Parts()
    p.Menus[1].BodyId := ""
    d := Draft(p)
    T.Equal(d.CellText("1", 1, "run"), "NONE")
    T.Equal(d.SetCell("1", 1, "run", "NONE").Length, 0)
}
T.Case("입력/실행 칸은 동작에 따라 본문 ID 또는 주소다", "MD-02", CaseRunCellFollowsTheAction)

CaseEnabledKeepsTheOriginalText() {
    p := Parts()
    p.Menus[1].Enabled := "TRUE"
    d := Draft(p)
    T.Equal(d.SetCell("1", 1, "enabled", "1").Length, 0, "TRUE 와 1 은 같은 뜻입니다")
    d.SetCell("1", 1, "enabled", "0")
    T.Equal(d.Changes().Cells, 1)
    d.SetCell("1", 1, "enabled", "1")
    T.Equal(d.ToParts().Menus[1].Enabled, "TRUE", "★ 껐다 켰을 뿐인데 표의 글자가 바뀝니다")
    T.False(d.IsDirty())
}
T.Case("사용 칸을 껐다 켜면 처음 글자로 돌아간다", "MD-02", CaseEnabledKeepsTheOriginalText)

CaseRefusedValues() {
    d := Draft(Parts())
    T.Throws(() => d.SetCell("1", 1, "level2", "[SEP]"), "구분선")
    T.Throws(() => d.SetCell("1", 1, "level1", "[sep]"), "구분선")
    T.Throws(() => d.SetCell("1", 1, "action", "runcommand"), "cannot be chosen")
    T.Throws(() => d.SetCell("1", 1, "action", "nothing"), "cannot be chosen")
    T.Throws(() => d.SetCell("1", 3, "level2", "x"), "cannot be edited")
    T.Throws(() => d.SetCell("1", 5, "to_groups", "G1"), "cannot be edited", "URL 열기 줄은 받는 사람을 쓰지 않습니다")
    T.Throws(() => d.SetCell("1", 1, "order", "2"), "Unknown column")
    T.False(d.IsDirty(), "거절한 값이 사본에 남았습니다")
}
T.Case("★ 거절하는 값은 사본을 바꾸지 않는다", "MD-02", CaseRefusedValues)

CaseCellSpec() {
    p := Parts()
    p.Menus.Push(Fx.Act("1", "Tools", "cmd", "runcommand", "calc.exe"))
    p.Bodies.Push(Fx.Body("OFF", "Off", "off.html", "0"))
    p.Menus.Push(Fx.ItemSep("1", "Tools"))
    d := Draft(p)
    T.Equal(Cols(d.CellSpec("1", 1, "action").Choices), "forward, pastesnippet, openurl", "★ 명령 실행은 고를 수 없어야 합니다")
    T.Equal(Cols(d.CellSpec("1", 1, "run").Choices), "BODY1, BODY2, NONE", "꺼진 본문은 고를 수 없습니다")
    T.Equal(d.CellSpec("1", 5, "run").Input, "text")
    T.Equal(d.CellSpec("1", 1, "enabled").Input, "toggle")
    T.Equal(d.CellSpec("1", 1, "to_emails").Input, "text")
    ; 명령 실행 줄: 이름과 사용만 고친다
    T.False(d.CellSpec("1", 7, "action").Editable)
    T.False(d.CellSpec("1", 7, "run").Editable)
    T.True(d.CellSpec("1", 7, "level2").Editable)
    T.Equal(d.CellText("1", 7, "run"), "calc.exe", "고칠 수 없어도 무엇인지는 보여야 합니다")
    ; 구분선
    T.False(d.CellSpec("1", 3, "level1").Editable)
    T.True(d.CellSpec("1", 8, "level1").Editable, "2단 구분선은 1단에 딸린 줄입니다")
    T.False(d.CellSpec("1", 8, "level2").Editable)
}
T.Case("★ 칸마다 고칠 수 있는지 · 고르기 목록 (명령 실행은 잠긴다)", "MD-02", CaseCellSpec)

; 동작을 바꿔 보다 되돌리면 적어 둔 값은 남고, 안 보이는 글자는 표에 들어가지 않는다
CaseHiddenCellsDoNotLeak() {
    d := Draft(Parts())
    d.SetCell("1", 1, "to_emails", "y@corp.example")
    d.SetCell("1", 1, "action", "openurl")
    T.False(d.CellUsed("1", 1, "to_emails"))
    T.Equal(d.CellText("1", 1, "to_emails"), "")
    d.SetCell("1", 1, "run", "https://example.com/z")
    made := d.ToParts().Menus[1]
    T.Equal(made.ToGroups, "G1", "쓰지 않는 칸의 처음 값은 보존합니다")
    T.Equal(made.ToEmails, "", "★ 보이지 않는 칸에 적다 만 주소가 표에 들어갑니다")
    d.SetCell("1", 1, "action", "forward")
    T.Equal(d.CellText("1", 1, "to_emails"), "y@corp.example", "동작을 되돌리면 적은 값이 다시 보입니다")
    T.Equal(d.ToParts().Menus[1].Target, "", "★ 전달 줄에 URL 이 남습니다")
    d.SetCell("1", 1, "to_emails", "")
    T.False(d.IsDirty())
    ; 처음 값이 있던 칸을 고치고 동작을 바꾸면: 고친 글자도, 사람이 없앤 처음 글자도 들어가지 않는다
    d.SetCell("1", 4, "to_emails", "")
    d.SetCell("1", 4, "action", "openurl")
    d.SetCell("1", 4, "run", "https://example.com/z")
    T.Equal(d.ToParts().Menus[4].ToEmails, "", "★ 사람이 지운 주소가 보이지 않는 칸에 되살아났습니다")
    T.Equal(d.ToParts().Menus[4].ToGroups, "G2")
    d := Draft(Parts())
    ; 새 줄도 같다
    i := d.AddRow("1")
    d.SetCell("1", i, "to_groups", "G1")
    d.SetCell("1", i, "action", "openurl")
    T.Equal(d.ToParts().Menus[i].ToGroups, "", "★ URL 열기로 바꾼 새 줄에 받는 사람이 남습니다")
}
T.Case("★ 동작이 쓰지 않는 칸에 적다 만 글자는 표에 들어가지 않는다", "MD-02", CaseHiddenCellsDoNotLeak)

; ★ 전달이 아닌 줄에 남아 있던 받는 사람을, 전달로 바꾼 뒤 비울 수 있어야 한다
CaseLeftoverRecipientsCanBeCleared() {
    for col, field in Map("to_groups", "ToGroups", "to_emails", "ToEmails", "cc_groups", "CcGroups", "cc_emails", "CcEmails") {
        p := Parts()
        old := InStr(col, "emails") ? "old@corp.example" : "G1"
        p.Menus[5].%field% := old
        d := Draft(p)
        d.SetCell("1", 5, "action", "forward")
        T.Equal(d.CellText("1", 5, col), old, "남아 있던 값이 보여야 지울 수 있습니다")
        d.SetCell("1", 5, col, "")
        T.Equal(d.CellText("1", 5, col), "", "★ 비웠는데 옛 받는 사람이 되살아납니다: " . col)
        T.Equal(d.ToParts().Menus[5].%field%, "", "★ 비운 받는 사람이 표에 들어갑니다: " . col)
        d.SetCell("1", 5, "action", "openurl")
        T.Equal(d.ToParts().Menus[5].%field%, "", "동작을 되돌려도 비운 것은 비운 것입니다")
    }
}
T.Case("★ 남아 있던 받는 사람을 비우면 정말 비워진다", "MD-02", CaseLeftoverRecipientsCanBeCleared)

; ★ 적은 값은 언제나 그대로 들어간다. 줄마다 쓰지 않는 칸에도 옛 글자를 남겨 두고 마구 고쳐 본다 -
;   위의 결함은 "화면과 엔진이 같은가" 만 보는 시험을 모두 지나갔다 (둘 다 되살아난 값을 보았으므로).
CaseWhatIsTypedIsWhatIsStored() {
    p := Parts()
    for mrow in p.Menus {
        if mrow.IsSeparator
            continue
        mrow.ToGroups := "G1", mrow.ToEmails := "old@corp.example", mrow.CcGroups := "G2", mrow.CcEmails := "cc@corp.example"
        mrow.BodyId := "BODY1", mrow.Target := "https://example.com/old"
    }
    values := Map("to_groups", ["", "G1", "G2"], "to_emails", ["", "old@corp.example", "new@corp.example"]
        , "cc_groups", ["", "G2", "G1"], "cc_emails", ["", "cc@corp.example"], "level2", ["", "a1", "01", "1"]
        , "action", ["forward", "pastesnippet", "openurl"], "enabled", ["0", "1"])
    names := []
    for name, _ in values
        names.Push(name)
    names.Push("run"), names.Push("action")
    loop 300 {
        d := Draft(p)
        log := ""
        loop 8 {
            i := Random(1, d.RowCount("1"))
            col := names[Random(1, names.Length)]
            spec := d.CellSpec("1", i, col)
            if !spec.Editable
                continue
            list := (col != "run") ? values[col] : (spec.Input = "choice") ? spec.Choices : ["", "https://example.com/old", "https://example.com/new"]
            value := list[Random(1, list.Length)]
            d.SetCell("1", i, col, value)
            log .= i . " " . col . "=" . value . " | "
            T.Equal(d.CellText("1", i, col), value, "★ 적은 값과 들어간 값이 다릅니다: " . log)
            made := d.ToParts().Menus[i]
            stored := (col = "run") ? (d.CellSpec("1", i, "run").Input = "choice" ? made.BodyId : made.Target)
                : (col = "action") ? made.ActionName : made.%MenuDraft.Fields[col]%
            T.Equal(String(stored), value, "★ 화면의 값과 적용할 표의 값이 다릅니다: " . log)
        }
    }
}
T.Case("★ 적은 값이 그대로 들어가고 그대로 적용된다", "MD-02", CaseWhatIsTypedIsWhatIsStored)

CaseNoBodySpellings() {
    p := Parts()
    p.Menus[1].BodyId := ""
    d := Draft(p)
    for text in ["none", "", "NONE"] {
        d.SetCell("1", 1, "run", "BODY1")
        d.SetCell("1", 1, "run", text)
        T.False(d.IsDirty(), "★ 본문 없음을 '" . text . "' 로 적으면 바뀐 것으로 남습니다")
    }
}
T.Case("본문 없음은 어떻게 적어도 같은 뜻이다", "MD-02", CaseNoBodySpellings)

; ------------------------------------------------------------------------------
; 3. 줄 더하기 · 지우기 · 옮기기
; ------------------------------------------------------------------------------

CaseAddRows() {
    d := Draft(Parts())
    i := d.AddRow("1", 1)
    T.Equal(i, 2)
    made := d.Row("1", 2)
    T.Equal(made.Level1, "A", "위 줄의 1단을 이어받습니다")
    T.Equal(made.ActionName, "forward")
    T.Equal(d.CellText("1", 2, "run"), "NONE")
    T.True(made.IsEnabled)
    T.Equal(d.AddRow("1", 4), 5)
    T.Equal(d.Row("1", 5).Level1, "A", "구분선 아래면 그 위의 1단을 이어받습니다")
    T.Equal(d.AddRow("1"), 9, "고른 줄이 없으면 끝입니다")
    T.Equal(d.Row("1", 9).Level1, "Tools")
    T.Equal(d.AddRow("1", 99), 10)
    T.Equal(d.AddSeparator("1", 1), 2)
    T.True(d.Row("1", 2).IsGroupSeparator)
    T.Equal(Order(d, "2"), "A/a1 B/b1", "★ 다른 누름 횟수의 줄이 바뀌었습니다")
    c := d.Changes()
    T.Equal(c.Added, 5)
    T.Equal(c.Moved, 0, "★ 줄을 끼워 넣었을 뿐인데 아래 줄이 옮긴 줄이 되었습니다")
    T.Throws(() => d.AddRow("9"), "No such level")
}
T.Case("★ 줄 더하기: 자리 · 이어받는 1단 · 다른 줄은 옮긴 것이 아니다", "MD-03", CaseAddRows)

CaseDeleteRows() {
    d := Draft(Parts())
    T.Equal(d.DeleteRows("1", [2, 3, 3, 99, 0]), 2)
    T.Equal(Order(d, "1"), "A/a1 B/b1 Tools/url Tools/snip")
    c := d.Changes()
    T.Equal(c.Removed, 2)
    T.Equal(c.Moved, 0)
    i := d.AddRow("1")
    d.DeleteRows("1", [i])
    T.Equal(d.Changes().Added, 0, "더했다 지운 줄은 변경이 아닙니다")
    T.Equal(d.Changes().Removed, 2)
}
T.Case("줄 지우기", "MD-03", CaseDeleteRows)

CaseMoveRows() {
    d := Draft(Parts())
    T.Equal(d.MoveTo("1", 1, 4), 4)
    T.Equal(Order(d, "1"), "A/a2 --- B/b1 A/a1 Tools/url Tools/snip")
    T.Equal(Moved(d, "1"), "a1", "옮긴 줄 하나만 옮김이어야 합니다")
    T.Equal(d.MoveTo("1", 4, 1), 1)
    T.False(d.IsDirty(), "제자리로 돌아오면 바뀐 것이 없습니다")
    T.Equal(d.MoveTo("1", 2, "999"), 6, "끝보다 크면 맨 끝")
    T.Equal(d.MoveTo("1", 6, "99999999999999999999"), 6, "아주 큰 수에도 던지지 않습니다")
    T.Equal(d.MoveTo("1", 1, "0"), 1)
    T.Equal(d.MoveTo("1", 1, "abc"), 1, "숫자가 아니면 그대로")
    T.Equal(d.MoveTo("1", 1, ""), 1)
    T.Equal(d.MoveTo("1", 4, "02"), 2, "★ 화면에 보이는 번호 그대로 치면 움직이지 않습니다")
    T.Equal(d.MoveTo("1", 2, " 004 "), 4)
    T.Equal(d.MoveTo("1", 4, "00"), 4)
    T.Equal(d.MoveTo("1", 4, "-1"), 4)
    T.Equal(d.MoveBy("1", 1, -1), 1)
    T.Equal(d.MoveBy("1", 1, 1), 2)
}
T.Case("줄 옮기기: 번호 · 한 칸 · 틀린 번호", "MD-03", CaseMoveRows)

; 이웃한 두 줄을 바꾸면 어느 쪽도 옮긴 줄일 수 있다 - 사람이 옮긴 쪽이 노랗게 보여야 한다
CaseMovedIsTheRowThePersonMoved() {
    d := Draft(Parts())
    d.MoveBy("1", 1, 1)
    T.Equal(Moved(d, "1"), "a1")
    d := Draft(Parts())
    d.MoveBy("1", 2, -1)
    T.Equal(Moved(d, "1"), "a2")
    T.Equal(d.Changes().Moved, 1)
}
T.Case("★ 이웃한 두 줄을 바꾸면 사람이 옮긴 줄이 옮긴 줄이다", "MD-03", CaseMovedIsTheRowThePersonMoved)

; 똑같은 구분선 둘을 맞바꾸거나, 지우고 같은 자리에 다시 넣으면 저장될 표는 그대로다
CaseIdenticalRowsAreInterchangeable() {
    p := Parts()
    p.Menus.InsertAt(4, Fx.GroupSep("1"))                   ; 03 과 04 가 똑같은 구분선
    d := Draft(p)
    d.MoveBy("1", 3, 1)
    T.False(d.IsDirty(), "★ 저장할 차이가 없는데 바뀐 것이 있다고 합니다")
    T.False(d.IsMoved("1", 3) || d.IsMoved("1", 4))
    T.Equal(d.Changes().Moved, 0)
    d := Draft(p)
    d.DeleteRows("1", [3])
    T.True(d.IsDirty())
    d.AddSeparator("1", 2)
    T.False(d.IsDirty(), "지웠다 똑같이 다시 넣은 구분선")
    T.Equal(d.Changes().Added + d.Changes().Removed, 0)
    d := Draft(p)
    d.MoveTo("1", 4, 1)
    T.Equal(d.Changes().Moved, 1, "자리를 정말 옮긴 구분선은 옮긴 줄입니다")
    ; 처음이 같았어도 한쪽을 고쳤으면 구별되는 줄이다 - 손대지 않은 줄이 노랗게 되지 않는다
    off := (*) => Fx.Item("1", "X", "same", "G1", "", "", "0")
    d := Draft({ Levels: [Fx.Level("1", "L")], Bodies: [], Groups: [], Menus: [off(), Fx.Item("1", "X", "mid", "G1"), off()] })
    id := d.IdOf("1", 1)
    d.MoveTo("1", 1, 3)
    d.IsMoved("1", 1)                                       ; 셈을 미리 해 두어도 고친 뒤에는 다시 세야 한다
    d.SetCell("1", 3, "to_groups", "G2")
    T.Equal(d.IdOf("1", 3), id)
    T.True(d.IsMoved("1", 3))
    T.False(d.IsMoved("1", 2), "★ 손대지 않은 줄에 옮김 표시가 붙었습니다")
    T.Equal(d.Changes().Moved, 1)
    ; 둘을 똑같이 고쳤으면 다시 서로 바꿔도 같은 표다
    d := Draft({ Levels: [Fx.Level("1", "L")], Bodies: [], Groups: [], Menus: [off(), off()] })
    d.SetCell("1", 1, "to_groups", "G2"), d.SetCell("1", 2, "to_groups", "G2")
    d.MoveBy("1", 1, 1)
    T.Equal(d.Changes().Moved, 0)
    T.Equal(d.Changes().Cells, 2)
    ; 다른 줄에 추가 열이 있는 표: 빈 메모와 없는 메모는 같다
    p := Parts()
    for mrow in p.Menus
        mrow.ExtraColumns["memo"] := ""
    d := Draft(p)
    d.DeleteRows("1", [3])
    d.AddSeparator("1", 2)
    made := d.ToParts(), made.Groups := p.Groups
    T.False(TableDiff.Compare(p, made).HasChanges)
    T.False(d.IsDirty(), "★ 빈 추가 열이 없어진 것을 바뀐 것으로 셉니다")
}
T.Case("★ 똑같은 줄끼리 바뀐 것은 바뀐 것이 아니다", "MD-03", CaseIdenticalRowsAreInterchangeable)

; 여러 누름 횟수의 줄이 표에 섞여 있어도 옮기기는 그 누름 횟수 안에서만 일어난다
CaseInterleavedLevels() {
    d := Draft({ Levels: [Fx.Level("1", "L1"), Fx.Level("2", "L2")], Bodies: [], Groups: [Fx.Rcpt("G", "g@corp.example")]
        , Menus: [Fx.Item("1", "M", "a", "G"), Fx.Item("2", "M", "x", "G"), Fx.Item("1", "M", "b", "G"), Fx.Item("2", "M", "y", "G"), Fx.Item("1", "M", "c", "G")] })
    d.MoveTo("1", 3, 1)
    flat := ""
    for mrow in d.ToParts().Menus
        flat .= mrow.Seq . mrow.Level2 . " "
    T.Equal(flat, "1c 2x 1a 2y 1b ")
    T.Equal(d.Changes().Moved, 1, "★ 다른 누름 횟수의 줄까지 옮긴 것으로 셉니다")
    d.AddRow("2", 1)
    T.Equal(Order(d, "2"), "M/x M/ M/y")
    ; 다른 누름 횟수의 줄과 섞인 자리만 달라진 것은 바뀐 것이 아니다 (차이 확인 창도 없다고 한다)
    p := Parts()
    p.Menus.InsertAt(3, Fx.Item("2", "C", "c", "G1"))
    d := Draft(p)
    d.DeleteRows("1", [3])
    d.AddSeparator("1", 2)
    made := d.ToParts(), made.Groups := p.Groups
    T.Equal(made.Menus[3].Seq, "1", "시험 전제: 표에서의 자리는 달라졌습니다")
    T.False(TableDiff.Compare(p, made).HasChanges)
    T.False(d.IsDirty(), "★ 차이 확인 창은 같다는데 바뀐 것이 있다고 합니다")
}
T.Case("섞여 있는 표에서도 다른 누름 횟수의 줄은 움직이지 않는다", "MD-03", CaseInterleavedLevels)

; 옮긴 줄 셈을 느리지만 뻔한 방법(모든 부분 고르기)과 견준다
CaseMovedCountIsMinimal() {
    loop 60 {
        n := 6
        menus := []
        loop n
            menus.Push(Fx.Item("1", "M", "r" . A_Index, "G"))
        d := Draft({ Levels: [Fx.Level("1", "L")], Bodies: [], Groups: [], Menus: menus })
        loop 4
            d.MoveTo("1", Random(1, n), Random(1, n))
        order := []
        for mrow in d.RowsOf("1")
            order.Push(Integer(SubStr(mrow.Level2, 2)))
        best := 0
        loop (1 << n) {
            mask := A_Index - 1, last := 0, size := 0, ok := true
            for k, v in order {
                if !(mask & (1 << (k - 1)))
                    continue
                if (v < last)
                    ok := false
                last := v, size++
            }
            if ok
                best := Max(best, size)
        }
        T.Equal(d.Changes().Moved, n - best, "순서 " . T.Join(order, ","))
    }
}
T.Case("옮긴 줄은 언제나 가장 적은 수로 센다", "MD-03", CaseMovedCountIsMinimal)

; ------------------------------------------------------------------------------
; 4. 누름 횟수
; ------------------------------------------------------------------------------

CaseLevels() {
    d := Draft(Parts())
    T.Equal(d.AddLevel(" Third "), "3")
    T.Equal(d.LevelName("3"), "Third")
    T.Equal(d.RowCount("3"), 0)
    T.Equal(d.Changes().Levels, 1)
    d.AddRow("3")
    T.Equal(d.Row("3", 1).Level1, "", "이어받을 1단이 없으면 비어 있습니다")
    T.Equal(d.DeleteLastLevel(), 1)
    T.False(d.IsDirty())
    d.RenameLevel("2", "Boss")
    T.Equal(d.Changes().Levels, 1)
    T.Throws(() => d.RenameLevel("2", "  "), "이름이 비어")
    T.Throws(() => d.AddLevel(""), "이름이 비어")
    T.True(d.CanDeleteLastLevel())
    T.Equal(d.DeleteLastLevel(), 2, "그 누름 횟수의 줄도 함께 지웁니다")
    T.Equal(d.Changes().Removed, 2)
    T.False(d.CanDeleteLastLevel(), "★ 마지막 하나 남은 누름 횟수를 지울 수 있습니다")
    T.Throws(() => d.DeleteLastLevel(), "누름 횟수가 하나도")
}
T.Case("누름 횟수 더하기 · 이름 · 마지막 것 지우기", "MD-04", CaseLevels)

CaseLastLevelKeepsARunnableMenu() {
    p := Parts()
    for mrow in p.Menus {
        if (mrow.Seq = "1")
            mrow.Enabled := "0"
    }
    d := Draft(p)
    T.Equal(d.LastLevelProblem(), "dom.drLastMenu")
    p := Parts()
    p.Levels[1].Enabled := "0"
    T.Equal(Draft(p).LastLevelProblem(), "dom.drLastLevel", "꺼진 누름 횟수만 남으면 안 됩니다")
}
T.Case("★ 지운 뒤 실행할 메뉴가 없으면 누름 횟수를 지울 수 없다", "MD-04", CaseLastLevelKeepsARunnableMenu)

; 표에 거꾸로 적힌 누름 횟수를 지웠다 똑같이 더하면 순서만 다르다 - 누름 횟수가 바뀐 것으로 센다
CaseLevelOrderOnly() {
    d := Draft({ Levels: [Fx.Level("2", "Second"), Fx.Level("1", "First")], Bodies: [], Groups: [], Menus: [Fx.Item("1", "M", "a", "G")] })
    d.DeleteLastLevel()
    d.AddLevel("Second")
    T.True(d.IsDirty())
    c := d.Changes()
    T.Equal(c.Levels . "/" . c.Cells . "/" . c.Bodies, "1/0/0")
}
T.Case("누름 횟수의 순서만 달라진 것", "MD-04", CaseLevelOrderOnly)

; ★ 꺼진 누름 횟수: 그다음 번호를 더하거나 거기서 줄을 켜면 엔진이 거절한다 (오류 4 · 12b)
CaseDisabledLevel() {
    p := Parts()
    p.Levels[2].Enabled := "0"
    p.Menus[7].Enabled := "0", p.Menus[8].Enabled := "0"
    d := Draft(p)
    T.Equal(EngineErrors(d, p.Groups).Length, 0)
    T.Equal(d.AddLevelProblem(), "dom.drAddLevelOff")
    T.Throws(() => d.AddLevel("Third"), "꺼져 있어서")
    T.False(d.IsDirty())
    d.SetCell("2", 1, "enabled", "1")
    T.Equal(ProblemCols(d), "2:1:enabled", "★ 꺼진 누름 횟수에서 켠 줄을 정상으로 봅니다")
    d.SetCell("2", 1, "enabled", "0")
    ; 거기에 넣는 줄은 꺼진 채 들어간다
    T.False(d.CopyCandidates("1", "2")[1].Result.IsEnabled, "★ 미리보기는 켜진 줄인데 실제로는 꺼져 들어갑니다")
    T.False(d.CopyCandidates("1", "2")[1].Exists, "꺼진 줄은 겹치지 않습니다")
    d.AddRow("2"), d.AddSeparator("2"), d.CopyFrom("1", "2", [1])
    for mrow in d.RowsOf("2")
        T.False(mrow.IsEnabled)
    T.Equal(ProblemCols(d), "")
    T.Equal(EngineErrors(d, p.Groups).Length, 0)
    T.Equal(d.LastLevelSeq(), "2", "까닭의 글자에 넣을 번호를 화면이 물을 수 있어야 합니다")
    T.Equal(MenuDraft([], [], []).LastLevelSeq(), "")
    ; 꺼진 마지막 번호를 지우면 다시 더할 수 있다
    d.DeleteLastLevel()
    T.Equal(d.AddLevel("Second again"), "2")
    T.Equal(Draft(Parts()).AddLevelProblem(), "")
}
T.Case("★ 꺼진 누름 횟수에 더하기 · 켜기", "MD-04", CaseDisabledLevel)

; 누름 횟수 표에 없는 번호의 꺼진 줄: 전부터 보이던 것이고, 그 번호를 더하는 것이 다시 쓰는 길이다
CaseAddLevelOverLeftoverRows() {
    p := Parts()
    p.Menus.Push(Fx.Item("3", "Old", "row", "G1", "", "", "0"))
    d := Draft(p)
    T.Equal(Cols(d.Seqs()), "1, 2, 3")
    T.False(d.HasLevel("3"))
    T.Throws(() => d.AddRow("3"), "No such level")
    T.Throws(() => d.CopyCandidates("1", "3"), "No such level")
    T.Throws(() => d.CopyFrom("1", "3", [1]), "No such level")
    T.Equal(d.AddLevel("Third"), "3")
    T.Equal(d.RowCount("3"), 1)
    T.False(d.Row("3", 1).IsEnabled, "꺼진 줄은 꺼진 채입니다")
    T.Equal(d.AddRow("3"), 2)
    T.Equal(EngineErrors(d, p.Groups).Length, 0)
}
T.Case("남아 있던 꺼진 줄의 번호를 더하면 그 줄을 다시 쓸 수 있다", "MD-04", CaseAddLevelOverLeftoverRows)

; 같은 번호의 꺼진 줄 + 켜진 줄: 엔진은 켜진 것만 쓴다
CaseDuplicateLevelNumbers() {
    p := Parts()
    p.Levels.InsertAt(2, Fx.Level("2", "Old second", "0"))
    d := Draft(p)
    T.False(d.IsDirty())
    T.Equal(d.LevelName("2"), "Second", "엔진이 쓰는 켜진 줄의 이름이어야 합니다")
    T.Equal(d.AddLevelProblem(), "")
    d.RenameLevel("2", "Boss")
    T.Equal(d.Changes().Levels, 1)
    T.Equal(d.ToParts().Levels[3].Name, "Boss")
    d.DeleteLastLevel()
    T.Equal(d.Levels().Length, 1, "★ 줄만 지우고 누름 횟수는 남깁니다")
}
T.Case("같은 번호의 꺼진 누름 횟수가 따로 있어도 켜진 것을 쓴다", "MD-04", CaseDuplicateLevelNumbers)

; ------------------------------------------------------------------------------
; 5. 1단 이름 바꾸기 (§2.7)
; ------------------------------------------------------------------------------

CaseRenameLevel1() {
    p := Parts()
    p.Menus.InsertAt(2, Fx.ItemSep("1", "a"))               ; 2단 구분선 (철자만 다른 같은 1단)
    p.Menus.InsertAt(3, Fx.Item("1", "A", "off", "G1", "", "", "0"))
    d := Draft(p)
    s := d.Level1RenameScope("1", "A", "New")
    T.Equal(s.Here, 3, "꺼진 줄은 세고 구분선은 세지 않습니다")
    T.Equal(s.All, 4)
    T.Equal(s.MergesWith, "")
    T.Equal(s.NewDuplicates, 0)
    T.Equal(d.RenameLevel1("1", "A", " New "), 4, "2단 구분선도 함께 바꿉니다")
    T.Equal(Order(d, "1"), "New/a1 New/[sep] New/off New/a2 --- B/b1 Tools/url Tools/snip")
    T.Equal(Order(d, "2"), "A/a1 B/b1", "지금 누름 횟수만 바꿔야 합니다")
    T.Equal(d.Changes().Cells, 4)

    d := Draft(p)
    T.Equal(d.RenameLevel1("1", "a", "New", true), 5, "★ 대소문자만 다른 이름은 팝업에서 같은 묶음입니다")
    T.Equal(Order(d, "2"), "New/a1 B/b1")
}
T.Case("★ 1단 이름 바꾸기: 꺼진 줄 · 2단 구분선 포함, 1단 구분선 제외", "MD-05", CaseRenameLevel1)

CaseRenameWarnings() {
    p := Parts()
    p.Menus.Push(Fx.Item("1", "B", "a1", "G1"))
    d := Draft(p)
    s := d.Level1RenameScope("1", "A", "b")
    T.Equal(s.MergesWith, "B", "이미 있는 1단의 철자로 보여 줍니다")
    T.Equal(s.NewDuplicates, 1, "2단이 겹치는 줄은 a1 하나입니다")
    T.Equal(d.Level1RenameScope("2", "A", "B").NewDuplicates, 0)
    T.Equal(d.Level1RenameScope("2", "A", "B", true).NewDuplicates, 1, "모든 누름 횟수로 바꾸면 1번의 겹침도 셉니다")
    d.RenameLevel1("1", "A", "B")
    T.Equal(d.Problems(, "1").Length, 1, "★ 미리 알린 겹침 수와 실제 빨간 칸 수가 다릅니다")
    ; 다른 누름 횟수에만 있는 이름은 합쳐지는 것이 아니다
    p := Parts()
    p.Menus.Push(Fx.Item("2", "Only2", "z", "G1"))
    T.Equal(Draft(p).Level1RenameScope("1", "A", "Only2").MergesWith, "")
    ; 대소문자만 바꾸기: 합쳐짐이 아니다
    T.Equal(Draft(Parts()).Level1RenameScope("1", "A", "a").MergesWith, "")
    T.Equal(Draft(Parts()).RenameLevel1("1", "A", "a"), 2)
}
T.Case("★ 이름 바꾸기 전에 합쳐짐 · 겹침을 알린다", "MD-05", CaseRenameWarnings)

; [1단 이름 바꾸기] 의 목록: 팝업에 안 나오는 1단(꺼진 줄 · 2단 구분선뿐)도 고를 수 있어야 한다
CaseLevel1Choices() {
    p := Parts()
    p.Menus.Push(Fx.Item("1", "OffGrp", "x", "G1", "", "", "0"), Fx.ItemSep("1", "OnlySep"), Fx.Item("1", "a", "again", "G1"))
    d := Draft(p)
    T.Equal(Cols(d.Level1Choices("1")), "A, B, Tools, OffGrp, OnlySep", "1단 구분선은 빼고, 같은 묶음은 처음 철자 하나")
    T.Equal(d.RenameLevel1("1", "OffGrp", "New"), 1)
    T.Equal(d.Level1Choices("9").Length, 0)
    ; 아직 이름을 안 적은 대화상자: 겹친다고 말하지 않는다
    d := Draft(Parts())
    d.SetCell("1", 4, "level1", ""), d.SetCell("1", 4, "level2", "a1")
    for name in ["", "  ", "[SEP]"] {
        s := d.Level1RenameScope("1", "A", name)
        T.Equal(s.Here . "/" . s.NewDuplicates . "/" . s.MergesWith, "2/0/", "★ 빈 새 이름으로 겹침을 알립니다")
    }
}
T.Case("★ 이름을 바꿀 1단 목록 · 아직 적지 않은 새 이름", "MD-05", CaseLevel1Choices)

CaseRenameRefusals() {
    T.Equal(MenuDraft.Level1NameProblem("A", "  "), "dom.drNoLevel1")
    T.Equal(MenuDraft.Level1NameProblem("A", "A "), "dom.drNameSame")
    T.Equal(MenuDraft.Level1NameProblem("A", "a"), "")
    T.Equal(MenuDraft.Level1NameProblem("1", "01"), "", "★ 01 과 1 을 같은 이름으로 봅니다")
    T.Equal(MenuDraft.Level1NameProblem("A", "[Sep]"), "dom.drNameSep")
    long := StrReplace(Format("{:260}", ""), " ", "x")
    T.Equal(MenuDraft.Level1NameProblem("A", long), "")
    T.Equal(MenuDraft.Level1NameProblem("A", SubStr(long, 1, 259) . "&"), "dom.drNameLong", "& 는 두 글자입니다")
    d := Draft(Parts())
    T.Throws(() => d.RenameLevel1("1", "A", ""), "비어 있습니다")
    T.Equal(d.Level1RenameScope("1", "[sep]", "X").Here, 0, "구분선은 이름이 아닙니다")
    T.Equal(d.RenameLevel1("1", "[sep]", "X"), 0)
    T.False(d.IsDirty())
}
T.Case("이름 바꾸기를 거절하는 경우", "MD-05", CaseRenameRefusals)

; ------------------------------------------------------------------------------
; 6. 다른 누름 횟수에서 복사 (§2.3)
; ------------------------------------------------------------------------------

CaseCopyRules() {
    d := Draft(Parts())
    rules := { ToFrom: "g1", ToTo: "G2", CcAdd: "G1", BodyFrom: "BODY1", BodyTo: "BODY2" }
    cand := d.CopyCandidates("1", "2", rules)
    T.Equal(cand.Length, 6)
    T.Equal(cand[1].Result.ToGroups, "G2")
    T.Equal(cand[1].Result.CcGroups, "G2;G1", "참조에는 더합니다")
    T.Equal(cand[1].Result.BodyId, "BODY2")
    T.Equal(cand[2].Result.ToGroups, "G2;G10", "★ G1 을 바꿀 때 G10 이 바뀌었습니다")
    T.Equal(cand[4].Result.ToEmails, "x@corp.example", "주소 칸은 그대로입니다")
    T.Equal(cand[5].Result.CcGroups, "", "★ URL 열기 줄에 참조 그룹이 써집니다")
    T.Equal(cand[5].Result.Target, "https://example.com/a")
    T.Equal(cand[6].Result.CcGroups, "", "상용구 줄은 그룹 규칙을 입히지 않고")
    T.Equal(cand[6].Result.BodyId, "BODY2", "본문 규칙은 입힙니다")
    T.True(cand[1].Changed)
    T.False(cand[5].Changed)
    T.True(cand[1].Exists, "2번에 A/a1 이 이미 있습니다")
    T.False(cand[2].Exists)
    T.False(cand[3].Exists, "구분선은 겹치지 않습니다")
    T.Equal(d.RowCount("2"), 2, "미리보기가 사본을 바꿨습니다")
}
T.Case("★ 복사 규칙: 항목 단위 · 동작이 쓰는 칸에만", "MD-06", CaseCopyRules)

CaseCopyFrom() {
    p := Parts()
    p.Menus[2].ExtraColumns["memo"] := "m"
    d := Draft(p)
    at := d.CopyFrom("1", "2", [5, 2], 1, { ToFrom: "G1", ToTo: "G2" })
    T.Equal(Cols(at), "2, 3")
    T.Equal(Order(d, "2"), "A/a1 A/a2 Tools/url B/b1", "원래 순서대로 고른 줄 아래에 들어갑니다")
    T.Equal(d.Row("2", 2).Seq, "2")
    T.Equal(d.Row("2", 2).ToGroups, "G2;G10")
    T.Equal(d.Row("2", 2).ExtraColumns["memo"], "m")
    d.SetCell("2", 2, "level2", "copy")
    T.Equal(d.Row("1", 2).Level2, "a2", "★ 복사한 줄을 고쳤더니 원래 줄이 바뀌었습니다")
    T.NotEqual(d.IdOf("2", 2), d.IdOf("1", 2))
    T.Equal(d.Changes().Added, 2)
    T.True(d.CellChanged("2", 2, "level1"), "새 줄은 모든 칸이 바뀐 것입니다")
    ; 규칙 없이, 끝에
    T.Equal(Cols(d.CopyFrom("1", "2", [1])), "5")
    T.Equal(d.Row("2", 5).ToGroups, "G1")
    ; 줄이 없는 새 누름 횟수로
    d.AddLevel("Third")
    T.Equal(d.CopyFrom("1", "3", [1, 2, 3, 4, 5, 6]).Length, 6)
    T.Equal(Order(d, "3"), Order(d, "1"))
}
T.Case("★ 복사한 줄은 원래 줄과 따로다", "MD-06", CaseCopyFrom)

; 적다 만 채 보이지 않게 된 글자가 복사본을 타고 표에 들어가면, 나중에 그 사람에게 간다
CaseCopyUsesThePublishedRow() {
    d := Draft(Parts())
    d.SetCell("1", 4, "to_emails", "hidden@corp.example")
    d.SetCell("1", 4, "action", "openurl")
    d.SetCell("1", 4, "run", "https://example.com/c")
    T.Equal(d.CopyCandidates("1", "2")[4].Result.ToEmails, "")
    T.Equal(d.CopyCandidates("1", "2")[4].Result.ToGroups, "G2", "손대지 않은 칸은 그대로 복사합니다")
    at := d.CopyFrom("1", "2", [4])[1]
    T.Equal(d.Row("2", at).ToEmails, "", "★ 보이지 않는 칸에 적다 만 주소가 복사됐습니다")
    rows := d.ToParts().Menus
    T.Equal(rows[rows.Length].ToEmails, rows[4].ToEmails)
}
T.Case("★ 복사는 적용될 모습을 복사한다", "MD-06", CaseCopyUsesThePublishedRow)

CaseCopyRuleEdges() {
    d := Draft(Parts())
    same := d.CopyCandidates("1", "2", { ToFrom: "G1", ToTo: "", BodyFrom: "", BodyTo: "BODY2", CcAdd: " " . Chr(59) . " " })
    T.False(same[1].Changed, "★ 오른쪽이 비었으면 그 규칙을 쓰지 않습니다")
    T.False(d.CopyCandidates("1", "2", { ToFrom: "G1", ToTo: "g1" })[1].Changed)
    T.False(d.CopyCandidates("1", "2", { CcAdd: "g2" })[1].Changed, "이미 있는 참조는 더하지 않습니다")
    T.Equal(d.CopyCandidates("1", "2", { ToFrom: "G1", ToTo: "G10" })[2].Result.ToGroups, "G10", "같은 그룹이 두 번 들어갑니다")
    ; 본문 없음(빈 칸 · NONE)도 바꿀 수 있고, 손으로 쓴 구분자는 바뀌지 않는 줄에서 그대로다
    p := Parts()
    p.Menus[1].BodyId := ""
    p.Menus[2].ToGroups := "G10 , G2"
    d := Draft(p)
    cand := d.CopyCandidates("1", "2", { ToFrom: "G1", ToTo: "G2", BodyFrom: "NONE", BodyTo: "BODY2" })
    T.Equal(cand[1].Result.BodyId, "BODY2")
    T.Equal(cand[2].Result.ToGroups, "G10 , G2")
    ; 꺼진 줄은 "이미 있음" 이 아니다 (검증 오류 6 과 같다)
    p := Parts()
    p.Menus[7].Enabled := "0"
    T.False(Draft(p).CopyCandidates("1", "2")[1].Exists)
}
T.Case("복사 규칙의 가장자리", "MD-06", CaseCopyRuleEdges)

CaseCopyDefaults() {
    d := Draft(Parts())
    r := d.CopyRuleDefaults("1", [1, 2, 4, 5, 6])
    T.Equal(r.ToGroup, "G1")
    T.Equal(Cols(r.ToGroups), "G1, G10, G2", "같은 수면 먼저 나온 것이 앞입니다")
    T.Equal(r.Body, "BODY1")
    T.Equal(d.CopyRuleDefaults("1", [4, 2]).ToGroup, "G1", "★ 고른 순서가 아니라 표의 순서로 먼저 나온 것")
    T.Equal(d.CopyRuleDefaults("1", [3, 5]).ToGroup, "", "구분선 · URL 줄만 고르면 채울 것이 없습니다")
    T.Equal(d.CopyRuleDefaults("1", [5]).Body, "")
    T.Equal(d.CopyRuleDefaults("1", []).ToGroup, "")
    ; 전달이 아닌 줄에 남은 그룹은 세지 않는다
    p := Parts()
    p.Menus[5].ToGroups := "G9", p.Menus[6].ToGroups := "G9"
    T.Equal(Draft(p).CopyRuleDefaults("1", [1, 5, 6]).ToGroup, "G1")
}
T.Case("★ 미리 채우는 값은 실제로 쓰는 칸에서 가장 많이 쓰인 것", "MD-06", CaseCopyDefaults)

; ------------------------------------------------------------------------------
; 7. 본문
; ------------------------------------------------------------------------------

CaseBodies() {
    d := Draft(Parts())
    d.AddBody("Memo", "Memo text")
    T.Equal(d.Bodies()[3].FileName, "memo.html")
    T.Equal(d.Changes().Bodies, 1)
    d.SetCell("1", 1, "run", "Memo")
    T.Equal(d.Problems().Length, 0, "방금 더한 본문을 쓸 수 있어야 합니다")
    T.Throws(() => d.DeleteBody("memo"), "1줄")
    d.SetCell("1", 1, "run", "BODY1")
    T.True(d.DeleteBody("memo"))
    T.False(d.IsDirty())
    T.False(d.DeleteBody("nothing"))
    T.Throws(() => d.AddBody("body1", "x"), "이미 있습니다")
    T.Throws(() => d.AddBody("none", "x"), "쓸 수 없습니다")
    T.Throws(() => d.AddBody(" ", "x"), "쓸 수 없습니다")
    T.Throws(() => d.AddBody("X", "x", "..\out.html"), "파일 이름")
    T.Throws(() => d.AddBody("a/b", "x"), "파일 이름")
    T.Equal(d.Bodies().Length, 2)
}
T.Case("본문 더하기 · 지우기", "MD-07", CaseBodies)

; 같은 ID 로 지웠다 다시 더하면 ID 만 보아서는 바뀐 줄을 모른다
CaseBodyAddedAgain() {
    p := Parts()
    p.Bodies.InsertAt(1, Fx.Body("FREE", "Free", "free.html"))
    d := Draft(p)
    d.DeleteBody("FREE")
    T.Equal(d.Changes().Bodies, 1)
    d.AddBody("free", "New name", "free.html")
    T.True(d.IsDirty(), "★ 본문 이름이 바뀌었는데 바뀐 것이 없다고 합니다")
    T.Equal(d.Changes().Bodies, 1)
    ; 똑같이 다시 더했다: 순서가 달라진 것도 표의 차이다
    d := Draft(p)
    d.DeleteBody("FREE")
    d.AddBody("FREE", "Free", "free.html")
    made := d.ToParts(), made.Groups := p.Groups
    T.Equal(d.IsDirty(), TableDiff.Compare(p, made).HasChanges)
    T.Equal(d.Changes().Bodies, d.IsDirty() ? 1 : 0)
}
T.Case("★ 같은 ID 로 다시 더한 본문", "MD-07", CaseBodyAddedAgain)

; 지운 본문을 처음 값으로 가진 줄이, 동작을 바꾸는 순간 없는 본문을 다시 가리키면 고칠 칸이 없다
CaseDeletedBodyDoesNotComeBack() {
    p := Parts()
    d := Draft(p)
    d.SetCell("1", 4, "run", "NONE")                        ; BODY2 를 쓰던 유일한 줄
    T.True(d.DeleteBody("BODY2"))
    d.SetCell("1", 4, "action", "openurl")
    d.SetCell("1", 4, "run", "https://example.com/d")
    T.Equal(d.ToParts().Menus[4].BodyId, "NONE", "★ 지운 본문이 보이지 않는 칸에 되살아났습니다")
    T.Equal(ProblemCols(d), "")
    T.Equal(EngineErrors(d, p.Groups).Length, 0)
    d.AddBody("BODY2", "Two", "body2.html")
    T.Equal(d.ToParts().Menus[4].BodyId, "NONE", "★ 같은 ID 를 다시 더했더니 사람이 끊은 연결이 되살아났습니다")
}

; 옛 설정의 꺼진 URL 줄에 사라진 본문이 남아 있다: 앱에서 비우고 켤 수 있어야 한다
CaseOldHiddenBody() {
    p := Parts()
    p.Menus[5].BodyId := "OLD", p.Menus[5].Enabled := "0"
    d := Draft(p)
    d.SetCell("1", 5, "enabled", "1")
    T.Equal(ProblemCols(d), "1:5:action")
    T.Contains(d.Problems()[1].Message, "NONE", "무엇을 하면 되는지 말해야 합니다")
    d.SetCell("1", 5, "action", "forward")
    d.SetCell("1", 5, "run", "NONE")
    d.SetCell("1", 5, "action", "openurl")
    T.Equal(d.ToParts().Menus[5].BodyId, "NONE")
    T.Equal(ProblemCols(d), "", "★ 앱에서 고칠 방법이 없습니다")
    T.Equal(EngineErrors(d, p.Groups).Length, 0)
    ; 보이는 칸은 처음과 같아도 적용할 것이 있다
    d.SetCell("1", 5, "enabled", "0")
    T.True(d.IsDirty())
    T.Equal(d.Changes().Cells, 1)
}
; 처음부터 본문이 없던 줄에서 동작을 바꿔 본문을 골랐다 되돌리면 아무것도 바뀌지 않은 것이다
CaseNoBodyStaysAsWritten() {
    d := Draft(Parts())
    d.SetCell("1", 5, "action", "forward")
    d.SetCell("1", 5, "run", "BODY1")
    d.SetCell("1", 5, "action", "openurl")
    T.Equal(d.ToParts().Menus[5].BodyId, "")
    T.False(d.IsDirty(), "★ 보이는 칸은 그대로인데 바뀐 것이 있다고 합니다")
    ; 명령 실행 줄은 동작을 바꿀 수 없으니 할 수 없는 일을 시키지 않는다
    p := Parts()
    p.Menus.Push(Fx.Act("1", "Tools", "cmd", "runcommand", "calc.exe", "OLD"))
    msg := Draft(p).Problems()[1].Message
    T.Contains(msg, "엑셀")
    T.False(InStr(msg, "전달") > 0, msg)
}
T.Case("★ 본문이 없던 줄은 동작을 바꿔 보아도 그대로다", "MD-07", CaseNoBodyStaysAsWritten)
T.Case("★ 보이지 않는 칸의 사라진 본문을 앱에서 비울 수 있다", "MD-07", CaseOldHiddenBody)

CaseReservedBodyId() {
    p := Parts()
    p.Bodies.Push(Fx.Body("none", "Old", "none.html"))
    p.Menus[1].BodyId := "none"
    d := Draft(p)
    T.Equal(d.BodyUses("NONE"), 0)
    T.Equal(Cols(d.BodyChoices()), "BODY1, BODY2, NONE", "NONE 이 두 번 나옵니다")
    T.True(d.DeleteBody("NONE"), "★ 옛 설정의 NONE 본문을 지울 수 없어 적용이 막힙니다")
    T.Equal(d.ToParts().Menus[1].BodyId, "none", "메뉴 칸의 글자는 그대로입니다")
    T.Equal(d.Changes().Cells, 0)
    T.Equal(d.Changes().Bodies, 1)
}
; 구분선에 남은 본문 ID 는 쓰임이 아니고, 본문을 지워도 그 줄의 글자를 건드리지 않는다
CaseSeparatorBodyIsLeftAlone() {
    p := Parts()
    p.Bodies.Push(Fx.Body("FREE", "Free", "free.html"))
    p.Menus[3].BodyId := "FREE"
    d := Draft(p)
    T.True(d.DeleteBody("FREE"))
    T.Equal(d.ToParts().Menus[3].BodyId, "FREE", "★ 손대지 않은 구분선 줄이 바뀌었습니다")
    T.Equal(EngineErrors(d, p.Groups).Length, 0)
}
T.Case("본문을 지워도 구분선 줄은 그대로다", "MD-07", CaseSeparatorBodyIsLeftAlone)
T.Case("★ 본문 표에 남은 예약 ID NONE 을 지울 수 있다", "MD-07", CaseReservedBodyId)
; 골랐다가 보이지 않게 된 본문을 지우면, 동작을 되돌렸을 때 나타나면 안 된다 (같은 ID 로 다시 만들면 남의 글이 된다)
CaseDeletedBodyInAHiddenCell() {
    p := Parts()
    p.Bodies.Push(Fx.Body("FREE", "Free", "free.html"))
    d := Draft(p)
    d.SetCell("2", 1, "run", "FREE")
    d.SetCell("2", 1, "action", "openurl")
    T.True(d.DeleteBody("FREE"))
    d.AddBody("FREE", "Another text")
    d.SetCell("2", 1, "action", "forward")
    T.Equal(d.CellText("2", 1, "run"), "NONE", "★ 지운 본문을 고른 것이 되살아나 새 본문을 가리킵니다")
}
T.Case("★ 보이지 않는 칸에 고른 본문도 지우면 비운다", "MD-07", CaseDeletedBodyInAHiddenCell)
T.Case("★ 지운 본문은 동작을 바꿔도 되살아나지 않는다", "MD-07", CaseDeletedBodyDoesNotComeBack)

CaseBodyPlans() {
    d := Draft(Parts())
    d.AddBody("Memo", "Memo", "", { Kind: "use", Path: "bodies\memo.html", Stamp: "S1" })
    T.Equal(d.BodyPlan("MEMO").Stamp, "S1")
    d.SetBodyPlan("memo", { Kind: "create" })
    T.Equal(d.BodyPlan("Memo").Kind, "create")
    T.Equal(d.BodyPlan("BODY1"), "")
    d.DeleteBody("Memo")
    T.Equal(d.BodyPlan("Memo"), "", "지운 본문의 결정이 남으면 같은 ID 로 다시 더할 때 묻지 않게 됩니다")
    d.AddBody("Memo", "Memo")
    T.Equal(d.BodyPlan("Memo"), "")
    ; 잃어버린 HTML 을 다시 만들려고 똑같은 본문을 지웠다 더했다: 표는 같아도 적용할 것이 있다
    p := Parts()
    p.Bodies.Push(Fx.Body("FREE", "Free", "free.html"))
    d := Draft(p)
    d.DeleteBody("FREE")
    d.AddBody("FREE", "Free", "free.html", { Kind: "create" })
    T.False(d.TablesChanged())
    T.True(d.IsDirty(), "★ [적용] 이 꺼져 있어 HTML 을 만들 수 없습니다")
    T.Equal(Cols(d.FilesToCreate()), "FREE")
    T.Equal(d.Changes().Bodies, 1)
    d.SetCell("1", 1, "level2", "x")
    T.Equal(d.Changes().Cells . "/" . d.Changes().Bodies, "1/1", "다른 칸을 함께 고치면 만들 파일이 셈에서 빠집니다")
    d.SetCell("1", 1, "level2", "a1")
    d.SetBodyPlan("FREE", { Kind: "use", Path: "free.html", Stamp: "S" })
    T.False(d.IsDirty(), "있는 파일을 그대로 쓰면 적용할 것이 없습니다")
}
T.Case("본문마다 HTML 파일을 어떻게 할지 맡아 둔다", "MD-07", CaseBodyPlans)

; 꺼진 줄이나 URL 로 바꾼 줄이 가리키는 본문을 지우면, 나중에 없는 본문이 된다
CaseBodyUsesCountHiddenRows() {
    p := Parts()
    p.Menus[4].Enabled := "0"                               ; BODY2 를 쓰는 유일한 줄
    d := Draft(p)
    T.Equal(d.BodyUses("BODY2"), 1)
    d.SetCell("1", 4, "enabled", "1")
    d.SetCell("1", 4, "action", "openurl")
    d.SetCell("1", 4, "run", "https://example.com/q")
    T.Throws(() => d.DeleteBody("BODY2"), "1줄")
    T.Equal(EngineErrors(d, p.Groups).Length, 0)
}
T.Case("★ 꺼진 줄 · 보이지 않는 본문 칸도 쓰임으로 센다", "MD-07", CaseBodyUsesCountHiddenRows)

; ------------------------------------------------------------------------------
; 8. 빨간 칸
; ------------------------------------------------------------------------------

CaseProblems() {
    d := Draft(Parts())
    T.Equal(ProblemCols(d), "")
    d.SetCell("1", 1, "level1", "")
    T.Equal(ProblemCols(d), "1:1:level1")
    d.SetCell("1", 1, "enabled", "0")
    T.Equal(ProblemCols(d), "1:1:level1", "★ 꺼진 줄도 1단은 비울 수 없습니다 (표를 다시 읽지 못합니다)")
    d.SetCell("1", 1, "level1", "A")
    d.SetCell("1", 1, "level2", "")
    T.Equal(ProblemCols(d), "", "꺼진 줄의 2단은 막지 않습니다")
    d.SetCell("1", 1, "enabled", "1")
    T.Equal(ProblemCols(d), "1:1:level2")
    d.SetCell("1", 1, "level2", "A2")
    T.Equal(ProblemCols(d), "1:2:level2", "겹치면 뒤의 줄이 빨갛습니다")
    T.Contains(d.Problems()[1].Message, "01번 줄")
    T.Contains(d.Problems(Lang("en"))[1].Message, "Row 01")
    T.Equal(d.Problems(, "2").Length, 0)
}
T.Case("★ 빨간 칸: 빈 1단 · 빈 2단 · 겹침", "MD-08", CaseProblems)

CaseRecipientProblems() {
    d := Draft(Parts())
    d.SetCell("1", 1, "to_groups", "")
    T.Equal(ProblemCols(d), "1:1:to_groups")
    d.SetCell("1", 1, "to_emails", "kim@corp")
    T.Equal(ProblemCols(d), "1:1:to_emails 1:1:to_groups", "덜 쓴 주소만 있으면 받는 사람도 빈 것입니다")
    T.Contains(d.Problems()[1].Message, "kim@corp")
    d.SetCell("1", 1, "to_emails", "kim@corp.example")
    T.Equal(ProblemCols(d), "")
    d.SetCell("1", 1, "cc_groups", "G1;lee@corp.example")
    T.Equal(ProblemCols(d), "1:1:cc_groups", "그룹 칸의 주소")
    d.SetCell("1", 1, "cc_groups", "NotYet")
    T.Equal(ProblemCols(d), "", "★ 주소가 필요한 그룹은 틀린 것이 아닙니다")
    d.SetCell("1", 1, "cc_groups", "bad" . Chr(0x200B) . "name")
    T.Equal(ProblemCols(d), "1:1:cc_groups")
    T.Contains(d.Problems()[1].Message, "[U+200B]", "보이지 않는 글자를 보여야 합니다")
    ; 두 항목이 틀리면 둘 다 말한다
    d.SetCell("1", 1, "cc_groups", "")
    d.SetCell("1", 1, "cc_emails", "one, two")
    T.Equal(ProblemCols(d), "1:1:cc_emails 1:1:cc_emails")
    ; 전달이 아닌 줄은 받는 사람을 보지 않는다
    d.SetCell("1", 1, "action", "pastesnippet")
    T.Equal(ProblemCols(d), "")
}
T.Case("★ 빨간 칸: 받는 사람 (주소 필요 그룹은 막지 않는다)", "MD-08", CaseRecipientProblems)

CaseRunProblems() {
    d := Draft(Parts())
    d.SetCell("1", 1, "run", "GONE")
    T.Equal(ProblemCols(d), "1:1:run")
    d.SetCell("1", 1, "run", "none")
    T.Equal(ProblemCols(d), "")
    d.SetCell("1", 6, "run", "NONE")
    T.Equal(ProblemCols(d), "1:6:run", "넣을 본문이 없는 상용구 줄")
    d.SetCell("1", 6, "run", "BODY1")
    d.SetCell("1", 5, "run", "")
    T.Equal(ProblemCols(d), "1:5:run")
    d.SetCell("1", 5, "run", "file:///c:/x")
    T.Equal(ProblemCols(d), "1:5:run")
    p := Parts()
    p.Menus[1].Action := "oldaction"
    T.Equal(ProblemCols(Draft(p)), "1:1:action")
}
T.Case("빨간 칸: 본문 · URL · 동작", "MD-08", CaseRunProblems)

; 실행 줄이 없는 1단은 팝업에 안 나온다 - 그 구분선의 이름이 길다고 멀쩡한 설정의 적용을 막지 않는다
CaseLongNames() {
    long := StrReplace(Format("{:261}", ""), " ", "x")
    p := Parts()
    p.Menus.Push(Fx.ItemSep("1", long))
    d := Draft(p)
    T.Equal(EngineErrors(d, p.Groups).Length, 0)
    T.Equal(ProblemCols(d), "", "★ 엔진이 받는 표를 화면이 막습니다")
    d.SetCell("1", 2, "level1", long)
    T.Equal(ProblemCols(d), "1:2:level1 1:7:level1")
    T.Equal(EngineErrors(d, p.Groups).Length, 1)
    d.SetCell("1", 2, "level1", "A")
    d.SetCell("1", 2, "level2", long)
    T.Equal(ProblemCols(d), "1:2:level2")
    ; 같은 묶음인데 철자 길이가 다르다 (Straße = STRASSE): 팝업에는 먼저 나온 철자가 나온다
    head := SubStr(long, 1, 254)
    short := head . "Stra" . Chr(0xDF) . "e", over := head . "STRASSE"
    p := Parts()
    p.Menus := [Fx.Item("1", short, "a", "G1"), Fx.Item("1", over, "b", "G1"), Fx.ItemSep("1", over)]
    d := Draft(p)
    T.Equal(EngineErrors(d, p.Groups).Length, 0)
    T.Equal(ProblemCols(d), "", "★ 팝업에 나오지 않는 철자의 길이로 막습니다")
    d.MoveTo("1", 3, 1)
    T.Equal(EngineErrors(d, p.Groups).Length, 1)
    T.Equal(ProblemCols(d), "1:1:level1 1:3:level1", "★ 엔진은 거절하는데 빨간 칸이 없습니다")
    ; 긴 이름의 줄도 자리를 차지한다 - 겹치는 다음 줄까지 짚는다
    p.Menus := [Fx.Item("1", "M", over, "G1"), Fx.Item("1", "M", short, "G1")]
    T.Equal(ProblemCols(Draft(p)), "1:1:level2 1:2:level2")
}
T.Case("★ 긴 이름은 팝업에 나오는 것만 막는다", "MD-08", CaseLongNames)

; ★ 앱의 빨간 칸과 엔진의 검증이 어긋나면, 빨간 칸이 없는데 적용이 거절되거나 멀쩡한 표를 못 쓴다.
;   여러 칸을 마구 고쳐 보며 "빨간 칸 없음" 과 "엔진 오류 0건" 이 늘 같은지 본다. 하나 다른 것은 2단이 빈 켜진 줄 -
;   엔진은 조용히 건너뛰고 앱은 막는다 (사람이 만들다 만 줄이다).
CaseProblemsAgreeWithTheEngine() {
    p := Parts()
    p.Levels.Push(Fx.Level("3", "Off", "0"))
    p.Menus.Push(Fx.Item("3", "A", "a1", "G1", "", "", "0"), Fx.ItemSep("1", "Alone"), Fx.Item("3", "B", "b1", "G1", "", "", "0"))
    texts := Map("level1", ["A", "a", "B", "Tools"], "level2", ["a1", "A1", "b1", "new", "x&y"]
        , "to_groups", ["", "G1", "g2;G1", "NotYet", "a@corp.example", "boss@corp"]
        , "to_emails", ["", ";;", "a@corp.example", "a@corp", "a@corp.example,b@corp.example"]
        , "cc_groups", ["", "G1", "x@corp.example"], "cc_emails", ["", "c@corp.example", "c"]
        , "run", ["", "NONE", "BODY1", "body2", "GONE", "https://example.com/1", "ftp://example.com"]
        , "action", ["forward", "pastesnippet", "openurl"], "enabled", ["0", "1", "1"])
    names := []
    for name, _ in texts
        names.Push(name)
    red := 0, clean := 0
    loop 600 {
        d := Draft(p)
        log := ""
        loop Random(1, 6) {
            seq := String(Random(1, 20) = 1 ? 3 : Random(1, 2))
            if (Random(1, 8) = 1) {
                if Random(0, 1)
                    d.AddSeparator(seq, Random(0, 3))
                else
                    d.CopyFrom("1", seq, [Random(1, 4)], Random(0, 3))
                log .= seq . " add | "
                continue
            }
            i := Random(1, d.RowCount(seq))
            col := names[Random(1, names.Length)]
            if !d.CellSpec(seq, i, col).Editable
                continue
            value := texts[col][Random(1, texts[col].Length)]
            d.SetCell(seq, i, col, value)
            log .= seq . "/" . i . " " . col . "=" . value . " | "
        }
        errors := EngineErrors(d, p.Groups)
        mine := d.Problems()
        T.Equal(mine.Length > 0, errors.Length > 0, log . " 앱: " . ProblemCols(d) . " 엔진: " . T.Join(errors, " / "))
        if mine.Length
            red++
        else
            clean++
    }
    T.True(red > 50 && clean > 50, "★ 시험이 한쪽만 보았습니다: 빨강 " . red . " 깨끗 " . clean)
}
T.Case("★ 빨간 칸이 없으면 엔진도 받고, 엔진이 막으면 빨간 칸이 있다", "MD-08", CaseProblemsAgreeWithTheEngine)

; ------------------------------------------------------------------------------
; 9. 적용할 표
; ------------------------------------------------------------------------------

CaseToPartsIsUnchangedWhenUntouched() {
    p := Fx.StandardParts()
    p.Menus[1].ExtraColumns["memo"] := "손으로 적은 메모"
    p.Menus[1].Note := "note"
    made := Draft(p).ToParts()
    made.Groups := p.Groups
    res := TableDiff.Compare(p, made)
    T.False(res.HasChanges, "★ 고치지 않았는데 차이가 납니다: " . res.Summary)
    T.Equal(made.Menus[1].ExtraColumns["memo"], "손으로 적은 메모")
    T.Equal(made.Menus[1].Note, "note")
    T.Equal(made.Menus.Length, p.Menus.Length)
    T.Equal(made.Menus[3].SourceLine, 4, "머리글이 1행이므로 셋째 줄은 4행입니다")
}
T.Case("★ 고치지 않은 사본은 원래 표와 같다", "MD-09", CaseToPartsIsUnchangedWhenUntouched)

; ★ 화면이 "바뀐 것 없음" 이라면 표도 같아야 하고, 바뀌었다면 표도 달라야 한다
CaseDirtyAgreesWithTheDiff() {
    p := Parts()
    p.Menus.InsertAt(4, Fx.GroupSep("1"))
    p.Bodies.Push(Fx.Body("FREE", "Free", "free.html"))
    dirty := 0
    loop 200 {
        d := Draft(p)
        ids := [d.IdOf("1", 1), d.IdOf("1", 2), d.IdOf("1", 5)]
        loop Random(1, 4) {
            switch Random(1, 9) {
                case 7: d.MoveTo("1", Random(1, d.RowCount("1")), Random(1, d.RowCount("1")))
                case 8:
                    for i, mrow in d.RowsOf("1") {
                        if mrow.IsGroupSeparator {
                            d.DeleteRows("1", [i])
                            d.AddSeparator("1", i - 1)
                            break
                        }
                    }
                case 9:
                    if d.DeleteBody("FREE")
                        d.AddBody("FREE", Random(0, 1) ? "Free" : "Other", "free.html")
                case 1: d.SetCell("1", d.IndexOf("1", ids[1]), "action", Random(0, 1) ? "openurl" : "forward")
                case 2: d.SetCell("1", d.IndexOf("1", ids[2]), "level2", Random(0, 1) ? "a2" : "zz")
                case 3: d.MoveTo("1", Random(1, 4), Random(1, 4))
                case 4: d.SetCell("1", d.IndexOf("1", ids[3]), "enabled", Random(0, 1))
                case 5: d.SetCell("2", 1, "run", Random(0, 1) ? "BODY1" : "NONE")
                case 6: d.DeleteRows("1", [d.AddRow("1", 1)])
            }
        }
        made := d.ToParts()
        made.Groups := p.Groups
        res := TableDiff.Compare(p, made)
        c := d.Changes()
        T.Equal(c.Cells + c.Added + c.Removed + c.Moved + c.Levels + c.Bodies > 0, d.IsDirty(), "셈과 판단이 다릅니다")
        T.Equal(d.IsDirty(), res.HasChanges, "사본: " . d.IsDirty() . " 표 차이: " . res.Summary)
        dirty += d.IsDirty()
    }
    T.True(dirty > 20 && dirty < 200, "시험이 한쪽만 보았습니다: " . dirty)
}
T.Case("★ 바뀐 것이 있다는 판단이 표 차이와 같다", "MD-09", CaseDirtyAgreesWithTheDiff)

CaseToPartsRefusesBlankLevel1() {
    d := Draft(Parts())
    d.SetCell("1", 1, "level1", "")
    T.Throws(() => d.ToParts(), "level1")
}
T.Case("1단이 빈 줄은 표로 만들지 않는다", "MD-09", CaseToPartsRefusesBlankLevel1)

; ------------------------------------------------------------------------------
; 10. 예시 줄의 자리 표시 (§3.11 D19)
; ------------------------------------------------------------------------------

SeedParts(groups := "") {
    return { Levels: [Fx.Level("1", "Approval")], Bodies: [], Groups: IsObject(groups) ? groups : []
        , Menus: [Fx.Item("1", "Approval", "Forward", "FirstRecipient", "", "NONE"), Fx.Item("1", "Approval", "Other", "FirstRecipient")] }
}
Seeded(groups := "") {
    d := Draft(SeedParts(groups))
    d.MarkSeedRow(d.EnabledRowId("1", "approval", "FORWARD"))
    T.Equal(d.SeedRowId(), d.IdOf("1", 1))
    return d
}

CaseSeedRule() {
    d := Seeded()
    T.Equal(Cols(d.SetCell("1", 1, "to_emails", "kim@corp.example")), "to_emails, to_groups", "★ 두 칸이 바뀌었다고 알려야 합니다")
    T.Equal(d.CellText("1", 1, "to_groups"), "")
    T.Equal(d.AutoRemovedGroup(), "FirstRecipient")
    T.Equal(d.Problems().Length, 0)
    T.Equal(d.Changes().Cells, 2)
    T.Equal(Cols(d.SetCell("1", 1, "to_emails", "")), "to_emails, to_groups", "주소를 비우면 되돌립니다")
    T.Equal(d.CellText("1", 1, "to_groups"), "FirstRecipient")
    T.Equal(d.AutoRemovedGroup(), "")
    T.False(d.IsDirty())
}
T.Case("★ 예시 줄에 주소를 넣으면 자리 표시 그룹이 빠지고, 비우면 돌아온다", "MD-10", CaseSeedRule)

CaseSeedRuleDoesNotFire() {
    for text in [";;", "kim@corp", "kim@corp.example;lee@corp"] {
        d := Seeded()
        d.SetCell("1", 1, "to_emails", text)
        T.Equal(d.CellText("1", 1, "to_groups"), "FirstRecipient", "★ 빠지면 안 됩니다: " . text)
    }
    d := Seeded()
    d.SetCell("1", 2, "to_emails", "kim@corp.example")
    T.Equal(d.CellText("1", 2, "to_groups"), "FirstRecipient", "★ 표시하지 않은 줄에서 빠졌습니다")
    d.SetCell("1", 1, "to_groups", "FirstRecipient;G1")
    d.SetCell("1", 1, "to_emails", "kim@corp.example")
    T.Equal(d.CellText("1", 1, "to_groups"), "FirstRecipient;G1", "그룹이 둘이면 사람이 고친 것입니다")
    ; 그 이름의 진짜 그룹이 있다
    d := Seeded([Fx.Rcpt("FirstRecipient", "real@corp.example")])
    d.SetCell("1", 1, "to_emails", "kim@corp.example")
    T.Equal(d.CellText("1", 1, "to_groups"), "FirstRecipient", "★ 주소가 있는 진짜 그룹을 뺐습니다")
    ; 복사한 줄 · 다시 만든 사본은 표시를 이어받지 않는다
    d := Seeded()
    at := d.CopyFrom("1", "1", [1])
    d.SetCell("1", at[1], "to_emails", "kim@corp.example")
    T.Equal(d.CellText("1", at[1], "to_groups"), "FirstRecipient")
    d := Draft(SeedParts())
    d.SetCell("1", 1, "to_emails", "kim@corp.example")
    T.Equal(d.CellText("1", 1, "to_groups"), "FirstRecipient")
}
T.Case("★ 자리 표시 그룹을 빼지 않는 경우", "MD-10", CaseSeedRuleDoesNotFire)

; 칸에 구분 글자가 붙어 있어도 나중에 찾을 것은 그룹 이름이다
CaseSeedGroupWithSeparator() {
    p := SeedParts()
    p.Menus[1].ToGroups := "FirstRecipient" . Chr(59)
    d := Draft(p)
    d.MarkSeedRow(d.IdOf("1", 1))
    d.SetCell("1", 1, "to_emails", "kim@corp.example")
    T.Equal(d.AutoRemovedGroup(), "FirstRecipient", "★ 칸의 글자를 그대로 주면 그 그룹을 찾지 못합니다")
    d.SetCell("1", 1, "to_emails", "")
    T.False(d.IsDirty(), "되돌릴 때는 처음 글자 그대로입니다")
}
T.Case("★ 자동으로 뺀 그룹은 이름으로 답한다", "MD-10", CaseSeedGroupWithSeparator)

; 앱이 뺀 기록은 사람이 그룹 칸을 만지거나 줄이 달라지면 사라진다 - 사람이 지운 것을 앱이 되살리지 않는다
CaseSeedMemoryIsForgotten() {
    d := Seeded()
    d.SetCell("1", 1, "to_emails", "kim@corp.example")
    d.SetCell("1", 1, "to_groups", "Team")
    T.Equal(d.AutoRemovedGroup(), "")
    d.SetCell("1", 1, "to_groups", "")
    d.SetCell("1", 1, "to_emails", "")
    T.Equal(d.CellText("1", 1, "to_groups"), "", "★ 사람이 지운 그룹을 되살렸습니다")

    d := Seeded()
    d.SetCell("1", 1, "to_emails", "kim@corp.example")
    d.SetCell("1", 1, "action", "openurl")
    T.Equal(d.AutoRemovedGroup(), "", "받는 사람을 쓰지 않는 동안에는 물을 것이 없습니다")
    d.SetCell("1", 1, "action", "forward")
    T.Equal(d.AutoRemovedGroup(), "FirstRecipient", "★ 동작을 바꿔 보다 되돌리면 앱이 뺀 것을 잊습니다")
    d.SetCell("1", 1, "to_emails", "")
    T.Equal(d.CellText("1", 1, "to_groups"), "FirstRecipient")
    T.False(d.IsDirty())

    d := Seeded()
    d.SetCell("1", 1, "to_emails", "kim@corp.example")
    d.DeleteRows("1", [1])
    T.Equal(d.AutoRemovedGroup(), "")
    T.Equal(d.SeedRowId(), 0)

    ; 주소를 다른 주소로 고치는 것은 되돌림이 아니다
    d := Seeded()
    d.SetCell("1", 1, "to_emails", "kim@corp.example")
    d.SetCell("1", 1, "to_emails", "lee@corp.example")
    T.Equal(d.AutoRemovedGroup(), "FirstRecipient")
    T.Equal(d.CellText("1", 1, "to_groups"), "")
}
T.Case("★ 앱이 자동으로 뺀 기록을 지우는 때", "MD-10", CaseSeedMemoryIsForgotten)

CaseEnabledRowId() {
    p := SeedParts()
    p.Menus.InsertAt(1, Fx.Item("1", "Approval", "Forward", "G", "", "", "0"))
    d := Draft(p)
    T.Equal(d.EnabledRowId("1", "Approval", "Forward"), d.IdOf("1", 2), "★ 꺼진 같은 이름의 줄을 짚었습니다")
    p.Menus.Push(Fx.Item("1", "APPROVAL", "Forward", "G"))
    d := Draft(p)
    T.Equal(d.EnabledRowId("1", "Approval", "Forward"), d.IdOf("1", 4), "팝업이 실행하는 것은 뒤의 줄입니다")
    T.Equal(d.EnabledRowId("1", "Approval", "Nope"), 0)
    d.MarkSeedRow(0)
    T.Equal(d.SeedRowId(), 0)
}
T.Case("표시할 줄 찾기: 켜진 줄, 겹치면 뒤의 줄", "MD-10", CaseEnabledRowId)

; ------------------------------------------------------------------------------
; 11. 크기 · 계층
; ------------------------------------------------------------------------------

CaseThousandRows() {
    menus := []
    loop 1000
        menus.Push(Fx.Item("1", "M" . (A_Index // 20), "r" . A_Index, "G"))
    d := Draft({ Levels: [Fx.Level("1", "L")], Bodies: [], Groups: [Fx.Rcpt("G", "g@corp.example")], Menus: menus })
    start := A_TickCount
    d.MoveTo("1", 1, 1000)
    d.Problems()
    T.Equal(d.Changes().Moved, 1)
    took := A_TickCount - start
    T.True(took < 2000, "줄 1000개에서 한 번 고치는 셈이 " . took . "ms 걸립니다")
}
T.Case("줄 1000개에서도 바로 답한다", "MD-11", CaseThousandRows)

CasePure() {
    for name in ["MenuDraft", "GroupDraft", "MenuTableView", "FirstSetup"] {
        src := FileRead(A_ScriptDir . "\..\src\domain\" . name . ".ahk", "UTF-8")
        for word in ["FileRead", "FileOpen", "FileAppend", "FileExist", "Gui(", "MsgBox", "DllCall", "#Include", "A_Now", "IniRead"] {
            for line in StrSplit(src, "`n", "`r") {
                if (SubStr(Trim(line), 1, 1) != ";")
                    T.False(InStr(line, word) > 0, "★ 순수 도메인이 " . word . " 를 씁니다: " . name)
            }
        }
    }
}
T.Case("새 도메인 파일은 파일 · 화면 · OS 를 부르지 않는다", "MD-11", CasePure)

ExitApp T.Summary()
