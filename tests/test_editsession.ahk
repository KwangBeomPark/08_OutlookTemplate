#Requires AutoHotkey v2.0

; ==============================================================================
; test_editsession.ahk - domain/EditSession.ahk 검증
;
; EditSession 은 이제 설정 네 표를 **읽는** 질의만 한다 (고치는 동작은 걷어냈다).
; 설정 창이 화면을 그릴 때 묻는 것을 화면 없이 검증한다.
;
; 여기서 꼭 지켜야 하는 것:
;   1. 누름 횟수별 줄 · 그룹 · 본문이 어디서 쓰이는지를 정확히 알려준다
;   2. 넘겨받은 배열을 들고 있어도 호출자 배열과 섞이지 않는다
;   3. 검증(Validate)은 없는 그룹 참조를 잡는다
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
#Include fixtures\CatalogFixture.ahk

T.Init("EditSession")

; ------------------------------------------------------------------------------
; 도우미
; ------------------------------------------------------------------------------
NewSession() {
    p := Fx.StandardParts()
    return EditSession(p.Levels, p.Menus, p.Groups, p.Bodies)
}

T.Case("누름 횟수별 줄은 전체 배열에서의 위치와 함께 나온다", "EDIT-02", (*) => (
    ses := NewSession(),
    rows := ses.RowsForSeq("2"),
    T.True(rows.Length > 0),
    T.Equal(ses.MenuRows[rows[1].Index].Seq, "2"),
    T.Equal(ses.RowsForSeq("999").Length, 0)
))

T.Case("단계 번호는 번호 순서로 돌려준다", "EDIT-11", (*) => (
    ses := NewSession(),
    T.ArrayEqual(ses.SeqList(), [1, 2, 3]),
    T.Equal(ses.LevelIndexBySeq("2"), 2),
    T.Equal(ses.LevelIndexBySeq("99"), 0)
))

T.Case("본문이 쓰이는 곳과 위치를 알려준다", "EDIT-19", (*) => (
    ses := NewSession(),
    T.True(ses.BodyUsage("BODY1").Length > 0),
    T.Equal(ses.BodyUsage("없는본문").Length, 0),
    idx := ses.BodyIndexById("body1"),
    T.NotEqual(idx, 0, "대소문자를 구분하지 않는다"),
    T.Equal(ses.Bodies[idx].BodyId, "BODY1"),
    T.Equal(ses.BodyIndexById("없는본문"), 0)
))

T.Case("표준 자료는 그대로 검증을 통과한다", "EDIT-21", (*) => (
    ses := NewSession(),
    res := ses.Validate(),
    T.True(res.IsValid, res.Report())
))

; ★ 1.5.1: 주소가 없는 그룹 이름은 막지 않고 "주소가 필요한 그룹" 으로 알린다. 그룹 칸에 주소를 적으면 막는다.
T.Case("없는 그룹은 주소 필요 그룹 경고, 그룹 칸의 주소는 검증이 막는다", "EDIT-21", (*) => (
    p := Fx.StandardParts(),
    p.Menus.Push(Fx.Item("1", "Typo", "Row", "APPROVER_TYPO")),
    ses := EditSession(p.Levels, p.Menus, p.Groups, p.Bodies),
    res := ses.Validate(),
    T.True(res.IsValid, res.Report()),
    T.Contains(res.Report(), "APPROVER_TYPO"),
    p.Menus.Push(Fx.Item("1", "Typo", "Row2", "approver@corp.example")),
    res2 := EditSession(p.Levels, p.Menus, p.Groups, p.Bodies).Validate(),
    T.False(res2.IsValid),
    T.Contains(res2.Report(), "approver@corp.example")
))

T.Case("세션은 넘겨받은 배열을 바꾸지 않고 사본을 돌려준다", "EDIT-23", (*) => (
    p := Fx.StandardParts(),
    menuCount := p.Menus.Length,
    ses := EditSession(p.Levels, p.Menus, p.Groups, p.Bodies),
    p.Menus.Push(Fx.Item("1", "Later", "Added", "EmailTo1")),
    T.Equal(ses.MenuRows.Length, menuCount, "호출자가 배열을 키워도 세션이 따라 자라면 안 된다"),
    got := ses.MenuRows,
    got.Push(1),
    T.Equal(ses.MenuRows.Length, menuCount, "돌려준 사본을 고쳐도 세션이 바뀌면 안 된다"),
    T.Equal(ses.Parts().Menus.Length, menuCount)
))

T.Case("SeqList 는 levels 에 없는 누름 횟수도 보여준다", "EDIT-23", (*) => (
    p := Fx.StandardParts(),
    p.Menus.Push(Fx.Item("7", "Stray", "Owner", "EmailTo1")),
    ses := EditSession(p.Levels, p.Menus, p.Groups, p.Bodies),
    T.ArrayEqual(ses.SeqList(), [1, 2, 3, 7], "숨기면 고칠 수가 없다")
))

ExitApp T.Summary()
