#Requires AutoHotkey v2.0

; ==============================================================================
; src/domain/TableDiff.ahk
; L1 순수 도메인: 두 설정을 비교해 **무엇이 달라졌는지** 사람 말로 적어 준다.
;
; 왜 이것이 필요한가
; ---------------------------------------------------------------------------
; 설정을 바깥에서 고치는 길이 두 개 생긴다.
;   1. 엑셀로 열어 고치고 저장한 뒤 다시 불러오기
;   2. 스냅샷 한 벌로 되돌리기
;
; 둘 다 "불러왔습니다" 만 말하면 위험하다. 엑셀은 시키지 않은 일을 한다
; (셀 서식, 자동 변환, 인코딩) 그리고 백업은 **언제 것인지** 로는 내용을 알 수 없다.
; 사용자가 받아들이기 전에 바뀌는 줄을 눈으로 보게 하는 것이 이 파일의 전부다.
;
; 계약 (ARCHITECTURE.md §2.1)
;   - #Include 하지 않는다. 파일 · GUI · OS 를 부르지 않는다
;   - 입력을 바꾸지 않는다. 읽고 새 목록을 만들어 돌려준다
;   - 행을 **키로 짝지어** 비교한다. 순서가 바뀐 것과 내용이 바뀐 것을 구별해야 한다
;
; 쓰는 쪽: src/ui/SettingsWindow.ahk (엑셀 다시 불러오기 · 백업 되돌리기)
; ==============================================================================

class TableDiff {
    ; 화면에 보여줄 열 이름. 영어 열 이름을 그대로 띄우면 비 IT 팀원이 읽지 못한다.
    ; (열 이름 -> StringsDomain 키. 글자는 표에 있다)
    static ColumnLabels := Map(
        "seq", "dom.colSeq",
        "level_name", "dom.colLevelName",
        "level1", "dom.colLevel1",
        "level2", "dom.colLevel2",
        "to_groups", "dom.colToGroups",
        "cc_groups", "dom.colCcGroups",
        "body_id", "dom.colBodyId",
        "action", "dom.colAction",
        "target", "dom.colTarget",
        "enabled", "dom.colEnabled",
        "note", "dom.colNote",
        "group_id", "dom.colGroupId",
        "email", "dom.colEmail",
        "person_name", "dom.colName",
        "body_name", "dom.colName",
        "file_name", "dom.colFileName",
        "description", "dom.colDescription"
    )

    static TableLabels := Map(
        "levels", "dom.tblLevels",
        "menus", "dom.tblMenus",
        "groups", "dom.tblGroups",
        "bodies", "dom.tblBodies"
    )

    ; 언어를 안 주면 한국어 (예전 부르는 곳 · 시험은 그대로 한국어를 받는다)
    static _L(useLang) {
        return IsObject(useLang) ? useLang : Lang("ko")
    }

    static ColumnLabel(col, useLang := "") {
        c := Trim(col)
        return TableDiff.ColumnLabels.Has(c) ? TableDiff._L(useLang).Tr(TableDiff.ColumnLabels[c]) : c
    }

    static TableLabel(name, useLang := "") {
        return TableDiff.TableLabels.Has(name) ? TableDiff._L(useLang).Tr(TableDiff.TableLabels[name]) : name
    }

    ; --------------------------------------------------------------------------
    ; 두 설정을 비교한다.
    ;   before / after: { Levels, Menus, Groups, Bodies }  (Repository.Parts 모양)
    ;
    ; 돌려주는 값:
    ;   { HasChanges, Added[], Removed[], Changed[], Moved, Summary, Lines[], Flags[] }
    ;     Added/Removed:  { Table, Key, Label }
    ;     Changed:        { Table, Key, Label, Fields: [{ Column, From, To }] }
    ;     Moved:          키는 같지만 순서가 달라진 표 이름 목록
    ;     Lines:          화면에 그대로 뿌릴 줄 목록
    ;     Flags:          "이건 실수로 보입니다" 수준의 경고 (빈 수신자, 깨진 이메일 등)
    ; --------------------------------------------------------------------------
    static Compare(before, after, useLang := "") {
        ul := TableDiff._L(useLang)
        out := {
            HasChanges: false,
            Added: [], Removed: [], Changed: [], Moved: [],
            Summary: "", Lines: [], Flags: []
        }

        jobs := [
            { Name: "levels", Cls: ApprovalLevel, A: TableDiff._Rows(before, "Levels"), B: TableDiff._Rows(after, "Levels") },
            { Name: "menus", Cls: MenuRow, A: TableDiff._Rows(before, "Menus"), B: TableDiff._Rows(after, "Menus") },
            { Name: "groups", Cls: RecipientEntry, A: TableDiff._Rows(before, "Groups"), B: TableDiff._Rows(after, "Groups") },
            { Name: "bodies", Cls: BodyTemplate, A: TableDiff._Rows(before, "Bodies"), B: TableDiff._Rows(after, "Bodies") }
        ]

        for job in jobs
            TableDiff._CompareTable(job, out, ul)

        out.HasChanges := (out.Added.Length > 0 || out.Removed.Length > 0
            || out.Changed.Length > 0 || out.Moved.Length > 0)
        out.Summary := TableDiff._Summarize(out, ul)
        out.Lines := TableDiff._BuildLines(out, ul)
        return out
    }

    ; 한 표를 비교한다.
    static _CompareTable(job, out, ul) {
        keysA := TableDiff._KeyedRows(job.A, job.Name)
        keysB := TableDiff._KeyedRows(job.B, job.Name)

        ; 없어진 행 (앞에만 있다)
        for key, entA in keysA.Map {
            if !keysB.Map.Has(key) {
                out.Removed.Push({ Table: job.Name, Key: key,
                    Label: TableDiff._Describe(job.Name, entA.Row, ul) })
            }
        }

        ; 새로 생긴 행 (뒤에만 있다)
        for key, entB in keysB.Map {
            if !keysA.Map.Has(key) {
                out.Added.Push({ Table: job.Name, Key: key,
                    Label: TableDiff._Describe(job.Name, entB.Row, ul) })
                TableDiff._FlagRow(job.Name, entB.Row, out, ul)
            }
        }

        ; 양쪽에 있는 행: 칸별로 비교
        for key, entA in keysA.Map {
            if !keysB.Map.Has(key)
                continue
            entB := keysB.Map[key]
            fields := TableDiff._FieldDiff(entA.Row, entB.Row, job.Cls)
            if (fields.Length > 0) {
                out.Changed.Push({ Table: job.Name, Key: key,
                    Label: TableDiff._Describe(job.Name, entB.Row, ul), Fields: fields })
                TableDiff._FlagRow(job.Name, entB.Row, out, ul)
            }
        }

        ; 순서만 달라졌는가. 메뉴에서는 순서가 곧 화면 순서라 내용 변화만큼 중요하다.
        if (TableDiff._SameKeySet(keysA, keysB) && !TableDiff._SameKeyOrder(keysA, keysB))
            out.Moved.Push(job.Name)
    }

    ; 행 하나의 칸별 차이. 추가 열(ExtraColumns)도 비교한다 — 손으로 넣은 메모가
    ; 엑셀에서 사라지는 것도 변화다.
    static _FieldDiff(rowA, rowB, cls) {
        mapA := RowMapper.Dehydrate(rowA, cls)
        mapB := RowMapper.Dehydrate(rowB, cls)

        cols := []
        seen := Map()
        seen.CaseSense := "Off"
        for field in cls.Schema {
            cols.Push(field.col)
            seen[field.col] := true
        }
        for col, _ in mapA {
            if !seen.Has(col) {
                seen[col] := true
                cols.Push(col)
            }
        }
        for col, _ in mapB {
            if !seen.Has(col) {
                seen[col] := true
                cols.Push(col)
            }
        }

        out := []
        for col in cols {
            va := Trim(mapA.Has(col) ? mapA[col] : "")
            vb := Trim(mapB.Has(col) ? mapB[col] : "")
            if (va == vb)
                continue
            out.Push({ Column: col, From: va, To: vb })
        }
        return out
    }

    ; --------------------------------------------------------------------------
    ; 행을 짝지을 키
    ;   levels  seq
    ;   menus   seq | level1 | level2  (+ 같은 것이 여러 개면 몇 번째인지)
    ;   groups  group_id | email
    ;   bodies  body_id
    ;
    ; 구분선은 같은 (seq, level1, [sep]) 이 여러 번 나오므로 몇 번째인지를 붙인다.
    ; 그래야 구분선 하나를 지운 것이 "전부 바뀜" 으로 보이지 않는다.
    ; --------------------------------------------------------------------------
    static _KeyedRows(rows, tableName) {
        m := Map()
        m.CaseSense := "Off"
        order := []
        dupes := Map()
        dupes.CaseSense := "Off"

        for row in rows {
            base := TableDiff._BaseKey(tableName, row)
            n := dupes.Has(base) ? dupes[base] + 1 : 1
            dupes[base] := n
            ; ★ 몇 번째인지를 붙이는 글자는 칸 값에 나올 수 없는 제어문자(Chr(31))다. " #2" 처럼 사람이 쓸 수 있는
            ;   글자를 쓰면 진짜 키("Review #2")와 겹쳐 한 행이 다른 행을 덮어쓰고 변경이 사라진다.
            ;   (이 키는 짝짓기에만 쓰고 화면에는 나오지 않는다 - 화면은 Label 이다.)
            key := (n = 1) ? base : (base . Chr(31) . n)
            while (n > 1 && m.Has(key))
                key .= Chr(31)
            m[key] := { Row: row }
            order.Push(key)
        }
        return { Map: m, Order: order }
    }

    static _BaseKey(tableName, row) {
        if (tableName = "levels")
            return "seq=" . String(row.Seq)
        if (tableName = "menus")
            return String(row.Seq) . "||" . Trim(row.Level1) . "||" . Trim(row.Level2)
        if (tableName = "groups")
            return Trim(row.GroupId) . "||" . StrLower(Trim(row.Email))
        return Trim(row.BodyId)
    }

    static _SameKeySet(a, b) {
        if (a.Order.Length != b.Order.Length)
            return false
        for key, _ in a.Map {
            if !b.Map.Has(key)
                return false
        }
        return true
    }

    static _SameKeyOrder(a, b) {
        if (a.Order.Length != b.Order.Length)
            return false
        for i, key in a.Order {
            if (key != b.Order[i])
                return false
        }
        return true
    }

    ; --------------------------------------------------------------------------
    ; 사람이 읽는 줄
    ; --------------------------------------------------------------------------
    static _Describe(tableName, row, ul) {
        if (tableName = "levels")
            return ul.Tr("dom.descPress", String(row.Seq)) . " - " . row.Name
        if (tableName = "menus") {
            press := ul.Tr("dom.descPress", String(row.Seq))
            if (row.IsGroupSeparator)
                return press . " · ---- " . ul.Tr("dom.descSep") . " ----"
            if (row.IsItemSeparator)
                return press . " · " . row.Level1 . " > ---- " . ul.Tr("dom.descSep") . " ----"
            return press . " · " . row.Level1 . " > " . row.Level2
        }
        if (tableName = "groups") {
            who := Trim(row.PersonName)
            return Trim(row.GroupId) . " / " . Trim(row.Email)
                . ((who != "") ? " (" . who . ")" : "")
        }
        return Trim(row.BodyId) . (Trim(row.Name) != "" ? " - " . Trim(row.Name) : "")
    }

    static _Summarize(out, ul) {
        counts := Map()
        counts.CaseSense := "Off"
        for name in ["levels", "menus", "groups", "bodies"]
            counts[name] := { Add: 0, Del: 0, Mod: 0 }

        for e in out.Added
            counts[e.Table].Add++
        for e in out.Removed
            counts[e.Table].Del++
        for e in out.Changed
            counts[e.Table].Mod++

        parts := []
        for name in ["levels", "menus", "groups", "bodies"] {
            c := counts[name]
            if (c.Add = 0 && c.Del = 0 && c.Mod = 0)
                continue
            bits := []
            if (c.Add > 0)
                bits.Push(ul.Tr("dom.sumAdd", c.Add))
            if (c.Del > 0)
                bits.Push(ul.Tr("dom.sumDel", c.Del))
            if (c.Mod > 0)
                bits.Push(ul.Tr("dom.sumMod", c.Mod))
            txt := ""
            for b in bits
                txt .= (txt = "" ? "" : " · ") . b
            parts.Push(TableDiff.TableLabel(name, ul) . " " . txt)
        }

        for name in out.Moved
            parts.Push(ul.Tr("dom.sumMoved", TableDiff.TableLabel(name, ul)))

        if (parts.Length = 0)
            return ul.Tr("dom.sumNone")
        joined := ""
        for p in parts
            joined .= (joined = "" ? "" : "   |   ") . p
        return joined
    }

    static _BuildLines(out, ul) {
        lines := []
        if (out.Removed.Length > 0) {
            lines.Push(ul.Tr("dom.hdrRemoved"))
            for e in out.Removed
                lines.Push("  - " . TableDiff.TableLabel(e.Table, ul) . "  " . e.Label)
            lines.Push("")
        }
        if (out.Added.Length > 0) {
            lines.Push(ul.Tr("dom.hdrAdded"))
            for e in out.Added
                lines.Push("  + " . TableDiff.TableLabel(e.Table, ul) . "  " . e.Label)
            lines.Push("")
        }
        if (out.Changed.Length > 0) {
            lines.Push(ul.Tr("dom.hdrChanged"))
            for e in out.Changed {
                lines.Push("  ~ " . TableDiff.TableLabel(e.Table, ul) . "  " . e.Label)
                for f in e.Fields {
                    lines.Push("      " . TableDiff.ColumnLabel(f.Column, ul) . ": "
                        . TableDiff._Show(f.From, ul) . "  ->  " . TableDiff._Show(f.To, ul))
                }
            }
            lines.Push("")
        }
        if (out.Moved.Length > 0) {
            for name in out.Moved
                lines.Push(ul.Tr("dom.hdrMoved", TableDiff.TableLabel(name, ul)))
            lines.Push("  " . ul.Tr("dom.moveNote"))
            lines.Push("")
        }
        if (out.Flags.Length > 0) {
            lines.Push(ul.Tr("dom.hdrFlags"))
            for f in out.Flags
                lines.Push("  ! " . f)
            lines.Push("")
        }
        if (lines.Length = 0)
            lines.Push(ul.Tr("dom.sumNone"))
        return lines
    }

    static _Show(value, ul) {
        v := Trim(value)
        return (v = "") ? ul.Tr("dom.showEmpty") : v
    }

    ; --------------------------------------------------------------------------
    ; "이건 실수로 보입니다" — 검증이 막는 것과 별개로, 사람이 바로 알아볼 신호
    ;
    ; 검증(Catalog.Validate)은 저장을 막는다. 여기서 보는 것은 **막히지는 않지만
    ; 거의 틀림없이 의도가 아닌 것**이다. 엑셀이 조용히 하는 일이 주로 여기 걸린다.
    ; --------------------------------------------------------------------------
    static _FlagRow(tableName, row, out, ul) {
        if (tableName = "groups") {
            if (!row.IsValidEmail)
                out.Flags.Push(ul.Tr("dom.flagEmail", Trim(row.GroupId), Trim(row.Email)))
            if (RegExMatch(Trim(row.Email), "^['=+]"))
                out.Flags.Push(ul.Tr("dom.flagExcelPrefix", Trim(row.Email)))
            return
        }
        if (tableName = "menus") {
            if (row.IsSeparator)
                return
            if (row.IsEnabled && row.IsForward && Trim(row.ToGroups) = "")
                out.Flags.Push(ul.Tr("dom.flagFwdNoTo", TableDiff._Describe("menus", row, ul)))
            if (!row.IsForward && Trim(row.ToGroups) != "")
                out.Flags.Push(ul.Tr("dom.flagNoFwdTo", TableDiff._Describe("menus", row, ul)))
            if (!ModelUtil.IsPositiveInteger(Trim(row.Seq)))
                out.Flags.Push(ul.Tr("dom.flagSeq", Trim(row.Seq)))
            return
        }
        if (tableName = "bodies") {
            if (!row.IsSafeRelativePath)
                out.Flags.Push(Trim(row.FileName) = ""
                    ? ul.Tr("dom.flagFileEmpty", Trim(row.BodyId))
                    : ul.Tr("dom.flagFileOutside", Trim(row.FileName)))
            return
        }
    }

    static _Rows(parts, name) {
        if (!IsObject(parts))
            return []
        try {
            v := parts.%name%
            return (v is Array) ? v : []
        }
        return []
    }
}
