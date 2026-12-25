#Requires AutoHotkey v2.0

; ==============================================================================
; test_actionregistry.ahk - domain/ActionRegistry.ahk 검증
;
; 현재 1.0.1 은 액션 종류가 두 곳에 하드코딩돼 있다 —
;   실행: src/ActionDispatcher.ahk:25-31 / 검증: src/Config.ahk:395-415
; 한쪽만 고쳐도 아무도 알려주지 않는다. 이 테스트는 그 둘이 한 곳으로 합쳐졌는지,
; 그리고 Register 가 세 함수의 존재를 강제해 "검증만 추가하고 실행을 빠뜨리는" 오류를
; 즉시 드러내는지 확인한다.
;
; 계약 정본: step2 계약서 §4, 동작 계약 37~46
; 실행: AutoHotkey64.exe tests\test_actionregistry.ahk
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
#Include ..\src\domain\Models.ahk
#Include ..\src\domain\Catalog.ahk
#Include ..\src\domain\ActionRegistry.ahk
#Include fixtures\CatalogFixture.ahk

T.Init("ActionRegistry")

; ------------------------------------------------------------------------------
; 기록용 가짜 실행 문맥 — 2단계에서 "Outlook 없이 검증"을 가능하게 하는 부분
; 실제 서비스 대신 호출 이력만 남긴다.
; ------------------------------------------------------------------------------
class RecordingComposer {
    Calls := []
    Result := { Ok: true, Notice: "note" }
    FillDraft(draft) {
        this.Calls.Push({ Method: "FillDraft", Draft: draft })
        return this.Result
    }
    PasteSnippet(draft) {
        this.Calls.Push({ Method: "PasteSnippet", Draft: draft })
        return this.Result
    }
}

class RecordingShell {
    Calls := []
    OpenUrl(url) {
        this.Calls.Push({ Method: "OpenUrl", Arg: url })
        return true
    }
    RunCommand(cmd) {
        this.Calls.Push({ Method: "RunCommand", Arg: cmd })
        return true
    }
}

MakeCtx() {
    return { Composer: RecordingComposer(), Shell: RecordingShell() }
}

; ------------------------------------------------------------------------------
; 1. 레지스트리 기본 (계약 37~41)
; ------------------------------------------------------------------------------

CaseDefaultsRegistered() {
    for name in ["forward", "pastesnippet", "openurl", "runcommand"]
        T.True(ActionRegistry.Has(name), "기본 액션이 등록되지 않았습니다: " . name)
}
T.Case("기본 액션 4개가 등록되어 있다", "F-060", CaseDefaultsRegistered)

CaseHasGetCaseInsensitive() {
    T.True(ActionRegistry.Has("FORWARD"), "Has 가 대소문자를 구분했습니다")
    T.True(ActionRegistry.Has("ForWard"))
    spec := ActionRegistry.Get("FORWARD")
    T.True(IsObject(spec), "Get 이 대소문자를 구분했습니다")
    T.True(spec.HasProp("Validate"))
    T.True(spec.HasProp("Prepare"))
    T.True(spec.HasProp("Execute"))
}
T.Case("Has 와 Get 은 대소문자를 무시한다", "F-060", CaseHasGetCaseInsensitive)

CaseUnknownActionThrows() {
    T.False(ActionRegistry.Has("nope"))
    T.Throws(() => ActionRegistry.Get("nope"), "", "없는 액션은 명확히 던져야 합니다")
}
T.Case("등록되지 않은 액션 조회는 던진다", "F-060", CaseUnknownActionThrows)

CaseNamesListed() {
    names := ActionRegistry.Names()
    T.True(names.Length >= 4)
    found := false
    for n in names {
        if (n = "forward")
            found := true
    }
    T.True(found, "Names 에 forward 가 없습니다")
}
T.Case("Names 가 등록된 액션을 돌려준다", "F-060", CaseNamesListed)

; ★ 이 설계의 핵심 이득: 세 짝 중 하나를 빠뜨리면 즉시 드러난다
CaseRegisterRequiresAllThree() {
    T.Throws(() => ActionRegistry.Register("bad_validate_only",
        { Label: "x", Validate: (a, b, c) => 0 }),
        "", "Prepare/Execute 없이 등록이 통과했습니다")

    T.Throws(() => ActionRegistry.Register("bad_no_execute",
        { Label: "x", Validate: (a, b, c) => 0, Prepare: (a, b, c) => 0 }),
        "", "Execute 없이 등록이 통과했습니다")

    T.Throws(() => ActionRegistry.Register("bad_no_validate",
        { Label: "x", Prepare: (a, b, c) => 0, Execute: (a, b) => 0 }),
        "", "Validate 없이 등록이 통과했습니다")
}
T.Case("세 함수가 다 없으면 Register 가 즉시 던진다", "F-061", CaseRegisterRequiresAllThree)

CaseRegisterAcceptsComplete() {
    ActionRegistry.Register("test_complete", {
        Label: "테스트",
        Validate: (menuRow, cat, result) => 0,
        Prepare: (menuRow, lv, cat) => ({ Action: "test_complete" }),
        Execute: (prepared, ctx) => true })
    T.True(ActionRegistry.Has("test_complete"))
    T.Equal(ActionRegistry.Get("test_complete").Label, "테스트")
}
T.Case("세 함수가 다 있으면 등록된다", "F-061", CaseRegisterAcceptsComplete)

CaseActionForRowDefaultsToForward() {
    plain := Fx.Item("1", "G", "I", "G1")
    T.Equal(ActionRegistry.ActionForRow(plain), "forward",
        "action 열이 없으면 forward 여야 합니다")

    withAction := Fx.Act("1", "G", "I", "OpenUrl")
    T.Equal(ActionRegistry.ActionForRow(withAction), "openurl",
        "action 열이 있으면 소문자로 정규화해 돌려줘야 합니다")
}
T.Case("ActionForRow 는 기본값이 forward 다", "F-062", CaseActionForRowDefaultsToForward)

CaseNormalizeName() {
    T.Equal(ActionRegistry.NormalizeName("  ForWard  "), "forward")
}
T.Case("NormalizeName 은 소문자로 다듬는다", "F-062", CaseNormalizeName)

; ------------------------------------------------------------------------------
; 2. forward 액션 (계약 42)
; ------------------------------------------------------------------------------

CaseForwardValidateOk() {
    cat := Fx.Standard()
    v := ValidationResult()
    ActionRegistry.Get("forward").Validate(cat.FindMenuRow(1, "Request A", "Item A"), cat, v)
    T.True(v.IsValid, "정상 행이 거부됐습니다: " . v.Report())
}
T.Case("forward: 정상 행은 통과한다", "F-063", CaseForwardValidateOk)

CaseForwardValidateEmptyTo() {
    ; 전달 행인데 to_groups 가 비어 있다
    cat := Catalog([Fx.Level("1", "L")], [Fx.Item("1", "G", "I", "")],
        [Fx.Rcpt("G1", "a@corp.example")], [])
    v := ValidationResult()
    ActionRegistry.Get("forward").Validate(cat.FindMenuRow(1, "G", "I"), cat, v)
    T.False(v.IsValid, "받는 사람이 없는 행이 통과했습니다")
}
T.Case("forward: To 가 비면 오류를 추가한다", "F-063", CaseForwardValidateEmptyTo)

CaseForwardValidateUnknownToken() {
    cat := Fx.Standard()
    v := ValidationResult()
    ; 칸에 맞지 않는 글자(주소 칸의 주소 아닌 것)는 오류
    ActionRegistry.Get("forward").Validate(Fx.Item("1", "Request A", "Item Z", "EmailTo1", "", "", "1", "", "not-an-address"), cat, v)
    T.False(v.IsValid, "칸에 맞지 않는 글자가 통과했습니다")
    T.Contains(v.Report(), "not-an-address")
    ; 주소가 없는 그룹은 경고 - 받는 사람이 그 그룹뿐이어도 "받는 사람 없음" 오류가 아니다
    v2 := ValidationResult()
    ActionRegistry.Get("forward").Validate(Fx.Item("1", "Request A", "Item Y", "Team_ZZ"), cat, v2)
    T.True(v2.IsValid, "주소 필요 그룹을 오류로 막았습니다: " . v2.Report())
    T.Contains(v2.Report(), "Team_ZZ", "주소 필요 그룹을 알리지 않습니다")
}
T.Case("forward: 칸에 맞지 않는 글자는 오류, 주소 없는 그룹은 경고", "F-063", CaseForwardValidateUnknownToken)

CaseForwardPrepareShape() {
    cat := Fx.Standard()
    p := ActionRegistry.Get("forward").Prepare(
        cat.FindMenuRow(1, "Request A", "Item A"), cat.LevelBySeq(1), cat)
    T.Equal(p.Action, "forward")
    T.True(IsObject(p.Draft), "Prepare 가 Draft 를 담아야 합니다")
    T.ArrayEqual(p.Draft.To, ["approver1@corp.example"])
    T.Equal(p.MenuPath, "Request A > Item A")
    T.Equal(p.LevelName, "MenuGroup1")
}
T.Case("forward: Prepare 가 계약된 모양을 돌려준다", "F-064", CaseForwardPrepareShape)

CaseForwardExecuteDelegates() {
    cat := Fx.Standard()
    ctx := MakeCtx()
    p := ActionRegistry.Get("forward").Prepare(
        cat.FindMenuRow(1, "Request A", "Item A"), cat.LevelBySeq(1), cat)
    T.Equal(ActionRegistry.Get("forward").Execute(p, ctx), ctx.Composer.Result, "★ 전달 결과(알릴 것)를 버렸습니다")
    T.Equal(ActionRegistry.Get("pastesnippet").Execute(p, MakeCtx()).Notice, "note", "★ 붙여넣기 결과(알릴 것)를 버렸습니다")
    T.Equal(ctx.Composer.Calls.Length, 1, "Composer 에 위임하지 않았습니다")
    T.Equal(ctx.Composer.Calls[1].Method, "FillDraft")
    T.Equal(ctx.Shell.Calls.Length, 0, "forward 가 Shell 을 건드렸습니다")
}
T.Case("forward: Execute 는 Composer 에 위임만 한다", "F-065", CaseForwardExecuteDelegates)

; ------------------------------------------------------------------------------
; 3. openurl / runcommand (계약 43~44)
; ------------------------------------------------------------------------------

ValidateExtra(actionName, extras) {
    cat := Fx.Standard()
    v := ValidationResult()
    row := Fx.ItemExtra("1", "Request A", "Item", extras)
    ActionRegistry.Get(actionName).Validate(row, cat, v)
    return v
}

CaseOpenUrlAcceptsHttp() {
    T.True(ValidateExtra("openurl", Map("target", "https://example.com/a")).IsValid)
    T.True(ValidateExtra("openurl", Map("target", "http://example.com")).IsValid)
}
T.Case("openurl: http/https 는 통과한다", "F-066", CaseOpenUrlAcceptsHttp)

CaseOpenUrlRejectsOthers() {
    T.False(ValidateExtra("openurl", Map("target", "file:///C:/x")).IsValid,
        "file:// 이 통과했습니다")
    T.False(ValidateExtra("openurl", Map("target", "C:\\x.exe")).IsValid,
        "로컬 경로가 통과했습니다")
    T.False(ValidateExtra("openurl", Map("target", "")).IsValid, "빈 대상이 통과했습니다")
    T.False(ValidateExtra("openurl", Map()).IsValid, "target 열이 없는데 통과했습니다")
}
T.Case("openurl: http/https 가 아니면 거부한다", "F-066", CaseOpenUrlRejectsOthers)

CaseRunCommandAlwaysWarns() {
    v := ValidateExtra("runcommand", Map("target", "notepad.exe"))
    T.True(v.Warnings.Length >= 1, "RunCommand 비활성 경고가 없습니다")
    T.Contains(v.Report(), "비활성")
}
T.Case("runcommand: 항상 비활성 경고를 붙인다", "F-067", CaseRunCommandAlwaysWarns)

CaseRunCommandEmptyTargetIsError() {
    T.False(ValidateExtra("runcommand", Map("target", "")).IsValid)
}
T.Case("runcommand: 대상이 비면 오류", "F-067", CaseRunCommandEmptyTargetIsError)

CaseShellDelegation() {
    cat := Fx.Standard()
    ctx := MakeCtx()
    row := Fx.Act("1", "Request A", "Item", "openurl", "https://example.com")
    p := ActionRegistry.Get("openurl").Prepare(row, cat.LevelBySeq(1), cat)
    T.Equal(p.Target, "https://example.com", "Prepare 가 Target 을 담아야 합니다")
    ActionRegistry.Get("openurl").Execute(p, ctx)
    T.Equal(ctx.Shell.Calls.Length, 1, "Shell 에 위임하지 않았습니다")
    T.Equal(ctx.Shell.Calls[1].Method, "OpenUrl")
    T.Equal(ctx.Shell.Calls[1].Arg, "https://example.com")
    T.Equal(ctx.Composer.Calls.Length, 0, "openurl 이 Composer 를 건드렸습니다")
}
T.Case("openurl: Execute 는 Shell 에 위임만 한다", "F-065", CaseShellDelegation)

; ------------------------------------------------------------------------------
; 4. pastesnippet (계약: 본문이 해석되어야 함)
; ------------------------------------------------------------------------------

; 본문이 해석되는지는 (행 × 단계) 조합에 따라 달라진다. 행에 body_override 가 없으면
; 단계의 body_id 를 봐야 하므로 Validate 에 단계를 넘긴다.
;   Validate(menuRow, catalog, result, level := "")
; 단계를 생략하면 구현이 기본 단계를 골라 해석한다.
CasePasteSnippetNeedsBody() {
    cat := Fx.Standard()
    v := ValidationResult()
    ; 3단계는 body_id = NONE 이므로 붙여넣을 본문이 없다
    ; 3번 누름 행은 body_id 가 NONE 이므로 삽입할 본문이 없다
    ActionRegistry.Get("pastesnippet").Validate(
        cat.FindMenuRow(3, "Request A", "Item A"), cat, v)
    T.False(v.IsValid, "붙여넣을 본문이 없는데 통과했습니다")
}
T.Case("pastesnippet: 본문이 없으면 오류", "F-068", CasePasteSnippetNeedsBody)

CasePasteSnippetBodyFromLevel() {
    cat := Fx.Standard()
    v := ValidationResult()
    ; 1단계는 body_id = BODY1 이므로 행에 예외가 없어도 본문이 해석된다
    ActionRegistry.Get("pastesnippet").Validate(
        cat.FindMenuRow(1, "Request A", "Item A"), cat, v)
    T.True(v.IsValid, "단계가 본문을 주는데 거부됐습니다: " . v.Report())
}
T.Case("pastesnippet: 단계가 본문을 주면 통과", "F-068", CasePasteSnippetBodyFromLevel)

CasePasteSnippetWithOverride() {
    cat := Fx.Standard()
    v := ValidationResult()
    ActionRegistry.Get("pastesnippet").Validate(
        Fx.Act("1", "Request A", "Item", "pastesnippet", "", "BODY1"), cat, v)
    T.True(v.IsValid, "body_override 가 있는데 거부됐습니다: " . v.Report())
}
T.Case("pastesnippet: body_override 가 있으면 통과", "F-068", CasePasteSnippetWithOverride)

; ------------------------------------------------------------------------------
; 5. 부작용과 문맥 (계약 45~46)
; ------------------------------------------------------------------------------

CasePrepareHasNoSideEffect() {
    cat := Fx.Standard()
    beforeLevels := cat.Levels.Length
    beforeRows := cat.MenuRows.Length
    beforeCommon := cat.GroupEmails("Common_1").Length
    row := cat.FindMenuRow(1, "Request A", "Item A")

    loop 3
        ActionRegistry.Get("forward").Prepare(row, cat.LevelBySeq(2), cat)

    T.Equal(cat.Levels.Length, beforeLevels, "Prepare 가 Catalog 를 바꿨습니다")
    T.Equal(cat.MenuRows.Length, beforeRows, "Prepare 가 Catalog 를 바꿨습니다")
    T.Equal(cat.GroupEmails("Common_1").Length, beforeCommon, "Prepare 가 그룹을 바꿨습니다")
}
T.Case("Prepare 는 부작용이 없다", "F-069", CasePrepareHasNoSideEffect)

CaseExecuteThrowsWithoutService() {
    cat := Fx.Standard()
    p := ActionRegistry.Get("forward").Prepare(
        cat.FindMenuRow(1, "Request A", "Item A"), cat.LevelBySeq(1), cat)
    T.Throws(() => ActionRegistry.Get("forward").Execute(p, {}),
        "", "Composer 가 없는데 조용히 넘어갔습니다")
    T.Throws(() => ActionRegistry.Get("forward").Execute(p, { Shell: RecordingShell() }),
        "", "Composer 가 없는데 조용히 넘어갔습니다")
}
T.Case("Execute 는 서비스가 없으면 명확히 던진다", "F-070", CaseExecuteThrowsWithoutService)

; ------------------------------------------------------------------------------
; 6. ★ 발송 금지 불변 조건 (INV-01)
; ------------------------------------------------------------------------------

CaseNoSendAnywhere() {
    cat := Fx.Standard()
    ctx := MakeCtx()
    ; 모든 기본 액션을 실행해도 Composer/Shell 외에는 아무것도 부르지 않아야 한다.
    ; 발송 메서드가 불렸다면 기록에 남는다 (RecordingComposer 에는 Send 메서드가 없으므로
    ; 호출을 시도했다면 PropertyError 로 터진다).
    row := cat.FindMenuRow(1, "Request A", "Item A")
    p := ActionRegistry.Get("forward").Prepare(row, cat.LevelBySeq(1), cat)
    ActionRegistry.Get("forward").Execute(p, ctx)

    for call in ctx.Composer.Calls
        T.NotEqual(call.Method, "Send", "발송 메서드가 호출됐습니다")
    T.Equal(ctx.Composer.Calls.Length, 1, "예상보다 많은 호출이 있었습니다")
}
T.Case("어떤 액션도 발송을 호출하지 않는다", "F-071", CaseNoSendAnywhere)

; ------------------------------------------------------------------------------
; 7. ★ 호출 규약 고정 — 핸들러는 spec.Validate(...) 메서드 문법으로만 부른다
;
; Register 는 모든 핸들러를 _Wrap 으로 감싸 저장한다. 래퍼는 spec 이 첫 인자로 들어오는
; 메서드 문법 호출에서만 인자가 맞는다. 측정: .Call(...) 이나 지역 변수에 꺼내 부르면
; spec 이 빠져 인자가 한 칸 왼쪽으로 밀린다. 한 번 밀리면 조용히 엉뚱한 값을 받는다.
; ------------------------------------------------------------------------------

; 금지 모양: .Validate.Call( / .Prepare.Call( / .Execute.Call(  그리고
;            x := ....Validate  (뒤에 괄호가 없는 대입 = 꺼내서 변수에 담기)
global HandlerCallForbidden := "i)\.(Validate|Prepare|Execute)\.Call\s*\(|:=\s*[\w.%\[\]`"()]*\.(Validate|Prepare|Execute)\b(?!\s*\()"

; 주석 줄을 뺀 코드만 돌려준다.
HandlerStripComments(src) {
    code := ""
    for line in StrSplit(src, "`n") {
        if (SubStr(Trim(line), 1, 1) = ";")
            continue
        code .= line . "`n"
    }
    return code
}

CaseHandlerForbiddenShapeIsDetectable() {
    ; 정규식이 헛돌지 않는다는 증거: 금지 모양은 잡고, 허용 모양은 놓아 준다.
    T.True(RegExMatch("x := ActionRegistry.Get(n).Validate.Call(row)", HandlerCallForbidden) > 0, ".Call 을 못 잡습니다")
    T.True(RegExMatch("spec.Prepare.Call(a, b)", HandlerCallForbidden) > 0, "Prepare.Call 을 못 잡습니다")
    T.True(RegExMatch("fn := spec.Execute", HandlerCallForbidden) > 0, "지역 변수 대입을 못 잡습니다")
    T.True(RegExMatch("fn := ActionRegistry.Get(n).Validate`n", HandlerCallForbidden) > 0, "Get() 뒤 대입을 못 잡습니다")
    T.False(RegExMatch("spec.Validate(row, cat, res)", HandlerCallForbidden) > 0, "정상 호출을 오탐합니다")
    T.False(RegExMatch("res := cat.Validate()", HandlerCallForbidden) > 0, "Catalog.Validate() 를 오탐합니다")
}
T.Case("호출 규약 가드: 금지 모양을 잡고 정상 모양은 놓아 준다", "F-072", CaseHandlerForbiddenShapeIsDetectable)

CaseNoHandlerCalledOutsideMethodSyntax() {
    scanned := 0
    sawMain := false
    offenders := ""
    Loop Files, A_ScriptDir . "\..\src\*.ahk", "R" {
        scanned++
        if (A_LoopFileName = "OutlookTemplate.ahk")
            sawMain := true
        code := HandlerStripComments(FileRead(A_LoopFileFullPath, "UTF-8"))
        if (RegExMatch(code, HandlerCallForbidden, &m))
            offenders .= A_LoopFileName . ": " . m[0] . "`n"
    }
    T.True(scanned >= 20, "src 아래 파일을 " . scanned . "개만 훑었습니다 — 경로가 틀렸을 수 있습니다")
    T.True(sawMain, "OutlookTemplate.ahk 를 훑지 못했습니다 — 핸들러를 부르는 파일입니다")
    T.Equal(offenders, "", "★ 핸들러를 .Call() 이나 지역 변수로 부르면 인자가 밀립니다. spec.Validate(...) 로 부르십시오:`n" . offenders)
}
T.Case("★ 핸들러는 메서드 문법으로만 부른다", "F-072", CaseNoHandlerCalledOutsideMethodSyntax)

; 설정 창과 미리보기가 같이 쓰는 표시 · 사용 규칙
CaseDisplayRules() {
    T.Equal(ActionRegistry.DisplayName(""), "전달")
    T.Equal(ActionRegistry.DisplayName("forward"), "전달")
    T.Equal(ActionRegistry.DisplayName("PasteSnippet"), "상용구 삽입")
    T.Equal(ActionRegistry.DisplayName("openurl"), "URL 열기")
    T.Equal(ActionRegistry.DisplayName("runcommand"), "명령 실행")
    T.Equal(ActionRegistry.DisplayName("  OpenUrl "), "URL 열기", "앞뒤 공백 · 대소문자를 가리면 안 됩니다")
    T.Equal(ActionRegistry.DisplayName("무언가새로운것"), "무언가새로운것", "모르는 동작은 이름 그대로")

    T.True(ActionRegistry.UsesRecipients(""))
    T.True(ActionRegistry.UsesRecipients("Forward"))
    T.False(ActionRegistry.UsesRecipients("pastesnippet"))
    T.False(ActionRegistry.UsesRecipients("openurl"))
    T.False(ActionRegistry.UsesRecipients("모르는동작"))

    T.True(ActionRegistry.UsesBody(""))
    T.True(ActionRegistry.UsesBody("pastesnippet"))
    T.False(ActionRegistry.UsesBody("openurl"))
}
T.Case("동작 이름 · 수신자/본문 사용 규칙이 한 곳에서 나온다", "F-060", CaseDisplayRules)

ExitApp T.Summary()
