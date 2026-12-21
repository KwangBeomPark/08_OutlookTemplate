#Requires AutoHotkey v2.0

; ==============================================================================
; infra/ExcelBridge.ahk - 엑셀 통합문서를 읽는 경계
;
; 계층: L0 인프라. 다른 어떤 파일도 #Include 하지 않는다 (ARCHITECTURE.md §2.1).
;       전례: HttpClient.ahk 도 ComObject 로 OS 와 이야기한다.
;
; ★ **COM 객체를 바깥으로 내보내지 않는다.** 돌려주는 것은 평범한 자료
;   (Map(시트이름 -> 행마다 칸 배열))다. 그래야 위 계층이 엑셀을 모르고,
;   시험이 가짜를 끼워 **실제 추출 코드와 뒷정리 코드**를 돌려 볼 수 있다.
;
; ★ 시트 이름도 열 이름도 **스스로 알지 않는다.** 부르는 쪽(WorkbookSchema)이 준다.
;
; ==============================================================================
; 왜 이렇게 조심하는가 - 실제로 재 본 것들
; ==============================================================================
;
; 이 PC 에서 직접 측정했다 (2026-11-12).
;
;   1. **엑셀이 통합문서를 열고 있으면 다른 프로그램은 쓰지 못한다.** 그리고
;      `FileOpen(path, "r")` 은 **성공한다** - 즉 읽기가 된다고 해서 닫혀 있는 것이
;      아니다. 쓰기 공유를 거부하는 `"r-w"` 로 열어 봐야 알 수 있다 (Win32 오류 32).
;
;   2. **저장하지 않은 엑셀 안의 수정은 디스크에 없다.** 엑셀에 '저장안한값' 이
;      들어 있어도 파일에는 없었다. 그래서 "저장하고 닫아 주세요" 가 안내의 전부다.
;
;   3. **좀비 EXCEL.EXE 가 실제로 남는다.** 재는 동안 하나 남겼다. 그래서 모든
;      끝나는 길에서 Close -> Quit 를 하고, Close 가 실패해도 Quit 를 시도한다.
;      ★ 그래도 **완벽하지 않다** - COM 호출이 멎거나 프로세스가 죽으면 finally 가
;        돌지 않는다. 남은 EXCEL.EXE 를 싹 죽이는 짓은 하지 않는다. 사용자가 열어
;        둔 다른 통합문서가 같이 죽는다.
;
; ==============================================================================
; 범위를 어떻게 정하나 - UsedRange 를 그대로 믿지 않는 이유
; ==============================================================================
;
; 열을 통째로 '텍스트' 서식으로 박으면 UsedRange 가 시트 끝(1,048,576행)까지
; 늘어난다. 그걸 그대로 읽으면 수백만 칸을 받게 된다.
;
; 그래서 **자료가 실제로 있는 끝**을 찾는다. 시트 함수 `COUNTA` 로 "여기서부터
; 끝까지 값이 몇 칸인가" 를 물으며 이분 찾기를 한다 (행이든 열이든 20번 안팎).
;
; ★★ `End(xlUp)` · `End(xlToLeft)` 는 쓰지 않는다. **숨긴 줄 · 숨긴 열을 건너뛴다.**
;    실제 엑셀 16 에서 잰 것: 자동 필터로 6–10행을 숨겨 저장한 파일은 End(xlUp) = 5,
;    3열을 숨긴 파일은 머리글 끝 End(xlToLeft) = 2. 그대로 읽으면 숨은 줄 · 열이
;    **지워진 것**으로 올라간다. `Range.Find` 도 필터로 숨은 줄을 찾지 못했다
;    (LookIn 을 수식으로 줘도 5). 숨김을 푸는 길은 보호된 시트에서 막힌다.
;    `COUNTA` 는 숨김 · 필터 · 보호와 무관하게 값을 센다 (세 경우 모두 실제로 확인).
;
; ★★ 그리고 범위는 **언제나 A1 에서 시작한다.** UsedRange 의 왼쪽 위에서 시작하면
;    안 된다 - 누가 1행을 지우면 UsedRange 가 2행부터 시작하고, 그러면 **자료 첫
;    줄을 머리글로 읽는다.** A1 고정이면 1행이 언제나 머리글이고, 물리 행 번호가
;    맞아서 오류 메시지의 줄 번호도 맞는다. 1행이 비어 있으면 위 계층이
;    "헤더 행에 열 이름이 없습니다" 로 막아 준다 - 그게 맞는 결과다.
; ==============================================================================

class ExcelBridge {
    static XlOpenXMLWorkbook := 51       ; .xlsx (매크로 없는 통합문서)
    static XlValidateList := 3
    static XlValidAlertStop := 1
    static XlBetween := 1
    static XlSheetVeryHidden := 2        ; 시트 목록에도 안 나온다
    ; msoAutomationSecurityForceDisable - 매크로를 **끄고** 연다.
    ; ★ DisplayAlerts := false 는 보안 경고를 막지 못하고, 프로그램이 여는 통합문서는
    ;   기본적으로 매크로가 켜진 채 열린다. 통합문서는 사람이 주고받는 파일이므로
    ;   남이 보낸 것일 수 있다. 끄고 연다.
    static SecurityForceDisable := 3

    ; 자료가 있는 범위의 상한. 넘으면 읽지 않고 알려준다 - 조용히 자르지 않는다.
    static MaxRows := 100000
    static MaxCols := 256
    static MaxCellLength := 32767

    ; opts.Factory : 엑셀 애플리케이션을 만들어 주는 함수. 시험이 가짜를 넣는다.
    __New(opts := "") {
        this._factory := (IsObject(opts) && opts.HasProp("Factory")) ? opts.Factory : ""
    }

    ; ------------------------------------------------------------------------------
    ; 지금 다른 프로그램이 그 파일을 열고 있는가
    ;
    ; ★ `"r"` 로는 알 수 없다 (측정: 엑셀이 열고 있어도 성공한다).
    ;   쓰기 공유를 거부하는 `"r-w"` 로 열어 봐야 한다.
    ; ------------------------------------------------------------------------------
    static InUse(path) {
        if (FileExist(path) = "")
            return false
        try {
            f := FileOpen(path, "r-w")
            if !f
                return true
            f.Close()
            return false
        } catch {
            return true
        }
    }

    ; 엑셀이 남기는 잠금 표시 파일. **증거가 아니라 참고**다 (지워지지 않고 남는
    ; 경우가 있다). InUse 가 판단하고 이건 안내 문구에만 쓴다.
    static LockFileFor(path) {
        dir := ""
        name := ""
        SplitPath(path, &name, &dir)
        if (name = "" || dir = "")
            return ""
        return dir . "\~$" . name
    }

    ; ------------------------------------------------------------------------------
    ; 통합문서를 읽는다
    ;
    ; wantedSheets : 읽을 시트 이름 배열. 없는 시트는 결과에서 빠진다 (위 계층이
    ;                무엇이 빠졌는지 판단한다 - 여기서 판단하지 않는다).
    ;
    ; 돌려주는 것: Map(시트이름 -> [[칸, 칸, ...], ...])  1행이 머리글이다.
    ; ------------------------------------------------------------------------------
    ReadSheets(path, wantedSheets) {
        if (FileExist(path) = "")
            throw I18n.Err("wb.noWorkbook", path)

        if ExcelBridge.InUse(path)
            throw I18n.Err("wb.openInExcel", path)

        app := this._NewExcel()
        book := ""
        out := Map()
        out.CaseSense := "Off"
        try {
            book := this._OpenReadOnly(app, path)
            for name in (wantedSheets is Array ? wantedSheets : []) {
                sheet := this._SheetByName(book, name)
                if (sheet = "")
                    continue
                out[name] := this._RecordsFrom(sheet, name)
            }
        } finally {
            this._TearDown(app, book)
        }
        return out
    }

    ; 통합문서에 실제로 있는 시트 이름들. 무엇이 빠졌는지 알려 주려면 필요하다.
    SheetNames(path) {
        if (FileExist(path) = "")
            throw I18n.Err("wb.noWorkbook", path)
        if ExcelBridge.InUse(path)
            throw I18n.Err("wb.openInExcelShort")

        app := this._NewExcel()
        book := ""
        out := []
        try {
            book := this._OpenReadOnly(app, path)
            count := book.Sheets.Count
            i := 1
            while (i <= count) {
                out.Push(String(book.Sheets.Item(i).Name))
                i++
            }
        } finally {
            this._TearDown(app, book)
        }
        return out
    }

    ; ------------------------------------------------------------------------------
    ; 통합문서를 만든다
    ;
    ; spec 은 위 계층이 WorkbookSchema 와 지금 표에서 지어 준다. 이 함수는 시트
    ; 이름도 열 이름도 **스스로 알지 않는다.**
    ;
    ;   spec.InfoSheet    설명 시트 이름
    ;   spec.HelperSheet  숨길 도움 시트 이름
    ;   spec.Info         { Title, Lines: [] }
    ;   spec.Sheets       [ { Name, Headers: [], Rows: [[..]], FormatRows } ]
    ;   spec.Lists        [ { Name, Sheet, Column, Rows, Literals: [] } ]
    ;   spec.Dropdowns    [ { Sheet, Column, Source, Rows, Strict } ]
    ;   spec.Provenance   Map(이름 -> 값)
    ;
    ; ★★ **서식을 먼저, 값을 나중에.** 순서가 거꾸로면 엑셀이 글자를 먼저 해석해
    ;    버린다 - `note` 의 `1-2` 가 날짜가 되고 선행 0 이 사라진다. 그렇게 망가진
    ;    값은 되살릴 수 없다.
    ;
    ; ★ 서식은 **열 전체가 아니라 정해진 줄 수까지만** 박는다. 열을 통째로 박으면
    ;   UsedRange 가 시트 끝까지 늘어나서 읽는 쪽이 수백만 칸을 받는다.
    ; ------------------------------------------------------------------------------
    CreateWorkbook(path, spec) {
        if (Trim(String(path)) = "")
            throw I18n.Err("wb.noCreatePath")
        if !IsObject(spec) || !spec.HasProp("Sheets") || !(spec.Sheets is Array)
            throw Error("The workbook spec is missing.")
        if (FileExist(path) != "" && ExcelBridge.InUse(path))
            throw I18n.Err("wb.createOpenInExcel", path)

        ; ★★ 곧바로 path 로 SaveAs 하지 않는다. 엑셀은 경고를 끈 채(DisplayAlerts) 덮어쓰므로, "없다" 를 확인한
        ;    뒤 저장하는 사이에 동기화 폴더가 보낸 파일을 말없이 덮어쓴다. 같은 폴더의 임시 이름으로 저장한 뒤
        ;    **덮어쓰지 않는 이동**으로 놓는다 (MoveIntoPlace). 그 사이 생겼으면 덮어쓰지 않고 말한다.
        tmp := ExcelBridge.TempNameFor(path)
        saveStarted := false
        app := this._NewExcel()
        book := ""
        try {
            book := app.Workbooks.Add()
            this._StripExtraSheets(book)

            info := this._WriteInfoSheet(book, spec)
            for one in spec.Sheets
                this._WriteDataSheet(book, one)
            this._WriteHelperSheet(book, spec)
            this._DefineNames(book, spec)
            this._ApplyDropdowns(book, spec)
            this._WriteProvenance(book, spec)

            try info.Activate()
            saveStarted := true
            book.SaveAs(tmp, ExcelBridge.XlOpenXMLWorkbook)
        } catch as err {
            this._TearDown(app, book)
            ; ★ **이번에 저장을 시작했을 때만** 임시 파일을 지운다 (그 이름은 없는 것을 골랐으므로 있다면 우리 것이다).
            ;   못 지우면 사람이 지울 수 있게 경로를 오류에 담는다.
            if (saveStarted && !ExcelBridge.RemoveTemp(tmp))
                throw I18n.Err("wb.createFailedTemp", path, err.Message, tmp)
            if err.HasProp("MsgKey")
                throw err
            throw I18n.Err("wb.createFailed", path, err.Message)
        }
        this._TearDown(app, book)
        ExcelBridge.MoveIntoPlace(tmp, path)
        return path
    }

    ; path 와 같은 폴더의 임시 이름 (같은 폴더여야 이동이 이름만 바꾸는 일이 된다).
    ; ★ 이름은 "~ot" + 16진 여섯 자리 + ".xlsx" 다 (14자 - 통합문서 이름 AppSetting.xlsx(15자)보다 길지 않다.
    ;   긴 이름은 경로가 한도를 넘는 폴더에서 저장 자체를 막는다). 이미 있는 이름은 쓰지 않는다 - 있는 파일을
    ;   덮어쓰거나 지우지 않으려고 다시 뽑는다. picks: 시험이 뽑을 값을 정해 주는 배열 (안 주면 난수).
    static TempNameFor(path, picks := "") {
        dir := ""
        SplitPath(path, , &dir)
        prefix := (dir = "" ? "" : dir . "\")
        n := 0
        loop 50 {
            hex := (picks is Array && n < picks.Length) ? picks[++n] : Format("{:06x}", Random(0, 0xFFFFFF))
            cand := prefix . "~ot" . hex . ".xlsx"
            if (FileExist(cand) = "")
                return cand
        }
        throw I18n.Err("wb.createFailed", path, "No free temporary name")
    }

    ; 임시 파일을 지운다. 이제 없으면 true.
    static RemoveTemp(tmp) {
        if (FileExist(tmp) = "")
            return true
        try FileDelete(tmp)
        return (FileExist(tmp) = "")
    }

    ; 임시 파일을 path 로 **덮어쓰지 않고** 옮긴다. path 에 이미 무엇이든(파일 · 폴더) 있으면 (그 사이 동기화 ·
    ; 다른 창이 만들었다) 덮어쓰지 않고 임시 파일을 치운 뒤 던진다 - 있던 것은 그대로다.
    ; ★ FileMove 를 쓰지 않는다: 목적지가 같은 이름의 폴더면 그 안으로 옮기고 성공이라고 한다. MoveFileExW 를
    ;   REPLACE_EXISTING 없이(0x8) 부른다. 임시 파일을 못 지우면 그 경로를 오류에 담는다.
    static MoveIntoPlace(tmp, path) {
        moved := (FileExist(path) = "") && DllCall("MoveFileExW", "Str", tmp, "Str", path, "UInt", 0x8)
        if moved
            return
        code := A_LastError
        exists := (FileExist(path) != "")
        gone := ExcelBridge.RemoveTemp(tmp)
        if exists
            throw gone ? I18n.Err("wb.createTargetExists", path) : I18n.Err("wb.createTargetExistsTemp", path, tmp)
        throw I18n.Err(gone ? "wb.createFailed" : "wb.createFailedTemp", path, OSError(code).Message, tmp)
    }

    ; 새 통합문서에 붙어 오는 여분의 시트를 지운다. 한 장은 남겨야 한다
    ; (엑셀은 시트가 0장인 통합문서를 허용하지 않는다).
    _StripExtraSheets(book) {
        guard := 0
        while (book.Sheets.Count > 1 && guard < 64) {
            try book.Sheets.Item(book.Sheets.Count).Delete()
            guard++
        }
    }

    ; 설명 시트. 한 줄은 글자 하나(A 열) 이거나 [왼쪽, 오른쪽] 두 칸(A · B 열)이다.
    ;
    ; ★ 두 칸은 **영어와 한글을 나란히** 적으려는 것이다 (1.3.1). 한 열에 번갈아 적으면
    ;   글 덩어리가 돼서 어느 쪽도 읽기 어렵다. 두 열이면 한쪽만 읽어도 된다.
    ;   긴 글이 옆 칸에 가려지지 않게 두 열 모두 줄바꿈을 켠다.
    _WriteInfoSheet(book, spec) {
        name := spec.HasProp("InfoSheet") ? spec.InfoSheet : "ReadMe"
        sheet := book.Sheets.Item(1)
        sheet.Name := name
        twoColumns := false
        if spec.HasProp("Info") && IsObject(spec.Info) {
            r := 1
            if spec.Info.HasProp("Title") {
                sheet.Cells.Item(1, 1).Value2 := spec.Info.Title
                try sheet.Cells.Item(1, 1).Font.Bold := true
                r := 3
            }
            if (spec.Info.HasProp("Lines") && spec.Info.Lines is Array) {
                for line in spec.Info.Lines {
                    if (line is Array) {
                        twoColumns := true
                        if (line.Length >= 1)
                            sheet.Cells.Item(r, 1).Value2 := String(line[1])
                        if (line.Length >= 2)
                            sheet.Cells.Item(r, 2).Value2 := String(line[2])
                    } else {
                        sheet.Cells.Item(r, 1).Value2 := String(line)
                    }
                    r++
                }
            }
        }
        if twoColumns {
            for col in [1, 2] {
                try sheet.Columns.Item(col).ColumnWidth := 90
                try sheet.Columns.Item(col).WrapText := true
                try sheet.Columns.Item(col).VerticalAlignment := -4160   ; xlTop
            }
        } else {
            try sheet.Columns.Item(1).ColumnWidth := 120
        }
        return sheet
    }

    ; 자료 시트 한 장. 머리글 1행, 자료 2행부터.
    _WriteDataSheet(book, one) {
        headers := one.Headers
        if !(headers is Array) || headers.Length = 0
            throw Error("Sheet has no headers: " . String(one.Name))

        rows := (one.HasProp("Rows") && one.Rows is Array) ? one.Rows : []
        if (headers.Length > ExcelBridge.MaxCols || rows.Length + 1 > ExcelBridge.MaxRows)
            throw I18n.Err("wb.exportRangeTooLarge", one.Name, rows.Length + 1, headers.Length
                , ExcelBridge.MaxRows, ExcelBridge.MaxCols)

        sheet := book.Sheets.Add(, book.Sheets.Item(book.Sheets.Count))
        sheet.Name := one.Name
        bound := (one.HasProp("FormatRows") && one.FormatRows > 0) ? one.FormatRows : 1000
        if (bound < rows.Length + 1)
            bound := rows.Length + 1

        ; ★★ 서식부터. 값을 먼저 쓰면 엑셀이 이미 해석해 버린다.
        ;    그리고 열 전체가 아니라 bound 줄까지만 (UsedRange 를 부풀리지 않는다).
        block := sheet.Range(sheet.Cells.Item(1, 1), sheet.Cells.Item(bound, headers.Length))
        block.NumberFormat := "@"

        ; 머리글
        this._WriteBlock(sheet, 1, 1, [headers])
        try {
            head := sheet.Range(sheet.Cells.Item(1, 1), sheet.Cells.Item(1, headers.Length))
            head.Font.Bold := true
        }

        ; 자료 - 한 덩어리로 쓴다 (칸마다 쓰면 수만 번이 된다)
        if (rows.Length > 0)
            this._WriteBlock(sheet, 2, 1, rows)

        try sheet.Columns.AutoFit()
        return sheet
    }

    ; 2차원 값을 한 번에 쓴다.
    ; ★ COM 은 AHK 배열을 그대로 받지 못하므로 ComObjArray(VT_VARIANT) 로 옮긴다.
    _WriteBlock(sheet, top, left, grid) {
        rowCount := grid.Length
        colCount := 0
        for row in grid {
            if (row is Array && row.Length > colCount)
                colCount := row.Length
        }
        if (rowCount = 0 || colCount = 0)
            return

        payload := ComObjArray(12, rowCount, colCount)
        for r, row in grid {
            loop colCount {
                c := A_Index
                text := (row is Array && c <= row.Length) ? String(row[c]) : ""
                ; 텍스트 서식이어도 Excel은 맨 앞의 작은따옴표를 접두 문자로 소비한다.
                if (SubStr(text, 1, 1) = "'")
                    text := "'" . text
                if (StrLen(text) > ExcelBridge.MaxCellLength)
                    throw I18n.Err("wb.cellTooLong", sheet.Name
                        , this._ColumnLetter(left + c - 1) . (top + r - 1), ExcelBridge.MaxCellLength)
                payload[r - 1, c - 1] := text
            }
        }
        rng := sheet.Range(sheet.Cells.Item(top, left)
            , sheet.Cells.Item(top + rowCount - 1, left + colCount - 1))
        rng.Value2 := payload
    }

    ; 드롭다운 목록을 담는 숨은 시트. 글자(NONE · [sep])를 목록 **앞**에 끼워 넣고
    ; 그 아래를 자료 시트에서 끌어온다.
    _WriteHelperSheet(book, spec) {
        if !spec.HasProp("Lists") || !(spec.Lists is Array) || spec.Lists.Length = 0
            return ""
        name := spec.HasProp("HelperSheet") ? spec.HelperSheet : "_Lists"
        sheet := book.Sheets.Add(, book.Sheets.Item(book.Sheets.Count))
        sheet.Name := name

        col := 1
        for list in spec.Lists {
            row := 1
            lits := (list.HasProp("Literals") && list.Literals is Array) ? list.Literals : []
            for lit in lits {
                sheet.Cells.Item(row, col).Value2 := String(lit)
                row++
            }
            ; 자료 시트의 그 열을 그대로 비춘다. 사용자가 본문을 더하면 드롭다운도
            ; 따라온다.
            ; ★ 따옴표는 변수로 둔다. AHK 문자열 안에서 따옴표를 겹쳐 쓰면 읽을 수
            ;   없고 실제로 한 번 터졌다.
            q := Chr(34)
            srcCol := this._ColumnLetter(this._ColumnIndexIn(spec, list.Sheet, list.Column))
            ; ★ 범위에 한 번에 적는다 - 엑셀이 줄마다 참조를 한 칸씩 내려 준다. 칸마다 적으면 28초가 걸렸다
            ;   (2026-12-16, 엑셀로 내보낼 때마다 새로 만들게 되면서 쟀다).
            if (list.Rows >= 2) {
                ref := "'" . list.Sheet . "'!" . srcCol . "2"
                last := row + list.Rows - 2
                sheet.Range(sheet.Cells.Item(row, col), sheet.Cells.Item(last, col)).Formula :=
                    "=IF(" . ref . "=" . q . q . "," . q . q . "," . ref . ")"
                row := last + 1
            }
            list.HelperColumn := col
            list.HelperRows := row - 1
            col++
        }
        try sheet.Visible := ExcelBridge.XlSheetVeryHidden
        return sheet
    }

    _DefineNames(book, spec) {
        if !spec.HasProp("Lists") || !(spec.Lists is Array)
            return
        helper := spec.HasProp("HelperSheet") ? spec.HelperSheet : "_Lists"
        for list in spec.Lists {
            if !list.HasProp("HelperColumn")
                continue
            letter := this._ColumnLetter(list.HelperColumn)
            ref := "='" . helper . "'!$" . letter . "$1:$" . letter . "$" . list.HelperRows
            try book.Names.Add(list.Name, ref)
        }
    }

    _ApplyDropdowns(book, spec) {
        if !spec.HasProp("Dropdowns") || !(spec.Dropdowns is Array)
            return
        for d in spec.Dropdowns {
            idx := this._ColumnIndexIn(spec, d.Sheet, d.Column)
            if (idx = 0)
                continue                      ; 그 시트에 그 열이 없다 - 건너뛴다
            sheet := this._SheetByName(book, d.Sheet)
            if (sheet = "")
                continue
            try {
                rng := sheet.Range(sheet.Cells.Item(2, idx)
                    , sheet.Cells.Item(d.Rows, idx))
                try rng.Validation.Delete()
                rng.Validation.Add(ExcelBridge.XlValidateList, ExcelBridge.XlValidAlertStop
                    , ExcelBridge.XlBetween, d.Source)
                rng.Validation.IgnoreBlank := true
                rng.Validation.InCellDropdown := true
                ; ★ Strict 가 false 면 **막지 않는다.** 왜 그런지는 WorkbookSchema 에
                ;   적혀 있다 (NONE · [sep] · yes 가 막히면 안 된다).
                rng.Validation.ShowError := d.HasProp("Strict") ? d.Strict : false
            }
        }
    }

    ; ★ 만들 때 한 번 정해지는 출처만 적는다. 마지막 적용 기록은 여기 적지 않는다 -
    ;   그러면 읽어올 때마다 통합문서를 고쳐 써야 하고, "앱은 통합문서를 쓰지 않는다"
    ;   는 약속이 깨진다.
    _WriteProvenance(book, spec) {
        if !spec.HasProp("Provenance") || !(spec.Provenance is Map)
            return
        for key, value in spec.Provenance {
            try book.CustomDocumentProperties.Add(String(key), false, 4, String(value))
        }
    }

    ; 머리글 이름 -> 열 번호 (1부터). 없으면 0.
    ; ★★ 이름으로 찾는다. 번호를 박으면 **사용자 추가 열 때문에 어긋난다** -
    ;    note 나 손으로 넣은 열이 있으면 body_id 가 F열이 아니다.
    _ColumnIndexIn(spec, sheetName, column) {
        for one in spec.Sheets {
            if (StrCompare(String(one.Name), String(sheetName), false) != 0)
                continue
            if !(one.Headers is Array)
                return 0
            for i, h in one.Headers {
                if (StrCompare(String(h), String(column), false) = 0)
                    return i
            }
            return 0
        }
        return 0
    }

    _ColumnLetter(index) {
        n := Integer(index)
        if (n < 1)
            return "A"
        out := ""
        while (n > 0) {
            rem := Mod(n - 1, 26)
            out := Chr(65 + rem) . out
            n := (n - 1 - rem) // 26
        }
        return out
    }

    ; ------------------------------------------------------------------------------
    ; 아래는 안쪽
    ; ------------------------------------------------------------------------------

    ; ★ **새 인스턴스를 만든다.** 사용자가 띄워 둔 엑셀에 붙지 않는다 - 붙으면
    ;   그 분의 설정을 바꾸고, 뒷정리로 Quit 를 부르면 **그 분의 작업을 닫는다.**
    _NewExcel() {
        app := ""
        try {
            app := IsObject(this._factory) ? this._factory.Call() : ComObject("Excel.Application")
        } catch as err {
            ; ★ "엑셀이 안 깔렸습니다" 로 단정하지 않는다. 등록이 깨졌거나 설치가
            ;   망가진 경우도 같은 실패로 온다. 사실만 말한다.
            throw I18n.Err("wb.excelStartFailed", err.Message)
        }
        if !IsObject(app)
            throw I18n.Err("wb.excelNoResponse")

        ; 보이지 않게, 묻지 않게, 매크로는 끄고.
        try app.Visible := false
        try app.DisplayAlerts := false
        try app.EnableEvents := false
        try app.ScreenUpdating := false
        try app.AskToUpdateLinks := false
        try app.AutomationSecurity := ExcelBridge.SecurityForceDisable
        return app
    }

    ; UpdateLinks := 0 (바깥 자료를 가져오지 않는다), ReadOnly := true.
    _OpenReadOnly(app, path) {
        try {
            ; Password를 생략하면 보이지 않는 Excel이 입력을 기다린다.
            ; 이번 열기에만 쓰는 자리표시자로 암호 입력 창을 띄우지 않는다.
            noPassword := Format("OT-{:08X}{:04X}", Random(0, 0x7FFFFFFF), Random(0, 0xFFFF))
            book := app.Workbooks.Open(path, 0, true, , noPassword, , true)
        } catch as err {
            ; 암호 · 손상 · 보호된 보기 · 권한이 전부 여기로 온다. 분류를 지어내지
            ; 않고 원래 오류를 그대로 전한다 - 사람이 그걸 보고 판단한다.
            throw I18n.Err("wb.openFailed", path, err.Message)
        }
        if !IsObject(book)
            throw I18n.Err("wb.openFailedShort", path)
        return book
    }

    _SheetByName(book, name) {
        try {
            count := book.Sheets.Count
        } catch {
            return ""
        }
        i := 1
        while (i <= count) {
            try {
                sheet := book.Sheets.Item(i)
                if (StrCompare(String(sheet.Name), name, false) = 0)
                    return sheet
            }
            i++
        }
        return ""
    }

    ; 시트 하나를 레코드로. 1행이 머리글이고, A1 에서 시작한다.
    _RecordsFrom(sheet, sheetName) {
        lastCol := this._LastHeaderColumn(sheet)
        if (lastCol > 0)
            lastCol := this._LastNamedColumn(sheet, sheetName, lastCol)
        if (lastCol = 0)
            return [[]]                         ; 머리글이 비었다. 위 계층이 막는다
        if (lastCol > ExcelBridge.MaxCols) {
            throw I18n.Err("wb.tooManyCols", lastCol, ExcelBridge.MaxCols)
        }
        lastRow := this._LastDataRow(sheet, lastCol)
        if (lastRow < 1)
            lastRow := 1

        if (lastRow > ExcelBridge.MaxRows) {
            throw I18n.Err("wb.tooManyRows", sheetName, lastRow, ExcelBridge.MaxRows)
        }

        ; ★★ **머리글 없는 칸에 자료가 있으면 거절한다.**
        ;
        ;    범위의 너비를 머리글 행에서 정하므로, 마지막 열의 **제목만 지우고 값을
        ;    남기면** 그 열이 통째로 읽는 범위 밖이 된다. 넘치는 칸 경고도 안 뜬다 -
        ;    애초에 읽지를 않았으니까. 조용히 사라지는 길이라 막는다.
        stray := this._UnnamedDataColumn(sheet, lastCol)
        if (stray > 0) {
            throw I18n.Err("wb.strayColumn", sheetName, this._ColumnLetter(stray))
        }

        rng := ""
        try {
            rng := sheet.Range(sheet.Cells.Item(1, 1), sheet.Cells.Item(lastRow, lastCol))
        } catch as err {
            throw I18n.Err("wb.rangeFailed", sheetName, err.Message)
        }

        ; ★★ 수식은 받지 않는다. `Value2` 는 **계산 결과**를 주므로, 수식을 그대로
        ;    받으면 그 결과가 설정으로 굳는다. 통합문서를 다시 열었을 때 값이 달라져
        ;    있을 수도 있다. 설정은 적어 둔 글자여야 한다.
        ;
        ; ★ `HasFormula` 는 전부 수식이면 참, 하나도 없으면 거짓, **섞여 있으면
        ;   빈 값**을 준다. 그래서 "거짓이 아니면 수식이 있다" 로 본다.
        ;
        ; ★ 실제 엑셀로 확인한 것: 칸이 **텍스트 서식**이면 `=1+1` 을 넣어도 글자로
        ;   남는다 (수식이 되지 않는다). 즉 서식이 1차로 막아 주고, 이 검사는
        ;   서식을 푼 경우를 막는 2차 관문이다.
        ;
        ; ★ 이 검사는 읽기 try **밖**에 둔다. 안에 두면 "시트를 읽지 못했습니다:
        ;   시트에 수식이 있습니다" 처럼 두 겹으로 싸여 읽기 나빠진다.
        this._RefuseFormulas(rng, sheetName)

        ; ★ 한 번에 읽는다. 칸마다 COM 을 부르면 5,000행이면 수만 번이 된다.
        values := ""
        try {
            values := rng.Value2
        } catch as err {
            throw I18n.Err("wb.readSheetFailed", sheetName, err.Message)
        }
        return this._Grid(values, lastRow, lastCol, sheetName)
    }

    ; 머리글 행의 마지막 열. 서식과 무관하게 **값이 있는** 마지막 칸이다.
    ; 시트의 **실제** 끝. 못 물어보면 엑셀의 알려진 한계를 쓴다.
    static SheetColumnCount(sheet) {
        try {
            n := Integer(sheet.Columns.Count)
            if (n > 0)
                return n
        }
        return 16384
    }
    static SheetRowCount(sheet) {
        try {
            n := Integer(sheet.Rows.Count)
            if (n > 0)
                return n
        }
        return 1048576
    }

    ; ★★ 찾기는 **시트의 실제 끝**까지 본다. 상한(MaxCols · MaxRows)까지만 보면 안 된다.
    ;
    ;    상한까지만 보면 300열에 있는 머리글, 100,002행의 값이 **아예 보이지 않는다.**
    ;    그러면 그 열 · 줄이 없는 채로 후보가 만들어지고, 발행은 그 잘린 것을 충실히
    ;    기록한다 - 스냅샷도 복구도 막지 못하는 자료 손실이다.
    ;
    ;    그리고 상한을 넘으면 **조용히 자르지 않고 거절한다.** 전에는 Min() 으로
    ;    깎았는데, 깎는 것이 바로 그 손실이다.
    ;
    ; ★★ 숨긴 열도 센다 (머리글 끝을 End(xlToLeft) 로 찾던 때는 숨긴 열을 건너뛰었다).
    ; ★ COUNTA 는 공백 한 칸 · 길이 0 글자도 값으로 센다. 그래서 이것은 "무언가 있는 끝" 이고,
    ;   진짜 머리글 끝은 _LastNamedColumn 이 글자로 정한다.
    _LastHeaderColumn(sheet) {
        n := ExcelBridge.SheetColumnCount(sheet)
        return ExcelBridge._LastIndex(n, (k) => this._CountA(sheet, 1, k, 1, n))
    }

    ; ★★ 머리글 끝은 **글자가 있는** 마지막 칸이다 - CsvStore.TableFromRecords 와 같은 기준
    ;    (앞뒤 공백 · 탭 · 줄바꿈을 빼고 비어 있지 않은 칸).
    ;    COUNTA 의 끝을 그대로 쓰면, 숨긴 C1 에 공백 한 칸이 있을 때 C 를 머리글로 읽고 C 열 검사를
    ;    건너뛴다. CsvStore 는 C 를 머리글로 치지 않으므로, C5 에만 있는 값은 그 줄째로 버려진다
    ;    (이름 붙은 칸이 다 비어 빈 줄이 된다) - 경고 없이. 기준을 하나로 맞춰 그 길을 닫는다.
    ;
    ; ★ 잘라 내기 **전에** 그 범위의 수식을 본다. 머리글 끝 바로 오른쪽의 `=""` 처럼 COUNTA 는 세지만
    ;   글자는 없는 수식 칸이, 잘려 나간 뒤에는 수식 검사 범위 밖이 되기 때문이다.
    _LastNamedColumn(sheet, sheetName, upTo) {
        values := ""
        rng := ""
        try {
            rng := sheet.Range(sheet.Cells.Item(1, 1), sheet.Cells.Item(1, upTo))
        } catch as err {
            throw I18n.Err("wb.rangeFailed", sheetName, err.Message)
        }
        this._RefuseFormulas(rng, sheetName)
        try {
            values := rng.Value2
        } catch as err {
            throw I18n.Err("wb.readSheetFailed", sheetName, err.Message)
        }
        c := upTo
        while (c >= 1) {
            if (this._Cell(this._At(values, 1, c, upTo = 1, sheetName), sheetName, 1, c) != "")
                return c
            c--
        }
        return 0
    }

    ; 머리글 범위 **밖**에서 2행 이후에 값이 있는 첫 열. 없으면 0.
    ; 1행은 머리글이고, 머리글이 있으면 애초에 범위 안이다.
    ;
    ; ★ 시트의 실제 끝까지 본다 (전에는 UsedRange 와 MaxCols 에서 멈췄다).
    ; ★ 숨긴 열 · 숨긴 줄의 값도 센다.
    _UnnamedDataColumn(sheet, lastCol) {
        n := ExcelBridge.SheetColumnCount(sheet)
        rows := ExcelBridge.SheetRowCount(sheet)
        if (lastCol >= n || rows < 2)
            return 0
        first := lastCol + 1
        return ExcelBridge._FirstIndex(first, n
            , (k) => this._CountA(sheet, 2, first, rows, k))
    }

    ; 자료가 있는 마지막 행. 머리글이 있는 열 **전부**를 함께 센다.
    ; ★ 한 열만 보면 안 된다 - 그 열만 비어 있는 줄이 있으면 뒤가 잘린다.
    ; ★★ 숨긴 줄 · 필터로 숨은 줄 · 접은 그룹의 줄도 센다. End(xlUp) 로 찾던 때는
    ;    필터로 숨긴 아래 줄을 건너뛰어, [읽어오기] 가 그 줄들을 **지운 것**으로 잡았다.
    _LastDataRow(sheet, lastCol) {
        rows := ExcelBridge.SheetRowCount(sheet)
        r := ExcelBridge._LastIndex(rows, (k) => this._CountA(sheet, k, 1, rows, lastCol))
        return (r < 1) ? 1 : r
    }

    ; 사각형 (r1, c1)-(r2, c2) 안에 값이 있는 칸 수. 숨김 · 필터 · 시트 보호와 무관하다.
    ; ★ 못 세면 **거절한다.** 못 센 것을 0 으로 치면 그 뒤가 조용히 잘린다.
    _CountA(sheet, r1, c1, r2, c2) {
        try {
            rng := sheet.Range(sheet.Cells.Item(r1, c1), sheet.Cells.Item(r2, c2))
            return Integer(sheet.Application.WorksheetFunction.CountA(rng))
        } catch as err {
            name := ""
            try name := String(sheet.Name)
            throw I18n.Err("wb.rangeFailed", name, err.Message)
        }
    }

    ; 1..hi 에서 값이 있는 마지막 자리. 없으면 0.
    ; countFrom(k) = k 번째 자리부터 hi 까지의 값 개수 (k 가 커질수록 줄어든다).
    static _LastIndex(hi, countFrom) {
        if (hi < 1 || countFrom(1) = 0)
            return 0
        lo := 1
        while (lo < hi) {
            mid := (lo + hi + 1) // 2
            if (countFrom(mid) > 0)
                lo := mid
            else
                hi := mid - 1
        }
        return lo
    }

    ; lo..hi 에서 값이 있는 첫 자리. 없으면 0.
    ; countTo(k) = lo 부터 k 번째 자리까지의 값 개수 (k 가 커질수록 늘어난다).
    static _FirstIndex(lo, hi, countTo) {
        if (lo > hi || countTo(hi) = 0)
            return 0
        while (lo < hi) {
            mid := (lo + hi) // 2
            if (countTo(mid) > 0)
                hi := mid
            else
                lo := mid + 1
        }
        return lo
    }

    ; COM 의 2차원 값 덩어리(또는 가짜의 중첩 배열, 또는 한 칸이면 값 하나)를
    ; 레코드 배열로 바꾼다. 모든 칸은 **글자**로 다듬는다.
    _Grid(values, lastRow, lastCol, sheetName := "") {
        out := []
        single := (lastRow = 1 && lastCol = 1)
        r := 1
        while (r <= lastRow) {
            row := []
            c := 1
            while (c <= lastCol) {
                row.Push(this._Cell(this._At(values, r, c, single, sheetName), sheetName, r, c))
                c++
            }
            out.Push(row)
            r++
        }
        return out
    }

    ; 범위에 수식이 하나라도 있으면 거절한다.
    ; ★ `HasFormula` 는 전부 수식이면 참, 하나도 없으면 거짓, **섞여 있으면 빈 값**을 준다.
    ;   그래서 "거짓이 아니면 수식이 있다" 로 본다.
    ; ★★ 묻기가 **실패하면 거절한다.** 전에는 실패를 삼키고 "수식 없음" 으로 쳐서, 값 읽기만 되면
    ;    수식으로 계산된 주소가 고정값으로 들어갈 수 있었다.
    _RefuseFormulas(rng, sheetName) {
        hasFormula := false
        try {
            hasFormula := rng.HasFormula
        } catch as err {
            throw I18n.Err("wb.readSheetFailed", sheetName, err.Message)
        }
        if (hasFormula != false && hasFormula != 0) {
            throw I18n.Err("wb.hasFormula", sheetName)
        }
    }

    ; 값 덩어리의 (r, c) 칸.
    ;   진짜 엑셀: 2차원 SafeArray(ComObjArray) - values[r, c]. 한 칸 범위면 값 하나.
    ;   시험의 가짜: 중첩 배열 - values[r][c].
    ; ★★ 못 읽으면 **거절한다.** 전에는 두 방법이 다 실패하면 빈 칸으로 넘겨서, 주소가 있던 칸이
    ;    조용히 비고 그 주소를 지운 후보가 만들어질 수 있었다.
    _At(values, r, c, single, sheetName) {
        try {
            if (values is ComObjArray)
                return values[r, c]
            if (values is Array)
                return values[r][c]
        } catch as err {
            throw I18n.Err("wb.readSheetFailed", sheetName, err.Message)
        }
        if single
            return values
        throw I18n.Err("wb.readSheetFailed", sheetName
            , "R" . r . "C" . c . " (" . Type(values) . ")")
    }

    ; ★ 칸 하나를 글자로.
    ;
    ;   `.Value2` 는 날짜를 **숫자**로 준다. `.Text` 는 쓰지 않는다 - 보이는 것을
    ;   주므로 열 너비에 따라 빈 값이나 `###` 이 온다 (이 세션에서 실제로 당했다).
    ;
    ;   여기서는 **되살리지 않는다.** 엑셀이 이미 날짜로 바꿔 버린 값은 원래 글자를
    ;   알 수 없고, 추측해서 고치면 더 나쁘다. 글자로 만들어 넘기고, 그것이 그 열에
    ;   맞는 값인지는 위 계층의 검증이 본다.
    _Cell(raw, sheetName, row, col) {
        ; 값 붙여넣기로 남은 #N/A 등의 오류 값도 수식 없이 들어올 수 있다.
        if IsObject(raw)
            throw I18n.Err("wb.cellValueError", sheetName, this._ColumnLetter(col) . row)
        ; Excel 숫자의 유효 자릿수(15자리) 안에서 정수는 끝에 .0을 붙이지 않는다.
        if (raw is Float && Abs(raw) < 1e15 && raw = Floor(raw))
            return String(Integer(raw))
        return Trim(String(raw), " `t`r`n")
    }

    ; 뒷정리. 안쪽에서 바깥쪽으로, 하나가 실패해도 다음을 시도한다.
    ; ★ 원래 실패를 뒷정리 실패로 덮지 않는다 (그래서 전부 try 로 감싼다).
    _TearDown(app, book) {
        if IsObject(book) {
            try book.Close(false)
        }
        if IsObject(app) {
            try app.Quit()
        }
    }
}
