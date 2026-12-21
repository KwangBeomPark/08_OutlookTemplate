#Requires AutoHotkey v2.0

; ==============================================================================
; test_excelcreate.ahk - ExcelBridge.CreateWorkbook 검증
;
; 읽는 쪽은 test_excelbridge.ahk 가 본다. 이 파일은 **만드는 쪽**만 본다.
;
; ★★ 가장 중요한 검사 둘
;
;    1. **서식을 값보다 먼저 박는가.** 순서가 거꾸로면 엑셀이 글자를 먼저 해석해
;       `note` 의 `1-2` 를 날짜로 바꾸고 선행 0 을 버린다. 그렇게 망가진 값은
;       되살릴 수 없으므로, 순서가 곧 자료 보존이다. 가짜가 **차례를 기록**하므로
;       여기서만 확인할 수 있다.
;
;    2. **드롭다운이 열을 이름으로 찾는가.** 번호를 박으면 사용자 추가 열(note 나
;       손으로 넣은 열)이 앞에 끼는 순간 엉뚱한 열에 드롭다운이 붙는다.
;
; 실행: AutoHotkey64.exe tests\test_excelcreate.ahk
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

T.Init("ExcelCreate")

; ==============================================================================
; 쓰기용 가짜 엑셀
;
; ExcelBridge.CreateWorkbook 이 실제로 건드리는 것만 흉내 낸다. 모든 동작을
; **차례대로** Log 에 남긴다.
; ==============================================================================

class WCell {
    __New(sheet, row, col) {
        this.DefineProp("_s", { Value: sheet })
        this.DefineProp("Row", { Value: row })
        this.DefineProp("Column", { Value: col })
        this.DefineProp("Font", { Value: WFont(sheet, row, col) })
    }
    Value2 {
        set {
            this._s.Log.Push("val:" . this._s.Name . ":" . this.Row . "," . this.Column)
            this._s.Put(this.Row, this.Column, value)
            return value
        }
        get => this._s.At(this.Row, this.Column)
    }
    Formula {
        set {
            this._s.Log.Push("formula:" . this._s.Name . ":" . this.Row . "," . this.Column)
            this._s.Put(this.Row, this.Column, value)
            return value
        }
    }
}

class WFont {
    __New(sheet, row, col) {
        this.DefineProp("_s", { Value: sheet })
        this.DefineProp("_r", { Value: row })
    }
    Bold {
        set {
            this._s.Log.Push("bold:" . this._s.Name . ":" . this._r)
            return value
        }
    }
}

class WCells {
    __New(sheet) {
        this.DefineProp("_s", { Value: sheet })
    }
    Item(row, col) => WCell(this._s, row, col)
    AutoFit() {
        this._s.Log.Push("autofit:" . this._s.Name)
    }
}

class WColumn {
    __New(sheet) {
        this.DefineProp("_s", { Value: sheet })
    }
    ColumnWidth {
        set => value
    }
}

class WColumns {
    __New(sheet) {
        this.DefineProp("_s", { Value: sheet })
    }
    Item(i) => WColumn(this._s)
    AutoFit() {
        this._s.Log.Push("autofit:" . this._s.Name)
    }
}

class WValidation {
    __New(sheet, label) {
        this.DefineProp("_s", { Value: sheet })
        this.DefineProp("_label", { Value: label })
    }
    Delete() {
    }
    Add(type, alert, operator, source) {
        this._s.Log.Push("dv:" . this._s.Name . ":" . this._label . ":" . String(source))
        this._s.Book.Validations.Push({ Sheet: this._s.Name, Range: this._label
            , Source: String(source), Strict: "" })
    }
    IgnoreBlank {
        set => value
    }
    InCellDropdown {
        set => value
    }
    ShowError {
        set {
            v := this._s.Book.Validations
            if (v.Length > 0)
                v[v.Length].Strict := value ? true : false
            return value
        }
    }
}

class WRange {
    __New(sheet, r1, c1, r2, c2) {
        label := r1 . "," . c1 . ":" . r2 . "," . c2
        this.DefineProp("_s", { Value: sheet })
        this.DefineProp("_r1", { Value: r1 })
        this.DefineProp("_c1", { Value: c1 })
        this.DefineProp("_r2", { Value: r2 })
        this.DefineProp("_c2", { Value: c2 })
        this.DefineProp("_label", { Value: label })
        this.DefineProp("Font", { Value: WFont(sheet, r1, c1) })
        this.DefineProp("Validation", { Value: WValidation(sheet, label) })
    }
    NumberFormat {
        set {
            this._s.Log.Push("fmt:" . this._s.Name . ":" . this._label . "=" . String(value))
            this._s.Formatted.Push({ Range: this._label, Format: String(value)
                , Rows: this._r2, Cols: this._c2 })
            return value
        }
    }
    ; 범위에 수식 하나를 적으면 엑셀이 줄마다 상대 참조를 내려 준다 (첫 칸은 적은 그대로).
    Formula {
        set {
            this._s.Log.Push("formula:" . this._s.Name . ":" . this._label)
            RegExMatch(value, "!([A-Z]+)(\d+)", &m)
            loop this._r2 - this._r1 + 1
                this._s.Put(this._r1 + A_Index - 1, this._c1
                    , StrReplace(value, "!" . m[1] . m[2], "!" . m[1] . (m[2] + A_Index - 1)))
            return value
        }
    }
    ; ★ 진짜 엑셀이 받는 것을 받아야 한다. ExcelBridge 는 ComObjArray(VT_VARIANT)
    ;   를 만들어 넘기는데 그건 **0 부터** 시작하는 2차원 색인이다. AHK 중첩 배열도
    ;   받도록 둘 다 시도한다 - 처음에 중첩 배열만 받아서 머리글이 안 들어갔다.
    Value2 {
        set {
            this._s.Log.Push("val:" . this._s.Name . ":" . this._label)
            r := this._r1
            while (r <= this._r2) {
                c := this._c1
                while (c <= this._c2) {
                    rr := r - this._r1
                    cc := c - this._c1
                    v := ""
                    try v := value[rr, cc]                    ; ComObjArray (0부터)
                    catch {
                        try v := value[rr + 1][cc + 1]        ; AHK 중첩 배열 (1부터)
                    }
                    this._s.Put(r, c, v)
                    c++
                }
                r++
            }
            return value
        }
    }
}

class WSheet {
    __New(book, name := "") {
        this.DefineProp("Book", { Value: book })
        this.DefineProp("Log", { Value: book.Log })
        this.DefineProp("_name", { Value: name })
        this.DefineProp("_grid", { Value: Map() })
        this.DefineProp("Formatted", { Value: [] })
        this.DefineProp("Cells", { Value: WCells(this) })
        this.DefineProp("Columns", { Value: WColumns(this) })
        this.DefineProp("Visible", { Value: -1 })
    }
    Name {
        get => this._name
        set {
            this.Log.Push("name:" . String(value))
            this.DefineProp("_name", { Value: String(value) })
            return value
        }
    }
    Put(r, c, v) {
        this._grid[r . "|" . c] := String(v)
    }
    At(r, c) {
        k := r . "|" . c
        return this._grid.Has(k) ? this._grid[k] : ""
    }
    Range(a, b) => WRange(this, a.Row, a.Column, b.Row, b.Column)
    Activate() {
    }
    Delete() {
        this.Book.Remove(this)
    }
}

class WSheets {
    __New(book) {
        this.DefineProp("Book", { Value: book })
    }
    Count => this.Book.Sheets2.Length
    Item(i) => this.Book.Sheets2[i]
    Add(before := "", after := "") {
        s := WSheet(this.Book)
        this.Book.Sheets2.Push(s)
        return s
    }
}

class WNames {
    __New(book) {
        this.DefineProp("Book", { Value: book })
    }
    Add(name, ref) {
        this.Book.Log.Push("name_range:" . name . "=" . ref)
        this.Book.NamedRanges[name] := ref
    }
}

class WProps {
    __New(book) {
        this.DefineProp("Book", { Value: book })
    }
    Add(name, linked, type, value) {
        this.Book.Log.Push("prop:" . name . "=" . String(value))
        this.Book.Props[name] := String(value)
    }
}

class WBook {
    __New(log, failOn := "") {
        this.DefineProp("Log", { Value: log })
        this.DefineProp("Sheets2", { Value: [] })
        this.DefineProp("NamedRanges", { Value: Map() })
        this.DefineProp("Props", { Value: Map() })
        this.DefineProp("Validations", { Value: [] })
        this.DefineProp("Formatted", { Value: [] })
        this.DefineProp("_failOn", { Value: failOn })
        this.DefineProp("Sheets", { Value: WSheets(this) })
        this.DefineProp("Names", { Value: WNames(this) })
        this.DefineProp("CustomDocumentProperties", { Value: WProps(this) })
        this.Sheets2.Push(WSheet(this))
    }
    Remove(sheet) {
        i := 1
        while (i <= this.Sheets2.Length) {
            if (this.Sheets2[i] = sheet) {
                this.Sheets2.RemoveAt(i)
                return
            }
            i++
        }
    }
    SaveAs(path, format) {
        this.Log.Push("saveas:" . path . "|fmt=" . String(format))
        if (this._failOn = "saveas")
            throw Error("디스크가 꽉 찼습니다")
        FileAppend("fake workbook", path)       ; 진짜 엑셀처럼 파일을 만든다 (브리지가 임시 이름 -> 제자리로 옮긴다)
    }
    Close(save) {
        this.Log.Push("close:" . (save ? "save" : "nosave"))
    }
}

class WExcel {
    __New(log, failOn := "") {
        this.DefineProp("Log", { Value: log })
        this.DefineProp("_failOn", { Value: failOn })
        this.DefineProp("Books", { Value: [] })
        this.DefineProp("Workbooks", { Value: WWorkbooks(this) })
    }
    Quit() {
        this.Log.Push("quit")
    }
    __Set(name, params, value) {
        this.Log.Push("set:" . name . "=" . String(value))
    }
}

class WWorkbooks {
    __New(app) {
        this.DefineProp("_app", { Value: app })
    }
    Add() {
        b := WBook(this._app.Log, this._app._failOn)
        this._app.Books.Push(b)
        this._app.Log.Push("add_book")
        return b
    }
}

MakeWriter(failOn := "") {
    log := []
    books := []
    factory := () => (books.Push(WExcel(log, failOn)), books[books.Length])
    return { Bridge: ExcelBridge({ Factory: factory }), Log: log, Books: books }
}

; 기록에서 첫 번째로 맞는 줄의 자리. 없으면 0.
IndexOfLog(log, needle) {
    for i, line in log {
        if InStr(line, needle)
            return i
    }
    return 0
}

BookOf(m) {
    return m.Books[1].Books[1]
}

; ------------------------------------------------------------------------------
; 시험용 설계. 실제 모양을 따라가되 작게.
;
; ★ menuLevel 에 `note` 를, emailGroup 에 손으로 넣은 열을 일부러 끼워 둔다 -
;   스키마에 없는 열이 통과하는지, 그리고 드롭다운이 밀리지 않는지 보기 위해서.
; ------------------------------------------------------------------------------
SampleSpec() {
    return {
        InfoSheet: "읽어보기",
        HelperSheet: "_목록",
        Info: { Title: "설정", Lines: ["첫 줄", "둘째 줄"] },
        Sheets: [
            { Name: "menuLevel", Headers: ["seq", "level_name", "enabled", "note"]
            , Rows: [["1", "MenuGroup1", "1", "1-2"]], FormatRows: 500 },
            { Name: "menus"
            , Headers: ["seq", "담당부서", "level1", "level2", "to_groups", "cc_groups"
                , "body_id", "action", "target", "enabled", "note"]
            , Rows: [["1", "재무", "결재", "서식1", "EmailTo1", "", "BODY1", "forward", "", "1", ""]]
            , FormatRows: 5000 },
            { Name: "emailGroup", Headers: ["group_id", "email", "person_name", "note", "enabled"]
            , Rows: [], FormatRows: 3000 },
            { Name: "bodies", Headers: ["body_id", "body_name", "file_name", "description", "enabled"]
            , Rows: [], FormatRows: 500 }
        ],
        Lists: [
            { Name: "목록_본문", Sheet: "bodies", Column: "body_id", Rows: 500, Literals: ["NONE"] }
        ],
        Dropdowns: [
            { Sheet: "menus", Column: "body_id", Source: "=목록_본문", Rows: 5000, Strict: false },
            { Sheet: "menus", Column: "enabled", Source: "0,1", Rows: 5000, Strict: false }
        ],
        Provenance: Map("OT_WorkbookFormat", "1", "OT_WorkbookId", "abc123")
    }
}

; ==============================================================================
; 1. ★★ 서식을 값보다 먼저
; ==============================================================================

CaseFormatComesBeforeValues() {
    m := MakeWriter()
    m.Bridge.CreateWorkbook(T.TempDir() . "\w.xlsx", SampleSpec())

    fmt := IndexOfLog(m.Log, "fmt:menuLevel:")
    val := IndexOfLog(m.Log, "val:menuLevel:")
    T.True(fmt > 0, "텍스트 서식을 아예 박지 않았습니다")
    T.True(val > 0, "값을 쓰지 않았습니다")
    T.True(fmt < val
        , "★★ 값을 쓴 뒤에 서식을 박습니다. 그러면 엑셀이 글자를 먼저 해석해서"
        . " note 의 1-2 가 날짜가 되고 선행 0 이 사라집니다. 되살릴 수 없습니다")
}
T.Case("★★ 텍스트 서식을 값보다 먼저 박는다", "XL-10", CaseFormatComesBeforeValues)

CaseFormatIsTextAndBounded() {
    m := MakeWriter()
    m.Bridge.CreateWorkbook(T.TempDir() . "\w.xlsx", SampleSpec())
    book := BookOf(m)

    found := ""
    for s in book.Sheets2 {
        if (s.Name = "menus" && s.Formatted.Length > 0)
            found := s.Formatted[1]
    }
    T.True(IsObject(found), "menus 시트에 서식을 박지 않았습니다")
    T.Equal(found.Format, "@", "텍스트 서식이 아닙니다")

    ; ★ 열 전체(1,048,576행)가 아니라 정해진 줄 수까지만
    T.Equal(found.Rows, 5000, "서식 범위가 설계의 줄 수와 다릅니다")
    T.True(found.Rows < 100000
        , "★ 열을 통째로 박았습니다. UsedRange 가 시트 끝까지 늘어나서"
        . " 읽는 쪽이 수백만 칸을 받습니다")
    T.Equal(found.Cols, 11, "서식 범위가 머리글 수와 다릅니다")
}
T.Case("★ 서식은 텍스트이고 줄 수가 제한된다", "XL-10", CaseFormatIsTextAndBounded)

CaseTextEscapesApostropheOnly() {
    m := MakeWriter(), spec := SampleSpec()
    spec.Sheets[1].Rows[1] := ["00123", "'26 결산", "=1+1", "1-2"]
    spec.Sheets[1].Headers[4] := "'note"
    m.Bridge.CreateWorkbook(T.TempDir() . "\w.xlsx", spec)
    sheet := BookOf(m).Sheets2[2]
    T.Equal(sheet.At(1, 4), "''note")
    T.Equal(sheet.At(2, 1), "00123")
    T.Equal(sheet.At(2, 2), "''26 결산")
    T.Equal(sheet.At(2, 3), "=1+1")
    T.Equal(sheet.At(2, 4), "1-2")
}
T.Case("Excel에 넘기는 머리글과 값의 첫 작은따옴표를 보존한다", "XL-10", CaseTextEscapesApostropheOnly)

CaseExportRefusesOverLimit() {
    for limit in ["text", "apostrophe", "columns", "rows"] {
        m := MakeWriter(), spec := SampleSpec(), data := spec.Sheets[1]
        path := T.TempDir() . "\w.xlsx"
        if (limit = "text")
            data.Rows[1][4] := Format("{:32768}", "x")
        if (limit = "apostrophe")
            data.Rows[1][4] := "'" . Format("{:32766}", "")
        if (limit = "columns")
            data.Headers.Length := ExcelBridge.MaxCols + 1
        if (limit = "rows")
            data.Rows.Length := ExcelBridge.MaxRows
        msg := ""
        try m.Bridge.CreateWorkbook(path, spec)
        catch as err
            msg := Lang("en").ErrText(err)
        want := (limit = "columns") ? "256 columns" : (limit = "rows") ? "100000 rows" : "D2"
        T.Contains(msg, want, limit)
        T.Contains(msg, "menuLevel", limit)
        T.False(RegExMatch(msg, "[가-힣]"), limit)
        T.Equal(FileExist(path), "")
        T.Equal(IndexOfLog(m.Log, "saveas:"), 0)
    }
}
T.Case("가져올 수 없는 크기나 잘릴 값은 내보내지 않는다", "XL-10", CaseExportRefusesOverLimit)

; ==============================================================================
; 2. 머리글과 자료
; ==============================================================================

CaseHeadersAndRowsLand() {
    m := MakeWriter()
    m.Bridge.CreateWorkbook(T.TempDir() . "\w.xlsx", SampleSpec())
    book := BookOf(m)

    lvl := ""
    for s in book.Sheets2 {
        if (s.Name = "menuLevel")
            lvl := s
    }
    T.True(IsObject(lvl), "menuLevel 시트가 없습니다")
    T.Equal(lvl.At(1, 1), "seq", "머리글 1행이 아닙니다")
    T.Equal(lvl.At(1, 4), "note"
        , "★ 스키마 밖의 열(note)이 머리글에서 사라졌습니다")
    T.Equal(lvl.At(2, 1), "1", "자료가 2행부터 들어가지 않았습니다")
    T.Equal(lvl.At(2, 4), "1-2", "note 값이 들어가지 않았습니다")
}
T.Case("머리글 1행, 자료 2행부터", "XL-11", CaseHeadersAndRowsLand)

CaseEveryDataSheetIsCreated() {
    m := MakeWriter()
    m.Bridge.CreateWorkbook(T.TempDir() . "\w.xlsx", SampleSpec())
    book := BookOf(m)

    names := Map()
    names.CaseSense := "Off"
    for s in book.Sheets2
        names[s.Name] := true
    for want in ["읽어보기", "menuLevel", "menus", "emailGroup", "bodies", "_목록"]
        T.True(names.Has(want), "시트가 없습니다: " . want)
}
T.Case("설명 · 자료 네 장 · 도움 시트를 만든다", "XL-11", CaseEveryDataSheetIsCreated)

CaseInfoSheetComesFirst() {
    m := MakeWriter()
    m.Bridge.CreateWorkbook(T.TempDir() . "\w.xlsx", SampleSpec())
    book := BookOf(m)
    T.Equal(book.Sheets2[1].Name, "읽어보기"
        , "설명 시트가 첫 장이 아닙니다. 열면 자료 시트부터 보입니다")
    T.Equal(book.Sheets2[1].At(1, 1), "설정", "설명 시트에 제목이 없습니다")
    T.Equal(book.Sheets2[1].At(3, 1), "첫 줄", "설명이 들어가지 않았습니다")
}
T.Case("설명 시트가 첫 장이다", "XL-11", CaseInfoSheetComesFirst)

; ★ 설명 한 줄이 [왼쪽, 오른쪽] 이면 A · B 두 열에 나란히 적는다 (1.3.1).
;   ReadMe 가 영어와 한글을 함께 적는 자리다. 한 열에 번갈아 적으면 둘 다 읽기 어렵다.
CaseInfoPairsGoSideBySide() {
    m := MakeWriter()
    spec := SampleSpec()
    spec.Info := { Title: "T", Lines: [["English line", "한글 줄"], "single line"] }
    m.Bridge.CreateWorkbook(T.TempDir() . "\w.xlsx", spec)
    info := BookOf(m).Sheets2[1]
    T.Equal(info.At(3, 1), "English line", "영어가 A 열에 들어가지 않았습니다")
    T.Equal(info.At(3, 2), "한글 줄", "★ 한글이 B 열에 나란히 들어가지 않았습니다")
    T.Equal(info.At(4, 1), "single line", "한 칸짜리 줄이 A 열에 들어가지 않았습니다")
    T.Equal(info.At(4, 2), "", "한 칸짜리 줄이 B 열에 무엇을 적었습니다")
}
T.Case("★ 설명의 두 말을 두 열에 나란히 적는다", "XL-11", CaseInfoPairsGoSideBySide)

; ==============================================================================
; 3. ★★ 드롭다운이 열을 이름으로 찾는다
;
;    SampleSpec 의 menus 는 2열이 `담당부서`(손으로 넣은 열)다. 그래서 body_id 는
;    7열이고 F열(6)이 **아니다.** 번호를 박았다면 여기서 드러난다.
; ==============================================================================

CaseDropdownFollowsTheHeaderName() {
    m := MakeWriter()
    m.Bridge.CreateWorkbook(T.TempDir() . "\w.xlsx", SampleSpec())
    book := BookOf(m)

    T.True(book.Validations.Length >= 2, "드롭다운을 붙이지 않았습니다")

    bodyDv := ""
    for v in book.Validations {
        if (v.Sheet = "menus" && InStr(v.Source, "목록_본문"))
            bodyDv := v
    }
    T.True(IsObject(bodyDv), "body_id 드롭다운이 없습니다")

    ; 범위 표시는 "행,열:행,열" - 열이 7 이어야 한다
    T.Contains(bodyDv.Range, ",7:"
        , "★★ body_id 드롭다운이 7열이 아닌 곳에 붙었습니다."
        . " 사용자 추가 열(담당부서)이 앞에 끼면 열 번호가 밀립니다 -"
        . " 이름으로 찾아야 합니다. 붙은 곳: " . bodyDv.Range)

    ; 2행부터 붙어야 한다 (1행은 머리글)
    T.Equal(SubStr(bodyDv.Range, 1, 2), "2,", "드롭다운이 머리글 행에도 붙었습니다")
}
T.Case("★★ 드롭다운이 열을 이름으로 찾는다", "XL-12", CaseDropdownFollowsTheHeaderName)

CaseDropdownDoesNotBlockValues() {
    m := MakeWriter()
    m.Bridge.CreateWorkbook(T.TempDir() . "\w.xlsx", SampleSpec())
    for v in BookOf(m).Validations {
        T.False(v.Strict
            , "★ 드롭다운이 값을 막습니다 (" . v.Sheet . " " . v.Range . ")."
            . " NONE · [sep] · yes 같은 멀쩡한 값이 들어가지 않습니다")
    }
}
T.Case("★ 드롭다운이 값을 막지 않는다", "XL-12", CaseDropdownDoesNotBlockValues)

CaseMissingColumnSkipsItsDropdown() {
    ; 그 시트에 그 열이 없으면 조용히 건너뛴다 (터지지 않는다).
    spec := SampleSpec()
    spec.Dropdowns.Push({ Sheet: "menus", Column: "없는열", Source: "a,b"
        , Rows: 10, Strict: false })
    m := MakeWriter()
    m.Bridge.CreateWorkbook(T.TempDir() . "\w.xlsx", spec)
    for v in BookOf(m).Validations
        T.False(InStr(v.Source, "a,b") > 0, "없는 열에 드롭다운을 붙였습니다")
}
T.Case("없는 열의 드롭다운은 건너뛴다", "XL-12", CaseMissingColumnSkipsItsDropdown)

; ==============================================================================
; 4. 목록 · 명명 범위 · 출처
; ==============================================================================

CaseHelperListCarriesLiteralsFirst() {
    m := MakeWriter()
    m.Bridge.CreateWorkbook(T.TempDir() . "\w.xlsx", SampleSpec())
    book := BookOf(m)

    helper := ""
    for s in book.Sheets2 {
        if (s.Name = "_목록")
            helper := s
    }
    T.True(IsObject(helper), "도움 시트가 없습니다")
    T.Equal(helper.At(1, 1), "NONE"
        , "★ 목록 맨 앞에 NONE 이 없습니다. body_id 의 '본문 없음' 을 고를 수 없습니다")
    T.True(book.NamedRanges.Has("목록_본문"), "명명 범위를 만들지 않았습니다")
    T.Contains(book.NamedRanges["목록_본문"], "_목록", "명명 범위가 도움 시트를 안 가리킵니다")
}
T.Case("목록이 NONE 을 앞에 담는다", "XL-13", CaseHelperListCarriesLiteralsFirst)

; 칸마다 수식을 적으면 진짜 엑셀에서 28초가 걸렸다 (2026-12-16). 목록 하나에 한 번만 적는다.
CaseHelperListIsWrittenInOneStep() {
    m := MakeWriter()
    m.Bridge.CreateWorkbook(T.TempDir() . "\w.xlsx", SampleSpec())
    n := 0
    for line in m.Log
        n += InStr(line, "formula:_목록:") ? 1 : 0
    T.Equal(n, 1, "★ 목록 수식을 여러 번 나눠 적습니다 - 엑셀로 내보내기가 30초쯤 걸립니다")
    for s in BookOf(m).Sheets2 {
        if (s.Name != "_목록")
            continue
        T.Contains(s.At(2, 1), "'bodies'!A2=", "첫 줄이 자료의 첫 줄을 안 가리킵니다")
        T.Contains(s.At(500, 1), "'bodies'!A500=", "끝 줄이 자료의 끝 줄을 안 가리킵니다")
        T.Equal(s.At(501, 1), "", "목록이 정한 줄 수를 넘었습니다")
    }
}
T.Case("★ 드롭다운 목록을 한 번에 적는다", "XL-13", CaseHelperListIsWrittenInOneStep)

CaseProvenanceIsWritten() {
    m := MakeWriter()
    m.Bridge.CreateWorkbook(T.TempDir() . "\w.xlsx", SampleSpec())
    book := BookOf(m)
    T.Equal(book.Props["OT_WorkbookFormat"], "1", "통합문서 판 번호를 안 적었습니다")
    T.Equal(book.Props["OT_WorkbookId"], "abc123", "통합문서 식별자를 안 적었습니다")
}
T.Case("출처를 통합문서에 적는다", "XL-13", CaseProvenanceIsWritten)

CaseSavesAsXlsx() {
    m := MakeWriter()
    path := T.TempDir() . "\w.xlsx"
    T.Equal(m.Bridge.CreateWorkbook(path, SampleSpec()), path)
    saved := ""
    for line in m.Log {
        if RegExMatch(line, "^saveas:(.+)\|fmt=51$", &mm)
            saved := mm[1]
    }
    T.True(saved != "", "★ .xlsx (51) 로 저장하지 않았습니다. 매크로 통합문서는 회사 PC 에서 막힙니다")
    T.NotEqual(saved, path, "★ 제자리에 바로 저장했습니다 (그 사이 생긴 파일을 덮어쓸 수 있습니다)")
    T.True(FileExist(path) != "", "임시 파일을 제자리로 옮기지 않았습니다")
    T.Equal(FileExist(saved), "", "임시 파일이 남았습니다")
}
T.Case("★ 매크로 없는 .xlsx 로 저장한다 (임시 이름 -> 제자리)", "XL-13", CaseSavesAsXlsx)

; ★★ 만드는 사이에 같은 이름의 파일이 생기면 덮어쓰지 않고 말한다 (엑셀은 경고를 끄고 덮어쓴다).
CaseMoveIntoPlaceNeverOverwrites() {
    d := T.TempDir()
    tmp := d . "\w.creating-1.xlsx"
    path := d . "\w.xlsx"
    FileAppend("fresh", tmp)
    FileAppend("synced", path)
    T.Throws(() => ExcelBridge.MoveIntoPlace(tmp, path), "덮어쓰지 않았습니다")
    T.Equal(FileRead(path), "synced", "★★ 있던 파일을 덮어썼습니다")
    T.Equal(FileExist(tmp), "", "임시 파일이 남았습니다")
    ; 없으면 옮긴다
    FileAppend("fresh", tmp)
    FileDelete(path)
    ExcelBridge.MoveIntoPlace(tmp, path)
    T.Equal(FileRead(path), "fresh")
    T.Equal(FileExist(tmp), "")
    ; 실패 글은 화면 언어를 따른다
    FileAppend("fresh", tmp)
    shown := ""
    try {
        ExcelBridge.MoveIntoPlace(tmp, path)
    } catch as err {
        shown := Lang("pl").ErrText(err)
    }
    T.Equal(shown, Lang("pl").Tr("wb.createTargetExists", path))
}
T.Case("★★ 임시 파일을 제자리로 옮길 때 이미 있는 파일은 덮어쓰지 않는다", "XL-14", CaseMoveIntoPlaceNeverOverwrites)

CaseMoveIntoPlaceRefusesAFolderOfTheTargetName() {
    d := T.TempDir()
    tmp := d . "\~ot123456.xlsx"
    FileAppend("fresh", tmp)
    DirCreate(d . "\w.xlsx")
    T.Throws(() => ExcelBridge.MoveIntoPlace(tmp, d . "\w.xlsx"), "덮어쓰지 않았습니다")
    T.Equal(FileExist(d . "\w.xlsx\~ot123456.xlsx"), "", "★★ 같은 이름의 폴더 안으로 옮겼습니다")
    T.Equal(FileExist(tmp), "", "임시 파일이 남았습니다")
}
T.Case("★★ 같은 이름의 폴더가 있어도 덮어쓰지 않고 그 안으로 옮기지도 않는다", "XL-14", CaseMoveIntoPlaceRefusesAFolderOfTheTargetName)

; 임시 이름: ~ot + 16진 6자리 + .xlsx = 14자 (AppSetting.xlsx 15자보다 길지 않다). 있는 이름은 쓰지도 지우지도 않는다.
CaseTempNameIsShortAndNeverReusesAnExistingFile() {
    d := T.TempDir()
    path := d . "\AppSetting.xlsx"
    loop 30 {
        name := ""
        SplitPath(ExcelBridge.TempNameFor(path), &name)
        T.True(StrLen(name) <= StrLen("AppSetting.xlsx"), "임시 이름이 통합문서 이름보다 깁니다: " . name)
        T.True(RegExMatch(name, "^~ot[0-9a-f]{6}\.xlsx$") > 0, "임시 이름 모양이 아닙니다: " . name)
    }
    FileAppend("남의 파일", d . "\~ot000000.xlsx", "UTF-8")
    got := ExcelBridge.TempNameFor(path, ["000000", "111111"])
    T.Equal(got, d . "\~ot111111.xlsx", "있는 이름을 다시 골랐습니다")
    T.Contains(FileRead(d . "\~ot000000.xlsx", "UTF-8"), "남의 파일", "★ 있는 파일을 건드렸습니다")
    ; 못 지우면 경로를 오류에 담는다: 읽기 전용 임시 파일
    tmp := d . "\~ot222222.xlsx"
    FileAppend("x", tmp)
    FileSetAttrib("+R", tmp)
    ok := ExcelBridge.RemoveTemp(tmp)
    T.False(ok, "읽기 전용 파일이 지워졌습니다")
    shown := ""
    try {
        FileAppend("x", d . "\target-exists.xlsx")
        ExcelBridge.MoveIntoPlace(tmp, d . "\target-exists.xlsx")
    } catch as err {
        shown := Lang("ko").ErrText(err)
    }
    FileSetAttrib("-R", tmp)
    T.Contains(shown, tmp, "★ 임시 파일을 못 지웠는데 그 경로를 알리지 않았습니다")
    T.Equal(FileRead(d . "\target-exists.xlsx"), "x")
}
T.Case("★ 임시 이름은 짧고, 있는 파일은 쓰지도 지우지도 않으며, 못 지우면 경로를 알린다", "XL-14", CaseTempNameIsShortAndNeverReusesAnExistingFile)

; ==============================================================================
; 5. 실패와 뒷정리
; ==============================================================================

CaseQuitsWhenSaveFails() {
    m := MakeWriter("saveas")
    threw := false
    try m.Bridge.CreateWorkbook(T.TempDir() . "\w.xlsx", SampleSpec())
    catch
        threw := true
    T.True(threw, "저장이 실패했는데 조용히 넘어갔습니다")
    T.True(IndexOfLog(m.Log, "quit") > 0
        , "★★ 저장이 실패하면 엑셀이 그대로 남습니다. 좀비 EXCEL.EXE 가 쌓입니다")
    T.True(IndexOfLog(m.Log, "close:nosave") > 0, "통합문서를 닫지 않았습니다")
}
T.Case("★★ 저장에 실패해도 닫고 끝낸다", "XL-14", CaseQuitsWhenSaveFails)

CaseSaveFailureSaysWhereAndWhy() {
    m := MakeWriter("saveas")
    msg := ""
    try m.Bridge.CreateWorkbook(T.TempDir() . "\w.xlsx", SampleSpec())
    catch as err
        msg := err.Message
    T.Contains(msg, "만들지 못했습니다")
    T.Contains(msg, "w.xlsx", "어느 파일인지 말하지 않습니다")
    T.Contains(msg, "디스크가 꽉", "원래 오류를 버렸습니다")
}
T.Case("못 만들면 어디서 왜인지 말한다", "XL-14", CaseSaveFailureSaysWhereAndWhy)

CaseRefusesWithoutASpec() {
    m := MakeWriter()
    T.Throws(() => m.Bridge.CreateWorkbook(T.TempDir() . "\w.xlsx", "")
        , "workbook spec is missing", "설계 없이 만들려 했습니다")
    T.Throws(() => m.Bridge.CreateWorkbook("", SampleSpec())
        , "경로가 없습니다", "경로 없이 만들려 했습니다")
}
T.Case("설계나 경로가 없으면 거절한다", "XL-14", CaseRefusesWithoutASpec)

; 열이 하나도 없는 시트는 만들 수 없다 - 머리글 없는 통합문서가 생기면
; 읽을 때 "열 이름이 없습니다" 로 막히는 쓸모없는 파일이 된다.
CaseRefusesASheetWithNoHeaders() {
    spec := SampleSpec()
    spec.Sheets[1].Headers := []
    m := MakeWriter()
    msg := ""
    try m.Bridge.CreateWorkbook(T.TempDir() . "\w.xlsx", spec)
    catch as err
        msg := err.Message
    T.Contains(msg, "Sheet has no headers", "머리글 없는 시트를 만들었습니다")
    T.True(IndexOfLog(m.Log, "quit") > 0, "★ 터진 뒤 엑셀이 남습니다")
}
T.Case("머리글 없는 시트를 거절한다", "XL-14", CaseRefusesASheetWithNoHeaders)

; ★ 이미 그 통합문서가 엑셀에 열려 있으면 만들지 않는다 - 덮어쓰면 그 분이 보고
;   있는 파일을 바꾸는 것이고, 엑셀은 쓰기를 막으므로 어차피 실패한다.
CaseRefusesToOverwriteAnOpenWorkbook() {
    path := T.TempDir() . "\busy.xlsx"
    FileAppend("x", path, "UTF-8-RAW")
    holder := FileOpen(path, "rw-rwd")
    try {
        m := MakeWriter()
        msg := ""
        try m.Bridge.CreateWorkbook(path, SampleSpec())
        catch as err
            msg := err.Message
        T.Contains(msg, "열려 있습니다", "열려 있는 통합문서를 덮어쓰려 했습니다")
        T.Equal(m.Log.Length, 0, "★ 못 쓸 상황인데 엑셀을 띄웠습니다")
    } finally {
        holder.Close()
    }
}
T.Case("★ 열려 있는 통합문서를 덮어쓰지 않는다", "XL-14", CaseRefusesToOverwriteAnOpenWorkbook)

; ==============================================================================
; 6. 열 글자 변환 (명명 범위 참조에 쓴다)
; ==============================================================================

CaseColumnLetters() {
    b := ExcelBridge()
    T.Equal(b._ColumnLetter(1), "A")
    T.Equal(b._ColumnLetter(26), "Z")
    T.Equal(b._ColumnLetter(27), "AA")
    T.Equal(b._ColumnLetter(28), "AB")
    T.Equal(b._ColumnLetter(52), "AZ")
    T.Equal(b._ColumnLetter(53), "BA")
    T.Equal(b._ColumnLetter(0), "A", "0 에서 터지지 않아야 합니다")
}
T.Case("열 번호를 엑셀 글자로 바꾼다", "XL-15", CaseColumnLetters)

ExitApp T.Summary()
