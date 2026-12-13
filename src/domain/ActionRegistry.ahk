#Requires AutoHotkey v2.0

; ==============================================================================
; ActionRegistry.ahk
; App08 L1 순수 도메인: 액션 검증, 실행 준비, 실행 위임 레지스트리
;
; 설계 원칙:
; 1. L1 순수 도메인 계층 — #Include 금지, 파일 I/O 금지, GUI 금지, OS 제어 금지.
; 2. 단일 진실 공급원(SSOT) — 액션 검증(Validate), 실행 준비(Prepare), 실행(Execute)을
;    단일 레지스트리에 통합 등록하여 검증과 실행 불일치를 방지합니다.
; 3. 부작용 없는 Prepare — 미리보기와 실제 실행이 동일한 Prepare 함수를 공유하며
;    Catalog 인스턴스를 수정하지 않습니다.
; 4. 발송 금지 — 초안 작성 및 외부 서비스 위임까지만 수행하며 직접 발송하지 않습니다.
; ==============================================================================

class ActionRegistry {
    static _actions := Map()
    static _order := []
    static _initialized := false

    ; 클래스 로드 시 자동 초기화
    static __New() {
        this._EnsureInitialized()
    }

    ; 지연 초기화 안전장치
    static _EnsureInitialized() {
        if (!this._initialized) {
            this._initialized := true
            this._actions := Map()
            this._actions.CaseSense := "Off"
            this._order := []
            this._RegisterDefaults()
        }
    }

    ; --------------------------------------------------------------------------
    ; 기본 등록 액션 (forward, pastesnippet, openurl, runcommand)
    ; --------------------------------------------------------------------------
    static _RegisterDefaults() {
        this.Register("forward", {
            Label: "전달",  ; i18n-keep
            Validate: ActionRegistry._ValidateForward.Bind(ActionRegistry),
            Prepare: ActionRegistry._PrepareForward.Bind(ActionRegistry),
            Execute: ActionRegistry._ExecuteForward.Bind(ActionRegistry),
            RequiresTo: true
        })

        this.Register("pastesnippet", {
            Label: "상용구 삽입",  ; i18n-keep
            Validate: ActionRegistry._ValidatePasteSnippet.Bind(ActionRegistry),
            Prepare: ActionRegistry._PreparePasteSnippet.Bind(ActionRegistry),
            Execute: ActionRegistry._ExecutePasteSnippet.Bind(ActionRegistry),
            RequiresTo: false
        })

        this.Register("openurl", {
            Label: "URL 열기",  ; i18n-keep
            Validate: ActionRegistry._ValidateOpenUrl.Bind(ActionRegistry),
            Prepare: ActionRegistry._PrepareOpenUrl.Bind(ActionRegistry),
            Execute: ActionRegistry._ExecuteOpenUrl.Bind(ActionRegistry),
            RequiresTo: false
        })

        this.Register("runcommand", {
            Label: "명령 실행",  ; i18n-keep
            Validate: ActionRegistry._ValidateRunCommand.Bind(ActionRegistry),
            Prepare: ActionRegistry._PrepareRunCommand.Bind(ActionRegistry),
            Execute: ActionRegistry._ExecuteRunCommand.Bind(ActionRegistry),
            RequiresTo: false
        })
    }

    ; --------------------------------------------------------------------------
    ; 공개 레지스트리 API
    ; --------------------------------------------------------------------------

    ; 액션 등록: Validate, Prepare, Execute 필수 함수 검증
    static Register(name, spec) {
        this._EnsureInitialized()
        if (name == "") {
            throw ValueError("Action name is empty.")
        }
        if (!IsObject(spec)) {
            throw ValueError("Action spec must be an object: " . name)
        }

        ; 필수 함수 세 개(Validate, Prepare, Execute) 존재 여부 검사
        for fnName in ["Validate", "Prepare", "Execute"] {
            hasFn := false
            try {
                if (HasMethod(spec, fnName)) {
                    hasFn := true
                } else if (HasProp(spec, fnName) && HasMethod(spec.%fnName%)) {
                    hasFn := true
                }
            }
            if (!hasFn) {
                throw ValueError("Action spec lacks a required function: " . fnName . " (" . name . ")")
            }
        }

        norm := this.NormalizeName(name)
        if (!this._actions.Has(norm)) {
            this._order.Push(norm)
        }
        ; 모든 핸들러를 같은 종류(_Wrap)로 맞춰 저장한다. 호출부는 spec.Validate(...) 메서드 문법이고,
        ; 그러면 AHK 가 spec 을 첫 인자로 끼워 넣는다. 래퍼가 그 spec 을 떼어 내므로
        ; 핸들러는 언제나 진짜 인자만 받는다. (호출자의 spec 은 건드리지 않고 얕은 복사본을 둔다.)
        stored := {}
        for propName, propVal in spec.OwnProps() {
            stored.%propName% := propVal
        }
        for fnName in ["Validate", "Prepare", "Execute"] {
            stored.%fnName% := this._Wrap(spec.%fnName%)
        }
        this._actions[norm] := stored
        return this
    }

    ; 액션 등록 여부 확인 (대소문자 무시)
    static Has(name) {
        this._EnsureInitialized()
        if (name == "") {
            return false
        }
        return this._actions.Has(this.NormalizeName(name))
    }

    ; 등록된 액션 spec 조회 (미등록 시 ValueError 발생)
    static Get(name) {
        this._EnsureInitialized()
        norm := this.NormalizeName(name)
        if (norm == "" || !this._actions.Has(norm)) {
            throw ValueError("Unsupported action: " . name)
        }
        return this._actions[norm]
    }

    ; 등록된 액션 이름 배열 (등록 순서 보존)
    static Names() {
        this._EnsureInitialized()
        resultList := []
        for actName in this._order {
            resultList.Push(actName)
        }
        return resultList
    }

    ; 등록된 동작 이름을 사람에게 보여줄 한 줄로. 오류 문구가 "쓸 수 있는 것" 을
    ; 직접 말할 수 있게 한다 - 목록을 문구에 베껴 두면 동작이 늘 때 어긋난다.
    static NamesText() {
        out := ""
        for actName in this.Names()
            out .= (out = "" ? "" : ", ") . actName
        return out
    }

    ; 식별자 정규화 (공백 제거 후 소문자 변환)
    static NormalizeName(raw) {
        if (raw == "") {
            return ""
        }
        return StrLower(Trim(String(raw)))
    }

    ; 화면에 보여줄 동작 이름. 빈 값은 전달, 등록된 동작은 Label, 모르는 동작은 이름 그대로.
    ; ★ 설정 창과 미리보기가 같은 이름을 보이도록 여기 한 곳에서 정한다.
    ; useLang: 화면 언어(Lang). 안 주면 등록된 Label(한국어). 저장되는 이름(forward 등)은 바뀌지 않는다.
    ;   표에 없는(나중에 등록한) 동작은 Label 그대로다.
    static DisplayName(action, useLang := 0) {
        this._EnsureInitialized()
        norm := this.NormalizeName(action)
        if (norm == "")
            norm := "forward"
        if (IsObject(useLang) && HasMethod(useLang, "Tr")) {
            switch norm {
                case "forward": return useLang.Tr("action.forward")
                case "pastesnippet": return useLang.Tr("action.pastesnippet")
                case "openurl": return useLang.Tr("action.openurl")
                case "runcommand": return useLang.Tr("action.runcommand")
            }
        }
        if this._actions.Has(norm) && HasProp(this._actions[norm], "Label")
            return this._actions[norm].Label
        return norm
    }

    ; 받는 사람 · 참조를 **실제로 쓰는** 동작인가. 전달뿐이다 (빈 값은 전달).
    ; 전달이 아닌 행에 결재 단계의 수신자를 보여주면 "상용구를 넣으면 이 사람들에게
    ; 간다" 고 읽는다. 그런 일은 없다. 설정 창과 미리보기가 이 규칙을 같이 쓴다.
    static UsesRecipients(action) {
        norm := this.NormalizeName(action)
        return (norm == "" || norm == "forward")
    }

    ; 본문을 실제로 쓰는 동작인가 (전달 본문 / 삽입할 상용구)
    static UsesBody(action) {
        norm := this.NormalizeName(action)
        return (norm == "" || norm == "forward" || norm == "pastesnippet")
    }

    ; 메뉴 행에 정의된 액션 이름 결정 (기본값: "forward")
    static ActionForRow(menuRow) {
        this._EnsureInitialized()
        if (!IsObject(menuRow)) {
            return "forward"
        }
        if (HasProp(menuRow, "ExtraColumns") && IsObject(menuRow.ExtraColumns)) {
            for colKey, colVal in menuRow.ExtraColumns {
                if (StrLower(colKey) == "action") {
                    trimmedVal := Trim(colVal)
                    if (trimmedVal != "") {
                        return this.NormalizeName(trimmedVal)
                    }
                    break
                }
            }
        }
        if (HasProp(menuRow, "Action") && menuRow.Action != "") {
            return this.NormalizeName(menuRow.Action)
        }
        return "forward"
    }

    ; --------------------------------------------------------------------------
    ; 핸들러 래퍼
    ; spec.Validate(a, b) 처럼 메서드 문법으로 부르면 AHK 는 spec 을 첫 인자로 넘긴다.
    ; 핸들러가 static 메서드인지 평범한 함수인지에 따라 인자가 밀리므로, 저장할 때
    ; 전부 이 래퍼로 감싼다. self 가 spec 을 흡수하고 fn 은 진짜 인자만 받는다.
    ; 호출부에서 .Call() 이나 지역 변수로 꺼내 부르면 인자가 밀린다 — 쓰지 말 것.
    ; --------------------------------------------------------------------------
    static _Wrap(fn) {
        return (self, args*) => fn(args*)
    }

    ; --------------------------------------------------------------------------
    ; 도메인 보조 헬퍼
    ; --------------------------------------------------------------------------

    ; 언어를 안 주면 한국어 (예전 부르는 곳 · 시험은 그대로 한국어를 받는다)
    static _L(useLang) {
        return IsObject(useLang) ? useLang : Lang("ko")
    }

    ; 메뉴 행의 소스 위치 문자열 생성
    static _GetLocation(menuRow, ul := "") {
        if (!IsObject(menuRow)) {
            return ActionRegistry._L(ul).Tr("dom.arLocMenu")
        }
        try {
            if (HasMethod(RowMapper, "Where")) {
                wherePrefix := Trim(RowMapper.Where(menuRow, ul))
                if (wherePrefix != "") {
                    return wherePrefix
                }
            }
        }
        l1 := HasProp(menuRow, "Level1") ? menuRow.Level1 : ""
        l2 := HasProp(menuRow, "Level2") ? menuRow.Level2 : ""
        if (l1 != "" || l2 != "") {
            return l1 . " > " . l2
        }
        return "menus_current.tsv"
    }

    ; 메뉴 경로 문자열 포맷
    static _FormatMenuPath(menuRow) {
        if (!IsObject(menuRow)) {
            return ""
        }
        l1 := HasProp(menuRow, "Level1") ? menuRow.Level1 : ""
        l2 := HasProp(menuRow, "Level2") ? menuRow.Level2 : ""
        if (l1 != "" && l2 != "") {
            return l1 . " > " . l2
        }
        return (l1 != "") ? l1 : l2
    }

    ; 메뉴 행의 target 열 값 읽기 (ExtraColumns 우선)
    static _GetTarget(menuRow) {
        if (!IsObject(menuRow)) {
            return ""
        }
        if (HasProp(menuRow, "ExtraColumns") && IsObject(menuRow.ExtraColumns)) {
            for colKey, colVal in menuRow.ExtraColumns {
                if (StrLower(colKey) == "target") {
                    return Trim(colVal)
                }
            }
        }
        if (HasProp(menuRow, "Target")) {
            return Trim(menuRow.Target)
        }
        return ""
    }

    ; 결재 단계 객체 결정 도우미.
    ; DEC-10 이후 단계는 **표시 이름**에만 쓰인다. 수신자·본문 계산에는 쓰이지 않는다.
    ; 행이 자기 seq 를 들고 있으므로 catalog 에서 바로 찾을 수 있다.
    static _ResolveLevel(menuRow, catalog, level := "") {
        if (IsObject(level) || (level != "" && !IsObject(level))) {
            return level
        }
        if (!IsObject(catalog) || !HasProp(catalog, "Levels") || !IsObject(catalog.Levels)) {
            return ""
        }
        if (IsObject(menuRow) && HasProp(menuRow, "Seq") && HasMethod(catalog, "LevelBySeq")) {
            found := catalog.LevelBySeq(menuRow.Seq)
            if (IsObject(found)) {
                return found
            }
        }
        if (catalog.Levels.Length > 0) {
            return catalog.Levels[1]
        }
        return ""
    }

    ; --------------------------------------------------------------------------
    ; 기본 액션 구현: forward (전달 초안 작성)
    ; --------------------------------------------------------------------------

    static _ValidateForward(menuRow, catalog, result, level := "", useLang := "") {
        ul := ActionRegistry._L(useLang)
        loc := ActionRegistry._GetLocation(menuRow, ul)

        draft := ""
        try {
            if (IsObject(catalog) && HasMethod(catalog, "BuildComposeDraft")) {
                draft := catalog.BuildComposeDraft(menuRow)
            }
        } catch as err {
            result.AddError(loc, ul.Tr("dom.arDraftFail", ul.ErrText(err)))
            return
        }

        if (!IsObject(draft)) {
            result.AddError(loc, ul.Tr("dom.arNoDraft"))
            return
        }

        ; FinalTo (또는 To) 비어있음 검사
        toCount := 0
        if (HasProp(draft, "FinalTo") && IsObject(draft.FinalTo)) {
            toCount := draft.FinalTo.Length
        } else if (HasProp(draft, "To") && IsObject(draft.To)) {
            toCount := draft.To.Length
        }
        ; 주소가 필요한 그룹만 있어 0명인 줄은 "비었다" 가 아니다 - 그 그룹을 따로 알린다 (Catalog [오류 12] 와 같다).
        ; ★ 받는 사람(To) 칸의 주소 필요 그룹만 센다. 참조(Cc) 칸에만 있으면 To 는 정말 비었다.
        pendingList := (HasProp(draft, "PendingGroups") && IsObject(draft.PendingGroups)) ? draft.PendingGroups : []
        toPending := 0
        if (toCount == 0 && IsObject(catalog) && HasMethod(catalog, "ClassifyRecipientCell") && HasProp(menuRow, "ToGroups")) {
            for one in catalog.ClassifyRecipientCell("groups", menuRow.ToGroups) {
                if (one.Class = "pending")
                    toPending++
            }
        }
        if (toCount == 0 && toPending = 0) {
            result.AddError(loc, ul.Tr("dom.arNoTo"), ul.Tr("dom.arNoToHint"))
        }
        for grp in pendingList
            result.AddWarning(loc, ul.Tr("dom.arPendingGroup", grp), ul.Tr("dom.arPendingGroupHint"))

        ; 알 수 없는 수신 그룹 토큰 검사 (유사 이름 추천 포함)
        if (HasProp(draft, "UnknownTokens") && IsObject(draft.UnknownTokens)) {
            for tok in draft.UnknownTokens {
                suggested := ""
                if (IsObject(catalog) && HasMethod(catalog, "SuggestGroup")) {
                    suggested := catalog.SuggestGroup(tok)
                }
                hintMsg := (suggested != "") ? ul.Tr("dom.arSuggest", suggested) : ul.Tr("dom.arCheckGroup")
                result.AddError(loc, ul.Tr("dom.arUnknownGroup", tok), hintMsg)
            }
        }

        ; 본문 템플릿 누락 검사
        if (HasProp(draft, "MissingBodyId") && draft.MissingBodyId != "") {
            result.AddError(loc, ul.Tr("dom.arNoBodyTpl", draft.MissingBodyId), ul.Tr("dom.arCheckBody"))
        }
    }

    static _PrepareForward(menuRow, level, catalog) {
        draft := catalog.BuildComposeDraft(menuRow)
        menuPathStr := (draft.MenuPath != "") ? draft.MenuPath : ActionRegistry._FormatMenuPath(menuRow)
        levelNameStr := (IsObject(level) && HasProp(level, "Name")) ? level.Name : draft.LevelName
        return {
            Action: "forward",
            Draft: draft,
            Target: "",
            MenuPath: menuPathStr,
            LevelName: levelNameStr
        }
    }

    static _ExecuteForward(prepared, ctx) {
        if (!IsObject(ctx) || !HasProp(ctx, "Composer") || !IsObject(ctx.Composer) || !HasMethod(ctx.Composer, "FillDraft")) {
            throw PropertyError("ctx needs a Composer.FillDraft service.")
        }
        ctx.Composer.FillDraft(prepared.Draft)
    }

    ; --------------------------------------------------------------------------
    ; 기본 액션 구현: pastesnippet (활성 입력칸에 본문 상용구 삽입)
    ; --------------------------------------------------------------------------

    ; ★★ **없는 본문 ID 는 여기서 보지 않는다.** Catalog.Validate 의 [오류 8] 이
    ;    모든 행에 대해 이미 본다. 둘 다 보면 한 문제에 오류가 두 줄 나오고,
    ;    사람은 문제가 두 개라고 읽는다. 한 규칙은 한 곳이 맡는다.
    ;
    ;    여기가 맡는 것은 **이 동작에만 필요한 조건**이다: 상용구 삽입은 넣을
    ;    본문이 있어야 뜻이 있다. [오류 8] 은 빈 값과 NONE 을 건너뛰므로
    ;    (전달 행에는 본문이 없어도 되니까) 그 자리는 여기만 본다.
    static _ValidatePasteSnippet(menuRow, catalog, result, level := "", useLang := "") {
        ul := ActionRegistry._L(useLang)
        loc := ActionRegistry._GetLocation(menuRow, ul)

        ; DEC-10: 본문은 행이 직접 적는다. 단계에서 물려받지 않는다.
        bodyId := ""
        if (IsObject(menuRow) && HasProp(menuRow, "BodyId"))
            bodyId := Trim(menuRow.BodyId)

        if (bodyId == "" || StrUpper(bodyId) == "NONE") {
            result.AddError(loc, ul.Tr("dom.arNoBodyId"), ul.Tr("dom.arNoBodyIdHint"))
        }
    }

    static _PreparePasteSnippet(menuRow, level, catalog) {
        draft := catalog.BuildComposeDraft(menuRow)
        menuPathStr := (draft.MenuPath != "") ? draft.MenuPath : ActionRegistry._FormatMenuPath(menuRow)
        levelNameStr := (IsObject(level) && HasProp(level, "Name")) ? level.Name : draft.LevelName
        return {
            Action: "pastesnippet",
            Draft: draft,
            Target: "",
            MenuPath: menuPathStr,
            LevelName: levelNameStr
        }
    }

    static _ExecutePasteSnippet(prepared, ctx) {
        if (!IsObject(ctx) || !HasProp(ctx, "Composer") || !IsObject(ctx.Composer) || !HasMethod(ctx.Composer, "PasteSnippet")) {
            throw PropertyError("ctx needs a Composer.PasteSnippet service.")
        }
        ctx.Composer.PasteSnippet(prepared.Draft)
    }

    ; --------------------------------------------------------------------------
    ; 기본 액션 구현: openurl (HTTP/HTTPS 주소 열기)
    ; --------------------------------------------------------------------------

    static _ValidateOpenUrl(menuRow, catalog, result, level := "", useLang := "") {
        ul := ActionRegistry._L(useLang)
        loc := ActionRegistry._GetLocation(menuRow, ul)
        targetUrl := ActionRegistry._GetTarget(menuRow)

        if (targetUrl == "") {
            result.AddError(loc, ul.Tr("dom.arNoUrl"), ul.Tr("dom.arNoUrlHint"))
        } else if (!RegExMatch(targetUrl, "i)^https?://")) {
            result.AddError(loc, ul.Tr("dom.arBadUrl", targetUrl), ul.Tr("dom.arBadUrlHint"))
        }
    }

    static _PrepareOpenUrl(menuRow, level, catalog) {
        targetUrl := ActionRegistry._GetTarget(menuRow)
        menuPathStr := ActionRegistry._FormatMenuPath(menuRow)
        levelNameStr := (IsObject(level) && HasProp(level, "Name")) ? level.Name : ""
        return {
            Action: "openurl",
            Draft: "",
            Target: targetUrl,
            MenuPath: menuPathStr,
            LevelName: levelNameStr
        }
    }

    static _ExecuteOpenUrl(prepared, ctx) {
        if (!IsObject(ctx) || !HasProp(ctx, "Shell") || !IsObject(ctx.Shell) || !HasMethod(ctx.Shell, "OpenUrl")) {
            throw PropertyError("ctx needs a Shell.OpenUrl service.")
        }
        ctx.Shell.OpenUrl(prepared.Target)
    }

    ; --------------------------------------------------------------------------
    ; 기본 액션 구현: runcommand (명령 실행)
    ; --------------------------------------------------------------------------

    static _ValidateRunCommand(menuRow, catalog, result, level := "", useLang := "") {
        ul := ActionRegistry._L(useLang)
        loc := ActionRegistry._GetLocation(menuRow, ul)
        targetCmd := ActionRegistry._GetTarget(menuRow)

        if (targetCmd == "") {
            result.AddError(loc, ul.Tr("dom.arNoCmd"), ul.Tr("dom.arNoCmdHint"))
        }
        result.AddWarning(loc, ul.Tr("dom.arRunWarn"))
    }

    static _PrepareRunCommand(menuRow, level, catalog) {
        targetCmd := ActionRegistry._GetTarget(menuRow)
        menuPathStr := ActionRegistry._FormatMenuPath(menuRow)
        levelNameStr := (IsObject(level) && HasProp(level, "Name")) ? level.Name : ""
        return {
            Action: "runcommand",
            Draft: "",
            Target: targetCmd,
            MenuPath: menuPathStr,
            LevelName: levelNameStr
        }
    }

    static _ExecuteRunCommand(prepared, ctx) {
        if (!IsObject(ctx) || !HasProp(ctx, "Shell") || !IsObject(ctx.Shell) || !HasMethod(ctx.Shell, "RunCommand")) {
            throw PropertyError("ctx needs a Shell.RunCommand service.")
        }
        ctx.Shell.RunCommand(prepared.Target)
    }
}
