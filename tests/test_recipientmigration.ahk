#Requires AutoHotkey v2.0

; ==============================================================================
; test_recipientmigration.ahk - domain/RecipientMigration.ahk 와 받는 사람 칸 넷 (1.5.1)
;
; 여기서 꼭 지켜야 하는 것 (docs/design/menu-editor.md §3.3 · §3.4):
;   1. 모양은 머리글로 가린다 - 두 열 다 있으면 새 모양, 둘 다 없으면 옛 모양, 하나만 있으면 거절
;   2. 옛 모양 표만 옮긴다. 켜진 그룹 이름은 (주소 모양이어도) 그룹 칸에 남는다
;   3. 옮긴 뒤 받는 사람(To · Cc · 막는 항목 모음)이 옮기기 전과 같다
;   4. 입력을 바꾸지 않고, 옮길 것이 없는 칸은 글자 그대로다
;   5. 칸 판정은 한 함수 (Catalog.ClassifyRecipientToken) - 그룹 먼저, 그다음 모양
;
; 실행: AutoHotkey64.exe tests\test_recipientmigration.ahk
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
#Include fixtures\CatalogFixture.ahk

T.Init("RecipientMigration")

; 옛 모양 줄 하나 (받는 사람 칸 둘)
OldRow(seq, l1, l2, toCell, ccCell := "", action := "", enabled := "1") {
    return RowMapper.Hydrate(MenuRow, Fx.Raw(Map("seq", seq, "level1", l1, "level2", l2
        , "to_groups", toCell, "cc_groups", ccCell, "action", action, "enabled", enabled)), "menus_current.tsv")
}

PartsOf(menus, groups) {
    return { Levels: [Fx.Level("1", "L"), Fx.Level("2", "L2")], Menus: menus, Groups: groups, Bodies: [] }
}

Groups1() {
    return [Fx.Rcpt("grpA", "a1@corp.internal"), Fx.Rcpt("grpA", "a2@corp.internal")
        , Fx.Rcpt("eRole1", "boss@corp.internal")]
}

; 옛 규칙으로 받는 사람 (Catalog.ExpandTokens = 1.5.0 엔진) 과 새 엔진의 받는 사람이 모음으로 같은가
SameRecipients(oldParts, oldRow, newParts, newRow) {
    a := Catalog(oldParts.Levels, oldParts.Menus, oldParts.Groups, oldParts.Bodies)
    b := Catalog(newParts.Levels, newParts.Menus, newParts.Groups, newParts.Bodies)
    toA := a.ExpandTokens(oldRow.ToGroups), ccA := a.ExpandTokens(oldRow.CcGroups)
    ccOnly := []
    for e in ccA.Emails {
        if !HasIn(toA.Emails, e)
            ccOnly.Push(e)
    }
    blockedA := []
    for u in toA.Unknown
        blockedA.Push(u)
    for u in ccA.Unknown
        blockedA.Push(u)
    d := b.BuildComposeDraft(newRow)
    blockedB := []
    for u in d.UnknownTokens
        blockedB.Push(u)
    for p in d.PendingGroups
        blockedB.Push(p)
    return ModelUtil.SameSet(toA.Emails, d.To) && ModelUtil.SameSet(ccOnly, d.Cc) && ModelUtil.SameSet(blockedA, blockedB)
}

HasIn(list, x) {
    for v in list {
        if (StrLower(Trim(v)) = StrLower(Trim(x)))
            return true
    }
    return false
}

; ------------------------------------------------------------------------------
; 1. 모양 가리기
; ------------------------------------------------------------------------------

CaseFormatFromHeaders() {
    base := ["seq", "level1", "level2", "to_groups", "cc_groups"]
    T.Equal(RecipientMigration.FormatOf(base).Format, 1, "두 열 다 없으면 옛 모양")
    both := base.Clone(), both.Push("TO_EMAILS"), both.Push("cc_emails")
    T.Equal(RecipientMigration.FormatOf(both).Format, 2, "두 열 다 있으면 새 모양 (대소문자 무시)")
    one := base.Clone(), one.Push("to_emails")
    r := RecipientMigration.FormatOf(one, Lang("ko"))
    T.Equal(r.Format, 0)
    T.Contains(r.Problem, "cc_emails", "★ 빠진 열 이름을 말해야 합니다")
    r2 := RecipientMigration.Normalize(PartsOf([], []), one)
    T.False(r2.Ok, "★ 한 열만 있는 표를 읽었습니다 - 참조 주소가 조용히 빠집니다")
}
T.Case("모양은 머리글로 가리고 한 열만 있으면 거절한다", "MIG-01", CaseFormatFromHeaders)

; ------------------------------------------------------------------------------
; 2. 옮기기
; ------------------------------------------------------------------------------

CaseMovesAddressesOnly() {
    rows := [OldRow("1", "Lv1 - A", "Lv2 - 01", "eRole1;kim@corp.internal", "grpA;lee@corp.internal;grpComm1")]
    p := PartsOf(rows, Groups1())
    res := RecipientMigration.Apply(p, 1)
    T.True(res.Ok, res.HasProp("Problem") ? res.Problem : "")
    n := res.Parts.Menus[1]
    T.Equal(n.ToGroups, "eRole1")
    T.Equal(n.ToEmails, "kim@corp.internal")
    T.Equal(n.CcGroups, "grpA;grpComm1", "그룹이 아닌 이름(주소 필요 그룹)은 그룹 칸에 남습니다")
    T.Equal(n.CcEmails, "lee@corp.internal")
    T.Equal(res.Moved, 2)
    ; 입력은 그대로
    T.Equal(rows[1].ToGroups, "eRole1;kim@corp.internal", "★ 입력 줄을 바꿨습니다")
    T.Equal(rows[1].ToEmails, "")
    T.False(res.Parts.Menus[1] = rows[1], "옮긴 줄은 새 객체여야 합니다")
    T.True(SameRecipients(p, rows[1], res.Parts, n), "★ 받는 사람이 달라졌습니다")
}
T.Case("옛 모양 표는 주소만 주소 칸으로 옮긴다", "MIG-02", CaseMovesAddressesOnly)

CaseUntouchedCellKeepsText() {
    rows := [OldRow("1", "G", "I", "eRole1 , grpA", "")]
    res := RecipientMigration.Apply(PartsOf(rows, Groups1()), 1)
    T.Equal(res.Parts.Menus[1].ToGroups, "eRole1 , grpA", "★ 옮길 것이 없는 칸의 글자(구분자)를 바꿨습니다")
    T.Equal(res.Moved, 0)
}
T.Case("옮길 것이 없는 칸은 글자 그대로", "MIG-02", CaseUntouchedCellKeepsText)

CaseEmailShapedGroupStays() {
    grp := Groups1()
    grp.Push(Fx.Rcpt("team@corp.internal", "t1@corp.internal"))
    grp.Push(Fx.Rcpt("old@corp.internal", "o1@corp.internal", "", "0"))     ; 줄이 모두 꺼진 그룹
    rows := [OldRow("1", "G", "I", "team@corp.internal;old@corp.internal")]
    p := PartsOf(rows, grp)
    res := RecipientMigration.Apply(p, 1)
    n := res.Parts.Menus[1]
    T.Equal(n.ToGroups, "team@corp.internal", "★ 켜진 그룹 이름을 주소로 옮겼습니다 - 그 그룹 사람들이 빠집니다")
    T.Equal(n.ToEmails, "old@corp.internal", "꺼진 그룹의 이름은 옛 엔진에서도 그 글자 그대로 주소였습니다")
    T.True(SameRecipients(p, rows[1], res.Parts, n))
    d := Catalog(p.Levels, res.Parts.Menus, grp, []).BuildComposeDraft(n)
    T.True(HasIn(d.To, "t1@corp.internal"), "그룹이 펼쳐져야 합니다")
}
T.Case("★ 주소 모양 그룹 이름은 엔진처럼 그룹으로 남는다", "MIG-03", CaseEmailShapedGroupStays)

CaseSameRecipientsManyShapes() {
    grp := Groups1()
    grp.Push(Fx.Rcpt("grpComm1", "a1@corp.internal"))       ; To 의 그룹과 겹치는 주소
    rows := [
        OldRow("1", "G", "01", "kim@corp.internal;grpA", "grpA;kim@corp.internal;park@corp.internal"),
        OldRow("1", "G", "02", "a1@corp.internal", "grpComm1"),           ; To 직접 주소 = Cc 그룹의 주소
        OldRow("1", "G", "03", "grpA", "a2@corp.internal;boss@corp"),     ; Cc 직접 주소 = To 그룹 주소, 덜 쓴 주소
        OldRow("1", "G", "04", "nobody", "x@corp.internal"),              ; 주소 필요 그룹뿐
        OldRow("1", "G", "05", "KIM@corp.internal;kim@corp.internal"),    ; 대소문자만 다른 겹침
        OldRow("1", "T", "06", "grpA;z@corp.internal", "", "pastesnippet") ; 전달 아님 - 값은 옮겨지되 검사 대상 아님
    ]
    p := PartsOf(rows, grp)
    res := RecipientMigration.Apply(p, 1)
    T.True(res.Ok, res.HasProp("Problem") ? res.Problem : "")
    for i, r in rows
        T.True(SameRecipients(p, r, res.Parts, res.Parts.Menus[i]), "★ " . r.Level2 . " 의 받는 사람이 달라졌습니다")
    T.Equal(res.Parts.Menus[5].ToEmails, "KIM@corp.internal", "같은 주소는 한 번만 옮깁니다")
    T.Equal(res.Parts.Menus[6].ToEmails, "z@corp.internal", "전달이 아닌 줄의 값도 같은 규칙으로 보존합니다")
}
T.Case("★ 여러 모양에서 옮기기 전후 받는 사람이 같다 (순서 무시)", "MIG-04", CaseSameRecipientsManyShapes)

CaseNewFormatIsNotMoved() {
    rows := [Fx.Item("1", "G", "I", "eRole1;kim@corp.internal")]
    p := PartsOf(rows, Groups1())
    res := RecipientMigration.Normalize(p, ["seq", "level1", "to_groups", "to_emails", "cc_groups", "cc_emails"])
    T.True(res.Ok)
    T.Equal(res.Parts.Menus[1].ToGroups, "eRole1;kim@corp.internal", "★ 새 모양 표의 그룹 칸 주소를 몰래 옮겼습니다")
    v := Catalog(p.Levels, res.Parts.Menus, p.Groups, []).Validate()
    T.False(v.IsValid, "새 모양에서 그룹 칸의 주소는 틀림이어야 합니다")
    T.Contains(v.Report(), "to_emails", "어느 칸에 적어야 하는지 말해야 합니다")
}
T.Case("새 모양 표는 옮기지 않고 검증이 틀림으로 알린다", "MIG-05", CaseNewFormatIsNotMoved)

CaseCarriesOtherProps() {
    p := PartsOf([OldRow("1", "G", "I", "eRole1")], Groups1())
    p.Warnings := ["w1"]
    res := RecipientMigration.Apply(p, 1)
    T.True(res.Parts.HasProp("Warnings") && res.Parts.Warnings[1] = "w1", "다른 속성(읽기 경고)을 잃었습니다")
    T.True(res.Parts.Groups = p.Groups, "그룹 표는 그대로 실어 나릅니다")
}
T.Case("parts 의 다른 속성은 그대로 실어 나른다", "MIG-06", CaseCarriesOtherProps)

CaseSameSet() {
    T.True(ModelUtil.SameSet(["a@x", "B@x"], ["b@X", "a@x", "a@x"]))
    T.False(ModelUtil.SameSet(["a@x"], ["a@x", "c@x"]))
    T.True(ModelUtil.SameSet([], []))
}
T.Case("SameSet 은 대소문자 · 순서 · 겹침을 무시한다", "MIG-04", CaseSameSet)

; ------------------------------------------------------------------------------
; 3. 칸 판정 · 펼치기 · 주소 필요 그룹
; ------------------------------------------------------------------------------

CaseClassifyTable() {
    has := (t) => (t = "grpA" || t = "team@corp.internal")
    cases := [
        ["groups", "grpA", "group"], ["groups", "team@corp.internal", "group"],
        ["groups", "kim@corp.internal", "bad"], ["groups", "boss@corp", "bad"],
        ["groups", "grpNew", "pending"], ["groups", "a`tb", "bad"],
        ["emails", "kim@corp.internal", "email"], ["emails", "kim@corp", "bad"], ["emails", "grpA", "bad"]
    ]
    for c in cases
        T.Equal(Catalog.ClassifyRecipientToken(c[1], c[2], has).Class, c[3], c[1] . " / " . c[2])
    T.Equal(Catalog.ClassifyRecipientToken("groups", "kim@corp.internal", has).Reason, "emailInGroupCell")
}
T.Case("칸 판정 표 (그룹 먼저, 그다음 모양)", "REC-01", CaseClassifyTable)

CaseExpandCrossOverlap() {
    grp := [Fx.Rcpt("grpA", "a1@corp.internal"), Fx.Rcpt("grpB", "b1@corp.internal"), Fx.Rcpt("grpB", "x@corp.internal")]
    cat := Catalog([Fx.Level("1", "L")], [], grp, [])
    ; To = grpA + 직접 x,  Cc = grpB(b1, x) + 직접 a1  -> Cc 에서 To 에 있는 x · a1 이 빠진다
    d := cat.BuildComposeDraft(Fx.Item("1", "G", "I", "grpA", "grpB", "", "1", "x@corp.internal", "a1@corp.internal"))
    T.ArrayEqual(d.To, ["a1@corp.internal", "x@corp.internal"], "그룹 칸을 먼저, 그다음 주소 칸")
    T.ArrayEqual(d.Cc, ["b1@corp.internal"], "★ To 에 있는 주소(직접 · 그룹 어느 쪽이든)는 Cc 에서 빠져야 합니다")
}
T.Case("★ 그룹과 직접 주소가 To · Cc 에 엇갈려 겹쳐도 To 우선", "REC-02", CaseExpandCrossOverlap)

CasePendingGroupsAndValidate() {
    grp := [Fx.Rcpt("grpA", "a1@corp.internal")]
    menus := [
        Fx.Item("1", "G", "01", "grpNew", "grpNew;grpA"),       ; 받는 사람이 주소 필요 그룹뿐 - 오류 아님
        Fx.Item("1", "G", "02", "grpA", "grpNew"),
        Fx.Item("1", "G", "03", "grpA", "grpOff", "", "0"),     ; 꺼진 줄 - 세지 않음
        Fx.Act("1", "T", "04", "pastesnippet", "", "")            ; 전달 아님
    ]
    menus[4].ToGroups := "grpIgnored;boss@corp"                   ; 전달 아닌 줄의 값은 검사하지 않는다
    cat := Catalog([Fx.Level("1", "L")], menus, grp, [])
    pg := cat.PendingGroups()
    T.Equal(pg.Length, 1, "켜진 전달 줄만 셉니다")
    T.Equal(pg[1].GroupId, "grpNew")
    T.Equal(pg[1].Uses, 2, "★ 쓰임은 줄 수입니다 (한 줄이 To · Cc 둘 다 써도 1)")
    v := cat.Validate(Lang("ko"))
    T.False(InStr(v.Report(), "grpIgnored"), "전달 아닌 줄의 받는 사람 값을 검사했습니다: " . v.Report())
    T.False(InStr(v.Report(), "boss@corp"), "전달 아닌 줄의 받는 사람 값을 검사했습니다")
    noTo := false
    for e in v.Errors {
        if InStr(e, "G > 01")
            noTo := true
    }
    T.False(noTo, "★ 주소 필요 그룹만 있는 줄을 '받는 사람 없음' 오류로 막았습니다: " . v.Report())
    found := false
    for w in v.Warnings {
        if (InStr(w, "grpNew") && InStr(w, "2"))
            found := true
    }
    T.True(found, "주소 필요 그룹 경고에 이름과 쓰임이 있어야 합니다: " . v.Report())
    ; 받는 사람 칸이 정말 비면 오류
    v2 := Catalog([Fx.Level("1", "L")], [Fx.Item("1", "G", "05", "", "grpA")], grp, []).Validate()
    T.False(v2.IsValid, "받는 사람이 빈 전달 줄은 오류입니다")
    ; 주소만 있어도 받는 사람이다
    v3 := Catalog([Fx.Level("1", "L")], [Fx.Item("1", "G", "06", "", "grpA", "", "1", "kim@corp.internal")], grp, []).Validate()
    T.True(v3.IsValid, "받는 사람 주소만 있는 줄이 막혔습니다: " . v3.Report())
}
T.Case("★ 주소 필요 그룹: 줄 수로 세고, 막지 않고, 전달 줄만 본다", "REC-03", CasePendingGroupsAndValidate)

CaseEmailShapedGroupWarns() {
    grp := [Fx.Rcpt("team@corp.internal", "t1@corp.internal")]
    v := Catalog([Fx.Level("1", "L")], [Fx.Item("1", "G", "I", "team@corp.internal")], grp, []).Validate(Lang("ko"))
    T.True(v.IsValid, "그룹으로 쓰이므로 막지 않습니다: " . v.Report())
    T.Contains(v.Report(), "team@corp.internal", "이름을 바꾸라는 경고가 있어야 합니다")
}
T.Case("주소 모양 그룹 이름은 경고 (막지 않음)", "REC-04", CaseEmailShapedGroupWarns)

; 그룹 칸의 덜 쓴 주소는 "주소 칸으로 옮기라" 가 아니라 "온전한 주소가 아니다" - 그대로 옮기면 또 틀리기 때문이다.
; 오류는 실제로 적힌 칸 이름을 말한다.
CaseBadTokenMessagesNameTheCell() {
    grp := [Fx.Rcpt("grpA", "a1@corp.internal")]
    v := Catalog([Fx.Level("1", "L")], [Fx.Item("1", "G", "I", "grpA", "boss@corp;kim@corp.internal")], grp, []).Validate(Lang("ko"))
    rep := v.Report()
    T.Contains(rep, "cc_groups", "★ 어느 칸에 적혔는지 말하지 않습니다: " . rep)
    T.Contains(rep, "온전한 주소", "덜 쓴 주소를 구별하지 않습니다: " . rep)
    T.Contains(rep, "그룹 칸(cc_groups)의 'kim@corp.internal' 은 주소입니다")
    T.Equal(Catalog.ClassifyRecipientToken("groups", "boss@corp", (t) => false).Reason, "badAddressInGroupCell")
}
T.Case("칸에 맞지 않는 글자 오류는 적힌 칸을 말하고 덜 쓴 주소를 구별한다", "REC-05", CaseBadTokenMessagesNameTheCell)

; 옮기기는 검증보다 먼저 돈다 - 줄 값이 틀려 터지면 던지지 않고, 옮기지 않은 채 돌려준다.
; 그 값은 뒤의 검증이 원래 자리와 함께 알린다 (여기서 막으면 그룹 표의 오류도 "메뉴 표" 오류로 보였다).
CaseNormalizeDoesNotThrow() {
    row := RowMapper.Hydrate(MenuRow, Fx.Raw(Map("seq", "1", "level1", "G", "level2", "I", "to_groups", "eRole1;kim@corp.internal", "enabled", "banana")), "menus_current.tsv")
    p := PartsOf([row], Groups1())
    res := ""
    T.NoThrow(() => (res := RecipientMigration.Normalize(p, ["seq", "level1", "to_groups", "cc_groups"])), "★ 옮기기가 던졌습니다")
    T.True(res.Ok)
    T.Equal(res.Moved, 0)
    T.True(res.Parts = p, "옮기지 않은 채 그대로 돌려줘야 합니다")
    T.Contains(res.Skipped, "banana")
    ; 그룹 표의 틀린 값도 같다
    grp := Groups1()
    grp[1].Enabled := "banana"
    res2 := RecipientMigration.Normalize(PartsOf([OldRow("1", "G", "I", "eRole1;kim@corp.internal")], grp), ["seq", "level1", "to_groups", "cc_groups"])
    T.True(res2.Ok && res2.Moved = 0)
}
T.Case("★ 옮기다 터지면 던지지 않고 옮기지 않은 채 돌려준다 (enabled=banana)", "MIG-07", CaseNormalizeDoesNotThrow)

; 받는 사람 칸이 비고 참조에만 주소 필요 그룹이 있으면 To 는 정말 비었다 - Catalog 검증과 동작 검증이 같다
CaseToEmptyWithCcPendingIsError() {
    grp := [Fx.Rcpt("grpA", "a1@corp.internal")]
    row := Fx.Item("1", "G", "I", "", "grpLater")
    cat := Catalog([Fx.Level("1", "L")], [row], grp, [])
    T.False(cat.Validate().IsValid, "Catalog 는 막습니다")
    v := ValidationResult()
    ActionRegistry.Get("forward").Validate(cat.FindMenuRow(1, "G", "I"), cat, v)
    T.False(v.IsValid, "★ To 가 비었는데 참조의 주소 필요 그룹 때문에 동작 검증이 통과했습니다")
}
T.Case("★ To 가 비고 Cc 에만 주소 필요 그룹이면 오류", "REC-03", CaseToEmptyWithCcPendingIsError)

; 덜 쓴 주소: 옛 모양 통합문서에는 cc_emails 열이 없다 - 없는 열로 옮기라고만 하면 고칠 수 없다.
; 보이지 않는 글자: "주소가 필요한 그룹" 이 아니라 틀린 글자다. 이미 주소가 있는 그룹 이름이기 때문이다.
CaseHiddenCharsAndOldWorkbookWording() {
    grp := [Fx.Rcpt("grpA", "a1@corp.internal"), Fx.Rcpt("grpB", "b1@corp.internal")]
    rep(toG, toE := "") => Catalog([Fx.Level("1", "L")], [Fx.Item("1", "G", "I", toG, "", "", "1", toE)], grp, []).Validate(Lang("ko")).Report()
    T.Contains(rep("boss@corp"), "없으면 이 칸에", "★ 옛 모양 표에서 고칠 자리를 말하지 않습니다")
    no := (t) => false
    for bad in ["grpA`ngrpB", "grpA" . Chr(0xA0), "grpA" . Chr(0x200B)] {
        T.Equal(Catalog.ClassifyRecipientToken("groups", bad, no).Class, "bad", "★ 보이지 않는 글자를 주소 필요 그룹으로 봅니다")
        T.Contains(rep(bad), "보이지 않는 글자", "★ 무엇이 틀렸는지 말하지 않습니다: " . rep(bad))
    }
    T.Contains(rep("grpA`ngrpB"), "grpA" . Chr(0x23CE) . "grpB")
    T.Contains(rep("", "a@corp.internal`nb@corp.internal"), "보이지 않는 글자", "★ 주소 칸의 줄바꿈도 말해야 합니다")
    T.Equal(Catalog.ClassifyRecipientToken("groups", "grpA`ngrpB", (t) => true).Class, "group", "이미 있는 그룹이면 그 그룹입니다")
    family := Chr(0x1F468) . Chr(0x200D) . Chr(0x1F469)
    T.Equal(Catalog.ClassifyRecipientToken("groups", family, no).Class, "pending", "이모지 이름을 막았습니다")
    T.False(InStr(rep("grpNew"), "보이지 않는"), "멀쩡한 이름에 붙었습니다")
}
T.Case("보이지 않는 글자와 옛 모양 통합문서의 안내", "REC-05", CaseHiddenCharsAndOldWorkbookWording)

; 같음 증명은 옮기기에 결함이 생겼을 때의 그물이다 - 지금 규칙으로는 걸리는 자료가 없으므로, 옮기다 주소를
; 잃는 결함을 일부러 끼워 그물이 정말 거절하는지 본다 (증명을 꺼도 통과하던 시험 공백, 2026-12-12).
CaseProofRefusesALossyMove() {
    p := PartsOf([Fx.Item("1", "G", "I", "eRole1", "kim@corp.internal")], Groups1())
    T.True(RecipientMigration.Apply(p, 1).Ok, "시험의 전제: 멀쩡할 때는 옮깁니다")
    real := RecipientMigration.GetOwnPropDesc("_MoveCell")
    lossy(self, cat, row, groupProp, emailProp) {
        n := real.Call.Call(self, cat, row, groupProp, emailProp)
        if (groupProp = "CcGroups")
            row.%emailProp% := ""
        return n
    }
    res := ""
    RecipientMigration.DefineProp("_MoveCell", { Call: lossy })
    try
        res := RecipientMigration.Apply(p, 1)
    finally
        RecipientMigration.DefineProp("_MoveCell", real)
    T.False(res.Ok, "★ 참조 한 명이 사라졌는데 받는 사람이 같다고 합니다")
    T.Contains(res.Problem, "G > I", "어느 줄인지 말해야 합니다: " . res.Problem)
}
T.Case("★ 옮기다 받는 사람이 달라지면 표를 읽지 않는다", "MIG-05", CaseProofRefusesALossyMove)

ExitApp T.Summary()
