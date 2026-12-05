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
    T.True(HasLineWith(res, "메일을 만들지 않는 줄에 받는 사람이"))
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
    T.Equal(TableDiff.ColumnLabel("to_groups"), "받는 사람"),
    T.Equal(TableDiff.ColumnLabel("cc_groups"), "참조"),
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

ExitApp T.Summary()
