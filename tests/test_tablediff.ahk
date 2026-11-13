#Requires AutoHotkey v2.0

; ==============================================================================
; test_tablediff.ahk - domain/TableDiff.ahk 와 domain/TabProbe.ahk 검증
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
#Include ..\src\domain\Models.ahk
#Include ..\src\domain\ActionRegistry.ahk
#Include ..\src\domain\Catalog.ahk
#Include ..\src\domain\TableDiff.ahk
#Include ..\src\domain\TabProbe.ahk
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
; 7. TabProbe - Tab 이동 테스트
; ==============================================================================

T.Case("★ 표식 주소는 도달할 수 없는 도메인이다", "PROBE-01", (*) => (
    ; 실무 주소를 표식으로 쓰면 실수로 보냈을 때 사람에게 간다.
    ; .invalid 는 RFC 2606 이 영구 예약한 TLD 다.
    T.Contains(TabProbe.ToMarker, ".invalid"),
    T.Contains(TabProbe.CcMarker, ".invalid"),
    T.True(ModelUtil.IsBareEmail(TabProbe.ToMarker), "주소 형식이어야 칸에 들어간다"),
    T.True(ModelUtil.IsBareEmail(TabProbe.CcMarker))
))

T.Case("표식 초안은 실행 경로와 같은 ComposeDraft 다", "PROBE-01", (*) => (
    d := TabProbe.Draft(),
    T.True(d is ComposeDraft),
    T.ArrayEqual(d.To, [TabProbe.ToMarker]),
    T.ArrayEqual(d.Cc, [TabProbe.CcMarker]),
    T.True(d.HasBody, "본문이 비면 어디 들어갔는지 알 수 없다"),
    T.Contains(d.PlainBody, "본문 표식"),
    T.Contains(d.HtmlBody, "본문 표식")
))

T.Case("표식 초안은 본문 파일을 가리키지 않는다", "PROBE-01", (*) => (
    ; 파일을 읽으러 가면 테스트가 실무 본문에 의존한다.
    d := TabProbe.Draft(),
    T.Equal(d.BodyFileName, ""),
    T.Equal(d.BodyId, "")
))

; ★★ 답은 **지금 설정에 더할 칸 수**다. 절댓값이 아니다.
;    표식 초안은 지금 설정을 적용해서 만들어졌으므로, 사람이 보는 것은
;    "지금 설정이 몇 칸 모자랐나" 다. 전에는 Value 가 절댓값이었다.
T.Case("답은 '몇 칸 모자랐나' 를 말한다 (절댓값이 아니다)", "PROBE-02", (*) => (
    T.Equal(TabProbe.DeltaFor("body"), 0),
    T.Equal(TabProbe.DeltaFor("subject"), 1),
    T.Equal(TabProbe.DeltaFor("bcc"), 2)
))

; ★ 이것이 검수에서 나온 결함이다. 추가 Tab 을 1로 맞춰 둔 사람이 확인하려고
;   테스트를 다시 돌려 "본문 칸에 들어갔습니다 (정상)" 을 고르면, 전에는 맞게
;   맞춰 둔 1을 **0으로 되돌리자고 제안했다.** 그 제안을 받으면 다음부터
;   제목 칸에 본문이 들어간다. 확인하려고 돌린 테스트가 설정을 깨뜨렸다.
T.Case("★ 맞게 맞춰 둔 설정을 '정상' 답이 되돌리지 않는다", "PROBE-02", (*) => (
    T.Equal(TabProbe.NewExtraTabs("body", 0), 0),
    T.Equal(TabProbe.NewExtraTabs("body", 1), 1),
    T.Equal(TabProbe.NewExtraTabs("body", 2), 2)
))

T.Case("모자란 칸만큼 지금 설정에 더한다", "PROBE-02", (*) => (
    T.Equal(TabProbe.NewExtraTabs("subject", 0), 1),
    T.Equal(TabProbe.NewExtraTabs("bcc", 0), 2),
    ; 설정 범위(0~2)를 넘기지 않는다. 넘기면 SettingsStore 가 거부하고
    ; 사람은 영문을 모른다.
    T.Equal(TabProbe.NewExtraTabs("subject", 2), 2),
    T.Equal(TabProbe.NewExtraTabs("bcc", 1), 2)
))

T.Case("모르는 답에는 아무것도 바꾸지 않는다", "PROBE-02", (*) => (
    T.Equal(TabProbe.DeltaFor("무언가"), -1),
    T.Equal(TabProbe.DeltaFor(""), -1),
    T.Equal(TabProbe.NewExtraTabs("무언가", 1), -1),
    T.Equal(TabProbe.NewExtraTabs("", 1), -1)
))

T.Case("답의 개수와 순서가 화면 버튼과 맞는다", "PROBE-02", (*) => (
    T.Equal(TabProbe.Answers.Length, 3),
    T.ArrayEqual(TabProbe.AnswerIds(), ["body", "subject", "bcc"]),
    T.Equal(TabProbe.AnswerLabels().Length, 3)
))

T.Case("바뀔 것이 없으면 없다고 말한다", "PROBE-03", (*) => (
    T.Contains(TabProbe.Explain("body", 0), "바꿀 것이 없습니다"),
    T.Contains(TabProbe.Explain("body", 1), "바꿀 것이 없습니다"),
    T.Contains(TabProbe.Explain("body", 2), "바꿀 것이 없습니다")
))

T.Case("바뀌는 값을 숫자로 말해 준다", "PROBE-03", (*) => (
    txt := TabProbe.Explain("bcc", 0),
    T.Contains(txt, "0"),
    T.Contains(txt, "2")
))


; ★★ 재검토 지적: 자른 값이 지금 값과 같아지면 전에는 "맞습니다. 바꿀 것이
;    없습니다" 라고 말하고 끝냈다. 아직 틀려 있는데 맞다고 한 것이다.
T.Case("★ 한도를 넘은 답을 '맞다' 고 말하지 않는다", "PROBE-02", (*) => (
    ; 추가 Tab 이 이미 2인데 "제목 칸" 이면 3이 필요하다. 한도는 2다.
    T.True(TabProbe.OverLimit("subject", 2), "한도를 넘은 것을 못 봅니다"),
    T.True(TabProbe.OverLimit("bcc", 1), "1 + 2 = 3 은 한도를 넘습니다"),
    T.False(TabProbe.OverLimit("bcc", 0), "0 + 2 = 2 는 한도 안입니다"),
    T.False(TabProbe.OverLimit("body", 2), "바꿀 것이 없는 답은 한도와 무관합니다")
))

T.Case("★ 한도를 넘으면 왜 이 설정으로 안 되는지 말한다", "PROBE-03", (*) => (
    txt := TabProbe.Explain("subject", 2),
    T.False(InStr(txt, "바꿀 것이 없습니다") > 0,
        "★ 아직 틀려 있는데 '바꿀 것이 없습니다' 라고 말합니다: " . txt),
    T.Contains(txt, "CcToBodyTabs", "어느 설정을 봐야 하는지 말하지 않습니다"),
    T.Contains(txt, "Bcc 칸 때문이 아니라", "원인을 잘못 짚게 둡니다")
))

T.Case("안내 문구에 메일을 보내지 않는다는 말이 들어 있다", "PROBE-04", (*) => (
    ; 사용자가 키 입력을 승인하기 전에 읽는 유일한 글이다.
    txt := TabProbe.BeforeText(),
    T.Contains(txt, "보내지 않습니다"),
    T.Contains(txt, "초안"),
    T.Contains(txt, TabProbe.ToMarker)
))

T.Case("질문 문구에 본문 표식이 그대로 들어 있다", "PROBE-04", (*) => (
    T.Contains(TabProbe.QuestionText(), TabProbe.BodyMarker)
))

; ==============================================================================
; 8. 계층 규칙
; ==============================================================================

CaseLayerRules() {
    for rel in ["\..\src\domain\TableDiff.ahk", "\..\src\domain\TabProbe.ahk"] {
        src := FileRead(A_ScriptDir . rel, "UTF-8")
        T.False(RegExMatch(src, "im)^\s*#Include") > 0, "L1 에 #Include 가 있습니다: " . rel)
        T.False(RegExMatch(src, "im)^\s*global\s") > 0, "전역 변수가 있습니다: " . rel)
        T.False(RegExMatch(src, "i)(^|[^.\w])MsgBox\b") > 0, "L1 에 GUI 호출이 있습니다: " . rel)
        T.False(RegExMatch(src, "i)(^|[^.\w])FileRead\s*\(") > 0, "L1 이 파일을 읽습니다: " . rel)
        T.False(RegExMatch(src, "i)(^|[^.\w])Send(Input|Play|Event|Text)?\s*[\(`"]") > 0,
            "L1 이 키를 보냅니다: " . rel)
    }
}
T.Case("TableDiff 와 TabProbe 는 순수 도메인이다", "DIFF-09", CaseLayerRules)

ExitApp T.Summary()
