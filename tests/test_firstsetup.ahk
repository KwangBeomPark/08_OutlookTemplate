#Requires AutoHotkey v2.0

; ==============================================================================
; test_firstsetup.ahk - domain/FirstSetup.ahk ("아직 세팅하지 않음" 판정) 검증
;
; 설계: docs/design/menu-editor.md §3.11 (D18). 틀리면 두 가지가 생긴다:
;   - 거짓인데 참: 이미 쓰고 있는 사람에게 시작할 때마다 첫 세팅 창이 뜬다
;   - 참인데 거짓: 새로 설치한 사람이 어디서 시작할지 모른다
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
#Include ..\src\domain\MenuDraft.ahk
#Include fixtures\CatalogFixture.ahk

T.Init("FirstSetup")

Origin() => { Seq: "1", Level1: "Approval", Level2: "Forward" }

; 새로 설치한 설정: 예시 한 줄
Seed() {
    return { Levels: [Fx.Level("1", "Approval")], Bodies: [], Groups: []
        , Menus: [Fx.Item("1", "Approval", "Forward", "FirstRecipient", "", "NONE")] }
}

CaseFreshInstall() {
    hit := FirstSetup.Target(Seed(), [], Origin())
    T.True(IsObject(hit), "★ 새로 설치한 설정을 첫 세팅으로 보지 않습니다")
    T.Equal(hit.Index, 1)
    T.Equal(hit.Level2, "Forward")
    T.True(FirstSetup.Needed(Seed(), [], Origin()))
    p := Seed()
    p.Menus[1].BodyId := ""
    T.True(FirstSetup.Needed(p, "", Origin()), "빈 본문은 NONE 과 같은 뜻입니다")
    ; 엔진은 서고 전달만 막힌다 - 이 모양이라야 첫 세팅 창을 열 수 있다
    res := Catalog(p.Levels, p.Menus, p.Groups, p.Bodies).Validate()
    T.Equal(res.Errors.Length, 0, T.Join(res.Errors, " / "))
    T.Equal(res.PendingGroups, 1)
}
T.Case("★ 새로 설치한 설정은 첫 세팅이 필요하다", "FS-01", CaseFreshInstall)

T.Case("★ 출처 기록이 없으면 첫 세팅이 아니다 (옛 판에서 올라온 설정 · 팀 설정)", "FS-01", (*) =>
    T.False(FirstSetup.Needed(Seed(), [], "")))

; 예시 줄을 어떻게든 고쳤으면 첫 세팅이 아니다
CaseEditedSeedRow() {
    for name, edit in Map(
        "2단 이름", (m) => m.Level2 := "Mine",
        "1단 이름", (m) => m.Level1 := "Mine",
        "끔", (m) => m.Enabled := "0",
        "동작", (m) => (m.Action := "openurl", m.Target := "https://example.com/"),
        "주소", (m) => m.ToEmails := "kim@corp.example",
        "참조 그룹", (m) => m.CcGroups := "Team",
        "참조 주소", (m) => m.CcEmails := "kim@corp.example",
        "본문", (m) => m.BodyId := "BODY1",
        "다른 그룹", (m) => m.ToGroups := "Team",
        "그룹 하나 더", (m) => m.ToGroups := "FirstRecipient;Team",
        "누름 횟수", (m) => m.Seq := "2") {
        p := Seed()
        edit.Call(p.Menus[1])
        T.False(FirstSetup.Needed(p, [], Origin()), "★ 고친 줄을 아직 세팅하지 않은 것으로 봅니다: " . name)
    }
    p := Seed()
    p.Menus := []
    T.False(FirstSetup.Needed(p, [], Origin()), "지운 줄")
}
T.Case("★ 예시 줄을 고치거나 지웠으면 첫 세팅이 아니다", "FS-02", CaseEditedSeedRow)

CaseOtherRows() {
    ; 전달하지 않는 메뉴만 만든 사람도 세팅을 한 것이다
    p := Seed()
    p.Menus.Push(Fx.Act("1", "Tools", "site", "openurl", "https://example.com/"))
    T.False(FirstSetup.Needed(p, [], Origin()), "★ URL 메뉴를 만든 사람에게 시작할 때마다 창이 뜹니다")
    p := Seed()
    p.Menus.InsertAt(1, Fx.Act("1", "Tools", "site", "openurl", "https://example.com/"))
    T.False(FirstSetup.Needed(p, [], Origin()), "예시 줄보다 위에 있어도 같습니다")
    p := Seed()
    p.Menus.InsertAt(1, Fx.Item("1", "Tools", "", "Team"))
    T.False(FirstSetup.Needed(p, [], Origin()), "★ 2단을 아직 안 적은 줄도 손댄 것입니다")
    p := Seed()
    p.Menus[1].Level2 := ""
    T.False(FirstSetup.Needed(p, [], { Seq: "1", Level1: "Approval", Level2: "" }), "실행되지 않는 줄을 짚지 않습니다")
    ; 꺼진 줄 · 구분선은 메뉴가 아니다
    p := Seed()
    p.Menus.InsertAt(1, Fx.Act("1", "Tools", "site", "openurl", "https://example.com/", "", "0"))
    p.Menus.Push(Fx.GroupSep("1"), Fx.ItemSep("1", "Approval"))
    hit := FirstSetup.Target(p, [], Origin())
    T.True(IsObject(hit))
    T.Equal(hit.Index, 2, "꺼진 줄까지 든 표에서의 위치입니다")
    ; 본문 파일을 잃어 전달하지 못하는 업무 메뉴가 있는 사람
    p := Seed()
    p.Bodies := [Fx.Body("B", "b", "b.html")]
    p.Groups := [Fx.Rcpt("G", "g@corp.example")]
    p.Menus.Push(Fx.Item("1", "Work", "row", "G", "", "B"))
    T.False(FirstSetup.Needed(p, [{ BodyId: "B" }], Origin()))
}
T.Case("★ 다른 켜진 메뉴가 있으면 첫 세팅이 아니다", "FS-03", CaseOtherRows)

CaseGroupAndLevelState() {
    p := Seed()
    p.Groups := [Fx.Rcpt("FirstRecipient", "kim@corp.example")]
    T.False(FirstSetup.Needed(p, [], Origin()), "★ 엑셀로 그룹에 주소를 넣어 전달되는데도 첫 세팅이라고 합니다")
    p.Groups := [Fx.Rcpt("FirstRecipient", "kim@corp.example", "", "0")]
    T.True(FirstSetup.Needed(p, [], Origin()), "꺼 둔 주소는 없는 것과 같습니다")
    p := Seed()
    p.Levels := [Fx.Level("1", "Approval", "0")]
    T.False(FirstSetup.Needed(p, [], Origin()), "꺼진 누름 횟수의 줄은 열 수 없습니다")
}
T.Case("★ 그 그룹에 주소가 생기거나 누름 횟수가 꺼지면 첫 세팅이 아니다", "FS-04", CaseGroupAndLevelState)

; 판정 -> 사본의 표시 -> 주소 넣기 -> 전달 가능까지 한 줄로 이어진다
CaseFirstAddressEndToEnd() {
    p := Seed()
    hit := FirstSetup.Target(p, [], Origin())
    d := MenuDraft(p.Levels, p.Menus, p.Bodies, "", MenuDraft.GroupCounts(p.Groups))
    d.MarkSeedRow(d.EnabledRowId(hit.Seq, hit.Level1, hit.Level2))
    d.SetCell("1", 1, "to_emails", "kim@corp.example")
    made := d.ToParts()
    made.Groups := p.Groups
    T.False(FirstSetup.Needed(made, [], Origin()))
    res := Catalog(made.Levels, made.Menus, made.Groups, made.Bodies).Validate()
    T.Equal(res.Errors.Length, 0)
    T.Equal(res.PendingGroups, 0, "★ 주소를 넣었는데 자리 표시 그룹 때문에 전달이 막힙니다")
    first := TableDiff.FirstSendable(p, made)
    T.True(IsObject(first), "★ 처음 전달할 수 있게 된 메뉴를 짚지 못합니다")
    T.Equal(first.L1 . " > " . first.L2, "Approval > Forward")
    T.Equal(first.Presses, 1)
}
T.Case("★ 주소 하나를 넣으면 첫 전달 메뉴가 준비된다", "FS-05", CaseFirstAddressEndToEnd)

ExitApp T.Summary()
