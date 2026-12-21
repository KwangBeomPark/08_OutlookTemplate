#Requires AutoHotkey v2.0

; ==============================================================================
; test_excelbridge.ahk - infra/ExcelBridge.ahk 검증
;
; ★ **진짜 엑셀을 띄우지 않는다.** 가짜 애플리케이션을 주입해서 ExcelBridge 의
;   실제 추출 코드와 뒷정리 코드를 돌린다. 가짜가 "무엇을 당했는지" 기록하므로
;   매크로를 끄고 열었는지, Close·Quit 를 했는지까지 볼 수 있다.
;
; ★ 가짜로 **확인할 수 없는 것**이 있다. 진짜 잠금, 진짜 저장 충실도, 진짜 프로세스
;   정리는 가짜가 흉내 낼 수 없다. 그래서 그 셋은 릴리즈 전에 실제 엑셀로 한 번
;   확인하는 몫으로 남는다 (검토에서 지적받은 그대로다).
;   다만 **잠금 판정의 바탕**은 여기서 실제 파일로 확인한다 - FileOpen 동작이라
;   엑셀이 필요 없다.
;
; 실행: AutoHotkey64.exe tests\test_excelbridge.ahk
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
#Include ..\src\infra\ExcelBridge.ahk

T.Init("ExcelBridge")

; ==============================================================================
; 가짜 엑셀
;
; ExcelBridge 가 실제로 건드리는 것만 흉내 낸다. 시트는 2차원 배열을 들고 있고,
; COUNTA 를 그 배열에서 계산한다 - 즉 ExcelBridge 의 범위 찾기 코드가 **실제로
; 돌아간다.**
;
; ★★ 숨긴 줄 · 숨긴 열도 진짜 엑셀처럼 흉내 낸다 (실제 엑셀 16 에서 잰 그대로):
;    `End(xlUp)` · `End(xlToLeft)` 는 숨긴 칸을 **건너뛰고**, `COUNTA` 는 **센다.**
;    그래서 누가 범위 찾기를 End 로 되돌리면 숨긴 줄 시험이 깨진다.
; ==============================================================================

global XlUpForFake := -4162

class FakeCell {
    __New(row, col, value) {
        this.Row := row
        this.Column := col
        this.Value2 := value
        this._sheet := ""
    }
    ; End(방향) - 값이 있는 쪽으로 미끄러진다. ★ 진짜처럼 숨긴 줄 · 열은 건너뛴다.
    End(direction) {
        s := this._sheet
        if (direction = XlUpForFake) {
            r := Min(this.Row, s.RowCount + 1)
            while (r > 1) {
                r--
                if (!s.HiddenRows.Has(r) && s.At(r, this.Column) != "")
                    return s.MakeCell(r, this.Column)
            }
            return s.MakeCell(1, this.Column)
        }
        ; XlToLeft
        c := Min(this.Column, s.ColCount + 1)
        while (c > 1) {
            c--
            if (!s.HiddenCols.Has(c) && s.At(this.Row, c) != "")
                return s.MakeCell(this.Row, c)
        }
        return s.MakeCell(this.Row, 1)
    }
}

class FakeCells {
    __New(sheet) {
        this._sheet := sheet
    }
    Item(row, col) {
        return this._sheet.MakeCell(row, col)
    }
}

class FakeRange {
    __New(sheet, r1, c1, r2, c2) {
        this._sheet := sheet
        this._r1 := r1
        this._c1 := c1
        this._r2 := r2
        this._c2 := c2
    }
    ; ★ 수식이 있는지. 시트 전체 표시(HasFormula) 또는 범위 안의 수식 칸(FormulaCells).
    ;   진짜처럼 묻기가 실패할 수도 있다(HasFormulaError).
    HasFormula {
        get {
            s := this._sheet
            if (s.HasFormulaError != "")
                throw Error(s.HasFormulaError)
            if (s.HasFormulaErrorBody != "" && this._r2 > 1)
                throw Error(s.HasFormulaErrorBody)     ; 머리글 줄만 묻는 것은 된다
            if s.HasFormula
                return true
            for k, _ in s.FormulaCells {
                rc := StrSplit(k, ",")
                if (rc[1] >= this._r1 && rc[1] <= this._r2 && rc[2] >= this._c1 && rc[2] <= this._c2)
                    return ""                   ; 진짜는 섞여 있으면 빈 값을 준다
            }
            return false
        }
    }
    ; ★ COM 은 2차원 덩어리를 준다. 중첩 배열로 흉내 낸다 (ExcelBridge._At 이
    ;   양쪽을 다 받는다). ★ 진짜처럼 **한 칸 범위면 값 하나**를 준다.
    Value2 {
        get {
            if (this._r1 = this._r2 && this._c1 = this._c2)
                return this._sheet.At(this._r1, this._c1)
            out := []
            r := this._r1
            while (r <= this._r2) {
                row := []
                c := this._c1
                while (c <= this._c2) {
                    ; 못 읽는 칸은 덩어리에서 빠진다 - 그 칸을 집으면 실패한다
                    if (this._sheet.BrokenCell != r . "," . c)
                        row.Push(this._sheet.At(r, c))
                    c++
                }
                out.Push(row)
                r++
            }
            return out
        }
    }
}

; 시트의 "실제 끝". 진짜 엑셀처럼 자료보다 훨씬 큰 수를 준다.
; ★ ExcelBridge 가 **상한이 아니라 이 끝에서** 찾기를 시작해야 한다. 그래야
;   상한 밖에 있는 값을 못 보고 조용히 자르는 일이 없다.
class FakeEdge {
    __New(count) {
        this.Count := count
    }
}

; sheet.Application.WorksheetFunction.CountA(범위) 흉내. ★ 숨김과 무관하게 센다.
class FakeWorksheetFunction {
    __New(log) {
        this._log := log
    }
    CountA(rng) {
        this._log.Push(1)
        if (rng._sheet.CountAError != "")
            throw Error(rng._sheet.CountAError)
        s := rng._sheet
        n := 0
        ; 시트 끝 같은 먼 칸(Extra)은 따로 센다 - 배열을 백만 줄로 늘리지 않으려고
        for k, v in s.Extra {
            rc := StrSplit(k, ",")
            if ((v != "") && rc[1] >= rng._r1 && rc[1] <= rng._r2 && rc[2] >= rng._c1 && rc[2] <= rng._c2)
                n++
        }
        ; 결과가 "" 인 수식 칸도 진짜 COUNTA 는 센다
        for k, _ in s.FormulaCells {
            rc := StrSplit(k, ",")
            if (s.At(rc[1], rc[2]) = "" && rc[1] >= rng._r1 && rc[1] <= rng._r2 && rc[2] >= rng._c1 && rc[2] <= rng._c2)
                n++
        }
        r := rng._r1
        last := Min(rng._r2, s.RowCount)
        while (r <= last) {
            c := rng._c1
            lastC := Min(rng._c2, s.ColCount)
            while (c <= lastC) {
                if (s.At(r, c) != "")
                    n++
                c++
            }
            r++
        }
        return n + 0.0          ; 진짜도 실수로 준다
    }
}

class FakeApplication {
    __New(log) {
        this.WorksheetFunction := FakeWorksheetFunction(log)
    }
}

class FakeSheet {
    ; grid : 행마다 칸 배열
    __New(name, grid) {
        this.Name := name
        this._grid := (grid is Array) ? grid : []
        this.Cells := FakeCells(this)
        this.Rows := FakeEdge(1048576)
        this.Columns := FakeEdge(16384)
        this.HasFormula := false
        this.HiddenRows := Map()        ; 숨긴 줄 번호 (필터 · 숨기기 · 접은 그룹)
        this.HiddenCols := Map()
        this.CountACalls := []          ; COUNTA 를 몇 번 불렀나
        this.CountAError := ""          ; 주면 COUNTA 가 그 메시지로 실패한다
        this.Extra := Map()             ; "행,열" -> 값. 배열 밖의 먼 칸 (시트 끝 등)
        this.BrokenCell := ""           ; "행,열" - 여러 칸 Value2 에서 그 칸만 읽을 수 없다
        this.FormulaCells := Map()      ; "행,열" -> true. 값이 "" 여도 COUNTA 는 센다 (="" 처럼)
        this.HasFormulaError := ""      ; 주면 HasFormula 묻기가 그 메시지로 실패한다
        this.HasFormulaErrorBody := ""  ; 주면 2행 이상을 덮는 범위의 묻기만 실패한다
        this.Application := FakeApplication(this.CountACalls)
    }
    RowCount => this._grid.Length
    ColCount {
        get {
            w := 0
            for row in this._grid {
                if (row is Array && row.Length > w)
                    w := row.Length
            }
            return w
        }
    }
    At(r, c) {
        if this.Extra.Has(r . "," . c)
            return this.Extra[r . "," . c]
        if (r < 1 || r > this._grid.Length)
            return ""
        row := this._grid[r]
        if !(row is Array) || c < 1 || c > row.Length
            return ""
        return row[c]
    }
    MakeCell(r, c) {
        cell := FakeCell(r, c, this.At(r, c))
        cell._sheet := this
        return cell
    }
    Range(a, b) {
        return FakeRange(this, a.Row, a.Column, b.Row, b.Column)
    }
}

class FakeSheets {
    __New(sheets) {
        this._sheets := sheets
    }
    Count => this._sheets.Length
    Item(i) => this._sheets[i]
}

class FakeWorkbook {
    __New(sheets, log) {
        this.Sheets := FakeSheets(sheets)
        this._log := log
    }
    Close(saveChanges) {
        this._log.Push("close:" . (saveChanges ? "save" : "nosave"))
    }
}

class FakeExcel {
    ; sheets : FakeSheet 배열.  openError : 던질 메시지 (""면 정상)
    ;
    ; ★ 제 몫의 속성은 DefineProp 으로 **직접** 만든다. 평범하게 `this.Log := log`
    ;   라고 쓰면 아래 __Set 이 잡아채고, 그 안에서 또 this.Props 를 건드려
    ;   무한 재귀가 된다 (실제로 그렇게 터졌다).
    __New(sheets, log, openError := "") {
        this.DefineProp("_sheets", { Value: sheets })
        this.DefineProp("Log", { Value: log })
        this.DefineProp("_openError", { Value: openError })
        this.DefineProp("Props", { Value: Map() })
        this.DefineProp("Workbooks", { Value: FakeWorkbooks(this) })
    }
    Quit() {
        this.Log.Push("quit")
    }
    ; ExcelBridge 가 설정하는 속성을 기록한다 - 매크로를 끄고 열었는지 보기 위해서.
    ; (Visible · DisplayAlerts · AutomationSecurity 같은 것들은 여기로 온다)
    __Set(name, params, value) {
        this.Props[name] := value
        this.Log.Push("set:" . name . "=" . String(value))
    }
}

class FakeWorkbooks {
    __New(app) {
        this._app := app
    }
    Open(path, updateLinks := "", readOnly := "", format := "", password := "", writePassword := "", ignoreReadOnlyRecommended := false) {
        this._app.Log.Push("open:" . path . "|links=" . String(updateLinks)
            . "|ro=" . String(readOnly) . "|hasPasswordArg=" . (password != "")
            . "|ignoreReadOnlyRecommended=" . String(ignoreReadOnlyRecommended))
        if (this._app._openError != "")
            throw Error(this._app._openError)
        return FakeWorkbook(this._app._sheets, this._app.Log)
    }
}

; 가짜를 끼운 ExcelBridge 와 그 기록을 함께 돌려준다.
MakeBridge(sheets, openError := "") {
    log := []
    bridge := ExcelBridge({ Factory: () => FakeExcel(sheets, log, openError) })
    return { Bridge: bridge, Log: log }
}

; 읽을 파일이 실제로 있어야 ReadSheets 가 진행한다 (FileExist 를 본다).
TouchBook(name := "settings.xlsx") {
    p := T.TempDir() . "\" . name
    FileAppend("x", p, "UTF-8-RAW")
    return p
}

LogHas(log, needle) {
    for line in log {
        if InStr(line, needle)
            return true
    }
    return false
}

; ==============================================================================
; 1. 읽기
; ==============================================================================

CaseReadsAGridAsRecords() {
    sheets := [FakeSheet("menus", [
        ["seq", "level1", "enabled"],
        ["1", "결재 요청", "1"],
        ["2", "지급 요청", "0"]])]
    m := MakeBridge(sheets)
    got := m.Bridge.ReadSheets(TouchBook(), ["menus"])

    T.True(got.Has("menus"), "시트를 못 읽었습니다")
    recs := got["menus"]
    T.Equal(recs.Length, 3, "행 수가 다릅니다 (머리글 + 2줄)")
    T.Equal(recs[1][1], "seq")
    T.Equal(recs[2][2], "결재 요청", "한글이 깨집니다")
    T.Equal(recs[3][3], "0")
}
T.Case("시트를 레코드로 읽는다", "XL-01", CaseReadsAGridAsRecords)

; ★★ 범위는 **언제나 A1 에서** 시작한다.
;
;    UsedRange 의 왼쪽 위에서 시작하면, 누가 1행을 지웠을 때 자료 첫 줄을 머리글로
;    읽는다. 아래 시트는 1행이 비어 있다 - 그러면 머리글이 빈 채로 올라가서 위
;    계층이 막아야 하고, **2행을 머리글로 삼아서는 안 된다.**
CaseAlwaysStartsAtA1() {
    ; 1행이 비어 있고 2행부터 자료가 있는 통합문서. 누가 머리글 행을 지운 모습이다.
    sheets := [FakeSheet("menus", [
        ["", "", ""],
        ["seq", "level1", "enabled"],
        ["1", "a", "1"]])]
    m := MakeBridge(sheets)
    recs := m.Bridge.ReadSheets(TouchBook(), ["menus"])["menus"]

    ; ★★ 2행을 머리글로 올려서는 **안 된다.** 그러면 "seq" 라는 이름의 자료 줄이
    ;    사라지고, 그 아래 모든 줄의 뜻이 한 줄씩 밀린다.
    first := (recs.Length > 0 && recs[1] is Array && recs[1].Length > 0) ? recs[1][1] : ""
    T.False(first = "seq"
        , "★★ 1행을 건너뛰고 2행을 머리글로 읽었습니다."
        . " 머리글 행이 지워진 통합문서에서 자료 첫 줄이 머리글이 됩니다")

    ; 머리글 이름이 하나도 없으므로 위 계층이 막는다. 그것이 맞는 결과다.
    got := CsvStoreLikeRefusal(recs)
    T.Contains(got, "열 이름이 없습니다"
        , "머리글이 빈 시트를 통과시켰습니다. 위 계층이 막을 수 있어야 합니다")
}
T.Case("★★ 언제나 A1 에서 읽는다", "XL-01", CaseAlwaysStartsAtA1)

; 위 계층(CsvStore.TableFromRecords)이 이 레코드를 어떻게 거절하는지 흉내만 낸다.
; ★ CsvStore 를 여기서 #Include 하지 않는다 - 이 파일은 경계 하나만 본다.
CsvStoreLikeRefusal(records) {
    if !(records is Array) || records.Length = 0
        return "열 이름이 없습니다"
    head := records[1]
    if !(head is Array)
        return "열 이름이 없습니다"
    for raw in head {
        if (Trim(String(raw)) != "")
            return ""
    }
    return "헤더 행에 열 이름이 없습니다."
}

; 값이 비어 있는 열이 중간에 있어도 뒤가 잘리지 않는다.
; ★ 마지막 행을 한 열만 보고 정하면, 그 열이 빈 줄에서 끊긴다.
CaseLastRowLooksAtEveryColumn() {
    sheets := [FakeSheet("emailGroup", [
        ["group_id", "email", "note"],
        ["G1", "a@corp.example", ""],
        ["", "", "메모만 있는 줄"],
        ["G2", "b@corp.example", ""]])]
    m := MakeBridge(sheets)
    recs := m.Bridge.ReadSheets(TouchBook(), ["emailGroup"])["emailGroup"]
    T.Equal(recs.Length, 4, "★ 한 열만 보고 끝을 정해서 뒤가 잘렸습니다")
    T.Equal(recs[4][1], "G2")
}
T.Case("마지막 행을 모든 열에서 찾는다", "XL-01", CaseLastRowLooksAtEveryColumn)

; ==============================================================================
; ★★ 숨은 줄 · 숨은 열도 읽는다
;
;    End(xlUp) 로 끝을 찾던 때, 자동 필터로 아래 줄을 숨긴 채 저장한 통합문서를
;    [읽어오기] 하면 숨은 줄이 **지워진 것**으로 잡혔다 (실제 엑셀 16 에서 재현:
;    6–10행을 숨기면 End(xlUp) = 5). 숨긴 열도 같았다 (머리글 끝 = 숨긴 열 앞).
; ==============================================================================

FilteredGrid() {
    grid := [["seq", "level1"]]
    loop 9
        grid.Push([String(A_Index <= 4 ? 1 : 2), "row" . (A_Index + 1)])
    return grid
}

CaseRowsHiddenByFilterAreRead() {
    sheet := FakeSheet("menus", FilteredGrid())
    loop 5
        sheet.HiddenRows[A_Index + 5] := true          ; 6–10행
    ; 가짜가 진짜의 결함을 그대로 흉내 내는지 먼저 본다 - 아니면 이 시험은 아무것도 못 막는다
    T.Equal(sheet.Cells.Item(1048576, 1).End(XlUpForFake).Row, 5
        , "가짜의 End(xlUp) 가 숨은 줄을 건너뛰지 않습니다 - 시험의 전제가 틀렸습니다")

    m := MakeBridge([sheet])
    recs := m.Bridge.ReadSheets(TouchBook(), ["menus"])["menus"]
    T.Equal(recs.Length, 10
        , "★★ 필터로 숨은 줄을 빼고 읽었습니다. [읽어오기] 가 그 줄들을 지운 것으로 잡습니다")
    T.Equal(recs[10][2], "row10")
}
T.Case("★★ 필터로 숨은 아래 줄도 읽는다", "XL-01", CaseRowsHiddenByFilterAreRead)

CaseHiddenHeaderColumnIsRead() {
    sheet := FakeSheet("menus", [
        ["seq", "level1", "level2"],
        ["1", "a", "숨긴 열의 값"]])
    sheet.HiddenCols[3] := true
    m := MakeBridge([sheet])
    recs := m.Bridge.ReadSheets(TouchBook(), ["menus"])["menus"]
    T.Equal(recs[1].Length, 3, "★★ 숨긴 열을 머리글 끝 밖으로 뺐습니다")
    T.Equal(recs[2][3], "숨긴 열의 값")
}
T.Case("★★ 숨긴 열도 읽는다", "XL-01", CaseHiddenHeaderColumnIsRead)

; 제목 없는 열의 값이 숨은 줄에만 있어도 거절한다
CaseUnnamedValueInHiddenRowIsRefused() {
    sheet := FakeSheet("menus", [
        ["seq", "level1"],
        ["1", "a"],
        ["1", "b", "숨은 줄에 있는 값"]])
    sheet.HiddenRows[3] := true
    m := MakeBridge([sheet])
    msg := ""
    try m.Bridge.ReadSheets(TouchBook(), ["menus"])
    catch as err
        msg := err.Message
    T.Contains(msg, "제목 없이 값만", "★ 숨은 줄의 제목 없는 값을 못 봤습니다")
    T.Contains(msg, "C열")
}
T.Case("★ 숨은 줄의 제목 없는 값도 거절한다", "XL-08", CaseUnnamedValueInHiddenRowIsRefused)

; 제목 없는 값이 상한(MaxCols) 밖에 있어도 본다 - 전에는 MaxCols 에서 멈췄다
CaseUnnamedValueBeyondMaxColsIsRefused() {
    sheets := [FakeSheet("menus", [
        ["seq", "level1"],
        ["1", "a", "", "", "멀리 있는 값"]])]
    m := MakeBridge(sheets)
    saved := ExcelBridge.MaxCols
    ExcelBridge.MaxCols := 3
    msg := ""
    try m.Bridge.ReadSheets(TouchBook(), ["menus"])
    catch as err
        msg := err.Message
    ExcelBridge.MaxCols := saved
    T.Contains(msg, "E열", "★ 상한 밖의 제목 없는 값을 못 봤습니다")
}
T.Case("★ 상한 밖의 제목 없는 값도 거절한다", "XL-08", CaseUnnamedValueBeyondMaxColsIsRefused)

; 셀 수를 못 세면 0 으로 치지 않고 거절한다 - 0 으로 치면 뒤가 조용히 잘린다
CaseCountFailureIsRefused() {
    sheet := FakeSheet("menus", [["seq", "level1"], ["1", "a"]])
    sheet.CountAError := "가짜 실패"
    m := MakeBridge([sheet])
    msg := ""
    try m.Bridge.ReadSheets(TouchBook(), ["menus"])
    catch as err
        msg := err.Message
    T.Contains(msg, "범위를 잡지 못했습니다", "★ 못 센 것을 빈 것으로 쳤습니다")
    T.Contains(msg, "가짜 실패", "원래 오류를 전하지 않습니다")
}
T.Case("★ 못 세면 거절한다", "XL-01", CaseCountFailureIsRefused)

; 시트 끝(1,048,576행 · 16,384열)까지 보더라도 묻는 횟수는 이분 찾기만큼이다
CaseCountCallsStayLogarithmic() {
    sheet := FakeSheet("menus", FilteredGrid())
    m := MakeBridge([sheet])
    m.Bridge.ReadSheets(TouchBook(), ["menus"])
    T.True(sheet.CountACalls.Length <= 60
        , "COUNTA 를 " . sheet.CountACalls.Length . " 번 불렀습니다 - 칸마다 묻고 있습니다")
}
T.Case("COUNTA 는 이분 찾기만큼만 부른다", "XL-01", CaseCountCallsStayLogarithmic)

; ★★ 머리글 끝은 **글자가 있는** 칸이다 (CsvStore 와 같은 기준).
;    숨긴 C1 에 공백 한 칸만 있고 C5 에 메모가 있으면, COUNTA 끝(C)을 머리글로 쳐서 C 열 검사를
;    건너뛰고, CsvStore 는 C 를 머리글로 안 쳐서 5행이 빈 줄로 버려졌다 - 경고 없이.
CaseBlankHeaderCellDoesNotHideStrayValue() {
    sheet := FakeSheet("menus", [
        ["seq", "level1", " "],
        ["1", "a", ""],
        ["", "", ""],
        ["", "", ""],
        ["", "", "메모"]])
    sheet.HiddenCols[3] := true
    m := MakeBridge([sheet])
    msg := ""
    try m.Bridge.ReadSheets(TouchBook(), ["menus"])
    catch as err
        msg := err.Message
    T.Contains(msg, "C열", "★★ 공백 머리글 아래의 값을 머리글 열로 읽어 조용히 버립니다")
}
T.Case("★★ 공백뿐인 머리글 칸 아래의 값도 거절한다", "XL-08", CaseBlankHeaderCellDoesNotHideStrayValue)

CaseBlankHeaderCellAloneIsIgnored() {
    sheet := FakeSheet("menus", [
        ["seq", "level1", "  "],
        ["1", "a", ""]])
    m := MakeBridge([sheet])
    recs := m.Bridge.ReadSheets(TouchBook(), ["menus"])["menus"]
    T.Equal(recs[1].Length, 2, "공백뿐인 머리글 칸을 열로 읽었습니다")
}
T.Case("공백뿐인 머리글 칸만 있으면 그 열은 읽지 않는다", "XL-08", CaseBlankHeaderCellAloneIsIgnored)

; 한 칸짜리 시트 - 진짜 엑셀은 이때 값 덩어리가 아니라 값 하나를 준다
CaseSingleCellSheet() {
    m := MakeBridge([FakeSheet("menus", [["seq"]])])
    recs := m.Bridge.ReadSheets(TouchBook(), ["menus"])["menus"]
    T.Equal(recs.Length, 1)
    T.Equal(recs[1].Length, 1)
    T.Equal(recs[1][1], "seq")
}
T.Case("한 칸짜리 시트를 읽는다", "XL-01", CaseSingleCellSheet)

CaseEmptySheetGivesEmptyHeader() {
    m := MakeBridge([FakeSheet("menus", [])])
    recs := m.Bridge.ReadSheets(TouchBook(), ["menus"])["menus"]
    T.Contains(CsvStoreLikeRefusal(recs), "열 이름이 없습니다", "빈 시트를 위 계층이 막을 모양으로 주지 않습니다")
}
T.Case("빈 시트는 머리글 없는 것으로 준다", "XL-01", CaseEmptySheetGivesEmptyHeader)

; 시트의 **물리적 끝** 칸의 값도 본다 (이분 찾기의 끝 경계)
CasePhysicalLastRowIsSeen() {
    sheet := FakeSheet("menus", [["seq"], ["1"]])
    sheet.Extra["1048576,1"] := "끝"
    m := MakeBridge([sheet])
    msg := ""
    try m.Bridge.ReadSheets(TouchBook(), ["menus"])
    catch as err
        msg := err.Message
    T.Contains(msg, "1048576", "★ 시트 마지막 줄의 값을 못 봤습니다")
}
T.Case("★ 시트 마지막 줄의 값도 본다", "XL-07", CasePhysicalLastRowIsSeen)

CasePhysicalLastColumnIsSeen() {
    sheet := FakeSheet("menus", [["seq"], ["1"]])
    sheet.Extra["1,16384"] := "끝 머리글"
    m := MakeBridge([sheet])
    msg := ""
    try m.Bridge.ReadSheets(TouchBook(), ["menus"])
    catch as err
        msg := err.Message
    T.Contains(msg, "16384열까지", "★ 시트 마지막 열의 머리글을 못 봤습니다")
}
T.Case("★ 시트 마지막 열의 머리글도 본다", "XL-07", CasePhysicalLastColumnIsSeen)

CasePhysicalLastCellStrayIsSeen() {
    sheet := FakeSheet("menus", [["seq"], ["1"]])
    sheet.Extra["1048576,16384"] := "구석"
    m := MakeBridge([sheet])
    msg := ""
    try m.Bridge.ReadSheets(TouchBook(), ["menus"])
    catch as err
        msg := err.Message
    T.Contains(msg, "XFD열", "★ 시트 맨 구석의 제목 없는 값을 못 봤습니다")
}
T.Case("★ 시트 맨 구석의 제목 없는 값도 본다", "XL-08", CasePhysicalLastCellStrayIsSeen)

; 상한 경계: 정확히 상한이면 읽고, 하나 넘으면 거절
CaseRowLimitBoundary() {
    saved := ExcelBridge.MaxRows
    ExcelBridge.MaxRows := 3
    ok := MakeBridge([FakeSheet("menus", [["a"], ["1"], ["2"]])])
    recs := ok.Bridge.ReadSheets(TouchBook(), ["menus"])["menus"]
    over := MakeBridge([FakeSheet("menus", [["a"], ["1"], ["2"], ["3"]])])
    msg := ""
    try over.Bridge.ReadSheets(TouchBook(), ["menus"])
    catch as err
        msg := err.Message
    ExcelBridge.MaxRows := saved
    T.Equal(recs.Length, 3, "정확히 상한인 시트를 거절했습니다")
    T.Contains(msg, "4행", "상한을 하나 넘은 시트를 받았습니다")
}
T.Case("행 상한 경계", "XL-07", CaseRowLimitBoundary)

CaseColumnLimitBoundary() {
    saved := ExcelBridge.MaxCols
    ExcelBridge.MaxCols := 3
    ok := MakeBridge([FakeSheet("menus", [["a", "b", "c"], ["1", "2", "3"]])])
    recs := ok.Bridge.ReadSheets(TouchBook(), ["menus"])["menus"]
    over := MakeBridge([FakeSheet("menus", [["a", "b", "c", "d"], ["1", "2", "3", "4"]])])
    msg := ""
    try over.Bridge.ReadSheets(TouchBook(), ["menus"])
    catch as err
        msg := err.Message
    ExcelBridge.MaxCols := saved
    T.Equal(recs[1].Length, 3, "정확히 상한인 머리글을 거절했습니다")
    T.Contains(msg, "4열까지", "상한을 하나 넘은 머리글을 받았습니다")
}
T.Case("열 상한 경계", "XL-07", CaseColumnLimitBoundary)

; ★★ 칸을 못 읽으면 빈 칸으로 치지 않고 거절한다 (주소 칸이 조용히 비면 그 주소가 지워진다)
;    머리글은 멀쩡하고 **본문의 주소 칸 하나만** 못 읽게 한다 - 그래야 본문 읽기의 결함을 본다.
CaseUnreadableValuesAreRefused() {
    sheet := FakeSheet("emailGroup", [["group_id", "email"], ["G1", "a@corp.example"]])
    sheet.BrokenCell := "2,2"
    m := MakeBridge([sheet])
    msg := ""
    try m.Bridge.ReadSheets(TouchBook(), ["emailGroup"])
    catch as err
        msg := err.Message
    T.Contains(msg, "읽지 못했습니다", "★★ 못 읽은 칸을 빈 칸으로 넘겼습니다")
}
T.Case("★★ 칸을 못 읽으면 거절한다", "XL-01", CaseUnreadableValuesAreRefused)

; ★★ 수식이 있는지 묻기가 실패하면 "수식 없음" 으로 치지 않고 거절한다
CaseFormulaQueryFailureIsRefused() {
    sheet := FakeSheet("emailGroup", [["group_id", "email"], ["G1", "a@corp.example"]])
    sheet.HasFormulaError := "가짜 실패"
    m := MakeBridge([sheet])
    msg := ""
    try m.Bridge.ReadSheets(TouchBook(), ["emailGroup"])
    catch as err
        msg := err.Message
    T.Contains(msg, "읽지 못했습니다", "★★ 수식 묻기 실패를 삼키고 읽었습니다")
    T.Contains(msg, "가짜 실패")
}
T.Case("★★ 수식 묻기가 실패하면 거절한다", "XL-09", CaseFormulaQueryFailureIsRefused)

; ★★ 머리글 묻기는 되고 본문 범위 묻기만 실패해도 거절한다 (솔 3라운드: 위 시험은 첫 묻기에서 끝났다)
CaseBodyFormulaQueryFailureIsRefused() {
    sheet := FakeSheet("emailGroup", [["group_id", "email"], ["G1", "a@corp.example"]])
    sheet.HasFormulaErrorBody := "본문 묻기 실패"
    m := MakeBridge([sheet])
    msg := ""
    try m.Bridge.ReadSheets(TouchBook(), ["emailGroup"])
    catch as err
        msg := err.Message
    T.Contains(msg, "읽지 못했습니다", "★★ 본문 수식 묻기 실패를 삼키고 읽었습니다")
    T.Contains(msg, "본문 묻기 실패")
}
T.Case("★★ 본문 범위의 수식 묻기만 실패해도 거절한다", "XL-09", CaseBodyFormulaQueryFailureIsRefused)

; ★ 머리글 끝 바로 오른쪽의 `=""` - COUNTA 는 세고 글자는 없다. 잘라 낸 뒤 검사하면 놓친다.
CaseEmptyFormulaRightOfHeaderIsRefused() {
    sheet := FakeSheet("menus", [["seq", "level1"], ["1", "a"]])
    sheet.FormulaCells["1,3"] := true
    m := MakeBridge([sheet])
    msg := ""
    try m.Bridge.ReadSheets(TouchBook(), ["menus"])
    catch as err
        msg := err.Message
    T.Contains(msg, "수식이 있습니다", "★ 머리글 오른쪽의 빈 수식을 놓쳤습니다")
}
T.Case("★ 머리글 오른쪽의 빈 수식도 거절한다", "XL-09", CaseEmptyFormulaRightOfHeaderIsRefused)

CaseFormulaInBodyCellIsRefused() {
    sheet := FakeSheet("emailGroup", [["group_id", "email"], ["G1", "a@corp.example"]])
    sheet.FormulaCells["2,2"] := true
    m := MakeBridge([sheet])
    msg := ""
    try m.Bridge.ReadSheets(TouchBook(), ["emailGroup"])
    catch as err
        msg := err.Message
    T.Contains(msg, "수식이 있습니다", "★★ 본문 칸의 수식을 놓쳤습니다")
}
T.Case("★★ 본문 칸 하나의 수식도 거절한다", "XL-09", CaseFormulaInBodyCellIsRefused)

; ==============================================================================
; ★★ 잘라 읽지 않는다 - 찾기를 상한에서 시작하면 안 된다
;
;    처음에 `Cells(1, MaxCols).End(xlToLeft)` 로 머리글 끝을 찾았다. End 는 거기서
;    **왼쪽으로** 미끄러지므로, 상한 밖(예: 300열)에 있는 머리글이 **아예 보이지
;    않았다.** 그리고 Min() 으로 깎아서 조용히 상한까지만 돌려줬다.
;
;    그러면 그 열이 없는 채로 후보가 만들어지고, 발행은 그 **잘린 것을 충실히
;    기록한다.** 스냅샷도 복구도 막지 못한다 - 읽는 순간 이미 사라진 것이니까.
;    검토가 잡아낸 자리다.
;
;    아래 두 검사가 그 길을 막는다. 상한을 잠시 낮춰 같은 상황을 만든다.
; ==============================================================================

CaseDoesNotSilentlyTruncateColumns() {
    ; 머리글이 5열까지 있는데 상한이 3이면 - 조용히 3열로 깎으면 안 된다
    sheets := [FakeSheet("menus", [
        ["a", "b", "c", "d", "e"],
        ["1", "2", "3", "4", "5"]])]
    m := MakeBridge(sheets)
    saved := ExcelBridge.MaxCols
    ExcelBridge.MaxCols := 3
    msg := ""
    try m.Bridge.ReadSheets(TouchBook(), ["menus"])
    catch as err
        msg := err.Message
    ExcelBridge.MaxCols := saved

    T.Contains(msg, "5열까지 있습니다"
        , "★★ 상한 밖의 머리글을 보지 못했거나, 조용히 깎았습니다."
        . " 그러면 그 열 없이 후보가 만들어지고 발행이 그 잘린 것을 기록합니다")
    T.Contains(msg, "오른쪽 끝", "무엇을 보라는지 말하지 않습니다")
}
T.Case("★★ 열을 조용히 잘라 읽지 않는다", "XL-07", CaseDoesNotSilentlyTruncateColumns)

CaseDoesNotSilentlyTruncateRows() {
    sheets := [FakeSheet("menus", [
        ["a"], ["1"], ["2"], ["3"], ["4"]])]
    m := MakeBridge(sheets)
    saved := ExcelBridge.MaxRows
    ExcelBridge.MaxRows := 3
    msg := ""
    try m.Bridge.ReadSheets(TouchBook(), ["menus"])
    catch as err
        msg := err.Message
    ExcelBridge.MaxRows := saved

    T.Contains(msg, "너무 많습니다"
        , "★★ 상한 밖의 행을 보지 못했거나, 조용히 깎았습니다")
    T.Contains(msg, "5행", "몇 행인지 말하지 않습니다 - 실제 끝을 못 본 것입니다")
}
T.Case("★★ 행을 조용히 잘라 읽지 않는다", "XL-07", CaseDoesNotSilentlyTruncateRows)

; 상한 안이면 멀쩡히 읽는다 (위 둘이 과하게 막지 않는지)
CaseWithinLimitsReadsFine() {
    sheets := [FakeSheet("menus", [
        ["a", "b", "c"], ["1", "2", "3"]])]
    m := MakeBridge(sheets)
    recs := m.Bridge.ReadSheets(TouchBook(), ["menus"])["menus"]
    T.Equal(recs[1].Length, 3)
    T.Equal(recs[2][3], "3")
}
T.Case("상한 안이면 그대로 읽는다", "XL-07", CaseWithinLimitsReadsFine)

; ==============================================================================
; ★★ 제목 없는 열의 자료는 **조용히 사라지면 안 된다**
;
;    범위의 너비를 머리글 행에서 정하므로, 마지막 열의 **제목만 지우고 값을 남기면**
;    그 열이 통째로 읽는 범위 밖이 된다. 넘치는 칸 경고도 안 뜬다 - 애초에 읽지를
;    않았으니까. 검토에서 짚은 자리다.
; ==============================================================================

CaseUnnamedDataColumnIsRefused() {
    sheets := [FakeSheet("menus", [
        ["seq", "level1", ""],          ; 3열의 제목만 지웠다
        ["1", "a", "지워지면 안 되는 값"]])]
    m := MakeBridge(sheets)
    msg := ""
    try m.Bridge.ReadSheets(TouchBook(), ["menus"])
    catch as err
        msg := err.Message

    T.Contains(msg, "제목 없이 값만"
        , "★★ 제목 없는 열의 값을 조용히 버렸습니다")
    T.Contains(msg, "C열", "어느 열인지 말하지 않습니다")
    T.Contains(msg, "조용히 사라집니다", "왜 막는지 말하지 않습니다")
}
T.Case("★★ 제목 없는 열에 값이 있으면 거절한다", "XL-08", CaseUnnamedDataColumnIsRefused)

; 제목도 값도 없는 뒤쪽 빈 열은 막지 않는다 (엑셀이 줄 끝에 빈 칸을 흔히 남긴다)
CaseTrailingEmptyColumnIsFine() {
    sheets := [FakeSheet("menus", [
        ["seq", "level1", ""],
        ["1", "a", ""]])]
    m := MakeBridge(sheets)
    recs := m.Bridge.ReadSheets(TouchBook(), ["menus"])["menus"]
    T.Equal(recs[1].Length, 2, "뒤쪽 빈 열 때문에 막거나 넓게 읽었습니다")
}
T.Case("뒤쪽 빈 열은 막지 않는다", "XL-08", CaseTrailingEmptyColumnIsFine)

; ==============================================================================
; ★★ 수식은 받지 않는다
;
;    `Value2` 는 **계산 결과**를 준다. 수식을 그대로 받으면 그 결과가 설정으로
;    굳고, 통합문서를 다시 열었을 때 값이 달라져 있을 수도 있다.
; ==============================================================================

CaseFormulasAreRefused() {
    sheet := FakeSheet("menus", [["seq", "level1"], ["1", "a"]])
    sheet.HasFormula := true
    m := MakeBridge([sheet])
    msg := ""
    try m.Bridge.ReadSheets(TouchBook(), ["menus"])
    catch as err
        msg := err.Message

    T.Contains(msg, "수식이 있습니다", "★★ 수식의 계산 결과를 설정으로 받았습니다")
    T.Contains(msg, "값 붙여넣기", "어떻게 고치는지 말하지 않습니다")
}
T.Case("★★ 수식이 있으면 거절한다", "XL-09", CaseFormulasAreRefused)

CaseNumbersComeBackAsPlainText() {
    ; .Value2 는 숫자를 실수로 준다. seq 가 "1.0" 이 되면 안 된다.
    sheets := [FakeSheet("menuLevel", [
        ["seq", "level_name", "enabled", "note"],
        [1.0, "MenuGroup1", 1.0, 12345678901.0]])]
    m := MakeBridge(sheets)
    recs := m.Bridge.ReadSheets(TouchBook(), ["menuLevel"])["menuLevel"]
    T.Equal(recs[2][1], "1", "숫자가 '1.0' 으로 들어옵니다")
    T.Equal(recs[2][3], "1", "")
    T.Equal(recs[2][4], "12345678901")
}
T.Case("정수로 온 숫자를 그대로 글자로 만든다", "XL-02", CaseNumbersComeBackAsPlainText)

CaseErrorValueNamesCell() {
    bad := ComValue(10, -2146826246)    ; #N/A가 수식 없이 값으로 들어온 경우
    for fixture in [{ Grid: [[bad]], Cell: "A1" }, { Grid: [["seq", "note"], ["1", bad]], Cell: "B2" }] {
        reader := MakeBridge([FakeSheet("menuLevel", fixture.Grid)])
        msg := ""
        try reader.Bridge.ReadSheets(TouchBook(), ["menuLevel"])
        catch as err
            msg := err.Message
        T.Contains(msg, "menuLevel")
        T.Contains(msg, fixture.Cell)
        T.Contains(msg, "오류 값")
    }
}
T.Case("Excel 오류 값은 머리글과 자료 모두 시트·셀 위치를 알려 준다", "XL-02", CaseErrorValueNamesCell)

CaseTrimsCells() {
    sheets := [FakeSheet("bodies", [
        ["body_id", "body_name"],
        ["  BODY1  ", "`t이름`r`n"]])]
    m := MakeBridge(sheets)
    recs := m.Bridge.ReadSheets(TouchBook(), ["bodies"])["bodies"]
    T.Equal(recs[2][1], "BODY1")
    T.Equal(recs[2][2], "이름")
}
T.Case("칸의 앞뒤 공백을 다듬는다", "XL-02", CaseTrimsCells)

CaseMissingSheetIsLeftOut() {
    ; ★ 여기서 판단하지 않는다. 결과에서 빠지고, 무엇이 빠졌는지는 위 계층이 본다.
    sheets := [FakeSheet("menus", [["seq"], ["1"]])]
    m := MakeBridge(sheets)
    got := m.Bridge.ReadSheets(TouchBook(), ["menus", "bodies"])
    T.True(got.Has("menus"))
    T.False(got.Has("bodies"), "없는 시트를 만들어 냈습니다")
}
T.Case("없는 시트는 결과에서 빠진다", "XL-01", CaseMissingSheetIsLeftOut)

CaseSheetNamesAreListed() {
    sheets := [FakeSheet("읽어보기", [["설명"]]), FakeSheet("menus", [["seq"]])]
    m := MakeBridge(sheets)
    names := m.Bridge.SheetNames(TouchBook())
    T.Equal(names.Length, 2)
    T.Equal(names[2], "menus")
}
T.Case("통합문서의 시트 이름을 센다", "XL-01", CaseSheetNamesAreListed)

; ==============================================================================
; 2. 어떻게 여는가 - 매크로를 끄고, 링크를 안 가져오고, 읽기 전용으로
; ==============================================================================

CaseOpensSafely() {
    sheets := [FakeSheet("menus", [["seq"], ["1"]])]
    m := MakeBridge(sheets)
    m.Bridge.ReadSheets(TouchBook(), ["menus"])

    T.True(LogHas(m.Log, "set:AutomationSecurity=3")
        , "★ 매크로를 끄지 않고 엽니다. 통합문서는 남이 보낸 파일일 수 있습니다")
    T.True(LogHas(m.Log, "set:Visible=0"), "엑셀 창이 보이게 엽니다")
    T.True(LogHas(m.Log, "set:DisplayAlerts=0"), "물어보는 창이 뜰 수 있습니다")
    T.True(LogHas(m.Log, "set:EnableEvents=0"), "통합문서의 이벤트가 돕니다")
    T.True(LogHas(m.Log, "|links=0"), "★ 바깥 자료를 가져오며 엽니다")
    T.True(LogHas(m.Log, "|ro=1"), "★ 읽기 전용으로 열지 않습니다")
    T.True(LogHas(m.Log, "|hasPasswordArg=1"), "Excel이 보이지 않는 암호 입력 창을 띄웁니다")
    T.True(LogHas(m.Log, "|ignoreReadOnlyRecommended=1"))
}
T.Case("★ 매크로를 끄고 읽기 전용으로 연다", "XL-03", CaseOpensSafely)

; ==============================================================================
; 3. 뒷정리 - 모든 끝나는 길에서
; ==============================================================================

CaseClosesAndQuitsOnSuccess() {
    sheets := [FakeSheet("menus", [["seq"], ["1"]])]
    m := MakeBridge(sheets)
    m.Bridge.ReadSheets(TouchBook(), ["menus"])
    T.True(LogHas(m.Log, "close:nosave"), "통합문서를 닫지 않습니다")
    T.True(LogHas(m.Log, "quit"), "★ 엑셀을 끝내지 않습니다. 좀비 프로세스가 남습니다")
}
T.Case("성공하면 닫고 끝낸다", "XL-04", CaseClosesAndQuitsOnSuccess)

; ★★ 여는 데 실패해도 엑셀을 끝내야 한다. 이게 좀비가 남던 길이다.
CaseQuitsEvenWhenOpenFails() {
    m := MakeBridge([], "암호가 걸려 있습니다")
    threw := false
    try m.Bridge.ReadSheets(TouchBook(), ["menus"])
    catch
        threw := true

    T.True(threw, "열지 못했는데 조용히 넘어갔습니다")
    T.True(LogHas(m.Log, "quit")
        , "★★ 여는 데 실패하면 엑셀이 그대로 남습니다. 좀비 EXCEL.EXE 가 쌓입니다")
}
T.Case("★★ 열기에 실패해도 엑셀을 끝낸다", "XL-04", CaseQuitsEvenWhenOpenFails)

CaseQuitsWhenASheetBlowsUp() {
    ; 자료가 상한을 넘으면 던진다. 그때도 끝내야 한다.
    grid := [["seq"]]
    m := MakeBridge([FakeSheet("menus", grid)])
    ; 상한을 잠시 낮춰 터뜨린다
    saved := ExcelBridge.MaxRows
    ExcelBridge.MaxRows := 0
    threw := false
    try m.Bridge.ReadSheets(TouchBook(), ["menus"])
    catch
        threw := true
    ExcelBridge.MaxRows := saved

    T.True(threw, "상한을 넘겼는데 통과했습니다")
    T.True(LogHas(m.Log, "quit"), "★ 읽다 터지면 엑셀이 남습니다")
    T.True(LogHas(m.Log, "close:nosave"), "읽다 터지면 통합문서가 열린 채 남습니다")
}
T.Case("★ 읽다 터져도 닫고 끝낸다", "XL-04", CaseQuitsWhenASheetBlowsUp)

; ==============================================================================
; 4. 실패를 어떻게 말하는가
; ==============================================================================

CaseMissingFileSaysSo() {
    m := MakeBridge([])
    T.Throws(() => m.Bridge.ReadSheets(T.TempDir() . "\nope.xlsx", ["menus"])
        , "통합문서가 없습니다", "없는 파일을 조용히 통과시켰습니다")
}
T.Case("없는 통합문서를 말한다", "XL-05", CaseMissingFileSaysSo)

; ★ "엑셀이 안 깔렸습니다" 로 단정하지 않는다. 등록이 깨졌거나 정책이 막는 경우도
;   같은 실패로 온다. 사실만 말하고 원래 오류를 붙인다.
; 엑셀을 못 띄우는 상황. (throw 는 식 안에 쓸 수 없어 함수로 둔다)
FactoryThatFails() {
    throw Error("Class not registered")
}

CaseCannotStartExcelDoesNotGuessWhy() {
    bridge := ExcelBridge({ Factory: FactoryThatFails })
    msg := ""
    try bridge.ReadSheets(TouchBook(), ["menus"])
    catch as err
        msg := err.Message

    T.Contains(msg, "엑셀을 시작할 수 없습니다")
    T.Contains(msg, "Class not registered", "원래 오류를 버렸습니다")
    T.Contains(msg, "정책", "회사 정책이 막는 경우를 말하지 않습니다")
    T.False(InStr(msg, "설치되어 있지 않습니다") > 0
        , "★ 원인을 단정합니다. 등록 깨짐·정책 차단도 같은 실패로 옵니다")
}
T.Case("★ 엑셀을 못 띄운 이유를 단정하지 않는다", "XL-05", CaseCannotStartExcelDoesNotGuessWhy)

CaseOpenFailureKeepsTheOriginalError() {
    m := MakeBridge([], "The password you supplied is not correct")
    msg := ""
    try m.Bridge.ReadSheets(TouchBook(), ["menus"])
    catch as err
        msg := err.Message
    T.Contains(msg, "열지 못했습니다")
    T.Contains(msg, "password", "원래 오류를 버렸습니다 - 암호인지 손상인지 알 수 없게 됩니다")
    T.Contains(msg, "보호된 보기", "흔한 원인을 짚어 주지 않습니다")
}
T.Case("여는 데 실패하면 원래 오류를 남긴다", "XL-05", CaseOpenFailureKeepsTheOriginalError)

; ==============================================================================
; 5. 잠금 판정 - 여기는 **진짜 파일**로 본다 (엑셀이 필요 없다)
;
; ★★ 측정으로 알아낸 것: `FileOpen(path, "r")` 은 엑셀이 열고 있어도 **성공한다.**
;    그래서 읽기가 된다는 것은 닫혀 있다는 증거가 못 된다. 쓰기 공유를 거부하는
;    `"r-w"` 로 열어 봐야 한다.
; ==============================================================================

CaseInUseIsFalseForAFreeFile() {
    p := TouchBook("free.xlsx")
    T.False(ExcelBridge.InUse(p), "아무도 안 열고 있는 파일을 열려 있다고 합니다")
}
T.Case("자유로운 파일은 열려 있지 않다", "XL-06", CaseInUseIsFalseForAFreeFile)

CaseInUseIsFalseForAMissingFile() {
    T.False(ExcelBridge.InUse(T.TempDir() . "\nope.xlsx"), "없는 파일을 열려 있다고 합니다")
}
T.Case("없는 파일은 열려 있지 않다", "XL-06", CaseInUseIsFalseForAMissingFile)

; ★★ 다른 프로그램이 쓰기로 붙잡고 있으면 열려 있다고 해야 한다.
;    엑셀을 띄우지 않고, 같은 종류의 잠금을 직접 만들어 확인한다.
CaseInUseSeesAWriteLock() {
    p := TouchBook("held.xlsx")
    holder := FileOpen(p, "rw-rwd")        ; 남이 쓰기로 붙잡은 상태를 흉내 낸다
    T.True(IsObject(holder), "시험 전제를 만들지 못했습니다 (잠금 파일을 못 열었습니다)")
    try {
        T.True(ExcelBridge.InUse(p)
            , "★★ 남이 붙잡고 있는 파일을 자유롭다고 합니다."
            . " 그대로 읽으면 저장 안 된 수정이 빠진 내용을 읽습니다")
    } finally {
        holder.Close()
    }
    T.False(ExcelBridge.InUse(p), "놓은 뒤에도 열려 있다고 합니다")
}
T.Case("★★ 남이 붙잡은 파일을 알아본다", "XL-06", CaseInUseSeesAWriteLock)

CaseReadRefusesAnOpenWorkbookAndSaysWhatToDo() {
    p := TouchBook("open.xlsx")
    holder := FileOpen(p, "rw-rwd")
    try {
        m := MakeBridge([FakeSheet("menus", [["seq"], ["1"]])])
        msg := ""
        try m.Bridge.ReadSheets(p, ["menus"])
        catch as err
            msg := err.Message

        T.Contains(msg, "엑셀에서 열려 있습니다")
        T.Contains(msg, "저장하고 닫은 뒤", "무엇을 해야 하는지 말하지 않습니다")
        T.Contains(msg, "저장하지 않은 수정", "왜 닫아야 하는지 말하지 않습니다")
        ; 엑셀을 띄우지도 않아야 한다 - 띄울 이유가 없다
        T.Equal(m.Log.Length, 0, "★ 읽을 수 없는 상태인데 엑셀을 띄웠습니다")
    } finally {
        holder.Close()
    }
}
T.Case("★ 열려 있으면 엑셀을 띄우지도 않고 거절한다", "XL-06"
    , CaseReadRefusesAnOpenWorkbookAndSaysWhatToDo)

CaseLockFileNameIsBesideTheWorkbook() {
    T.Equal(ExcelBridge.LockFileFor("C:\설정\settings.xlsx"), "C:\설정\~$settings.xlsx")
    T.Equal(ExcelBridge.LockFileFor(""), "")
}
T.Case("잠금 표시 파일 이름을 안다", "XL-06", CaseLockFileNameIsBesideTheWorkbook)

ExitApp T.Summary()
