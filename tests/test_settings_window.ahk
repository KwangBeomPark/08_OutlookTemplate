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
; 빼먹으면 #Warn 경고 창이 떠서 테스트가 멈춘다 (ARCHITECTURE.md §5-3).
#Include ..\src\infra\WindowDriver.ahk
#Include ..\src\domain\Models.ahk
#Include ..\src\domain\ActionRegistry.ahk
#Include ..\src\domain\Catalog.ahk
#Include ..\src\domain\EditSession.ahk
#Include ..\src\domain\TableDiff.ahk
#Include ..\src\domain\HtmlTidy.ahk
#Include ..\src\infra\FileHasher.ahk
#Include ..\src\infra\ExcelBridge.ahk
#Include ..\src\domain\WorkbookSchema.ahk
#Include ..\src\app\SettingsStore.ahk
#Include ..\src\app\Repository.ahk
; ★ 새 창이 통합문서·발행·복원 서비스를 부른다. 여기서 직접 쓰지 않더라도
;   포함해야 "할당되지 않은 변수" 경고가 나지 않는다.
#Include ..\src\app\CandidateCheck.ahk
#Include ..\src\app\SettingsPublisher.ahk
#Include ..\src\app\WorkbookService.ahk
#Include ..\src\app\SnapshotRestore.ahk
#Include ..\src\ui\SettingsWindow.ahk
#Include fixtures\CatalogFixture.ahk

T.Init("SettingsWindow")

global MgrSrc := A_ScriptDir . "\..\src\ui\SettingsWindow.ahk"
global SchemaDir := A_ScriptDir . "\..\docs\schema-examples"

NewSession() {
    p := Fx.StandardParts()
    return EditSession(p.Levels, p.Menus, p.Groups, p.Bodies)
}

; 실제 .tsv 네 개가 있는 임시 폴더
NewDataDir() {
    dir := T.TempDir()
    FileCopy(SchemaDir . "\*.tsv", dir . "\")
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
            FileAppend("<html></html>", dir . "\bodies\" . name, "UTF-8")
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
    T.Equal(rows[1].No, 1)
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

T.Case("꺼둔 줄도 표에 남고 꺼졌다고 표시된다", "MGR-04", (*) => (
    ses := NewSession(),
    idx := ses.RowsForSeq("1")[1].Index,
    ses.UpdateMenuRow(idx, Map("enabled", "0")),
    rows := SettingsWindow.BuildMenuTable(ses, "1"),
    T.False(rows[1].Enabled, "꺼둔 줄이 켜진 것으로 나옵니다")
))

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
    ses := NewSession(),
    members := ses.GroupMembers("Common_1"),
    ses.SetGroupMemberEnabled(members[1].Index, false),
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
    T.Equal(SettingsWindow.ActionLabel(""), "전달"),
    T.Equal(SettingsWindow.ActionLabel("forward"), "전달"),
    T.Equal(SettingsWindow.ActionLabel("PasteSnippet"), "상용구 삽입"),
    T.Equal(SettingsWindow.ActionLabel("openurl"), "URL 열기"),
    T.Equal(SettingsWindow.ActionLabel("무언가새로운것"), "무언가새로운것",
        "모르는 동작은 이름을 그대로 보여준다")
))

CaseNoRunCommandInUi() {
    ; SPEC NG-05: 설정만 고쳐서 임의 명령이 도는 길을 만들지 않는다.
    T.True(SettingsWindow.ActionChoices.Length > 0, "고를 동작이 하나도 없습니다")
    for a in SettingsWindow.ActionChoices
        T.NotEqual(StrLower(a), "runcommand", "설정 화면이 명령 실행 줄을 만들 수 있습니다")
}
T.Case("★ 설정 화면에서는 '명령 실행' 을 만들 수 없다", "MGR-08", CaseNoRunCommandInUi)

T.Case("단계 이름표에 누름 횟수가 들어간다", "MGR-09", (*) => (
    ses := NewSession(),
    txt := SettingsWindow.LevelLabel(ses.Levels[1]),
    T.Contains(txt, "1번 누름"),
    T.Contains(txt, "MenuGroup1")
))

T.Case("꺼둔 단계는 이름표에 꺼짐이 붙는다", "MGR-09", (*) => (
    ses := NewSession(),
    ses.SetLevelEnabled("3", false),
    idx := ses.LevelIndexBySeq("3"),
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
    ses := NewSession(),
    idx := ses.RowsForSeq("1")[1].Index,
    ses.UpdateMenuRow(idx, Map("to_groups", "NOPE")),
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
        T.False(mw.Session.IsDirty, "열기만 했는데 고친 것으로 됩니다")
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
        "group_id`temail`tperson_name`tnote`tenabled`r`nEmailTo1`tapprover1@corp.example`t승인자`t`t1`r`n")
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
        T.Contains(src, '"  일반  "', "4번째 탭 이름이 [일반] 이 아닙니다")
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

; ★ 1.4.2: [★ Outlook 서식 그대로 가져오기] 는 **전과 후를** 보여주고 묻는다 (사장님과 정했다).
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
    __New(html) {
        this.Html := html
    }
    GetHtmlFragment() {
        return this.Html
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

        src := Map()
        src["kind"] := "workbook"
        w._PublishParts(h.R.Parts(), src, "workbook-import", "시험")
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
    src := FileRead(A_ScriptDir . "\..\src\ui\SettingsWindow.ahk", "UTF-8")
    a := InStr(src, "    _OnClose(*) {")
    T.True(a > 0, "닫기 처리를 찾지 못했습니다")
    body := SubStr(src, a, 900)
    T.Contains(body, "SettingsDirty", "★ 저장하지 않은 설정이 있어도 묻지 않고 닫습니다")
    T.Contains(body, "YesNoCancel", "저장 · 버림 · 취소를 고를 수 없습니다")
}
T.Case("★ 저장하지 않은 설정이 있으면 닫기 전에 묻는다", "MGR-32", CaseCloseAsksWhenSettingsUnsaved)

CasePeekPartsDoesNotCommit() {
    dir := NewDataDir()
    repo := Repository(dir)
    repo.Load()
    before := repo.Current.GroupEmails("Common_1").Length

    ; 디스크를 손으로 고친다 (엑셀이 한 것처럼)
    text := CsvStore.ReadText(dir . "\emailGroup_current.tsv")
    CsvStore.WriteTextAtomic(dir . "\emailGroup_current.tsv",
        RTrim(text, "`r`n") . "`r`nCommon_1`texcel@corp.example`t엑셀`t`t1`r`n")

    parts := repo.PeekParts()
    T.Equal(repo.Current.GroupEmails("Common_1").Length, before,
        "★ 엿보기만 했는데 돌고 있는 설정이 바뀌었습니다")

    ; 엿본 것에는 들어 있다
    found := false
    for r in parts.Groups {
        if (StrCompare(Trim(r.Email), "excel@corp.example", false) = 0)
            found := true
    }
    T.True(found, "디스크의 새 줄을 읽지 못했습니다")
}
T.Case("★ 엑셀 다시 읽기는 엿보기만 하고 반영하지 않는다", "MGR-18", CasePeekPartsDoesNotCommit)

CaseExcelReloadShowsDiff() {
    ; 엑셀이 한 일을 사용자가 보기 전에 TableDiff 가 정확히 짚어야 한다.
    dir := NewDataDir()
    repo := Repository(dir)
    repo.Load()
    ses := repo.OpenDraft()

    text := CsvStore.ReadText(dir . "\emailGroup_current.tsv")
    CsvStore.WriteTextAtomic(dir . "\emailGroup_current.tsv",
        RTrim(text, "`r`n") . "`r`nCommon_1`texcel@corp.example`t엑셀`t`t1`r`n")

    res := TableDiff.Compare(ses.Parts(), repo.PeekParts())
    T.True(res.HasChanges)
    T.Equal(res.Added.Length, 1)
    T.Contains(res.Added[1].Label, "excel@corp.example")
    T.Equal(res.Removed.Length, 0)
    T.Equal(res.Changed.Length, 0)
}
T.Case("엑셀이 더한 줄을 변경 목록에 그대로 보여준다", "MGR-18", CaseExcelReloadShowsDiff)

CaseReplaceAllKeepsShapeOrDoesNothing() {
    dir := NewDataDir()
    repo := Repository(dir)
    repo.Load()
    ses := repo.OpenDraft()
    before := ses.MenuRows.Length

    for bad in ["", { Levels: [] }, { Levels: [], Menus: [], Groups: [] }] {
        r := ses.ReplaceAll(bad)
        T.False(r.Ok, "모양이 안 맞는 것을 받아들였습니다")
    }
    T.Equal(ses.MenuRows.Length, before, "★ 거부했는데 반쯤 갈아끼웠습니다")
    T.False(ses.IsDirty, "거부된 동작이 고친 것으로 남았습니다")
}
T.Case("★ 모양이 안 맞으면 아무것도 갈아끼우지 않는다", "MGR-18", CaseReplaceAllKeepsShapeOrDoesNothing)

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
    T.True(InStr(src, "SettingsPublisher(") > 0, "발행 경로가 없습니다")
}
T.Case("★★ 표를 직접 쓰지 않고 발행을 거친다", "MGR-13", CaseNoDirectTableWrite)

; ★ 발행 **전에** 검증이 있어야 한다. 쓸 수 없는 설정을 들여놓으면 앱이 못 뜬다.
CaseImportChecksBeforePublishing() {
    src := FileRead(MgrSrc, "UTF-8")
    pos := InStr(src, "_ImportFromExcel() {")
    T.True(pos > 0, "읽어오기 경로를 찾지 못했습니다")
    body := SubStr(src, pos, 2600)
    rPos := InStr(body, "CandidateCheck.Refusal(")
    pPos := InStr(body, "_PublishParts(")
    T.True(rPos > 0, "★ 읽어오기가 쓸 수 있는 설정인지 보지 않습니다")
    T.True(pPos > 0, "읽어오기가 발행으로 가지 않습니다")
    T.True(rPos < pPos, "★ 검사보다 발행이 먼저 나옵니다")
}
T.Case("★ 읽어오기는 발행 전에 검사한다", "MGR-13", CaseImportChecksBeforePublishing)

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
CaseValidationFailsClosed() {
    src := MgrCode()
    pos := InStr(src, "_ImportFromExcel() {")
    body := SubStr(src, pos, 3200)

    ; 삼키는 형태(`try x := ...` 한 줄)가 남아 있으면 안 된다
    T.False(InStr(body, "try refusal :=") > 0
        , "★★ 검사를 한 줄 try 로 감쌌습니다. 검사가 터지면 그대로 발행됩니다")
    T.False(InStr(body, "try diff :=") > 0
        , "★★ 차이 계산을 한 줄 try 로 감쌌습니다. 못 보여주고도 승인을 받습니다")

    ; 그리고 잡아서 **돌려보내야** 한다
    T.Contains(body, "검사하다 막혔습니다", "검사가 터진 것을 사람에게 말하지 않습니다")
    T.Contains(body, "계산하다 막혔습니다", "차이를 못 낸 것을 말하지 않습니다")
    T.True(InStr(body, "catch as err") > 0, "잡지 않습니다")
}
T.Case("★★ 검사와 차이 계산은 닫히는 쪽으로 실패한다", "MGR-13", CaseValidationFailsClosed)

; ★★ 발행은 됐는데 **갈아 끼우기가 실패한** 경우를 "됐다" 로 말하면 안 된다.
CaseActivationFailureIsReported() {
    src := MgrCode()
    pos := InStr(src, "_Publish(files, stage, source, operation, title) {")
    T.True(pos > 0, "공통 발행을 찾지 못했습니다")
    body := SubStr(src, pos, 3000)

    T.Contains(body, "갈아 끼우지 못했습니다"
        , "★★ 적용이 실패해도 '바로 적용됩니다' 라고 말합니다")
    T.True(InStr(body, "catch as err") > 0
        , "★★ 적용 실패를 빈 try 로 삼킵니다")
}
T.Case("★★ 적용이 실패하면 그렇게 말한다", "MGR-13", CaseActivationFailureIsReported)

; ★★ 덮어쓸 파일을 **전부** 스냅샷에 알려 준다.
;
;    인자 없이 _SnapshotLive() 를 부르면 CopyLiveSet 은 표 네 장과 bodies\ 와 지금
;    표가 **참조하는** 본문만 뜬다. 복원이 덮어쓰는 본문 중 참조되지 않는 것은
;    되돌릴 자리 없이 사라진다. CopyLiveSet 의 주석이 이미 그 규칙을 적고 있었다.
CaseSnapshotCoversEveryDestination() {
    src := MgrCode()
    pos := InStr(src, "_Publish(files, stage, source, operation, title) {")
    body := SubStr(src, pos, 2000)
    T.True(InStr(body, "this._SnapshotLive(files)") > 0
        , "★★ 덮어쓸 파일 목록을 스냅샷에 넘기지 않습니다."
        . " 표가 참조하지 않는 본문이 되돌릴 자리 없이 덮입니다")
    T.False(InStr(body, "this._SnapshotLive()") > 0
        , "★★ 인자 없이 스냅샷을 뜹니다")
}
T.Case("★★ 덮어쓸 파일을 전부 스냅샷에 넘긴다", "MGR-13", CaseSnapshotCoversEveryDestination)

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
    ; 본문을 쓰는 유일한 자리
    pos := InStr(src, "_WriteBodyHtml(full, text, exists")
    T.True(pos > 0, "본문 쓰기 자리를 찾지 못했습니다")
    T.True(InStr(SubStr(src, pos, 300), "_BlockedByPending(") > 0
        , "★★ 본문 저장이 끝나지 않은 적용을 보지 않습니다."
        . " 나중에 복구가 그 글을 덮어씁니다")

    ; ★★ **이름을 손으로 세는 것으로는 못 잡는다.**
    ;
    ;    이 시험은 아래에서 다섯 자리를 이름으로 적어 두고 확인했는데,
    ;    _ImportBodyFromClipboard 가 그 목록에 없었다. 그리고 그 함수는
    ;    _WriteBodyHtml 을 거치지 않고 CsvStore.WriteTextAtomic 을 직접 불렀다.
    ;    그래서 "본문을 쓰는 유일한 자리" 를 막아 두고도 [Outlook 서식 가져오기] 는
    ;    끝나지 않은 적용 중에 그대로 썼다. 목록은 빠뜨리지만 구조는 안 빠뜨린다.
    ;
    ;    그래서 **세어 본다.** 이 창에서 파일에 글을 쓰는 호출은 _WriteBodyHtml
    ;    안의 하나뿐이어야 한다. 새 길이 생기면 여기서 걸린다.
    writes := 0
    at := 1
    while (p := InStr(src, "CsvStore.WriteTextAtomic(", false, at)) {
        writes++
        at := p + 1
    }
    T.Equal(writes, 1, "★★ 이 창에서 파일에 글을 쓰는 자리가 " . writes . "곳입니다."
        . " _WriteBodyHtml 하나여야 합니다 - 다른 자리는 pending 관문을 지나지"
        . " 않습니다")

    ; ★ 1.4.2: 바깥 편집기(메모장)로 여는 길은 없다. 그 길은 앱 모르게 저장해서
    ;   자동 백업도 pending 관문도 지나지 않았다. 본문은 [HTML 직접 수정] 으로만 고친다.
    T.False(InStr(src, "_EditBodyFile() {") > 0, "★★ 바깥 편집기로 여는 길이 다시 생겼습니다")
    T.False(InStr(src, "EditPath(") > 0, "★★ 메모장으로 여는 호출이 있습니다")

    ; 설정을 바꾸는 세 길 + ★ 클립보드 가져오기 (전에 빠져 있던 자리)
    for name in ["_EditInExcel() {", "_ImportFromExcel() {", "_RestoreSnapshot() {"
        , "_ImportBodyFromClipboard() {"] {
        p := InStr(src, name)
        T.True(p > 0, name . " 을 찾지 못했습니다")
        T.True(InStr(SubStr(src, p, 260), "_BlockedByPending(") > 0
            , "★ " . name . " 이 끝나지 않은 적용을 보지 않습니다")
    }
}
T.Case("★★ 쓰는 길이 전부 끝나지 않은 적용을 본다", "MGR-30", CaseEveryWritePathChecksPending)

; ★ 통합문서를 여는 두 길은 **1.3.0 의 이름(설정.xlsx)** 부터 챙긴다 (1.3.1).
;   [편집하기] 가 그냥 지나가면 지금 설정으로 새 원본을 하나 더 만들고, [읽어오기] 가
;   그냥 지나가면 "통합문서가 없다" 고 한다. 둘 다 고쳐 둔 것을 찾아 주지 않는다.
CaseBothWorkbookPathsAdoptTheOldName() {
    src := MgrCode()
    for name in ["_EditInExcel() {", "_ImportFromExcel() {"] {
        p := InStr(src, name)
        T.True(p > 0, name . " 을 찾지 못했습니다")
        body := SubStr(src, p, 400)
        adopt := InStr(body, "_AdoptLegacyWorkbook(")
        path := InStr(body, "WorkbookService.PathFor(")
        T.True(adopt > 0, "★ " . name . " 이 옛 이름의 통합문서를 챙기지 않습니다")
        T.True(adopt < path, "★ " . name . " 이 경로를 정한 뒤에야 옛 이름을 봅니다")
    }
}
T.Case("★ 통합문서를 여는 두 길이 옛 이름부터 챙긴다", "MGR-31", CaseBothWorkbookPathsAdoptTheOldName)

; 읽기만 하는 길은 막지 않는다 (과하게 막는지 확인)
CaseReadOnlyPathIsNotBlocked() {
    src := MgrCode()
    pos := InStr(src, "_PreviewBody() {")
    T.True(pos > 0, "미리 보기를 찾지 못했습니다")
    ; 함수 몸만 본다 (다음 "    }" 까지). 글자 수로 자르면 바로 아래 주석이 섞여 들어온다
    endAt := InStr(src, "`n    }", false, pos)
    body := SubStr(src, pos, (endAt > pos ? endAt - pos : 200))
    T.False(InStr(body, "_BlockedByPending(") > 0
        , "미리 보기는 읽기만 하므로 막을 이유가 없습니다")
}
T.Case("읽기만 하는 길은 막지 않는다", "MGR-30", CaseReadOnlyPathIsNotBlocked)

; ★ 막을 때 **무엇을 하라는지** 말해야 한다. 막기만 하면 사람은 갇힌다.
CaseBlockMessageSaysWhatToDo() {
    src := MgrCode()
    pos := InStr(src, "_BlockedByPending(what) {")
    T.True(pos > 0, "막는 자리를 찾지 못했습니다")
    body := SubStr(src, pos, 1200)
    T.Contains(body, "HasPending(", "끝나지 않은 적용을 보지 않습니다")
    T.Contains(body, "다시 켜", "무엇을 하면 되는지 말하지 않습니다")
    T.Contains(body, "덮어쓸 수 있습니다", "왜 막는지 말하지 않습니다")
    T.Contains(body, "PendingPathFor(", "어느 파일인지 보여주지 않습니다")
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
;   미리 보기 · HTML 직접 수정 · 편집기로 열기 · Outlook 서식 가져오기가 전부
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
CaseEditOpensTheWorkbookNotATsv() {
    src := FileRead(MgrSrc, "UTF-8")
    pos := InStr(src, "_EditInExcel() {")
    T.True(pos > 0, "편집하기 경로를 찾지 못했습니다")
    body := SubStr(src, pos, 2400)
    T.True(InStr(body, "WorkbookService.PathFor(") > 0,
        "★ 통합문서 자리를 묻지 않습니다")
    T.True(InStr(body, "OpenSpreadsheet(") > 0, "엑셀로 여는 호출이 없습니다")
    T.False(InStr(body, "_current.tsv") > 0,
        "★★ 표 .tsv 를 엑셀로 엽니다. 저장하면 한글이 ? 가 됩니다")
}
T.Case("★★ 편집하기는 통합문서를 연다", "MGR-21", CaseEditOpensTheWorkbookNotATsv)


; ==============================================================================
; 9. 디스크를 말없이 덮어쓰지 않는다 (MGR-22)
;
; ★ 표를 엑셀로 고치고 [엑셀 다시 읽기] 없이 [저장] 을 누르면, 창이
;   들고 있던 고치기 전 내용이 파일을 덮어쓴다. 오류도 경고도 없이
;   고친 것이 사라진 것처럼 보인다.
; ==============================================================================

; 디스크의 수신자 표에 한 줄 더한다 (엑셀이 고친 흉내)
AddLineToGroupsOnDisk(dir) {
    path := dir . "\" . RecipientEntry.TableName
    text := CsvStore.ReadText(path)
    CsvStore.WriteTextAtomic(path,
        RTrim(text, "`r`n") . "`r`nCommon_1`texcel.added@corp.example`t엑셀`t`t1`r`n")
}

; 저장이 실제로 일어나려면 고친 것이 있어야 한다.
;
; ★★ **전에는 이 헬퍼가 값을 바꿨다가 되돌려 놓았다** (enabled 0 -> 1).
;    "내용을 바꾸지 않고 표시만 남긴다" 고 적혀 있었다. 그래서 작업 사본의 내용은
;    디스크와 **같았고**, 아래 MGR-22 의 "디스크가 그대로면 묻지 않는다" 가
;    헛돌면서 통과했다. 실제로는 창에서 한 줄만 고쳐도 저장할 때마다
;    "지금 저장하면 사라집니다" 가 떴고, 그 물음의 기본 단추가 고친 것을 버렸다.
;    730개가 그것을 못 잡은 이유가 이 네 줄이었다.
;
;    이제 **진짜로 고친다.** 사람이 창에서 하는 일과 같아야 테스트가 그 길을 간다.
MakeDirty(mw) {
    idx := 0
    for i, r in mw._ses.MenuRows {
        if (r.IsActionable) {
            idx := i
            break
        }
    }
    mw._ses.UpdateMenuRow(idx, Map("note", "창에서 고친 메모"))
}



; ==============================================================================
; 9b. 저장은 덮어쓰기 **직전에 디스크에서** 한 벌을 뜬다 (MGR-28)
;
; ★★ 1.1.6 검수에서 두 모델이 따로 짚은 것:
;     - 평소 [저장] 에는 스냅샷이 한 줄도 없었는데, 완료 메시지는 늘
;       "직전 설정은 presets\_snapshots 에 한 벌 남겼습니다" 라고 말했다
;     - 뜨던 자리(프리셋 받아들이기)는 **작업 사본**을 떴다. 방금 화면에서
;       잘못 고친 것이 스냅샷에 들어갔다 - 되돌릴 자리가 아니라 함정이다
; ==============================================================================

SnapshotSetsIn(dir) {
    out := []
    root := AppPaths.SnapshotsDir(dir)
    if (root = "" || !DirExist(root))
        return out
    loop files root . "\*", "D"
        out.Push(A_LoopFileFullPath)
    return out
}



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

CaseToggleActuallyHidesTheRow() {
    ; ★ [켜기/끄기] 가 진짜로 메뉴에서 빼는지 끝까지 본다.
    ;   작업 사본만 바뀌고 실제 메뉴에 그대로 남으면 아무 소용이 없다.
    dir := NewDataDir()
    mw := OpenWindow(dir)
    ses := mw._ses

    ; 실행 가능한 줄 하나를 고른다
    idx := 0
    for i, r in ses.MenuRows {
        if (r.IsActionable && r.IsEnabled) {
            idx := i
            break
        }
    }
    T.True(idx > 0, "실행 가능한 메뉴 줄이 없습니다")
    row := ses.MenuRows[idx]
    seq := row.Seq, l1 := row.Level1, l2 := row.Level2

    before := CountItems(ses.Snapshot(), seq, l1, l2)
    T.Equal(before, 1, "준비가 잘못됐습니다 - 그 줄이 메뉴에 한 번 보여야 합니다")

    ; 끈다
    r := ses.UpdateMenuRow(idx, Map("enabled", "0"))
    T.True(r.Ok, "끄기가 거부됐습니다: " . r.Message)
    T.Equal(CountItems(ses.Snapshot(), seq, l1, l2), 0,
        "★ 껐는데 메뉴에 그대로 보입니다")
    T.True(ses.IsDirty, "끈 것이 고친 것으로 남지 않았습니다")

    ; 다시 켠다
    r := ses.UpdateMenuRow(idx, Map("enabled", "1"))
    T.True(r.Ok, "켜기가 거부됐습니다: " . r.Message)
    T.Equal(CountItems(ses.Snapshot(), seq, l1, l2), 1,
        "★ 다시 켰는데 메뉴에 안 보입니다")

    ; 되돌리기로도 돌아와야 한다
    ses.Undo()
    T.Equal(CountItems(ses.Snapshot(), seq, l1, l2), 0,
        "되돌리기가 켜기를 취소하지 못했습니다")
}
T.Case("★ [켜기/끄기] 는 실제로 메뉴에서 빼고 넣는다", "MGR-23", CaseToggleActuallyHidesTheRow)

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

; 그 표의 프리셋 파일을 하나 만들어 준다. 내용은 지금 것을 베끼고 한 줄 더한다.
SeedPreset(dir, tableName, presetName, extraLine := "") {
    kind := AppPaths.PresetKindFor(tableName)
    kindDir := dir . "\presets\" . kind
    if !DirExist(kindDir)
        DirCreate(kindDir)
    text := CsvStore.ReadText(dir . "\" . tableName)
    if (extraLine != "")
        text := RTrim(text, "`r`n") . "`r`n" . extraLine . "`r`n"
    path := kindDir . "\" . presetName . ".tsv"
    CsvStore.WriteTextAtomic(path, text)
    return path
}


CaseOnlyChosenTableChanges() {
    ; ★ 핵심. 수신자 그룹만 골랐으면 메뉴·본문·단계는 그대로여야 한다.
    dir := NewDataDir()
    repo := Repository(dir)
    repo.Load()
    before := repo.Parts()

    SeedPreset(dir, RecipientEntry.TableName, "emailGroup_extra",
        "NEW_GROUP`tnew.one@corp.example`t새 사람`t`t1")

    picks := Map()
    picks[RecipientEntry.TableName] := dir . "\presets\emailGroup\emailGroup_extra.tsv"
    got := repo.PartsWithPresets(picks)

    T.Equal(got.Groups.Length, before.Groups.Length + 1,
        "고른 표가 안 바뀌었습니다")
    T.Equal(got.Menus.Length, before.Menus.Length, "★ 안 고른 메뉴가 바뀌었습니다")
    T.Equal(got.Levels.Length, before.Levels.Length, "★ 안 고른 단계가 바뀌었습니다")
    T.Equal(got.Bodies.Length, before.Bodies.Length, "★ 안 고른 본문이 바뀌었습니다")
}
T.Case("★ 고른 표만 바뀐다", "MGR-25", CaseOnlyChosenTableChanges)

CaseEmptyPicksChangeNothing() {
    dir := NewDataDir()
    repo := Repository(dir)
    repo.Load()
    before := repo.Parts()

    got := repo.PartsWithPresets(Map())
    T.Equal(got.Groups.Length, before.Groups.Length)
    T.Equal(got.Menus.Length, before.Menus.Length)
    T.Equal(got.Levels.Length, before.Levels.Length)
    T.Equal(got.Bodies.Length, before.Bodies.Length)
}
T.Case("아무것도 안 고르면 그대로다", "MGR-25", CaseEmptyPicksChangeNothing)

CasePresetReadingTouchesNothing() {
    ; ★ 읽기만 해야 한다. 디스크도 돌고 있는 설정도 건드리면 안 된다.
    dir := NewDataDir()
    repo := Repository(dir)
    repo.Load()
    beforeCount := repo.Current.GroupEmails("Common_1").Length
    stamp := FileGetTime(dir . "\" . RecipientEntry.TableName, "M")

    SeedPreset(dir, RecipientEntry.TableName, "emailGroup_extra",
        "Common_1`tnew.one@corp.example`t새 사람`t`t1")
    picks := Map()
    picks[RecipientEntry.TableName] := dir . "\presets\emailGroup\emailGroup_extra.tsv"
    repo.PartsWithPresets(picks)

    T.Equal(repo.Current.GroupEmails("Common_1").Length, beforeCount,
        "★ 읽기만 했는데 돌고 있는 설정이 바뀌었습니다")
    T.Equal(FileGetTime(dir . "\" . RecipientEntry.TableName, "M"), stamp,
        "★ 읽기만 했는데 파일을 건드렸습니다")
}
T.Case("★ 프리셋을 읽어도 디스크와 현재 설정은 그대로다", "MGR-25",
    CasePresetReadingTouchesNothing)

CaseBrokenPresetThrowsAndChangesNothing() {
    dir := NewDataDir()
    repo := Repository(dir)
    repo.Load()
    before := repo.Parts()

    kindDir := dir . "\presets\emailGroup"
    DirCreate(kindDir)
    CsvStore.WriteTextAtomic(kindDir . "\emailGroup_broken.tsv", "망가진 내용`r`n")

    picks := Map()
    picks[RecipientEntry.TableName] := kindDir . "\emailGroup_broken.tsv"
    T.Throws(() => repo.PartsWithPresets(picks), "",
        "★ 읽을 수 없는 프리셋을 받아들였습니다")
    T.Equal(repo.Parts().Groups.Length, before.Groups.Length,
        "★ 던졌는데 작업 사본이 바뀌었습니다")
}
T.Case("★ 깨진 프리셋은 거부하고 아무것도 바꾸지 않는다", "MGR-25",
    CaseBrokenPresetThrowsAndChangesNothing)

; ★★ 읽어오기와 되돌리기가 **같은 발행 함수**를 지난다. 길이 둘이면 어긋난다 -
;    한쪽에만 스냅샷이 붙거나 한쪽만 pending 을 적는 일이 실제로 있었다.
CaseBothPathsShareOnePublish() {
    src := FileRead(MgrSrc, "UTF-8")
    T.True(InStr(src, "_PublishParts(") > 0, "읽어오기 발행 경로가 없습니다")
    T.True(InStr(src, "_PublishFiles(") > 0, "되돌리기 발행 경로가 없습니다")

    ; 둘 다 _Publish 하나로 모여야 한다
    for name in ["_PublishParts", "_PublishFiles"] {
        pos := InStr(src, name . "(parts" ) > 0 ? InStr(src, name . "(parts") : InStr(src, name . "(files")
        T.True(pos > 0, name . " 정의를 찾지 못했습니다")
        T.True(InStr(SubStr(src, pos, 400), "this._Publish(") > 0,
            "★★ " . name . " 이 공통 발행을 거치지 않습니다")
    }

    ; 공통 발행은 반드시 스냅샷 콜백을 넘겨야 한다
    pPos := InStr(src, "_Publish(files, stage, source, operation, title) {")
    T.True(pPos > 0, "공통 발행을 찾지 못했습니다")
    T.True(InStr(SubStr(src, pPos, 900), "_SnapshotLive()") > 0,
        "★★ 발행이 스냅샷을 뜨지 않습니다. 되돌릴 자리 없이 덮어쓰게 됩니다")
}
T.Case("★★ 읽어오기와 되돌리기가 같은 발행을 지난다", "MGR-25", CaseBothPathsShareOnePublish)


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

    ; file_name 이 빈 행은 **시험하지 않는다.** 모델이 필수 열로 막아서 그런 행은
    ; 애초에 만들어지지 않는다 (RowMapper.Hydrate 가 던진다). MissingBodyFiles 안의
    ; 빈 이름 가드는 그래서 겹치는 방어이고, 없는 입력을 시험하면 헛도는 단언이 된다.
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
    ;   그 메뉴가 내 emailGroup 에 없는 그룹을 가리킨다.
    p.Menus.Push(Fx.Item("1", "Request A", "Item Z", "NoSuchGroup"))

    why := CandidateCheck.Refusal(d, p)
    T.True(why != "", "★ 참조가 끊어졌는데 적용을 허락했습니다")
    T.Contains(why, "NoSuchGroup", "어느 그룹이 없는지 알려주지 않습니다")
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
    T.True(mw._WriteBodyHtml(full, "<html>고친 본문</html>", true),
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
    mw._WriteBodyHtml(full, "<html>첫 번째</html>", true)
    mw._WriteBodyHtml(full, "<html>두 번째</html>", true)

    T.Equal(AppPaths.SnapshotSets(dir).Length, 2,
        "★ 같은 초에 두 번 떴는데 한 벌만 남았습니다. 그물이 그물을 지웠습니다")
}
T.Case("★ 같은 초에 두 번 떠도 서로 지우지 않는다", "MGR-27",
    CaseSnapshotsInTheSameSecondDoNotEatEachOther)

CasePruneKeepsTheNewest() {
    dir := NewDataDir()
    notes := []
    mw := OpenWindow(dir, notes)

    n := SettingsWindow.SnapshotKeep + 2
    loop n {
        stamp := Format("202611{:02}-0000{:02}", A_Index, A_Index)
        d := AppPaths.SnapshotDir(dir, stamp)
        DirCreate(d)
        FileAppend("x", d . "\" . MenuRow.TableName, "UTF-8")
    }
    T.Equal(AppPaths.SnapshotSets(dir).Length, n, "전제가 깨졌습니다")

    mw._PruneSnapshots()

    left := AppPaths.SnapshotSets(dir)
    T.Equal(left.Length, SettingsWindow.SnapshotKeep,
        "오래된 벌을 치우지 않았습니다")
    T.Equal(left[1].Stamp, Format("202611{:02}-0000{:02}", n, n),
        "★ 최신 벌을 치웠습니다. 치우는 순서가 거꾸로입니다")
}
T.Case("★ 쌓이면 오래된 것부터 치운다", "MGR-27", CasePruneKeepsTheNewest)

CloseOpenWindows()

; ==============================================================================
; 재검토에서 나온 것들 (MGR-29)
;
; ★★ 전부 "그물이 있다고 말하면서 없었다" 거나 "동의하지 않은 것을 동의로
;     읽었다" 는 모양이다.
; ==============================================================================

CaseIncompleteSnapshotIsNotOk() {
    ; ★★ 전에는 "한 장이라도 복사했으면 Ok" 였다. 그러면 표는 떴는데 본문이
    ;    빠진 벌을 들고 "남겼습니다" 라고 말한다. 되돌리는 날에야 알게 된다.
    dir := NewDataDir()
    notes := []
    mw := OpenWindow(dir, notes, (text, title) => true)

    ; 표 한 장을 없애면 온전한 한 벌을 뜰 수 없다
    FileDelete(dir . "\" . BodyTemplate.TableName)
    snap := mw._SnapshotLive()
    T.False(snap.Ok, "★ 한 장이 빠졌는데 온전히 떴다고 합니다")
    T.Contains(snap.Reason, "온전하지", "무엇이 문제인지 말하지 않습니다")
}
T.Case("★ 일부만 뜬 한 벌은 Ok 가 아니다", "MGR-29", CaseIncompleteSnapshotIsNotOk)

CaseIncompleteSnapshotDoesNotPruneTheGoodOnes() {
    ; ★ 온전하지 않은 벌이 보존 개수를 먹고 **온전한 옛 벌을 밀어내서는** 안 된다.
    dir := NewDataDir()
    notes := []
    mw := OpenWindow(dir, notes, (text, title) => true)

    ; ★ 옛 벌의 날짜를 오늘과 **다르게** 둔다. 그래야 새로 만들어진 폴더와
    ;   섞이지 않고 셀 수 있다.
    n := SettingsWindow.SnapshotKeep
    loop n {
        d := AppPaths.SnapshotDir(dir, Format("20200101-0000{:02}", A_Index))
        DirCreate(d)
        FileAppend("x", d . "\" . MenuRow.TableName, "UTF-8")
    }
    T.Equal(AppPaths.SnapshotSets(dir).Length, n, "전제가 깨졌습니다")

    FileDelete(dir . "\" . BodyTemplate.TableName)
    snap := mw._SnapshotLive()
    T.False(snap.Ok, "전제가 깨졌습니다 - 온전하지 않아야 합니다")

    left := 0
    for st in AppPaths.SnapshotSets(dir) {
        if (SubStr(st.Stamp, 1, 8) = "20200101")
            left += 1
    }
    T.Equal(left, n, "★ 온전하지 않은 벌이 온전한 옛 벌을 밀어냈습니다")
}
T.Case("★ 온전하지 않은 벌은 옛 벌을 밀어내지 않는다", "MGR-29",
    CaseIncompleteSnapshotDoesNotPruneTheGoodOnes)


CaseFreeSnapshotDirAvoidsAnExistingName() {
    ; ★ 같은 초 충돌을 **결정적으로** 본다. 두 번 떠서 초가 바뀌기를 기다리는
    ;   시험은 초 경계를 지나면 충돌 수정이 빠져도 통과한다.
    dir := NewDataDir()
    notes := []
    mw := OpenWindow(dir, notes)

    first := mw._FreeSnapshotDir()
    T.NotEqual(first, "", "폴더 이름을 만들지 못했습니다")
    DirCreate(first)
    second := mw._FreeSnapshotDir()
    T.NotEqual(second, first,
        "★ 이미 있는 폴더 이름을 또 줍니다. 먼저 뜬 한 벌이 지워집니다")
}
T.Case("★ 이미 쓰인 스냅샷 이름을 다시 주지 않는다", "MGR-29",
    CaseFreeSnapshotDirAvoidsAnExistingName)

CaseBodyOverwriteSnapshotsTheFileItself() {
    ; ★ 표에 적혀 있든 없든, 덮어쓸 그 파일은 반드시 뜬다.
    dir := NewDataDir()
    notes := []
    mw := OpenWindow(dir, notes, (text, title) => true)

    DirCreate(dir . "\templates")
    full := dir . "\templates\hand-made.html"
    FileAppend("<html>원래 본문</html>", full, "UTF-8")

    T.True(mw._WriteBodyHtml(full, "<html>고친 본문</html>", true), "쓰지 못했습니다")

    sets := AppPaths.SnapshotSets(dir)
    T.True(sets.Length >= 1, "한 벌을 남기지 않았습니다")
    T.NotEqual(FileExist(sets[1].Path . "\templates\hand-made.html"), "",
        "★ 덮어쓴 그 파일이 한 벌에 없습니다")
    T.Contains(CsvStore.ReadText(sets[1].Path . "\templates\hand-made.html"), "원래 본문",
        "★ 뜬 것이 고치기 전 내용이 아닙니다")
}
T.Case("★ 덮어쓰는 본문 파일 자체가 한 벌에 들어간다", "MGR-29",
    CaseBodyOverwriteSnapshotsTheFileItself)

ExitApp T.Summary()
