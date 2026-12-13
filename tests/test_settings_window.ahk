#Requires AutoHotkey v2.0

; ==============================================================================
; test_manager_window.ahk - ui/SettingsWindow.ahk 검증
;
; 설정 화면은 사람이 눌러야 하므로 버튼 동작 자체는 테스트할 수 없다.
; 그래서 두 가지로 나눠 검증한다.
;
;   1. 표를 만드는 함수는 static 순수 함수다 (BuildMenuTable 등).
;      창을 띄우지 않고 "화면에 무엇이 보일지" 를 그대로 확인한다.
;   2. 창 자체는 Show(false) 로 **띄우지 않고** 만든다. 컨트롤 좌표 오타,
;      없는 컬럼 참조, 자료 채우기 오류는 여기서 전부 터진다.
;
; 여기서 꼭 지켜야 하는 것:
;   - 화면 줄 번호와 EditSession 안의 위치를 절대 섞지 않는다
;     (섞으면 고른 줄이 아닌 다른 줄이 지워진다)
;   - 전달이 아닌 줄에는 받는 사람을 보여주지 않는다 (메일을 만들지 않으므로)
;   - 설정 화면에서 '명령 실행' 동작을 만들 수 없다 (SPEC NG-05)
; ==============================================================================

#Include TestHarness.ahk
#Include ..\src\infra\AppPaths.ahk
#Include ..\src\infra\CsvStore.ahk
; SettingsStore 가 전달 키를 검증할 때 WindowDriver.IsSendKeystroke 를 쓴다.
; 빼먹으면 #Warn 경고 창이 떠서 테스트가 멈춘다 (ARCHITECTURE.md §2.7).
#Include ..\src\infra\WindowDriver.ahk
#Include ..\src\domain\Models.ahk
#Include ..\src\domain\ActionRegistry.ahk
#Include ..\src\domain\Catalog.ahk
#Include ..\src\domain\RecipientMigration.ahk
#Include ..\src\domain\EditSession.ahk
#Include ..\src\domain\TableDiff.ahk
#Include ..\src\domain\HtmlTidy.ahk
#Include ..\src\infra\FileHasher.ahk
#Include ..\src\infra\ExcelBridge.ahk
#Include ..\src\domain\WorkbookSchema.ahk
; SettingsStore 의 Channel 스키마가 UpdatePlan 의 정의를 읽는다 (먼저 포함해야 한다).
#Include ..\src\domain\ReleaseJson.ahk
#Include ..\src\domain\I18n.ahk
#Include ..\src\domain\StringsCore.ahk
#Include ..\src\domain\StringsSettings.ahk
#Include ..\src\domain\StringsPreview.ahk
#Include ..\src\domain\StringsRoot.ahk
#Include ..\src\domain\StringsWorkbook.ahk
#Include ..\src\domain\StringsData.ahk
#Include ..\src\domain\StringsDomain.ahk
#Include ..\src\domain\UpdatePlan.ahk
#Include ..\src\app\SettingsStore.ahk
#Include ..\src\app\Repository.ahk
; ★ 새 창이 통합문서·발행·복원 서비스를 부른다. 여기서 직접 쓰지 않더라도
;   포함해야 "할당되지 않은 변수" 경고가 나지 않는다.
#Include ..\src\app\CandidateCheck.ahk
#Include ..\src\app\SettingsPublisher.ahk
#Include ..\src\app\WorkbookService.ahk
#Include ..\src\app\SnapshotRestore.ahk
#Include ..\src\app\SettingsSnapshots.ahk
#Include ..\src\app\SettingsChanges.ahk
#Include ..\src\ui\AskDialog.ahk
#Include ..\src\ui\SettingsWindow.ahk
#Include fixtures\CatalogFixture.ahk

T.Init("SettingsWindow")

global MgrSrc := A_ScriptDir . "\..\src\ui\SettingsWindow.ahk"
global SchemaDir := A_ScriptDir . "\..\docs\schema-examples"

NewSession() {
    p := WithoutExampleDomain(Fx.StandardParts())
    return EditSession(p.Levels, p.Menus, p.Groups, p.Bodies)
}

; 공용 픽스처의 @corp.example 을 사내용 도메인(.internal)으로 바꾼 사본 - 이 창의 시험은 경고 없는
; 깨끗한 설정을 전제로 한다 (예시 주소 경고는 1.5.1 에 생겼고, tests\test_catalog.ahk 가 본다).
WithoutExampleDomain(p) {
    for g in p.Groups
        g.Email := StrReplace(g.Email, "@corp.example", "@corp.internal")
    for m in p.Menus {
        m.ToEmails := StrReplace(m.ToEmails, "@corp.example", "@corp.internal")
        m.CcEmails := StrReplace(m.CcEmails, "@corp.example", "@corp.internal")
    }
    return p
}

; 실제 .tsv 네 개가 있는 임시 폴더
NewDataDir() {
    dir := T.TempDir()
    FileCopy(SchemaDir . "\*.tsv", dir . "\")
    ; 예시 자료의 @corp.example 은 예약된 예시 도메인이라 검증이 "예시 주소" 경고를 낸다 (1.5.1).
    ;   이 창의 시험은 **깨끗한 설정**을 전제로 하므로 사내용 도메인(.internal, 예시가 아님)으로 바꾼다.
    ;   경고 자체는 tests\test_catalog.ahk 가 본다.
    loop files dir . "\*.tsv" {
        txt := CsvStore.ReadText(A_LoopFileFullPath)
        if InStr(txt, "@corp.example")
            CsvStore.WriteTextAtomic(A_LoopFileFullPath, StrReplace(txt, "@corp.example", "@corp.internal"))
    }
    DirCreate(dir . "\bodies")
    ; ★ 본문 표가 가리키는 HTML 을 실제로 만든다.
    ;
    ;   실제 설정 폴더에는 이 파일들이 있다. 없는 채로 두면 적용 전 검사가
    ;   (옳게) 거절하므로, 픽스처가 실제와 달라서 테스트가 실패하게 된다.
    ;   이름을 여기 박지 않고 **표에서 읽는다** - 자료가 바뀌어도 따라온다.
    txt := CsvStore.ReadText(dir . "\" . BodyTemplate.TableName)
    lines := StrSplit(txt, "`n")
    if (lines.Length < 2)
        return dir
    head := StrSplit(Trim(lines[1], "`r"), "`t")
    col := 0
    for i, h in head {
        if (Trim(h) = "file_name")
            col := i
    }
    if (col = 0)
        return dir
    loop lines.Length - 1 {
        cells := StrSplit(Trim(lines[A_Index + 1], "`r"), "`t")
        if (cells.Length < col)
            continue
        name := Trim(cells[col])
        if (name != "")
            FileAppend("<html><body><p>본문</p></body></html>", dir . "\bodies\" . name, "UTF-8")
    }
    return dir
}

; 만들어 둔 창들. 끝에 한꺼번에 Destroy 한다 - 아래 주석 참고.
global OpenWindows := []

; ★ 만든 창을 그냥 두고 끝내면 종료가 불안정하다.
;
;   Gui 와 ListView 를 들고 있는 창을 여러 개 만들어 둔 채 ExitApp 하면
;   AutoHotkey 가 정리하다 **절반쯤의 확률로** 0xC0000005 로 죽는다. 케이스가
;   늘어 창이 11개가 되자 빌드가 이따금 깨졌다 (테스트는 전부 통과한 뒤였다).
;   사람이 쓸 때는 창이 하나뿐이라 드러나지 않는 자리다.
;
;   테스트가 끝나면 우리가 직접 닫는다. "가끔 깨지는 빌드" 는 고장 난 빌드다.
CloseOpenWindows() {
    global OpenWindows
    for mw in OpenWindows
        try mw.Destroy()
    OpenWindows := []
}

; 창을 띄우지 않고 만든다.
; notes 에 배열을 주면 알림 창 대신 그 배열로 글이 들어온다 — MsgBox 가 뜨면
; 테스트가 영영 멈추므로, 알림을 내는 길을 검증하려면 이쪽이 필요하다.
OpenWindow(dir, notes := "", confirm := "") {
    global OpenWindows
    repo := Repository(dir)
    repo.Load()
    deps := { Repo: repo, DataDir: dir, Clip: "", Shell: "", OnApplied: "" }
    if IsObject(notes)
        deps.Notify := (text) => notes.Push(text)
    if IsObject(confirm)
        deps.Confirm := confirm
    mw := SettingsWindow(deps)
    mw.Show(false)
    OpenWindows.Push(mw)
    return mw
}

; ==============================================================================
; 1. 메뉴 표
; ==============================================================================

T.Case("메뉴 표는 고른 누름 횟수의 줄만 보여준다", "MGR-01", (*) => (
    ses := NewSession(),
    rows := SettingsWindow.BuildMenuTable(ses, "1"),
    T.Equal(rows.Length, ses.RowsForSeq("1").Length),
    T.Equal(rows[1].No, "01")
))

T.Case("★ 표의 Index 는 EditSession 안의 위치다", "MGR-01", (*) => (
    ; 화면 줄 번호(No)와 섞으면 고른 줄이 아닌 다른 줄이 지워진다.
    ses := NewSession(),
    rows := SettingsWindow.BuildMenuTable(ses, "2"),
    T.True(rows.Length > 0),
    T.NotEqual(rows[1].Index, rows[1].No, "2번 누름의 첫 줄은 전체에서 첫 줄이 아니다"),
    T.Equal(ses.MenuRows[rows[1].Index].Seq, "2")
))

T.Case("1단 구분선은 구분선으로 보인다", "MGR-02", (*) => (
    ses := NewSession(),
    rows := SettingsWindow.BuildMenuTable(ses, "1"),
    T.True(CountSeps(rows) > 0, "구분선 줄이 하나도 없습니다")
))

; 1.5.1: 받는 사람 칸이 넷이 되어도 표의 받는 사람 · 참조 열은 하나씩 - 그룹과 주소를 이어 보인다
T.Case("메뉴 표의 받는 사람 · 참조는 그룹과 주소를 이어 보인다", "MGR-02", (*) => (
    T.Equal(SettingsWindow.JoinCells("grpA;eRole1", "kim@corp.internal"), "grpA;eRole1; kim@corp.internal"),
    T.Equal(SettingsWindow.JoinCells("", "kim@corp.internal"), "kim@corp.internal"),
    T.Equal(SettingsWindow.JoinCells("grpA", ""), "grpA"),
    T.Equal(SettingsWindow.JoinCells(" ", " "), "")
))

CountSeps(rows) {
    n := 0
    for r in rows {
        if (r.IsSep)
            n++
    }
    return n
}

T.Case("구분선 줄에는 받는 사람과 본문을 비워 둔다", "MGR-02", (*) => (
    ses := NewSession(),
    rows := SettingsWindow.BuildMenuTable(ses, "1"),
    sep := FirstSep(rows),
    T.NotEqual(sep, "", "구분선 줄을 찾지 못했습니다"),
    T.Equal(sep.To, ""),
    T.Equal(sep.Cc, ""),
    T.Equal(sep.Body, ""),
    T.Contains(sep.Level1, "구분선")
))

FirstSep(rows) {
    for r in rows {
        if (r.IsSep)
            return r
    }
    return ""
}

T.Case("★ 전달이 아닌 줄은 받는 사람을 (안 씀) 으로 보여준다", "MGR-03", (*) => (
    ; 상용구 삽입 줄에 수신자가 찍히면 "이 사람들에게 간다" 고 읽는다. 그런 일은 없다.
    p := Fx.StandardParts(),
    p.Menus.Push(Fx.Act("1", "Tools", "Insert Template", "pastesnippet", "", "BODY1")),
    ses := EditSession(p.Levels, p.Menus, p.Groups, p.Bodies),
    rows := SettingsWindow.BuildMenuTable(ses, "1"),
    tool := FindRow(rows, "Tools", "Insert Template"),
    T.NotEqual(tool, ""),
    T.Equal(tool.To, SettingsWindow.NotUsedText),
    T.Equal(tool.Cc, SettingsWindow.NotUsedText),
    T.Equal(tool.Action, "상용구 삽입"),
    T.Equal(tool.Body, "BODY1", "본문은 쓰이므로 보여야 한다")
))

FindRow(rows, l1, l2) {
    for r in rows {
        if (r.Level1 == l1 && r.Level2 == l2)
            return r
    }
    return ""
}

T.Case("URL 열기 줄은 비고 칸에 주소를 함께 보여준다", "MGR-03", (*) => (
    p := Fx.StandardParts(),
    p.Menus.Push(Fx.Act("1", "Tools", "Portal", "openurl", "https://portal.corp.example")),
    ses := EditSession(p.Levels, p.Menus, p.Groups, p.Bodies),
    rows := SettingsWindow.BuildMenuTable(ses, "1"),
    row := FindRow(rows, "Tools", "Portal"),
    T.NotEqual(row, ""),
    T.Equal(row.Action, "URL 열기"),
    T.Contains(row.Note, "https://portal.corp.example")
))

T.Case("본문이 없는 줄은 (본문 없음) 으로 보인다", "MGR-03", (*) => (
    ses := NewSession(),
    rows := SettingsWindow.BuildMenuTable(ses, "3"),
    T.Equal(rows[1].Body, SettingsWindow.NoBodyText, "3번 누름은 body_id=NONE 이다")
))

CaseDisabledMenuRowStaysInTable() {
    p := Fx.StandardParts()
    p.Menus.Push(Fx.Item("1", "Off group", "Off item", "EmailTo1", "", "", "0"))
    ses := EditSession(p.Levels, p.Menus, p.Groups, p.Bodies)
    rows := SettingsWindow.BuildMenuTable(ses, "1")
    off := 0
    for r in rows {
        if !r.Enabled
            off++
    }
    T.Equal(off, 1, "꺼둔 줄이 표에 없거나 켜진 것으로 나옵니다")
}
T.Case("꺼둔 줄도 표에 남고 꺼졌다고 표시된다", "MGR-04", CaseDisabledMenuRowStaysInTable)

T.Case("없는 누름 횟수를 물으면 빈 표를 돌려준다", "MGR-04", (*) => (
    ses := NewSession(),
    T.Equal(SettingsWindow.BuildMenuTable(ses, "99").Length, 0)
))

T.Case("세션이 없으면 던지지 않고 빈 표를 돌려준다", "MGR-04", (*) => (
    T.Equal(SettingsWindow.BuildMenuTable("", "1").Length, 0),
    T.Equal(SettingsWindow.BuildGroupTable("").Length, 0),
    T.Equal(SettingsWindow.BuildBodyTable("").Length, 0)
))

; ==============================================================================
; 2. 그룹 표 · 본문 표
; ==============================================================================

T.Case("그룹 표는 인원수와 쓰임을 함께 보여준다", "MGR-05", (*) => (
    ses := NewSession(),
    rows := SettingsWindow.BuildGroupTable(ses),
    row := FindGroup(rows, "Common_1"),
    T.NotEqual(row, ""),
    T.Equal(row.Count, ses.GroupMembers("Common_1").Length),
    T.Equal(row.UsedCount, ses.GroupUsage("Common_1").Length),
    T.True(row.UsedCount > 0, "Common_1 은 메뉴에서 쓰인다")
))

FindGroup(rows, gid) {
    for r in rows {
        if (r.GroupId == gid)
            return r
    }
    return ""
}

T.Case("쓰이지 않는 그룹의 쓰임은 0 이다 (지워도 안전하다는 뜻)", "MGR-05", (*) => (
    p := Fx.StandardParts(),
    p.Groups.Push(Fx.Rcpt("UNUSED_GRP", "nobody@corp.example", "Nobody")),
    ses := EditSession(p.Levels, p.Menus, p.Groups, p.Bodies),
    row := FindGroup(SettingsWindow.BuildGroupTable(ses), "UNUSED_GRP"),
    T.Equal(row.UsedCount, 0)
))

T.Case("꺼둔 주소는 인원수에서 활성/전체로 구분된다", "MGR-05", (*) => (
    p := Fx.StandardParts(),
    p.Groups.Push(Fx.Rcpt("Common_1", "off.person@corp.example", "Off", "0")),
    ses := EditSession(p.Levels, p.Menus, p.Groups, p.Bodies),
    members := ses.GroupMembers("Common_1"),
    row := FindGroup(SettingsWindow.BuildGroupTable(ses), "Common_1"),
    T.Equal(row.Count, members.Length),
    T.Equal(row.Active, members.Length - 1)
))

T.Case("그룹 구성원 표의 Index 도 EditSession 안의 위치다", "MGR-06", (*) => (
    ses := NewSession(),
    rows := SettingsWindow.BuildMemberTable(ses, "Common_1"),
    T.True(rows.Length > 0),
    T.Equal(ses.Groups[rows[1].Index].Email, rows[1].Email)
))

T.Case("본문 표는 쓰임을 보여준다", "MGR-07", (*) => (
    ses := NewSession(),
    rows := SettingsWindow.BuildBodyTable(ses),
    T.Equal(rows.Length, ses.Bodies.Length),
    row := FindBody(rows, "BODY1"),
    T.NotEqual(row, ""),
    T.Equal(row.UsedCount, ses.BodyUsage("BODY1").Length),
    T.True(row.UsedCount > 0)
))

FindBody(rows, bid) {
    for r in rows {
        if (r.BodyId == bid)
            return r
    }
    return ""
}

; ==============================================================================
; 3. 표시 문구
; ==============================================================================

T.Case("동작 이름을 사람 말로 바꿔 보여준다", "MGR-08", (*) => (
    T.Equal(ActionRegistry.DisplayName(""), "전달"),
    T.Equal(ActionRegistry.DisplayName("forward"), "전달"),
    T.Equal(ActionRegistry.DisplayName("PasteSnippet"), "상용구 삽입"),
    T.Equal(ActionRegistry.DisplayName("openurl"), "URL 열기"),
    T.Equal(ActionRegistry.DisplayName("무언가새로운것"), "무언가새로운것",
        "모르는 동작은 이름을 그대로 보여준다")
))

T.Case("단계 이름표에 누름 횟수가 들어간다", "MGR-09", (*) => (
    ses := NewSession(),
    txt := SettingsWindow.LevelLabel(ses.Levels[1]),
    T.Contains(txt, "1번 누름"),
    T.Contains(txt, "MenuGroup1")
))

T.Case("꺼둔 단계는 이름표에 꺼짐이 붙는다", "MGR-09", (*) => (
    p := Fx.StandardParts(),
    p.Levels.Push(Fx.Level("9", "Off level", "0")),
    ses := EditSession(p.Levels, p.Menus, p.Groups, p.Bodies),
    idx := ses.LevelIndexBySeq("9"),
    T.Contains(SettingsWindow.LevelLabel(ses.Levels[idx]), SettingsWindow.OffMark)
))

; ★ 이 창에는 [저장] 이 없다 (1.3.0). 상태 줄이 "저장할 수 있습니다" 라고 하면
;   누를 데가 없는 버튼을 가리킨다. 1.3.0 을 내보낸 뒤 SPEC 6장을 다시 쓰다 찾았다.
T.Case("상태 줄은 오류가 없으면 문제 없다고만 말한다", "MGR-10", (*) => (
    ses := NewSession(),
    res := ses.Validate(),
    T.True(res.IsValid, res.Report()),
    T.Contains(SettingsWindow.StatusLine(res), "문제 없습니다"),
    T.False(InStr(SettingsWindow.StatusLine(res), "저장") > 0
        , "★ 상태 줄이 없는 [저장] 을 가리킵니다")
))

T.Case("상태 줄은 오류가 있으면 고치는 곳(통합문서)을 말한다", "MGR-10", (*) => (
    p := Fx.StandardParts(),
    p.Menus.Push(Fx.Item("1", "Typo", "Row", "boss@corp")),
    ses := EditSession(p.Levels, p.Menus, p.Groups, p.Bodies),
    txt := SettingsWindow.StatusLine(ses.Validate()),
    T.Contains(txt, "오류"),
    T.Contains(txt, "통합문서"),
    T.False(InStr(txt, "저장") > 0, "★ 상태 줄이 없는 [저장] 을 가리킵니다")
))

; ==============================================================================
; 4. 창을 띄우지 않고 실제로 만들어 본다
;    (컨트롤 좌표 오타 · 없는 컬럼 · 자료 채우기 오류가 여기서 터진다)
; ==============================================================================

CaseWindowBuilds() {
    dir := NewDataDir()
    mw := OpenWindow(dir)
    try {
        T.True(mw.MenuRowCount > 0, "메뉴 표가 비어 있습니다")
        T.True(mw.GroupRowCount > 0, "그룹 표가 비어 있습니다")
        T.True(mw.MemberRowCount > 0, "그룹 구성원 표가 비어 있습니다")
        T.True(mw.BodyRowCount > 0, "본문 표가 비어 있습니다")
        T.Contains(mw.StatusText, "문제 없습니다")
    } finally {
        mw.Destroy()
    }
}
T.Case("창을 띄우지 않고 전부 만들어 자료까지 채운다", "MGR-11", CaseWindowBuilds)

CaseWindowMenuCountMatchesFirstSeq() {
    dir := NewDataDir()
    mw := OpenWindow(dir)
    try {
        ; 처음에는 1번 누름이 골라져 있어야 한다
        T.Equal(mw.MenuRowCount, mw.Session.RowsForSeq("1").Length,
            "첫 화면이 1번 누름을 보여주지 않습니다")
    } finally {
        mw.Destroy()
    }
}
T.Case("처음 열면 1번 누름이 보인다", "MGR-11", CaseWindowMenuCountMatchesFirstSeq)

CaseWindowDoesNotTouchFiles() {
    dir := NewDataDir()
    before := CsvStore.ReadText(dir . "\menus_current.tsv")
    mw := OpenWindow(dir)
    try {
    } finally {
        mw.Destroy()
    }
    T.Equal(CsvStore.ReadText(dir . "\menus_current.tsv"), before,
        "★ 창을 열고 닫았을 뿐인데 설정 파일이 바뀌었습니다")
}
T.Case("★ 창을 열고 닫기만 하면 파일을 건드리지 않는다", "MGR-11", CaseWindowDoesNotTouchFiles)

CaseWindowSurvivesEmptyBodies() {
    ; 본문이 없는 설정에서도 창이 떠야 한다. 비 IT 팀원의 첫 설정이 이 모양이다.
    dir := T.TempDir()
    CsvStore.WriteTextAtomic(dir . "\menuLevel_current.tsv",
        "seq`tlevel_name`tenabled`r`n1`t첫 단계`t1`r`n")
    CsvStore.WriteTextAtomic(dir . "\menus_current.tsv",
        "seq`tlevel1`tlevel2`tto_groups`tcc_groups`tbody_id`taction`ttarget`tenabled`tnote`r`n"
        . "1`t보고`t승인자`tEmailTo1`t`t`tforward`t`t1`t`r`n")
    CsvStore.WriteTextAtomic(dir . "\emailGroup_current.tsv",
        "group_id`temail`tperson_name`tnote`tenabled`r`nEmailTo1`tapprover1@corp.internal`t승인자`t`t1`r`n")
    CsvStore.WriteTextAtomic(dir . "\bodies_current.tsv",
        "body_id`tbody_name`tfile_name`tdescription`tenabled`r`n")

    mw := OpenWindow(dir)
    try {
        T.Equal(mw.BodyRowCount, 0)
        T.True(mw.MenuRowCount > 0)
        T.Contains(mw.StatusText, "문제 없습니다")
    } finally {
        mw.Destroy()
    }
}
T.Case("본문이 하나도 없는 설정에서도 창이 뜬다", "MGR-12", CaseWindowSurvivesEmptyBodies)

; ==============================================================================
; 4.5 이 PC 설정 탭 · 백업 · 엑셀 왕복 (5단계)
; ==============================================================================

; 설정 저장소까지 준 창 (설정 탭이 생긴다)
OpenWindowWithSettings(dir) {
    repo := Repository(dir)
    repo.Load()
    st := SettingsStore(dir . "\settings.ini")
    st.Load()
    mw := SettingsWindow({ Repo: repo, DataDir: dir, Clip: "", Shell: "",
        Settings: st, Composer: "", OnApplied: "" })
    mw.Show(false)
    return { W: mw, S: st, R: repo }
}

T.Case("전달 키는 허용 목록에서만 고를 수 있다", "MGR-14", (*) => (
    ; 임의 키 문자열을 그대로 보내지 않는다 (SPEC §5.7).
    T.Equal(SettingsWindow.KeyChoices().Length, SettingsStore.AllowedKeys.Length),
    T.Equal(SettingsWindow.KeyLabel("^f"), "Ctrl + F"),
    T.Equal(SettingsWindow.KeyFromLabel("Ctrl + F"), "^f"),
    T.Equal(SettingsWindow.KeyFromLabel("Ctrl + Shift + F"), "^+f")
))

T.Case("모르는 키는 이름을 그대로 보여준다", "MGR-14", (*) => (
    T.Equal(SettingsWindow.KeyLabel("^+x"), "^+x")
))

T.Case("스냅샷 시각을 사람이 읽는 꼴로 보여준다", "MGR-15", (*) => (
    T.Equal(SettingsWindow.StampText("20261108143022"), "2026-11-08 14:30"),
    T.Equal(SettingsWindow.StampText("20261204-143025"), "2026-12-04 14:30:25", "★ 백업 폴더 이름의 시각이 틀립니다"),
    T.Equal(SettingsWindow.StampText("20261204-143025-2"), "2026-12-04 14:30:25 (2)", "★ 같은 초의 두 벌을 가를 수 없습니다"),
    T.Equal(SettingsWindow.StampText(""), "(시간 모름)")
))

CaseSettingsTabBuilds() {
    dir := NewDataDir()
    h := OpenWindowWithSettings(dir)
    try {
        ; 설정 탭이 지금 값을 들고 있는지 (화면 숫자와 실제 동작이 달라선 안 된다)
        T.Contains(h.W.StatusText, "문제 없습니다")
    } finally {
        h.W.Destroy()
    }
}
T.Case("설정 탭까지 띄우지 않고 만들어진다", "MGR-16", CaseSettingsTabBuilds)

CaseWindowWorksWithoutSettings() {
    ; 설정 저장소를 못 읽은 경우에도 창은 떠야 한다. 탭 네 번째만 없다.
    dir := NewDataDir()
    mw := OpenWindow(dir)
    try {
        T.True(mw.MenuRowCount > 0, "설정 없이는 창이 비어 버립니다")
    } finally {
        mw.Destroy()
    }
}
T.Case("설정 저장소가 없어도 창이 뜬다", "MGR-16", CaseWindowWorksWithoutSettings)

; ------------------------------------------------------------------------------
; 1.4.1: 버튼 정리 · [일반] 탭 · 매크로 순서 표
; ------------------------------------------------------------------------------

; 창 안의 버튼 글자들. 아래 줄(y >= 650)만 고를 수도 있다.
ButtonTexts(mw, bottomOnly := false) {
    out := []
    for hwnd, ctl in mw._gui {
        if (ctl.Type != "Button")
            continue
        x := 0, y := 0, w := 0, h := 0
        ctl.GetPos(&x, &y, &w, &h)
        if (bottomOnly && y < 650)
            continue
        out.Push(ctl.Text)
    }
    return out
}

HasText(arr, want) {
    for one in arr {
        if (one = want)
            return true
    }
    return false
}

; ★ 아래 줄은 매일 쓰는 셋뿐이다. 사장님: "버튼이 너무 많아 헷갈린다".
;   되돌리기 · 백업 폴더는 사고 때만 쓰는 것이라 [일반] 탭으로 갔고, [닫기] 는 X · Esc 와 같다.
CaseBottomBarHasOnlyEverydayButtons() {
    h := OpenWindowWithSettings(NewDataDir())
    try {
        bottom := ButtonTexts(h.W, true)
        T.Equal(bottom.Length, 3, "★ 아래 줄 버튼이 셋이 아닙니다: " . bottom.Length)
        for want in ["엑셀에서 편집하기", "엑셀에서 읽어오기", "검증"]
            T.True(HasText(bottom, want), "아래 줄에 [" . want . "] 이 없습니다")
    } finally {
        h.W.Destroy()
    }
}
T.Case("★ 아래 줄에는 편집 · 읽어오기 · 검증만 있다", "MGR-32", CaseBottomBarHasOnlyEverydayButtons)

; ★ 자동 백업(되돌리기)은 settings.ini 를 못 읽은 PC 에서도 있어야 한다 - 사고가 난
;   바로 그때 쓰는 것이다. 화면 어디에도 "스냅샷" 이라는 말은 없다 (자동 백업).
CaseBackupLivesInGeneralTabAlways() {
    with := OpenWindowWithSettings(NewDataDir())
    without := OpenWindow(NewDataDir())
    try {
        for mw in [with.W, without] {
            all := ButtonTexts(mw)
            T.True(HasText(all, SettingsWindow.RestoreLabel), "★ [" . SettingsWindow.RestoreLabel . "] 가 없습니다")
            T.True(HasText(all, "자동 백업 폴더 열기"), "[자동 백업 폴더 열기] 가 없습니다")
            for t2 in all
                T.False(InStr(t2, "스냅샷") > 0, "★ 버튼에 '스냅샷' 이 남아 있습니다: " . t2)
        }
        src := FileRead(A_ScriptDir . "\..\src\ui\SettingsWindow.ahk", "UTF-8")
        ; (탭 이름은 글자 표에 있다 - 한국어 표의 글자와 4번째 자리 키를 본다)
        T.Equal(Lang("ko").Tr("settings.tabGeneral"), "  일반  ", "4번째 탭 이름이 [일반] 이 아닙니다")
        T.True(RegExMatch(src, 's)tabs\s*:=\s*\[.*?tabBodies.*?tabGeneral"\)\]') > 0, "4번째 탭이 tabGeneral 이 아닙니다")
        T.False(InStr(src, '"  이 PC 설정  "') > 0, "옛 탭 이름이 남아 있습니다")
    } finally {
        with.W.Destroy()
        without.Destroy()
    }
}
T.Case("★ 자동 백업은 [일반] 탭에 언제나 있다", "MGR-32", CaseBackupLivesInGeneralTabAlways)

; ★ 1.4.2: 무엇을 백업하고 되돌리는지 이름에 적는다 (사장님 제안). "이전 설정" 이라고만
;   하면 이 PC 설정까지 돌아가는 것처럼 읽힌다. 탭 이름과 같은 말을 쓴다.
;   본문 탭에는 [편집기로 열기] 가 없다 - [HTML 직접 수정] 과 달리 백업 없이 저장했다.
CaseBackupNamesWhatItCovers() {
    for word in ["메뉴 구성", "수신자 그룹", "이메일 본문"] {
        T.Contains(SettingsWindow.RestoreLabel, word, "되돌리기 버튼이 " . word . " 을 말하지 않습니다")
        T.Contains(SettingsWindow.BackupTitle, word, "자동 백업 제목이 " . word . " 을 말하지 않습니다")
    }
    h := OpenWindowWithSettings(NewDataDir())
    try {
        all := ButtonTexts(h.W)
        T.False(HasText(all, "편집기로 열기"), "★ [편집기로 열기] 가 남아 있습니다")
        T.True(HasText(all, "HTML 직접 수정"), "본문을 고칠 버튼이 없습니다")
        T.False(HasText(all, "이전 설정으로 되돌리기"), "옛 버튼 이름이 남아 있습니다")
    } finally {
        h.W.Destroy()
    }
}
T.Case("★ 자동 백업과 되돌리기는 무엇을 다루는지 말한다", "MGR-32", CaseBackupNamesWhatItCovers)

; ★ 1.4.2: [★ 클립보드에서 본문 가져오기] 는 **전과 후를** 보여주고 묻는다 (사장님과 정했다).
;   ① 지금 본문(글자만) ② 바뀔 본문(글자만) ③ 지금 HTML ④ 저장될 HTML(걸러낸 뒤).
;   길이는 보여주지 않는다 - 판단에 쓸모가 없었다. 걸러낸 것은 무엇을 몇 개인지 말한다.
CaseImportPreviewShowsBeforeAndAfter() {
    cur := "<!DOCTYPE html><html><head><meta charset=`"utf-8`"></head><body><p>옛 인사</p></body></html>"
    raw := '<p data-x="1" style="color:#333; --v:1">새 인사</p><p>둘째 줄</p>'
    tidy := HtmlTidy.Clean(raw)
    doc := "<!DOCTYPE html>`n<html><head>`n</head>`n<body>`n" . tidy.Html . "`n</body></html>`n"
    txt := SettingsWindow.ImportPreviewText("BODY1", "결재 본문", "C:\x\bodies\a.html", true, cur, doc, tidy)

    ; 순서: ① → ② → ③ → ④
    p1 := InStr(txt, "① 지금 본문"), p2 := InStr(txt, "② 바뀔 본문")
    p3 := InStr(txt, "③ 지금 HTML"), p4 := InStr(txt, "④ 저장될 HTML")
    T.True(p1 > 0 && p1 < p2 && p2 < p3 && p3 < p4, "★ 네 칸이 정한 순서가 아닙니다")

    ; ① 지금 글자 · ② 바뀔 글자 (줄바꿈이 살아 있다)
    T.True(InStr(SubStr(txt, p1, p2 - p1), "옛 인사") > 0, "① 에 지금 본문 글이 없습니다")
    T.True(InStr(SubStr(txt, p2, p3 - p2), "새 인사`n둘째 줄") > 0, "★ ② 에 바뀔 글이 줄바꿈과 함께 없습니다")
    ; ③ 지금 HTML 원문 · ④ 저장될(걸러낸) HTML 원문
    T.True(InStr(SubStr(txt, p3, p4 - p3), "<p>옛 인사</p>") > 0, "③ 에 지금 HTML 이 없습니다")
    four := SubStr(txt, p4)
    T.True(InStr(four, '<p style="color:#333">새 인사</p>') > 0, "★ ④ 가 걸러낸 뒤의 HTML 이 아닙니다")
    T.False(InStr(four, "data-x") > 0, "④ 에 걸러낸 것이 남아 있습니다")

    T.Contains(txt, "덮어씁니다")
    T.Contains(txt, "자동 백업")
    T.Contains(txt, "걸러낸 것: data- 속성 1개", "★ 무엇을 걸러냈는지 말하지 않습니다")
    T.False(InStr(txt, "길이:") > 0, "뺀 길이 줄이 남아 있습니다")
    T.False(InStr(txt, "presets\_snapshots") > 0, "옛 폴더 이름을 화면에 보입니다")

    ; 새 파일이면 ① ③ 은 "(새 파일입니다)"
    fresh := SettingsWindow.ImportPreviewText("B", "n", "f", false, "", doc, tidy)
    T.Contains(fresh, "새로 만듭니다")
    T.Contains(fresh, "(새 파일입니다)")
    ; 걸러낼 것이 없으면 "없음"
    clean := HtmlTidy.Clean("<p>a</p>")
    T.Contains(SettingsWindow.ImportPreviewText("B", "n", "f", false, "", "<p>a</p>", clean), "걸러낸 것: 없음")
}
T.Case("★ 서식 가져오기는 전과 후를 보여준다", "MGR-33", CaseImportPreviewShowsBeforeAndAfter)

class FakeHtmlClip {
    Html := ""
    Text := ""
    __New(html, text := "") {
        this.Html := html
        this.Text := text
    }
    GetHtmlFragment() {
        return this.Html
    }
    GetText() {
        return this.Text
    }
}

; 실제 버튼 길을 지나게 해 본다: 확인 창에 클립보드 HTML 이 들어가고, [아니오] 면
; 파일은 그대로다.
CaseImportAsksWithHtmlAndNoKeepsFile() {
    dir := NewDataDir()
    repo := Repository(dir)
    repo.Load()
    seen := []
    mw := SettingsWindow({ Repo: repo, DataDir: dir, Clip: FakeHtmlClip("<p>새 본문 <i>서식</i></p>")
        , Shell: "", OnApplied: "", Confirm: (body, title) => (seen.Push(body), false) })
    try {
        mw.Show(false)
        bid := mw._SelectedBodyId()
        T.True(bid != "", "본문이 골라져 있지 않습니다")
        bod := mw._ses.Bodies[mw._ses.BodyIndexById(bid)]
        full := mw._BodyFullPath(bod.FileName)
        before := FileExist(full) ? FileRead(full, "UTF-8") : ""

        mw._ImportBodyFromClipboard()
        T.Equal(seen.Length, 1, "★ 덮어쓰기 전에 묻지 않았습니다")
        T.Contains(seen[1], "<p>새 본문 <i>서식</i></p>", "★ 확인 창에 클립보드 HTML 이 없습니다")
        T.Contains(seen[1], "① 지금 본문", "확인 창이 전후 구성이 아닙니다")
        after := FileExist(full) ? FileRead(full, "UTF-8") : ""
        T.Equal(after, before, "★ [아니오] 를 했는데 파일이 바뀌었습니다")
    } finally {
        mw.Destroy()
    }
}
T.Case("★ 확인 창에 클립보드 HTML 이 나오고, [아니오] 면 그대로다", "MGR-33", CaseImportAsksWithHtmlAndNoKeepsFile)

; ★ 전달 동작은 매크로가 실제로 도는 순서대로 위에서 아래로 놓인다 (ComposeAdapter):
;   전달 키 · 창 열림 대기 → 붙여넣기 대기 → 확정 대기 → 칸 이동 대기 →
;   본문까지 Tab 횟수 → 본문 준비 대기 → 클립보드 되돌리기 · 복원 전 대기.
;   막힌 단계의 줄만 고치면 되게 하려는 것이다.
CaseMacroTableFollowsComposeOrder() {
    h := OpenWindowWithSettings(NewDataDir())
    try {
        PosY(key) {
            x := 0, y := 0, w := 0, hh := 0
            h.W._setCtrls[key].GetPos(&x, &y, &w, &hh)
            return y
        }
        PosX(key) {
            x := 0, y := 0, w := 0, hh := 0
            h.W._setCtrls[key].GetPos(&x, &y, &w, &hh)
            return x
        }
        ; 1.4.1: 대기는 단계마다 따로다 - TimingKeys 순서 그대로 위에서 아래로 놓인다
        order := SettingsStore.TimingKeys
        loop order.Length - 1 {
            a := order[A_Index], b := order[A_Index + 1]
            T.True(PosY(a) < PosY(b), "★ 매크로 순서가 아닙니다: " . a . " 가 " . b . " 보다 위여야 합니다")
        }
        ; 같은 단계는 같은 줄이다
        ; (드롭다운과 입력 칸은 높이가 달라 1~2px 어긋나 놓인다 - 같은 줄로 본다)
        T.True(Abs(PosY("ForwardKey") - PosY("ForwardOpenMs")) <= 3, "전달 키와 창 열림 대기가 다른 줄입니다")
        T.True(Abs(PosY("CcToBodyTabs") - PosY("BodyTabMs")) <= 3, "본문까지 Tab 횟수와 그 대기가 다른 줄입니다")
        T.False(h.W._setCtrls.Has("BccVisibleExtraTab"), "★ 지운 Bcc 보정 칸이 남아 있습니다")
        T.True(Abs(PosY("RestoreClipboard") - PosY("ClipboardRestoreMs")) <= 2, "클립보드 되돌리기와 그 대기가 다른 줄입니다")
        ; ⏱ 대기는 한 열에 맞춘다
        for key in SettingsStore.TimingKeys
            T.Equal(PosX(key), PosX("ForwardOpenMs"), "★ 대기 칸이 한 열에 맞지 않습니다: " . key)
        ; 1.4.1: 같이 쓰는 대기가 없으니 "(②와 같은 값)" 표시도, Tab 이동 테스트도 없다
        ;   (주석에는 옛 이야기로 남아 있으므로 코드 줄만 본다)
        src := FileRead(A_ScriptDir . "\..\src\ui\SettingsWindow.ahk", "UTF-8")
        code := ""
        for line in StrSplit(src, "`n") {
            if (SubStr(Trim(line), 1, 1) = ";")
                continue
            code .= line . "`n"
        }
        T.False(InStr(code, "②와 같은 값") > 0, "같이 쓰지 않는 값을 같다고 적었습니다")
        T.False(InStr(code, "_RunTabProbe") > 0, "★ 지운 Tab 이동 테스트가 남아 있습니다")
        T.False(InStr(code, "참조가 없으면 건너뜀") > 0, "뺀 설명이 남아 있습니다")
    } finally {
        h.W.Destroy()
    }
}
T.Case("★ 전달 동작은 매크로 순서대로, 대기는 한 열에", "MGR-32", CaseMacroTableFollowsComposeOrder)

; ★ ⏱ 대기 앞에 그 단계의 번호가 붙는다 (사장님 제안). 대기 열이 단계 이름에서 멀어서
;   어느 단계의 대기인지 한눈에 안 보였다. 번호가 틀리면 엉뚱한 줄을 고치게 된다.
;   대기가 두 줄인 단계(②④⑥)는 첫 줄에만 번호가 있다 - 되풀이하지 않는다.
CaseEachWaitShowsItsStepNumber() {
    src := FileRead(A_ScriptDir . "\..\src\ui\SettingsWindow.ahk", "UTF-8")
    want := Map("ForwardOpenMs", "①", "ToPasteMs", "②", "CcTabMs", "③"
        , "CcPasteMs", "④", "BodyTabMs", "⑤", "BodyReadyMs", "⑥", "ClipboardRestoreMs", "⑦")
    second := ["ToCommitMs", "CcCommitMs", "BodyPasteMs"]
    for key in SettingsStore.TimingKeys {
        if want.Has(key) {
            T.Contains(src, '_WaitCell(g, y, "' . key . '", "' . want[key] . '")'
                , "★ " . key . " 앞에 단계 번호 " . want[key] . " 가 없습니다")
            continue
        }
        isSecond := false
        for one in second
            isSecond := isSecond || (one = key)
        T.True(isSecond, "번호를 정하지 않은 대기가 있습니다: " . key)
        T.Contains(src, '_WaitCell(g, y, "' . key . '")'
            , "★ 두 번째 줄 " . key . " 에 번호가 되풀이됩니다")
    }
}
T.Case("★ ⏱ 대기 앞에 단계 번호가 붙는다", "MGR-32", CaseEachWaitShowsItsStepNumber)

; ★ 화면 값이 저장된 값과 다르면 [설정 저장] 이 파래진다 (사장님 제안). 숫자를 고쳐도,
;   프리셋을 바꿔도, [기본값으로] 를 눌러도 그렇다. 저장하면 다시 회색이다.
CaseSaveButtonTurnsBlueWhenChanged() {
    h := OpenWindowWithSettings(NewDataDir())
    try {
        w := h.W
        T.False(w.SettingsDirty, "열자마자 바뀐 것이 있다고 합니다")
        T.Equal(w.SaveButtonText, "설정 저장")

        ; 프리셋을 바꾼다 (화면에서 고른 것처럼)
        w._setCtrls["TimingPreset"].Text := "Safe"
        w._OnPresetChange()
        T.True(w.SettingsDirty, "★ 프리셋을 바꿨는데 바뀐 것이 없다고 합니다")
        T.Contains(w.SaveButtonText, "●", "★ [설정 저장] 이 바뀐 모양이 아닙니다")

        ; 되돌리면 다시 깨끗하다
        w._setCtrls["TimingPreset"].Text := "Balanced"
        w._OnPresetChange()
        T.False(w.SettingsDirty, "원래 값으로 되돌렸는데 바뀌었다고 합니다")

        ; 숫자 칸 하나를 고친다
        w._setCtrls["CcToBodyTabs"].Value := "3"
        w._UpdateSaveButton()
        T.True(w.SettingsDirty, "★ Tab 횟수를 고쳤는데 바뀐 것이 없다고 합니다")

        ; 저장하면 회색으로 돌아온다 (알림은 notes 로 받는다 - 창이 뜨지 않게)
        w._notify := (text) => 0
        w._SaveSettings()
        T.False(w.SettingsDirty, "저장했는데 아직 바뀐 것이 있다고 합니다")
        T.Equal(w.SaveButtonText, "설정 저장")
        T.Equal(h.S.Get("CcToBodyTabs"), 3, "저장이 파일에 반영되지 않았습니다")
    } finally {
        h.W.Destroy()
    }
}
T.Case("★ 바꾸면 [설정 저장] 이 파래지고, 저장하면 돌아온다", "MGR-32", CaseSaveButtonTurnsBlueWhenChanged)

; 저장(Save)이 실패하는 설정 저장소
class FailingSaveStore extends SettingsStore {
    Save() {
        throw Error("디스크가 가득 찼습니다")
    }
}

; ★ 저장이 실패하면 메모리 값을 되돌리고 화면의 고친 값(저장 안 됨)을 남긴다.
CaseFailedSaveRestoresValuesAndKeepsDirty() {
    dir := NewDataDir()
    repo := Repository(dir)
    repo.Load()
    st := FailingSaveStore(dir . "\settings.ini")
    st.Load()
    mw := SettingsWindow({ Repo: repo, DataDir: dir, Clip: "", Shell: "",
        Settings: st, Composer: "", OnApplied: "" })
    mw.Show(false)
    notes := []
    mw._notify := (text) => notes.Push(text)
    try {
        before := st.Get("CcToBodyTabs")
        mw._setCtrls["CcToBodyTabs"].Value := "5"
        mw._UpdateSaveButton()
        T.True(mw.SettingsDirty, "준비가 잘못됐습니다")
        mw._SaveSettings()
        T.Equal(st.Get("CcToBodyTabs"), before, "★ 저장이 실패했는데 메모리 값이 바뀐 채입니다")
        T.True(mw.SettingsDirty, "★ 저장이 실패했는데 저장된 것처럼 보입니다")
        T.Equal(notes.Length, 1, "실패를 알리지 않았습니다")
    } finally {
        mw.Destroy()
    }
}
T.Case("★ 저장이 실패하면 값을 되돌리고 고친 상태를 남긴다", "MGR-32", CaseFailedSaveRestoresValuesAndKeepsDirty)

; ★ 엑셀 읽어오기 · 되돌리기 뒤에 저장하지 않은 이 PC 설정이 사라지면 안 된다.
CasePublishKeepsUnsavedSettings() {
    dir := NewDataDir()
    h := OpenWindowWithSettings(dir)
    w := h.W
    notes := []
    w._notify := (text) => notes.Push(text)
    try {
        w._setCtrls["CcToBodyTabs"].Value := "6"
        w._UpdateSaveButton()
        T.True(w.SettingsDirty, "준비가 잘못됐습니다")

        ; 통합문서 읽어오기 길로 발행한다 (확인은 [예])
        cand := h.R.Parts()
        cand.Groups.Push(Fx.Rcpt("Late_1", "late@corp.internal", "늦게"))
        cand.Warnings := []
        fake := FakeWorkbook(cand)
        w._workbook := fake
        w._confirm := (text, title) => true
        w._ImportFromExcel()
        T.True(notes.Length > 0, "발행 결과를 알리지 않았습니다")
        T.Contains(notes[notes.Length], "들여놓았습니다", "발행이 끝나지 않았습니다: " . notes[notes.Length])
        T.Equal(w._setCtrls["CcToBodyTabs"].Value, "6", "★ 발행이 저장하지 않은 설정을 덮었습니다")
        T.True(w.SettingsDirty, "★ 발행이 저장하지 않은 상태를 지웠습니다")
    } finally {
        w.Destroy()
    }
}
T.Case("★ 발행 뒤에도 저장하지 않은 이 PC 설정은 남는다", "MGR-32", CasePublishKeepsUnsavedSettings)

; 저장하지 않은 채 닫으려 하면 묻는다 - 묻지 않고 닫으면 고친 값이 말없이 사라진다.
CaseCloseAsksWhenSettingsUnsaved() {
    body := FuncBody(MgrCode(), "_OnClose(")
    T.Contains(body, "SettingsDirty", "★ 저장하지 않은 설정이 있어도 묻지 않고 닫습니다")
    T.Contains(body, "settings.btnCancel", "저장 · 버림 · 취소를 고를 수 없습니다")
    T.False(InStr(body, "MsgBox(") > 0, "★ 닫기 질문이 Windows 언어 단추의 MsgBox 로 돌아갔습니다")
}
T.Case("★ 저장하지 않은 설정이 있으면 닫기 전에 묻는다", "MGR-32", CaseCloseAsksWhenSettingsUnsaved)

; ★ 닫기 질문의 답이 실제로 하는 일: 예 = 저장하고 닫기, 아니요 = 버리고 닫기, Esc · X = 닫지 않기.
;   소스 글자만 보면 취소 번호를 3 -> 2 로 바꿔 Esc 가 "버림" 이 되어도 통과했다 (P1 2라운드 리뷰).
;   pick = 0 이면 질문 창이 Esc · X 로 닫힌 것처럼 cancelIdx 를 돌려준다.
CaseCloseAnswersDoWhatTheySay() {
    for pick in [0, 1, 2] {
        choice := pick
        dir := NewDataDir()
        repo := Repository(dir)
        repo.Load()
        st := SettingsStore(dir . "\settings.ini")
        st.Load()
        before := st.Get("CcToBodyTabs")
        asked := []
        notes := []
        ; ★ Notify 를 꼭 준다: [예] 는 저장하고 "저장했습니다" 를 알린다 - 주지 않으면 진짜 MsgBox 가 떠서
        ;   시험이 누군가 [확인] 을 누를 때까지 멈춘다 (2026-11-22, 몇 시간 멈춘 실행 넷).
        mw := SettingsWindow({ Repo: repo, DataDir: dir, Clip: "", Shell: "", Settings: st, Composer: "", OnApplied: ""
            , Notify: (text) => notes.Push(text)
            , Choose: (text, title, labels, defIdx, cancelIdx) => (asked.Push({ Labels: labels, Cancel: cancelIdx })
                , choice = 0 ? cancelIdx : choice) })
        try {
            mw.Show(false)
            mw._setCtrls["CcToBodyTabs"].Value := (before = 5) ? "6" : "5"
            mw._UpdateSaveButton()
            T.True(mw.SettingsDirty, "준비가 잘못됐습니다")
            edited := mw._setCtrls["CcToBodyTabs"].Value
            kept := mw._OnClose()
            T.Equal(asked.Length, 1, "닫기 전에 한 번 묻지 않았습니다")
            q := asked[1]
            T.Equal(q.Labels.Length, 3, "저장 · 버림 · 취소 세 단추가 아닙니다")
            T.Equal(q.Labels[q.Cancel], mw._lang.Tr("settings.btnCancel"), "★ Esc · X 가 [취소] 가 아닌 단추로 처리됩니다")
            if (choice = 0) {
                T.True(kept = true, "★ Esc · X 로 닫았는데 창이 닫혔습니다")
                T.True(mw.IsOpen && mw.SettingsDirty, "★ Esc · X 로 닫았는데 고친 값이 사라졌습니다")
                T.Equal(st.Get("CcToBodyTabs"), before, "★ Esc · X 로 닫았는데 저장했습니다")
            } else if (choice = 1) {
                T.False(mw.IsOpen, "[예] 인데 창이 남았습니다")
                T.Equal(String(st.Get("CcToBodyTabs")), edited, "★ [예] 인데 저장하지 않았습니다")
            } else {
                T.False(mw.IsOpen, "[아니요] 인데 창이 남았습니다")
                T.Equal(st.Get("CcToBodyTabs"), before, "★ [아니요] 인데 저장했습니다")
            }
        } finally {
            mw.Destroy()
        }
    }
}
T.Case("★ 닫기 질문: 예 = 저장, 아니요 = 버림, Esc · X = 닫지 않음", "MGR-32", CaseCloseAnswersDoWhatTheySay)

; ★ [일반] 탭 화면 언어: 지금 값을 보이고, 바꾸면 [설정 저장] 이 파래지고, 저장하면 Language 에 쓰고,
;   다시 시작할지 묻는다 ([예] 일 때만 OnRestart). [기본값으로] 는 언어를 건드리지 않는다.
CaseLanguageSelectorSavesAndAsksRestart() {
    for answer in [true, false] {
        yes := answer
        dir := NewDataDir()
        repo := Repository(dir)
        repo.Load()
        st := SettingsStore(dir . "\settings.ini")
        st.Load()
        st.Set("Language", "ko")
        asked := [], notes := [], restarts := []
        mw := SettingsWindow({ Repo: repo, DataDir: dir, Clip: "", Shell: "", Settings: st, Composer: "", OnApplied: ""
            , Notify: (text) => notes.Push(text)
            , Confirm: (body, title) => (asked.Push(body), yes)
            , OnRestart: (*) => restarts.Push(1) })
        try {
            mw.Show(false)
            T.True(IsObject(mw._langDD), "★ [일반] 탭에 화면 언어 고르기가 없습니다")
            T.Equal(mw._LangValue(), "ko", "지금 값(ko)을 보이지 않습니다")
            T.Equal(mw.LanguageChoices().Length, I18n.Settings.Length, "목록이 auto · ko · en · pl 이 아닙니다")
            T.Equal(mw.LanguageChoices()[4], "Polski", "★ 언어 이름은 번역하지 않습니다 (자기 언어를 찾을 수 있게)")
            T.False(mw.SettingsDirty, "준비가 잘못됐습니다")
            mw._langDD.Value := 4                       ; Polski
            T.True(mw.SettingsDirty, "★ 언어를 바꿔도 [설정 저장] 이 파래지지 않습니다")
            ; [기본값으로] 는 언어를 그대로 둔다 (입력 속도 · 대기만 되돌리는 버튼이다)
            mw._ResetSettings()
            T.Equal(mw._LangValue(), "pl", "★ [기본값으로] 가 화면 언어까지 되돌렸습니다")
            asked.Length := 0
            mw._SaveSettings()
            T.Equal(st.Get("Language"), "pl", "★ 저장했는데 Language 가 바뀌지 않았습니다")
            T.True(FileExist(dir . "\settings.ini") && InStr(FileRead(dir . "\settings.ini", "UTF-8"), "Language=pl")
                , "★ settings.ini 에 Language=pl 이 없습니다")
            T.Equal(asked.Length, 1, "★ 언어를 바꿔 저장했는데 다시 시작할지 묻지 않았습니다")
            T.Equal(restarts.Length, yes ? 1 : 0, yes ? "★ [예] 인데 다시 시작하지 않았습니다" : "★ [아니요] 인데 다시 시작했습니다")
            T.False(mw.SettingsDirty, "저장 뒤에도 고친 상태입니다")
            ; 언어가 그대로면 다시 묻지 않는다
            asked.Length := 0
            mw._SaveSettings()
            T.Equal(asked.Length, 0, "언어가 그대로인데 다시 시작할지 물었습니다")
        } finally {
            mw.Destroy()
        }
    }
}
T.Case("★ 화면 언어: 보이고 · 저장하고 · 다시 시작을 묻는다, [기본값으로] 는 건드리지 않는다", "I18N-P2", CaseLanguageSelectorSavesAndAsksRestart)

; 다시 시작할 수 없는 창(OnRestart 없음, 단독 설정 창)은 묻지 않고 다음 실행 때 바뀐다고만 알린다
CaseLanguageWithoutRestartOnlyNotes() {
    dir := NewDataDir()
    repo := Repository(dir)
    repo.Load()
    st := SettingsStore(dir . "\settings.ini")
    st.Load()
    st.Set("Language", "ko")
    asked := [], notes := []
    mw := SettingsWindow({ Repo: repo, DataDir: dir, Clip: "", Shell: "", Settings: st, Composer: "", OnApplied: ""
        , Notify: (text) => notes.Push(text), Confirm: (body, title) => (asked.Push(body), true) })
    try {
        mw.Show(false)
        mw._langDD.Value := 3                           ; English
        mw._SaveSettings()
        T.Equal(st.Get("Language"), "en", "저장하지 않았습니다")
        T.Equal(asked.Length, 0, "★ 다시 시작할 수 없는데 다시 시작할지 물었습니다")
        T.Equal(notes.Length, 1)
        T.Equal(notes[1], mw._lang.Tr("settings.langNextStart"), "다음 실행 때 바뀐다고 알리지 않았습니다")
    } finally {
        mw.Destroy()
    }
}
T.Case("다시 시작할 수 없는 창은 언어를 저장하고 다음 실행 때 바뀐다고만 알린다", "I18N-P2", CaseLanguageWithoutRestartOnlyNotes)

; ★ 질문 창은 이 앱의 보이는 창을 모두 잠그고(자기 자신은 빼고), 잠근 창만 다시 푼다.
;   주인 하나만 잠그면 묻는 사이 다른 창으로 옮겼을 때 HTML 편집 창이 풀린 채 남았다.
CaseQuestionLocksEveryAppWindow() {
    a := Gui("-Caption"), b := Gui("-Caption"), off := Gui("-Caption")
    try {
        a.Show("x-3000 y-3000 w50 h50 NoActivate")
        b.Show("x-3000 y-3000 w50 h50 NoActivate")
        off.Show("x-3000 y-3000 w50 h50 NoActivate")
        off.Opt("+Disabled")                         ; 이미 잠긴 창은 건드리지 않는다 (풀지도 않는다)
        locked := AskDialog.LockAppWindows(b.Hwnd)
        T.True(WinGetStyle("ahk_id " . a.Hwnd) & 0x08000000, "★ 다른 창이 잠기지 않았습니다")
        T.False(WinGetStyle("ahk_id " . b.Hwnd) & 0x08000000, "질문 창 자신을 잠갔습니다")
        hasOff := false
        for h in locked
            hasOff := hasOff || (h = off.Hwnd)
        T.False(hasOff, "★ 원래 잠긴 창을 목록에 넣어 나중에 풀어 버립니다")
        for h in locked
            WinSetEnabled(1, "ahk_id " . h)
        T.False(WinGetStyle("ahk_id " . a.Hwnd) & 0x08000000, "잠근 창이 다시 풀리지 않았습니다")
    } finally {
        a.Destroy(), b.Destroy(), off.Destroy()
    }
}
T.Case("★ 질문 창은 이 앱의 창을 모두 잠그고 잠근 것만 푼다", "MGR-32", CaseQuestionLocksEveryAppWindow)

CaseExcelReloadShowsDiff() {
    ; 엑셀이 한 일을 사용자가 보기 전에 TableDiff 가 정확히 짚어야 한다.
    dir := NewDataDir()
    repo := Repository(dir)
    repo.Load()
    ses := repo.OpenDraft()

    ; 엑셀이 한 줄 더한 후보 (디스크에서 읽어 온 것과 같은 모양)
    cand := repo.Parts()
    cand.Groups.Push(Fx.Rcpt("grpComm1", "excel@corp.example", "엑셀"))

    res := TableDiff.Compare(ses.Parts(), cand)
    T.True(res.HasChanges)
    T.Equal(res.Added.Length, 1)
    T.Contains(res.Added[1].Label, "excel@corp.example")
    T.Equal(res.Removed.Length, 0)
    T.Equal(res.Changed.Length, 0)
}
T.Case("엑셀이 더한 줄을 변경 목록에 그대로 보여준다", "MGR-18", CaseExcelReloadShowsDiff)

; ==============================================================================
; 5. 계층 규칙
; ==============================================================================

CaseNoIncludesOrGlobals() {
    src := FileRead(MgrSrc, "UTF-8")
    T.False(RegExMatch(src, "im)^\s*#Include") > 0, "L3 에 #Include 가 있습니다")
    T.False(RegExMatch(src, "im)^\s*global\s") > 0, "전역 변수가 있습니다")
}
T.Case("SettingsWindow 에는 #Include 도 전역 변수도 없다", "MGR-13", CaseNoIncludesOrGlobals)

CaseNoDirectRun() {
    ; 바깥 프로그램 실행은 ShellRunner 한 곳뿐이다. 거기서 경로 이탈을 막는다.
    src := FileRead(MgrSrc, "UTF-8")
    T.False(RegExMatch(src, "i)(^|[^.\w])Run\s*\(") > 0,
        "SettingsWindow 가 Run 을 직접 부릅니다. ShellRunner 를 거쳐야 합니다")
    T.False(RegExMatch(src, "i)(^|[^.\w])RunWait\s*\(") > 0,
        "SettingsWindow 가 RunWait 을 직접 부릅니다")
}
T.Case("★ 바깥 프로그램은 ShellRunner 로만 띄운다", "MGR-13", CaseNoDirectRun)

; ★★ 이 창은 설정 표를 **직접 쓰지 않는다.**
;
;    전에는 "저장은 Repository.SaveDraft 한 곳뿐" 이었다. 이제 쓰는 곳이
;    SettingsPublisher 하나이고, 이 창은 **준비 폴더에 놓는 일**까지만 한다.
;    직접 쓰면 스냅샷도 pending 기록도 지문 확인도 건너뛴다.
CaseNoDirectTableWrite() {
    src := FileRead(MgrSrc, "UTF-8")
    T.False(InStr(src, "CsvStore.WriteTable(") > 0,
        "★★ SettingsWindow 가 설정 표를 직접 씁니다. 발행을 거쳐야 스냅샷과 복구가 걸립니다")
    T.False(InStr(src, "_csv.WriteTable(") > 0,
        "★★ SettingsWindow 가 설정 표를 직접 씁니다")
    ; (발행을 **거친다** 는 쪽은 소스 글자가 아니라 동작으로 본다: 아래 "발행은 pending 을 거쳐 applied 를 남긴다")
}
T.Case("★★ 표를 직접 쓰지 않는다", "MGR-13", CaseNoDirectTableWrite)

; (발행 **전에** 검증이 있다 · 검사가 터지면 닫힌다는 시험은 동작으로 본다 - 파일 끝의 "리팩터 전 고정" 구역)

; 한 메서드의 몸 전체. 정의 줄(들여쓰기 4칸 + header)에서 같은 들여쓰기의 닫는 중괄호까지.
; ★ 못 찾으면 **시험을 실패시킨다.** 글자 수로 자르면 함수가 길어질 때 뒤쪽이 조용히
;   검사에서 빠지고, 못 찾아도 "없다" 는 검사는 통과해 버린다.
;   주석에 같은 이름이 나올 수 있으므로 MgrCode() 로 주석을 걷어낸 글을 넘긴다.
FuncBody(src, header) {
    at := InStr(src, "`n    " . header)
    T.True(at > 0, "메서드 정의를 찾지 못했습니다: " . header)
    endAt := InStr(src, "`n    }", false, at)
    T.True(endAt > at, "메서드의 끝을 찾지 못했습니다: " . header)
    return SubStr(src, at, endAt - at)
}

; 주석을 걷어낸 소스. ★ 주석에 옛 코드를 인용해 두면, 그 글자를 찾는 검사가
;   **주석을 보고 통과하거나 실패한다.** 실제로 이 두 검사가 그렇게 틀렸다.
;   코드를 보는 검사는 코드만 봐야 한다.
MgrCode() {
    out := ""
    for line in StrSplit(FileRead(MgrSrc, "UTF-8"), "`n") {
        if (SubStr(Trim(line), 1, 1) = ";")
            continue
        out .= line . "`n"
    }
    return out
}

; ★★ 검사가 **터지는 것**은 "문제 없음" 이 아니다.
;
;    전에는 `try refusal := ...` 로 감싸서, 검사 자체가 던지면(enabled 칸에 `banana`
;    가 들어 있어 ParseBool 이 던지는 경우) 예외가 삼켜지고 refusal 이 "" 로 남아
;    **그대로 발행됐다.** 쓸 수 없는 설정이 디스크에 들어가고 그다음 앱이 못 뜬다.
;    검토에서 잡았다. 검사는 닫히는 쪽으로 실패해야 한다.
; (검사가 터지면 닫힌다 · 적용이 실패하면 그렇게 말한다 · 덮어쓸 파일을 전부 스냅샷에 넘긴다 는
;  소스 글자가 아니라 동작으로 본다 - 파일 끝의 "리팩터 전 고정" 구역.)

; ==============================================================================
; ★★ 끝나지 않은 적용이 있는 동안에는 **쓰는 길을 전부 닫는다**
;
;    복원이 표와 bodies\a.html 을 들여놓다가 b.html 에서 막히면 pending 과 준비물이
;    남는다. 그 상태에서 a.html 을 고쳐 저장하면, 스냅샷은 **고치기 전** 내용을
;    담고 있고, 나중에 복구가 준비물의 a.html 로 덮는다 - 방금 고친 글이 사라진다.
;    검토에서 짚은 자리다.
; ==============================================================================

CaseEveryWritePathChecksPending() {
    src := MgrCode()
    ; ★ 1.4.2: 바깥 편집기(메모장)로 여는 길은 없다. 그 길은 앱 모르게 저장해서
    ;   자동 백업도 pending 관문도 지나지 않았다. 본문은 [HTML 직접 수정] 으로만 고친다.
    T.False(InStr(src, "_EditBodyFile() {") > 0, "★★ 바깥 편집기로 여는 길이 다시 생겼습니다")
    T.False(InStr(src, "EditPath(") > 0, "★★ 메모장으로 여는 호출이 있습니다")
    ; (쓰는 길 하나하나가 끝나지 않은 적용을 보는지는 **동작**으로 본다 - 파일 끝의
    ;  "리팩터 전 고정" 구역. 전에는 소스에서 이름과 호출 개수를 세었는데, 목록은 빠뜨린다.)
}
T.Case("★★ 쓰는 길이 전부 끝나지 않은 적용을 본다 (바깥 편집기 길은 없다)", "MGR-30", CaseEveryWritePathChecksPending)

; (통합문서를 여는 두 길이 옛 이름(설정.xlsx)부터 챙기는지도 동작으로 본다 - 파일 끝의 "리팩터 전 고정" 구역.)

; 읽기만 하는 길은 막지 않는다 (과하게 막는지 확인)
CaseReadOnlyPathIsNotBlocked() {
    src := MgrCode()
    body := FuncBody(src, "_PreviewBody(")
    T.False(InStr(body, "_BlockedByPending(") > 0
        , "미리 보기는 읽기만 하므로 막을 이유가 없습니다")
}
T.Case("읽기만 하는 길은 막지 않는다", "MGR-30", CaseReadOnlyPathIsNotBlocked)

; ★ 막을 때 **무엇을 하라는지** 말해야 한다. 막기만 하면 사람은 갇힌다.
CaseBlockMessageSaysWhatToDo() {
    ; 동작으로 본다: 하던 일이 없으면 막지 않고 말도 없다. 있으면 막고, 무엇을 못 했는지 · 왜 · 무엇을 하면 되는지 · 어느 파일인지 말한다.
    dir := NewDataDir()
    notes := []
    mw := OpenWindowRaw(dir, notes, (text, title) => true)
    T.False(mw._BlockedByPending("무엇"), "하던 일이 없는데 막았습니다")
    T.Equal(notes.Length, 0, "막지 않았는데 말했습니다")
    CsvStore.WriteTextAtomic(SettingsPublisher.PendingPathFor(dir), "operationId`tx`n")
    T.True(mw._BlockedByPending("무엇"), "끝나지 않은 적용을 보지 않습니다")
    T.Equal(notes.Length, 1)
    msg := notes[1]
    T.Contains(msg, "무엇", "무엇을 하지 못했는지 말하지 않습니다")
    T.Contains(msg, "다시 켜", "무엇을 하면 되는지 말하지 않습니다")
    T.Contains(msg, "덮어쓸 수 있습니다", "왜 막는지 말하지 않습니다")
    T.Contains(msg, SettingsPublisher.PendingPathFor(dir), "어느 파일인지 보여주지 않습니다")
}
T.Case("★ 막을 때 이유와 할 일을 말한다", "MGR-30", CaseBlockMessageSaysWhatToDo)


CaseNotifyCallbackUsesCallSyntax() {
    ; 1.1.2 결함 재발 방지: 객체 속성에 담긴 함수를 메서드 문법으로 부르면
    ; AHK v2 가 소유 객체를 첫 인자로 끼워 넣는다.
    src := FileRead(MgrSrc, "UTF-8")
    T.True(InStr(src, "this._notify.Call(") > 0, "_notify 를 .Call() 로 부르지 않습니다")
    T.False(RegExMatch(src, "this\._notify\s*\(") > 0,
        "★ _notify 를 메서드 문법으로 부릅니다. 인자가 하나 더 갑니다")
}
T.Case("★ 알림 콜백은 .Call() 로 부른다", "MGR-19", CaseNotifyCallbackUsesCallSyntax)


; ==============================================================================
; 7. 본문 HTML 파일 자리 (MGR-20)
;
; ★ 실제 파일을 깔아 두고 통과시킨다. 소스를 읽어 흉내 내지 않는다.
;
; 고친 결함: 설정 창만 "\bodies\" 를 박아 두고 있었다. 옛 bodies.csv 에서 온
;   "templates/emailBody01.html" 같은 이름이면
;   "...\UserSetting\bodies\templates/emailBody01.html" 을 찾는데 그런 파일은 없다.
;   미리 보기 · HTML 직접 수정 · 편집기로 열기 · 클립보드 본문 가져오기가 전부
;   빗나갔고, 오류 문구에 \ 와 / 가 섞여 보였다. 엔진(BodyLoader)은 두 자리를 다
;   보고 있었으므로 **메일은 제대로 나갔다** — 설정 창만 다른 곳을 보고 있었다.
; ==============================================================================

; .tsv 네 개 + 옛 배치(templates\) 의 본문 파일 하나가 있는 폴더
NewDataDirWithLegacyBody(rel := "templates\emailBody01.html", html := "<p>Approval check</p>") {
    dir := NewDataDir()
    full := dir . "\" . rel
    sub := ""
    SplitPath(full, , &sub)
    if (sub != "" && !DirExist(sub))
        DirCreate(sub)
    FileAppend(html, full, "UTF-8")
    return dir
}

CaseBodyPathFindsLegacyLayout() {
    dir := NewDataDirWithLegacyBody()
    mw := OpenWindow(dir)

    got := mw._BodyFullPath("templates/emailBody01.html")
    T.NotEqual(got, "", "자리를 못 찾았습니다")
    T.NotEqual(FileExist(got), "",
        "★ 있는 파일을 두고 없는 자리를 돌려줬습니다: " . got)
    T.Equal(got, dir . "\templates\emailBody01.html")
    T.False(InStr(got, "/") > 0, "경로에 / 가 섞여 있습니다: " . got)
    T.False(InStr(got, "\bodies\") > 0,
        "★ 설정 폴더 기준 파일인데 bodies 폴더를 가리킵니다: " . got)
}
T.Case("★ 옛 배치(templates/..)의 본문 파일을 찾아낸다", "MGR-20", CaseBodyPathFindsLegacyLayout)

CaseBodyPathFindsNewLayout() {
    dir := NewDataDirWithLegacyBody("bodies\approval.html", "<p>Approval</p>")
    mw := OpenWindow(dir)

    got := mw._BodyFullPath("approval.html")
    T.NotEqual(FileExist(got), "", "새 배치(bodies\)의 파일을 못 찾았습니다: " . got)
    T.Equal(got, dir . "\bodies\approval.html")
}
T.Case("새 배치(bodies/..)의 본문 파일도 찾아낸다", "MGR-20", CaseBodyPathFindsNewLayout)

CaseBodyPathAgreesWithEngine() {
    ; ★ 핵심. 설정 창이 고르는 자리와 엔진이 읽는 자리가 **같아야** 한다.
    ;   달랐기 때문에, 설정 창에서 저장한 내용이 메일에는 영영 안 나타났다.
    dir := NewDataDirWithLegacyBody()
    mw := OpenWindow(dir)

    for rel in ["templates/emailBody01.html", "templates\emailBody01.html"] {
        one := rel
        mine := mw._BodyFullPath(one)
        cands := BodyTemplate.PathCandidates(dir, one)
        engine := ""
        for c in cands {
            if FileExist(c) {
                engine := c
                break
            }
        }
        T.NotEqual(engine, "", "자리 계산이 있는 파일을 놓쳤습니다: " . one)
        T.Equal(mine, engine,
            "★ 설정 창과 엔진이 다른 파일을 봅니다 (" . one . ")")
    }
}
T.Case("★ 설정 창과 엔진이 같은 파일을 본다", "MGR-20", CaseBodyPathAgreesWithEngine)

CaseBodyPathForNewFileIsInsideDataDir() {
    ; 아직 없는 본문은 "만들 자리" 를 준다. 설정 폴더 안이어야 한다.
    dir := NewDataDir()
    mw := OpenWindow(dir)

    got := mw._BodyFullPath("brand-new.html")
    T.NotEqual(got, "", "만들 자리를 주지 않았습니다")
    T.Equal(FileExist(got), "", "없는 파일인데 있다고 합니다")
    T.True(InStr(got, dir) = 1, "★ 설정 폴더 밖을 가리킵니다: " . got)
    T.False(InStr(got, "/") > 0, "경로에 / 가 섞여 있습니다: " . got)
}
T.Case("아직 없는 본문은 설정 폴더 안의 만들 자리를 준다", "MGR-20",
    CaseBodyPathForNewFileIsInsideDataDir)

CaseBodyPathEmptyWithoutName() {
    dir := NewDataDir()
    mw := OpenWindow(dir)
    T.Equal(mw._BodyFullPath(""), "", "이름이 없는데 경로를 줬습니다")
    T.Equal(mw._BodyFullPath("   "), "", "공백뿐인 이름에 경로를 줬습니다")
}
T.Case("이름이 없으면 빈 경로를 준다", "MGR-20", CaseBodyPathEmptyWithoutName)

CaseNoHardcodedBodiesFolder() {
    ; 규칙이 다시 두 군데로 갈라지지 않게 막는다.
    src := FileRead(MgrSrc, "UTF-8")
    T.False(InStr(src, '"\bodies\"') > 0,
        "★ SettingsWindow 가 bodies 폴더를 다시 직접 박아 두었습니다."
        . " 자리 계산은 BodyTemplate.PathCandidates 한 곳뿐입니다")
    T.True(InStr(src, "BodyTemplate.PathCandidates(") > 0,
        "본문 자리 계산을 공통 함수로 하지 않습니다")
}
T.Case("★ 본문 자리 계산은 한 곳뿐이다", "MGR-20", CaseNoHardcodedBodiesFolder)


; ★ [엑셀에서 편집하기] 는 **통합문서**를 연다. 표 .tsv 를 열면 안 된다 -
;   엑셀이 .tsv 로 저장하면 이 PC(ANSI 1252)에서 한글이 영구히 ? 가 된다.
;   그것을 피하려고 통합문서로 옮긴 것이므로, 되돌아가는 길을 막아 둔다.
; (편집하기가 통합문서를 여는지도 동작으로 본다 - 파일 끝의 "리팩터 전 고정" 구역.)


; ==============================================================================
; 9. 디스크를 말없이 덮어쓰지 않는다 (MGR-22)
;
; ★ 표를 엑셀로 고치고 [엑셀 다시 읽기] 없이 [저장] 을 누르면, 창이
;   들고 있던 고치기 전 내용이 파일을 덮어쓴다. 오류도 경고도 없이
;   고친 것이 사라진 것처럼 보인다.
; ==============================================================================



; ==============================================================================
; 9b. 저장은 덮어쓰기 **직전에 디스크에서** 한 벌을 뜬다 (MGR-28)
;
; ★★ 1.1.6 검수에서 두 모델이 따로 짚은 것:
;     - 평소 [저장] 에는 스냅샷이 한 줄도 없었는데, 완료 메시지는 늘
;       "직전 설정은 presets\_snapshots 에 한 벌 남겼습니다" 라고 말했다
;     - 뜨던 자리(프리셋 받아들이기)는 **작업 사본**을 떴다. 방금 화면에서
;       잘못 고친 것이 스냅샷에 들어갔다 - 되돌릴 자리가 아니라 함정이다
; ==============================================================================



; ==============================================================================
; 10. 창 제목의 버전 · [켜기/끄기] (MGR-23)
; ==============================================================================

CaseTitleShowsVersion() {
    T.Equal(SettingsWindow.WindowTitle("1.1.4"), "Outlook Template 설정 (v1.1.4)")
    T.Equal(SettingsWindow.WindowTitle(""), "Outlook Template 설정",
        "버전을 모르면 괄호를 붙이지 않습니다")
    T.Equal(SettingsWindow.WindowTitle("  1.1.4  "), "Outlook Template 설정 (v1.1.4)",
        "앞뒤 공백을 다듬지 않았습니다")
}
T.Case("창 제목에 버전이 붙는다", "MGR-23", CaseTitleShowsVersion)

; 그 스냅샷의 메뉴에서 (seq, 1단, 2단) 항목이 몇 번 보이는가
CountItems(cat, seq, l1, l2) {
    n := 0
    for mr in cat.ItemsInGroup(seq, l1) {
        if (!mr.IsSeparator && StrCompare(mr.Level2, l2, false) = 0)
            n++
    }
    return n
}


; ==============================================================================
; 12. 프리셋 불러오기 (MGR-25)
;
; ★ 고른 것만 바뀌어야 한다. "수신자 그룹만 최신으로" 가 가장 흔한 쓰임이다.
; ★ 고르자마자 적용되면 안 된다. 섞어서 후보를 만들 뿐이고, 받아들이는 것은
;   [엑셀 다시 읽기] 와 같은 길을 탄다.
; ==============================================================================


; ★★ 읽어오기와 되돌리기가 **같은 발행 함수**를 지난다. 길이 둘이면 어긋난다 -
;    한쪽에만 스냅샷이 붙거나 한쪽만 pending 을 적는 일이 실제로 있었다.
; (둘이 같은 발행을 지나는지도 동작으로 본다 - 읽어오기 · 되돌리기 둘 다 자동 백업 한 벌과
;  applied 기록을 남기는지, 파일 끝의 "리팩터 전 고정" 구역.)


; ------------------------------------------------------------------------------
; 26. 적용 전 거절 (MGR-26)
;
; 섞어서 깨지는 것을 **받아들이기 전에** 잡는다. 전에는 [저장] 에서야 막혀서,
; 사용자는 화면이 이미 바뀐 뒤에 막혔다.
; ------------------------------------------------------------------------------

; 본문 HTML 이 실제로 있는 설정 폴더를 만든다.
MakeDirWithBodies() {
    d := T.TempDir()
    DirCreate(d . "\bodies")
    FileAppend("<html></html>", d . "\bodies\body1.html", "UTF-8")
    FileAppend("<html></html>", d . "\bodies\body2.html", "UTF-8")
    return d
}

CaseMissingBodyFilesFindsThem() {
    d := MakeDirWithBodies()

    ; 다 있으면 빈 목록
    p := Fx.StandardParts()
    T.Equal(CandidateCheck.MissingBodyFiles(d, p.Bodies).Length, 0,
        "HTML 이 다 있는데 없다고 합니다")

    ; 없는 것을 하나 더하면 그것만 집어낸다
    p.Bodies.Push(Fx.Body("BODYX", "없는 본문", "nope.html"))
    got := CandidateCheck.MissingBodyFiles(d, p.Bodies)
    T.Equal(got.Length, 1, "없는 HTML 을 못 찾았습니다")
    T.Equal(got[1].BodyId, "BODYX", "어느 본문인지 알려주지 않습니다")
    T.Equal(got[1].FileName, "nope.html", "어느 파일인지 알려주지 않습니다")
}
T.Case("없는 본문 HTML 을 집어낸다", "MGR-26", CaseMissingBodyFilesFindsThem)

CaseMissingBodyFilesSkipsDisabled() {
    d := MakeDirWithBodies()
    p := Fx.StandardParts()

    ; 꺼 둔 행은 쓰이지 않으므로 막을 이유가 없다
    p.Bodies.Push(Fx.Body("BODYOFF", "꺼 둔 본문", "nope.html", "0"))
    T.Equal(CandidateCheck.MissingBodyFiles(d, p.Bodies).Length, 0,
        "꺼 둔 본문 때문에 막혔습니다")

    ; file_name 이 빈 행은 **시험하지 않는다.** 모델이 body_id 로 이름을 채우므로
    ; (BodyTemplate.DefaultFileName) 비어 있는 채로 오는 것은 body_id 로 이름을 만들 수 없는
    ; 행뿐이고, 그것은 Catalog.Validate 가 먼저 거절한다.
}
T.Case("꺼 둔 본문은 막지 않는다", "MGR-26", CaseMissingBodyFilesSkipsDisabled)

CaseRefusalPassesAGoodSet() {
    d := MakeDirWithBodies()
    T.Equal(CandidateCheck.Refusal(d, Fx.StandardParts()), "",
        "멀쩡한 설정을 거절했습니다")
}
T.Case("멀쩡한 설정은 통과시킨다", "MGR-26", CaseRefusalPassesAGoodSet)

CaseRefusalStopsBrokenReference() {
    d := MakeDirWithBodies()
    p := Fx.StandardParts()

    ; ★ 표를 따로 고르면 생기는 바로 그 사고다. 메뉴만 남의 것으로 바꿨는데
    ;   그 메뉴가 내 bodies 에 없는 본문을 가리킨다. (1.5.1 부터 emailGroup 에 없는 그룹 이름은
    ;   끊어진 참조가 아니라 "주소가 필요한 그룹" 이다 - 막지 않고 알린다.)
    p.Menus.Push(Fx.Item("1", "Request A", "Item Z", "EmailTo1", "", "NoSuchBody"))

    why := CandidateCheck.Refusal(d, p)
    T.True(why != "", "★ 참조가 끊어졌는데 적용을 허락했습니다")
    T.Contains(why, "NoSuchBody", "어느 본문이 없는지 알려주지 않습니다")
    ; ★ 이제 짝이 되는 표를 "presets 폴더에 넣으라" 고 하지 않는다. 고치는 곳이
    ;   통합문서 하나이므로, 같은 통합문서의 다른 **시트**를 보라고 말해야 한다.
    T.Contains(why, "시트", "어디를 고쳐야 하는지 안내하지 않습니다")
}
T.Case("★ 참조가 끊어지면 적용하지 않는다", "MGR-26", CaseRefusalStopsBrokenReference)

CaseRefusalStopsMissingBodyHtml() {
    d := MakeDirWithBodies()
    p := Fx.StandardParts()

    ; ★ 동료가 준 bodies 표가 내게 없는 HTML 을 가리키는 경우. 전에는 저장까지
    ;   조용히 지나가고 단축키를 처음 누를 때 실패했다.
    p.Bodies.Push(Fx.Body("BODYX", "동료 본문", "alice_approval.html"))
    p.Menus.Push(Fx.Item("1", "Request A", "Item X", "EmailTo1", "", "BODYX"))

    why := CandidateCheck.Refusal(d, p)
    T.True(why != "", "★ 본문 HTML 이 없는데 적용을 허락했습니다")
    T.Contains(why, "alice_approval.html", "어느 파일이 없는지 알려주지 않습니다")
    T.Contains(why, "file_name", "본문 표를 고치라고 안내하지 않습니다")
}
T.Case("★ 본문 HTML 이 없으면 적용하지 않는다", "MGR-26", CaseRefusalStopsMissingBodyHtml)


; ------------------------------------------------------------------------------
; 27. 자동 스냅샷 (MGR-27)
;
; .bak1~5 를 대신한다. 설정을 덮어쓰기 전에 presets\_snapshots\<날짜시각>\ 에
; 한 벌을 남긴다. 표 네 장과 본문 HTML 이 함께 들어간다.
; ------------------------------------------------------------------------------

; ★ 이것이 이 변경의 핵심 시험이다. 그물이 **사용자가 쓰는 길에** 걸려 있는지를 본다.
;   남기는 함수가 멀쩡해도 아무도 부르지 않으면 그물은 없는 것과 같다.
;
; ★★ 1.1.6 검수로 **자리가 바뀌었다.** 전에는 [엑셀 다시 읽기]·[프리셋 불러오기] 가
;    화면에 받아들이는 순간에 떴다. 그 자리는 두 가지로 틀렸다 - 디스크는 아직
;    안 바뀌었고, 뜨는 것이 작업 사본(화면)이었다. 이제는 **디스크를 덮어쓰는
;    바로 앞**에서 **디스크에 있는 파일을** 뜬다. 그 시험은 MGR-28 에 있다.
;    여기서는 "덮어쓰는 길이면 어디서든 뜬다" 를 본문 HTML 쪽에서 확인한다.
CaseBodyHtmlOverwriteLeavesASnapshot() {
    dir := NewDataDir()
    notes := []
    mw := OpenWindow(dir, notes, (text, title) => true)

    T.Equal(AppPaths.SnapshotSets(dir).Length, 0,
        "전제가 깨졌습니다. 아직 아무것도 안 했는데 벌써 한 벌이 있습니다")

    ; 본문 HTML 을 덮어쓴다. .bak 이 지켜 주던 길이다.
    full := dir . "\bodies\body1.html"
    T.NotEqual(FileExist(full), "", "전제가 깨졌습니다 - 덮어쓸 본문이 있어야 합니다")
    T.True(mw._SaveBody(full, "<html>고친 본문</html>"),
        "본문을 쓰지 못했습니다")

    sets := AppPaths.SnapshotSets(dir)
    T.Equal(sets.Length, 1, "★ 덮어쓰기 전에 한 벌을 남기지 않았습니다")

    ; 표 이름을 박지 않는다. 모델에게 묻는다.
    for cls in [ApprovalLevel, MenuRow, RecipientEntry, BodyTemplate] {
        T.NotEqual(FileExist(sets[1].Path . "\" . cls.TableName), "",
            "남긴 한 벌에 표가 빠졌습니다: " . cls.TableName)
    }

    ; ★ 본문 HTML 도 들어가야 한다. .bak 은 창 안 편집기로 고치는 HTML 까지
    ;   지켜 주고 있었다. 표만 남기면 그 그물이 조용히 사라진다.
    T.NotEqual(FileExist(sets[1].Path . "\bodies\body1.html"), "",
        "★ 남긴 한 벌에 본문 HTML 이 없습니다")
    ; 그리고 그것은 **고치기 전** 내용이어야 한다.
    T.False(InStr(CsvStore.ReadText(sets[1].Path . "\bodies\body1.html"), "고친 본문") > 0,
        "★ 남긴 한 벌에 방금 고친 내용이 들어갔습니다. 되돌릴 자리가 아닙니다")
}
T.Case("★ 본문을 덮어쓰기 전에도 한 벌을 남긴다", "MGR-27",
    CaseBodyHtmlOverwriteLeavesASnapshot)

CaseSnapshotsInTheSameSecondDoNotEatEachOther() {
    ; ★ NewSnapshotStamp 은 초까지만 넣는다. 저장 바로 뒤에 본문을 고치면 같은
    ;   이름이 나오고, 그 자리에 그대로 쓰면 **먼저 뜬 한 벌이 사라진다.**
    dir := NewDataDir()
    notes := []
    mw := OpenWindow(dir, notes, (text, title) => true)

    full := dir . "\bodies\body1.html"
    mw._SaveBody(full, "<html>첫 번째</html>")
    mw._SaveBody(full, "<html>두 번째</html>")

    T.Equal(AppPaths.SnapshotSets(dir).Length, 2,
        "★ 같은 초에 두 번 떴는데 한 벌만 남았습니다. 그물이 그물을 지웠습니다")
}
T.Case("★ 같은 초에 두 번 떠도 서로 지우지 않는다", "MGR-27",
    CaseSnapshotsInTheSameSecondDoNotEatEachOther)

; (보존 개수 · 오래된 것부터 치우기 · 온전하지 않은 벌 · 같은 초 이름 충돌은 app\SettingsSnapshots.ahk 의
;  시험이다 - tests\test_settingssnapshots.ahk)

CloseOpenWindows()

; ==============================================================================
; 재검토에서 나온 것들 (MGR-29)
;
; ★★ 전부 "그물이 있다고 말하면서 없었다" 거나 "동의하지 않은 것을 동의로
;     읽었다" 는 모양이다.
; ==============================================================================


CaseBodyOverwriteSnapshotsTheFileItself() {
    ; ★ 표에 적혀 있든 없든, 덮어쓸 그 파일은 반드시 뜬다.
    dir := NewDataDir()
    notes := []
    mw := OpenWindow(dir, notes, (text, title) => true)

    DirCreate(dir . "\templates")
    full := dir . "\templates\hand-made.html"
    FileAppend("<html>원래 본문</html>", full, "UTF-8")

    T.True(mw._SaveBody(full, "<html>고친 본문</html>"), "쓰지 못했습니다")

    sets := AppPaths.SnapshotSets(dir)
    T.True(sets.Length >= 1, "한 벌을 남기지 않았습니다")
    T.NotEqual(FileExist(sets[1].Path . "\templates\hand-made.html"), "",
        "★ 덮어쓴 그 파일이 한 벌에 없습니다")
    T.Contains(CsvStore.ReadText(sets[1].Path . "\templates\hand-made.html"), "원래 본문",
        "★ 뜬 것이 고치기 전 내용이 아닙니다")
}
T.Case("★ 덮어쓰는 본문 파일 자체가 한 벌에 들어간다", "MGR-29",
    CaseBodyOverwriteSnapshotsTheFileItself)

; ==============================================================================
; 1.4.3 목록 번호 · 정렬 · 본문 미리보기 · 파일 칸
; ==============================================================================

T.Case("줄 번호는 0 으로 채워 글자 정렬에도 순서가 맞다", "MGR-34", (*) => (
    T.Equal(SettingsWindow.PadNo(1, 5), "01"),
    T.Equal(SettingsWindow.PadNo(10, 12), "10"),
    T.Equal(SettingsWindow.PadNo(9, 120), "009"),
    T.True(StrCompare(SettingsWindow.PadNo(2, 12), SettingsWindow.PadNo(10, 12)) < 0,
        "02 가 10 보다 앞에 와야 합니다")
))

T.Case("본문 목록의 파일 칸은 있음 · 없음 · 비어 있음을 가른다", "MGR-35", (*) => (
    T.Contains(SettingsWindow.FileStateText(false), "없음"),
    T.Contains(SettingsWindow.FileStateText(true, 0), "비어 있음"),
    T.Contains(SettingsWindow.FileStateText(true, 512), "512B"),
    T.Contains(SettingsWindow.FileStateText(true, 3277), "3.2KB")
))

T.Case("본문 미리보기는 파일 정보와 글자만 보여준다", "MGR-35", (*) => (
    txt := SettingsWindow.BodyPreviewText("body1.html", true, 2048, "20261115093000",
        "<html><body><p>안녕하세요</p><p>둘째 줄 <b>굵게</b></p></body></html>"),
    T.Contains(txt, "body1.html"),
    T.Contains(txt, "2KB"),
    T.Contains(txt, "2026-11-15 09:30"),
    T.Contains(txt, "안녕하세요"),
    T.Contains(txt, "둘째 줄 굵게"),
    T.False(InStr(txt, "<p>"), "태그가 남았습니다"),
    T.Contains(SettingsWindow.BodyPreviewText("x.html", false), "없습니다")
))

CaseSortedBodyListPicksTheRowYouSee() {
    ; ★★ 머리글로 정렬한 뒤 고른 줄이 **보이는 그 본문**이어야 한다.
    ;    전에는 줄 번호로 배열을 봐서, 정렬 뒤 다른 본문이 열리거나 덮였다.
    mw := OpenWindow(NewDataDir())
    T.True(mw._lvBody.GetCount() >= 2, "전제: 본문이 둘 이상")
    first := mw._lvBody.GetText(1, 1)
    mw._lvBody.ModifyCol(1, "SortDesc")
    T.NotEqual(mw._lvBody.GetText(1, 1), first, "전제: 정렬로 첫 줄이 바뀐다")
    mw._lvBody.Modify(1, "Select Focus")
    T.Equal(mw._SelectedBodyId(), mw._lvBody.GetText(1, 1),
        "★ 정렬 뒤 고른 줄과 다른 본문을 집습니다")
}
T.Case("★★ 정렬한 본문 목록에서 보이는 줄을 고른다", "MGR-36", CaseSortedBodyListPicksTheRowYouSee)

CaseSortedGroupListPicksTheRowYouSee() {
    mw := OpenWindow(NewDataDir())
    T.True(mw._lvGroup.GetCount() >= 2, "전제: 그룹이 둘 이상")
    first := mw._lvGroup.GetText(1, 1)
    mw._lvGroup.ModifyCol(1, "SortDesc")
    T.NotEqual(mw._lvGroup.GetText(1, 1), first, "전제: 정렬로 첫 줄이 바뀐다")
    mw._lvGroup.Modify(1, "Select Focus")
    T.Equal(mw._SelectedGroupId(), mw._lvGroup.GetText(1, 1),
        "★ 정렬 뒤 고른 줄과 다른 그룹을 집습니다")
}
T.Case("★★ 정렬한 그룹 목록에서 보이는 줄을 고른다", "MGR-36", CaseSortedGroupListPicksTheRowYouSee)

CaseBodyPreviewFollowsSelection() {
    mw := OpenWindow(NewDataDir())
    mw._lvBody.Modify(1, "Select Focus")
    mw._ShowBodyPreview()
    bid := mw._lvBody.GetText(1, 1)
    fname := mw._lvBody.GetText(1, 3)
    T.Contains(mw._bodyPreview.Value, fname, "미리보기가 고른 본문의 파일을 말하지 않습니다")
    T.Contains(mw._lvBody.GetText(1, 4), Chr(0x2714), "픽스처의 본문 파일이 있는데 '있음' 이 아닙니다")
}
T.Case("본문 미리보기는 고른 줄을 따라간다", "MGR-35", CaseBodyPreviewFollowsSelection)

; ==============================================================================
; 1.5 - 빈 본문 파일 만들기 · 글자만 가져오기 · 빈 본문 경고
; ==============================================================================

; 통합문서 대신 정해 둔 후보를 돌려주는 가짜 (엑셀 없이 읽어오기 길을 지나 본다)
class FakeWorkbook {
    __New(parts) {
        this.P := parts
    }
    ReadCandidate(path, useLang := "") {
        if !FileExist(path)
            CsvStore.WriteTextAtomic(path, "fixture")
        return { Ok: true, Parts: this.P, Fingerprint: FileHasher.Sha256(path) }
    }
}

OpenWindowWith(dir, clip, confirm, notes, publisher := "") {
    global OpenWindows
    repo := Repository(dir)
    repo.Load()
    deps := { Repo: repo, DataDir: dir, Clip: clip, Shell: "", OnApplied: "" }
    deps.Confirm := confirm
    deps.Notify := (text) => notes.Push(text)
    if IsObject(publisher)
        deps.Publisher := publisher
    mw := SettingsWindow(deps)
    mw.Show(false)
    OpenWindows.Push(mw)
    return mw
}

; 본문 둘을 더한 후보. 하나는 file_name 을 비웠다 (body_id 로 채워진다).
CandidateWithNewBodies(mw) {
    cand := mw._repo.Parts()
    cand.Bodies.Push(RowMapper.Hydrate(BodyTemplate, Map("body_id", "BODY9", "body_name", "새 본문"
        , "file_name", "", "description", "", "enabled", "1"), "bodies_current.tsv"))
    cand.Bodies.Push(RowMapper.Hydrate(BodyTemplate, Map("body_id", "BODY8", "body_name", "하위 폴더"
        , "file_name", "sub\eight.html", "description", "", "enabled", "1"), "bodies_current.tsv"))
    cand.Warnings := []   ; 통합문서가 읽어 준 부품에는 이 줄이 있다
    return cand
}

CaseImportCreatesEmptyBodyFilesOnYes() {
    dir := NewDataDir()
    seen := [], notes := []
    mw := OpenWindowWith(dir, "", (body, title) => (seen.Push(body), true), notes)
    fake := FakeWorkbook(CandidateWithNewBodies(mw))
    mw._workbook := fake

    mw._ImportFromExcel()

    T.True(seen.Length >= 2, "빈 파일을 만들지 묻지 않았거나, 이어서 차이 확인을 받지 않았습니다")
    T.Contains(seen[1], "HTML 파일이 없는 본문이 2개 있습니다", "개수를 말하지 않습니다")
    T.Contains(seen[1], "BODY9", "어느 본문인지 말하지 않습니다")
    T.Contains(seen[1], "빈 본문 파일을 만들고 계속할까요?")
    for rel in ["bodies\body9.html", "bodies\sub\eight.html"] {
        f := dir . "\" . rel
        T.True(FileExist(f) != "", "★ 빈 본문 파일이 만들어지지 않았습니다: " . rel)
        html := CsvStore.ReadText(f)
        T.Equal(Trim(HtmlTidy.ToText(html), " `t`r`n"), "", "★ 빈 본문에 보이는 글자가 있습니다: " . rel)
        T.Contains(html, "<html>", "최소한의 HTML 문서가 아닙니다")
    }
    T.True(notes.Length > 0 && InStr(notes[notes.Length], "들여놓았습니다") > 0
        , "이어서 읽어오기가 끝나지 않았습니다: " . (notes.Length ? notes[notes.Length] : "(알림 없음)"))
    ; 들여놓은 표에서 비운 file_name 은 body9.html 로 읽힌다
    repo := Repository(dir)
    repo.Load()
    found := ""
    for b in repo.Parts().Bodies {
        if (b.BodyId = "BODY9")
            found := b.FileName
    }
    T.Equal(found, "body9.html", "들여놓은 본문 BODY9 의 파일 이름이 body9.html 이 아닙니다")
}
T.Case("★★ 읽어오기: 빠진 본문 HTML 은 [예] 면 빈 파일로 만들고 이어간다", "MGR-37", CaseImportCreatesEmptyBodyFilesOnYes)

CaseImportWritesNothingOnNo() {
    dir := NewDataDir()
    seen := [], notes := []
    mw := OpenWindowWith(dir, "", (body, title) => (seen.Push(body), false), notes)
    fake := FakeWorkbook(CandidateWithNewBodies(mw))
    mw._workbook := fake
    tablesBefore := FileRead(dir . "\" . BodyTemplate.TableName, "UTF-8")

    mw._ImportFromExcel()

    T.Equal(seen.Length, 1, "[아니요] 인데 더 물었습니다")
    T.Equal(FileExist(dir . "\bodies\body9.html"), "", "★ [아니요] 인데 파일이 만들어졌습니다")
    T.Equal(DirExist(dir . "\bodies\sub"), "", "★ [아니요] 인데 폴더가 만들어졌습니다")
    T.Equal(FileRead(dir . "\" . BodyTemplate.TableName, "UTF-8"), tablesBefore, "★ [아니요] 인데 표가 바뀌었습니다")
    T.True(notes.Length = 1 && InStr(notes[1], "본문 HTML 파일이 없어 들여놓지 않았습니다") > 0
        , "전과 같은 거절 문구가 아닙니다: " . (notes.Length ? notes[1] : "(알림 없음)"))
}
T.Case("★ 읽어오기: 빠진 본문 HTML 을 [아니요] 하면 아무것도 쓰지 않는다", "MGR-37", CaseImportWritesNothingOnNo)

CaseImportDeclinedAtDiffLeavesNoEmptyFiles() {
    dir := NewDataDir()
    n := 0
    ; 첫 질문(빈 파일 만들기)은 예, 차이 확인은 아니요
    mw := OpenWindowWith(dir, "", (body, title) => (++n = 1), [])
    fake := FakeWorkbook(CandidateWithNewBodies(mw))
    mw._workbook := fake
    mw._ImportFromExcel()
    T.Equal(FileExist(dir . "\bodies\body9.html"), "", "★ 차이 확인에서 거절했는데 빈 파일이 남았습니다")
}
T.Case("★ 차이 확인에서 거절하면 빈 파일도 만들지 않는다", "MGR-37", CaseImportDeclinedAtDiffLeavesNoEmptyFiles)

CasePlainTextClipboardGoesThroughConfirmAndSaves() {
    dir := NewDataDir()
    seen := [], notes := []
    clip := FakeHtmlClip("", "첫 줄`r`n둘째 <줄> & 끝`r`n`r`n새 문단")
    mw := OpenWindowWith(dir, clip, (body, title) => (seen.Push(body), true), notes)
    bid := mw._SelectedBodyId()
    bod := mw._ses.Bodies[mw._ses.BodyIndexById(bid)]
    full := mw._BodyFullPath(bod.FileName)

    mw._ImportBodyFromClipboard()

    T.Equal(seen.Length, 1, "★ 글자만 있는 내용도 덮어쓰기 전에 물어야 합니다")
    T.Contains(seen[1], "① 지금 본문", "확인 창이 전후 구성이 아닙니다")
    T.Contains(seen[1], "글자만 있어서", "★ 글자만 가져온다는 안내가 없습니다")
    T.Contains(seen[1], "줄바꿈만 남고", "무엇이 남는지 말하지 않습니다")
    after := CsvStore.ReadText(full)
    T.Contains(after, "<p>첫 줄<br>`n둘째 &lt;줄&gt; &amp; 끝</p>", "★ 글자가 HTML 로 저장되지 않았습니다")
    T.Contains(after, "<p>새 문단</p>")
    T.True(notes.Length > 0 && InStr(notes[notes.Length], "저장했습니다") > 0, "저장했다고 알리지 않았습니다")
}
T.Case("★★ 글자만 복사한 내용도 확인을 거쳐 본문으로 저장된다", "MGR-38", CasePlainTextClipboardGoesThroughConfirmAndSaves)

CasePlainTextNoKeepsFile() {
    dir := NewDataDir()
    seen := []
    mw := OpenWindowWith(dir, FakeHtmlClip("", "그냥 글자"), (body, title) => (seen.Push(body), false), [])
    bod := mw._ses.Bodies[mw._ses.BodyIndexById(mw._SelectedBodyId())]
    full := mw._BodyFullPath(bod.FileName)
    before := FileRead(full, "UTF-8")
    mw._ImportBodyFromClipboard()
    T.Equal(seen.Length, 1)
    T.Equal(FileRead(full, "UTF-8"), before, "★ [아니요] 인데 파일이 바뀌었습니다")
}
T.Case("글자만 있어도 [아니요] 면 파일은 그대로다", "MGR-38", CasePlainTextNoKeepsFile)

CaseClipboardWithNothingIsRefused() {
    dir := NewDataDir()
    seen := [], notes := []
    mw := OpenWindowWith(dir, FakeHtmlClip("", " `r`n "), (body, title) => (seen.Push(body), true), notes)
    mw._ImportBodyFromClipboard()
    T.Equal(seen.Length, 0, "가져올 것이 없는데 물었습니다")
    T.True(notes.Length = 1 && InStr(notes[1], "가져올 내용이 없습니다") > 0
        , "분명한 거절이 아닙니다: " . (notes.Length ? notes[1] : "(알림 없음)"))
}
T.Case("서식도 글자도 없으면 분명히 거절한다", "MGR-38", CaseClipboardWithNothingIsRefused)

CaseImportButtonIsRenamed() {
    src := FileRead(MgrSrc, "UTF-8")
    T.Equal(Lang("ko").Tr("settings.btnImportClip"), Chr(0x2605) . " 클립보드에서 본문 가져오기", "버튼 이름이 새 이름이 아닙니다")
    T.Contains(src, 'Tr("settings.btnImportClip")', "버튼이 글자 표의 이름을 쓰지 않습니다")
    T.False(InStr(src, "Outlook 서식 그대로" . " 가져오기") > 0, "옛 버튼 이름이 남았습니다")
}
T.Case("가져오기 버튼은 새 이름이다", "MGR-38", CaseImportButtonIsRenamed)

CaseEmptyBodyShowsWarningInListAndStatus() {
    dir := NewDataDir()
    mw := OpenWindow(dir)
    bid := mw._SelectedBodyId()
    bod := mw._ses.Bodies[mw._ses.BodyIndexById(bid)]
    full := mw._BodyFullPath(bod.FileName)
    ; 크기는 0 이 아니다 - 머리만 있는 빈 문서
    CsvStore.WriteTextAtomic(full, HtmlTidy.EmptyDocument())
    T.True(FileGetSize(full) > 0, "전제: 빈 문서도 크기는 0 보다 큽니다")
    mw.RefreshBodies()
    mw.RefreshStatus()
    row := 0
    loop mw._lvBody.GetCount() {
        if (mw._lvBody.GetText(A_Index, 1) = bid)
            row := A_Index
    }
    T.True(row > 0, "본문 줄을 찾지 못했습니다")
    T.Contains(mw._lvBody.GetText(row, 4), "비어 있음", "★ 보이는 글자가 없는 파일이 '비어 있음' 이 아닙니다")
    T.Contains(mw._status.Value, "비어 있는 본문 1개", "★ 상태 줄에 경고가 없습니다")
    T.Contains(mw._status.Value, "본문 탭에서 채워 주세요")
    ; 글이 있는 본문은 ✔
    other := (mw._lvBody.GetCount() > 1) ? (row = 1 ? 2 : 1) : 0
    if (other > 0)
        T.Contains(mw._lvBody.GetText(other, 4), Chr(0x2714), "글이 있는 본문이 ✔ 가 아닙니다")
    ; 글을 채우면 경고가 사라진다
    CsvStore.WriteTextAtomic(full, HtmlTidy.FromText("채웠습니다"))
    mw.RefreshBodies()
    mw.RefreshStatus()
    T.False(InStr(mw._status.Value, "비어 있는 본문") > 0, "채웠는데 경고가 남았습니다")
    T.Contains(mw._lvBody.GetText(row, 4), Chr(0x2714))
}
T.Case("★ 보이는 글자가 없는 본문은 파일 칸과 상태 줄에 경고한다", "MGR-39", CaseEmptyBodyShowsWarningInListAndStatus)

CaseStatusLineEmptyBodyWording() {
    p := WithoutExampleDomain(Fx.StandardParts())
    ses := EditSession(p.Levels, p.Menus, p.Groups, p.Bodies)
    ok := ses.Validate()
    T.Equal(SettingsWindow.StatusLine(ok, 0), "문제 없습니다.")
    T.Equal(SettingsWindow.StatusLine(ok, 2), "비어 있는 본문 2개 — 본문 탭에서 채워 주세요")
    T.True(SettingsWindow.FileStateText(true, 700, true) = Chr(0x26A0) . " 비어 있음")
    T.Contains(SettingsWindow.FileStateText(true, 700, false), "700B")
}
T.Case("상태 줄과 파일 칸 문구", "MGR-39", CaseStatusLineEmptyBodyWording)

CaseStatusLineWorkbookApplyState() {
    p := WithoutExampleDomain(Fx.StandardParts())
    ses := EditSession(p.Levels, p.Menus, p.Groups, p.Bodies)
    ok := ses.Validate()
    base := SettingsWindow.StatusLine(ok, 0)
    ; applied · unknown 은 오늘의 글 그대로
    T.Equal(SettingsWindow.StatusLine(ok, 0, 0, "applied"), base)
    T.Equal(SettingsWindow.StatusLine(ok, 0, 0, "unknown"), base)
    ; changed: 윗줄에 안내 + 아랫줄에 지금 검증 요약
    got := SettingsWindow.StatusLine(ok, 0, 0, "changed")
    T.Equal(got, "통합문서에 아직 읽어오지 않은 변경이 있습니다 - 엑셀에서 저장 · 닫고 [엑셀에서 읽어오기] 을 누르세요.`n" . base)
    T.Contains(SettingsWindow.StatusLine(ok, 0, Lang("en"), "changed"), "[Import from Excel]")
    T.Contains(SettingsWindow.StatusLine(ok, 0, 0, "pending"), "끝나지 않은")
    ; 백업으로 되돌린 뒤: 그 사실과 "읽어오면 되돌리기 전 내용" 만 말한다 - 읽어오라고 시키지 않는다
    rs := SettingsWindow.StatusLine(ok, 0, 0, "restored")
    T.Contains(rs, "자동 백업으로 되돌렸")
    T.Contains(rs, "되돌리기 전")
    T.False(InStr(rs, "[엑셀에서 읽어오기]") > 0, "★ 되돌린 뒤인데 읽어오라고 시킵니다")
    T.False(InStr(SettingsWindow.StatusLine(ok, 0, Lang("en"), "restored"), "[Import") > 0)
    ; 본문 HTML 만 되돌린 복원도 있다 (표는 같고 통합문서에 HTML 이 없다) - "읽어오면 되돌리기 전 내용이 들어온다" 고 단정하지 않는다
    T.False(InStr(rs, "다시 들어옵니다") > 0, "★ 되돌린 뒤 읽어오면 옛 내용이 들어온다고 단정합니다")
    T.Contains(rs, "있을 수 있", "통합문서에 옛 내용이 '있을 수 있다' 고만 말해야 합니다")
    T.Contains(rs, "본문 HTML", "본문 HTML 이 통합문서에 없다는 말이 없습니다")
    enRs := SettingsWindow.StatusLine(ok, 0, Lang("en"), "restored")
    T.Contains(enRs, "may still hold")
    T.Contains(enRs, "not in the workbook")
}
T.Case("상태 줄: 통합문서에 읽어오지 않은 변경이 있으면 윗줄에 말한다", "MGR-40", CaseStatusLineWorkbookApplyState)

CaseStatusLabelFitsLongestCombination() {
    ; 가장 긴 조합: 읽어오지 않은 변경 + 오류 · 경고 + 빈 본문 (100 % 배율)
    res := { Errors: [1, 2], Warnings: [1] }
    dir := NewDataDir()
    mw := OpenWindow(dir)
    try {
        px := 0, py := 0, pw := 0, ph := 0
        mw._status.GetPos(&px, &py, &pw, &ph)
        T.True(py >= 650, "상태 줄이 탭(y650) 위로 올라갔습니다: y" . py)
        for code in ["ko", "en", "pl"] {
            for st in ["changed", "restored", "pending"] {
                txt := SettingsWindow.StatusLine(res, 3, Lang(code), st)
                need := MeasureTextHeight(txt, "s9", pw)
                T.True(need <= ph, code . "/" . st . ": 상태 줄 글이 칸(" . ph . "px)에 안 들어갑니다: " . need . "px")
            }
        }
    } finally {
        mw.Destroy()
    }
}
T.Case("★ 상태 줄 칸에 가장 긴 en · pl 조합이 들어간다", "MGR-40", CaseStatusLabelFitsLongestCombination)

CaseActivateMessageRefreshesStatus() {
    dir := NewDataDir()
    wbPath := WorkbookService.PathFor(dir)
    FileAppend("workbook v1", wbPath, "UTF-8-RAW")
    DirCreate(SettingsPublisher.StateDirFor(dir))
    SettingsPublisher()._WriteRecord(SettingsPublisher.AppliedPathFor(dir), Map("source.kind", "workbook"
        , "source.sha256", FileHasher.Sha256(wbPath)))
    mw := OpenWindow(dir)
    prevHidden := A_DetectHiddenWindows
    DetectHiddenWindows(true)      ; 창을 띄우지 않고 만들었다 (Show(false))
    try {
        T.False(InStr(mw.StatusText, "읽어오지 않은 변경") > 0)
        FileAppend(" edited in Excel", wbPath, "UTF-8-RAW")
        T.False(InStr(mw.StatusText, "읽어오지 않은 변경") > 0, "새로 고치기 전에 바뀌었습니다")
        ; 비활성(wParam 0)은 무시
        SendMessage(0x0006, 0, 0, , "ahk_id " . mw._gui.Hwnd)
        Sleep(150)
        T.False(InStr(mw.StatusText, "읽어오지 않은 변경") > 0, "비활성 메시지에 새로 고쳤습니다")
        ; 활성(WM_ACTIVATE, wParam 1)
        SendMessage(0x0006, 1, 0, , "ahk_id " . mw._gui.Hwnd)
        deadline := A_TickCount + 3000
        while (A_TickCount < deadline && !InStr(mw.StatusText, "읽어오지 않은 변경"))
            Sleep(20)
        T.Contains(mw.StatusText, "읽어오지 않은 변경", "★ 창이 다시 활성이 됐는데 상태 줄이 새로 고쳐지지 않았습니다")
        ; 닫은 뒤에는 수신자가 없다
        hwnd := mw._gui.Hwnd
        mw.Destroy()
        T.Equal(mw._onActivate, "", "수신자를 떼지 않았습니다")
        T.NoThrow(() => mw._OnActivateMsg(1, 0, 0x0006, hwnd), "닫힌 창에 메시지가 오면 오류가 납니다")
        Sleep(100)
    } finally {
        DetectHiddenWindows(prevHidden)
        mw.Destroy()
    }
}
T.Case("★ WM_ACTIVATE 로 상태 줄이 새로 고쳐지고, 닫은 뒤에는 수신자가 없다", "MGR-40", CaseActivateMessageRefreshesStatus)

CaseActivateSchedulesSecondCheck() {
    dir := NewDataDir()
    wbPath := WorkbookService.PathFor(dir)
    FileAppend("workbook v1", wbPath, "UTF-8-RAW")
    DirCreate(SettingsPublisher.StateDirFor(dir))
    SettingsPublisher()._WriteRecord(SettingsPublisher.AppliedPathFor(dir), Map("source.kind", "workbook"
        , "source.sha256", FileHasher.Sha256(wbPath)))
    mw := OpenWindow(dir)
    prevHidden := A_DetectHiddenWindows
    DetectHiddenWindows(true)
    try {
        T.False(mw._laterArmed)
        SendMessage(0x0006, 1, 0, , "ahk_id " . mw._gui.Hwnd)
        T.True(mw._laterArmed, "★ 2 초 뒤 두 번째 확인이 예약되지 않았습니다")
        ; 첫 확인 뒤(엑셀이 아직 저장 중이었다고 보고) 파일이 바뀐다 - 두 번째 확인이 잡는다
        Sleep(300)
        T.False(InStr(mw.StatusText, "읽어오지 않은 변경") > 0)
        FileAppend(" saved late", wbPath, "UTF-8-RAW")
        deadline := A_TickCount + 4000
        while (A_TickCount < deadline && !InStr(mw.StatusText, "읽어오지 않은 변경"))
            Sleep(50)
        T.Contains(mw.StatusText, "읽어오지 않은 변경", "★ 두 번째 확인이 늦은 저장을 잡지 못했습니다")
        T.False(mw._laterArmed, "두 번째 확인이 끝났는데 예약 표시가 남았습니다")
        ; 예약만 해 두고 닫으면 타이머가 꺼진다 (닫힌 창에 오류 없음)
        SendMessage(0x0006, 1, 0, , "ahk_id " . mw._gui.Hwnd)
        T.True(mw._laterArmed)
        mw.Destroy()
        T.False(mw._laterArmed, "★ 닫았는데 타이머 표시가 남았습니다")
        Sleep(2400)
        T.Equal(mw._tLater, "", "타이머 개체가 남았습니다")
    } finally {
        DetectHiddenWindows(prevHidden)
        mw.Destroy()
    }
}
T.Case("★ 활성이 되면 2 초 뒤 두 번째 확인을 예약하고, 닫으면 끈다", "MGR-40", CaseActivateSchedulesSecondCheck)

CaseWindowShowsWorkbookChanged() {
    dir := NewDataDir()
    wbPath := WorkbookService.PathFor(dir)
    FileAppend("workbook v1", wbPath, "UTF-8-RAW")
    DirCreate(SettingsPublisher.StateDirFor(dir))
    rec := Map()
    rec["source.kind"] := "workbook"
    rec["source.sha256"] := FileHasher.Sha256(wbPath)
    SettingsPublisher()._WriteRecord(SettingsPublisher.AppliedPathFor(dir), rec)
    mw := OpenWindow(dir)
    try {
        T.False(InStr(mw.StatusText, "읽어오지 않은 변경") > 0, "읽어 온 그대로인데 변경이 있다고 합니다: " . mw.StatusText)
        T.Contains(mw.StatusText, "문제 없습니다")
        ; 엑셀에서 고쳐 저장하고 창으로 돌아온다
        FileAppend(" and more bytes", wbPath, "UTF-8-RAW")
        mw.RefreshStatus()
        T.Contains(mw.StatusText, "읽어오지 않은 변경", "★ 고친 통합문서를 상태 줄이 알리지 않습니다")
        T.Contains(mw.StatusText, "문제 없습니다", "검증 요약이 사라졌습니다")
        T.Contains(mw.StatusText, "엑셀에서 읽어오기")
    } finally {
        mw.Destroy()
    }
}
T.Case("★ 창을 열 때와 새로 고칠 때 통합문서의 읽어오지 않은 변경을 상태 줄이 말한다", "MGR-40", CaseWindowShowsWorkbookChanged)

; ==============================================================================
; 리뷰 반영 - 읽어오기가 만든 빈 파일의 뒷정리 · 덮어쓰지 않기 · 폴더 · 새로 고침
; ==============================================================================

; 읽어오기를 [예] [예] 로 끝까지 태우되 발행기는 가짜로 바꾼다 (SettingsChanges 가 받는 Publisher). 발행 횟수를 센다.
ImportWithFakePublish(dir, publishResult, &publishCalls, notes := "", onPublish := "") {
    publishCalls := 0
    pub := FakePublisher(publishResult ? FakePublished() : FakeRefused(), onPublish)
    mw := OpenWindowWith(dir, "", (body, title) => true, IsObject(notes) ? notes : [], publishResult ? "" : pub)
    fake := FakeWorkbook(CandidateWithNewBodies(mw))
    mw._workbook := fake
    mw._ImportFromExcel()
    publishCalls := pub.Calls
    return mw
}

CaseFailedPublishRemovesOnlyUntouchedEmptyFiles() {
    dir := NewDataDir()
    calls := 0
    nine := dir . "\bodies\body9.html"
    ; 발행이 실패하는 사이에 사용자가 body9 를 채웠다 -> 그 글은 지우지 않는다
    ImportWithFakePublish(dir, false, &calls, [], () => CsvStore.WriteTextAtomic(nine, "<p>사용자가 쓴 글</p>"))
    T.Equal(calls, 1, "발행을 시도하지 않았습니다")
    T.True(FileExist(nine) != "", "★ 사용자가 채운 파일을 지웠습니다")
    T.Contains(CsvStore.ReadText(nine), "사용자가 쓴 글")
    T.Equal(FileExist(dir . "\bodies\sub\eight.html"), "", "★ 발행이 실패했는데 만든 빈 파일이 남았습니다")
}
T.Case("★ 발행이 실패하면 만든 빈 파일만 지우고 채워진 것은 둔다", "MGR-40", CaseFailedPublishRemovesOnlyUntouchedEmptyFiles)

CaseFailedPublishLeavesNoEmptyFiles() {
    dir := NewDataDir()
    calls := 0
    ImportWithFakePublish(dir, false, &calls)
    T.Equal(FileExist(dir . "\bodies\body9.html"), "", "★ 발행이 실패했는데 빈 파일이 남았습니다")
    T.Equal(FileExist(dir . "\bodies\sub\eight.html"), "", "★ 발행이 실패했는데 빈 파일이 남았습니다")
    ; 성공하면 남는다
    dir2 := NewDataDir()
    ImportWithFakePublish(dir2, true, &calls)
    T.True(FileExist(dir2 . "\bodies\body9.html") != "", "발행이 성공했는데 빈 파일이 없습니다")
}
T.Case("★ 발행이 실패하면 방금 만든 빈 파일을 남기지 않는다", "MGR-40", CaseFailedPublishLeavesNoEmptyFiles)

CaseLaterCreateFailureRemovesEarlierFiles() {
    dir := NewDataDir()
    notes := []
    pub := FakePublisher(FakePublished())
    mw := OpenWindowWith(dir, "", (body, title) => true, notes, pub)
    fake := FakeWorkbook(CandidateWithNewBodies(mw))
    mw._workbook := fake
    ; 첫 파일은 진짜로 만들고, 둘째는 실패한다 (둘째 자리에 같은 이름의 폴더가 있다)
    DirCreate(dir . "\bodies\sub\eight.html")
    mw._ImportFromExcel()
    T.Equal(pub.Calls, 0, "★ 파일을 못 만들었는데 표를 들여놓았습니다")
    T.Equal(FileExist(dir . "\bodies\body9.html"), "", "★ 먼저 만든 빈 파일이 남았습니다")
}
T.Case("★ 뒤 파일을 못 만들면 먼저 만든 파일도 지운다", "MGR-41", CaseLaterCreateFailureRemovesEarlierFiles)

CaseCreateNeverOverwritesAFileThatAppearedMeanwhile() {
    dir := NewDataDir()
    nine := dir . "\bodies\body9.html"
    n := { N: 0 }
    ; 첫 질문(빈 파일 만들기) 뒤, 차이 확인 때 누군가 body9.html 을 만들어 둔다
    confirm := (body, title) => (++n.N = 2 ? (CsvStore.WriteTextAtomic(nine, "<p>먼저 있던 글</p>"), true) : true)
    mw := OpenWindowWith(dir, "", confirm, [], FakePublisher(FakeRefused()))   ; 실패해도 이 파일은 우리가 만든 것이 아니다
    fake := FakeWorkbook(CandidateWithNewBodies(mw))
    mw._workbook := fake
    mw._ImportFromExcel()
    T.Contains(CsvStore.ReadText(nine), "먼저 있던 글", "★ 이미 있는 파일을 덮어썼거나 지웠습니다")
    T.Equal(FileExist(dir . "\bodies\sub\eight.html"), "", "우리가 만든 파일은 실패 뒤 지워야 합니다")
}
T.Case("★ 만들 때 그사이 생긴 파일은 덮어쓰지 않는다", "MGR-42", CaseCreateNeverOverwritesAFileThatAppearedMeanwhile)

CaseUnchangedTablesStillCreateApprovedFiles() {
    dir := NewDataDir()
    notes := []
    asked := { N: 0 }
    mw := OpenWindowWith(dir, "", (body, title) => (asked.N++, true), notes)
    bod := mw._ses.Bodies[mw._ses.BodyIndexById(mw._SelectedBodyId())]
    full := mw._BodyFullPath(bod.FileName)
    FileDelete(full)
    cand := mw._repo.Parts()          ; 표는 지금과 똑같다
    cand.Warnings := []
    fake := FakeWorkbook(cand)
    mw._workbook := fake
    mw._ImportFromExcel()
    T.Equal(asked.N, 2, "전달 가능 상태 변경을 묻지 않았습니다")
    T.Equal(AppPaths.SnapshotSets(dir).Length, 1, "★ 백업이 없습니다")
    T.True(FileExist(full) != "", "★ 승인한 빈 본문 파일을 만들지 않았습니다")
    T.True(notes.Length > 0 && InStr(notes[notes.Length], "빈 본문 파일 1개를 만들었습니다. 본문 탭에서 채워 주세요") > 0
        , "만든 개수를 알리지 않았습니다: " . (notes.Length ? notes[notes.Length] : "(알림 없음)"))
    ; 목록과 상태 줄이 바로 갱신된다 (비어 있음)
    row := 0
    loop mw._lvBody.GetCount() {
        if (mw._lvBody.GetText(A_Index, 1) = bod.BodyId)
            row := A_Index
    }
    T.Contains(mw._lvBody.GetText(row, 4), "비어 있음", "★ 만든 뒤 목록이 새로 고쳐지지 않았습니다")
    T.Contains(mw._status.Value, "비어 있는 본문", "★ 만든 뒤 상태 줄이 새로 고쳐지지 않았습니다")
}
T.Case("★ 표가 같아도 승인한 빈 본문 파일은 만든다 (백업과 발행 포함)", "MGR-43", CaseUnchangedTablesStillCreateApprovedFiles)

CaseDirectoryNamedLikeBodyIsNotABodyFile() {
    dir := NewDataDir()
    mw := OpenWindow(dir)
    bod := mw._ses.Bodies[mw._ses.BodyIndexById(mw._SelectedBodyId())]
    cands := BodyTemplate.PathCandidates(dir, bod.FileName)
    T.True(cands.Length >= 2, "전제: 후보 자리가 둘 이상입니다")
    real := cands[2]
    FileDelete(real)
    DirCreate(cands[1])               ; 설정 폴더 바로 아래에 같은 이름의 폴더
    T.True(InStr(FileExist(cands[1]), "D") > 0, "전제: 폴더를 만들었습니다")
    picked := mw._BodyFullPath(bod.FileName)
    T.True(picked != cands[1], "★ 폴더를 본문 파일 자리로 집었습니다: " . picked)
    T.False(CsvStore.IsRegularFile(cands[1]), "폴더가 보통 파일로 나옵니다")
    missing := CandidateCheck.MissingBodyFiles(dir, mw._repo.Parts().Bodies)
    found := false
    for m in missing {
        if (m.BodyId = bod.BodyId)
            found := true
    }
    T.True(found, "★ 폴더만 있는데 본문 파일이 있는 것으로 셉니다 (누락 검사)")
    ; 진짜 파일이 생기면 그것을 집는다
    CsvStore.WriteTextAtomic(real, "<p>진짜</p>")
    T.Equal(mw._BodyFullPath(bod.FileName), real, "진짜 파일이 있는데 그것을 집지 않았습니다")
}
T.Case("★ 본문 이름의 폴더는 파일로 세지 않는다 (설정 창 · 누락 검사)", "MGR-44", CaseDirectoryNamedLikeBodyIsNotABodyFile)

CaseCreateTextIfAbsentNeverOverwrites() {
    dir := NewDataDir()
    f := dir . "\bodies\atomic.html"
    T.True(CsvStore.CreateTextIfAbsent(f, "<p>첫</p>"), "없는데 만들지 않았습니다")
    T.Contains(CsvStore.ReadText(f), "첫")
    T.False(CsvStore.CreateTextIfAbsent(f, "<p>둘째</p>"), "★ 있는 파일을 만든 것으로 셉니다")
    T.Contains(CsvStore.ReadText(f), "첫", "★ 있는 파일을 덮어썼습니다")
    leftovers := 0
    loop files dir . "\bodies\atomic.html.tmp*"
        leftovers++
    T.Equal(leftovers, 0, "임시 파일이 남았습니다")
}
T.Case("★ 없을 때만 만들기는 덮어쓰지 않고 임시 파일을 남기지 않는다", "MGR-45", CaseCreateTextIfAbsentNeverOverwrites)

; 발행이 pending 을 남기고 실패하면 (표는 이미 바뀌었을 수 있다) 만든 파일을 지우지 않는다.
CaseFailedPublishWithPendingKeepsCreatedFiles() {
    dir := NewDataDir()
    calls := 0
    ImportWithFakePublish(dir, false, &calls, [], () => CsvStore.WriteTextAtomic(
        SettingsPublisher.PendingPathFor(dir), "operationId`tx`n"))
    T.Equal(calls, 1, "발행을 시도하지 않았습니다")
    T.True(FileExist(dir . "\bodies\body9.html") = "", "★ 준비 전에 실제 폴더에 본문을 만들었습니다")
    T.True(FileExist(dir . "\bodies\sub\eight.html") = "", "★ 준비 전에 실제 폴더에 본문을 만들었습니다")
}
T.Case("★ 발행 전 실제 폴더에 빈 파일을 만들지 않는다", "MGR-46", CaseFailedPublishWithPendingKeepsCreatedFiles)

; 읽어오기 직전 백업에는 방금 만든 빈 본문이 들어 있지 않다.
CaseImportBackupExcludesJustCreatedFiles() {
    dir := NewDataDir()
    notes := []
    mw := OpenWindowWith(dir, "", (body, title) => true, notes)
    fake := FakeWorkbook(CandidateWithNewBodies(mw))
    mw._workbook := fake
    mw._ImportFromExcel()
    T.True(FileExist(dir . "\bodies\body9.html") != "", "전제: 빈 파일이 만들어졌습니다")
    sets := AppPaths.SnapshotSets(dir)
    T.True(sets.Length >= 1, "자동 백업이 없습니다")
    snap := sets[1].Path
    T.Equal(FileExist(snap . "\bodies\body9.html"), "", "★ 백업에 방금 만든 빈 본문이 들어 있습니다")
    T.Equal(FileExist(snap . "\bodies\sub\eight.html"), "", "★ 백업에 방금 만든 빈 본문이 들어 있습니다")
    ; 원래 있던 본문은 그대로 들어 있다
    T.True(FileExist(snap . "\bodies") != "", "원래 있던 본문 폴더가 백업에 없습니다")
}
T.Case("★ 읽어오기 직전 백업에는 방금 만든 빈 본문이 없다", "MGR-47", CaseImportBackupExcludesJustCreatedFiles)

CaseSavingRefreshesBodyListAndStatus() {
    dir := NewDataDir()
    mw := OpenWindowWith(dir, FakeHtmlClip("", "채울 글"), (body, title) => true, [])
    bid := mw._SelectedBodyId()
    bod := mw._ses.Bodies[mw._ses.BodyIndexById(bid)]
    full := mw._BodyFullPath(bod.FileName)
    CsvStore.WriteTextAtomic(full, HtmlTidy.EmptyDocument())
    mw.RefreshBodies()
    mw.RefreshStatus()
    T.Contains(mw._status.Value, "비어 있는 본문", "전제: 경고가 떠 있습니다")
    mw._ImportBodyFromClipboard()
    row := 0
    loop mw._lvBody.GetCount() {
        if (mw._lvBody.GetText(A_Index, 1) = bid)
            row := A_Index
    }
    T.Contains(mw._lvBody.GetText(row, 4), Chr(0x2714), "★ 저장한 뒤 파일 칸이 새로 고쳐지지 않았습니다")
    T.False(InStr(mw._status.Value, "비어 있는 본문") > 0, "★ 저장한 뒤 상태 줄에 경고가 남았습니다")
    ; [HTML 직접 수정] 도 저장 뒤 같은 새로 고침을 부른다 (창을 띄워야 해서 소스로 본다)
    T.Contains(FuncBody(MgrCode(), "_EditBodyHtml("), "_RefreshBodyViews()", "★ HTML 직접 수정 저장 뒤 새로 고치지 않습니다")
    T.Contains(FuncBody(MgrCode(), "_ImportBodyFromClipboard("), "_RefreshBodyViews()")
}
T.Case("★ 저장한 뒤 본문 목록과 상태 줄을 바로 새로 고친다", "MGR-45", CaseSavingRefreshesBodyListAndStatus)

; ==============================================================================
; 리팩터 전 고정 (MGR-50) - 설정 바꾸기 일(발행 · 복원 · 가져오기 · 본문 쓰기)이 창 밖으로 옮겨 가도
; 같아야 하는 **동작**. 전에는 소스에서 메서드 이름과 호출 순서를 글자로 찾았다 - 옮기면 시험이
; 깨지고, 글자만 남기면 동작이 틀려도 통과한다. 여기서는 디스크 · 알림 · 질문으로 본다.
; ==============================================================================

; 통합문서에서 그룹 하나가 더해진 후보를 읽어와 (확인은 [예]) 끝까지 들여놓는다. 창의 Confirm 이 [예] 여야 한다.
ImportLateGroup(mw) {
    cand := mw._repo.Parts()
    cand.Groups.Push(Fx.Rcpt("Late_1", "late@corp.internal", "늦게"))
    cand.Warnings := []
    fake := FakeWorkbook(cand)
    mw._workbook := fake
    mw._ImportFromExcel()
}

; 발행기 대신 정해 둔 결과를 돌려주는 가짜 (읽어오기가 만든 빈 파일의 뒷정리를 시험한다)
class FakePublisher {
    __New(result, onPublish := "") {
        this.Result := result
        this.OnPublish := onPublish
        this.Calls := 0
    }
    Publish(dataDir, tableNames, stage, snapshot, source := "", operation := "", plan := "") {
        this.Calls++
        if IsObject(this.OnPublish)
            this.OnPublish.Call()
        return this.Result
    }
}
FakePublished() {
    return { Ok: true, Written: [], SnapshotDir: "" }
}
FakeRefused() {
    return { Ok: false, Problem: "가짜 발행 거절" }
}

class FakeShell {
    __New(log) {
        this.Log := log
    }
    OpenSpreadsheet(path, dataDir) {
        this.Log.Push(path)
    }
    OpenPath(path, dataDir) {
        this.Log.Push(path)
    }
}

; 통합문서 읽기를 센다 (옛 이름 질문에서 멈추면 읽기까지 가지 않는다)
class CountingWorkbook {
    __New(counter) {
        this.C := counter
    }
    ReadCandidate(path, useLang := "") {
        this.C.N++
        return { Ok: false, Problem: "읽지 않아야 합니다" }
    }
}

ThrowActivation(*) {
    throw Error("엔진 교체 실패")
}

; 설정 폴더 · 알림 · 확인을 배열로 받는 창. 필요한 deps 는 extra 로 더한다.
OpenWindowRaw(dir, notes, confirm, extra := "") {
    global OpenWindows
    repo := (IsObject(extra) && extra.HasProp("Repo")) ? extra.Repo : Repository(dir)
    repo.Load()
    deps := { Repo: repo, DataDir: dir, Clip: "", Shell: "", OnApplied: "" }
    deps.Notify := (text) => notes.Push(text)
    deps.Confirm := confirm
    if IsObject(extra) {
        for name in ["Clip", "Shell", "OnApplied", "Settings", "Pick"] {
            if extra.HasProp(name)
                deps.%name% := extra.%name%
        }
    }
    mw := SettingsWindow(deps)
    mw.Show(false)
    OpenWindows.Push(mw)
    return mw
}

TablesText(dir) {
    out := ""
    for name in AppPaths.NewTables
        out .= CsvStore.ReadText(dir . "\" . name) . "`n--`n"
    return out
}

; ★ 발행은 pending -> 교체 -> applied -> 정리를 거치고, 덮어쓰기 전에 한 벌을 남긴다.
;   (전에는 "SettingsPublisher( 가 소스에 있다" 로 보았다.)
CasePublishGoesThroughPendingAndAppliedWithSnapshot() {
    dir := NewDataDir()
    notes := []
    mw := OpenWindowRaw(dir, notes, (text, title) => true)
    ImportLateGroup(mw)
    T.Contains(CsvStore.ReadText(dir . "\" . RecipientEntry.TableName), "late@corp.internal", "새 표가 디스크에 없습니다")
    T.True(FileExist(SettingsPublisher.AppliedPathFor(dir)) != "", "★ applied 기록이 없습니다")
    T.False(SettingsPublisher.HasPending(dir), "★ 끝났는데 pending 이 남았습니다")
    sets := AppPaths.SnapshotSets(dir)
    T.Equal(sets.Length, 1, "★ 덮어쓰기 전에 한 벌을 남기지 않았습니다")
    T.False(InStr(CsvStore.ReadText(sets[1].Path . "\" . RecipientEntry.TableName), "late@corp.internal") > 0
        , "★ 한 벌에 새 내용이 들어갔습니다 (고치기 전이어야 합니다)")
    T.True(notes.Length > 0 && InStr(notes[notes.Length], "들여놓았습니다") > 0, "끝났다고 알리지 않았습니다")
}
T.Case("★★ 발행은 pending 을 거쳐 applied 를 남기고, 덮어쓰기 전에 한 벌을 남긴다", "MGR-50", CasePublishGoesThroughPendingAndAppliedWithSnapshot)

; (되돌리기 발행이 덮어쓸 파일 전부를 백업에 넘기는지는 L2 시험이다 - tests\test_settingschanges.ahk)

; ★★ 검사는 **닫히는 쪽으로** 실패한다. (전에는 소스에 "try refusal :=" 가 없는지 보았다.)
CaseImportRefusedCandidatePublishesNothing() {
    dir := NewDataDir()
    notes := []
    mw := OpenWindowRaw(dir, notes, (text, title) => true)
    cand := mw._repo.Parts()
    cand.Menus.Push(Fx.Item("1", "Request A", "Item Z", "eRole1", "", "NoSuchBody"))
    cand.Warnings := []
    fake := FakeWorkbook(cand)
    mw._workbook := fake
    before := TablesText(dir)
    mw._ImportFromExcel()
    T.Equal(TablesText(dir), before, "★★ 쓸 수 없는 설정이 디스크에 들어갔습니다")
    T.Equal(AppPaths.SnapshotSets(dir).Length, 0, "★ 거절했는데 발행까지 갔습니다 (백업이 생겼습니다)")
    T.False(FileExist(SettingsPublisher.AppliedPathFor(dir)) != "", "★ 거절했는데 발행 기록이 있습니다")
    T.True(notes.Length = 1 && InStr(notes[1], "NoSuchBody") > 0, "무엇이 문제인지 말하지 않습니다: " . (notes.Length ? notes[1] : "(알림 없음)"))
}
T.Case("★★ 읽어오기: 쓸 수 없는 설정은 발행하지 않고 이유를 말한다", "MGR-50", CaseImportRefusedCandidatePublishesNothing)

; 검사 자체가 터지는 것은 "문제 없음" 이 아니다 - 들여놓지 않고 그렇게 말한다.
class ThrowingRow {
    __Get(name, params) {
        throw Error("행을 읽다 터졌습니다")
    }
}
CaseImportCheckThatCrashesPublishesNothing() {
    dir := NewDataDir()
    notes := []
    mw := OpenWindowRaw(dir, notes, (text, title) => true)
    cand := mw._repo.Parts()
    cand.Menus := [ThrowingRow()]
    cand.Warnings := []
    fake := FakeWorkbook(cand)
    mw._workbook := fake
    before := TablesText(dir)
    mw._ImportFromExcel()
    T.Equal(TablesText(dir), before, "★★ 검사가 터졌는데 들여놓았습니다")
    T.Equal(AppPaths.SnapshotSets(dir).Length, 0, "★ 검사가 터졌는데 발행까지 갔습니다")
    T.True(notes.Length = 1 && InStr(notes[1], "검사하다 막혔습니다") > 0
        , "검사가 터진 것을 사람에게 말하지 않습니다: " . (notes.Length ? notes[1] : "(알림 없음)"))
}
T.Case("★★ 읽어오기: 검사가 터지면 들여놓지 않고 그렇게 말한다", "MGR-50", CaseImportCheckThatCrashesPublishesNothing)

; 차이를 못 내면 보여줄 것이 없으므로 승인을 받지 않는다.
class DiffThrowingRepo extends Repository {
    Boom := false
    Parts() {
        if this.Boom
            throw Error("차이 계산 실패")
        return super.Parts()
    }
}
CaseImportDiffThatCrashesAsksNothingAndPublishesNothing() {
    dir := NewDataDir()
    notes := []
    asked := []
    repo := DiffThrowingRepo(dir)
    mw := OpenWindowRaw(dir, notes, (text, title) => (asked.Push(text), true), { Repo: repo })
    cand := repo.Parts()
    cand.Warnings := []
    fake := FakeWorkbook(cand)
    mw._workbook := fake
    before := TablesText(dir)
    repo.Boom := true
    mw._ImportFromExcel()
    T.Equal(asked.Length, 0, "★★ 차이를 못 냈는데 승인을 받으려 했습니다")
    T.Equal(TablesText(dir), before, "★★ 차이를 못 냈는데 들여놓았습니다")
    T.Equal(AppPaths.SnapshotSets(dir).Length, 0, "★ 차이를 못 냈는데 발행까지 갔습니다")
    T.True(notes.Length = 1 && InStr(notes[1], "계산하다 막혔습니다") > 0
        , "차이를 못 낸 것을 말하지 않습니다: " . (notes.Length ? notes[1] : "(알림 없음)"))
}
T.Case("★★ 읽어오기: 차이를 못 내면 승인을 받지 않고 들여놓지 않는다", "MGR-50", CaseImportDiffThatCrashesAsksNothingAndPublishesNothing)

; ★★ 디스크에는 들어갔는데 화면 · 엔진을 갈아 끼우다 실패하면 **그렇게 말하고**, 저장하지 않은
;   [일반] 탭 값은 그대로 둔다. (전에는 소스에서 키와 catch 를 찾았다.)
class LoadFailsRepo extends Repository {
    Fail := false
    Load() {
        if this.Fail
            throw Error("설정을 다시 읽지 못했습니다")
        return super.Load()
    }
}
CaseActivationFailureIsReportedSeparatelyAndKeepsUnsavedValues() {
    for kind in ["OnApplied", "Load"] {
        useLoad := (kind = "Load")
        dir := NewDataDir()
        notes := []
        repo := LoadFailsRepo(dir)
        st := SettingsStore(dir . "\settings.ini")
        st.Load()
        extra := { Repo: repo, Settings: st }
        if !useLoad
            extra.OnApplied := ThrowActivation
        mw := OpenWindowRaw(dir, notes, (text, title) => true, extra)
        mw._setCtrls["CcToBodyTabs"].Value := "6"
        mw._UpdateSaveButton()
        T.True(mw.SettingsDirty, "준비가 잘못됐습니다")

        if useLoad
            repo.Fail := true
        ImportLateGroup(mw)

        T.Contains(CsvStore.ReadText(dir . "\" . RecipientEntry.TableName), "late@corp.internal"
            , kind . ": 기록은 디스크에 되어 있어야 합니다")
        T.True(FileExist(SettingsPublisher.AppliedPathFor(dir)) != "", kind . ": applied 기록이 없습니다")
        T.False(SettingsPublisher.HasPending(dir), kind . ": pending 이 남았습니다")
        last := notes.Length ? notes[notes.Length] : ""
        T.Contains(last, "갈아 끼우지 못했습니다", "★★ " . kind . ": 적용이 실패했는데 그렇게 말하지 않습니다: " . last)
        T.Contains(last, useLoad ? "설정을 다시 읽지 못했습니다" : "엔진 교체 실패", kind . ": 실패 이유를 보이지 않습니다")
        T.False(InStr(last, "바로 적용됩니다") > 0, "★★ " . kind . ": 적용이 안 됐는데 '바로 적용됩니다' 라고 합니다")
        T.Equal(mw._setCtrls["CcToBodyTabs"].Value, "6", "★ " . kind . ": 갈아 끼우다 저장하지 않은 설정을 덮었습니다")
        T.True(mw.SettingsDirty, "★ " . kind . ": 저장하지 않은 상태를 지웠습니다")
    }
}
T.Case("★★ 기록은 됐는데 적용이 실패하면 따로 말하고, 저장하지 않은 [일반] 값은 남는다", "MGR-50", CaseActivationFailureIsReportedSeparatelyAndKeepsUnsavedValues)

; ★★ 쓰는 길 하나하나가 끝나지 않은 적용(pending)을 본다. 파일은 그대로, 질문도 없다.
;   (전에는 소스에서 이름과 CsvStore.WriteTextAtomic 호출 개수를 셌다.)
CaseEveryWritePathIsBlockedWhilePending() {
    dir := NewDataDir()
    notes := []
    asked := []
    opened := []
    mw := OpenWindowRaw(dir, notes, (text, title) => (asked.Push(text), true)
        , { Clip: FakeHtmlClip("<p>새 글</p>"), Shell: FakeShell(opened) })
    bod := mw._ses.Bodies[mw._ses.BodyIndexById(mw._SelectedBodyId())]
    full := mw._BodyFullPath(bod.FileName)
    bodyBefore := FileRead(full, "UTF-8")
    CsvStore.WriteTextAtomic(SettingsPublisher.PendingPathFor(dir), "operationId`tx`n")
    tablesBefore := TablesText(dir)
    pend := SettingsPublisher.PendingPathFor(dir)

    T.False(mw._SaveBody(full, "<html>손으로 고친 글</html>"), "★★ pending 중에 본문 저장을 허락했습니다")
    mw._ImportBodyFromClipboard()
    mw._ImportFromExcel()
    mw._RestoreSnapshot()
    mw._EditInExcel()
    T.Equal(notes.Length, 5, "다섯 길이 모두 막힌 이유를 말해야 합니다: " . notes.Length)
    for text in notes
        T.Contains(text, pend, "막은 이유에 하던 일의 기록 자리가 없습니다")
    T.Equal(FileRead(full, "UTF-8"), bodyBefore, "★★ pending 중에 본문 파일이 바뀌었습니다")
    T.Equal(asked.Length, 0, "★ 막을 일을 묻고 나서 막았습니다 (답한 뒤에 거절당하면 헛일입니다)")
    T.Equal(opened.Length, 0, "★ pending 중에 통합문서를 열었습니다")
    T.Equal(AppPaths.SnapshotSets(dir).Length, 0, "★ 막았는데 백업을 떴습니다")
    T.Equal(TablesText(dir), tablesBefore, "★★ pending 중에 표가 바뀌었습니다")
    ; (발행기가 pending 을 보고 시작하지 않는 것은 L2 시험이다 - tests\test_settingschanges.ahk)
}
T.Case("★★ 쓰는 길 전부가 끝나지 않은 적용 중에는 아무것도 바꾸지 않는다 (본문 · 클립보드 · 엑셀 · 복원)", "MGR-50", CaseEveryWritePathIsBlockedWhilePending)

; ★ 통합문서를 여는 두 길은 옛 이름(설정.xlsx)부터 챙긴다: 먼저 묻고, [아니요] 면 아무것도 하지 않는다.
;   (전에는 소스에서 _AdoptLegacyWorkbook 호출이 PathFor 보다 앞에 있는지 보았다.)
CaseBothWorkbookPathsAskAboutTheOldNameFirst() {
    for which in ["edit", "import"] {
        isEdit := (which = "edit")
        dir := NewDataDir()
        legacy := dir . "\" . WorkbookService.LegacyFileNames[1]
        FileAppend("옛 통합문서", legacy, "UTF-8")
        asked := [], notes := [], opened := []
        reads := { N: 0 }
        mw := OpenWindowRaw(dir, notes, (text, title) => (asked.Push(text), false), { Shell: FakeShell(opened) })
        wb := CountingWorkbook(reads)
        mw._workbook := wb
        if isEdit
            mw._EditInExcel()
        else
            mw._ImportFromExcel()
        T.Equal(asked.Length, 1, which . ": 옛 이름을 먼저 한 번 묻지 않았습니다")
        T.Contains(asked[1], legacy, which . ": 어느 파일인지 말하지 않습니다")
        T.Equal(FileExist(WorkbookService.PathFor(dir)), "", "★ " . which . ": [아니요] 인데 이름을 바꾸거나 새로 만들었습니다")
        T.True(FileExist(legacy) != "", which . ": [아니요] 인데 옛 통합문서가 사라졌습니다")
        T.Equal(reads.N, 0, "★ " . which . ": 옛 이름을 정하기 전에 통합문서를 읽었습니다")
        T.Equal(opened.Length, 0, "★ " . which . ": 옛 이름을 정하기 전에 엑셀을 열었습니다")
    }
}
T.Case("★ 통합문서를 여는 두 길이 옛 이름부터 묻고, [아니요] 면 멈춘다", "MGR-50", CaseBothWorkbookPathsAskAboutTheOldNameFirst)

; ★★ 편집하기는 통합문서를 연다. 표 .tsv 를 열면 안 된다 - 엑셀이 .tsv 로 저장하면 이 PC(ANSI 1252)에서
;   한글이 영구히 ? 가 된다. (전에는 소스에 PathFor · OpenSpreadsheet 가 있는지 보았다.)
CaseEditOpensTheWorkbookNotATsv() {
    dir := NewDataDir()
    wb := WorkbookService.PathFor(dir)
    FileAppend("x", wb)                 ; 통합문서가 이미 있으면 새로 만들지 않고 연다
    opened := []
    notes := []
    mw := OpenWindowRaw(dir, notes, (text, title) => true, { Shell: FakeShell(opened) })
    mw._EditInExcel()
    T.Equal(opened.Length, 1, "★ 엑셀로 여는 호출이 하나가 아닙니다")
    T.Equal(opened[1], wb, "★★ 통합문서가 아닌 것을 엑셀로 엽니다")
    T.False(InStr(opened[1], "_current.tsv") > 0, "★★ 표 .tsv 를 엑셀로 엽니다. 저장하면 한글이 ? 가 됩니다")
}
T.Case("★★ 편집하기는 통합문서를 연다", "MGR-50", CaseEditOpensTheWorkbookNotATsv)

; ★★ 묻는 사이에 사정이 바뀌어도 쓰기 직전에 다시 본다 (SettingsChanges.WriteBody).
;   (1) 확인 창을 띄운 사이에 끝나지 않은 적용이 생겼다 -> 쓰지 않는다
;   (2) 확인 창을 띄운 사이에 파일이 생겼다 -> 덮어쓰므로 그 파일의 한 벌을 남긴다
;   (3) 한 벌을 못 남겼다 -> [예] 를 따로 받아야만 쓴다 (기본은 [아니요])
CaseBodyWriteRechecksPendingRightBeforeWriting() {
    dir := NewDataDir()
    notes := []
    confirm := (text, title) => (CsvStore.WriteTextAtomic(SettingsPublisher.PendingPathFor(dir), "operationId`tx`n"), true)
    mw := OpenWindowRaw(dir, notes, confirm, { Clip: FakeHtmlClip("<p>새 글</p>") })
    bod := mw._ses.Bodies[mw._ses.BodyIndexById(mw._SelectedBodyId())]
    full := mw._BodyFullPath(bod.FileName)
    before := FileRead(full, "UTF-8")
    mw._ImportBodyFromClipboard()
    T.Equal(FileRead(full, "UTF-8"), before, "★★ 묻는 사이 pending 이 생겼는데 본문을 썼습니다")
    T.True(notes.Length > 0 && InStr(notes[notes.Length], SettingsPublisher.PendingPathFor(dir)) > 0
        , "막은 이유를 말하지 않습니다")
}
T.Case("★★ 본문 쓰기는 쓰기 직전에 pending 을 다시 본다", "MGR-51", CaseBodyWriteRechecksPendingRightBeforeWriting)

CaseBodyWriteRechecksFileExistenceRightBeforeWriting() {
    dir := NewDataDir()
    notes := []
    mw := OpenWindowRaw(dir, notes, (text, title) => true, { Clip: FakeHtmlClip("<p>새 글</p>") })
    bod := mw._ses.Bodies[mw._ses.BodyIndexById(mw._SelectedBodyId())]
    full := mw._BodyFullPath(bod.FileName)
    FileDelete(full)
    full := mw._BodyFullPath(bod.FileName)      ; 없으면 새로 만들 자리 (창이 쓰려는 바로 그 자리)
    ; 확인 창이 떠 있는 사이에 누군가 그 파일을 만든다
    late := { Done: false }
    mw._confirm := (text, title) => (late.Done ? true : (CsvStore.WriteTextAtomic(full, "<p>먼저 생긴 글</p>"), late.Done := true, true))
    mw._ImportBodyFromClipboard()
    sets := AppPaths.SnapshotSets(dir)
    T.Equal(sets.Length, 1, "★★ 묻는 사이 생긴 파일을 덮어쓰는데 한 벌을 남기지 않았습니다")
    rel := SubStr(full, StrLen(dir) + 2)
    T.True(FileExist(sets[1].Path . "\" . rel) != "", "한 벌에 그 파일이 없습니다")
    T.Contains(CsvStore.ReadText(sets[1].Path . "\" . rel), "먼저 생긴 글")
    T.Contains(CsvStore.ReadText(full), "새 글", "새 글을 쓰지 않았습니다")
}
T.Case("★★ 본문 쓰기는 쓰기 직전에 파일 존재를 다시 본다", "MGR-51", CaseBodyWriteRechecksFileExistenceRightBeforeWriting)

CaseBodyWriteWithoutSnapshotNeedsExplicitApproval() {
    for answer in [false, true] {
        yes := answer
        dir := NewDataDir()
        notes := []
        asked := []
        mw := OpenWindowRaw(dir, notes, (text, title) => (asked.Push(text), InStr(text, "되돌릴 자리가 없습니다") ? yes : true)
            , { Clip: FakeHtmlClip("<p>새 글</p>") })
        bod := mw._ses.Bodies[mw._ses.BodyIndexById(mw._SelectedBodyId())]
        full := mw._BodyFullPath(bod.FileName)
        before := FileRead(full, "UTF-8")
        FileDelete(dir . "\" . ApprovalLevel.TableName)      ; 표 한 장이 없으면 한 벌을 뜰 수 없다
        mw._ImportBodyFromClipboard()
        T.Equal(asked.Length, 2, "확인 창 다음에 되돌릴 자리 없음을 따로 묻지 않았습니다")
        if yes
            T.Contains(FileRead(full, "UTF-8"), "새 글", "★ [예] 인데 쓰지 않았습니다")
        else
            T.Equal(FileRead(full, "UTF-8"), before, "★★ [아니요] 인데 한 벌 없이 덮어썼습니다")
    }
}
T.Case("★★ 한 벌을 못 남기면 명시적 재승인이 있어야만 쓴다 (기본 [아니요])", "MGR-51", CaseBodyWriteWithoutSnapshotNeedsExplicitApproval)

; ★ 되돌리기 한 바퀴 (창): 고르고(Pick 주입) -> 요약 확인(Confirm) -> 적용. 취소 · 같은 한 벌 · 아니오 도 본다.
CaseRestoreThroughTheWindow() {
    dir := NewDataDir()
    notes := []
    asked := []
    answer := { Yes: true, Pick: 1 }
    mw := OpenWindowRaw(dir, notes, (text, title) => (asked.Push(text), answer.Yes))
    mw._pick := (title, prompt, items, preselect) => answer.Pick
    full := mw._BodyFullPath(mw._ses.Bodies[mw._ses.BodyIndexById(mw._SelectedBodyId())].FileName)
    original := FileRead(full, "UTF-8")
    ; 백업 한 벌을 뜨고 본문을 고친다 (표는 같고 HTML 만 다르다)
    T.True(mw._Changes().Snapshots().Live().Ok)
    CsvStore.WriteTextAtomic(full, "<html>고친 뒤</html>")

    mw._RestoreSnapshot()                                   ; 1) 같은 한 벌이 아니다 -> 요약을 묻고 [예]
    T.Equal(asked.Length, 1, "요약 확인을 묻지 않았습니다")
    T.Equal(FileRead(full, "UTF-8"), original, "★ 표는 같고 HTML 만 달라도 되돌려야 합니다")
    T.True(notes.Length > 0 && InStr(notes[notes.Length], "들여놓았습니다") > 0, "끝났다고 알리지 않았습니다")
    T.Equal(AppPaths.SnapshotSets(dir).Length, 2, "★ 되돌리기 전에 한 벌을 남기지 않았습니다")

    asked.Length := 0, notes.Length := 0
    answer.Pick := 2                                        ; 목록 2번 = 처음 뜬 한 벌 (1번은 되돌리기 직전의 한 벌)
    mw._RestoreSnapshot()                                   ; 2) 이제 같다 -> 묻지 않고 알린다
    T.Equal(asked.Length, 0)
    T.True(notes.Length = 1 && InStr(notes[1], Lang("ko").Tr("settings.restoreSame")) > 0, "같다고 알리지 않았습니다")

    CsvStore.WriteTextAtomic(full, "<html>또 고침</html>")
    answer.Yes := false
    mw._RestoreSnapshot()                                   ; 3) [아니오] -> 그대로
    T.Equal(asked.Length, 1)
    T.Contains(FileRead(full, "UTF-8"), "또 고침", "★ [아니오] 인데 되돌렸습니다")

    answer.Pick := 0
    asked.Length := 0
    mw._RestoreSnapshot()                                   ; 4) 고르기 취소 -> 아무것도 하지 않는다
    T.Equal(asked.Length, 0, "취소했는데 물었습니다")
    T.Contains(FileRead(full, "UTF-8"), "또 고침")
}
T.Case("★ 되돌리기 한 바퀴: 고르기 · 요약 확인 · 적용 · 같음 · 아니오 · 취소", "MGR-52", CaseRestoreThroughTheWindow)

; ★ 읽어오기 직전 백업이 안 떠지면(발행기가 거절) 방금 만든 빈 본문 파일은 남기지 않는다.
;   (진짜 발행기를 쓴다: pending 이 남지 않는 실패.)
CaseImportBackupFailureRemovesJustCreatedFiles() {
    dir := NewDataDir()
    notes := []
    mw := OpenWindowRaw(dir, notes, (text, title) => true)
    fake := FakeWorkbook(CandidateWithNewBodies(mw))
    mw._workbook := fake
    FileDelete(dir . "\" . MenuRow.TableName)       ; 표 한 장이 없으면 온전한 한 벌을 뜰 수 없다
    mw._ImportFromExcel()
    T.False(SettingsPublisher.HasPending(dir), "전제: 백업 단계에서 막히면 pending 이 없어야 합니다")
    T.Equal(FileExist(dir . "\bodies\body9.html"), "", "★ 발행이 거절됐는데 빈 본문 파일이 남았습니다")
    T.Equal(FileExist(dir . "\bodies\sub\eight.html"), "", "★ 발행이 거절됐는데 빈 본문 파일이 남았습니다")
    T.False(FileExist(SettingsPublisher.AppliedPathFor(dir)) != "", "★ 거절했는데 applied 가 있습니다")
}
T.Case("★ 백업을 못 떠서 발행이 거절되면 만든 빈 본문 파일은 남기지 않는다", "MGR-50", CaseImportBackupFailureRemovesJustCreatedFiles)

; ==============================================================================
; 화면 언어 (i18n P1) - 설정 창이 Lang 을 deps 로 받아 ko · en · pl 로 보인다
; ==============================================================================

; 설정 저장소까지 준 창을 주어진 언어로 만든다. code 가 "" 이면 Lang 을 아예 주지 않는다 (옛 호출자).
OpenLangWindow(code) {
    dir := NewDataDir()
    repo := Repository(dir)
    repo.Load()
    st := SettingsStore(dir . "\settings.ini")
    st.Load()
    deps := { Repo: repo, DataDir: dir, Clip: "", Shell: "", Settings: st, OnApplied: "" }
    if (code != "")
        deps.Lang := Lang(code)
    mw := SettingsWindow(deps)
    mw.Show(false)
    return mw
}

; 탭 n 번의 글자 (Tab3 는 고른 탭의 글자를 돌려준다)
TabTextAt(mw, n) {
    mw._tab.Value := n
    return mw._tab.Text
}

HangulIn(text) {
    return RegExMatch(text, "[\x{1100}-\x{11FF}\x{3130}-\x{318F}\x{AC00}-\x{D7AF}]") > 0
}

CaseLangDefaultIsKorean() {
    old := OpenLangWindow("")
    ko := OpenLangWindow("ko")
    try {
        for mw in [old, ko] {
            T.Equal(TabTextAt(mw, 1), "  메뉴 구성  ")
            T.Equal(TabTextAt(mw, 2), "  수신자 그룹  ")
            T.Equal(TabTextAt(mw, 3), "  이메일 본문  ")
            T.Equal(TabTextAt(mw, 4), "  일반  ")
            all := ButtonTexts(mw)
            for want in ["엑셀에서 편집하기", "엑셀에서 읽어오기", "검증", "미리 보기 (브라우저)", "HTML 직접 수정"
                , Chr(0x2605) . " 클립보드에서 본문 가져오기", "설정 폴더 열기", "기본값으로"
                , "자동 백업 폴더 열기", "이전 메뉴 구성, 수신자 그룹, 이메일 본문으로 되돌리기"]
                T.True(HasText(all, want), "★ 한국어 버튼이 바뀌었습니다: " . want)
            T.Equal(mw.SaveButtonText, "설정 저장")
            T.Contains(mw.StatusText, "문제 없습니다")
            T.Contains(mw._gui.Title, "Outlook Template 설정")
            T.Equal(mw._lvMenu.GetText(0, 2), "1단 메뉴")
            T.Equal(mw._lvGroup.GetText(0, 3), "쓰임")
            T.Equal(mw._lvBody.GetText(0, 3), "HTML 파일")
        }
    } finally {
        old.Destroy()
        ko.Destroy()
    }
}
T.Case("★ Lang 이 없으면 · ko 면 설정 창 글자가 전과 같다", "I18N-P1", CaseLangDefaultIsKorean)

CaseLangPolishWindow() {
    mw := OpenLangWindow("pl")
    try {
        T.Equal(TabTextAt(mw, 1), "  Układ menu  ")
        T.Equal(TabTextAt(mw, 2), "  Grupy odbiorców  ")
        T.Equal(TabTextAt(mw, 3), "  Treści e-maili  ")
        T.Equal(TabTextAt(mw, 4), "  Ogólne  ")
        all := ButtonTexts(mw)
        for want in ["Edytuj w Excelu", "Importuj z Excela", "Sprawdź", "Edytuj HTML"
            , "★ Importuj treść ze schowka", "Otwórz folder ustawień", "Przywróć domyślne", "Otwórz folder kopii"
            , "Przywróć wcześniejszy układ menu, grupy odbiorców i treści e-maili"]
            T.True(HasText(all, want), "★ 폴란드어 버튼이 아닙니다: " . want)
        T.Equal(mw.SaveButtonText, "Zapisz ustawienia")
        T.Equal(mw.StatusText, "Brak problemów.")
        T.Contains(mw._gui.Title, "Ustawienia")
        T.Equal(mw._lvMenu.GetText(0, 2), "Menu poziom 1")
        T.Equal(mw._lvGroup.GetText(0, 3), "Użycia")
        T.Equal(mw._lvBody.GetText(0, 3), "Plik HTML")
        T.Contains(mw._ddLevel.Text, "Naciśnięcia: ", "누름 횟수 목록이 폴란드어가 아닙니다")
        for one in all
            T.False(HangulIn(one), "★ 폴란드어 창의 버튼에 한글이 있습니다: " . one)
        ; 상태 줄 · 본문 미리보기는 번역된 글을 쓴다
        ; (본문 미리보기의 글은 사용자의 HTML 이라 번역 대상이 아니다 - 파일 상태 줄만 본다)
        T.Contains(mw._bodyPreview.Value, Chr(0x2714), "본문 미리보기에 파일 상태가 없습니다")
        T.False(HangulIn(SettingsWindow.StatusLine(mw._ses.Validate(), 2, Lang("pl"))), "폴란드어 상태 줄에 한글이 있습니다")
    } finally {
        mw.Destroy()
    }
}
T.Case("★ pl 로 만든 설정 창은 폴란드어다 (탭 · 버튼 · 머리글 · 상태 줄)", "I18N-P1", CaseLangPolishWindow)

CaseLangEnglishWindow() {
    mw := OpenLangWindow("en")
    try {
        T.Equal(TabTextAt(mw, 1), "  Menu layout  ")
        T.Equal(TabTextAt(mw, 4), "  General  ")
        all := ButtonTexts(mw)
        for want in ["Edit in Excel", "Import from Excel", "Validate", "Edit HTML", "Reset to defaults"]
            T.True(HasText(all, want), "★ 영어 버튼이 아닙니다: " . want)
        T.Equal(mw.SaveButtonText, "Save settings")
        T.Equal(mw.StatusText, "No problems.")
        T.Equal(mw._lvMenu.GetText(0, 5), "To")
        T.Equal(mw._lvGroup.GetText(0, 1), "Group ID")
        ; [일반] 탭의 저장 칸은 바뀐 값이 있으면 ● 를 붙인다 (번역한 글 앞에)
        mw._setCtrls["CcToBodyTabs"].Text := "7"
        mw._UpdateSaveButton()
        T.Equal(mw.SaveButtonText, "● Save settings")
    } finally {
        mw.Destroy()
    }
}
T.Case("★ en 으로 만든 설정 창은 영어다", "I18N-P1", CaseLangEnglishWindow)

; 정적 글 만들기 함수는 언어를 인자로 받고, 안 주면 한국어다
CaseStaticTextsFollowLang() {
    pl := Lang("pl"), en := Lang("en")
    warn := Chr(0x26A0)
    T.Equal(SettingsWindow.FileStateText(false, 0, false, pl), warn . " Brak")
    T.Equal(SettingsWindow.FileStateText(true, 0, false, en), warn . " Empty")
    T.Equal(SettingsWindow.FileStateText(true, 700, true, pl), warn . " Pusty")
    T.Equal(SettingsWindow.FileStateText(true, 700), Chr(0x2714) . " 700B", "단위는 번역하지 않습니다")
    T.Equal(SettingsWindow.StampText("", pl), "(czas nieznany)")
    T.Equal(SettingsWindow.StampText("20261108143022", pl), "2026-11-08 14:30", "시각 모양은 언어와 무관합니다")
    T.Equal(SettingsWindow.WindowTitle("1.4.4", pl), "Ustawienia Outlook Template (v1.4.4)")
    T.Equal(SettingsWindow.WindowTitle("", en), "Outlook Template Settings")

    ok := { Errors: [], Warnings: [] }
    T.Equal(SettingsWindow.StatusLine(ok, 0, pl), "Brak problemów.")
    T.Equal(SettingsWindow.StatusLine(ok, 2, en), "Empty bodies: 2 — fill them in on the Email bodies tab")
    errs := { Errors: ["a", "b"], Warnings: ["c"] }
    T.Equal(SettingsWindow.StatusLine(errs, 0, en), "Errors: 2 · Warnings: 1 — click [Validate]. Fix them in the workbook.")
    T.Equal(SettingsWindow.StatusLine(errs, 1, pl)
        , "Błędy: 2 · Ostrzeżenia: 1 — kliknij [Sprawdź]. Popraw w skoroszycie. · Puste treści: 1 — uzupełnij je na karcie Treści e-maili")
    warns := { Errors: [], Warnings: ["c", "d", "e"] }
    T.Equal(SettingsWindow.StatusLine(warns, 0, en), "Warnings: 3 — it still works. Click [Validate] to check.")
    ; ko 는 전과 같은 글이다
    T.Equal(SettingsWindow.StatusLine(errs, 0), "오류 2개 · 경고 1개 — [검증] 을 눌러 보세요. 고치는 곳은 통합문서입니다.")
    T.Equal(SettingsWindow.StatusLine(warns, 0), "경고 3개 — 동작은 합니다. [검증] 으로 확인해 보세요.")

    lvl := { Seq: 2, Name: "Fast", IsEnabled: false }
    T.Equal(SettingsWindow.LevelLabel(lvl, pl), "Naciśnięcia: 2 - Fast  (Wył.)")
    T.Equal(SettingsWindow.LevelLabel(lvl), "2번 누름 - Fast  (꺼짐)")

    T.Contains(SettingsWindow.BodyPreviewText("x.html", false, 0, "", "", pl), "Plik HTML nie istnieje.")
    T.Contains(SettingsWindow.BodyPreviewText("x.html", false, 0, "", "", pl), "[★ Importuj treść ze schowka]", "버튼 이름이 안내문에 들어가야 합니다")
    T.Contains(SettingsWindow.BodyPreviewText("x.html", false, 0, "", "", en), "The HTML file does not exist.")
    T.Contains(SettingsWindow.BodyPreviewText("x.html", true, 10, "20261108143022", "<p></p>", en), "(no text)")

    rows := SettingsWindow.BuildMenuTable(NewSession(), "1", pl)
    sawSep := false
    for r in rows {
        if r.IsSep
            sawSep := sawSep || InStr(r.Level1 . r.Level2, "Linia podziału") > 0
    }
    T.True(sawSep, "구분선 줄이 폴란드어가 아닙니다")
    ps := Fx.StandardParts()
    ps.Menus.Push(Fx.Act("1", "Tools", "Insert Template", "pastesnippet", "", "BODY1"))
    toolRows := SettingsWindow.BuildMenuTable(EditSession(ps.Levels, ps.Menus, ps.Groups, ps.Bodies), "1", pl)
    tool := FindRow(toolRows, "Tools", "Insert Template")
    T.NotEqual(tool, "")
    T.Equal(tool.To, "(nieużywane)", "받는 사람을 안 쓰는 줄의 (안 씀) 이 폴란드어가 아닙니다")
    T.Equal(tool.Cc, "(nieużywane)")
    T.Equal(SettingsWindow.BuildMenuTable(NewSession(), "3", en)[1].Body, "(no body)")

    ; 되돌릴 파일이 없다는 글 (CopyInto 가 던진다)
    T.Throws(() => SettingsChanges.CopyInto(["nope.tsv"], T.TempDir(), T.TempDir(), pl), "Nie znaleziono pliku do przywrócenia: nope.tsv")
    T.Throws(() => SettingsChanges.CopyInto(["nope.tsv"], T.TempDir(), T.TempDir()), "되돌릴 파일이 없습니다: nope.tsv")
}
T.Case("★ static 글 만들기 함수는 언어를 따르고 기본은 한국어다", "I18N-P1", CaseStaticTextsFollowLang)

; 가져오기 확인 창 글: 세 언어 모두 자리 표시자가 채워지고 [[키]] 가 없다
CaseImportPreviewInEachLanguage() {
    doc := HtmlTidy.WrapDocument("<p>New</p>")
    tidy := HtmlTidy.Clean("<p data-x='1'>New</p>")
    plainTidy := ""
    for code in ["ko", "en", "pl"] {
        tr := Lang(code)
        a := SettingsWindow.ImportPreviewText("BODY1", "Name1", "C:\x\a.html", true, "<p>Old</p>", doc, tidy, "", false, tr)
        b := SettingsWindow.ImportPreviewText("BODY1", "Name1", "C:\x\a.html", false, "", doc, plainTidy, "", true, tr)
        c := SettingsWindow.ImportPreviewText("BODY1", "Name1", "C:\x\a.html", true, "", doc, plainTidy, "note", false, tr)
        for txt in [a, b, c] {
            T.False(InStr(txt, "[[") > 0, "★ " . code . ": 표에 없는 키가 있습니다: " . SubStr(txt, 1, 60))
            T.False(RegExMatch(txt, "\{\d+\}") > 0, "★ " . code . ": 채우지 못한 자리 표시자가 있습니다")
            T.Contains(txt, "BODY1 (Name1)")
            T.Contains(txt, "C:\x\a.html")
        }
        if (code != "ko") {
            T.False(HangulIn(b . c), "★ " . code . ": 가져오기 확인 창에 한글이 있습니다")
            T.Contains(c, "note")
        }
    }
    T.Contains(SettingsWindow.ImportPreviewText("B", "n", "f", true, "", doc, "", "", false, Lang("en")), "will be overwritten")
    T.Contains(SettingsWindow.ImportPreviewText("B", "n", "f", false, "", doc, "", "", false, Lang("pl")), "zostanie utworzona")
    T.Contains(SettingsWindow.ImportPreviewText("B", "n", "f", false, "", doc, "", "", false, Lang("en")), "Filtered out: none")
}
T.Case("★ 가져오기 확인 창 글이 세 언어로 채워진다", "I18N-P1", CaseImportPreviewInEachLanguage)

; 모든 settings.* 글: 세 언어에서 자리 표시자가 인자로 채워지고 남지 않는다
CaseEverySettingsStringFillsPlaceholders() {
    count := 0
    for row in StringsSettings.Rows {
        count += 1
        for code in ["ko", "en", "pl"] {
            txt := Lang(code).Tr(row[1], "A1", "B2", "C3", "D4")
            T.False(InStr(txt, "[[") > 0, row[1] . "/" . code . ": 키가 없습니다")
            T.False(RegExMatch(txt, "\{\d+\}") > 0, row[1] . "/" . code . ": 채우지 못한 자리 표시자")
            nums := I18n.Placeholders(row[2])
            for n in StrSplit(nums, ",") {
                if (n != "")
                    T.Contains(txt, ["A1", "B2", "C3", "D4"][Integer(n)], row[1] . "/" . code . ": {" . n . "} 가 채워지지 않았습니다")
            }
            if (code != "ko")
                T.False(HangulIn(txt), row[1] . "/" . code . ": 한글이 섞였습니다")
        }
    }
    T.True(count > 100, "설정 창 글자 표가 너무 짧습니다: " . count)
}
T.Case("★ 설정 창 글자 표: 자리 표시자가 다 채워지고 en · pl 에 한글이 없다", "I18N-P1", CaseEverySettingsStringFillsPlaceholders)

; 안내문이 가리키는 버튼 이름은 버튼 글자와 같은 것을 쓴다 (고치면 안내문이 따라온다)
CaseHintsNameTheRealButtons() {
    for code in ["ko", "en", "pl"] {
        tr := Lang(code)
        foot := tr.Tr("settings.menuFooter", tr.Tr("settings.btnEditExcel"), tr.Tr("settings.btnImportExcel"))
        T.Contains(foot, "[" . tr.Tr("settings.btnEditExcel") . "]", code . ": 편집 버튼 이름이 안내문에 없습니다")
        T.Contains(foot, "[" . tr.Tr("settings.btnImportExcel") . "]")
        T.Contains(tr.Tr("settings.saveHint", tr.Tr("settings.btnSaveSettings")), "[" . tr.Tr("settings.btnSaveSettings") . "]")
        T.Contains(tr.Tr("settings.fileNotFound", "p", tr.Tr("settings.btnImportClip")), "[" . tr.Tr("settings.btnImportClip") . "]")
        ; 쓰임 머리글을 따옴표로 가리킨다
        T.Contains(tr.Tr("settings.groupsFooter", tr.Tr("settings.colUsed")), "'" . tr.Tr("settings.colUsed") . "'")
        ; 되돌리기 이름은 탭 이름의 말을 쓴다 (ko: 메뉴 구성 · 수신자 그룹 · 이메일 본문)
        for tab in ["settings.tabMenus", "settings.tabGroups", "settings.tabBodies"] {
            word := Trim(tr.Tr(tab))
            ; (대소문자는 가리지 않는다 - 문장 속에서는 소문자로 쓴다)
            T.True(InStr(tr.Tr("settings.backupTitle"), word) > 0, code . ": 백업 제목에 탭 이름(" . word . ")이 없습니다")
            T.True(InStr(tr.Tr("settings.restoreLabel"), word) > 0, code . ": 되돌리기 이름에 탭 이름(" . word . ")이 없습니다")
        }
    }
}
T.Case("★ 안내문이 가리키는 버튼 · 머리글 이름이 실제 글자와 같다", "I18N-P1", CaseHintsNameTheRealButtons)

; ------------------------------------------------------------------------------
; 글자 폭: 고정 너비 컨트롤에 en · pl 글자가 들어가는가
;   숨긴 Gui 에 같은 글꼴로 Text 를 놓고 폭을 잰다 (Text 는 글자 폭에 맞춰 자란다).
;   버튼은 글자 양옆에 여백이 필요하다 - 20px 를 더한다.
; ------------------------------------------------------------------------------

; 글자 하나의 폭(px). font 는 SetFont 옵션 ("s9", "s9 bold", "s8").
MeasureTextWidth(text, font := "s9") {
    g := Gui("-Caption")
    g.SetFont(font, "Segoe UI")
    ctl := g.Add("Text", "x0 y0", text)
    px := 0, py := 0, pw := 0, ph := 0
    ctl.GetPos(&px, &py, &pw, &ph)
    g.Destroy()
    return pw
}

CaseWidthMeasureWorks() {
    narrow := MeasureTextWidth("OK")
    wide := MeasureTextWidth("Przywróć wcześniejszy układ menu, grupy odbiorców i treści e-maili")
    T.True(narrow > 5 && narrow < 40, "짧은 글 폭이 이상합니다: " . narrow)
    T.True(wide > narrow * 10, "긴 글이 짧은 글보다 충분히 넓지 않습니다: " . wide . " / " . narrow)
    T.True(MeasureTextWidth("Przywróć", "s9 bold") >= MeasureTextWidth("Przywróć"), "굵은 글이 더 좁습니다")
}
T.Case("글자 폭을 재는 도구가 동작한다", "I18N-P1", CaseWidthMeasureWorks)

CaseFixedWidthButtonsFitEveryLanguage() {
    tooWide := []
    checked := 0
    for code in ["ko", "en", "pl"] {
        mw := OpenLangWindow(code)
        try {
            for hwnd, ctl in mw._gui {
                if (ctl.Type != "Button")
                    continue
                px := 0, py := 0, pw := 0, ph := 0
                ctl.GetPos(&px, &py, &pw, &ph)
                need := MeasureTextWidth(ctl.Text) + 20
                checked += 1
                if (need > pw)
                    tooWide.Push(code . ": [" . ctl.Text . "] 글자 " . need . "px > 버튼 " . pw . "px")
            }
            ; [설정 저장] 칸: 바뀐 값이 있을 때는 굵은 글에 ● 가 붙는다 (w150)
            saveNeed := MeasureTextWidth("● " . Lang(code).Tr("settings.btnSaveSettings"), "s9 bold") + 12
            checked += 1
            if (saveNeed > 150)
                tooWide.Push(code . ": [설정 저장] 글자 " . saveNeed . "px > 150px")
        } finally {
            mw.Destroy()
        }
    }
    ; 창을 띄우지 않으면 만들지 않는 대화 상자 단추 (폭은 소스의 값이다)
    for pair in [["settings.btnSave", 100], ["settings.btnCancel", 90], ["settings.askYes", 130]
        , ["settings.askNo", 100], ["settings.btnOk", 80], ["settings.btnClose", 80]] {
        for code in ["ko", "en", "pl"] {
            need := MeasureTextWidth(Lang(code).Tr(pair[1])) + 20
            checked += 1
            if (need > pair[2])
                tooWide.Push(code . ": [" . Lang(code).Tr(pair[1]) . "] 글자 " . need . "px > 단추 " . pair[2] . "px")
        }
    }
    T.True(checked > 40, "잰 컨트롤이 너무 적습니다: " . checked)
    T.Equal(tooWide.Length, 0, "★ 글자가 버튼보다 넓습니다:`n" . T.Join(tooWide, "`n"))
}
T.Case("★ 고정 너비 버튼에 ko · en · pl 글자가 들어간다 (폭을 잰다)", "I18N-P1", CaseFixedWidthButtonsFitEveryLanguage)

; 한 줄짜리 고정 폭 칸: 머리글 · 단계 이름 · 메모 · 안내 한 줄
CaseFixedWidthLabelsFitEveryLanguage() {
    tooWide := []
    stepW := SettingsWindow.ColAction - (SettingsWindow.ColStep + SettingsWindow.Indent) - 28
    ka := SettingsWindow.ColAction + SettingsWindow.Indent
    kw := SettingsWindow.ColRule - ka - 12
    realPath := "C:\Users\someone\AppData\Local\Outlook Template\UserSetting\bodies\approval_body.html"
    for code in ["ko", "en", "pl"] {
        tr := Lang(code)
        ; [글 키, 폭, 글꼴, 여백, {1} 로 넣을 글]. 글꼴은 실제 컨트롤과 같게 적는다
        ;   (SetFont: 안내 · 메모 s8, 단계 이름 · 확인란 · 라벨 s9, 머리글 · 구역 제목 s9 bold)
        checks := [["settings.step1", stepW, "s9", 4, ""], ["settings.step2", stepW, "s9", 4, ""]
            , ["settings.step3", stepW, "s9", 4, ""], ["settings.step4", stepW, "s9", 4, ""]
            , ["settings.step5", stepW, "s9", 4, ""], ["settings.step6", stepW, "s9", 4, ""]
            , ["settings.step7", stepW, "s9", 4, ""]
            , ["settings.step1Note", kw - 160, "s8", 4, ""], ["settings.step5Note", kw - 94, "s8", 4, ""]
            , ["settings.stepPasteEnter", kw, "s9", 4, ""], ["settings.step6Note", kw, "s9", 4, ""]
            , ["settings.restoreClipCheck", kw, "s9", 24, ""]
            , ["settings.menuIntro", 900, "s8", 4, ""]
            , ["settings.saveHint", 910, "s8", 4, tr.Tr("settings.btnSaveSettings")]
            , ["settings.levelPicker", 115, "s9", 4, ""]
            , ["settings.hdrStep", SettingsWindow.ColAction - 25, "s9 bold", 8, ""]
            , ["settings.hdrKeyValue", SettingsWindow.ColRule - SettingsWindow.ColAction, "s9 bold", 8, ""]
            , ["settings.hdrWait", 935 - SettingsWindow.ColRule, "s9 bold", 8, ""]
            , ["settings.grpMembers", 590, "s9 bold", 4, ""], ["settings.backupTitle", 630, "s9 bold", 4, ""]
            , ["settings.sectionForward", 630, "s9 bold", 4, ""]
            , ["settings.editNewFile", 800, "s9", 4, realPath]
            , ["settings.fieldTimingPreset", 170, "s9", 4, ""]]
        for key in ["ForwardOpenMs", "ToPasteMs", "ToCommitMs", "CcTabMs", "CcPasteMs", "CcCommitMs"
            , "BodyTabMs", "BodyReadyMs", "BodyPasteMs", "ClipboardRestoreMs"]
            checks.Push(["settings.field" . key, 190, "s9", 4, ""])
        for c in checks {
            need := MeasureTextWidth(tr.Tr(c[1], c[5]), c[3]) + c[4]
            if (need > c[2])
                tooWide.Push(code . ": " . c[1] . " " . need . "px > " . c[2] . "px")
        }
        ; 두 줄까지 허용하는 안내: 높이가 자리 안에 들어가는가 (자리 = 다음 컨트롤까지)
        ;   프리셋 안내 w520 y88 -> 머리줄 y118 (30px), 메뉴 · 그룹 · 본문 탭 하단 안내는 아래에 컨트롤이 없다
        for c in [["settings.presetHint", 520, 30, ""]] {
            hh := MeasureTextHeight(tr.Tr(c[1]), "s8", c[2])
            if (hh > c[3])
                tooWide.Push(code . ": " . c[1] . " 높이 " . hh . "px > " . c[3] . "px")
        }
        ; 질문 창(복원 고르기)의 안내문: 전체 폭 580 에서 5줄 이하
        ph := MeasureTextHeight(tr.Tr("settings.restorePick"), "s9", 580)
        if (ph > 5 * 20)
            tooWide.Push(code . ": settings.restorePick 높이 " . ph . "px 가 너무 큽니다")

        ; ListView 머리글: 진짜 컨트롤의 열 폭(LVM_GETCOLUMNWIDTH)을 읽어 가장 좁은 열까지 본다.
        ;   (메뉴 목록의 2번째 이후 열은 AutoHdr 라 머리글에 맞게 자란다)
        mw := OpenLangWindow(code)
        try {
            for pair in [[mw._lvGroup, "group", 3], [mw._lvMember, "member", 4], [mw._lvBody, "body", 6], [mw._lvMenu, "menu", 1]] {
                lvc := pair[1]
                loop pair[3] {
                    hdr := lvc.GetText(0, A_Index)
                    colW := SendMessage(0x101D, A_Index - 1, 0, lvc.Hwnd)
                    if (MeasureTextWidth(hdr) + 16 > colW)
                        tooWide.Push(code . ": " . pair[2] . " 목록 머리글 [" . hdr . "] " . (MeasureTextWidth(hdr) + 16) . "px > 열 " . colW . "px")
                }
            }
            ; 본문 목록 '파일' 칸 (4번째 열)의 글: 없음 · 비어 있음 · 크기
            colW := SendMessage(0x101D, 3, 0, mw._lvBody.Hwnd)
            for kind in [[false, 0, false], [true, 0, false], [true, 3277, false]] {
                txt := SettingsWindow.FileStateText(kind[1], kind[2], kind[3], tr)
                if (MeasureTextWidth(txt) + 16 > colW)
                    tooWide.Push(code . ": 파일 칸 [" . txt . "] > 열 " . colW . "px")
            }
        } finally {
            mw.Destroy()
        }
    }
    T.Equal(tooWide.Length, 0, "★ 글자가 칸보다 넓습니다:`n" . T.Join(tooWide, "`n"))
}
T.Case("★ 고정 폭 머리글 · 단계 이름 · 한 줄 안내에 ko · en · pl 글자가 들어간다", "I18N-P1", CaseFixedWidthLabelsFitEveryLanguage)

; 글 높이(px): 폭에 맞춰 줄바꿈된 높이 (Text 는 h 를 안 주면 자란다)
MeasureTextHeight(text, font, width) {
    g := Gui("-Caption")
    g.SetFont(font, "Segoe UI")
    ctl := g.Add("Text", "x0 y0 w" . width, text)
    px := 0, py := 0, pw := 0, ph := 0
    ctl.GetPos(&px, &py, &pw, &ph)
    g.Destroy()
    return ph
}

; 글자 표 · 화면에 한글이 없다 (사용자 자료 제외): 동작 이름 · 칸 이름
CaseActionAndFieldNamesTranslated() {
    pl := Lang("pl"), en := Lang("en")
    T.Equal(ActionRegistry.DisplayName("forward", pl), "Przekaż")
    T.Equal(ActionRegistry.DisplayName("", en), "Forward")
    T.Equal(ActionRegistry.DisplayName("OpenUrl", pl), "Otwórz URL")
    T.Equal(ActionRegistry.DisplayName("pastesnippet", en), "Insert snippet")
    T.Equal(ActionRegistry.DisplayName("runcommand", pl), "Uruchom polecenie")
    T.Equal(ActionRegistry.DisplayName("forward"), "전달", "언어를 안 주면 한국어입니다")
    T.Equal(ActionRegistry.DisplayName("forward", Lang("ko")), "전달")
    T.Equal(ActionRegistry.DisplayName("무언가새로운것", pl), "무언가새로운것", "모르는 동작은 이름 그대로")

    ; 메뉴 표의 동작 칸
    ps := Fx.StandardParts()
    ps.Menus.Push(Fx.Act("1", "Tools", "Insert Template", "pastesnippet", "", "BODY1"))
    rows := SettingsWindow.BuildMenuTable(EditSession(ps.Levels, ps.Menus, ps.Groups, ps.Bodies), "1", pl)
    tool := FindRow(rows, "Tools", "Insert Template")
    T.Equal(tool.Action, "Wstaw fragment")

    ; [일반] 탭: 칸 이름 · 단계 대기 이름이 글자 표에서 온다
    for code in ["en", "pl"] {
        mw := OpenLangWindow(code)
        try {
            allText := ""
            for hwnd, ctl in mw._gui {
                if (ctl.Type = "Text")
                    allText .= ctl.Text . "|"
            }
            T.False(HangulIn(allText), "★ " . code . " 창의 Text 컨트롤에 한글이 남았습니다: " . allText)
            T.Contains(allText, Lang(code).Tr("settings.fieldTimingPreset"))
            T.Contains(allText, Lang(code).Tr("settings.fieldBodyReadyMs"))
        } finally {
            mw.Destroy()
        }
    }
    ko := OpenLangWindow("ko")
    try {
        allText := ""
        for hwnd, ctl in ko._gui {
            if (ctl.Type = "Text")
                allText .= ctl.Text . "|"
        }
        ; ko 는 스키마의 글자와 같다
        for key in ["ForwardOpenMs", "ToPasteMs", "ToCommitMs", "CcTabMs", "BodyReadyMs", "ClipboardRestoreMs"]
            T.Contains(allText, SettingsStore.Describe(key).short, "★ ko 칸 이름이 스키마와 다릅니다: " . key)
        T.Contains(allText, SettingsStore.Describe("TimingPreset").label)
    } finally {
        ko.Destroy()
    }
}
T.Case("★ 동작 이름 · [일반] 탭 칸 이름이 화면 언어로 나온다 (한글이 남지 않는다)", "I18N-P1", CaseActionAndFieldNamesTranslated)

; 예/아니요 질문은 MsgBox(Windows 언어 단추)가 아니라 번역한 단추의 창이다
CaseYesNoUsesTranslatedButtons() {
    code := MgrCode()
    T.False(RegExMatch(code, '"YesNo') > 0, "★ Windows 언어 단추의 MsgBox YesNo 가 남아 있습니다")
    T.Contains(FuncBody(code, "_Ask(text, title"), "_AskButtons(")
    T.Contains(FuncBody(code, "_Ask(text, title"), "this._confirm.Call(", "시험이 답을 끼워 넣는 자리가 없어졌습니다")
    T.Contains(FuncBody(code, "_AskChoice("), "this._pick.Call(", "시험이 목록 고르기에 답을 끼워 넣는 자리가 없어졌습니다")
    ; 목록 고르기 창(AskDialog.Pick): 안내문은 드롭다운 위에 전체 폭(w = 창 폭 - 40)으로 놓는다 - 80px 라벨에 넣으면 긴 글이 잘렸다
    pickSrc := FileRead(A_ScriptDir . "\..\src\ui\AskDialog.ahk", "UTF-8")
    pickBody := SubStr(pickSrc, InStr(pickSrc, "static Pick("))
    T.True(InStr(pickBody, '"x20 y" . y . " w" . (width - 40), prompt)') > 0, "★ 안내문을 전체 폭 Text 로 놓지 않습니다")
    T.True(InStr(pickBody, '"Text", "x20 y" . y . " w" . (width - 40), prompt') < InStr(pickBody, "DropDownList"), "안내문이 드롭다운 위에 있지 않습니다")
    for c in ["ko", "en", "pl"] {
        yes := Lang(c).Tr("settings.btnYes"), no := Lang(c).Tr("settings.btnNo")
        T.True(yes != no && yes != "" && no != "")
    }
    ; 질문 안내문에 적은 단추 이름 = 창의 단추 글자 (영어 · 폴란드어)
    T.Contains(Lang("pl").Tr("settings.snapFailed", "x"), "[" . Lang("pl").Tr("settings.btnYes") . "]")
    T.Contains(Lang("pl").Tr("settings.snapFailed", "x"), "[" . Lang("pl").Tr("settings.btnNo") . "]")
    T.Contains(Lang("en").Tr("settings.legacyAsk", "a", "b"), "[" . Lang("en").Tr("settings.btnYes") . "]")
    T.Contains(Lang("ko").Tr("settings.legacyAsk", "a", "b"), "[" . Lang("ko").Tr("settings.btnYes") . "]")
    ; 질문 단추는 100px 안
    for c in ["ko", "en", "pl"] {
        for key in ["settings.btnYes", "settings.btnNo", "settings.btnCancel"]
            T.True(MeasureTextWidth(Lang(c).Tr(key)) + 20 <= 100, c . ": " . key . " 이 질문 단추에 안 들어갑니다")
    }
}
T.Case("★ 예/아니요 질문은 번역한 단추의 창이다", "I18N-P1", CaseYesNoUsesTranslatedButtons)

; ==============================================================================
; 진짜 질문 창 (MGR-53): Esc · X · Enter 가 정해진 답을 돌려주는가
;
; 다른 시험은 Confirm · Choose · Pick 을 주입해 창 없이 답한다 - 그러면 진짜 창의 [아니오] 기본 · Esc · X
; 처리가 시험되지 않는다. 여기서는 진짜 창을 띄우고 SetTimer 가 그 창에 키를 보내거나 닫는다
; (WinWaitClose 로 기다리는 동안 타이머가 돈다). 알림은 이 시험들이 부르지 않으므로 기다릴 것이 없다.
; ==============================================================================

; 제목이 title 인 창이 뜨면 how 대로 닫는다: "esc" · "enter" · "x" (WinClose). 안전장치: 10초 뒤에는 무조건 닫는다.
ScheduleDialogAction(title, how) {
    state := { Done: false, Tries: 0 }
    act := () => DialogAction(title, how, state)
    SetTimer(act, 100)
    ; 안전장치 (창이 안 뜨거나 키가 안 먹어도 시험이 멈춰 서지 않게)
    SetTimer(() => (SetTimer(act, 0), state.Done := true, DialogForceClose(title)), -10000)
}
DialogAction(title, how, state) {
    if state.Done
        return
    hwnd := WinExist(title)
    if !hwnd
        return
    state.Done := true
    SetTimer(, 0)
    if (how = "x") {
        WinClose("ahk_id " . hwnd)
        return
    }
    ; ★ Send 는 창이 앞에 있을 때만 쓴다. 사람이 다른 창을 쓰고 있거나 화면이 잠겨 있으면 앞으로 가져오지 못하는데,
    ;   그때 보내면 그 사람이 쓰던 창에 Esc · Enter 가 들어가고 이 창은 끝없이 기다린다. 그때는 이 창에 직접 전한다.
    key := (how = "esc") ? "{Esc}" : "{Enter}"
    try WinActivate("ahk_id " . hwnd)
    try WinWaitActive("ahk_id " . hwnd, , 1)
    if WinActive("ahk_id " . hwnd)
        Send(key)
    else
        ControlSend(key, , "ahk_id " . hwnd)
}
DialogForceClose(title) {
    hwnd := WinExist(title)
    if hwnd
        try WinClose("ahk_id " . hwnd)
}

CaseRealDialogsAnswerNoOnEscAndX() {
    owner := Gui(, "QZ-OWNER")
    owner.Show("w300 h200 NoActivate")
    ko := Lang("ko")
    try {
        for how in ["esc", "x"] {
            ; 예/아니요 (AskDialog.Show 를 지난다): Esc · X 는 [아니요]
            ScheduleDialogAction("QZ-YN-" . how, how)
            T.False(AskDialog.YesNo(ko, "묻는 글", "QZ-YN-" . how, false, owner.Hwnd), "★ YesNo: " . how . " 가 [예] 입니다")
            ; Enter 는 기본 단추: defaultNo 면 [아니요], 아니면 [예]
        }
        ScheduleDialogAction("QZ-YN-enter-no", "enter")
        T.False(AskDialog.YesNo(ko, "묻는 글", "QZ-YN-enter-no", true, owner.Hwnd), "★ YesNo(defaultNo): Enter 가 [예] 입니다")
        ScheduleDialogAction("QZ-YN-enter-yes", "enter")
        T.True(AskDialog.YesNo(ko, "묻는 글", "QZ-YN-enter-yes", false, owner.Hwnd), "YesNo: Enter 가 기본 [예] 를 누르지 않았습니다")

        for how in ["esc", "x", "enter"] {
            ; 긴 확인 창: 처음 초점 · Enter · Esc · X 가 모두 [아니오]
            ScheduleDialogAction("QZ-LC-" . how, how)
            T.False(AskDialog.LongConfirm(owner, "QZ-LC-" . how, "긴 글`n둘째 줄", ko.Tr("settings.askYes"), ko.Tr("settings.askNo"))
                , "★ LongConfirm: " . how . " 가 [예] 입니다")
            T.False(WinGetStyle("ahk_id " . owner.Hwnd) & 0x08000000, "★ LongConfirm: 닫은 뒤 주인 창이 잠긴 채입니다 (" . how . ")")
        }

        for how in ["esc", "x"] {
            ; 목록 고르기: Esc · X 는 취소 = 0
            ScheduleDialogAction("QZ-PK-" . how, how)
            T.Equal(AskDialog.Pick(owner, "QZ-PK-" . how, "안내", ["가", "나", "다"], 2, ko.Tr("settings.btnOk"), ko.Tr("settings.btnCancel"))
                , 0, "★ Pick: " . how . " 가 선택으로 처리됩니다")
            T.False(WinGetStyle("ahk_id " . owner.Hwnd) & 0x08000000, "★ Pick: 닫은 뒤 주인 창이 잠긴 채입니다 (" . how . ")")
        }
        ; Enter 는 [확인] (기본 단추) = 미리 고른 번호
        ScheduleDialogAction("QZ-PK-enter", "enter")
        T.Equal(AskDialog.Pick(owner, "QZ-PK-enter", "안내", ["가", "나", "다"], 2, ko.Tr("settings.btnOk"), ko.Tr("settings.btnCancel"))
            , 2, "Pick: Enter 가 미리 고른 항목을 확인하지 않았습니다")
    } finally {
        owner.Destroy()
    }
}
T.Case("★★ 진짜 질문 창: Esc · X 는 [아니오]/취소, Enter 는 기본 단추 (YesNo · LongConfirm · Pick)", "MGR-53", CaseRealDialogsAnswerNoOnEscAndX)

; ★ 아주 긴 글(수신자 변경 18만 자)도 창이 열리고 끝까지 들어 있다. 만들 때 글을 넘기면 6만 자쯤에서 칸이 안 만들어진다.
ReadEditThenClose(title, got) {
    state := { Done: false }
    look := () => ReadEditOnce(title, got, state)
    SetTimer(look, 100)
    SetTimer(() => (state.Done ? 0 : (SetTimer(look, 0), state.Done := true, DialogForceClose(title))), -10000)
}
ReadEditOnce(title, got, state) {
    if state.Done
        return
    hwnd := WinExist(title)
    if !hwnd
        return
    state.Done := true
    SetTimer(, 0)
    try got.Text := StrReplace(ControlGetText("Edit1", "ahk_id " . hwnd), "`r`n", "`n")
    WinClose("ahk_id " . hwnd)
}
CaseVeryLongTextOpens() {
    owner := Gui(, "QZ-OWNER2")
    owner.Show("w300 h200 NoActivate")
    ko := Lang("ko")
    body := ""
    loop 4000
        body .= "    · 1번 누름 · 메뉴 " . A_Index . " > person" . A_Index . "@corp.example`n"
    body .= "마지막 줄"
    T.True(StrLen(body) > 180000, "시험 글이 짧습니다: " . StrLen(body))
    try {
        got := { Text: "" }
        ReadEditThenClose("QZ-LONG-C", got)
        T.False(AskDialog.LongConfirm(owner, "QZ-LONG-C", body, ko.Tr("settings.askYes"), ko.Tr("settings.askNo")))
        T.True(got.Text == body, "★ 확인 창의 글이 잘렸습니다: " . StrLen(got.Text) . " / " . StrLen(body))
        got := { Text: "" }
        ReadEditThenClose("QZ-LONG-R", got)
        AskDialog.ReadOnly(owner, "QZ-LONG-R", body, ko.Tr("settings.btnClose"))
        T.True(got.Text == body, "★ 읽기 창의 글이 잘렸습니다: " . StrLen(got.Text))
        got := { Text: "" }
        ReadEditThenClose("QZ-LONG-Q", got)
        T.False(AskDialog.YesNo(ko, body, "QZ-LONG-Q", true, owner.Hwnd))
        T.True(got.Text == body, "★ 질문 창의 글이 잘렸습니다: " . StrLen(got.Text))
    } finally {
        owner.Destroy()
    }
}
T.Case("★★ 아주 긴 글(18만 자)도 확인 · 읽기 · 질문 창이 열리고 끝까지 들어 있다", "MGR-53", CaseVeryLongTextOpens)

; 창이 뜨면 단추(Button) 컨트롤의 글자와 크기를 기록하고 닫는다.
InspectButtons(title, found) {
    state := { Done: false }
    act := () => InspectButtonsOnce(title, found, state)
    SetTimer(act, 100)
    SetTimer(() => (state.Done ? 0 : (SetTimer(act, 0), state.Done := true, DialogForceClose(title))), -10000)
}
InspectButtonsOnce(title, found, state) {
    if state.Done
        return
    hwnd := WinExist(title)
    if !hwnd
        return
    state.Done := true
    SetTimer(, 0)
    cw := 0, ch := 0
    rc := Buffer(16, 0)
    DllCall("GetClientRect", "ptr", hwnd, "ptr", rc)
    cw := NumGet(rc, 8, "int")
    found.ClientW := cw
    for ctl in WinGetControls("ahk_id " . hwnd) {
        if !InStr(ctl, "Button")
            continue
        x := 0, y := 0, w := 0, h := 0
        ControlGetPos(&x, &y, &w, &h, ctl, "ahk_id " . hwnd)
        found.Buttons.Push({ Text: ControlGetText(ctl, "ahk_id " . hwnd), X: x, W: w })
    }
    WinClose("ahk_id " . hwnd)
}

CaseDialogButtonsFitTheirLabels() {
    owner := Gui(, "QZ-OWNER2")
    owner.Show("w300 h200 NoActivate")
    try {
        for code in ["ko", "en", "pl"] {
            tr := Lang(code)
            ; AskDialog.Show: 속도 설정 질문 · 예/아니요 · 닫기 확인(예/아니요/취소)
            for set in [[tr.Tr("root.btnTimingSettings"), tr.Tr("settings.btnClose")]
                , AskDialog.YesNoLabels(tr), [tr.Tr("settings.btnYes"), tr.Tr("settings.btnNo"), tr.Tr("settings.btnCancel")]] {
                title := "QZ-BTN-" . code . "-" . set.Length . "-" . StrLen(set[1])
                found := { Buttons: [], ClientW: 0 }
                InspectButtons(title, found)
                AskDialog.Show("본문", title, set, 1, set.Length, owner.Hwnd)
                T.Equal(found.Buttons.Length, set.Length, code . ": 단추 수 " . title)
                for b in found.Buttons {
                    need := MeasureTextWidth(b.Text) + 12
                    T.True(b.W >= need, "★ " . code . " [" . b.Text . "] 단추(" . b.W . "px)에 글자(" . need . "px)가 안 들어갑니다")
                    T.True(b.X >= 0 && b.X + b.W <= found.ClientW, code . " [" . b.Text . "] 단추가 창 밖입니다")
                }
            }
            ; 긴 확인 창 · 목록 고르기
            found := { Buttons: [], ClientW: 0 }
            InspectButtons("QZ-LCB-" . code, found)
            AskDialog.LongConfirm(owner, "QZ-LCB-" . code, "x", tr.Tr("settings.askYes"), tr.Tr("settings.askNo"))
            for b in found.Buttons
                T.True(b.W >= MeasureTextWidth(b.Text) + 12, "★ " . code . " 긴 확인 [" . b.Text . "] 단추가 좁습니다")
            found := { Buttons: [], ClientW: 0 }
            InspectButtons("QZ-PKB-" . code, found)
            AskDialog.Pick(owner, "QZ-PKB-" . code, "안내", ["a", "b"], 1, tr.Tr("settings.btnOk"), tr.Tr("settings.btnCancel"))
            for b in found.Buttons
                T.True(b.W >= MeasureTextWidth(b.Text) + 12 && b.X + b.W <= found.ClientW, "★ " . code . " 고르기 [" . b.Text . "] 단추가 좁습니다")
            found := { Buttons: [], ClientW: 0 }
            InspectButtons("QZ-ROB-" . code, found)
            AskDialog.ReadOnly(owner, "QZ-ROB-" . code, "x", tr.Tr("settings.btnClose"))
            for b in found.Buttons
                T.True(b.W >= MeasureTextWidth(b.Text) + 12, "★ " . code . " 읽기 전용 [" . b.Text . "] 단추가 좁습니다")
        }
    } finally {
        owner.Destroy()
    }
}
T.Case("★ 질문 창 단추가 ko · en · pl 글자에 맞는다 (속도 설정 · 예/아니요 · 긴 확인 · 고르기 · 읽기 전용)", "MGR-53", CaseDialogButtonsFitTheirLabels)

CloseOpenWindows()
; 주소가 필요한 그룹이 있으면 그 메뉴는 전달되지 않는다 - 상태 줄이 "동작은 합니다" 라고 하면 거짓이다
CaseStatusLineTellsPendingGroups() {
    p := Fx.StandardParts()
    p.Menus.Push(Fx.Item("1", "Request A", "Item Pending", "EmailTo1", "NoAddrGroup"))
    ses := EditSession(p.Levels, p.Menus, p.Groups, p.Bodies)
    ko := Lang("ko")
    res := ses.Validate(ko)
    T.Equal(res.Errors.Length, 0, res.Report())
    T.Equal(res.PendingGroups, 1)
    line := SettingsWindow.StatusLine(res, 0)
    T.Contains(line, "전달되지 않습니다", "★ 막힌 메뉴가 있다고 말하지 않습니다: " . line)
    T.False(InStr(line, "동작은 합니다"), "★ 전달이 막힌 메뉴가 있는데 동작한다고 합니다: " . line)
    T.Contains(SettingsWindow.StatusLine(res, 0, Lang("en")), "will not forward")
    p2 := Fx.StandardParts()
    T.Equal(EditSession(p2.Levels, p2.Menus, p2.Groups, p2.Bodies).Validate(ko).PendingGroups, 0)
}
T.Case("★ 주소가 필요한 그룹이 있으면 상태 줄이 전달되지 않는 메뉴가 있다고 말한다", "MGR-02", CaseStatusLineTellsPendingGroups)

; 설정 화면만 켰으면(--manager) 돌고 있는 전달 기능이 없다 - "바로 적용됩니다" 라고 하지 않는다
CasePublishedMessageMatchesWhatRuns() {
    for withEngine in [true, false] {
        dir := NewDataDir()
        notes := []
        extra := { Repo: Repository(dir) }
        extra.Repo.Load()
        if withEngine
            extra.OnApplied := () => 0
        mw := OpenWindowRaw(dir, notes, (text, title) => true, extra)
        ImportLateGroup(mw)
        last := notes.Length ? notes[notes.Length] : ""
        T.Equal(InStr(last, "바로 적용됩니다") > 0, withEngine, "★ 실제와 다르게 말합니다: " . last)
        T.Equal(InStr(last, "앱을 켜면") > 0, !withEngine, last)
    }
}
T.Case("★ 완료 알림은 전달 기능이 돌고 있을 때만 바로 적용된다고 말한다", "MGR-50", CasePublishedMessageMatchesWhatRuns)

; 창을 닫으면 OnClosed 를 한 번 부른다. 저장하지 않은 값 때문에 닫지 않았으면 부르지 않는다.
CaseOnClosedIsCalledOnlyWhenClosed() {
    dir := NewDataDir()
    calls := []
    st := SettingsStore(dir . "\settings.ini")
    st.Load()
    mw := OpenWindowRaw(dir, [], (text, title) => true, { Settings: st })
    mw._onClosed := () => calls.Push(1)
    mw._setCtrls["CcToBodyTabs"].Value := "6"
    mw._UpdateSaveButton()
    mw.DefineProp("_AskButtons", { Call: (p*) => 3 })
    mw._OnClose()
    T.Equal(calls.Length, 0, "★ [취소] 했는데 닫혔다고 알렸습니다 - 앱이 꺼집니다")
    T.True(mw.IsOpen)
    mw.DefineProp("_AskButtons", { Call: (p*) => 2 })
    mw._OnClose()
    T.Equal(calls.Length, 1, "★ 창이 닫힌 것을 알리지 않습니다")
    T.False(mw.IsOpen)
}
T.Case("★ 창이 정말 닫혔을 때만 닫혔다고 알린다", "MGR-50", CaseOnClosedIsCalledOnlyWhenClosed)

; ★ 적용하는 사이 창이 닫혀도 전달 기능은 새 설정으로 바뀐다 (14라운드: 파일은 새 설정, 메일은 옛 사람)
CaseClosingWhilePublishingStillReachesTheEngine() {
    for how in ["close", "destroy"] {
        dir := NewDataDir()
        repo := Repository(dir)
        repo.Load()
        seen := { Applied: 0, OpenAtApply: "", Closed: 0 }
        mw := OpenWindowRaw(dir, [], (text, title) => true, { Repo: repo, OnApplied: () => (seen.Applied += 1) })
        mw._onClosed := () => (seen.Closed += 1)
        real := SettingsPublisher({ Lang: Lang("ko") })
        box := { Win: mw, Real: real, How: how, Seen: seen }
        mw._publisher := { Publish: PublishThenClose.Bind(box) }
        ImportLateGroup(mw)
        T.Equal(seen.Applied, 1, "★ 전달 기능에 알리지 않았습니다: " . how)
        T.False(mw.IsOpen, "닫으려 한 창이 남았습니다: " . how)
        if (how = "close") {
            T.True(seen.OpenAtApply, "★ 기록하는 도중에 창을 없앴습니다 - 설정 화면만 켠 앱은 기록하다 꺼집니다")
            T.Equal(seen.Closed, 1, "★ 일이 끝난 뒤 닫혔다고 알리지 않습니다")
        }
    }
}
PublishThenClose(box, this_, args*) {
    res := box.Real.Publish(args*)
    if (box.How = "close")
        box.Win._OnClose()
    else
        box.Win.Destroy()
    box.Seen.OpenAtApply := box.Win.IsOpen
    return res
}
T.Case("★ 적용하는 사이 창을 닫아도 전달 기능이 바뀐다", "MGR-51", CaseClosingWhilePublishingStillReachesTheEngine)

; 엑셀을 읽는 사이 닫으려 했으면 묻지 않고 그만두고 닫는다
CaseClosingWhileReadingCancelsTheImport() {
    dir := NewDataDir()
    asked := []
    mw := OpenWindowRaw(dir, [], (text, title) => (asked.Push(text), true))
    before := TablesText(dir)
    cand := mw._repo.Parts()
    cand.Groups.Push(Fx.Rcpt("Late_1", "late@corp.internal", "늦게"))
    cand.Warnings := []
    fake := FakeWorkbook(cand)
    mw._workbook := { base: fake, ReadCandidate: ReadThenClose.Bind(fake, mw) }
    mw._ImportFromExcel()
    T.Equal(asked.Length, 0, "★ 닫으려 했는데 승인을 묻습니다")
    T.False(mw.IsOpen)
    T.Equal(TablesText(dir), before)
}
ReadThenClose(fake, mw, this_, args*) {
    res := fake.ReadCandidate(args*)
    mw._OnClose()
    return res
}
T.Case("엑셀을 읽는 사이 닫으면 그만둔다", "MGR-51", CaseClosingWhileReadingCancelsTheImport)

; ★ 되돌리는 도중에는 본문을 저장할 수 없다 - 되돌리기가 이어지면서 방금 저장한 글을 덮어쓴다
CaseBodyWritesWaitForTheRestore() {
    dir := NewDataDir()
    mw := OpenWindowRaw(dir, [], (text, title) => true)
    ; 두 길 모두 먼저 고른 본문을 묻는다 - 거기까지 갔는지 센다 (진짜 편집 창 · 안내 창은 띄우지 않는다)
    tried := { N: 0 }
    ; (두 길은 고른 줄을 _SelectedBodyIndex 로 한 번 정한다 - 25라운드)
    mw.DefineProp("_SelectedBodyIndex", { Call: (p*) => (tried.N += 1, 0) })
    mw.DefineProp("_NeedSelection", { Call: (p*) => 0 })
    during := { N: -1 }
    real := SettingsPublisher({ Lang: Lang("ko") })
    mw._publisher := { Publish: PublishWhileWritingBody.Bind(real, mw, tried, during) }
    ImportLateGroup(mw)
    T.Equal(during.N, 0, "★ 설정을 기록하는 도중에 본문을 저장하러 갑니다")
    ToolTip()
    tried.N := 0                     ; (표를 새로 그리는 것도 고른 본문을 묻는다 - 그것은 세지 않는다)
    mw._ImportBodyFromClipboard()
    mw._EditBodyHtml()
    T.Equal(tried.N, 2, "끝난 뒤에는 다시 할 수 있어야 합니다")
}
PublishWhileWritingBody(real, mw, tried, during, this_, args*) {
    tried.N := 0                     ; (표를 새로 그리는 것도 고른 줄을 묻는다 - 그것은 세지 않는다)
    mw._ImportBodyFromClipboard()
    mw._EditBodyHtml()
    during.N := tried.N
    return real.Publish(args*)
}
T.Case("★ 되돌리거나 들여놓는 동안 본문을 저장하지 않는다", "MGR-51", CaseBodyWritesWaitForTheRestore)

; ★ 확인 창이 떠 있는 동안 전달 기능의 설정이 바뀌면(트레이 [다시 읽기]) 승인한 글이 틀린 것이 된다 - 적용하지 않는다
CaseApprovalIsCheckedAgainBeforeApplying() {
    for change in [true, false] {
        dir := NewDataDir()
        repo := Repository(dir)
        repo.Load()
        box := { Parts: repo.Parts(), Change: change }
        other := repo.Parts()
        other.Groups.Push(Fx.Rcpt("Meanwhile", "meanwhile@corp.internal"))
        box.Other := other
        notes := []
        mw := OpenWindowRaw(dir, notes, ConfirmWhileReloaded.Bind(box), { Repo: repo })
        mw._running := RunningOf.Bind(box)
        before := TablesText(dir)
        ImportLateGroup(mw)
        T.Equal(TablesText(dir) = before, change, change ? "★ 승인한 글과 다른 것을 적용했습니다" : "바뀐 것이 없는데 적용하지 않았습니다")
        if change
            T.Contains(notes[notes.Length], "확인 창이 떠 있는 동안")
    }
}
ConfirmWhileReloaded(box, text, title, args*) {
    if box.Change
        box.Parts := box.Other
    return true
}
RunningOf(box) => box.Parts
T.Case("★ 승인한 글이 지금도 맞을 때만 적용한다", "MGR-51", CaseApprovalIsCheckedAgainBeforeApplying)

; 되돌리기도 같다: 승인한 뒤 지금 설정이 달라져 있으면 되돌리지 않는다
CaseRestoreApprovalIsCheckedAgain() {
    for change in [true, false] {
        dir := NewDataDir()
        repo := Repository(dir)
        repo.Load()
        other := repo.Parts()
        other.Menus := other.Menus.Clone()
        for i, m in other.Menus {
            if m.IsForward {
                other.Menus[i] := m.Clone()
                other.Menus[i].ToEmails := "meanwhile@corp.internal"
                break
            }
        }
        box := { Parts: repo.Parts(), Change: change, Other: other }
        notes := []
        mw := OpenWindowRaw(dir, notes, ConfirmWhileReloaded.Bind(box), { Repo: repo })
        mw._pick := (title, prompt, items, preselect) => 1
        mw._running := RunningOf.Bind(box)
        full := mw._BodyFullPath(mw._ses.Bodies[mw._ses.BodyIndexById(mw._SelectedBodyId())].FileName)
        T.True(mw._Changes().Snapshots().Live().Ok)
        CsvStore.WriteTextAtomic(full, "<html>고친 뒤</html>")
        mw._RestoreSnapshot()
        T.Equal(InStr(FileRead(full, "UTF-8"), "고친 뒤") > 0, change, change ? "★ 승인한 글과 다른 것을 되돌렸습니다" : "바뀐 것이 없는데 되돌리지 않았습니다")
        if change
            T.Contains(notes[notes.Length], "확인 창이 떠 있는 동안")
    }
}
T.Case("★ 되돌리기도 승인한 글이 지금도 맞을 때만 한다", "MGR-51", CaseRestoreApprovalIsCheckedAgain)

; ★ 트레이 [다시 읽기] 뒤에는 열려 있는 창의 표도 새 설정이다. 일하는 중이면 건드리지 않는다.
CaseReloadRefreshesTheOpenWindow() {
    dir := NewDataDir()
    repo := Repository(dir)
    repo.Load()
    mw := OpenWindowRaw(dir, [], (text, title) => true, { Repo: repo })
    had := mw._ses.Groups.Length
    cand := repo.Parts()
    cand.Groups.Push(Fx.Rcpt("Late_1", "late@corp.internal"))
    repo.WriteParts(cand, dir)
    repo.Reload()
    mw._inWork := true
    mw.ShowReloaded()
    T.Equal(mw._ses.Groups.Length, had, "일하는 중에 표를 바꿨습니다")
    mw._inWork := false
    mw.ShowReloaded()
    T.Equal(mw._ses.Groups.Length, had + 1, "★ 다시 읽었는데 창은 옛 설정입니다")
    mw.Destroy()
    mw.ShowReloaded()                    ; 닫힌 창에는 아무 일도 하지 않는다 (던지지 않는다)
    T.False(mw.IsOpen)
}
T.Case("★ 다시 읽으면 열려 있는 설정 창도 새로 그린다", "MGR-51", CaseReloadRefreshesTheOpenWindow)

; ★ 일하는 동안 다시 읽었으면 그 일이 어떻게 끝나든(여기서는 [아니오] · 오류) 표를 새로 그린다
CaseReloadDuringWorkIsDrawnAfterwards() {
    dir := NewDataDir()
    repo := Repository(dir)
    repo.Load()
    box := { Repo: repo, Dir: dir, Win: 0, Mid: 0 }
    mw := OpenWindowRaw(dir, [], RefuseAfterReload.Bind(box), { Repo: repo })
    box.Win := mw
    had := mw._ses.Groups.Length
    ImportLateGroup(mw)
    T.Equal(box.Mid, had, "일하는 중에 표를 바꿨습니다")
    T.Equal(mw._ses.Groups.Length, had + 1, "★ 취소했더니 창에 옛 설정이 남았습니다 - 옛 본문 파일을 고치게 됩니다")
    try mw._Exclusive(ReloadThenThrow.Bind(box))
    T.Equal(mw._ses.Groups.Length, had + 2, "★ 일이 오류로 끝나면 옛 설정이 남습니다")
}
AddGroupAndReload(box) {
    cand := box.Repo.Parts()
    cand.Groups.Push(Fx.Rcpt("Meanwhile_" . cand.Groups.Length, "meanwhile@corp.internal"))
    box.Repo.WriteParts(cand, box.Dir)
    box.Repo.Reload()
    box.Win.ShowReloaded()
}
RefuseAfterReload(box, text, title, args*) {
    AddGroupAndReload(box)
    box.Mid := box.Win._ses.Groups.Length
    return false
}
ReloadThenThrow(box) {
    AddGroupAndReload(box)
    throw Error("일하다 멈춤")
}
T.Case("★ 일하는 동안 다시 읽은 설정은 일이 끝나면 그린다", "MGR-51", CaseReloadDuringWorkIsDrawnAfterwards)

; ★ 차이를 계산하는 사이 닫으려 했으면 승인을 묻지 않는다 (읽어오기 · 되돌리기)
CaseClosingWhilePlanningAsksNothing() {
    for how in ["import", "restore"] {
        dir := NewDataDir()
        asked := []
        mw := OpenWindowRaw(dir, [], (text, title) => (asked.Push(text), true))
        mw._pick := (title, prompt, items, preselect) => 1
        T.True(mw._Changes().Snapshots().Live().Ok)
        full := mw._BodyFullPath(mw._ses.Bodies[1].FileName)
        CsvStore.WriteTextAtomic(full, "<html>고친 뒤</html>")
        before := TablesText(dir)
        planned := { N: 0 }
        mw.DefineProp("_Changes", { Call: ChangesThatClose.Bind(planned) })
        if (how = "import")
            ImportLateGroup(mw)
        else
            mw._RestoreSnapshot()
        T.Equal(planned.N, 1, "시험 준비: 계획을 한 번 세워야 합니다 (" . how . ")")
        T.Equal(asked.Length, 0, "★ 닫으려 했는데 승인을 묻습니다 (" . how . ")")
        T.False(mw.IsOpen, "닫으려 한 창이 남았습니다 (" . how . ")")
        T.Equal(TablesText(dir), before)
        T.Contains(CsvStore.ReadText(full), "고친 뒤", "★ 승인 없이 되돌렸습니다")
    }
}
ChangesThatClose(planned, mw) {
    real := SettingsWindow.Prototype._Changes.Call(mw)
    return { base: real, PlanImport: PlanThenClose.Bind(real, mw, planned, "PlanImport")
        , PlanRestore: PlanThenClose.Bind(real, mw, planned, "PlanRestore") }
}
PlanThenClose(real, mw, planned, name, this_, args*) {
    res := real.%name%(args*)
    planned.N += 1
    mw._OnClose()
    return res
}
T.Case("★ 차이를 계산하는 사이 닫으려 했으면 승인을 묻지 않는다", "MGR-51", CaseClosingWhilePlanningAsksNothing)

; ★ 전달 기능을 못 켠 채 같은 통합문서를 다시 읽어오면, 그 까닭을 말하고 다시 시작해 본다
CaseSameWorkbookRetriesTheStart() {
    dir := NewDataDir()
    asked := [], applied := { N: 0 }
    mw := OpenWindowRaw(dir, [], (text, title) => (asked.Push(text), true), { OnApplied: () => applied.N += 1 })
    mw._running := () => 0
    cand := mw._repo.Parts()
    cand.Warnings := []
    mw._workbook := FakeWorkbook(cand)
    mw._ImportFromExcel()
    T.Equal(asked.Length, 1, "★ 바꿀 것이 없다고 끝냈습니다")
    T.Contains(asked[1], "다시 시작해", "왜 같은 설정을 다시 적용하는지 말하지 않습니다")
    T.Equal(applied.N, 1, "★ 전달 기능을 다시 시작하지 않았습니다")
}
T.Case("★ 전달 기능이 꺼져 있으면 같은 통합문서로 다시 시작한다", "MGR-51", CaseSameWorkbookRetriesTheStart)

; ★ 빠진 본문이 있는 통합문서: 읽는 사이 닫으면 아무것도 묻지 않고, 본문을 묻는 동안 닫으면 승인을 묻지 않는다
CaseClosingAroundTheMissingBodyQuestion() {
    for how in ["read", "ask"] {
        dir := NewDataDir()
        box := { Win: 0, How: how, Asked: [] }
        notes := []
        mw := OpenWindowRaw(dir, notes, AnswerThenClose.Bind(box))
        box.Win := mw
        before := TablesText(dir)
        cand := mw._repo.Parts()
        cand.Bodies.Push(RowMapper.Hydrate(BodyTemplate, Map("body_id", "BODY9", "body_name", "새 본문"
            , "file_name", "", "description", "", "enabled", "1"), "bodies_current.tsv"))
        cand.Warnings := []
        fake := FakeWorkbook(cand)
        mw._workbook := (how = "read") ? { base: fake, ReadCandidate: ReadThenClose.Bind(fake, mw) } : fake
        mw._ImportFromExcel()
        T.Equal(box.Asked.Length, (how = "read") ? 0 : 1, "★ 닫으려 했는데 또 묻습니다 (" . how . ")")
        T.Equal(notes.Length, 0, "그만둔 일에 안내를 띄웁니다 (" . how . ")")
        T.False(mw.IsOpen, "닫으려 한 창이 남았습니다 (" . how . ")")
        T.Equal(TablesText(dir), before)
    }
}
AnswerThenClose(box, text, title, args*) {
    box.Asked.Push(text)
    box.Win._OnClose()
    return true
}
T.Case("★ 빠진 본문을 묻는 앞뒤로 닫으면 그만둔다", "MGR-51", CaseClosingAroundTheMissingBodyQuestion)

; ★ 화면을 못 그린 것은 적용 실패가 아니다 - 전달 기능은 새 설정을 쓰고, 화면 이야기는 따로 한다
CaseViewFailureIsNotAnApplyFailure() {
    dir := NewDataDir()
    notes := [], applied := { N: 0 }
    mw := OpenWindowRaw(dir, notes, (text, title) => true, { OnApplied: () => applied.N += 1 })
    mw.DefineProp("RefreshTablesAndStatus", { Call: ViewFails })
    ImportLateGroup(mw)
    T.Equal(applied.N, 1, "★ 전달 기능에 알리지 않았습니다")
    said := notes[notes.Length]
    T.Contains(said, "바로 적용됩니다", "★ 적용됐는데 적용하지 못했다고 합니다")
    T.Contains(said, "새로 그리지 못했습니다", "★ 화면이 옛것이라는 말이 없습니다")
    T.Contains(said, "VIEW-FAIL")
}
ViewFails(*) {
    throw Error("VIEW-FAIL")
}
T.Case("★ 화면을 못 그려도 적용은 된 것이다", "MGR-51", CaseViewFailureIsNotAnApplyFailure)

; 전달 기능을 바꾸지 못하면 적용됐다고 하지 않는다
CaseApplyFailureIsTold() {
    dir := NewDataDir()
    notes := []
    mw := OpenWindowRaw(dir, notes, (text, title) => true, { OnApplied: EngineFails })
    ImportLateGroup(mw)
    said := notes[notes.Length]
    T.Contains(said, "ENGINE-FAIL")
    T.False(InStr(said, "바로 적용됩니다") > 0, "★ 전달 기능을 바꾸지 못했는데 적용된다고 합니다")
}
EngineFails(*) {
    throw Error("ENGINE-FAIL")
}
T.Case("★ 전달 기능을 바꾸지 못하면 적용됐다고 하지 않는다", "MGR-51", CaseApplyFailureIsTold)

; ★ 일이 오류로 끝나도 닫으려 한 것은 지키고, 오류는 삼키지 않는다
CaseClosingSurvivesAnError() {
    for close in [true, false] {
        dir := NewDataDir()
        notes := []
        mw := OpenWindowRaw(dir, notes, (text, title) => true)
        thrown := ""
        try mw._Exclusive(CloseThenThrow.Bind(mw, close))
        catch as err
            thrown := err.Message
        T.Equal(mw.IsOpen ? 1 : 0, close ? 0 : 1, close ? "★ 닫으려 한 창이 오류 뒤에 남았습니다" : "닫으려 하지 않았는데 닫혔습니다")
        T.Contains(close ? notes[notes.Length] : thrown, "WORK-FAIL", "★ 오류를 삼켰습니다")
        if !close
            T.False(mw._inWork, "★ 오류 뒤에 창이 잠긴 채입니다")
    }
}
CloseThenThrow(mw, close) {
    if close
        mw._OnClose()
    throw Error("WORK-FAIL")
}
T.Case("★ 일이 오류로 끝나도 닫고, 오류는 말한다", "MGR-51", CaseClosingSurvivesAnError)

; 읽어오기 확인 글: 파일과 전달 기능이 다르면 무엇이 어떻게 되는지 (덮인다 · 이미 있다) 말하고, 같으면 말하지 않는다
CaseImportTextTellsAboutTheFiles() {
    for how in ["same", "hand", "ahead"] {
        dir := NewDataDir()
        asked := [], notes := []
        mw := OpenWindowRaw(dir, notes, (text, title) => (asked.Push(text), false))
        running := mw._repo.Parts()
        mw._running := () => running

        ; 엑셀 후보는 디스크 수정이나 다시 읽기 뒤에도 같다.
        cand := mw._repo.Parts()
        cand.Groups.Push(Fx.Rcpt("Late_1", "late@corp.internal", "늦게"))
        cand.Warnings := []
        mw._workbook := FakeWorkbook(cand)
        if (how = "hand")
            FileAppend("Hand_1`thand@corp.internal`t`t1`n", dir . "\" . RecipientEntry.TableName, "UTF-8-RAW")
        else if (how = "ahead")
            mw._repo.WriteParts(cand, dir)
        if (how != "same") {
            mw._ImportFromExcel()
            T.Equal(asked.Length, 0, "다시 읽기 전에 승인을 물었습니다 (" . how . ")")
            T.Contains(notes[notes.Length], Trim(Lang("ko").Tr("data.changedFile", "")))
            mw._repo.Reload()
        }
        mw._ImportFromExcel()
        T.Equal(asked.Length, 1, how . ": " . (notes.Length ? notes[notes.Length] : ""))
        T.Equal(InStr(asked[1], "서로 다릅니다") > 0, how = "hand", "★ 덮이는 파일 이야기가 틀립니다 (" . how . ")")
        T.Equal(InStr(asked[1], "이미 이 내용이") > 0, how = "ahead", "★ 이미 있는 파일 이야기가 틀립니다 (" . how . ")")
    }
}
T.Case("★ 읽어오기 확인 글이 저장된 파일 이야기를 한다", "MGR-51", CaseImportTextTellsAboutTheFiles)

; ★ 승인을 다시 견주는 것부터 기록이 끝날 때까지만 "적용하는 중" 이다 (트레이 다시 읽기가 이것을 보고 비켜 선다)
CaseApplyingIsMarkedFromTheRecheckToTheEnd() {
    for how in ["import", "restore"] {
        for answer in [true, false] {
            dir := NewDataDir()
            box := { Win: 0, Answer: answer, Log: [] }
            mw := OpenWindowRaw(dir, [], AnswerAndLog.Bind(box))
            box.Win := mw
            mw._pick := (title, prompt, items, preselect) => 1
            T.True(mw._Changes().Snapshots().Live().Ok)
            CsvStore.WriteTextAtomic(mw._BodyFullPath(mw._ses.Bodies[1].FileName), "<html>고친 뒤</html>")
            mw.DefineProp("_Changes", { Call: ChangesThatLog.Bind(box) })
            if (how = "import")
                ImportLateGroup(mw)
            else
                mw._RestoreSnapshot()
            got := ""
            for one in box.Log
                got .= one . " "
            T.Equal(Trim(got), answer ? "plan0 ask0 plan1 apply1" : "plan0 ask0", "★ 적용하는 중 표시가 틀립니다 (" . how . ")")
            T.False(mw.IsApplying, "★ 끝났는데 적용하는 중으로 남았습니다 - 트레이 다시 읽기가 막힙니다")
        }
    }
    ; 오류로 끝나도 풀린다
    try mw._WhileApplying(() => ViewFails())
    T.False(mw.IsApplying, "★ 오류 뒤에 적용하는 중으로 남았습니다")
}
AnswerAndLog(box, text, title, args*) {
    box.Log.Push("ask" . (box.Win.IsApplying ? 1 : 0))
    return box.Answer
}
ChangesThatLog(box, mw) {
    real := SettingsWindow.Prototype._Changes.Call(mw)
    out := { base: real }
    for name, kind in Map("PlanImport", "plan", "PlanRestore", "plan", "ApplyImport", "apply", "Restore", "apply")
        out.DefineProp(name, { Call: LogThenCall.Bind(real, box, name, kind) })
    return out
}
LogThenCall(real, box, name, kind, this_, args*) {
    box.Log.Push(kind . (box.Win.IsApplying ? 1 : 0))
    return real.%name%(args*)
}
T.Case("★ 승인을 다시 견줄 때부터 기록이 끝날 때까지 적용하는 중이다", "MGR-51", CaseApplyingIsMarkedFromTheRecheckToTheEnd)

; ★ 닫으며 저장하는 동안(묻는 창 · "저장했습니다" 안내)에도 다른 일을 시작하거나 또 닫을 수 없다
CaseClosingWithUnsavedSettingsIsExclusive() {
    for pick in [1, 3] {
        dir := NewDataDir()
        repo := Repository(dir)
        repo.Load()
        st := SettingsStore(dir . "\settings.ini")
        st.Load()
        box := { Win: 0, Pick: pick, Started: 0, Asked: 0 }
        closed := { N: 0 }
        mw := SettingsWindow({ Repo: repo, DataDir: dir, Clip: "", Shell: "", Settings: st, OnApplied: ""
            , OnClosed: () => closed.N += 1
            , Notify: (text) => PokeWindow(box), Choose: (args*) => (box.Asked += 1, PokeWindow(box), box.Pick) })
        box.Win := mw
        OpenWindows.Push(mw)
        mw.Show(false)
        mw._setCtrls["CcToBodyTabs"].Value := (st.Get("CcToBodyTabs") = 5) ? "6" : "5"
        mw._UpdateSaveButton()
        T.True(mw.SettingsDirty, "시험 준비: 저장하지 않은 값이 있어야 합니다")
        before := mw._ses                                ; (들고 있어야 주소가 다시 쓰이지 않는다)
        mw._OnClose()
        if mw.IsOpen
            T.NotEqual(ObjPtr(mw._ses), ObjPtr(before), "★ 묻는 동안 다시 읽은 설정을 닫기를 취소한 뒤에 그리지 않았습니다")
        T.Equal(box.Started, 0, "★ 닫는 도중에 다른 일을 시작했습니다 - 그 일을 하다 창이 없어집니다")
        T.Equal(box.Asked, 1, "★ 묻는 동안 X 를 또 누르면 또 묻습니다")
        T.Equal(closed.N, pick = 1 ? 1 : 0, "★ 닫혔다고 알린 횟수가 틀립니다")
        T.Equal(mw.IsOpen ? 1 : 0, pick = 1 ? 0 : 1)
        if mw.IsOpen {
            mw._Exclusive(() => box.Started += 1)
            T.Equal(box.Started, 1, "★ 닫기를 취소한 뒤 창이 잠긴 채입니다")
            T.True(mw.IsOpen, "★ 취소했는데 다음 일이 끝나자 닫혔습니다")
        }
        ToolTip()
    }
}
PokeWindow(box) {
    box.Win._Exclusive(() => box.Started += 1)
    box.Win._OnClose()
    box.Win.ShowReloaded()
}
T.Case("★ 닫으며 저장하는 동안 다른 일을 시작하지 않는다", "MGR-51", CaseClosingWithUnsavedSettingsIsExclusive)

; ★ 묻는 창 · 편집 창이 떠 있는 동안 주인 창을 최소화했다 되살려도(Win+M) 닫힌 것으로 보지 않는다.
;   숨은 사이 닫힌 것으로 보면 되살려 [예] 를 눌러도 아무 일이 없고, 편집 중에 되돌리기가 함께 돌 수 있다.
CaseMinimizedOwnerKeepsTheQuestion() {
    owner := Gui(, "QZ-MIN-OWNER")
    owner.Show("w300 h200 NoActivate")
    ko := Lang("ko")
    try {
        s := MinimizeThenPress(owner, "QZ-MIN-LC", ko.Tr("settings.askYes"))
        got := AskDialog.LongConfirm(owner, "QZ-MIN-LC", "글", ko.Tr("settings.askYes"), ko.Tr("settings.askNo"))
        CheckMinimized(s, owner, "LongConfirm")
        T.True(got, "★ 되살려 [예] 를 눌렀는데 [아니오] 로 끝났습니다")
        s := MinimizeThenPress(owner, "QZ-MIN-PK", ko.Tr("settings.btnOk"))
        got := AskDialog.Pick(owner, "QZ-MIN-PK", "안내", ["가", "나"], 2, ko.Tr("settings.btnOk"), ko.Tr("settings.btnCancel"))
        CheckMinimized(s, owner, "Pick")
        T.Equal(got, 2, "★ 되살려 [확인] 을 눌렀는데 취소로 끝났습니다")
        s := MinimizeThenPress(owner, "QZ-MIN-RO", ko.Tr("settings.btnClose"))
        AskDialog.ReadOnly(owner, "QZ-MIN-RO", "글", ko.Tr("settings.btnClose"))
        CheckMinimized(s, owner, "ReadOnly")
    } finally {
        owner.Destroy()
    }
    ; HTML 편집 창: 열려 있는 동안은 계속 "일하는 중" 이다
    dir := NewDataDir()
    mw := OpenWindowRaw(dir, [], (text, title) => true)
    mw._gui.Show("NoActivate")
    bid := mw._SelectedBodyId()
    T.NotEqual(bid, "", "시험 준비: 고른 본문이 있어야 합니다")
    title := ko.Tr("settings.editWinTitle", bid, mw._ses.Bodies[mw._ses.BodyIndexById(bid)].FileName)
    s := MinimizeThenPress(mw._gui, title, ko.Tr("settings.btnCancel"), () => mw._inWork)
    mw._EditBodyHtml()
    CheckMinimized(s, mw._gui, "HTML 편집")
    T.True(s.Extra, "★ 편집 창이 열려 있는데 다른 일(되돌리기)을 시작할 수 있습니다")
    CloseOpenWindows()
}
T.Case("★ 주인 창을 최소화해도 묻는 창은 답을 기다린다", "MGR-53", CaseMinimizedOwnerKeepsTheQuestion)

MinimizeThenPress(owner, title, button, extra := "") {
    s := { Title: title, Hid: false, Waiting: true, Back: false, Pressed: false, Extra: false }
    SetTimer(MinimizeStep.Bind(s, owner, button, extra, { N: 0, Dlg: 0 }), 100)
    return s
}
MinimizeStep(s, owner, button, extra, at) {
    DetectHiddenWindows(true)
    at.N += 1
    if !at.Dlg {
        at.Dlg := WinExist(s.Title)
        if (at.Dlg)
            WinMinimize("ahk_id " . owner.Hwnd), at.N := 0
        else if (at.N > 50)
            SetTimer(, 0)
        return
    }
    if (at.N = 4) {
        s.Hid := !DllCall("IsWindowVisible", "Ptr", at.Dlg)
        s.Waiting := !s.Back                          ; 벌써 돌아갔으면 닫힌 것으로 본 것이다
        s.Extra := IsObject(extra) ? extra.Call() : false
        WinRestore("ahk_id " . owner.Hwnd)
    } else if (at.N >= 7) {
        SetTimer(, 0)
        if WinExist("ahk_id " . at.Dlg) {
            s.Pressed := true
            try PressButton(at.Dlg, button)
            Sleep 100
            if WinExist("ahk_id " . at.Dlg)
                WinClose("ahk_id " . at.Dlg)
        }
    }
}
CheckMinimized(s, owner, what) {
    s.Back := true
    since := A_TickCount
    while (!s.Pressed && A_TickCount - since < 3000)
        Sleep 50
    T.True(s.Waiting, "★ 최소화했더니 닫힌 것으로 봤습니다 (" . what . ")")
    T.True(s.Hid, "시험 준비: 최소화하면 창이 숨어야 합니다 (" . what . ")")
    T.False(WinGetStyle("ahk_id " . owner.Hwnd) & 0x08000000, "★ 닫은 뒤 주인 창이 잠긴 채입니다 (" . what . ")")
}

; 주인 창을 잠그고 기다리는 창은 모두 WaitModal 을 지난다 (따로 기다리면 위의 처리가 빠진다)
CaseEveryModalUsesTheSameWait() {
    ask := FileRead(A_ScriptDir . "\..\src\ui\AskDialog.ahk", "UTF-8")
    StrReplace(ask, 'WinWaitClose("ahk_id', "", , &n)
    StrReplace(ask, "DetectHiddenWindows(true)", "", , &m)
    T.Equal(n, 2, "기다리는 자리는 Show 와 WaitModal 둘뿐이어야 합니다")
    T.Equal(m, 2, "★ 숨은 창을 보지 않고 기다리는 자리가 있습니다")
    ; 두 자리 모두 띄우다 실패해도 반쯤 만든 창을 치운다 (22라운드, 네온)
    StrReplace(ask, "try g.Destroy()", "", , &d)
    T.True(d >= 2, "★ 띄우다 실패하면 창을 남기는 기다림이 있습니다")
    loop files A_ScriptDir . "\..\src\*.ahk", "R" {
        if (A_LoopFileName != "AskDialog.ahk")
            T.False(InStr(FileRead(A_LoopFileFullPath, "UTF-8"), "WinWaitClose(") > 0, "★ 따로 기다리는 창이 있습니다: " . A_LoopFileName)
    }
}
T.Case("★ 기다리는 창은 모두 같은 함수를 지난다", "MGR-53", CaseEveryModalUsesTheSameWait)

; ★ 편집 창을 열어 둔 사이 다시 읽어 본문의 파일이 바뀌었으면, 처음 파일(이제 다른 본문의 것)에 쓰지 않는다.
CaseSaveBodyStopsWhenTheBodyMoved() {
    for how in ["편집 창", "클립보드"] {
        dir := NewDataDir()
        notes := []
        state := { Mw: 0, Full: "", Other: "" }
        swap := (*) => SwapBodyFiles(dir, state)
        clip := { GetHtmlFragment: (*) => "", GetText: (*) => "새로 가져온 글" }
        mw := OpenWindowRaw(dir, notes, (text, title) => true, { Clip: clip })
        state.Mw := mw
        bid := mw._SelectedBodyId()
        state.Full := mw._BodyFullPath(mw._ses.Bodies[mw._ses.BodyIndexById(bid)].FileName)
        before := CsvStore.ReadText(state.Full)
        if (how = "편집 창") {
            title := Lang("ko").Tr("settings.editWinTitle", bid, mw._ses.Bodies[mw._ses.BodyIndexById(bid)].FileName)
            s := { Open: true }
            SetTimer(EditThenSave.Bind(title, swap, s), 100)
            mw._EditBodyHtml()
            T.True(s.Open, "★ 저장하지 못했는데 편집 창이 닫혀 고친 글이 사라졌습니다")
        } else {
            mw.DefineProp("_AskLongConfirm", { Call: (*) => (swap.Call(), true) })
            mw._ImportBodyFromClipboard()
        }
        T.Equal(CsvStore.ReadText(state.Full), before, "★★ " . how . ": 이제 다른 본문의 파일인데 덮어썼습니다")
        T.Contains(T_Join(notes), "다른 본문을 덮어쓰지 않도록", how . ": 저장하지 않은 까닭을 말하지 않았습니다")
        ; 바뀐 뒤 다시 하면 새 파일에 쓴다
        mw.DefineProp("_AskLongConfirm", { Call: (*) => true })
        T.Equal(mw._SelectedBodyId(), bid, "시험 준비: 같은 본문이 골라져 있어야 합니다")
        mw._ImportBodyFromClipboard()
        T.Contains(CsvStore.ReadText(dir . "\bodies\moved.html"), "새로 가져온 글", how . ": 바뀐 파일에 쓰지 않았습니다")
        CloseOpenWindows()
    }
}
T.Case("★ 편집하는 사이 본문의 파일이 바뀌었으면 처음 파일에 쓰지 않는다", "MGR-27", CaseSaveBodyStopsWhenTheBodyMoved)

; 고른 본문의 파일을 moved.html 로 바꾸고 다시 읽는다 (손으로 고치고 트레이에서 다시 읽은 것과 같다)
SwapBodyFiles(dir, state) {
    path := dir . "\" . AppPaths.NewTables[4]
    SplitPath(state.Full, &name)
    text := CsvStore.ReadText(path)
    changed := StrReplace(text, name, "moved.html")
    T.NotEqual(changed, text, "시험 준비: 본문 표에 그 파일 이름이 있어야 합니다")
    FileDelete(path)
    FileAppend(changed, path, "UTF-8")
    FileAppend("<html>옮긴 글</html>", dir . "\bodies\moved.html", "UTF-8")
    state.Mw._repo.Reload()
    state.Mw.ShowReloaded()
}
; 단추를 누른 것과 같은 알림(WM_COMMAND · BN_CLICKED)을 바로 보낸다. BM_CLICK 은 창이 앞에 있지 않으면 먹지 않을 수 있다.
PressButton(hwnd, label) {
    ; 글자로 찾으면 그 낱말이 든 설명 글이 먼저 걸린다 ("저장하기 전에 ..."). 단추만, 글자가 똑같은 것으로 고른다.
    for name in WinGetControls("ahk_id " . hwnd) {
        if (SubStr(name, 1, 6) != "Button" || ControlGetText(name, "ahk_id " . hwnd) !== label)
            continue
        c := ControlGetHwnd(name, "ahk_id " . hwnd)
        PostMessage(0x111, DllCall("GetDlgCtrlID", "Ptr", c), c, , "ahk_id " . hwnd)
        return
    }
    throw Error("단추가 없습니다: " . label)
}
EditThenSave(title, swap, s) {
    h := WinExist(title)
    if !h
        return
    SetTimer(, 0)
    swap.Call()
    ControlSetText("<html>고친 글</html>", "Edit1", "ahk_id " . h)
    PressButton(h, Lang("ko").Tr("settings.btnSave"))
    Sleep 200
    s.Open := WinExist("ahk_id " . h) != 0
    if s.Open
        WinClose("ahk_id " . h)
}
T_Join(list) {
    out := ""
    for item in list
        out .= item . "`n"
    return out
}

; [기본값으로] 단추도 "한 번에 하나만" 을 지난다 (닫으며 저장하는 동안 누르면 닫기가 취소됐다)
CaseResetButtonIsExclusive() {
    dir := NewDataDir()
    st := SettingsStore(dir . "\settings.ini")
    st.Load()
    asked := { N: 0 }
    mw := OpenWindowRaw(dir, [], (text, title) => (asked.N += 1, false), { Settings: st })
    label := Lang("ko").Tr("settings.btnReset")
    DetectHiddenWindows(true)
    try {
        mw._inWork := true
        PressButton(mw._gui.Hwnd, label)
        Sleep 200
        T.Equal(asked.N, 0, "★ 일하는 동안 [기본값으로] 가 시작됐습니다")
        mw._inWork := false
        PressButton(mw._gui.Hwnd, label)
        Sleep 200
        T.Equal(asked.N, 1, "시험 준비: 단추를 누르면 물어야 합니다")
    } finally {
        ToolTip()
        DetectHiddenWindows(false)
        CloseOpenWindows()
    }
}
T.Case("★ [기본값으로] 도 일하는 동안에는 시작하지 않는다", "MGR-51", CaseResetButtonIsExclusive)

; 창을 띄우다 실패해도 주인 창을 잠근 채 두지 않고, 반쯤 만든 창도 남기지 않는다
CaseFailedModalLeavesNothingBehind() {
    owner := Gui(, "QZ-FAIL-OWNER")
    g := Gui("+Owner" . owner.Hwnd, "QZ-FAIL")
    h := g.Hwnd
    g.DefineProp("Show", { Call: (*) => Integer("띄우지 못함") })     ; 띄우는 자리에서 오류가 난다
    failed := false
    try
        AskDialog.WaitModal(owner, g, "w100 h100")
    catch
        failed := true
    T.True(failed, "시험 준비: 띄우기가 실패해야 합니다")
    T.False(DllCall("IsWindow", "Ptr", h), "★ 띄우다 실패한 창이 남았습니다")
    T.True(DllCall("IsWindowEnabled", "Ptr", owner.Hwnd), "★ 주인 창이 잠긴 채입니다")
    T.False(A_DetectHiddenWindows, "★ 숨은 창을 보는 설정이 바뀐 채입니다")
    owner.Destroy()
}
T.Case("★ 창을 띄우다 실패해도 주인 창을 풀고 창을 남기지 않는다", "MGR-53", CaseFailedModalLeavesNothingBehind)

; 백업을 못 남겨 "그래도 덮어쓸까요" 를 묻는 사이에도 본문의 파일이 바뀔 수 있다 - 답한 뒤 다시 본다
CaseBodyMovedWhileAskingToOverwrite() {
    dir := NewDataDir()
    notes := []
    state := { Mw: 0, Full: "", Swapped: false, Writes: 0 }
    mw := OpenWindowRaw(dir, notes, (text, title) => (SwapBodyFiles(dir, state), state.Swapped := true, true))
    state.Mw := mw
    bid := mw._SelectedBodyId()
    state.Full := mw._BodyFullPath(mw._ses.Bodies[mw._ses.BodyIndexById(bid)].FileName)
    stub := { HasPending: (*) => false
        , WriteBody: (self, full, text, unbacked := false) => (state.Writes += 1
            , unbacked ? { Ok: true } : { Ok: false, NeedsApproval: true, Reason: "시험" }) }
    mw.DefineProp("_Changes", { Call: (*) => stub })
    mw.DefineProp("RefreshStatus", { Call: (*) => 0 })
    T.False(mw._SaveBody(state.Full, "<html>고친 글</html>", "", mw._ses.Bodies[mw._SelectedBodyIndex()]), "★ 저장했다고 했습니다")
    T.True(state.Swapped, "시험 준비: 덮어쓸지 물어야 합니다")
    T.Equal(state.Writes, 1, "★ 답하는 사이 본문의 파일이 바뀌었는데 처음 파일에 썼습니다")
    T.Contains(T_Join(notes), "다른 본문을 덮어쓰지 않도록")
    CloseOpenWindows()
}
T.Case("★ 덮어쓸지 묻는 사이 본문의 파일이 바뀌어도 쓰지 않는다", "MGR-27", CaseBodyMovedWhileAskingToOverwrite)

; ★ 꺼진 줄과 켜진 줄이 같은 body_id 를 쓸 때: 고른 **그 줄**의 파일을 열고, 다시 읽은 뒤에도 그 줄과 견준다.
CaseSameBodyIdOnAndOff() {
    dir := NewDataDir()
    path := dir . "\" . BodyTemplate.TableName
    rows := StrSplit(RTrim(CsvStore.ReadText(path), "`r`n"), "`n", "`r")
    head := StrSplit(rows[1], "`t")
    cid := 0, cf := 0, ce := 0
    for i, name in head {
        if (name = "body_id")
            cid := i
        else if (name = "file_name")
            cf := i
        else if (name = "enabled")
            ce := i
    }
    MakeRow(line, id, file, on) {
        c := StrSplit(line, "`t")
        c[cid] := id, c[cf] := file, c[ce] := on
        out := ""
        for v in c
            out .= (A_Index = 1 ? "" : "`t") . v
        return out
    }
    Write(list*) {
        txt := rows[1]
        for r in list
            txt .= "`n" . r
        loop rows.Length - 2
            txt .= "`n" . rows[A_Index + 2]
        FileDelete(path)
        FileAppend(txt . "`n", path, "UTF-8")
    }
    first := StrSplit(rows[2], "`t")[cid]
    for f in ["old-a.html", "new-b.html"]
        FileAppend("<html>" . f . "</html>", dir . "\bodies\" . f, "UTF-8")
    Write(MakeRow(rows[2], first, "old-a.html", "0"), MakeRow(rows[2], first, "new-b.html", "1"))
    notes := []
    clip := { GetHtmlFragment: (*) => "", GetText: (*) => "가져온 글" }
    mw := OpenWindowRaw(dir, notes, (text, title) => true, { Clip: clip })
    T.Equal(mw._ses.Bodies[1].FileName . " " . mw._ses.Bodies[2].FileName, "old-a.html new-b.html", "시험 준비")
    ; 정렬해도(꺼진 줄이 아래로) 보이는 줄의 파일이다
    mw._lvBody.ModifyCol(3, "Sort")
    loop mw._lvBody.GetCount() {
        if (mw._lvBody.GetText(A_Index, 3) = "old-a.html" || mw._lvBody.GetText(A_Index, 3) = "new-b.html") {
            mw._lvBody.Modify(0, "-Select -Focus")
            mw._lvBody.Modify(A_Index, "Select Focus")
            T.Contains(mw._SelectedBodyFile(), mw._lvBody.GetText(A_Index, 3), "★ 정렬한 뒤 고른 줄과 다른 파일을 엽니다")
        }
    }
    mw.RefreshBodies()
    mw._lvBody.Modify(0, "-Select -Focus")
    mw._lvBody.Modify(2, "Select Focus")
    T.Contains(mw._SelectedBodyFile(), "new-b.html", "★ 둘째 줄을 골랐는데 첫째 줄의 파일을 엽니다")
    mw.RefreshBodies()
    T.Equal(mw._SelectedBodyIndex(), 2, "★ 새로 그리면 같은 id 의 다른 줄로 옮겨 갑니다")
    mw._ImportBodyFromClipboard()
    T.Contains(CsvStore.ReadText(dir . "\bodies\new-b.html"), "가져온 글", "★ 고른 줄의 파일에 쓰지 않았습니다")
    T.Equal(CsvStore.ReadText(dir . "\bodies\old-a.html"), "<html>old-a.html</html>", "★★ 고르지 않은 줄의 파일을 덮어썼습니다")

    ; 켜진 줄을 고치는 사이: 그 줄은 꺼지고, 같은 id 의 켜진 줄이 다른 파일을 쓰게 됐다
    Write(MakeRow(rows[2], first, "old-a.html", "1"))
    mw._repo.Reload()
    mw.ShowReloaded()
    owner := mw._ses.Bodies[1]
    full := mw._BodyFullPath("old-a.html")
    T.False(mw._BodyMoved(owner, full), "바뀐 것이 없는데 저장을 막습니다")
    T.False(mw._BodyMoved(owner, StrReplace(full, "old-a.html", "OLD-A.html")), "대소문자만 다른 같은 파일인데 저장을 막습니다")
    Write(MakeRow(rows[2], first, "old-a.html", "0"), MakeRow(rows[2], first, "new-b.html", "1"), MakeRow(rows[2], "OTHERBODY", "old-a.html", "1"))
    mw._repo.Reload()
    T.True(mw._BodyMoved(owner, full), "★★ 이제 다른 본문의 파일인데 저장을 허락합니다")
    ; 끄기만 했으면 여전히 그 본문의 파일이다
    Write(MakeRow(rows[2], first, "new-b.html", "1"), MakeRow(rows[2], "LONELY", "old-a.html", "0"))
    mw._repo.Reload()
    T.False(mw._BodyMoved({ BodyId: "LONELY", IsEnabled: true }, full), "끄기만 했는데 저장을 막습니다")
    ; 꺼진 줄이 여럿이면 둘째 파일도 그 본문의 것이다 (21라운드, 솔)
    FileAppend("<html>old-b</html>", dir . "\bodies\old-b.html", "UTF-8")
    Write(MakeRow(rows[2], first, "new-b.html", "1"), MakeRow(rows[2], "LONELY", "old-a.html", "0"), MakeRow(rows[2], "LONELY", "old-b.html", "0"))
    mw._repo.Reload()
    mw.ShowReloaded()
    second := 0
    for b in mw._ses.Bodies
        if (b.FileName = "old-b.html")
            second := b
    own := mw._BodyOwner(second)
    T.Equal(own.Nth, 2, "시험 준비: 꺼진 둘째 줄입니다")
    off := { BodyId: "LONELY", IsEnabled: false }
    T.False(mw._BodyMoved(own, mw._BodyFullPath("old-b.html")), "★ 꺼진 줄이 둘이면 둘째 파일의 저장을 막습니다")
    T.False(mw._BodyMoved(off, full), "꺼진 첫째 줄의 저장을 막습니다")
    ; 고치는 사이 꺼진 두 줄의 파일을 맞바꿨다: old-b 는 이제 첫째 줄의 것이다 (22라운드, 솔)
    Write(MakeRow(rows[2], first, "new-b.html", "1"), MakeRow(rows[2], "LONELY", "old-b.html", "0"), MakeRow(rows[2], "LONELY", "old-a.html", "0"))
    mw._repo.Reload()
    T.True(mw._BodyMoved(own, mw._BodyFullPath("old-b.html")), "★★ 맞바꿔 이제 다른 줄의 파일인데 저장을 허락합니다")
    T.True(mw._BodyMoved(off, full), "★★ 맞바꿔 이제 다른 줄의 파일인데 저장을 허락합니다 (첫째 줄)")
    Write(MakeRow(rows[2], first, "new-b.html", "1"), MakeRow(rows[2], "LONELY", "old-a.html", "0"), MakeRow(rows[2], "LONELY", "old-b.html", "0"))
    mw._repo.Reload()
    T.True(mw._BodyMoved(off, mw._BodyFullPath("new-b.html")), "★ 다른 본문의 파일인데 저장을 허락합니다")
    ; 켜짐이 바뀌었는데 같은 id 가 여럿이면 어느 줄인지 모른다 - 쓰지 않는다
    T.True(mw._BodyMoved({ BodyId: "LONELY", IsEnabled: true }, full), "★ 켜짐이 바뀌고 후보가 둘인데 저장을 허락합니다")
    ; 같은 id · 같은 파일의 켜진 줄과 꺼진 줄: 새로 그려도 고른 줄(꺼진 줄)에 머문다 (22라운드, 네온)
    Write(MakeRow(rows[2], first, "new-b.html", "1"), MakeRow(rows[2], first, "new-b.html", "0"))
    mw._repo.Reload()
    mw.ShowReloaded()
    offMark := Lang("ko").Tr("settings.markOff")
    loop mw._lvBody.GetCount() {
        if (mw._lvBody.GetText(A_Index, 6) = offMark) {
            mw._lvBody.Modify(0, "-Select -Focus")
            mw._lvBody.Modify(A_Index, "Select Focus")
        }
    }
    mw.RefreshBodies()
    T.Equal(mw._lvBody.GetText(mw._lvBody.GetNext(0, "Focused"), 6), offMark, "★ 새로 그리니 꺼진 줄에서 켜진 줄로 옮겨 갑니다")
    ; 초점 줄이 없으면 첫 줄을 고른다 (열 제목을 id 로 읽지 않는다)
    mw._lvBody.Modify(0, "-Select -Focus")
    mw.RefreshBodies()
    T.Equal(mw._lvBody.GetNext(0, "Focused"), 1, "초점 줄이 없을 때 첫 줄을 고르지 않습니다")

    ; id · 파일 · 켜짐이 모두 같은 꺼진 두 줄 (이름만 다르다): 둘째를 고르면 둘째 줄이다. 고치는 사이 둘째 줄의 파일이
    ;   바뀌면 저장하지 않는다 - 첫째 줄을 기준으로 통과해 덮어쓰던 것 (23라운드, 솔)
    cn := 0
    for i, name in head
        if (name = "body_name")
            cn := i
    Named(line, name) {
        c := StrSplit(line, "`t")
        c[cn] := name
        out := ""
        for v in c
            out .= (A_Index = 1 ? "" : "`t") . v
        return out
    }
    Write(MakeRow(rows[2], first, "new-b.html", "1"), Named(MakeRow(rows[2], "TWIN", "old-a.html", "0"), "첫째")
        , Named(MakeRow(rows[2], "TWIN", "old-a.html", "0"), "둘째"))
    mw._repo.Reload()
    mw.ShowReloaded()
    mw._lvBody.ModifyCol(2, "SortDesc")       ; 정렬해도 (둘째가 위로)
    loop mw._lvBody.GetCount() {
        if (mw._lvBody.GetText(A_Index, 2) = "둘째") {
            mw._lvBody.Modify(0, "-Select -Focus")
            mw._lvBody.Modify(A_Index, "Select Focus")
        }
    }
    idx := mw._SelectedBodyIndex()
    T.True(idx > 0 && mw._ses.Bodies[idx].Name = "둘째", "★ 같은 id · 파일 · 켜짐의 둘째 줄을 골랐는데 첫째 줄을 집습니다")
    own := mw._BodyOwner(mw._ses.Bodies[idx])
    T.Equal(own.Nth, 2, "★ 둘째 줄을 첫째로 기억합니다")
    Write(MakeRow(rows[2], first, "new-b.html", "1"), Named(MakeRow(rows[2], "TWIN", "old-a.html", "0"), "첫째")
        , Named(MakeRow(rows[2], "TWIN", "old-b.html", "0"), "둘째"))
    mw._repo.Reload()
    T.True(mw._BodyMoved(own, mw._BodyFullPath("old-a.html")), "★★ 고친 줄의 파일이 바뀌었는데 첫째 줄을 기준으로 저장을 허락합니다")

    ; 같은 파일을 쓰는 꺼진 두 줄 중 첫째를 고치는 사이 첫째 줄을 지웠다: 둘째가 그 자리로 올라와도 고친 그 줄이 아니다 (24라운드, 솔)
    Write(MakeRow(rows[2], first, "new-b.html", "1"), Named(MakeRow(rows[2], "TWIN", "old-a.html", "0"), "첫째")
        , Named(MakeRow(rows[2], "TWIN", "old-a.html", "0"), "둘째"))
    mw._repo.Reload()
    mw.ShowReloaded()
    firstRow := 0
    for b in mw._ses.Bodies
        if (b.Name = "첫째")
            firstRow := b
    own1 := mw._BodyOwner(firstRow)
    T.False(mw._BodyMoved(own1, mw._BodyFullPath("old-a.html")), "바뀐 것이 없는데 저장을 막습니다")
    Write(MakeRow(rows[2], first, "new-b.html", "1"), Named(MakeRow(rows[2], "TWIN", "old-a.html", "0"), "둘째"))
    mw._repo.Reload()
    T.True(mw._BodyMoved(own1, mw._BodyFullPath("old-a.html")), "★★ 고친 줄을 지웠는데 그 자리로 올라온 다른 줄에 저장을 허락합니다")
    ; 이름이 대소문자만 다른 줄도 다른 줄이다 (25라운드, 솔)
    Write(MakeRow(rows[2], first, "new-b.html", "1"), Named(MakeRow(rows[2], "TWIN", "old-a.html", "0"), "PL")
        , Named(MakeRow(rows[2], "TWIN", "old-a.html", "0"), "pl"))
    mw._repo.Reload()
    mw.ShowReloaded()
    upper := 0
    for b in mw._ses.Bodies
        if (b.Name == "PL")
            upper := b
    ownU := mw._BodyOwner(upper)
    Write(MakeRow(rows[2], first, "new-b.html", "1"), Named(MakeRow(rows[2], "TWIN", "old-a.html", "0"), "pl"))
    mw._repo.Reload()
    T.True(mw._BodyMoved(ownU, mw._BodyFullPath("old-a.html")), "★★ PL 줄을 지웠는데 남은 pl 줄을 같은 줄로 봅니다")

    ; 줄 순서만 바꿔 다시 읽어도 고른 파일의 줄에 머문다 - 같은 표 자리에 온 다른 파일의 줄로 옮겨 가지 않는다 (25라운드, 솔)
    for f in ["live.html", "archive.html"]
        FileAppend("<html>" . f . "</html>", dir . "\bodies\" . f, "UTF-8")
    Write(MakeRow(rows[2], first, "new-b.html", "1"), MakeRow(rows[2], "KEEP", "archive.html", "0"), MakeRow(rows[2], "KEEP", "live.html", "1"))
    mw._repo.Reload()
    mw.ShowReloaded()
    loop mw._lvBody.GetCount() {
        if (mw._lvBody.GetText(A_Index, 3) = "live.html") {
            mw._lvBody.Modify(0, "-Select -Focus")
            mw._lvBody.Modify(A_Index, "Select Focus")
        }
    }
    Write(MakeRow(rows[2], first, "new-b.html", "1"), MakeRow(rows[2], "KEEP", "live.html", "1"), MakeRow(rows[2], "KEEP", "archive.html", "0"))
    mw._repo.Reload()
    mw.ShowReloaded()
    T.Equal(mw._lvBody.GetText(mw._lvBody.GetNext(0, "Focused"), 3), "live.html", "★ 줄 순서만 바꿨는데 다른 파일의 줄로 옮겨 갑니다")
    ; 같은 파일을 다른 구분 글자(/ 와 \)로 적어도 같은 파일이다 (26라운드, 솔)
    DirCreate(dir . "\bodies\team")
    FileAppend("<html>notice</html>", dir . "\bodies\team\notice.html", "UTF-8")
    FileAppend("<html>other</html>", dir . "\bodies\other.html", "UTF-8")
    Write(MakeRow(rows[2], first, "new-b.html", "1"), MakeRow(rows[2], "KEEP", "other.html", "0"), MakeRow(rows[2], "KEEP", "team/notice.html", "0"))
    mw._repo.Reload()
    mw.ShowReloaded()
    loop mw._lvBody.GetCount() {
        if (mw._lvBody.GetText(A_Index, 3) = "team/notice.html") {
            mw._lvBody.Modify(0, "-Select -Focus")
            mw._lvBody.Modify(A_Index, "Select Focus")
        }
    }
    Write(MakeRow(rows[2], first, "new-b.html", "1"), MakeRow(rows[2], "KEEP", "team\notice.html", "0"), MakeRow(rows[2], "KEEP", "other.html", "0"))
    mw._repo.Reload()
    mw.ShowReloaded()
    T.Equal(mw._lvBody.GetText(mw._lvBody.GetNext(0, "Focused"), 3), "team\notice.html", "★ 구분 글자만 바꿨는데 다른 파일의 줄로 옮겨 갑니다")
    ; 같은 파일을 / 와 \ 로 적은 두 줄: 순서를 뒤집어도 고른 줄에 머문다 (27라운드, 솔)
    Write(MakeRow(rows[2], first, "new-b.html", "1"), Named(MakeRow(rows[2], "KEEP", "team/notice.html", "0"), "슬래시")
        , Named(MakeRow(rows[2], "KEEP", "team\notice.html", "0"), "역슬래시"))
    mw._repo.Reload()
    mw.ShowReloaded()
    loop mw._lvBody.GetCount() {
        if (mw._lvBody.GetText(A_Index, 2) = "역슬래시") {
            mw._lvBody.Modify(0, "-Select -Focus")
            mw._lvBody.Modify(A_Index, "Select Focus")
        }
    }
    Write(MakeRow(rows[2], first, "new-b.html", "1"), Named(MakeRow(rows[2], "KEEP", "team\notice.html", "0"), "역슬래시")
        , Named(MakeRow(rows[2], "KEEP", "team/notice.html", "0"), "슬래시"))
    mw._repo.Reload()
    mw.ShowReloaded()
    T.Equal(mw._lvBody.GetText(mw._lvBody.GetNext(0, "Focused"), 2), "역슬래시", "★ 순서만 뒤집었는데 같은 파일을 쓰는 다른 줄로 옮겨 갑니다")
    CloseOpenWindows()
}
T.Case("★ 같은 body_id 의 꺼진 줄과 켜진 줄을 섞지 않는다", "MGR-27", CaseSameBodyIdOnAndOff)

; ★ 긴 본문(6만 자 이상 - Word · Outlook 서식은 흔히 넘는다)도 편집 창이 열리고 끝까지 들어 있다
CaseLongBodyCanBeEdited() {
    dir := NewDataDir()
    mw := OpenWindowRaw(dir, [], (text, title) => true)
    bod := mw._ses.Bodies[mw._ses.BodyIndexById(mw._SelectedBodyId())]
    long := "<html>"
    loop 7000
        long .= "0123456789`n"
    long .= "끝</html>"
    CsvStore.WriteTextAtomic(mw._BodyFullPath(bod.FileName), long)
    got := { Text: "" }
    ReadEditThenClose(Lang("ko").Tr("settings.editWinTitle", bod.BodyId, bod.FileName), got)
    mw._EditBodyHtml()
    T.Equal(StrLen(got.Text), StrLen(long), "★ 긴 본문이 편집 창에 다 들어가지 않았습니다")
    T.True(got.Text == long, "★ 긴 본문이 달라졌습니다")
    CloseOpenWindows()
}
T.Case("★ 긴 본문도 [HTML 직접 수정] 으로 열린다", "MGR-27", CaseLongBodyCanBeEdited)

; ★ 본문이 아직 그 파일을 쓰는지 보는 것부터 파일을 바꾸기까지 트레이의 [다시 읽기] 를 받지 않는다 (IsApplying).
;   자동 백업을 뜨는 동안 다시 읽기가 끼어들면, 방금 본 연결이 바뀐 뒤에 남의 파일을 덮는다 (21라운드, 솔).
;   묻는 창을 띄우는 동안은 막지 않는다.
CaseBodyWriteHoldsOffReload() {
    dir := NewDataDir()
    notes := []
    log := []
    box := { Mw: 0 }
    mw := OpenWindowRaw(dir, notes, (text, title) => (log.Push("ask" . (box.Mw.IsApplying ? 1 : 0)), true))
    box.Mw := mw
    stub := { HasPending: (*) => false
        , WriteBody: (self, full, text, unbacked := false) => (log.Push("write" . (mw.IsApplying ? 1 : 0))
            , unbacked ? { Ok: true } : { Ok: false, NeedsApproval: true, Reason: "시험" }) }
    mw.DefineProp("_Changes", { Call: (*) => stub })
    mw.DefineProp("RefreshStatus", { Call: (*) => 0 })
    check := SettingsWindow.Prototype.GetOwnPropDesc("_BodyMoved").Call
    mw.DefineProp("_BodyMoved", { Call: (self, o, f) => (log.Push("check" . (self.IsApplying ? 1 : 0)), check(self, o, f)) })
    owner := mw._ses.Bodies[mw._SelectedBodyIndex()]
    T.True(mw._SaveBody(mw._BodyFullPath(owner.FileName), "<html>고친 글</html>", "", owner), "시험 준비: 저장해야 합니다")
    T.Equal(StrReplace(Trim(T_Join(log), "`n"), "`n", " "), "check1 write1 ask0 check1 write1", "★ 본 뒤 쓰기 전에 트레이 다시 읽기가 끼어들 수 있습니다")
    T.False(mw.IsApplying, "★ 저장이 끝났는데 다시 읽기를 계속 막습니다")
    ; 옮겨졌으면 쓰지 않고, 알린 뒤에도 막지 않는다
    log.Length := 0
    T.False(mw._SaveBody(mw._BodyFullPath("nowhere.html"), "<html>x</html>", "", owner), "★ 옮겨진 본문을 저장했습니다")
    T.Equal(Trim(T_Join(log), "`n"), "check1", "★ 옮겨진 본문인데 썼습니다")
    T.False(mw.IsApplying, "★ 옮겨졌다고 알린 뒤에도 다시 읽기를 막습니다")
    CloseOpenWindows()
}
T.Case("★ 본문 저장은 확인부터 쓰기까지 트레이 다시 읽기를 받지 않는다", "MGR-27", CaseBodyWriteHoldsOffReload)

; ★ [검증] · [본문 미리보기] 도 일하는 동안에는 시작하지 않는다 - 엑셀을 기다리는 사이 눌리면 하던 일이 그 창이 닫힐 때까지
;   멈추고, 바뀌는 중인 표를 보인다 (22라운드, 네온).
CaseReadOnlyButtonsWaitForWork() {
    dir := NewDataDir()
    mw := OpenWindowRaw(dir, [], (text, title) => true)
    ran := { V: 0, P: 0 }
    mw.DefineProp("_ShowValidation", { Call: (*) => ran.V += 1 })
    mw.DefineProp("_PreviewBody", { Call: (*) => ran.P += 1 })
    ko := Lang("ko")
    DetectHiddenWindows(true)
    try {
        mw._inWork := true
        PressButton(mw._gui.Hwnd, ko.Tr("settings.btnValidate"))
        PressButton(mw._gui.Hwnd, ko.Tr("settings.btnPreview"))
        Sleep 200
        T.Equal(ran.V . " " . ran.P, "0 0", "★ 일하는 동안 [검증] 이나 [본문 미리보기] 가 시작됐습니다")
        mw._inWork := false
        PressButton(mw._gui.Hwnd, ko.Tr("settings.btnValidate"))
        PressButton(mw._gui.Hwnd, ko.Tr("settings.btnPreview"))
        Sleep 200
        T.Equal(ran.V . " " . ran.P, "1 1", "시험 준비: 단추를 누르면 시작해야 합니다")
    } finally {
        ToolTip()
        DetectHiddenWindows(false)
        CloseOpenWindows()
    }
}
T.Case("★ [검증] 과 [본문 미리보기] 도 일하는 동안에는 시작하지 않는다", "MGR-51", CaseReadOnlyButtonsWaitForWork)

; ★ 클립보드 가져오기는 고른 줄을 한 번만 정한다. 클립보드를 읽는 사이 다른 줄을 고르면, 확인 창에 A 의 id 와 B 의 이름 ·
;   파일이 섞여 나오고 B 에 썼다 (25라운드, 솔).
CaseClipboardImportKeepsTheRowItStartedWith() {
    dir := NewDataDir()
    box := { Mw: 0, Asked: "" }
    clip := { GetHtmlFragment: (*) => (OtherRow(box.Mw), "<p>가져온 글</p>"), GetText: (*) => "" }
    mw := OpenWindowRaw(dir, [], (text, title) => (box.Asked .= text, true), { Clip: clip })
    box.Mw := mw
    T.True(mw._ses.Bodies.Length >= 2, "시험 준비: 본문이 둘 이상이어야 합니다")
    mw._lvBody.Modify(0, "-Select -Focus")
    mw._lvBody.Modify(1, "Select Focus")
    a := mw._ses.Bodies[mw._SelectedBodyIndex()]
    aFull := mw._BodyFullPath(a.FileName)
    mw._ImportBodyFromClipboard()
    b := mw._ses.Bodies[mw._SelectedBodyIndex()]
    T.True(b.FileName != a.FileName, "시험 준비: 가져오는 사이 다른 줄을 골라야 합니다")
    T.Contains(box.Asked, a.FileName, "★ 확인 창이 처음 고른 줄의 파일을 보이지 않습니다")
    T.False(InStr(box.Asked, b.FileName) > 0, "★★ 확인 창에 나중에 고른 줄의 파일이 섞였습니다")
    T.Contains(CsvStore.ReadText(aFull), "가져온 글", "★ 처음 고른 줄의 파일에 쓰지 않았습니다")
    bFull := mw._BodyFullPath(b.FileName)
    T.False(FileExist(bFull) && InStr(CsvStore.ReadText(bFull), "가져온 글"), "★★ 나중에 고른 줄의 파일에 썼습니다")
    CloseOpenWindows()
    OtherRow(w) {
        w._lvBody.Modify(0, "-Select -Focus")
        w._lvBody.Modify(2, "Select Focus")
    }
}
T.Case("★ 클립보드 가져오기는 시작할 때 고른 줄에 쓴다", "MGR-27", CaseClipboardImportKeepsTheRowItStartedWith)


CaseChangedWorkbookRequiresFreshApproval() {
    dir := NewDataDir()
    before := TablesText(dir)
    asked := { Count: 0 }
    notes := []
    confirm := (text, title) => (++asked.Count = 1
        ? (CsvStore.WriteTextAtomic(WorkbookService.PathFor(dir), "changed"), true) : false)
    mw := OpenWindowRaw(dir, notes, confirm)
    ImportLateGroup(mw)
    T.Equal(asked.Count, 2)
    T.Equal(TablesText(dir), before)
    T.Equal(AppPaths.SnapshotSets(dir).Length, 0)
    T.Contains(notes[1], "엑셀 파일이 바뀌어")
}
T.Case("엑셀이 바뀌면 새 확인을 받고 취소하면 저장하지 않는다", "MGR-51", CaseChangedWorkbookRequiresFreshApproval)

ExitApp T.Summary()