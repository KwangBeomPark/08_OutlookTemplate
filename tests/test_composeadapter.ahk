#Requires AutoHotkey v2.0

; ==============================================================================
; test_composeadapter.ahk - app/ComposeAdapter.ahk 검증
;
; ★ 3단계의 핵심. 실제 Outlook 없이 "어떤 키를 어떤 순서로 보내는지" 를 검증한다.
;   기존 구현(src/OutlookForwarder.ahk)의 치명적 버그 3개가 고쳐졌는지가 주 목적이다.
;
;   A. 팝아웃 작성 창을 놓치고 이전 창에 타이핑하던 문제
;   B. Bcc 칸이 보이면 Tab 이 밀려 본문이 제목에 들어가던 문제
;   C. WebView2 가 붙여넣기를 끝내기 전에 클립보드를 복원하던 레이스
;
; 이 테스트가 증명하지 못하는 것: 그 키가 실제 New Outlook 창에서 맞게 먹히는지.
;   OS 로 키를 보내지 않는다. 그건 사람이 확인해야 한다 (docs/SPEC.md §4.2.1).
;
; 계약 정본: step3b-adapter 계약서 §5 (동작 계약 26~53)
; ==============================================================================

#Include TestHarness.ahk
#Include ..\src\infra\CsvStore.ahk
#Include ..\src\infra\WindowDriver.ahk
; 가짜 설정이 실제 프리셋 표(SettingsStore.Presets)를 쓴다 - 숫자를 베껴 두지 않으려고
; SettingsStore 의 Channel 스키마가 UpdatePlan 의 정의를 읽는다 (먼저 포함해야 한다).
#Include ..\src\domain\ReleaseJson.ahk
#Include ..\src\domain\I18n.ahk
#Include ..\src\domain\StringsCore.ahk
#Include ..\src\domain\StringsSettings.ahk
#Include ..\src\domain\StringsPreview.ahk
#Include ..\src\domain\StringsRoot.ahk
#Include ..\src\domain\StringsWorkbook.ahk
#Include ..\src\domain\StringsData.ahk
#Include ..\src\domain\StringsDomain.ahk
#Include ..\src\domain\UpdatePlan.ahk
#Include ..\src\app\SettingsStore.ahk
#Include ..\src\domain\Models.ahk
#Include ..\src\app\ComposeAdapter.ahk
#Include fixtures\FakeWindowDriver.ahk
#Include fixtures\MemoryClipboard.ahk

T.Init("ComposeAdapter")

; ------------------------------------------------------------------------------
; 가짜 설정 — 어댑터가 읽는 값만 흉내 낸다
; ------------------------------------------------------------------------------
class FakeSettings {
    _vals := ""
    Preset := "Balanced"
    CustomProfile := ""     ; Preset 이 Custom 이면 이것을 돌려준다

    __New(overrides := "") {
        v := Map()
        v.CaseSense := "Off"
        v["ForwardKey"] := "^f"
        v["CcToBodyTabs"] := 2
        v["RestoreClipboard"] := true
        v["TimingPreset"] := "Balanced"
        if (overrides is Map) {
            for k, val in overrides
                v[k] := val
        }
        this._vals := v
        this.Preset := v["TimingPreset"]
    }

    Get(key) {
        if !this._vals.Has(key)
            throw Error("알 수 없는 설정 키: " . key)
        return this._vals[key]
    }

    Set(key, value) {
        this._vals[key] := value
        if (key = "TimingPreset")
            this.Preset := value
    }

    ; 실제 프리셋 표를 쓴다 - 여기에 숫자를 베껴 두면 어긋난다.
    TimingProfile() {
        if (this.Preset = "Custom" && IsObject(this.CustomProfile))
            return this.CustomProfile
        src := SettingsStore.Presets[StrLower(this.Preset)]
        out := {}
        for key in SettingsStore.TimingKeys
            out.%key% := src.%key%
        return out
    }
}

; ------------------------------------------------------------------------------
; 자료 생성
; ------------------------------------------------------------------------------
MakeDraft(toList, ccList := "", html := "<p>본문</p>", bodyId := "BODY1") {
    d := ComposeDraft()
    d.To := toList
    d.Cc := (ccList is Array) ? ccList : []
    d.HtmlBody := html
    d.PlainBody := (html != "") ? "본문" : ""
    d.BodyId := bodyId
    d.BodyFileName := (bodyId != "NONE" && bodyId != "") ? (bodyId . ".html") : ""
    d.LevelName := "MenuGroup1"
    d.MenuPath := "Request A > Item A"
    return d
}

MakeSetup(overrides := "", winClass := "Outlook Host") {
    tl := []
    drv := FakeWindowDriver()
    drv.SetTimeline(tl)
    drv.AddWindow(1001, winClass, "받은 편지함")
    drv.SetActive(1001)
    clip := MemoryClipboard(tl)
    st := FakeSettings(overrides)
    return { Drv: drv, Clip: clip, Settings: st, Timeline: tl,
             Service: ComposeService(drv, clip, st) }
}

; 타임라인에서 특정 Op 가 처음 나오는 위치
IndexOfOp(timeline, src, op, nth := 1) {
    hits := 0
    for idx, e in timeline {
        if (e.Src = src && e.Op = op) {
            hits++
            if (hits = nth)
                return idx
        }
    }
    return 0
}

CountKeys(drv, keys) {
    n := 0
    for k in drv.SentKeys {
        if (k = keys)
            n++
    }
    return n
}

; ------------------------------------------------------------------------------
; 1. 어댑터 선택 (계약 26~29)
; ------------------------------------------------------------------------------

CaseSelectsNewOutlook() {
    s := MakeSetup()
    T.NoThrow(() => s.Service.Execute(MakeDraft(["a@corp.example"])))
}
T.Case("New Outlook 창이면 동작한다", "F-100", CaseSelectsNewOutlook)

CaseRejectsClassicOutlook() {
    s := MakeSetup("", "rctrl_renwnd32")
    T.Throws(() => s.Service.Execute(MakeDraft(["a@corp.example"])), "Classic",
        "미지원 클라이언트를 짐작으로 진행했습니다")
    T.Equal(s.Drv.SentKeys.Length, 0, "미지원인데 키를 보냈습니다")
}
T.Case("Classic Outlook 은 미지원이라고 알리고 멈춘다", "F-100", CaseRejectsClassicOutlook)

CaseRejectsNonOutlook() {
    s := MakeSetup("", "Notepad")
    T.Throws(() => s.Service.Execute(MakeDraft(["a@corp.example"])))
    T.Equal(s.Drv.SentKeys.Length, 0)
}
T.Case("Outlook 이 아니면 멈춘다", "F-100", CaseRejectsNonOutlook)

CaseRejectsNoActiveWindow() {
    s := MakeSetup()
    s.Drv.SetActive(0)
    T.Throws(() => s.Service.Execute(MakeDraft(["a@corp.example"])))
}
T.Case("활성 창이 없으면 멈춘다", "F-100", CaseRejectsNoActiveWindow)

; ------------------------------------------------------------------------------
; 2. 사전 검사 (계약 30~32)
; ------------------------------------------------------------------------------

CaseEmptyToSendsNothing() {
    s := MakeSetup()
    T.Throws(() => s.Service.Execute(MakeDraft([])))
    T.Equal(s.Drv.SentKeys.Length, 0,
        "받는 사람이 없는데 전달 창을 열었습니다")
}
T.Case("To 가 비면 키를 하나도 보내지 않는다", "F-101", CaseEmptyToSendsNothing)

CaseUnknownTokenBlocks() {
    s := MakeSetup()
    d := MakeDraft(["a@corp.example"])
    d.UnknownTokens := ["Team_ZZ"]
    T.Throws(() => s.Service.Execute(d))
    T.Equal(s.Drv.SentKeys.Length, 0)
}
T.Case("모르는 그룹이 있으면 실행하지 않는다", "F-101", CaseUnknownTokenBlocks)

; ★ 1.5.1: 주소가 아직 없는 그룹이 든 줄은 보내지 않는다 - 그 그룹의 사람들이 빠진 채 나간다.
CasePendingGroupBlocks() {
    s := MakeSetup()
    d := MakeDraft(["a@corp.example"])
    d.PendingGroups := ["grpLater"]
    err := ""
    try s.Service.Execute(d)
    catch as e
        err := e.Message
    T.True(err != "", "★ 주소 없는 그룹이 있는데 실행했습니다")
    T.Contains(err, "grpLater", "어느 그룹인지 말하지 않습니다")
    T.Equal(s.Drv.SentKeys.Length, 0, "★ 키를 보냈습니다")
}
T.Case("★ 주소 없는 그룹이 있으면 실행하지 않는다", "F-101", CasePendingGroupBlocks)

CaseMissingBodyBlocks() {
    s := MakeSetup()
    d := MakeDraft(["a@corp.example"])
    d.MissingBodyId := "B99"
    T.Throws(() => s.Service.Execute(d))
    T.Equal(s.Drv.SentKeys.Length, 0)
}
T.Case("없는 본문을 가리키면 실행하지 않는다", "F-101", CaseMissingBodyBlocks)

; ------------------------------------------------------------------------------
; 3. ★ 버그 A — 팝아웃 작성 창 (계약 33~36)
; ------------------------------------------------------------------------------

CasePopOutWindowIsAdopted() {
    s := MakeSetup()
    ; ^f 직후 첫 대기에서 새 작성 창이 뜬다
    s.Drv.OnWait((d, n) => (n = 1 ? (d.AddWindow(2002, "Outlook Host", "전달 작성"), d.SetActive(2002)) : 0))

    res := s.Service.Execute(MakeDraft(["a@corp.example"], ["c@corp.example"]))

    T.Equal(res.ComposeHwnd, 2002, "새로 뜬 작성 창을 채택하지 않았습니다")
    ; ^f 이후의 모든 입력이 새 창으로 갔는가
    for h in s.Drv.History {
        if (h.Op = "SendKeys" && h.Arg = "^f")
            continue
        if (h.Op = "SendKeys" || h.Op = "Paste" || h.Op = "SendCommit")
            T.Equal(h.Hwnd, 2002, "팝아웃 이후 입력이 이전 창(" . h.Hwnd . ")으로 갔습니다")
    }
}
T.Case("팝아웃 작성 창이 뜨면 그 창을 채택한다", "F-102", CasePopOutWindowIsAdopted)

CaseInlineComposeKeepsSameWindow() {
    s := MakeSetup()
    res := s.Service.Execute(MakeDraft(["a@corp.example"]))
    T.Equal(res.ComposeHwnd, 1001, "창이 안 바뀌었는데 다른 핸들을 썼습니다")
}
T.Case("인라인 작성이면 같은 창을 그대로 쓴다", "F-102", CaseInlineComposeKeepsSameWindow)

CaseAbortsIfFocusLeavesOutlook() {
    s := MakeSetup()
    s.Drv.OnWait((d, n) => (n = 1 ? (d.AddWindow(3003, "Notepad", "메모장"), d.SetActive(3003)) : 0))
    T.Throws(() => s.Service.Execute(MakeDraft(["a@corp.example"])))
    ; ^f 외에는 아무것도 안 나갔어야 한다
    T.Equal(s.Drv.SentKeys.Length, 1, "Outlook 을 벗어났는데 계속 입력했습니다")
    T.Equal(s.Drv.SentKeys[1], "^f")
}
T.Case("전달 후 포커스가 Outlook 을 벗어나면 멈춘다", "F-102", CaseAbortsIfFocusLeavesOutlook)

; ★ 지난 사고의 원인. 되찾으면 안 된다.
CaseNeverStealsFocusBack() {
    s := MakeSetup()
    s.Drv.OnWait((d, n) => (n = 1 ? (d.AddWindow(2002, "Outlook Host", "전달"), d.SetActive(2002)) : 0))
    s.Service.Execute(MakeDraft(["a@corp.example"]))
    T.Equal(s.Drv.Activations.Length, 0,
        "포커스를 되찾으려고 Activate 를 불렀습니다. 이게 지난 사고의 원인입니다")
}
T.Case("어떤 경우에도 포커스를 되찾지 않는다", "F-102", CaseNeverStealsFocusBack)

; ------------------------------------------------------------------------------
; 4. ★ 버그 B — 본문까지 Tab 횟수 (계약 37~39)
; ------------------------------------------------------------------------------

CaseTabCountDefault() {
    s := MakeSetup()
    s.Service.Execute(MakeDraft(["a@corp.example"], ["c@corp.example"]))
    ; To->Cc 1번 + Cc->본문 2번 = 3번
    T.Equal(CountKeys(s.Drv, "{Tab}"), 3,
        "기본 설정에서 Tab 횟수가 다릅니다")
}
T.Case("기본값이면 Tab 이 3번 나간다", "F-103", CaseTabCountDefault)

; ★ 1.4.1: 숨은 참조(Bcc) 보정을 Tab 횟수 하나로 합쳤다. 본문까지의 Tab 은
;   CcToBodyTabs 그대로다 - 다른 설정이 더해지지 않는다.
CaseTabCountIsOneSetting() {
    src := FileRead(A_ScriptDir . "\..\src\app\ComposeAdapter.ahk", "UTF-8")
    code := ""
    for line in StrSplit(src, "`n") {
        if (SubStr(Trim(line), 1, 1) = ";")
            continue
        code .= line . "`n"
    }
    T.False(InStr(code, "BccVisibleExtraTab") > 0, "★ 지운 Bcc 보정을 아직 읽습니다")
}
T.Case("★ 본문까지 Tab 은 설정 하나다 (Bcc 보정 없음)", "F-103", CaseTabCountIsOneSetting)

CaseTabCountConfigurable() {
    ov := Map()
    ov["CcToBodyTabs"] := 3
    s := MakeSetup(ov)
    s.Service.Execute(MakeDraft(["a@corp.example"], ["c@corp.example"]))
    T.Equal(CountKeys(s.Drv, "{Tab}"), 4, "CcToBodyTabs 설정이 무시됐습니다")
}
T.Case("Tab 횟수가 설정값이다 (코드에 박혀 있지 않다)", "F-103", CaseTabCountConfigurable)

; ------------------------------------------------------------------------------
; 5. ★ 버그 C — 클립보드 복원 시점 (계약 40~42)
; ------------------------------------------------------------------------------

CaseRestoreHappensAfterBodyPaste() {
    s := MakeSetup()
    s.Service.Execute(MakeDraft(["a@corp.example"], ["c@corp.example"]))

    ; 타임라인에서 마지막 Paste 와 Restore 위치를 본다
    lastPaste := 0
    restoreAt := 0
    for idx, e in s.Timeline {
        if (e.Src = "drv" && e.Op = "Paste")
            lastPaste := idx
        if (e.Src = "clip" && e.Op = "Restore")
            restoreAt := idx
    }
    T.True(lastPaste > 0, "본문 붙여넣기가 없습니다")
    T.True(restoreAt > 0, "클립보드를 복원하지 않았습니다")
    T.True(restoreAt > lastPaste, "붙여넣기 전에 클립보드를 복원했습니다 (버그 C)")

    ; 그 사이에 복원 대기가 있었는가
    waitBetween := 0
    idx := lastPaste + 1
    while (idx < restoreAt) {
        e := s.Timeline[idx]
        if (e.Src = "drv" && e.Op = "Wait")
            waitBetween += e.Ms
        idx++
    }
    T.True(waitBetween >= 800,
        "본문 붙여넣기와 복원 사이 대기가 부족합니다 (" . waitBetween . "ms). WebView2 가 아직 읽는 중일 수 있습니다")
}
T.Case("본문 붙여넣기 뒤 충분히 기다린 다음 복원한다", "F-104", CaseRestoreHappensAfterBodyPaste)

; ★ 1.4.1: 단계마다 자기 대기 값을 쓴다. 전에는 붙여넣기 · 확정 · 칸 이동 대기를 받는 사람 ·
;   참조 · 본문이 돌려 썼다. 값마다 다른 숫자를 주고, 대기가 매크로 순서대로 그 값으로
;   나가는지 본다. 순서: 창 열림 → 받는 사람(붙여넣기 전 · 뒤 · Enter 뒤) → 참조 칸 이동
;   → 참조(붙여넣기 전 · 뒤 · Enter 뒤) → 본문 Tab × 2 → 본문 준비 → 붙여넣기 전 → 복원 전
CaseEachStepWaitsItsOwnValue() {
    ov := Map()
    ov["TimingPreset"] := "Custom"
    s := MakeSetup(ov)
    s.Settings.CustomProfile := { ForwardOpenMs: 901, ToPasteMs: 11, ToCommitMs: 12, CcTabMs: 13
        , CcPasteMs: 14, CcCommitMs: 15, BodyTabMs: 16, BodyReadyMs: 17, BodyPasteMs: 18
        , ClipboardRestoreMs: 802 }
    s.Service.Execute(MakeDraft(["a@corp.example"], ["c@corp.example"]))

    got := []
    for e in s.Timeline {
        if (e.Src = "drv" && e.Op = "Wait")
            got.Push(e.Ms)
    }
    want := [901, 11, 12, 12, 13, 14, 15, 15, 16, 16, 17, 18, 802]
    ; got 안에서 want 가 순서대로 나타나는가 (다른 대기가 사이에 있어도 된다)
    i := 1
    for ms in got {
        if (i <= want.Length && ms = want[i])
            i++
    }
    T.Equal(i - 1, want.Length, "★ 단계별 대기가 순서대로 그 값으로 나가지 않았습니다. 실제: " . JoinNums(got))
}
JoinNums(arr) {
    out := ""
    for n in arr
        out .= (out = "" ? "" : ",") . n
    return out
}
T.Case("★ 단계마다 자기 대기 값을 쓴다", "F-104", CaseEachStepWaitsItsOwnValue)

CaseRestoreCanBeDisabled() {
    ov := Map()
    ov["RestoreClipboard"] := false
    s := MakeSetup(ov)
    s.Service.Execute(MakeDraft(["a@corp.example"]))
    T.Equal(IndexOfOp(s.Timeline, "clip", "Restore"), 0, "복원하지 않기로 했는데 복원했습니다")
}
T.Case("설정으로 복원을 끌 수 있다", "F-104", CaseRestoreCanBeDisabled)

CaseRestoreEvenOnFailure() {
    s := MakeSetup()
    ; 본문 직전 대기에서 창이 바뀌어 실패시킨다
    s.Drv.OnWait((d, n) => (n >= 6 ? d.SetActive(9999) : 0))
    try s.Service.Execute(MakeDraft(["a@corp.example"], ["c@corp.example"]))
    T.True(IndexOfOp(s.Timeline, "clip", "Restore") > 0
        || IndexOfOp(s.Timeline, "clip", "RestoreFailed") > 0,
        "중간에 실패했는데 클립보드를 복원하지 않았습니다")
}
T.Case("중간에 실패해도 클립보드를 복원한다", "F-104", CaseRestoreEvenOnFailure)

; 끝난 전달에서 사람에게 보일 글. "" 이면 창을 띄우지 않는다.
NoticeOf(html := "<p>본문</p>", bodyId := "BODY1", restoreFails := false, overrides := "", copyDuring := false) {
    s := MakeSetup(overrides)
    s.Clip.SetRestoreFails(restoreFails)
    if copyDuring      ; 본문을 붙여넣은 뒤 마지막으로 기다리는 사이에 사용자가 새로 복사했다
        s.Drv.OnWait((d, n) => (CountKeys(d, "^v") = 2 ? s.Clip.SetText("new") : 0))
    res := s.Service.Execute(MakeDraft(["a@corp.example"], [], html, bodyId))
    T.True(res.Ok)
    return { Text: ComposeNoticeView(res, Lang("ko")), Clip: s.Clip }
}

CaseNoticeOnlyWhenNeeded() {
    off := Map()
    off["RestoreClipboard"] := false
    T.Equal(NoticeOf().Text, "", "★ 평소 성공에 창을 띄웁니다")
    T.Equal(NoticeOf("", "NONE").Text, "", "★ 본문을 NONE 으로 둔 메뉴에 창을 띄웁니다")
    T.Equal(NoticeOf(, , true, off).Text, "", "되돌리기를 껐는데 실패했다고 합니다")
    copied := NoticeOf(, , true, "", true)
    T.Equal(copied.Text, "", "★ 새로 복사한 것을 지킨 것을 실패라고 합니다")
    T.Equal(copied.Clip.History[copied.Clip.History.Length].Op, "RestoreSkipped", "전제가 깨졌습니다")

    T.Contains(NoticeOf("").Text, "BODY1.html", "★ 본문을 건너뛰고 말하지 않습니다")
    T.Contains(NoticeOf(, , true).Text, "clipboard is busy", "★ 클립보드를 되돌리지 못하고 말하지 않습니다")
    both := NoticeOf("", , true).Text
    T.Contains(both, "BODY1.html")
    T.Contains(both, "clipboard is busy")
    for other in ["", true, 0, { Ok: true }]
        T.Equal(ComposeNoticeView(other, Lang("ko")), "", "전달이 아닌 동작의 결과에 창을 띄웁니다")
}
T.Case("★ 전달이 끝난 뒤에는 알릴 것이 있을 때만 알린다", "F-104", CaseNoticeOnlyWhenNeeded)

CaseFailureAlsoTellsRestoreFailure() {
    s := MakeSetup()
    s.Clip.SetRestoreFails(true)
    s.Drv.OnWait((d, n) => (n >= 6 ? d.SetActive(9999) : 0))
    T.Throws(() => s.Service.Execute(MakeDraft(["a@corp.example"], ["c@corp.example"])), "clipboard is busy")
}
T.Case("전달이 멈췄을 때도 클립보드를 되돌리지 못한 것을 말한다", "F-104", CaseFailureAlsoTellsRestoreFailure)

; ------------------------------------------------------------------------------
; 6. 타이밍이 설정에서 온다 (계약 43~44)
; ------------------------------------------------------------------------------

CaseTimingComesFromSettings() {
    ovF := Map()
    ovF["TimingPreset"] := "Fast"
    fast := MakeSetup(ovF)
    fast.Service.Execute(MakeDraft(["a@corp.example"], ["c@corp.example"]))

    ovS := Map()
    ovS["TimingPreset"] := "Safe"
    safe := MakeSetup(ovS)
    safe.Service.Execute(MakeDraft(["a@corp.example"], ["c@corp.example"]))

    T.True(safe.Drv.TotalWaitMs > fast.Drv.TotalWaitMs,
        "프리셋을 바꿔도 대기 시간이 같습니다. 지연값이 코드에 박혀 있습니다")
}
T.Case("프리셋을 바꾸면 대기 시간이 바뀐다", "F-105", CaseTimingComesFromSettings)

; ------------------------------------------------------------------------------
; 7. 키 순서 (계약 45~47)
; ------------------------------------------------------------------------------

CaseFullKeyOrder() {
    s := MakeSetup()
    s.Service.Execute(MakeDraft(["a@corp.example"], ["c@corp.example"]))
    T.Equal(s.Drv.KeyTrace(),
        "^f ^v {Enter} {Tab} ^v {Enter} {Tab} {Tab} ^v",
        "전달 순서가 계약과 다릅니다")
}
T.Case("전체 키 순서가 계약대로다", "F-106", CaseFullKeyOrder)

CaseNoCcSkipsPasteAndCommit() {
    s := MakeSetup()
    s.Service.Execute(MakeDraft(["a@corp.example"]))
    T.Equal(s.Drv.KeyTrace(),
        "^f ^v {Enter} {Tab} {Tab} {Tab} ^v",
        "Cc 가 없는데 빈 붙여넣기나 확정을 보냈습니다")
}
T.Case("Cc 가 없으면 붙여넣기와 확정을 건너뛴다", "F-106", CaseNoCcSkipsPasteAndCommit)

CaseNoBodySkipsBodyPaste() {
    s := MakeSetup()
    res := s.Service.Execute(MakeDraft(["a@corp.example"], ["c@corp.example"], "", "NONE"))
    T.Equal(s.Drv.KeyTrace(),
        "^f ^v {Enter} {Tab} ^v {Enter} {Tab} {Tab}",
        "본문이 없는데 붙여넣었습니다")
    T.True(res.Ok, "본문 없는 전달이 실패로 보고됐습니다")
}
T.Case("본문이 NONE 이면 본문 붙여넣기가 없다", "F-106", CaseNoBodySkipsBodyPaste)

CaseRecipientsJoinedWithSemicolon() {
    s := MakeSetup()
    s.Service.Execute(MakeDraft(["a@corp.example", "b@corp.example"]))
    T.Equal(s.Clip.Published[1].Text, "a@corp.example; b@corp.example",
        "수신자 구분자가 다릅니다")
}
T.Case("수신자를 세미콜론으로 잇는다", "F-106", CaseRecipientsJoinedWithSemicolon)

; ------------------------------------------------------------------------------
; 8. 안전 (계약 48~51)
; ------------------------------------------------------------------------------

CaseNeverSendsMail() {
    s := MakeSetup()
    s.Service.Execute(MakeDraft(["a@corp.example"], ["c@corp.example"]))
    for k in s.Drv.SentKeys {
        T.False(WindowDriver.IsSendKeystroke(k) && k != "{Enter}",
            "발송 키가 나갔습니다: " . k)
    }
    ; {Enter} 는 SendCommit 경로로만 나가야 한다
    commits := 0
    for h in s.Drv.History {
        if (h.Op = "SendCommit")
            commits++
        if (h.Op = "SendKeys" && InStr(h.Arg, "{Enter}"))
            T.True(false, "SendKeys 로 Enter 를 보냈습니다")
    }
    T.Equal(commits, 2, "수신자 확정 Enter 횟수가 다릅니다")
}
T.Case("어떤 경로에서도 발송 키가 나가지 않는다", "F-107", CaseNeverSendsMail)

CaseVerifiedIsAlwaysFalse() {
    s := MakeSetup()
    res := s.Service.Execute(MakeDraft(["a@corp.example"]))
    T.False(res.Verified,
        "키보드만으로 입력을 증명할 수 없는데 Verified 를 참으로 보고했습니다")
}
T.Case("Verified 는 언제나 거짓이다", "F-107", CaseVerifiedIsAlwaysFalse)

CaseMessageAsksUserToCheck() {
    s := MakeSetup()
    res := s.Service.Execute(MakeDraft(["a@corp.example"]))
    T.True(InStr(res.Message, "확인") || InStr(res.Message, "검토"),
        "사람이 확인해야 한다는 것이 메시지에 없습니다: " . res.Message)
}
T.Case("완료 메시지가 사람의 확인을 요구한다", "F-107", CaseMessageAsksUserToCheck)

CaseFailureReportsStageAndLeftOpen() {
    s := MakeSetup()
    s.Drv.OnWait((d, n) => (n >= 3 ? d.SetActive(9999) : 0))
    failed := false
    try {
        s.Service.Execute(MakeDraft(["a@corp.example"], ["c@corp.example"]))
    } catch as err {
        failed := true
        ; ★ 전에는 InStr(err.Message, "초안") || InStr(err.Message, "창") 이었다.
        ;   WindowDriver 가 던지는 "대상 창이 활성에서 벗어났습니다" 에 이미 "창" 이
        ;   있으므로 둘째 항이 **언제나 참**이었고, 첫 항이 깨져도 통과했다.
        ;   케이스 이름이 Stage 와 LeftOpen 이니, 문자열이 아니라 구조를 본다 —
        ;   ComposeAdapter 는 e.Result 에 { Ok, Stage, Message, DraftLeftOpen, ... } 을 붙인다.
        T.True(IsObject(err.Result), "실패에 Result 가 붙지 않았습니다: " . err.Message)
        T.True(Trim(String(err.Result.Stage)) != "",
            "어느 단계에서 실패했는지 알려주지 않습니다")
        T.True(err.Result.DraftLeftOpen,
            "남은 초안을 사람이 확인해야 한다는 것을 알리지 않습니다")
        T.Contains(err.Message, "초안",
            "실패 메시지가 남은 초안을 설명하지 않습니다: " . err.Message)
    }
    T.True(failed, "창이 바뀌었는데 성공했다고 보고했습니다")
}
T.Case("중간 실패를 숨기지 않고 알린다", "F-107", CaseFailureReportsStageAndLeftOpen)

; ------------------------------------------------------------------------------
; 9. 계층 (계약 52~53)
; ------------------------------------------------------------------------------

CaseLayerRules() {
    src := FileRead(A_ScriptDir . "\..\src\app\ComposeAdapter.ahk", "UTF-8")
    T.False(RegExMatch(src, "im)^\s*#Include") > 0, "L2 에 #Include 가 있습니다")
    T.False(RegExMatch(src, "im)^\s*global\s") > 0, "전역 변수가 있습니다")
    T.False(RegExMatch(src, "i)(^|[^.\w])WinActivate\s*\(") > 0, "OS 를 직접 호출합니다")
    T.False(RegExMatch(src, "i)(^|[^.\w])FileRead\s*\(") > 0, "파일을 직접 읽습니다")
    T.False(RegExMatch(src, "i)(^|[^.\w])MsgBox\b") > 0, "L2 에 GUI 호출이 있습니다")
}
T.Case("L2 계층 규칙을 지킨다", "F-108", CaseLayerRules)

CaseNoHardcodedDelays() {
    src := FileRead(A_ScriptDir . "\..\src\app\ComposeAdapter.ahk", "UTF-8")
    T.False(RegExMatch(src, "i)(^|[^.\w])Sleep\s+\d") > 0,
        "Sleep 에 숫자가 직접 박혀 있습니다. 주입받은 드라이버의 Wait 를 쓰십시오")
}
T.Case("지연값이 코드에 박혀 있지 않다", "F-108", CaseNoHardcodedDelays)

; ------------------------------------------------------------------------------
; 멈춘 전달의 안내 (ComposeFailureView): 어느 단계인지, 속도 설정 단추를 줄지
; ------------------------------------------------------------------------------
; 전달 창이 제때 안 뜬 원인 (어댑터가 TimingFix 로 표시한다)
LateWindowCause() {
    c := FocusLostError("late")
    c.TimingFix := true
    return c
}

CaseFailureViewByStage() {
    useLang := Lang("ko")
    ; 단계마다: 첫 줄에 단계 이름, 초안 문장은 한 번만 (단추 여부는 원인이 정한다 - 아래 케이스)
    for stage, name in Map("OpenCompose", "전달 창 열기", "To", "받는 사람(To)", "Cc", "참조(Cc)"
        , "NavigateBody", "본문 칸으로 이동", "Body", "본문 붙여넣기") {
        msg := "원인." . useLang.Tr("root.draftMayRemain")
        v := ComposeFailureView({ Stage: stage, Message: msg, DraftLeftOpen: true }, SafetyError("x"), useLang)
        T.True(InStr(v.Text, useLang.Tr("root.stoppedAt", name)) = 1, stage . ": 첫 줄이 단계 이름이 아닙니다: " . v.Text)
        T.Contains(v.Text, "원인.", stage . ": 원래 메시지가 빠졌습니다")
        T.True(v.OfferTrace, stage . ": 멈췄는데 진단 단추가 없습니다")
        T.Equal(StrSplit(v.Text, useLang.Tr("root.draftMayRemain")).Length, 2, stage . ": 초안 문장이 두 번 나옵니다")
    }
    v := ComposeFailureView({ Stage: "OpenCompose", Message: "m", DraftLeftOpen: true }, LateWindowCause(), useLang)
    T.True(v.OfferTiming, "전달 창이 안 떴는데 단추가 없습니다")
    T.True(v.OfferTrace, "속도 단추가 있을 때 진단 단추가 없습니다")
    T.Contains(v.Text, "Safe", "속도 안내가 없습니다")
}
T.Case("멈춘 단계마다 이름 한 줄, 창이 안 뜬 경우에만 속도 설정 제안", "F-107", CaseFailureViewByStage)

CaseFailureViewOfferByCause() {
    useLang := Lang("ko")
    open := { Stage: "OpenCompose", Message: "원인", DraftLeftOpen: true }
    T.True(ComposeFailureView(open, LateWindowCause(), useLang).OfferTiming, "창이 제때 안 떴는데 단추가 없습니다")
    ; 다른 단계에서는 같은 표시가 있어도 주지 않는다 (이 표시는 전달 창 열기에서만 붙는다)
    T.False(ComposeFailureView({ Stage: "To", Message: "m", DraftLeftOpen: true }, LateWindowCause(), useLang).OfferTiming)
    ; 시간으로 고쳐지지 않는 원인: 사용자가 다른 창으로 옮김(초점 검사) · 클립보드 사용 중 · 수정키 눌림 · Classic Outlook · 원인 없음
    for cause in [FocusLostError("user switched window"), SafetyError("x"), Error("clipboard busy"), ""] {
        v := ComposeFailureView(open, cause, useLang)
        T.False(v.OfferTiming, "시간으로 고쳐지지 않는 원인에 단추가 붙었습니다: " . (IsObject(cause) ? Type(cause) : "없음"))
        T.True(InStr(v.Text, "멈췄습니다") > 0, "단계 이름은 그대로 말해야 합니다")
        T.False(InStr(v.Text, "Safe"), "속도 안내가 붙었습니다")
    }
}
T.Case("★ 속도 설정 단추는 전달 창이 제때 안 뜬 원인에만", "F-107", CaseFailureViewOfferByCause)

CaseAdapterMarksOnlyLateWindow() {
    useLang := Lang("ko")
    ; (a) 전달 키 뒤 활성 창이 없다 = 전달 창이 제때 안 떴다 -> 표시 + 단추
    s := MakeSetup()
    s.Drv.OnWait((d, n) => (n = 1 ? d.SetActive(0) : 0))
    caught := ""
    try {
        s.Service.Execute(MakeDraft(["a@corp.example"], []))
    } catch as err {
        caught := err
    }
    T.True(IsObject(caught), "창이 안 떴는데 성공했습니다")
    T.True(HasProp(caught.Cause, "TimingFix") && caught.Cause.TimingFix, "★ 창이 안 뜬 원인에 표시가 없습니다")
    T.True(ComposeFailureView(caught.Result, caught.Cause, useLang).OfferTiming, "창이 안 떴는데 단추가 없습니다")
    ; (b) 작성 중 사용자가 다른 창으로 옮겼다 (드라이버의 초점 검사) -> 표시 없음, 단추 없음
    s := MakeSetup()
    s.Drv.OnWait((d, n) => (n >= 3 ? d.SetActive(9999) : 0))
    caught := ""
    try {
        s.Service.Execute(MakeDraft(["a@corp.example"], ["c@corp.example"]))
    } catch as err {
        caught := err
    }
    T.True(IsObject(caught), "창이 바뀌었는데 성공했습니다")
    T.False(HasProp(caught.Cause, "TimingFix"), "★ 사용자가 창을 옮긴 오류에 속도 표시가 붙었습니다")
    T.False(ComposeFailureView(caught.Result, caught.Cause, useLang).OfferTiming, "★ 창을 옮긴 경우에 단추가 붙었습니다")
}
T.Case("★ 어댑터는 전달 창이 안 뜬 오류에만 속도 표시를 붙인다 (창을 옮긴 경우는 아니다)", "F-107", CaseAdapterMarksOnlyLateWindow)

CaseFailureViewNoOffer() {
    useLang := Lang("en")
    ; 사전 검사: 메시지만
    v := ComposeFailureView({ Stage: "Precheck", Message: "bad input", DraftLeftOpen: false }, "", useLang)
    T.False(v.OfferTiming || v.OfferTrace, "사전 검사 실패에 단추가 붙었습니다")
    T.Equal(v.Text, "bad input", "사전 검사 실패의 글이 바뀌었습니다")
    ; 사용자가 Esc 로 멈춤: 취소 메시지만 - 단계 제목도 단추도 없다
    v := ComposeFailureView({ Stage: "To", Message: "cancelled", DraftLeftOpen: true }, CancelledError("x"), useLang)
    T.False(v.OfferTiming || v.OfferTrace, "취소에 단추가 붙었습니다")
    T.Equal(v.Text, "cancelled", "★ 취소에 단계 제목이 붙었습니다")
}
T.Case("사전 검사 실패와 직접 취소는 단추 · 제목 없이 메시지만", "F-107", CaseFailureViewNoOffer)

class SimulatedEdgeDriver extends FakeWindowDriver {
    ProcessName := "msedge.exe"
    Url := "https://outlook.office.com/mail/inbox"
    Document := 12
    Field := ""
    OpenForward := true
    FocusForwardTo := true
    SwitchOnCommit := false
    BeforeCommit := ""
    RedirectFocus := false
    FocusMoves := []
    ToEditors := []
    ScanError := 0
    ToLabel := "To"
    ToLinkedLabel := ""
    ToContainerName := ""
    ToRecipientField := ""
    ToContainer := 0
    ToVisible := true
    OmitEditorList := false
    FocusUsesContainer := false
    FocusUnavailable := false
    CcVisible := true
    CcLabel := "Cc"
    BodyLabel := "Message body"
    DelayNextTab := false
    AcceptRecipientOnPaste := false
    RecipientChips := 0

    WindowProcessName(hwnd) => this.ProcessName
    EdgeFocus(hwnd) {
        if (!this.IsActive(hwnd) || this.ProcessName != "msedge.exe" || this.FocusUnavailable)
            return ""
        focus := { Url: this.Url, Document: this.Document, Name: this.Field
            , Element: this.Field, Editable: this.Field != "" }
        if (this.Field = "Cc")
            focus.Name := this.CcLabel
        if (this.Field = "Message body")
            focus.Name := this.BodyLabel
        if (this.Field = "To" && this.ToEditors.Length) {
            editor := this.ToEditors[1]
            focus.Element := this.FocusUsesContainer ? editor.Container : editor.Element
            focus.Name := this.FocusUsesContainer ? editor.ContainerName : editor.Name
            focus.LabelName := editor.LabelName
            focus.Container := this.FocusUsesContainer ? 0 : editor.Container
            focus.ContainerName := editor.ContainerName
            if editor.HasOwnProp("RecipientField")
                focus.RecipientField := editor.RecipientField
        }
        return focus
    }
    SameEdgeDocument(a, b) => a = b
    SameEdgeElement(a, b) => (IsObject(a) && IsObject(b)) ? a = b : (!IsObject(a) && !IsObject(b) && a = b)
    EdgeEditors(hwnd, document) {
        if IsObject(this.ScanError)
            throw this.ScanError
        return this.OmitEditorList ? [] : this.ToEditors
    }
    EdgeRecipientChipCount(well) => this.RecipientChips

    EdgeControlInDocument(element, document) {
        if (document != this.Document)
            return false
        for editor in this.ToEditors {
            if (this.SameEdgeElement(element, editor.Element)
                || (IsObject(editor.Container) && this.SameEdgeElement(element, editor.Container)))
                return true
        }
        return false
    }

    AddToEditor(element) {
        this.ToEditors.Push({
            Element: element, Name: this.ToLabel, LabelName: this.ToLinkedLabel, ContainerName: this.ToContainerName
            , RecipientField: this.ToRecipientField, Container: this.ToContainer
            , Editable: true, Visible: this.ToVisible, Focusable: true
        })
    }

    FocusEdgeEditor(hwnd, element) {
        this.FocusMoves.Push(element)
        if !this.RedirectFocus
            this.Field := "To"
    }

    SendKeys(hwnd, keys) {
        super.SendKeys(hwnd, keys)
        if (keys = "^+f" && this.OpenForward) {
            this.AddToEditor("draft-to")
            this.Field := this.FocusForwardTo ? "To" : "Message body"
        } else if (keys = "{Tab}") {
            if this.DelayNextTab
                this.DelayNextTab := false
            else
                this.AdvanceTab()
        }
    }

    Paste(hwnd) {
        super.Paste(hwnd)
        if (this.AcceptRecipientOnPaste && this.Field = "To") {
            this.RecipientChips += 1
            this.Field := "Subject"
        }
    }

    AdvanceTab() {
        switch this.Field {
            case "To": this.Field := this.CcVisible ? "Cc" : "Subject"
            case "Cc": this.Field := "Subject"
            case "Subject": this.Field := "Message body"
        }
    }

    ReplaceDraftTo() {
        this.ToEditors := []
        this.AddToEditor("different-draft-to")
    }

    SendCommit(hwnd, recheck := "") {
        if this.SwitchOnCommit
            this.Document += 1
        if IsObject(this.BeforeCommit)
            this.BeforeCommit.Call()
        super.SendCommit(hwnd, recheck)
    }
}

MakeEdgeSetup() {
    drv := SimulatedEdgeDriver()
    drv.AddWindow(1001, "Chrome_WidgetWin_1")
    clip := MemoryClipboard()
    settings := FakeSettings()
    return { Drv: drv, Clip: clip, Settings: settings, Service: ComposeService(drv, clip, settings) }
}

CaseEdgeWebForwardUsesVerifiedFields() {
    s := MakeEdgeSetup()
    res := s.Service.Execute(MakeDraft(["to@example.com"], ["cc@example.com"]))
    T.True(res.Ok)
    T.Equal(s.Drv.KeyTrace(), "^+f ^v {Enter} {Tab} ^v {Enter} {Tab} {Tab} ^v")
    T.Equal(s.Drv.Activations.Length, 0)
}
T.Case("Edge 웹 Outlook: 웹 전달 키로 초안을 열고 입력 칸을 확인한다", "F-100", CaseEdgeWebForwardUsesVerifiedFields)

CaseEdgeUsesFocusedRecipientGroup() {
    s := MakeEdgeSetup()
    s.Drv.ToLabel := ""
    s.Drv.ToRecipientField := "To"
    s.Drv.ToContainer := {}
    T.True(s.Service.Execute(MakeDraft(["to@example.com"], [], "")).Ok)
    T.Equal(s.Drv.KeyTrace(), "^+f ^v {Enter}")
    T.Equal(s.Drv.FocusMoves.Length, 0)
    T.Equal(s.Clip.Published[1].Text, "to@example.com")

    s := MakeEdgeSetup()
    s.Drv.ToRecipientField := "To"
    s.Drv.ToLabel := "Cc"
    T.Throws(() => s.Service.Execute(MakeDraft(["to@example.com"])), Lang("ko").Tr("root.edgeForwardNotReady"))
    T.Equal(s.Drv.KeyTrace(), "^+f")

    s := MakeEdgeSetup()
    s.Drv.ToRecipientField := "To"
    s.Drv.OnWait((d, n) => (n = 2 ? d.Field := "Subject" : 0))
    T.Throws(() => s.Service.Execute(MakeDraft(["to@example.com"])), Lang("ko").Tr("root.edgeFieldMissing", "To"))
    T.Equal(s.Drv.KeyTrace(), "^+f")
}
T.Case("Edge web Outlook uses the focused recipient group and stops on a conflicting field", "F-100", CaseEdgeUsesFocusedRecipientGroup)

CaseEdgeSkipsEnterWhenPasteAlreadyAddsRecipient() {
    s := MakeEdgeSetup()
    s.Drv.ToRecipientField := "To"
    s.Drv.ToContainer := {}
    s.Drv.AcceptRecipientOnPaste := true
    T.True(s.Service.Execute(MakeDraft(["to@example.com"])).Ok)
    T.Equal(s.Drv.KeyTrace(), "^+f ^v {Tab} ^v")
    T.Equal(s.Clip.Published.Length, 2)
}
T.Case("Edge web Outlook skips Enter when the pasted recipient is already registered", "F-100", CaseEdgeSkipsEnterWhenPasteAlreadyAddsRecipient)

CaseEdgeRefusesWrongTabOrBrowser() {
    for url in ["https://outlook.office.com.example.org/mail/inbox", "http://outlook.office.com/mail"
        , "https://outlook.live.com/calendar", "https://example.org/mail"] {
        s := MakeEdgeSetup()
        s.Drv.Url := url
        T.Throws(() => s.Service.Execute(MakeDraft(["to@example.com"])), Lang("ko").Tr("root.edgeSelectMessage"))
        T.Equal(s.Drv.SentKeys.Length, 0)
    }
    s := MakeEdgeSetup()
    s.Drv.ProcessName := "chrome.exe"
    T.Throws(() => s.Service.Execute(MakeDraft(["to@example.com"])), Lang("ko").Tr("root.notSupportedOutlook", "Chrome_WidgetWin_1"))
    T.Equal(s.Drv.SentKeys.Length, 0)
}
T.Case("Edge 웹 Outlook: 다른 탭과 브라우저에는 입력하지 않는다", "F-100", CaseEdgeRefusesWrongTabOrBrowser)

CaseEdgeRequiresComposeAndRecipientFocus() {
    noDraft := MakeEdgeSetup()
    noDraft.Drv.OpenForward := false
    useLang := Lang("ko")
    T.Throws(() => noDraft.Service.Execute(MakeDraft(["to@example.com"])),
        useLang.Tr("root.edgeForwardNotReady") . "`n" . useLang.Tr("root.edgeForwardWaitBudget", 3500))
    T.Equal(noDraft.Drv.KeyTrace(), "^+f")
    T.Equal(noDraft.Drv.TotalWaitMs, 3500)

    noDraft := MakeEdgeSetup()
    profile := noDraft.Settings.TimingProfile()
    profile.ForwardOpenMs := 5000
    noDraft.Settings.CustomProfile := profile
    noDraft.Settings.Set("TimingPreset", "Custom")
    noDraft.Drv.OpenForward := false
    T.Throws(() => noDraft.Service.Execute(MakeDraft(["to@example.com"])),
        useLang.Tr("root.edgeForwardNotReady") . "`n" . useLang.Tr("root.edgeForwardWaitBudget", 5000))
    T.Equal(noDraft.Drv.KeyTrace(), "^+f")
    T.Equal(noDraft.Drv.TotalWaitMs, 5000)

    moved := MakeEdgeSetup()
    moved.Drv.SwitchOnCommit := true
    T.Throws(() => moved.Service.Execute(MakeDraft(["to@example.com"])), Lang("ko").Tr("root.edgeFocusChanged"))
    T.Equal(moved.Drv.KeyTrace(), "^+f ^v")
}
T.Case("Edge 웹 Outlook: 초안이나 입력 탭이 확인되지 않으면 멈춘다", "F-100", CaseEdgeRequiresComposeAndRecipientFocus)

CaseEdgeFindsToWhenDraftFocusesBody() {
    s := MakeEdgeSetup()
    s.Drv.FocusForwardTo := false
    s.Drv.ToLabel := "To, edit"
    res := s.Service.Execute(MakeDraft(["to@example.com"], []))
    T.True(res.Ok)
    T.Equal(s.Drv.FocusMoves.Length, 1)
    T.Equal(s.Drv.FocusMoves[1], "draft-to")
    T.Equal(s.Drv.KeyTrace(), "^+f ^v {Enter} {Tab} {Tab} {Tab} ^v")
    T.Equal(s.Clip.Published[1].Text, "to@example.com")
}
T.Case("Edge 웹 Outlook: 본문에 초점이 있는 전달 초안에서도 받는 사람을 채운다", "F-100", CaseEdgeFindsToWhenDraftFocusesBody)

CaseEdgeFindsDelayedToWithComboBoxLabel() {
    s := MakeEdgeSetup()
    s.Drv.OpenForward := false
    s.Drv.ToLabel := ""
    s.Drv.ToContainerName := "To"
    s.Drv.OnWait((d, n) => (n = 15 ? ShowEdgeRecipientComboBox(d) : 0))
    T.True(s.Service.Execute(MakeDraft(["to@example.com"], [], "")).Ok)
    T.Equal(s.Drv.FocusMoves.Length, 1)
    T.Equal(s.Drv.FocusMoves[1], "draft-to")
    T.Equal(s.Drv.KeyTrace(), "^+f ^v {Enter}")
}
T.Case("Edge 웹 Outlook: 늦게 열리는 초안의 콤보 상자에서 To 입력 칸을 찾는다", "F-100", CaseEdgeFindsDelayedToWithComboBoxLabel)

ShowEdgeRecipientComboBox(drv) {
    wrapper := {}
    drv.ToContainer := wrapper
    drv.AddToEditor("draft-to")
    drv.ToEditors.Push({ Element: wrapper, Name: "To", ContainerName: ""
        , Container: 0, Editable: true, Visible: true, Focusable: true })
}

CaseEdgeUsesFocusedToWhenDocumentSearchOmitsIt() {
    for visibility in ["not-listed", "offscreen-flag"] {
        s := MakeEdgeSetup()
        s.Drv.OmitEditorList := visibility = "not-listed"
        s.Drv.ToVisible := visibility != "offscreen-flag"
        T.True(s.Service.Execute(MakeDraft(["to@example.com"], [], "")).Ok)
        T.Equal(s.Drv.FocusMoves.Length, 0)
        T.Equal(s.Drv.KeyTrace(), "^+f ^v {Enter}")
        T.Equal(s.Clip.Published[1].Text, "to@example.com")
    }
}
T.Case("Edge 웹 Outlook: 목록에서 빠진 To도 실제 초점에서 확인한다", "F-100", CaseEdgeUsesFocusedToWhenDocumentSearchOmitsIt)

CaseEdgeRecognizesTheLinkedLabelAndPickerWrapper() {
    s := MakeEdgeSetup()
    s.Drv.ToLabel := ""
    s.Drv.ToLinkedLabel := "To"
    T.True(s.Service.Execute(MakeDraft(["to@example.com"], [], "")).Ok)
    T.Equal(s.Drv.KeyTrace(), "^+f ^v {Enter}")

    s := MakeEdgeSetup()
    s.Drv.ToLabel := ""
    s.Drv.ToContainer := {}
    s.Drv.ToContainerName := "To"
    s.Drv.FocusUsesContainer := true
    s.Drv.OnWait((d, n) => (n = 1 ? d.AddToEditor("alias-of-draft-to") : 0))
    T.True(s.Service.Execute(MakeDraft(["to@example.com"], [], "")).Ok)
    T.Equal(s.Drv.FocusMoves.Length, 0)
    T.Equal(s.Drv.KeyTrace(), "^+f ^v {Enter}")
}
T.Case("Edge 웹 Outlook: 연결된 To 레이블과 같은 받는 사람 입력 상자를 확인한다", "F-100", CaseEdgeRecognizesTheLinkedLabelAndPickerWrapper)

MarkExistingEdgeToFocused(drv) {
    drv.OmitEditorList := true
    drv.Field := "To"
}

CaseEdgeStopsBeforePastingUnverifiedTo() {
    s := MakeEdgeSetup()
    s.Drv.AddToEditor("existing-to")
    T.Throws(() => s.Service.Execute(MakeDraft(["to@example.com"])), Lang("ko").Tr("root.edgeSelectMessage"))
    T.Equal(s.Drv.SentKeys.Length, 0)
    T.Equal(s.Clip.Published.Length, 0)

    s := MakeEdgeSetup()
    s.Drv.OpenForward := false
    s.Drv.AddToEditor("hidden-existing-to")
    s.Drv.ToEditors[1].Visible := false
    s.Drv.OnWait((d, n) => (n = 3 ? MarkExistingEdgeToFocused(d) : 0))
    T.Throws(() => s.Service.Execute(MakeDraft(["to@example.com"])), Lang("ko").Tr("root.edgeForwardNotReady"))
    T.Equal(s.Drv.KeyTrace(), "^+f")
    T.Equal(s.Clip.Published.Length, 0)
    T.Equal(s.Drv.FocusMoves.Length, 0)

    s := MakeEdgeSetup()
    s.Drv.OnWait((d, n) => (n = 1 ? d.AddToEditor("second-to") : 0))
    T.Throws(() => s.Service.Execute(MakeDraft(["to@example.com"])), Lang("ko").Tr("root.edgeForwardNotReady"))
    T.Equal(s.Drv.KeyTrace(), "^+f")
    T.Equal(s.Clip.Published.Length, 0)
    T.Equal(s.Drv.FocusMoves.Length, 0)

    s := MakeEdgeSetup()
    s.Drv.FocusForwardTo := false
    s.Drv.RedirectFocus := true
    T.Throws(() => s.Service.Execute(MakeDraft(["to@example.com"])), Lang("ko").Tr("root.edgeForwardFocusUnconfirmed"))
    T.Equal(s.Drv.KeyTrace(), "^+f")
    T.Equal(s.Clip.Published.Length, 0)

    s := MakeEdgeSetup()
    s.Drv.FocusForwardTo := false
    s.Drv.RedirectFocus := true
    s.Drv.OnWait((d, n) => (n = 2 ? d.AddToEditor("second-to") : 0))
    T.Throws(() => s.Service.Execute(MakeDraft(["to@example.com"])), Lang("ko").Tr("root.edgeForwardNotReady"))
    T.Equal(s.Drv.FocusMoves.Length, 1)
    T.Equal(s.Drv.KeyTrace(), "^+f")
    T.Equal(s.Clip.Published.Length, 0)

    s := MakeEdgeSetup()
    s.Drv.OpenForward := false
    s.Drv.OnWait((d, n) => (n = 3 ? (d.Document += 1) : 0))
    T.Throws(() => s.Service.Execute(MakeDraft(["to@example.com"])), Lang("ko").Tr("root.edgeFocusChanged"))
    T.Equal(s.Drv.KeyTrace(), "^+f")
    T.Equal(s.Clip.Published.Length, 0)
}
T.Case("Edge 웹 Outlook: 기존·중복 To, 초점 이동 실패와 탭 변경에서는 붙여넣지 않는다", "F-100", CaseEdgeStopsBeforePastingUnverifiedTo)

CaseEdgeWaitsThroughBriefUnavailableDocumentFocus() {
    s := MakeEdgeSetup()
    s.Drv.OnWait((d, n) => (d.FocusUnavailable := n = 1))
    T.True(s.Service.Execute(MakeDraft(["to@example.com"], [], "")).Ok)
    T.Equal(s.Drv.KeyTrace(), "^+f ^v {Enter}")
}
T.Case("Edge 웹 Outlook: 초안 로딩 중 잠시 사라진 초점은 같은 탭에서 다시 확인한다", "F-100", CaseEdgeWaitsThroughBriefUnavailableDocumentFocus)

CaseEdgeRetriesUnavailableRecipientScan() {
    s := MakeEdgeSetup()
    s.Drv.FocusForwardTo := false
    s.Drv.OnWait((d, n) => (d.ScanError := n = 1 ? OSError(0x80040201) : 0))
    T.True(s.Service.Execute(MakeDraft(["to@example.com"], [], "")).Ok)
    T.Equal(s.Drv.Waits[1] + s.Drv.Waits[2], 350)
    T.Equal(s.Drv.FocusMoves.Length, 1)
    T.Equal(s.Drv.KeyTrace(), "^+f ^v {Enter}")
}
T.Case("Edge 웹 Outlook: 전달 초안의 UIA 요소를 다시 조회한 뒤 입력한다", "F-100", CaseEdgeRetriesUnavailableRecipientScan)

CaseEdgeRefusesUnavailableRecipientScan() {
    s := MakeEdgeSetup()
    s.Drv.OnWait((d, n) => (d.ScanError := OSError(-2147220991)))
    useLang := Lang("ko")
    T.Throws(() => s.Service.Execute(MakeDraft(["to@example.com"])),
        useLang.Tr("root.edgeForwardNotReady") . "`n" . useLang.Tr("root.edgeForwardWaitBudget", 3500))
    T.Equal(s.Drv.TotalWaitMs, 3500)
    T.Equal(s.Drv.FocusMoves.Length, 0)
    T.Equal(s.Drv.KeyTrace(), "^+f")
    T.Equal(s.Clip.Published.Length, 0)

    s := MakeEdgeSetup()
    s.Drv.OnWait((d, n) => (n = 1 ? d.ScanError := OSError(0x80040201) : d.Document += 1))
    T.Throws(() => s.Service.Execute(MakeDraft(["to@example.com"])), useLang.Tr("root.edgeFocusChanged"))
    T.Equal(s.Drv.TotalWaitMs, 350)
    T.Equal(s.Drv.KeyTrace(), "^+f")
    T.Equal(s.Clip.Published.Length, 0)
}
T.Case("Edge 웹 Outlook: 접근성 조회 실패가 계속되거나 탭이 바뀌면 입력을 멈춘다", "F-100", CaseEdgeRefusesUnavailableRecipientScan)

CaseEdgeLimitsUnavailableRecipientScanRetry() {
    for failure in [OSError(0x80004005), Error("Unrelated error mentioning 0x80040201")] {
        s := MakeEdgeSetup()
        scanError := failure
        s.Drv.OnWait((d, n) => (d.ScanError := scanError))
        T.Throws(() => s.Service.Execute(MakeDraft(["to@example.com"])), scanError.Message)
        T.Equal(s.Drv.TotalWaitMs, 175)
        T.Equal(s.Drv.KeyTrace(), "^+f")
        T.Equal(s.Clip.Published.Length, 0)
    }

    stale := OSError(0x80040201)
    s := MakeEdgeSetup()
    s.Drv.ScanError := stale
    T.Throws(() => s.Service.Execute(MakeDraft(["to@example.com"])), stale.Message)
    T.Equal(s.Drv.KeyTrace(), "")
    T.Equal(s.Clip.Published.Length, 0)

    s := MakeEdgeSetup()
    s.Drv.OnWait((d, n) => (n = 2 ? d.ScanError := stale : 0))
    T.Throws(() => s.Service.Execute(MakeDraft(["to@example.com"])), stale.Message)
    T.Equal(s.Drv.KeyTrace(), "^+f")
    T.Equal(s.Clip.History[s.Clip.History.Length].Op, "Restore")
}
T.Case("Edge 웹 Outlook: 초안을 여는 중의 특정 접근성 오류만 다시 조회한다", "F-100", CaseEdgeLimitsUnavailableRecipientScanRetry)

CaseEdgeRefusesConflictingRecipientLabels() {
    s := MakeEdgeSetup()
    s.Drv.ToLinkedLabel := "Cc"
    T.Throws(() => s.Service.Execute(MakeDraft(["to@example.com"], [], "")), Lang("ko").Tr("root.edgeForwardNotReady"))
    T.Equal(s.Drv.KeyTrace(), "^+f")
    T.Equal(s.Clip.Published.Length, 0)
}
T.Case("Edge 웹 Outlook: To와 Cc로 다르게 표시된 컨트롤에는 입력하지 않는다", "F-100", CaseEdgeRefusesConflictingRecipientLabels)

CaseEdgeStopsWhenDraftChangesInSameTab() {
    for step in [2, 3, 4] {
        s := MakeEdgeSetup()
        changeAt := step
        s.Drv.OnWait((d, n) => (n = changeAt ? d.ReplaceDraftTo() : 0))
        T.Throws(() => s.Service.Execute(MakeDraft(["to@example.com"])), Lang("ko").Tr("root.edgeDraftChanged"))
        expected := (step = 2) ? "^+f" : (step = 3) ? "^+f ^v" : "^+f ^v {Enter}"
        T.Equal(s.Drv.KeyTrace(), expected)
        T.Equal(s.Clip.Published.Length, 1)
    }

    s := MakeEdgeSetup()
    s.Drv.OnWait((d, n) => (n = 2 ? d.AddToEditor("competing-draft-to") : 0))
    T.Throws(() => s.Service.Execute(MakeDraft(["to@example.com"])), Lang("ko").Tr("root.edgeDraftChanged"))
    T.Equal(s.Drv.KeyTrace(), "^+f")
}
T.Case("Edge 웹 Outlook: 같은 문서의 다른 초안에도 붙여넣기나 Enter를 계속하지 않는다", "F-100", CaseEdgeStopsWhenDraftChangesInSameTab)

CaseEdgeSkipsCcWhenNotRequestedAndGuardsHiddenCc() {
    s := MakeEdgeSetup()
    s.Drv.CcVisible := false
    T.True(s.Service.Execute(MakeDraft(["to@example.com"])).Ok)
    T.Equal(s.Drv.KeyTrace(), "^+f ^v {Enter} {Tab} {Tab} ^v")

    s := MakeEdgeSetup()
    s.Drv.CcVisible := false
    T.Throws(() => s.Service.Execute(MakeDraft(["to@example.com"], ["cc@example.com"])), Lang("ko").Tr("root.edgeCcMissing"))
    T.Equal(s.Drv.KeyTrace(), "^+f ^v {Enter} {Tab} {Tab}")
    T.Equal(s.Clip.Published.Length, 1)
}
T.Case("Edge 웹 Outlook: 숨은 Cc는 참조를 요청한 경우에만 중단한다", "F-100", CaseEdgeSkipsCcWhenNotRequestedAndGuardsHiddenCc)

CaseEdgeWaitsForTabInsteadOfSkippingCc() {
    s := MakeEdgeSetup()
    s.Drv.DelayNextTab := true
    s.Drv.CcLabel := "Cc, edit"
    s.Drv.BodyLabel := "Message body, editing"
    s.Drv.OnWait((d, n) => (n = 6 ? d.AdvanceTab() : 0))
    T.True(s.Service.Execute(MakeDraft(["to@example.com"], ["cc@example.com"])).Ok)
    T.Equal(s.Drv.KeyTrace(), "^+f ^v {Enter} {Tab} ^v {Enter} {Tab} {Tab} ^v")
    T.Equal(s.Clip.Published[2].Text, "cc@example.com")
}
T.Case("Edge 웹 Outlook: Tab 초점이 늦게 옮겨도 Cc 칸을 건너뛰지 않는다", "F-100", CaseEdgeWaitsForTabInsteadOfSkippingCc)

CaseEdgeStopsIfClipboardChangesBeforePaste() {
    for step in [2, 3, 4, 9] {
        s := MakeEdgeSetup()
        clip := s.Clip
        changeAt := step
        s.Drv.OnWait((d, n) => (n = changeAt ? clip.SetText("user copied text") : 0))
        T.Throws(() => s.Service.Execute(MakeDraft(["to@example.com"])), Lang("ko").Tr("dom.clipChangedDuringDraft"))
        expected := (step = 2) ? "^+f" : (step = 3) ? "^+f ^v" : "^+f ^v {Enter} {Tab} {Tab} {Tab}"
        T.Equal(s.Drv.KeyTrace(), expected)
        history := s.Clip.History
        T.Equal(history[history.Length].Op, "RestoreSkipped")
        T.Equal(s.Clip.GetText(), "user copied text")
    }
}
T.Case("Edge 웹 Outlook: 도중에 다른 내용이 복사되면 붙여넣거나 덮어쓰지 않는다", "F-100", CaseEdgeStopsIfClipboardChangesBeforePaste)

CaseEdgeStopsIfClipboardChangesWhileWaitingToCommit() {
    s := MakeEdgeSetup()
    s.Drv.BeforeCommit := () => s.Clip.SetText("new user clipboard")
    T.Throws(() => s.Service.Execute(MakeDraft(["to@example.com"])), Lang("ko").Tr("dom.clipChangedDuringDraft"))
    T.Equal(s.Drv.KeyTrace(), "^+f ^v")
    T.Equal(s.Clip.GetText(), "new user clipboard")
}
T.Case("Edge 웹 Outlook: Enter 직전에 클립보드가 바뀌면 받는 사람을 확정하지 않는다", "F-100", CaseEdgeStopsIfClipboardChangesWhileWaitingToCommit)

; ------------------------------------------------------------------------------
; 멈춘 자리의 진단 글 (ComposeTrace): 사람이 복사해 붙여 넣는다
; ------------------------------------------------------------------------------
FailureOf(s, draft) {
    try s.Service.Execute(draft)
    catch ComposeError as err
        return err
    throw Error("멈춰야 하는데 끝났습니다")
}

; 1.6.8 까지: 서로 다른 자리가 같은 안내 글로 멈춰서 화면 사진으로는 어디인지 알 수 없었다.
CaseTraceTellsStopsApart() {
    s := MakeEdgeSetup()
    s.Drv.OnWait((d, n) => (n = 3 ? d.ReplaceDraftTo() : 0))
    gone := FailureOf(s, MakeDraft(["to@example.com"]))
    s := MakeEdgeSetup()
    s.Drv.OnWait((d, n) => (n = 2 ? d.AddToEditor("competing-draft-to") : 0))
    other := FailureOf(s, MakeDraft(["to@example.com"]))
    T.Equal(gone.Result.Message, other.Result.Message, "이 시험은 안내 글이 같은 두 자리를 견준다")
    T.True(gone.Cause.Check != other.Cause.Check, "★ 다른 자리인데 진단이 같습니다: " . gone.Cause.Check)
    T.Contains(other.Trace, "edge.otherDraft")

    s := MakeEdgeSetup()
    s.Drv.CcVisible := false
    miss := FailureOf(s, MakeDraft(["to@example.com"], ["cc@example.com"]))
    T.Contains(miss.Trace, "client: Edge web Outlook")
    T.Contains(miss.Trace, "stage: Cc")
    T.Contains(miss.Trace, "edge.tabMissedField | want=Cc path=To>unknownField>Body")

    s := MakeEdgeSetup()
    s.Drv.OpenForward := false
    T.Contains(FailureOf(s, MakeDraft(["to@example.com"])).Trace
        , "edge.toNotReady | tries=20 noFocus=0 scanFailed=0 lastToFields=0 lastUsable=0 existing=0 focus=notEditable")
}
T.Case("★ 안내 글이 같아도 진단은 멈춘 자리를 구분한다", "F-107", CaseTraceTellsStopsApart)

; 이름 없는 자리가 하나라도 있으면 그 자리는 진단으로 찾을 수 없다.
CaseEveryStopIsNamedOnce() {
    src := FileRead(A_ScriptDir . "\..\src\app\ComposeAdapter.ahk", "UTF-8")
    T.False(InStr(src, "throw FocusLostError("), "★ 자리 이름 없이 멈추는 곳이 있습니다 - StopError 를 쓰세요")
    seen := Map(), pos := 1
    while (pos := RegExMatch(src, '"((?:edge|new)\.\w+)"', &m, pos)) {
        T.False(seen.Has(m[1]), "★ 같은 자리 이름을 두 곳에서 씁니다: " . m[1])
        seen[m[1]] := true
        pos += m.Len
    }
    T.True(seen.Count >= 20, "자리 이름을 찾지 못했습니다: " . seen.Count)
}
T.Case("★ 전달이 멈추는 자리마다 이름이 하나씩 있다", "F-107", CaseEveryStopIsNamedOnce)

; ★ 진단 글은 회사 밖으로 붙여 넣는 글이다. 멈추는 단계마다 사람 · 메일의 내용이 없는지 본다.
CaseTraceHoldsNoMailContent() {
    draft := MakeDraft(["secret.to@example.com"], ["secret.cc@example.com"], "<p>SECRET-BODY</p>")
    draft.PlainBody := "SECRET-BODY"
    draft.BodyFileName := "SECRET-FILE.html"
    draft.LevelName := "SECRET-GROUP"
    draft.MenuPath := "SECRET-MENU"
    stages := Map()
    loop 12 {
        changeAt := A_Index
        for edge in [true, false] {
            s := edge ? MakeEdgeSetup() : MakeSetup()
            s.Drv._windows[1001].Title := "SECRET-SUBJECT"
            if edge {
                s.Drv.Url := "https://outlook.office.com/mail/inbox/id/SECRET-ID"
                s.Drv.CcLabel := "Cc"
            }
            ; 창이 바뀐 것만이 아니라 접근성 오류와 옮겨 가지 않는 Tab 으로도 멈춰 본다
            if (edge && Mod(changeAt, 3) = 0)
                s.Drv.ScanError := 0, s.Drv.OnWait((d, n) => (n = changeAt ? d.ScanError := OSError(5, , "secret@example.com") : 0))
            else if (edge && Mod(changeAt, 4) = 0)
                s.Drv.CcVisible := false
            else
                s.Drv.OnWait((d, n) => (n = changeAt ? d.SetActive(9999) : 0))
            try {
                s.Service.Execute(draft)
                continue
            } catch ComposeError as err {
                stages[(edge ? "edge " : "new ") . err.Result.Stage] := true
                T.True(err.Trace != "", "진단 글이 없습니다: " . err.Result.Stage)
                T.False(RegExMatch(err.Trace, "i)secret|@|https?:|outlook\.office"), "★ 진단 글에 메일 내용이 있습니다:`n" . err.Trace)
            }
        }
    }
    for want in ["edge OpenCompose", "edge To", "edge Cc", "edge NavigateBody", "edge Body", "new OpenCompose", "new To", "new Cc", "new NavigateBody", "new Body"]
        T.True(stages.Has(want), "이 단계에서 멈춘 경우를 보지 못했습니다: " . want)
}
T.Case("★ 진단 글에 주소 · 제목 · 본문 · 메일 주소창이 없다", "F-107", CaseTraceHoldsNoMailContent)

CaseTraceFormat() {
    ; 진짜 드라이버의 기록 모양: Wait 의 Arg 가 기다린 시간, Ms 는 그때의 시각이다
    history := [{ Op: "SendKeys", Hwnd: 1, Arg: "^f", Ms: 5000 }
        , { Op: "Wait", Hwnd: 0, Arg: 175, Ms: 5010 }, { Op: "Wait", Hwnd: 0, Arg: 175, Ms: 5190 }
        , { Op: "SendText", Hwnd: 1, Arg: "secret@example.com", Ms: 5400 }
        , { Op: "Blocked:SendText", Hwnd: 1, Arg: "secret@example.com", Ms: 5500 }
        , { Op: "Blocked:SendKeys", Hwnd: 1, Arg: "{Tab}", Ms: 5600 }]
    cause := OSError(5)
    text := ComposeTrace("New Outlook", { Stage: "To" }, cause, "Outlook Host", history)
    T.Equal(text, "client: New Outlook`nstage: To`nerror: OSError | 5 | " . cause.What
        . "`nactive window: Outlook Host`nsteps (ms from start):"
        . "`n  0  SendKeys ^f`n  10  Wait 175 x2`n  400  SendText`n  500  Blocked:SendText`n  600  Blocked:SendKeys {Tab}")
    ; 오류의 글은 넣지 않는다 (파일 경로나 주소가 섞일 수 있다)
    T.False(InStr(ComposeTrace("x", { Stage: "To" }, Error("C:\Users\someone"), "", []), "someone"))
}
T.Case("진단 글: 순서 · 시간 · 반복 묶음, 친 글자와 오류 글은 빠진다", "F-107", CaseTraceFormat)

; 진짜 드라이버의 기록을 그대로 넣는다 (키와 시간만 가짜다). 가짜 드라이버만 쓰면 기록 모양이 달라져도 모른다.
class QuietDriver extends WindowDriver {
    Clock := 0
    Front := true
    IsActive(hwnd) => this.Front
    _Send(str) => 0
    _Sleep(ms) => this.Clock += ms
    _Now() => this.Clock
    _KeyPressed(keyName) => false
}

CaseTraceReadsRealDriver() {
    drv := QuietDriver()
    drv.SendKeys(1, "^f"), drv.Wait(50, 1), drv.Wait(50, 1), drv.Wait(75, 1), drv.SendText(1, "secret text")
    drv.Front := false
    caught := ""
    try drv.EdgeEditors(1, 0)
    catch as err
        caught := err
    T.True(caught is FocusLostError && caught.Message != "", "★ 창이 바뀌어 멈췄는데 이유가 비었습니다")
    text := RegExReplace(ComposeTrace("x", { Stage: "To" }, caught, "HwndWrapper[SomeApp.exe;;1]", drv.History), "m)^  \d+  ", "  ")
    T.Equal(text, "client: x`nstage: To`nerror: FocusLostError | dom.wdFocusLostSend`nactive window: HwndWrapper"
        . "`nsteps (ms from start):`n  SendKeys ^f`n  Wait 50 x2`n  Wait 75`n  SendText`n  Blocked:EdgeEditors")
}
T.Case("★ 진단 글은 진짜 드라이버의 기록을 읽고, 창이 바뀐 이유가 비지 않는다", "F-107", CaseTraceReadsRealDriver)

CaseTraceCoversOneForward() {
    s := MakeSetup()
    s.Service.Execute(MakeDraft(["a@corp.example"], ["c@corp.example"]))
    s.Drv.OnWait((d, n) => d.SetActive(0))
    err := FailureOf(s, MakeDraft(["a@corp.example"]))
    T.Contains(err.Trace, "new.noWindow")
    T.Equal(StrSplit(err.Trace, "SendKeys").Length, 2, "★ 앞서 끝난 전달의 기록이 섞였습니다:`n" . err.Trace)
}
T.Case("진단 글에는 이번 전달의 기록만 담는다", "F-107", CaseTraceCoversOneForward)

ExitApp T.Summary()
