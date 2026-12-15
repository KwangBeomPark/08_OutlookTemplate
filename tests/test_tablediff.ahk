#Requires AutoHotkey v2.0

; ==============================================================================
; test_tablediff.ahk - domain/TableDiff.ahk 검증
;
; (1.4.1 에 [Tab 이동 테스트] 와 domain/TabProbe.ahk 를 지웠다. 그 시험도 함께 지웠다.)
;
; TableDiff 가 틀리면 사용자가 **엉뚱한 변경을 승인한다.** 엑셀 저장본을 다시
; 불러올 때와 백업으로 되돌릴 때, 이 목록이 유일한 판단 근거다.
;
; 여기서 꼭 지켜야 하는 것:
;   1. 바뀐 것이 없으면 없다고 말한다 (왕복만 했는데 변경 목록이 뜨면 아무도 안 읽는다)
;   2. 순서만 바뀐 것과 내용이 바뀐 것을 구별한다 (메뉴에서 순서는 화면 순서다)
;   3. 구분선 하나를 지워도 "전부 바뀜" 이 되지 않는다
;   4. 손으로 추가한 메모 열이 사라지는 것도 변화로 잡는다
;   5. 검증이 막지 않는 실수(전달 줄의 빈 수신자 등)를 따로 짚어 준다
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
#Include ..\src\domain\TableDiff.ahk
#Include fixtures\CatalogFixture.ahk

T.Init("TableDiff")

; ------------------------------------------------------------------------------
; 도우미
; ------------------------------------------------------------------------------

; 표준 자료를 두 벌 만든다. 같은 입력에서 따로 만들어야 "같다" 가 의미를 가진다.
TwoCopies() {
    return { A: Fx.StandardParts(), B: Fx.StandardParts() }
}

; menus 배열에서 (seq, l1, l2) 위치를 찾는다
At(rows, seq, l1, l2) {
    for i, r in rows {
        if (String(r.Seq) = String(seq)
            && StrCompare(Trim(r.Level1), l1, false) = 0
            && StrCompare(Trim(r.Level2), l2, false) = 0)
            return i
    }
    return 0
}

; 행 하나의 칸을 바꿔 새 행으로 갈아 끼운다 (EditSession 과 같은 방식)
Swap(rows, idx, cls, col, value) {
    m := RowMapper.Dehydrate(rows[idx], cls)
    m[col] := value
    raw := Map()
    raw.CaseSense := "Off"
    for k, v in m
        raw[k] := v
    rows[idx] := RowMapper.Hydrate(cls, raw, cls.TableName)
}

; seq 의 첫 1단 구분선 위치
SepIndex(rows, seq) {
    for i, r in rows {
        if (String(r.Seq) = String(seq) && r.IsGroupSeparator)
            return i
    }
    return 0
}

HasLineWith(res, needle) {
    for line in res.Lines {
        if InStr(line, needle)
            return true
    }
    return false
}

ChangedFor(res, labelPart) {
    for e in res.Changed {
        if InStr(e.Label, labelPart)
            return e
    }
    return ""
}

; ==============================================================================
; 1. 같으면 같다고 말한다
; ==============================================================================

T.Case("★ 바뀐 것이 없으면 변경 없음이라고 말한다", "DIFF-01", (*) => (
    p := TwoCopies(),
    res := TableDiff.Compare(p.A, p.B),
    T.False(res.HasChanges, res.Summary),
    T.Equal(res.Added.Length, 0),
    T.Equal(res.Removed.Length, 0),
    T.Equal(res.Changed.Length, 0),
    T.Equal(res.Moved.Length, 0),
    T.Contains(res.Summary, "달라진 것이 없습니다")
))

T.Case("자기 자신과 비교해도 변경이 없다", "DIFF-01", (*) => (
    p := Fx.StandardParts(),
    res := TableDiff.Compare(p, p),
    T.False(res.HasChanges, res.Summary)
))

T.Case("빈 설정끼리 비교해도 던지지 않는다", "DIFF-01", (*) => (
    empty := { Levels: [], Menus: [], Groups: [], Bodies: [] },
    res := TableDiff.Compare(empty, empty),
    T.False(res.HasChanges)
))

T.Case("모양이 아닌 것을 줘도 던지지 않는다", "DIFF-01", (*) => (
    res := TableDiff.Compare("", ""),
    T.False(res.HasChanges)
))

; ==============================================================================
; 2. 추가 · 삭제
; ==============================================================================

T.Case("새 메뉴 줄을 추가로 잡는다", "DIFF-02", (*) => (
    p := TwoCopies(),
    p.B.Menus.Push(Fx.Item("1", "Request A", "Item Z", "EmailTo1", "", "BODY1")),
    res := TableDiff.Compare(p.A, p.B),
    T.True(res.HasChanges),
    T.Equal(res.Added.Length, 1),
    T.Equal(res.Added[1].Table, "menus"),
    T.Contains(res.Added[1].Label, "Item Z"),
    T.Contains(res.Summary, "추가 1")
))

T.Case("없어진 메뉴 줄을 삭제로 잡는다", "DIFF-02", (*) => (
    p := TwoCopies(),
    idx := At(p.B.Menus, "1", "Request A", "Item B"),
    p.B.Menus.RemoveAt(idx),
    res := TableDiff.Compare(p.A, p.B),
    T.Equal(res.Removed.Length, 1),
    T.Contains(res.Removed[1].Label, "Item B"),
    T.True(HasLineWith(res, "없어지는 줄"))
))

T.Case("주소 하나를 빼면 수신자 삭제로 잡는다", "DIFF-02", (*) => (
    p := TwoCopies(),
    p.B.Groups.RemoveAt(1),
    res := TableDiff.Compare(p.A, p.B),
    T.Equal(res.Removed.Length, 1),
    T.Equal(res.Removed[1].Table, "groups")
))

T.Case("본문을 추가하면 본문 추가로 잡는다", "DIFF-02", (*) => (
    p := TwoCopies(),
    p.B.Bodies.Push(Fx.Body("B03", "New body", "B03.html")),
    res := TableDiff.Compare(p.A, p.B),
    T.Equal(res.Added.Length, 1),
    T.Equal(res.Added[1].Table, "bodies"),
    T.Contains(res.Summary, "본문")
))

T.Case("단계를 추가하면 단계 추가로 잡는다", "DIFF-02", (*) => (
    p := TwoCopies(),
    p.B.Levels.Push(Fx.Level("4", "Final")),
    res := TableDiff.Compare(p.A, p.B),
    T.Equal(res.Added.Length, 1),
    T.Equal(res.Added[1].Table, "levels"),
    T.Contains(res.Added[1].Label, "4번 누름")
))

; ==============================================================================
; 3. 내용 변경 — 어느 칸이 어떻게 바뀌었는지
; ==============================================================================

T.Case("받는 사람이 바뀌면 그 칸만 짚어 준다", "DIFF-03", (*) => (
    p := TwoCopies(),
    idx := At(p.B.Menus, "1", "Request A", "Item A"),
    Swap(p.B.Menus, idx, MenuRow, "to_groups", "EmailTo2"),
    res := TableDiff.Compare(p.A, p.B),
    T.Equal(res.Changed.Length, 1),
    e := res.Changed[1],
    T.Equal(e.Fields.Length, 1, "한 칸만 바꿨는데 여러 칸이 달라졌다고 합니다"),
    T.Equal(e.Fields[1].Column, "to_groups"),
    T.Equal(e.Fields[1].From, "EmailTo1"),
    T.Equal(e.Fields[1].To, "EmailTo2")
))

T.Case("변경 줄에 사람이 읽을 칸 이름이 나온다", "DIFF-03", (*) => (
    p := TwoCopies(),
    idx := At(p.B.Menus, "1", "Request A", "Item A"),
    Swap(p.B.Menus, idx, MenuRow, "to_groups", "EmailTo2"),
    res := TableDiff.Compare(p.A, p.B),
    T.True(HasLineWith(res, "받는 사람"), "영어 열 이름을 그대로 보여줍니다"),
    T.True(HasLineWith(res, "EmailTo1  ->  EmailTo2"))
))

T.Case("빈 칸으로 바뀐 것도 알아볼 수 있게 보여준다", "DIFF-03", (*) => (
    p := TwoCopies(),
    idx := At(p.B.Menus, "1", "Request A", "Item A"),
    Swap(p.B.Menus, idx, MenuRow, "cc_groups", ""),
    res := TableDiff.Compare(p.A, p.B),
    T.True(HasLineWith(res, "(빈 칸)"), "빈 칸이 보이지 않으면 사라진 줄 알 수 없습니다")
))

T.Case("한 줄에서 여러 칸이 바뀌면 전부 적는다", "DIFF-03", (*) => (
    p := TwoCopies(),
    idx := At(p.B.Menus, "2", "Request A", "Item A"),
    Swap(p.B.Menus, idx, MenuRow, "to_groups", "EmailTo1"),
    Swap(p.B.Menus, idx, MenuRow, "body_id", "BODY1"),
    res := TableDiff.Compare(p.A, p.B),
    T.Equal(res.Changed.Length, 1),
    T.Equal(res.Changed[1].Fields.Length, 2)
))

T.Case("사용 여부(enabled)가 바뀐 것도 잡는다", "DIFF-03", (*) => (
    p := TwoCopies(),
    idx := At(p.B.Menus, "1", "Request A", "Item A"),
    Swap(p.B.Menus, idx, MenuRow, "enabled", "0"),
    res := TableDiff.Compare(p.A, p.B),
    T.Equal(res.Changed.Length, 1),
    T.Equal(res.Changed[1].Fields[1].Column, "enabled")
))

T.Case("★ 손으로 추가한 메모 열이 사라지는 것도 변화로 잡는다", "DIFF-04", (*) => (
    ; 엑셀이 열을 떨어뜨리는 것이 가장 알아차리기 어려운 손실이다.
    a := Fx.StandardParts(),
    b := Fx.StandardParts(),
    a.Menus.Push(Fx.ItemExtra("1", "Request A", "Item X", Map(
        "to_groups", "EmailTo1", "담당자메모", "휴직 중"))),
    b.Menus.Push(Fx.Item("1", "Request A", "Item X", "EmailTo1")),
    res := TableDiff.Compare(a, b),
    T.Equal(res.Changed.Length, 1),
    T.True(HasLineWith(res, "담당자메모"), "사라진 추가 열을 알려주지 않습니다")
))

T.Case("이름만 바뀐 그룹은 삭제 + 추가로 보인다", "DIFF-04", (*) => (
    ; 그룹 짝짓기 키가 group_id + email 이므로 이름 변경은 짝이 깨진다.
    ; 그래도 사용자는 "없어지고 생겼다" 로 읽으면 되므로 틀린 안내가 아니다.
    p := TwoCopies(),
    Swap(p.B.Groups, 1, RecipientEntry, "group_id", "APPROVER_LEADER"),
    res := TableDiff.Compare(p.A, p.B),
    T.Equal(res.Removed.Length, 1),
    T.Equal(res.Added.Length, 1),
    T.Contains(res.Removed[1].Label, "EmailTo1"),
    T.Contains(res.Added[1].Label, "APPROVER_LEADER")
))

T.Case("사람 이름만 바뀐 주소는 수정으로 보인다", "DIFF-04", (*) => (
    p := TwoCopies(),
    Swap(p.B.Groups, 1, RecipientEntry, "person_name", "새 승인자"),
    res := TableDiff.Compare(p.A, p.B),
    T.Equal(res.Changed.Length, 1),
    T.Equal(res.Changed[1].Fields[1].Column, "person_name")
))

; ==============================================================================
; 4. 순서
; ==============================================================================

T.Case("★ 순서만 바뀐 것을 순서 변경으로 구별한다", "DIFF-05", (*) => (
    p := TwoCopies(),
    first := p.B.Menus.RemoveAt(1),
    p.B.Menus.InsertAt(2, first),
    res := TableDiff.Compare(p.A, p.B),
    T.True(res.HasChanges),
    T.Equal(res.Added.Length, 0, "순서만 바뀐 것을 추가로 셉니다"),
    T.Equal(res.Removed.Length, 0, "순서만 바뀐 것을 삭제로 셉니다"),
    T.Equal(res.Changed.Length, 0, "순서만 바뀐 것을 내용 변경으로 셉니다"),
    T.ArrayEqual(res.Moved, ["menus"]),
    T.Contains(res.Summary, "순서 바뀜")
))

T.Case("순서가 그대로면 순서 변경이라고 하지 않는다", "DIFF-05", (*) => (
    p := TwoCopies(),
    idx := At(p.B.Menus, "1", "Request A", "Item A"),
    Swap(p.B.Menus, idx, MenuRow, "note", "메모"),
    res := TableDiff.Compare(p.A, p.B),
    T.Equal(res.Moved.Length, 0)
))

T.Case("순서 변경 줄에 왜 중요한지 적어 준다", "DIFF-05", (*) => (
    p := TwoCopies(),
    first := p.B.Menus.RemoveAt(1),
    p.B.Menus.InsertAt(2, first),
    res := TableDiff.Compare(p.A, p.B),
    T.True(HasLineWith(res, "화면에 보이는 순서"))
))

; ★★ 줄을 더하면서 옮겨도 순서 변화가 보인다.
;    전에는 키 집합이 같을 때만 순서를 봐서, B 를 A 앞으로 옮기고 C 를 더하면 "추가 1" 만 나왔다.
T.Case("★★ 줄을 더하면서 옮긴 것도 순서 변경으로 잡는다", "DIFF-05", (*) => (
    p := TwoCopies(),
    ia := At(p.B.Menus, "1", "Request A", "Item A"),
    ib := At(p.B.Menus, "1", "Request A", "Item B"),
    rowB := p.B.Menus.RemoveAt(ib),
    p.B.Menus.InsertAt(ia, rowB),
    p.B.Menus.InsertAt(1, Fx.Item("1", "Request A", "Item New", "EmailTo1")),
    res := TableDiff.Compare(p.A, p.B),
    T.Equal(res.Added.Length, 1),
    T.ArrayEqual(res.Moved, ["menus"], "★★ 줄 하나를 더했다고 옮긴 것을 놓쳤습니다")
))

T.Case("★ 줄을 지우면서 옮긴 것도 순서 변경으로 잡는다", "DIFF-05", (*) => (
    p := TwoCopies(),
    p.B.Menus.RemoveAt(At(p.B.Menus, "1", "Request A", "Item A")),
    ia := At(p.B.Menus, "2", "Request A", "Item A"),
    ib := At(p.B.Menus, "2", "Request A", "Item B"),
    rowB := p.B.Menus.RemoveAt(ib),
    p.B.Menus.InsertAt(ia, rowB),
    res := TableDiff.Compare(p.A, p.B),
    T.Equal(res.Removed.Length, 1),
    T.ArrayEqual(res.Moved, ["menus"])
))

; ★★ 메뉴 순서는 "같은 누름 횟수 안에서의 위치" 다. 다른 누름 횟수의 줄이 사이에 끼었다가
;    빠지는 것(누름 횟수별로 묶기)은 화면에서 아무것도 바꾸지 않는다.
T.Case("★★ 누름 횟수끼리 섞인 줄을 묶기만 한 것은 순서 변경이 아니다", "DIFF-05", (*) => (
    a := Fx.StandardParts(),
    b := Fx.StandardParts(),
    ; a: 2번 누름의 첫 줄을 1번 누름 줄들 사이에 끼워 둔다 (손으로 고친 tsv 모습)
    r2 := a.Menus.RemoveAt(At(a.Menus, "2", "Request A", "Item A")),
    a.Menus.InsertAt(2, r2),
    res := TableDiff.Compare(a, b),
    T.False(res.HasChanges, "누름 횟수별로 묶기만 했는데 바뀌었다고 합니다: " . res.Summary)
))

T.Case("★ 꺼진 줄을 옮긴 것도 순서 변경이다", "DIFF-05", (*) => (
    a := Fx.StandardParts(),
    a.Menus.InsertAt(1, Fx.Item("1", "Request A", "Off Item", "EmailTo1", "", "", "0")),
    b := Fx.StandardParts(),
    b.Menus.Push(Fx.Item("1", "Request A", "Off Item", "EmailTo1", "", "", "0")),
    res := TableDiff.Compare(a, b),
    T.ArrayEqual(res.Moved, ["menus"]),
    T.Equal(res.Added.Length + res.Removed.Length + res.Changed.Length, 0)
))

T.Case("★ 구분선을 옮긴 것도 순서 변경이다", "DIFF-05", (*) => (
    p := TwoCopies(),
    isep := SepIndex(p.B.Menus, "1"),
    sep := p.B.Menus.RemoveAt(isep),
    p.B.Menus.InsertAt(isep + 1, sep),
    res := TableDiff.Compare(p.A, p.B),
    T.ArrayEqual(res.Moved, ["menus"]),
    T.Equal(res.Added.Length + res.Removed.Length + res.Changed.Length, 0)
))

; ★★ 칸 값에 "||" 가 있어도 다른 줄과 키가 겹치지 않는다.
;    전에는 (1단 "A||B", 2단 "C") 와 (1단 "A", 2단 "B||C") 가 같은 키여서, 앞 줄을 지우면
;    뒷 줄이 "바뀐 줄" 로, 지운 줄 자리에는 엉뚱한 줄이 "없어지는 줄" 로 나왔다.
T.Case("★★ 칸 값의 || 때문에 다른 줄끼리 짝지어지지 않는다", "DIFF-06", (*) => (
    a := Fx.StandardParts(),
    a.Menus.Push(Fx.Item("1", "X||Y", "Z", "EmailTo1")),
    a.Menus.Push(Fx.Item("1", "X", "Y||Z", "EmailTo1")),
    b := Fx.StandardParts(),
    b.Menus.Push(Fx.Item("1", "X", "Y||Z", "EmailTo1")),
    res := TableDiff.Compare(a, b),
    T.Equal(res.Changed.Length, 0, "다른 두 줄을 같은 줄로 짝지었습니다"),
    T.Equal(res.Removed.Length, 1),
    T.Contains(res.Removed[1].Label, "X||Y > Z", "엉뚱한 줄을 없어진다고 합니다")
))

; ★★ 같은 키(구분선)가 여러 개인데 하나만 지우면, 남은 것과 지운 것의 짝을 정할 수 없다.
;    그때 순서를 비교하면 아무것도 안 옮겼는데 "순서 바뀜" 이 뜬다.
T.Case("★★ 구분선 하나만 지운 것은 순서 변경이 아니다", "DIFF-06", (*) => (
    a := Fx.StandardParts(),
    a.Menus.InsertAt(At(a.Menus, "1", "Request A", "Item A"), Fx.GroupSep("1")),
    b := Fx.StandardParts(),
    res := TableDiff.Compare(a, b),
    T.Equal(res.Removed.Length, 1),
    T.Equal(res.Moved.Length, 0, "★★ 구분선을 지우기만 했는데 순서가 바뀌었다고 합니다")
))

; ★★ 같은 키가 한쪽에서 늘어도(꺼진 줄을 더함) 살아 있는 줄의 이동은 보인다
T.Case("★★ 같은 키의 꺼진 줄을 더하면서 옮긴 것도 순서 변경이다", "DIFF-06", (*) => (
    a := Fx.StandardParts(),
    b := Fx.StandardParts(),
    ib := At(b.Menus, "1", "Request A", "Item B"),
    rowB := b.Menus.RemoveAt(ib),
    b.Menus.InsertAt(At(b.Menus, "1", "Request A", "Item A"), rowB),
    b.Menus.InsertAt(At(b.Menus, "1", "Request A", "Item A") + 1
        , Fx.Item("1", "Request A", "Item A", "EmailTo1", "", "", "0")),
    res := TableDiff.Compare(a, b),
    T.Equal(res.Added.Length, 1, "꺼진 줄 하나만 더해야 합니다"),
    T.Equal(res.Changed.Length, 0, "살아 있는 줄을 꺼진 줄과 짝지었습니다"),
    T.ArrayEqual(res.Moved, ["menus"], "★★ 같은 키가 늘었다고 이동을 놓쳤습니다")
))

; ★★ 메모가 다른 구분선 둘 중 하나를 지우면, 남은 것은 **내용이 같은 것**과 짝짓는다
T.Case("★★ 메모가 다른 구분선 하나를 지워도 남은 것이 바뀌었다고 하지 않는다", "DIFF-06", (*) => (
    a := Fx.StandardParts(),
    a.Menus.InsertAt(At(a.Menus, "1", "Request A", "Item A"), Fx.GroupSep("1")),
    Swap(a.Menus, At(a.Menus, "1", "Request A", "Item A") - 1, MenuRow, "note", "지울 구분선"),
    b := Fx.StandardParts(),
    res := TableDiff.Compare(a, b),
    T.Equal(res.Removed.Length, 1),
    T.Equal(res.Changed.Length, 0, "★★ 남은 구분선을 지운 것과 짝지어 메모가 바뀌었다고 합니다"),
    T.Equal(res.Moved.Length, 0)
))

T.Case("★ 같은 수의 구분선 중 하나를 옮긴 것은 순서 변경이다", "DIFF-06", (*) => (
    a := Fx.StandardParts(),
    a.Menus.InsertAt(At(a.Menus, "1", "Request A", "Item A"), Fx.GroupSep("1")),
    b := Fx.StandardParts(),
    b.Menus.InsertAt(At(b.Menus, "1", "Request B", "Item C") + 1, Fx.GroupSep("1")),
    res := TableDiff.Compare(a, b),
    T.Equal(res.Added.Length + res.Removed.Length + res.Changed.Length, 0),
    T.ArrayEqual(res.Moved, ["menus"])
))

; ★★ 칸 값에 제어문자가 있어도 키가 겹치지 않는다 (구분 글자가 아니라 길이로 나눈다)
T.Case("★★ 칸 값의 제어문자 때문에 다른 줄끼리 짝지어지지 않는다", "DIFF-06", (*) => (
    a := Fx.StandardParts(),
    a.Menus.Push(Fx.Item("1", "X" . Chr(30) . "Y", "Z", "EmailTo1")),
    a.Menus.Push(Fx.Item("1", "X", "Y" . Chr(30) . "Z", "EmailTo1")),
    a.Menus.Push(Fx.Item("1", "Q", "R" . Chr(31) . "2", "EmailTo1")),
    b := Fx.StandardParts(),
    b.Menus.Push(Fx.Item("1", "X", "Y" . Chr(30) . "Z", "EmailTo1")),
    b.Menus.Push(Fx.Item("1", "Q", "R" . Chr(31) . "2", "EmailTo1")),
    res := TableDiff.Compare(a, b),
    T.Equal(res.Changed.Length, 0, "다른 두 줄을 같은 줄로 짝지었습니다"),
    T.Equal(res.Removed.Length, 1),
    T.Equal(res.Added.Length, 0)
))

T.Case("★ 구분선 하나를 지워도 전부 바뀜이 되지 않는다", "DIFF-06", (*) => (
    ; 구분선은 (seq, level1, [sep]) 이 같아 키가 겹친다. 몇 번째인지를 붙이지
    ; 않으면 구분선 하나를 지운 것이 뒤쪽 전부의 변경으로 번진다.
    p := TwoCopies(),
    p.B.Menus.Push(Fx.GroupSep("1")),
    res := TableDiff.Compare(p.A, p.B),
    T.Equal(res.Added.Length, 1),
    T.Equal(res.Changed.Length, 0, "구분선을 하나 더했는데 다른 줄이 바뀌었다고 합니다"),
    T.Equal(res.Removed.Length, 0)
))

T.Case("같은 누름 횟수에 구분선이 여러 개여도 짝이 맞는다", "DIFF-06", (*) => (
    a := Fx.StandardParts(),
    b := Fx.StandardParts(),
    a.Menus.Push(Fx.GroupSep("1")),
    a.Menus.Push(Fx.GroupSep("1")),
    b.Menus.Push(Fx.GroupSep("1")),
    b.Menus.Push(Fx.GroupSep("1")),
    res := TableDiff.Compare(a, b),
    T.False(res.HasChanges, res.Summary)
))

; ★★ 같은 키가 여러 줄일 때의 순서 (솔 3라운드).
;    "어느 사본을 짝지어도 순서가 그대로일 수 있으면 이동이 아니고, 어떻게 짝지어도 순서가
;    바뀌면 이동이다." 짝은 그 판단과 맞게 고른다 - 내용이 같은 줄을 먼저.
;    Seq9("A S1 B S2 C") : 9번 누름에 A · B · C 줄과 구분선(S 는 메모 없음, S1 · S2 는 메모가 다름)
Seq9(tokens) {
    p := Fx.StandardParts()
    for tok in StrSplit(tokens, " ") {
        if (SubStr(tok, 1, 1) = "S") {
            p.Menus.Push(Fx.GroupSep("9"))
            if (tok != "S")
                Swap(p.Menus, p.Menus.Length, MenuRow, "note", "메모" . SubStr(tok, 2))
        } else {
            p.Menus.Push(Fx.Item("9", "L9", tok, "EmailTo1"))
        }
    }
    return p
}

T.Case("★★ 똑같은 구분선 둘 중 하나를 지우고 남은 것을 옮기면 순서 변경이다", "DIFF-06", (*) => (
    res := TableDiff.Compare(Seq9("A S S B C"), Seq9("A B S C")),
    T.Equal(res.Removed.Length, 1),
    T.Equal(res.Added.Length + res.Changed.Length, 0),
    T.ArrayEqual(res.Moved, ["menus"], "★★ 어느 구분선을 지웠든 남은 것은 B 뒤로 옮겨졌습니다")
))

T.Case("★★ 떨어진 똑같은 구분선 둘 중 하나만 지운 것은 순서 변경이 아니다", "DIFF-06", (*) => (
    res := TableDiff.Compare(Seq9("A S B S C"), Seq9("A B S C")),
    T.Equal(res.Removed.Length, 1),
    T.Equal(res.Added.Length + res.Changed.Length, 0),
    T.Equal(res.Moved.Length, 0)
))

T.Case("★★ 구분선 메모 하나를 고친 것은 순서 변경이 아니다", "DIFF-06", (*) => (
    res := TableDiff.Compare(Seq9("A S1 B S2 C"), Seq9("A S2 B S2 C")),
    T.Equal(res.Changed.Length, 1, "메모 하나만 고쳤습니다"),
    T.Equal(res.Added.Length + res.Removed.Length, 0),
    T.Equal(res.Moved.Length, 0, "★★ 메모만 고쳤는데 순서가 바뀌었다고 합니다")
))

; 두 메모를 맞바꾼 것과 두 줄을 맞바꾼 것은 저장된 표가 같다 - 구별할 수 없다.
; 순서를 그대로 두는 읽기(메모 2개 수정)로 보인다. 어느 쪽이든 "변경 없음" 은 안 된다.
T.Case("★★ 메모가 다른 구분선 둘을 맞바꾸면 변경 없음이 아니다", "DIFF-06", (*) => (
    res := TableDiff.Compare(Seq9("A S1 B S2 C"), Seq9("A S2 B S1 C")),
    T.True(res.HasChanges, "★★ 바뀌었는데 변경 없음이라고 합니다"),
    T.Equal(res.Changed.Length, 2),
    T.Equal(res.Moved.Length, 0)
))

T.Case("★ 메모가 다른 구분선을 옮기면 순서 변경이다", "DIFF-06", (*) => (
    res := TableDiff.Compare(Seq9("S1 A B S2 C"), Seq9("A S1 B S2 C")),
    T.Equal(res.Added.Length + res.Removed.Length + res.Changed.Length, 0),
    T.ArrayEqual(res.Moved, ["menus"])
))

T.Case("★ 다른 누름 횟수의 순서는 서로 섞이지 않는다 (같은 키가 여러 개여도)", "DIFF-06", (*) => (
    a := Seq9("A S B S C"),
    b := Seq9("A S B S C"),
    b.Menus.InsertAt(1, b.Menus.RemoveAt(b.Menus.Length - 4)),   ; 9번 누름의 첫 줄 A 를 표 맨 앞(1번 누름 줄들 앞)으로
    res := TableDiff.Compare(a, b),
    T.False(res.HasChanges, res.Summary)
))

; ★ 내용이 다른 같은 키 줄이 아주 많아도 금방 끝난다 (솔 3라운드: 짝마다 칸을 다시 펼쳤다)
ManyNotedSeps(n) {
    p := Fx.StandardParts()
    Loop n {
        p.Menus.Push(Fx.GroupSep("9"))
        Swap(p.Menus, p.Menus.Length, MenuRow, "note", "n" . A_Index)
    }
    return p
}

CaseManyNotedSepsAreFast() {
    a := ManyNotedSeps(3000)
    b := ManyNotedSeps(3000)
    b.Menus.RemoveAt(b.Menus.Length - 2999)     ; 9번 누름의 첫 구분선을 지운다
    t0 := A_TickCount
    res := TableDiff.Compare(a, b)
    ms := A_TickCount - t0
    T.Equal(res.Removed.Length, 1)
    T.Equal(res.Changed.Length + res.Added.Length + res.Moved.Length, 0)
    T.True(ms < 5000, "비교에 " . ms . " ms 걸렸습니다")
}
T.Case("★ 메모가 다른 구분선 3천 개를 다시 읽어도 금방 끝난다", "DIFF-06", (*) => CaseManyNotedSepsAreFast())

; 한도를 넘으면: 키 차례가 같으면 자리대로(맞춰 본 것과 같은 읽기), 아니면 수정이 가장 적은 읽기.
;   ★ 앞뒤의 똑같은 줄을 떼고도 한도를 넘는 입력이어야 한다 (솔 4라운드: 전 시험은 1×1 이라 한도를 안 넘었다).
CompareWithLimit(limit, before, after) {
    saved := TableDiff.AlignCellLimit
    TableDiff.AlignCellLimit := limit
    n0 := TableDiff.AlignFallbacks
    try res := TableDiff.Compare(before, after)
    finally TableDiff.AlignCellLimit := saved
    res.Fallbacks := TableDiff.AlignFallbacks - n0
    return res
}

T.Case("★ 한도를 넘어도 키 차례가 같으면 맞춰 본 것과 같은 읽기다", "DIFF-06", (*) => (
    full := TableDiff.Compare(Seq9("S1 A B S2"), Seq9("S2 A B S1")),
    res := CompareWithLimit(1, Seq9("S1 A B S2"), Seq9("S2 A B S1")),
    T.Equal(res.Fallbacks, 1, "한도를 넘지 않았습니다 - 시험이 대체 길을 타지 않습니다"),
    T.Equal(full.Changed.Length, 2),
    T.Equal(full.Moved.Length, 0),
    T.Equal(res.Changed.Length, 2, "★★ 한도를 넘었다고 메모 수정이 사라졌습니다"),
    T.Equal(res.Moved.Length, 0)
))

T.Case("★ 한도를 넘으면 수정이 가장 적은 읽기로 짝짓고 순서를 본다", "DIFF-06", (*) => (
    res := CompareWithLimit(1, Seq9("S1 A S2 B C"), Seq9("A S1 B S2 C")),
    T.Equal(res.Fallbacks, 1),
    T.Equal(res.Added.Length + res.Removed.Length + res.Changed.Length, 0),
    T.ArrayEqual(res.Moved, ["menus"])
))

; 솔 5라운드: 키 차례가 다른 한도 초과에서 "이동 없음" 도 고정한다 (이동이 있는 경우만 보면
;   _OutOfOrder 가 늘 참이어도 통과한다).
T.Case("한도를 넘고 키 차례가 달라도 지우기만 한 것은 이동이 아니다", "DIFF-06", (*) => (
    res := CompareWithLimit(1, Seq9("A S1 B S2 C"), Seq9("S1 B S2")),
    T.Equal(res.Fallbacks, 1),
    T.Equal(res.Removed.Length, 2),
    T.Equal(res.Added.Length + res.Changed.Length, 0),
    T.Equal(res.Moved.Length, 0)
))

; 한도를 넘는 대략 판정은 메뉴만이 아니라 모든 표에 적용된다. 그때도 **빠지는 변화는 없다**
; (같은 꺼진 수신자가 여러 줄인 표에서 두 줄을 지움 - 순서 바뀜은 대략이라 덧붙을 수 있다).
CaseFallbackKeepsChangesInGroups() {
    a := Fx.StandardParts(), b := Fx.StandardParts()
    for tok in ["S", "S", "X", "S", "Q"]
        a.Groups.Push(tok = "S" ? Fx.Rcpt("ZG", "off@corp.example", "", "0") : Fx.Rcpt("ZG", tok . "@corp.example"))
    for tok in ["S", "X", "S"]
        b.Groups.Push(tok = "S" ? Fx.Rcpt("ZG", "off@corp.example", "", "0") : Fx.Rcpt("ZG", tok . "@corp.example"))
    res := CompareWithLimit(1, a, b)
    T.True(res.Fallbacks >= 1, "한도를 넘지 않았습니다")
    T.Equal(res.Removed.Length, 2)
    T.Equal(res.Added.Length + res.Changed.Length, 0)
    exact := TableDiff.Compare(a, b)
    T.Equal(exact.Removed.Length, 2)
    T.Equal(exact.Moved.Length, 0, "한도 안에서는 정확해야 합니다")
}
T.Case("한도를 넘는 대략 판정에서도 수신자 표의 변화가 빠지지 않는다", "DIFF-06", (*) => CaseFallbackKeepsChangesInGroups())

; ★★ 어떻게 읽어도 옮겨졌으면 수정이 가장 적은 읽기 (동점 짝 고르기에 따라 수정 수가 달라지면 안 된다)
T.Case("★★ 옮겨진 경우에는 내용이 같은 줄끼리 짝짓는다", "DIFF-06", (*) => (
    res := TableDiff.Compare(Seq9("S1 S2 S3 A B"), Seq9("S3 S1 A S2 B")),
    T.Equal(res.Changed.Length, 0, "★★ 줄을 옮기기만 했는데 메모가 바뀌었다고 합니다"),
    T.Equal(res.Added.Length + res.Removed.Length, 0),
    T.ArrayEqual(res.Moved, ["menus"])
))

; ★★ 내용 지문은 _FieldDiff 와 같은 기준이어야 한다 - 칸 이름의 대소문자는 영문자만 없앤다
NotedColSep(col) {
    p := Fx.StandardParts()
    p.Menus.Push(Fx.GroupSep("9"))
    Swap(p.Menus, p.Menus.Length, MenuRow, col, "x")
    return p.Menus[p.Menus.Length]
}
CaseNonAsciiColumnSignature() {
    a := Fx.StandardParts(), b := Fx.StandardParts()
    a.Menus.Push(NotedColSep("ä"), NotedColSep("Ä"))
    b.Menus.Push(NotedColSep("Ä"))
    res := TableDiff.Compare(a, b)
    T.Equal(res.Removed.Length, 1)
    T.Equal(res.Changed.Length, 0, "★★ 같은 줄이 남았는데 바뀌었다고 합니다 (ä 와 Ä 를 같은 칸으로 봄)")
    T.Equal(res.Moved.Length, 0)
    ; 영문자 칸 이름은 대소문자가 달라도 같은 칸이다 (_FieldDiff 와 같게)
    c := Fx.StandardParts(), d := Fx.StandardParts()
    c.Menus.Push(NotedColSep("Memo2"), NotedColSep("other"))
    d.Menus.Push(NotedColSep("memo2"))
    res2 := TableDiff.Compare(c, d)
    T.Equal(res2.Removed.Length, 1)
    T.Equal(res2.Changed.Length, 0)
}
T.Case("★★ 내용 비교는 칸 이름의 영문자만 대소문자를 가리지 않는다", "DIFF-06", (*) => CaseNonAsciiColumnSignature())

; ==============================================================================
; 5. 실수로 보이는 것 (검증이 막지 않는 것)
; ==============================================================================

T.Case("★ 전달 줄의 받는 사람이 비면 짚어 준다", "DIFF-07", (*) => (
    p := TwoCopies(),
    idx := At(p.B.Menus, "1", "Request A", "Item A"),
    Swap(p.B.Menus, idx, MenuRow, "to_groups", ""),
    res := TableDiff.Compare(p.A, p.B),
    T.True(res.Flags.Length > 0, "빈 수신자를 짚어 주지 않습니다"),
    T.True(HasLineWith(res, "실수로 보이는 것")),
    T.True(HasLineWith(res, "받는 사람이 비었습니다"))
))

T.Case("이메일 형식이 깨지면 짚어 준다", "DIFF-07", (*) => (
    p := TwoCopies(),
    Swap(p.B.Groups, 1, RecipientEntry, "email", "tl(at)corp.example"),
    res := TableDiff.Compare(p.A, p.B),
    T.True(HasLineWith(res, "이메일 형식이 아닙니다"))
))

T.Case("엑셀이 앞에 붙인 기호를 짚어 준다", "DIFF-07", (*) => (
    ; 엑셀은 수식으로 해석될 셀 앞에 아포스트로피를 남길 수 있다.
    p := TwoCopies(),
    Swap(p.B.Groups, 1, RecipientEntry, "email", "'approver1@corp.example"),
    res := TableDiff.Compare(p.A, p.B),
    T.True(HasLineWith(res, "엑셀이 앞에 기호를 붙인"))
))

T.Case("메일을 만들지 않는 줄에 수신자가 적히면 짚어 준다", "DIFF-07", (*) => (
    a := Fx.StandardParts(),
    b := Fx.StandardParts(),
    a.Menus.Push(Fx.Act("1", "Tools", "Template", "pastesnippet", "", "BODY1")),
    b.Menus.Push(Fx.Act("1", "Tools", "Template", "pastesnippet", "", "BODY1")),
    idx := At(b.Menus, "1", "Tools", "Template"),
    Swap(b.Menus, idx, MenuRow, "to_groups", "EmailTo1"),
    res := TableDiff.Compare(a, b),
    T.True(HasLineWith(res, "메일을 만들지 않는 줄에 받는 사람이")),
    ; 참조 칸에만 적혀도 같다
    Swap(b.Menus, idx, MenuRow, "to_groups", ""),
    T.False(HasLineWith(TableDiff.Compare(a, b), "메일을 만들지 않는 줄에"), "비었는데 짚습니다"),
    Swap(b.Menus, idx, MenuRow, "cc_emails", "a@corp.internal"),
    T.True(HasLineWith(TableDiff.Compare(a, b), "메일을 만들지 않는 줄에"), "★ 참조 칸을 보지 않습니다")
))

T.Case("bodies 폴더를 벗어난 파일 이름을 짚어 준다", "DIFF-07", (*) => (
    p := TwoCopies(),
    Swap(p.B.Bodies, 1, BodyTemplate, "file_name", "..\..\evil.html"),
    res := TableDiff.Compare(p.A, p.B),
    T.True(HasLineWith(res, "밖을 가리키는"))
))

T.Case("누름 횟수가 숫자가 아니면 짚어 준다", "DIFF-07", (*) => (
    p := TwoCopies(),
    idx := At(p.B.Menus, "1", "Request A", "Item A"),
    Swap(p.B.Menus, idx, MenuRow, "seq", "일"),
    res := TableDiff.Compare(p.A, p.B),
    T.True(HasLineWith(res, "숫자가 아닙니다"))
))

T.Case("문제가 없으면 실수 목록을 띄우지 않는다", "DIFF-07", (*) => (
    p := TwoCopies(),
    idx := At(p.B.Menus, "1", "Request A", "Item A"),
    Swap(p.B.Menus, idx, MenuRow, "note", "메모만 바꿈"),
    res := TableDiff.Compare(p.A, p.B),
    T.Equal(res.Flags.Length, 0),
    T.False(HasLineWith(res, "실수로 보이는 것"))
))

; ==============================================================================
; 6. 표시 문구
; ==============================================================================

T.Case("표 이름과 칸 이름을 사람 말로 보여준다", "DIFF-08", (*) => (
    T.Equal(TableDiff.TableLabel("menus"), "메뉴"),
    T.Equal(TableDiff.TableLabel("groups"), "수신자"),
    T.Equal(TableDiff.ColumnLabel("to_groups"), "받는 사람 그룹"),
    T.Equal(TableDiff.ColumnLabel("to_emails"), "받는 사람 주소"),
    T.Equal(TableDiff.ColumnLabel("cc_groups"), "참조 그룹"),
    T.Equal(TableDiff.ColumnLabel("모르는열"), "모르는열", "모르는 이름은 그대로 보여준다")
))

T.Case("요약에 표별로 몇 개가 바뀌었는지 나온다", "DIFF-08", (*) => (
    p := TwoCopies(),
    p.B.Menus.Push(Fx.Item("1", "Request A", "Item Z", "EmailTo1")),
    p.B.Groups.RemoveAt(p.B.Groups.Length),
    res := TableDiff.Compare(p.A, p.B),
    T.Contains(res.Summary, "메뉴"),
    T.Contains(res.Summary, "수신자"),
    T.Contains(res.Summary, "추가 1"),
    T.Contains(res.Summary, "삭제 1")
))

; ==============================================================================
; 8. 계층 규칙
; ==============================================================================

CaseLayerRules() {
    for rel in ["\..\src\domain\TableDiff.ahk"] {
        src := FileRead(A_ScriptDir . rel, "UTF-8")
        T.False(RegExMatch(src, "im)^\s*#Include") > 0, "L1 에 #Include 가 있습니다: " . rel)
        T.False(RegExMatch(src, "im)^\s*global\s") > 0, "전역 변수가 있습니다: " . rel)
        T.False(RegExMatch(src, "i)(^|[^.\w])MsgBox\b") > 0, "L1 에 GUI 호출이 있습니다: " . rel)
        T.False(RegExMatch(src, "i)(^|[^.\w])FileRead\s*\(") > 0, "L1 이 파일을 읽습니다: " . rel)
        T.False(RegExMatch(src, "i)(^|[^.\w])Send(Input|Play|Event|Text)?\s*[\(`"]") > 0,
            "L1 이 키를 보냅니다: " . rel)
    }
}
T.Case("TableDiff 는 순수 도메인이다", "DIFF-09", CaseLayerRules)

; 언어를 주면 그 언어로 말한다 (안 주면 위의 시험들처럼 한국어)
T.Case("언어를 주면 요약 · 줄이 그 언어로 나온다", "DIFF-10", (*) => (
    p := TwoCopies(),
    p.B.Groups.RemoveAt(p.B.Groups.Length),
    res := TableDiff.Compare(p.A, p.B, Lang("en")),
    T.Contains(res.Summary, "Recipients"),
    T.False(RegExMatch(res.Summary, "[\x{AC00}-\x{D7A3}]") > 0, "영어 요약에 한글이 남았습니다: " . res.Summary),
    T.Contains(res.Lines[1], "[Rows that will be removed]")
))

; ------------------------------------------------------------------------------
; 같은 키가 여러 번 나올 때 붙이는 "몇 번째" 가 진짜 키와 겹치지 않는다
; ------------------------------------------------------------------------------
CaseDuplicateKeySuffixDoesNotCollideGroups() {
    mk := (name) => [Fx.Rcpt("Review", "a@corp.example", "off", "0")
        , Fx.Rcpt("Review", "a@corp.example", name, "1")
        , Fx.Rcpt("Review", "a@corp.example #2", "real")]
    a := Fx.StandardParts()
    b := Fx.StandardParts()
    a.Groups := mk("before")
    b.Groups := mk("after")
    res := TableDiff.Compare(a, b)
    T.True(res.HasChanges, "★ 키가 겹쳐 진짜 변경이 사라졌습니다")
    T.Equal(res.Changed.Length, 1, "바뀐 행은 하나입니다")
    T.False(InStr(res.Summary . "`n" . T.Join(res.Lines, "`n"), Chr(31)) > 0, "화면 글에 내부 키가 나왔습니다")
    same := TableDiff.Compare(a, a)
    T.False(same.HasChanges, "같은 표인데 변경이 있다고 합니다")
}
T.Case("★ 수신자: 중복 키의 순번이 진짜 키와 겹쳐 변경을 지우지 않는다", "DIFF-01", CaseDuplicateKeySuffixDoesNotCollideGroups)

CaseDuplicateKeySuffixDoesNotCollideMenus() {
    mk := (to) => [Fx.Item("1", "Request A", "Review", "EmailTo1")
        , Fx.Item("1", "Request A", "Review", to)
        , Fx.Item("1", "Request A", "Review #2", "EmailTo1")]
    a := Fx.StandardParts()
    b := Fx.StandardParts()
    a.Menus := mk("EmailTo1")
    b.Menus := mk("EmailTo2")
    res := TableDiff.Compare(a, b)
    T.True(res.HasChanges, "★ 키가 겹쳐 진짜 변경이 사라졌습니다")
    T.Equal(res.Changed.Length, 1)
    T.False(InStr(res.Summary . "`n" . T.Join(res.Lines, "`n"), Chr(31)) > 0, "화면 글에 내부 키가 나왔습니다")
    T.False(TableDiff.Compare(a, a).HasChanges)
}
T.Case("★ 메뉴: 중복 키의 순번이 진짜 키와 겹쳐 변경을 지우지 않는다", "DIFF-01", CaseDuplicateKeySuffixDoesNotCollideMenus)

; ------------------------------------------------------------------------------
; 받는 사람 변화 (1.5.1, RecipientDiff) - 칸 글자가 아니라 **실제로 누구에게 가는지** 를 비교한다
; ------------------------------------------------------------------------------

RdHas(list, needle) {
    for e in list {
        if InStr(e.Label, needle)
            return true
    }
    return false
}

T.Case("받는 사람 변화: 같으면 아무 줄도 없다", "DIFF-RD", (*) => (
    two := TwoCopies(),
    rd := TableDiff.RecipientDiff(two.A, two.B),
    T.Equal(rd.Lines.Length, 0, "바뀐 것이 없는데 받는 사람 변화 줄이 나왔습니다"),
    T.Equal(rd.NowSends.Length + rd.Changed.Length + rd.Blocked.Length + rd.Gone.Length, 0)
))

CaseRecipientDiffCategories() {
    two := TwoCopies()
    b := two.B
    ; 1) 그룹 표만 바꿔도 받는 사람이 바뀐다 (칸 글자는 그대로) - Team_A 에 한 명 더
    b.Groups.Push(Fx.Rcpt("Team_A", "new.member@corp.example", "New"))
    ; 2) 주소 필요 그룹을 써서 전달이 막힌다
    i := At(b.Menus, "1", "Request B", "Item C")
    Swap(b.Menus, i, MenuRow, "cc_groups", "Common_1;grpLater")
    ; 3) 새 줄 - 받는 사람 주소만 있는 줄도 전달된다
    b.Menus.Push(Fx.Item("1", "Request C", "Item N", "", "", "", "1", "direct@corp.example"))
    ; 4) 줄 삭제
    j := At(b.Menus, "3", "Request A", "Item B")
    b.Menus.RemoveAt(j)

    rd := TableDiff.RecipientDiff(two.A, b, Lang("ko"))
    T.True(RdHas(rd.Changed, "Item A"), "★ 그룹 표만 바뀐 받는 사람 변화를 놓칩니다")
    T.True(RdHas(rd.Blocked, "Request B > Item C") || RdHas(rd.Blocked, "Item C"), "★ 주소 필요 그룹으로 막히는 줄을 놓칩니다")
    T.True(RdHas(rd.NowSends, "Item N"), "새로 전달되는 줄을 놓칩니다")
    T.True(RdHas(rd.Gone, "Item B"), "더 이상 전달하지 않는 줄을 놓칩니다")
    all := ""
    for line in rd.Lines
        all .= line . "`n"
    T.Contains(all, "+ new.member@corp.example", "새로 받는 사람을 + 로 보여야 합니다")
    T.Contains(all, "grpLater", "무엇이 막는지 보여야 합니다")
    T.Contains(all, "direct@corp.example")
    ; Compare 요약에도 들어간다
    res := TableDiff.Compare(two.A, b, Lang("ko"))
    T.True(HasLineWith(res, "받는 사람이 달라지는 메뉴"), "표 비교 결과에 받는 사람 변화가 빠졌습니다")
}
T.Case("★ 받는 사람 변화: 바뀜 · 막힘 · 새로 전달 · 사라짐", "DIFF-RD", CaseRecipientDiffCategories)

CaseRecipientDiffCaseAndOrderOnly() {
    two := TwoCopies()
    i := At(two.B.Menus, "1", "Request A", "Item A")
    Swap(two.B.Menus, i, MenuRow, "cc_groups", "team_a;COMMON_1")       ; 순서 · 대소문자만 다름
    rd := TableDiff.RecipientDiff(two.A, two.B)
    T.Equal(rd.Changed.Length, 0, "★ 순서 · 대소문자만 다른데 받는 사람이 바뀐다고 합니다")
}
T.Case("받는 사람 변화: 순서 · 대소문자만 다르면 바뀌지 않았다", "DIFF-RD", CaseRecipientDiffCaseAndOrderOnly)

; ★ 승인하기 전에 누구에게 가는지 모두 보여야 한다 - 줄이면 11번째부터는 확인 없이 승인된다 (2묶음 솔 1라운드)
CaseRecipientDiffShowsEveryone() {
    two := TwoCopies()
    for n in [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12]
        two.B.Groups.Push(Fx.Rcpt("Team_A", "p" . n . "@corp.example"))
    rd := TableDiff.RecipientDiff(two.A, two.B, Lang("ko"))
    all := ""
    for line in rd.Lines
        all .= line . "`n"
    T.Contains(all, "p11@corp.example", "★ 11번째 사람이 확인 창에 보이지 않습니다")
    T.Contains(all, "p12@corp.example")
}
T.Case("★ 받는 사람 변화: 사람을 줄이지 않고 모두 보인다", "DIFF-RD", CaseRecipientDiffShowsEveryone)

; ★ 팝업(Windows 메뉴)은 Ä · ä 를 한 항목으로 합친다. 받는 사람 변화도 같은 규칙(Catalog.MenuNameSense)으로
;   줄을 짝짓는다 - 대소문자만 바꾼 2단 이름은 같은 메뉴이고, 받는 사람이 바뀌면 "바뀜" 이다.
CaseRecipientDiffPairsLikeThePopup() {
    grp := [Fx.Rcpt("G1", "a@corp.example"), Fx.Rcpt("G2", "b@corp.example")]
    lv := [Fx.Level("1", "L")]
    a := { Levels: lv, Menus: [Fx.Item("1", "M", "Ä", "G1")], Groups: grp, Bodies: [] }
    b := { Levels: lv, Menus: [Fx.Item("1", "m", "ä", "G2")], Groups: grp, Bodies: [] }
    rd := TableDiff.RecipientDiff(a, b)
    T.Equal(rd.Changed.Length, 1, "★ 팝업에서 같은 메뉴인데 사라짐 + 새로 생김으로 봅니다")
    T.Equal(rd.Gone.Length + rd.NowSends.Length, 0)
}
T.Case("★ 받는 사람 변화: 팝업과 같은 규칙으로 줄을 짝짓는다 (Ä · ä)", "DIFF-RD", CaseRecipientDiffPairsLikeThePopup)

; ★ 막힌 채인 줄도 받는 사람이 바뀌면 보인다. 없는 본문을 고쳐 전달이 풀리면 "이제 전달됩니다".
CaseRecipientDiffBlockedPeopleAndBody() {
    grp := [Fx.Rcpt("G1", "a@corp.example"), Fx.Rcpt("G1", "x@corp.example")]
    grpB := [Fx.Rcpt("G1", "a@corp.example")]
    lv := [Fx.Level("1", "L")]
    a := { Levels: lv, Menus: [Fx.Item("1", "M", "P", "G1", "grpLater"), Fx.Item("1", "M", "B", "G1", "", "B99")], Groups: grp, Bodies: [] }
    b := { Levels: lv, Menus: [Fx.Item("1", "M", "P", "G1", "grpLater"), Fx.Item("1", "M", "B", "G1", "", "NONE")], Groups: grpB, Bodies: [] }
    rd := TableDiff.RecipientDiff(a, b, Lang("ko"))
    T.True(RdHas(rd.Changed, "P"), "★ 막힌 채인 줄의 받는 사람 변화(x 가 빠짐)를 놓칩니다")
    T.True(RdHas(rd.NowSends, "B"), "★ 없는 본문을 고쳐 전달이 풀린 줄을 놓칩니다")
    all := ""
    for line in rd.Lines
        all .= line . "`n"
    T.Contains(all, "- x@corp.example")
    T.Contains(all, "아직 막혀 있음")
    rd2 := TableDiff.RecipientDiff(b, a, Lang("ko"))
    T.True(RdHas(rd2.Blocked, "B"), "없는 본문으로 막히는 줄을 놓칩니다")
    all2 := ""
    for line in rd2.Lines
        all2 .= line . "`n"
    T.Contains(all2, "없는 본문 B99")
}
T.Case("★ 받는 사람 변화: 막힌 채 받는 사람이 바뀐 줄 · 없는 본문", "DIFF-RD", CaseRecipientDiffBlockedPeopleAndBody)

; 이미 막혀 있던 줄: 막는 이유가 바뀌면 보이고, 지워지면 막혀 있었다고 말한다
CaseRecipientDiffBlockedRows() {
    grp := [Fx.Rcpt("G1", "a@corp.example")]
    lv := [Fx.Level("1", "L")]
    a := { Levels: lv, Menus: [Fx.Item("1", "M", "X", "G1", "grpOld"), Fx.Item("1", "M", "Y", "G1", "grpOld")], Groups: grp, Bodies: [] }
    b := { Levels: lv, Menus: [Fx.Item("1", "M", "X", "G1", "grpNew")], Groups: grp, Bodies: [] }
    rd := TableDiff.RecipientDiff(a, b, Lang("ko"))
    T.True(RdHas(rd.Changed, "X"), "★ 막는 이유가 바뀐 줄을 보이지 않습니다")
    T.True(RdHas(rd.Gone, "Y"))
    all := ""
    for line in rd.Lines
        all .= line . "`n"
    T.Contains(all, "grpNew")
    T.Contains(all, "이미 막혀 있던 메뉴", "★ 지운 줄이 실제로 전달되던 것처럼 보입니다")
}
T.Case("★ 받는 사람 변화: 막혀 있던 줄의 이유 변화 · 삭제", "DIFF-RD", CaseRecipientDiffBlockedRows)

T.Case("받는 사람 변화: 계산이 터지면 그렇게 말한다", "DIFF-RD", (*) => (
    rd := TableDiff.RecipientDiff({ Menus: "not an array", Levels: [], Groups: [], Bodies: [] }, { Menus: [ThrowOnRead()] }, Lang("ko")),
    T.True(rd.Lines.Length >= 1 && InStr(rd.Lines[1], "계산하지 못했습니다") > 0, "계산 실패를 숨겼습니다")
))
class ThrowOnRead {
    __Get(name, params) {
        throw Error("boom")
    }
}

; ---- 2묶음 솔 3라운드 ----
JoinLines(rd) {
    all := ""
    for line in rd.Lines
        all .= line . "`n"
    return all
}

; ★ 지금 설정에 팝업이 합치는 두 줄이 있으면 뒤의 것이 실행된다. 그 줄을 지우면 받는 사람이 바뀐다.
CaseRecipientDiffUsesTheRowThePopupRuns() {
    lv := [Fx.Level("1", "L")]
    grp := [Fx.Rcpt("G1", "first@corp.example"), Fx.Rcpt("G2", "last@corp.example")]
    a := { Levels: lv, Menus: [Fx.Item("1", "M", "Ä", "G1"), Fx.Item("1", "M", "ä", "G2")], Groups: grp, Bodies: [] }
    b := { Levels: lv, Menus: [Fx.Item("1", "M", "Ä", "G1")], Groups: grp, Bodies: [] }
    rd := TableDiff.RecipientDiff(a, b, Lang("ko"))
    T.Equal(rd.Changed.Length, 1, "★ 실제로 받던 사람(뒤 줄)이 바뀌는데 변화 없음이라고 합니다")
    T.Contains(JoinLines(rd), "+ first@corp.example")
    T.Contains(JoinLines(rd), "- last@corp.example")
    ; 뒤의 것이 전달이 아니면 그 자리는 전달하지 않던 것이다
    a2 := { Levels: lv, Menus: [Fx.Item("1", "M", "Ä", "G1"), Fx.Act("1", "M", "ä", "openurl", "https://x.example")], Groups: grp, Bodies: [] }
    T.Equal(TableDiff.RecipientDiff(a2, b).NowSends.Length, 1, "★ URL 열기로 덮였던 메뉴가 이제 전달되는 것을 놓칩니다")
}
T.Case("★ 받는 사람 변화: 팝업이 실제로 실행하는 줄을 본다", "DIFF-RD", CaseRecipientDiffUsesTheRowThePopupRuns)

; ★ 새로 막힌 줄은 지금까지 누가 받았는지 보인다
CaseRecipientDiffBlockedShowsWhoStops() {
    lv := [Fx.Level("1", "L")]
    menus := [Fx.Item("1", "M", "X", "G1", "G2")]
    on := [Fx.Rcpt("G1", "boss@corp.example"), Fx.Rcpt("G2", "team@corp.example")]
    off := [Fx.Rcpt("G1", "boss@corp.example", "", "0"), Fx.Rcpt("G2", "team@corp.example")]
    rd := TableDiff.RecipientDiff({ Levels: lv, Menus: menus, Groups: on, Bodies: [] }
        , { Levels: lv, Menus: menus, Groups: off, Bodies: [] }, Lang("ko"))
    T.Equal(rd.Blocked.Length, 1)
    T.Contains(JoinLines(rd), "지금까지 받던 사람: boss@corp.example", "★ 더 이상 받지 못하는 사람이 보이지 않습니다")
    T.Contains(JoinLines(rd), "지금까지 참조: team@corp.example")
    T.Contains(JoinLines(rd), "막힘이 풀리면 받는 사람: (없음)", "주소를 끈 사람은 풀려도 받지 않습니다 - 그것을 말해야 합니다")
    T.False(InStr(JoinLines(rd), "막힘이 풀리면 참조") > 0, "그대로인 참조를 되풀이합니다")

    ; ★ 막히면서 받는 사람도 바뀌면, 풀리는 순간 갈 새 사람도 보인다
    a := { Levels: lv, Menus: [Fx.Item("1", "M", "X", "", "G2", "", "1", "alice@corp.example")], Groups: on, Bodies: [] }
    b := { Levels: lv, Menus: [Fx.Item("1", "M", "X", "", "G9", "", "1", "bob@corp.example", "eve@corp.example")], Groups: on, Bodies: [] }
    text := JoinLines(TableDiff.RecipientDiff(a, b, Lang("ko")))
    T.Contains(text, "지금까지 받던 사람: alice@corp.example")
    T.Contains(text, "막힘이 풀리면 받는 사람: bob@corp.example", "★ 새로 받을 사람이 승인 창에 없습니다")
    T.Contains(text, "막힘이 풀리면 참조: eve@corp.example")
    ; 새로 생긴 막힌 줄도 누구에게 갈 것인지 보인다
    none := { Levels: lv, Menus: [], Groups: on, Bodies: [] }
    T.Contains(JoinLines(TableDiff.RecipientDiff(none, b, Lang("ko"))), "막힘이 풀리면 받는 사람: bob@corp.example")
}
T.Case("★ 받는 사람 변화: 새로 막힌 줄은 받던 사람을 보인다", "DIFF-RD", CaseRecipientDiffBlockedShowsWhoStops)

; 막는 이유는 종류까지 비교한다 - 글자가 같아도 "없는 본문 B99" 와 그런 이름의 그룹은 다르다
CaseRecipientDiffReasonKind() {
    lv := [Fx.Level("1", "L")]
    grp := [Fx.Rcpt("G1", "a@corp.example")]
    a := { Levels: lv, Menus: [Fx.Item("1", "M", "X", "G1", "", "B99")], Groups: grp, Bodies: [] }
    b := { Levels: lv, Menus: [Fx.Item("1", "M", "X", "G1", "없는 본문 B99")], Groups: grp, Bodies: [] }
    T.Equal(TableDiff.RecipientDiff(a, b, Lang("ko")).Changed.Length, 1, "★ 막는 이유가 바뀌었는데 글자가 같다고 놓칩니다")
}
T.Case("받는 사람 변화: 막는 이유는 종류까지 비교한다", "DIFF-RD", CaseRecipientDiffReasonKind)

; ★ 표 차이와 받는 사람 변화가 같은 줄을 같은 짝으로 본다: 철자만 바꾼 이름은 삭제 + 추가가 아니라 칸 변경
CaseTableDiffPairsLikeThePopup() {
    lv := [Fx.Level("1", "L")]
    grp := [Fx.Rcpt("G1", "a@corp.example"), Fx.Rcpt("G2", "b@corp.example")]
    a := { Levels: lv, Menus: [Fx.Item("1", "M", "Straße", "G1")], Groups: grp, Bodies: [] }
    b := { Levels: lv, Menus: [Fx.Item("1", "M", "STRASSE", "G2")], Groups: grp, Bodies: [] }
    res := TableDiff.Compare(a, b, Lang("ko"))
    T.Equal(res.Added.Length + res.Removed.Length, 0, "★ 같은 메뉴를 삭제 + 추가로 보입니다")
    T.Equal(res.Recipients.Changed.Length, 1)
    all := ""
    for line in res.Lines
        all .= line . "`n"
    T.Contains(all, "STRASSE", "철자 변경이 칸 변경으로 보여야 합니다")
    T.Contains(all, "Straße")
}
T.Case("★ 표 차이도 팝업과 같은 규칙으로 줄을 짝짓는다", "DIFF-01", CaseTableDiffPairsLikeThePopup)

; ★ 지금 HTML 파일이 없는 본문을 쓰는 줄은 지금 전달이 안 된다 - 파일이 생기면 "이제 전달됩니다"
CaseRecipientDiffKnowsMissingBodyFile() {
    p := { Levels: [Fx.Level("1", "L")], Menus: [Fx.Item("1", "M", "X", "G1", "", "B1"), Fx.Item("1", "M", "Y", "G1", "", "B2")]
        , Groups: [Fx.Rcpt("G1", "a@corp.example")], Bodies: [Fx.Body("B1", "x", "b1.html"), Fx.Body("B2", "y", "b2.html")] }
    T.Equal(TableDiff.RecipientDiff(p, p).Lines.Length, 0)
    rd := TableDiff.RecipientDiff(p, p, Lang("ko"), [{ BodyId: "b1", FileName: "b1.html" }])
    T.Equal(rd.NowSends.Length, 1, "★ 본문 파일이 생겨 다시 전달되는 메뉴를 놓칩니다")
    T.Contains(JoinLines(rd), "M > X")
    T.Contains(JoinLines(rd), "a@corp.example")
    T.Equal(TableDiff.Compare(p, p, Lang("ko"), [{ BodyId: "B1" }]).Recipients.NowSends.Length, 1, "Compare 가 넘겨주지 않습니다")
    ; 뒤에서 읽을 수 없는 파일이면 "이제 전달됩니다" 가 아니다
    none := { Levels: p.Levels, Menus: [], Groups: p.Groups, Bodies: p.Bodies }
    rd := TableDiff.RecipientDiff(none, p, Lang("ko"), "", [{ BodyId: "B1", Unreadable: true }])
    T.Equal(rd.NowSends.Length, 1)
    T.Equal(rd.Blocked.Length, 1, "★ 읽을 수 없는 본문을 쓰는 메뉴를 전달된다고 합니다")
    T.Contains(JoinLines(rd), "본문 파일을 읽을 수 없음 B1")
    ; body_id = NONE 은 파일이 필요 없다 (bodies 에 NONE 줄이 남아 있어도)
    n := { Levels: p.Levels, Menus: [Fx.Item("1", "M", "X", "G1", "", "NONE")], Groups: p.Groups, Bodies: [] }
    T.Equal(TableDiff.RecipientDiff(n, n, Lang("ko"), [{ BodyId: "NONE" }]).NowSends.Length, 0, "★ 본문이 없는 메뉴에 파일이 필요하다고 봅니다")
}
T.Case("★ 받는 사람 변화: 지금 본문 파일이 없는 줄은 막혀 있던 줄이다", "DIFF-RD", CaseRecipientDiffKnowsMissingBodyFile)

; ---- 2묶음 솔 5라운드 ----
; ★ 꺼진 누름 횟수의 메뉴는 열 수 없다 - 횟수만 다시 켜도 누구에게 가게 되는지 보인다
CaseRecipientDiffFollowsTheLevelSwitch() {
    menus := [Fx.Item("1", "M", "X", "G1"), Fx.Item("2", "N", "Y", "G1")]
    grp := [Fx.Rcpt("G1", "a@corp.example")]
    off := { Levels: [Fx.Level("1", "A"), Fx.Level("2", "B", "0")], Menus: menus, Groups: grp, Bodies: [] }
    on := { Levels: [Fx.Level("1", "A"), Fx.Level("2", "B")], Menus: menus, Groups: grp, Bodies: [] }
    rd := TableDiff.RecipientDiff(off, on, Lang("ko"))
    T.Equal(rd.NowSends.Length, 1, "★ 다시 켠 누름 횟수의 메뉴를 놓칩니다")
    T.Contains(JoinLines(rd), "N > Y")
    T.Equal(TableDiff.RecipientDiff(on, off, Lang("ko")).Gone.Length, 1, "끈 누름 횟수의 메뉴는 더 이상 전달하지 않습니다")
}
T.Case("★ 받는 사람 변화: 누름 횟수를 켜고 끄는 것도 본다", "DIFF-RD", CaseRecipientDiffFollowsTheLevelSwitch)

; ★ 주소 없는 그룹이 받는 사람 ↔ 참조로 옮겨 가면 보인다. 아는 주소만으로 적은 것은 그렇다고 말한다.
CaseRecipientDiffPendingKnowsItsSide() {
    lv := [Fx.Level("1", "L")]
    grp := [Fx.Rcpt("G1", "a@corp.example")]
    a := { Levels: lv, Menus: [Fx.Item("1", "M", "X", "G1;Finance")], Groups: grp, Bodies: [] }
    b := { Levels: lv, Menus: [Fx.Item("1", "M", "X", "G1", "Finance")], Groups: grp, Bodies: [] }
    rd := TableDiff.RecipientDiff(a, b, Lang("ko"))
    T.Equal(rd.Changed.Length, 1, "★ 주소 없는 그룹이 받는 사람에서 참조로 옮겨 간 것을 놓칩니다")
    T.Contains(JoinLines(rd), "Finance (받는 사람) → Finance (참조)")
    c := { Levels: lv, Menus: [Fx.Item("1", "M", "X", "G1;Finance", "", "", "1", "", "audit@corp.example")], Groups: grp, Bodies: [] }
    ok := { Levels: lv, Menus: [Fx.Item("1", "M", "X", "G1")], Groups: grp, Bodies: [] }
    text := JoinLines(TableDiff.RecipientDiff(ok, c, Lang("ko")))
    T.Contains(text, "막힘이 풀리면 참조: audit@corp.example")
    T.Contains(text, "지금 정해진 주소 기준", "★ 그룹 주소에 따라 달라질 수 있다는 말이 없습니다")
    ; 받는 사람에 이미 있는 주소 없는 그룹을 참조에 또 적어도 갈 사람은 같다 (To 우선)
    both := { Levels: lv, Menus: [Fx.Item("1", "M", "X", "G1;Finance", "finance")], Groups: grp, Bodies: [] }
    T.Equal(TableDiff.RecipientDiff(a, both, Lang("ko")).Lines.Length, 0, "★ 갈 사람이 같은데 바뀐다고 합니다")
}
T.Case("★ 받는 사람 변화: 주소 없는 그룹은 받는 사람 · 참조를 가린다", "DIFF-RD", CaseRecipientDiffPendingKnowsItsSide)

; 보이지 않는 글자만 다른 주소는 확인 창에서 구별되어야 한다 (쓰던 주소를 바로잡는 경우 · 백업 되돌리기)
CaseHiddenCharIsVisibleInDiff() {
    g(addr) => { Levels: [Fx.Level("1", "L")], Menus: [Fx.Item("1", "G", "I", "grpA")], Groups: [Fx.Rcpt("grpA", addr)], Bodies: [] }
    text := ""
    for l in TableDiff.Compare(g("anna@corp.internal" . Chr(0x200B)), g("anna@corp.internal")).Lines
        text .= l . "`n"
    T.Contains(text, "- anna@corp.internal[U+200B]", "★ 받는 사람의 + 와 - 가 똑같이 보입니다: " . text)
    T.False(InStr(text, Chr(0x200B)), "★ 보이지 않는 글자가 그대로 나옵니다")
    ; 보이지 않는 글자가 **다른 글자로** 바뀐 것도 + 와 - 가 달라 보인다 (백업 되돌리기, 2묶음 솔 26라운드)
    text := ""
    for l in TableDiff.Compare(g("kim@corp.internal" . Chr(0x200B)), g("kim@corp.internal" . Chr(0x200C))).Lines
        text .= l . "`n"
    T.Contains(text, "kim@corp.internal[U+200B]", "★ 서로 다른 보이지 않는 글자가 똑같이 보입니다: " . text)
    T.Contains(text, "kim@corp.internal[U+200C]", "★ 서로 다른 보이지 않는 글자가 똑같이 보입니다: " . text)
}
T.Case("★ 받는 사람 변화: 보이지 않는 글자를 표시한다", "DIFF-RD", CaseHiddenCharIsVisibleInDiff)

; 확인 창은 "실수로 보이는 것" 목록을 따로 한 번 더 보인다 - 그 글도 줄바꿈 · 보이지 않는 글자를 표시해야 한다
CaseFlagsShowHiddenChars() {
    before := { Levels: [Fx.Level("1", "L")], Menus: [], Groups: [], Bodies: [] }
    after := { Levels: [Fx.Level("1", "L")], Menus: [Fx.Item("1", "G", "두`n줄", "")], Groups: [], Bodies: [] }
    d := TableDiff.Compare(before, after)
    T.True(d.Flags.Length > 0, "시험의 전제: 받는 사람이 빈 전달 줄을 짚습니다")
    T.Contains(d.Flags[1], "두" . Chr(0x23CE) . "줄", "★ 줄바꿈이 그대로 나옵니다")
}
T.Case("실수로 보이는 것 목록도 줄바꿈을 표시한다", "DIFF-RD", CaseFlagsShowHiddenChars)

; 설정 오류로 전달 기능이 꺼져 있었다면, 받는 사람이 그대로인 메뉴도 "이제 전달되는 메뉴" 다
CaseStoppedEngineShowsEveryMenuThatResumes() {
    p := { Levels: [Fx.Level("1", "L")], Menus: [Fx.Item("1", "G", "I", "grpA"), Fx.Item("1", "G", "J", "grpLater")]
        , Groups: [Fx.Rcpt("grpA", "a1@corp.internal")], Bodies: [] }
    T.Equal(TableDiff.RecipientDiff(p, p).Lines.Length, 0, "돌고 있었으면 달라지는 것이 없습니다")
    rd := TableDiff.RecipientDiff(p, p, "", "", "", true)
    T.Equal(rd.NowSends.Length, 1, "★ 꺼져 있던 전달이 다시 시작되는 것을 말하지 않습니다")
    text := ""
    for l in rd.Lines
        text .= l . "`n"
    T.Contains(text, "a1@corp.internal", "누구에게 가는지 보여야 합니다")
    T.Contains(text, "전달 기능이 꺼져 있어")
    T.False(InStr(text, "G > J"), "여전히 전달되지 않는 메뉴는 달라진 것이 아닙니다")
    gone := TableDiff.RecipientDiff(p, { Levels: p.Levels, Menus: [], Groups: p.Groups, Bodies: [] }, "", "", "", true)
    T.Contains(gone.Lines[gone.Lines.Length - 1] . gone.Lines[gone.Lines.Length - 4], "꺼져 있음", "지금까지 전달되던 것처럼 말합니다")
}
T.Case("★ 받는 사람 변화: 전달 기능이 꺼져 있었으면 다시 전달되는 메뉴를 모두 보인다", "DIFF-RD", CaseStoppedEngineShowsEveryMenuThatResumes)

; 주소 없는 그룹이 들어와 막힐 때, 받던 사람이 남는지 빠지는지가 글에 보여야 한다
CaseBlockedRowTellsWhetherOldPeopleStay() {
    p(toG, toE) => { Levels: [Fx.Level("1", "L")], Menus: [Fx.Item("1", "G", "I", toG, "", "", "1", toE)], Groups: [], Bodies: [] }
    textOf(after) {
        out := ""
        for l in TableDiff.RecipientDiff(p("", "alice@corp.internal"), after).Lines
            out .= l . "`n"
        return out
    }
    stays := textOf(p("FutureTeam", "alice@corp.internal"))
    leaves := textOf(p("FutureTeam", ""))
    T.True(stays != leaves, "★ 받던 사람이 남는 것과 빠지는 것이 똑같이 보입니다")
    T.Contains(leaves, "막힘이 풀리면 받는 사람: (없음)", "★ 정해진 사람이 없어진 것을 말하지 않습니다: " . leaves)
    T.False(InStr(stays, "막힘이 풀리면 받는 사람"), "그대로인 사람을 되풀이합니다")
}
T.Case("★ 받는 사람 변화: 막히면서 받던 사람이 빠지면 말한다", "DIFF-RD", CaseBlockedRowTellsWhetherOldPeopleStay)

CaseExcelPrefixInAddressCellsIsFlagged() {
    p(toE, ccE) => { Levels: [Fx.Level("1", "L")], Menus: [Fx.Item("1", "G", "I", "", "", "", "1", toE, ccE)], Groups: [], Bodies: [] }
    d := TableDiff.Compare(p("a@corp.internal", ""), p("a@corp.internal;'b@corp.internal", "=c@corp.internal"))
    text := ""
    for f in d.Flags
        text .= f . "`n"
    T.Contains(text, "'b@corp.internal", "★ 받는 사람 주소 칸의 앞 기호를 짚지 않습니다")
    T.Contains(text, "=c@corp.internal", "★ 참조 주소 칸의 앞 기호를 짚지 않습니다")
}
T.Case("★ 주소 칸에 엑셀이 붙인 기호도 짚는다", "DIFF-RD", CaseExcelPrefixInAddressCellsIsFlagged)

; ★ 받는 사람 비교가 실패한 줄도 보이지 않는 글자를 표시한다 - 표시를 한 번만 걸도록 옮긴 뒤 빠졌던 자리 (2묶음 네온 28라운드)
CaseRecipientDiffFailureShowsHidden() {
    g(on) => { Levels: [Fx.Level("1", "L")], Menus: [Fx.Item("1", "G", "I", "grpA")], Groups: [Fx.Rcpt("grpA", "anna@corp.internal")], Bodies: [] }
    after := g(1)
    after.Menus[1].Enabled := "ba" . Chr(0x200B) . "nana"
    rd := TableDiff.RecipientDiff(g(1), after, Lang("ko"))
    text := ""
    for l in rd.Lines
        text .= l . "`n"
    T.True(InStr(text, "[U+200B]") > 0, "시험 준비: 실패 글에 그 값이 나와야 합니다: " . text)
    T.False(InStr(text, Chr(0x200B)), "★ 실패 글에 보이지 않는 글자가 그대로 나옵니다")
    T.False(InStr(text, "[U+005B]U+200B]"), "★ 표시를 두 번 걸었습니다")
}
T.Case("★ 받는 사람 비교가 실패한 글도 보이지 않는 글자를 표시한다", "DIFF-RD", CaseRecipientDiffFailureShowsHidden)

; ------------------------------------------------------------------------------
; 처음 전달할 수 있게 된 메뉴 (FirstSendable, docs/design/menu-editor.md §3.11 D20)
; ------------------------------------------------------------------------------
FsParts(levels, menus, bodies := "") {
    return { Levels: levels, Menus: menus, Bodies: IsObject(bodies) ? bodies : [], Groups: [Fx.Rcpt("G", "g@corp.example")] }
}

CaseFirstSendable() {
    one := [Fx.Level("1", "L1")]
    none := FsParts(one, [Fx.Item("1", "M", "a", "Later")])
    some := FsParts(one, [Fx.Item("1", "M", "a", "Later"), Fx.Item("1", "M", "b", "G"), Fx.Item("1", "M", "c", "G")])
    hit := TableDiff.FirstSendable(none, some)
    T.True(IsObject(hit))
    T.Equal(hit.L2, "b", "전달할 수 있는 줄 가운데 맨 위")
    T.Equal(hit.Presses, 1)
    T.False(IsObject(TableDiff.FirstSendable(some, some)), "이미 전달되던 설정")
    T.False(IsObject(TableDiff.FirstSendable(some, none)), "전달되지 않게 된 설정")
    T.False(IsObject(TableDiff.FirstSendable(none, none)))
    T.True(IsObject(TableDiff.FirstSendable(some, some, "", "", "", true)), "★ 기능이 꺼져 있었으면 앞은 0줄입니다")
    T.False(IsObject(TableDiff.FirstSendable(none, none, "", "", "", true)))
}
T.Case("★ 전달되는 줄이 0에서 1 이상이 된 때만 짚는다", "DIFF-FS", CaseFirstSendable)

CaseFirstSendablePresses() {
    none := FsParts([Fx.Level("1", "L1")], [])
    after := FsParts([Fx.Level("3", "L3"), Fx.Level("1", "L1", "0"), Fx.Level("2", "L2")]
        , [Fx.Item("3", "M", "third", "G"), Fx.Item("1", "M", "off", "G"), Fx.Item("2", "M", "second", "G")])
    hit := TableDiff.FirstSendable(none, after)
    T.Equal(hit.L2, "second", "누름 횟수가 적은 것부터 봅니다")
    T.Equal(hit.Presses, 1, "★ 1번이 꺼졌으면 2번 누름은 Z 한 번입니다")
    after.Menus.Pop()
    T.Equal(TableDiff.FirstSendable(none, after).Presses, 2)
    ; 팝업에 나오는 철자로 알린다
    after.Menus.InsertAt(1, Fx.Act("3", "m", "link", "openurl", "https://example.com/"))
    T.True(StrCompare(TableDiff.FirstSendable(none, after).L1, "m", true) = 0)
}
T.Case("★ 몇 번 누르는지는 켜진 누름 횟수로 센다", "DIFF-FS", CaseFirstSendablePresses)

CaseFirstSendableBodyFiles() {
    lv := [Fx.Level("1", "L1")]
    p := FsParts(lv, [Fx.Item("1", "M", "a", "G", "", "B")], [Fx.Body("B", "b", "b.html")])
    bad := [{ BodyId: "B" }]
    T.True(IsObject(TableDiff.FirstSendable(p, p, "", bad, "")), "본문 파일이 생겨 전달이 풀린 줄")
    T.False(IsObject(TableDiff.FirstSendable(p, p, "", "", bad)))
    T.False(IsObject(TableDiff.FirstSendable(p, p, "", bad, bad)), "★ 본문을 읽을 수 없는 메뉴를 준비됐다고 합니다")
}
T.Case("★ 본문 파일이 없는 줄은 전달할 수 있는 줄이 아니다", "DIFF-FS", CaseFirstSendableBodyFiles)

ExitApp T.Summary()
