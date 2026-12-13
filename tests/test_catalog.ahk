#Requires AutoHotkey v2.0

; ==============================================================================
; test_catalog.ahk - domain/Catalog.ahk 검증
;
; 이 테스트가 통과하면
; 사람이 Outlook 을 조작하지 않아도 "무엇이 들어갈지"를 검증할 수 있다.
;
; ★ DEC-10 (2026-11-08) 이후
;   메뉴 행이 seq / to_groups / cc_groups / body_id 를 **직접** 적는다.
;   단계에서 물려받는 규칙이 없으므로 "예외(override)" 라는 개념 자체가 사라졌다.
;   그래서 이 파일의 §5 는 "병합 규칙" 이 아니라 "행이 적은 대로 나오는가" 를 본다.
;
; 실행: AutoHotkey64.exe tests\test_catalog.ahk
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
#Include ..\src\infra\CsvStore.ahk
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
#Include fixtures\CatalogFixture.ahk

T.Init("Catalog")

; 주소 배열을 소문자로 바꿔 순서 그대로 비교하기 위한 도우미
Emails(arr) {
    out := []
    for e in arr
        out.Push(StrLower(e))
    return out
}

HasEmail(arr, email) {
    for e in arr {
        if (StrLower(e) = StrLower(email))
            return true
    }
    return false
}

; 한 단계짜리 최소 카탈로그. 사례마다 되풀이되는 뼈대를 줄인다.
OneLevel(items, rcpts, bodies := "") {
    return Catalog([Fx.Level("1", "L")], items, rcpts, IsObject(bodies) ? bodies : [])
}

; ------------------------------------------------------------------------------
; 1. 결재 단계 조회 (계약 1~2)
; ------------------------------------------------------------------------------

CaseLevelsExcludeDisabled() {
    cat := Catalog([
        Fx.Level("1", "Active"),
        Fx.Level("2", "비활성", "0")
    ], [Fx.Item("1", "G", "I", "EmailTo1")],
       [Fx.Rcpt("EmailTo1", "approver1@corp.example")], [])
    T.Equal(cat.Levels.Length, 1, "비활성 단계가 포함됐습니다")
    T.Equal(cat.Levels[1].Name, "Active")
    T.Equal(cat.LevelCount, 1)
}
T.Case("비활성 결재 단계는 제외된다", "F-040", CaseLevelsExcludeDisabled)

CaseLevelsSortedBySeq() {
    cat := Catalog([
        Fx.Level("3", "Three"),
        Fx.Level("1", "One"),
        Fx.Level("2", "Two")
    ], [Fx.Item("1", "G", "I", "G1")], [Fx.Rcpt("G1", "a@corp.example")], [])
    T.Equal(cat.Levels[1].Name, "One")
    T.Equal(cat.Levels[2].Name, "Two")
    T.Equal(cat.Levels[3].Name, "Three")
    T.Equal(cat.LevelBySeq(2).Name, "Two")
    T.Equal(cat.LevelBySeq(9), "", "없는 seq 는 빈 문자열이어야 합니다")
}
T.Case("Levels 는 seq 오름차순이다", "F-040", CaseLevelsSortedBySeq)

; ------------------------------------------------------------------------------
; 2. 수신자 그룹 조회 (계약 3~5)
; ------------------------------------------------------------------------------

CaseGroupEmailsOrderAndDisabled() {
    cat := OneLevel([Fx.Item("1", "G", "I", "G1")], [
        Fx.Rcpt("G1", "a@corp.example", "A"),
        Fx.Rcpt("G1", "skip@corp.example", "S", "0"),
        Fx.Rcpt("G1", "b@corp.example", "B")
    ])
    T.ArrayEqual(cat.GroupEmails("G1"), ["a@corp.example", "b@corp.example"],
        "비활성 주소를 제외하고 파일 순서를 유지해야 합니다")
}
T.Case("GroupEmails 는 비활성을 빼고 순서를 지킨다", "F-041", CaseGroupEmailsOrderAndDisabled)

CaseGroupEmailsDedup() {
    cat := OneLevel([Fx.Item("1", "G", "I", "G1")], [
        Fx.Rcpt("G1", "a@corp.example"),
        Fx.Rcpt("G1", "A@CORP.EXAMPLE"),
        Fx.Rcpt("G1", "b@corp.example")
    ])
    T.Equal(cat.GroupEmails("G1").Length, 2, "같은 그룹 내 중복 주소를 한 번만 돌려줘야 합니다")
}
T.Case("GroupEmails 는 그룹 내 중복을 제거한다", "F-041", CaseGroupEmailsDedup)

CaseLookupsCaseInsensitive() {
    cat := Fx.Standard()
    T.True(cat.HasGroup("emailto1"), "HasGroup 이 대소문자를 구분했습니다")
    T.True(cat.HasGroup("EmailTo1"))
    T.False(cat.HasGroup("NOPE"))
    T.Equal(cat.BodyById("body1").BodyId, "BODY1", "BodyById 가 대소문자를 구분했습니다")
    T.Equal(cat.NameForEmail("APPROVER1@CORP.EXAMPLE"), "Approver 1", "NameForEmail 이 대소문자를 구분했습니다")
    T.Equal(cat.NameForEmail("nobody@corp.example"), "")
    T.True(IsObject(cat.FindMenuRow(1, "request a", "Item A")), "FindMenuRow 가 대소문자를 구분했습니다")
}
T.Case("식별자 조회는 대소문자를 무시한다", "F-041", CaseLookupsCaseInsensitive)

; ------------------------------------------------------------------------------
; 3. 메뉴 구조 — ★ 누름 횟수마다 따로다 (DEC-10)
; ------------------------------------------------------------------------------

CaseLevel1Order() {
    cat := Fx.Standard()
    T.ArrayEqual(cat.Level1Names(1), ["Request A", "Request B"],
        "처음 등장한 순서를 지키고 [sep] 을 빼야 합니다")
}
T.Case("Level1Names 는 등장 순서를 지키고 구분선을 뺀다", "F-042", CaseLevel1Order)

; ★ 이것이 DEC-10 의 핵심이다. 팀원은 1번을 결재가 아닌 다른 용도로 쓴다.
CaseMenusAreSeparatePerSeq() {
    cat := Catalog([Fx.Level("1", "Approval"), Fx.Level("2", "Customer reply")], [
        Fx.Item("1", "Billing", "Item A", "G1"),
        Fx.Item("2", "Customer", "Quote inquiry", "G2"),
        Fx.Item("2", "Customer", "Delivery notice", "G2")
    ], [Fx.Rcpt("G1", "a@corp.example"), Fx.Rcpt("G2", "b@corp.example")], [])

    T.ArrayEqual(cat.Level1Names(1), ["Billing"],
        "★ 1번 누름 메뉴에 2번 누름의 1단 메뉴가 섞였습니다")
    T.ArrayEqual(cat.Level1Names(2), ["Customer"],
        "★ 2번 누름 메뉴에 1번 누름의 1단 메뉴가 섞였습니다")

    T.Equal(cat.ItemsInGroup(1, "Billing").Length, 1)
    T.Equal(cat.ItemsInGroup(2, "Customer").Length, 2)
    T.Equal(cat.ItemsInGroup(1, "Customer").Length, 0,
        "★ 다른 누름 횟수의 항목이 보입니다")
    T.ArrayEqual(cat.Level1Names(9), [], "없는 누름 횟수는 빈 메뉴여야 합니다")
}
T.Case("★ 메뉴는 누름 횟수마다 통째로 따로다", "F-042", CaseMenusAreSeparatePerSeq)

CaseSameNameDifferentSeqIsFine() {
    cat := Catalog([Fx.Level("1", "A"), Fx.Level("2", "B")], [
        Fx.Item("1", "Billing", "Item A", "G1", "", "BODY1"),
        Fx.Item("2", "Billing", "Item A", "G2", "", "BODY2")
    ], [Fx.Rcpt("G1", "approver1@corp.example"), Fx.Rcpt("G2", "approver2@corp.example")],
       [Fx.Body("BODY1", "x", "x.html"), Fx.Body("BODY2", "y", "y.html")])

    r1 := cat.FindMenuRow(1, "Billing", "Item A")
    r2 := cat.FindMenuRow(2, "Billing", "Item A")
    T.True(IsObject(r1) && IsObject(r2))
    T.ArrayEqual(Emails(cat.BuildComposeDraft(r1).To), ["approver1@corp.example"])
    T.ArrayEqual(Emails(cat.BuildComposeDraft(r2).To), ["approver2@corp.example"])
    T.True(cat.Validate().IsValid,
        "같은 메뉴 이름이 다른 누름 횟수에 있는 것을 중복으로 봤습니다")
}
T.Case("같은 메뉴 이름이 다른 누름 횟수에 있어도 된다", "F-042", CaseSameNameDifferentSeqIsFine)

; ★ 칸 값에 "||" 가 있어도 다른 줄을 중복(오류 6)으로 막지 않는다
CaseBarsInNamesAreNotDuplicates() {
    cat := Catalog([Fx.Level("1", "A")], [
        Fx.Item("1", "X||Y", "Z", "G1", "", "BODY1"),
        Fx.Item("1", "X", "Y||Z", "G1", "", "BODY1")
    ], [Fx.Rcpt("G1", "approver1@corp.example")], [Fx.Body("BODY1", "x", "x.html")])
    v := cat.Validate()
    T.True(v.IsValid, "★ 다른 두 메뉴를 중복으로 막았습니다: " . v.Report())
}
T.Case("★ 칸 값의 || 때문에 다른 메뉴를 중복으로 막지 않는다", "F-042", CaseBarsInNamesAreNotDuplicates)

CaseControlCharsInNamesAreNotDuplicates() {
    cat := Catalog([Fx.Level("1", "A")], [
        Fx.Item("1", "X" . Chr(30) . "Y", "Z", "G1", "", "BODY1"),
        Fx.Item("1", "X", "Y" . Chr(30) . "Z", "G1", "", "BODY1")
    ], [Fx.Rcpt("G1", "approver1@corp.example")], [Fx.Body("BODY1", "x", "x.html")])
    v := cat.Validate()
    T.True(v.IsValid, "★ 다른 두 메뉴를 중복으로 막았습니다: " . v.Report())
}
T.Case("★ 칸 값의 제어문자 때문에 다른 메뉴를 중복으로 막지 않는다", "F-042", CaseControlCharsInNamesAreNotDuplicates)

CaseEmptyGroupHidden() {
    cat := OneLevel([
        Fx.Item("1", "Shown", "A", "G1"),
        Fx.Item("1", "Hidden", "B", "G1", "", "", "0"),
        Fx.Item("1", "Hidden", "C", "G1", "", "", "0")
    ], [Fx.Rcpt("G1", "a@corp.example")])
    T.ArrayEqual(cat.Level1Names(1), ["Shown"], "하위가 전부 비활성인 1단은 빠져야 합니다")
}
T.Case("하위가 전부 비활성인 1단 그룹은 숨는다", "F-042", CaseEmptyGroupHidden)

CaseSeparatorCleanup() {
    cat := OneLevel([
        Fx.ItemSep("1", "G"),
        Fx.Item("1", "G", "A", "G1"),
        Fx.ItemSep("1", "G"),
        Fx.ItemSep("1", "G"),
        Fx.Item("1", "G", "B", "G1"),
        Fx.ItemSep("1", "G")
    ], [Fx.Rcpt("G1", "a@corp.example")])
    items := cat.ItemsInGroup(1, "G")
    T.False(items[1].IsSeparator, "맨 앞 구분선이 남았습니다")
    T.False(items[items.Length].IsSeparator, "맨 뒤 구분선이 남았습니다")
    seps := 0
    for it in items {
        if it.IsSeparator
            seps++
    }
    T.Equal(seps, 1, "연속 중복 구분선이 정리되지 않았습니다")
}
T.Case("구분선은 앞뒤·연속 중복이 정리된다", "F-042", CaseSeparatorCleanup)

; ------------------------------------------------------------------------------
; 4. 토큰 전개 (계약 9~12)
; ------------------------------------------------------------------------------

CaseExpandGroupsInOrder() {
    cat := Fx.Standard()
    r := cat.ExpandTokens("Team_A;Common_1")
    T.ArrayEqual(Emails(r.Emails),
        ["member.a1@corp.example", "approver1@corp.example", "reviewer1@corp.example"],
        "전개 순서가 토큰 순서를 따라야 합니다")
    T.Equal(r.Unknown.Length, 0)
}
T.Case("ExpandTokens 는 그룹을 순서대로 펼친다", "F-043", CaseExpandGroupsInOrder)

CaseExpandDedup() {
    cat := Fx.Standard()
    r := cat.ExpandTokens("EmailTo1;Common_1")
    T.Equal(r.Emails.Length, 2, "EmailTo1 과 Common_1 이 공유하는 주소를 중복 포함했습니다")
    T.True(HasEmail(r.Emails, "approver1@corp.example"))
    T.True(HasEmail(r.Emails, "reviewer1@corp.example"))
}
T.Case("ExpandTokens 는 대소문자 무시로 중복을 제거한다", "F-043", CaseExpandDedup)

CaseExpandUnknownCollected() {
    cat := Fx.Standard()
    r := cat.ExpandTokens("Team_A;Team_ZZ;또다른것")
    T.Equal(r.Emails.Length, 1)
    T.Equal(r.Unknown.Length, 2, "모르는 토큰을 모아야 합니다")
    T.True(HasEmail(r.Unknown, "Team_ZZ"))
}
T.Case("ExpandTokens 는 모르는 토큰을 던지지 않고 모은다", "F-043", CaseExpandUnknownCollected)

CaseExpandMixesLiteralEmail() {
    cat := Fx.Standard()
    r := cat.ExpandTokens("direct@corp.example;Team_A")
    T.ArrayEqual(Emails(r.Emails), ["direct@corp.example", "member.a1@corp.example"])
    T.Equal(r.Unknown.Length, 0, "리터럴 이메일을 모르는 토큰으로 처리했습니다")
}
T.Case("ExpandTokens 는 리터럴 이메일과 그룹을 섞어 받는다", "F-043", CaseExpandMixesLiteralEmail)

CaseExpandEmpty() {
    cat := Fx.Standard()
    r := cat.ExpandTokens("   ")
    T.Equal(r.Emails.Length, 0)
    T.Equal(r.Unknown.Length, 0)
}
T.Case("빈 셀 전개는 빈 결과", "F-043", CaseExpandEmpty)

; ------------------------------------------------------------------------------
; 5. ★ BuildComposeDraft — 행이 적은 대로 나온다 (DEC-10)
; ------------------------------------------------------------------------------

CaseDraftToFromRow() {
    cat := Fx.Standard()
    d := cat.BuildComposeDraft(cat.FindMenuRow(1, "Request A", "Item A"))
    T.ArrayEqual(Emails(d.To), ["approver1@corp.example"], "To 는 행의 to_groups 입니다")
    T.True(d.IsSendable)
}
T.Case("To 는 행의 to_groups 에서 온다", "F-044", CaseDraftToFromRow)

; ★ 단계를 보지 않는다는 것을 직접 확인한다.
;   같은 seq 의 두 행이 서로 다른 받는 사람을 가질 수 있어야 한다.
CaseRowsInSameSeqCanDiffer() {
    cat := OneLevel([
        Fx.Item("1", "G", "Plain", "TO_A"),
        Fx.Item("1", "G", "To someone else", "TO_B")
    ], [Fx.Rcpt("TO_A", "a@corp.example"), Fx.Rcpt("TO_B", "b@corp.example")])

    T.ArrayEqual(Emails(cat.BuildComposeDraft(cat.FindMenuRow(1, "G", "Plain")).To),
        ["a@corp.example"])
    T.ArrayEqual(Emails(cat.BuildComposeDraft(cat.FindMenuRow(1, "G", "To someone else")).To),
        ["b@corp.example"],
        "★ 같은 단계의 두 행이 서로 다른 받는 사람을 가질 수 없습니다")
}
T.Case("★ 같은 단계 안에서도 행마다 받는 사람이 다를 수 있다", "F-044", CaseRowsInSameSeqCanDiffer)

CaseDraftCcOrderFollowsCell() {
    cat := OneLevel([Fx.Item("1", "G", "I", "TO", "ADD;ROW")], [
        Fx.Rcpt("TO", "to@corp.example"),
        Fx.Rcpt("ADD", "add@corp.example"),
        Fx.Rcpt("ROW", "row@corp.example")
    ])
    d := cat.BuildComposeDraft(cat.FindMenuRow(1, "G", "I"))
    T.ArrayEqual(Emails(d.Cc), ["add@corp.example", "row@corp.example"],
        "Cc 순서는 셀에 적힌 토큰 순서를 따라야 합니다")
}
T.Case("Cc 순서는 셀에 적은 순서다", "F-044", CaseDraftCcOrderFollowsCell)

CaseDraftCcMinusTo() {
    cat := OneLevel([Fx.Item("1", "G", "I", "TO", "TO;ROWCC")], [
        Fx.Rcpt("TO", "shared@corp.example"),
        Fx.Rcpt("ROWCC", "row@corp.example")
    ])
    d := cat.BuildComposeDraft(cat.FindMenuRow(1, "G", "I"))
    T.ArrayEqual(Emails(d.To), ["shared@corp.example"])
    T.ArrayEqual(Emails(d.Cc), ["row@corp.example"], "To 에 있는 주소가 Cc 에 남았습니다")
}
T.Case("To 에 있는 주소는 Cc 에서 빠진다", "F-044", CaseDraftCcMinusTo)

CaseDraftCcMinusToCaseInsensitive() {
    cat := OneLevel([Fx.Item("1", "G", "I", "TO", "SHOUT")], [
        Fx.Rcpt("TO", "mixed@corp.example"),
        Fx.Rcpt("SHOUT", "MIXED@CORP.EXAMPLE")
    ])
    d := cat.BuildComposeDraft(cat.FindMenuRow(1, "G", "I"))
    T.Equal(d.Cc.Length, 0, "대소문자만 다른 중복이 Cc 에 남았습니다")
}
T.Case("To 와 Cc 중복 제거는 대소문자를 무시한다", "F-044", CaseDraftCcMinusToCaseInsensitive)

; ★★ 이관이 옛 동작을 그대로 재현하는지 (SPEC.md §8)
CaseMigrationEquivalence() {
    cat := Fx.Standard()

    ; 1번 누름: To = Approver 1 -> Approver 1 주소가 Common_1 참조에 있어도 Cc 에서 자동 제외
    req1 := cat.BuildComposeDraft(cat.FindMenuRow(1, "Request A", "Item A"))
    T.ArrayEqual(Emails(req1.To), ["approver1@corp.example"])
    T.False(HasEmail(req1.Cc, "approver1@corp.example"),
        "1번 누름에서 Approver 1 이 To 와 Cc 에 동시에 들어갔습니다")

    ; 2번 누름: To = Approver 2 -> Approver 1 주소가 Cc 에 남아야 한다
    req2 := cat.BuildComposeDraft(cat.FindMenuRow(2, "Request A", "Item A"))
    T.ArrayEqual(Emails(req2.To), ["approver2@corp.example"])
    T.True(HasEmail(req2.Cc, "approver1@corp.example"),
        "2번 누름에서 Approver 1 이 Cc 에 들어가지 않았습니다")

    ; DEC-02: 2번 누름의 모든 행이 Approver 1 을 참조한다 (팀별로 갈리지 않는다)
    reqB2 := cat.BuildComposeDraft(cat.FindMenuRow(2, "Request B", "Item C"))
    T.True(HasEmail(reqB2.Cc, "approver1@corp.example"),
        "DEC-02 통일 규칙이 Team B 에 적용되지 않았습니다")

    reqB1 := cat.BuildComposeDraft(cat.FindMenuRow(1, "Request B", "Item C"))
    T.False(HasEmail(reqB1.Cc, "approver1@corp.example"))
}
T.Case("이관 동치성: 누름 횟수에 따라 수신자가 달라진다", "F-045", CaseMigrationEquivalence)

CaseDraftBodyNone() {
    cat := Fx.Standard()
    d := cat.BuildComposeDraft(cat.FindMenuRow(3, "Request A", "Item A"))
    T.False(d.HasBody, "NONE 은 본문을 붙이지 않는다는 뜻입니다")
    T.Equal(d.BodyFileName, "")
    T.Equal(d.MissingBodyId, "")
}
T.Case("body_id = NONE 이면 본문을 비운다", "F-046", CaseDraftBodyNone)

CaseDraftBodyFromRow() {
    cat := Fx.Standard()
    d := cat.BuildComposeDraft(cat.FindMenuRow(1, "Request A", "Item A"))
    T.Equal(d.BodyId, "BODY1")
    T.Equal(d.BodyFileName, "body1.html", "본문 파일명을 채워야 합니다 (L1 은 파일을 읽지 않음)")
}
T.Case("본문은 행에서 오고 파일명이 채워진다", "F-046", CaseDraftBodyFromRow)

; ★ 물려받기를 버린 이유가 된 실제 결함의 재발 방지.
;   "Insert Body 2" 버튼은 1번 누름에서도 본문 2 를 넣어야 한다.
CaseBodyDoesNotFollowTheLevel() {
    cat := Catalog([Fx.Level("1", "MenuGroup1"), Fx.Level("2", "MenuGroup2")], [
        Fx.Item("1", "Billing", "Item A", "G1", "", "BODY1"),
        Fx.Act("1", "Tools", "Insert Body 2", "pastesnippet", "", "BODY2"),
        Fx.Item("2", "Billing", "Item A", "G2", "", "BODY2"),
        Fx.Act("2", "Tools", "Insert Body 1", "pastesnippet", "", "BODY1")
    ], [Fx.Rcpt("G1", "approver1@corp.example"), Fx.Rcpt("G2", "approver2@corp.example")],
       [Fx.Body("BODY1", "HTML Body 1", "body1.html"), Fx.Body("BODY2", "HTML Body 2", "body2.html")])

    d1 := cat.BuildComposeDraft(cat.FindMenuRow(1, "Tools", "Insert Body 2"))
    T.Equal(d1.BodyId, "BODY2",
        "★ 1번 누름의 'Insert Body 2' 이 본문 1 을 집었습니다. 버튼 이름과 동작이 다릅니다")

    d2 := cat.BuildComposeDraft(cat.FindMenuRow(2, "Tools", "Insert Body 1"))
    T.Equal(d2.BodyId, "BODY1",
        "★ 2번 누름의 'Insert Body 1' 이 본문 2 를 집었습니다")
}
T.Case("★ 본문은 단계를 따라가지 않는다 (버튼 이름대로 동작)", "F-046", CaseBodyDoesNotFollowTheLevel)

CaseDraftMissingBody() {
    cat := Fx.Standard()
    d := cat.BuildComposeDraft(Fx.Item("1", "Request A", "Item A", "EmailTo1", "", "B99"))
    T.Equal(d.MissingBodyId, "B99", "없는 body_id 를 보고해야 합니다")
    T.False(d.HasBody)
}
T.Case("없는 body_id 는 MissingBodyId 에 담긴다", "F-046", CaseDraftMissingBody)

CaseDraftPathAndLevelName() {
    cat := Fx.Standard()
    d := cat.BuildComposeDraft(cat.FindMenuRow(1, "Request A", "Item A"))
    T.Equal(d.MenuPath, "Request A > Item A")
    T.Equal(d.LevelName, "MenuGroup1", "표시용 단계 이름을 seq 로 찾아야 합니다")
    T.Equal(d.UsedOverrides.Length, 0, "물려받기가 없으므로 예외도 없습니다")
}
T.Case("MenuPath 와 단계 이름을 채운다", "F-047", CaseDraftPathAndLevelName)

CaseDraftUnknownTokens() {
    cat := Fx.Standard()
    ; 주소가 없는 그룹 이름은 "주소가 필요한 그룹", 칸에 맞지 않는 글자는 UnknownTokens
    d := cat.BuildComposeDraft(Fx.Item("1", "Request A", "Item Z", "EmailTo1", "Team_ZZ", "", "1", "", "not-an-address"))
    T.True(HasEmail(d.PendingGroups, "Team_ZZ"), "주소 없는 그룹을 PendingGroups 에 보고해야 합니다")
    T.True(HasEmail(d.UnknownTokens, "not-an-address"), "주소 칸의 주소 아닌 글자를 보고해야 합니다")
    T.False(HasEmail(d.UnknownTokens, "Team_ZZ"), "주소 필요 그룹은 모르는 항목이 아닙니다")
}
T.Case("모르는 토큰은 던지지 않고 draft 에 보고한다", "F-047", CaseDraftUnknownTokens)

CaseDraftIsPure() {
    cat := Fx.Standard()
    lvRow := cat.FindMenuRow(2, "Request A", "Item A")
    a := cat.BuildComposeDraft(lvRow)
    b := cat.BuildComposeDraft(lvRow)
    T.ArrayEqual(Emails(a.To), Emails(b.To), "두 번 호출 결과가 다릅니다")
    T.ArrayEqual(Emails(a.Cc), Emails(b.Cc), "두 번 호출 결과가 다릅니다")
    T.Equal(cat.Levels.Length, 3)
    T.Equal(cat.MenuRows.Length, 12)
    T.ArrayEqual(cat.GroupEmails("Common_1"), ["approver1@corp.example", "reviewer1@corp.example"])
}
T.Case("BuildComposeDraft 는 순수 함수다", "F-048", CaseDraftIsPure)

; ------------------------------------------------------------------------------
; 6. 검증 (계약 26~36)
; ------------------------------------------------------------------------------

ValidateOf(levels, items, rcpts, bodies) {
    return Catalog(levels, items, rcpts, bodies).Validate()
}

HasErrorContaining(result, needle) {
    for e in result.Errors {
        if InStr(e, needle)
            return true
    }
    return false
}

HasWarningContaining(result, needle) {
    for w in result.Warnings {
        if InStr(w, needle)
            return true
    }
    return false
}

CaseValidStandard() {
    v := Fx.Standard().Validate()
    T.True(v.IsValid, "표준 자료가 유효하지 않습니다: " . v.Report())
}
T.Case("표준 자료는 유효하다", "F-050", CaseValidStandard)

CaseValidateNoLevels() {
    v := ValidateOf([], [Fx.Item("1", "G", "I", "G1")], [Fx.Rcpt("G1", "a@corp.example")], [])
    T.False(v.IsValid, "결재 단계가 없는데 통과했습니다")
}
T.Case("결재 단계가 없으면 오류", "F-050", CaseValidateNoLevels)

CaseValidateDuplicateSeq() {
    v := ValidateOf([Fx.Level("1", "A"), Fx.Level("1", "B")],
        [Fx.Item("1", "G", "I", "G1")], [Fx.Rcpt("G1", "a@corp.example")], [])
    T.False(v.IsValid)
    T.True(HasErrorContaining(v, "중복"), "seq 중복 오류가 없습니다: " . v.Report())
}
T.Case("seq 중복은 오류", "F-050", CaseValidateDuplicateSeq)

CaseValidateSeqGap() {
    v := ValidateOf([Fx.Level("1", "A"), Fx.Level("3", "C")],
        [Fx.Item("1", "G", "I", "G1"), Fx.Item("3", "G", "I", "G1")],
        [Fx.Rcpt("G1", "a@corp.example")], [])
    T.False(v.IsValid)
    T.True(HasErrorContaining(v, "2"), "빠진 번호를 알려야 합니다: " . v.Report())
}
T.Case("seq 가 1,3 이면 빠진 번호를 알린다", "F-050", CaseValidateSeqGap)

; ★ 메뉴 행이 없는 번호를 가리키면 그 메뉴는 열 수 없다. 조용히 묻히면 안 된다.
CaseValidateOrphanMenuSeq() {
    v := ValidateOf([Fx.Level("1", "A")],
        [Fx.Item("1", "G", "I", "G1"), Fx.Item("2", "G", "J", "G1")],
        [Fx.Rcpt("G1", "a@corp.example")], [])
    T.False(v.IsValid, "menuLevel_current.tsv 에 없는 seq 를 가진 메뉴 행이 통과했습니다")
    T.True(HasErrorContaining(v, "menuLevel_current.tsv"), v.Report())
}
T.Case("★ menuLevel_current.tsv 에 없는 누름 횟수의 메뉴는 오류", "F-050", CaseValidateOrphanMenuSeq)

CaseValidateUnusedLevelIsWarning() {
    v := ValidateOf([Fx.Level("1", "A"), Fx.Level("2", "Unused level")],
        [Fx.Item("1", "G", "I", "G1")], [Fx.Rcpt("G1", "a@corp.example")], [])
    T.True(v.IsValid, "메뉴가 없는 단계는 경고여야 합니다: " . v.Report())
    T.True(HasWarningContaining(v, "Unused level"),
        "Z 를 그만큼 눌러도 빈 메뉴가 나온다는 것을 알려야 합니다: " . v.Report())
}
T.Case("메뉴가 없는 결재 단계는 경고", "F-054", CaseValidateUnusedLevelIsWarning)

; ★ 1.5.1: 주소가 없는 그룹 이름은 오류가 아니라 "주소가 필요한 그룹" 경고다 (메뉴를 먼저 짜고 주소는
;   나중에 넣는다 - D4 · D16). 오타일 수 있으므로 비슷한 이름을 함께 알린다.
CaseValidateUnknownGroupSuggests() {
    v := ValidateOf([Fx.Level("1", "A")],
        [Fx.Item("1", "G", "I", "Team_A", "Team_ZZ")],
        [Fx.Rcpt("Team_A", "team.a@corp.example")], [])
    T.True(v.IsValid, "주소 필요 그룹은 막지 않습니다: " . v.Report())
    T.True(HasWarningContaining(v, "Team_ZZ"), "주소 필요 그룹을 경고해야 합니다: " . v.Report())
    T.True(HasWarningContaining(v, "Team_A"), "유사 이름을 추천해야 합니다: " . v.Report())
}
T.Case("모르는 그룹은 주소 필요 그룹 경고이고 유사 이름을 추천한다", "F-051", CaseValidateUnknownGroupSuggests)

CaseSuggestGroup() {
    cat := Fx.Standard()
    T.Equal(cat.SuggestGroup("Team_ZZ"), "Team_A")
    T.Equal(cat.SuggestGroup("emailto_1"), "EmailTo1")
    T.Equal(cat.SuggestGroup("전혀다른이름입니다"), "", "너무 멀면 추천하지 않아야 합니다")
}
T.Case("SuggestGroup 은 가까운 이름만 추천한다", "F-051", CaseSuggestGroup)

CaseValidateDuplicateMenuItem() {
    v := ValidateOf([Fx.Level("1", "A")], [
        Fx.Item("1", "G", "SameName", "G1"),
        Fx.Item("1", "G", "SameName", "G1")
    ], [Fx.Rcpt("G1", "a@corp.example")], [])
    T.False(v.IsValid)
    T.True(HasErrorContaining(v, "SameName"))
}
T.Case("같은 누름 횟수·1단 안의 2단 중복은 오류", "F-050", CaseValidateDuplicateMenuItem)

CaseValidateUnsafeBodyPath() {
    v := ValidateOf([Fx.Level("1", "A")], [Fx.Item("1", "G", "I", "G1", "", "BODY1")],
        [Fx.Rcpt("G1", "a@corp.example")],
        [Fx.Body("BODY1", "x", "..\\..\\evil.html")])
    T.False(v.IsValid)
    T.True(HasErrorContaining(v, "경로") || HasErrorContaining(v, "evil"),
        "안전하지 않은 경로를 거부해야 합니다: " . v.Report())
}
T.Case("안전하지 않은 본문 경로는 오류", "F-052", CaseValidateUnsafeBodyPath)

CaseValidateBadEmail() {
    v := ValidateOf([Fx.Level("1", "A")], [Fx.Item("1", "G", "I", "G1")],
        [Fx.Rcpt("G1", "not-an-email")], [])
    T.False(v.IsValid)
    T.True(HasErrorContaining(v, "not-an-email"))
}
T.Case("유효하지 않은 이메일은 오류", "F-052", CaseValidateBadEmail)

; ★ 가장 중요한 검사
CaseValidateEmptyToIsError() {
    v := ValidateOf([Fx.Level("1", "A")], [Fx.Item("1", "G", "I", "")],
        [Fx.Rcpt("G1", "a@corp.example")], [])
    T.False(v.IsValid, "받는 사람이 없는 전달 행이 통과했습니다")
    T.True(HasErrorContaining(v, "To") || HasErrorContaining(v, "받는"),
        "To 가 비었다는 오류가 있어야 합니다: " . v.Report())
}
T.Case("전달 행의 To 가 비면 오류", "F-053", CaseValidateEmptyToIsError)

; 전달이 아닌 행은 수신자를 쓰지 않는다. 비었다고 막으면 안 된다.
CaseValidateNonForwardNeedsNoRecipient() {
    v := ValidateOf([Fx.Level("1", "A")], [
        Fx.Item("1", "G", "전달", "G1"),
        Fx.Act("1", "Tools", "Portal", "openurl", "https://example.com"),
        Fx.Act("1", "Tools", "Template", "pastesnippet", "", "BODY1")
    ], [Fx.Rcpt("G1", "a@corp.example")], [Fx.Body("BODY1", "x", "x.html")])
    T.True(v.IsValid,
        "수신자를 쓰지 않는 동작을 '받는 사람 없음' 으로 막았습니다: " . v.Report())
}
T.Case("★ 전달이 아닌 행은 받는 사람이 없어도 된다", "F-053", CaseValidateNonForwardNeedsNoRecipient)

CaseValidateMissingBodyIsError() {
    v := ValidateOf([Fx.Level("1", "A")], [Fx.Item("1", "G", "I", "G1", "", "B99")],
        [Fx.Rcpt("G1", "a@corp.example")], [Fx.Body("BODY1", "x", "b.html")])
    T.False(v.IsValid)
    T.True(HasErrorContaining(v, "B99"))
}
T.Case("없는 body_id 는 오류", "F-052", CaseValidateMissingBodyIsError)

CaseValidateUnusedAreWarnings() {
    v := ValidateOf([Fx.Level("1", "A")], [Fx.Item("1", "G", "I", "G1", "", "BODY1")], [
        Fx.Rcpt("G1", "a@corp.example"),
        Fx.Rcpt("UNUSED", "unused@corp.example")
    ], [
        Fx.Body("BODY1", "x", "b.html"),
        Fx.Body("B_UNUSED", "y", "y.html")
    ])
    T.True(v.IsValid, "참조되지 않는 것은 경고여야 합니다: " . v.Report())
    T.True(HasWarningContaining(v, "UNUSED"), "쓰이지 않는 그룹을 경고해야 합니다")
    T.True(HasWarningContaining(v, "B_UNUSED"), "쓰이지 않는 본문을 경고해야 합니다")
}
T.Case("참조되지 않는 그룹·본문은 경고일 뿐이다", "F-054", CaseValidateUnusedAreWarnings)

CaseValidateErrorNamesFileAndLine() {
    v := ValidateOf([Fx.Level("1", "A")], [Fx.Item("1", "G", "I", "G1", "", "", "1", "boss@corp")],
        [Fx.Rcpt("G1", "a@corp.example")], [])
    T.False(v.IsValid)
    T.True(HasErrorContaining(v, "menus_current.tsv"), "오류에 파일명이 있어야 합니다: " . v.Report())
}
T.Case("오류 메시지에 파일명이 들어간다", "F-055", CaseValidateErrorNamesFileAndLine)

; ★ 메뉴 이름은 팝업과 같은 규칙으로 같다/다르다 (Catalog.MenuNameSense = "Locale").
;   Windows 메뉴는 Ä · ä, Straße · STRASSE 를 한 항목으로 합친다 - 검증이 둘을 다른 메뉴로 보면
;   팝업에는 하나만 남아, 누른 메뉴와 다른 줄의 받는 사람으로 초안이 만들어진다.
CaseMenuNamesCompareLikeThePopup() {
    grp := [Fx.Rcpt("G1", "a@corp.example"), Fx.Rcpt("G2", "b@corp.example")]
    for pair in [["Ä", "ä"], ["Straße", "STRASSE"], ["Ω", "ω"]] {
        v := ValidateOf([Fx.Level("1", "A")], [Fx.Item("1", "G", pair[1], "G1"), Fx.Item("1", "G", pair[2], "G2")], grp, [])
        T.False(v.IsValid, "★ 팝업에서 하나로 합쳐지는 두 2단 이름을 받았습니다: " . pair[1] . " / " . pair[2])
    }
    ; 1단 이름도: 대소문자만 다른 두 1단은 한 묶음이다 (팝업도 하나로 그린다)
    cat := Catalog([Fx.Level("1", "A")], [Fx.Item("1", "Ä", "x", "G1"), Fx.Item("1", "ä", "y", "G2")], grp, [])
    T.Equal(cat.Level1Names(1).Length, 1, "★ 팝업에서 하나로 합쳐지는 1단 이름을 둘로 셉니다")
    T.Equal(cat.ItemsInGroup(1, "Ä").Length, 2, "합쳐진 1단 아래 두 줄이 모두 보여야 합니다")
    T.True(IsObject(cat.FindMenuRow(1, "ä", "Y")))
    ; 진짜 다른 이름은 그대로 둘
    v2 := ValidateOf([Fx.Level("1", "A")], [Fx.Item("1", "G", "A", "G1"), Fx.Item("1", "G", "Å", "G2")], grp, [])
    T.True(v2.IsValid, "다른 이름을 중복으로 막았습니다: " . v2.Report())
}
T.Case("★ 메뉴 이름은 팝업과 같은 규칙으로 비교한다 (Ä · ä · ß)", "F-055", CaseMenuNamesCompareLikeThePopup)

; ------------------------------------------------------------------------------
; 7. 통계
; ------------------------------------------------------------------------------

CaseStats() {
    s := Fx.Standard().Stats()
    T.Equal(s.LevelCount, 3)
    T.Equal(s.Level1Count, 6, "1단 메뉴 수는 단계마다 2개씩 = 6개입니다")
    T.Equal(s.ActionableCount, 9, "실행 가능한 행은 단계마다 3개씩 = 9개입니다")
    T.Equal(s.BodyCount, 2)
    T.True(s.GroupCount >= 4)
}
T.Case("Stats 가 현재 규모를 돌려준다", "F-056", CaseStats)

; ------------------------------------------------------------------------------
; 8. 회귀 방지 — 검수가 찾았으나 위 사례들이 놓쳤던 것들
; ------------------------------------------------------------------------------

CaseReturnedArraysAreCopies() {
    cat := Fx.Standard()

    n := cat.Levels.Length
    cat.Levels.Push("오염")
    T.Equal(cat.Levels.Length, n, "Levels 가 내부 배열을 그대로 돌려줍니다")

    n := cat.GroupIds.Length
    cat.GroupIds.Push("오염")
    T.Equal(cat.GroupIds.Length, n, "GroupIds 가 내부 배열을 그대로 돌려줍니다")

    n := cat.Bodies.Length
    cat.Bodies.Push("오염")
    T.Equal(cat.Bodies.Length, n, "Bodies 가 내부 배열을 그대로 돌려줍니다")

    n := cat.MenuRows.Length
    cat.MenuRows.Push("오염")
    T.Equal(cat.MenuRows.Length, n, "MenuRows 가 내부 배열을 그대로 돌려줍니다")

    n := cat.Level1Names(1).Length
    cat.Level1Names(1).Push("오염")
    T.Equal(cat.Level1Names(1).Length, n, "Level1Names 가 내부 배열을 그대로 돌려줍니다")

    n := cat.RowsForSeq(1).Length
    cat.RowsForSeq(1).Push("오염")
    T.Equal(cat.RowsForSeq(1).Length, n, "RowsForSeq 가 내부 배열을 그대로 돌려줍니다")

    n := cat.GroupEmails("Common_1").Length
    cat.GroupEmails("Common_1").Push("오염@corp.example")
    T.Equal(cat.GroupEmails("Common_1").Length, n, "GroupEmails 가 내부 배열을 그대로 돌려줍니다")
}
T.Case("조회 결과를 바꿔도 스냅샷이 변하지 않는다", "F-080", CaseReturnedArraysAreCopies)

CaseInputArraysAreCopied() {
    inLevels := [Fx.Level("1", "L")]
    inItems := [Fx.Item("1", "G", "I", "G1")]
    inRcpts := [Fx.Rcpt("G1", "a@corp.example")]
    inBodies := []
    cat := Catalog(inLevels, inItems, inRcpts, inBodies)

    inItems.Push(Fx.Item("1", "G", "Added later", "G1"))
    inLevels.Push(Fx.Level("2", "Later on"))
    inRcpts.Push(Fx.Rcpt("G1", "later@corp.example"))

    T.Equal(cat.MenuRows.Length, 1, "생성 후 입력 메뉴 배열 변경이 스냅샷에 샜습니다")
    T.Equal(cat.Levels.Length, 1, "생성 후 입력 단계 배열 변경이 스냅샷에 샜습니다")
    T.Equal(cat.GroupEmails("G1").Length, 1, "생성 후 입력 수신자 배열 변경이 스냅샷에 샜습니다")
}
T.Case("생성자가 입력 배열을 복사한다", "F-080", CaseInputArraysAreCopied)

; ★ 이 사례가 없으면 seq 오타 하나로 앱이 멈춘다.
CaseSeqGapReportIsBounded() {
    started := A_TickCount
    v := ValidateOf([Fx.Level("1", "Valid"), Fx.Level("1000000", "Typo")],
        [Fx.Item("1", "G", "I", "G1")], [Fx.Rcpt("G1", "a@corp.example")], [])
    elapsed := A_TickCount - started

    T.False(v.IsValid, "비연속 seq 를 통과시켰습니다")
    T.True(v.Errors.Length <= 15,
        "빠진 번호 보고에 상한이 없습니다. 오류 " . v.Errors.Length . "건이 쌓였습니다")
    T.True(elapsed < 3000,
        "seq 간격 검사 시간이 입력 숫자 크기에 비례합니다 (" . elapsed . "ms)")
}
T.Case("거대한 seq 오타에도 검증이 유한 시간에 끝난다", "F-081", CaseSeqGapReportIsBounded)

CaseSeqGapStillReportsMissing() {
    v := ValidateOf([Fx.Level("1", "A"), Fx.Level("3", "C")],
        [Fx.Item("1", "G", "I", "G1")], [Fx.Rcpt("G1", "a@corp.example")], [])
    T.True(HasErrorContaining(v, "2"), "상한을 넣으면서 기본 보고가 사라졌습니다: " . v.Report())
}
T.Case("상한을 넣어도 빠진 번호는 여전히 알려준다", "F-081", CaseSeqGapStillReportsMissing)

CaseLevel1OrderUsesActiveRowsOnly() {
    ; X(비활성), Y(활성), X(활성) -> 계약상 [Y, X]
    cat := OneLevel([
        Fx.Item("1", "X", "Hidden", "G1", "", "", "0"),
        Fx.Item("1", "Y", "Shown", "G1"),
        Fx.Item("1", "X", "Shown", "G1")
    ], [Fx.Rcpt("G1", "a@corp.example")])
    T.ArrayEqual(cat.Level1Names(1), ["Y", "X"],
        "비활성 행을 걸러내기 전의 등장 순서를 썼습니다")
}
T.Case("Level1Names 순서는 활성 행 기준이다", "F-082", CaseLevel1OrderUsesActiveRowsOnly)

CaseLevelBySeqIgnoresInvalid() {
    cat := Catalog([Fx.Level("abc", "Bad seq"), Fx.Level("1", "Valid")],
        [Fx.Item("1", "G", "I", "G1")], [Fx.Rcpt("G1", "a@corp.example")], [])
    T.Equal(cat.LevelBySeq(0), "", "잘못된 seq 가 키 0 으로 등록됐습니다")
    T.Equal(cat.LevelBySeq(1).Name, "Valid")
}
T.Case("LevelBySeq 는 잘못된 seq 를 색인하지 않는다", "F-082", CaseLevelBySeqIgnoresInvalid)

CaseLevelBySeqFirstWins() {
    cat := Catalog([Fx.Level("1", "First"), Fx.Level("1", "Later")],
        [Fx.Item("1", "G", "I", "G1")], [Fx.Rcpt("G1", "a@corp.example")], [])
    T.Equal(cat.LevelBySeq(1).Name, "First",
        "seq 중복 시 나중 것이 이겼습니다. 그룹·본문과 규칙이 다릅니다")
}
T.Case("seq 중복 시 파일에서 먼저 나온 단계가 이긴다", "F-082", CaseLevelBySeqFirstWins)

CaseFindMenuRowSkipsSeparators() {
    cat := OneLevel([Fx.Item("1", "G", "Item", "G1"), Fx.ItemSep("1", "G")],
        [Fx.Rcpt("G1", "a@corp.example")])
    T.Equal(cat.FindMenuRow(1, "G", "[sep]"), "",
        "FindMenuRow 가 구분선 행을 돌려줍니다. 호출자가 그걸 실행할 수 있습니다")
    T.True(IsObject(cat.FindMenuRow(1, "G", "Item")))
}
T.Case("FindMenuRow 는 구분선을 돌려주지 않는다", "F-082", CaseFindMenuRowSkipsSeparators)

CaseNoZeroLineInLocation() {
    ; RowMapper 를 거치되 __line 을 주지 않으면 SourceLine 이 0 이다
    rawRow := RowMapper.Hydrate(MenuRow, Map(
        "seq", "1", "level1", "G", "level2", "I", "to_groups", "boss@corp"), "menus_current.tsv")
    v := Catalog([Fx.Level("1", "L")], [rawRow],
        [Fx.Rcpt("G1", "a@corp.example")], []).Validate()
    T.False(v.IsValid)
    T.False(InStr(v.Report(), "0행"), "위치 표시에 쓸모없는 '0행' 이 들어갔습니다: " . v.Report())
}
T.Case("행 번호를 모를 때 '0행' 을 쓰지 않는다", "F-083", CaseNoZeroLineInLocation)


; ==============================================================================
; Level1Entries - 팝업에 그릴 순서 (구분선 포함) (F-083)
;
; ★ 실제로 터진 일: 1단 구분선(level1=[sep])이 팝업에 안 나왔다. SPEC §5.2 가
;   규정하고, 설정 화면이 만들어 주고, MenuPresenter 에 그리는 가지까지 있는데,
;   Catalog 가 Level1Names 에서 구분선을 빼 버려서 그 가지가 한 번도 실행되지
;   않는 죽은 코드였다. 팝업 테스트는 "던지지 않는다" 만 봤기에 지나갔다.
; ==============================================================================

CaseLevel1EntriesKeepsSeparator() {
    cat := Fx.Standard()
    T.ArrayEqual(cat.Level1Entries(1), ["Request A", "[sep]", "Request B"],
        "★ 1단 구분선이 자리 그대로 들어 있어야 합니다")
    ; Level1Names 는 예전 그대로 - 검증과 집계가 그 수를 센다
    T.ArrayEqual(cat.Level1Names(1), ["Request A", "Request B"],
        "Level1Names 에는 구분선이 들어가면 안 됩니다")
}
T.Case("★ Level1Entries 는 1단 구분선을 그대로 준다", "F-083", CaseLevel1EntriesKeepsSeparator)

CaseLevel1EntriesDropsLeadingAndTrailing() {
    ; 앞뒤에 붙은 구분선은 빈 줄만 만든다
    cat := Catalog([Fx.Level("1", "L")], [
        Fx.GroupSep("1"),
        Fx.Item("1", "A", "Alpha", "EmailTo1"),
        Fx.GroupSep("1")
    ], [Fx.Rcpt("EmailTo1", "approver1@corp.example")], [])
    T.ArrayEqual(cat.Level1Entries(1), ["A"],
        "앞뒤 구분선이 남아 있습니다")
}
T.Case("앞뒤에 붙은 구분선은 뺀다", "F-083", CaseLevel1EntriesDropsLeadingAndTrailing)

CaseLevel1EntriesCollapsesRuns() {
    cat := Catalog([Fx.Level("1", "L")], [
        Fx.Item("1", "A", "Alpha", "EmailTo1"),
        Fx.GroupSep("1"),
        Fx.GroupSep("1"),
        Fx.GroupSep("1"),
        Fx.Item("1", "B", "Beta", "EmailTo1")
    ], [Fx.Rcpt("EmailTo1", "approver1@corp.example")], [])
    T.ArrayEqual(cat.Level1Entries(1), ["A", "[sep]", "B"],
        "연달아 붙은 구분선을 하나로 모으지 않았습니다")
}
T.Case("연달아 붙은 구분선은 하나로 모은다", "F-083", CaseLevel1EntriesCollapsesRuns)

CaseLevel1EntriesOnlySeparatorsIsEmpty() {
    ; 구분선만 있는 단계는 그릴 것이 없다. 빈 메뉴 경고가 그대로 나와야 한다.
    cat := Catalog([Fx.Level("1", "L")], [
        Fx.GroupSep("1"), Fx.GroupSep("1")
    ], [], [])
    T.ArrayEqual(cat.Level1Entries(1), [], "구분선뿐인데 그릴 것이 있다고 합니다")
    T.Equal(cat.Level1Names(1).Length, 0)
}
T.Case("구분선만 있는 단계는 빈 메뉴다", "F-083", CaseLevel1EntriesOnlySeparatorsIsEmpty)

CaseLevel1EntriesPerSeq() {
    ; 누름 횟수마다 따로다 (DEC-10)
    cat := Fx.Standard()
    for lv in cat.Levels {
        got := cat.Level1Entries(lv.Seq)
        T.True(got.Length >= 2, "누름 " . lv.Seq . " 에 그릴 것이 너무 적습니다")
        found := false
        for e in got {
            if (e = "[sep]")
                found := true
        }
        T.True(found, "★ 누름 " . lv.Seq . " 에 구분선이 빠졌습니다")
    }
    T.ArrayEqual(cat.Level1Entries(9), [], "없는 누름 횟수는 비어야 합니다")
}
T.Case("누름 횟수마다 따로 센다", "F-083", CaseLevel1EntriesPerSeq)

CaseLevel1EntriesIsACopy() {
    cat := Fx.Standard()
    n := cat.Level1Entries(1).Length
    cat.Level1Entries(1).Push("오염")
    T.Equal(cat.Level1Entries(1).Length, n, "내부 배열을 그대로 돌려줍니다")
}
T.Case("Level1Entries 는 사본을 준다", "F-083", CaseLevel1EntriesIsACopy)


; ------------------------------------------------------------------------------
; 꺼진 본문 행도 경로 검사를 받는가 (F-084)
;
; ★ 꺼져 있어도 설정 화면 목록에는 보이고, 거기서 그 경로에 파일을 쓸 수 있다.
;   예전에는 enabled=0 이면 검사를 그냥 지나갔다.
; ------------------------------------------------------------------------------

CaseDisabledBodyStillCheckedForPathEscape() {
    cat := Catalog([Fx.Level("1", "L")],
        [Fx.Item("1", "A", "Alpha", "EmailTo1")],
        [Fx.Rcpt("EmailTo1", "approver1@corp.example")],
        [Fx.Body("BODY1", "Valid", "BODY1.html"),
         Fx.Body("B99", "Disabled evil", "..\..\evil.html", "0")])

    res := cat.Validate()
    found := false
    for e in res.Errors {
        if (InStr(e, "안전하지 않은 본문 파일 경로") > 0)
            found := true
    }
    T.True(found, "★ 꺼진 행의 경로 이탈을 놓쳤습니다")
}
T.Case("★ 꺼진 본문 행도 경로 이탈을 잡는다", "F-084",
    CaseDisabledBodyStillCheckedForPathEscape)

; ==============================================================================
; 동작별 검사기가 실제 검증 경로에 걸려 있다 (CAT-ACT)
;
; ★★ 검수에서 나온 죽은 코드다. ActionRegistry 는 머리글에서 자기를 "검증·준비·
;    실행의 단일 진실 공급원" 이라고 밝혀 두었는데, **검증 쪽을 아무도 부르지
;    않았다.** Get(...).Validate 를 부르는 곳은 테스트 말고는 없었다. 그래서
;    "눌렀는데 아무 일도 안 일어난다" 가 되는 설정들이 통째로 빠져나갔다.
; ==============================================================================

CasePasteSnippetWithoutBodyIsRefused() {
    ; [오류 8] 은 빈 body_id 를 건너뛴다. 상용구 삽입에는 본문이 **있어야** 한다.
    v := ValidateOf([Fx.Level("1", "A")], [Fx.Act("1", "메뉴", "상용구", "pastesnippet")],
        [Fx.Rcpt("G1", "a@corp.example")], [])
    T.True(HasErrorContaining(v, "본문"),
        "★ 넣을 본문이 없는 상용구 삽입을 그냥 통과시켰습니다."
        . " 누르면 아무 일도 안 일어납니다:`n" . v.Report())
}
T.Case("★ 본문 없는 상용구 삽입을 막는다", "CAT-ACT",
    CasePasteSnippetWithoutBodyIsRefused)

CaseOpenUrlWithoutTargetIsRefused() {
    v := ValidateOf([Fx.Level("1", "A")], [Fx.Act("1", "메뉴", "주소 열기", "openurl")],
        [Fx.Rcpt("G1", "a@corp.example")], [])
    T.True(HasErrorContaining(v, "URL"),
        "★ 주소가 없는 URL 열기를 그냥 통과시켰습니다:`n" . v.Report())
}
T.Case("★ 주소 없는 URL 열기를 막는다", "CAT-ACT", CaseOpenUrlWithoutTargetIsRefused)

CaseOpenUrlWithABadSchemeIsRefused() {
    v := ValidateOf([Fx.Level("1", "A")],
        [Fx.Act("1", "메뉴", "주소 열기", "openurl", "www.example.com")],
        [Fx.Rcpt("G1", "a@corp.example")], [])
    T.True(HasErrorContaining(v, "http"),
        "★ http:// 가 없는 주소를 통과시켰습니다:`n" . v.Report())
}
T.Case("http:// 로 시작하지 않는 주소를 막는다", "CAT-ACT",
    CaseOpenUrlWithABadSchemeIsRefused)

CaseUnknownActionIsRefused() {
    v := ValidateOf([Fx.Level("1", "A")], [Fx.Act("1", "메뉴", "뭔가", "텔레파시")],
        [Fx.Rcpt("G1", "a@corp.example")], [])
    T.True(HasErrorContaining(v, "모르는 동작"),
        "★ 모르는 동작을 그냥 통과시켰습니다. 누르면 터집니다:`n" . v.Report())
    T.True(HasErrorContaining(v, "forward"),
        "쓸 수 있는 동작이 무엇인지 말하지 않습니다")
}
T.Case("★ 모르는 동작을 막고, 쓸 수 있는 것을 알려준다", "CAT-ACT",
    CaseUnknownActionIsRefused)

CaseForwardIsNotValidatedTwice() {
    ; ★ 전달은 [오류 7] [오류 8] [오류 12] 가 이미 본다. 등록된 검사기까지
    ;   돌리면 같은 문제가 두 줄로 나오고, 사람은 문제가 두 개라고 읽는다.
    v := ValidateOf([Fx.Level("1", "A")], [Fx.Item("1", "메뉴", "전달", "")],
        [Fx.Rcpt("G1", "a@corp.example")], [])
    n := 0
    for e in v.Errors {
        if InStr(e, "받는 사람")
            n++
    }
    T.Equal(n, 1, "★ 같은 문제를 " . n . "번 말합니다. 전달이 두 번 검사되고 있습니다")
}
T.Case("전달 줄의 같은 문제를 두 번 말하지 않는다", "CAT-ACT",
    CaseForwardIsNotValidatedTwice)



CaseRunCommandWithoutTargetIsRefused() {
    ; ★ 재검토 지적: 새 사례에 runcommand 가 없었다. 배선이 빠져도 이 동작은
    ;   아무도 보지 않았다.
    v := ValidateOf([Fx.Level("1", "A")], [Fx.Act("1", "메뉴", "명령", "runcommand")],
        [Fx.Rcpt("G1", "a@corp.example")], [])
    T.True(HasErrorContaining(v, "실행할 명령"),
        "★ 명령이 없는 명령 실행을 그냥 통과시켰습니다:`n" . v.Report())
}
T.Case("★ 명령 없는 명령 실행을 막는다", "CAT-ACT",
    CaseRunCommandWithoutTargetIsRefused)

CaseMissingBodyIsReportedOnce() {
    ; ★ 한 규칙은 한 곳이 맡는다. 없는 본문 ID 는 [오류 8] 이 본다.
    ;   _ValidatePasteSnippet 도 보면 한 문제에 오류가 두 줄 나오고, 사람은
    ;   문제가 두 개라고 읽는다.
    v := ValidateOf([Fx.Level("1", "A")],
        [Fx.Act("1", "메뉴", "상용구", "pastesnippet", "", "NOPE")],
        [Fx.Rcpt("G1", "a@corp.example")], [])
    n := 0
    for e in v.Errors {
        if InStr(e, "NOPE")
            n++
    }
    T.Equal(n, 1, "★ 같은 문제를 " . n . "번 말합니다:`n" . v.Report())
}
T.Case("없는 본문은 한 번만 말한다", "CAT-ACT", CaseMissingBodyIsReportedOnce)

CaseActionListIsPinned() {
    ; ★★ 소스에 호출 문자열이 있는지만 보는 검사는 헛돌 수 있다 (재검토 지적).
    ;    동작이 늘었을 때 **배선과 사례를 함께 더하도록** 목록을 못 박는다.
    ;    이 목록이 바뀌면 이 시험이 먼저 터지고, 그때 CAT-ACT 사례를 더하면 된다.
    T.ArrayEqual(ActionRegistry.Names(),
        ["forward", "pastesnippet", "openurl", "runcommand"],
        "★ 등록된 동작이 바뀌었습니다. Catalog.Validate 배선과"
        . " CAT-ACT 사례(유효·무효 입력)를 함께 더하십시오")
}
T.Case("★ 등록된 동작 목록을 못 박는다", "CAT-ACT", CaseActionListIsPinned)

CaseEveryNonForwardActionIsActuallyReached() {
    ; ★ 문자열이 아니라 **동작**으로 본다. 전달이 아닌 동작마다 반드시 거부되는
    ;   입력을 하나 넣고, Catalog.Validate 가 그것을 잡는지 본다. 배선이 빠지면
    ;   전부 조용히 통과하므로 여기서 터진다.
    bad := Map(
        "pastesnippet", Fx.Act("1", "메뉴", "상용구", "pastesnippet"),
        "openurl", Fx.Act("1", "메뉴", "주소", "openurl"),
        "runcommand", Fx.Act("1", "메뉴", "명령", "runcommand"))
    for actName in ActionRegistry.Names() {
        if (actName = "forward")
            continue
        T.True(bad.Has(actName),
            "★ " . actName . " 의 무효 입력 사례가 없습니다. 더하십시오")
        v := ValidateOf([Fx.Level("1", "A")], [bad[actName]],
            [Fx.Rcpt("G1", "a@corp.example")], [])
        T.False(v.IsValid,
            "★ " . actName . " 의 검사기가 불리지 않았습니다. 배선이 빠졌습니다")
    }
}
T.Case("★ 전달이 아닌 동작은 전부 실제로 검사된다", "CAT-ACT",
    CaseEveryNonForwardActionIsActuallyReached)

; ★ P2 이전 모양의 네 인자 검증기도 그대로 불린다 (다섯째 인자 = 화면 언어를 받지 못해도).
;   다섯을 그냥 넘기면 "Too many parameters" 로 검증 전체가 멈췄다 (P2 리뷰).
class FourArgValidator {
    static Calls := 0
    static Check(row, cat, res, level) {
        FourArgValidator.Calls += 1
    }
}
CaseOldFourArgValidatorsStillRun() {
    seen := []
    ul := Lang("en")
    ; 등록되는 모양 그대로: spec 의 Validate 를 메서드로 부른다 (spec 이 this 로 들어간다)
    Catalog.CallValidator({ Validate: (this, row, cat, res, level) => seen.Push(row) }, "r4", 2, 3, 4, ul)
    T.Equal(seen.Length, 1, "★ 네 인자 검증기가 불리지 않았습니다")
    T.Equal(seen.Length ? seen[1] : "", "r4", "★ 인자가 밀렸습니다")
    FourArgValidator.Calls := 0
    Catalog.CallValidator({ Validate: FourArgValidator.Check }, 1, 2, 3, 4, ul)
    T.Equal(FourArgValidator.Calls, 1, "★ 메서드 모양의 네 인자 검증기가 한 번 불리지 않았습니다")
    got := ""
    Catalog.CallValidator({ Validate: (this, row, cat, res, level, lg) => (got := lg.Code) }, 1, 2, 3, 4, ul)
    T.Equal(got, "en", "다섯 인자 검증기가 화면 언어를 받지 못했습니다")
    ; 내장 검증기(Bind 된 것)는 지금처럼 다섯을 받는다 - 위 시험들(CAT-ACT)이 실제 검증으로 본다
    ; 검증기 안에서 난 다른 오류는 삼키지 않는다
    T.Throws(() => Catalog.CallValidator({ Validate: ValidatorThatFails }, 1, 2, 3, 4, ul), "validator broke")
    ; 본문이 이미 결과를 더한 뒤 안쪽에서 인자 수 오류가 나면 다시 부르지 않는다 (두 번 기록하지 않는다)
    res := { Errors: [], Warnings: [] }
    calls := []
    T.Throws(() => Catalog.CallValidator({ Validate: (this, row, cat, r, level, lg := "") => (
        calls.Push(1), r.Errors.Push("one"), TwoParams.Call(1, 2, 3)) }, 1, 2, res, 4, ul), "Too many parameters")
    T.Equal(calls.Length, 1, "★ 결과를 남긴 검증기를 다시 불렀습니다")
    T.Equal(res.Errors.Length, 1, "★ 같은 오류가 두 번 기록됐습니다")
}
TwoParams(a, b) {
    return a + b
}
; ★ 예시 주소(@corp.example 등 예약 도메인)가 남아 있으면 경고한다 - 오류는 아니다 (시험할 때 쓴다).
;   처음 설치한 설정이 이 주소로 시작한다. 그대로 전달하면 아무에게도 가지 않는다 (1.5.1).
CaseExampleAddressesWarn() {
    for addr in ["a@corp.example", "b@example.com", "c@x.example.org", "d@host.test", "e@foo.invalid", "f@localhost", "g@EXAMPLE.NET", "h@example.com."]
        T.True(Catalog.IsExampleAddress(addr), "★ 예시 주소로 보지 않았습니다: " . addr)
    ; (공개 저장소라 실제 도메인을 적지 않는다 - static-check 가 막는다. 예약됐지만 "예시" 는 아닌 .internal 로 본다:
    ;  이름에 example · test 가 들어 있어도 끝이 예시 도메인이 아니면 실제 주소다)
    for addr in ["a@corp.internal", "b@example.internal", "c@myexample.internal", "d@test.internal", "e@x.example.internal", "no-at-sign"]
        T.False(Catalog.IsExampleAddress(addr), "★ 실제 주소를 예시로 봤습니다: " . addr)

    ul := Lang("en")
    res := Fx.Standard().Validate(ul)
    T.True(res.IsValid, "예시 주소는 오류가 아닙니다 (막지 않는다)")
    hits := []
    for w in res.Warnings {
        if InStr(w, "example address")
            hits.Push(w)
    }
    T.Equal(hits.Length, 1, "★ 예시 주소 경고가 한 번 나오지 않습니다")
    T.Contains(hits.Length ? hits[1] : "", "@corp.example", "어떤 주소인지 보이지 않습니다")
    T.Contains(hits.Length ? hits[1] : "", ", ...", "4개 넘으면 줄여 보이지 않습니다")

    ; 바꾸면 사라진다. 끈 그룹 · 끈 메뉴 행의 주소는 세지 않는다
    p := Fx.StandardParts()
    for g in p.Groups
        g.Email := StrReplace(g.Email, "@corp.example", "@corp.internal")
    for m in p.Menus {
        m.ToEmails := StrReplace(m.ToEmails, "@corp.example", "@corp.internal")
        m.CcEmails := StrReplace(m.CcEmails, "@corp.example", "@corp.internal")
    }
    p.Groups[1].Email := "left@corp.example", p.Groups[1].Enabled := "0"
    clean := Catalog(p.Levels, p.Menus, p.Groups, p.Bodies).Validate(ul)
    for w in clean.Warnings
        T.False(InStr(w, "example address") > 0, "★ 실제 주소 · 끈 그룹인데 예시 주소 경고가 남았습니다: " . w)

    ; 메뉴 행에 바로 적은 주소도 센다 - 위치는 menus 표 (수신자 그룹만 보면 이 길이 빠져도 통과했다)
    p.Menus[1].CcEmails := "typed@x.example.com"
    hit := ExampleWarningOf(Catalog(p.Levels, p.Menus, p.Groups, p.Bodies).Validate(ul))
    T.Contains(hit, "typed@x.example.com", "★ 메뉴 행에 바로 적은 예시 주소를 세지 않습니다")
    T.Contains(hit, "[menus_current.tsv]", "위치가 메뉴 표가 아닙니다")
    T.False(InStr(hit, "emailGroup") > 0, "수신자 그룹에는 예시 주소가 없는데 위치에 나옵니다")
    ; 전달이 아닌 줄의 받는 사람 값은 메일에 쓰이지 않는다 - 세지 않는다
    p.Menus[1].Action := "openurl"
    T.Equal(ExampleWarningOf(Catalog(p.Levels, p.Menus, p.Groups, p.Bodies).Validate(ul)), "", "★ 전달이 아닌 줄의 주소를 셉니다")
    p.Menus[1].Action := ""
    ; 끈 메뉴 행은 세지 않는다
    p.Menus[1].Enabled := "0"
    T.Equal(ExampleWarningOf(Catalog(p.Levels, p.Menus, p.Groups, p.Bodies).Validate(ul)), "", "★ 끈 메뉴 행의 주소를 셉니다")
    p.Menus[1].Enabled := "1"
    ; 그룹 ID 에 @ 가 있어도 그룹이면 주소가 아니다 - 받는 사람은 그 그룹의 실제 주소다
    p.Groups[2].GroupId := "reviewers@example.com", p.Groups[2].Email := "reviewer@corp.internal"
    p.Menus[1].CcGroups := "reviewers@example.com", p.Menus[1].CcEmails := ""
    T.Equal(ExampleWarningOf(Catalog(p.Levels, p.Menus, p.Groups, p.Bodies).Validate(ul)), "", "★ 그룹 ID 를 예시 주소로 셉니다")
    ; 그 그룹의 줄이 모두 꺼지면 그 글자는 주소다 - 센다
    for g in p.Groups {
        if (g.GroupId = "reviewers@example.com")
            g.Enabled := "0"
    }
    T.Contains(ExampleWarningOf(Catalog(p.Levels, p.Menus, p.Groups, p.Bodies).Validate(ul)), "reviewers@example.com"
        , "★ 꺼진 그룹의 ID(그대로 주소가 됨)를 세지 않습니다")
    ; ★ 주소 칸의 글자는 그룹 이름과 같아도 주소다 (펼치지 않는다) - 센다
    p.Menus[1].CcGroups := "", p.Menus[1].CcEmails := "reviewers@example.com"
    for g in p.Groups {
        if (g.GroupId = "reviewers@example.com")
            g.Enabled := "1"
    }
    T.Contains(ExampleWarningOf(Catalog(p.Levels, p.Menus, p.Groups, p.Bodies).Validate(ul)), "reviewers@example.com"
        , "★ 주소 칸의 예시 주소가 켜진 그룹 이름과 같다고 세지 않습니다")
    for g in p.Groups {
        if (g.GroupId = "reviewers@example.com")
            g.GroupId := "EmailTo2"
    }
    ; 같은 주소가 그룹과 메뉴 둘 다에 있으면 위치에 두 표 모두
    p.Groups[3].Email := "both@example.com", p.Groups[3].Enabled := "1"
    p.Menus[1].CcGroups := "Common_1"
    p.Menus[1].CcEmails := "both@example.com"
    hit := ExampleWarningOf(Catalog(p.Levels, p.Menus, p.Groups, p.Bodies).Validate(ul))
    T.Contains(hit, "emailGroup_current.tsv", "그룹 쪽 위치가 빠졌습니다")
    T.Contains(hit, "menus_current.tsv", "★ 같은 주소가 그룹에도 있으면 메뉴 쪽 위치가 빠집니다")
}
ExampleWarningOf(res) {
    for w in res.Warnings {
        if InStr(w, "example address")
            return w
    }
    return ""
}
T.Case("★ 예시 주소가 남아 있으면 경고한다 (막지는 않는다)", "CAT-EX", CaseExampleAddressesWarn)

ValidatorThatFails(this, row, cat, res, level, lg) {
    throw ValueError("validator broke")
}
T.Case("★ 네 인자 동작 검증기도 다섯째 인자 없이 불린다", "CAT-ACT", CaseOldFourArgValidatorsStillRun)

CaseDisabledL1UsesMenuRule() {
    grp := [Fx.Rcpt("G1", "a@corp.example")]
    v := ValidateOf([Fx.Level("1", "A")], [Fx.Item("1", "Ä", "x", "G1"), Fx.Item("1", "ä", "y", "G1", "", "", "0")], grp, [])
    plain := ValidateOf([Fx.Level("1", "A")], [Fx.Item("1", "Ä", "x", "G1"), Fx.Item("1", "Z", "y", "G1", "", "", "0")], grp, [])
    T.Equal(plain.Warnings.Length, v.Warnings.Length + 1, "★ 켜진 줄이 있는 묶음을 '꺼진 줄만 있다' 고 경고합니다: " . v.Report())
    ; 메뉴는 누름 횟수마다 따로다 - 1번에 켜진 줄이 있어도 2번에서는 묶음이 안 보인다
    two := ValidateOf([Fx.Level("1", "A"), Fx.Level("2", "B")]
        , [Fx.Item("1", "Straße", "x", "G1"), Fx.Item("2", "STRASSE", "y", "G1", "", "", "0"), Fx.Item("2", "Z", "z", "G1")], grp, [])
    T.Contains(two.Report(), "2번 누름 · STRASSE", "★ 다른 누름 횟수의 줄 때문에 경고가 빠집니다")
}
T.Case("꺼진 줄만 있는 1단 경고도 팝업과 같은 규칙으로 묶는다", "F-054", CaseDisabledL1UsesMenuRule)

; ★ 팝업에 넣을 수 없게 긴 이름은 그 누름 횟수의 팝업 전체를 못 열게 한다 - 줄을 짚어 막는다 (& 는 둘로 센다)
CaseMenuNameTooLong() {
    grp := [Fx.Rcpt("G1", "a@corp.example")]
    long := ""
    loop 259
        long .= "a"
    lv := [Fx.Level("1", "A")]
    T.Equal(ValidateOf(lv, [Fx.Item("1", "M", long . "b", "G1")], grp, []).Errors.Length, 0, "260자는 됩니다")
    T.Equal(ValidateOf(lv, [Fx.Item("1", "M", long . "&", "G1")], grp, []).Errors.Length, 1, "★ & 를 둘로 세지 않습니다")
    T.Equal(ValidateOf(lv, [Fx.Item("1", long . "bc", "x", "G1")], grp, []).Errors.Length, 1, "★ 1단 이름 길이를 보지 않습니다")
    T.Equal(ValidateOf(lv, [Fx.Item("1", "M", "x", "G1"), Fx.Item("1", "M", long . "bc", "G1", "", "", "0")], grp, []).Errors.Length, 0, "꺼진 줄은 팝업에 없습니다")
    ; 팝업에 나오지 않는 이름은 막지 않는다: 실행 줄이 다 꺼진 그룹의 구분선 · 꺼진 누름 횟수
    T.Equal(ValidateOf(lv, [Fx.Item("1", "M", "x", "G1"), Fx.ItemSep("1", long . "bc"), Fx.Item("1", long . "bc", "y", "G1", "", "", "0")], grp, []).Errors.Length
        , 0, "★ 팝업에 안 나오는 이름으로 막습니다")
    ; 1단은 팝업이 쓰는 철자(먼저 나온 줄 - 구분선일 수도 있다)를 본다
    ss := SubStr(long, 1, 254) . "STRASSE", sz := SubStr(long, 1, 254) . "Straße"       ; 261자 · 260자, 팝업에서 같은 이름
    T.Equal(ValidateOf(lv, [Fx.Item("1", "M", "x", "G1"), Fx.ItemSep("1", ss), Fx.Item("1", sz, "y", "G1")], grp, []).Errors.Length
        , 1, "★ 팝업에 들어가는 긴 철자를 놓칩니다")
    T.Equal(ValidateOf(lv, [Fx.Item("1", sz, "x", "G1"), Fx.Item("1", ss, "y", "G1")], grp, []).Errors.Length, 0, "★ 팝업이 쓰지 않는 철자로 막습니다")
    ; 한도가 진짜 팝업의 한도와 같은가
    m := Menu()
    T.NoThrow(() => m.Add(long . "b", (*) => 0))
    T.Throws(() => m.Add(long . "bc", (*) => 0), "")
}
T.Case("★ 팝업에 넣을 수 없게 긴 메뉴 이름은 줄을 짚어 막는다", "F-056", CaseMenuNameTooLong)

ExitApp T.Summary()
