#Requires AutoHotkey v2.0

; ==============================================================================
; test_menu_editor.ahk - [메뉴 구성] 탭에서 고치고 적용하는 길 (ui/SettingsWindow · MenuTable · MenuDialogs)
;
; 표에 무엇이 보이는지는 test_menutableview, 무엇이 되는지는 test_menudraft 가 본다. 여기는 그 둘이 창에서
;   이어지는지와, 적용하지 않은 편집이 **말없이 사라지는 길이 없는지**를 디스크 · 알림 · 질문으로 본다.
; 창은 띄우지 않는다 (Show(false)). 실제 키 · 마우스 · 초점은 여기서 증명되지 않는다.
; ==============================================================================

#Include TestHarness.ahk
#Include ..\src\infra\AppPaths.ahk
#Include ..\src\infra\CsvStore.ahk
#Include ..\src\infra\WindowDriver.ahk
#Include ..\src\domain\Models.ahk
#Include ..\src\domain\ActionRegistry.ahk
#Include ..\src\domain\Catalog.ahk
#Include ..\src\domain\RecipientMigration.ahk
#Include ..\src\domain\EditSession.ahk
#Include ..\src\domain\TableDiff.ahk
#Include ..\src\domain\FirstSetup.ahk
#Include ..\src\domain\GroupDraft.ahk
#Include ..\src\domain\MenuDraft.ahk
#Include ..\src\domain\MenuTableView.ahk
#Include ..\src\domain\HtmlTidy.ahk
#Include ..\src\infra\FileHasher.ahk
#Include ..\src\infra\ExcelBridge.ahk
#Include ..\src\domain\WorkbookSchema.ahk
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
#Include ..\src\app\CandidateCheck.ahk
#Include ..\src\app\SettingsPublisher.ahk
#Include ..\src\app\WorkbookService.ahk
#Include ..\src\app\SnapshotRestore.ahk
#Include ..\src\app\SettingsSnapshots.ahk
#Include ..\src\app\SettingsChanges.ahk
#Include ..\src\ui\AskDialog.ahk
#Include ..\src\ui\ListDraw.ahk
#Include ..\src\ui\MenuTable.ahk
#Include ..\src\ui\GroupTable.ahk
#Include ..\src\ui\MenuDialogs.ahk
#Include ..\src\ui\SettingsWindow.ahk
#Include fixtures\CatalogFixture.ahk

T.Init("MenuEditor")

global SchemaDir := A_ScriptDir . "\..\docs\schema-examples"
global OpenWindows := []
; 시험 하나가 끝날 때마다 그 시험의 창을 닫는다. 창 하나가 컨트롤 130여 개라, 모아 두면 한 프로세스의 창 10,000개 한도에 닿는다.
Case_(title, id, fn) => T.Case(title, id, () => WithWindows(fn))
WithWindows(fn) {
    try
        fn()
    finally {
        for mw in OpenWindows
            try mw.Destroy()
        OpenWindows.Length := 0
    }
}

; 예시 자료(사내용 도메인으로 바꾼 것)와 본문 파일이 있는 임시 설정 폴더
NewDir() {
    dir := T.TempDir()
    DirCreate(dir . "\bodies")
    loop files SchemaDir . "\*.tsv"
        CsvStore.WriteTextAtomic(dir . "\" . A_LoopFileName, StrReplace(CsvStore.ReadText(A_LoopFileFullPath), "@corp.example", "@corp.internal"))
    repo := Repository(dir)
    repo.Load()
    for bod in repo.Parts().Bodies
        CsvStore.WriteTextAtomic(dir . "\bodies\" . bod.FileName, "<html><body><p>본문</p></body></html>")
    return dir
}

; 창 하나와 그 창이 한 말 · 물은 말. Answer: 확인 창에 할 답 (함수면 불러 본다)
class Desk {
    __New(dir, extra := "") {
        this.Dir := dir
        this.Notes := []
        this.Asked := []
        this.Answer := true
        this.Texts := ""            ; 글자 묻는 창의 답
        this.Rename := ""           ; 1단 이름 창의 답
        this.Applied := 0
        repo := Repository(dir)
        repo.Load()
        deps := { Repo: repo, DataDir: dir, Clip: "", Shell: ""
            , OnApplied: (*) => this.Applied++
            , Notify: (text) => this.Notes.Push(text)
            , Confirm: (text, title) => this._Say(text)
            , Prompt: (title, fields) => this.Texts
            , AskRename: (draft, seq, current) => this.Rename }
        if IsObject(extra) {
            for name, value in extra.OwnProps()
                deps.%name% := value
        }
        this.W := SettingsWindow(deps)
        this.W.Show(false)
        OpenWindows.Push(this.W)
    }
    _Say(text) {
        this.Asked.Push(text)
        return HasMethod(this.Answer) ? this.Answer.Call(text) : this.Answer
    }
    Last => this.Notes.Length ? this.Notes[this.Notes.Length] : ""
    ; 표에서 칸 하나를 고친다 (연다 -> 적는다 -> 확정)
    Type(row, name, text) {
        tbl := this.W.Table
        T.True(tbl.BeginEdit(row, MenuTableView.ColumnIndex(name)), "칸이 열리지 않았습니다: " . name)
        tbl._ed.Value := text
        tbl.CommitEdit()
    }
    Cell(row, name) => this.W.Draft.CellText(this.W.Table.Seq, row, name)
}

Tables(dir) {
    out := ""
    for name in AppPaths.NewTables
        out .= CsvStore.ReadText(dir . "\" . name) . "`n--`n"
    return out
}
Fresh(dir) {
    repo := Repository(dir)
    repo.Load()
    return repo.Parts()
}

; ------------------------------------------------------------------------------
; 1. 고치고 적용한다
; ------------------------------------------------------------------------------

CaseEditApplyWritesTheTable() {
    dir := NewDir(), d := Desk(dir), before := Tables(dir)
    T.False(d.W._btnApply.Enabled, "고친 것이 없는데 [적용] 이 켜져 있습니다")
    d.Type(1, "level2", "새 이름")
    T.Equal(Tables(dir), before, "★ [적용] 전에 파일이 바뀌었습니다")
    T.True(d.W._btnApply.Enabled)
    T.True(d.W._tabMarks.Has(1), "탭 제목에 * 가 없습니다")
    T.Contains(d.W.MenuNoteText, "고친 칸 1")
    d.W._ApplyMenus()
    T.Equal(d.Asked.Length, 1, "차이를 보여 주고 묻지 않았습니다")
    T.Contains(d.Asked[1], "새 이름", "★ 확인 창이 무엇이 바뀌는지 보이지 않습니다")
    T.Equal(Fresh(dir).Menus[1].Level2, "새 이름", "적용했는데 파일에 없습니다: " . d.Last)
    T.Contains(d.Last, "적용했습니다")
    T.Equal(d.Applied, 1, "★ 전달 기능에 알리지 않았습니다")
    T.False(d.W.Draft.IsDirty(), "적용한 뒤에도 바꾼 것이 남아 있습니다")
    T.False(d.W._tabMarks.Has(1)), T.Equal(d.W.MenuNoteText, "")
    T.True(AppPaths.SnapshotSets(dir).Length >= 1, "적용하기 직전의 자동 백업이 없습니다")
    ; 이어서 한 번 더: 새 사본이 새 기준 위에 있다
    d.Type(2, "level2", "둘째")
    d.W._ApplyMenus()
    T.Equal(Fresh(dir).Menus[2].Level2, "둘째", "★ 두 번째 적용이 되지 않습니다: " . d.Last)
}
Case_("★ 칸을 고치고 [적용] 하면 표에 기록되고 전달 기능에 알린다", "MED-01", CaseEditApplyWritesTheTable)

CaseOpenCellIsCommittedBeforeApply() {
    dir := NewDir(), d := Desk(dir)
    tbl := d.W.Table
    tbl.BeginEdit(1, MenuTableView.ColumnIndex("level2"))
    T.True(d.W._btnApply.Enabled, "★ 고치는 중에 [적용] 이 꺼져 있으면 눌러도 아무 일이 없습니다")
    tbl._ed.Value := "열린 칸"
    d.W._ApplyMenus()
    T.Equal(Fresh(dir).Menus[1].Level2, "열린 칸", "★ 확정하지 않은 칸이 적용에서 빠졌습니다")
}
Case_("★ 열려 있던 칸은 확정하고 적용한다", "MED-01", CaseOpenCellIsCommittedBeforeApply)

CaseDecliningApplyKeepsTheDraft() {
    dir := NewDir(), d := Desk(dir), before := Tables(dir)
    d.Type(1, "level2", "새 이름")
    d.Answer := false
    d.W._ApplyMenus()
    T.Equal(Tables(dir), before, "★ [아니요] 인데 기록했습니다")
    T.Equal(d.Cell(1, "level2"), "새 이름", "★ [아니요] 를 눌렀더니 고친 것이 사라졌습니다")
}
Case_("★ 확인 창에서 [아니요] 면 파일도 편집도 그대로다", "MED-01", CaseDecliningApplyKeepsTheDraft)

CaseWrongCellBlocksApply() {
    dir := NewDir(), d := Desk(dir), before := Tables(dir)
    d.Type(3, "to_groups", "kim@corp.internal")
    T.Contains(d.W.MenuNoteText, "주소는 옆의", "틀린 칸을 고른 채인데 까닭을 말하지 않습니다")
    d.W._ddLevel.Value := 2, d.W._OnLevelPicked()
    T.Equal(d.W.Table.Seq, "2")
    T.Contains(d.W.MenuNoteText, "틀린 칸 1개", "다른 누름 횟수로 가면 틀린 칸이 잊힙니다")
    d.W._ApplyMenus()
    T.Equal(d.Asked.Length, 0, "★ 틀린 칸이 있는데 적용할지 물었습니다")
    T.Equal(Tables(dir), before)
    T.Contains(d.Last, "틀린 칸이 1개", "★ 까닭의 수를 칸의 수로 셉니다")
    T.Contains(d.Last, "03번 줄")
    T.Equal(d.W.Table.Seq, "1", "틀린 칸이 있는 누름 횟수로 가지 않았습니다")
    T.Equal(d.W.Table.FocusedRow(), 3, "틀린 줄로 가지 않았습니다")
    T.Contains(d.W.MenuNoteText, "주소는 옆의")
}
Case_("★ 틀린 칸이 있으면 적용하지 않고 그 칸으로 간다", "MED-02", CaseWrongCellBlocksApply)

CaseStaleDraftIsRefused() {
    dir := NewDir(), d := Desk(dir)
    d.Type(1, "level2", "늦은 편집")
    other := Desk(dir)
    other.Type(2, "level2", "먼저 적용")
    other.W._ApplyMenus()
    after := Tables(dir)
    d.W._ApplyMenus()
    T.Equal(Tables(dir), after, "★★ 그 사이 바뀐 설정을 옛 사본으로 덮었습니다")
    T.Contains(d.Last, "편집을 시작한 뒤에")
    T.Equal(d.Cell(1, "level2"), "늦은 편집", "거절했는데 편집이 사라졌습니다")
}
Case_("★ 편집하는 사이 설정이 바뀌었으면 적용하지 않는다", "MED-02", CaseStaleDraftIsRefused)

CaseChangedBetweenShowAndYes() {
    dir := NewDir(), d := Desk(dir), other := Desk(dir)
    d.Type(1, "level2", "늦은 편집")
    d.Answer := (text) => (other.Type(2, "level2", "먼저 적용"), other.W._ApplyMenus(), true)
    d.W._ApplyMenus()
    parts := Fresh(dir)
    T.Equal(parts.Menus[2].Level2, "먼저 적용")
    T.NotEqual(parts.Menus[1].Level2, "늦은 편집", "★★ 보여 준 것과 다른 설정 위에 적용했습니다")
    T.False(InStr(d.Last, "적용했습니다") > 0, "적용하지 않았는데 했다고 말합니다: " . d.Last)
}
Case_("★ 확인 창을 보는 사이 설정이 바뀌었으면 적용하지 않는다", "MED-02", CaseChangedBetweenShowAndYes)

CaseBodyHtmlSaveKeepsDraftUsable() {
    dir := NewDir(), d := Desk(dir)
    d.Type(1, "level2", "먼저 고침")
    full := d.W._BodyFullPath(d.W._ses.Bodies[1].FileName)
    T.True(d.W._Changes().WriteBody(full, "<html><body>새 글</body></html>").Ok)
    d.W._RefreshBodyViews()
    T.Equal(d.Cell(1, "level2"), "먼저 고침", "★ 본문을 저장했더니 메뉴 편집이 사라졌습니다")
    d.W._ApplyMenus()
    T.Equal(Fresh(dir).Menus[1].Level2, "먼저 고침", "★ 본문 HTML 을 저장한 뒤 메뉴를 적용할 수 없습니다: " . d.Last)
}
Case_("★ 본문 HTML 을 저장해도 메뉴 편집은 남고 적용된다", "MED-02", CaseBodyHtmlSaveKeepsDraftUsable)

CasePendingBlocksApply() {
    dir := NewDir(), d := Desk(dir), before := Tables(dir)
    d.Type(1, "level2", "새 이름")
    CsvStore.WriteTextAtomic(SettingsPublisher.PendingPathFor(dir), "operationId`tx`n")
    d.W._ApplyMenus()
    T.Equal(Tables(dir), before, "★ 끝나지 않은 적용 위에 기록했습니다")
    T.Equal(d.Asked.Length, 0)
    T.Contains(d.Last, "다시 켜")
}
Case_("끝나지 않은 적용이 있으면 메뉴도 적용하지 않는다", "MED-02", CasePendingBlocksApply)

; ------------------------------------------------------------------------------
; 2. 적용하지 않은 편집이 사라지는 길은 모두 묻는다
; ------------------------------------------------------------------------------

CaseDiscardButton() {
    dir := NewDir(), d := Desk(dir), old := d.Cell(1, "level2")
    d.Type(1, "level2", "버릴 것")
    d.Answer := false
    d.W._DiscardEdits()
    T.Equal(d.Cell(1, "level2"), "버릴 것", "★ [아니요] 인데 버렸습니다")
    T.Contains(d.Asked[1], "고친 칸 1", "무엇이 사라지는지 말하지 않습니다")
    d.Answer := true
    d.W._DiscardEdits()
    T.Equal(d.Cell(1, "level2"), old)
    T.False(d.W._btnApply.Enabled)
}
Case_("★ [편집 취소] 는 묻고 버린다", "MED-03", CaseDiscardButton)

CaseCloseAsksFirst() {
    dir := NewDir(), d := Desk(dir), before := Tables(dir)
    d.Type(1, "level2", "닫으면 사라짐")
    d.Answer := false
    d.W._OnClose()
    T.True(d.W.IsOpen, "★ [아니요] 인데 창을 닫았습니다")
    T.Equal(d.Cell(1, "level2"), "닫으면 사라짐")
    T.False(d.W.IsBusy, "물은 뒤에 바쁜 채로 남았습니다")
    d.Answer := true
    d.W._OnClose()
    T.False(d.W.IsOpen)
    T.Equal(Tables(dir), before)
    ; 고친 것이 없으면 묻지 않는다
    e := Desk(dir)
    e.W._OnClose()
    T.Equal(e.Asked.Length, 0, "고친 것이 없는데 물었습니다")
    T.False(e.W.IsOpen)
}
Case_("★ 적용하지 않은 편집이 있으면 닫기 전에 묻는다", "MED-03", CaseCloseAsksFirst)

CaseImportAndRestoreAskFirst() {
    dir := NewDir(), d := Desk(dir, { Workbook: RefusingWorkbook() })
    d.Type(1, "level2", "남아야 함")
    d.Answer := false
    d.W._ImportFromExcel()
    T.Equal(d.Asked.Length, 1, "읽어오기 전에 묻지 않았습니다")
    T.Contains(d.Asked[1], "적용하지 않은 편집")
    d.W._RestoreSnapshot()
    T.Equal(d.Asked.Length, 2, "되돌리기 전에 묻지 않았습니다")
    T.Contains(d.Asked[2], "적용하지 않은 편집")
    T.Equal(d.Cell(1, "level2"), "남아야 함")
}
class RefusingWorkbook {
    ReadCandidate(path, useLang := "") {
        throw Error("★ [아니요] 인데 통합문서를 읽었습니다")
    }
}
Case_("★ 읽어오기 · 되돌리기도 적용하지 않은 편집이 있으면 먼저 묻는다", "MED-03", CaseImportAndRestoreAskFirst)

CaseConfirmDiscardIsBusyWhileAsking() {
    d := Desk(NewDir()), seen := ""
    T.True(d.W.ConfirmDiscard(), "고친 것이 없으면 바로 된다")
    T.Equal(d.Asked.Length, 0)
    d.W.Table.BeginEdit(1, MenuTableView.ColumnIndex("level2"))
    d.W.Table._ed.Value := "아직 열린 칸"
    d.Answer := (text) => (seen := d.W.IsBusy, false)
    T.False(d.W.ConfirmDiscard(), "★ 확정하지 않은 칸을 보지 않았습니다")
    T.True(seen, "★ 묻는 동안 다시 읽기를 또 받습니다")
    T.False(d.W.IsBusy)
}
Case_("★ 열린 칸도 적용하지 않은 편집으로 본다 (트레이 다시 읽기 · 종료)", "MED-03", CaseConfirmDiscardIsBusyWhileAsking)

CaseNoEditingWhileBusy() {
    d := Desk(NewDir())
    opened := ""
    d.W._Exclusive(() => (opened := d.W.Table.BeginEdit(1, 3)))
    T.False(opened, "★ 다른 일을 하는 도중에 칸이 열렸습니다")
}
Case_("다른 일을 하는 동안에는 칸이 열리지 않는다", "MED-03", CaseNoEditingWhileBusy)

; ------------------------------------------------------------------------------
; 3. 누름 횟수 · 1단 이름
; ------------------------------------------------------------------------------

CaseLevels() {
    dir := NewDir(), d := Desk(dir), n := d.W._seqList.Length
    d.Texts := ["바꾼 이름"]
    d.W._RenameLevel()
    T.Contains(d.W._ddLevel.Text, "바꾼 이름")
    d.Texts := ["새 단계"]
    d.W._AddLevel()
    T.Equal(d.W._seqList.Length, n + 1)
    T.Equal(d.W.Table.Seq, String(n + 1), "더한 누름 횟수를 보이지 않습니다")
    T.Equal(d.W.Table.RowCount, 0)
    d.W.Table.AddRow()
    d.W.Table.CancelEdit()
    T.Equal(d.W.Table.RowCount, 1, "빈 누름 횟수에 줄을 더할 수 없습니다")
    ; 마지막이 아닌 것은 지울 수 없다
    d.W._PickSeq("1")
    d.W._DeleteLevel()
    T.Contains(d.Last, "마지막 누름 횟수")
    T.Equal(d.W._seqList.Length, n + 1)
    ; 줄이 있으면 묻고 지운다
    d.W._PickSeq(String(n + 1))
    d.Answer := false
    d.W._DeleteLevel()
    T.Equal(d.W._seqList.Length, n + 1, "★ [아니요] 인데 지웠습니다")
    d.Answer := true
    d.W._DeleteLevel()
    T.Equal(d.W._seqList.Length, n)
    d.W._ApplyMenus()
    T.Equal(Fresh(dir).Levels[1].Name, "바꾼 이름", d.Last)
}
Case_("누름 횟수: 이름 바꾸기 · 추가 · 마지막만 삭제", "MED-04", CaseLevels)

CaseRenameLevel1() {
    dir := NewDir(), d := Desk(dir)
    old := d.Cell(1, "level1")
    d.Rename := { Old: old, New: "새 1단", All: false }
    d.W._RenameLevel1()
    T.Equal(d.Cell(1, "level1"), "새 1단")
    T.Contains(d.W._orderLine.Value, "새 1단 ›")
    ; 창에 보이는 범위와 까닭 (순수 함수)
    ko := Lang("ko"), dr := d.W.Draft
    T.False(MenuDialogs.RenameView(dr, "1", "새 1단", "", false, ko).CanApply, "빈 이름으로 바꿀 수 있습니다")
    T.Equal(MenuDialogs.RenameView(dr, "1", "새 1단", "", false, ko).Note, "", "아직 안 적은 것을 잘못이라고 합니다")
    good := MenuDialogs.RenameView(dr, "1", "새 1단", "또 다른 이름", false, ko)
    T.True(good.CanApply)
    T.Contains(good.Scope, "6줄")
    merge := MenuDialogs.RenameView(dr, "1", "새 1단", "Tools", false, ko)
    T.True(merge.CanApply)
    T.Contains(merge.Note, "합쳐집니다")
    T.False(MenuDialogs.RenameView(dr, "1", "새 1단", "[sep]", false, ko).CanApply, "★ 구분선 표시를 이름으로 받습니다")
}
Case_("1단 이름 바꾸기: 묶음이 함께 바뀌고 합쳐짐을 미리 말한다", "MED-04", CaseRenameLevel1)

; ------------------------------------------------------------------------------
; 4. 본문 추가 · 삭제
; ------------------------------------------------------------------------------

CaseAddBody() {
    dir := NewDir(), d := Desk(dir), n := d.W.BodyRowCount
    d.Texts := ["BODY9", "아홉째"]
    d.W._AddBody()
    T.Equal(d.W.BodyRowCount, n + 1)
    T.Equal(FileExist(dir . "\bodies\body9.html"), "", "★ [적용] 전에 파일을 만들었습니다")
    T.True(IsObject(d.W._SelectedNewBody()), "더한 본문이 골라져 있지 않습니다")
    d.W._EditBodyHtml()
    T.Contains(d.Last, "아직 적용하지 않았습니다", "★ 적용 전 본문의 HTML 을 고치게 합니다")
    ; 표에서 바로 고를 수 있다
    spec := d.W.Draft.CellSpec("1", 1, "run")
    T.True(T.Join(spec.Choices, "|") ~= "i)BODY9", "입력/실행 칸에서 새 본문을 고를 수 없습니다")
    d.W._ApplyMenus()
    T.Contains(d.Asked[d.Asked.Length], "body9.html", "새로 만들 파일을 말하지 않습니다")
    T.True(FileExist(dir . "\bodies\body9.html") != "", "적용했는데 본문 파일이 없습니다: " . d.Last)
    T.False(IsObject(d.W._SelectedNewBody()))
    ; 이미 있는 ID
    d.W._AddBody()
    T.Equal(d.W.BodyRowCount, n + 1, "★ 같은 ID 의 본문이 둘이 됩니다")
    T.NotEqual(d.Last, "")
}
Case_("★ 본문 추가: 파일은 [적용] 때 만들고 그 전에는 HTML 을 고치지 못한다", "MED-05", CaseAddBody)

CaseAddBodyWithExistingFile() {
    dir := NewDir(), d := Desk(dir), n := d.W.BodyRowCount
    file := dir . "\bodies\body9.html"
    CsvStore.WriteTextAtomic(file, "<p>전에 있던 글</p>")
    d.Texts := ["BODY9", ""]
    d.Answer := false
    d.W._AddBody()
    T.Equal(d.W.BodyRowCount, n, "★ [아니요] 인데 본문을 더했습니다")
    T.False(d.W.Draft.IsDirty())
    d.Answer := true
    d.W._AddBody()
    T.Contains(d.Asked[d.Asked.Length], file)
    ; 쓰기로 한 파일이 그 사이 바뀌었으면 다시 묻고, [아니요] 면 적용하지 않는다
    CsvStore.WriteTextAtomic(file, "<p>그 사이 길게 바뀐 글 그 사이 길게 바뀐 글</p>")
    before := Tables(dir), asked := d.Asked.Length
    d.Answer := false
    d.W._ApplyMenus()
    T.Equal(d.Asked.Length, asked + 1)
    T.Contains(d.Asked[d.Asked.Length], "바뀌었습니다", "★ 달라진 파일을 다시 묻지 않습니다")
    T.Equal(Tables(dir), before)
    d.Answer := true
    d.W._ApplyMenus()
    T.Equal(Fresh(dir).Bodies.Length, n + 1, d.Last)
    T.Contains(CsvStore.ReadText(file), "길게 바뀐 글", "★ 있던 파일을 빈 파일로 덮었습니다")
}
Case_("★ 같은 이름의 HTML 이 있으면 쓸지 묻고 덮지 않는다", "MED-05", CaseAddBodyWithExistingFile)

CaseDeleteBody() {
    dir := NewDir(), d := Desk(dir), n := d.W.BodyRowCount
    d.W._DeleteBody()
    T.Equal(d.W.BodyRowCount, n, "★ 메뉴가 쓰는 본문을 지웠습니다")
    T.NotEqual(d.Last, "", "왜 못 지우는지 말하지 않습니다")
    d.Texts := ["BODY9", ""]
    d.W._AddBody()
    d.W._DeleteBody()
    T.Equal(d.W.BodyRowCount, n)
    T.False(d.W.Draft.IsDirty(), "더했다 지우면 바뀐 것이 없어야 합니다")
}
Case_("본문 삭제: 쓰는 본문은 거절하고, 더했던 것은 되돌린다", "MED-05", CaseDeleteBody)

; ------------------------------------------------------------------------------
; 5. 통합문서의 상태 (앱에서 고친 뒤)
; ------------------------------------------------------------------------------

CaseWorkbookStateAfterAppEdit() {
    dir := NewDir(), d := Desk(dir), ch := d.W._Changes(), book := ch.WorkbookPath()
    d.Type(1, "level2", "앱에서 고침")
    d.W._ApplyMenus()
    T.Equal(SettingsPublisher().ReadApplied(dir)["source.kind"], "app")
    T.NotEqual(ch.WorkbookApplyState(), "edited", "통합문서가 없는데 옛 내용이라고 합니다")
    SplitPath(book, , &bookDir)
    DirCreate(bookDir)
    CsvStore.WriteTextAtomic(book, "old workbook")
    T.Equal(ch.WorkbookApplyState(), "edited")
    T.Contains(SettingsWindow.StatusLine(d.W._ses.Validate(), 0, 0, "edited"), "`n")
    ; 그 뒤에 통합문서가 지금 설정과 같다고 확인했으면 더는 옛것이 아니다
    SettingsPublisher().MarkWorkbookChecked(dir, FileHasher.Sha256(book))
    T.Equal(ch.WorkbookApplyState(), "applied", "★ 새로 확인한 통합문서를 옛것이라고 합니다")
    CsvStore.WriteTextAtomic(book, "edited in excel")
    T.Equal(ch.WorkbookApplyState(), "changed")
    ; 또 앱에서 고치면 다시 옛것이다
    d.Type(1, "level2", "또 고침")
    d.W._ApplyMenus()
    T.Equal(ch.WorkbookApplyState(), "edited")
}
Case_("★ 앱에서 고친 뒤 통합문서는 옛 내용이고, 확인하면 풀린다", "MED-06", CaseWorkbookStateAfterAppEdit)

; ------------------------------------------------------------------------------
; 6. 표 컨트롤 (키 · 색 · 자리)
; ------------------------------------------------------------------------------

CaseKeys() {
    d := Desk(NewDir()), tbl := d.W.Table, lv := tbl.Control.Hwnd
    tbl.FocusCell(1, MenuTableView.ColumnIndex("level2"))
    T.Equal(tbl._OnKey(0x0D, 0, 0x100, lv), 0, "Enter 를 창에 넘겼습니다")
    T.True(tbl.IsEditing)
    tbl._ed.Value := "버릴 글"
    tbl._OnKey(0x1B, 0, 0x100, tbl._ed.Hwnd)
    T.False(tbl.IsEditing), T.True(d.W.IsOpen, "★ 칸에서 누른 Esc 가 창을 닫았습니다")
    T.False(d.W.Draft.IsDirty(), "Esc 인데 확정했습니다")
    first := d.Cell(1, "level2")
    tbl._OnKey(0x28, 0, 0x104, lv)
    T.Equal(d.Cell(2, "level2"), first, "Alt+↓ 로 옮겨지지 않았습니다")
    tbl._OnKey(0x26, 0, 0x104, lv)
    T.False(d.W.Draft.IsDirty(), "제자리로 옮겼는데 바뀐 것이 있습니다")
    tbl._OnKey(0x20, 0, 0x100, lv)
    T.Equal(d.Cell(1, "enabled"), "0", "Space 로 꺼지지 않았습니다")
    n := tbl.RowCount
    tbl._OnKey(0x2E, 0, 0x100, lv)
    T.Equal(tbl.RowCount, n - 1, "Delete 로 지워지지 않았습니다")
    T.Equal(tbl._OnKey(0x0D, 0, 0x100, d.W._btnApply.Hwnd), "", "★ 다른 컨트롤의 Enter 를 가로챘습니다")
    tbl.FocusCell(1, 1)
    tbl._OnKey(0x25, 0, 0x100, lv)
    T.Equal(tbl._lastCol, 1, "왼쪽 끝을 넘었습니다")
    tbl._OnKey(0x27, 0, 0x100, lv)
    T.Equal(tbl._lastCol, 2)
}
Case_("★ 표의 키: Enter · Esc · Alt+화살표 · Space · Delete · 좌우", "MED-07", CaseKeys)

CaseClickUsesThePressedSpot() {
    d := Desk(NewDir()), tbl := d.W.Table
    rc := Buffer(16, 0)
    SendMessage(0x100E, 2, rc.Ptr, tbl.Control)                     ; 3번 줄의 자리
    note := Buffer(3 * A_PtrSize + 48, 0)                           ; NMITEMACTIVATE
    NumPut("Int", tbl._ColumnRight(9) + 10, "Int", NumGet(rc, 4, "Int") + 5, note, 3 * A_PtrSize + 20)
    tbl._Remember(note.Ptr)
    tbl._OnClick()                                                  ; 마우스는 다른 데 있다
    T.Equal(d.Cell(3, "enabled"), "0", "★ 누른 자리가 아니라 지금 마우스 자리를 봅니다")
    T.Equal(d.Cell(2, "enabled"), "1")
}
Case_("★ 누른 순간의 자리로 칸을 찾는다 (마우스가 이미 떠났어도)", "MED-07", CaseClickUsesThePressedSpot)

CaseMoveByNumberAndSeparator() {
    d := Desk(NewDir()), tbl := d.W.Table
    first := d.Cell(1, "level2"), n := tbl.RowCount
    tbl.BeginEdit(1, 1), tbl._ed.Value := "3", tbl.CommitEdit()
    T.Equal(d.Cell(3, "level2"), first, "순서 칸의 번호로 옮겨지지 않았습니다")
    T.Equal(tbl.FocusedRow(), 3, "옮긴 줄을 따라가지 않습니다")
    tbl.AddSeparator()
    T.Equal(tbl.RowCount, n + 1)
    tbl.BeginEdit(4, MenuTableView.ColumnIndex("to_groups"))
    T.False(tbl.IsEditing)
    T.Contains(d.W.MenuNoteText, "구분선", "왜 안 열리는지 말하지 않습니다")
}
Case_("순서 번호로 옮기고, 구분선 칸은 열리지 않는 까닭을 말한다", "MED-07", CaseMoveByNumberAndSeparator)

CaseCellColors() {
    row(over) {
        one := { IsSeparator: false, IsOff: false, GrayLevel1: false, Used: [], Changed: [], Errors: [] }
        loop MenuTableView.Columns.Length
            one.Used.Push(true), one.Changed.Push(false), one.Errors.Push("")
        over.Call(one)
        return one
    }
    paper(one, col, picked := false) => MenuTable.CellColor(one, col, picked).Paper
    plain := row((*) => 0)
    T.Equal(paper(plain, 3), MenuTable.Paper)
    T.Equal(paper(plain, 3, true), MenuTable.PickedPaper)
    edited := row((o) => o.Changed[3] := true)
    T.Equal(paper(edited, 3, true), MenuTable.EditedPaper, "★ 고른 줄에서 고친 칸이 안 보입니다")
    wrong := row((o) => (o.Changed[3] := true, o.Errors[3] := "까닭"))
    T.Equal(paper(wrong, 3, true), MenuTable.WrongPaper, "★ 고른 줄에서 틀린 칸이 안 보입니다")
    T.Equal(paper(row((o) => o.Used[5] := false), 5), MenuTable.UnusedPaper)
    T.Equal(MenuTable.CellColor(row((o) => o.GrayLevel1 := true), 2).Ink, MenuTable.RepeatInk)
}
Case_("★ 칸 색: 틀림 > 고침 > 고른 줄 > 나머지", "MED-07", CaseCellColors)

CaseNothingStickOut() {
    for code in ["ko", "en", "pl"] {
        d := Desk(NewDir(), { Lang: Lang(code) })
        tx := 0, ty := 0, tw := 0, th := 0
        d.W._tab.GetPos(&tx, &ty, &tw, &th)
        for hwnd, ctl in d.W._gui {
            x := 0, y := 0, w := 0, h := 0
            ctl.GetPos(&x, &y, &w, &h)
            if (ctl.Hwnd = d.W._tab.Hwnd || !w)
                continue
            T.True(x + w <= tx + tw, code . ": 탭 밖으로 나갔습니다 [" . ctl.Type . " " . SubStr(ctl.Text, 1, 30) . "] " . (x + w) . " > " . (tx + tw))
        }
    }
}
Case_("어떤 컨트롤도 탭 오른쪽 밖으로 나가지 않는다", "MED-07", CaseNothingStickOut)

CaseDestroyDetachesKeys() {
    d := Desk(NewDir()), tbl := d.W.Table
    d.Type(1, "level2", "버림")
    d.W.Destroy()
    T.Equal(tbl._keys, "", "★ 닫은 창의 키 수신자가 남았습니다")
    T.Equal(tbl._OnKey(0x0D, 0, 0x100, 1), "")
    T.True(d.W.ConfirmDiscard(), "닫힌 창이 버릴지 묻습니다")
    T.Equal(d.Asked.Length, 0)
}
Case_("★ 창을 닫으면 키 수신자를 뗀다", "MED-07", CaseDestroyDetachesKeys)

CaseGroupsThatNeedAddresses() {
    dir := NewDir(), d := Desk(dir)
    T.Equal(d.W._groupNote.Value, "")
    n := d.W.GroupRowCount
    d.Type(1, "to_groups", "eRole1;새그룹")
    d.W._ApplyMenus()
    T.Equal(d.W.GroupRowCount, n + 1, "메뉴에 새로 적은 그룹이 그룹 탭에 없습니다: " . d.Last)
    T.Contains(d.W._groupNote.Value, "1개")
}
Case_("메뉴에 새로 적은 그룹은 그룹 탭에 (주소 필요) 로 보인다", "MED-08", CaseGroupsThatNeedAddresses)

; ------------------------------------------------------------------------------
; 7. 네온 검수에서 나온 경계
; ------------------------------------------------------------------------------

; 표 하나의 글자를 바꾼 설정 폴더
DirWith(table, change) {
    dir := NewDir()
    path := dir . "\" . table
    CsvStore.WriteTextAtomic(path, change(CsvStore.ReadText(path)))
    return dir
}

CaseDeclinedBodyThatMenusAlreadyName() {
    ; 꺼진 메뉴 줄이 아직 없는 본문 BODY9 를 가리키고, 같은 이름의 HTML 이 이미 있다
    dir := DirWith("menus_current.tsv", (t) => RTrim(t, "`r`n") . "`r`n1`t보관`t옛 줄`teRole1`t`t`t`tBODY9`tforward`t`t0`t`r`n")
    CsvStore.WriteTextAtomic(dir . "\bodies\body9.html", "<p>남의 글</p>")
    d := Desk(dir), n := d.W.Draft.Bodies().Length
    d.Texts := ["BODY9", ""]
    d.Answer := false
    d.W._AddBody()
    T.Equal(d.Notes.Length, 0, "거절했을 뿐인데 오류를 말합니다: " . d.Last)
    T.Equal(d.W.Draft.Bodies().Length, n, "★★ 쓰지 않겠다고 한 본문이 사본에 숨어 남았습니다")
    T.False(d.W.Draft.IsDirty())
}
Case_("★ 메뉴가 이미 가리키는 ID 여도 [아니요] 면 본문을 더하지 않는다", "MED-09", CaseDeclinedBodyThatMenusAlreadyName)

CaseRowsOnUnregisteredLevel() {
    dir := DirWith("menus_current.tsv", (t) => RTrim(t, "`r`n") . "`r`n99`t남은 것`t옛 줄`teRole1`t`t`t`tBODY1`tforward`t`t1`t`r`n")
    d := Desk(dir)
    d.W._PickSeq("99")
    T.Equal(d.W.Table.RowCount, 1, "전제: 표에 없는 번호의 줄이 보입니다")
    T.False(d.W._levelBtns.Row.Enabled, "★ 표에 없는 누름 횟수에 줄을 더하게 합니다")
    T.False(d.W._levelBtns.RowMenu.Enabled)
    d.W.Table.AddRow(), d.W.Table.AddSeparator()
    T.Equal(d.W.Table.RowCount, 1)
    d.W._PickSeq("1")
    T.True(d.W._levelBtns.Row.Enabled)
    ; 누름 횟수가 하나도 없는 설정
    e := Desk(DirWith("menuLevel_current.tsv", (t) => StrSplit(t, "`n")[1] . "`n"))
    e.W.Table.AddRow(), e.W.Table.AddSeparator()
    e.W._DeleteLevel(), e.W._RenameLevel1()
    T.False(e.W.Draft.IsDirty())
}
Case_("★ 등록되지 않은 누름 횟수 · 누름 횟수가 없는 설정에서 멈추지 않는다", "MED-09", CaseRowsOnUnregisteredLevel)

CaseBodyUsesFollowTheDraft() {
    d := Desk(NewDir())
    uses() {
        loop d.W._lvBody.GetCount()
            if (d.W._lvBody.GetText(A_Index, 1) = "BODY1")
                return Integer(d.W._lvBody.GetText(A_Index, 5))
    }
    was := uses()
    d.W.Table.FocusCell(1, 3), d.W.Table.DeleteSelected()
    d.W._GoToTab(SettingsWindow.TabBodies)
    T.Equal(uses(), was - 1, "★ 본문 탭의 쓰임이 편집한 메뉴를 따라오지 않습니다")
}
Case_("본문 탭의 쓰임은 편집 사본을 따라온다", "MED-09", CaseBodyUsesFollowTheDraft)

CaseSameNumberTwice() {
    dir := DirWith("menuLevel_current.tsv", (t) => RegExReplace(t, "`n", "`n1`t옛 이름`t0`r`n", , 1))
    d := Desk(dir)
    d.Texts := ["새 이름"]
    d.W._RenameLevel()
    T.Contains(d.W._ddLevel.Text, "새 이름", "★ 바꾼 이름이 아니라 꺼진 줄의 이름을 보입니다")
}
Case_("같은 번호가 둘이면 켜진 줄의 이름을 보인다", "MED-09", CaseSameNumberTwice)

CaseButtonsGoOffAgain() {
    d := Desk(NewDir()), tbl := d.W.Table
    tbl.BeginEdit(2, 1)
    T.True(d.W._btnApply.Enabled)
    tbl.CommitEdit()
    T.False(d.W._btnApply.Enabled, "★ 바꾼 것이 없는데 [적용] 이 켜진 채입니다 (순서)")
    d.Type(2, "level1", "[sep]")
    T.False(d.W._btnApply.Enabled, "★ 거절한 글인데 [적용] 이 켜진 채입니다")
    T.NotEqual(d.W.MenuNoteText, "", "왜 거절했는지 지워졌습니다")
}
Case_("바꾸지 않고 닫은 칸은 [적용] 을 켜 두지 않는다", "MED-09", CaseButtonsGoOffAgain)

CaseListCellsAndTab() {
    d := Desk(NewDir()), tbl := d.W.Table
    action := MenuTableView.ColumnIndex("action"), run := MenuTableView.ColumnIndex("run")
    tbl.BeginEdit(1, action)
    T.True(tbl._editing.IsList)
    T.Equal(SendMessage(0x157, 0, 0, tbl._dd), 1, "전제: 목록이 펼쳐집니다")           ; CB_GETDROPPEDSTATE
    tbl.CommitEdit()
    T.Equal(SendMessage(0x157, 0, 0, tbl._dd), 0, "★ 숨긴 목록이 펼쳐진 채 남습니다")
    tbl.BeginEdit(1, action)
    for i, choice in tbl._editing.Choices {
        if (choice = "pastesnippet")
            tbl._dd.Value := i
    }
    tbl.CommitEdit()
    T.Equal(d.Cell(1, "action"), "pastesnippet", "고른 동작이 들어가지 않았습니다")
    tbl.BeginEdit(1, MenuTableView.ColumnIndex("to_groups"))
    T.False(tbl.IsEditing, "★ 쓰지 않는 받는 사람 칸이 열립니다")
    ; 고르지 않고 닫으면 값이 그대로다
    was := d.Cell(1, "run")
    tbl.BeginEdit(1, run), tbl.CommitEdit()
    T.Equal(d.Cell(1, "run"), was)
    ; Tab 은 쓰지 않는 칸을 건너뛴다: 동작 -> 입력/실행
    tbl.BeginEdit(1, action)
    tbl._OnKey(0x09, 0, 0x100, tbl._dd.Hwnd)
    T.True(tbl.IsEditing), T.Equal(tbl._editing.Name, "run", "Tab 이 쓰지 않는 칸에서 멈춥니다")
    tbl.CancelEdit()
    ; 목록에 없는 값(지워진 본문)은 열었다 닫아도 그대로다
    e := Desk(DirWith("menus_current.tsv", (t) => StrReplace(t, "`tBODY1`t", "`tBODYX`t", , , 1)))
    e.W.Table.BeginEdit(1, run), e.W.Table.CommitEdit()
    T.Equal(e.Cell(1, "run"), "BODYX", "★ 열어 보기만 했는데 본문이 바뀌었습니다")
}
Case_("★ 고르기 칸과 Tab", "MED-09", CaseListCellsAndTab)

CaseLetGoStandsOnlyUntilTheNextEdit() {
    d := Desk(NewDir())
    T.True(d.W.ConfirmDiscard()), T.True(d.W.LetGoStands)
    d.Type(1, "level2", "답한 뒤에 고침")
    T.False(d.W.LetGoStands, "★ 묻지 않은 편집이 다시 읽기로 사라집니다")
    T.True(d.W.ConfirmDiscard()), T.True(d.W.LetGoStands)
    d.W.Table.BeginEdit(1, 3)
    T.False(d.W.LetGoStands, "★ 고치는 중인 칸이 다시 읽기로 사라집니다")
}
Case_("★ 버려도 된다는 답은 그 뒤에 고친 것에는 쓰이지 않는다", "MED-09", CaseLetGoStandsOnlyUntilTheNextEdit)

CaseKeepingEditsSurvivesQueuedReload() {
    d := Desk(NewDir())
    d.Type(1, "level2", "지킨 편집")
    d.Answer := (text) => (d.W.ShowReloaded(), false)       ; 묻는 동안 다시 그리라는 청이 왔다
    d.W._OnClose()
    T.True(d.W.IsOpen)
    T.Equal(d.Cell(1, "level2"), "지킨 편집", "★ 지키겠다고 했는데 다시 그리며 버렸습니다")
}
Case_("★ 닫기에서 [아니요] 로 지킨 편집은 미뤄 둔 다시 그리기에도 남는다", "MED-09", CaseKeepingEditsSurvivesQueuedReload)

CaseLanguageRestartAsksOnce() {
    for leaving in [false, true] {
        dir := NewDir(), restarts := 0
        st := SettingsStore(dir . "\settings.ini")
        st.Load()
        d := Desk(dir, { Settings: st, OnRestart: (*) => restarts++, Choose: (*) => 1 })
        d.Type(1, "level2", "사라질 것")
        for i, code in ["en", "pl"] {                        ; 지금과 다른 언어를 고른다
            if (d.W._langDD.Value != i + 1)
                d.W._langDD.Value := i + 1
        }
        d.W._UpdateSaveButton()
        T.True(d.W.SettingsDirty, "전제: 언어를 바꿨습니다")
        if leaving
            d.W._OnClose()
        else
            d.W._SaveSettings()
        n := 0
        for text in d.Asked
            n += InStr(text, "적용하지 않은 편집") ? 1 : 0
        T.Equal(n, 1, "★ 메뉴 편집이 사라진다는 말을 " . n . "번 했습니다 (닫기 " . leaving . ")")
        T.Equal(restarts, 1)
    }
}
Case_("★ 언어를 바꾼 다시 시작은 메뉴 편집이 사라진다는 것을 한 번 말한다", "MED-09", CaseLanguageRestartAsksOnce)

CaseNotesFitTheirBoxes() {
    for code in ["ko", "en", "pl"] {
        d := Desk(NewDir(), { Lang: Lang(code) }), ul := Lang(code)
        for one in [[d.W._groupNote, ul.Tr("settings.grpNeedsCount", 12, ul.Tr("settings.btnAddressAdd")), "s9"]
            , [d.W._menuNote, ul.Tr("settings.menuCounts", 12, 12, 12, 12) . ul.Tr("settings.menuCountsMore", 2, 2) . ul.Tr("settings.menuCountsGroups", 12), "s9"]
            , [d.W._grpCounts, ul.Tr("settings.grpCounts", 12) . ul.Tr("settings.grpCountsMenus"), "s9"]
            , [d.W._grpCounts, ul.Tr("settings.grpMenusOnly"), "s9"]] {
            x := 0, y := 0, w := 0, h := 0
            one[1].GetPos(&x, &y, &w, &h)
            g := Gui("-Caption"), g.SetFont(one[3], "Segoe UI")
            probe := g.Add("Text", "x0 y0 w" . w, one[2])
            px := 0, py := 0, pw := 0, ph := 0
            probe.GetPos(&px, &py, &pw, &ph)
            g.Destroy()
            T.True(ph <= h, code . ": 글이 칸에 안 들어갑니다 " . ph . " > " . h . " [" . SubStr(one[2], 1, 40) . "]")
        }
        g := Gui("-Caption"), g.SetFont("s9", "Segoe UI")
        for key in ["settings.bodyWaits", "settings.grpNeedsAddress"] {
            probe := g.Add("Text", , ul.Tr(key)), pw := 0
            probe.GetPos(, , &pw)
            lv := (key = "settings.bodyWaits") ? [d.W._lvBody, 5] : [d.W._lvGroup, 3]
            pw := Round(pw * A_ScreenDPI / 96)                  ; 열 폭은 실제 픽셀로 온다
            T.True(pw + 16 <= SendMessage(0x101D, lv[2], 0, lv[1]), code . ": 열보다 넓습니다 [" . ul.Tr(key) . "] " . (pw + 16))
        }
        g.Destroy()
    }
}
Case_("메뉴 · 그룹 탭의 안내 줄과 새 열에 세 언어가 들어간다", "MED-09", CaseNotesFitTheirBoxes)

; ------------------------------------------------------------------------------
; 8. 일부러 망가뜨려 보고 빈 곳을 채운 시험
; ------------------------------------------------------------------------------

CaseDraftOlderThanTheRepository() {
    ; 저장소는 새 설정을 다시 읽었는데 사본만 옛것이다 (파일 대조로는 잡히지 않는다)
    dir := NewDir(), d := Desk(dir)
    d.Type(1, "level2", "옛 사본의 편집")
    other := Desk(dir)
    other.Type(2, "level2", "새 설정"), other.W._ApplyMenus()
    d.W._repo.Reload()
    d.W._ApplyMenus()
    T.Contains(d.Last, "편집을 시작한 뒤에")
    T.Equal(Fresh(dir).Menus[2].Level2, "새 설정", "★★ 옛 사본이 새 설정을 덮었습니다")
}
Case_("★ 저장소보다 오래된 사본은 적용하지 않는다", "MED-10", CaseDraftOlderThanTheRepository)

CaseChangedAndChangedBack() {
    ; 그 사이 적용이 두 번 있어 파일은 처음과 같아졌다 - 적용 번호로 안다
    dir := NewDir(), other := Desk(dir)
    other.Type(2, "level2", "잠깐"), other.W._ApplyMenus()
    other.Type(2, "level2", "처음"), other.W._ApplyMenus()
    d := Desk(dir)
    d.Type(1, "level2", "편집")
    other.Type(2, "level2", "잠깐"), other.W._ApplyMenus()
    other.Type(2, "level2", "처음"), other.W._ApplyMenus()
    T.Equal(Fresh(dir).Menus[2].Level2, "처음", "전제")
    d.W._ApplyMenus()
    T.Contains(d.Last, "편집을 시작한 뒤에", "그 사이의 적용을 알아보지 못했습니다")
}
Case_("그 사이 바뀌었다 돌아온 것도 적용 번호로 안다", "MED-10", CaseChangedAndChangedBack)

CaseBodyFileChangesWhileApproving() {
    dir := NewDir(), d := Desk(dir), before := Tables(dir)
    d.Type(1, "level2", "편집")
    d.Answer := (text) => (FileDelete(dir . "\bodies\" . d.W._ses.Bodies[1].FileName), true)
    d.W._ApplyMenus()
    T.True(Tables(dir) = before, "★ 보여 준 뒤 본문 파일이 없어졌는데 그대로 적용했습니다: " . d.Last)
    T.Equal(d.Cell(1, "level2"), "편집")
}
Case_("★ 확인 창을 보는 사이 본문 파일이 없어지면 적용하지 않는다", "MED-10", CaseBodyFileChangesWhileApproving)

CaseDiscardDefaultsToNo() {
    dir := NewDir(), seen := []
    st := SettingsStore(dir . "\settings.ini")
    st.Load()
    d := Desk(dir, { Settings: st, OnRestart: (*) => 0, Confirm: ""
        , Choose: (text, title, labels, def, cancel) => (seen.Push(def . "/" . cancel), 2) })
    d.Type(1, "level2", "지킬 것")
    d.W._DiscardEdits()
    T.Equal(T.Join(seen, " "), "2/2", "★ Enter 한 번에 편집이 사라집니다")
    d.W._langDD.Value := (d.W._langDD.Value = 3) ? 4 : 3
    d.W._SaveSettings()
    T.Equal(T.Join(seen, " "), "2/2 2/2", "★ 다시 시작을 묻는 창의 Enter 가 편집을 버립니다")
    T.Equal(d.Cell(1, "level2"), "지킬 것")
}
Case_("★ 편집을 버리는 질문은 [아니요] 가 기본이다", "MED-10", CaseDiscardDefaultsToNo)

CaseUnreadableRecordBlocksEditing() {
    dir := NewDir(), a := Desk(dir)
    a.Type(1, "level2", "한 번 적용"), a.W._ApplyMenus()
    held := FileOpen(SettingsPublisher.AppliedPathFor(dir), "r-rwd")      ; 다른 프로그램이 쥐고 있다
    T.True(IsObject(held), "전제: 기록을 쥐었습니다")
    d := Desk(dir)
    T.False(d.W.Table.BeginEdit(1, 3), "★ 무엇 위에서 고치는지 모르는데 고치게 합니다")
    T.NotEqual(d.W.MenuNoteText, "", "왜 못 고치는지 말하지 않습니다")
    d.W._ApplyMenus()
    T.NotEqual(d.Last, "")
    held.Close()
}
Case_("★ 적용 기록을 읽지 못하면 고치기 전에 막고 말한다", "MED-10", CaseUnreadableRecordBlocksEditing)

CaseLeavingTheCellCommits() {
    d := Desk(NewDir()), tbl := d.W.Table
    tbl.BeginEdit(1, 3), tbl._ed.Value := "탭을 바꿈"
    d.W._GoToTab(SettingsWindow.TabGroups)
    T.Equal(d.Cell(1, "level2"), "탭을 바꿈", "★ 다른 탭으로 가면 고치던 칸이 사라집니다")
    tbl.BeginEdit(1, 3), tbl._ed.Value := "누름 횟수를 바꿈"
    d.W._ddLevel.Value := 2, d.W._OnLevelPicked()
    T.Equal(d.W.Draft.CellText("1", 1, "level2"), "누름 횟수를 바꿈", "★ 누름 횟수를 바꾸면 고치던 칸이 사라집니다")
}
Case_("★ 탭이나 누름 횟수를 바꾸면 고치던 칸을 확정한다", "MED-10", CaseLeavingTheCellCommits)

; ------------------------------------------------------------------------------
; 9. 네온 2라운드
; ------------------------------------------------------------------------------

; BODY9 (쓰는 메뉴 없음)를 더해 적용해 둔 설정
DirWithSpareBody() {
    dir := NewDir(), d := Desk(dir)
    d.Texts := ["BODY9", "예비"]
    d.W._AddBody(), d.W._ApplyMenus()
    T.True(FileExist(dir . "\bodies\body9.html") != "", "전제: 새 본문을 적용했습니다 " . d.Last)
    return dir
}
PickBody(d, id) {
    loop d.W._lvBody.GetCount() {
        if (d.W._lvBody.GetText(A_Index, 1) = id) {
            d.W._lvBody.Modify(0, "-Select"), d.W._lvBody.Modify(A_Index, "Select Focus")
            return A_Index
        }
    }
    return 0
}

CaseBodyPutBackAsItWas() {
    d := Desk(DirWithSpareBody())
    PickBody(d, "BODY9"), d.W._DeleteBody()
    T.Equal(PickBody(d, "BODY9"), 0, "전제: 지웠습니다 " . d.Last)
    d.Texts := ["BODY9", "예비"]
    d.W._AddBody()
    T.False(d.W.Draft.IsDirty(), "전제: 표가 처음과 같습니다")
    row := PickBody(d, "BODY9")
    T.True(row > 0)
    T.NotEqual(d.W._lvBody.GetText(row, 6), "적용 전", "★ 적용할 것이 없는데 적용 전이라며 HTML 을 막습니다")
    T.True(Integer(d.W._lvBody.GetText(row, 7)) > 0)
}
Case_("★ 지웠다 똑같이 다시 더한 본문은 바로 고칠 수 있다", "MED-11", CaseBodyPutBackAsItWas)

CaseFileAppearsBeforeApply() {
    dir := DirWithSpareBody()
    FileDelete(dir . "\bodies\body9.html")
    d := Desk(dir)
    PickBody(d, "BODY9"), d.W._DeleteBody()
    d.Texts := ["BODY9", "예비"]
    d.W._AddBody()
    T.True(d.W.Draft.IsDirty(), "전제: HTML 을 새로 만들어야 합니다")
    CsvStore.WriteTextAtomic(dir . "\bodies\body9.html", "<p>그 사이 생긴 글</p>")
    d.W._ApplyMenus()
    T.Contains(d.Last, "적용할 변경이 없습니다")
    T.False(d.W._btnApply.Enabled, "★ 적용할 것이 없는데 [적용] 이 켜진 채입니다")
    T.Contains(CsvStore.ReadText(dir . "\bodies\body9.html"), "그 사이 생긴 글")
}
Case_("적용 전에 HTML 이 생기면 쓸지 묻고 화면도 맞춘다", "MED-11", CaseFileAppearsBeforeApply)

CaseOnlyTheHtmlIsMissing() {
    ; 표는 그대로이고 잃어버린 HTML 만 다시 만든다 (설계 4.1)
    dir := DirWithSpareBody()
    FileDelete(dir . "\bodies\body9.html")
    d := Desk(dir)
    PickBody(d, "BODY9"), d.W._DeleteBody()
    d.Texts := ["BODY9", "예비"]
    d.W._AddBody(), d.W._ApplyMenus()
    T.True(FileExist(dir . "\bodies\body9.html") != "", "★ 잃어버린 HTML 을 만들지 않았습니다: " . d.Last)
    T.False(d.W.Draft.IsDirty())
}
Case_("표가 그대로여도 잃어버린 HTML 을 다시 만든다", "MED-11", CaseOnlyTheHtmlIsMissing)

CaseFolderSitsWhereTheBodyGoes() {
    dir := NewDir(), d := Desk(dir), before := Tables(dir)
    d.Texts := ["BODY9", ""]
    d.W._AddBody()
    DirCreate(dir . "\bodies\body9.html")
    d.W._ApplyMenus()
    T.Contains(d.Last, "body9.html")
    T.True(Tables(dir) = before, "★ 본문 파일을 만들 수 없는데 표를 적용했습니다")
    T.True(d.W.Draft.IsDirty(), "편집을 잃었습니다")
}
Case_("★ 본문 자리에 같은 이름의 폴더가 있으면 적용하지 않고 말한다", "MED-11", CaseFolderSitsWhereTheBodyGoes)

CaseOrderFollowsTheDraft() {
    d := Desk(NewDir()), tbl := d.W.Table, last := tbl.RowCount
    moved := d.Cell(1, "level2")
    d.Type(1, "order", "99999999999999999999")
    T.Equal(d.Cell(last, "level2"), moved, "★ 큰 수를 적으면 맨 끝으로 가야 합니다")
    d := Desk(NewDir())
    rev := d.W._editRev
    for text in ["99", "0", "", "가"]
        d.Type(last, "order", text)
    T.False(d.W.Draft.IsDirty())
    T.Equal(d.W._editRev, rev, "옮기지 않았는데 사본이 바뀐 것으로 셉니다")
}
Case_("순서 칸은 사본의 규칙대로 옮긴다", "MED-11", CaseOrderFollowsTheDraft)

CaseBlockedReasonIsVisibleOnTheBodyTab() {
    dir := NewDir(), a := Desk(dir)
    a.Type(1, "level2", "한 번 적용"), a.W._ApplyMenus()
    held := FileOpen(SettingsPublisher.AppliedPathFor(dir), "r-rwd")
    d := Desk(dir)
    d.W._GoToTab(SettingsWindow.TabBodies)
    d.W._AddBody()
    held.Close()
    T.NotEqual(d.Last, "", "★ 본문 탭에서 눌렀는데 아무 말이 없습니다")
}
Case_("★ 고칠 수 없는 까닭은 본문 탭에서도 보인다", "MED-11", CaseBlockedReasonIsVisibleOnTheBodyTab)

CaseStayingKeepsEditsToo() {
    ; 메뉴는 버려도 된다고 했지만 [일반] 탭 물음에서 [취소] 해 창이 남았다
    dir := NewDir()
    st := SettingsStore(dir . "\settings.ini")
    st.Load()
    d := Desk(dir, { Settings: st, OnRestart: (*) => 0, Choose: (*) => (d.W.ShowReloaded(), 3) })
    d.Type(1, "level2", "남은 편집")
    d.W._langDD.Value := (d.W._langDD.Value = 3) ? 4 : 3
    d.W._UpdateSaveButton()
    d.W._OnClose()
    T.True(d.W.IsOpen)
    T.Equal(d.Cell(1, "level2"), "남은 편집", "★ 창은 남았는데 편집이 말없이 사라졌습니다")
}
Case_("★ 닫기를 취소해 남은 창은 편집도 남긴다", "MED-11", CaseStayingKeepsEditsToo)

CaseRepairWindowApplies() {
    ; 복구용 창: 전달 기능이 없다
    dir := NewDir(), d := Desk(dir, { Running: () => 0, OnApplied: "" })
    d.Type(1, "level2", "고침"), d.W._ApplyMenus()
    T.Equal(Fresh(dir).Menus[1].Level2, "고침", d.Last)
    T.False(InStr(d.Last, "바로 적용됩니다") > 0, "★ 전달 기능이 없는데 바로 적용된다고 합니다")
}
Case_("전달 기능이 없는 복구 창에서도 적용한다", "MED-11", CaseRepairWindowApplies)

CaseForwardingDidNotTakeIt() {
    dir := NewDir(), d := Desk(dir, { OnApplied: Boom })
    Boom(*) {
        throw Error("얹기 실패")
    }
    d.Type(1, "level2", "고침"), d.W._ApplyMenus()
    T.Equal(Fresh(dir).Menus[1].Level2, "고침")
    T.Contains(d.Last, "얹기 실패", "★ 기록만 되고 돌지 않는데 말하지 않습니다")
    T.True(d.W.ActivationRequired)
    T.False(d.W.Draft.IsDirty())
}
Case_("★ 기록은 됐는데 전달 기능이 받지 못하면 따로 말한다", "MED-11", CaseForwardingDidNotTakeIt)

CaseEscapeOnlyLeavesTheCell() {
    d := Desk(NewDir())
    d.W.Table.BeginEdit(1, 3), d.W.Table._ed.Value := "버릴 글"
    d.W._OnEscape()
    T.True(d.W.IsOpen), T.False(d.W.Table.IsEditing)
    T.Equal(d.Asked.Length, 0), T.False(d.W.Draft.IsDirty(), "★ Esc 인데 고치던 글이 들어갔습니다")
    ; 창이 받는 Esc (WM_COMMAND · IDCANCEL)도 같은 길이다
    d.W.Table.BeginEdit(1, 3), d.W.Table._ed.Value := "버릴 글"
    SendMessage(0x111, 2, 0, d.W._gui)
    Sleep 50
    T.True(d.W.IsOpen, "★ 칸을 고치다 누른 Esc 가 창을 닫습니다"), T.False(d.W.Table.IsEditing)
    T.Equal(d.Asked.Length, 0), T.False(d.W.Draft.IsDirty())
}
Case_("고치는 중의 Esc 는 칸만 취소한다", "MED-11", CaseEscapeOnlyLeavesTheCell)

; ------------------------------------------------------------------------------
; 10. 네온 3라운드와 남은 빈 곳
; ------------------------------------------------------------------------------

CaseEveryReasonFits() {
    ; 실제 문구로 잰다. 가장 긴 까닭도 잘리지 않아야 한다 (한 글자로 재면 아무것도 증명하지 못한다)
    for code in ["ko", "en", "pl"] {
        d := Desk(NewDir(), { Lang: Lang(code) }), ul := Lang(code), n := 0
        x := 0, y := 0, w := 0, h := 0
        d.W._menuError.GetPos(&x, &y, &w, &h)
        g := Gui("-Caption"), g.SetFont("s9", "Segoe UI")
        for key in ["drNoTo", "drNotEmail", "drEmailInGroup", "drNoBody", "drHiddenBody", "drLockedBody", "drLevelOff", "drDupItem", "drNameLong", "drBadUrl", "drNameSep"] {
            text := ul.Tr("settings.menuErrors", 12, ul.Tr("settings.menuErrorAt", 12, "12", d.W.Table.ColumnTitle(3), ul.Tr("dom." . key, "someone.long.name@corp.internal", 12)))
            probe := g.Add("Text", "x0 y0 w" . w, text), ph := 0
            probe.GetPos(, , , &ph)
            T.True(ph <= h, code . ": 까닭이 잘립니다 " . ph . " > " . h . " [" . text . "]")
            n++
        }
        g.Destroy()
        T.Equal(n, 11)
    }
}
Case_("★ 틀린 칸의 까닭은 세 언어 모두 잘리지 않는다", "MED-12", CaseEveryReasonFits)

CaseReasonTakesTheHintPlace() {
    d := Desk(NewDir())
    T.False(d.W._menuError.Visible)
    d.Type(3, "to_groups", "kim@corp.internal")
    T.Contains(d.W._menuError.Value, "주소는 옆의")
    T.False(d.W._menuHint.Visible, "도움말과 까닭이 겹칩니다")
    d.W.Table.BeginEdit(3, MenuTableView.ColumnIndex("to_groups")), d.W.Table._ed.Value := "eRole1", d.W.Table.CommitEdit()
    T.Equal(d.W._menuError.Value, "")
}
Case_("틀린 칸이 있을 때만 까닭을 보인다", "MED-12", CaseReasonTakesTheHintPlace)

CaseTabStopsOnRefusal() {
    d := Desk(NewDir()), tbl := d.W.Table
    tbl.BeginEdit(1, 3), tbl._ed.Value := "[sep]"
    tbl._OnKey(0x09, 0, 0x100, tbl._ed.Hwnd)
    T.False(tbl.IsEditing, "★ 거절됐는데 다음 칸으로 넘어갑니다")
    T.Contains(d.W.MenuNoteText, "구분선", "★ 왜 거절했는지 지워졌습니다")
}
Case_("★ 거절한 글에서 Tab 을 누르면 까닭을 보이고 멈춘다", "MED-12", CaseTabStopsOnRefusal)

CaseBodyWithAnOffTwin() {
    ; 같은 ID 의 꺼진 줄이 있던 본문을 지웠다 다시 더했다 - 꺼진 줄은 함께 지워졌으므로 되돌린 것이 아니다
    for above in [true, false] {
        dir := DirWithSpareBody()
        path := dir . "\bodies_current.tsv"
        text := CsvStore.ReadText(path), twin := "BODY9`t옛것`told9.html`t`t0`r`n"
        CsvStore.WriteTextAtomic(path, above ? RegExReplace(text, "`n", "`n" . twin, , 1) : RTrim(text, "`r`n") . "`r`n" . twin)
        d := Desk(dir)
        PickBody(d, "BODY9"), d.W._DeleteBody()
        d.Texts := ["BODY9", "예비"]
        d.W._AddBody()
        n := 0
        loop d.W._lvBody.GetCount()
            n += (d.W._lvBody.GetText(A_Index, 1) = "BODY9") ? 1 : 0
        T.Equal(n, 1, "★ 지운 꺼진 줄이 목록에 되살아났습니다 (위 " . above . ")")
        T.True(d.W.Draft.IsDirty())
    }
}
Case_("★ 지운 꺼진 쌍둥이 본문은 되살아나지 않는다", "MED-12", CaseBodyWithAnOffTwin)

CaseWrongRowThatCannotBeShown() {
    dir := DirWith("menus_current.tsv", (t) => RTrim(t, "`r`n") . "`r`n0`t남은 것`t옛 줄`teRole1`t`t`t`tBODYX`tforward`t`t1`t`r`n")
    d := Desk(dir)
    d.W.Table.FocusCell(5, 3), d.Type(5, "level2", "고침")
    d.W._ApplyMenus()
    T.Contains(d.Last, "틀린 칸")
    for s in d.W._seqList
        T.NotEqual(String(s), "0", "전제: 고를 수 없는 번호입니다")
    T.Equal(d.W.Table.FocusedRow(), 5, "★ 틀린 줄이 아닌 엉뚱한 줄을 가리킵니다")
}
Case_("고를 수 없는 번호의 틀린 줄에서 엉뚱한 줄을 가리키지 않는다", "MED-12", CaseWrongRowThatCannotBeShown)

CaseRecipientsMovedWhileApproving() {
    ; ★ 확인 창을 보는 사이 전달 기능이 쓰는 설정이 바뀌었다: 보여 준 "받는 사람이 달라지는 메뉴" 가 더는 맞지 않는다
    dir := NewDir(), d := "", now := ""
    d := Desk(dir, { Running: () => now })
    now := d.W._repo.Parts()
    old := Fresh(dir)
    old.Menus[2].ToEmails := "someone.else@corp.internal"
    before := Tables(dir)
    d.Type(1, "level2", "편집")
    d.Answer := (text) => (now := PartsOf(old), true)
    d.W._ApplyMenus()
    T.True(Tables(dir) = before, "★★ 보여 준 것과 다른 차이를 적용했습니다: " . d.Last)
    T.Equal(d.Cell(1, "level2"), "편집", "편집을 잃었습니다")
}
PartsOf(ses) => { Levels: ses.Levels, Groups: ses.Groups, Bodies: ses.Bodies, Menus: ses.Menus }
Case_("★★ 보여 준 차이가 그 사이 달라지면 적용하지 않는다", "MED-12", CaseRecipientsMovedWhileApproving)

CaseRepositoryGroupsWin() {
    ; 전달 기능은 옛 그룹 주소를 쥐고 있다 (얹기만 실패했다). 메뉴 적용이 그것을 파일에 되돌려 쓰면 안 된다
    dir := NewDir(), path := dir . "\emailGroup_current.tsv"
    old := PartsOf(Fresh(dir))
    CsvStore.WriteTextAtomic(path, StrReplace(CsvStore.ReadText(path), "@corp.internal", "@new.internal"))
    d := Desk(dir, { Running: () => old })
    d.Type(1, "level2", "편집"), d.W._ApplyMenus()
    T.Equal(Fresh(dir).Menus[1].Level2, "편집", "전제: 적용했습니다 " . d.Last)
    T.False(InStr(CsvStore.ReadText(path), "@corp.internal") > 0, "★★ 옛 그룹 주소를 되돌려 썼습니다")
}
Case_("★★ 메뉴 적용은 저장소의 그룹 주소를 지킨다", "MED-12", CaseRepositoryGroupsWin)

; ------------------------------------------------------------------------------
; 11. 네온 4라운드
; ------------------------------------------------------------------------------

CaseTwoNewBodiesOneFile() {
    ; ★ 본문 ID 는 영문 대소문자만 무시하고 견주는데 파일 이름은 폴란드어 글자까지 소문자로 만든다: 두 ID 가 파일 하나를 가리킨다
    dir := NewDir(), d := Desk(dir)
    for id in ["ŁÓDŹ", "łódź"] {
        d.Texts := [id, ""]
        d.W._AddBody()
    }
    T.Contains(d.Last, "이미 같은 HTML 파일", "같은 파일을 쓰는 본문을 더하게 합니다")
    T.Equal(d.W.Draft.Bodies().Length, 3)
    d.W._ApplyMenus()
    T.False(SettingsPublisher.HasPending(dir), "★★ 설정 적용이 도중에 멈춰 앞으로 아무것도 적용할 수 없습니다: " . d.Last)
    d.W.Table.FocusCell(1, 3)
    d.W._StartDraft(), d.W.RefreshTables()
    d.Type(1, "level2", "그 뒤의 편집"), d.W._ApplyMenus()
    T.Equal(Fresh(dir).Menus[1].Level2, "그 뒤의 편집", d.Last)
}
Case_("★★ 새 본문 둘이 같은 파일을 가리켜도 적용이 막히지 않는다", "MED-13", CaseTwoNewBodiesOneFile)

CaseNewBodyOnAPrefixedFile() {
    ; 이미 있는 본문이 bodies\team.html 이라고 적어 두었다 - team.html 과 같은 파일이다
    dir := DirWith("bodies_current.tsv", (t) => RTrim(t, "`r`n") . "`r`nBODY8`t팀`tbodies\team.html`t`t1`r`n")
    CsvStore.WriteTextAtomic(dir . "\bodies\team.html", "<p>팀</p>")
    d := Desk(dir), n := d.W.Draft.Bodies().Length
    d.Texts := ["TEAM", ""]
    d.W._AddBody()
    T.Contains(d.Last, "BODY8", "★ 같은 파일을 쓰는 본문을 더하게 합니다")
    T.Equal(d.W.Draft.Bodies().Length, n)
}
Case_("★ bodies\ 를 붙여 적은 이름도 같은 파일로 본다", "MED-13", CaseNewBodyOnAPrefixedFile)

CaseDiscardShowsOneSetting() {
    ; 편집하는 사이 저장소가 새 설정을 읽었다 (다시 그리기는 편집을 지키려고 미뤘다). 편집을 버리면 모든 탭이 새 설정이다
    dir := NewDir(), d := Desk(dir)
    d.Type(1, "level2", "버릴 것")
    other := Desk(dir)
    other.Texts := ["BODY9", ""]
    other.W._AddBody(), other.W._ApplyMenus()
    d.W._repo.Reload()
    d.W._DiscardEdits()
    T.True(PickBody(d, "BODY9") > 0, "★ 메뉴 탭은 새 설정인데 본문 탭은 옛 설정입니다")
    T.False(d.W.Draft.IsDirty())
}
Case_("★ 편집을 버리면 모든 탭이 같은 설정을 보인다", "MED-13", CaseDiscardShowsOneSetting)

CaseLookalikeNumbersStayApart() {
    ; "01" 은 "1" 이 아니다: 남의 줄의 까닭을 보이지 않는다
    dir := DirWith("menus_current.tsv", (t) => RTrim(t, "`r`n") . "`r`n01`t남은 것`t`teRole1`t`t`t`tBODYX`tforward`t`t1`t`r`n")
    d := Desk(dir)
    d.W._PickSeq("1")
    for name in MenuTableView.Columns {
        d.W.Table.FocusCell(1, A_Index)
        T.False(SubStr(d.W._menuError.Value, 1, 4) != "틀린 칸" && d.W._menuError.Value != "", "★ 멀쩡한 칸에 다른 줄의 까닭이 보입니다: " . d.W._menuError.Value)
    }
    e := Desk(DirWith("menuLevel_current.tsv", (t) => StrSplit(t, "`n")[1] . "`n"))
    e.W._DeleteLevel()
    T.Contains(e.Last, "하나도 남지", "빈 번호를 말합니다: " . e.Last)
}
Case_("번호는 글자 그대로 견준다", "MED-13", CaseLookalikeNumbersStayApart)

CaseClosedTableHearsNoKeys() {
    ; 닫은 창의 표가 앱의 다른 창에서 누른 키를 계속 받으면, 없어진 컨트롤을 만지다 오류 창이 뜬다
    d := Desk(NewDir()), heard := 0
    d.W.Table.DefineProp("_OnKey", { Call: (*) => (heard++, "") })
    g := Gui("-Caption"), ed := g.Add("Edit", "w50")
    press() {
        PostMessage(0x100, 0x41, 0, ed)
        Sleep 60
    }
    press()
    T.True(heard > 0, "전제: 열려 있는 동안에는 키를 봅니다")
    d.W.Destroy()
    heard := 0
    press()
    g.Destroy()
    T.Equal(heard, 0, "★ 닫은 표가 키를 계속 받습니다")
}
Case_("★ 창을 닫으면 표는 키를 더 받지 않는다", "MED-14", CaseClosedTableHearsNoKeys)

CaseTabChangeItselfCommits() {
    d := Desk(NewDir()), tbl := d.W.Table
    tbl.BeginEdit(1, 3), tbl._ed.Value := "확정"
    d.W._OnTabShown()
    T.False(tbl.IsEditing)
    T.Equal(d.Cell(1, "level2"), "확정")
}
Case_("탭이 바뀌었다는 알림만으로도 칸을 확정한다", "MED-14", CaseTabChangeItselfCommits)

CaseMissingBodyGoesUnderBodies() {
    dir := NewDir(), d := Desk(dir)
    T.Equal(d.W._BodyFullPath("none.html"), dir . "\bodies\none.html")
    T.Equal(d.W._BodyFullPath("bodies\none.html"), dir . "\bodies\none.html", "한 겹 더 넣습니다")
}
Case_("없는 본문 파일의 자리는 bodies 폴더 안이다", "MED-14", CaseMissingBodyGoesUnderBodies)

; ------------------------------------------------------------------------------
; 첫 세팅 (docs/design/menu-editor.md §2.8)
; ------------------------------------------------------------------------------

FirstDir(suffix := "_ko") {
    dir := T.TempDir() . "\UserSetting"
    return AppPaths.Prepare(dir, A_ScriptDir . "\..\templates\default_data" . suffix)
}

CaseFirstSetupOpensTheAddressCell() {
    for suffix in ["", "_ko", "_pl"] {
        d := Desk(FirstDir(suffix))
        T.True(d.W.NeedsFirstSetup, "★ 새로 설치한 설정을 첫 세팅으로 보지 않습니다 " . suffix)
        T.True(d.W.ShowFirstSetup(false), "주소 칸이 열리지 않았습니다")
        T.True(d.W.Table.IsEditing)
        T.Equal(d.W.Table._editing.Name, "to_emails")
        T.Equal(d.W.Table._editing.Row, 1)
        T.Contains(d.W._status.Value, "받는 사람 주소를 넣고 [적용]")
        d.W.Table.CancelEdit()
        T.False(d.W.HasUnappliedEdits(), "★ 열기만 했는데 고친 것으로 봅니다")
    }
}
Case_("★ 첫 세팅은 예시 줄의 주소 칸을 열어 준다", "ME-FS", CaseFirstSetupOpensTheAddressCell)

; 실제 시작과 같은 길: 닫힌 창에서 연다. 일하는 중인 창이면 앞으로만 가져온다.
ClosedWindow(dir) {
    repo := Repository(dir)
    repo.Load()
    win := SettingsWindow({ Repo: repo, DataDir: dir, Clip: "", Shell: "", Notify: (*) => 0 })
    OpenWindows.Push(win)
    return win
}
CaseFirstSetupFromAClosedWindow() {
    win := ClosedWindow(FirstDir())
    T.True(win.ShowFirstSetup(false))
    T.True(win.IsOpen && win.Table.IsEditing)
    win.Table.CancelEdit()
    win._inWork := true
    T.False(win.ShowFirstSetup(false), "★ 일하는 중인 창의 칸을 엽니다")
    win.Show(false, SettingsWindow.TabGroups)
    T.Equal(win._tab.Value, SettingsWindow.TabMenus, "★ 일하는 중인 창의 탭을 바꿉니다")
    win._inWork := false
    win.Show(false, SettingsWindow.TabGroups)
    T.Equal(win._tab.Value, SettingsWindow.TabGroups)
}
Case_("★ 첫 세팅은 닫힌 창에서 열리고, 일하는 창은 건드리지 않는다", "ME-FS", CaseFirstSetupFromAClosedWindow)

; 첫 세팅 문구가 더 급한 말(끝나지 않은 적용)을 가리지 않는다
CaseFirstSetupStatusYieldsToPending() {
    win := ClosedWindow(FirstDir())
    win.ShowFirstSetup(false)
    T.Contains(win._status.Value, "받는 사람 주소를 넣고")
    for state, shown in Map("pending", false, "changed", false, "unknown", true) {
        fake := { WorkbookApplyState: ((s, *) => s).Bind(state) }
        win.DefineProp("_Changes", { Call: ((f, *) => f).Bind(fake) })
        win.RefreshStatus()
        T.Equal(InStr(win._status.Value, "받는 사람 주소를 넣고") > 0, shown, "★ 상태 줄: " . state)
    }
    win.DeleteProp("_Changes")
}
Case_("★ 첫 세팅 문구는 끝나지 않은 적용을 가리지 않는다", "ME-FS", CaseFirstSetupStatusYieldsToPending)

; 만들다 실패한 창은 남지 않는다 - 남으면 업데이트가 "설정 창이 열려 있다" 로 영영 막힌다
Boom(*) {
    throw Error("boom")
}
CaseHalfBuiltWindowIsGone() {
    win := ClosedWindow(FirstDir())
    win.DefineProp("RefreshAll", { Call: Boom })
    T.Throws(() => win.ShowFirstSetup(false), "boom")
    T.False(win.IsOpen, "★ 반쯤 만든 창이 열린 것으로 남았습니다")
}
Case_("★ 만들다 실패한 설정 창은 남지 않는다", "ME-FS", CaseHalfBuiltWindowIsGone)

; 파일에는 적었는데 새로 읽지 못했다. 안내대로 [설정 다시 읽기] 를 누르면 "버릴까요?" 를 묻지 않아야 한다.
CaseSavedButNotLoadedDraftIsNotAsked() {
    d := Desk(NewDir())
    d.Type(1, "level2", "새 이름")
    T.True(d.W.HasUnappliedEdits())
    d.W._ShowPublished({ Ok: true, Activated: false, ActivateProblem: "x", Written: ["menus_current.tsv"], SnapshotName: "" })
    T.True(d.W.ActivationRequired)
    T.Contains(d.Last, "설정 다시 읽기")
    T.True(d.W.ConfirmDiscard())
    T.Equal(d.Asked.Length, 0, "★ 이미 기록한 편집을 버릴지 물어 다시 읽기를 막습니다")
    d.Type(1, "level2", "또 고침")
    T.True(d.W.HasUnappliedEdits(), "★ 그 뒤에 고친 것은 말없이 버립니다")
}
Case_("★ 기록됐지만 얹지 못한 편집은 다시 읽기를 막지 않는다", "ME-FS", CaseSavedButNotLoadedDraftIsNotAsked)

CaseFirstSetupFinishesWithOneAddress() {
    dir := FirstDir(), d := Desk(dir)
    d.W.ShowFirstSetup(false)
    d.W.Table._ed.Value := "kim@corp.internal"
    d.W._ApplyMenus()                       ; 고치던 칸은 [적용] 이 확정한다
    T.Equal(d.Asked.Length, 1, "확인은 한 번이어야 합니다")
    T.Contains(d.Asked[1], "kim@corp.internal", "★ 누구에게 전달되는지 보이지 않습니다")
    mrow := Fresh(dir).Menus[1]
    T.Equal(mrow.ToEmails . "|" . mrow.ToGroups, "kim@corp.internal|", "★ 자리 표시 그룹이 남아 전달이 막힙니다: " . d.Last)
    T.Contains(d.Last, "Win+Shift+Z → 전달 › 기본", "쓰는 법을 알리지 않습니다")
    T.False(d.W.NeedsFirstSetup, "★ 세팅을 마쳤는데 다음에 또 열립니다")
    T.False(d.W.ShowFirstSetup(false))
    T.False(InStr(d.W._status.Value, "받는 사람 주소를 넣고") > 0, "상태 줄이 첫 세팅에 머뭅니다")
    ; 두 번째 적용부터는 쓰는 법을 되풀이하지 않는다
    d.Type(1, "level2", "보고")
    d.W._ApplyMenus()
    T.Contains(d.Last, "적용했습니다")
    T.False(InStr(d.Last, "Win+Shift+Z") > 0, "★ 적용할 때마다 쓰는 법이 나옵니다")
}
Case_("★ 주소 하나와 확인 한 번으로 첫 세팅이 끝난다", "ME-FS", CaseFirstSetupFinishesWithOneAddress)

CaseFirstSetupLeavesOthersAlone() {
    win := ClosedWindow(NewDir())
    T.False(win.NeedsFirstSetup)
    T.False(win.ShowFirstSetup(false))
    T.False(win.IsOpen, "★ 쓰던 사람에게 첫 세팅 창을 엽니다")
    ; 주소 말고 다른 것만 고쳐 적용하면 아직 첫 세팅이다 - 다 됐다고 하지 않는다
    d := Desk(FirstDir())
    d.Type(1, "level2", "보고")
    d.W._ApplyMenus()
    T.Contains(d.Last, "적용했습니다")
    T.False(InStr(d.Last, "준비됐습니다") > 0, "★ 전달할 수 없는데 준비됐다고 합니다")
    T.True(d.W.NeedsFirstSetup)
}
Case_("★ 쓰던 설정에는 첫 세팅 창을 열지 않는다", "ME-FS", CaseFirstSetupLeavesOthersAlone)

; ------------------------------------------------------------------------------
; 12. [수신자 그룹] 탭: 그룹의 주소를 앱에서 고친다 (7묶음)
; ------------------------------------------------------------------------------

; 그룹 탭에서 그 그룹을 고른다 (사람이 목록을 누른 것과 같은 길)
PickGroupRow(d, gid) {
    d.W._GoToTab(SettingsWindow.TabGroups)
    T.True(d.W._PickGroup(gid), "목록에 그룹이 없습니다: " . gid)
    d.W._OnGroupPicked()
    T.Equal(d.W.Members.Seq, gid)
}
TypeMember(d, row, name, text) {
    tbl := d.W.Members
    T.True(tbl.BeginEdit(row, tbl.ColumnIndex(name)), "주소 칸이 열리지 않았습니다: " . name)
    tbl._ed.Value := text
    tbl.CommitEdit()
}
MailsOf(parts, gid) {
    out := []
    for one in parts.Groups {
        if (one.GroupId = gid)
            out.Push(one.Email)
    }
    return T.Join(out, " ")
}
; 그룹 목록의 한 줄 "인원 쓰임 표시"
ListRow(d, gid) {
    loop d.W._lvGroup.GetCount() {
        if (d.W._lvGroup.GetText(A_Index, 1) = gid)
            return d.W._lvGroup.GetText(A_Index, 2) . " " . d.W._lvGroup.GetText(A_Index, 3) . " " . d.W._lvGroup.GetText(A_Index, 4)
    }
    return ""
}

CaseChangeOnePerson() {
    dir := NewDir(), d := Desk(dir), before := Tables(dir)
    PickGroupRow(d, "eRole2")
    T.Equal(d.W.Members.RowCount, 1)
    T.False(d.W._grpBtns.Apply.Enabled, "고친 것이 없는데 [적용] 이 켜져 있습니다")
    TypeMember(d, 1, "email", "new.approver@corp.internal")
    T.Equal(Tables(dir), before, "★ [적용] 전에 파일이 바뀌었습니다")
    T.True(d.W._grpBtns.Apply.Enabled)
    d.W._GoToTab(SettingsWindow.TabMenus)       ; 안 보이는 탭의 단추는 AHK 가 꺼 둔다 - 탭을 열고 본다
    T.True(d.W._btnApply.Enabled, "★ 그룹만 고치면 메뉴 탭에서는 적용할 수 없습니다")
    d.W._GoToTab(SettingsWindow.TabGroups)
    T.True(d.W._tabMarks.Has(2)), T.False(d.W._tabMarks.Has(1), "★ 고치지 않은 메뉴 탭에 * 가 붙었습니다")
    T.Contains(d.W._grpCounts.Value, "그룹 주소 1"), T.Contains(d.W._menuNote.Value, "그룹 주소 1")
    T.True(d.W._groupLook["eRole2"].Changed), T.False(d.W._groupLook["eRole1"].Changed)
    d.W._ApplyMenus()
    T.Equal(d.Asked.Length, 1, "확인은 한 번입니다: " . d.Last)
    T.Contains(d.Asked[1], "new.approver@corp.internal", "★ 새 받는 사람이 확인 창에 없습니다")
    T.Contains(d.Asked[1], "approver2@corp.internal", "★ 전에 받던 사람이 확인 창에 없습니다")
    T.Equal(MailsOf(Fresh(dir), "eRole2"), "new.approver@corp.internal", "★ 기록되지 않았습니다: " . d.Last)
    T.Equal(d.Applied, 1, "★ 전달 기능에 알리지 않았습니다")
    T.Equal(d.W.Members.Seq, "eRole2", "적용한 뒤 보던 그룹이 바뀌었습니다")
    T.False(d.W._tabMarks.Has(2)), T.Equal(d.W._grpCounts.Value, ""), T.False(d.W._grpBtns.Apply.Enabled)
    ; 이어서 한 번 더
    TypeMember(d, 1, "person", "새 승인자"), d.W._ApplyMenus()
    T.Equal(d.W.Members._view[1].Cells[2], "새 승인자"), T.Equal(d.Applied, 2, d.Last)
}
Case_("★ 한 사람을 바꿔 [적용] 하면 그 그룹을 쓰는 메뉴가 따라온다", "MED-13", CaseChangeOnePerson)

CaseMenusAndGroupsInOneApply() {
    dir := NewDir(), d := Desk(dir)
    d.Type(1, "level2", "메뉴도 고침")
    PickGroupRow(d, "grpA")
    TypeMember(d, 2, "email", "other@corp.internal")
    T.Contains(d.W._grpCounts.Value, "메뉴 편집도 있음")
    d.W._GoToTab(SettingsWindow.TabMenus)
    T.Equal(d.Cell(1, "level2"), "메뉴도 고침"), T.Equal(d.W.Draft.Groups.CellText("grpA", 2, "email"), "other@corp.internal", "★ 탭을 바꾸자 편집이 사라졌습니다")
    d.W._ApplyMenus()
    T.Equal(d.Asked.Length, 1, "★ 두 번 묻습니다")
    now := Fresh(dir)
    T.Equal(now.Menus[1].Level2, "메뉴도 고침"), T.Equal(MailsOf(now, "grpA"), "team.a.lead@corp.internal other@corp.internal")
    T.Equal(d.Applied, 1)
}
Case_("★ 메뉴와 그룹을 한 번의 [적용] 으로 기록한다", "MED-13", CaseMenusAndGroupsInOneApply)

CaseDiscardBringsGroupsBack() {
    dir := NewDir(), d := Desk(dir), before := Tables(dir)
    PickGroupRow(d, "grpA")
    TypeMember(d, 1, "email", "gone@corp.internal")
    d.Answer := false
    d.W._DiscardEdits()
    T.Equal(d.Asked.Length, 1, "★ 묻지 않고 버립니다"), T.Contains(d.Asked[1], "그룹 주소 1")
    T.Equal(d.W.Draft.Groups.CellText("grpA", 1, "email"), "gone@corp.internal")
    d.W._OnClose()
    T.Equal(d.Asked.Length, 2, "★ 그룹 편집이 있는데 묻지 않고 닫습니다"), T.True(d.W.IsOpen)
    d.Answer := true
    d.W._DiscardEdits()
    T.Equal(d.W.Members.Seq, "grpA"), T.Equal(d.W.Members._view[1].Cells[1], "team.a.lead@corp.internal", "★ 화면에 버린 글이 남았습니다")
    T.False(d.W.Draft.IsDirty()), T.Equal(Tables(dir), before)
}
Case_("★ [편집 취소] 와 닫기는 그룹 편집도 묻고 되돌린다", "MED-13", CaseDiscardBringsGroupsBack)

CaseOpenCellCounts() {
    d := Desk(NewDir())
    PickGroupRow(d, "grpA")
    d.W.Members.BeginEdit(1, 1), d.W.Members._ed.Value := "open@corp.internal"
    T.True(d.W._grpBtns.Apply.Enabled, "★ 고치는 중에 [적용] 이 꺼져 있습니다")
    T.False(d.W.LetGoStands, "★ 열린 주소 칸을 보지 않습니다")
    T.True(d.W.HasUnappliedEdits(), "★ 열린 주소 칸을 확정하지 않았습니다")
    T.Equal(d.W.Draft.Groups.CellText("grpA", 1, "email"), "open@corp.internal")
    d.W.Members.BeginEdit(2, 1), d.W.Members._ed.Value := "버릴 글"
    T.True(d.W._OnEscape()), T.True(d.W.IsOpen, "★ 주소 칸의 Esc 가 창을 닫습니다"), T.False(d.W.Members.IsEditing)
    T.Equal(d.W.Draft.Groups.CellText("grpA", 2, "email"), "team.a.member1@corp.internal")
    ; 고치던 채로 다른 그룹을 고르면 고치던 그룹에 확정된다
    d.W.Members.BeginEdit(2, 1), d.W.Members._ed.Value := "kept@corp.internal"
    d.W._PickGroup("grpB"), d.W._OnGroupPicked()
    T.Equal(d.W.Draft.Groups.CellText("grpA", 2, "email"), "kept@corp.internal", "★ 다른 그룹을 고르자 고치던 글이 사라졌습니다")
    T.Equal(d.W.Draft.Groups.CellText("grpB", 1, "email"), "team.b.lead@corp.internal", "★★ 고치던 글이 다른 그룹에 들어갔습니다")
    T.Equal(d.W.Members.Seq, "grpB")
    ; 탭을 바꿔도 확정된다
    d.W.Members.BeginEdit(1, 2), d.W.Members._ed.Value := "탭을 바꿈"
    d.W._GoToTab(SettingsWindow.TabMenus)
    T.Equal(d.W.Draft.Groups.CellText("grpB", 1, "person"), "탭을 바꿈")
}
Case_("★ 열린 주소 칸: 확정 · Esc · 다른 그룹 · 다른 탭", "MED-13", CaseOpenCellCounts)

CaseWaitingGroupBecomesReal() {
    dir := NewDir(), d := Desk(dir)
    d.Type(1, "to_groups", "eRole1;NewTeam"), d.W._ApplyMenus()
    ; 새로 연 창의 그룹 탭은 주소가 필요한 그룹을 바로 보인다
    d := Desk(dir)
    T.Equal(d.W.Members.Seq, "NewTeam", "★ 막힌 그룹을 사람이 찾아야 합니다")
    T.Contains(d.W._groupNote.Value, "주소 추가"), T.Equal(d.W.Members.RowCount, 0)
    T.Equal(ListRow(d, "newteam"), "0 1 (주소 필요)")
    d.W.Members.AddRow()
    T.True(d.W.Members.IsEditing, "★ 새 줄의 주소 칸이 열리지 않았습니다")
    d.W.Members._ed.Value := "first@corp.internal", d.W.Members.CommitEdit()
    T.Equal(ListRow(d, "NewTeam"), "1 1 "), T.Equal(d.W._groupNote.Value, "", "★ 주소를 넣었는데 아직 필요하다고 합니다")
    d.W._ApplyMenus()
    T.Equal(MailsOf(Fresh(dir), "NewTeam"), "first@corp.internal", d.Last)
    T.Contains(d.Asked[1], "이제 전달됩니다", "풀린 메뉴를 알리지 않습니다")
}
Case_("★ 주소가 필요한 그룹을 골라 주소를 넣으면 풀린다", "MED-14", CaseWaitingGroupBecomesReal)

CaseMenuTypedGroupShowsAtOnce() {
    d := Desk(NewDir())
    d.Type(1, "to_groups", "eRole1;Fresh_1")
    d.W._GoToTab(SettingsWindow.TabGroups)
    T.Equal(ListRow(d, "Fresh_1"), "0 1 (주소 필요)", "★ 메뉴에 적은 그룹이 적용해야만 보입니다")
    d.Type(1, "to_groups", "eRole1")
    d.W._GoToTab(SettingsWindow.TabGroups)
    T.Equal(ListRow(d, "Fresh_1"), ""), T.NotEqual(d.W.Members.Seq, "Fresh_1", "★ 없어진 그룹의 주소 표가 남았습니다")
    T.Equal(d.W.Members.Seq, d.W._SelectedGroupId())
}
Case_("메뉴에 적은 그룹은 적용하기 전에도 그룹 탭에 나온다", "MED-14", CaseMenuTypedGroupShowsAtOnce)

CaseAddGroupFromTheTab() {
    dir := NewDir(), d := Desk(dir)
    d.W._GoToTab(SettingsWindow.TabGroups)
    d.Texts := ["Team_New"]
    d.W._AddGroup()
    T.Equal(d.W.Members.Seq, "Team_New"), T.Equal(d.W._SelectedGroupId(), "Team_New")
    T.True(d.W.Members.IsEditing, "★ 이름을 적은 뒤 주소 칸이 열리지 않았습니다")
    d.W._ApplyMenus()                                    ; 주소 없이 적용
    T.Equal(d.Asked.Length, 0), T.Contains(d.Last, "이메일 주소를 적으세요")
    TypeMember(d, 1, "email", "n1@corp.internal")
    d.W._ApplyMenus()
    T.Equal(MailsOf(Fresh(dir), "Team_New"), "n1@corp.internal", d.Last)
    n := d.W.GroupRowCount, notes := d.Notes.Length
    for bad in ["team_new", "a;b", ""] {
        d.Texts := [bad], d.W._AddGroup()
        T.Equal(d.Notes.Length, ++notes, "까닭을 말하지 않았습니다: " . bad)
    }
    d.Texts := "", d.W._AddGroup()                       ; 창을 취소
    T.Equal(d.W.GroupRowCount, n), T.Equal(d.Notes.Length, notes), T.False(d.W.Members.IsEditing)
}
Case_("★ [그룹 추가]: 이름을 묻고 첫 주소 칸을 연다", "MED-14", CaseAddGroupFromTheTab)

CaseWrongAddressBlocks() {
    dir := NewDir(), d := Desk(dir), before := Tables(dir)
    PickGroupRow(d, "grpB"), TypeMember(d, 1, "email", "team.b.lead")
    T.True(d.W._groupLook["grpB"].Wrong, "왼쪽 목록에서 틀린 그룹을 찾을 수 없습니다")
    T.Contains(d.W._grpError.Value, "주소 모양이 아닙니다"), T.False(d.W._grpHint.Visible)
    PickGroupRow(d, "grpA")
    d.W._GoToTab(SettingsWindow.TabMenus)
    T.Contains(d.W._menuError.Value, "grpB", "★ 메뉴 탭에서는 왜 적용할 수 없는지 알 수 없습니다")
    d.W._ApplyMenus()
    T.Equal(d.Asked.Length, 0), T.Equal(Tables(dir), before)
    T.Contains(d.Last, "1개"), T.Contains(d.Last, "grpB")
    T.Equal(d.W._tab.Value, SettingsWindow.TabGroups, "★ 틀린 칸이 있는 탭을 열지 않았습니다")
    T.Equal(d.W.Members.Seq, "grpB", "★ 틀린 그룹을 열지 않았습니다"), T.Equal(d.W.Members.FocusedRow(), 1)
    ; 양쪽이 다 틀리면 보고 있는 탭의 것부터 짚고, 수는 합쳐서 센다
    d.W._GoToTab(SettingsWindow.TabMenus)
    d.Type(2, "to_groups", "kim@corp.internal")
    PickGroupRow(d, "grpA")
    d.W._ApplyMenus()
    T.Contains(d.Last, "grpB"), T.Contains(d.Last, "2번 줄")
    T.Equal(d.W._tab.Value, SettingsWindow.TabGroups)
    d.W._GoToTab(SettingsWindow.TabMenus), d.W._ApplyMenus()
    T.Equal(d.W._tab.Value, SettingsWindow.TabMenus, "★ 보고 있는 탭에 틀린 칸이 있는데 다른 탭으로 갑니다")
}
Case_("★ 틀린 주소는 [적용] 을 막고 그 칸을 짚는다", "MED-14", CaseWrongAddressBlocks)

CaseLosingEveryAddress() {
    dir := NewDir(), d := Desk(dir), before := Tables(dir)
    PickGroupRow(d, "grpX")
    d.W.Members.FocusCell(1, 1), d.W.Members.DeleteSelected()
    T.Contains(ListRow(d, "grpX"), "주소 필요"), T.Equal(d.W.Members.Seq, "grpX")
    d.W._ApplyMenus()
    T.Equal(d.Asked.Length, 0, "★ 메뉴가 쓰는 그룹의 주소를 다 지웠는데 적용하려 합니다")
    T.Contains(d.Last, "grpX"), T.Contains(d.Last, "9줄"), T.Equal(Tables(dir), before)
    T.True(d.W.Draft.IsDirty(), "편집하던 것이 사라졌습니다")
    ; 모두 꺼도 같다
    d.W._DiscardEdits()
    PickGroupRow(d, "grpX"), d.W.Members.ToggleRow(1), d.W._ApplyMenus()
    T.Contains(d.Last, "9줄", "★ 주소를 모두 꺼도 전달이 막힙니다")
    ; 쓰는 메뉴가 없으면 지울 수 있다. 목록에서도 없어진다
    d.W._DiscardEdits()
    for seq in d.W._seqList {
        for i, mrow in d.W.Draft.RowsOf(seq)
            d.W.Draft.CellSpec(seq, i, "cc_groups").Editable ? d.W.Draft.SetCell(seq, i, "cc_groups", StrReplace(mrow.CcGroups, "grpX", "grpA")) : 0
    }
    d.W._GoToTab(SettingsWindow.TabGroups)
    PickGroupRow(d, "grpX")
    d.W.Members.FocusCell(1, 1), d.W.Members.DeleteSelected()
    T.Equal(ListRow(d, "grpX"), ""), T.NotEqual(d.W.Members.Seq, "grpX")
    asked := d.Asked.Length
    d.W._ApplyMenus()
    T.Equal(d.Asked.Length, asked + 1, d.Last), T.Equal(MailsOf(Fresh(dir), "grpX"), "")
}
Case_("★ 메뉴가 쓰는 그룹의 주소를 모두 없애면 적용하지 않는다", "MED-14", CaseLosingEveryAddress)

CaseListKeepsItsPlace() {
    d := Desk(NewDir())
    d.W._GoToTab(SettingsWindow.TabGroups)
    d.W._lvGroup.ModifyCol(1, "SortDesc")
    first := d.W._lvGroup.GetText(1, 1)
    PickGroupRow(d, "grpA")
    TypeMember(d, 1, "person", "이름만")
    T.Equal(d.W._lvGroup.GetText(1, 1), first, "★ 칸 하나를 고치자 정렬이 풀립니다")
    T.Equal(d.W._SelectedGroupId(), "grpA"), T.Equal(d.W.Members.Seq, "grpA")
    d.W.Members.ToggleRow(2)
    T.Equal(ListRow(d, "grpA"), "1/2 33 ", "끈 주소가 인원에 나타나지 않습니다")
}
Case_("★ 고쳐도 그룹 목록의 순서와 고른 줄이 그대로다", "MED-14", CaseListKeepsItsPlace)

CaseMembersKeys() {
    d := Desk(NewDir())
    PickGroupRow(d, "grpA")
    tbl := d.W.Members, lv := tbl.Control.Hwnd
    tbl.FocusCell(1, 4)
    T.Equal(tbl._OnKey(0x0D, 0, 0x100, lv), 0)
    T.Equal(tbl._editing.Name, "email", "★ 사용 칸의 Enter 는 주소 칸을 엽니다")
    tbl._EditNext(1)
    T.Equal(tbl._editing.Name, "person"), tbl._EditNext(1), tbl._EditNext(1)
    T.Equal(tbl._editing.Row . tbl._editing.Name, "2email", "Tab 이 사용 칸에 멈춥니다")
    tbl.CancelEdit()
    tbl._OnKey(0x28, 0, 0x104, lv)
    T.False(d.W.Draft.IsDirty(), "★ Alt+↓ 가 주소를 옮겼습니다")
    T.Equal(d.W.Table._OnKey(0x0D, 0, 0x100, lv), "", "★ 메뉴 표가 주소 표의 키를 가로챕니다")
    tbl._OnKey(0x20, 0, 0x100, lv)
    T.Equal(d.W.Draft.Groups.CellText("grpA", 2, "enabled"), "0")
    d.W.Destroy()
    T.Equal(tbl._keys, "", "★ 닫은 창의 키 수신자가 남았습니다")
}
Case_("★ 주소 표의 키", "MED-14", CaseMembersKeys)

CaseStaleGroupsAreNotPutBack() {
    ; 다른 창이 그룹을 고쳐 적용했다 - 낡은 사본의 메뉴 적용이 옛 그룹으로 되돌리면 안 된다
    dir := NewDir(), d := Desk(dir), other := Desk(dir)
    d.Type(1, "level2", "메뉴만")
    PickGroupRow(other, "eRole2"), TypeMember(other, 1, "email", "replaced@corp.internal"), other.W._ApplyMenus()
    d.W._repo.Reload()
    d.W._ApplyMenus()
    T.Contains(d.Last, "편집을 시작한 뒤에")
    T.Equal(MailsOf(Fresh(dir), "eRole2"), "replaced@corp.internal", "★★ 새 받는 사람을 옛 사람으로 되돌렸습니다")
}
Case_("★ 낡은 사본이 새 그룹을 되돌리지 않는다", "MED-14", CaseStaleGroupsAreNotPutBack)

CaseMenuTableFollowsGroups() {
    ; 주소 모양 그룹은 주소가 없어지면 메뉴 칸이 틀린다 - 메뉴 탭으로 돌아오면 빨갛게 보여야 한다
    dir := NewDir()
    for name in ["emailGroup_current.tsv", "menus_current.tsv"]
        CsvStore.WriteTextAtomic(dir . "\" . name, StrReplace(CsvStore.ReadText(dir . "\" . name), "grpX", "x@corp.internal"))
    d := Desk(dir)
    PickGroupRow(d, "x@corp.internal")
    d.W.Members.FocusCell(1, 1), d.W.Members.DeleteSelected()
    d.W._GoToTab(SettingsWindow.TabMenus)
    red := 0
    for one in d.W.Table._view
        red += (one.Errors[MenuTableView.ColumnIndex("cc_groups")] != "") ? 1 : 0
    T.Equal(red, 3, "★ 메뉴 표가 옛 그룹으로 칠해져 있습니다")
}
Case_("★ 그룹을 고치고 메뉴 탭으로 돌아오면 빨간 칸이 맞다", "MED-14", CaseMenuTableFollowsGroups)

CaseLostGroupIsJudgedAgainstTheDraftsBase() {
    ; 기록은 됐는데 전달 기능이 새로 읽지 못해 둘이 다르다. 견주는 쪽은 사본을 만든 저장소의 것이다
    dir := NewDir(), path := dir . "\emailGroup_current.tsv"
    full := PartsOf(Fresh(dir))
    CsvStore.WriteTextAtomic(path, StrReplace(CsvStore.ReadText(path), "grpX`t", "grpOther`t"))
    d := Desk(dir, { Running: () => full })
    d.Type(1, "level2", "상관없는 편집"), d.W._ApplyMenus()
    T.Equal(Fresh(dir).Menus[1].Level2, "상관없는 편집", "★ 이 편집이 지우지 않은 그룹 때문에 거절합니다: " . d.Last)
    ; 반대쪽: 전달 기능은 주소 없는 옛 설정, 저장소에는 주소가 있다
    dir := NewDir(), bare := PartsOf(Fresh(dir)), kept := []
    for one in bare.Groups {
        if (one.GroupId != "grpX")
            kept.Push(one)
    }
    bare.Groups := kept
    d := Desk(dir, { Running: () => bare })
    PickGroupRow(d, "grpX"), d.W.Members.FocusCell(1, 1), d.W.Members.DeleteSelected(), d.W._ApplyMenus()
    T.Contains(d.Last, "9줄", "★ 이 편집이 지운 주소를 놓쳤습니다")
    T.Equal(d.Asked.Length, 0)
}
Case_("★ 주소가 사라졌는지는 편집을 시작한 설정과 견준다", "MED-14", CaseLostGroupIsJudgedAgainstTheDraftsBase)

CaseNoGroupsAtAll() {
    dir := NewDir(), path := dir . "\emailGroup_current.tsv"
    text := CsvStore.ReadText(path)
    CsvStore.WriteTextAtomic(path, SubStr(text, 1, InStr(text, "`n")))
    menus := dir . "\menus_current.tsv", text := CsvStore.ReadText(menus)
    CsvStore.WriteTextAtomic(menus, SubStr(text, 1, InStr(text, "`n")) . "1`tA`ta1`t`tkim@corp.internal`t`t`tNONE`tforward`t`t1`t`n")
    d := Desk(dir)
    d.W._GoToTab(SettingsWindow.TabGroups)
    T.Equal(d.W._lvGroup.GetCount(), 0), T.False(d.W._grpBtns.Address.Enabled), T.True(d.W._grpBtns.Group.Enabled)
    d.W.Members.AddRow(), d.W.Members.DeleteSelected(), d.W.Members.BeginEdit(1, 1)
    T.False(d.W.Draft.IsDirty())
    d.Texts := ["First"], d.W._AddGroup()
    T.True(d.W.Members.IsEditing), T.True(d.W._grpBtns.Address.Enabled)
    d.W.Members._ed.Value := "a@corp.internal", d.W._ApplyMenus()
    T.Equal(MailsOf(Fresh(dir), "First"), "a@corp.internal", d.Last)
    d.W.Members.FocusCell(1, 1), d.W.Members.DeleteSelected()
    T.Equal(d.W._lvGroup.GetCount(), 0), T.Equal(d.W.Members.RowCount, 0), T.False(d.W._grpBtns.Address.Enabled)
    d.W._ApplyMenus()
    T.Equal(Fresh(dir).Groups.Length, 0, d.Last)
}
Case_("그룹이 하나도 없는 설정: 첫 그룹을 만들고 다시 지운다", "MED-14", CaseNoGroupsAtAll)

CaseGroupsCannotBeEditedWithoutABase() {
    ; 마지막 적용 기록을 읽을 수 없으면 사본을 적용할 수 없다 - 주소 칸도 열지 않고 까닭을 그 탭에서 말한다
    d := Desk(NewDir())
    d.W._GoToTab(SettingsWindow.TabGroups)
    d.W._draftBlock := "기록을 읽지 못했습니다"
    T.False(d.W.Members.BeginEdit(1, 1), "★ 적용할 수 없는 사본을 고치게 합니다")
    T.Contains(d.W._grpError.Value, "기록을 읽지 못했습니다")
    n := d.W.GroupRowCount, d.Texts := ["Nope"], d.W._AddGroup()
    T.Equal(d.W.GroupRowCount, n), T.False(d.W.Draft.IsDirty())
}
Case_("적용할 수 없는 사본은 그룹 탭에서도 고치지 못한다", "MED-14", CaseGroupsCannotBeEditedWithoutABase)

CaseGroupEditsAlsoAskFirst() {
    d := Desk(NewDir(), { Workbook: RefusingWorkbook() })
    PickGroupRow(d, "grpA"), TypeMember(d, 1, "email", "keep@corp.internal")
    d.Answer := false
    d.W._ImportFromExcel(), T.Equal(d.Asked.Length, 1, "★ 읽어오기가 그룹 편집을 묻지 않고 버립니다")
    d.W._RestoreSnapshot(), T.Equal(d.Asked.Length, 2, "★ 되돌리기가 그룹 편집을 묻지 않고 버립니다")
    T.False(d.W.ConfirmDiscard()), T.Equal(d.Asked.Length, 3, "★ 트레이 다시 읽기 · 종료가 묻지 않습니다")
    T.Equal(d.W.Draft.Groups.CellText("grpA", 1, "email"), "keep@corp.internal")
}
Case_("★ 그룹 편집만 있어도 사라지기 전에 묻는다", "MED-14", CaseGroupEditsAlsoAskFirst)

CaseMixedSpelling() {
    ; 한 그룹의 줄이 떨어져 있고 철자도 다르다. 첫 줄을 지우면 남은 줄의 철자가 이름이 된다
    dir := NewDir(), path := dir . "\emailGroup_current.tsv"
    CsvStore.WriteTextAtomic(path, RTrim(CsvStore.ReadText(path), "`r`n") . "`nGRPB`tsecond@corp.internal`t`t`t1`n")
    d := Desk(dir)
    PickGroupRow(d, "grpB")
    T.Equal(d.W.Members.RowCount, 2)
    d.W.Members.FocusCell(1, 1), d.W.Members.DeleteSelected()
    T.Equal(d.W.Members.RowCount, 1, "★ 철자가 바뀌자 주소 표가 비었습니다"), T.Equal(d.W.Members._view[1].Cells[1], "second@corp.internal")
    TypeMember(d, 1, "email", "third@corp.internal"), d.W._ApplyMenus()
    T.Equal(MailsOf(Fresh(dir), "grpB"), "third@corp.internal", d.Last)
}
Case_("철자가 섞인 그룹도 한 그룹으로 고친다", "MED-14", CaseMixedSpelling)

CaseMenuOnlyNote() {
    d := Desk(NewDir())
    d.Type(1, "level2", "메뉴만")
    d.W._GoToTab(SettingsWindow.TabGroups)
    T.Contains(d.W._grpCounts.Value, "메뉴 편집이 있음"), T.False(InStr(d.W._grpCounts.Value, "0") > 0, "고치지 않은 그룹을 0 건이라고 셉니다")
}
Case_("메뉴만 고쳤으면 그룹 탭은 그것만 말한다", "MED-14", CaseMenuOnlyNote)

CaseGroupColors() {
    ; 목록의 색을 실제 알림 모양으로 물어본다
    d := Desk(NewDir())
    PickGroupRow(d, "grpA"), TypeMember(d, 1, "person", "이름만")
    PickGroupRow(d, "grpB"), TypeMember(d, 1, "email", "x")
    color(gid) {
        lp := Buffer(200, 0)
        NumPut("UInt", ListDraw.ItemPrePaint, lp, 3 * A_PtrSize)
        loop d.W._lvGroup.GetCount() {
            if (d.W._lvGroup.GetText(A_Index, 1) = gid)
                NumPut("UPtr", A_Index - 1, lp, 5 * A_PtrSize + 16)
        }
        d.W._OnDrawGroup(d.W._lvGroup, lp.Ptr)
        return NumGet(lp, 8 * A_PtrSize + 20, "UInt")
    }
    late := Buffer(200, 0), NumPut("UInt", ListDraw.ItemPrePaint, late, 3 * A_PtrSize)
    NumPut("UPtr", 9999, late, 5 * A_PtrSize + 16)
    T.Equal(d.W._OnDrawGroup(d.W._lvGroup, late.Ptr), 0, "없는 줄의 늦은 알림에 던지거나 칠합니다")
    T.Equal(color("grpA"), MenuTable.EditedPaper), T.Equal(color("grpB"), MenuTable.WrongPaper), T.Equal(color("grpC"), 0)
}
Case_("바뀐 그룹은 노랑, 틀린 그룹은 빨강", "MED-14", CaseGroupColors)

ExitApp T.Summary()
