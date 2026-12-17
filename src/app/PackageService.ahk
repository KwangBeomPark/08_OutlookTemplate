#Requires AutoHotkey v2.0

; ==============================================================================
; app/PackageService.ahk - 공유 파일 (.otset) ↔ 설정 한 벌
;
; 계층: L2 응용. 화면을 모른다. 디스크의 설정은 건드리지 않는다 - 쓰는 것은 SettingsPublisher 뿐이다.
;
; 내 설정을 다른 사람에게 줄 때 쓰는 **한 파일**이다. 표 네 장과, 본문 목록이 가리키는 HTML 을 담는다.
; 이 PC 설정(settings.ini) · 자동 백업 · 쓰이지 않는 HTML 은 담지 않는다.
;
; 모양 (UTF-8, 줄 끝은 LF, 칸은 탭):
;     OutlookTemplate-settings <탭> 1
;     file <탭> menus_current.tsv <탭> 바이트 수 <탭> SHA-256
;     (그 바이트들)
;     ...
;     end <탭> 파일 수
;
; ★ 조금이라도 어긋나면 **통째로** 거절한다 (길이 · 지문 · 모르는 이름 · 겹친 이름 · 빠진 표). 메신저나 편집기가
;   줄 끝을 바꿔 놓은 파일을 짐작으로 읽으면 엉뚱한 사람에게 메일이 간다.
; ★ zip 을 쓰지 않는 까닭은 설계 문서(docs/design/menu-editor.md §3.5)에 있다.
; ==============================================================================

class PackageService {
    static Magic := "OutlookTemplate-settings"
    static Version := "1"
    static BodiesPrefix := "bodies\"
    static MaxBytes := 64 * 1024 * 1024            ; 읽을 때 통째로 메모리에 올린다. 만들 때도 같은 한계를 지킨다

    ; ------------------------------------------------------------------------------
    ; 설정 -> 파일.  { Ok: true, Path } | { Ok: false, Problem }
    ; ------------------------------------------------------------------------------
    Create(parts, dataDir, path, useLang) {
        try {
            files := []
            for one in WorkbookSchema.Sheets {
                rows := parts.%WorkbookService._PartKeyFor(one.Sheet)%
                lines := []
                for item in rows
                    lines.Push(RowMapper.Dehydrate(item, one.Class))
                files.Push({ Rel: one.Class.TableName
                    , Text: CsvStore.BuildTableText(WorkbookSchema.HeadersFor(one.Class, rows), lines) })
            }
            files.Push(this._BodyFiles(parts.Bodies, dataDir)*)
            buf := PackageService.Encode(files)
            if (buf.Size > PackageService.MaxBytes)
                throw I18n.Err("wb.pkgTooBig", PackageService.MaxBytes // 1048576)
            CsvStore.WriteBytesAtomic(path, buf)
        } catch as err {
            return { Ok: false, Problem: useLang.Tr("wb.pkgCreateFailed", useLang.ErrText(err)) }
        }
        return { Ok: true, Path: path }
    }

    ; 본문 목록이 가리키는 HTML 들 [{ Rel, Text }]. 전달할 때 읽는 바로 그 파일을 담는다.
    ; 꺼 둔 본문은 파일이 없거나 HTML 이 아니면 건너뛴다.
    _BodyFiles(bodies, dataDir) {
        out := []
        seen := Map()
        for bod in bodies {
            found := ""
            for p in BodyTemplate.PathCandidates(dataDir, bod.FileName) {
                if CsvStore.IsRegularFile(p) {
                    found := p
                    break
                }
            }
            rel := PackageService.BodyPath(bod.FileName)
            if (found = "" || rel = "") {
                if !bod.IsEnabled
                    continue
                if (found = "")
                    throw I18n.Err("wb.pkgNoBody", bod.BodyId, bod.FileName)
                throw I18n.Err("wb.pkgNotHtml", bod.BodyId, bod.FileName)
            }
            text := CsvStore.ReadText(found)
            key := BodyTemplate.PathKey(rel)
            if !seen.Has(key) {
                seen[key] := text
                out.Push({ Rel: rel, Text: text })
            } else if (seen[key] !== text) {
                ; a.html 과 bodies\a.html 이 이 PC 에서는 다른 파일이다 - 하나를 조용히 버리지 않는다
                throw I18n.Err("wb.pkgSameName", rel)
            }
        }
        return out
    }

    ; file_name 이 공유 파일 안에서 갖는 이름: 언제나 bodies\ 아래의 .htm · .html. 담을 수 없는 이름이면 "".
    static BodyPath(fileName) {
        if !BodyTemplate.IsSafeRelative(fileName)
            return ""
        rel := BodyTemplate.NormalizeRelative(Trim(String(fileName)))
        if !RegExMatch(rel, "i)[^\\]\.html?$")
            return ""
        prefix := PackageService.BodiesPrefix
        return (BodyTemplate.PathKey(SubStr(rel, 1, StrLen(prefix)) . "x") == "BODIES\X") ? rel : prefix . rel
    }

    static _IsOurName(rel) {
        for sheet in WorkbookSchema.Sheets {
            if (rel == sheet.Class.TableName)
                return true
        }
        return rel != "" && PackageService.BodyPath(rel) == rel
    }

    ; ------------------------------------------------------------------------------
    ; 파일 -> 후보. 아무것도 쓰지 않는다.
    ;   { Ok: true, Parts, Fingerprint, Html: [{ BodyId, FileName, Text }] } | { Ok: false, Problem }
    ; ------------------------------------------------------------------------------
    ReadCandidate(path, useLang) {
        try {
            if !CsvStore.IsRegularFile(path)
                throw I18n.Err("wb.pkgMissing", path)
            PackageService._CheckFirstLine(path)          ; 이름만 바꾼 큰 파일을 통째로 읽지 않게
            buf := CsvStore.ReadBytes(path)
            got := this._Open(PackageService.Decode(buf), useLang)
            return { Ok: true, Parts: got.Parts, Html: got.Html, Fingerprint: FileHasher.Sha256Of(buf) }
        } catch as err {
            return { Ok: false, Problem: useLang.ErrText(err) }
        }
    }

    _Open(files, useLang) {
        texts := Map()
        for one in files {
            key := BodyTemplate.PathKey(one.Rel)
            ; 이름은 앱이 적는 글자 그대로여야 한다 - "..\menus_current.tsv" 처럼 다듬으면 같아지는 것도 받지 않는다
            if (texts.Has(key) || !PackageService._IsOurName(one.Rel))
                throw I18n.Err("wb.pkgDamaged")
            texts[key] := one.Text
        }
        parts := { Levels: [], Menus: [], Groups: [], Bodies: [], Warnings: [] }
        menuHeaders := []
        used := Map()
        for sheet in WorkbookSchema.Sheets {
            name := sheet.Class.TableName
            key := BodyTemplate.PathKey(name)
            if !texts.Has(key)
                throw I18n.Err("wb.pkgDamaged")
            used[key] := true
            table := CsvStore.ParseTable(texts[key], "`t", name)
            table.Path := name
            res := RowMapper.HydrateAll(sheet.Class, table, useLang)
            if res.Errors.Length
                throw I18n.Err("wb.pkgTableBad", name, "`n  - " . res.Errors[1])
            parts.%WorkbookService._PartKeyFor(sheet.Sheet)% := res.Rows
            if (sheet.Class = MenuRow)
                menuHeaders := table.Headers
        }
        mig := RecipientMigration.Normalize(parts, menuHeaders, useLang)
        if !mig.Ok
            throw I18n.Err("wb.pkgTableBad", MenuRow.TableName, "`n  - " . mig.Problem)
        parts := mig.Parts
        if !parts.HasProp("Warnings")
            parts.Warnings := []

        html := []
        for bod in parts.Bodies {
            rel := PackageService.BodyPath(bod.FileName)
            key := (rel = "") ? "" : BodyTemplate.PathKey(rel)
            if (key != "" && texts.Has(key)) {
                used[key] := true
                html.Push({ BodyId: bod.BodyId, FileName: bod.FileName, Text: texts[key] })
            } else if bod.IsEnabled {
                throw I18n.Err("wb.pkgNoBody", bod.BodyId, bod.FileName)
            }
        }
        if (used.Count != texts.Count)                    ; 앱이 담지 않는 것이 들어 있다
            throw I18n.Err("wb.pkgDamaged")
        return { Parts: parts, Html: html }
    }

    ; ------------------------------------------------------------------------------
    ; 모양 (바이트)
    ; ------------------------------------------------------------------------------
    static Encode(files) {
        chunks := [PackageService._Bytes(PackageService.Magic . "`t" . PackageService.Version . "`n")]
        for one in files {
            body := PackageService._Bytes(one.Text)
            chunks.Push(PackageService._Bytes("file`t" . one.Rel . "`t" . body.Size . "`t" . FileHasher.Sha256Of(body) . "`n"))
            chunks.Push(body)
            chunks.Push(PackageService._Bytes("`n"))
        }
        chunks.Push(PackageService._Bytes("end`t" . files.Length . "`n"))
        total := 0
        for c in chunks
            total += c.Size
        out := Buffer(total, 0)
        pos := 0
        for c in chunks {
            if c.Size
                DllCall("RtlMoveMemory", "Ptr", out.Ptr + pos, "Ptr", c, "UPtr", c.Size)
            pos += c.Size
        }
        return out
    }

    ; [{ Rel, Text }]. 어긋나면 던진다.
    static Decode(buf) {
        pos := CsvStore.HasUtf8Bom(buf) ? 3 : 0
        PackageService._CheckHead(PackageService._NextLine(buf, &pos))
        files := []
        loop {
            cells := StrSplit(PackageService._NextLine(buf, &pos), "`t")
            if (cells.Length = 2 && cells[1] == "end") {
                if !(cells[2] == String(files.Length) && pos = buf.Size)
                    throw I18n.Err("wb.pkgDamaged")
                return files
            }
            if !(cells.Length = 4 && cells[1] == "file" && RegExMatch(cells[3], "^\d{1,9}$"))
                throw I18n.Err("wb.pkgDamaged")
            size := Integer(cells[3])
            if (pos + size >= buf.Size || NumGet(buf, pos + size, "UChar") != 10)
                throw I18n.Err("wb.pkgDamaged")
            body := Buffer(size, 0)
            if size
                DllCall("RtlMoveMemory", "Ptr", body, "Ptr", buf.Ptr + pos, "UPtr", size)
            if !(FileHasher.Sha256Of(body) == cells[4])
                throw I18n.Err("wb.pkgDamaged")
            files.Push({ Rel: cells[2], Text: PackageService._Text(body) })
            pos += size + 1
        }
    }

    static _CheckFirstLine(path) {
        f := FileOpen(path, "r")
        if !f
            throw I18n.Err("data.csvCantOpen", path)
        head := Buffer(128, 0)
        try {
            whole := f.Length
            f.Pos := 0
            size := f.RawRead(head, head.Size)
        } finally {
            f.Close()
        }
        head.Size := size
        pos := CsvStore.HasUtf8Bom(head) ? 3 : 0
        line := ""
        try line := PackageService._NextLine(head, &pos)
        PackageService._CheckHead(line)
        if (whole > PackageService.MaxBytes)
            throw I18n.Err("wb.pkgTooBig", PackageService.MaxBytes // 1048576)
    }

    static _CheckHead(line) {
        cells := StrSplit(line, "`t")
        if !(cells.Length >= 2 && cells[1] == PackageService.Magic)
            throw I18n.Err("wb.pkgNotOurs")
        if (RegExMatch(cells[2], "^[1-9]\d{0,8}$") && Integer(cells[2]) > Integer(PackageService.Version))
            throw I18n.Err("wb.pkgNewer")
        if !(cells.Length = 2 && cells[2] == PackageService.Version)
            throw I18n.Err("wb.pkgDamaged")
    }

    ; pos 부터 LF 앞까지의 글자. 줄이 끝나지 않거나 터무니없이 길면 던진다.
    static _NextLine(buf, &pos) {
        i := pos
        stop := Min(buf.Size, pos + 4096)
        while (i < stop && NumGet(buf, i, "UChar") != 10)
            i++
        if (i >= stop)
            throw I18n.Err("wb.pkgDamaged")
        raw := Buffer(i - pos)
        if raw.Size
            DllCall("RtlMoveMemory", "Ptr", raw, "Ptr", buf.Ptr + pos, "UPtr", raw.Size)
        line := PackageService._Text(raw)
        pos := i + 1
        return line
    }

    static _Bytes(text) {
        size := StrPut(text, "UTF-8") - 1
        buf := Buffer(size, 0)
        if size
            StrPut(text, buf, size, "UTF-8")
        return buf
    }

    static _Text(buf) {
        if !buf.Size
            return ""
        ; MB_ERR_INVALID_CHARS: UTF-8 이 아니면 0 이다
        if !DllCall("MultiByteToWideChar", "UInt", 65001, "UInt", 8, "Ptr", buf, "Int", buf.Size, "Ptr", 0, "Int", 0)
            throw I18n.Err("wb.pkgDamaged")
        text := StrGet(buf, buf.Size, "UTF-8")
        if (StrPut(text, "UTF-8") - 1 != buf.Size)    ; 안에 든 0 에서 글이 잘렸다
            throw I18n.Err("wb.pkgDamaged")
        return text
    }
}
