#Requires AutoHotkey v2.0

; ==============================================================================
; domain/RecipientMigration.ahk - 옛 모양 메뉴 표의 주소를 주소 칸으로 옮긴다
;
; 계층: L1 순수 도메인. 파일 · GUI · OS 를 부르지 않는다. #Include 하지 않는다.
;
; 왜 있나 (docs/design/menu-editor.md §3.3)
;   1.5.0 까지 받는 사람은 칸 둘(to_groups · cc_groups)이었고, 한 칸에 그룹 이름과 실제 주소를
;   섞어 썼다. 1.5.1 부터 칸이 넷이다 - 그룹 이름은 *_groups, 주소는 *_emails.
;   옛 자료(설정 폴더의 tsv · 옛 통합문서 · 자동 백업)를 읽을 때 **받는 사람이 하나도 바뀌지 않게**
;   주소만 같은 줄의 주소 칸으로 옮긴다.
;
; 규칙
;   - **모양은 머리글로 가린다** (FormatOf). to_emails · cc_emails 가 둘 다 있으면 새 모양(2),
;     둘 다 없으면 옛 모양(1), 하나만 있으면 거절한다 - 빠진 열이 빈칸으로 읽혀 참조 주소만
;     조용히 사라지는 일을 막는다.
;   - **옛 모양 표만** 옮긴다. 새 모양 표의 그룹 칸에 있는 주소는 옮기지 않는다 - 검증이 틀림으로
;     알린다 (새 엑셀에서 잘못 적은 것을 앱이 몰래 고치지 않는다).
;   - **엔진과 같은 순서로** 가린다: 켜진 그룹 이름이면 그룹으로 남기고(이름이 주소 모양이어도),
;     아니고 주소 모양이면 옮긴다. 나머지(모르는 이름 · 덜 쓴 주소)는 그룹 칸에 남는다.
;   - **같음을 증명한다**: 옮긴 뒤 실행되는 전달 줄마다 To 주소 모음 · Cc 주소 모음 · 막는 항목
;     모음이 옮기기 전과 같아야 한다 (대소문자 무시, 순서는 보지 않는다). 하나라도 다르면 표 전체를
;     옮기지 않고 거절한다 - 줄 하나만 옛 값으로 남기면 다음 저장 때 새 머리글로 쓰여 그 줄이 틀린다.
;   - 입력을 바꾸지 않는다. 옮긴 줄은 새 객체다. 옮길 것이 없는 줄도 새 객체지만 글자는 그대로다
;     (사람이 쓴 구분자를 바꾸지 않는다).
;   - 읽기만으로 파일을 바꾸지 않는다. 디스크의 표는 다음 발행 때 새 모양으로 쓰인다.
;
; 부르는 곳 - 표 네 장을 모으는 입구 모두 (시험이 입구마다 확인한다):
;   app\Repository (설정 폴더) · app\SnapshotRestore (자동 백업) · app\WorkbookService (통합문서)
; ==============================================================================

class RecipientMigration {
    static NewColumns := ["to_emails", "cc_emails"]

    ; 메뉴 표 머리글로 모양을 가린다. { Format: 1 | 2, Problem: "" | 사람이 읽을 이유 }
    static FormatOf(headers, useLang := "") {
        ul := IsObject(useLang) ? useLang : Lang("ko")
        have := Map()
        have.CaseSense := "Off"
        if (headers is Array) {
            for h in headers
                have[Trim(String(h))] := true
        }
        missing := []
        for col in RecipientMigration.NewColumns {
            if !have.Has(col)
                missing.Push(col)
        }
        if (missing.Length = 0)
            return { Format: 2, Problem: "" }
        if (missing.Length = RecipientMigration.NewColumns.Length)
            return { Format: 1, Problem: "" }
        return { Format: 0, Problem: ul.Tr("dom.migOneColumn", missing[1]) }
    }

    ; 입구가 부르는 하나: 모양을 가리고, 옛 모양이면 옮긴다.
    ;   parts       : { Levels, Menus, Groups, Bodies, ... }  (다른 속성은 그대로 실어 나른다)
    ;   menuHeaders : 메뉴 표(menus_current.tsv · menus 시트)의 머리글 배열
    ; 돌려주는 것: { Ok: true, Parts, Format, Moved }  |  { Ok: false, Problem }
    ; ★ 던지지 않는다. 옮기기는 검증보다 먼저 돈다 - 줄 값이 틀려(enabled=banana 등) 옮기다 터지면
    ;   **옮기지 않고 그대로** 돌려준다 (Skipped 에 이유). 틀린 enabled 는 입구가 읽을 때 이미
    ;   표 · 행과 함께 거절하므로(RowMapper.HydrateAll) 여기는 그래도 터졌을 때의 그물이다 - 뒤의 검증이 알린다. 여기서 막으면 다른 표의 오류까지 "메뉴 표" 오류로 보였다 (2묶음 솔 2라운드).
    ;   옮기지 않은 옛 모양 표는 안전하다: 그룹 칸의 주소는 새 검증 [오류 7] 이 막고, 주소가 없으면
    ;   옮길 것도 없었다.
    static Normalize(parts, menuHeaders, useLang := "") {
        fmt := RecipientMigration.FormatOf(menuHeaders, useLang)
        if (fmt.Problem != "")
            return { Ok: false, Problem: fmt.Problem }
        try {
            return RecipientMigration.Apply(parts, fmt.Format, useLang)
        } catch as err {
            return { Ok: true, Parts: parts, Format: fmt.Format, Moved: 0, Skipped: err.Message }
        }
    }

    ; format 1 이면 옮기고, 2 면 그대로 돌려준다.
    static Apply(parts, format, useLang := "") {
        ul := IsObject(useLang) ? useLang : Lang("ko")
        if (format != 1)
            return { Ok: true, Parts: parts, Format: format, Moved: 0 }

        levels := RecipientMigration._Rows(parts, "Levels")
        menus := RecipientMigration._Rows(parts, "Menus")
        groups := RecipientMigration._Rows(parts, "Groups")
        bodies := RecipientMigration._Rows(parts, "Bodies")

        ; 그룹 판정은 옮기기 전 · 뒤가 같다 (그룹 표는 바뀌지 않는다).
        before := Catalog(levels, menus, groups, bodies)
        moved := 0
        newMenus := []
        for row in menus {
            n := RecipientMigration._CloneRow(row)
            moved += RecipientMigration._MoveCell(before, n, "ToGroups", "ToEmails")
            moved += RecipientMigration._MoveCell(before, n, "CcGroups", "CcEmails")
            newMenus.Push(n)
        }

        ; 같음 증명. 실행되는 전달 줄만 받는 사람을 쓴다 (Catalog.SendsMail).
        after := Catalog(levels, newMenus, groups, bodies)
        for i, row in menus {
            if !Catalog.SendsMail(row)
                continue
            if !RecipientMigration._Same(RecipientMigration._OldRecipients(before, row)
                , RecipientMigration._NewRecipients(after, newMenus[i])) {
                where := RecipientMigration._Where(row, ul)
                return { Ok: false, Problem: ul.Tr("dom.migNotSame", where) }
            }
        }

        out := {}
        for k, v in parts.OwnProps()
            out.%k% := v
        out.Menus := newMenus
        return { Ok: true, Parts: out, Format: 1, Moved: moved }
    }

    ; 그룹 칸의 주소를 주소 칸 끝으로 옮긴다. 옮긴 항목 수를 돌려준다.
    static _MoveCell(cat, row, groupProp, emailProp) {
        keep := []
        move := []
        for t in ModelUtil.SplitTokens(row.%groupProp%) {
            if (!cat.HasGroup(t) && ModelUtil.IsBareEmail(t))
                move.Push(t)
            else
                keep.Push(t)
        }
        if (move.Length = 0)
            return 0          ; 글자 그대로 둔다

        have := Map()
        have.CaseSense := "Off"
        emails := ModelUtil.SplitTokens(row.%emailProp%)
        for e in emails
            have[e] := true
        for e in move {
            if !have.Has(e) {
                have[e] := true
                emails.Push(e)
            }
        }
        row.%groupProp% := RecipientMigration._Join(keep)
        row.%emailProp% := RecipientMigration._Join(emails)
        return move.Length
    }

    ; 옛 규칙의 받는 사람: 칸 하나를 그룹 먼저 · 주소 모양 다음으로 펼친다 (Catalog.ExpandTokens).
    static _OldRecipients(cat, row) {
        toRes := cat.ExpandTokens(row.ToGroups)
        ccRes := cat.ExpandTokens(row.CcGroups)
        blocked := []
        for u in toRes.Unknown
            blocked.Push(u)
        for u in ccRes.Unknown
            blocked.Push(u)
        return { To: toRes.Emails, Cc: RecipientMigration._Minus(ccRes.Emails, toRes.Emails), Blocked: blocked }
    }

    ; 새 규칙의 받는 사람: 엔진이 실제로 만드는 것 (BuildComposeDraft).
    static _NewRecipients(cat, row) {
        d := cat.BuildComposeDraft(row)
        blocked := []
        for u in d.UnknownTokens
            blocked.Push(u)
        for p in d.PendingGroups
            blocked.Push(p)
        return { To: d.To, Cc: d.Cc, Blocked: blocked }
    }

    static _Same(a, b) {
        return ModelUtil.SameSet(a.To, b.To)
            && ModelUtil.SameSet(a.Cc, b.Cc)
            && ModelUtil.SameSet(a.Blocked, b.Blocked)
    }

    static _Minus(list, remove) {
        drop := Map()
        drop.CaseSense := "Off"
        for x in remove
            drop[x] := true
        out := []
        for x in list {
            if !drop.Has(x)
                out.Push(x)
        }
        return out
    }

    static _Join(tokens) {
        out := ""
        for t in tokens
            out .= (out = "" ? "" : Chr(59)) . t
        return out
    }

    ; 줄 하나를 새 객체로 (스키마 칸 · 추가 열 · 읽은 자리). 입력을 바꾸지 않기 위해서다.
    static _CloneRow(row) {
        n := MenuRow()
        for field in MenuRow.Schema
            n.%field.prop% := row.%field.prop%
        extra := Map()
        extra.CaseSense := "Off"
        if (row.HasProp("ExtraColumns") && row.ExtraColumns is Map) {
            for k, v in row.ExtraColumns
                extra[k] := v
        }
        n.ExtraColumns := extra
        n.SourceFile := row.HasProp("SourceFile") ? row.SourceFile : ""
        n.SourceLine := row.HasProp("SourceLine") ? row.SourceLine : 0
        return n
    }

    static _Where(row, ul) {
        text := String(row.Seq) . " / " . row.Level1 . " > " . row.Level2
        loc := RowMapper.Where(row, ul)
        return (loc != "") ? Trim(loc) . " " . text : text
    }

    static _Rows(parts, name) {
        if !IsObject(parts)
            return []
        try {
            v := parts.%name%
            return (v is Array) ? v : []
        }
        return []
    }
}
