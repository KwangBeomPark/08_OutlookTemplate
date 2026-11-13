#Requires AutoHotkey v2.0

; ==============================================================================
; test_editsession.ahk - domain/EditSession.ahk 검증
;
; 설정 화면은 사람이 눌러야 하므로 테스트할 수 없다. 그래서 **고치는 판단**을
; 전부 EditSession 으로 빼놓았고, 이 파일이 그 판단을 화면 없이 검증한다.
;
; 여기서 꼭 지켜야 하는 것:
;   1. 참조 중인 그룹·본문은 지워지지 않는다 (지우면 다음 실행에서 수신자가 빈다)
;   2. 그룹 ID 를 바꾸면 menus_current.tsv 참조가 **함께** 바뀐다 (1.0.1 의 실제 사고)
;   3. 토큰은 토큰 단위로만 바꾼다 (Team_A 를 고치다 Team_AS 를 망치지 않는다)
;   4. 손으로 추가한 메모 열은 고쳐도 사라지지 않는다
;   5. 되돌리기는 한 동작을 통째로 되돌린다 (단계 복제는 단계와 27줄을 함께)
; ==============================================================================

#Include TestHarness.ahk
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

; seq / level1 / level2 로 줄을 찾는다 (테스트가 번호를 외우지 않게)
FindIdx(ses, seq, l1, l2) {
    for e in ses.RowsForSeq(seq) {
        if (StrCompare(Trim(e.Row.Level1), l1, false) = 0
            && StrCompare(Trim(e.Row.Level2), l2, false) = 0)
            return e.Index
    }
    return 0
}

CountSeq(ses, seq) {
    return ses.RowsForSeq(seq).Length
}

; 한 누름 횟수 안에서 받는 사람이 want 인 줄 / 구분선 / 그 밖의 줄을 센다
TallyTo(ses, seq, want) {
    out := { Matched: 0, Separators: 0, Other: 0 }
    for e in ses.RowsForSeq(seq) {
        if (e.Row.IsSeparator) {
            out.Separators++
            continue
        }
        if (Trim(e.Row.ToGroups) = want)
            out.Matched++
        else
            out.Other++
    }
    return out
}

; ==============================================================================
; 1. RecipientText - Outlook 에서 복사한 문자열 해석
; ==============================================================================

T.Case("Outlook 수신자 문자열을 이름과 주소로 나눈다", "EDIT-01", (*) => (
    res := RecipientText.Parse("홍길동 <a@corp.example>" . Chr(59) . " Reviewer 2 <b@corp.example>"),
    T.Equal(res.Entries.Length, 2),
    T.Equal(res.Entries[1].Email, "a@corp.example"),
    T.Equal(res.Entries[1].Name, "홍길동"),
    T.Equal(res.Entries[2].Email, "b@corp.example"),
    T.Equal(res.Entries[2].Name, "Reviewer 2")
))

T.Case("이름에 쉼표가 있어도 깨지지 않는다", "EDIT-01", (*) => (
    ; Outlook 은 "성, 이름" 형태를 자주 쓴다. 쉼표로 무조건 자르면 두 줄이 된다.
    res := RecipientText.Parse("`"Kowalski, Jan`" <jan@corp.example>"),
    T.Equal(res.Entries.Length, 1),
    T.Equal(res.Entries[1].Email, "jan@corp.example"),
    T.Equal(res.Entries[1].Name, "Kowalski, Jan")
))

T.Case("꼬리 세미콜론과 공백을 무시한다", "EDIT-01", (*) => (
    res := RecipientText.Parse("  a@corp.example" . Chr(59) . "  " . Chr(59) . " "),
    T.Equal(res.Entries.Length, 1),
    T.Equal(res.Entries[1].Email, "a@corp.example")
))

T.Case("줄바꿈으로 나열한 것도 받는다", "EDIT-01", (*) => (
    res := RecipientText.Parse("a@corp.example`r`nb@corp.example`nc@corp.example"),
    T.Equal(res.Entries.Length, 3)
))

T.Case("쉼표만 쓴 주소 목록은 쉼표로 나눈다", "EDIT-01", (*) => (
    res := RecipientText.Parse("a@corp.example, b@corp.example"),
    T.Equal(res.Entries.Length, 2),
    T.Equal(res.Entries[2].Email, "b@corp.example")
))

T.Case("mailto: 접두사를 떼어낸다", "EDIT-01", (*) => (
    res := RecipientText.Parse("mailto:a@corp.example"),
    T.Equal(res.Entries.Length, 1),
    T.Equal(res.Entries[1].Email, "a@corp.example")
))

T.Case("같은 주소가 두 번 나오면 한 번만 남는다", "EDIT-01", (*) => (
    res := RecipientText.Parse("A@corp.example" . Chr(59) . "a@corp.example"),
    T.Equal(res.Entries.Length, 1)
))

T.Case("주소가 아닌 조각은 Invalid 로 돌려준다", "EDIT-01", (*) => (
    res := RecipientText.Parse("홍길동" . Chr(59) . "a@corp.example"),
    T.Equal(res.Entries.Length, 1),
    T.Equal(res.Invalid.Length, 1),
    T.Equal(res.Invalid[1], "홍길동")
))

T.Case("표시 이름이 주소와 같으면 이름을 비운다", "EDIT-01", (*) => (
    res := RecipientText.Parse("a@corp.example <a@corp.example>"),
    T.Equal(res.Entries[1].Name, "")
))

; ==============================================================================
; 2. 메뉴 줄 추가 · 수정 · 삭제
; ==============================================================================

T.Case("새 메뉴 줄은 같은 누름 횟수의 마지막 뒤에 들어간다", "EDIT-02", (*) => (
    ses := NewSession(),
    before := CountSeq(ses, "1"),
    r := ses.AddMenuRow(Map("seq", "1", "level1", "Request B", "level2", "Item D",
        "to_groups", "EmailTo1", "body_id", "BODY1")),
    T.True(r.Ok, r.Message),
    T.Equal(CountSeq(ses, "1"), before + 1),
    ; 2번 누름 줄을 밀어내지 않았는지 (= 1번 누름 블록 안에 들어갔는지)
    T.Equal(ses.MenuRows[r.Index].Seq, "1"),
    T.Equal(ses.MenuRows[r.Index].Level2, "Item D")
))

T.Case("누름 횟수가 정수가 아니면 추가를 막는다", "EDIT-02", (*) => (
    ses := NewSession(),
    r := ses.AddMenuRow(Map("seq", "0", "level1", "Request A", "level2", "Item Z")),
    T.False(r.Ok),
    T.Contains(r.Message, "1 이상의 정수")
))

T.Case("1단 메뉴 이름이 비면 추가를 막는다", "EDIT-02", (*) => (
    ses := NewSession(),
    r := ses.AddMenuRow(Map("seq", "1", "level1", "", "level2", "Item Z")),
    T.False(r.Ok),
    T.Contains(r.Message, "1단 메뉴 이름")
))

T.Case("같은 누름 횟수의 같은 그룹에 같은 이름은 거부한다", "EDIT-02", (*) => (
    ses := NewSession(),
    r := ses.AddMenuRow(Map("seq", "1", "level1", "Request A", "level2", "Item A",
        "to_groups", "EmailTo1")),
    T.False(r.Ok),
    T.Contains(r.Message, "이미 있습니다")
))

T.Case("다른 누름 횟수에 같은 이름은 허용한다", "EDIT-02", (*) => (
    ses := NewSession(),
    ; 1번 누름에 있는 "Item A" 와 같은 이름을 3번 누름의 Request B 에 넣는다
    r := ses.AddMenuRow(Map("seq", "3", "level1", "Request B", "level2", "Item A",
        "to_groups", "EmailTo1")),
    T.True(r.Ok, r.Message)
))

T.Case("수정은 준 칸만 바꾸고 나머지는 그대로 둔다", "EDIT-03", (*) => (
    ses := NewSession(),
    idx := FindIdx(ses, "1", "Request A", "Item A"),
    T.NotEqual(idx, 0),
    oldCc := ses.MenuRows[idx].CcGroups,
    r := ses.UpdateMenuRow(idx, Map("to_groups", "EmailTo2")),
    T.True(r.Ok, r.Message),
    T.Equal(ses.MenuRows[idx].ToGroups, "EmailTo2"),
    T.Equal(ses.MenuRows[idx].CcGroups, oldCc),
    T.Equal(ses.MenuRows[idx].BodyId, "BODY1")
))

T.Case("손으로 추가한 메모 열은 수정해도 살아 남는다", "EDIT-03", (*) => (
    p := Fx.StandardParts(),
    p.Menus.Push(Fx.ItemExtra("1", "Request A", "Item X", Map(
        "to_groups", "EmailTo1", "담당자메모", "휴직 중"))),
    ses := EditSession(p.Levels, p.Menus, p.Groups, p.Bodies),
    idx := FindIdx(ses, "1", "Request A", "Item X"),
    T.NotEqual(idx, 0),
    r := ses.UpdateMenuRow(idx, Map("note", "확인 필요")),
    T.True(r.Ok, r.Message),
    T.Equal(ses.MenuRows[idx].ExtraColumns["담당자메모"], "휴직 중")
))

T.Case("없는 줄을 수정하려 하면 조용히 넘어가지 않는다", "EDIT-03", (*) => (
    ses := NewSession(),
    r := ses.UpdateMenuRow(9999, Map("note", "x")),
    T.False(r.Ok)
))

T.Case("줄을 지우면 그 누름 횟수의 수가 하나 줄어든다", "EDIT-04", (*) => (
    ses := NewSession(),
    idx := FindIdx(ses, "1", "Request A", "Item B"),
    before := CountSeq(ses, "1"),
    r := ses.DeleteMenuRow(idx),
    T.True(r.Ok, r.Message),
    T.Equal(CountSeq(ses, "1"), before - 1),
    T.Equal(FindIdx(ses, "1", "Request A", "Item B"), 0)
))

T.Case("복제는 바로 아래에 넣고 이름에 (복사) 를 붙인다", "EDIT-04", (*) => (
    ses := NewSession(),
    idx := FindIdx(ses, "1", "Request A", "Item A"),
    r := ses.DuplicateMenuRow(idx),
    T.True(r.Ok, r.Message),
    T.Equal(r.Index, idx + 1),
    T.Equal(ses.MenuRows[idx + 1].Level2, "Item A (복사)"),
    T.Equal(ses.MenuRows[idx + 1].ToGroups, ses.MenuRows[idx].ToGroups)
))

T.Case("복제를 두 번 하면 (복사 2) 가 된다", "EDIT-04", (*) => (
    ses := NewSession(),
    idx := FindIdx(ses, "1", "Request A", "Item A"),
    ses.DuplicateMenuRow(idx),
    r := ses.DuplicateMenuRow(idx),
    T.True(r.Ok, r.Message),
    T.Equal(ses.MenuRows[idx + 1].Level2, "Item A (복사 2)")
))

T.Case("위아래 이동은 같은 누름 횟수 안에서만 한다", "EDIT-05", (*) => (
    ses := NewSession(),
    first := ses.RowsForSeq("1")[1].Index,
    r := ses.MoveMenuRow(first, -1),
    T.False(r.Ok),
    T.Contains(r.Message, "맨 위")
))

T.Case("아래로 옮기면 같은 누름 횟수의 다음 줄과 자리를 바꾼다", "EDIT-05", (*) => (
    ses := NewSession(),
    idx := FindIdx(ses, "1", "Request A", "Item A"),
    r := ses.MoveMenuRow(idx, 1),
    T.True(r.Ok, r.Message),
    T.Equal(ses.MenuRows[idx].Level2, "Item B"),
    T.Equal(ses.MenuRows[idx + 1].Level2, "Item A")
))

T.Case("마지막 누름 횟수의 마지막 줄은 더 내려가지 않는다", "EDIT-05", (*) => (
    ses := NewSession(),
    rows := ses.RowsForSeq("3"),
    last := rows[rows.Length].Index,
    r := ses.MoveMenuRow(last, 1),
    T.False(r.Ok),
    T.Contains(r.Message, "맨 아래")
))

T.Case("1단 구분선과 2단 구분선을 구분해 넣는다", "EDIT-06", (*) => (
    ses := NewSession(),
    r1 := ses.AddSeparator("1"),
    T.True(r1.Ok, r1.Message),
    T.True(ses.MenuRows[r1.Index].IsGroupSeparator),
    r2 := ses.AddSeparator("1", "Request A"),
    T.True(r2.Ok, r2.Message),
    T.True(ses.MenuRows[r2.Index].IsItemSeparator)
))

; ==============================================================================
; 3. DEC-10 의 핵심: 단계 복제와 한꺼번에 바꾸기
; ==============================================================================

T.Case("단계 복제는 단계와 메뉴 줄을 함께 만든다", "EDIT-07", (*) => (
    ses := NewSession(),
    srcCount := CountSeq(ses, "1"),
    r := ses.CloneLevel("1", "Final approval"),
    T.True(r.Ok, r.Message),
    T.Equal(r.Index, 4),
    T.Equal(r.Added, srcCount),
    T.Equal(CountSeq(ses, "4"), srcCount),
    T.NotEqual(ses.LevelIndexBySeq("4"), 0)
))

T.Case("단계 복제는 되돌리기 한 번으로 통째로 취소된다", "EDIT-07", (*) => (
    ses := NewSession(),
    lvlBefore := ses.Levels.Length,
    menuBefore := ses.MenuRows.Length,
    ses.CloneLevel("1", "Final approval"),
    T.NotEqual(ses.MenuRows.Length, menuBefore),
    r := ses.Undo(),
    T.True(r.Ok, r.Message),
    T.Equal(ses.Levels.Length, lvlBefore),
    T.Equal(ses.MenuRows.Length, menuBefore),
    T.Equal(ses.LevelIndexBySeq("4"), 0)
))

T.Case("복제한 단계는 받는 사람만 바꾸면 끝난다", "EDIT-07", (*) => (
    ses := NewSession(),
    ses.CloneLevel("1", "Final approval"),
    r := ses.SetSeqField("4", "to_groups", "EmailTo2"),
    T.True(r.Ok, r.Message),
    ; 전달 줄만 바뀌고 구분선은 건드리지 않는다
    tally := TallyTo(ses, "4", "EmailTo2"),
    T.Equal(tally.Matched, r.Changed),
    T.Equal(tally.Other, 0, "전달 줄이 하나라도 안 바뀌면 안 된다"),
    T.True(tally.Separators > 0, "구분선이 있어야 이 사례가 의미를 가진다")
))

T.Case("한꺼번에 바꾸기는 메일을 만들지 않는 줄의 수신자를 건드리지 않는다", "EDIT-08", (*) => (
    p := Fx.StandardParts(),
    p.Menus.Push(Fx.Act("1", "Tools", "Insert Template", "pastesnippet", "", "BODY1")),
    ses := EditSession(p.Levels, p.Menus, p.Groups, p.Bodies),
    idx := FindIdx(ses, "1", "Tools", "Insert Template"),
    r := ses.SetSeqField("1", "to_groups", "EmailTo2"),
    T.True(r.Ok, r.Message),
    T.Equal(ses.MenuRows[idx].ToGroups, ""),
    T.Equal(ses.MenuRows[idx].ActionName, "pastesnippet")
))

T.Case("본문은 메일을 만들지 않는 줄에도 한꺼번에 넣는다", "EDIT-08", (*) => (
    p := Fx.StandardParts(),
    p.Menus.Push(Fx.Act("1", "Tools", "Insert Template", "pastesnippet", "", "BODY1")),
    ses := EditSession(p.Levels, p.Menus, p.Groups, p.Bodies),
    idx := FindIdx(ses, "1", "Tools", "Insert Template"),
    r := ses.SetSeqField("1", "body_id", "BODY2"),
    T.True(r.Ok, r.Message),
    T.Equal(ses.MenuRows[idx].BodyId, "BODY2")
))

T.Case("바꿀 수 없는 칸은 한꺼번에 바꾸기를 거부한다", "EDIT-08", (*) => (
    ses := NewSession(),
    r := ses.SetSeqField("1", "level1", "다른 이름"),
    T.False(r.Ok),
    T.Contains(r.Message, "받는 사람")
))

T.Case("참조 붙이기는 이미 들어 있는 줄을 건너뛴다", "EDIT-09", (*) => (
    ses := NewSession(),
    ; 1번 누름의 모든 전달 줄에 EmailTo2 를 붙인다
    r1 := ses.AppendCcToSeq("1", "EmailTo2"),
    T.True(r1.Ok, r1.Message),
    first := r1.Changed,
    T.True(first > 0),
    r2 := ses.AppendCcToSeq("1", "EmailTo2"),
    T.False(r2.Ok),
    T.Contains(r2.Message, "이미")
))

T.Case("참조 붙이기는 기존 참조를 지우지 않는다", "EDIT-09", (*) => (
    ses := NewSession(),
    idx := FindIdx(ses, "1", "Request A", "Item A"),
    before := ses.MenuRows[idx].CcGroups,
    ses.AppendCcToSeq("1", "EmailTo2"),
    T.Equal(ses.MenuRows[idx].CcGroups, before . Chr(59) . "EmailTo2")
))

T.Case("이미 줄이 있는 누름 횟수로는 베끼기를 거부한다", "EDIT-10", (*) => (
    ses := NewSession(),
    r := ses.CopySeq("1", "2"),
    T.False(r.Ok),
    T.Contains(r.Message, "이미 메뉴가 있습니다")
))

T.Case("menuLevel_current.tsv 에 없는 번호로는 베끼기를 거부한다", "EDIT-10", (*) => (
    ses := NewSession(),
    r := ses.CopySeq("1", "9"),
    T.False(r.Ok),
    T.Contains(r.Message, "먼저 단계를 추가")
))

T.Case("비어 있는 단계로는 베끼기가 된다", "EDIT-10", (*) => (
    ses := NewSession(),
    ses.AddLevel("Final"),
    r := ses.CopySeq("1", "4"),
    T.True(r.Ok, r.Message),
    T.Equal(CountSeq(ses, "4"), CountSeq(ses, "1"))
))

; ==============================================================================
; 4. 결재 단계
; ==============================================================================

T.Case("새 단계 번호는 항상 최대+1 이다", "EDIT-11", (*) => (
    ses := NewSession(),
    T.Equal(ses.NextSeq(), 4),
    r := ses.AddLevel("Final"),
    T.True(r.Ok, r.Message),
    T.Equal(ses.NextSeq(), 5)
))

T.Case("이름 없는 단계는 만들지 않는다", "EDIT-11", (*) => (
    ses := NewSession(),
    r := ses.AddLevel("   "),
    T.False(r.Ok)
))

T.Case("메뉴가 남아 있는 단계는 그냥 지우지 않는다", "EDIT-12", (*) => (
    ses := NewSession(),
    r := ses.DeleteLevel("3"),
    T.False(r.Ok),
    T.Contains(r.Message, "함께 지울지"),
    T.True(r.Details.Length > 0, "어느 줄이 남았는지 알려줘야 한다")
))

T.Case("함께 지우기를 지정하면 메뉴 줄까지 사라진다", "EDIT-12", (*) => (
    ses := NewSession(),
    before := CountSeq(ses, "3"),
    r := ses.DeleteLevel("3", true),
    T.True(r.Ok, r.Message),
    T.Equal(r.Changed, before),
    T.Equal(CountSeq(ses, "3"), 0),
    T.Equal(ses.LevelIndexBySeq("3"), 0)
))

T.Case("마지막 단계 하나는 지울 수 없다", "EDIT-12", (*) => (
    p := Fx.StandardParts(),
    ses := EditSession([p.Levels[1]], [], p.Groups, p.Bodies),
    r := ses.DeleteLevel("1", true),
    T.False(r.Ok),
    T.Contains(r.Message, "최소 하나")
))

T.Case("단계를 끄면 파일에는 남고 메뉴에서만 숨는다", "EDIT-12", (*) => (
    ses := NewSession(),
    r := ses.SetLevelEnabled("3", false),
    T.True(r.Ok, r.Message),
    T.Equal(ses.Levels.Length, 3),
    T.Equal(ses.Snapshot().LevelCount, 2)
))

; ==============================================================================
; 5. 수신자 그룹
; ==============================================================================

T.Case("꺾쇠에 싸인 주소를 넣으면 주소만 남는다", "EDIT-13", (*) => (
    ses := NewSession(),
    r := ses.AddGroupMember("Common_1", " <new@corp.example> ", "New member"),
    T.True(r.Ok, r.Message),
    T.Equal(ses.Groups[r.Index].Email, "new@corp.example"),
    T.Equal(ses.Groups[r.Index].PersonName, "New member")
))

T.Case("주소 형식이 아니면 넣지 않는다", "EDIT-13", (*) => (
    ses := NewSession(),
    r := ses.AddGroupMember("Common_1", "홍길동"),
    T.False(r.Ok),
    T.Contains(r.Message, "이메일 주소 형식")
))

T.Case("같은 그룹의 같은 주소는 대소문자를 무시하고 막는다", "EDIT-13", (*) => (
    ses := NewSession(),
    r := ses.AddGroupMember("Common_1", "REVIEWER1@CORP.EXAMPLE"),
    T.False(r.Ok),
    T.Contains(r.Message, "이미 있는 주소")
))

T.Case("새 주소는 같은 그룹의 마지막 뒤에 들어간다", "EDIT-13", (*) => (
    ses := NewSession(),
    r := ses.AddGroupMember("Common_1", "new@corp.example"),
    T.True(r.Ok, r.Message),
    members := ses.GroupMembers("Common_1"),
    T.Equal(members[members.Length].Index, r.Index)
))

T.Case("그룹 ID 를 바꾸면 메뉴 참조도 함께 바뀐다", "EDIT-14", (*) => (
    ses := NewSession(),
    usedBefore := ses.GroupUsage("EmailTo1").Length,
    T.True(usedBefore > 0, "쓰이는 그룹이어야 이 사례가 의미를 가진다"),
    r := ses.RenameGroup("EmailTo1", "APPROVER_LEADER"),
    T.True(r.Ok, r.Message),
    T.Equal(ses.GroupUsage("EmailTo1").Length, 0),
    T.Equal(ses.GroupUsage("APPROVER_LEADER").Length, usedBefore),
    T.Equal(ses.GroupMembers("EmailTo1").Length, 0),
    T.True(ses.GroupMembers("APPROVER_LEADER").Length > 0)
))

T.Case("이름 바꾸기는 토큰 단위로만 바꾼다", "EDIT-14", (*) => (
    ; Team_A 를 고치면서 Team_AS 가 망가지면 조용히 수신자가 바뀐다.
    p := Fx.StandardParts(),
    p.Groups.Push(Fx.Rcpt("Team_AS", "team.as@corp.example", "Team AS")),
    p.Menus.Push(Fx.Item("1", "Request AS", "Item E", "EmailTo1",
        "Team_A" . Chr(59) . "Team_AS", "BODY1")),
    ses := EditSession(p.Levels, p.Menus, p.Groups, p.Bodies),
    idx := FindIdx(ses, "1", "Request AS", "Item E"),
    r := ses.RenameGroup("Team_A", "Team_HOME"),
    T.True(r.Ok, r.Message),
    T.Equal(ses.MenuRows[idx].CcGroups, "Team_HOME" . Chr(59) . "Team_AS")
))

T.Case("이메일 모양의 그룹 ID 는 거부한다", "EDIT-14", (*) => (
    ses := NewSession(),
    r := ses.RenameGroup("Common_1", "a@corp.example"),
    T.False(r.Ok),
    T.Contains(r.Message, "주소와 구별")
))

T.Case("세미콜론이 든 그룹 ID 는 거부한다", "EDIT-14", (*) => (
    ses := NewSession(),
    r := ses.RenameGroup("Common_1", "A" . Chr(59) . "B"),
    T.False(r.Ok),
    T.Contains(r.Message, "세미콜론")
))

T.Case("이미 있는 그룹 ID 로는 바꿀 수 없다", "EDIT-14", (*) => (
    ses := NewSession(),
    r := ses.RenameGroup("Common_1", "EmailTo1"),
    T.False(r.Ok),
    T.Contains(r.Message, "이미 있는 그룹")
))

T.Case("참조 중인 그룹은 지울 수 없고 어디서 쓰는지 알려준다", "EDIT-15", (*) => (
    ses := NewSession(),
    r := ses.DeleteGroup("EmailTo1"),
    T.False(r.Ok),
    T.Contains(r.Message, "쓰고 있어 지울 수 없습니다"),
    T.True(r.Details.Length > 0),
    T.Contains(r.Details[1], "번 누름")
))

T.Case("아무도 쓰지 않는 그룹은 지울 수 있다", "EDIT-15", (*) => (
    p := Fx.StandardParts(),
    p.Groups.Push(Fx.Rcpt("UNUSED_GRP", "nobody@corp.example", "Nobody")),
    ses := EditSession(p.Levels, p.Menus, p.Groups, p.Bodies),
    r := ses.DeleteGroup("UNUSED_GRP"),
    T.True(r.Ok, r.Message),
    T.Equal(ses.GroupMembers("UNUSED_GRP").Length, 0)
))

T.Case("참조 중인 그룹의 마지막 한 명은 뺄 수 없다", "EDIT-15", (*) => (
    ses := NewSession(),
    members := ses.GroupMembers("EmailTo1"),
    T.Equal(members.Length, 1, "표준 자료에서 EmailTo1 은 한 명이다"),
    r := ses.DeleteGroupMember(members[1].Index),
    T.False(r.Ok),
    T.Contains(r.Message, "마지막 주소")
))

T.Case("여러 명인 그룹에서는 한 명을 뺄 수 있다", "EDIT-15", (*) => (
    ses := NewSession(),
    members := ses.GroupMembers("Common_1"),
    T.True(members.Length > 1),
    r := ses.DeleteGroupMember(members[1].Index),
    T.True(r.Ok, r.Message),
    T.Equal(ses.GroupMembers("Common_1").Length, members.Length - 1)
))

T.Case("붙여넣기로 여러 명을 한 번에 넣는다", "EDIT-16", (*) => (
    ses := NewSession(),
    text := "홍길동 <p1@corp.example>" . Chr(59) . " Dana <p2@corp.example>"
        . Chr(59) . " reviewer1@corp.example",
    r := ses.ImportRecipientText("Common_1", text),
    T.True(r.Ok, r.Message),
    T.Equal(r.Added, 2),
    T.Equal(r.Skipped, 1),
    T.Contains(r.Details[1], "이미 있음")
))

T.Case("넣을 것이 하나도 없으면 상태를 건드리지 않는다", "EDIT-16", (*) => (
    ses := NewSession(),
    before := ses.Groups.Length,
    r := ses.ImportRecipientText("Common_1", "reviewer1@corp.example"),
    T.False(r.Ok),
    T.Equal(ses.Groups.Length, before),
    T.False(ses.IsDirty, "거부된 동작은 고친 것으로 치지 않는다")
))

T.Case("붙여넣기도 그룹을 고르지 않으면 거부한다", "EDIT-16", (*) => (
    ses := NewSession(),
    r := ses.ImportRecipientText("", "a@corp.example"),
    T.False(r.Ok)
))

; ==============================================================================
; 6. 본문
; ==============================================================================

T.Case("본문을 등록한다", "EDIT-17", (*) => (
    ses := NewSession(),
    r := ses.AddBody("B03", "Customer reply", "B03_reply.html", "Reply to customer right away"),
    T.True(r.Ok, r.Message),
    T.NotEqual(ses.BodyIndexById("B03"), 0)
))

T.Case("NONE 은 본문 ID 로 쓸 수 없다", "EDIT-17", (*) => (
    ses := NewSession(),
    r := ses.AddBody("none", "x", "x.html"),
    T.False(r.Ok),
    T.Contains(r.Message, "예약어")
))

T.Case("bodies 폴더를 벗어나는 파일 이름은 거부한다", "EDIT-17", (*) => (
    ses := NewSession(),
    r := ses.AddBody("B03", "x", "..\..\evil.html"),
    T.False(r.Ok),
    T.Contains(r.Message, "밖을 가리키는")
))

T.Case("이미 있는 본문 ID 는 거부한다", "EDIT-17", (*) => (
    ses := NewSession(),
    r := ses.AddBody("body1", "x", "x.html"),
    T.False(r.Ok),
    T.Contains(r.Message, "이미 있는 본문 ID")
))

T.Case("본문 ID 를 바꾸면 메뉴 참조도 함께 바뀐다", "EDIT-18", (*) => (
    ses := NewSession(),
    usedBefore := ses.BodyUsage("BODY1").Length,
    T.True(usedBefore > 0),
    r := ses.RenameBodyId("BODY1", "TL_FORM"),
    T.True(r.Ok, r.Message),
    T.Equal(r.Changed, usedBefore),
    T.Equal(ses.BodyUsage("BODY1").Length, 0),
    T.Equal(ses.BodyUsage("TL_FORM").Length, usedBefore)
))

T.Case("UpdateBody 는 ID 를 바꾸지 않는다", "EDIT-18", (*) => (
    ses := NewSession(),
    r := ses.UpdateBody("BODY1", Map("body_id", "HACKED", "body_name", "New name")),
    T.True(r.Ok, r.Message),
    T.NotEqual(ses.BodyIndexById("BODY1"), 0),
    T.Equal(ses.BodyIndexById("HACKED"), 0),
    T.Equal(ses.Bodies[ses.BodyIndexById("BODY1")].Name, "New name")
))

T.Case("참조 중인 본문은 지울 수 없다", "EDIT-19", (*) => (
    ses := NewSession(),
    r := ses.DeleteBody("BODY1"),
    T.False(r.Ok),
    T.Contains(r.Message, "쓰고 있어 지울 수 없습니다"),
    T.True(r.Details.Length > 0)
))

T.Case("아무도 쓰지 않는 본문은 지울 수 있다", "EDIT-19", (*) => (
    ses := NewSession(),
    ses.AddBody("B03", "Unused body", "B03.html"),
    r := ses.DeleteBody("B03"),
    T.True(r.Ok, r.Message),
    T.Equal(ses.BodyIndexById("B03"), 0)
))

; ==============================================================================
; 7. 되돌리기와 검증
; ==============================================================================

T.Case("되돌릴 것이 없으면 그렇다고 말한다", "EDIT-20", (*) => (
    ses := NewSession(),
    T.False(ses.CanUndo),
    r := ses.Undo(),
    T.False(r.Ok),
    T.Contains(r.Message, "되돌릴 것이 없습니다")
))

T.Case("되돌리기는 바로 앞 상태를 정확히 되살린다", "EDIT-20", (*) => (
    ses := NewSession(),
    idx := FindIdx(ses, "1", "Request A", "Item A"),
    before := ses.MenuRows[idx].ToGroups,
    ses.UpdateMenuRow(idx, Map("to_groups", "EmailTo2")),
    T.NotEqual(ses.MenuRows[idx].ToGroups, before),
    ses.Undo(),
    T.Equal(ses.MenuRows[idx].ToGroups, before)
))

T.Case("여러 번 고친 뒤 여러 번 되돌릴 수 있다", "EDIT-20", (*) => (
    ses := NewSession(),
    start := ses.MenuRows.Length,
    ses.AddSeparator("1"),
    ses.AddSeparator("2"),
    ses.AddSeparator("3"),
    T.Equal(ses.MenuRows.Length, start + 3),
    T.Equal(ses.UndoDepth, 3),
    ses.Undo(),
    ses.Undo(),
    ses.Undo(),
    T.Equal(ses.MenuRows.Length, start),
    T.False(ses.CanUndo)
))

T.Case("거부된 동작은 되돌리기 스택에 쌓이지 않는다", "EDIT-20", (*) => (
    ses := NewSession(),
    ses.AddGroupMember("Common_1", "홍길동"),
    ses.DeleteGroup("EmailTo1"),
    ses.AddBody("body1", "x", "x.html"),
    T.False(ses.CanUndo),
    T.False(ses.IsDirty)
))

; --- '저장하지 않은 변경이 있다' 가 사실이어야 한다 ---
; 화면이 이 값으로 닫기 확인을 띄우고 [저장] 버튼을 켠다. 거짓말을 하면
; 사용자가 바뀐 것이 없는데 저장을 누르거나, 바뀐 것을 모르고 닫는다.

T.Case("막 열었을 때는 고친 것이 없다", "EDIT-24", (*) => (
    ses := NewSession(),
    T.False(ses.IsDirty)
))

T.Case("고치면 고친 것이 있다고 말한다", "EDIT-24", (*) => (
    ses := NewSession(),
    ses.AddSeparator("1"),
    T.True(ses.IsDirty)
))

T.Case("★ 전부 되돌리면 고친 것이 없다고 말한다", "EDIT-24", (*) => (
    ses := NewSession(),
    ses.AddSeparator("1"),
    ses.AddSeparator("2"),
    ses.Undo(),
    T.True(ses.IsDirty, "하나만 되돌렸으면 아직 남아 있다"),
    ses.Undo(),
    T.False(ses.IsDirty, "열었던 상태로 돌아왔는데 변경이 남았다고 합니다")
))

T.Case("저장하면 고친 것이 없다고 말한다", "EDIT-24", (*) => (
    ses := NewSession(),
    ses.AddSeparator("1"),
    ses.MarkSaved(),
    T.False(ses.IsDirty)
))

T.Case("저장한 뒤 또 고치면 다시 고친 것이 있다고 말한다", "EDIT-24", (*) => (
    ses := NewSession(),
    ses.AddSeparator("1"),
    ses.MarkSaved(),
    ses.AddSeparator("2"),
    T.True(ses.IsDirty)
))

T.Case("저장한 변경을 되돌리면 고친 것이 있다고 말한다", "EDIT-24", (*) => (
    ses := NewSession(),
    ses.AddSeparator("1"),
    ses.MarkSaved(),
    ses.Undo(),
    T.True(ses.IsDirty, "저장한 내용을 되돌렸으니 파일과 다르다")
))

T.Case("★ 되돌린 뒤 다른 것을 고치면 깊이가 같아도 고친 것이 있다", "EDIT-24", (*) => (
    ; 깊이만 세면 여기서 "바뀐 것 없음" 이라고 거짓말을 한다.
    ses := NewSession(),
    ses.AddSeparator("1"),
    ses.MarkSaved(),
    ses.Undo(),
    ses.AddSeparator("2"),
    T.True(ses.IsDirty, "저장한 상태와 내용이 다른데 같다고 합니다")
))

T.Case("표준 자료는 그대로 검증을 통과한다", "EDIT-21", (*) => (
    ses := NewSession(),
    res := ses.Validate(),
    T.True(res.IsValid, res.Report())
))

T.Case("고치고 나서도 검증을 통과한다", "EDIT-21", (*) => (
    ses := NewSession(),
    ses.CloneLevel("1", "Final approval"),
    ses.SetSeqField("4", "to_groups", "EmailTo2"),
    ses.SetSeqField("4", "body_id", "BODY2"),
    res := ses.Validate(),
    T.True(res.IsValid, res.Report())
))

T.Case("없는 그룹을 적으면 검증이 막는다", "EDIT-21", (*) => (
    ses := NewSession(),
    idx := FindIdx(ses, "1", "Request A", "Item A"),
    ses.UpdateMenuRow(idx, Map("to_groups", "APPROVER_TYPO")),
    res := ses.Validate(),
    T.False(res.IsValid),
    T.Contains(res.Report(), "APPROVER_TYPO")
))

T.Case("CheckTokens 는 저장 전에 오타를 잡고 비슷한 이름을 알려준다", "EDIT-22", (*) => (
    ses := NewSession(),
    ; 오타 후보가 둘로 갈리지 않는 토큰을 쓴다 (Team_ZZ 는 Team_A 와 Team_B 가 동점이다)
    bad := ses.CheckTokens("EmailTo1" . Chr(59) . "Commmon_1"),
    T.Equal(bad.Length, 1),
    T.Equal(bad[1].Token, "Commmon_1"),
    T.Equal(bad[1].Suggestion, "Common_1")
))

T.Case("CheckTokens 는 맨 이메일 주소를 오타로 보지 않는다", "EDIT-22", (*) => (
    ses := NewSession(),
    bad := ses.CheckTokens("someone@corp.example" . Chr(59) . "Common_1"),
    T.Equal(bad.Length, 0)
))

T.Case("세션은 넘겨받은 배열을 바꾸지 않는다", "EDIT-23", (*) => (
    p := Fx.StandardParts(),
    menuCount := p.Menus.Length,
    ses := EditSession(p.Levels, p.Menus, p.Groups, p.Bodies),
    ses.AddSeparator("1"),
    T.Equal(p.Menus.Length, menuCount, "호출자 배열이 함께 자라면 안 된다")
))

T.Case("SeqList 는 levels 에 없는 누름 횟수도 보여준다", "EDIT-23", (*) => (
    p := Fx.StandardParts(),
    p.Menus.Push(Fx.Item("7", "Stray", "Owner", "EmailTo1")),
    ses := EditSession(p.Levels, p.Menus, p.Groups, p.Bodies),
    T.ArrayEqual(ses.SeqList(), [1, 2, 3, 7], "숨기면 고칠 수가 없다")
))

ExitApp T.Summary()
