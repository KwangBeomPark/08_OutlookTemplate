#Requires AutoHotkey v2.0

; ==============================================================================
; test_wiring.ahk - app/Wiring.ahk 와 infra/ShellRunner.ahk 검증
;
; 조립 루트(src/OutlookTemplate.ahk)는 테스트가 #Include 할 수 없다.
; 포함하면 앱이 실제로 떠버리고 단축키와 트레이가 등록된다.
; 그래서 배선에서 **판단이 들어가는 부분**은 전부 이 두 파일로 빼놓았고,
; 이 테스트가 그 부분을 Outlook 도 브라우저도 없이 검증한다.
;
; 여기서 꼭 지켜야 하는 것 두 가지:
;   1. PasteSnippet 은 Enter 를 절대 내보내지 않는다 (INV-01: 앱은 메일을 보내지 않는다).
;   2. RunCommand 는 확인 절차가 없으면 아예 실행하지 않는다 (SPEC NG-05).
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
#Include ..\src\infra\HtmlClipboard.ahk
#Include ..\src\infra\CsvStore.ahk
#Include ..\src\domain\I18n.ahk
#Include ..\src\domain\StringsCore.ahk
#Include ..\src\domain\StringsSettings.ahk
#Include ..\src\domain\StringsPreview.ahk
#Include ..\src\domain\StringsRoot.ahk
#Include ..\src\domain\StringsWorkbook.ahk
#Include ..\src\domain\StringsData.ahk
#Include ..\src\domain\StringsDomain.ahk
#Include ..\src\infra\ClipboardService.ahk
#Include ..\src\infra\WindowDriver.ahk
#Include ..\src\infra\ShellRunner.ahk
#Include ..\src\domain\I18n.ahk
#Include ..\src\domain\StringsCore.ahk
#Include ..\src\domain\StringsSettings.ahk
#Include ..\src\domain\StringsPreview.ahk
#Include ..\src\domain\StringsRoot.ahk
#Include ..\src\domain\StringsWorkbook.ahk
#Include ..\src\domain\StringsData.ahk
#Include ..\src\domain\StringsDomain.ahk
#Include ..\src\domain\Models.ahk
#Include ..\src\domain\HtmlTidy.ahk
#Include ..\src\domain\Catalog.ahk
#Include ..\src\domain\ActionRegistry.ahk
#Include ..\src\app\ComposeAdapter.ahk
#Include ..\src\app\Wiring.ahk
#Include fixtures\FakeWindowDriver.ahk
#Include fixtures\MemoryClipboard.ahk
#Include fixtures\CatalogFixture.ahk

T.Init("Wiring")

global WiringSrc := A_ScriptDir . "\..\src\app\Wiring.ahk"
global ShellSrc := A_ScriptDir . "\..\src\infra\ShellRunner.ahk"
global RootSrc := A_ScriptDir . "\..\src\OutlookTemplate.ahk"

; ------------------------------------------------------------------------------
; 테스트용 가짜들
; ------------------------------------------------------------------------------

; ComposeService 자리에 들어간다. 호출만 기록하고 Outlook 을 건드리지 않는다.
class RecordingService {
    Calls := []
    Result := ""
    Boom := ""

    __New(result := "") {
        this.Result := IsObject(result) ? result : { Ok: true, Stage: "Completed" }
    }

    Execute(draft) {
        this.Calls.Push(draft)
        if IsObject(this.Boom)
            throw this.Boom
        return this.Result
    }
}

; ShellRunner 의 runFn 자리. Run 을 부르지 않고 무엇을 띄우려 했는지만 기록한다.
class RunLog {
    Targets := []

    Take(target) {
        this.Targets.Push(target)
    }
}

; 전달 초안 하나를 만든다 (Catalog 를 거치지 않고 필요한 칸만 채운다).
MakeDraft(html := "", plain := "", fileName := "") {
    d := ComposeDraft()
    d.To := ["a@example.com"]
    d.Cc := []
    d.HtmlBody := html
    d.PlainBody := plain
    d.BodyFileName := fileName
    return d
}

; data 폴더를 흉내낸 임시 폴더에 본문 파일 하나를 UTF-8(BOM) 로 쓴다.
SeedBodyFile(relPath, html) {
    dir := T.TempDir()
    full := dir . "\" . StrReplace(relPath, "/", "\")
    parent := SubStr(full, 1, InStr(full, "\", , -1) - 1)
    if !DirExist(parent)
        DirCreate(parent)
    f := FileOpen(full, "w", "UTF-8")
    f.Write(html)
    f.Close()
    return dir
}

; ==============================================================================
; 1. BodyLoader - 경로 안전 (data 폴더를 벗어날 수 없다)
; ==============================================================================

CaseSafePathAccepts() {
    T.NoThrow(() => BodyLoader.AssertSafeRelative("approval.html"),
        "단순 파일 이름을 거부했습니다")
    T.NoThrow(() => BodyLoader.AssertSafeRelative("templates/emailBody01.html"),
        "옛 형식의 하위 폴더 경로를 거부했습니다")
    T.NoThrow(() => BodyLoader.AssertSafeRelative("templates\emailBody01.html"),
        "역슬래시 하위 폴더 경로를 거부했습니다")
}
T.Case("안전한 상대 경로는 통과한다", "F-170", CaseSafePathAccepts)

CaseSafePathRejectsEscape() {
    T.Throws(() => BodyLoader.AssertSafeRelative("..\..\Windows\win.ini"), "상위 폴더",
        "상위 폴더 탈출을 통과시켰습니다")
    T.Throws(() => BodyLoader.AssertSafeRelative("templates/../../secret.html"), "상위 폴더",
        "경로 중간의 .. 를 통과시켰습니다")
    T.Throws(() => BodyLoader.AssertSafeRelative("C:\Windows\win.ini"), "드라이브",
        "절대 경로를 통과시켰습니다")
    T.Throws(() => BodyLoader.AssertSafeRelative("\\server\share\x.html"), "상대 경로",
        "UNC 경로를 통과시켰습니다")
    T.Throws(() => BodyLoader.AssertSafeRelative("/etc/passwd"), "상대 경로",
        "루트 경로를 통과시켰습니다")
    T.Throws(() => BodyLoader.AssertSafeRelative(""), "비어",
        "빈 이름을 통과시켰습니다")
}
T.Case("★ data 폴더를 벗어나는 경로는 거부한다", "F-170", CaseSafePathRejectsEscape)

; ==============================================================================
; 2. BodyLoader - 실제 파일 읽기 (옛 배치와 새 배치 둘 다)
; ==============================================================================

CaseFillLegacyLayout() {
    dir := SeedBodyFile("templates/emailBody01.html", "<p>안녕하세요</p>")
    prep := { Action: "forward", Draft: MakeDraft("", "", "templates/emailBody01.html") }

    T.True(BodyLoader.Fill(prep, dir), "옛 배치(data 폴더 기준)에서 본문을 못 읽었습니다")
    T.Contains(prep.Draft.HtmlBody, "안녕하세요", "HtmlBody 가 채워지지 않았습니다")
    T.Contains(prep.Draft.PlainBody, "안녕하세요", "PlainBody 가 채워지지 않았습니다")
    T.False(InStr(prep.Draft.PlainBody, "<p>") > 0, "PlainBody 에 태그가 남아 있습니다")
}
T.Case("옛 배치(data/templates/*.html)에서 본문을 읽는다", "F-171", CaseFillLegacyLayout)

CaseFillNewLayout() {
    dir := SeedBodyFile("bodies/approval.html", "<div>결재 요청</div>")
    prep := { Action: "forward", Draft: MakeDraft("", "", "approval.html") }

    T.True(BodyLoader.Fill(prep, dir), "새 배치(bodies 폴더 기준)에서 본문을 못 읽었습니다")
    T.Contains(prep.Draft.HtmlBody, "결재 요청", "HtmlBody 가 채워지지 않았습니다")
}
T.Case("새 배치(data/bodies/*.html)에서 본문을 읽는다", "F-171", CaseFillNewLayout)

CaseFillMissingFileNamesIt() {
    dir := T.TempDir()
    prep := { Action: "forward", Draft: MakeDraft("", "", "nowhere.html") }
    T.Throws(() => BodyLoader.Fill(prep, dir), "nowhere.html",
        "없는 본문 파일인데 파일 이름을 알려주지 않았습니다")
}
T.Case("본문 파일이 없으면 이름을 말하며 던진다", "F-171", CaseFillMissingFileNamesIt)

; 앱이 만든 빈 본문은 0 바이트가 아니라 HTML 틀이 있다. 그대로 붙여넣으면 아무것도 안 들어가고 말도 없다.
CaseFillLeavesEmptyDocumentEmpty() {
    dir := SeedBodyFile("bodies/empty.html", HtmlTidy.EmptyDocument())
    prep := { Action: "forward", Draft: MakeDraft("", "", "empty.html") }
    T.True(BodyLoader.Fill(prep, dir))
    T.Equal(prep.Draft.HtmlBody . prep.Draft.PlainBody, "", "★ 빈 문서를 본문으로 넣으려 합니다")

    dir := SeedBodyFile("bodies/picture.html", HtmlTidy.WrapDocument("<img src='cid:a'>"))
    prep := { Action: "forward", Draft: MakeDraft("", "", "picture.html") }
    T.True(BodyLoader.Fill(prep, dir))
    T.Contains(prep.Draft.HtmlBody, "<img", "★ 그림만 있는 본문을 비었다고 했습니다")
}
T.Case("★ 틀만 있는 본문 파일은 빈 본문이다", "F-171", CaseFillLeavesEmptyDocumentEmpty)

CaseFillSkipsDirectoryWithBodyName() {
    ; 설정 폴더 바로 아래에 body9.html 이라는 **폴더**가 있고, 진짜 파일은 bodies 안에 있다
    dir := SeedBodyFile("bodies/body9.html", "<p>진짜 본문</p>")
    DirCreate(dir . "\body9.html")
    prep := { Action: "forward", Draft: MakeDraft("", "", "body9.html") }
    T.True(BodyLoader.Fill(prep, dir), "★ 폴더를 본문 파일로 집었습니다")
    T.Contains(prep.Draft.HtmlBody, "진짜 본문")

    ; 폴더뿐이면 파일이 없는 것이다
    dir2 := T.TempDir()
    DirCreate(dir2 . "\body9.html")
    prep2 := { Action: "forward", Draft: MakeDraft("", "", "body9.html") }
    T.Throws(() => BodyLoader.Fill(prep2, dir2), "body9.html", "★ 폴더를 본문 파일로 읽으려 했습니다")
}
T.Case("★ 본문 이름의 폴더는 파일로 세지 않는다", "F-171", CaseFillSkipsDirectoryWithBodyName)

CaseFillLeavesExistingBody() {
    dir := SeedBodyFile("bodies/approval.html", "<p>파일 내용</p>")
    prep := { Action: "forward", Draft: MakeDraft("<p>이미 있던 내용</p>", "", "approval.html") }

    T.False(BodyLoader.Fill(prep, dir), "이미 내용이 있는데 파일을 읽었습니다")
    T.Contains(prep.Draft.HtmlBody, "이미 있던 내용", "있던 본문을 덮어썼습니다")
}
T.Case("이미 본문이 있으면 건드리지 않는다", "F-171", CaseFillLeavesExistingBody)

CaseFillKeepsPlainBody() {
    dir := SeedBodyFile("bodies/approval.html", "<p>HTML 쪽</p>")
    d := MakeDraft("", "직접 쓴 평문", "approval.html")
    prep := { Action: "forward", Draft: d }

    BodyLoader.Fill(prep, dir)
    T.Equal(d.PlainBody, "직접 쓴 평문", "이미 있던 PlainBody 를 덮어썼습니다")
}
T.Case("PlainBody 가 이미 있으면 덮어쓰지 않는다", "F-171", CaseFillKeepsPlainBody)

CaseFillIgnoresNonDraftActions() {
    dir := T.TempDir()
    ; openurl / runcommand 의 Prepare 결과는 Draft 가 "" 다
    prep := { Action: "openurl", Draft: "", Target: "https://example.com" }
    T.False(BodyLoader.Fill(prep, dir), "Draft 가 없는데 뭔가 했습니다")
    T.NoThrow(() => BodyLoader.Fill(prep, dir), "Draft 가 없다고 던졌습니다")
    T.NoThrow(() => BodyLoader.Fill("", dir), "prepared 가 객체가 아니라고 던졌습니다")
}
T.Case("Draft 가 없는 액션에서는 아무것도 하지 않는다", "F-171", CaseFillIgnoresNonDraftActions)

CaseFillNoFileNameIsNotAnError() {
    dir := T.TempDir()
    prep := { Action: "forward", Draft: MakeDraft("", "", "") }
    T.False(BodyLoader.Fill(prep, dir), "본문 파일 이름이 없는데 뭔가 했습니다")
    T.NoThrow(() => BodyLoader.Fill(prep, dir),
        "본문 없는 메뉴(NONE)에서 던졌습니다. 본문 없는 전달도 정상입니다")
}
T.Case("본문 파일 이름이 없으면 조용히 넘어간다", "F-171", CaseFillNoFileNameIsNotAnError)

; ==============================================================================
; 3. ComposerBridge - FillDraft 는 위임만 한다
; ==============================================================================

CaseBridgeDelegatesFillDraft() {
    svc := RecordingService({ Ok: true, Stage: "Completed", Message: "완료" })
    bridge := ComposerBridge(svc, FakeWindowDriver(), MemoryClipboard())
    d := MakeDraft("<p>x</p>")

    res := bridge.FillDraft(d)
    T.Equal(svc.Calls.Length, 1, "전달 서비스를 정확히 한 번 부르지 않았습니다")
    T.True(svc.Calls[1] = d, "받은 초안을 그대로 넘기지 않았습니다")
    T.Equal(res.Stage, "Completed", "서비스 결과를 그대로 돌려주지 않았습니다")
}
T.Case("FillDraft 는 ComposeService 에 위임만 한다", "F-172", CaseBridgeDelegatesFillDraft)

CaseBridgePassesFailureThrough() {
    svc := RecordingService()
    boom := ComposeError("전달 창이 열리지 않았습니다")
    boom.Result := { Ok: false, Stage: "Open", DraftLeftOpen: true }
    svc.Boom := boom
    bridge := ComposerBridge(svc, FakeWindowDriver(), MemoryClipboard())

    T.Throws(() => bridge.FillDraft(MakeDraft("<p>x</p>")), "전달 창",
        "서비스의 실패를 삼켰습니다. 실패는 사용자에게 보여야 합니다")
}
T.Case("전달 실패를 삼키지 않는다", "F-172", CaseBridgePassesFailureThrough)

; ==============================================================================
; 4. ★ ComposerBridge - PasteSnippet 은 Enter 를 내보내지 않는다 (INV-01)
; ==============================================================================

MakePasteSetup() {
    line := []
    drv := FakeWindowDriver()
    drv.SetTimeline(line)
    drv.AddWindow(0x100, "Outlook Host", "메일 작성")
    drv.SetActive(0x100)
    clip := MemoryClipboard(line)
    return { Driver: drv, Clip: clip, Line: line,
        Bridge: ComposerBridge(RecordingService(), drv, clip) }
}

CasePasteSnippetNeverCommits() {
    s := MakePasteSetup()
    s.Bridge.PasteSnippet(MakeDraft("<p>상용구</p>", "상용구"))

    trace := s.Driver.KeyTrace()
    T.False(InStr(trace, "Enter") > 0,
        "★ PasteSnippet 이 Enter 를 내보냈습니다. 발송으로 이어질 수 있습니다: " . trace)
    T.False(InStr(trace, "^+s") > 0, "저장/발송 계열 키를 보냈습니다: " . trace)
    T.False(InStr(trace, "!s") > 0, "Alt+S(발송)를 보냈습니다: " . trace)
}
T.Case("★ PasteSnippet 은 Enter 도 발송 키도 보내지 않는다", "F-173", CasePasteSnippetNeverCommits)

CasePasteSnippetOrder() {
    s := MakePasteSetup()
    s.Bridge.PasteSnippet(MakeDraft("<p>상용구</p>", "상용구"))

    ops := []
    for e in s.Line
        ops.Push(e.Src . ":" . e.Op)

    joined := T.Join(ops, " > ")
    T.Contains(joined, "clip:BeginSession", "클립보드 스냅샷을 먼저 뜨지 않았습니다: " . joined)
    T.Contains(joined, "clip:PublishHtml", "HTML 을 올리지 않았습니다: " . joined)
    T.Contains(joined, "clip:Restore", "클립보드를 복원하지 않았습니다: " . joined)

    iPub := InStr(joined, "clip:PublishHtml")
    iPaste := InStr(joined, "drv:Paste")
    iRestore := InStr(joined, "clip:Restore")
    T.True(iPub > 0 && iPaste > iPub, "붙여넣기 전에 내용을 올리지 않았습니다: " . joined)
    T.True(iRestore > iPaste, "붙여넣기 전에 클립보드를 되돌렸습니다: " . joined)
}
T.Case("PasteSnippet 순서: 스냅샷 > 올림 > 붙여넣기 > 복원", "F-173", CasePasteSnippetOrder)

CasePasteSnippetPlainOnly() {
    s := MakePasteSetup()
    s.Bridge.PasteSnippet(MakeDraft("", "서식 없는 상용구"))
    T.Equal(s.Clip.LastPublished.Kind, "Text",
        "HTML 이 없으면 평문으로 올려야 합니다")
}
T.Case("HTML 이 없으면 평문으로 붙여넣는다", "F-173", CasePasteSnippetPlainOnly)

ThrowText(d, n) {
    throw "plain text"
}

CasePasteSnippetTellsRestoreFailure() {
    s := MakePasteSetup()
    T.Equal(s.Bridge.PasteSnippet(MakeDraft("<p>x</p>", "x")).Notice, "", "알릴 것이 없는데 알립니다")
    s.Clip.SetRestoreFails(true)
    T.Contains(s.Bridge.PasteSnippet(MakeDraft("<p>x</p>", "x")).Notice, "clipboard is busy", "★ 복원 실패를 말하지 않습니다")

    ; 붙여넣다 멈췄는데 되돌리지도 못했다 - 둘 다 말한다. 되돌렸으면 원래 오류 그대로다.
    s.Driver.OnWait((d, n) => d.SetEscPressed(true))
    T.Throws(() => s.Bridge.PasteSnippet(MakeDraft("<p>x</p>", "x")), "취소")
    s.Driver.SetEscPressed(false)
    T.Throws(() => s.Bridge.PasteSnippet(MakeDraft("<p>x</p>", "x")), "clipboard is busy", "★ 멈춘 뒤 복원 실패를 버렸습니다")
    s.Driver.SetEscPressed(false)
    s.Clip.SetRestoreFails(false)
    caught := 0
    try s.Bridge.PasteSnippet(MakeDraft("<p>x</p>", "x"))
    catch as err
        caught := err
    T.True(IsObject(caught) && !InStr(caught.Message, "클립보드"), "되돌렸는데 못 되돌렸다고 합니다")

    ; Error 가 아닌 것을 던져도 성공으로 바뀌지 않는다
    s := MakePasteSetup()
    s.Driver.OnWait(ThrowText)
    caught := ""
    try s.Bridge.PasteSnippet(MakeDraft("<p>x</p>", "x"))
    catch Any as err
        caught := err
    T.Equal(caught, "plain text", "★ 붙여넣기 실패를 성공으로 바꿨습니다")
}
T.Case("★ 붙여넣은 뒤 클립보드를 되돌리지 못하면 알린다", "F-173", CasePasteSnippetTellsRestoreFailure)

class ReplacedSnippetClipboard extends MemoryClipboard {
    PublishHtml(session, html, plainText := "") {
        super.PublishHtml(session, html, plainText)
        this.SetText("new user clipboard")
    }
}

CasePasteSnippetRefusesChangedClipboard() {
    s := MakePasteSetup()
    clip := ReplacedSnippetClipboard()
    bridge := ComposerBridge(RecordingService(), s.Driver, clip)
    T.Throws(() => bridge.PasteSnippet(MakeDraft("<p>x</p>", "x")), Lang("ko").Tr("dom.clipChangedDuringDraft"))
    T.Equal(s.Driver.SentKeys.Length, 0)
    T.Equal(clip.GetText(), "new user clipboard")
}
T.Case("상용구 준비 후 클립보드가 바뀌면 붙여넣지 않는다", "F-173", CasePasteSnippetRefusesChangedClipboard)

CasePasteSnippetNeedsActiveWindow() {
    line := []
    drv := FakeWindowDriver()
    drv.SetTimeline(line)
    clip := MemoryClipboard(line)
    bridge := ComposerBridge(RecordingService(), drv, clip)

    T.Throws(() => bridge.PasteSnippet(MakeDraft("<p>x</p>")), "활성 창",
        "활성 창이 없는데 붙여넣기를 시도했습니다")
    T.Equal(clip.Published.Length, 0,
        "실패했는데 클립보드를 건드렸습니다. 사용자 클립보드는 그대로여야 합니다")
}
T.Case("활성 창이 없으면 클립보드를 건드리지 않고 던진다", "F-173", CasePasteSnippetNeedsActiveWindow)

CasePasteSnippetRejectsEmptyBody() {
    s := MakePasteSetup()
    T.Throws(() => s.Bridge.PasteSnippet(MakeDraft("", "")), "비어",
        "빈 본문을 붙여넣으려 했습니다")
    T.Equal(s.Clip.Published.Length, 0, "빈 본문인데 클립보드를 건드렸습니다")
}
T.Case("본문이 비면 클립보드를 건드리지 않고 던진다", "F-173", CasePasteSnippetRejectsEmptyBody)

CasePasteSnippetRestoresOnFailure() {
    line := []
    drv := FakeWindowDriver()
    drv.SetTimeline(line)
    drv.AddWindow(0x100, "Outlook Host", "메일 작성")
    drv.SetActive(0x100)
    clip := MemoryClipboard(line)
    bridge := ComposerBridge(RecordingService(), drv, clip)

    ; 붙여넣기 도중 창이 바뀌면 FakeWindowDriver 의 Paste 가 던진다
    drv.OnWait((ms, guard) => drv.SetActive(0x200))
    drv.AddWindow(0x200, "Chrome_WidgetWin_1", "브라우저")

    try bridge.PasteSnippet(MakeDraft("<p>x</p>", "x"))

    sawRestore := false
    for e in line {
        if (e.Src = "clip" && (e.Op = "Restore" || e.Op = "RestoreFailed"))
            sawRestore := true
    }
    T.True(sawRestore,
        "실패해도 클립보드는 되돌려야 합니다. 사용자 클립보드가 상용구로 남습니다")
}
T.Case("실패해도 클립보드를 되돌린다", "F-173", CasePasteSnippetRestoresOnFailure)

; ==============================================================================
; 5. ShellRunner - 무엇을 띄울 수 있는가
; ==============================================================================

CaseOpenUrlAcceptsWeb() {
    log := RunLog()
    sh := ShellRunner("", ObjBindMethod(log, "Take"))

    sh.OpenUrl("https://example.com/a?b=1")
    sh.OpenUrl("http://example.com")
    T.Equal(log.Targets.Length, 2, "http/https 주소를 열지 않았습니다")
    T.Equal(log.Targets[1], "https://example.com/a?b=1", "주소를 바꿔 전달했습니다")
}
T.Case("OpenUrl 은 http/https 를 띄운다", "F-174", CaseOpenUrlAcceptsWeb)

CaseOpenUrlRejectsOthers() {
    log := RunLog()
    sh := ShellRunner("", ObjBindMethod(log, "Take"))

    ; ★ 루프 변수는 화살표 함수로 넘어가지 않는다 (TestHarness.Throws 주석 참고).
    ;   지역 변수에 복사해서 넘긴다.
    for bad in ["file:///C:/Windows/win.ini", "javascript:alert(1)", "ms-msdt:/id",
        "C:\Windows\System32\cmd.exe", "cmd /c del *.*", "", "   ",
        "https://example.com x"] {
        one := bad
        ; 거부 문구는 경우마다 다르다 (빈 주소 · 허용되지 않은 스킴). 여기서
        ; 못 박는 것은 **아무것도 띄우지 않았다** 는 것이고, 그건 아래 줄이 본다.
        T.Throws(() => sh.OpenUrl(one), "",
            "OpenUrl 이 http/https 아닌 것을 통과시켰습니다: " . one)
    }
    T.Equal(log.Targets.Length, 0, "★ 거부해야 하는 대상을 실제로 띄웠습니다")
}
T.Case("★ OpenUrl 은 http/https 외에는 전부 거부한다", "F-174", CaseOpenUrlRejectsOthers)

CaseRunCommandDefaultDenies() {
    log := RunLog()
    sh := ShellRunner("", ObjBindMethod(log, "Take"))   ; 확인 절차 없음

    T.False(sh.HasConfirm, "확인 절차가 없는데 있다고 합니다")
    T.Throws(() => sh.RunCommand("notepad.exe"), "확인 절차",
        "확인 절차가 없는데 명령을 실행했습니다")
    T.Equal(log.Targets.Length, 0, "★ 확인 없이 명령을 실행했습니다")
}
T.Case("★ RunCommand 는 확인 절차가 없으면 실행하지 않는다", "F-174", CaseRunCommandDefaultDenies)

CaseRunCommandHonoursNo() {
    log := RunLog()
    sh := ShellRunner((cmd) => false, ObjBindMethod(log, "Take"))

    T.Throws(() => sh.RunCommand("notepad.exe"), "취소",
        "사용자가 거절했는데 실행했습니다")
    T.Equal(log.Targets.Length, 0, "★ 거절했는데 명령이 돌았습니다")
}
T.Case("RunCommand 는 거절을 존중한다", "F-174", CaseRunCommandHonoursNo)

CaseRunCommandHonoursYes() {
    log := RunLog()
    asked := []
    sh := ShellRunner((cmd) => (asked.Push(cmd), true), ObjBindMethod(log, "Take"))

    sh.RunCommand("notepad.exe report.txt")
    T.ArrayEqual(log.Targets, ["notepad.exe report.txt"], "승인한 명령을 그대로 실행하지 않았습니다")
    T.ArrayEqual(asked, ["notepad.exe report.txt"], "확인 창에 보여준 명령이 다릅니다")
}
T.Case("RunCommand 는 승인한 명령만 그대로 실행한다", "F-174", CaseRunCommandHonoursYes)

CaseRunCommandRejectsEmpty() {
    log := RunLog()
    sh := ShellRunner((cmd) => true, ObjBindMethod(log, "Take"))
    T.Throws(() => sh.RunCommand("   "), "비어", "빈 명령을 실행하려 했습니다")
    T.Equal(log.Targets.Length, 0, "빈 명령이 돌았습니다")
}
T.Case("빈 명령은 거부한다", "F-174", CaseRunCommandRejectsEmpty)

; --- OpenPath: 설정 화면이 본문 HTML 과 설정 폴더를 열 때 쓰는 길 ---
; (EditPath - 메모장으로 열기 - 는 1.4.2 에 지웠다. 자동 백업 없이 파일을 바꾸는 길이었다)
; bodies_current.tsv 에 적힌 아무 경로나 열 수 있으면 OpenUrl 을 막은 뜻이 없어진다.

CaseOpenPathAcceptsInside() {
    log := RunLog()
    sh := ShellRunner("", ObjBindMethod(log, "Take"))
    dir := T.TempDir()
    DirCreate(dir . "\bodies")
    FileAppend("x", dir . "\bodies\a.html", "UTF-8")

    sh.OpenPath(dir . "\bodies\a.html", dir)
    T.Equal(log.Targets.Length, 1, "설정 폴더 안의 파일을 열지 않았습니다")
    T.Contains(log.Targets[1], "a.html")
}
T.Case("OpenPath 는 설정 폴더 안의 파일을 연다", "F-177", CaseOpenPathAcceptsInside)

; 드라이브 맨 위에 내보낸 엑셀 파일: SplitPath 은 폴더를 "C:" 로 준다. 그대로 물으면 그 드라이브의 "지금 폴더" 가 된다
;   (8묶음 네온 1라운드).
CaseDriveRootIsAFolder() {
    sh := ShellRunner("", ObjBindMethod(RunLog(), "Take"))
    drive := SubStr(A_WinDir, 1, 2), was := A_WorkingDir
    try {
        SetWorkingDir(A_WinDir . "\System32")      ; 여기가 "지금 폴더" 면 A_WinDir 은 그 밖이다
        T.Equal(sh._SafeFull(A_WinDir, drive), A_WinDir, "★ 드라이브 맨 위를 폴더로 보지 않습니다")
        T.Throws(() => sh._SafeFull("\\server\share\x.html", drive), "")
    } finally {
        SetWorkingDir(was)
    }
}
T.Case("★ 드라이브 맨 위도 허용 폴더가 된다", "F-177", CaseDriveRootIsAFolder)

CaseOpenPathRejectsEscape() {
    log := RunLog()
    sh := ShellRunner("", ObjBindMethod(log, "Take"))
    dir := T.TempDir()
    DirCreate(dir . "\bodies")

    for bad in [dir . "\bodies\..\..\..\Windows\win.ini",
                "C:\Windows\System32\calc.exe",
                dir . "X\outside.html",
                "\\server\share\x.html",
                "   ", ""] {
        one := bad
        T.Throws(() => sh.OpenPath(one, dir), "",
            "설정 폴더 밖을 열었습니다: " . one)
    }
    T.Equal(log.Targets.Length, 0, "★ 거부해야 하는 경로를 실제로 열었습니다")
}
T.Case("★ OpenPath 는 설정 폴더를 벗어나면 거부한다", "F-177", CaseOpenPathRejectsEscape)

CaseOpenPathRejectsMissing() {
    log := RunLog()
    sh := ShellRunner("", ObjBindMethod(log, "Take"))
    dir := T.TempDir()
    T.Throws(() => sh.OpenPath(dir . "\nope.html", dir), "없습니다",
        "없는 파일을 열려고 했습니다")
    T.Equal(log.Targets.Length, 0)
}
T.Case("OpenPath 는 없는 파일을 거부한다", "F-177", CaseOpenPathRejectsMissing)

CaseOpenPathNeedsRoot() {
    sh := ShellRunner("", ObjBindMethod(RunLog(), "Take"))
    dir := T.TempDir()
    T.Throws(() => sh.OpenPath(dir, ""), "allowed root folder",
        "상위 폴더를 안 줬는데 열었습니다")
}
T.Case("OpenPath 는 허용 폴더 없이는 아무것도 열지 않는다", "F-177", CaseOpenPathNeedsRoot)

; ★ 메모장으로 여는 길은 없다 (1.4.2)
CaseNoEditPath() {
    T.False(HasMethod(ShellRunner(""), "EditPath"), "★ 지운 EditPath 가 남아 있습니다")
}
T.Case("★ 메모장으로 여는 길은 없다", "F-177", CaseNoEditPath)

; ==============================================================================
; 6. 전체 경로 - 레지스트리가 브리지와 ShellRunner 에 제대로 닿는가
;    (조립 루트가 만드는 ctx 와 같은 모양으로 돌려본다)
; ==============================================================================

CaseRegistryReachesBridge() {
    cat := Fx.Standard()
    svc := RecordingService()
    ctx := { Composer: ComposerBridge(svc, FakeWindowDriver(), MemoryClipboard()),
             Shell: ShellRunner() }

    spec := ActionRegistry.Get("forward")
    prep := spec.Prepare(cat.MenuRows[1], cat.LevelBySeq(1), cat)
    spec.Execute(prep, ctx)

    T.Equal(svc.Calls.Length, 1,
        "forward 가 ComposerBridge 를 거쳐 전달 서비스에 닿지 않았습니다")
    T.True(IsObject(svc.Calls[1]) && svc.Calls[1].To.Length > 0,
        "초안이 수신자 없이 넘어갔습니다")
}
T.Case("forward: 레지스트리 -> 브리지 -> 전달 서비스", "F-175", CaseRegistryReachesBridge)

CaseRegistryReachesShell() {
    cat := Fx.Standard()
    log := RunLog()
    ctx := { Composer: ComposerBridge(RecordingService(), FakeWindowDriver(), MemoryClipboard()),
             Shell: ShellRunner("", ObjBindMethod(log, "Take")) }

    row := Fx.Act("1", "Request A", "Company portal", "openurl", "https://example.com/portal")
    spec := ActionRegistry.Get("openurl")
    prep := spec.Prepare(row, cat.LevelBySeq(1), cat)
    spec.Execute(prep, ctx)

    T.ArrayEqual(log.Targets, ["https://example.com/portal"],
        "openurl 이 ShellRunner 에 닿지 않았습니다")
}
T.Case("openurl: 레지스트리 -> ShellRunner", "F-175", CaseRegistryReachesShell)

CasePasteSnippetThroughRegistry() {
    cat := Fx.Standard()
    s := MakePasteSetup()
    ctx := { Composer: s.Bridge, Shell: ShellRunner() }

    spec := ActionRegistry.Get("pastesnippet")
    prep := spec.Prepare(cat.MenuRows[1], cat.LevelBySeq(1), cat)
    ; 본문 파일을 읽는 자리는 조립 루트가 BodyLoader 로 메운다. 여기서는 직접 채운다.
    prep.Draft.HtmlBody := "<p>상용구</p>"
    prep.Draft.PlainBody := "상용구"
    spec.Execute(prep, ctx)

    T.Equal(s.Clip.LastPublished.Kind, "Html", "상용구가 클립보드에 올라가지 않았습니다")
    T.False(InStr(s.Driver.KeyTrace(), "Enter") > 0,
        "★ 상용구 삽입 경로에서 Enter 가 나갔습니다")
}
T.Case("pastesnippet: 레지스트리 -> 브리지, Enter 없음", "F-175", CasePasteSnippetThroughRegistry)

; ==============================================================================
; 7. 계층 규칙 (docs/ARCHITECTURE.md §2.1)
; ==============================================================================

; ★ 전에는 Wiring 과 ShellRunner **두 장만** 봤다. 나머지 스물여섯 장에
;   #Include 를 넣어도 아무도 몰랐다. 계층 폴더 전부를 훑는다.
CaseNoIncludesInLayers() {
    dir := A_ScriptDir . "\..\src"
    checked := 0
    for layer in ["infra", "domain", "app", "ui"] {
        loop files dir . "\" . layer . "\*.ahk" {
            src := FileRead(A_LoopFileFullPath, "UTF-8")
            T.False(RegExMatch(src, "im)^\s*#Include") > 0,
                "조립 루트가 아닌 파일에 #Include 가 있습니다: "
                . layer . "\" . A_LoopFileName)
            checked += 1
        }
    }
    ; 한 장도 못 읽었으면 위 단언이 헛돈 것이다.
    T.True(checked > 0, "계층 파일을 하나도 읽지 못했습니다")
}
T.Case("계층 파일에는 #Include 가 없다", "F-176", CaseNoIncludesInLayers)

CaseShellRunnerIsTheOnlyRunner() {
    src := FileRead(ShellSrc, "UTF-8")
    T.True(InStr(src, "Run(target)") > 0, "ShellRunner 가 Run 을 부르지 않습니다")

    ; 배선(L2)과 조립 루트에서 Run 을 직접 부르면 경계가 둘로 갈라진다
    wiring := FileRead(WiringSrc, "UTF-8")
    T.False(RegExMatch(wiring, 'i)(^|[^.\w])Run\s*[\("]') > 0,
        "Wiring 이 Run 을 직접 부릅니다. ShellRunner 를 거쳐야 합니다")
}
T.Case("바깥 프로그램 실행은 ShellRunner 한 곳뿐이다", "F-176", CaseShellRunnerIsTheOnlyRunner)

CaseWiringSendsNoKeys() {
    src := FileRead(WiringSrc, "UTF-8")
    T.False(RegExMatch(src, 'i)(^|[^.\w])Send(Input|Play|Event|Text)?\s*[\("]') > 0,
        "Wiring 이 키를 직접 보냅니다. WindowDriver 를 거쳐야 합니다")
    T.False(InStr(src, "SendCommit") > 0,
        "★ Wiring 이 SendCommit(Enter)을 부릅니다. 상용구 삽입은 확정 키를 쓰지 않습니다")
    T.False(InStr(src, "{Enter}") > 0, "★ Wiring 에 Enter 키가 있습니다")
}
T.Case("★ Wiring 은 키를 직접 보내지 않는다", "F-176", CaseWiringSendsNoKeys)


; ==============================================================================
; 7. ShellRunner.OpenSpreadsheet - 표 파일을 엑셀로 (SHL-05)
;
; ★ .tsv 에는 Windows 연결 프로그램이 없다. 그냥 Run 하면 엑셀이 아니라
;   "이 파일을 어떻게 열까요?" 창이 뜬다. 그래서 엑셀을 직접 띄운다.
;   명령 문자열 만들기는 순수 함수로 떼어 두 갈래를 모두 통과시켜 본다.
; ==============================================================================

CaseSpreadsheetCommandWithExcel() {
    cmd := ShellRunner.BuildSpreadsheetCommand("C:\Program Files\Office\EXCEL.EXE",
        "C:\data\menus_current.tsv")
    T.Equal(cmd, '"C:\Program Files\Office\EXCEL.EXE" "C:\data\menus_current.tsv"')
    ; 공백이 든 경로가 두 토막으로 갈리면 안 된다
    T.Contains(cmd, '"C:\Program Files\Office\EXCEL.EXE"')
    T.Contains(cmd, '"C:\data\menus_current.tsv"')
}
T.Case("엑셀을 찾으면 엑셀로 연다 (경로는 따옴표로 묶는다)", "SHL-05",
    CaseSpreadsheetCommandWithExcel)

CaseSpreadsheetCommandWithoutExcel() {
    ; 엑셀이 없으면 연결 프로그램에 맡긴다. .csv 는 그래도 열린다.
    cmd := ShellRunner.BuildSpreadsheetCommand("", "C:\data\menus.csv")
    T.Equal(cmd, "C:\data\menus.csv")
}
T.Case("엑셀이 없으면 연결 프로그램에 맡긴다", "SHL-05", CaseSpreadsheetCommandWithoutExcel)

CaseSpreadsheetCommandNeedsFile() {
    T.Throws(() => ShellRunner.BuildSpreadsheetCommand("C:\x\EXCEL.EXE", ""), "비어",
        "파일 경로가 없는데 명령을 만들었습니다")
}
T.Case("열 파일이 없으면 명령을 만들지 않는다", "SHL-05", CaseSpreadsheetCommandNeedsFile)

CaseOpenSpreadsheetRunsTheFile() {
    log := RunLog()
    sh := ShellRunner("", ObjBindMethod(log, "Take"))
    dir := T.TempDir()
    FileAppend("a`tb`r`n", dir . "\menus_current.tsv", "UTF-8")

    sh.OpenSpreadsheet(dir . "\menus_current.tsv", dir)
    T.Equal(log.Targets.Length, 1, "한 번 띄워야 합니다")
    T.Contains(log.Targets[1], "menus_current.tsv", "열려는 파일이 명령에 없습니다")
    T.Contains(log.Targets[1], dir, "전체 경로가 명령에 없습니다")
}
T.Case("OpenSpreadsheet 는 그 파일을 띄운다", "SHL-05", CaseOpenSpreadsheetRunsTheFile)

CaseOpenSpreadsheetRejectsEscape() {
    ; ★ 경로 이탈 가드는 OpenPath 와 똑같이 걸려야 한다. 새 입구를 내면서
    ;   가드를 빼먹는 것이 전형적인 사고다.
    log := RunLog()
    sh := ShellRunner("", ObjBindMethod(log, "Take"))
    dir := T.TempDir()
    T.Throws(() => sh.OpenSpreadsheet("C:\Windows\System32\drivers\etc\hosts", dir), "",
        "설정 폴더 밖을 엑셀로 열었습니다")
    T.Equal(log.Targets.Length, 0, "★ 거부해야 하는 경로를 띄웠습니다")
}
T.Case("★ OpenSpreadsheet 도 설정 폴더를 벗어나면 거부한다", "SHL-05",
    CaseOpenSpreadsheetRejectsEscape)

CaseOpenSpreadsheetRejectsMissing() {
    log := RunLog()
    sh := ShellRunner("", ObjBindMethod(log, "Take"))
    dir := T.TempDir()
    T.Throws(() => sh.OpenSpreadsheet(dir . "\nope.tsv", dir), "",
        "없는 파일을 열었습니다")
    T.Equal(log.Targets.Length, 0)
}
T.Case("OpenSpreadsheet 는 없는 파일을 거부한다", "SHL-05", CaseOpenSpreadsheetRejectsMissing)

; ==============================================================================
; P2 i18n - 루트 · 메뉴 · 작성 어댑터 · 본문 읽기 글자
; ==============================================================================

CaseBodyLoaderErrorsTranslate() {
    ; 던진 오류는 한국어 Message 를 들고, 화면은 ErrText 로 자기 언어를 얻는다
    err := ""
    try BodyLoader.AssertSafeRelative("..\x.html")
    catch as e
        err := e
    T.True(IsObject(err), "상위 폴더 경로를 거부하지 않았습니다")
    T.Contains(err.Message, "상위 폴더")
    T.Contains(Lang("en").ErrText(err), "parent folder")
    T.False(RegExMatch(Lang("en").ErrText(err), "[가-힣]") > 0, "영어 글에 한글이 섞였습니다")
}
T.Case("★ 본문 파일 오류는 사용자 언어로 보인다", "I18N-P2", CaseBodyLoaderErrorsTranslate)

CaseComposeMessagesFollowLang() {
    drv := FakeWindowDriver()
    st := ""
    en :=ComposeService(drv, MemoryClipboard(), st, "", Lang("en"))
    err := ""
    try en.ResolveAdapter()
    catch as e
        err := e
    T.True(IsObject(err), "활성 창이 없는데 거부하지 않았습니다")
    T.Contains(err.Message, "no active window")
    ko := ComposeService(drv, MemoryClipboard(), st)
    try ko.ResolveAdapter()
    catch as e2
        err := e2
    T.Contains(err.Message, "활성 창이 없습니다", "언어를 안 주면 한국어여야 합니다")

    bridge := ComposerBridge(RecordingService(), drv, MemoryClipboard(), "", Lang("pl"))
    T.Equal(bridge._lang.Tr("root.pasted"), "Wklejono treść.")
}
T.Case("★ 작성 어댑터 · 브리지 메시지는 넘겨받은 언어를 따른다", "I18N-P2", CaseComposeMessagesFollowLang)

; 이 네 파일에는 한글 문자열 리터럴이 없다 (주석은 괜찮다). 글자는 StringsRoot 표에 있다.
CaseNoHangulLiteralsInRootFiles() {
    for rel in ["OutlookTemplate.ahk", "ui\MenuPresenter.ahk", "app\ComposeAdapter.ahk", "app\Wiring.ahk"] {
        src := StrReplace(FileRead(A_ScriptDir . "\..\src\" . rel, "UTF-8"), "`r`n", "`n")
        hits := []
        for line in StrSplit(src, "`n") {
            if (SubStr(Trim(line), 1, 1) = ";")
                continue
            pos := 1
            while RegExMatch(line, '"(?:[^"``]|``.)*"', &m, pos) {
                if RegExMatch(m[0], "[\x{1100}-\x{11FF}\x{3130}-\x{318F}\x{AC00}-\x{D7AF}]")
                    hits.Push(m[0])
                pos := m.Pos + m.Len
            }
        }
        T.Equal(hits.Length, 0, "★ " . rel . " 에 한글 문자열이 남아 있습니다: " . (hits.Length ? hits[1] : ""))
    }
}
T.Case("★ 루트 · 메뉴 · 작성 어댑터 · 본문 읽기 소스에 한글 문자열 리터럴이 없다", "I18N-P2", CaseNoHangulLiteralsInRootFiles)

ExitApp T.Summary()
