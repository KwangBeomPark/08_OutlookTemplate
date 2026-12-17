#Requires AutoHotkey v2.0

; ==============================================================================
; domain/Models.ahk - 도메인 값 객체와 선언적 스키마 매퍼
;
; 계층: L1 순수 도메인. 파일 I/O · GUI · Win32 · 클립보드를 호출하지 않는다.
;       #Include 도 하지 않는다 (ARCHITECTURE.md §2.1).
;
; 이 파일이 없애는 것 (ARCHITECTURE.md §2.2):
;   기존에는 파싱된 CSV 행(Map)이 전 계층을 돌아다니며
;     row.Has("To") ? row["To"] : ""
;   같은 방어적 접근이 5개 파일에 47번 나왔다. 열 하나를 추가하면 그 47곳 중
;   어디를 고쳐야 하는지 알려주는 장치가 없었다.
;
;   이제 RowMapper가 CsvStore 경계에서 한 번만 스키마를 적용하고,
;   이후 모든 코드는 row.CcGroups 처럼 프로퍼티로 읽는다.
;   프로퍼티 이름을 오타 내면 AHK v2가 빈 문자열로 조용히 넘어가는 대신
;   즉시 PropertyError 를 던지므로 버그가 그 자리에서 잡힌다.
;
; 스키마 정본: SPEC.md §5
; ==============================================================================

; ------------------------------------------------------------------------------
; 공통 도우미 (순수 함수)
; ------------------------------------------------------------------------------
class ModelUtil {
    ; "1" / "Y" / "yes" / "true" -> true,  "0" / "N" / "no" / "false" -> false
    ; 빈 값은 호출자가 준 기본값
    static ParseBool(value, default := true) {
        v := Trim(value)
        if (v = "")
            return default
        if (v = "1" || v = "y" || v = "yes" || v = "true" || v = "on")
            return true
        if (v = "0" || v = "n" || v = "no" || v = "false" || v = "off")
            return false
        throw I18n.Err("dom.mdBadBool", value)
    }

    static IsPositiveInteger(value) {
        return RegExMatch(Trim(value), "^[1-9][0-9]*$") > 0
    }

    ; 그룹 토큰이 아니라 실제 이메일 주소인지. Config.IsBareEmail 과 같은 규칙.
    static IsBareEmail(value) {
        return RegExMatch(Trim(value), "^[^@\s" . Chr(59) . ",<>]+@[^@\s" . Chr(59) . ",<>]+\.[^@\s" . Chr(59) . ",<>]+$") > 0
    }

    static NormalizeToken(value) {
        return Trim(value, " `t`r`n")
    }

    ; 여러 칸으로 된 **짝짓기 키**. 칸마다 "길이:값|" 로 이어서, 칸 값에 어떤 글자가 있어도
    ; 다른 칸 조합과 같은 키가 될 수 없다 (길이를 앞에 적으므로 경계가 값에 기대지 않는다).
    ; ★ 전에는 "||" 로 이었다. (1단 "A||B", 2단 "C") 와 (1단 "A", 2단 "B||C") 가 같은 키가 되어
    ;   멀쩡한 메뉴를 중복으로 막고, 차이 확인에서 다른 줄끼리 짝지었다. 제어문자로 이어도
    ;   tsv 가 그 글자를 담고 있으면 똑같이 겹친다 - 그래서 구분 글자가 아니라 길이로 나눈다.
    ; ★ 키는 언제나 "|" 로 끝난다. 그래서 뒤에 Chr(31) . 순번 을 붙인 키는 어떤 키와도 같지 않다.
    static KeyOf(parts*) {
        out := ""
        for p in parts {
            s := String(p)
            out .= StrLen(s) . ":" . s . "|"
        }
        return out
    }

    ; ★ 받는 사람 · 참조 칸을 항목으로 나누는 **단 하나의** 규칙.
    ;   `;` 가 표준이고, 손으로 쓴 `,` 도 받는다. 항목마다 앞뒤 공백을 다듬고 빈 항목은 버린다.
    ;   엔진(Catalog) · 설정 창 쓰임 셈(EditSession) · 시험이 모두 이것을 쓴다.
    ;   전에는 설정 창만 `;` 로 나눠서 `Team_A,Team_B` 칸의 "쓰임" 수가 틀렸다.
    static SplitTokens(cell) {
        out := []
        if (Trim(cell) = "")
            return out
        for part in StrSplit(cell, [Chr(59), ","]) {
            t := ModelUtil.NormalizeToken(part)
            if (t != "")
                out.Push(t)
        }
        return out
    }

    ; 두 목록이 같은 모음인가 (앞뒤 공백 · 대소문자 · 순서 · 겹침 무시). 받는 사람 비교에 쓴다.
    static SameSet(a, b) {
        ma := Map(), mb := Map()
        ma.CaseSense := "Off"
        mb.CaseSense := "Off"
        for x in a
            ma[Trim(x)] := true
        for x in b
            mb[Trim(x)] := true
        if (ma.Count != mb.Count)
            return false
        for k, _ in ma {
            if !mb.Has(k)
                return false
        }
        return true
    }

    ; 그룹 이름으로 쓸 수 없는 이유, 쓸 수 있으면 "".
    ;
    ; ★ 세미콜론 · 쉼표 · 탭: 받는 사람 칸이 한 칸에 여러 값을 담으므로(SplitTokens), 이름에
    ;   그 글자가 있으면 **나눌 때 두 개로 쪼개진다.**
    ; ★ 주소 모양: 옛 모양 표(1.5.0 까지)는 그룹 칸에 이름과 주소를 섞어 썼다. 이름이 주소
    ;   모양이면 어느 쪽인지 구별할 수 없다. 칸이 나뉜 뒤에도(to_emails · cc_emails) 옛 자료를
    ;   옮길 때 이 구별이 필요하므로 **새로 생기는** 이름에는 계속 막는다 (RecipientMigration).
    ; ★ L1 에 둔다: 가져오기 검사(L2 CandidateCheck)와 칸 판정(L1 Catalog · 다음 판의 편집 사본)이
    ;   같은 규칙을 써야 한다. L1 은 L2 를 부를 수 없으므로 여기 있어야 한다 (ARCHITECTURE §2.1).
    static GroupIdProblem(id, useLang := 0) {
        code := ModelUtil.GroupIdProblemCode(id)
        if (code = "")
            return ""
        ui := IsObject(useLang) ? useLang : Lang("ko")
        return ui.Tr(code)
    }

    ; 위 규칙의 글자 키만 ("" = 쓸 수 있음). 칸 판정처럼 자주 부르는 곳은 이쪽 - 번역 표를 만들지 않는다
    ; (줄 1000개에서 판정마다 Lang 을 만들어 검증이 몇 초 걸렸다, 2묶음 솔 2라운드).
    static GroupIdProblemCode(id) {
        gid := Trim(String(id))
        if (InStr(gid, Chr(59)) || InStr(gid, "`t"))
            return "data.gidSemi"
        if (InStr(gid, ","))
            return "data.gidComma"
        if ModelUtil.IsBareEmail(gid)
            return "data.gidEmail"
        if ModelUtil.HasHidden(gid)
            return "data.gidHidden"
        return ""
    }

    ; 보이지 않거나 보통 빈칸처럼 보이는 글자가 들었는가: 줄바꿈 · 제어문자 · 빈칸이 아닌 공백(NBSP, 전각 공백 ...) ·
    ; 폭 없는 글자 · 방향 표시 글자. 글자를 하나씩 적지 않고 **유니코드 종류**로 본다 - 목록에는 빠진 글자가 남았다
    ; (U+200E · U+200F, 2묶음 솔 9라운드). U+061C · U+2066~2069 는 AHK 의 글자표가 몰라서 따로 적는다. 엑셀에서 Alt+Enter 로 두 이름을 적거나
    ; 웹에서 복사하면 들어온다. 화면에서 안 보이므로 "주소가 필요한 그룹" 으로 두면 이미 주소가 있는 그룹에
    ; 주소를 넣으라고 안내하게 된다.
    ; ★ U+200D 와 꼬리표 글자는 **실제 이모지를 이을 때만** 뺀다 (U+200D 는 앞뒤가 모두 이모지, 꼬리표는 검은 깃발 뒤).
    ;   "이모지에 쓰이는 글자" 라고 통째로 빼면 anna@księ…pl 의 ę 앞에 붙은 것도 지나갔다 (2묶음 솔 10라운드).
    ; ★ 종류(Cf)만으로도 모자랐다 - 폭 없는 결합 글자(U+034F) · 모양 선택 글자(U+FE0F) · 한글 채움 글자(U+3164)는 종류가
    ;   달라 지나갔다 (11라운드). 그래서 유니코드가 정한 "보이지 않아도 되는 글자" 목록(Default_Ignorable_Code_Point)을
    ;   모두 담는다. 모양 선택 글자는 기호 · 이모지 뒤나 글쇠 이모지(1️⃣) 안에서만 뺀다.
    static HiddenChars := "[\p{Cc}\p{Zl}\p{Zp}\x{034F}\x{061C}\x{115F}\x{1160}\x{17B4}\x{17B5}\x{180B}-\x{180F}"
        . "\x{2060}-\x{206F}\x{3164}\x{FE00}-\x{FE0D}\x{FFA0}\x{FFF0}-\x{FFFB}\x{1BCA0}-\x{1BCA3}\x{1D173}-\x{1D17A}\x{E0000}-\x{E001F}\x{E0080}-\x{E0FFF}]|(?! )\p{Zs}"
        . "|(?<![\x{A9}\x{AE}\x{203C}\x{2049}\x{2122}\x{2139}\x{2190}-\x{2BFF}\x{3030}\x{303D}\x{3297}\x{3299}\x{1F000}-\x{1FAFF}])[\x{FE0E}\x{FE0F}](?!(?<=[0-9#*][\x{FE0E}\x{FE0F}])\x{20E3})"
        . "|(?![\x{200D}\x{E0020}-\x{E007F}])\p{Cf}"
        . "|(?<![\x{20E3}\x{FE0F}\x{2190}-\x{2BFF}\x{1F000}-\x{1FAFF}\x{E007F}])\x{200D}"
        . "|\x{200D}(?![\x{2190}-\x{2BFF}\x{1F000}-\x{1FAFF}])"
        . "|(?<![\x{1F3F4}\x{E0020}-\x{E007E}])[\x{E0020}-\x{E007F}]"
    static HasHidden(text) => RegExMatch(String(text), ModelUtil.HiddenChars) > 0

    ; 안내에 보일 글자: 줄바꿈은 U+23CE, 나머지 안 보이는 글자는 [U+200B] 처럼 그 글자의 번호로 바꾼다.
    ; ★ 모두 같은 □ 로 바꾸면 서로 다른 두 글자가 똑같이 보인다 - 승인 창의 + 와 - 가 같은 kim□@… 이 됐다 (2묶음 솔 26라운드).
    ; ★ 표시가 다른 두 글이 같아 보이면 안 된다 - 직접 적은 ⏎ 와 "[U+" 도 바꾼다: ⏎ 는 [U+23CE], "[U+" 의 [ 는 [U+005B].
    ;   그러지 않으면 U+200B 가 붙은 Ops 와 글자 그대로 Ops[U+200B] 라고 적은 메뉴가 똑같이 보였다 (27라운드). 한 번에 훑는다.
    static ShowHidden(text) {
        s := String(text)
        out := "", pos := 1, m := ""
        while (p := RegExMatch(s, "\r\n|\r|\n|\x{23CE}|\[(?=U\+)|(?:" . ModelUtil.HiddenChars . ")", &m, pos)) {
            hit := m[0]
            out .= SubStr(s, pos, p - pos)
                . (InStr("`r`n", SubStr(hit, 1, 1)) ? Chr(0x23CE) : Format("[U+{:04X}]", Ord(hit)))
            pos := p + Max(1, m.Len[0])
        }
        return out . SubStr(s, pos)
    }
}

; ------------------------------------------------------------------------------
; RowMapper - 선언적 스키마 적용 경계
; ------------------------------------------------------------------------------
class RowMapper {
    ; 원본 Map 한 행을 타입 객체로 바꾼다.
    ; 필수 열 누락은 던지고, 선택 열 누락은 기본값을 쓴다.
    ; 스키마에 없는 열은 ExtraColumns 에 보존한다 (손으로 추가한 메모 열 보호).
    ; useLang: 오류 글(위치 "[파일 N행]" 포함)의 언어. 안 주면 한국어.
    static Hydrate(targetClass, rawMap, sourceFile := "", useLang := "") {
        ul := IsObject(useLang) ? useLang : Lang("ko")
        obj := targetClass()
        obj.ExtraColumns := Map()
        obj.ExtraColumns.CaseSense := "Off"
        obj.SourceFile := sourceFile
        obj.SourceLine := (rawMap is Map && rawMap.Has("__line")) ? rawMap["__line"] : 0

        known := Map()
        known.CaseSense := "Off"

        for field in targetClass.Schema {
            known[field.col] := true
            hasCol := (rawMap is Map) && rawMap.Has(field.col)
            raw := hasCol ? ModelUtil.NormalizeToken(rawMap[field.col]) : ""

            if (!hasCol && field.required)
                throw I18n.Err("dom.mdColMissing", this.Where(obj, ul), field.col)

            if (hasCol && field.required && raw = "" && !field.HasProp("derive"))
                throw I18n.Err("dom.mdColEmpty", this.Where(obj, ul), field.col)

            value := (raw = "") ? field.default : raw
            ; 비워 둔 칸을 같은 행의 앞선 열로 채우는 스키마 (file_name <- body_id).
            ; 앞선 열이 이미 obj 에 들어 있으므로 스키마 순서가 중요하다.
            if (raw = "" && field.HasProp("derive"))
                value := (field.derive)(obj)

            if field.HasProp("transform") {
                try {
                    value := (field.transform)(value)
                } catch as err {
                    throw I18n.Err("dom.mdColBad", this.Where(obj, ul), field.col, ul.ErrText(err))
                }
            }

            obj.%field.prop% := value
        }

        ; 스키마에 없는 열 보존. 내부 메타데이터(__line, __overflow)는 제외.
        if (rawMap is Map) {
            for col, val in rawMap {
                if (SubStr(col, 1, 2) = "__")
                    continue
                if !known.Has(col)
                    obj.ExtraColumns[col] := val
            }
        }

        return obj
    }

    ; 타입 객체를 저장용 Map 으로 되돌린다. ExtraColumns 도 함께 쓴다.
    static Dehydrate(obj, targetClass) {
        out := Map()
        out.CaseSense := "Off"
        for field in targetClass.Schema
            out[field.col] := obj.%field.prop%
        if (obj.HasProp("ExtraColumns") && obj.ExtraColumns is Map) {
            for col, val in obj.ExtraColumns
                out[col] := val
        }
        return out
    }

    ; CsvStore 로 저장할 때 쓸 헤더 순서. 스키마 순서 + 보존된 추가 열.
    static HeadersFor(targetClass, rows := "") {
        headers := []
        seen := Map()
        seen.CaseSense := "Off"
        for field in targetClass.Schema {
            headers.Push(field.col)
            seen[field.col] := true
        }
        if (rows is Array) {
            for row in rows {
                if !(row.HasProp("ExtraColumns") && row.ExtraColumns is Map)
                    continue
                for col, _ in row.ExtraColumns {
                    if !seen.Has(col) {
                        seen[col] := true
                        headers.Push(col)
                    }
                }
            }
        }
        return headers
    }

    ; 하드코딩된 필수 헤더 목록을 대신한다 (기존 Config.ahk 5개 호출 지점).
    static RequiredColumns(targetClass) {
        out := []
        for field in targetClass.Schema {
            if field.required
                out.Push(field.col)
        }
        return out
    }

    static AllColumns(targetClass) {
        out := []
        for field in targetClass.Schema
            out.Push(field.col)
        return out
    }

    ; 표 전체를 변환한다. 행별 오류를 모아 한 번에 보고한다.
    ; useLang: 모은 행 오류 글의 언어(Lang). 안 주면 한국어.
    ; ★ enabled 값도 여기서 본다. 틀린 값(banana)은 전에는 Catalog 를 만들 때야 터져서 어느 표 · 몇 째 줄인지
    ;   말하지 못했다. 읽는 입구 셋(시작 · 엑셀 · 백업)이 모두 이 함수를 지난다 (2묶음 솔 3라운드).
    ;   지금 설정이 틀렸어도 자동 백업은 된다 - 본문 목록을 원본 글자로 읽는다 (Repository._LiveBodyFileNames).
    static HydrateAll(targetClass, table, useLang := "") {
        ul := IsObject(useLang) ? useLang : Lang("ko")
        rows := []
        errors := []
        for raw in table.Rows {
            try {
                row := this.Hydrate(targetClass, raw, table.HasProp("Path") ? table.Path : "", ul)
                try {
                    ModelUtil.ParseBool(row.Enabled, true)
                } catch as bad {
                    throw I18n.Err("dom.mdColBad", this.Where(row, ul), "enabled", ul.ErrText(bad))
                }
                rows.Push(row)
            } catch as err {
                errors.Push(ul.ErrText(err))
            }
        }
        return { Rows: rows, Errors: errors }
    }

    ; useLang: 줄 번호 글자의 언어(Lang). 안 주면 한국어 ("14행").
    static Where(obj, useLang := "") {
        ul := IsObject(useLang) ? useLang : Lang("ko")
        file := ""
        try file := obj.SourceFile
        line := 0
        try line := obj.SourceLine

        parts := ""
        if (file != "") {
            SplitPath(file, &name)
            parts := name
        }
        if (line)
            parts .= (parts != "" ? " " : "") . ul.Tr("dom.locLine", line)
        return (parts != "") ? ("[" . parts . "] ") : ""
    }
}

; ------------------------------------------------------------------------------
; ApprovalLevel - menuLevel_current.tsv (결재 단계. Z 를 누른 횟수별 규칙)
; SPEC.md §5.3
; ------------------------------------------------------------------------------
class ApprovalLevel {
    static TableName := "menuLevel_current.tsv"
    static Schema := [
        { col: "seq",            prop: "Seq",          required: true,  default: "" },
        { col: "level_name",     prop: "Name",         required: true,  default: "" },
        { col: "enabled",        prop: "Enabled",      required: false, default: "1" }
    ]

    IsEnabled => ModelUtil.ParseBool(this.Enabled, true)

    SeqNumber => ModelUtil.IsPositiveInteger(this.Seq) ? Integer(this.Seq) : 0
}

; ------------------------------------------------------------------------------
; MenuRow - menus_current.tsv (2단 메뉴 트리. 담당자는 여기 한 번만)
; SPEC.md §5.4
; ------------------------------------------------------------------------------
class MenuRow {
    static TableName := "menus_current.tsv"
    static Schema := [
        { col: "seq",        prop: "Seq",       required: true,  default: "" },
        { col: "level1",     prop: "Level1",    required: true,  default: "" },
        { col: "level2",     prop: "Level2",    required: false, default: "" },
        ; ★ 받는 사람 칸은 넷이다 (1.5.1). *_groups 는 **그룹 이름만**, *_emails 는 **주소만**.
        ;   1.5.0 까지는 *_groups 한 칸에 이름과 주소를 섞어 썼다 - 그런 옛 모양 표는 읽을 때
        ;   RecipientMigration 이 주소를 *_emails 로 옮긴다. 열 순서가 곧 저장 순서다.
        { col: "to_groups",  prop: "ToGroups",  required: false, default: "" },
        { col: "to_emails",  prop: "ToEmails",  required: false, default: "" },
        { col: "cc_groups",  prop: "CcGroups",  required: false, default: "" },
        { col: "cc_emails",  prop: "CcEmails",  required: false, default: "" },
        { col: "body_id",    prop: "BodyId",    required: false, default: "" },
        { col: "action",     prop: "Action",    required: false, default: "" },
        { col: "target",     prop: "Target",    required: false, default: "" },
        { col: "enabled",    prop: "Enabled",   required: false, default: "1" },
        { col: "note",       prop: "Note",      required: false, default: "" }
    ]

    static SeparatorToken := "[sep]"

    IsEnabled => ModelUtil.ParseBool(this.Enabled, true)

    ; 1단 구분선: level1 이 [sep]
    IsGroupSeparator => (this.Level1 = MenuRow.SeparatorToken)

    ; 2단 구분선: level1 은 그룹명, level2 가 [sep]
    IsItemSeparator => (this.Level1 != MenuRow.SeparatorToken && this.Level2 = MenuRow.SeparatorToken)

    IsSeparator => (this.IsGroupSeparator || this.IsItemSeparator)

    ; 실제 실행 가능한 항목인가
    IsActionable => (!this.IsSeparator && this.Level2 != "")

    SeqNumber => ModelUtil.IsPositiveInteger(this.Seq) ? Integer(this.Seq) : 0

    ; 행이 적은 동작. 비어 있으면 전달이다. (SPEC.md §5.3)
    ActionName => (Trim(this.Action) = "") ? "forward" : StrLower(Trim(this.Action))

    IsForward => (this.ActionName = "forward")

    ; body_id = NONE 또는 빈 칸은 "본문을 새로 붙여넣지 않는다"는 뜻.
    ; Outlook 이 이미 만든 전달 원문을 지운다는 뜻이 아니다. (SPEC.md §4.2)
    HasBody => (Trim(this.BodyId) != "" && StrUpper(Trim(this.BodyId)) != "NONE")
}

; ------------------------------------------------------------------------------
; RecipientEntry - emailGroup_current.tsv (1행 = 1이메일)
; SPEC.md §5.5
; ------------------------------------------------------------------------------
class RecipientEntry {
    static TableName := "emailGroup_current.tsv"
    static Schema := [
        { col: "group_id",    prop: "GroupId",    required: true,  default: "" },
        { col: "email",       prop: "Email",      required: true,  default: "" },
        { col: "person_name", prop: "PersonName", required: false, default: "" },
        { col: "note",        prop: "Note",       required: false, default: "" },
        { col: "enabled",     prop: "Enabled",    required: false, default: "1" }
    ]

    IsEnabled => ModelUtil.ParseBool(this.Enabled, true)
    IsValidEmail => ModelUtil.IsBareEmail(this.Email)
}

; ------------------------------------------------------------------------------
; BodyTemplate - bodies_current.tsv (본문 메타데이터. HTML 은 bodies/ 폴더)
; SPEC.md §5.6
; ------------------------------------------------------------------------------
class BodyTemplate {
    static TableName := "bodies_current.tsv"
    static Schema := [
        { col: "body_id",     prop: "BodyId",      required: true,  default: "" },
        { col: "body_name",   prop: "Name",        required: false, default: "" },
        ; ★ 열(머리글)은 꼭 있어야 하지만 **칸은 비워 둘 수 있다.** 비우면 body_id 의 소문자 +
        ;   ".html" 이다 (BODY3 -> body3.html). 규칙은 DefaultFileName 한 곳이고, 표를 모델로
        ;   띄우는 RowMapper 가 여기를 부른다 - 엔진 · 설정 창 · 검사 · 통합문서 읽기가 모두
        ;   같은 모델을 거치므로 어디서나 같은 이름이 나온다.
        { col: "file_name",   prop: "FileName",    required: true,  default: "",
            derive: (row) => BodyTemplate.DefaultFileName(row.BodyId) },
        { col: "description", prop: "Description", required: false, default: "" },
        { col: "enabled",     prop: "Enabled",     required: false, default: "1" }
    ]

    IsEnabled => ModelUtil.ParseBool(this.Enabled, true)

    ; file_name 을 비워 뒀을 때의 파일 이름. body_id 로 안전한 이름을 만들 수 없으면 "".
    ;
    ; ★ "" 을 돌려주면 FileName 이 빈 채로 남아 IsSafeRelative 가 거절한다 - 검증이
    ;   "파일 이름을 만들 수 없다" 고 말한다. 파일 이름에 못 쓰는 글자 (\ / : * ? " < > | 와
    ;   제어문자), 점으로 시작하거나 끝나는 이름, 끝이 빈칸인 이름, Windows 예약 이름 (CON · NUL
    ;   · COM1 …) 은 거절한다. 대소문자는 소문자로 맞춘다.
    static DefaultFileName(bodyId) {
        id := Trim(String(bodyId))
        if (id = "")
            return ""
        if RegExMatch(id, "[\\/:*?`"<>|\x00-\x1F]")
            return ""
        if (SubStr(id, 1, 1) = "." || SubStr(id, -1) = "." || InStr(id, ".."))
            return ""
        ; Windows 는 첫 점 앞의 부분(NUL.foo -> NUL)으로 예약 이름을 가리고, 위첨자 숫자
        ; (COM¹ · LPT² · COM³)도 같은 장치로 본다. 끝 빈칸도 무시한다.
        if BodyTemplate._IsDeviceName(id)
            return ""
        return StrLower(id) . ".html"
    }

    static _IsDeviceName(name) {
        return RegExMatch(name, "i)^(CON|PRN|AUX|NUL|COM[0-9\xB2\xB3\xB9]|LPT[0-9\xB2\xB3\xB9])[ `t]*(\.|$)") > 0
    }

    ; bodies/ 폴더 밖으로 나가는 경로를 거부한다 (SPEC.md §5.6).
    ; 경로 이탈·UNC·절대경로·드라이브 지정을 모두 막는다.
    ;
    ; ★ 규칙은 static IsSafeRelative 한 곳에만 있다. 예전에는 이 속성과
    ;   PathCandidates 가 각자 판단했고, PathCandidates 는 아예 검사를 안 했다.
    IsSafeRelativePath => BodyTemplate.IsSafeRelative(this.FileName)

    ; 설정 폴더 밖을 가리키는 이름인가. 파일을 보지 않는다 (L1).
    static IsSafeRelative(fileName) {
        p := Trim(String(fileName))
        if (p = "")
            return false
        if InStr(p, "..")
            return false
        if (SubStr(p, 1, 1) = "\" || SubStr(p, 1, 1) = "/")
            return false
        ; 파일 이름에 못 쓰는 글자. * 와 ? 는 FileExist 가 "맞는 파일이 하나라도 있나" 로 읽어, 없는 파일이 있다고 나온다
        if RegExMatch(p, "[:*?`"<>|\x00-\x1F]")
            return false
        ; 설정 표, 통합문서, 적용 기록과 백업은 본문으로 읽거나 쓸 수 없다.
        rel := this.NormalizeRelative(p)
        loop parse rel, "\" {
            if this._IsDeviceName(A_LoopField)
                return false
        }
        return rel != "" && !RegExMatch(rel, "i)^(?:\.ot-state|presets\\_snapshots)(?:\\|$)")
            && !RegExMatch(rel, "i)\.(?:tsv|ini|xlsx|xlsm|lock)$")
    }

    ; 상대 경로를 Windows 가 실제로 여는 글자로 맞춘다: "/" -> "\", ".\" 와 겹친 "\" 는 빼고, 조각 끝의 점과
    ;   이름 끝의 공백도 뺀다 (Windows 가 무시한다). ".\body1.html" 과 "body1.html" 은 같은 파일인데 글자로
    ;   비교하는 쪽(되돌릴 파일 · 새로 만들 파일)이 다른 파일로 보았다 (2묶음 솔 7라운드).
    ; ★ 받은 글자의 앞 공백은 **빼지 않는다** - " a.html" 은 "a.html" 과 다른 파일이다. 칸에 적힌 글자의 앞뒤 공백은
    ;   칸을 읽는 쪽(PathCandidates)이 먼저 뺀다. 여기서 빼면, 이미 정해진 자리를 PathKey 로 다시 볼 때
    ;   두 파일이 하나가 된다 (2묶음 솔 9라운드).
    static NormalizeRelative(fileName) {
        out := ""
        for part in StrSplit(StrReplace(String(fileName), "/", "\"), "\") {
            part := RTrim(part, ".")
            if (part != "")
                out .= (out = "" ? "" : "\") . part
        }
        return RTrim(out, " .\")
    }

    ; 상대 경로 둘이 같은 파일인지 볼 때 쓰는 열쇠 (보통 Map 의 키). Windows 파일 이름은 Ł · ł 같은 글자도 대소문자를
    ;   가리지 않는데 Map 의 CaseSense "Off" 는 A-Z 만 본다. "Locale" 은 ß = ss 까지 같게 보아 너무 넓다.
    ; ★ 글자 단위(UTF-16)로 바꾼다 - Windows 파일 이름 비교가 그렇다. 글 전체를 StrUpper 하면 두 단위로 된 글자(𐐨 · 𐐀)까지
    ;   같아져 다른 파일을 하나로 본다. U+0001~U+FFFF 전부를 Windows 비교와 맞춰 보았다 (2026-12-12, 어긋남 0).
    static PathKey(rel) {
        out := ""
        loop parse this.NormalizeRelative(rel)
            out .= StrUpper(A_LoopField)
        return out
    }

    ; 두 이름이 같은 파일을 가리킬 수 있는가. 이름마다 자리가 둘(PathCandidates)이라 team.html 과 bodies\team.html 은 같은 파일이다.
    static MayShareFile(a, b) {
        for p in this.PathCandidates("?", a) {
            for q in this.PathCandidates("?", b) {
                if (this.PathKey(p) == this.PathKey(q))
                    return true
            }
        }
        return false
    }

    ; 없는 HTML 을 새로 만들 자리: 언제나 bodies 폴더 안. 이름이 이미 bodies\ 로 시작하면 한 겹 더 넣지 않는다. 못 쓰는 이름이면 "".
    static NewFilePlace(dataDir, fileName) {
        places := this.PathCandidates(dataDir, fileName)
        if !places.Length
            return ""
        return (SubStr(this.PathKey(fileName), 1, 7) == "BODIES\") ? places[1] : places[2]
    }

    ; 본문 HTML 파일이 있을 수 있는 자리. 앞의 것이 우선이다.
    ;
    ; 두 형식이 섞여 있다. 옛 bodies.csv 의 File 열은 **설정 폴더 기준**
    ; ("templates/emailBody01.html") 이고, 새 bodies_current.tsv 의 file_name 은
    ; **bodies 폴더 기준** ("approval.html") 이다. 어느 쪽이든 읽히고 써져야 한다.
    ;
    ; ★ L1 은 파일을 보지 않는다. 자리만 계산해서 돌려준다. 실제로 있는지는
    ;   부르는 쪽(L2 BodyLoader · L3 SettingsWindow)이 확인한다. 그래야 둘이
    ;   같은 곳을 본다 — 예전에는 각자 다른 규칙을 들고 있어서 어긋났다.
    ;
    ; "/" 는 "\" 로 바꿔서 돌려준다. 섞여 있으면 오류 문구가 읽기 어려워지고,
    ; 경로를 글자로 비교하는 쪽(폴더 안인지 보는 검사)이 헛걸음한다.
    static PathCandidates(dataDir, fileName) {
        base := RTrim(String(dataDir), " `t\/")
        ; ★ 설정 파일에 적힐 수 있는 이름이므로 **믿지 않는다.** 예전에는 그냥
        ;   이어 붙였고, 그 결과를 설정 화면이 그대로 써서
        ;   file_name 에 ..\..\x.html 을 적어 두면 설정 폴더 밖에 파일이 써졌다.
        if !this.IsSafeRelative(fileName)
            return []
        rel := this.NormalizeRelative(Trim(String(fileName)))
        if (base = "" || rel = "")
            return []
        return [base . "\" . rel, base . "\bodies\" . rel]
    }
}

; ------------------------------------------------------------------------------
; ComposeDraft - 실행과 미리보기가 공유하는 순수 결과물
; 이것이 같은 함수에서 나오기 때문에 "화면에 보이는 것이 실제로 들어가는 것"이
; 보장된다 (ARCHITECTURE.md §2.3).
; ------------------------------------------------------------------------------
class ComposeDraft {
    To := []            ; 펼쳐진 실제 주소
    Cc := []
    HtmlBody := ""
    PlainBody := ""
    BodyId := ""
    BodyFileName := ""  ; bodies/ 내부 상대 경로. L1 은 파일을 읽지 않으므로 이름만 담는다
    LevelName := ""
    MenuPath := ""      ; "1단 > 2단" 표시용
    UsedOverrides := [] ; 어떤 예외가 적용됐는지 (UI에서 표시)
    UnknownTokens := [] ; 칸에 맞지 않는 항목 (그룹 칸의 주소 · 주소 칸의 주소 아닌 글자). 호출자가 판단한다
    PendingGroups := [] ; 이름은 맞지만 켜진 주소가 하나도 없는 그룹 ("주소가 필요한 그룹"). 전달을 막는다
    MissingBodyId := "" ; bodies_current.tsv 에 없는 body_id 를 참조한 경우 그 ID

    ; 본문이 실제로 들어가는가. BodyFileName 이 정해졌으면 L2 가 주입할 예정이므로
    ; 그것도 본문이 있는 것으로 센다.
    HasBody => (Trim(this.HtmlBody) != "" || Trim(this.PlainBody) != "" || Trim(this.BodyFileName) != "")
    IsSendable => (this.To.Length > 0)
}

; ------------------------------------------------------------------------------
; ValidationResult - 검증 결과 수집기
; ------------------------------------------------------------------------------
class ValidationResult {
    Errors := []
    Warnings := []
    PendingGroups := 0      ; 주소가 필요한 그룹의 수 - 경고지만 그 그룹을 쓰는 메뉴는 전달되지 않는다

    IsValid => (this.Errors.Length = 0)

    AddError(location, message, hint := "") {
        text := (location != "" ? "[" . location . "] " : "") . message
        if (hint != "")
            text .= " — " . hint
        this.Errors.Push(text)
        return this
    }

    AddWarning(location, message, hint := "") {
        text := (location != "" ? "[" . location . "] " : "") . message
        if (hint != "")
            text .= " — " . hint
        this.Warnings.Push(text)
        return this
    }

    Merge(other) {
        for e in other.Errors
            this.Errors.Push(e)
        for w in other.Warnings
            this.Warnings.Push(w)
        if other.HasProp("PendingGroups")
            this.PendingGroups += other.PendingGroups
        return this
    }

    ; useLang: 머리말("오류: " · "경고: ")의 언어(Lang). 안 주면 한국어.
    Report(useLang := "") {
        ul := IsObject(useLang) ? useLang : Lang("ko")
        out := ""
        for e in this.Errors
            out .= ul.Tr("dom.repError") . e . "`n"
        for w in this.Warnings
            out .= ul.Tr("dom.repWarn") . w . "`n"
        return out
    }
}
