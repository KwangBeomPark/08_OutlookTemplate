#Requires AutoHotkey v2.0

; ==============================================================================
; src/ui/SettingsWindow.ahk  (L3 UI)
; 설정 화면: 지금 돌고 있는 설정을 보여주고, 통합문서를 열고 읽어 들이고,
; 스냅샷에서 되돌린다. 본문 HTML 과 이 PC 설정은 여기서 고친다 (SPEC.md §6)
;
; ★ 1.3.0 부터 **표는 여기서 고치지 않는다.** 네 표의 원본은 통합문서
;   (UserSetting\AppSetting.xlsx · 1.3.0 에서는 설정.xlsx) 다. 그래서 [저장] 도
;   되돌리기(undo)도 없다.
;   (이 머리 주석은 한동안 옛 편집 화면을 설명하고 있었다 - "디스크 쓰기는 [저장]
;    한 곳뿐" 이라고. 1.3.0 SPEC 6장을 다시 쓰다 고쳤다.)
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
;     표 네 장   SettingsChanges.Publish -> SettingsPublisher.Publish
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
    static SepText => SettingsWindow.PickLang().Tr("settings.sepText")
    static NotUsedText => SettingsWindow.PickLang().Tr("settings.notUsed")
    static NoBodyText => SettingsWindow.PickLang().Tr("settings.noBody")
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

    ; 한 누름 횟수의 메뉴 줄을 표로 만든다.
    ; Index 는 EditSession 안의 위치다. 화면 줄 번호와 절대 섞지 않는다.
    static BuildMenuTable(ses, seq, useLang := 0) {
        out := []
        if (!IsObject(ses))
            return out
        tr := SettingsWindow.PickLang(useLang)
        sepText := tr.Tr("settings.sepText")
        no := 0
        entries := ses.RowsForSeq(seq)
        for e in entries {
            mrow := e.Row
            no := SettingsWindow.PadNo(A_Index, entries.Length)
            if mrow.IsGroupSeparator {
                out.Push({ Index: e.Index, No: no, Level1: sepText,
                    Level2: "", Action: "", To: "", Cc: "", Body: "",
                    Note: mrow.Note, Enabled: mrow.IsEnabled, IsSep: true })
                continue
            }
            if mrow.IsItemSeparator {
                out.Push({ Index: e.Index, No: no, Level1: mrow.Level1,
                    Level2: sepText, Action: "", To: "", Cc: "", Body: "",
                    Note: mrow.Note, Enabled: mrow.IsEnabled, IsSep: true })
                continue
            }

            act := mrow.ActionName
            usesTo := ActionRegistry.UsesRecipients(act)
            notUsed := tr.Tr("settings.notUsed")
            bodyText := mrow.HasBody ? Trim(mrow.BodyId) : tr.Tr("settings.noBody")

            out.Push({
                Index: e.Index, No: no,
                Level1: mrow.Level1,
                Level2: mrow.Level2,
                Action: ActionRegistry.DisplayName(act, tr),
                To: usesTo ? SettingsWindow.JoinCells(mrow.ToGroups, mrow.ToEmails) : notUsed,
                Cc: usesTo ? SettingsWindow.JoinCells(mrow.CcGroups, mrow.CcEmails) : notUsed,
                Body: bodyText,
                Note: (act = "openurl" || act = "runcommand")
                    ? Trim(mrow.Target . "  " . mrow.Note)
                    : mrow.Note,
                Enabled: mrow.IsEnabled, IsSep: false })
        }
        return out
    }

    ; 받는 사람 그룹 칸과 주소 칸을 한 칸에 보인다 ("grpA; kim@corp.example"). 다음 판의 메뉴 표가
    ; 칸을 나눠 보이기 전까지 이 읽기 전용 목록이 주소 칸을 숨기지 않게 한다.
    static JoinCells(groups, emails) {
        g := Trim(groups), e := Trim(emails)
        if (g = "")
            return e
        if (e = "")
            return g
        return g . "; " . e
    }

    ; 그룹 목록. 인원수와 "메뉴에서 몇 곳이 쓰는가" 를 함께 보여준다.
    ; 쓰임이 0 인 그룹은 지워도 안전하다는 뜻이고, 1 이상이면 이름 바꾸기가
    ; menus_current.tsv 를 함께 고친다는 뜻이다.
    static BuildGroupTable(ses) {
        out := []
        if (!IsObject(ses))
            return out
        for gid in ses.GroupIdList() {
            members := ses.GroupMembers(gid)
            active := 0
            for e in members {
                if (e.Row.IsEnabled)
                    active++
            }
            out.Push({ GroupId: gid, Count: members.Length, Active: active,
                UsedCount: ses.GroupUsage(gid).Length })
        }
        return out
    }

    static BuildMemberTable(ses, groupId) {
        out := []
        if (!IsObject(ses))
            return out
        for e in ses.GroupMembers(groupId) {
            out.Push({ Index: e.Index, Email: e.Row.Email, Name: e.Row.PersonName,
                Note: e.Row.Note, Enabled: e.Row.IsEnabled })
        }
        return out
    }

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
        if (applyState = "pending")
            return tr.Tr("settings.statusWbPending") . "`n" . SettingsWindow.StatusLine(res, emptyBodies, useLang)
        btnCheck := tr.Tr("settings.btnValidate")
        ; ★ 이 창에는 [저장] 이 없다 (1.3.0). 그래서 "저장할 수 있다/없다" 고 말하지
        ;   않는다 - 누를 데가 없는 버튼을 가리키게 된다. 지금 돌고 있는 설정의 상태와
        ;   고치는 곳(통합문서)을 말한다.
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
    _lvMenu := ""
    _lvGroup := ""
    _lvMember := ""
    _lvBody := ""
    _status := ""

    ; 화면 줄 -> EditSession 안의 위치.
    _menuIdx := []
    _memberIdx := []
    _bodyIdx := []
    _groupIds := []
    _bodyPreview := ""
    _seqList := []
    _setCtrls := Map()       ; 설정 키 -> 컨트롤

    ; ★★ **"디스크가 창과 다른가" 를 재는 기준이 사라졌다.** 그럴 필요가 없어졌다.
    ;
    ;    전에는 이 창도 표를 고쳤기 때문에, 저장할 때 "그 사이 엑셀이 파일을 바꿨나"
    ;    를 재야 했다. 그 기준을 잘못 잡아서 **평소 저장마다 "지금 저장하면
    ;    사라집니다" 가 뜨고, 기본 단추가 디스크 다시 읽기여서 엔터 한 번에 방금
    ;    고친 것이 버려지던** 결함이 있었다 (_DiskChangeSummary).
    ;
    ;    이제 표를 고치는 곳이 통합문서 하나이므로 **겨룰 상대가 없다.** 기준도,
    ;    그 물음도, 그 결함이 살던 자리도 함께 없어졌다. 줄 수를 줄인 것이 아니라
    ;    버그의 한 종류를 없앤 것이다.

    ; 창 제목. 버전을 알면 괄호로 붙인다 - 어느 판을 보고 있는지 창만 보고 알 수 있다.
    static WindowTitle(version := "", useLang := 0) {
        v := Trim(String(version))
        base := SettingsWindow.PickLang(useLang).Tr("settings.windowTitle")
        return (v = "") ? base : (base . " (v" . v . ")")
    }

    ; deps: { Repo, DataDir, Clip, Shell, OnApplied, Settings, Notify, Version, Lang, Confirm, Choose, Pick, Publisher, Workbook }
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
    }

    ; 묻지 않고 닫는다 (테스트와 비상 종료용). 저장하지 않은 변경은 버린다.
    Destroy() {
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
    MenuRowCount => this._menuIdx.Length
    GroupRowCount => this._groupIds.Length
    MemberRowCount => this._memberIdx.Length
    BodyRowCount => this._bodyIdx.Length
    StatusText => (this._status = "") ? "" : this._status.Value
    ; 창이 떠 있는가. 닫으면 Destroy 하므로 _gui 가 비어 있으면 닫힌 것이다.
    ; 업데이트 설치가 이것을 본다 - 고치던 본문 · 설정을 말없이 버리지 않으려고.
    IsOpen => (this._gui != "")

    _Build() {
        g := Gui("-MaximizeBox", SettingsWindow.WindowTitle(this._version, this._lang))
        g.SetFont("s9", "Segoe UI")
        g.MarginX := 0
        g.MarginY := 0
        this._gui := g
        g.OnEvent("Close", (*) => this._OnClose())
        g.OnEvent("Escape", (*) => this._OnClose())

        ; ★ 4번째 [일반] 탭은 **언제나** 만든다. 자동 백업(되돌리기)이 거기 산다 -
        ;   settings.ini 를 못 읽은 PC 에서 되돌리는 길까지 없어지면 안 된다.
        ;   전달 동작 칸만 settings.ini 를 읽었을 때 나온다.
        tabs := [this._lang.Tr("settings.tabMenus"), this._lang.Tr("settings.tabGroups")
            , this._lang.Tr("settings.tabBodies"), this._lang.Tr("settings.tabGeneral")]
        this._tab := g.Add("Tab3", "x10 y10 w950 h640", tabs)

        this._BuildTabMenus(g)
        this._BuildTabGroups(g)
        this._BuildTabBodies(g)
        this._BuildTabGeneral(g)

        this._tab.UseTab()
        ; 상태 글은 en · pl 에서 두 줄이 될 수 있다 - 세로 가운데 맞춤(+0x200)을 쓰지 않는다.
        ; 탭은 y650 에서 끝난다. 윗줄(통합문서 적용 상태) + 오류 · 경고 + 빈 본문이 붙으면 en · pl 에서 네 줄까지 간다
        ; (tests/test_settings_window 가 가장 긴 조합을 재어 본다).
        this._status := g.Add("Text", "x22 y654 w556 h64", "")

        ; ★★ 아래 줄이 이 판의 전부다.
        ;
        ;    표를 고치는 곳은 **통합문서 하나**다. 그래서 [저장] 이 없다 - 저장할
        ;    작업 사본이 없기 때문이다. [읽어오기] 가 검증하고, 무엇이 달라지는지
        ;    보여주고, 받아들이면 그 자리에서 네 장을 함께 기록한다. 한 걸음이다.
        ;
        ;    [되돌리기] 도 없다. 작업 사본이 없으니 되돌릴 것이 없다. 되돌리기는
        ;    **자동 백업에서 복원**하는 일이 됐다 - 그것이 유일한 그물이다.
        ;
        ; ★ 1.4.1: 아래 줄은 매일 쓰는 셋뿐이다 - [엑셀에서 편집하기] [엑셀에서 읽어오기]
        ;   [검증]. 사장님이 "버튼이 너무 많아 헷갈린다" 고 하셨다. 되돌리기와 백업 폴더는
        ;   사고가 났을 때만 쓰는 것이라 [일반] 탭의 '자동 백업' 으로 옮겼고, [닫기] 는
        ;   창의 X · Esc 와 같은 일이라 뺐다.
        this._Btn(g, "x590 y660 w132 h28", this._lang.Tr("settings.btnEditExcel"), (*) => this._EditInExcel())
        this._Btn(g, "x726 y660 w132 h28", this._lang.Tr("settings.btnImportExcel"), (*) => this._ImportFromExcel())
        ; ★ [검증] 도 일하는 동안에는 시작하지 않는다. 읽어오기 · 적용이 엑셀을 기다리는 사이 눌리면 검증 창이 닫힐 때까지
        ;   하던 일이 멈추고, 바뀌는 중인 표를 검증한다 (22라운드, 네온).
        this._Btn(g, "x862 y660 w90 h28", this._lang.Tr("settings.btnValidate"), (*) => this._Exclusive(() => this._ShowValidation()))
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

        ; 라벨 폭은 가장 긴 글(pl)에 맞춰 넓혔다 - 드롭다운은 그만큼 오른쪽으로 옮겼다.
        g.Add("Text", "x25 y46 w115 h24 +0x200", this._lang.Tr("settings.levelPicker"))
        this._ddLevel := g.Add("DropDownList", "x145 y44 w300", [])
        this._ddLevel.OnEvent("Change", (*) => this.RefreshMenus())

        g.SetFont("s8 c707070")
        g.Add("Text", "x25 y76 w900 h18", this._lang.Tr("settings.menuIntro"))
        g.SetFont("s9 c000000")

        ; ★ 읽기 전용이다. **지금 돌고 있는 설정**을 보는 창이고, 고치는 곳은
        ;   통합문서다. '쓰임' 같은 셈과 검증 오류의 줄 위치는 여기서만 보인다.
        this._lvMenu := g.Add("ListView", "x25 y98 w910 h400 Grid -Multi ReadOnly",
            [this._lang.Tr("settings.colNo"), this._lang.Tr("settings.colLevel1")
            , this._lang.Tr("settings.colLevel2"), this._lang.Tr("settings.colAction")
            , this._lang.Tr("settings.colTo"), this._lang.Tr("settings.colCc")
            , this._lang.Tr("settings.colBody"), this._lang.Tr("settings.colNoteTarget")])

        g.SetFont("s8 c707070")
        g.Add("Text", "x25 y508 w910 h40",
            this._lang.Tr("settings.menuFooter", this._lang.Tr("settings.btnEditExcel")
                , this._lang.Tr("settings.btnImportExcel")))
        g.SetFont("s9 c000000")
    }

    ; --------------------------------------------------------------------------
    ; 탭 2: 수신자 그룹
    ; --------------------------------------------------------------------------
    _BuildTabGroups(g) {
        this._tab.UseTab(2)

        g.SetFont("s9 bold")
        g.Add("Text", "x25 y46 w300 h20", this._lang.Tr("settings.grpList"))
        g.Add("Text", "x340 y46 w590 h20", this._lang.Tr("settings.grpMembers"))
        g.SetFont("s9 norm")

        this._lvGroup := g.Add("ListView", "x25 y68 w300 h430 Grid -Multi ReadOnly",
            [this._lang.Tr("settings.colGroupId"), this._lang.Tr("settings.colCount")
            , this._lang.Tr("settings.colUsed")])
        this._lvGroup.OnEvent("ItemSelect", (*) => this.RefreshMembers())

        this._lvMember := g.Add("ListView", "x340 y68 w595 h430 Grid -Multi ReadOnly",
            [this._lang.Tr("settings.colEmail"), this._lang.Tr("settings.colName")
            , this._lang.Tr("settings.colNote"), this._lang.Tr("settings.colState")])

        ; en · pl 은 줄이 더 길어 3~4줄이 될 수 있다 - 아래에 다른 컨트롤이 없으므로 높이를 넉넉히 둔다.
        g.SetFont("s8 c707070")
        g.Add("Text", "x25 y510 w910 h60", this._lang.Tr("settings.groupsFooter", this._lang.Tr("settings.colUsed")))
        g.SetFont("s9 c000000")
    }

    ; --------------------------------------------------------------------------
    ; 탭 3: 이메일 본문
    ; --------------------------------------------------------------------------
    _BuildTabBodies(g) {
        this._tab.UseTab(3)

        ; ★ 본문 **표**는 읽기 전용이다 (통합문서의 bodies 시트에서 고친다).
        ;   그런데 **본문 글(HTML)은 통합문서에 들어가지 않는다** - 파일이기 때문이다.
        ;   그래서 아래 세 버튼(미리 보기 · HTML 직접 수정 · 서식 가져오기)은 **반드시
        ;   남는다.** 이것까지 없애면 본문을 고칠 길이 아예 사라진다.
        ;
        ; ★ 1.4.2: [편집기로 열기](메모장)를 뺐다. 사장님이 [HTML 직접 수정] 과 무엇이
        ;   다른지 모르겠다고 하셨다. 다른 점은 하나였는데 나쁜 쪽이었다 - 메모장은 앱
        ;   모르게 저장하므로 **자동 백업이 남지 않고** 인코딩도 확인되지 않는다.
        ;   [HTML 직접 수정] 은 SettingsChanges.WriteBody 를 지나 백업 · 원자적 쓰기를 거친다.
        ;
        ; ★ 오른쪽은 고른 본문의 **글자만** 미리 본다 (1.4.3). 서식은 [미리 보기].
        this._lvBody := g.Add("ListView", "x25 y46 w560 h404 Grid -Multi ReadOnly",
            [this._lang.Tr("settings.colBodyId"), this._lang.Tr("settings.colName")
            , this._lang.Tr("settings.colFile"), this._lang.Tr("settings.colFileState")
            , this._lang.Tr("settings.colUsed"), this._lang.Tr("settings.colState"), ""])   ; 7: 표 안의 자리 (숨김)
        this._lvBody.OnEvent("ItemSelect", (*) => this._ShowBodyPreview())
        this._bodyPreview := g.Add("Edit", "x595 y46 w340 h404 ReadOnly Multi VScroll")

        ; 버튼 폭은 가장 긴 글(pl)에 맞춰 넓혔다. 오른쪽 끝(935)까지는 여유가 있다.
        this._Btn(g, "x25 y470 w175 h28", this._lang.Tr("settings.btnPreview"), (*) => this._Exclusive(() => this._PreviewBody()))
        this._Btn(g, "x204 y470 w140 h28", this._lang.Tr("settings.btnEditHtml"), (*) => this._EditBodyHtml())
        this._Btn(g, "x348 y470 w250 h28", this._lang.Tr("settings.btnImportClip"),
            (*) => this._ImportBodyFromClipboard())
        this._Btn(g, "x602 y470 w175 h28", this._lang.Tr("settings.btnOpenFolder"), (*) => this._OpenDataDir())

        ; en · pl 은 줄이 더 길어 높이를 넉넉히 둔다 (아래에 다른 컨트롤이 없다).
        g.SetFont("s8 c707070")
        g.Add("Text", "x25 y506 w910 h130",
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
    static ColStep := 25
    static ColAction := 245     ; (205 -> 245: en · pl 단계 이름이 더 길다)
    static ColRule := 600
    static ColWait := 615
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
            this._SectionTitle(g, 25, 54, this._lang.Tr("settings.sectionForward"))
            g.SetFont("s9 c707070")
            g.Add("Text", "x25 y80 w910 h40", this._lang.Tr("settings.fallbackNote"))
            g.SetFont("s9 c000000")
        }
        ; 표와 자동 백업 사이를 띄운다 (적어도 28px, 그리고 탭 아래쪽)
        this._BuildBackupSection(g, Max(y + 28, SettingsWindow.BackupTop))
    }

    ; 표를 그리고, 그 아래 다음 묶음이 시작할 y 를 돌려준다.
    _BuildMacroTable(g) {
        cs := SettingsWindow.ColStep, ca := SettingsWindow.ColAction
        cr := SettingsWindow.ColRule, cw := SettingsWindow.ColWait

        this._SectionTitle(g, 25, 44, this._lang.Tr("settings.sectionForward"))
        ; (저장 칸 110 -> 150, 기본값 버튼 120 -> 130: en · pl 글자가 더 길다)
        this._AddSaveButton(g, 650, 40, 150, 26)
        this._Btn(g, "x805 y40 w130 h26", this._lang.Tr("settings.btnReset"), (*) => this._Exclusive(() => this._ResetSettings()))
        g.SetFont("s8 c707070")
        g.Add("Text", "x25 y66 w910 h16",
            this._lang.Tr("settings.saveHint", this._lang.Tr("settings.btnSaveSettings")))
        g.SetFont("s9 c000000")

        ; 입력 속도 프리셋 - 아래 ⏱ 칸 전부를 정한다
        this._SetLabel(g, cs, 92, "TimingPreset", 170)
        ddp := g.Add("DropDownList", "x" . ca . " y90 w150", SettingsStore.Describe("TimingPreset").options)
        ddp.OnEvent("Change", (*) => this._OnPresetChange())
        this._setCtrls["TimingPreset"] := ddp
        ; en · pl 은 두 줄이 된다. 머리줄(y118)에 닿지 않도록 y88 에서 시작한다 (두 줄 = 약 28px).
        this._Hint(g, ca + 160, 88, 520, this._lang.Tr("settings.presetHint"))

        ; 머리줄 - 옅은 바탕에 굵은 글씨, 열마다 가운데. 아래 줄은 단계 사이 줄보다 진하다.
        ; (색은 Progress 가 칠한다 - Tab3 안에서는 Text 배경색이 칠해지지 않는다)
        this._Fill(g, 25, 118, 910, 24, SettingsWindow.HeadBg)
        g.SetFont("s9 bold c303030")
        g.Add("Text", "x25 y118 w" . (ca - 25) . " h24 Center 0x200 BackgroundTrans", this._lang.Tr("settings.hdrStep"))
        g.Add("Text", "x" . ca . " y118 w" . (cr - ca) . " h24 Center 0x200 BackgroundTrans", this._lang.Tr("settings.hdrKeyValue"))
        g.Add("Text", "x" . cr . " y118 w" . (935 - cr) . " h24 Center 0x200 BackgroundTrans", this._lang.Tr("settings.hdrWait"))
        g.SetFont("s9 norm c000000")
        this._Fill(g, 25, 142, 910, 1, SettingsWindow.HeadLine)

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
        this._Fill(g, 25, y - 4, 910, 1, SettingsWindow.LastLine)

        g.SetFont("s8 c707070")
        g.Add("Text", "x25 y" . (y + 4) . " w900 h32", this._lang.Tr("settings.stepFooter"))
        g.SetFont("s9 c000000")
        return y + 36
    }

    ; 단계와 단계 사이의 옅은 줄. ②④⑥ 처럼 대기가 두 줄인 단계가 한 덩어리로 보이게 한다.
    _StepRule(g, y) {
        this._Fill(g, 25, y - 4, 910, 1, SettingsWindow.RowLine)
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
        g.Add("Text", "x25 y" . y . " w910 h1 0x10")
        ; 무엇을 백업하는지 이름에 적는다 (사장님 제안) - 이 PC 설정은 들어가지 않는다
        this._SectionTitle(g, 25, y + 10, this._lang.Tr("settings.backupTitle"))
        ; en · pl 소개글은 줄이 길어 3~4줄이 된다 - 높이를 키우고 버튼을 그만큼 내렸다.
        g.SetFont("s8 c707070")
        g.Add("Text", "x25 y" . (y + 34) . " w910 h52",
            this._lang.Tr("settings.backupIntro", this._lang.Tr("settings.btnImportExcel"), SettingsSnapshots.Keep))
        g.SetFont("s9 c000000")
        ; (되돌리기 버튼 340 -> 470: en · pl 글자가 길다)
        this._Btn(g, "x25 y" . (y + 90) . " w470 h28", this._lang.Tr("settings.restoreLabel"), (*) => this._RestoreSnapshot())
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
        this._seqList := this._ses.SeqList()
        items := []
        for s in this._seqList {
            idx := this._ses.LevelIndexBySeq(s)
            if (idx > 0) {
                items.Push(SettingsWindow.LevelLabel(this._ses.Levels[idx], this._lang))
            } else {
                ; menuLevel_current.tsv 에 없는 번호. 숨기면 고칠 수가 없으므로 그대로 보여준다.
                items.Push(this._lang.Tr("settings.levelUnreg", s))
            }
        }
        this._ddLevel.Delete()
        if (items.Length > 0)
            this._ddLevel.Add(items)

        pick := 1
        for i, s in this._seqList {
            if (s = keepSeq)
                pick := i
        }
        if (items.Length > 0)
            this._ddLevel.Value := pick
    }

    RefreshMenus() {
        seq := this._SelectedSeq()
        rows := SettingsWindow.BuildMenuTable(this._ses, seq, this._lang)
        this._menuIdx := []
        this._lvMenu.Opt("-Redraw")
        this._lvMenu.Delete()
        offMark := this._lang.Tr("settings.markOff")
        for r in rows {
            this._menuIdx.Push(r.Index)
            this._lvMenu.Add("", r.No, r.Level1, r.Level2, r.Action, r.To, r.Cc, r.Body,
                (r.Enabled ? "" : "[" . offMark . "] ") . r.Note)
        }
        loop 8
            this._lvMenu.ModifyCol(A_Index, "AutoHdr")
        this._lvMenu.ModifyCol(1, 46)
        this._lvMenu.Opt("+Redraw")
    }

    RefreshGroups() {
        keep := this._SelectedGroupId()
        rows := SettingsWindow.BuildGroupTable(this._ses)
        this._groupIds := []
        this._lvGroup.Opt("-Redraw")
        this._lvGroup.Delete()
        for r in rows {
            this._groupIds.Push(r.GroupId)
            cnt := (r.Active = r.Count) ? r.Count : (r.Active . "/" . r.Count)
            this._lvGroup.Add("", r.GroupId, cnt, r.UsedCount)
        }
        this._lvGroup.ModifyCol(1, 170)
        this._lvGroup.ModifyCol(2, 60)
        this._lvGroup.ModifyCol(3, "60 Integer")
        this._lvGroup.Opt("+Redraw")

        pick := 0
        for i, gid in this._groupIds {
            if (StrCompare(gid, keep, false) = 0)
                pick := i
        }
        if (pick = 0 && this._groupIds.Length > 0)
            pick := 1
        if (pick > 0)
            this._lvGroup.Modify(pick, "Select Focus")
        this.RefreshMembers()
    }

    RefreshMembers() {
        gid := this._SelectedGroupId()
        rows := SettingsWindow.BuildMemberTable(this._ses, gid)
        this._memberIdx := []
        this._lvMember.Opt("-Redraw")
        this._lvMember.Delete()
        onMark := this._lang.Tr("settings.markOn")
        offMark := this._lang.Tr("settings.markOff")
        for r in rows {
            this._memberIdx.Push(r.Index)
            this._lvMember.Add("", r.Email, r.Name, r.Note, r.Enabled ? onMark : offMark)
        }
        this._lvMember.ModifyCol(1, 250)
        this._lvMember.ModifyCol(2, 130)
        this._lvMember.ModifyCol(3, 140)
        this._lvMember.ModifyCol(4, 55)
        this._lvMember.Opt("+Redraw")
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
        rows := SettingsWindow.BuildBodyTable(this._ses)
        this._bodyIdx := []
        this._lvBody.Opt("-Redraw")
        this._lvBody.Delete()
        onMark := this._lang.Tr("settings.markOn")
        offMark := this._lang.Tr("settings.markOff")
        for r in rows {
            this._bodyIdx.Push(r.Index)
            full := this._BodyFullPath(r.FileName)
            exists := (full != "" && CsvStore.IsRegularFile(full))
            size := 0
            if exists
                try size := FileGetSize(full)
            this._lvBody.Add("", r.BodyId, r.Name, r.FileName,
                SettingsWindow.FileStateText(exists, size, exists && size > 0 && this._FileIsBlank(full), this._lang),
                r.UsedCount,
                r.Enabled ? onMark : offMark,
                r.Index)
        }
        this._lvBody.ModifyCol(1, 80)
        this._lvBody.ModifyCol(2, 115)
        this._lvBody.ModifyCol(3, 140)
        this._lvBody.ModifyCol(4, 85)
        this._lvBody.ModifyCol(5, "60 Integer")
        this._lvBody.ModifyCol(6, 55)
        this._lvBody.ModifyCol(7, 0)          ; 숨긴 칸: 줄마다 표 안의 자리 (정렬해도 줄과 함께 다닌다)
        this._lvBody.Opt("+Redraw")

        ; 같은 id 중에서 파일 > 켜짐 > 같은 표 자리 순으로 견준다. 표 자리는 파일 · 켜짐이 같은 줄이 여럿일 때만 가른다 -
        ; 줄 순서만 바꿔 다시 읽으면 같은 자리에 다른 파일의 줄이 온다 (25라운드, 솔).
        pick := 0, best := -1
        ; 파일은 PathKey 로 견준다 - team/notice.html 과 team\notice.html 은 같은 파일이다 (26라운드, 솔)
        keepKey := (keepFile = "") ? "" : BodyTemplate.PathKey(this._BodyFullPath(keepFile))
        for i, idx in this._bodyIdx {
            b := this._ses.Bodies[idx]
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
        if (idx < 1) {
            this._bodyPreview.Value := ""
            return
        }
        bod := this._ses.Bodies[idx]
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

    ; ★ "저장하지 않은 변경" 이라는 말이 없어졌다. 이 창은 표를 고치지 않으므로
    ;   저장하지 않은 변경이 있을 수 없다. 상태 줄은 **지금 돌고 있는 설정이 말이
    ;   되는가**만 말한다.
    RefreshStatus() {
        txt := ""
        try {
            txt := SettingsWindow.StatusLine(this._ses.Validate(), this._EmptyBodyIds().Length, this._lang
                , this._Changes().WorkbookApplyState())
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
    ; 선택 읽기
    ; ==========================================================================
    _SelectedSeq() {
        v := 0
        try v := this._ddLevel.Value
        if (v < 1 || v > this._seqList.Length)
            return (this._seqList.Length > 0) ? this._seqList[1] : 1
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
        ; 하나도 없으면 새로 만들 자리 - 폴더가 아닌 첫 후보 (모두 폴더면 첫 후보)
        for p in cands {
            if (FileExist(p) = "")
                return p
        }
        return cands[1]
    }

    _SelectedBodyFile() {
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
    _SaveSettings() {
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
            if this._Ask(this._lang.Tr("settings.langRestartAsk"), this._lang.Tr("settings.btnSaveSettings"))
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
            ToolTip(this._lang.Tr("settings.busy"))     ; 눌렀는데 아무 일도 없는 것처럼 보이지 않게
            SetTimer(() => ToolTip(), -1800)
            return
        }
        this._inWork := true
        this._closeWanted := false
        this._reloadWanted := false
        failure := 0
        try
            work.Call()
        catch Any as err
            failure := err
        this._inWork := false
        if this._reloadWanted          ; (닫기를 취소할 수도 있으므로 닫으려 했어도 그린다)
            try this.ShowReloaded()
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
    _ImportFromExcel() => this._Exclusive(() => this._DoImportFromExcel())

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
    _ImportConfirmText(plan) {
        body := this._lang.Tr("settings.readOk")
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
    _RestoreSnapshot() => this._Exclusive(() => this._DoRestoreSnapshot())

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
        viewProblem := ""
        if (res.Activated && this.IsOpen) {
            try {
                this._ses := res.Session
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
        ; 알릴 엔진이 없으면(설정 화면만 켠 --manager) "바로 적용됩니다" 는 거짓이다.
        this._Note(IsObject(this._onApplied)
            ? this._lang.Tr("settings.publishApplied", res.Written.Length, tail)
            : this._lang.Tr("settings.publishSaved", res.Written.Length, tail))
        return true
    }

    ; 창을 닫는다. ★ 저장하지 않은 이 PC 설정이 있으면 한 번 묻는다 (1.4.1).
    ;   표는 작업 사본이 없어 잃을 것이 없지만, [일반] 탭의 전달 동작 값은 [설정 저장] 을
    ;   눌러야 기록된다 - 묻지 않고 닫으면 고친 값이 말없이 사라진다.
    ;   돌려주는 true 는 "닫지 않는다" 다 (Gui Close 의 기본 동작을 막는다).
    _OnClose(*) {
        if this._inWork {
            this._closeWanted := true    ; 하던 일이 끝나면 닫는다 (_Exclusive)
            return true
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
                    this._SaveSettings()
                    stay := this.SettingsDirty       ; 저장하지 못했다 - 창을 그대로 둔다
                }
            } finally {
                this._inWork := false
                this._closeWanted := false           ; 묻는 동안 또 누른 X 는 이 답으로 끝났다
            }
            if stay {
                if this._reloadWanted
                    try this.ShowReloaded()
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
