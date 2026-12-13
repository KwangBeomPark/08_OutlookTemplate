#Requires AutoHotkey v2.0

; ==============================================================================
; tests/fixtures/CatalogFixture.ahk - Catalog 테스트용 자료 생성기
;
; 모델 객체를 손으로 만들지 않고 RowMapper 를 거쳐 만든다. 실제 로드 경로와
; 같은 변환을 타야 테스트가 의미를 가진다.
;
; DEC-10 이후: 메뉴 행이 seq / to_groups / cc_groups / body_id 를 전부 직접 적는다.
; 물려받는 것이 없으므로 fixture 도 단계별 행을 따로 만든다.
; 1.5.1 부터 받는 사람 칸이 넷이다 - 그룹 칸에는 그룹 이름만, 주소는 toEmails · ccEmails 로 준다.
;
; 주의 (AI_CODE_MAP.md 참조): 변수명과 함수명이 같은 이름공간이므로
;   cat := Catalog(...)   ← 'catalog' 이라는 변수명을 쓰면 클래스와 충돌한다
; ==============================================================================

class Fx {
    static LineCounter := 0

    static NextLine() {
        this.LineCounter++
        return this.LineCounter + 1
    }

    static Raw(pairs) {
        m := Map()
        m.CaseSense := "Off"
        for k, v in pairs
            m[k] := v
        m["__line"] := this.NextLine()
        return m
    }

    ; --- 결재 단계 (이름만 담는다) ---
    static Level(seq, name, enabled := "1") {
        return RowMapper.Hydrate(ApprovalLevel, this.Raw(Map(
            "seq", seq,
            "level_name", name,
            "enabled", enabled)), "menuLevel_current.tsv")
    }

    ; --- 메뉴 행: 전달 ---
    static Item(seq, level1, level2, toGroups, ccGroups := "", bodyId := "", enabled := "1", toEmails := "", ccEmails := "") {
        return RowMapper.Hydrate(MenuRow, this.Raw(Map(
            "seq", seq,
            "level1", level1,
            "level2", level2,
            "to_groups", toGroups,
            "to_emails", toEmails,
            "cc_groups", ccGroups,
            "cc_emails", ccEmails,
            "body_id", bodyId,
            "enabled", enabled)), "menus_current.tsv")
    }

    ; --- 메뉴 행: 전달이 아닌 동작 (상용구 삽입 / URL 열기 / 명령 실행) ---
    static Act(seq, level1, level2, action, target := "", bodyId := "", enabled := "1") {
        return RowMapper.Hydrate(MenuRow, this.Raw(Map(
            "seq", seq,
            "level1", level1,
            "level2", level2,
            "action", action,
            "target", target,
            "body_id", bodyId,
            "enabled", enabled)), "menus_current.tsv")
    }

    ; 스키마에 없는 열은 ExtraColumns 로 들어간다 (보존되는지 확인용)
    static ItemExtra(seq, level1, level2, extras) {
        pairs := Map(
            "seq", seq,
            "level1", level1,
            "level2", level2)
        for k, v in extras
            pairs[k] := v
        return RowMapper.Hydrate(MenuRow, this.Raw(pairs), "menus_current.tsv")
    }

    static GroupSep(seq) {
        return RowMapper.Hydrate(MenuRow, this.Raw(Map(
            "seq", seq, "level1", "[sep]")), "menus_current.tsv")
    }

    static ItemSep(seq, level1) {
        return RowMapper.Hydrate(MenuRow, this.Raw(Map(
            "seq", seq, "level1", level1, "level2", "[sep]")), "menus_current.tsv")
    }

    ; --- 수신자 ---
    static Rcpt(groupId, email, personName := "", enabled := "1") {
        return RowMapper.Hydrate(RecipientEntry, this.Raw(Map(
            "group_id", groupId,
            "email", email,
            "person_name", personName,
            "enabled", enabled)), "emailGroup_current.tsv")
    }

    ; --- 본문 ---
    static Body(bodyId, name, fileName, enabled := "1") {
        return RowMapper.Hydrate(BodyTemplate, this.Raw(Map(
            "body_id", bodyId,
            "body_name", name,
            "file_name", fileName,
            "enabled", enabled)), "bodies_current.tsv")
    }

    ; ==========================================================================
    ; 표준 자료 — 실제 이관 결과를 그대로 재현한다
    ;
    ; 누름 횟수 3개 × 메뉴 항목 3개 + 구분선. 각 행이 자기 수신자와 본문을 적는다.
    ;
    ; EmailTo1 은 Common_1 그룹에도 들어 있다. 그래서 seq=1 (To = Approver 1) 에서는
    ; 참조에서 자동으로 빠지고, seq=2 (To = Approver 2) 에서는 참조에 남는다.
    ; FinalCc = RawCc - To 규칙이 실제로 동작하는지 보는 최소 재현이다.
    ; ==========================================================================
    static Standard() {
        p := this.StandardParts()
        return Catalog(p.Levels, p.Menus, p.Groups, p.Bodies)
    }

    ; EditSession 은 Catalog 가 숨기는 비활성 행까지 들고 있어야 하므로
    ; 네 배열을 그대로 돌려주는 입구가 따로 필요하다.
    static StandardParts() {
        this.LineCounter := 0

        levels := [
            this.Level("1", "MenuGroup1"),
            this.Level("2", "MenuGroup2"),
            this.Level("3", "MenuGroup3 (recipients only)")
        ]

        rcpts := [
            this.Rcpt("EmailTo1", "approver1@corp.example", "Approver 1"),
            this.Rcpt("EmailTo2", "approver2@corp.example", "Approver 2"),
            this.Rcpt("Common_1", "approver1@corp.example", "Approver 1"),
            this.Rcpt("Common_1", "reviewer1@corp.example", "Reviewer 1"),
            this.Rcpt("Team_A", "member.a1@corp.example", "Team A"),
            this.Rcpt("Team_B", "member.b1@corp.example", "Team B")
        ]

        bodies := [
            this.Body("BODY1", "HTML Body 1", "body1.html"),
            this.Body("BODY2", "HTML Body 2", "body2.html")
        ]

        ; 참조 = 그룹 (cc_groups) + 바로 적은 주소 (cc_emails)
        aCc := "Common_1;Team_A", aMail := "member.a1@corp.example"
        aMailB := "member.a2@corp.example"
        bCc := "Common_1;Team_B", bMail := "member.b3@corp.example"

        items := []
        ; seq=1 : Approver 1 이 받는 사람, 본문 BODY1
        items.Push(this.Item("1", "Request A", "Item A", "EmailTo1", aCc, "BODY1", "1", "", aMail))
        items.Push(this.Item("1", "Request A", "Item B", "EmailTo1", aCc, "BODY1", "1", "", aMailB))
        items.Push(this.GroupSep("1"))
        items.Push(this.Item("1", "Request B", "Item C", "EmailTo1", bCc, "BODY1", "1", "", bMail))

        ; seq=2 : Approver 2 가 받는 사람, Approver 1 은 참조, 본문 BODY2
        items.Push(this.Item("2", "Request A", "Item A", "EmailTo2", aCc . ";EmailTo1", "BODY2", "1", "", aMail))
        items.Push(this.Item("2", "Request A", "Item B", "EmailTo2", aCc . ";EmailTo1", "BODY2", "1", "", aMailB))
        items.Push(this.GroupSep("2"))
        items.Push(this.Item("2", "Request B", "Item C", "EmailTo2", bCc . ";EmailTo1", "BODY2", "1", "", bMail))

        ; seq=3 : 받는 사람만 채우고 본문은 붙이지 않는다
        items.Push(this.Item("3", "Request A", "Item A", "EmailTo1", aCc, "NONE", "1", "", aMail))
        items.Push(this.Item("3", "Request A", "Item B", "EmailTo1", aCc, "NONE", "1", "", aMailB))
        items.Push(this.GroupSep("3"))
        items.Push(this.Item("3", "Request B", "Item C", "EmailTo1", bCc, "NONE", "1", "", bMail))

        return { Levels: levels, Menus: items, Groups: rcpts, Bodies: bodies }
    }
}
