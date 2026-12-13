#Requires AutoHotkey v2.0

; ==============================================================================
; test_workbookservice.ahk - app/WorkbookService.ahk 검증
;
; 통합문서 ↔ 표 네 장의 두 방향을 본다. 엑셀 경계는 가짜를 끼운다.
;
; ★★ 중심 검사는 **왕복**이다. 표 -> 통합문서 -> 표 를 돌렸을 때 값이 하나도
;    변하지 않아야 한다. 특히 스키마 밖의 열(menuLevel.note)과 사용자가 손으로
;    넣은 열, 그리고 한 칸에 여러 값이 들어가는 to_groups.
;
; 실행: AutoHotkey64.exe tests\test_workbookservice.ahk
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
#Include ..\src\infra\FileHasher.ahk
; ★ 여기서 쓰지는 않지만 포함해야 한다. WorkbookService.__New 의 기본값이
;   ExcelBridge() 라서, 없으면 불러 보지도 않은 채 "할당되지 않은 변수" 경고가 난다.
#Include ..\src\infra\ExcelBridge.ahk
#Include ..\src\domain\Models.ahk
#Include ..\src\domain\WorkbookSchema.ahk
#Include ..\src\domain\ActionRegistry.ahk
#Include ..\src\domain\Catalog.ahk
#Include ..\src\domain\RecipientMigration.ahk
#Include ..\src\app\WorkbookService.ahk

T.Init("WorkbookService")

; ==============================================================================
; 가짜 엑셀 경계 - 설계를 받아 두고, 읽을 때 그대로 돌려준다.
; 그래서 **왕복**을 엑셀 없이 돌릴 수 있다.
; ==============================================================================
class FakeBridge {
    __New(opts := "") {
        this.Spec := ""
        this.Sheets := Map()
        this.Sheets.CaseSense := "Off"
        this.ReadError := (IsObject(opts) && opts.HasProp("ReadError")) ? opts.ReadError : ""
        this.CreateError := (IsObject(opts) && opts.HasProp("CreateError")) ? opts.CreateError : ""
        this.Created := ""
    }

    CreateWorkbook(path, spec) {
        if (this.CreateError != "")
            throw Error(this.CreateError)
        this.Spec := spec
        ; 설계대로 "통합문서" 를 기억한다 - 머리글 한 줄 + 자료
        for one in spec.Sheets {
            recs := [one.Headers.Clone()]
            for row in one.Rows
                recs.Push(row.Clone())
            this.Sheets[one.Name] := recs
        }
        this.Created := path
        FileAppend("x", path, "UTF-8-RAW")      ; 파일이 있어야 ReadCandidate 가 진행한다
        return path
    }

    ReadSheets(path, wanted) {
        if (this.ReadError != "")
            throw Error(this.ReadError)
        out := Map()
        out.CaseSense := "Off"
        for name in wanted {
            if this.Sheets.Has(name)
                out[name] := this.Sheets[name]
        }
        return out
    }

    ; 시트를 직접 심는다 (사람이 엑셀에서 고친 상황을 만들 때)
    Put(name, records) {
        this.Sheets[name] := records
    }
    Drop(name) {
        if this.Sheets.Has(name)
            this.Sheets.Delete(name)
    }
}

MakeService(bridge) {
    return WorkbookService({ Bridge: bridge, AppVersion: "9.9.9" })
}

; 표 네 장을 모델로 짓는다. **스키마 밖의 열과 손으로 넣은 열을 일부러 섞는다.**
SampleParts() {
    levels := [HydrateOne(ApprovalLevel, Map("seq", "1", "level_name", "MenuGroup1"
        , "enabled", "1", "note", "1-2"))]
    menus := [HydrateOne(MenuRow, Map("seq", "1", "level1", "결재 요청", "level2", "서식1"
        , "to_groups", "EmailTo1;EmailTo2", "to_emails", "a@corp.example;c@corp.example", "cc_groups", "", "cc_emails", "", "body_id", "BODY1"
        , "action", "forward", "target", "", "enabled", "1", "note", "0912"
        , "담당부서", "재무"))]
    groups := [HydrateOne(RecipientEntry, Map("group_id", "EmailTo1"
        , "email", "a@corp.example", "person_name", "가나다", "note", "", "enabled", "1"))]
    bodies := [HydrateOne(BodyTemplate, Map("body_id", "BODY1", "body_name", "본문 1"
        , "file_name", "body1.html", "description", "", "enabled", "1"))]
    return { Levels: levels, Menus: menus, Groups: groups, Bodies: bodies, Warnings: [] }
}

; ★ Map.CaseSense 는 **빈 Map 에서만** 바꿀 수 있다 ("Map must be answer empty").
;   채운 뒤에 바꾸려다 터졌다. 스키마와 열 이름을 정확히 같게 쓰므로 필요도 없다.
HydrateOne(cls, m) {
    return RowMapper.Hydrate(cls, m, cls.TableName)
}

BookPath() {
    return T.TempDir() . "\설정.xlsx"
}

; ==============================================================================
; 1. ★★ 왕복 - 값이 하나도 변하지 않아야 한다
; ==============================================================================

CaseRoundTripKeepsEveryValue() {
    b := FakeBridge()
    svc := MakeService(b)
    made := svc.Create(SampleParts(), BookPath())
    T.True(made.Ok, "통합문서를 만들지 못했습니다: " . (made.HasProp("Problem") ? made.Problem : ""))

    got := svc.ReadCandidate(made.Path)
    T.True(got.Ok, "되읽지 못했습니다: " . (got.HasProp("Problem") ? got.Problem : ""))

    T.Equal(got.Parts.Levels.Length, 1)
    T.Equal(got.Parts.Levels[1].Name, "MenuGroup1")

    ; ★★ 스키마 밖의 열
    T.Equal(got.Parts.Levels[1].ExtraColumns["note"], "1-2"
        , "★★ menuLevel 의 note 가 왕복에서 사라졌습니다 (스키마 밖의 열입니다)")

    m := got.Parts.Menus[1]
    T.Equal(m.Level1, "결재 요청", "한글이 깨집니다")
    T.Equal(m.BodyId, "BODY1")
    ; ★ 한 칸에 여러 값
    T.Equal(m.ToGroups, "EmailTo1;EmailTo2"
        , "★ to_groups 의 여러 값이 왕복에서 바뀌었습니다")
    T.Equal(m.ToEmails, "a@corp.example;c@corp.example"
        , "★ to_emails 의 여러 값이 왕복에서 바뀌었습니다")
    ; ★ 선행 0 (텍스트 서식이 지키는 것)
    ; ★ menus 의 note 는 **스키마 안**이라 속성으로 온다. menuLevel 의 note 와
    ;   다르다 - 그쪽은 스키마 밖이라 ExtraColumns 다. 두 경우를 다 확인하는 셈이다.
    T.Equal(m.Note, "0912", "★ 선행 0 이 사라졌습니다")
    ; ★ 손으로 넣은 열
    T.Equal(m.ExtraColumns["담당부서"], "재무"
        , "★ 손으로 넣은 열이 왕복에서 사라졌습니다")

    T.Equal(got.Parts.Groups[1].PersonName, "가나다")
    T.Equal(got.Parts.Bodies[1].FileName, "body1.html")
}
T.Case("★★ 표 -> 통합문서 -> 표 왕복에서 값이 그대로다", "WS-01", CaseRoundTripKeepsEveryValue)

CaseCreateCarriesHeadersAndProvenance() {
    b := FakeBridge()
    made := MakeService(b).Create(SampleParts(), BookPath())
    T.True(made.Ok)
    T.True(made.WorkbookId != "", "통합문서 식별자를 적지 않았습니다")

    ; 머리글에 추가 열이 들어 있어야 한다
    menus := ""
    for one in b.Spec.Sheets {
        if (one.Name = "menus")
            menus := one
    }
    T.Contains(WorkbookSchema.JoinNames(menus.Headers), "담당부서"
        , "★ 손으로 넣은 열이 통합문서 머리글에 없습니다")

    T.True(b.Spec.Provenance.Has("OT_WorkbookFormat"), "통합문서 판 번호가 없습니다")
    T.Equal(b.Spec.Provenance["OT_AppVersion"], "9.9.9")
    T.Equal(b.Spec.InfoSheet, WorkbookSchema.InfoSheet)
    T.True(b.Spec.Info.Lines.Length > 5, "설명이 너무 짧습니다")
}
T.Case("설계가 머리글과 출처를 담는다", "WS-01", CaseCreateCarriesHeadersAndProvenance)

; ★ 드롭다운 범위와 서식 범위가 **같은 줄 수**여야 한다. 다르면 드롭다운은 있는데
;   텍스트 서식이 없는 줄이 생기고, 거기 적은 값이 날짜가 된다.
CaseFormatRangeCoversTheDropdownRange() {
    b := FakeBridge()
    MakeService(b).Create(SampleParts(), BookPath())
    for one in b.Spec.Sheets {
        want := 0
        for d in b.Spec.Dropdowns {
            if (StrCompare(d.Sheet, one.Name, false) = 0 && d.Rows > want)
                want := d.Rows
        }
        if (want = 0)
            continue
        T.True(one.FormatRows >= want
            , "★ " . one.Name . " 의 텍스트 서식이 " . one.FormatRows . "줄인데"
            . " 드롭다운은 " . want . "줄까지 있습니다. 그 사이 줄은 날짜로 바뀝니다")
    }
}
T.Case("★ 서식 범위가 드롭다운 범위를 덮는다", "WS-01", CaseFormatRangeCoversTheDropdownRange)

; ==============================================================================
; 2. 읽을 때 막는 것들 - 전부 "설정은 그대로" 다
; ==============================================================================

CaseMissingSheetIsNamed() {
    b := FakeBridge()
    svc := MakeService(b)
    made := svc.Create(SampleParts(), BookPath())
    b.Drop("emailGroup")

    got := svc.ReadCandidate(made.Path)
    T.False(got.Ok, "시트가 없는데 통과했습니다")
    T.Contains(got.Problem, "emailGroup", "어느 시트가 없는지 말하지 않습니다")
    T.Contains(got.Problem, "이름은 그대로", "무엇을 하라는지 말하지 않습니다")
    T.Contains(got.Problem, "따로 만드신 시트", "사람이 더한 시트는 괜찮다고 말하지 않습니다")
}
T.Case("빠진 시트를 이름까지 말한다", "WS-02", CaseMissingSheetIsNamed)

; 읽는 사이에 파일이 바뀐다 (동기화 도구가 바꿔치기) - 읽기 전 · 후 지문이 다르면 거절한다
class SwapWhileReadingBridge extends FakeBridge {
    ReadSheets(path, wanted) {
        out := super.ReadSheets(path, wanted)
        if this.HasProp("SwapTo") {
            f := FileOpen(path, "w", "UTF-8-RAW")
            f.Write(this.SwapTo)
            f.Close()
        }
        return out
    }
}

CaseFileSwappedWhileReadingIsRefused() {
    b := SwapWhileReadingBridge()
    svc := MakeService(b)
    made := svc.Create(SampleParts(), BookPath())
    T.True(svc.ReadCandidate(made.Path).Ok, "바뀌지 않았는데 거절했습니다")
    b.SwapTo := "someone else's workbook"
    got := svc.ReadCandidate(made.Path)
    T.False(got.Ok, "★ 읽는 사이에 바뀐 파일을 받아들였습니다")
    T.Contains(got.Problem, "읽는 사이에", "이유를 말하지 않습니다")
    T.Contains(got.Problem, "그대로", "설정이 그대로라고 말하지 않습니다")
}
T.Case("★ 읽는 사이에 통합문서가 바뀌면 거절한다", "WS-02", CaseFileSwappedWhileReadingIsRefused)

CaseMissingColumnIsNamed() {
    b := FakeBridge()
    svc := MakeService(b)
    made := svc.Create(SampleParts(), BookPath())
    ; 머리글에서 필수 열을 지운다
    b.Put("emailGroup", [["email", "person_name"], ["a@corp.example", "가나다"]])

    got := svc.ReadCandidate(made.Path)
    T.False(got.Ok, "필수 열이 없는데 통과했습니다")
    T.Contains(got.Problem, "group_id", "어느 열이 없는지 말하지 않습니다")
}
T.Case("빠진 필수 열을 이름까지 말한다", "WS-02", CaseMissingColumnIsNamed)

; ★★ 가운데 빈 머리글 - 값이 한 칸씩 밀려 **수신자 그룹이 조용히 바뀌던** 그 사고.
;    통합문서도 같은 규칙을 타야 한다 (CsvStore.TableFromRecords 를 거치므로).
CaseBlankMiddleHeaderIsRefused() {
    b := FakeBridge()
    svc := MakeService(b)
    made := svc.Create(SampleParts(), BookPath())
    b.Put("emailGroup", [["group_id", "", "person_name", "note", "enabled"]
        , ["EmailTo1", "a@corp.example", "가나다", "", "1"]])

    got := svc.ReadCandidate(made.Path)
    T.False(got.Ok, "★★ 가운데 빈 머리글을 통과시켰습니다. 값이 한 칸씩 밀립니다")
    T.Contains(got.Problem, "emailGroup", "어느 시트인지 말하지 않습니다")
    T.Contains(got.Problem, "비어 있습니다", "왜 막았는지 말하지 않습니다")
}
T.Case("★★ 가운데 빈 머리글을 거부한다", "WS-02", CaseBlankMiddleHeaderIsRefused)

; ★ 고칠 줄이 있으면 **어느 시트 몇 행인지** 말한다. 시트 이름이어야 한다 -
;   tsv 이름을 적으면 없는 파일을 뒤지게 된다.
CaseBadRowNamesTheSheetAndLine() {
    b := FakeBridge()
    svc := MakeService(b)
    made := svc.Create(SampleParts(), BookPath())
    ; 필수 열 seq 를 비운다
    b.Put("menuLevel", [["seq", "level_name", "enabled"], ["", "MenuGroup1", "1"]])

    got := svc.ReadCandidate(made.Path)
    T.False(got.Ok, "필수 값이 빈 줄을 통과시켰습니다")
    T.Contains(got.Problem, "menuLevel", "어느 시트인지 말하지 않습니다")
    T.False(InStr(got.Problem, "menuLevel_current.tsv") > 0
        , "★ tsv 파일 이름을 가리킵니다. 사용자가 고칠 자리는 시트입니다")
}
T.Case("★ 고칠 줄을 시트 이름으로 가리킨다", "WS-02", CaseBadRowNamesTheSheetAndLine)

; 머리글보다 칸이 많은 줄은 조용히 버리지 않고 알려준다.
CaseOverflowCellsAreReported() {
    b := FakeBridge()
    svc := MakeService(b)
    made := svc.Create(SampleParts(), BookPath())
    b.Put("bodies", [["body_id", "body_name", "file_name", "description", "enabled"]
        , ["BODY1", "본문 1", "body1.html", "", "1", "엉뚱한 값"]])

    got := svc.ReadCandidate(made.Path)
    T.True(got.Ok, "읽기는 돼야 합니다: " . (got.HasProp("Problem") ? got.Problem : ""))
    T.True(got.Parts.Warnings.Length > 0, "★ 넘치는 칸을 조용히 버렸습니다")
    T.Contains(got.Parts.Warnings[1], "엉뚱한 값", "무엇이 버려졌는지 말하지 않습니다")
}
T.Case("넘치는 칸을 조용히 버리지 않는다", "WS-02", CaseOverflowCellsAreReported)

; ==============================================================================
; 3. 경계가 낸 오류는 그대로 전한다
;
; ★ ExcelBridge 가 이미 사람이 읽을 글을 만든다 (열려 있음 · 암호 · 엑셀 못 띄움).
;   여기서 다시 쓰면 원인이 흐려진다.
; ==============================================================================

CaseBridgeProblemIsPassedThrough() {
    b := FakeBridge({ ReadError: "통합문서가 지금 엑셀에서 열려 있습니다. 저장하고 닫아 주세요." })
    svc := MakeService(b)
    path := BookPath()
    FileAppend("x", path, "UTF-8-RAW")

    got := svc.ReadCandidate(path)
    T.False(got.Ok)
    T.Contains(got.Problem, "저장하고 닫아"
        , "★ 경계가 만든 안내를 다른 말로 덮었습니다")
}
T.Case("★ 경계의 안내를 그대로 전한다", "WS-03", CaseBridgeProblemIsPassedThrough)

CaseMissingWorkbookTellsHowToMakeIt() {
    got := MakeService(FakeBridge()).ReadCandidate(T.TempDir() . "\없다.xlsx")
    T.False(got.Ok)
    T.Contains(got.Problem, "엑셀에서 편집하기"
        , "통합문서를 어떻게 만드는지 말하지 않습니다")
}
T.Case("통합문서가 없으면 만드는 법을 말한다", "WS-03", CaseMissingWorkbookTellsHowToMakeIt)

CaseCreateFailurePassesThrough() {
    b := FakeBridge({ CreateError: "디스크가 꽉 찼습니다" })
    got := MakeService(b).Create(SampleParts(), BookPath())
    T.False(got.Ok)
    T.Contains(got.Problem, "디스크가 꽉", "원래 오류를 버렸습니다")
}
T.Case("못 만들면 원래 오류를 전한다", "WS-03", CaseCreateFailurePassesThrough)

; ==============================================================================
; 4. 자리
; ==============================================================================

CaseWorkbookSitsInTheSettingsFolder() {
    T.Equal(WorkbookService.PathFor("C:\설정"), "C:\설정\AppSetting.xlsx")
    T.Equal(WorkbookService.PathFor(""), "")
}
T.Case("통합문서는 설정 폴더 안에 있다", "WS-04", CaseWorkbookSitsInTheSettingsFolder)

; ★ 통합문서와 그 안에 앱이 붙이는 이름은 **영어**다 (1.3.1).
;   시스템 코드페이지가 1252 인 PC 에서 한글 이름은 도구에 따라 깨진다.
CaseAppGivenNamesAreEnglish() {
    names := [WorkbookService.FileName, WorkbookSchema.InfoSheet, WorkbookSchema.HelperSheet]
    for one in WorkbookSchema.Lists()
        names.Push(one.Name)
    for one in WorkbookSchema.Dropdowns()
        names.Push(one.Source)
    for n in names {
        T.False(RegExMatch(n, "[^\x20-\x7E]") > 0
            , "★ 앱이 통합문서에 붙이는 이름에 영어가 아닌 글자가 있습니다: " . n)
    }
}
T.Case("★ 통합문서와 그 안의 이름은 영어다", "WS-04", CaseAppGivenNamesAreEnglish)

; ★ 설명 시트가 사용자가 제일 먼저 보는 자리다. 꼭 들어가야 하는 말이 있다.
;   한 줄은 [영어, 한글] 이고, 같은 말을 **두 쪽 다** 해야 한다 (1.3.1).
CaseInfoSheetSaysWhatMatters() {
    en := ""
    ko := ""
    for line in WorkbookService.InfoLines() {
        T.True((line is Array) && line.Length = 2, "★ 설명 한 줄이 [영어, 한글] 두 칸이 아닙니다")
        en .= line[1] . "`n"
        ko .= line[2] . "`n"
        ; 한쪽만 적힌 줄이 없어야 한다 (빈 줄은 둘 다 비어 있다)
        T.Equal(Trim(line[1]) = "", Trim(line[2]) = ""
            , "한쪽 말로만 적힌 줄이 있습니다: [" . line[1] . "] [" . line[2] . "]")
    }
    T.Contains(en, "SAVE and CLOSE", "닫아야 읽힌다는 것을 영어로 말하지 않습니다")
    T.Contains(ko, "저장하고 닫아", "닫아야 읽힌다는 것을 말하지 않습니다")
    T.Contains(en, "Text", "서식을 풀지 말라고 영어로 말하지 않습니다")
    T.Contains(ko, "텍스트", "서식을 풀지 말라고 말하지 않습니다")
    T.Contains(en, "semicolons", "여러 값 칸을 영어로 설명하지 않습니다")
    T.Contains(ko, "쌍반점", "여러 값 칸을 설명하지 않습니다")
    for side in [en, ko] {
        T.Contains(side, "NONE", "드롭다운이 제안일 뿐이라는 것을 설명하지 않습니다")
        T.Contains(side, "bodies", "본문 HTML 이 어디 있는지 말하지 않습니다")
        T.Contains(side, "settings.ini", "이 PC 설정이 따로라는 것을 말하지 않습니다")
        T.Contains(side, "[엑셀에서 읽어오기]", "화면의 버튼 이름 그대로 가리키지 않습니다")
    }
    ; ★ 경로에 역슬래시가 두 개씩 들어가 있었다 (AHK 는 \ 를 이스케이프하지 않는다)
    T.False(InStr(en . ko, "\\") > 0, "★ 경로에 역슬래시가 두 번씩 적혀 있습니다")
}
T.Case("설명 시트가 꼭 필요한 말을 두 말로 담는다", "WS-04", CaseInfoSheetSaysWhatMatters)

; ==============================================================================
; 5. ★ 1.3.0 의 이름(설정.xlsx)에서 넘어오기
;
;    새 이름이 없고 옛 이름만 있으면, 묻지 않고 새로 만들면 원본이 둘이 된다.
;    이름만 바꿔 계속 쓴다 - 내용은 손대지 않는다.
; ==============================================================================

CaseLegacyWorkbookIsFound() {
    dir := T.TempDir()
    T.Equal(WorkbookService.LegacyPathFor(dir), "", "아무것도 없는데 옛 통합문서가 있다고 합니다")
    FileAppend("x", dir . "\설정.xlsx")
    T.Equal(WorkbookService.LegacyPathFor(dir), dir . "\설정.xlsx", "옛 이름의 통합문서를 못 찾습니다")
    FileAppend("y", dir . "\AppSetting.xlsx")
    T.Equal(WorkbookService.LegacyPathFor(dir), ""
        , "★ 새 이름이 있는데도 옛 것을 가리킵니다. 그러면 원본이 어느 쪽인지 흔들립니다")
}
T.Case("옛 이름의 통합문서는 새 이름이 없을 때만 찾는다", "WS-05", CaseLegacyWorkbookIsFound)

CaseAdoptLegacyRenamesAndKeepsContent() {
    dir := T.TempDir()
    FileAppend("내용 그대로", dir . "\설정.xlsx", "UTF-8")
    res := WorkbookService.AdoptLegacy(dir)
    T.True(res.Ok, res.HasProp("Problem") ? res.Problem : "옮기지 못했습니다")
    T.Equal(res.To, dir . "\AppSetting.xlsx")
    T.False(FileExist(dir . "\설정.xlsx") != "", "옛 이름이 그대로 남았습니다")
    T.Equal(FileRead(dir . "\AppSetting.xlsx", "UTF-8"), "내용 그대로", "★ 이름을 바꾸다 내용이 바뀌었습니다")

    again := WorkbookService.AdoptLegacy(dir)
    T.True(again.Ok, "두 번째는 할 일이 없어야 합니다")
    T.Equal(again.From, "", "옮길 것이 없는데 무엇을 옮겼다고 합니다")
}
T.Case("★ 옛 통합문서는 이름만 바꾸고 내용은 그대로다", "WS-05", CaseAdoptLegacyRenamesAndKeepsContent)

CaseAdoptLegacyNeverOverwrites() {
    dir := T.TempDir()
    FileAppend("옛 것", dir . "\설정.xlsx", "UTF-8")
    FileAppend("새 것", dir . "\AppSetting.xlsx", "UTF-8")
    res := WorkbookService.AdoptLegacy(dir)
    T.True(res.Ok, "새 이름이 있으면 할 일이 없을 뿐입니다")
    T.Equal(FileRead(dir . "\AppSetting.xlsx", "UTF-8"), "새 것", "★★ 새 통합문서를 옛 것으로 덮었습니다")
    T.Equal(FileRead(dir . "\설정.xlsx", "UTF-8"), "옛 것", "옛 통합문서를 건드렸습니다")
}
T.Case("★★ 새 통합문서를 옛 것으로 덮지 않는다", "WS-05", CaseAdoptLegacyNeverOverwrites)

; ==============================================================================
; 받는 사람 칸 넷 (1.5.1) - 옛 통합문서(받는 사람 칸 둘)도 읽는다
; ==============================================================================

MenusSheetName(b) {
    for one in b.Spec.Sheets {
        for h in one.Headers {
            if (h = "level1")
                return one.Name
        }
    }
    return ""
}

CaseOldWorkbookIsMigrated() {
    b := FakeBridge()
    svc := MakeService(b)
    made := svc.Create(SampleParts(), BookPath())
    name := MenusSheetName(b)
    T.True(name != "", "시험의 전제: 메뉴 시트를 찾아야 합니다")
    ; 1.5.0 이 만든 통합문서처럼 받는 사람 칸이 둘
    b.Put(name, [["seq", "level1", "level2", "to_groups", "cc_groups", "body_id", "action", "target", "enabled", "note"]
        , ["1", "결재 요청", "서식1", "EmailTo1;b@corp.example", "", "BODY1", "forward", "", "1", ""]])
    got := svc.ReadCandidate(made.Path)
    T.True(got.Ok, "★ 옛 통합문서를 읽지 못합니다: " . (got.HasProp("Problem") ? got.Problem : ""))
    row := got.Parts.Menus[1]
    T.Equal(row.ToGroups, "EmailTo1")
    T.Equal(row.ToEmails, "b@corp.example", "★ 옛 통합문서의 주소를 주소 칸으로 옮기지 않았습니다")
    ; 한 열만 있으면 거절
    b.Put(name, [["seq", "level1", "level2", "to_groups", "cc_groups", "cc_emails", "body_id"]
        , ["1", "결재 요청", "서식1", "EmailTo1", "", "", "BODY1"]])
    bad := svc.ReadCandidate(made.Path)
    T.False(bad.Ok, "★ 한 열만 있는 시트를 읽었습니다")
    T.Contains(bad.Problem, "to_emails")
}
T.Case("★ 옛 통합문서(받는 사람 칸 둘)를 읽으면 주소를 옮기고, 한 열만 있으면 거절한다", "WS-RCP", CaseOldWorkbookIsMigrated)

; 옛 통합문서의 다른 시트에 틀린 값이 있으면, 그 시트를 짚는다 (옮기기가 "메뉴 시트" 오류로 가리지 않는다)
CaseOldWorkbookBadValueNamesItsSheet() {
    b := FakeBridge()
    svc := MakeService(b)
    made := svc.Create(SampleParts(), BookPath())
    name := MenusSheetName(b)
    b.Put(name, [["seq", "level1", "level2", "to_groups", "cc_groups", "body_id", "action", "target", "enabled", "note"]
        , ["1", "결재 요청", "서식1", "EmailTo1;b@corp.example", "", "BODY1", "forward", "", "1", ""]])
    gname := ""
    for one in b.Spec.Sheets {
        for h in one.Headers {
            if (h = "group_id")
                gname := one.Name
        }
    }
    b.Put(gname, [["group_id", "email", "person_name", "note", "enabled"], ["EmailTo1", "a@corp.example", "", "", "banana"]])
    got := svc.ReadCandidate(made.Path)
    T.False(got.Ok, "참/거짓이 아닌 enabled 를 받았습니다")
    T.Contains(got.Problem, "[" . gname . " 2행]", "★ 어느 시트 · 몇 째 줄인지 말하지 않습니다")
    T.Contains(got.Problem, "banana")
    T.False(InStr(got.Problem, "[" . name . " ") > 0, "★ 메뉴 시트를 탓합니다: " . got.Problem)
}
T.Case("★ 틀린 enabled 는 그 시트와 줄 번호를 짚는다", "WS-RCP", CaseOldWorkbookBadValueNamesItsSheet)

CaseNewWorkbookHasFourRecipientColumns() {
    b := FakeBridge()
    MakeService(b).Create(SampleParts(), BookPath())
    heads := ""
    for one in b.Spec.Sheets {
        if (one.Name = MenusSheetName(b)) {
            for h in one.Headers
                heads .= h . ","
        }
    }
    T.Contains(heads, "to_groups,to_emails,cc_groups,cc_emails,", "새 통합문서의 메뉴 시트 열 순서가 다릅니다: " . heads)
}
T.Case("새 통합문서의 메뉴 시트에는 받는 사람 칸이 넷", "WS-RCP", CaseNewWorkbookHasFourRecipientColumns)

ExitApp T.Summary()
