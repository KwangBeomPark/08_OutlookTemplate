#Requires AutoHotkey v2.0

; ==============================================================================
; test_menupresenter.ahk - ui/MenuPresenter.ahk 검증
;
; ★ 이 테스트는 전역 단축키를 등록하지 않는다.
;   Install() 을 부르면 Win+Shift+Z 가 실제로 등록되어, 이 PC 에서 돌고 있는 앱과
;   충돌하거나 테스트가 끝난 뒤에도 남을 수 있다. 그래서 Install/Uninstall 은
;   소스 수준으로만 확인한다.
;
;   팝업 메뉴를 **만드는 것**은 안전하다 (Show 하지 않으면 화면에 뜨지 않는다).
;   기존 self-test 도 같은 방식으로 Menu 핸들만 확인한다.
;
;   실제 화면에서 팝업 위치·포커스·단계 순환이 의도대로인지는 **사람이 봐야 한다.**
;
; 계약 정본: step3c2-ui 계약서 §5 (동작 계약 1~10)
; ==============================================================================

#Include TestHarness.ahk
#Include ..\src\infra\CsvStore.ahk
#Include ..\src\domain\Models.ahk
#Include ..\src\domain\ActionRegistry.ahk
#Include ..\src\domain\Catalog.ahk
#Include ..\src\domain\I18n.ahk
#Include ..\src\domain\StringsCore.ahk
#Include ..\src\domain\StringsSettings.ahk
#Include ..\src\domain\StringsPreview.ahk
#Include ..\src\domain\StringsRoot.ahk
#Include ..\src\domain\StringsWorkbook.ahk
#Include ..\src\domain\StringsData.ahk
#Include ..\src\domain\StringsDomain.ahk
#Include ..\src\domain\ReleaseJson.ahk
#Include ..\src\domain\UpdatePlan.ahk
#Include ..\src\ui\MenuPresenter.ahk
#Include fixtures\CatalogFixture.ahk

T.Init("MenuPresenter")

global PresenterSrc := A_ScriptDir . "\..\src\ui\MenuPresenter.ahk"

; ------------------------------------------------------------------------------
; 콜백 기록기
;
; 6단계부터 프레젠터는 SettingsStore 를 받지 않는다. 받아서 쓰던 자리가
; "현재 엔진" 표시 하나였는데, 엔진이 하나뿐이 되면서 사라졌다.
; ------------------------------------------------------------------------------
MakeCallbacks(log) {
    return {
        OnSelect: (lv, row) => log.Push("select:" . row.Level2),
        OnOpenManager: (*) => log.Push("manager"),
        OnPreview: (*) => log.Push("preview"),
        OnReload: (*) => log.Push("reload"),
        OnOpenDataDir: (*) => log.Push("datadir"),
        OnToggleAutoStart: (*) => log.Push("autostart"),
        IsAutoStart: (*) => false,
        OnUpdate: (*) => log.Push("update"),
        OnExit: (*) => log.Push("exit")
    }
}

MakePresenter(cat := "") {
    useCat := IsObject(cat) ? cat : Fx.Standard()
    return MenuPresenter(useCat, MakeCallbacks([]))
}

; 단계가 N 개인 카탈로그
MakeLevels(count) {
    levels := []
    items := []
    ; DEC-10: 메뉴는 누름 횟수마다 따로다. 단계를 만들면 그 단계의 행도 만들어야 한다.
    loop count {
        seqText := String(A_Index)
        levels.Push(Fx.Level(seqText, "Level " . A_Index))
        items.Push(Fx.Item(seqText, "Group A", "Item 1", "EmailTo1"))
        items.Push(Fx.Item(seqText, "Group A", "Item 2", "EmailTo1"))
    }
    return Catalog(levels, items, [Fx.Rcpt("EmailTo1", "approver1@corp.example")], [])
}

; ------------------------------------------------------------------------------
; 1. 팝업 구성 (계약 1~3)
; ------------------------------------------------------------------------------

CaseBuildPopupReturnsMenu() {
    p := MakePresenter()
    cat := Fx.Standard()
    popup := p.BuildPopup(cat.LevelBySeq(1))
    T.True(IsObject(popup), "팝업을 만들지 못했습니다")
    T.True(popup.Handle != 0, "네이티브 메뉴 핸들이 만들어지지 않았습니다")
}
T.Case("팝업 메뉴 객체를 만든다", "F-140", CaseBuildPopupReturnsMenu)

; 메뉴 맨 위 항목의 글자와 상태 (Win32). 위치로 읽는다.
MenuItemText(popup, pos) {
    buf := Buffer(1024, 0)
    DllCall("GetMenuStringW", "ptr", popup.Handle, "uint", pos, "ptr", buf, "int", 512, "uint", 0x400)
    return StrGet(buf, "UTF-16")
}

MenuItemFlags(popup, pos) {
    return DllCall("GetMenuState", "ptr", popup.Handle, "uint", pos, "uint", 0x400, "uint")
}

CasePopupHeaderShowsLevel() {
    cat := MakeLevels(3)
    p := MakePresenter(cat)
    base := DllCall("GetMenuItemCount", "ptr", p.BuildPopup(1).Handle)
    popup := p.BuildPopup(2)
    T.Equal(MenuItemText(popup, 0), "2/3 · Level 2", "맨 위 항목이 어느 단계인지 말하지 않습니다")
    T.True(MenuItemFlags(popup, 0) & 3, "단계 항목이 눌러지는 항목입니다")
    T.True(MenuItemFlags(popup, 1) & 0x800, "단계 항목 아래에 구분선이 없습니다")
    T.Equal(MenuItemText(p.BuildPopup(3), 0), "3/3 · Level 3")
    T.Equal(DllCall("GetMenuItemCount", "ptr", popup.Handle), base, "단계마다 항목 수가 달라졌습니다")
}
T.Case("단계가 여럿이면 팝업 맨 위에 몇 번째 단계인지 비활성 항목으로 적는다", "F-140", CasePopupHeaderShowsLevel)

CasePopupHeaderEscapesAmpersand() {
    levels := [Fx.Level("1", "A & B"), Fx.Level("2", "C")]
    items := [Fx.Item("1", "G", "I1", "EmailTo1"), Fx.Item("2", "G", "I1", "EmailTo1")]
    cat := Catalog(levels, items, [Fx.Rcpt("EmailTo1", "a@corp.example")], [])
    popup := MakePresenter(cat).BuildPopup(1)
    ; Win32 가 돌려주는 글자는 && 를 그대로 담는다 (화면에서는 & 한 개로 보인다)
    T.Equal(MenuItemText(popup, 0), "1/2 · A && B")
}
T.Case("단계 이름의 & 는 이스케이프한다", "F-140", CasePopupHeaderEscapesAmpersand)

CasePopupHeaderTruncatesLongLevelName() {
    longName := ""
    loop 255
        longName .= "L"
    levels := [Fx.Level("1", longName), Fx.Level("2", "C")]
    items := [Fx.Item("1", "G", "I1", "EmailTo1"), Fx.Item("2", "G", "I1", "EmailTo1")]
    cat := Catalog(levels, items, [Fx.Rcpt("EmailTo1", "a@corp.example")], [])
    popup := ""
    T.NoThrow(() => (popup := MakePresenter(cat).BuildPopup(1)), "★ 긴 단계 이름이 팝업 전체를 깨뜨립니다")
    head := MenuItemText(popup, 0)
    T.True(InStr(head, "1/2 · ") = 1, "제목이 없습니다: " . head)
    T.True(StrLen(head) < 100, "제목이 잘리지 않았습니다: " . StrLen(head))
    T.Equal(SubStr(head, -1), "…")
}
T.Case("★ 아주 긴 단계 이름은 제목에서 자른다 (메뉴 항목 260자 제한)", "F-140", CasePopupHeaderTruncatesLongLevelName)

CasePopupHeaderSkippedWhenNameClashes() {
    ; 1단계의 진짜 그룹 이름이 제목 글자와 같다 - Menu.Add 가 그 그룹을 덮어 비활성으로 만들던 자리
    levels := [Fx.Level("1", "Alpha"), Fx.Level("2", "C")]
    items := [Fx.Item("1", "1/2 · Alpha", "I1", "EmailTo1"), Fx.Item("2", "G", "I1", "EmailTo1")]
    cat := Catalog(levels, items, [Fx.Rcpt("EmailTo1", "a@corp.example")], [])
    popup := MakePresenter(cat).BuildPopup(1)
    T.Equal(MenuItemText(popup, 0), "1/2 · Alpha")
    T.False(MenuItemFlags(popup, 0) & 3, "★ 진짜 그룹이 비활성이 됐습니다")
    T.True(MenuItemFlags(popup, 0) & 0x10, "그룹이 하위 메뉴가 아닙니다")
}
T.Case("★ 제목이 진짜 그룹 이름과 겹치면 제목을 두지 않는다", "F-140", CasePopupHeaderSkippedWhenNameClashes)

CasePopupNoHeaderWithOneLevel() {
    cat := MakeLevels(1)
    popup := MakePresenter(cat).BuildPopup(1)
    T.False(InStr(MenuItemText(popup, 0), "1/1"), "단계가 하나인데 단계 항목이 있습니다: " . MenuItemText(popup, 0))
    T.Equal(MenuItemText(popup, 0), "Group A")
}
T.Case("단계가 하나뿐이면 단계 항목을 두지 않는다", "F-140", CasePopupNoHeaderWithOneLevel)

CaseBuildPopupAcceptsLevelOrIndex() {
    p := MakePresenter()
    cat := Fx.Standard()
    T.NoThrow(() => p.BuildPopup(cat.LevelBySeq(2)), "단계 객체를 받지 못했습니다")
    T.NoThrow(() => p.BuildPopup(2), "단계 번호를 받지 못했습니다")
}
T.Case("BuildPopup 은 단계 객체와 번호를 모두 받는다", "F-140", CaseBuildPopupAcceptsLevelOrIndex)

CaseBuildPopupForEveryLevel() {
    cat := Fx.Standard()
    p := MakePresenter(cat)
    for lvl in cat.Levels
        T.True(p.BuildPopup(lvl).Handle != 0, "Level " . lvl.Seq . " 팝업 생성 실패")
}
T.Case("모든 결재 단계에서 팝업이 만들어진다", "F-140", CaseBuildPopupForEveryLevel)

; 하위가 비어 있는 1단 그룹에 빈 서브메뉴를 붙이면 AHK 가 던진다
CaseBuildPopupSurvivesEmptyGroup() {
    cat := Catalog([Fx.Level("1", "L")], [
        Fx.Item("1", "Shown", "Item", "EmailTo1"),
        Fx.Item("1", "EmptyGroup", "Hidden", "EmailTo1", "", "", "0")
    ], [Fx.Rcpt("EmailTo1", "approver1@corp.example")], [])
    p := MakePresenter(cat)
    T.NoThrow(() => p.BuildPopup(1), "하위가 비활성뿐인 그룹에서 팝업 생성이 깨집니다")
}
T.Case("하위가 비어 있는 1단 그룹이 있어도 팝업이 만들어진다", "F-140", CaseBuildPopupSurvivesEmptyGroup)

CaseBuildPopupWithSeparators() {
    cat := Fx.Standard()   ; 1단 구분선이 들어 있다
    p := MakePresenter(cat)
    T.NoThrow(() => p.BuildPopup(1), "구분선이 있는 메뉴에서 팝업 생성이 깨집니다")
}
T.Case("구분선이 있어도 팝업이 만들어진다", "F-140", CaseBuildPopupWithSeparators)

; ------------------------------------------------------------------------------
; 2. 단계 순환 (계약 6~7)
; ------------------------------------------------------------------------------

CaseStartsAtFirstLevel() {
    p := MakePresenter()
    T.Equal(p.CurrentLevelIndex, 1, "처음 선택은 1단계여야 합니다")
}
T.Case("처음에는 1단계가 선택된다", "F-141", CaseStartsAtFirstLevel)

CaseHintMentionsLevelName() {
    cat := Fx.Standard()
    p := MakePresenter(cat)
    hint := p.LevelHintText(cat.LevelBySeq(2))
    T.Contains(hint, "MenuGroup2", "안내에 단계 이름이 없습니다")
}
T.Case("안내 문구에 단계 이름이 들어간다", "F-141", CaseHintMentionsLevelName)

CaseHintMentionsCyclingWhenMultiple() {
    p := MakePresenter(MakeLevels(3))
    hint := p.LevelHintText(1)
    T.True(InStr(hint, "Z"), "단계가 여럿인데 Z 를 다시 누르라는 안내가 없습니다: " . hint)
}
T.Case("단계가 여럿이면 순환 안내가 들어간다", "F-141", CaseHintMentionsCyclingWhenMultiple)

; 바뀌지 않는데 바뀐다고 안내하면 거짓말이다
CaseHintOmitsCyclingWhenSingle() {
    p := MakePresenter(MakeLevels(1))
    hint := p.LevelHintText(1)
    T.False(InStr(hint, "다시 누르면") > 0,
        "단계가 1개뿐인데 순환한다고 안내합니다: " . hint)
}
T.Case("단계가 하나면 순환 안내를 하지 않는다", "F-141", CaseHintOmitsCyclingWhenSingle)

CaseHintWorksForAllLevels() {
    cat := MakeLevels(3)
    p := MakePresenter(cat)
    loop 3
        T.True(StrLen(p.LevelHintText(A_Index)) > 0, "Level " . A_Index . " 안내가 비었습니다")
}
T.Case("모든 단계에 안내 문구가 있다", "F-141", CaseHintWorksForAllLevels)

; ------------------------------------------------------------------------------
; 3. 카탈로그 교체 (계약 8)
; ------------------------------------------------------------------------------

CaseUpdateCatalogTakesEffect() {
    p := MakePresenter(MakeLevels(1))
    T.NoThrow(() => p.BuildPopup(1))
    p.UpdateCatalog(MakeLevels(3))
    T.NoThrow(() => p.BuildPopup(3), "교체한 카탈로그의 3단계를 못 만듭니다")
}
T.Case("UpdateCatalog 후 새 내용이 반영된다", "F-142", CaseUpdateCatalogTakesEffect)

CaseUpdateCatalogResetsSelection() {
    p := MakePresenter(MakeLevels(3))
    p.UpdateCatalog(MakeLevels(1))
    T.Equal(p.CurrentLevelIndex, 1,
        "단계 수가 줄었는데 선택이 범위를 벗어난 채로 남았습니다")
}
T.Case("단계 수가 줄면 선택이 범위 안으로 돌아온다", "F-142", CaseUpdateCatalogResetsSelection)

; ------------------------------------------------------------------------------
; 4. 콜백만 부르고 직접 실행하지 않는다 (계약 4)
; ------------------------------------------------------------------------------

CaseDoesNotExecuteDirectly() {
    src := FileRead(PresenterSrc, "UTF-8")
    ; 프레젠터는 전달이 무엇인지 몰라야 한다
    T.False(InStr(src, "ComposeAdapter") > 0, "프레젠터가 어댑터를 직접 압니다")
    T.False(InStr(src, "ComposeService") > 0, "프레젠터가 전달 서비스를 직접 압니다")
    T.False(InStr(src, "ActionRegistry") > 0, "프레젠터가 액션 레지스트리를 직접 압니다")
    T.True(InStr(src, "OnSelect"), "OnSelect 콜백을 쓰지 않습니다")
}
T.Case("프레젠터는 전달을 직접 실행하지 않는다", "F-143", CaseDoesNotExecuteDirectly)

CaseMissingCallbacksDoNotCrash() {
    cat := Fx.Standard()
    T.NoThrow(() => MenuPresenter(cat, {}),
        "콜백이 없다고 생성자가 던집니다. 테스트가 일부만 줄 수 있어야 합니다")
}
T.Case("콜백이 일부 없어도 생성된다", "F-143", CaseMissingCallbacksDoNotCrash)

; ------------------------------------------------------------------------------
; 5. ★ 안전 — 수정키 해제와 단축키 개수 (계약 10)
; ------------------------------------------------------------------------------

CaseWaitsForModifierRelease() {
    src := FileRead(PresenterSrc, "UTF-8")
    T.True(InStr(src, "GetKeyState"),
        "수정키 상태를 확인하지 않습니다. 수정키를 쥔 채 입력하면 OS 가 Ctrl+Enter 로 합성할 수 있습니다")
    for k in ["LShift", "LCtrl", "LAlt", "LWin"]
        T.True(InStr(src, k), "수정키 " . k . " 해제를 기다리지 않습니다")
}
T.Case("팝업 전에 수정키 해제를 기다린다", "F-144", CaseWaitsForModifierRelease)

; 전역 단축키는 Win+Shift+Z 하나뿐이어야 한다 (DEC-08)
CaseRegistersOnlyOneHotkey() {
    src := FileRead(PresenterSrc, "UTF-8")
    hits := 0
    pos := 1
    while (pos := RegExMatch(src, "i)(^|[^.\w])Hotkey\s*\(", &m, pos)) {
        hits++
        pos += StrLen(m[0])
    }
    T.True(hits <= 3,
        "Hotkey() 호출이 " . hits . "번입니다. 등록과 해제를 넘어서면 단축키를 더 잡고 있을 수 있습니다")
    T.False(RegExMatch(src, "i)#\+e|\+#e") > 0,
        "설정창용 전역 단축키를 만들었습니다. 트레이 우클릭으로만 엽니다 (DEC-08)")
}
T.Case("전역 단축키를 하나만 등록한다", "F-144", CaseRegistersOnlyOneHotkey)

CaseNoSendKeys() {
    src := FileRead(PresenterSrc, "UTF-8")
    ; AHK v2 에서 큰따옴표 안의 큰따옴표는 "" 로 쓴다. \" 는 문자열을 끊어버린다.
    ; 그래서 정규식에 따옴표가 들어갈 때는 작은따옴표 문자열을 쓴다.
    T.False(RegExMatch(src, 'i)(^|[^.\w])Send\s*[\("]') > 0,
        "프레젠터가 키를 직접 보냅니다. 입력은 WindowDriver 만 합니다")
}
T.Case("프레젠터는 키를 직접 보내지 않는다", "F-144", CaseNoSendKeys)

; ------------------------------------------------------------------------------
; 6. 계층
; ------------------------------------------------------------------------------

CaseLayerRules() {
    src := FileRead(PresenterSrc, "UTF-8")
    T.False(RegExMatch(src, "im)^\s*#Include") > 0, "#Include 가 있습니다. 조립 루트가 포함합니다")
    T.False(RegExMatch(src, "im)^\s*global\s") > 0, "전역 변수가 있습니다")
    T.False(RegExMatch(src, "i)(^|[^.\w])FileRead\s*\(") > 0, "UI 가 파일을 직접 읽습니다")
}
T.Case("계층 규칙을 지킨다", "F-145", CaseLayerRules)

; ------------------------------------------------------------------------------
; 7. 트레이 (6단계: 엔진이 하나뿐이라 전환할 것이 없다)
; ------------------------------------------------------------------------------

CaseTrayHasNoEngineSwitch() {
    src := FileRead(PresenterSrc, "UTF-8")
    T.False(InStr(src, "OnToggleEngine") > 0, "엔진 전환 항목이 아직 남아 있습니다")
    T.False(InStr(src, 'Get("Engine")') > 0, "사라진 Engine 설정을 아직 읽습니다")
}
T.Case("트레이에 엔진 전환이 없다", "F-179", CaseTrayHasNoEngineSwitch)

; ★ 옛 트레이에 있던 것 중 새 화면이 대신하지 않는 것은 그대로 남아 있어야 한다.
;   1.0 재작성에서 기능이 조용히 빠진 전례가 있다 (CHANGELOG).
;   자동 실행 토글과 설정 폴더 열기가 그때 빠지기 쉬운 자리다.
CaseTrayKeepsEverydayItems() {
    src := FileRead(PresenterSrc, "UTF-8")
    for cb in ["OnOpenManager", "OnPreview", "OnReload", "OnOpenDataDir"
        , "OnToggleAutoStart", "IsAutoStart", "OnUpdate"
        , "OnExit"]
        T.True(InStr(src, cb) > 0, "트레이에서 " . cb . " 가 사라졌습니다")
}
T.Case("트레이가 매일 쓰는 항목을 전부 들고 있다", "F-179", CaseTrayKeepsEverydayItems)

; 콜백이 하나도 없어도 트레이는 그려져야 한다 (항목이 비활성화될 뿐).
; 이 테스트 스크립트 자신의 트레이를 건드리는 것이라 돌고 있는 앱과는 무관하다.
CaseTrayBuildsWithoutCallbacks() {
    p := MenuPresenter(Fx.Standard(), {})
    T.NoThrow(() => p._BuildTrayMenu(), "콜백이 없으면 트레이 생성이 던집니다")
}
T.Case("콜백이 없어도 트레이가 그려진다", "F-179", CaseTrayBuildsWithoutCallbacks)

; 자동 실행 체크 표시가 실제 상태와 어긋나면 없느니만 못하다.
CaseAutoStartMarkFollowsState() {
    src := FileRead(PresenterSrc, "UTF-8")
    T.Contains(src, "IsAutoStart", "자동 실행 상태를 묻지 않고 표시를 그립니다")
    T.Contains(src, "RefreshTray", "토글한 뒤 트레이를 다시 그릴 방법이 없습니다")
}
T.Case("자동 실행 표시는 실제 상태를 따른다", "F-179", CaseAutoStartMarkFollowsState)

; 설치 전에 RefreshTray 를 불러도 아무 일도 없어야 한다 (테스트가 그 상태다).
CaseRefreshTrayIsSafeBeforeInstall() {
    p := MakePresenter()
    T.NoThrow(() => p.RefreshTray(), "설치 전 RefreshTray 가 던집니다")
}
T.Case("설치 전 RefreshTray 는 아무 일도 하지 않는다", "F-179", CaseRefreshTrayIsSafeBeforeInstall)

; ★ 프레젠터는 업데이트 상태를 모른다. 글자는 루트가 UpdateLabel 로 준다 (1.4.0).
;   그래서 이 파일에는 업데이트 판단에 쓰이는 이름이 하나도 없어야 한다.
CaseUpdateItemKnowsNoUpdateState() {
    src := FileRead(PresenterSrc, "UTF-8")
    T.Contains(src, "UpdateLabel", "트레이 글자를 루트에게서 받지 않습니다")
    for forbidden in ["UpdatePlan", "UpdateManager", "available", "LatestVersion"] {
        one := forbidden
        T.False(InStr(src, one) > 0,
            "★ 프레젠터가 업데이트 상태를 직접 압니다: " . one)
    }
}
T.Case("★ 프레젠터는 업데이트 상태를 모른다", "F-179", CaseUpdateItemKnowsNoUpdateState)

; 루트가 준 글자가 트레이에 그대로 걸린다. 없는 항목을 고치려 하면 Menu 가 던진다.
CaseUpdateItemUsesRootLabel() {
    p := MenuPresenter(Fx.Standard(), {
        OnUpdate: (*) => 0,
        UpdateLabel: (*) => "⬆ 새 버전 v9.9.9 설치하기"
    })
    p._BuildTrayMenu()
    T.NoThrow(() => A_TrayMenu.Uncheck("⬆ 새 버전 v9.9.9 설치하기"),
        "루트가 준 글자가 트레이에 없습니다")
}
T.Case("트레이 업데이트 글자는 루트가 준다", "F-179", CaseUpdateItemUsesRootLabel)

; ★ 글자 콜백이 던지거나 빈 글자를 주면 고정 글자로 그린다. 트레이가 안 그려지면
;   설정 · 종료까지 같이 잃는다.
ThrowingUpdateLabel(*) {
    throw Error("boom")
}
CaseUpdateLabelFailureFallsBack() {
    p := MenuPresenter(Fx.Standard(), {
        OnUpdate: (*) => 0,
        UpdateLabel: ThrowingUpdateLabel
    })
    T.NoThrow(() => p._BuildTrayMenu(), "★ 글자 콜백이 던지면 트레이가 깨집니다")
    T.NoThrow(() => A_TrayMenu.Uncheck(MenuPresenter.UpdateLabelDefault),
        "고정 글자로 돌아가지 않았습니다")

    q := MenuPresenter(Fx.Standard(), { OnUpdate: (*) => 0, UpdateLabel: (*) => "  " })
    q._BuildTrayMenu()
    T.NoThrow(() => A_TrayMenu.Uncheck(MenuPresenter.UpdateLabelDefault),
        "빈 글자를 그대로 걸었습니다")
}
T.Case("★ 글자 콜백이 실패해도 트레이가 그려진다", "F-179", CaseUpdateLabelFailureFallsBack)

; 프레젠터의 고정 글자와 L1 의 기본 글자가 같다. 둘이 다르면 업데이터가 뜬 PC 와
; 못 뜬 PC 의 트레이가 다르게 보인다. 이제 둘 다 같은 화면 언어 표(tray.update)에서 오므로
; 세 언어 모두에서 같은지 값으로 묶는다.
CaseUpdateLabelDefaultsAgree() {
    T.Equal(MenuPresenter.UpdateLabelDefault, "ℹ 정보 · 업데이트", "한국어 기본 글자가 바뀌었습니다")
    T.Equal(UpdatePlan.DefaultTrayLabel(Lang("ko")), MenuPresenter.UpdateLabelDefault,
        "★ 트레이 기본 글자가 UpdatePlan 과 다릅니다")
    for code in ["ko", "en", "pl"] {
        lg := Lang(code)
        T.Equal(UpdatePlan.DefaultTrayLabel(lg), lg.Tr("tray.update"),
            "★ " . code . " 트레이 기본 글자가 UpdatePlan 과 다릅니다")
    }
}
T.Case("트레이 기본 글자가 UpdatePlan 과 같다", "F-179", CaseUpdateLabelDefaultsAgree)

; ★ 1.4.1: [ℹ 정보] 와 [업데이트...] 를 [ℹ 정보 · 업데이트] 하나로 합쳤다.
;   둘 다 남아 있으면 같은 버전을 두 창이 따로 보여준다.
CaseAboutMergedIntoUpdateItem() {
    src := FileRead(PresenterSrc, "UTF-8")
    T.False(InStr(src, '"OnAbout"') > 0, "★ 따로 있던 [ℹ 정보] 항목이 남아 있습니다")
    T.Contains(MenuPresenter.UpdateLabelDefault, "정보", "합친 항목 글자에 '정보' 가 없습니다")
    T.Contains(MenuPresenter.UpdateLabelDefault, "업데이트")

    p := MenuPresenter(Fx.Standard(), { OnUpdate: (*) => 0 })
    p._BuildTrayMenu()
    T.NoThrow(() => A_TrayMenu.Uncheck("ℹ 정보 · 업데이트"), "트레이에 합친 항목이 없습니다")
    T.Throws(() => A_TrayMenu.Uncheck("ℹ 정보"), "", "★ 옛 [ℹ 정보] 항목이 트레이에 남아 있습니다")
}
T.Case("★ 정보와 업데이트는 트레이 항목 하나다", "F-179", CaseAboutMergedIntoUpdateItem)

; 콜백이 없어도(업데이터가 못 떴을 때) 트레이가 그려져야 한다
CaseTrayBuildsWithoutUpdater() {
    p := MenuPresenter(Fx.Standard(), {})
    T.NoThrow(() => p._BuildTrayMenu(), "업데이터 콜백이 없으면 트레이가 깨집니다")
}
T.Case("업데이터가 없어도 트레이가 그려진다", "F-179", CaseTrayBuildsWithoutUpdater)

; ------------------------------------------------------------------------------
; 8. ★★ 콜백을 **실제로 불러 본다**
;
;    1.1.1 이 여기서 터졌다. AHK v2 는 obj.Prop(a, b) 처럼 **메서드 문법**으로 부르면
;    obj 를 첫 인자로 끼워 넣는다. 받는 쪽이 (*) 면 조용히 넘어가지만, 인자 개수를
;    정확히 적은 함수는 "Too many parameters passed to function" 으로 죽는다.
;    조립 루트의 EngineSelect(level, menuRow) 가 그렇게 죽었다 — 메뉴 항목을 고르는
;    바로 그 순간에.
;
;    그동안 이 파일은 콜백을 **정의만 하고 한 번도 부르지 않았다.** 그래서 네 군데가
;    전부 틀린 채로 지나갔다. 아래 검사들이 그 구멍이다.
;
;    obj.Prop(1,2) -> 3개 도착 / obj.Prop.Call(1,2) -> 2개 도착
; ------------------------------------------------------------------------------

; ★ 이것이 사고를 그대로 재현한다. (lv, row) 는 인자 2개짜리라, 하나라도 더 오면 던진다.
CaseSelectAcceptsExactArityCallback() {
    cat := Fx.Standard()
    hits := []
    p := MenuPresenter(cat, { OnSelect: (lv, row) => hits.Push(row.Level2) })
    T.NoThrow(() => p._FireSelect(cat.Levels[1], cat.MenuRows[1]),
        "★ 인자 개수를 정확히 적은 OnSelect 가 터집니다."
        . " 콜백을 .Call() 이 아니라 메서드 문법으로 부르고 있습니다")
    T.Equal(hits.Length, 1, "OnSelect 가 불리지 않았습니다")
}
T.Case("★★ 인자를 정확히 적은 OnSelect 가 동작한다", "F-220", CaseSelectAcceptsExactArityCallback)

CaseSelectGetsExactlyTwoArguments() {
    cat := Fx.Standard()
    counts := []
    p := MenuPresenter(cat, { OnSelect: (args*) => counts.Push(args.Length) })
    p._FireSelect(cat.Levels[1], cat.MenuRows[1])
    T.Equal(counts.Length, 1, "OnSelect 가 불리지 않았습니다")
    T.Equal(counts[1], 2,
        "★ OnSelect 에 인자가 " . counts[1] . "개 갔습니다. 단계와 메뉴 줄 2개여야 합니다")
}
T.Case("★ OnSelect 는 인자 2개를 받는다", "F-220", CaseSelectGetsExactlyTwoArguments)

CaseSelectPassesLevelAndRow() {
    cat := Fx.Standard()
    seen := ""
    p := MenuPresenter(cat, { OnSelect: (lv, row) => seen := lv.Name . "|" . row.Level2 })
    p._FireSelect(cat.Levels[1], cat.MenuRows[1])
    T.Contains(seen, "|", "단계와 메뉴 줄이 그대로 전달되지 않았습니다")
    T.Equal(seen, cat.Levels[1].Name . "|" . cat.MenuRows[1].Level2,
        "★ 순서가 뒤바뀌었거나 다른 것이 전달됐습니다")
}
T.Case("★ OnSelect 가 받는 것이 단계와 메뉴 줄이다", "F-220", CaseSelectPassesLevelAndRow)

; 트레이 항목 콜백은 인자를 **하나도** 받지 않아야 한다
CaseTriggerGetsNoArguments() {
    counts := []
    p := MenuPresenter(Fx.Standard(), { OnPreview: (args*) => counts.Push(args.Length) })
    p._Trigger("OnPreview")
    T.Equal(counts.Length, 1, "콜백이 불리지 않았습니다")
    T.Equal(counts[1], 0, "★ 트레이 콜백에 인자가 " . counts[1] . "개 갔습니다")
}
T.Case("★ 트레이 콜백은 인자를 받지 않는다", "F-220", CaseTriggerGetsNoArguments)

; 인자를 하나도 안 적은 콜백(가장 흔한 모양)도 터지면 안 된다
CaseTriggerAcceptsZeroArityCallback() {
    fired := false
    p := MenuPresenter(Fx.Standard(), { OnReload: () => fired := true })
    T.NoThrow(() => p._Trigger("OnReload"),
        "★ 인자 없는 콜백이 터집니다")
    T.True(fired, "콜백이 불리지 않았습니다")
}
T.Case("★ 인자 없는 트레이 콜백이 동작한다", "F-220", CaseTriggerAcceptsZeroArityCallback)

; 트레이를 그릴 때 부르는 두 콜백도 같은 함정에 있었다
CaseTrayLabelCallbacksUseExactArity() {
    autoCalls := []
    p := MenuPresenter(Fx.Standard(), {
        IsAutoStart: (args*) => (autoCalls.Push(args.Length), true),
        OnUpdate: () => 0,
        OnToggleAutoStart: () => 0
    })
    T.NoThrow(() => p._BuildTrayMenu(), "트레이를 그리다 터집니다")
    T.Equal(autoCalls.Length, 1, "IsAutoStart 가 불리지 않았습니다")
    T.Equal(autoCalls[1], 0, "★ IsAutoStart 에 인자가 " . autoCalls[1] . "개 갔습니다")
}
T.Case("★ 트레이 글자 콜백도 인자를 받지 않는다", "F-220", CaseTrayLabelCallbacksUseExactArity)

; 소스에서도 못 박는다. .Call() 없이 콜백을 부르면 같은 사고가 돌아온다.
CaseCallbacksAlwaysUseCall() {
    src := FileRead(PresenterSrc, "UTF-8")
    code := ""
    for line in StrSplit(src, "`n") {
        if (SubStr(Trim(line), 1, 1) = ";")
            continue
        code .= line . "`n"
    }
    T.False(RegExMatch(code, "this\._cbs\.[A-Za-z%][A-Za-z0-9_%]*\s*\(") > 0,
        "★ 콜백을 메서드 문법으로 부릅니다. .Call() 을 써야 인자가 하나 더 가지 않습니다")
}
T.Case("★ 콜백은 언제나 .Call() 로 부른다", "F-220", CaseCallbacksAlwaysUseCall)

; Install 은 실제 전역 단축키를 등록하므로 테스트에서 부르지 않는다.
; 대신 두 메서드가 존재하고 짝을 이루는지만 확인한다.
CaseInstallUninstallExist() {
    src := FileRead(PresenterSrc, "UTF-8")
    ; ★ 전에는 InStr(src, "Install()") 였다. 맨 InStr 은 **대소문자를 무시**하므로
    ;   "Uninstall()" 에 걸렸다 — 증명: InStr("    Uninstall() {", "Install()") = 7.
    ;   즉 Install 을 통째로 지워도 이 케이스는 통과했다. 헛돌던 단언이다.
    ;   줄 맨 앞에 붙여 **정의**만 찾는다. RegExMatch 는 대소문자를 구분한다.
    T.True(RegExMatch(src, "m)^\s*Install\(\)\s*\{") > 0, "Install 정의가 없습니다")
    T.True(RegExMatch(src, "m)^\s*Uninstall\(\)\s*\{") > 0, "Uninstall 정의가 없습니다")
}
T.Case("Install 과 Uninstall 이 짝으로 있다", "F-145", CaseInstallUninstallExist)


; ------------------------------------------------------------------------------
; 1단 구분선이 실제로 팝업에 들어가는가 (F-140)
;
; ★ 예전 테스트는 "던지지 않는다" 만 봤다. 그래서 구분선이 **하나도 안 그려지고
;   있다는 것**을 아무도 몰랐다. Catalog.Level1Names 가 구분선을 빼고 주는데
;   팝업이 그걸 쓰고 있었다 — 구분선을 그리는 가지는 죽은 코드였다.
;   AHK 의 Menu 는 안을 들여다볼 수 없으므로, 팝업이 **무엇을 받아 그리는지**를 본다.
; ------------------------------------------------------------------------------

CasePopupDrawsFromEntriesNotNames() {
    src := FileRead(A_ScriptDir . "\..\src\ui\MenuPresenter.ahk", "UTF-8")
    pos := InStr(src, "BuildPopup(level) {")
    T.True(pos > 0, "BuildPopup 을 찾지 못했습니다")
    body := SubStr(src, pos, 900)
    T.True(InStr(body, "Level1Entries(") > 0,
        "★ 팝업이 구분선 없는 목록(Level1Names)을 쓰고 있습니다")
    T.False(InStr(body, "Level1Names(") > 0,
        "★ 팝업이 아직 Level1Names 를 씁니다. 구분선이 그려지지 않습니다")
}
T.Case("★ 팝업은 구분선이 든 목록으로 그린다", "F-140", CasePopupDrawsFromEntriesNotNames)

CasePopupInputHasSeparator() {
    ; 팝업이 받아 그리는 목록에 구분선이 실제로 들어 있다
    cat := Fx.Standard()
    got := cat.Level1Entries(1)
    found := false
    for e in got {
        if (e = MenuRow.SeparatorToken)
            found := true
    }
    T.True(found, "★ 팝업이 받는 목록에 1단 구분선이 없습니다")
    T.NoThrow(() => MakePresenter(cat).BuildPopup(1),
        "구분선이 든 목록으로 팝업을 만들지 못했습니다")
}
T.Case("★ 1단 구분선이 팝업 입력에 들어 있다", "F-140", CasePopupInputHasSeparator)


; ------------------------------------------------------------------------------
; 트레이에서 파일을 건드리는 길은 하나뿐이다 (F-143)
;
; ★ 예전에는 [클립보드 서식을 본문에 저장] 이라는 항목이 있었다. 실제로는 저장하지
;   않고 본문 탭을 열어 줄 뿐이었는데 이름이 저장을 약속해서, "어느 본문이
;   덮어써지는 거냐" 는 오해를 샀다. 같은 기능이 설정 화면에 이미 있으므로 지웠다.
; ------------------------------------------------------------------------------

CaseSettingsItemsReadAsOneGroup() {
    ; 설정을 다루는 세 항목은 같은 말투여야 한다 — 다 "설정" 으로 시작하고
    ; 동사만 다르다. 무엇이 다른지 읽는 순간 알 수 있어야 한다.
    ; (화면 언어 기반(P0)부터 글자는 화면 언어 표에 있다. 소스에는 키가 있고, 한국어 글자는 표에서 읽는다)
    src := FileRead(PresenterSrc, "UTF-8")
    ko := Lang("ko")
    for pair in [["tray.settings", "설정 고치기"], ["tray.openDataDir", "설정 파일 폴더 열기"]
        , ["tray.reload", "설정 다시 읽기"]] {
        T.True(InStr(src, '"' . pair[1] . '"') > 0, "트레이에 [" . pair[1] . "] 키가 없습니다")
        T.Contains(ko.Tr(pair[1]), pair[2], "한국어 글자가 바뀌었습니다: " . pair[1])
    }

    ; 세 항목이 붙어 있어야 한다 (사이에 구분선이 끼면 묶음이 아니다)
    a := InStr(src, '"tray.settings"')
    b := InStr(src, '"tray.openDataDir"')
    c := InStr(src, '"tray.reload"')
    T.True(a < b && b < c, "★ 설정 세 항목의 차례가 흐트러졌습니다")
    T.False(InStr(SubStr(src, a, c - a), "A_TrayMenu.Add()") > 0,
        "★ 설정 세 항목 사이에 구분선이 끼어 묶음이 깨졌습니다")
}
T.Case("★ 설정 세 항목이 한 묶음으로 읽힌다", "F-143", CaseSettingsItemsReadAsOneGroup)

CaseNoClipboardBodyItem() {
    src := FileRead(PresenterSrc, "UTF-8")
    T.False(InStr(src, "OnImportBody") > 0,
        "★ 트레이의 클립보드 본문 항목이 되살아났습니다")
    T.False(InStr(src, "클립보드 서식") > 0,
        "★ 클립보드 서식 항목이 트레이에 다시 생겼습니다")
}
T.Case("★ 트레이에 클립보드 본문 항목이 없다", "F-143", CaseNoClipboardBodyItem)

; ★ 단계 제목과 이름이 겹치는 그룹: Windows 메뉴 규칙으로 같으면(Straße · STRASSE) 제목을 두지 않는다
CaseLevelTitleClashUsesMenuRule() {
    lv := [Fx.Level("1", "Straße"), Fx.Level("2", "B")]
    title := Lang("ko").Tr("root.popupLevel", 1, 2, "STRASSE")
    cat := Catalog(lv, [Fx.Item("1", title, "X", "G1"), Fx.Item("2", "M", "Y", "G1")], [Fx.Rcpt("G1", "a@corp.example")], [])
    popup := MenuPresenter(cat, {}).BuildPopup(1)
    st := DllCall("GetMenuState", "ptr", popup.Handle, "uint", 0, "uint", 0x400, "uint")
    T.True((st & 0x10) != 0, "첫 항목은 하위 메뉴(그룹)여야 합니다")
    T.Equal(st & 0x3, 0, "★ 단계 제목이 진짜 그룹을 비활성으로 만들었습니다")
}
T.Case("★ 단계 제목이 이름 겹치는 그룹을 끄지 않는다 (Straße · STRASSE)", "F-143", CaseLevelTitleClashUsesMenuRule)

; ★ 앱 항목(설정 · 미리보기 · 다시 읽기)과 이름이 같은 사용자 그룹도 그대로 남는다
CaseUtilityNameNeverReplacesAUserGroup() {
    ko := Lang("ko")
    names := [ko.Tr("root.popupManager"), ko.Tr("root.popupPreview"), ko.Tr("root.popupReload")]
    rows := []
    for n in names
        rows.Push(Fx.Item("1", n, "X", "G1"))
    cat := Catalog([Fx.Level("1", "A")], rows, [Fx.Rcpt("G1", "a@corp.example")], [])
    popup := MenuPresenter(cat, {}).BuildPopup(1)
    ; 그룹 3 + 구분선 1 + 앱 항목 3
    T.Equal(DllCall("GetMenuItemCount", "ptr", popup.Handle), 7, "★ 앱 항목이 사용자 그룹을 덮어썼습니다")
    loop 3 {
        T.Equal(MenuItemText(popup, A_Index - 1), names[A_Index])
        T.True((MenuItemFlags(popup, A_Index - 1) & 0x10) != 0, "★ 그룹이 하위 메뉴가 아닙니다: " . names[A_Index])
        T.Equal(MenuItemText(popup, A_Index + 3), names[A_Index] . " ·", "앱 항목은 표시를 붙여 따로 있어야 합니다")
    }
}
T.Case("★ 앱 항목이 이름 같은 사용자 그룹을 덮지 않는다", "F-143", CaseUtilityNameNeverReplacesAUserGroup)

ExitApp T.Summary()
