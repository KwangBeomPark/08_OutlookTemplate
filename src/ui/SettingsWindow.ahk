#Requires AutoHotkey v2.0

; ==============================================================================
; src/ui/SettingsWindow.ahk  (L3 UI)
; 설정 화면: 메뉴 표 · 누름 횟수 · 그룹의 주소를 고치고(1.6), 통합문서를 열고 읽어 들이고,
; 스냅샷에서 되돌린다. 본문 HTML 과 이 PC 설정도 여기서 고친다 (SPEC.md §6)
;
; ★ 표의 원본은 *_current.tsv 네 장이다. 메뉴와 그룹의 편집은 **편집 사본**(MenuDraft)에만 쌓이고 [적용] 을 눌러야
;   네 표가 한 번에 기록된다 (docs/design/menu-editor.md §1).
; ★ 적용하지 않은 편집이 있으면 사본이 사라지는 **모든** 길(닫기 · 다시 읽기 · 종료 · 다시 시작 · 읽어오기 ·
;   되돌리기)에서 먼저 묻는다 - ConfirmDiscard 하나를 지난다.
;
; 이 창이 하는 일은 **보여주고 누르는 것뿐**이다. 판단은 다른 곳에 있다.
;   - 들여놓을 수 있는가          app/CandidateCheck.ahk (읽어오기·되돌리기가 함께 쓴다)
;   - 네 표를 함께 갈아 끼우기     app/SettingsPublisher.ahk (끊기면 다음 시작에 마저 한다)
;   - 통합문서 읽기·만들기         app/WorkbookService.ahk -> infra/ExcelBridge.ahk
;   - 되돌리기 계획                app/SnapshotRestore.ahk
;   - 설정을 바꾸는 일의 순서      app/SettingsChanges.ahk (발행 · 되돌리기 · 읽어오기 · 본문 쓰기)
;   - 덮어쓰기 직전 자동 백업      app/SettingsSnapshots.ahk
;   이 창은 묻고(승인) · 결과를 말하고 · 화면을 새로 고치고 · OnApplied 를 부르는 것만 한다.
;
; - #Include 도 전역 변수도 없다. 조립 루트가 포함한다
; - Build*Table 은 static 순수 함수다. 창을 띄우지 않고 내용만 검증할 수 있다
; - 디스크 쓰기는 이 창에 없다:
;     표 네 장   SettingsChanges.ApplyMenuEdit · ApplyImport · Restore -> SettingsPublisher.Publish
;     본문 HTML  SettingsChanges.WriteBody ([HTML 직접 수정] · 서식 가져오기가 함께 지난다)
;   이 PC 설정(settings.ini)은 SettingsStore 가 따로 쓴다
; - 바깥 프로그램 실행은 주입받은 ShellRunner 로만 한다 (경로 이탈을 거기서 막는다)
; - 매개변수 이름은 타입 이름과 겹치지 않게 짓는다 (ses / cat / mrow / lvl). ARCH §5-2
; ==============================================================================

class SettingsWindow {
    ; --- 화면 글자 ---
    ; 글자는 StringsSettings 표에 있다 (ko · en · pl). 창은 Lang 을 deps 로 받아 쓴다.
    ; static 순수 함수는 useLang 을 받고, 안 주면 한국어다 (옛 호출자 · 시험이 그렇다).
    static _koLang := ""

    static PickLang(useLang := 0) {
        if IsObject(useLang)
            return useLang
        if !IsObject(SettingsWindow._koLang)
            SettingsWindow._koLang := Lang("ko")
        return SettingsWindow._koLang
    }

    ; 한국어 기본 글자 (시험이 읽는다). 화면은 this._lang 으로 쓴다.
    static OffMark => SettingsWindow.PickLang().Tr("settings.markOff")
    static OnMark => SettingsWindow.PickLang().Tr("settings.markOn")

    ; 탭 번호. 트레이가 특정 탭을 바로 열 때 쓴다 (Show 의 tabIndex).
    static TabMenus := 1
    static TabGroups := 2
    static TabBodies := 3
    static TabSettings := 4


    ; 전달 열기 키. settings.ini 에는 `^f` 로 적히지만 화면에는 사람이 읽는 이름으로 띄운다.
    ; 허용 목록 자체는 SettingsStore.AllowedKeys 가 정본이다 (여기서 늘리지 않는다).
    static KeyLabels := Map("^f", "Ctrl + F", "^+f", "Ctrl + Shift + F")

    static KeyLabel(key) {
        k := StrLower(Trim(key))
        return SettingsWindow.KeyLabels.Has(k) ? SettingsWindow.KeyLabels[k] : k
    }

    static KeyFromLabel(label) {
        for k, text in SettingsWindow.KeyLabels {
            if (text == label)
                return k
        }
        return Trim(label)
    }

    ; 화면에 띄울 전달 키 목록. 허용 목록에서 만들어 둘이 어긋날 수 없게 한다.
    static KeyChoices() {
        out := []
        for k in SettingsStore.AllowedKeys
            out.Push(SettingsWindow.KeyLabel(k))
        return out
    }

    ; ==========================================================================
    ; 순수 함수 (GUI 없음, 디스크 없음, 입력을 바꾸지 않음)
    ; ==========================================================================

    ; 줄 번호를 0 으로 채운 글자로: 1 -> "01", 전체가 120 줄이면 1 -> "001".
    ; ★ 목록 머리글을 누르면 글자로 정렬된다. "1, 10, 2" 가 되지 않게 자릿수를 맞춘다.
    static PadNo(n, total := 0) {
        width := Max(2, StrLen(String(Max(Integer(n), Integer(total)))))
        return Format("{:0" . width . "}", Integer(n))
    }

    ; 본문 목록의 '파일' 칸. 있으면 크기, 없거나 비었으면 경고.
    ;   blank : 파일은 있고 크기도 있지만 **보이는 글자가 없다** (HtmlTidy.ToText 가 빈 글).
    ;           [엑셀에서 읽어오기] 가 만든 빈 본문 파일이 그렇다 - 크기는 0 이 아니다.
    static FileStateText(exists, size := 0, blank := false, useLang := 0) {
        tr := SettingsWindow.PickLang(useLang)
        if !exists
            return Chr(0x26A0) . " " . tr.Tr("settings.fileMissing")
        if (size <= 0 || blank)
            return Chr(0x26A0) . " " . tr.Tr("settings.fileEmpty")
        if (size < 1024)
            return Chr(0x2714) . " " . size . "B"
        kb := Format("{:.1f}", size / 1024)
        if (SubStr(kb, -2) = ".0")
            kb := SubStr(kb, 1, -2)
        return Chr(0x2714) . " " . kb . "KB"
    }

    ; 오른쪽 미리보기 칸에 넣을 글. 첫 줄에 파일 정보, 그 아래 글자만.
    ; ★ 서식까지 보려면 [미리 보기 (브라우저)] 를 쓴다. 여기는 무슨 글인지 아는 용도다.
    static BodyPreviewText(fileName, exists, size := 0, modified := "", html := "", useLang := 0) {
        tr := SettingsWindow.PickLang(useLang)
        head := String(fileName)
        if !exists
            return head . "`r`n`r`n" . tr.Tr("settings.previewNoFile", tr.Tr("settings.btnImportClip"))
        head .= "  ·  " . SettingsWindow.FileStateText(true, size, false, tr)
        if (modified != "")
            head .= "  ·  " . SettingsWindow.StampText(modified, tr)
        txt := Trim(HtmlTidy.ToText(html), " `t`r`n")
        if (txt = "")
            txt := tr.Tr("settings.previewNoText")
        return head . "`r`n" . StrReplace(Format("{:-36}", ""), " ", Chr(0x2500))
            . "`r`n" . StrReplace(StrReplace(txt, "`r`n", "`n"), "`n", "`r`n")
    }

    static BuildBodyTable(ses) {
        out := []
        if (!IsObject(ses))
            return out
        for idx, bod in ses.Bodies {
            out.Push({ Index: idx, BodyId: bod.BodyId, Name: bod.Name,
                FileName: bod.FileName, UsedCount: ses.BodyUsage(bod.BodyId).Length,
                Enabled: bod.IsEnabled })
        }
        return out
    }

    static LevelLabel(lvl, useLang := 0) {
        if (!IsObject(lvl))
            return ""
        tr := SettingsWindow.PickLang(useLang)
        txt := tr.Tr("settings.levelLabel", String(lvl.Seq), lvl.Name)
        if (!lvl.IsEnabled)
            txt .= "  (" . tr.Tr("settings.markOff") . ")"
        return txt
    }

    ; "20261108143000" -> "2026-11-08 14:30",  백업 폴더 이름 "20261108-143025(-2)" -> "2026-11-08 14:30:25 (2)"
    ;   (같은 초에 두 벌이면 뒤에 번호가 붙는다 - 목록에서 둘을 가를 수 있게 초와 번호까지 보인다)
    static StampText(stamp, useLang := 0) {
        s := Trim(String(stamp))
        if RegExMatch(s, "^(\d{4})(\d{2})(\d{2})-(\d{2})(\d{2})(\d{2})(?:-(\d{1,3}))?$", &m)
            return m[1] . "-" . m[2] . "-" . m[3] . " " . m[4] . ":" . m[5] . ":" . m[6]
                . (m[7] != "" ? " (" . m[7] . ")" : "")
        if (StrLen(s) < 12)
            return (s = "") ? SettingsWindow.PickLang(useLang).Tr("settings.stampUnknown") : s
        return SubStr(s, 1, 4) . "-" . SubStr(s, 5, 2) . "-" . SubStr(s, 7, 2)
            . " " . SubStr(s, 9, 2) . ":" . SubStr(s, 11, 2)
    }


    ;   emptyBodies : 보이는 글자가 없는 본문의 수. 오류가 아니라 **경고**다 - 전달은 동작하되
    ;                 붙여넣을 글이 없다.
    static StatusLine(res, emptyBodies := 0, useLang := 0, applyState := "") {
        if (!IsObject(res))
            return ""
        tr := SettingsWindow.PickLang(useLang)
        ; 통합문서의 마지막 저장이 적용됐는가 - changed · pending 일 때만 윗줄을 더한다 (applied · unknown 은 말이 없다)
        if (applyState = "changed")
            return tr.Tr("settings.statusWbChanged", tr.Tr("settings.btnImportExcel")) . "`n" . SettingsWindow.StatusLine(res, emptyBodies, useLang)
        if (applyState = "restored")
            return tr.Tr("settings.statusWbRestored") . "`n" . SettingsWindow.StatusLine(res, emptyBodies, useLang)
        if (applyState = "edited")
            return tr.Tr("settings.statusWbEdited") . "`n" . SettingsWindow.StatusLine(res, emptyBodies, useLang)
        if (applyState = "pending")
            return tr.Tr("settings.statusWbPending") . "`n" . SettingsWindow.StatusLine(res, emptyBodies, useLang)
        btnCheck := tr.Tr("settings.btnValidate")
        ; ★ 여기는 **지금 돌고 있는 설정**의 상태를 말한다. 적용하지 않은 메뉴 편집의 상태(틀린 칸 · 변경 건수)는
        ;   메뉴 표 아래 줄이 따로 말한다.
        empty := (emptyBodies > 0) ? tr.Tr("settings.statusEmpty", emptyBodies) : ""
        more := (empty != "") ? " · " . empty : ""
        if (res.Errors.Length = 0 && res.Warnings.Length = 0)
            return (empty != "") ? empty : tr.Tr("settings.statusOk")
        if (res.Errors.Length > 0)
            return tr.Tr("settings.statusErrors", res.Errors.Length, res.Warnings.Length, btnCheck, more)
        ; ★ 주소가 필요한 그룹이 있으면 그 메뉴는 전달되지 않는다 - "동작은 합니다" 라고 말하면 안 된다.
        if (res.HasProp("PendingGroups") && res.PendingGroups > 0)
            return tr.Tr("settings.statusPending", res.Warnings.Length, res.PendingGroups, btnCheck, more)
        return tr.Tr("settings.statusWarnings", res.Warnings.Length, btnCheck, more)
    }


    ; ==========================================================================
    ; 인스턴스 상태
    ; ==========================================================================
    _lang := ""          ; Lang (화면 글자). deps.Lang, 없으면 한국어
    _repo := ""
    _ses := ""
    _dataDir := ""
    _clip := ""
    _shell := ""
    _onApplied := ""
    _settings := ""      ; SettingsStore (이 PC 설정 탭)
    _saveBtn := ""       ; [설정 저장] 글자 (누르기를 받는다) - 일반 탭
    _saveBg := ""        ; [설정 저장] 색을 칠하는 Progress
    _settingsBaseline := ""   ; 마지막으로 읽거나 저장한 이 PC 설정 (화면 모양 그대로)

    ; 창 제목에 붙일 버전. L3 는 전역을 읽지 않으므로 조립 루트가 넣어 준다.
    ; 비어 있으면 제목에 아무것도 붙지 않는다 (테스트와 옛 호출자가 그렇다).
    _version := ""

    ; 알림 창 대신 글을 받아 가는 자리. 테스트만 채운다 (MGR-19).
    ; 이것이 없으면 "바뀐 것이 없습니다" 같은 길은 MsgBox 때문에 영영 테스트할 수
    ; 없다 — 그렇게 아무도 안 걸어본 길에서 결함이 두 번 연속으로 나갔다.
    _notify := ""

    ; 예/아니요 질문에 대신 답하는 자리. 테스트만 채운다 (MGR-22).
    ; (text, title) -> true(예) / false(아니요)
    _confirm := ""
    _onClosed := ""           ; 사람이 창을 닫은 뒤 부른다 (루트가 준다 - 전달 기능 없이 이 창만 켜져 있을 때 앱을 끝낸다)
    _running := ""            ; 전달 기능이 지금 쓰는 설정을 묻는 함수 (루트가 준다 - SettingsChanges 로 넘긴다)
    _reloadWanted := false    ; 일하는 동안 트레이에서 다시 읽었다 (일이 끝나면 표를 새로 그린다)
    ActivationRequired := false
    IsApplying := false       ; 승인을 다시 견주고 기록하는 중 (그동안 트레이의 [다시 읽기] 를 받지 않는다)
    _inWork := false          ; 엑셀 읽기 · 되돌리기 같은 긴 일을 하는 중 (그동안 창을 닫지 않는다)
    _closeWanted := false     ; 긴 일을 하는 중에 사람이 닫으려 했다 -> 끝나면 닫는다
    _onRestart := ""          ; 화면 언어를 바꿔 저장한 뒤 [지금 다시 시작] 을 고르면 부른다 (루트가 준다)
    _langDD := ""             ; [일반] 탭 화면 언어 고르기. _setCtrls 밖에 둔다 - [기본값으로] 가 건드리지 않게
    _choose := ""
    _publisher := ""          ; 시험이 끼워 넣는 발행기 (안 주면 진짜 SettingsPublisher)
    _pick := ""               ; 시험이 목록 고르기 창 대신 답을 주는 함수 ((title, prompt, items, preselect) -> 번호)
    _workbook := ""           ; 시험이 끼워 넣는 통합문서 서비스 (안 주면 진짜 WorkbookService)

    _gui := ""
    _onActivate := ""    ; WM_ACTIVATE 수신자 (Destroy 에서 뗀다)
    _tSoon := ""         ; 활성이 된 직후의 새로 고침 타이머
    _tLater := ""        ; 2 초 뒤의 새로 고침 타이머 (Destroy 에서 끈다)
    _laterArmed := false
    _tab := ""
    _ddLevel := ""
    _table := ""             ; MenuTable (메뉴 표)
    _draft := ""             ; MenuDraft - 적용하지 않은 편집이 쌓이는 사본. _ses 와 함께 새로 만든다 (_StartDraft)
    _draftOp := ""           ; 사본을 만들 때의 마지막 적용 번호
    _editRev := 0            ; 사본이 바뀔 때마다 는다. _letGo: 버려도 된다고 답을 받은 때의 값 (LetGoStands)
    _letGo := -1
    _savedRev := -1          ; 파일에는 적었지만 새로 읽지 못한 사본의 _editRev. 버려도 잃는 것이 없다 (HasUnappliedEdits)
    _draftBlock := ""        ; 사본을 만들었지만 고칠 수 없는 까닭 ("" = 고칠 수 있다)
    _problems := []          ; 사본의 틀린 칸들 (MenuDraft.Problems)
    _orderLine := ""         ; 1단 이름을 차례로 이은 한 줄
    _menuNote := ""          ; 표 아래: 적용 안 한 변경의 수
    _menuError := ""         ; 그 아래: 틀린 칸 · 거절한 까닭. 있을 때만 도움말(_menuHint) 자리에 보인다
    _menuHint := ""
    _levelBtns := {}         ; 누름 횟수 · 1단 이름 단추들
    _btnApply := "", _btnDiscard := ""
    _dirty := false          ; 적용할 것이 있다 (마지막으로 셌을 때)
    _tabMarks := Map()       ; 제목에 * 를 붙인 탭 번호
    _groupNote := ""         ; [수신자 그룹] 탭 맨 위의 줄 (주소가 필요한 그룹 수)
    _members := ""           ; GroupTable (고른 그룹의 주소 표)
    _groupProblems := []     ; 주소 표의 틀린 칸들 (GroupDraft.Problems)
    _groupLook := ""         ; 그룹 이름 -> { Wrong, Changed } (목록 줄의 색)
    _fillingGroups := false  ; 그룹 목록을 채우는 중 - 그동안의 고르기 알림은 사람이 고른 것이 아니다
    _menusStale := false     ; 그룹이 바뀌어 메뉴 표의 빨간 칸이 달라졌을 수 있다 (메뉴 탭을 열 때 다시 그린다)
    _grpBtns := {}, _grpCounts := "", _grpError := "", _grpHint := ""
    _prompt := ""            ; 시험이 글자 묻는 창 대신 답을 주는 함수 ((title, fields) -> 글자들 또는 "")
    _askRename := ""         ; 시험이 1단 이름 창 대신 답을 주는 함수 ((draft, seq, current) -> { Old, New, All } 또는 "")
    _lvGroup := ""
    _lvBody := ""
    _status := ""

    _bodyIdx := []           ; 본문 목록의 줄마다 { Index: EditSession 의 자리 (적용 전 새 본문이면 0), Body }
    _groupIds := []
    _bodyPreview := ""
    _seqList := []
    _setCtrls := Map()       ; 설정 키 -> 컨트롤

    ; ★ 편집 사본은 "무엇 위에서 고쳤는가" 를 지문(BaseStamp)과 적용 번호(_draftOp)로 든다. 전에 화면의 사본과 디스크를
    ;   어림으로 견주다가, 평소 저장마다 "지금 저장하면 사라집니다" 가 뜨고 기본 단추가 다시 읽기여서 엔터 한 번에
    ;   고친 것이 버려졌다 (1.3.0 이전). 견주는 곳은 SettingsChanges.PlanMenuEdit 하나다.

    ; 창 제목. 버전을 알면 괄호로 붙인다 - 어느 판을 보고 있는지 창만 보고 알 수 있다.
    static WindowTitle(version := "", useLang := 0) {
        v := Trim(String(version))
        base := SettingsWindow.PickLang(useLang).Tr("settings.windowTitle")
        return (v = "") ? base : (base . " (v" . v . ")")
    }

    ; deps: { Repo, DataDir, Clip, Shell, OnApplied, Settings, Notify, Version, Lang, Confirm, Choose, Pick, Publisher, Workbook }
    ;   Prompt · AskRename: 시험이 글자 묻는 창 · 1단 이름 창 대신 답을 주는 함수.
    ;   Confirm · Choose · Pick: 시험이 질문 창 대신 답을 주는 함수 (예/아니요 · 단추 번호 · 목록 번호).
    ;   Publisher · Workbook: 시험이 끼워 넣는 발행기 · 통합문서 서비스 (조립 루트는 주지 않는다).
    ;   Lang: 화면 글자를 고르는 Lang 객체. 조립 루트가 만들어 넘긴다 (없으면 한국어).
    __New(deps) {
        this._lang := (deps.HasProp("Lang") && IsObject(deps.Lang)) ? deps.Lang : SettingsWindow.PickLang()
        this._notify := deps.HasProp("Notify") ? deps.Notify : ""
        this._confirm := deps.HasProp("Confirm") ? deps.Confirm : ""
        this._choose := deps.HasProp("Choose") ? deps.Choose : ""
        this._publisher := deps.HasProp("Publisher") ? deps.Publisher : ""
        this._workbook := deps.HasProp("Workbook") ? deps.Workbook : ""
        this._pick := deps.HasProp("Pick") ? deps.Pick : ""
        this._prompt := deps.HasProp("Prompt") ? deps.Prompt : ""
        this._askRename := deps.HasProp("AskRename") ? deps.AskRename : ""
        this._repo := deps.HasProp("Repo") ? deps.Repo : ""
        this._dataDir := deps.HasProp("DataDir") ? deps.DataDir : ""
        this._clip := deps.HasProp("Clip") ? deps.Clip : ""
        this._shell := deps.HasProp("Shell") ? deps.Shell : ""
        this._onApplied := deps.HasProp("OnApplied") ? deps.OnApplied : ""
        this._onRestart := deps.HasProp("OnRestart") ? deps.OnRestart : ""
        this._onClosed := deps.HasProp("OnClosed") ? deps.OnClosed : ""
        this._running := deps.HasProp("Running") ? deps.Running : ""
        this._settings := deps.HasProp("Settings") ? deps.Settings : ""
        this._version := deps.HasProp("Version") ? Trim(String(deps.Version)) : ""
        this._setCtrls := Map()
        this._setCtrls.CaseSense := "Off"
    }

    ; ==========================================================================
    ; 창 띄우기
    ; ==========================================================================
    ; display := false 는 테스트용이다. 컨트롤을 전부 만들고 자료까지 채우되
    ; 창을 띄우지 않는다. 설정 화면은 사람이 눌러야 하므로, 화면 없이 검증할 수
    ; 있는 최대치가 이것이다 — 레이아웃 오타와 자료 채우기 오류는 전부 잡힌다.
    ;
    ; tabIndex 가 1 이상이면 그 탭을 펼친 채로 연다. 트레이가 "클립보드 서식을
    ; 본문에 저장" 처럼 특정 탭의 기능을 가리킬 때 쓴다 — 기능을 트레이에 복제하는
    ; 대신 그 기능이 사는 자리를 열어 준다. 구현이 하나면 어긋날 자리도 없다.
    Show(display := true, tabIndex := 0) {
        if (this._gui != "") {
            try {
                if display {
                    this._gui.Show()
                    WinActivate("ahk_id " . this._gui.Hwnd)
                }
                try this.RefreshStatus()
                if !this._inWork                     ; 일하는 중이면 창만 앞으로 가져온다
                    this._GoToTab(tabIndex)
                return
            }
        }

        try {
            this._ses := this._repo.OpenDraft()
        } catch as err {
            MsgBox(this._lang.Tr("settings.openReadFailed", this._lang.ErrText(err)),
                "Outlook Template", "Icon!")
            return
        }

        try {
            this._StartDraft()
            this._Build()
            this.RefreshAll()
            this._GoToTab(tabIndex)
            ; 엑셀에서 저장하고 돌아오면 (이 창이 다시 활성이 되면) 통합문서 적용 상태를 다시 본다.
            this._onActivate := ObjBindMethod(this, "_OnActivateMsg")
            this._tSoon := ObjBindMethod(this, "_RefreshStatusSoon")
            this._tLater := ObjBindMethod(this, "_RefreshStatusLater")
            OnMessage(0x0006, this._onActivate)    ; WM_ACTIVATE
            if display
                this._gui.Show()
        } catch as err {
            this.Destroy()           ; 반쯤 만든 창이 남으면 열린 창으로 보여 업데이트와 다시 열기를 막는다
            throw err
        }
    }

    ; WM_ACTIVATE: 이 창이 활성이 될 때만. 해시는 바로 하지 않고 메시지 처리를 벗어난 뒤에 한다.
    _OnActivateMsg(wParam, lParam, msg, hwnd) {
        own := 0
        try own := this._gui.Hwnd              ; 앱이 끝나는 중이면 창이 먼저 없어져 있다 (물으면 오류 창이 뜬다)
        if (own = 0 || hwnd != own || (wParam & 0xFFFF) = 0)
            return
        ; 한 번은 바로, 한 번은 2 초 뒤에: 엑셀이 저장하는 중(임시 파일 -> 이름 바꾸기)에 첫 확인이 걸릴 수 있다.
        SetTimer(this._tSoon, -10)
        SetTimer(this._tLater, -2000)
        this._laterArmed := true
    }

    ; 첫 세팅(§2.8): 새로 설치한 설정이면 메뉴 탭에서 예시 줄의 주소 칸을 고치는 상태로 연다.
    ;   그 칸을 열었으면 true. 첫 세팅이 아니면 창을 열지 않는다.
    NeedsFirstSetup => FirstSetup.Needed(this._repo.Parts())
    ShowFirstSetup(display := true) {
        if !this.NeedsFirstSetup
            return false
        this.Show(display, SettingsWindow.TabMenus)
        if (!IsObject(this._table) || !IsObject(this._draft) || this._inWork)
            return false
        id := this._draft.SeedRowId()
        for i, seq in this._seqList {
            row := id ? this._draft.IndexOf(seq, id) : 0
            if !row
                continue
            this._CommitEdits()
            if (this._ddLevel.Value != i) {
                this._ddLevel.Value := i
                this.RefreshMenus()
            }
            return this._table.BeginEdit(row, MenuTableView.ColumnIndex("to_emails"))
        }
        return false
    }

    _RefreshStatusSoon() {
        if (this._gui != "")
            try this.RefreshStatus()
    }

    _RefreshStatusLater() {
        this._laterArmed := false
        if (this._gui != "")
            try this.RefreshStatus()
    }

    ; 0 이하면 지금 탭을 그대로 둔다.
    _GoToTab(tabIndex) {
        if (tabIndex < 1 || this._tab = "")
            return
        try this._tab.Value := tabIndex
        this._OnTabShown()
    }

    ; 탭이 바뀌었다: 고치던 칸을 확정하고, 다른 탭의 편집에 따라 달라지는 것(쓰임 · 주소 필요 · 빨간 칸)을 다시 그린다
    _OnTabShown() {
        if (!IsObject(this._table) || !IsObject(this._draft))
            return
        this._CommitEdits()
        switch this._tab.Value {
            case SettingsWindow.TabMenus:
                if this._menusStale
                    this._table.Refresh()
                this._menusStale := false
            case SettingsWindow.TabGroups: this._SyncGroups()
            case SettingsWindow.TabBodies: this.RefreshBodies()
        }
    }

    ; 두 표(메뉴 · 주소) 가운데 고치는 중인 칸을 확정한다
    _CommitEdits() {
        for tbl in [this._table, this._members] {
            if IsObject(tbl)
                tbl.CommitEdit()
        }
    }
    _IsEditing => (IsObject(this._table) && this._table.IsEditing) || (IsObject(this._members) && this._members.IsEditing)

    ; 묻지 않고 닫는다 (테스트와 비상 종료용). 저장하지 않은 변경은 버린다.
    Destroy() {
        for tbl in [this._table, this._members] {
            if IsObject(tbl)
                tbl.Destroy()
        }
        this._table := ""
        this._members := ""
        this._draft := ""
        this._problems := []
        this._groupProblems := []
        this._dirty := false
        this._tabMarks := Map()
        if IsObject(this._onActivate) {
            try OnMessage(0x0006, this._onActivate, 0)
            this._onActivate := ""
        }
        for t in [this._tSoon, this._tLater] {
            if IsObject(t)
                try SetTimer(t, 0)
        }
        this._tSoon := ""
        this._tLater := ""
        this._laterArmed := false
        try this._gui.Destroy()
        this._gui := ""
        this._ses := ""
        this._saveBtn := ""
        this._saveBg := ""
        this._settingsBaseline := ""
    }

    ; 테스트가 들여다볼 수 있는 현재 상태. 화면을 띄우지 않고 확인하기 위한 것이다.
    Session => this._ses
    MenuRowCount => IsObject(this._table) ? this._table.RowCount : 0
    Draft => this._draft
    Table => this._table
    MenuNoteText => (this._menuNote = "") ? "" : Trim(this._menuNote.Value . "`n" . this._menuError.Value, "`n")
    GroupRowCount => this._groupIds.Length
    MemberRowCount => IsObject(this._members) ? this._members.RowCount : 0
    Members => this._members
    BodyRowCount => this._bodyIdx.Length
    StatusText => (this._status = "") ? "" : this._status.Value
    ; 창이 떠 있는가. 닫으면 Destroy 하므로 _gui 가 비어 있으면 닫힌 것이다.
    ; 업데이트 설치가 이것을 본다 - 고치던 본문 · 설정을 말없이 버리지 않으려고.
    IsOpen => (this._gui != "")

    ; 탭 안의 왼쪽 · 오른쪽 끝. 메뉴 표 10칸이 들어가는 너비다 (1366 화면 · 1920 화면의 150% 배율에 들어간다).
    static Left := 22
    static Right => SettingsWindow.Left + MenuTable.TotalWidth()
    static Wide => MenuTable.TotalWidth()

    _Build() {
        g := Gui("-MaximizeBox", SettingsWindow.WindowTitle(this._version, this._lang))
        g.SetFont("s9", "Segoe UI")
        g.MarginX := 0
        g.MarginY := 0
        this._gui := g
        g.OnEvent("Close", (*) => this._OnClose())
        g.OnEvent("Escape", (*) => this._OnEscape())

        ; ★ 4번째 [일반] 탭은 **언제나** 만든다. 자동 백업(되돌리기)이 거기 산다 -
        ;   settings.ini 를 못 읽은 PC 에서 되돌리는 길까지 없어지면 안 된다.
        ;   전달 동작 칸만 settings.ini 를 읽었을 때 나온다.
        tabs := [this._lang.Tr("settings.tabMenus"), this._lang.Tr("settings.tabGroups")
            , this._lang.Tr("settings.tabBodies"), this._lang.Tr("settings.tabGeneral")]
        this._tab := g.Add("Tab3", "x10 y10 w" . (SettingsWindow.Right + 12 - 10) . " h640", tabs)
        this._tab.OnEvent("Change", (*) => this._OnTabShown())

        this._BuildTabMenus(g)
        this._BuildTabGroups(g)
        this._BuildTabBodies(g)
        this._BuildTabGeneral(g)

        this._tab.UseTab()
        ; 상태 글은 en · pl 에서 두 줄이 될 수 있다 - 세로 가운데 맞춤(+0x200)을 쓰지 않는다.
        ; 탭은 y650 에서 끝난다. 윗줄(통합문서 적용 상태) + 오류 · 경고 + 빈 본문이 붙으면 en · pl 에서 네 줄까지 간다
        ; (tests/test_settings_window 가 가장 긴 조합을 재어 본다).
        this._status := g.Add("Text", "x22 y654 w" . (SettingsWindow.Right - 380 - 22) . " h64", "")

        ; ★ 1.4.1: 아래 줄은 매일 쓰는 셋뿐이다 - [엑셀에서 편집하기] [엑셀에서 읽어오기]
        ;   [검증]. 사장님이 "버튼이 너무 많아 헷갈린다" 고 하셨다. 되돌리기와 백업 폴더는
        ;   사고가 났을 때만 쓰는 것이라 [일반] 탭의 '자동 백업' 으로 옮겼고, [닫기] 는
        ;   창의 X · Esc 와 같은 일이라 뺐다.
        this._Btn(g, "x" . (SettingsWindow.Right - 362) . " y660 w132 h28", this._lang.Tr("settings.btnEditExcel"), (*) => this._EditInExcel())
        this._Btn(g, "x" . (SettingsWindow.Right - 226) . " y660 w132 h28", this._lang.Tr("settings.btnImportExcel"), (*) => this._ImportFromExcel())
        ; ★ [검증] 도 일하는 동안에는 시작하지 않는다. 읽어오기 · 적용이 엑셀을 기다리는 사이 눌리면 검증 창이 닫힐 때까지
        ;   하던 일이 멈추고, 바뀌는 중인 표를 검증한다 (22라운드, 네온).
        this._Btn(g, "x" . (SettingsWindow.Right - 90) . " y660 w90 h28", this._lang.Tr("settings.btnValidate"), (*) => this._Exclusive(() => this._ShowValidation()))
    }

    _Btn(g, opts, text, handler) {
        b := g.Add("Button", opts, text)
        b.OnEvent("Click", handler)
        return b
    }

    ; --------------------------------------------------------------------------
    ; 탭 1: 메뉴 구성
    ; --------------------------------------------------------------------------
    _BuildTabMenus(g) {
        this._tab.UseTab(1)

        x := SettingsWindow.Left
        ; 라벨 · 단추 폭은 가장 긴 글(pl)에 맞췄다.
        g.Add("Text", "x" . x . " y46 w115 h24 +0x200", this._lang.Tr("settings.levelPicker"))
        this._ddLevel := g.Add("DropDownList", "x" . (x + 118) . " y46 w230", [])
        this._ddLevel.OnEvent("Change", (*) => this._OnLevelPicked())
        this._levelBtns := {
            Rename: this._Btn(g, "x" . (x + 356) . " y45 w110 h26", this._lang.Tr("settings.btnLevelRename"), (*) => this._RenameLevel()),
            Add: this._Btn(g, "x" . (x + 470) . " y45 w120 h26", this._lang.Tr("settings.btnLevelAdd"), (*) => this._AddLevel()),
            Delete: this._Btn(g, "x" . (x + 594) . " y45 w120 h26", this._lang.Tr("settings.btnLevelDelete"), (*) => this._DeleteLevel()),
            Level1: this._Btn(g, "x" . (SettingsWindow.Right - 200) . " y45 w200 h26", this._lang.Tr("settings.btnLevel1Rename"), (*) => this._RenameLevel1()) }
        ; 한 줄: 길면 … 로 줄이고(0x4000) & 를 글자 그대로 보인다(0x80)
        g.SetFont("s9 c505050")
        this._orderLine := g.Add("Text", "x" . x . " y77 w" . SettingsWindow.Wide . " h18 +0x4080", "")
        g.SetFont("s9 c000000")

        this._table := MenuTable(g, x, 98, 448, this._lang, {
            Changed: () => this._OnMenuEdited(),
            Focused: (row, col) => this._OnCellFocused(row, col),
            Refused: (text) => this._ShowMenuNote(text),
            Allowed: () => this._MayEditMenus() })

        y := 552
        this._levelBtns.Row := this._Btn(g, "x" . x . " y" . y . " w90 h28", this._lang.Tr("settings.btnRowAdd"), (*) => this._table.AddRow())
        this._levelBtns.RowMenu := this._Btn(g, "x" . (x + 91) . " y" . y . " w30 h28", "▾", (*) => this._ShowAddMenu())
        this._Btn(g, "x" . (x + 125) . " y" . y . " w90 h28", this._lang.Tr("settings.btnRowDelete"), (*) => this._table.DeleteSelected())
        this._menuNote := g.Add("Text", "x" . (x + 222) . " y" . (y - 2) . " w" . (SettingsWindow.Wide - 222 - 262) . " h34 +0x80 c505050", "")
        this._btnDiscard := this._Btn(g, "x" . (SettingsWindow.Right - 250) . " y" . y . " w122 h28", this._lang.Tr("settings.btnMenuCancel"), (*) => this._DiscardEdits())
        this._btnApply := this._Btn(g, "x" . (SettingsWindow.Right - 122) . " y" . y . " w122 h28", this._lang.Tr("settings.btnMenuApply"), (*) => this._ApplyMenus())

        g.SetFont("s8 c707070")
        this._menuHint := g.Add("Text", "x" . x . " y592 w" . SettingsWindow.Wide . " h44",
            this._lang.Tr("settings.menuHint", this._lang.Tr("settings.btnMenuApply")))
        g.SetFont("s9 cA00000")
        this._menuError := g.Add("Text", "x" . x . " y588 w" . SettingsWindow.Wide . " h48 +0x80 Hidden", "")
        g.SetFont("s9 c000000")
    }

    ; --------------------------------------------------------------------------
    ; 탭 2: 수신자 그룹
    ; --------------------------------------------------------------------------
    _BuildTabGroups(g) {
        this._tab.UseTab(2)

        memberX := SettingsWindow.Right - MenuTable.TotalWidth(GroupTable.Look)
        g.SetFont("s9 cA05000")
        this._groupNote := g.Add("Text", "x22 y44 w" . SettingsWindow.Wide . " h34", "")
        g.SetFont("s9 bold c000000")
        g.Add("Text", "x22 y82 w440 h20", this._lang.Tr("settings.grpList"))
        g.Add("Text", "x" . memberX . " y82 w" . (SettingsWindow.Right - memberX) . " h20", this._lang.Tr("settings.grpMembers"))
        g.SetFont("s9 norm")

        this._lvGroup := g.Add("ListView", "x22 y104 w440 h442 Grid -Multi ReadOnly",
            [this._lang.Tr("settings.colGroupId"), this._lang.Tr("settings.colCount")
            , this._lang.Tr("settings.colUsed"), ""])
        for i, opts in [190, 60, "60 Integer", 108]
            this._lvGroup.ModifyCol(i, opts)
        this._lvGroup.OnEvent("ItemSelect", (*) => this._OnGroupPicked())
        this._lvGroup.OnNotify(-12, (ctrl, lp) => this._OnDrawGroup(ctrl, lp))        ; NM_CUSTOMDRAW

        this._members := GroupTable(g, memberX, 104, 442, this._lang, {
            Changed: () => this._OnGroupsEdited(),
            Focused: (row, col) => this._OnAddressFocused(row, col),
            Refused: (text) => this._ShowGroupNote(text),
            Allowed: () => this._MayEditMenus() })

        ; [편집 취소] · [적용] 은 메뉴 탭의 것과 같은 일이다 - 메뉴와 그룹이 한 번에 적용된다
        y := 552
        this._grpBtns := {
            Group: this._Btn(g, "x22 y" . y . " w110 h28", this._lang.Tr("settings.btnGroupAdd"), (*) => this._AddGroup()),
            Address: this._Btn(g, "x" . memberX . " y" . y . " w110 h28", this._lang.Tr("settings.btnAddressAdd"), (*) => this._members.AddRow()),
            Delete: this._Btn(g, "x" . (memberX + 114) . " y" . y . " w90 h28", this._lang.Tr("settings.btnRowDelete"), (*) => this._members.DeleteSelected()),
            Discard: this._Btn(g, "x" . (SettingsWindow.Right - 250) . " y" . y . " w122 h28", this._lang.Tr("settings.btnMenuCancel"), (*) => this._DiscardEdits()),
            Apply: this._Btn(g, "x" . (SettingsWindow.Right - 122) . " y" . y . " w122 h28", this._lang.Tr("settings.btnMenuApply"), (*) => this._ApplyMenus()) }
        this._grpCounts := g.Add("Text", "x" . (memberX + 212) . " y" . (y - 2) . " w" . (SettingsWindow.Right - 258 - memberX - 212) . " h34 +0x80 c505050", "")

        g.SetFont("s8 c707070")
        this._grpHint := g.Add("Text", "x22 y592 w" . SettingsWindow.Wide . " h44",
            this._lang.Tr("settings.groupsFooter", this._lang.Tr("settings.colUsed"), this._lang.Tr("settings.btnMenuApply")))
        g.SetFont("s9 cA00000")
        this._grpError := g.Add("Text", "x22 y588 w" . SettingsWindow.Wide . " h48 +0x80 Hidden", "")
        g.SetFont("s9 c000000")
    }

    ; --------------------------------------------------------------------------
    ; 탭 3: 이메일 본문
    ; --------------------------------------------------------------------------
    _BuildTabBodies(g) {
        this._tab.UseTab(3)

        ; ★ [본문 추가] · [본문 삭제] 는 **메뉴 편집 사본**에 들어가 같은 [적용] 으로 기록된다 (1.6).
        ;   본문 글(HTML)은 파일이라 아래 세 버튼(미리 보기 · HTML 직접 수정 · 서식 가져오기)이 바로 고친다.
        ;   통합문서에는 들어가지 않으므로 이것까지 없애면 본문을 고칠 길이 아예 사라진다.
        ;
        ; ★ 1.4.2: [편집기로 열기](메모장)를 뺐다. 사장님이 [HTML 직접 수정] 과 무엇이
        ;   다른지 모르겠다고 하셨다. 다른 점은 하나였는데 나쁜 쪽이었다 - 메모장은 앱
        ;   모르게 저장하므로 **자동 백업이 남지 않고** 인코딩도 확인되지 않는다.
        ;   [HTML 직접 수정] 은 SettingsChanges.WriteBody 를 지나 백업 · 원자적 쓰기를 거친다.
        ;
        ; ★ 오른쪽은 고른 본문의 **글자만** 미리 본다 (1.4.3). 서식은 [미리 보기].
        this._lvBody := g.Add("ListView", "x22 y46 w700 h404 Grid -Multi ReadOnly",
            [this._lang.Tr("settings.colBodyId"), this._lang.Tr("settings.colName")
            , this._lang.Tr("settings.colFile"), this._lang.Tr("settings.colFileState")
            , this._lang.Tr("settings.colUsed"), this._lang.Tr("settings.colState"), ""])   ; 7: 표 안의 자리 (숨김)
        this._lvBody.OnEvent("ItemSelect", (*) => this._ShowBodyPreview())
        this._bodyPreview := g.Add("Edit", "x732 y46 w" . (SettingsWindow.Right - 732) . " h404 ReadOnly Multi VScroll")

        ; 버튼 폭은 가장 긴 글(pl)에 맞춰 넓혔다.
        this._Btn(g, "x22 y458 w130 h28", this._lang.Tr("settings.btnBodyAdd"), (*) => this._AddBody())
        this._Btn(g, "x156 y458 w130 h28", this._lang.Tr("settings.btnBodyDelete"), (*) => this._DeleteBody())
        this._Btn(g, "x310 y458 w175 h28", this._lang.Tr("settings.btnPreview"), (*) => this._Exclusive(() => this._PreviewBody()))
        this._Btn(g, "x489 y458 w140 h28", this._lang.Tr("settings.btnEditHtml"), (*) => this._EditBodyHtml())
        this._Btn(g, "x633 y458 w250 h28", this._lang.Tr("settings.btnImportClip"),
            (*) => this._ImportBodyFromClipboard())
        this._Btn(g, "x887 y458 w175 h28", this._lang.Tr("settings.btnOpenFolder"), (*) => this._OpenDataDir())

        ; en · pl 은 줄이 더 길어 높이를 넉넉히 둔다 (아래에 다른 컨트롤이 없다).
        g.SetFont("s8 c707070")
        g.Add("Text", "x22 y498 w" . SettingsWindow.Wide . " h130",
            this._lang.Tr("settings.bodiesFooter", this._lang.Tr("settings.previewWord"), this._lang.Tr("settings.colUsed")))
        g.SetFont("s9 c000000")
    }

    ; --------------------------------------------------------------------------
    ; 탭 4: 일반 - 전달 동작(이 PC, settings.ini) · 자동 백업
    ;
    ; ★ 전달 동작은 **매크로가 실제로 도는 순서**로 칸마다 한 줄씩 적는다 (1.4.1, 사장님 제안).
    ;   전달이 어느 단계에서 막히면 그 줄의 값만 고치면 된다. 줄마다
    ;     단계 | 누르는 키 · 값 | ⏱ 대기
    ;   로 나누고, 대기는 세로 구분선 오른쪽 한 열에 맞춘다.
    ;
    ;   순서는 ComposeAdapter 가 하는 그대로다 (SettingsStore.TimingKeys 도 같은 순서):
    ;     Ctrl+F → [창 열림] → 받는 사람: [붙여넣기 전] 붙여넣기 [뒤] Enter [뒤]
    ;     → Tab → [이동 후] → 참조: [붙여넣기 전] 붙여넣기 [뒤] Enter [뒤]
    ;     → Tab × n (한 번마다 [대기]) → [본문 칸 준비] → [붙여넣기 전] 본문 붙여넣기
    ;     → [되돌리기 전] → 클립보드 되돌리기
    ;
    ; ★ 1.4.1 에서 대기 값을 단계마다 따로 두었다. 전에는 6개를 여러 단계가 돌려 써서
    ;   "(②와 같은 값)" 같은 표시가 필요했다. 숨은 참조(Bcc) 보정과 [Tab 이동 테스트] 는
    ;   뺐다 - 본문까지의 Tab 횟수 하나로 충분하다 (Bcc 칸을 펼쳐 두었으면 하나 더 적는다).
    ;
    ; ★ [설정 저장] 은 **화면 값이 저장된 값과 다르면 파란색**이 된다 (사장님 제안). 윈도우
    ;   기본 버튼은 배경색을 바꿀 수 없어서(Windows 11 테마가 무시한다) 누를 수 있는 색
    ;   칸으로 만들었다. 저장하지 않은 채 창을 닫으려 하면 한 번 묻는다.
    ;
    ; 자동 백업은 **팀이 같이 쓰는 표와 본문**을 되돌린다 - 이 PC 설정이 아니다. 누르면
    ; 바로 실행된다. [설정 저장] 과 헷갈리지 않게 구분선으로 떼어 둔다.
    ;
    ; 라벨 · 선택지 · 최소/최대는 SettingsStore.Schema 에서 읽는다. 여기에 베껴 적으면
    ; 스키마를 고쳤을 때 화면이 조용히 어긋난다.
    ; --------------------------------------------------------------------------

    ; 표의 열 위치. 열 경계(머리줄 · 세로 줄)는 ColAction · ColRule 이고, 칸 안의 내용은
    ; Indent 만큼 들여 쓴다 (사장님 제안 - 경계에 붙어 있으면 표가 답답해 보였다).
    static ColStep := 22
    static ColAction := 280
    static ColRule := 760
    static ColWait := 775
    static Indent := 30

    ; [설정 저장] 색 칸의 두 모양
    static SaveIdleBg := "E6E6E6"
    static SaveDirtyBg := "0F6CBD"

    ; 표의 색: 머리 띠 · 머리 아래 줄(진하게) · 단계 사이 줄 · 마지막 줄(옅게)
    static HeadBg := "E3EAF3"
    static HeadLine := "8A9BB0"
    static RowLine := "E4E4E4"
    static LastLine := "CFCFCF"

    ; 자동 백업 묶음은 탭 아래쪽에 둔다. 표가 짧아도 이 위로는 올라오지 않는다 -
    ; 전달 동작과 붙어 있으면 한 묶음처럼 보인다 (사장님 지적).
    static BackupTop := 524

    ; 자동 백업 묶음의 이름과 되돌리기 버튼 (1.4.2, 사장님 제안). 무엇이 되돌아가는지
    ; 이름에 적는다 - "이전 설정" 이라고만 하면 이 PC 설정까지 돌아가는 것처럼 읽힌다.
    ; ★ 탭 이름(메뉴 구성 · 수신자 그룹 · 이메일 본문)과 같은 말을 쓴다.
    ; (한국어 기본 글자. 화면은 this._lang 으로 같은 키를 쓴다)
    static BackupTitle => SettingsWindow.PickLang().Tr("settings.backupTitle")
    static RestoreLabel => SettingsWindow.PickLang().Tr("settings.restoreLabel")

    _BuildTabGeneral(g) {
        this._tab.UseTab(4)

        y := 130
        if IsObject(this._settings) {
            y := this._BuildMacroTable(g)
            y := this._BuildLanguageRow(g, y)
        } else {
            this._SectionTitle(g, 22, 54, this._lang.Tr("settings.sectionForward"))
            g.SetFont("s9 c707070")
            g.Add("Text", "x22 y80 w" . SettingsWindow.Wide . " h40", this._lang.Tr("settings.fallbackNote"))
            g.SetFont("s9 c000000")
        }
        ; 표와 자동 백업 사이를 띄운다 (적어도 28px, 그리고 탭 아래쪽)
        this._BuildBackupSection(g, Max(y + 28, SettingsWindow.BackupTop))
    }

    ; 표를 그리고, 그 아래 다음 묶음이 시작할 y 를 돌려준다.
    _BuildMacroTable(g) {
        cs := SettingsWindow.ColStep, ca := SettingsWindow.ColAction
        cr := SettingsWindow.ColRule, cw := SettingsWindow.ColWait

        this._SectionTitle(g, 22, 44, this._lang.Tr("settings.sectionForward"))
        ; (저장 칸 110 -> 150, 기본값 버튼 120 -> 130: en · pl 글자가 더 길다)
        this._AddSaveButton(g, SettingsWindow.Right - 285, 40, 150, 26)
        this._Btn(g, "x" . (SettingsWindow.Right - 130) . " y40 w130 h26", this._lang.Tr("settings.btnReset"), (*) => this._Exclusive(() => this._ResetSettings()))
        g.SetFont("s8 c707070")
        g.Add("Text", "x22 y66 w" . SettingsWindow.Wide . " h16",
            this._lang.Tr("settings.saveHint", this._lang.Tr("settings.btnSaveSettings")))
        g.SetFont("s9 c000000")

        ; 입력 속도 프리셋 - 아래 ⏱ 칸 전부를 정한다
        this._SetLabel(g, cs, 92, "TimingPreset", 170)
        ddp := g.Add("DropDownList", "x" . ca . " y90 w150", SettingsStore.Describe("TimingPreset").options)
        ddp.OnEvent("Change", (*) => this._OnPresetChange())
        this._setCtrls["TimingPreset"] := ddp
        ; en · pl 은 두 줄이 된다. 머리줄(y118)에 닿지 않도록 y88 에서 시작한다 (두 줄 = 약 28px).
        this._Hint(g, ca + 160, 88, SettingsWindow.Right - ca - 160, this._lang.Tr("settings.presetHint"))

        ; 머리줄 - 옅은 바탕에 굵은 글씨, 열마다 가운데. 아래 줄은 단계 사이 줄보다 진하다.
        ; (색은 Progress 가 칠한다 - Tab3 안에서는 Text 배경색이 칠해지지 않는다)
        this._Fill(g, 22, 118, SettingsWindow.Wide, 24, SettingsWindow.HeadBg)
        g.SetFont("s9 bold c303030")
        g.Add("Text", "x22 y118 w" . (ca - 22) . " h24 Center 0x200 BackgroundTrans", this._lang.Tr("settings.hdrStep"))
        g.Add("Text", "x" . ca . " y118 w" . (cr - ca) . " h24 Center 0x200 BackgroundTrans", this._lang.Tr("settings.hdrKeyValue"))
        g.Add("Text", "x" . cr . " y118 w" . (SettingsWindow.Right - cr) . " h24 Center 0x200 BackgroundTrans", this._lang.Tr("settings.hdrWait"))
        g.SetFont("s9 norm c000000")
        this._Fill(g, 22, 142, SettingsWindow.Wide, 1, SettingsWindow.HeadLine)

        y := 148
        rh := 27
        ka := ca + SettingsWindow.Indent      ; 누르는 키 · 값 칸의 내용이 시작하는 곳
        kw := cr - ka - 12                    ; 그 칸에서 쓸 수 있는 폭 (세로 줄 앞까지)
        ; ① 전달 창 열기
        this._StepName(g, y, "①", this._lang.Tr("settings.step1"))
        dd := g.Add("DropDownList", "x" . ka . " y" . (y - 2) . " w150", SettingsWindow.KeyChoices())
        dd.OnEvent("Change", (*) => this._UpdateSaveButton())
        this._setCtrls["ForwardKey"] := dd
        this._StepNote(g, ka + 160, y, kw - 160, this._lang.Tr("settings.step1Note"))
        this._WaitCell(g, y, "ForwardOpenMs", "①")
        y += rh
        ; ② 받는 사람
        this._StepRule(g, y)
        this._StepName(g, y, "②", this._lang.Tr("settings.step2"))
        this._StepNote(g, ka, y, kw, this._lang.Tr("settings.stepPasteEnter"), false)
        this._WaitCell(g, y, "ToPasteMs", "②")
        y += rh
        this._WaitCell(g, y, "ToCommitMs")
        y += rh
        ; ③ 참조 칸으로
        this._StepRule(g, y)
        this._StepName(g, y, "③", this._lang.Tr("settings.step3"))
        this._StepNote(g, ka, y, kw, "Tab", false)      ; 키 이름이라 번역하지 않는다
        this._WaitCell(g, y, "CcTabMs", "③")
        y += rh
        ; ④ 참조
        this._StepRule(g, y)
        this._StepName(g, y, "④", this._lang.Tr("settings.step4"))
        this._StepNote(g, ka, y, kw, this._lang.Tr("settings.stepPasteEnter"), false)
        this._WaitCell(g, y, "CcPasteMs", "④")
        y += rh
        this._WaitCell(g, y, "CcCommitMs")
        y += rh
        ; ⑤ 본문 칸으로 - Tab 을 몇 번
        this._StepRule(g, y)
        this._StepName(g, y, "⑤", this._lang.Tr("settings.step5"))
        g.Add("Text", "x" . ka . " y" . (y + 3) . " w44 h20", "Tab ×")     ; 키 이름 · 곱셈 기호
        tabs := g.Add("Edit", "x" . (ka + 44) . " y" . (y - 1) . " w40 h24 Number")
        tabs.OnEvent("Change", (*) => this._UpdateSaveButton())
        this._setCtrls["CcToBodyTabs"] := tabs
        this._StepNote(g, ka + 94, y, kw - 94, this._lang.Tr("settings.step5Note"))
        this._WaitCell(g, y, "BodyTabMs", "⑤")
        y += rh
        ; ⑥ 본문
        this._StepRule(g, y)
        this._StepName(g, y, "⑥", this._lang.Tr("settings.step6"))
        this._StepNote(g, ka, y, kw, this._lang.Tr("settings.step6Note"), false)
        this._WaitCell(g, y, "BodyReadyMs", "⑥")
        y += rh
        this._WaitCell(g, y, "BodyPasteMs")
        y += rh
        ; ⑦ 클립보드 되돌리기
        this._StepRule(g, y)
        this._StepName(g, y, "⑦", this._lang.Tr("settings.step7"))
        chk := g.Add("CheckBox", "x" . ka . " y" . y . " w" . kw . " h22", this._lang.Tr("settings.restoreClipCheck"))
        chk.OnEvent("Click", (*) => this._UpdateSaveButton())
        this._setCtrls["RestoreClipboard"] := chk
        this._WaitCell(g, y, "ClipboardRestoreMs", "⑦")
        y += rh

        ; 세로 구분선 둘(단계 | 키 · 값, 키 · 값 | ⏱ 대기)과 표의 마지막 줄 - 전부 옅게
        this._Fill(g, ca, 143, 1, y - 147, SettingsWindow.RowLine)
        this._Fill(g, cr, 143, 1, y - 147, SettingsWindow.RowLine)
        this._Fill(g, 22, y - 4, SettingsWindow.Wide, 1, SettingsWindow.LastLine)

        g.SetFont("s8 c707070")
        g.Add("Text", "x22 y" . (y + 4) . " w" . SettingsWindow.Wide . " h32", this._lang.Tr("settings.stepFooter"))
        g.SetFont("s9 c000000")
        return y + 36
    }

    ; 단계와 단계 사이의 옅은 줄. ②④⑥ 처럼 대기가 두 줄인 단계가 한 덩어리로 보이게 한다.
    _StepRule(g, y) {
        this._Fill(g, 22, y - 4, SettingsWindow.Wide, 1, SettingsWindow.RowLine)
    }

    ; 색을 칠한 사각형 (줄 · 띠). Progress 를 100 으로 채워 쓴다 - Tab3 안에서도 칠해진다.
    _Fill(g, x, y, w, h, color) {
        return g.Add("Progress", "x" . x . " y" . y . " w" . w . " h" . h
            . " Smooth Disabled c" . color . " Background" . color, 100)
    }

    ; 단계 이름. 앞의 ①~⑦ 은 맑은 고딕으로 크게 쓴다 - Segoe UI 에는 동그라미 숫자가 없어
    ; 다른 글꼴로 대신 그리는데, 그때 아주 작게 나와 읽기 어려웠다 (미리보기에서 확인).
    ; ★ 번호(mark)와 이름(rest)을 따로 받는다: 번호는 번역하지 않고, 이름만 표에서 온다.
    _StepName(g, y, mark, rest) {
        cs := SettingsWindow.ColStep + SettingsWindow.Indent
        g.SetFont("s11 bold c0F6CBD", "Malgun Gothic")
        g.Add("Text", "x" . cs . " y" . (y + 1) . " w22 h22", mark)
        g.SetFont("s9 norm c000000", "Segoe UI")
        g.Add("Text", "x" . (cs + 24) . " y" . (y + 3) . " w" . (SettingsWindow.ColAction - cs - 28) . " h20", rest)
    }

    _StepNote(g, x, y, w, text, grey := true) {
        if grey
            g.SetFont("s8 c707070")
        g.Add("Text", "x" . x . " y" . (y + (grey ? 5 : 3)) . " w" . w . " h20", text)
        g.SetFont("s9 c000000")
    }

    ; ②⏱ [값] ms  짧은 이름(스키마의 short)
    ;
    ; ★ 앞에 단계 번호를 붙인다 (사장님 제안). ⏱ 열이 단계 이름에서 멀리 떨어져 있어서
    ;   "이 대기가 어느 단계 것인가" 가 한눈에 안 보였다. 대기가 두 줄인 단계(②④⑥)는
    ;   **첫 줄에만** 번호를 단다 - 단계 사이 줄이 이미 묶어 주므로 되풀이하면 어지럽다.
    ;   번호가 없어도 ⏱ 와 칸 위치는 같다 (열이 맞는다).
    _WaitCell(g, y, key, mark := "") {
        cw := SettingsWindow.ColWait
        if (mark != "") {
            g.SetFont("s11 bold c0F6CBD", "Malgun Gothic")
            g.Add("Text", "x" . cw . " y" . (y + 1) . " w20 h22", mark)
            g.SetFont("s9 norm c000000", "Segoe UI")
        }
        g.Add("Text", "x" . (cw + 20) . " y" . (y + 3) . " w18 h20", "⏱")
        ctl := g.Add("Edit", "x" . (cw + 40) . " y" . (y - 1) . " w60 h24 Number Right")
        ctl.OnEvent("Change", (*) => this._UpdateSaveButton())
        this._setCtrls[key] := ctl
        g.SetFont("s8 c707070")
        g.Add("Text", "x" . (cw + 104) . " y" . (y + 5) . " w24 h18", "ms")
        g.SetFont("s9 c000000")
        label := key
        try {
            spec := SettingsStore.Describe(key)
            label := spec.HasProp("short") ? spec.short : spec.label
        }
        g.Add("Text", "x" . (cw + 130) . " y" . (y + 3) . " w190 h20", this._FieldText(key, label))
    }

    ; 이 PC 설정 칸 이름의 글자 표 키 (settings.field + 스키마 키). 스키마(SettingsStore)는 언어를 모르므로
    ; 화면에서 키로 바꿔 쓴다. 표에 없는 칸은 스키마의 글자 그대로다 (fallback).
    static FieldKeys := ["settings.fieldTimingPreset", "settings.fieldForwardOpenMs", "settings.fieldToPasteMs"
        , "settings.fieldToCommitMs", "settings.fieldCcTabMs", "settings.fieldCcPasteMs", "settings.fieldCcCommitMs"
        , "settings.fieldBodyTabMs", "settings.fieldBodyReadyMs", "settings.fieldBodyPasteMs"
        , "settings.fieldClipboardRestoreMs"]

    _FieldText(key, fallback) {
        wantKey := "settings.field" . key
        for one in SettingsWindow.FieldKeys {
            if (one = wantKey)
                return this._lang.Tr(wantKey)
        }
        return fallback
    }

    ; [설정 저장] - 누를 수 있는 색 칸. 바뀐 값이 있으면 파랗게, 없으면 회색이다.
    ;
    ; ★ 색은 Progress 컨트롤이 칠하고, 글자는 그 위의 투명한 Text 가 쓴다 (누르기도 Text 가
    ;   받는다). Text 에 직접 Background 를 주면 Tab3 안에서는 칠해지지 않는다 - 탭이
    ;   테마 배경을 그려서다. 처음엔 그렇게 했다가 미리보기에서 흰 칸에 흰 글씨가 된 것을 봤다.
    _AddSaveButton(g, x, y, w, h) {
        pos := "x" . x . " y" . y . " w" . w . " h" . h
        this._saveBg := g.Add("Progress", pos . " Smooth Disabled", 100)
        ctl := g.Add("Text", pos . " Center 0x200 BackgroundTrans", this._lang.Tr("settings.btnSaveSettings"))
        ; (창을 닫을 때의 저장은 _OnClose 가 바로 부른다. 언어를 바꿔 저장하면 앱이 다시 시작할 수 있어 여기서도 겹치지 않게 한다)
        ctl.OnEvent("Click", (*) => this._Exclusive(() => this._SaveSettings()))
        this._saveBtn := ctl
        this._PaintSaveButton(false)
    }

    _PaintSaveButton(dirty) {
        if (this._saveBtn = "")
            return
        try {
            bg := dirty ? SettingsWindow.SaveDirtyBg : SettingsWindow.SaveIdleBg
            if IsObject(this._saveBg)
                this._saveBg.Opt("c" . bg . " Background" . bg)
            if dirty {
                this._saveBtn.SetFont("s9 bold cFFFFFF")
                this._saveBtn.Text := "● " . this._lang.Tr("settings.btnSaveSettings")
            } else {
                this._saveBtn.SetFont("s9 norm c303030")
                this._saveBtn.Text := this._lang.Tr("settings.btnSaveSettings")
            }
            if IsObject(this._saveBg)
                this._saveBg.Redraw()
            this._saveBtn.Redraw()
        }
    }

    ; 화면의 이 PC 설정 값들을 한 줄로. 저장된 값과 견주는 데 쓴다.
    _SettingsView() {
        if (this._setCtrls.Count = 0)
            return ""
        out := ""
        for key in ["ForwardKey", "TimingPreset", "CcToBodyTabs"] {
            if this._setCtrls.Has(key)
                out .= key . "=" . Trim(this._setCtrls[key].Text) . "|"
        }
        if this._setCtrls.Has("RestoreClipboard")
            out .= "RestoreClipboard=" . (this._setCtrls["RestoreClipboard"].Value ? 1 : 0) . "|"
        for key in SettingsStore.TimingKeys {
            if this._setCtrls.Has(key)
                out .= key . "=" . Trim(this._setCtrls[key].Text) . "|"
        }
        if IsObject(this._langDD)
            out .= "Language=" . this._LangValue() . "|"
        return out
    }

    ; 저장하지 않은 이 PC 설정이 있는가 (화면 값이 마지막으로 읽거나 저장한 값과 다르다)
    SettingsDirty => (this._setCtrls.Count > 0 && this._settingsBaseline != ""
        && this._SettingsView() != this._settingsBaseline)

    ; 테스트가 읽는다
    SaveButtonText => (this._saveBtn = "") ? "" : this._saveBtn.Text

    _UpdateSaveButton() {
        this._PaintSaveButton(this.SettingsDirty)
    }

    ; 화면 언어 한 줄. [설정 저장] 으로 settings.ini 의 Language 에 쓰고, 다시 시작하면 바뀐다.
    ;   목록: 자동(Windows 언어) · 한국어 · English · Polski - 언어 이름은 번역하지 않는다 (I18n.NativeName).
    _BuildLanguageRow(g, y) {
        g.Add("Text", "x" . SettingsWindow.ColStep . " y" . (y + 3) . " w210 h20", this._lang.Tr("settings.langLabel"))
        dd := g.Add("DropDownList", "x" . SettingsWindow.ColAction . " y" . y . " w220", this.LanguageChoices())
        dd.OnEvent("Change", (*) => this._UpdateSaveButton())
        this._langDD := dd
        this._Hint(g, SettingsWindow.ColAction + 230, y + 3, 460
            , this._lang.Tr("settings.langHint", this._lang.Tr("settings.btnSaveSettings")))
        return y + 30
    }

    ; 화면 언어 목록의 글자 (I18n.Settings 와 같은 순서: auto, ko, en, pl)
    LanguageChoices() {
        out := []
        for setting in I18n.Settings
            out.Push(setting = "auto" ? this._lang.Tr("settings.langAuto") : I18n.NativeName(setting))
        return out
    }

    ; 고른 화면 언어의 설정값 (auto | ko | en | pl)
    _LangValue() {
        if !IsObject(this._langDD)
            return ""
        idx := this._langDD.Value
        return (idx >= 1 && idx <= I18n.Settings.Length) ? I18n.Settings[idx] : I18n.DefaultSetting
    }

    _SetLangValue(setting) {
        if !IsObject(this._langDD)
            return
        want := I18n.Normalize(setting)
        for i, one in I18n.Settings {
            if (one = want)
                this._langDD.Value := i
        }
    }

    ; 자동 백업 - 팀이 같이 쓰는 표 네 장과 본문을 덮어쓰기 직전마다 남긴 것
    _BuildBackupSection(g, y) {
        g.Add("Text", "x22 y" . y . " w" . SettingsWindow.Wide . " h1 0x10")
        ; 무엇을 백업하는지 이름에 적는다 (사장님 제안) - 이 PC 설정은 들어가지 않는다
        this._SectionTitle(g, 22, y + 10, this._lang.Tr("settings.backupTitle"))
        ; en · pl 소개글은 줄이 길어 3~4줄이 된다 - 높이를 키우고 버튼을 그만큼 내렸다.
        g.SetFont("s8 c707070")
        g.Add("Text", "x22 y" . (y + 34) . " w" . SettingsWindow.Wide . " h52",
            this._lang.Tr("settings.backupIntro", this._lang.Tr("settings.btnImportExcel"), SettingsSnapshots.Keep))
        g.SetFont("s9 c000000")
        ; (되돌리기 버튼 340 -> 470: en · pl 글자가 길다)
        this._Btn(g, "x22 y" . (y + 90) . " w470 h28", this._lang.Tr("settings.restoreLabel"), (*) => this._RestoreSnapshot())
        this._Btn(g, "x501 y" . (y + 90) . " w180 h28", this._lang.Tr("settings.btnOpenSnapshots"), (*) => this._OpenSnapshotsFolder())
    }

    ; 구역 제목. 폭 630: 오른쪽의 [설정 저장] 칸(x650)과 겹치지 않는 가장 넓은 폭이다.
    _SectionTitle(g, x, y, text) {
        g.SetFont("s9 bold")
        g.Add("Text", "x" . x . " y" . y . " w630 h20", text)
        g.SetFont("s9 norm")
    }

    ; 라벨은 스키마의 label 을 쓴다. 화면에만 적어 두면 스키마와 어긋난다.
    _SetLabel(g, x, y, key, width := 185) {
        text := key
        try text := SettingsStore.Describe(key).label
        g.Add("Text", "x" . x . " y" . (y + 3) . " w" . width . " h20", this._FieldText(key, text))
    }

    _Hint(g, x, y, width, text) {
        g.SetFont("s8 c707070")
        g.Add("Text", "x" . x . " y" . y . " w" . width . " h32", text)
        g.SetFont("s9 c000000")
    }

    ; ==========================================================================
    ; 화면 갱신
    ; ==========================================================================
    RefreshAll() {
        this.RefreshTables()
        this.RefreshSettingsTab()
        this.RefreshStatus()
    }

    ; 표 네 장과 상태줄만 다시 그린다. [일반] 탭은 건드리지 않는다 -
    ; 저장하지 않은 이 PC 설정이 말없이 사라지면 안 되는 자리(발행 뒤)가 쓴다.
    ; 트레이 [다시 읽기] 로 설정이 바뀌었다 -> 열려 있는 창의 표도 새로 그린다. (전에는 전달은 새 설정인데 창에는 옛
    ;   받는 사람이 보였다.) 창에서 일하는 중이면 기억했다가 **그 일이 어떻게 끝나든** 그린다 (_Exclusive). 전에는 두고 가기만 해서,
    ;   확인 창에서 [아니오] 하면 창에 옛 받는 사람과 옛 본문 자리가 남았다 - 그 본문을 고치면 다른 파일을 덮는다 (16라운드).
    ShowReloaded() {
        if !this.IsOpen
            return
        if this._inWork {
            this._reloadWanted := true
            return
        }
        this._reloadWanted := false
        this._ses := this._repo.OpenDraft()
        this._StartDraft()
        this.RefreshTablesAndStatus()
    }

    RefreshTablesAndStatus() {
        this.RefreshTables()
        this.RefreshStatus()
    }

    RefreshTables() {
        this.RefreshLevels()
        this.RefreshMenus()
        this.RefreshGroups()
        this.RefreshBodies()
    }

    ; settings.ini 의 지금 값을 컨트롤에 넣는다.
    RefreshSettingsTab() {
        if (!IsObject(this._settings) || this._setCtrls.Count = 0)
            return

        this._SetCtrlValue("ForwardKey", SettingsWindow.KeyLabel(this._settings.Get("ForwardKey")))
        this._SetCtrlValue("TimingPreset", String(this._settings.Get("TimingPreset")))
        this._SetCtrlValue("CcToBodyTabs", String(this._settings.Get("CcToBodyTabs")))

        if this._setCtrls.Has("RestoreClipboard")
            this._setCtrls["RestoreClipboard"].Value := this._settings.Get("RestoreClipboard") ? 1 : 0

        ; Custom 이 아니면 실제로 쓰이는 값(프리셋)을 보여준다. 저장된 [Timing] 값을
        ; 그대로 띄우면 "화면의 숫자와 실제 동작이 다르다" 가 된다.
        prof := this._settings.TimingProfile()
        for key in SettingsStore.TimingKeys
            this._SetCtrlValue(key, String(prof.%key%))

        this._ApplyPresetLock()
        this._SetLangValue(this._settings.Get("Language"))
        ; 지금 화면이 곧 저장된 값이다 - 이것과 달라지면 [설정 저장] 이 파래진다
        this._settingsBaseline := this._SettingsView()
        this._UpdateSaveButton()
    }

    _SetCtrlValue(key, value) {
        if !this._setCtrls.Has(key)
            return
        ctl := this._setCtrls[key]
        try {
            ctl.Value := value
        } catch {
            try ctl.Text := value
        }
    }

    ; Custom 이 아니면 타이밍 칸을 잠근다. 고쳐도 반영되지 않는 칸을 열어 두면
    ; 사용자가 고치고 "왜 안 바뀌지" 를 겪는다.
    _ApplyPresetLock() {
        if !this._setCtrls.Has("TimingPreset")
            return
        isCustom := (StrLower(Trim(this._setCtrls["TimingPreset"].Text)) = "custom")
        for key in SettingsStore.TimingKeys {
            if this._setCtrls.Has(key)
                this._setCtrls[key].Enabled := isCustom
        }
    }

    _OnPresetChange() {
        if !IsObject(this._settings)
            return
        name := StrLower(Trim(this._setCtrls["TimingPreset"].Text))
        if (name != "custom" && SettingsStore.Presets.Has(name)) {
            src := SettingsStore.Presets[name]
            for key in SettingsStore.TimingKeys
                this._SetCtrlValue(key, String(src.%key%))
        }
        this._ApplyPresetLock()
        this._UpdateSaveButton()
    }

    RefreshLevels() {
        keepSeq := this._SelectedSeq()
        this._seqList := IsObject(this._draft) ? this._draft.Seqs() : []
        named := Map(), on := Map()
        for lvl in (IsObject(this._draft) ? this._draft.Levels() : []) {
            key := MenuDraft.SeqKey(lvl.Seq)          ; 같은 번호가 둘이면 켜진 줄의 이름 (MenuDraft.LevelName 과 같게)
            if (!named.Has(key) || (lvl.IsEnabled && !on.Has(key)))
                named[key] := SettingsWindow.LevelLabel(lvl, this._lang)
            if lvl.IsEnabled
                on[key] := true
        }
        items := []
        pick := 1
        for i, s in this._seqList {
            ; 누름 횟수 표에 없는 번호. 숨기면 고칠 수가 없으므로 그대로 보여준다.
            items.Push(named.Has(s) ? named[s] : this._lang.Tr("settings.levelUnreg", s))
            if (String(s) == String(keepSeq))
                pick := i
        }
        this._ddLevel.Delete()
        if (items.Length > 0) {
            this._ddLevel.Add(items)
            this._ddLevel.Value := pick
        }
    }

    RefreshMenus() {
        if (!IsObject(this._table) || !IsObject(this._draft))
            return
        this._table.SetDraft(this._draft, this._SelectedSeq())
        this._RefreshMenuState()
    }

    ; 편집 사본을 새로 만들었다 - 목록도 주소 표도 처음부터 그린다
    RefreshGroups() {
        if (!IsObject(this._members) || !IsObject(this._draft))
            return
        this._FillGroupList()
        this._ShowMembers()
    }

    ; 사본이 조금 바뀌었다 - 목록을 맞추고, 고른 그룹이 달라졌을 때만 주소 표를 바꾼다
    _SyncGroups() {
        this._FillGroupList()
        if (StrCompare(this._SelectedGroupId(), this._members.Seq, false) != 0)
            this._ShowMembers()
    }

    _ShowMembers() {
        gid := this._SelectedGroupId()
        this._members.SetDraft(this._draft.Groups, gid)
        this._grpBtns.Address.Enabled := (gid != "")
        this._grpBtns.Delete.Enabled := (gid != "")
    }

    _FillGroupList() {
        keep := this._SelectedGroupId()
        rows := this._draft.GroupList()
        look := Map()
        look.CaseSense := "Off"
        waiting := 0, firstWaiting := 0
        for i, r in rows {
            look[r.GroupId] := { Wrong: false, Changed: this._draft.Groups.GroupChanged(r.GroupId) }
            waiting += r.Pending ? 1 : 0
            firstWaiting := firstWaiting ? firstWaiting : r.Pending ? i : 0
        }
        for p in this._groupProblems {
            if look.Has(p.Group)
                look[p.Group].Wrong := true
        }
        this._groupLook := look
        this._groupNote.Value := waiting ? this._lang.Tr("settings.grpNeedsCount", waiting, this._lang.Tr("settings.btnAddressAdd")) : ""

        ; 이름들이 그대로면 있는 줄에 적는다 - 머리글로 정렬한 순서와 굴린 자리를 지킨다
        lv := this._lvGroup
        at := Map()
        at.CaseSense := "Off"
        loop lv.GetCount()
            at[lv.GetText(A_Index, 1)] := A_Index
        same := (at.Count = rows.Length)
        for r in rows
            same := same && at.Has(r.GroupId)
        this._fillingGroups := true
        lv.Opt("-Redraw")
        try {
            if !same
                lv.Delete()
            this._groupIds := []
            for r in rows {
                this._groupIds.Push(r.GroupId)
                cells := [r.GroupId, (r.Active = r.Count) ? r.Count : (r.Active . "/" . r.Count), r.UsedCount
                    , r.Pending ? this._lang.Tr("settings.grpNeedsAddress") : ""]
                same ? lv.Modify(at[r.GroupId], "", cells*) : lv.Add("", cells*)
            }
            if !same {
                ; 고르던 그룹이 없으면 주소가 필요한 첫 그룹을 보인다 - 막힌 전달을 풀러 온 사람이 찾지 않게
                if (!this._PickGroup(keep) && rows.Length)
                    lv.Modify(firstWaiting ? firstWaiting : 1, "Select Focus Vis")
            }
        } finally {
            lv.Opt("+Redraw")
            this._fillingGroups := false
        }
    }

    ; 목록에서 그 그룹을 고른다. 없으면 false.
    _PickGroup(gid) {
        loop (gid = "") ? 0 : this._lvGroup.GetCount() {
            if (StrCompare(this._lvGroup.GetText(A_Index, 1), gid, false) = 0) {
                this._lvGroup.Modify(A_Index, "Select Focus Vis")
                return true
            }
        }
        return false
    }

    _OnGroupPicked() {
        if (this._fillingGroups || !IsObject(this._members) || !IsObject(this._draft))
            return
        if (StrCompare(this._SelectedGroupId(), this._members.Seq, false) = 0)
            return
        this._members.CommitEdit()
        this._ShowMembers()
    }

    ; 바뀐 그룹은 노랑, 틀린 칸이 있는 그룹은 빨강 (고른 줄은 Windows 가 칠한다)
    _OnDrawGroup(ctrl, lp) {
        stage := ListDraw.Stage(lp)
        if (stage = ListDraw.PrePaint)
            return ListDraw.WantItems
        if (stage != ListDraw.ItemPrePaint || !IsObject(this._groupLook))
            return 0
        row := ListDraw.Item(lp)
        if (row < 1 || row > ctrl.GetCount())       ; 목록을 비우는 도중의 늦은 알림
            return 0
        look := this._groupLook.Get(ctrl.GetText(row, 1), "")
        if !IsObject(look)
            return 0
        if look.Wrong
            ListDraw.SetColors(lp, MenuTable.WrongInk, MenuTable.WrongPaper)
        else if look.Changed
            ListDraw.SetColors(lp, MenuTable.Ink, MenuTable.EditedPaper)
        return ListDraw.NewFont
    }

    RefreshBodies() {
        ; 고른 줄을 기억한다. 꺼진 줄과 켜진 줄은 같은 body_id 를 써도 되므로 파일 이름까지 본다.
        ; 켜짐까지 본다 - 같은 id · 같은 파일의 꺼진 줄과 켜진 줄이 함께 있을 수 있다. 초점 줄이 없으면(0) GetText 가
        ; 열 제목을 읽으니 기억하지 않는다 (22라운드, 네온).
        keep := "", keepFile := "", keepOn := "", keepIdx := 0, keepName := ""
        try {
            was := this._lvBody.GetNext(0, "Focused")
            if (was > 0)
                keep := this._lvBody.GetText(was, 1), keepFile := this._lvBody.GetText(was, 3)
                    , keepOn := (this._lvBody.GetText(was, 6) = this._lang.Tr("settings.markOn"))
                    , keepIdx := Integer("0" . this._lvBody.GetText(was, 7))
                    , keepName := this._lvBody.GetText(was, 2)
        }
        this._bodyIdx := []
        this._lvBody.Opt("-Redraw")
        this._lvBody.Delete()
        onMark := this._lang.Tr("settings.markOn")
        offMark := this._lang.Tr("settings.markOff")
        ; 돌고 있는 본문(편집 사본에서 지운 것은 빼고) 다음에, 더했지만 아직 적용하지 않은 본문. 쓰임은 편집 사본으로 센다 -
        ;   지울 수 있는지(쓰임 0)를 이 숫자로 본다.
        for idx, bod in this._ses.Bodies {
            if (this._DraftHasBody(bod.BodyId) && !IsObject(this._draft.BodyPlan(bod.BodyId)))
                this._bodyIdx.Push({ Index: idx, Body: bod })
        }
        for bod in this._draft.Bodies() {
            if IsObject(this._draft.BodyPlan(bod.BodyId))
                this._bodyIdx.Push({ Index: 0, Body: bod })
        }
        for one in this._bodyIdx {
            bod := one.Body
            full := this._BodyFullPath(bod.FileName)
            exists := (full != "" && CsvStore.IsRegularFile(full))
            size := 0
            if exists
                try size := FileGetSize(full)
            this._lvBody.Add("", bod.BodyId, bod.Name, bod.FileName,
                (!one.Index && !exists) ? "" : SettingsWindow.FileStateText(exists, size, exists && size > 0 && this._FileIsBlank(full), this._lang),
                this._draft.BodyUses(bod.BodyId),
                !one.Index ? this._lang.Tr("settings.bodyWaits") : bod.IsEnabled ? onMark : offMark,
                one.Index)
        }
        this._lvBody.ModifyCol(1, 80)
        this._lvBody.ModifyCol(2, 156)
        this._lvBody.ModifyCol(3, 190)
        this._lvBody.ModifyCol(4, 90)
        this._lvBody.ModifyCol(5, "60 Integer")
        this._lvBody.ModifyCol(6, 104)
        this._lvBody.ModifyCol(7, 0)          ; 숨긴 칸: 줄마다 표 안의 자리 (정렬해도 줄과 함께 다닌다)
        this._lvBody.Opt("+Redraw")

        ; 같은 id 중에서 파일 > 켜짐 > 같은 표 자리 순으로 견준다. 표 자리는 파일 · 켜짐이 같은 줄이 여럿일 때만 가른다 -
        ; 줄 순서만 바꿔 다시 읽으면 같은 자리에 다른 파일의 줄이 온다 (25라운드, 솔).
        pick := 0, best := -1
        ; 파일은 PathKey 로 견준다 - team/notice.html 과 team\notice.html 은 같은 파일이다 (26라운드, 솔)
        keepKey := (keepFile = "") ? "" : BodyTemplate.PathKey(this._BodyFullPath(keepFile))
        for i, one in this._bodyIdx {
            b := one.Body, idx := one.Index
            if (keep = "" || StrCompare(b.BodyId, keep, false) != 0)
                continue
            ; 같은 파일 > 파일 이름을 적은 글자까지 같음 > 켜짐 > 이름 > 표 자리 (27라운드, 솔 - 같은 파일을 / 와 \ 로 적은 두 줄)
            score := (keepKey != "" && BodyTemplate.PathKey(this._BodyFullPath(b.FileName)) == keepKey ? 16 : 0)
                + (b.FileName == keepFile ? 8 : 0) + ((b.IsEnabled ? true : false) = keepOn ? 4 : 0)
                + (b.Name == keepName ? 2 : 0) + (idx = keepIdx ? 1 : 0)
            if (score > best)
                pick := i, best := score
        }
        if (pick = 0 && this._bodyIdx.Length > 0)
            pick := 1
        if (pick > 0)
            this._lvBody.Modify(pick, "Select Focus")
        this._ShowBodyPreview()
    }

    _ShowBodyPreview() {
        if !IsObject(this._bodyPreview)
            return
        idx := this._SelectedBodyIndex()
        bod := (idx > 0) ? this._ses.Bodies[idx] : this._SelectedNewBody()
        if !IsObject(bod) {
            this._bodyPreview.Value := ""
            return
        }
        plan := this._draft.BodyPlan(bod.BodyId)
        if (idx < 1 && IsObject(plan) && plan.Kind = "create") {
            this._bodyPreview.Value := this._NewBodyText(bod.BodyId)
            return
        }
        full := this._BodyFullPath(bod.FileName)
        exists := (full != "" && CsvStore.IsRegularFile(full))
        size := 0, stamp := "", html := ""
        if exists {
            try size := FileGetSize(full)
            try stamp := FileGetTime(full, "M")
            try html := CsvStore.ReadText(full)
        }
        this._bodyPreview.Value := SettingsWindow.BodyPreviewText(bod.FileName, exists, size, stamp, html, this._lang)
    }

    ; 창 맨 아래의 상태 줄은 **지금 돌고 있는 설정이 말이 되는가**만 말한다. 적용하지 않은 편집은 표 아래 줄이 말한다.
    RefreshStatus() {
        txt := ""
        try {
            state := this._Changes().WorkbookApplyState()
            ; 첫 세팅이면 할 일 한 문장만. 끝나지 않은 적용이나 안 읽어온 엑셀이 있으면 그것이 먼저다.
            if (IsObject(this._draft) && this._draft.SeedRowId() && state != "pending" && state != "changed")
                txt := this._lang.Tr("settings.firstSetupStatus", this._lang.Tr("settings.btnMenuApply"))
            else
                txt := SettingsWindow.StatusLine(this._ses.Validate(), this._EmptyBodyIds().Length, this._lang, state)
        } catch as err {
            txt := this._lang.Tr("settings.statusCheckError", this._lang.ErrText(err))
        }
        this._status.Value := txt
    }

    ; 파일은 있는데 보이는 글자가 없는가. 읽지 못하면(인코딩 등) 비었다고 단정하지 않는다.
    ; ★ 크기 0 이 아니라 HtmlTidy.ToText 로 본다 - 빈 문서도 머리(<html><head>…)는 있어서
    ;   크기는 0 이 아니다.
    _FileIsBlank(full) {
        try {
            return Trim(HtmlTidy.ToText(CsvStore.ReadText(full)), " `t`r`n") = ""
        } catch {
            return false
        }
    }

    ; 켜 둔 본문 중 파일은 있으나 보이는 글자가 없는 것의 ID. 파일이 없는 것은 따로
    ; (읽어오기 · 파일 칸의 '없음') 다루므로 세지 않는다.
    _EmptyBodyIds() {
        out := []
        if !IsObject(this._ses)
            return out
        for bod in this._ses.Bodies {
            if !bod.IsEnabled
                continue
            full := this._BodyFullPath(bod.FileName)
            if (full != "" && CsvStore.IsRegularFile(full) && this._FileIsBlank(full))
                out.Push(bod.BodyId)
        }
        return out
    }

    ; ==========================================================================
    ; 편집 사본 (메뉴 · 그룹)
    ; ==========================================================================

    ; 지금 설정으로 편집 사본을 새로 만든다. _ses 를 새로 여는 자리마다 부른다 - 전에 쌓인 편집은 사라진다
    ;   (사라져도 되는지는 부르기 **전에** ConfirmDiscard 로 묻는다).
    _StartDraft() {
        parts := this._repo.Parts()
        this._draft := MenuDraft(parts.Levels, parts.Menus, parts.Bodies, parts.Stamp, parts.Groups)
        seed := FirstSetup.Target(parts)
        if IsObject(seed)
            this._draft.MarkSeedRow(this._draft.EnabledRowId(seed.Seq, seed.Level1, seed.Level2))
        this._draftBlock := ""
        this._draftOp := ""
        try {
            this._draftOp := this._Changes().BaseOperation()
        } catch as err {
            this._draftBlock := this._lang.ErrText(err)     ; 적용할 수 없는 사본이다 - 고치기 전에 말한다
        }
    }

    ; 적용하지 않은 메뉴 · 그룹 편집이 있는가. 고치던 칸이 있으면 먼저 확정하고 본다.
    HasUnappliedEdits() {
        if (!this.IsOpen || !IsObject(this._draft))
            return false
        this._CommitEdits()
        return this._draft.IsDirty() && this._editRev != this._savedRev
    }

    ; 편집 사본이 사라지는 일을 하기 전에 묻는다. 해도 되면 true. 사본은 여기서 버리지 않는다 - 그 일이 실패하면 그대로 남는다.
    ConfirmDiscard(title := "") {
        ok := true
        if this.HasUnappliedEdits() {
            was := this._inWork          ; 묻는 동안 트레이의 [다시 읽기] 가 또 들어오지 않게
            this._inWork := true
            try
                ok := this._Ask(this._lang.Tr("settings.discardAsk", this._ChangeCounts())
                    , title != "" ? title : Trim(this._lang.Tr("settings.tabMenus")), true)
            finally
                this._inWork := was
        }
        this._letGo := ok ? this._editRev : -1
        return ok
    }

    ; ConfirmDiscard 가 된다고 한 **뒤에** 또 고친 것이 없는가. 트레이의 [다시 읽기] 가 끊기지 않는 구간에 들어가 다시 본다.
    LetGoStands => !this.IsOpen || (this._letGo = this._editRev && !this._IsEditing)

    ; 하는 일이 있으면 알리고 true. 트레이의 [다시 읽기] 가 본다.
    IsBusy => this._inWork
    ShowBusy() {
        ToolTip(this._lang.Tr("settings.busy"))     ; 눌렀는데 아무 일도 없는 것처럼 보이지 않게
        SetTimer(() => ToolTip(), -1800)
    }

    ; 일하는 동안 미뤄 둔 다시 그리기. ★ 적용하지 않은 편집이 있으면 그리지 않는다 - 묻지 않고 사라진다. 그 사본은 낡았으므로
    ;   [적용] 을 누르면 "편집을 시작한 뒤에 설정이 바뀌었다" 고 말한다 (PlanMenuEdit).
    _ShowWaitingReload() {
        if (!this._reloadWanted || this.HasUnappliedEdits())
            return
        try this.ShowReloaded()
    }

    ; 고치던 칸이 있으면 Esc 는 그 칸만 취소한다. 보통은 표가 먼저 받는다 (MenuTable._OnKey).
    _OnEscape() {
        for tbl in [this._table, this._members] {
            if (IsObject(tbl) && tbl.IsEditing) {
                tbl.CancelEdit()
                return true
            }
        }
        return this._OnClose()
    }

    _MayEditMenus() {
        if (this._draftBlock != "") {
            this._ShowMenuNote(this._draftBlock)
            this._ShowGroupNote(this._draftBlock)
            if (this._tab.Value = SettingsWindow.TabBodies)     ; 그 줄은 메뉴 · 그룹 탭에만 있다
                this._Note(this._draftBlock)
            return false
        }
        if this._inWork
            this.ShowBusy()
        return !this._inWork
    }

    _OnLevelPicked() {
        this._table.CommitEdit()
        this.RefreshMenus()
    }

    _OnMenuEdited() => this._RefreshMenuState()

    _OnGroupsEdited() {
        this._menusStale := true
        this._RefreshMenuState()
        this._SyncGroups()
    }

    ; 사본이 바뀐 뒤: 1단 순서 줄 · 표 아래 줄 · 단추 · 탭 제목
    _RefreshMenuState() {
        seq := this._SelectedSeq()
        names := ""
        for name in this._draft.Level1Order(seq)
            names .= (names = "" ? "" : " › ") . name
        this._orderLine.Value := this._lang.Tr("settings.menuOrder", names = "" ? "-" : names)
        this._FindProblems()
        menus := this._draft.MenusDirty(), groups := this._draft.Groups.IsChanged()
        this._dirty := menus || groups
        this._UpdateMenuButtons()
        has := this._draft.HasLevel(seq)
        for name in ["Rename", "Delete", "Row", "RowMenu"]      ; 표에 없는 누름 횟수에는 줄을 더할 수 없다
            this._levelBtns.%name%.Enabled := has
        this._editRev++
        this._MarkTab(SettingsWindow.TabMenus, this._lang.Tr("settings.tabMenus"), menus)
        this._MarkTab(SettingsWindow.TabGroups, this._lang.Tr("settings.tabGroups"), groups)
        this._ShowMenuNote()
        this._ShowGroupNote()
    }

    _FindProblems() {
        this._problems := this._draft.Problems(this._lang)
        this._groupProblems := this._draft.Groups.Problems(this._lang)
    }

    ; 바꾼 것이 있을 때만 누를 수 있다. ★ 칸을 **고치는 중에도** 켠다 - 꺼진 단추를 누르면 초점이 옮겨 가지 않아,
    ;   첫 칸을 고치고 바로 [적용] 을 누른 사람에게 아무 일도 일어나지 않는다.
    _UpdateMenuButtons() {
        on := this._dirty || this._IsEditing
        for btn in [this._btnApply, this._btnDiscard, this._grpBtns.Apply, this._grpBtns.Discard]
            btn.Enabled := on
    }

    ; 표 아래 두 줄. 윗줄은 변경 건수, 아랫줄은 special(할 수 없는 까닭 · 고른 칸의 까닭) 또는 첫 번째 틀린 칸.
    ;   틀린 칸은 보고 있는 탭의 것을 먼저, 없으면 다른 탭의 것을 말한다 - [적용] 을 막는 것은 둘 다다.
    _ShowMenuNote(special := "") {
        this._PutNote(this._menuNote, this._menuError, this._menuHint, this._ChangeCounts(), special, [this._problems, this._groupProblems])
    }
    _ShowGroupNote(special := "") {
        this._PutNote(this._grpCounts, this._grpError, this._grpHint, this._GroupCounts(), special, [this._groupProblems, this._problems])
    }
    _PutNote(note, errorLine, hint, counts, special, lists) {
        if !IsObject(note)
            return
        second := special
        for list in lists {
            if (second = "" && list.Length)
                second := this._lang.Tr("settings.menuErrors", this._WrongCells(), this._ProblemText(list[1]))
        }
        note.Value := counts
        ; ★ 까닭은 길어서(폴란드어 한 문장이 1,270픽셀) 단추 사이 칸에는 잘린다 - 도움말 자리에 창 폭 그대로 보인다
        errorLine.Value := second
        errorLine.Visible := (second != "")
        hint.Visible := (second = "")
    }

    _ChangeCounts() {
        n := this._draft.Changes()
        if !(n.Cells + n.Added + n.Removed + n.Moved + n.Levels + n.Bodies)
            return n.Groups ? this._lang.Tr("settings.grpCounts", n.Groups) : ""
        return this._lang.Tr("settings.menuCounts", n.Cells, n.Added, n.Removed, n.Moved)
            . ((n.Levels + n.Bodies) ? this._lang.Tr("settings.menuCountsMore", n.Levels, n.Bodies) : "")
            . (n.Groups ? this._lang.Tr("settings.menuCountsGroups", n.Groups) : "")
    }

    ; 그룹 탭의 좁은 자리에는 짧게 쓴다: 주소 몇 줄, 그리고 메뉴 쪽에도 적용 안 한 것이 있는가
    _GroupCounts() {
        n := this._draft.Groups.ChangedCount()
        menus := this._tabMarks.Has(SettingsWindow.TabMenus)
        if !n
            return menus ? this._lang.Tr("settings.grpMenusOnly") : ""
        return this._lang.Tr("settings.grpCounts", n) . (menus ? this._lang.Tr("settings.grpCountsMenus") : "")
    }

    ; 틀린 **칸**의 수. 한 칸에 까닭이 둘일 수 있다 (그룹 칸에 주소만 적으면: 주소는 옆 칸에 · 받는 사람이 없음).
    _WrongCells() {
        seen := Map()
        for p in this._problems
            seen[p.Seq . "|" . p.Index . "|" . p.Col] := true
        return seen.Count + this._groupProblems.Length       ; 주소 표는 한 칸에 까닭이 하나다
    }

    _ProblemText(p) {
        if p.HasProp("Group")
            return this._lang.Tr("settings.grpErrorAt", ModelUtil.ShowHidden(p.Group), p.Index, this._members.ColumnTitle(this._members.ColumnIndex(p.Col)), p.Message)
        return this._lang.Tr("settings.menuErrorAt", p.Seq, MenuDraft.RowNo(p.Index, this._draft.RowCount(p.Seq))
            , this._table.ColumnTitle(MenuTableView.ColumnIndex(p.Col)), p.Message)
    }

    ; 틀린 칸을 고르면 그 칸의 까닭을 보인다
    _OnCellFocused(row, col) {
        if (!IsObject(this._draft) || !IsObject(this._menuNote) || !IsObject(this._table))
            return
        this._UpdateMenuButtons()
        for p in this._problems {
            if (p.Index = row && String(p.Seq) == String(this._SelectedSeq()) && MenuTableView.ColumnIndex(p.Col) = col) {
                this._ShowMenuNote(p.Message)
                return
            }
        }
        this._ShowMenuNote()
    }

    _OnAddressFocused(row, col) {
        if (!IsObject(this._draft) || !IsObject(this._grpCounts) || !IsObject(this._members))
            return
        this._UpdateMenuButtons()
        for p in this._groupProblems {
            if (p.Index = row && StrCompare(p.Group, this._members.Seq, false) = 0 && this._members.ColumnIndex(p.Col) = col) {
                this._ShowGroupNote(p.Message)
                return
            }
        }
        this._ShowGroupNote()
    }

    ; 고친 것이 있는 탭의 제목에 * (TCM_SETITEMW)
    _MarkTab(index, text, dirty) {
        if (dirty = this._tabMarks.Has(index))
            return
        if dirty
            this._tabMarks[index] := true, text := RTrim(text) . " * "
        else
            this._tabMarks.Delete(index)
        item := Buffer(A_PtrSize = 8 ? 40 : 28, 0)
        NumPut("UInt", 1, item, 0)                                   ; TCIF_TEXT
        NumPut("Ptr", StrPtr(text), item, A_PtrSize = 8 ? 16 : 12)
        SendMessage(0x133D, index - 1, item.Ptr, this._tab)
    }

    _ShowAddMenu() {
        if !this._MayEditMenus()
            return
        pop := Menu()
        pop.Add(this._lang.Tr("settings.rowAddMenu"), (*) => this._table.AddRow())
        pop.Add(this._lang.Tr("settings.rowAddSep"), (*) => this._table.AddSeparator())
        pop.Show()
    }

    _DiscardEdits() => this._Exclusive(() => this._DoDiscardEdits())
    _DoDiscardEdits() {
        if !this.ConfirmDiscard(this._lang.Tr("settings.btnMenuCancel"))
            return
        ; 미뤄 둔 다시 그리기(_ShowWaitingReload)가 있었으면 저장소가 새것이다 - 다른 탭도 같은 설정을 보이게 한다
        this._ses := this._repo.OpenDraft()
        this._StartDraft()
        this.RefreshTablesAndStatus()
    }

    ; --- 누름 횟수 · 1단 이름 · 본문 목록 -----------------------------------------

    ; 글자를 묻는다. 시험은 _prompt 를 주입해 창 없이 답한다.
    _AskTexts(title, fields) {
        if IsObject(this._prompt)
            return this._prompt.Call(title, fields)
        return MenuDialogs.AskTexts(this._gui, this._lang, title, fields)
    }

    ; 편집 사본만 바꾸는 일. 사본이 받아들이지 않으면 까닭을 말한다.
    _EditDraft(work) {
        if !this._MayEditMenus()
            return
        this._Exclusive(() => this._DoEditDraft(work))
    }
    _DoEditDraft(work) {
        try {
            work.Call()
        } catch as err {
            if !(err.HasProp("MsgKey"))
                throw err
            this._Note(this._lang.ErrText(err))
        }
    }

    ; 새 그룹의 이름을 묻고, 그 그룹의 첫 주소 칸을 연다
    _AddGroup() {
        made := ""
        this._EditDraft(() => made := this._DoAddGroup())
        if (made != "" && IsObject(this._members))
            this._members.BeginEdit(1, this._members.ColumnIndex("email"))
    }
    _DoAddGroup() {
        got := this._AskTexts(this._lang.Tr("settings.btnGroupAdd"), [{ Label: this._lang.Tr("settings.groupNamePrompt"), Value: "" }])
        if !IsObject(got)
            return ""
        made := this._draft.Groups.AddGroup(got[1])
        this._OnGroupsEdited()
        this._PickGroup(made)
        this._ShowMembers()
        return made
    }

    _RenameLevel() => this._EditDraft(() => this._DoRenameLevel())
    _DoRenameLevel() {
        seq := this._SelectedSeq()
        got := this._AskTexts(this._lang.Tr("settings.btnLevelRename")
            , [{ Label: this._lang.Tr("settings.levelNamePrompt", seq), Value: this._draft.LevelName(seq) }])
        if !IsObject(got)
            return
        this._draft.RenameLevel(seq, got[1])
        this.RefreshLevels()
        this._RefreshMenuState()
    }

    _AddLevel() => this._EditDraft(() => this._DoAddLevel())
    _DoAddLevel() {
        title := this._lang.Tr("settings.btnLevelAdd")
        why := this._draft.AddLevelProblem()
        if (why != "") {
            this._Note(this._lang.Tr(why, this._draft.LastLevelSeq()))
            return
        }
        got := this._AskTexts(title, [{ Label: this._lang.Tr("settings.levelNamePrompt", Integer("0" . this._draft.LastLevelSeq()) + 1), Value: "" }])
        if !IsObject(got)
            return
        this._PickSeq(this._draft.AddLevel(got[1]))
    }

    _DeleteLevel() => this._EditDraft(() => this._DoDeleteLevel())
    _DoDeleteLevel() {
        seq := this._SelectedSeq(), last := this._draft.LastLevelSeq()
        if (last != "" && String(seq) !== String(last)) {
            this._Note(this._lang.Tr("settings.levelOnlyLast", last))
            return
        }
        why := this._draft.LastLevelProblem()
        if (why != "") {
            this._Note(this._lang.Tr(why))
            return
        }
        rows := this._draft.RowCount(seq)
        if (rows && !this._Ask(this._lang.Tr("settings.levelDeleteAsk", seq, this._draft.LevelName(seq), rows
            , this._lang.Tr("settings.btnMenuApply"), this._lang.Tr("settings.btnMenuCancel"))
            , this._lang.Tr("settings.btnLevelDelete"), true))
            return
        this._draft.DeleteLastLevel()
        this._PickSeq(this._draft.LastLevelSeq())
    }

    ; 누름 횟수 목록을 다시 채우고 그 번호를 보인다
    _PickSeq(seq) {
        this.RefreshLevels()
        for i, s in this._seqList {
            if (String(s) == String(seq))
                this._ddLevel.Value := i
        }
        this.RefreshMenus()
        this.RefreshBodies()
    }

    _RenameLevel1() => this._EditDraft(() => this._DoRenameLevel1())
    _DoRenameLevel1() {
        seq := this._SelectedSeq()
        if !this._draft.Level1Choices(seq).Length {
            this._Note(this._lang.Tr("settings.r1None"))
            return
        }
        row := this._table.FocusedRow()
        current := (row >= 1 && row <= this._draft.RowCount(seq)) ? this._draft.CellText(seq, row, "level1") : ""
        ans := IsObject(this._askRename) ? this._askRename.Call(this._draft, seq, current)
            : MenuDialogs.RenameLevel1(this._gui, this._lang, this._draft, seq, current)
        if !IsObject(ans)
            return
        this._draft.RenameLevel1(seq, ans.Old, ans.New, ans.All)
        this._table.Refresh()
        this._RefreshMenuState()
    }

    _AddBody() => this._EditDraft(() => this._DoAddBody())
    _DoAddBody() {
        title := this._lang.Tr("settings.btnBodyAdd")
        got := this._AskTexts(title, [{ Label: this._lang.Tr("settings.bodyIdLabel"), Value: "" }
            , { Label: this._lang.Tr("settings.bodyNameLabel"), Value: "" }])
        if !IsObject(got)
            return
        id := ModelUtil.NormalizeToken(got[1])
        name := Trim(got[2]) != "" ? got[2] : id
        ; ★ 다 묻고 나서 더한다. 먼저 더했다가 [아니요] 에 지우면, 이미 그 ID 를 적은 메뉴가 있을 때 지워지지 않아 거절한
        ;   파일이 목록에 보이지도 않은 채 [적용] 때 들어간다.
        made := this._draft.NewBody(id, name)                            ; 못 쓰는 ID 면 던진다 (_DoEditDraft 가 말한다)
        plan := this._Changes().BodyFilePlan(made.FileName)
        if (plan.Kind = "use" && !this._Ask(this._lang.Tr("settings.bodyUseFile", plan.Path, id, this._lang.Tr("settings.btnNo")), title))
            return
        this._draft.AddBody(id, name, "", plan)
        this._SettleBodyPlan(id)
        this._table.Refresh()                                            ; 없는 본문을 가리키던 빨간 칸이 풀린다
        this._RefreshMenuState()
        this.RefreshBodies()
        loop this._bodyIdx.Length {
            if (this._lvBody.GetText(A_Index, 1) == id)
                this._lvBody.Modify(A_Index, "Select Focus Vis")
        }
        this._ShowBodyPreview()
    }

    _DeleteBody() => this._EditDraft(() => this._DoDeleteBody())
    _DoDeleteBody() {
        fresh := this._SelectedNewBody()
        id := IsObject(fresh) ? fresh.BodyId : this._SelectedBodyId()
        if (id = "") {
            this._NeedSelection(this._lang.Tr("settings.needBody"))
            return
        }
        this._draft.DeleteBody(id)
        this._table.Refresh()
        this._RefreshMenuState()
        this.RefreshBodies()
        if !IsObject(fresh)
            this._Note(this._lang.Tr("settings.bodyDeleted", id, Trim(this._lang.Tr("settings.tabMenus")), this._lang.Tr("settings.btnMenuApply")))
    }

    ; --- [적용] : 검사 -> 차이 -> 승인 -> 발행 ----------------------------------------

    _ApplyMenus() {
        if (this._draftBlock != "") {
            this._Note(this._draftBlock)
            return
        }
        this._Exclusive(() => this._DoApplyMenus())
    }

    _DoApplyMenus() {
        title := this._lang.Tr("settings.btnMenuApply")
        if this._BlockedByPending(title)
            return
        if !this._draft.IsDirty() {
            this._Note(this._lang.Tr("settings.applyNothing"))
            return
        }
        this._FindProblems()
        wrong := []                      ; 보고 있는 탭의 것부터
        onGroups := (this._tab.Value = SettingsWindow.TabGroups)
        for list in (onGroups ? [this._groupProblems, this._problems] : [this._problems, this._groupProblems]) {
            for p in list
                wrong.Push(p)
        }
        if wrong.Length {
            list := ""
            for i, p in wrong {
                if (i > 10) {
                    list .= "…"
                    break
                }
                list .= this._ProblemText(p) . "`n"
            }
            this._GoToProblem(wrong[1])
            this._Note(this._lang.Tr("settings.applyErrors", this._WrongCells(), list))
            return
        }
        plan := this._PlanMenus(title)
        if (!IsObject(plan) || this._closeWanted)
            return
        shown := this._ApplyConfirmText(plan)
        if !this._AskLongConfirm(title, shown)
            return
        res := this._WhileApplying(() => this._ApplyApprovedMenus(shown, plan))
        this._ShowPublished(IsObject(res) ? res : { Ok: false, Problem: this._lang.Tr("settings.changedMeanwhile") })
    }

    ; 틀린 칸이 있는 탭을 열고 그 칸을 짚는다
    _GoToProblem(p) {
        if p.HasProp("Group") {
            this._GoToTab(SettingsWindow.TabGroups)
            this._PickGroup(p.Group)
            this._ShowMembers()
            this._members.FocusCell(p.Index, this._members.ColumnIndex(p.Col))
            return
        }
        this._GoToTab(SettingsWindow.TabMenus)
        ; 목록에 없는 번호(0 · 글자)의 줄은 보여 줄 수 없다 - 엉뚱한 줄을 가리키지 않고 보던 자리에 둔다
        for s in this._seqList {
            if (String(s) !== String(p.Seq))
                continue
            if (String(this._SelectedSeq()) !== String(s))
                this._PickSeq(s)
            this._table.FocusCell(p.Index, MenuTableView.ColumnIndex(p.Col))
            break
        }
    }

    ; 계획을 세운다. 새 본문의 파일 사정이 달라졌으면 다시 묻는다. 적용할 수 없으면 까닭을 말하고 "".
    _PlanMenus(title) {
        loop {
            plan := this._Changes().PlanMenuEdit(this._draft, this._draftOp)
            if plan.Ok
                return plan
            if (this._closeWanted || !plan.HasProp("BodyId")) {
                if !this._closeWanted
                    this._Note(plan.Problem)
                return ""
            }
            ask := (plan.BodyPlan.Kind = "use")
                ? this._lang.Tr("settings.bodyUseMoved", plan.BodyId, plan.BodyPlan.Path)
                : this._lang.Tr("settings.bodyCreateFile", plan.BodyId)
            if !this._Ask(ask, title, true)
                return ""
            this._draft.SetBodyPlan(plan.BodyId, plan.BodyPlan)
            this._SettleBodyPlan(plan.BodyId)
            this._RefreshMenuState()                 ; 차이 확인에서 [아니요] 를 눌러도 화면이 사본과 같게
            this.RefreshBodies()
            if !this._draft.IsDirty() {
                this._Note(this._lang.Tr("settings.applyNothing"))
                return ""
            }
        }
    }

    ; 지웠다 똑같이 다시 더하고 **있던 HTML 을 그대로 쓰기로** 한 본문은 새 본문이 아니다. "적용 전" 으로 남겨 두면 적용할
    ;   것이 없어 [적용] 은 꺼지는데 HTML 은 고치지 못한다.
    _SettleBodyPlan(id) {
        plan := this._draft.BodyPlan(id)
        if (!IsObject(plan) || plan.Kind != "use")
            return
        for bod in this._draft.Bodies() {
            if (StrCompare(Trim(bod.BodyId), Trim(id), false) != 0)
                continue
            ; 같은 ID 의 줄이 둘이었으면(꺼진 줄과 켜진 줄) 지울 때 함께 지웠다 - 되돌린 것이 아니다
            olds := []
            for old in this._ses.Bodies {
                if (StrCompare(Trim(old.BodyId), Trim(id), false) = 0)
                    olds.Push(old)
            }
            if (olds.Length = 1 && MenuDraft.SameRow(BodyTemplate, olds[1], bod))
                this._draft.SetBodyPlan(id, "")
            return
        }
    }

    _ApplyApprovedMenus(shown, approved) {
        plan := this._Changes().PlanMenuEdit(this._draft, this._draftOp)
        if (!plan.Ok || !SettingsChanges.SameApproval(approved, plan) || this._ApplyConfirmText(plan) !== shown)
            return ""
        return this._Changes().ApplyMenuEdit(approved)
    }

    _ApplyConfirmText(plan) {
        head := this._lang.Tr("settings.applyHead")
        if plan.ToCreate.Length {
            names := ""
            for path in plan.ToCreate
                names .= (names = "" ? "" : ", ") . LTrim(SubStr(path, StrLen(RTrim(this._dataDir, "\/")) + 1), "\/")
            head .= this._lang.Tr("settings.applyFiles", names)
        }
        return this._ConfirmText(plan, head)
    }

    ; ==========================================================================
    ; 선택 읽기
    ; ==========================================================================
    _SelectedSeq() {
        v := 0
        try v := this._ddLevel.Value
        if (v < 1 || v > this._seqList.Length)
            return (this._seqList.Length > 0) ? this._seqList[1] : "1"
        return this._seqList[v]
    }

    ; ★★ 고른 줄은 **화면 줄의 글자(ID)** 로 찾는다. 줄 번호로 _groupIds[row] 를 보면 안 된다.
    ;    목록 머리글을 누르면 화면 줄 순서만 바뀌고 배열은 그대로라, 정렬한 뒤에는
    ;    다른 그룹의 사람이 보이고 **다른 본문이 열리거나 덮였다** (1.4.3 에서 고침).
    _SelectedGroupId() {
        row := 0
        try row := this._lvGroup.GetNext(0, "Focused")
        if (row < 1 || row > this._groupIds.Length)
            return (this._groupIds.Length > 0) ? this._groupIds[1] : ""
        return this._lvGroup.GetText(row, 1)
    }

    _SelectedBodyId() {
        idx := this._SelectedBodyIndex()
        return (idx > 0) ? this._ses.Bodies[idx].BodyId : ""
    }

    ; 고른 줄이 더했지만 아직 적용하지 않은 본문이면 그 본문, 아니면 "".
    _SelectedNewBody() {
        row := 0
        try row := this._lvBody.GetNext(0, "Focused")
        if (row < 1 || this._lvBody.GetText(row, 7) != "0")
            return ""
        id := this._lvBody.GetText(row, 1)
        for one in this._bodyIdx {
            if (!one.Index && one.Body.BodyId == id)
                return one.Body
        }
        return ""
    }

    _DraftHasBody(id) {
        for bod in this._draft.Bodies() {
            if (StrCompare(Trim(bod.BodyId), Trim(id), false) = 0)
                return true
        }
        return false
    }

    _NewBodyText(id) => this._lang.Tr("settings.bodyApplyFirst", id, Trim(this._lang.Tr("settings.tabMenus")), this._lang.Tr("settings.btnMenuApply"))

    ; 아직 적용하지 않은 새 본문의 글은 고칠 수 없다 - 파일이 없거나, 쓰기로 한 파일이 정할 때와 달라진다. 막았으면 true.
    _BlockedByNewBody() {
        bod := this._SelectedNewBody()
        if !IsObject(bod)
            return false
        this._Note(this._NewBodyText(bod.BodyId))
        return true
    }

    ; 고른 **그 줄**의 자리 (없으면 0). ★ body_id 로 다시 찾지 않는다 - 꺼진 줄과 켜진 줄이 같은 id 를 쓰면 첫 줄이
    ;   걸려, 고른 것과 다른 파일을 열고 덮어썼다 (21라운드). 화면의 줄 번호로도 찾지 않는다 - 머리글을 눌러 정렬하면 화면의
    ;   순서가 표의 순서와 다르다. 보이는 글자로도 찾지 않는다 - id · 파일 · 켜짐이 모두 같은 두 줄을 가르지 못한다
    ;   (23라운드, 솔). 줄마다 숨긴 칸(7)에 표 안의 자리를 적어 두고 그것을 읽는다 (정렬해도 줄과 함께 다닌다).
    ;   그 자리의 줄이 보이는 id · 파일 · 켜짐과 다르면(그린 뒤 표가 바뀌었다) 0 - 고르지 않은 줄을 집지 않는다.
    _SelectedBodyIndex() {
        row := 0
        try row := this._lvBody.GetNext(0, "Focused")
        if (row < 1)
            return 0
        idx := Integer("0" . this._lvBody.GetText(row, 7))
        if (idx < 1 || idx > this._ses.Bodies.Length)
            return 0
        bod := this._ses.Bodies[idx]
        on := (this._lvBody.GetText(row, 6) = this._lang.Tr("settings.markOn"))
        if (bod.BodyId == this._lvBody.GetText(row, 1) && bod.FileName == this._lvBody.GetText(row, 3)
            && (bod.IsEnabled ? true : false) = on)
            return idx
        return 0
    }


    ; ★ 콜백은 반드시 .Call() 로 부른다. 속성에 담긴 함수를 메서드 문법으로 부르면
    ;   AHK v2 가 소유 객체를 첫 인자로 끼워 넣는다 (1.1.2 에서 나간 결함).
    ;   MGR-19 의 소스 검사가 이 규칙을 지킨다.
    _Note(text) {
        if IsObject(this._notify) {
            this._notify.Call(text)
            return
        }
        MsgBox(text, SettingsWindow.WindowTitle(this._version, this._lang), "Iconi")
    }

    _NeedSelection(text) {
        MsgBox(text, this._lang.Tr("settings.needSelectTitle"), "Iconi")
    }


    ; 본문 HTML 파일의 실제 경로. 있으면 그 경로를, 하나도 없으면 새로 만들 자리를
    ; 돌려준다. 설정 폴더를 모르거나 이름이 비면 "".
    ;
    ; ★ 엔진(BodyLoader)과 **같은 후보 목록**을 쓴다. 예전에는 여기만 bodies 폴더를
    ;   박아 두어서 둘이 다른 곳을 봤다. 옛 bodies.csv 에서 온
    ;   templates/emailBody01.html 같은 이름이면 설정 창은 설정 폴더 아래 bodies
    ;   안에서 그 이름을 찾는데, 그런 파일은 없다. 미리 보기 · HTML 직접 수정 ·
    ;   편집기로 열기 · 클립보드 본문 가져오기가 **전부** 빗나갔고, 오류 문구에는
    ;   구분자가 \ 와 / 로 섞여 보였다. 엔진은 두 자리를 다 보고 있었으므로
    ;   메일 자체는 제대로 나갔다 — 설정 창만 어긋나 있었다.
    _BodyFullPath(fileName) {
        cands := BodyTemplate.PathCandidates(this._dataDir, fileName)
        if (cands.Length = 0)
            return ""
        ; ★ 보통 파일만 받아들인다. body9.html 이라는 폴더가 있어도 본문 파일로 세지 않는다.
        for p in cands {
            if CsvStore.IsRegularFile(p)
                return p
        }
        ; 하나도 없으면 새로 만들 자리 - bodies\ 안이다 (NewFilePlace). 읽어오기 · 메뉴 적용이 만드는 자리와 같다.
        ;   ★ 1.5 까지 여기만 설정 폴더 바로 아래를 골라, 같은 본문의 파일이 두 자리에 생길 수 있었다.
        ;   그 자리에 같은 이름의 폴더가 있을 때만 앞 자리를 준다.
        place := BodyTemplate.NewFilePlace(this._dataDir, fileName)
        for p in [place, cands*] {
            if (FileExist(p) = "")
                return p
        }
        return place
    }

    _SelectedBodyFile() {
        if this._BlockedByNewBody()
            return ""
        bid := this._SelectedBodyId()
        if (bid = "") {
            this._NeedSelection(this._lang.Tr("settings.needBody"))
            return ""
        }
        bod := this._ses.Bodies[this._SelectedBodyIndex()]
        full := this._BodyFullPath(bod.FileName)
        if (full = "") {
            this._Note(this._lang.Tr("settings.noDataDir"))
            return ""
        }
        if !CsvStore.IsRegularFile(full) {
            this._Note(this._lang.Tr("settings.fileNotFound", full, this._lang.Tr("settings.btnImportClip")))
            return ""
        }
        return full
    }

    _PreviewBody() {
        full := this._SelectedBodyFile()
        if (full = "")
            return
        this._RunShell((sh) => sh.OpenPath(full, this._dataDir))
    }

    ; ==========================================================================
    ; ★★ 하던 일이 끝나지 않았으면 아무것도 바꾸지 않는다
    ;
    ;    끊긴 설정 적용이 남아 있으면 `.ot-state\pending.tsv` 가 있다. 그 상태에서
    ;    본문을 고치면 이런 일이 벌어진다:
    ;
    ;      복원이 표 네 장과 bodies\a.html 을 들여놓다가 bodies\b.html 에서 막힌다
    ;      (다른 프로그램이 그 파일을 쥐고 있었다). pending 과 준비물이 남는다
    ;      사용자가 그 창에서 a.html 을 고쳐 저장한다
    ;      그 스냅샷은 **고치기 전** 내용을 담고 있다
    ;      막혔던 핸들이 풀리고, 다시 켜면 복구가 준비물의 a.html 로 덮는다
    ;      -> 방금 고치신 글이 어디에도 없다
    ;
    ;    그래서 pending 이 있는 동안에는 **쓰는 길을 전부 닫는다.** 검토에서
    ;    짚은 자리다. 읽는 길(미리 보기)은 막지 않는다.
    ; ==========================================================================
    _BlockedByPending(what) {
        if !this._Changes().HasPending()
            return false
        ; what: 하지 못한 일의 이름 (화면 글자 - 호출하는 쪽이 현재 언어로 넘긴다)
        this._Note(this._lang.Tr("settings.pendingBlocked", String(what)
            , this._Changes().PendingPath()))
        return true
    }

    ; --------------------------------------------------------------------------
    ; HTML 직접 수정 (U-1)
    ;
    ; 금액 문구 한 줄 고치려고 메모장을 띄우고 저장하고 돌아오는 것은 번거롭다.
    ; 짧은 수정용 내장 편집기다. 저장은 원자적 쓰기를 거치고, 덮어쓰기 전에
    ; presets\_snapshots 에 디스크의 지금 설정을 한 벌 복사한다.
    ; 스크립트 실행은 없다 — 글자만 다룬다.
    ; --------------------------------------------------------------------------
    _EditBodyHtml() => this._Exclusive(() => this._DoEditBodyHtml())

    _DoEditBodyHtml() {
        if this._BlockedByNewBody()
            return
        idx := this._SelectedBodyIndex()
        if (idx < 1) {
            this._NeedSelection(this._lang.Tr("settings.editNeedBody"))
            return
        }
        bod := this._ses.Bodies[idx]
        own := this._BodyOwner(bod)
        bid := bod.BodyId
        full := this._BodyFullPath(bod.FileName)
        if (full = "") {
            this._Note(this._lang.Tr("settings.noDataDir"))
            return
        }

        cur := this._Changes().ReadBody(full)
        if (cur.Problem != "") {
            MsgBox(this._lang.Tr("settings.editReadFailed", cur.Problem)
                , this._lang.Tr("settings.btnEditHtml"), "Icon!")
            return
        }
        exists := cur.Exists
        text := cur.Text

        saved := false
        g := Gui("+Owner" . this._gui.Hwnd . " +Resize -MinimizeBox",
            this._lang.Tr("settings.editWinTitle", bid, bod.FileName))
        g.SetFont("s9", "Segoe UI")
        g.Add("Text", "x12 y10 w800 h18",
            exists ? full : this._lang.Tr("settings.editNewFile", full))
        g.SetFont("s10", "Consolas")
        ed := AskDialog._LongText(g, "x12 y32 w800 h420 Multi WantReturn WantTab +HScroll", text)
        g.SetFont("s8 c707070", "Segoe UI")
        g.Add("Text", "x12 y460 w800 h30",
            this._lang.Tr("settings.editFooter", exists ? this._lang.Tr("settings.editBackupNote") : ""
                , this._lang.Tr("settings.btnImportClip")))
        g.SetFont("s9 c000000", "Segoe UI")
        ok := g.Add("Button", "x612 y494 w100 h30", this._lang.Tr("settings.btnSave"))
        no := g.Add("Button", "x722 y494 w90 h30 +Default", this._lang.Tr("settings.btnCancel"))

        ; 쓰기에 실패하면 창을 닫지 않는다. 닫아 버리면 고친 글이 사라진다.
        ok.OnEvent("Click", (*) => (this._SaveBody(full, ed.Value, "", own)
            ? (saved := true, g.Destroy()) : 0))
        no.OnEvent("Click", (*) => g.Destroy())
        g.OnEvent("Close", (*) => g.Destroy())
        g.OnEvent("Escape", (*) => g.Destroy())

        AskDialog.WaitModal(this._gui, g, "w824 h536")

        if saved {
            ; 목록의 '파일' 칸과 상태 줄을 바로 새로 고친다 ("비어 있음" 표시가 남지 않게)
            this._RefreshBodyViews()
            this._Note(this._lang.Tr("settings.savedBody", full, this._lang.Tr("settings.previewWord")))
        }
    }

    ; 본문 파일이 바뀐 뒤 목록 · 미리 보기 · 상태 줄을 다시 그린다.
    _RefreshBodyViews() {
        try this.RefreshBodies()
        try this.RefreshStatus()
    }

    ; 본문을 디스크에 쓰는 **유일한 자리**는 SettingsChanges.WriteBody 다 ([HTML 직접 수정] 과
    ; [★ 클립보드에서 본문 가져오기] 가 함께 지난다 - 쓰기 직전에 pending 과 파일 존재를 다시 본다).
    ; 여기서는 묻는 것만 한다: 빈 글을 저장할지, 덮어쓰기 전 한 벌을 남기지 못했는데 그래도 쓸지.
    ; 돌려주는 것: 저장했는가 (아니면 창을 닫지 않는다 - 닫으면 고친 글이 사라진다).
    ; owner: 이 글의 주인인 본문 (표의 줄). 주면 쓰기 직전마다 그 본문이 아직 full 을 쓰는지 본다.
    _SaveBody(full, text, title := "", owner := "") {
        if (title = "")
            title := this._lang.Tr("settings.btnEditHtml")
        if this._BlockedByPending(title)
            return false
        if (Trim(text) = "") {
            if !this._Ask(this._lang.Tr("settings.emptyConfirm"), title, true)
                return false
        }
        res := this._WriteOwnBody(owner, full, text, false)
        if res.HasProp("Moved")
            return this._NoteBodyMoved(owner, full)
        ; 되돌릴 자리 없이 덮어써도 되는가 - **명시적 재승인.** 묻는 경고는 [아니요] 가 기본이다.
        if (!res.Ok && res.HasProp("NeedsApproval")) {
            if !this._Ask(this._lang.Tr("settings.snapFailed", res.Reason), title, true)
                return false
            res := this._WriteOwnBody(owner, full, text, true)
            if res.HasProp("Moved")
                return this._NoteBodyMoved(owner, full)
        }
        if !res.Ok {
            if res.HasProp("Blocked")
                this._BlockedByPending(title)
            else if res.HasProp("Appeared")
                this._Note(this._lang.Tr("settings.bodyAppeared", full))
            else
                MsgBox(this._lang.Tr("settings.writeFailed", res.Problem), title, "Icon!")
            return false
        }
        return true
    }

    ; ★ 편집 창 · 확인 창이 떠 있는 동안 트레이의 [설정 다시 읽기] 는 된다. 표에서 본문의 file_name 이 바뀌었으면 처음
    ;   알아 둔 파일은 이제 **다른 본문**의 것일 수 있고, 거기에 쓰면 남의 글을 덮는다 (20라운드). 쓰지 않고 말한다 -
    ;   고친 글은 편집 창에 그대로 있다.
    ;   꺼진 줄과 켜진 줄이 같은 body_id 를 쓸 수 있고, 꺼진 줄은 여럿일 수도 있다. 그래서 **고친 그 줄**을 찾는다: 같은 id ·
    ;   같은 켜짐인 줄 가운데 몇째였는지(owner.Nth, _BodyOwner)가 같은 줄이 여전히 full 을 써야 한다. 꺼진 두 줄의 파일을
    ;   맞바꾸면 full 은 이제 **다른 줄**의 것이다 (22라운드, 솔). 켜짐이 같은 줄이 없으면(켜고 끈 것이 바뀌었다) 같은 id 의
    ;   줄이 **하나뿐일 때만** 그 줄과 견준다 - 여럿이면 어느 것이 이 본문인지 알 수 없으니 쓰지 않는다 (21라운드, 솔).
    _BodyMoved(owner, full) {
        if !IsObject(owner)
            return false
        key := BodyTemplate.PathKey(full)
        nth := owner.HasProp("Nth") ? owner.Nth : 1
        same := [], all := []
        for bod in this._repo.OpenDraft().Bodies {
            if (StrCompare(Trim(bod.BodyId), Trim(owner.BodyId), false) != 0)
                continue
            all.Push(bod)
            if (bod.IsEnabled = owner.IsEnabled)
                same.Push(bod)
        }
        if (same.Length > 0)
            return !(nth >= 1 && nth <= same.Length && this._SameBodyRow(same[nth], owner, key))
        return !(all.Length = 1 && this._SameBodyRow(all[1], owner, key))
    }

    ; 그 자리의 줄이 고친 그 줄인가: 파일이 같고, 이름 · 설명도 편집을 시작할 때와 같다. 표에는 줄의 열쇠가 없다 - 같은 id ·
    ;   파일을 쓰는 앞줄을 지우면 뒷줄이 그 자리로 올라온다 (24라운드, 솔). 이름 · 설명까지 같으면 가를 수 없는 같은 줄이다.
    _SameBodyRow(bod, owner, key) {
        if (BodyTemplate.PathKey(this._BodyFullPath(bod.FileName)) != key)
            return false
        ; 글자 그대로 견준다 (!==) - PL 과 pl 은 다른 줄이다 (25라운드, 솔)
        if (owner.HasProp("Name") && bod.Name !== owner.Name)
            return false
        if (owner.HasProp("Description") && bod.Description !== owner.Description)
            return false
        return true
    }

    ; 고친 글의 주인: id · 켜짐 · 같은 id 와 같은 켜짐인 줄 가운데 몇째인지 (편집을 시작할 때 잡아 둔다 - _BodyMoved 가 견준다)
    _BodyOwner(bod) {
        nth := 0
        for b in this._ses.Bodies {
            if (StrCompare(Trim(b.BodyId), Trim(bod.BodyId), false) = 0 && b.IsEnabled = bod.IsEnabled)
                nth += 1
            if (b == bod)
                break
        }
        return { BodyId: bod.BodyId, IsEnabled: bod.IsEnabled, Nth: nth, Name: bod.Name, Description: bod.Description }
    }

    _NoteBodyMoved(owner, full) {
        this._Note(this._lang.Tr("settings.bodyMoved", owner.BodyId, full))
        return false
    }

    ; ★ 본문이 아직 full 을 쓰는지 보는 것부터 파일을 바꾸기까지 트레이의 [설정 다시 읽기] 를 받지 않는다 (_WhileApplying).
    ;   쓰기 전 자동 백업을 뜨는 동안 다시 읽기가 끼어들면, 방금 본 연결이 바뀐 뒤에 남의 파일을 덮는다 (21라운드, 솔).
    ;   본문이 옮겨졌으면 { Ok: false, Moved: true } - 알리는 것은 부른 쪽이 한다 (이 동안 창을 띄우지 않는다).
    _WriteOwnBody(owner, full, text, allowUnbacked) {
        return this._WhileApplying(() => this._BodyMoved(owner, full)
            ? { Ok: false, Moved: true }
            : this._Changes().WriteBody(full, text, allowUnbacked))
    }

    _OpenDataDir() {
        if (this._dataDir = "" || !DirExist(this._dataDir)) {
            this._Note(this._lang.Tr("settings.noDataDirFound"))
            return
        }
        this._RunShell((sh) => sh.OpenPath(this._dataDir, this._dataDir))
    }

    _RunShell(job) {
        if (!IsObject(this._shell)) {
            this._Note(this._lang.Tr("settings.shellNone"))
            return
        }
        try {
            job.Call(this._shell)
        } catch as err {
            MsgBox(this._lang.Tr("settings.shellFailed", this._lang.ErrText(err)),
                SettingsWindow.WindowTitle(this._version, this._lang), "Icon!")
        }
    }

    ; [★ 클립보드에서 본문 가져오기] 의 확인 창에 보여줄 글. 순수 함수 (시험이 직접 부른다).
    ;
    ; 구성 (1.4.2, 사장님과 정했다) - 읽기 쉬운 것이 위, 확인용 원문이 아래:
    ;   어느 본문 · 파일 · 백업 · 걸러낸 것
    ;   ① 지금 본문 (글자만)   ② 바뀔 본문 (글자만)
    ;   ③ 지금 HTML (파일 그대로)   ④ 저장될 HTML (걸러낸 뒤, 실제로 저장되는 그대로)
    ;
    ; HTML 은 보통 한 줄로 길게 온다. HtmlTidy.Readable 이 **보여주기만** 줄을 바꾼다.
    ;   currentHtml : 지금 파일 내용 ("" 이면 새 파일이거나 읽지 못했다 - currentNote 가 말한다)
    ;   saveDoc     : 실제로 저장될 문서 (걸러낸 HTML + 머리)
    ;   removed     : HtmlTidy.Clean 의 결과 (걸러낸 개수)
    ;   textOnly    : 클립보드에 서식 없이 글자만 있어서 HtmlTidy.FromText 로 바꾼 것인가
    static ImportPreviewText(bid, name, full, exists, currentHtml, saveDoc, removed, currentNote := "", textOnly := false, useLang := 0) {
        tr := SettingsWindow.PickLang(useLang)
        rule := "━━━━━━━━━━━━━━━━━━━━"
        gone := IsObject(removed) ? HtmlTidy.RemovedText(removed, tr) : ""
        head := (exists ? tr.Tr("settings.impHeadOverwrite", bid, name) : tr.Tr("settings.impHeadCreate", bid, name))
            . tr.Tr("settings.impFile", full)
            . (exists ? tr.Tr("settings.impBackup") : "")
            . (textOnly
                ? tr.Tr("settings.impTextOnly")
                : tr.Tr("settings.impRemoved", gone = "" ? tr.Tr("settings.impRemovedNone")
                    : gone . tr.Tr("settings.impRemovedSuffix")))
            . tr.Tr("settings.impReadable")

        newFile := tr.Tr("settings.impNewFile")
        curText := exists ? (currentNote != "" ? currentNote : HtmlTidy.ToText(currentHtml)) : newFile
        curHtml := exists ? (currentNote != "" ? currentNote : HtmlTidy.Readable(currentHtml)) : newFile

        return head
            . "`n`n" . rule . " " . tr.Tr("settings.impSec1") . " " . rule . "`n" . curText
            . "`n`n" . rule . " " . tr.Tr("settings.impSec2") . " " . rule . "`n" . HtmlTidy.ToText(saveDoc)
            . "`n`n" . rule . " " . tr.Tr("settings.impSec3") . " " . rule . "`n" . curHtml
            . "`n`n" . rule . " " . tr.Tr("settings.impSec4") . " " . rule . "`n" . HtmlTidy.Readable(saveDoc)
    }

    ; 클립보드의 내용을 본문 HTML 파일로 저장한다. 가장 많이 쓰는 길.
    ; Outlook 서식이 있으면 그대로, 없으면 글자만 (줄바꿈만 남는다).
    _ImportBodyFromClipboard() => this._Exclusive(() => this._DoImportBodyFromClipboard())

    _DoImportBodyFromClipboard() {
        ; ★ 쓰기 직전에도 SettingsChanges.WriteBody 가 한 번 더 막지만, 여기서 먼저 막는다.
        ;   복사해 오고 덮어쓸지 답하신 **뒤에** 거절당하면 헛일이 된다.
        if this._BlockedByPending(this._lang.Tr("settings.importTitle"))
            return
        if this._BlockedByNewBody()
            return
        ; ★ 고른 줄은 **여기서 한 번** 정한다. 클립보드를 읽는 사이 다른 줄을 고르면, 다시 읽은 줄과 섞여 확인 창에 A 의
        ;   id 와 B 의 이름 · 파일이 나오고 B 에 썼다 (25라운드, 솔).
        idx := this._SelectedBodyIndex()
        if (idx < 1) {
            this._NeedSelection(this._lang.Tr("settings.impNeedBody"))
            return
        }
        bod := this._ses.Bodies[idx]
        own := this._BodyOwner(bod)
        bid := bod.BodyId
        if (!IsObject(this._clip)) {
            this._Note(this._lang.Tr("settings.impNoClip"))
            return
        }

        html := ""
        try {
            html := this._clip.GetHtmlFragment()
        } catch as err {
            this._Note(this._lang.Tr("settings.impClipFailed", this._lang.ErrText(err)))
            return
        }
        ; ★ 서식이 없으면 글자만이라도 가져온다 (1.5). 메모장 · 웹 · 엑셀에서 복사한 글은
        ;   HTML 이 없다. 줄바꿈만 살려 HtmlTidy.FromText 가 문서로 바꾸고, 같은 확인 창 · 백업 ·
        ;   쓰기 길을 지난다.
        plain := ""
        if (Trim(html) = "") {
            try plain := this._clip.GetText()
            if (Trim(plain, " `t`r`n") = "") {
                this._Note(this._lang.Tr("settings.impClipEmpty"))
                return
            }
        }

        full := this._BodyFullPath(bod.FileName)
        if (full = "") {
            this._Note(this._lang.Tr("settings.noDataDir"))
            return
        }

        ; 저장할 문서 (걸러내기 · 머리 붙이기는 SettingsChanges 가 한다)
        prep := this._Changes().PrepareClipboardBody(html, plain)
        doc := prep.Doc
        tidy := prep.Tidy

        ; 지금 파일. 인코딩이 확실하지 않으면 읽지 않는다 - 보여주지 못한다고 말하고 넘어간다
        ; (덮어쓰기는 할 수 있다. 덮어쓰기 전에 자동 백업이 그 파일을 그대로 남긴다).
        cur := this._Changes().ReadBody(full)
        exists := cur.Exists
        currentHtml := cur.Text
        currentNote := (cur.Problem != "") ? this._lang.Tr("settings.impCurUnreadable", cur.Problem) : ""

        ; ★ 무엇이 무엇으로 바뀌는지 **전과 후를** 보여주고 묻는다 (1.4.2, 사장님 제안).
        ;   전에는 파일 이름과 글자 수만 보여줘서, 클립보드에 무엇이 들어 있는지 모르는 채로
        ;   [예] 를 눌러야 했다. 긴 글을 자르지 않는 창(_AskLongConfirm, 기본 [아니오])을
        ;   크게 띄운다.
        if !this._AskLongConfirm(this._lang.Tr("settings.importTitle")
            , SettingsWindow.ImportPreviewText(bid, bod.Name, full, exists, currentHtml, doc, tidy, currentNote, prep.TextOnly, this._lang)
            , 940, 560)
            return

        ; ★★ **[HTML 직접 수정] 과 같은 쓰기 길(_SaveBody -> SettingsChanges.WriteBody)을 지난다.** 전에는
        ;    여기서 폴더 만들기·스냅샷·원자적 쓰기를 **똑같이 베껴** 갖고 있었고, 그래서 pending
        ;    관문만 빠져 있었다. 같은 일을 두 벌 적어 두면 한쪽에만 생긴 관문은 반드시 빠진다.
        if !this._SaveBody(full, doc, this._lang.Tr("settings.importTitle"), own)
            return
        this._RefreshBodyViews()
        this._Note(this._lang.Tr("settings.savedBody", full, this._lang.Tr("settings.previewWord")))
    }

    ; ==========================================================================
    ; 탭 4 동작: 이 PC 설정
    ; ==========================================================================

    ; 컨트롤의 값을 SettingsStore 에 넣고 파일에 쓴다.
    ; ★ 하나라도 거부되면 **아무것도 저장하지 않는다.** 반쯤 적용된 설정으로
    ;   Outlook 에 키를 보내는 것이 가장 위험하다. 그래서 먼저 사본에 전부 넣어 본다.
    ; letGo: 닫는 길에서 메뉴 편집을 버려도 된다고 이미 답했다 - 다시 시작을 물을 때 또 말하지 않는다
    _SaveSettings(letGo := false) {
        if !IsObject(this._settings) {
            this._Note(this._lang.Tr("settings.notEditable"))
            return
        }

        wanted := Map()
        wanted.CaseSense := "Off"
        wanted["ForwardKey"] := SettingsWindow.KeyFromLabel(this._setCtrls["ForwardKey"].Text)
        wanted["TimingPreset"] := Trim(this._setCtrls["TimingPreset"].Text)
        wanted["CcToBodyTabs"] := Trim(this._setCtrls["CcToBodyTabs"].Text)
        wanted["RestoreClipboard"] := this._setCtrls["RestoreClipboard"].Value ? "1" : "0"
        if IsObject(this._langDD)
            wanted["Language"] := this._LangValue()
        langBefore := I18n.Normalize(this._settings.Get("Language"))

        ; Custom 일 때만 타이밍 숫자를 받는다. 다른 프리셋에서는 화면 숫자가
        ; 프리셋 값이므로 그것을 [Timing] 에 베껴 쓰면 Custom 으로 바꿀 때 혼란스럽다.
        if (StrLower(wanted["TimingPreset"]) = "custom") {
            for key in SettingsStore.TimingKeys
                wanted[key] := Trim(this._setCtrls[key].Text)
        }

        ; 1단계: 전부 검증한다 (SettingsStore.Set 이 잘못된 값을 던진다)
        bad := []
        probe := SettingsStore(":memory:")
        for key, val in wanted {
            try {
                probe.Set(key, val)
            } catch as err {
                bad.Push(this._lang.ErrText(err))
            }
        }
        if (bad.Length > 0) {
            body := this._lang.Tr("settings.saveRefused")
            for line in bad
                body .= "  - " . line . "`n"
            MsgBox(body, this._lang.Tr("settings.btnSaveSettings"), "Icon!")
            return
        }

        ; 2단계: 실제 저장소에 넣고 파일에 쓴다.
        ; ★ 쓰다 실패하면 메모리 값을 되돌린다. ComposeAdapter 가 이 객체를 그대로
        ;   읽으므로, 파일에는 없는 값으로 다음 전달이 돌면 안 된다. 화면은 그대로
        ;   두어 고친 값(저장 안 됨)이 남는다.
        previous := Map()
        for key, val in wanted
            previous[key] := this._settings.Get(key)
        try {
            for key, val in wanted
                this._settings.Set(key, val)
            this._settings.Save()
        } catch as err {
            for key, old in previous {
                try this._settings.Set(key, old)
            }
            this._Note(this._lang.Tr("settings.saveFailed", this._lang.ErrText(err)))
            return
        }

        this.RefreshSettingsTab()
        ; 화면 언어가 바뀌었으면 [저장했습니다] 알림 대신 지금 다시 시작할지 묻는다 (바뀐 언어는 다시 시작해야 보인다)
        if (wanted.Has("Language") && I18n.Normalize(wanted["Language"]) != langBefore) {
            ; 다시 시작할 수 없는 창(단독 설정 창 등)에서는 묻지 않고 다음 실행 때 바뀐다고만 알린다
            if !IsObject(this._onRestart) {
                this._Note(this._lang.Tr("settings.langNextStart"))
                return
            }
            ; 다시 시작하면 메뉴 편집 사본도 사라진다 - 같은 물음에서 함께 말하고, 그때는 [아니요] 가 기본이다
            edits := !letGo && this.HasUnappliedEdits()
            if this._Ask(this._lang.Tr("settings.langRestartAsk") . (edits ? this._lang.Tr("settings.discardOnRestart") : "")
                , this._lang.Tr("settings.btnSaveSettings"), edits)
                this._onRestart.Call()
            return
        }
        this._Note(this._lang.Tr("settings.savedSettings"))
    }

    _ResetSettings() {
        if !IsObject(this._settings)
            return
        if !this._Ask(this._lang.Tr("settings.resetConfirm", this._lang.Tr("settings.btnSaveSettings")),
            this._lang.Tr("settings.btnReset"), true)
            return

        for item in SettingsStore.Schema {
            if (item.key = "ForwardKey") {
                this._SetCtrlValue("ForwardKey", SettingsWindow.KeyLabel(item.default))
                continue
            }
            if (item.key = "RestoreClipboard") {
                if this._setCtrls.Has("RestoreClipboard")
                    this._setCtrls["RestoreClipboard"].Value := item.default ? 1 : 0
                continue
            }
            this._SetCtrlValue(item.key, String(item.default))
        }
        this._ApplyPresetLock()
        this._UpdateSaveButton()
        this._Note(this._lang.Tr("settings.resetDone", this._lang.Tr("settings.btnSaveSettings")))
    }

    ; (1.4.1 에 [Tab 이동 테스트] 를 지웠다. 본문까지의 Tab 횟수 하나로 충분하다 -
    ;  본문이 다른 칸에 들어가면 ⑤의 횟수를 하나 늘리거나 줄인다.)

    ; 설정을 바꾸는 일(발행 · 되돌리기)의 판단과 순서와 파일 일은 app\SettingsChanges.ahk 가 한다.
    ; 자동 스냅샷(덮어쓰기 직전에 디스크의 것을 한 벌 남기기)은 app\SettingsSnapshots.ahk 가 한다.
    ; 여기서는 묻고(승인) · 결과를 말하고 · 화면을 새로 고치는 것만 한다.
    _Changes() {
        ; (상태가 없다 - 부를 때마다 만든다. 시험이 _publisher · _workbook 을 나중에 바꿔도 따라온다)
        return SettingsChanges({ Repo: this._repo, DataDir: this._dataDir, Version: this._version
            , Lang: this._lang, Publisher: this._publisher, Workbook: this._workbook, Running: this._running })
    }

    ; 설정 폴더를 읽고 쓰는 일(엑셀 · 되돌리기 · 본문 저장 · 설정 저장)은 한 번에 하나만 하고, 그동안 창을 닫지 않는다.
    ; ★ 되돌리는 도중에 본문 편집 창을 열어 저장하면, 되돌리기가 이어지면서 방금 저장한 글을 덮어쓴다. 백업에도
    ;   저장하기 전 글만 있어 되찾을 수 없다 (15라운드).
    ; ★ 하는 중에도 창의 X 는 눌린다 (AHK 는 일하는 도중에 다른 이벤트를 끼워 넣는다). 그때 창을 없애면 기록은 됐는데
    ;   전달 기능에 알리지 못하거나(14라운드), 전달 기능 없이 이 창만 켜진 앱은 **기록하다 말고 꺼진다.**
    ;   닫으려 한 것은 기억했다가 일이 끝나면 닫는다.
    _Exclusive(work) {
        if this._inWork {
            this.ShowBusy()
            return
        }
        this._CommitEdits()              ; 고치던 칸은 일을 시작하기 전에 확정한다 - 하는 도중에 사본이 바뀌지 않게
        this._inWork := true
        this._closeWanted := false
        this._reloadWanted := false
        failure := 0
        try
            work.Call()
        catch Any as err
            failure := err
        this._inWork := false
        this._ShowWaitingReload()      ; (닫기를 취소할 수도 있으므로 닫으려 했어도 그린다)
        ; ★ 일이 오류로 끝나도 닫으려 한 것은 지킨다 (17라운드). 닫으면 앱까지 끝날 수 있으므로 오류를 먼저 말한다.
        if (this._closeWanted && this.IsOpen) {
            if IsObject(failure)
                this._Note(this._lang.ErrText(failure))
            if this.IsOpen
                this._OnClose()
            return
        }
        if (failure !== 0)
            throw failure
    }


    ; 스냅샷이 쌓이는 폴더를 연다. 지우는 화면을 만들지 않는다 -
    ; 무엇을 지우는지 눈으로 보면서 지우는 쪽이 안전하고, 버튼도 하나 덜 늘어난다.
    _OpenSnapshotsFolder() {
        dir := AppPaths.SnapshotsDir(this._dataDir)
        if (dir = "") {
            this._Note(this._lang.Tr("settings.noDataDir"))
            return
        }
        if !DirExist(dir) {
            this._Note(this._lang.Tr("settings.backupNone", dir))
            return
        }
        this._RunShell((sh) => sh.OpenPath(dir, this._dataDir))
    }


    ; 긴 글을 보여주고 예/아니오를 받는다. MsgBox 는 긴 목록을 자르므로 창을 쓴다.
    ; 테스트는 _confirm 을 주입해 창 없이 답한다 (MGR-22).
    ; w · h 는 글 칸의 크기다 (기본 740 x 400). 서식 가져오기처럼 길면 키워서 부른다.
    _AskLongConfirm(title, body, w := 740, h := 400) {
        if IsObject(this._confirm)
            return this._confirm.Call(body, title) ? true : false
        ; 창은 ui\AskDialog.ahk 가 띄운다 (처음 초점 · Enter · Esc 는 [아니오]).
        return AskDialog.LongConfirm(this._gui, title, body, this._lang.Tr("settings.askYes"), this._lang.Tr("settings.askNo"), w, h)
    }


    _ShowValidation() {
        res := ""
        try {
            res := this._ses.Validate(this._lang)
        } catch as err {
            MsgBox(this._lang.Tr("settings.valCrashed", this._lang.ErrText(err)), this._lang.Tr("settings.btnValidate"), "Icon!")
            return
        }
        ; 보이는 글자가 없는 본문은 오류가 아니라 경고다 (전달은 되지만 붙여넣을 글이 없다)
        for bid in this._EmptyBodyIds()
            res.AddWarning(this._lang.Tr("settings.valEmptyItem", bid), this._lang.Tr("settings.valEmptyMsg")
                , this._lang.Tr("settings.valEmptyHint"))
        if (res.Errors.Length = 0 && res.Warnings.Length = 0) {
            this._Note(this._lang.Tr("settings.valOk"))
            return
        }
        body := ""
        if (res.Errors.Length > 0) {
            body .= this._lang.Tr("settings.valErrorsHead") . "`n"
            for e in res.Errors
                body .= "  - " . e . "`n"
            body .= "`n"
        }
        if (res.Warnings.Length > 0) {
            body .= this._lang.Tr("settings.valWarnHead") . "`n"
            for w in res.Warnings
                body .= "  - " . w . "`n"
        }
        this._ShowText(this._lang.Tr("settings.valTitle"), body)
    }



    ; 예/아니요 질문. 테스트는 _confirm 을 주입해 창 없이 답한다.
    ; ★ 콜백은 반드시 .Call() 로 부른다 (1.1.2 에서 나간 결함).
    ;
    ; defaultNo: [아니요] 에 기본 단추를 둔다. **되돌릴 수 있는 답이 기본**이어야
    ;   하는 물음에 쓴다. 그물이 없는 채로 덮어쓸지 묻는 자리에서 엔터 한 번에
    ;   덮어써지면 안 된다.
    _Ask(text, title, defaultNo := false) {
        if IsObject(this._confirm)
            return this._confirm.Call(text, title) ? true : false
        ; ★ MsgBox 의 예/아니요 는 Windows 언어를 따라 글(안내문)의 [예]/[아니요] 와 어긋난다 (Language=pl 인데
        ;   영어 Windows 인 경우). 그래서 번역한 단추를 가진 창을 쓴다. 기본 단추는 defaultNo 로 정한다.
        return (this._AskButtons(text, title, AskDialog.YesNoLabels(this._lang), defaultNo ? 2 : 1, 2) = 1)
    }

    ; 번역한 단추를 가진 질문 창 (모달). 돌려주는 값은 누른 단추의 번호(1부터).
    ;   defaultIdx : 처음 초점 · Enter 가 누르는 단추
    ;   cancelIdx  : Esc · X 로 닫으면 돌려줄 번호
    ;   테스트는 _choose 를 주입해 창 없이 번호를 고른다 (Esc · X 를 흉내 내려면 cancelIdx 를 돌려준다).
    ;
    ; 창 · 잠금 · 긴 글 처리는 ui\AskDialog.ahk 가 한다 (조립 루트 · 정보/업데이트 창과 같은 창).
    ; ★ 주인 창은 **지금 앞에 있는 이 앱의 창**이다 (HTML 편집 창에서 물으면 편집 창), 없으면 설정 창.
    _AskButtons(text, title, labels, defaultIdx := 1, cancelIdx := 0) {
        if IsObject(this._choose)
            return this._choose.Call(text, title, labels, defaultIdx, cancelIdx)
        return AskDialog.Show(text, title, labels, defaultIdx, cancelIdx, this._DialogOwner())
    }

    ; 질문 창의 주인 (위치 · 앞뒤 순서): 앞에 있는 창이 이 앱의 창이면 그 창, 아니면 설정 창 (없으면 0).
    _DialogOwner() {
        activeHwnd := AskDialog.ActiveAppWindow()
        if activeHwnd
            return activeHwnd
        return IsObject(this._gui) ? this._gui.Hwnd : 0
    }


    ; 목록에서 하나 고르게 한다. 고른 번호(1부터) 또는 취소면 0.
    ; 되돌릴 백업을 고를 때 쓴다. 창은 ui\AskDialog.ahk 가 띄운다. 시험은 _pick 을 주입해 창 없이 답한다
    ; ((title, prompt, items, preselect) -> 번호, 취소면 0).
    _AskChoice(title, prompt, items, preselect := 1) {
        if IsObject(this._pick)
            return this._pick.Call(title, prompt, items, preselect)
        return AskDialog.Pick(this._gui, title, prompt, items, preselect
            , this._lang.Tr("settings.btnOk"), this._lang.Tr("settings.btnCancel"))
    }

    ; ==========================================================================
    ; 통합문서 - 이 판에서 표를 고치는 유일한 길
    ; ==========================================================================

    ; 통합문서를 열어 준다. 없으면 **지금 설정으로 만들어** 준다.
    ;
    ; ★ 시작할 때 조용히 만들지 않는다. 그러면 사용자가 모르는 사이에 "원본" 이
    ;   하나 더 생기고, 그 뒤에 앱에서 무엇을 고치면 둘이 어긋난다. 처음 누르실 때
    ;   확인을 받고 만든다.
    _EditInExcel() => this._Exclusive(() => this._DoEditInExcel())

    _DoEditInExcel() {
        if this._BlockedByPending(this._lang.Tr("settings.argOpenWorkbook"))
            return
        if !this._AdoptLegacyWorkbook(this._lang.Tr("settings.btnEditExcel"))
            return
        path := this._Changes().WorkbookPath()
        if (path = "") {
            this._Note(this._lang.Tr("settings.noDataDirFound"))
            return
        }

        if (FileExist(path) = "") {
            if !this._Ask(this._lang.Tr("settings.excelCreate", path, this._lang.Tr("settings.btnImportExcel")),
                this._lang.Tr("settings.btnEditExcel"))
                return
            res := this._Changes().CreateWorkbook(path)
            if !res.Ok {
                this._Note(res.Problem)
                return
            }
        }

        this._Note(this._lang.Tr("settings.excelOpening", path, this._lang.Tr("settings.btnImportExcel")))
        this._RunShell((sh) => sh.OpenSpreadsheet(path, this._dataDir))
    }

    ; 1.3.0 이 만든 "설정.xlsx" 만 있고 "AppSetting.xlsx" 가 없으면, 이름을 바꿔 계속
    ; 쓰자고 묻는다. 계속 가도 되면 true.
    ;
    ; ★ 묻지 않고 넘어가면 두 가지 중 하나가 된다 - [편집하기] 는 지금 설정으로
    ;   **새 원본을 하나 더** 만들고(옛 것에 고쳐 둔 것은 거기 남는다), [읽어오기] 는
    ;   "통합문서가 없다" 고 한다. 어느 쪽도 사용자가 고쳐 둔 것을 찾아 주지 않는다.
    ; ★ [아니요] 면 아무것도 하지 않고 멈춘다. 새로 만들지도 않는다.
    _AdoptLegacyWorkbook(title) {
        legacy := this._Changes().LegacyWorkbookPath()
        if (legacy = "")
            return true
        if !this._Ask(this._lang.Tr("settings.legacyAsk", legacy, WorkbookService.FileName), title)
            return false
        res := this._Changes().AdoptLegacyWorkbook()
        if !res.Ok {
            this._Note(res.Problem)
            return false
        }
        return true
    }

    ; 통합문서를 읽어 **검증 -> 차이 -> 승인 -> 발행** 한 걸음으로 끝낸다.
    ; 들여놓으면 편집 사본을 새로 만든다 - 적용하지 않은 편집이 있으면 먼저 묻는다.
    _ImportFromExcel() => this._Exclusive(() => this.ConfirmDiscard(this._lang.Tr("settings.btnImportExcel")) ? this._DoImportFromExcel() : 0)

    _DoImportFromExcel(canRetry := true) {
        if this._BlockedByPending(this._lang.Tr("settings.argRead"))
            return
        if !this._AdoptLegacyWorkbook(this._lang.Tr("settings.btnImportExcel"))
            return
        got := this._Changes().ReadCandidate()
        if this._closeWanted             ; 읽는 사이 닫으려 했다 - 묻지 않고 그만둔다 (아직 아무것도 바꾸지 않았다)
            return
        if !got.Ok {
            this._Note(got.Problem)
            return
        }

        ; ★ HTML 파일이 없는 본문은 **빈 본문 파일을 만들어 주겠다고 묻는다** (1.5). 파일은 **받아들이신
        ;   뒤에** 만든다 (SettingsChanges.ApplyImport) - 차이 확인에서 [아니오] 하면 아무것도 남지 않는다.
        ;   [아니오] 면 검사가 전과 같은 문구로 거절한다.
        createMissing := false
        if (got.Missing.Length > 0) {
            list := ""
            for m in got.Missing
                list .= (list = "" ? "" : ", ") . m.BodyId . " (" . m.FileName . ")"
            createMissing := this._Ask(this._lang.Tr("settings.missingAsk", got.Missing.Length, list)
                , this._lang.Tr("settings.btnImportExcel"))
        }

        ; 거절 검사 + 차이. ★ 검사나 차이 계산이 실패하면 멈춘다 (닫히는 쪽으로 실패).
        plan := this._Changes().PlanImport(got, createMissing)
        if this._closeWanted             ; 위의 질문이나 계산 사이에 닫으려 했다 - 승인을 묻지 않고 그만둔다
            return
        if !plan.Ok {
            this._Note(plan.Problem)
            return
        }

        if (plan.Same && !plan.ToCreate.Length) {
            res := this._WhileApplying(() => this._Changes().ApplyImport(plan))
            if (!res.Ok && this._RetryChangedWorkbook(plan, canRetry))
                return
            try this.RefreshStatus()
            this._Note(res.Ok ? this._lang.Tr("settings.same") : res.Problem)
            return
        }
        shown := this._ImportConfirmText(plan)
        if !this._AskLongConfirm(this._lang.Tr("settings.btnImportExcel"), shown)
            return
        res := this._WhileApplying(() => this._ApplyApprovedImport(got, createMissing, shown, plan))
        if !IsObject(res) {
            this._Note(this._lang.Tr("settings.changedMeanwhile"))
            return
        }
        if (!res.Ok && this._RetryChangedWorkbook(plan, canRetry))
            return
        if !res.Ok && !res.HasProp("Publish") {
            this._Note(res.Problem)
            return
        }
        if (res.Ok && plan.Same && res.Created)
            res.Publish.Created := res.Created
        this._ShowPublished(res.Publish)
    }

    ; ★ 승인 창이 떠 있는 동안 트레이의 [다시 읽기] 로 지금 설정이 바뀔 수 있다. 승인하신 글이 지금도 맞을 때만 적용한다.
    ;   돌려주는 것: ApplyImport 의 결과, 글이 더는 맞지 않으면 "" (아무것도 바꾸지 않았다).
    ; 이전 동의는 버리고 새 파일의 차이를 다시 보여 준다. 계속 바뀌면 반복하지 않는다.
    _RetryChangedWorkbook(plan, canRetry) {
        if (!canRetry || this._closeWanted || this._Changes().HasPending() || SettingsChanges.WorkbookMatches(plan))
            return false
        this._Note(this._lang.Tr("settings.workbookRetry"))
        if !this._closeWanted
            this._DoImportFromExcel(false)
        return true
    }

    _ApplyApprovedImport(got, createMissing, shown, approved) {
        plan := this._Changes().PlanImport(got, createMissing)
        if (!plan.Ok || !SettingsChanges.SameApproval(approved, plan) || this._ImportConfirmText(plan) !== shown)
            return ""
        return this._Changes().ApplyImport(approved)
    }

    ; 되돌리기도 같다.
    _ApplyApprovedRestore(snapshotDir, shown, approved) {
        plan := this._Changes().PlanRestore(snapshotDir)
        if (!plan.Ok || !plan.HasChanges || !SettingsChanges.SameApproval(approved, plan)
            || SnapshotRestore.Summary(plan, this._lang) !== shown)
            return ""
        return this._Changes().Restore(approved, snapshotDir)
    }

    ; 승인을 다시 견주는 것부터 기록이 끝날 때까지. 그 사이 트레이에서 다시 읽으면 견준 설정과 바뀌는 설정이 달라져,
    ;   승인 글에 없던 받는 사람 변화가 생긴다 (18라운드) - ReloadEngine 이 이 값을 보고 받지 않는다.
    _WhileApplying(work) {
        was := this.IsApplying
        this.IsApplying := true
        try {
            result := work.Call()
            if (IsObject(result) && result.Ok && (result.HasProp("Activated")
                || (result.HasProp("Published") && result.Published)))
                this.ActivationRequired := true
            return result
        } finally
            this.IsApplying := was
    }

    ; 차이 확인 창에 보여줄 글 (무엇이 달라지는지 · 의심스러운 것 · 경고 · 받아들이면 어떻게 되는지).
    _ImportConfirmText(plan) => this._ConfirmText(plan, this._lang.Tr("settings.readOk"))
    _ConfirmText(plan, body) {
        diff := plan.Diff
        if IsObject(diff) {
            body .= diff.Summary . "`n`n"
            for line in diff.Lines
                body .= line . "`n"
            for f in diff.Flags
                body .= this._lang.Tr("settings.suspicious", f)
        }
        if (plan.HasProp("FilesDiffer") && plan.FilesDiffer)
            body .= "`n" . this._lang.Tr("wb.filesDiffer") . "`n"
        if (plan.HasProp("FilesAhead") && plan.FilesAhead)
            body .= "`n" . this._lang.Tr("wb.filesAhead") . "`n"
        if (plan.HasProp("Retry") && plan.Retry)
            body .= "`n" . this._lang.Tr("wb.retryStart") . "`n"
        for w in plan.Warnings
            body .= "`n★ " . w
        body .= this._lang.Tr("settings.acceptNote", this._lang.Tr("settings.restoreLabel")
            , Trim(this._lang.Tr("settings.tabGeneral")))
        return body
    }

    ; 자동 백업 한 벌로 되돌린다. 표와 본문을 **한 묶음**으로 본다.
    ; (안에서는 여전히 snapshot 이라고 부른다 - 폴더 이름 presets\_snapshots 도 그대로다.
    ;  화면에 나오는 말만 "자동 백업" 이다. 1.4.1)
    _RestoreSnapshot() => this._Exclusive(() => this.ConfirmDiscard(this._lang.Tr("settings.restoreLabel")) ? this._DoRestoreSnapshot() : 0)

    _DoRestoreSnapshot() {
        restoreLabel := this._lang.Tr("settings.restoreLabel")
        if this._BlockedByPending(this._lang.Tr("settings.argRestore"))
            return
        sets := this._Changes().ListBackups()
        if (sets.Length = 0) {
            this._Note(this._lang.Tr("settings.restoreNone"))
            return
        }

        labels := []
        for one in sets
            labels.Push(SettingsWindow.StampText(one.Stamp, this._lang))
        pick := this._AskChoice(restoreLabel, this._lang.Tr("settings.restorePick"), labels, 1)
        if (pick = 0 || this._closeWanted)
            return

        plan := this._Changes().PlanRestore(sets[pick].Path)
        if this._closeWanted             ; 백업과 비교하는 사이 닫으려 했다 - 묻지 않고 그만둔다
            return
        if !plan.Ok {
            this._Note(plan.Problem)
            return
        }
        if !plan.HasChanges {
            this._Note(this._lang.Tr("settings.restoreSame"))
            return
        }

        shown := SnapshotRestore.Summary(plan, this._lang)
        if !this._AskLongConfirm(restoreLabel
            , this._lang.Tr("settings.restoreConfirm", SettingsWindow.StampText(sets[pick].Stamp, this._lang), shown))
            return
        res := this._WhileApplying(() => this._ApplyApprovedRestore(sets[pick].Path, shown, plan))
        if !IsObject(res) {
            this._Note(this._lang.Tr("settings.changedMeanwhile"))
            return
        }
        this._ShowPublished(res)
    }

    ; ==========================================================================
    ; 발행 결과를 화면에 반영한다 - 두 길(읽어오기 · 되돌리기)이 같은 함수를 지난다
    ;
    ; 기록(pending -> 교체 -> applied -> 정리)과 저장소 다시 읽기는 SettingsChanges.Publish 가 끝냈다.
    ; 여기서는 결과를 받아 화면을 갈아 끼우고, OnApplied 를 부르고, 사람에게 말한다.
    ; 돌려주는 것: 기록이 됐는가 (갈아 끼우기가 실패했어도 기록은 됐으므로 true).
    ; ==========================================================================
    _ShowPublished(res) {
        if !res.Ok {
            this._Note(res.Problem)
            return false
        }

        ; ★ 기록이 끝난 **뒤에** 화면과 엔진을 갈아 끼운다. 먼저 바꿔 놓고 기록이
        ;   실패하면, 화면은 새 설정인데 디스크는 옛 설정이 된다.
        ;
        ; ★★ 그리고 갈아 끼우다 실패하면 **그 사실을 말한다.** 전에는 바깥을 빈 try 로
        ;    감싸 놓고 "바로 적용됩니다" 라고 말했다. 기록은 됐는데 적용이 안 된 것을
        ;    "됐다" 로 알려 주면, 사용자는 새 설정이 돌고 있다고 믿고 쓴다.
        ;
        ; ★★ 전달 기능에 알리는 것이 먼저고, 화면을 새로 그리는 것과 **따로** 한다. 전에는 화면 그리기가 실패하면
        ;    (적용하는 사이 창이 닫힌 경우) 전달 기능에 알리지 않았다 - 파일은 새 설정인데 메일은 옛 사람에게 갔다.
        this.ActivationRequired := true
        wasFirst := IsObject(this._draft) && this._draft.SeedRowId()      ; 아래에서 사본을 새로 만들기 전에 본다
        activated := res.Activated
        activateProblem := res.ActivateProblem
        if (activated && IsObject(this._onApplied)) {
            try this._onApplied.Call()
            catch as err {
                activated := false
                activateProblem := this._lang.ErrText(err)
            }
        }
        this.ActivationRequired := !activated
        if !res.Activated            ; 사본은 이미 파일에 적혔다. [설정 다시 읽기] 가 버릴지 묻지 않게 한다
            this._savedRev := this._editRev
        viewProblem := ""
        if (res.Activated && this.IsOpen) {
            try {
                this._ses := res.Session
                this._StartDraft()
                ; ★ [일반] 탭은 다시 채우지 않는다. 저장하지 않은 이 PC 설정이 사라진다.
                this.RefreshTablesAndStatus()
            } catch as err {
                viewProblem := this._lang.Tr("settings.publishViewStale", this._lang.ErrText(err))
            }
        }

        tail := ""
        if (res.SnapshotName != "")
            tail := this._lang.Tr("settings.publishTail", res.SnapshotName)
        if res.HasProp("Created")
            tail .= "`n`n" . this._lang.Tr("settings.sameCreated", res.Created)
        tail .= viewProblem

        if !activated {
            this._Note(this._lang.Tr("settings.publishNotActive", res.Written.Length, activateProblem, tail
                , this._lang.Tr("settings.btnValidate")))
            return true
        }
        if (wasFirst && IsObject(this._onApplied))
            tail .= this._FirstSetupDone()
        ; 알릴 엔진이 없으면(설정 화면만 켠 --manager) "바로 적용됩니다" 는 거짓이다.
        this._Note(IsObject(this._onApplied)
            ? this._lang.Tr("settings.publishApplied", res.Written.Length, tail)
            : this._lang.Tr("settings.publishSaved", res.Written.Length, tail))
        return true
    }

    ; 첫 세팅이 끝났으면 쓰는 법 한 문장. 아직 전달할 수 있는 메뉴가 없으면 "".
    _FirstSetupDone() {
        try {
            parts := this._repo.Parts()
            one := TableDiff.FirstSendable("", parts, this._lang, "", CandidateCheck.BodyFileProblems(this._dataDir, parts.Bodies), true)
            if IsObject(one)
                return (one.Presses > 1) ? this._lang.Tr("settings.firstSetupDoneN", one.L1, one.L2, one.Presses)
                    : this._lang.Tr("settings.firstSetupDone", one.L1, one.L2)
        }
        return ""
    }

    ; 창을 닫는다. ★ 적용하지 않은 메뉴 편집 · 저장하지 않은 이 PC 설정이 있으면 차례로 묻는다.
    ;   [적용] · [설정 저장] 을 눌러야 기록되므로, 묻지 않고 닫으면 고친 값이 말없이 사라진다.
    ;   돌려주는 true 는 "닫지 않는다" 다 (Gui Close 의 기본 동작을 막는다).
    _OnClose(*) {
        if this._inWork {
            this._closeWanted := true    ; 하던 일이 끝나면 닫는다 (_Exclusive)
            return true
        }
        letGo := false
        if this.HasUnappliedEdits() {
            this._inWork := true
            this._reloadWanted := false
            leave := false
            try
                leave := this.ConfirmDiscard(this._lang.Tr("settings.closeTitle"))
            finally {
                this._inWork := false
                this._closeWanted := false           ; 묻는 동안 또 누른 X 는 이 답으로 끝났다
            }
            if !this.IsOpen
                return
            if !leave
                return true                          ; 지키겠다고 한 편집이다 - 여기서 다시 그리면 사라진다
            letGo := true
        }
        if this.SettingsDirty {
            ; 저장(예) · 버림(아니요) · 취소 - 번역한 단추를 가진 창. X · Esc 는 취소다.
            ; ★ 묻고 저장하는 것도 "하는 일" 이다. "저장했습니다" 안내가 떠 있는 동안 뒤의 창에서 읽어오기를 누르면,
            ;   안내를 닫는 순간 **그 일을 하는 도중에** 창이 없어진다 (19라운드). 또 누른 X 도 여기서 걸린다.
            stay := false
            this._inWork := true
            this._reloadWanted := false
            try {
                ans := this._AskButtons(this._lang.Tr("settings.closeUnsaved"), this._lang.Tr("settings.closeTitle")
                    , [this._lang.Tr("settings.btnYes"), this._lang.Tr("settings.btnNo"), this._lang.Tr("settings.btnCancel")]
                    , 1, 3)
                stay := (ans = 3)
                if (ans = 1) {
                    this._SaveSettings(letGo)
                    stay := this.SettingsDirty       ; 저장하지 못했다 - 창을 그대로 둔다
                }
            } finally {
                this._inWork := false
                this._closeWanted := false           ; 묻는 동안 또 누른 X 는 이 답으로 끝났다
            }
            if stay {
                this._ShowWaitingReload()
                return true
            }
            if !this.IsOpen                          ; 그 사이 앱이 창을 치웠다
                return
        }
        this.Destroy()
        if IsObject(this._onClosed)
            this._onClosed.Call()
    }


    ; 긴 글을 보여주는 읽기 전용 창 (검증 결과처럼 줄이 많은 것). 창은 ui\AskDialog.ahk 가 띄운다.
    _ShowText(title, body) {
        AskDialog.ReadOnly(this._gui, title, body, this._lang.Tr("settings.btnClose"))
    }
}
