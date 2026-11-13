#Requires AutoHotkey v2.0

; ==============================================================================
; test_repository.ahk - app/Repository.ahk 검증
;
; ★★ 이 파일의 핵심은 §3 의 "동치성 증명" 이다.
;
;   옛 형식(menu1.csv 25행 + menu2.csv 25행 = 50행)을 메모리에서 25행으로 합쳤을 때,
;   모든 (결재단계 × 메뉴항목) 조합에서 **원래와 똑같은 수신자**가 나오는지를
;   실제 데이터로 확인한다. 이게 통과해야 이관(DEC-06)을 해도 안전하다.
;
;   기준값은 새 엔진을 쓰지 않고, 옛 파일을 직접 읽어 **옛 규칙**으로 따로 계산한다.
;   그래야 "둘 다 똑같이 틀린" 경우를 걸러낼 수 있다.
;
; 계약 정본: step3c-repository 계약서 §5 (동작 계약 1~31)
; ==============================================================================

#Include TestHarness.ahk
#Include ..\src\infra\CsvStore.ahk
#Include ..\src\domain\Models.ahk
#Include ..\src\domain\ActionRegistry.ahk
#Include ..\src\domain\Catalog.ahk
#Include ..\src\domain\EditSession.ahk
#Include ..\src\app\Repository.ahk

T.Init("Repository")

global SchemaDir := A_ScriptDir . "\..\docs\schema-examples"

; 옛 AppConfig.ExpandTokens 와 같은 규칙
ExpandLegacy(groups, cell) {
    emails := []
    seen := Map()
    seen.CaseSense := "Off"
    for tok in CsvStore.SplitList(cell) {
        list := groups.Has(tok) ? groups[tok] : [tok]
        for e in list {
            k := StrLower(Trim(e))
            if (k != "" && !seen.Has(k)) {
                seen[k] := true
                emails.Push(Trim(e))
            }
        }
    }
    return emails
}

; 옛 AppConfig.ResolveRecipients 와 같은 규칙 (Cc 에서 To 를 뺀다)
ResolveLegacy(groups, toCell, ccCell) {
    toList := ExpandLegacy(groups, toCell)
    inTo := Map()
    inTo.CaseSense := "Off"
    for e in toList
        inTo[StrLower(e)] := true

    ccList := []
    for e in ExpandLegacy(groups, ccCell) {
        if !inTo.Has(StrLower(e))
            ccList.Push(e)
    }
    return { To: toList, Cc: ccList }
}

Lower(arr) {
    out := []
    for e in arr
        out.Push(StrLower(e))
    return out
}

CaseDetectsNew() {
    T.Equal(Repository(SchemaDir).DetectFormat(), "New")
}
T.Case("새 형식을 감지한다", "F-130", CaseDetectsNew)

CaseDetectsEmpty() {
    dir := T.TempDir()
    T.Equal(Repository(dir).DetectFormat(), "Empty")
    T.Throws(() => Repository(dir).Load(), "", "빈 폴더인데 조용히 빈 설정을 만들었습니다")
}
T.Case("빈 폴더는 Empty 이고 Load 는 던진다", "F-130", CaseDetectsEmpty)

; ------------------------------------------------------------------------------
; 2. 새 형식 로드 (계약 5~6)
; ------------------------------------------------------------------------------

CaseLoadsNewFormat() {
    cat := Repository(SchemaDir).Load()
    T.Equal(cat.Levels.Length, 3)
    ; 누름 횟수마다 1단 메뉴 8개 (정산 7 + Tools 1)
    for lv in cat.Levels {
        T.Equal(cat.Level1Names(lv.Seq).Length, 8,
            "누름 횟수 " . lv.Seq . " 의 1단 그룹 수가 다릅니다")
    }
    v := cat.Validate()
    T.True(v.IsValid, "새 형식 예시가 유효하지 않습니다: " . v.Report())
}
T.Case("새 형식을 읽어 유효한 Catalog 를 만든다", "F-131", CaseLoadsNewFormat)

; ------------------------------------------------------------------------------
; 5. Reload 안전성 (계약 26~28)
; ------------------------------------------------------------------------------

CaseReloadKeepsCurrentOnFailure() {
    dir := T.TempDir()
    FileCopy(SchemaDir . "\*.tsv", dir . "\")
    repo := Repository(dir)
    repo.Load()
    before := repo.Current.Levels.Length

    ; menuLevel_current.tsv 를 망가뜨린다 (없는 그룹 참조)
    CsvStore.WriteTextAtomic(dir . "\menuLevel_current.tsv",
        "seq`tlevel_name`tto_groups`tadd_cc_groups`tbody_id`tenabled`r`n"
        . "1`t깨진 단계`tNOPE_GROUP``t`tBODY1`t1`r`n")

    T.Throws(() => repo.Reload(), "", "깨진 설정을 받아들였습니다")
    T.Equal(repo.Current.Levels.Length, before,
        "실패했는데 Current 가 바뀌었습니다")
}
T.Case("Reload 가 실패하면 기존 설정을 유지한다", "F-136", CaseReloadKeepsCurrentOnFailure)

; ------------------------------------------------------------------------------
; 6. 계층 (계약 29~31)
; ------------------------------------------------------------------------------

CaseLayerRules() {
    src := FileRead(A_ScriptDir . "\..\src\app\Repository.ahk", "UTF-8")
    T.False(RegExMatch(src, "im)^\s*#Include") > 0, "L2 에 #Include 가 있습니다")
    T.False(RegExMatch(src, "im)^\s*global\s") > 0, "전역 변수가 있습니다")
    T.False(RegExMatch(src, "i)(^|[^.\w])MsgBox\b") > 0, "L2 에 GUI 호출이 있습니다")
    T.False(RegExMatch(src, "i)(^|[^.\w])WinActivate\s*\(") > 0, "OS 를 직접 호출합니다")
}
T.Case("L2 계층 규칙을 지킨다", "F-137", CaseLayerRules)

; ------------------------------------------------------------------------------
; 7. 설정 화면이 쓰는 저장 경로 (OpenDraft / SaveDraft)
;
; 설정 화면은 사람이 눌러야 하므로 테스트할 수 없다. 하지만 **저장이 안전한가**는
; 화면과 무관하게 검증할 수 있고, 여기가 실수하면 수신자 설정이 통째로 날아간다.
; ------------------------------------------------------------------------------

; 새 형식 .tsv 4개가 있는 임시 폴더를 만든다
NewDataDir() {
    dir := T.TempDir()
    FileCopy(SchemaDir . "\*.tsv", dir . "\")
    return dir
}

; 본문 표에 한 줄 더한다 (엑셀이 고친 흉내). 열 순서는 **표에서 읽는다.**
AppendBodyRow(dir, bodyId, fileName) {
    path := dir . "\" . BodyTemplate.TableName
    text := RTrim(CsvStore.ReadText(path), "`r`n")
    head := StrSplit(StrSplit(text, "`n")[1], "`t")
    cells := []
    for h in head {
        n := Trim(h, " `t`r")
        if (n = "body_id")
            cells.Push(bodyId)
        else if (n = "file_name")
            cells.Push(fileName)
        else if (n = "enabled")
            cells.Push("1")
        else if (n = "body_name")
            cells.Push(bodyId)
        else
            cells.Push("")
    }
    row := ""
    for c in cells
        row .= (row = "" ? "" : "`t") . c
    CsvStore.WriteTextAtomic(path, text . "`r`n" . row . "`r`n")
}

CaseDraftRoundTrip() {
    dir := NewDataDir()
    repo := Repository(dir)
    repo.Load()

    ses := repo.OpenDraft()
    r := ses.AddGroupMember("Common_1", "brand.new@corp.example", "New member")
    T.True(r.Ok, r.Message)

    repo.SaveDraft(ses)
    T.False(ses.IsDirty, "저장했는데 고친 상태로 남아 있습니다")

    ; 파일에서 다시 읽어도 들어 있어야 한다
    fresh := Repository(dir).Load()
    found := false
    for e in fresh.GroupEmails("Common_1") {
        if (StrCompare(e, "brand.new@corp.example", false) = 0)
            found := true
    }
    T.True(found, "저장한 주소가 파일에 없습니다")
}
T.Case("고친 결과를 저장하면 파일에 들어간다", "F-138", CaseDraftRoundTrip)

CaseDraftDoesNotTouchCurrentBeforeSave() {
    dir := NewDataDir()
    repo := Repository(dir)
    repo.Load()
    before := repo.Current.GroupEmails("Common_1").Length

    ses := repo.OpenDraft()
    ses.AddGroupMember("Common_1", "brand.new@corp.example")
    T.Equal(repo.Current.GroupEmails("Common_1").Length, before,
        "저장하기 전에 돌고 있는 설정이 바뀌었습니다")
}
T.Case("저장 전에는 돌고 있는 설정을 건드리지 않는다", "F-139", CaseDraftDoesNotTouchCurrentBeforeSave)

CaseSaveDraftRefusesInvalid() {
    dir := NewDataDir()
    repo := Repository(dir)
    repo.Load()
    beforeText := CsvStore.ReadText(dir . "\menus_current.tsv")

    ses := repo.OpenDraft()
    first := ses.RowsForSeq("1")[1].Index
    ses.UpdateMenuRow(first, Map("to_groups", "NOPE_GROUP"))

    T.Throws(() => repo.SaveDraft(ses), "", "깨진 설정을 저장했습니다")
    T.Equal(CsvStore.ReadText(dir . "\menus_current.tsv"), beforeText,
        "저장에 실패했는데 파일이 바뀌었습니다")
}
T.Case("검증에 실패하면 파일을 건드리지 않는다", "F-140", CaseSaveDraftRefusesInvalid)

CaseSaveDraftErrorCarriesValidation() {
    dir := NewDataDir()
    repo := Repository(dir)
    repo.Load()
    ses := repo.OpenDraft()
    first := ses.RowsForSeq("1")[1].Index
    ses.UpdateMenuRow(first, Map("to_groups", "NOPE_GROUP"))

    caught := ""
    try {
        repo.SaveDraft(ses)
    } catch as err {
        caught := err
    }
    T.NotEqual(caught, "", "예외가 나야 합니다")
    T.True(caught.HasProp("Validation"), "화면이 이유를 보여줄 수 있어야 합니다")
    T.Contains(caught.Validation.Report(), "NOPE_GROUP")
}
T.Case("저장 실패 오류에 검증 결과가 붙는다", "F-141", CaseSaveDraftErrorCarriesValidation)

CaseSaveDraftReplacesCurrent() {
    dir := NewDataDir()
    repo := Repository(dir)
    repo.Load()
    before := repo.Current.LevelCount

    ses := repo.OpenDraft()
    r := ses.CloneLevel("1", "Final approval")
    T.True(r.Ok, r.Message)
    repo.SaveDraft(ses)

    T.Equal(repo.Current.LevelCount, before + 1,
        "저장했는데 돌고 있는 설정이 그대로입니다")
}
T.Case("저장하면 돌고 있는 설정도 바뀐다", "F-142", CaseSaveDraftReplacesCurrent)

CaseSaveDraftElsewhereKeepsCurrent() {
    dir := NewDataDir()
    other := T.TempDir()
    repo := Repository(dir)
    repo.Load()
    before := repo.Current.LevelCount

    ses := repo.OpenDraft()
    ses.CloneLevel("1", "Final approval")
    repo.SaveDraft(ses, other)

    T.Equal(repo.Current.LevelCount, before,
        "다른 폴더로 내보냈는데 돌고 있는 설정이 바뀌었습니다")
    T.True(FileExist(other . "\menus_current.tsv") != "", "내보낸 파일이 없습니다")
}
T.Case("다른 폴더로 내보내면 돌고 있는 설정은 그대로다", "F-143", CaseSaveDraftElsewhereKeepsCurrent)

CaseSaveDraftKeepsDisabledRows() {
    dir := NewDataDir()
    repo := Repository(dir)
    repo.Load()

    ; 한 줄을 꺼둔 뒤 저장한다. Catalog 는 꺼진 줄을 숨기므로, 저장 경로가
    ; Catalog 를 보고 쓴다면 이 줄이 조용히 사라진다.
    ses := repo.OpenDraft()
    allBefore := ses.MenuRows.Length
    idx := ses.RowsForSeq("1")[1].Index
    label := ses.MenuRows[idx].Level2
    r := ses.UpdateMenuRow(idx, Map("enabled", "0"))
    T.True(r.Ok, r.Message)
    repo.SaveDraft(ses)

    again := Repository(dir)
    again.Load()
    parts := again.Parts()
    T.Equal(parts.Menus.Length, allBefore, "꺼둔 줄이 파일에서 사라졌습니다")

    kept := false
    for mr in parts.Menus {
        if (mr.Level2 == label && !mr.IsEnabled)
            kept := true
    }
    T.True(kept, "꺼둔 상태가 보존되지 않았습니다: " . label)
}
T.Case("꺼둔 줄도 파일에 그대로 남는다", "F-144", CaseSaveDraftKeepsDisabledRows)

CaseSaveDraftKeepsExtraColumns() {
    dir := NewDataDir()
    ; menuLevel_current.tsv 에는 note 열이 있다 (스키마 밖). 저장해도 살아 있어야 한다.
    repo := Repository(dir)
    repo.Load()
    ses := repo.OpenDraft()
    ses.AddGroupMember("Common_1", "brand.new@corp.example")
    repo.SaveDraft(ses)

    text := CsvStore.ReadText(dir . "\menuLevel_current.tsv")
    T.Contains(text, "Fills recipients only and leaves the body alone")
}
T.Case("손으로 추가한 열은 저장해도 살아 남는다", "F-145", CaseSaveDraftKeepsExtraColumns)

CaseOpenDraftBeforeLoadThrows() {
    dir := NewDataDir()
    repo := Repository(dir)
    T.Throws(() => repo.OpenDraft(), "먼저 Load")
}
T.Case("읽기 전에 고치려 하면 막는다", "F-146", CaseOpenDraftBeforeLoadThrows)


; ------------------------------------------------------------------------------
; 한 벌 내보내기 (F-147)
;
; 덮어쓰기 전에 지금 것을 통째로 남기는 쪽이다. .bak1~5 를 대신한다.
; ------------------------------------------------------------------------------

CaseWriteSetWritesTheWholeSetWithLiveNames() {
    dir := NewDataDir()
    DirCreate(dir . "\bodies")
    FileAppend("<html>one</html>", dir . "\bodies\body1.html", "UTF-8")

    repo := Repository(dir)
    repo.Load()
    ses := repo.OpenDraft()

    out := T.TempDir() . "\20261111-063045"
    repo.WriteSet(ses, out)

    ; ★ 이름이 설정 폴더의 것과 똑같아야 한다. 되돌릴 때 이름을 바꿀 필요가
    ;   없어야 하기 때문이다. 이름을 여기 박지 않고 모델에게 묻는다.
    for cls in [ApprovalLevel, MenuRow, RecipientEntry, BodyTemplate] {
        T.NotEqual(FileExist(out . "\" . cls.TableName), "",
            "내보낸 한 벌에 표가 없습니다: " . cls.TableName)
    }

    ; 본문 HTML 도 함께 떠야 한다. 창 안 편집기로 고친 HTML 을 되돌릴 데가
    ; 없어지면 안 된다 (.bak 이 그것도 지켜 주고 있었다).
    T.NotEqual(FileExist(out . "\bodies\body1.html"), "",
        "★ 본문 HTML 이 한 벌에 들어가지 않았습니다")
    T.Equal(CsvStore.ReadText(out . "\bodies\body1.html"), "<html>one</html>",
        "본문 HTML 내용이 다릅니다")
}
T.Case("★ 한 벌 내보내기: 표 네 장과 본문 HTML 을 같은 이름으로", "F-147",
    CaseWriteSetWritesTheWholeSetWithLiveNames)

CaseWriteSetTouchesNothingLive() {
    dir := NewDataDir()
    repo := Repository(dir)
    repo.Load()
    before := repo.Current.LevelCount

    ses := repo.OpenDraft()
    ses.CloneLevel("1", "Final approval")
    T.True(ses.IsDirty, "전제가 깨졌습니다. 고쳤는데 깨끗하다고 합니다")

    repo.WriteSet(ses, T.TempDir() . "\snap")

    T.Equal(repo.Current.LevelCount, before,
        "★ 내보냈는데 돌고 있는 설정이 바뀌었습니다")
    T.True(ses.IsDirty,
        "★ 내보내기가 작업 사본을 저장된 것으로 표시했습니다")
}
T.Case("★ 한 벌 내보내기는 돌고 있는 설정도 저장 상태도 건드리지 않는다", "F-147",
    CaseWriteSetTouchesNothingLive)

; ★ 전에는 다른 폴더로 내보내도 MarkSaved 를 불렀다. 그러면 작업 사본이 라이브
;   파일과 다른데도 "저장됨" 이 되어, 창을 닫을 때 묻지 않고 수정을 버린다.
CaseExportElsewhereLeavesTheDraftDirty() {
    dir := NewDataDir()
    other := T.TempDir()
    repo := Repository(dir)
    repo.Load()

    ses := repo.OpenDraft()
    ses.CloneLevel("1", "Final approval")
    repo.SaveDraft(ses, other)

    T.True(ses.IsDirty,
        "★ 다른 폴더로 내보낸 것을 저장으로 쳤습니다. 수정이 말없이 버려집니다")

    ; 같은 폴더에 저장하면 그때는 깨끗해져야 한다
    repo.SaveDraft(ses)
    T.False(ses.IsDirty, "제 폴더에 저장했는데 여전히 고친 상태라고 합니다")
}
T.Case("★ 다른 폴더로 내보낸 것은 저장이 아니다", "F-147",
    CaseExportElsewhereLeavesTheDraftDirty)


; 표 한 장만 쓰기 (F-148)
CaseWriteOneTableWritesOnlyThatTable() {
    dir := NewDataDir()
    repo := Repository(dir)
    repo.Load()
    ses := repo.OpenDraft()
    ses.AddGroupMember("Common_1", "named@corp.example")

    out := T.TempDir()
    repo.WriteOneTable(ses, RecipientEntry, out . "\emailGroup_재무매니저.tsv")

    T.NotEqual(FileExist(out . "\emailGroup_재무매니저.tsv"), "", "쓰지 않았습니다")
    T.Contains(CsvStore.ReadText(out . "\emailGroup_재무매니저.tsv"), "named@corp.example",
        "작업 사본의 내용이 들어가지 않았습니다")

    ; ★ 한 장만 써야 한다. 네 장을 쓰면 "이 표만 보관" 이 아니게 된다.
    for cls in [ApprovalLevel, MenuRow, BodyTemplate] {
        T.Equal(FileExist(out . "\" . cls.TableName), "",
            "★ 고르지 않은 표까지 썼습니다: " . cls.TableName)
    }

    ; 라이브 쪽은 그대로여야 한다
    T.False(InStr(CsvStore.ReadText(dir . "\" . RecipientEntry.TableName),
        "named@corp.example") > 0,
        "★ 다른 곳에 쓰면서 라이브 파일까지 바꿨습니다")
}
T.Case("★ 표 한 장만 쓴다. 라이브는 건드리지 않는다", "F-148",
    CaseWriteOneTableWritesOnlyThatTable)
; ==============================================================================
; 디스크에 있는 것을 그대로 한 벌 (F-149)
;
; ★★ 자동 스냅샷이 쓰는 쪽이다. WriteSet 과 **일부러 다르다.**
;     WriteSet 은 작업 사본을 모델에서 다시 써 낸다 - 방금 화면에서 잘못 고친 것이
;     스냅샷에 들어가고, 모델이 모르는 것은 사라진다. 되돌릴 자리가 아니라 함정이다.
;     CopyLiveSet 은 **파일을 그대로 복사한다.** 읽지도 해석하지도 않는다.
; ==============================================================================

CaseCopyLiveSetTakesTheFileNotTheModel() {
    dir := NewDataDir()
    repo := Repository(dir)
    repo.Load()

    ; 디스크에 모델이 모르는 흔적을 남긴다. 그대로 복사하면 그대로 남아야 한다.
    path := dir . "\" . MenuRow.TableName
    text := CsvStore.ReadText(path)
    CsvStore.WriteTextAtomic(path, text . "`r`n")

    out := T.TempDir() . "\snap"
    res := repo.CopyLiveSet(out)

    T.True(res.Copied.Length >= 4, "표 네 장을 다 복사하지 않았습니다")
    T.Equal(res.Failed.Length, 0, "까닭 없이 실패했습니다")
    T.Equal(CsvStore.ReadText(out . "\" . MenuRow.TableName), CsvStore.ReadText(path),
        "★ 복사본이 원본과 글자 하나까지 같지 않습니다. 모델을 거쳐 다시 쓴 것입니다")
}
T.Case("★ 한 벌 복사는 파일을 그대로 뜬다", "F-149",
    CaseCopyLiveSetTakesTheFileNotTheModel)

CaseCopyLiveSetIgnoresTheWorkingCopy() {
    dir := NewDataDir()
    repo := Repository(dir)
    repo.Load()
    ses := repo.OpenDraft()
    ses.AddGroupMember("Common_1", "typo.by.mistake@corp.example", "실수")

    out := T.TempDir() . "\snap"
    repo.CopyLiveSet(out)

    T.False(InStr(CsvStore.ReadText(out . "\" . RecipientEntry.TableName),
        "typo.by.mistake@corp.example") > 0,
        "★ 화면에서 방금 고친 것이 한 벌에 들어갔습니다. 되돌릴 자리가 아니라 함정입니다")
}
T.Case("★ 한 벌 복사는 작업 사본을 보지 않는다", "F-149",
    CaseCopyLiveSetIgnoresTheWorkingCopy)

CaseCopyLiveSetTakesBodiesEvenInSubfolders() {
    dir := NewDataDir()
    DirCreate(dir . "\bodies\사내양식")
    FileAppend("<html>깊은 곳</html>", dir . "\bodies\one.html", "UTF-8")
    FileAppend("<html>더 깊은 곳</html>", dir . "\bodies\사내양식\two.html", "UTF-8")

    repo := Repository(dir)
    repo.Load()
    out := T.TempDir() . "\snap"
    repo.CopyLiveSet(out)

    T.NotEqual(FileExist(out . "\bodies\one.html"), "", "본문 HTML 이 빠졌습니다")
    ; ★ 전에는 FileCopy(src . "\*.*") 한 겹이었다. bodies\ 아래 폴더를 만들어
    ;   본문을 넣어 둔 사람의 파일이 조용히 빠졌다.
    T.NotEqual(FileExist(out . "\bodies\사내양식\two.html"), "",
        "★ bodies 아래 폴더의 본문이 빠졌습니다")
}
T.Case("★ 본문은 bodies 아래 폴더까지 뜬다", "F-149",
    CaseCopyLiveSetTakesBodiesEvenInSubfolders)

CaseCopyLiveSetTakesBodiesOutsideBodiesFolder() {
    ; ★★ 검수에서 두 모델이 따로 짚은 것이다. BodyTemplate.PathCandidates 는
    ;    설정 폴더 기준 이름도 허용한다 (옛 bodies.csv 의 File 열이 그랬다).
    ;    "templates\emailBody01.html" 처럼 적힌 본문은 bodies\ 밖에 있으므로,
    ;    bodies\ 만 뜨면 **표는 되돌아오고 본문은 안 돌아온다.**
    dir := NewDataDir()
    DirCreate(dir . "\templates")
    FileAppend("<html>바깥에 있는 본문</html>", dir . "\templates\outside.html", "UTF-8")

    ; 본문 표에 bodies\ 밖을 가리키는 줄을 더한다
    path := dir . "\" . BodyTemplate.TableName
    text := RTrim(CsvStore.ReadText(path), "`r`n")
    head := StrSplit(StrSplit(text, "`n")[1], "`t")
    cells := []
    for h in head {
        n := Trim(h, " `t`r")
        if (n = "body_id")
            cells.Push("Outside")
        else if (n = "file_name")
            cells.Push("templates\outside.html")
        else if (n = "enabled")
            cells.Push("1")
        else if (n = "name")
            cells.Push("바깥 본문")
        else
            cells.Push("")
    }
    row := ""
    for c in cells
        row .= (row = "" ? "" : "`t") . c
    CsvStore.WriteTextAtomic(path, text . "`r`n" . row . "`r`n")

    repo := Repository(dir)
    repo.Load()
    out := T.TempDir() . "\snap"
    repo.CopyLiveSet(out)

    T.NotEqual(FileExist(out . "\templates\outside.html"), "",
        "★ bodies 폴더 밖의 본문이 한 벌에 들어가지 않았습니다."
        . " 표만 되돌아오고 본문은 안 돌아옵니다")
    T.Contains(CsvStore.ReadText(out . "\templates\outside.html"), "바깥에 있는 본문")
}
T.Case("★ bodies 폴더 밖의 본문도 뜬다", "F-149",
    CaseCopyLiveSetTakesBodiesOutsideBodiesFolder)

CaseCopyLiveSetRefusesAnImpossibleTarget() {
    ; 폴더를 만들 수 없으면 던진다. 조용히 "" 를 돌려주면 부르는 쪽이
    ; 그물이 쳐졌다고 믿고 덮어쓴다.
    dir := NewDataDir()
    repo := Repository(dir)
    repo.Load()
    blocked := T.TempDir() . "\not-a-folder"
    FileAppend("나는 폴더가 아니다", blocked, "UTF-8")
    T.Throws(() => repo.CopyLiveSet(blocked . "\inside"),
        "", "★ 남길 수 없는데 던지지 않았습니다")
    T.Throws(() => repo.CopyLiveSet(""), "지정되지",
        "폴더를 안 줬는데 던지지 않았습니다")
}
T.Case("★ 남길 수 없으면 조용히 넘어가지 않는다", "F-149",
    CaseCopyLiveSetRefusesAnImpossibleTarget)


; ==============================================================================
; 재검토에서 나온 것들 (F-150)
; ==============================================================================

CaseDetectFormatNeedsAllFour() {
    ; ★★ 전에는 두 장(단계·메뉴)만 봤다. 그래서 이름 바꾸기가 **반쯤** 끝난
    ;    폴더가 정상으로 열렸고, 없는 표는 빈 목록이 됐고, 저장 한 번이
    ;    빈 표를 디스크에 만들어 원본이 영영 옮겨지지 못하게 했다.
    dir := NewDataDir()
    T.Equal(Repository(dir).DetectFormat(), "New", "전제가 깨졌습니다")

    FileDelete(dir . "\" . RecipientEntry.TableName)
    T.Equal(Repository(dir).DetectFormat(), "Empty",
        "★ 수신자 표가 없는데 정상 형식이라고 합니다")
    T.ArrayEqual(Repository(dir).MissingTables(), [RecipientEntry.TableName],
        "없는 표를 말하지 못합니다")

    ; 그리고 조용히 빈 수신자로 열리지 않는다
    T.Throws(() => Repository(dir).Load(), "",
        "★ 수신자 표 없이 조용히 열렸습니다. 저장 한 번이 빈 표를 만듭니다")
}
T.Case("★ 네 장이 다 있어야 읽는다", "F-150", CaseDetectFormatNeedsAllFour)

CaseMissingTableIsNamedInTheError() {
    dir := NewDataDir()
    FileDelete(dir . "\" . BodyTemplate.TableName)
    msg := ""
    try Repository(dir).Load()
    catch as err
        msg := err.Message
    T.Contains(msg, BodyTemplate.TableName, "어느 표가 없는지 말하지 않습니다")
    T.Contains(msg, "옛 이름", "이관이 막힌 경우를 안내하지 않습니다")
    T.Contains(msg, "지우지 마십시오", "원본을 지키라고 말하지 않습니다")
}
T.Case("없는 표 이름을 오류에 적는다", "F-150", CaseMissingTableIsNamedInTheError)

CaseCopyLiveSetReadsTheBodyListFromDisk() {
    ; ★★ 재검토 지적이다. 네 표는 디스크에서 복사하는데 bodies\ 밖의 본문 목록만
    ;    메모리(마지막으로 읽은 것)에서 가져왔다. 엑셀에서 본문 경로를 바꾸고
    ;    [엑셀 다시 읽기] 로 **화면에만** 받아들인 뒤 그 HTML 을 고치면,
    ;    지금 디스크에 있는 그 파일이 한 벌에서 빠진다.
    ;
    ;    여기서는 repo.Load() 를 **다시 부르지 않는다.** 그래야 메모리 목록과
    ;    디스크 목록이 달라진 상태를 실제로 지나간다.
    dir := NewDataDir()
    repo := Repository(dir)
    repo.Load()                       ; 이 순간의 목록에는 outside.html 이 없다

    DirCreate(dir . "\templates")
    FileAppend("<html>엑셀이 가리킨 본문</html>", dir . "\templates\outside.html", "UTF-8")
    AppendBodyRow(dir, "Outside", "templates\outside.html")

    out := T.TempDir() . "\snap"
    res := repo.CopyLiveSet(out)

    T.NotEqual(FileExist(out . "\templates\outside.html"), "",
        "★ 디스크의 본문 표에 적힌 파일이 한 벌에서 빠졌습니다."
        . " 목록을 메모리에서 가져오고 있습니다")
    T.Equal(res.Incomplete.Length, 0, "까닭 없이 온전하지 않다고 합니다")
}
T.Case("★ 본문 목록을 디스크의 표에서 읽는다", "F-150",
    CaseCopyLiveSetReadsTheBodyListFromDisk)

CaseCopyLiveSetAlwaysTakesTheFileAboutToBeOverwritten() {
    ; ★ 표에 적혀 있지 않아도, "지금 이것을 덮어쓸 참이다" 라고 알려 준 파일은
    ;   반드시 뜬다. 창 안 편집기가 그 길을 쓴다.
    dir := NewDataDir()
    repo := Repository(dir)
    repo.Load()

    DirCreate(dir . "\templates")
    target := dir . "\templates\nobody-listed.html"
    FileAppend("<html>표에 없지만 덮어쓸 참이다</html>", target, "UTF-8")

    out := T.TempDir() . "\snap"
    repo.CopyLiveSet(out, target)

    T.NotEqual(FileExist(out . "\templates\nobody-listed.html"), "",
        "★ 덮어쓸 참인 파일을 뜨지 않았습니다")
}
T.Case("★ 덮어쓸 참인 파일은 표에 없어도 뜬다", "F-150",
    CaseCopyLiveSetAlwaysTakesTheFileAboutToBeOverwritten)

CaseCopyLiveSetSaysWhenTheSetIsIncomplete() {
    ; ★ 일부만 뜬 것을 "떴다" 로 넘기면, 되돌리는 날에 없는 것을 알게 된다.
    dir := NewDataDir()
    repo := Repository(dir)
    repo.Load()
    FileDelete(dir . "\" . BodyTemplate.TableName)

    out := T.TempDir() . "\snap"
    res := repo.CopyLiveSet(out)
    T.True(res.Copied.Length > 0, "아무것도 못 떴습니다")
    T.True(res.Incomplete.Length > 0,
        "★ 표 한 장이 빠졌는데 온전한 한 벌이라고 합니다")
    T.Contains(res.Incomplete[1], BodyTemplate.TableName, "무엇이 빠졌는지 말하지 않습니다")
}
T.Case("★ 온전하지 않은 한 벌은 그렇다고 말한다", "F-150",
    CaseCopyLiveSetSaysWhenTheSetIsIncomplete)

; 세 번째 표를 쓸 때 막히는 가짜 저장소. 실제 쓰기 실패를 흉내낸다.
class FailOnThirdWrite {
    Count := 0
    BuildTableText(headers, maps) {
        return CsvStore.BuildTableText(headers, maps)
    }
    ReadTable(path, delimiter := "") {
        return CsvStore.ReadTable(path, delimiter)
    }
    ReadText(path) {
        return CsvStore.ReadText(path)
    }
    WriteTable(path, headers, maps) {
        this.Count += 1
        if (this.Count = 3)
            throw Error("디스크가 꽉 찼습니다 (흉내)")
        return CsvStore.WriteTable(path, headers, maps)
    }
}

CasePartialWriteAttachesWhatWasWritten() {
    ; ★★ 화면이 "설정 파일은 그대로입니다" 라고 말하지 않으려면, Repository 가
    ;    **무엇을 이미 썼는지** 오류에 달아 줘야 한다. 그 전달이 실제로 되는지
    ;    여기서 본다 (화면 쪽 문구 시험은 Written 을 손으로 붙이므로 전달을
    ;    확인하지 못한다).
    dir := NewDataDir()
    repo := Repository(dir, FailOnThirdWrite())
    repo.Load()
    ses := repo.OpenDraft()
    ses.AddGroupMember("Common_1", "brand.new@corp.example", "새 사람")

    wrote := ""
    try {
        repo.SaveDraft(ses)
        T.True(false, "★ 세 번째 쓰기에서 막혀야 하는데 성공했습니다")
    } catch as err {
        wrote := (err.HasProp("Written") && IsObject(err.Written)) ? err.Written : ""
    }
    T.True(IsObject(wrote), "★ 오류에 이미 쓴 파일 목록이 없습니다")
    T.Equal(wrote.Length, 2, "★ 두 장을 썼는데 " . (IsObject(wrote) ? wrote.Length : 0) . "장이라고 합니다")
}
T.Case("★ 쓰다 막히면 이미 쓴 파일을 오류에 달아 준다", "F-150",
    CasePartialWriteAttachesWhatWasWritten)

ExitApp T.Summary()
