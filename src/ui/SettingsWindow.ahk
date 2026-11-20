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
;
; - #Include 도 전역 변수도 없다. 조립 루트가 포함한다
; - Build*Table 은 static 순수 함수다. 창을 띄우지 않고 내용만 검증할 수 있다
; - 디스크 쓰기는 두 길뿐이다:
;     표 네 장   _Publish -> SettingsPublisher.Publish
;     본문 HTML  _WriteBodyHtml (서식 가져오기도 여기를 지난다 - 시험이 쓰기 호출을 센다)
;   이 PC 설정(settings.ini)은 SettingsStore 가 따로 쓴다
; - 바깥 프로그램 실행은 주입받은 ShellRunner 로만 한다 (경로 이탈을 거기서 막는다)
; - 매개변수 이름은 타입 이름과 겹치지 않게 짓는다 (ses / cat / mrow / lvl). ARCH §5-2
; ==============================================================================

class SettingsWindow {
    ; --- 상수 ---
    static SepText := "──────── 구분선 ────────"
    static NotUsedText := "(안 씀)"
    static NoBodyText := "(본문 없음)"
    static OffMark := "꺼짐"
    static OnMark := "켜짐"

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
    static BuildMenuTable(ses, seq) {
        out := []
        if (!IsObject(ses))
            return out
        no := 0
        entries := ses.RowsForSeq(seq)
        for e in entries {
            mrow := e.Row
            no := SettingsWindow.PadNo(A_Index, entries.Length)
            if mrow.IsGroupSeparator {
                out.Push({ Index: e.Index, No: no, Level1: SettingsWindow.SepText,
                    Level2: "", Action: "", To: "", Cc: "", Body: "",
                    Note: mrow.Note, Enabled: mrow.IsEnabled, IsSep: true })
                continue
            }
            if mrow.IsItemSeparator {
                out.Push({ Index: e.Index, No: no, Level1: mrow.Level1,
                    Level2: SettingsWindow.SepText, Action: "", To: "", Cc: "", Body: "",
                    Note: mrow.Note, Enabled: mrow.IsEnabled, IsSep: true })
                continue
            }

            act := mrow.ActionName
            usesTo := ActionRegistry.UsesRecipients(act)
            bodyText := mrow.HasBody ? Trim(mrow.BodyId) : SettingsWindow.NoBodyText

            out.Push({
                Index: e.Index, No: no,
                Level1: mrow.Level1,
                Level2: mrow.Level2,
                Action: ActionRegistry.DisplayName(act),
                To: usesTo ? mrow.ToGroups : SettingsWindow.NotUsedText,
                Cc: usesTo ? mrow.CcGroups : SettingsWindow.NotUsedText,
                Body: bodyText,
                Note: (act = "openurl" || act = "runcommand")
                    ? Trim(mrow.Target . "  " . mrow.Note)
                    : mrow.Note,
                Enabled: mrow.IsEnabled, IsSep: false })
        }
        return out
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
    static FileStateText(exists, size := 0, blank := false) {
        if !exists
            return Chr(0x26A0) . " 없음"
        if (size <= 0 || blank)
            return Chr(0x26A0) . " 비어 있음"
        if (size < 1024)
            return Chr(0x2714) . " " . size . "B"
        kb := Format("{:.1f}", size / 1024)
        if (SubStr(kb, -2) = ".0")
            kb := SubStr(kb, 1, -2)
        return Chr(0x2714) . " " . kb . "KB"
    }

    ; 오른쪽 미리보기 칸에 넣을 글. 첫 줄에 파일 정보, 그 아래 글자만.
    ; ★ 서식까지 보려면 [미리 보기 (브라우저)] 를 쓴다. 여기는 무슨 글인지 아는 용도다.
    static BodyPreviewText(fileName, exists, size := 0, modified := "", html := "") {
        head := String(fileName)
        if !exists
            return head . "`r`n`r`n" . "HTML 파일이 없습니다."
                . "`r`n[" . Chr(0x2605) . " 클립보드에서 본문 가져오기] 로 만들 수 있습니다."
        head .= "  ·  " . SettingsWindow.FileStateText(true, size)
        if (modified != "")
            head .= "  ·  " . SettingsWindow.StampText(modified)
        txt := Trim(HtmlTidy.ToText(html), " `t`r`n")
        if (txt = "")
            txt := "(글자가 없습니다)"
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

    static LevelLabel(lvl) {
        if (!IsObject(lvl))
            return ""
        txt := String(lvl.Seq) . "번 누름 - " . lvl.Name
        if (!lvl.IsEnabled)
            txt .= "  (" . SettingsWindow.OffMark . ")"
        return txt
    }

    ; "20261108143000" -> "2026-11-08 14:30"
    static StampText(stamp) {
        s := Trim(String(stamp))
        if (StrLen(s) < 12)
            return (s = "") ? "(시간 모름)" : s
        return SubStr(s, 1, 4) . "-" . SubStr(s, 5, 2) . "-" . SubStr(s, 7, 2)
            . " " . SubStr(s, 9, 2) . ":" . SubStr(s, 11, 2)
    }


    ;   emptyBodies : 보이는 글자가 없는 본문의 수. 오류가 아니라 **경고**다 - 전달은 동작하되
    ;                 붙여넣을 글이 없다.
    static StatusLine(res, emptyBodies := 0) {
        if (!IsObject(res))
            return ""
        ; ★ 이 창에는 [저장] 이 없다 (1.3.0). 그래서 "저장할 수 있다/없다" 고 말하지
        ;   않는다 - 누를 데가 없는 버튼을 가리키게 된다. 지금 돌고 있는 설정의 상태와
        ;   고치는 곳(통합문서)을 말한다.
        empty := (emptyBodies > 0)
            ? "비어 있는 본문 " . emptyBodies . "개 — 본문 탭에서 채워 주세요" : ""
        if (res.Errors.Length = 0 && res.Warnings.Length = 0)
            return (empty != "") ? empty : "문제 없습니다."
        if (res.Errors.Length > 0)
            return "오류 " . res.Errors.Length . "개 · 경고 " . res.Warnings.Length
                . "개 — [검증] 을 눌러 보세요. 고치는 곳은 통합문서입니다."
                . (empty != "" ? " · " . empty : "")
        return "경고 " . res.Warnings.Length . "개 — 동작은 합니다. [검증] 으로 확인해 보세요."
            . (empty != "" ? " · " . empty : "")
    }


    ; ==========================================================================
    ; 인스턴스 상태
    ; ==========================================================================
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

    _gui := ""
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

    ; 가장 최근에 _SnapshotLive() 가 돌려준 것. 완료 메시지가 **떴을 때만**
    ; 떴다고 말하려면 이것을 보고 말해야 한다.
    _lastSnapshot := ""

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
    static WindowTitle(version := "") {
        v := Trim(String(version))
        return (v = "") ? "Outlook Template 설정" : ("Outlook Template 설정 (v" . v . ")")
    }

    ; deps: { Repo, DataDir, Clip, Shell, OnApplied, Settings, Notify, Version }
    __New(deps) {
        this._notify := deps.HasProp("Notify") ? deps.Notify : ""
        this._confirm := deps.HasProp("Confirm") ? deps.Confirm : ""
        this._repo := deps.HasProp("Repo") ? deps.Repo : ""
        this._dataDir := deps.HasProp("DataDir") ? deps.DataDir : ""
        this._clip := deps.HasProp("Clip") ? deps.Clip : ""
        this._shell := deps.HasProp("Shell") ? deps.Shell : ""
        this._onApplied := deps.HasProp("OnApplied") ? deps.OnApplied : ""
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
                this._GoToTab(tabIndex)
                return
            }
        }

        try {
            this._ses := this._repo.OpenDraft()
        } catch as err {
            MsgBox("설정을 읽지 못해 설정 화면을 열 수 없습니다.`n`n" . err.Message,
                "Outlook Template", "Icon!")
            return
        }

        this._Build()
        this.RefreshAll()
        this._GoToTab(tabIndex)
        if display
            this._gui.Show()
    }

    ; 0 이하면 지금 탭을 그대로 둔다.
    _GoToTab(tabIndex) {
        if (tabIndex < 1 || this._tab = "")
            return
        try this._tab.Value := tabIndex
    }

    ; 묻지 않고 닫는다 (테스트와 비상 종료용). 저장하지 않은 변경은 버린다.
    Destroy() {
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
        g := Gui("-MaximizeBox", SettingsWindow.WindowTitle(this._version))
        g.SetFont("s9", "Segoe UI")
        g.MarginX := 0
        g.MarginY := 0
        this._gui := g
        g.OnEvent("Close", (*) => this._OnClose())
        g.OnEvent("Escape", (*) => this._OnClose())

        ; ★ 4번째 [일반] 탭은 **언제나** 만든다. 자동 백업(되돌리기)이 거기 산다 -
        ;   settings.ini 를 못 읽은 PC 에서 되돌리는 길까지 없어지면 안 된다.
        ;   전달 동작 칸만 settings.ini 를 읽었을 때 나온다.
        tabs := ["  메뉴 구성  ", "  수신자 그룹  ", "  이메일 본문  ", "  일반  "]
        this._tab := g.Add("Tab3", "x10 y10 w950 h640", tabs)

        this._BuildTabMenus(g)
        this._BuildTabGroups(g)
        this._BuildTabBodies(g)
        this._BuildTabGeneral(g)

        this._tab.UseTab()
        this._status := g.Add("Text", "x22 y664 w556 h22 +0x200", "")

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
        this._Btn(g, "x590 y660 w132 h28", "엑셀에서 편집하기", (*) => this._EditInExcel())
        this._Btn(g, "x726 y660 w132 h28", "엑셀에서 읽어오기", (*) => this._ImportFromExcel())
        this._Btn(g, "x862 y660 w90 h28", "검증", (*) => this._ShowValidation())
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

        g.Add("Text", "x25 y46 w70 h24 +0x200", "누름 횟수:")
        this._ddLevel := g.Add("DropDownList", "x95 y44 w300", [])
        this._ddLevel.OnEvent("Change", (*) => this.RefreshMenus())

        g.SetFont("s8 c707070")
        g.Add("Text", "x25 y76 w900 h18",
            "Z 를 몇 번 누르면 나오는 메뉴인지 고릅니다. 한 줄이 받는 사람 · 참조 · 본문을 직접 적으므로, 단계에서 물려받는 것은 없습니다.")
        g.SetFont("s9 c000000")

        ; ★ 읽기 전용이다. **지금 돌고 있는 설정**을 보는 창이고, 고치는 곳은
        ;   통합문서다. '쓰임' 같은 셈과 검증 오류의 줄 위치는 여기서만 보인다.
        this._lvMenu := g.Add("ListView", "x25 y98 w910 h400 Grid -Multi ReadOnly",
            ["순서", "1단 메뉴", "2단 메뉴", "동작", "받는 사람", "참조", "본문", "비고/대상"])

        g.SetFont("s8 c707070")
        g.Add("Text", "x25 y508 w910 h34",
            "이 목록은 지금 쓰이고 있는 설정입니다. 고치시려면 아래 [엑셀에서 편집하기] 를 누르세요.`n"
            . "엑셀에서 저장하고 닫은 뒤 [엑셀에서 읽어오기] 를 누르시면, 무엇이 달라지는지 먼저 보여드립니다.")
        g.SetFont("s9 c000000")
    }

    ; --------------------------------------------------------------------------
    ; 탭 2: 수신자 그룹
    ; --------------------------------------------------------------------------
    _BuildTabGroups(g) {
        this._tab.UseTab(2)

        g.SetFont("s9 bold")
        g.Add("Text", "x25 y46 w300 h20", "그룹")
        g.Add("Text", "x340 y46 w590 h20", "이 그룹에 들어 있는 사람")
        g.SetFont("s9 norm")

        this._lvGroup := g.Add("ListView", "x25 y68 w300 h430 Grid -Multi ReadOnly",
            ["그룹 ID", "인원", "쓰임"])
        this._lvGroup.OnEvent("ItemSelect", (*) => this.RefreshMembers())

        this._lvMember := g.Add("ListView", "x340 y68 w595 h430 Grid -Multi ReadOnly",
            ["이메일", "이름", "비고", "상태"])

        g.SetFont("s8 c707070")
        g.Add("Text", "x25 y510 w910 h32",
            "'쓰임' 은 메뉴에서 이 그룹을 쓰는 줄의 수입니다. 0 이면 지워도 안전하고, 1 이상이면 그룹 이름을 바꿀 때 메뉴 쪽 참조도 함께 바꿔 주셔야 합니다.`n"
            . "담당자가 바뀌면 메뉴를 고치지 말고 통합문서의 emailGroup 시트에서 주소만 바꾸세요. 그 그룹을 쓰는 모든 줄이 한 번에 따라옵니다.")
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
        ;   [HTML 직접 수정] 은 _WriteBodyHtml 을 지나 백업 · 원자적 쓰기를 거친다.
        ;
        ; ★ 오른쪽은 고른 본문의 **글자만** 미리 본다 (1.4.3). 서식은 [미리 보기].
        this._lvBody := g.Add("ListView", "x25 y46 w560 h404 Grid -Multi ReadOnly",
            ["본문 ID", "이름", "HTML 파일", "파일", "쓰임", "상태"])
        this._lvBody.OnEvent("ItemSelect", (*) => this._ShowBodyPreview())
        this._bodyPreview := g.Add("Edit", "x595 y46 w340 h404 ReadOnly Multi VScroll")

        this._Btn(g, "x25 y470 w140 h28", "미리 보기 (브라우저)", (*) => this._PreviewBody())
        this._Btn(g, "x169 y470 w110 h28", "HTML 직접 수정", (*) => this._EditBodyHtml())
        this._Btn(g, "x283 y470 w220 h28", Chr(0x2605) . " 클립보드에서 본문 가져오기",
            (*) => this._ImportBodyFromClipboard())
        this._Btn(g, "x507 y470 w110 h28", "설정 폴더 열기", (*) => this._OpenDataDir())

        g.SetFont("s8 c707070")
        g.Add("Text", "x25 y506 w910 h100",
            Chr(0x2605) . " Outlook 에서 본문을 원하는 서식으로 꾸민 뒤 Ctrl+C 로 복사하고, 고른 본문을 선택한 채 이 버튼을 누르면"
            . " 그 서식이 그대로 HTML 파일로 저장됩니다. 가장 쉬운 길입니다."
            . " 메모장 · 웹 · 엑셀 등 어디서든 복사한 글자만 있어도 됩니다 - 이때는 줄바꿈만 남고 서식은 없습니다.`n`n"
            . "'미리 보기' 는 브라우저로 여는 것이라 Outlook 과 똑같이 보이지는 않습니다. 글자색 · 표 · 굵기 정도를 확인하는 용도입니다.`n"
            . "'쓰임' 이 1 이상인 본문은 지울 수 없습니다. 먼저 그 메뉴 줄의 본문을 바꿔주세요.`n"
            . "본문 ID 는 짧고 바뀌지 않는 이름(BODY1 같은)으로 두는 것이 좋습니다. 보이는 이름만 바꿔도 메뉴 참조가 깨지지 않습니다.")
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
    static ColAction := 205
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
    static BackupTitle := "메뉴 구성, 수신자 그룹, 이메일 본문 자동 백업"
    static RestoreLabel := "이전 메뉴 구성, 수신자 그룹, 이메일 본문으로 되돌리기"

    _BuildTabGeneral(g) {
        this._tab.UseTab(4)

        y := 130
        if IsObject(this._settings) {
            y := this._BuildMacroTable(g)
        } else {
            this._SectionTitle(g, 25, 54, "전달 동작 (이 PC)")
            g.SetFont("s9 c707070")
            g.Add("Text", "x25 y80 w910 h40",
                "이 PC 설정(settings.ini)을 읽지 못해 전달 동작은 여기서 고칠 수 없습니다."
                . " 아래 자동 백업은 그대로 쓸 수 있습니다.")
            g.SetFont("s9 c000000")
        }
        ; 표와 자동 백업 사이를 띄운다 (적어도 28px, 그리고 탭 아래쪽)
        this._BuildBackupSection(g, Max(y + 28, SettingsWindow.BackupTop))
    }

    ; 표를 그리고, 그 아래 다음 묶음이 시작할 y 를 돌려준다.
    _BuildMacroTable(g) {
        cs := SettingsWindow.ColStep, ca := SettingsWindow.ColAction
        cr := SettingsWindow.ColRule, cw := SettingsWindow.ColWait

        this._SectionTitle(g, 25, 44, "전달 동작 (이 PC)")
        this._AddSaveButton(g, 700, 40, 110, 26)
        this._Btn(g, "x816 y40 w120 h26", "기본값으로", (*) => this._ResetSettings())
        g.SetFont("s8 c707070")
        g.Add("Text", "x25 y66 w660 h16",
            "이 PC 에만 적용됩니다 (settings.ini). 값을 바꾸면 [설정 저장] 이 파랗게 바뀝니다 - 눌러야 반영됩니다.")
        g.SetFont("s9 c000000")

        ; 입력 속도 프리셋 - 아래 ⏱ 칸 전부를 정한다
        this._SetLabel(g, cs, 92, "TimingPreset", 170)
        ddp := g.Add("DropDownList", "x" . ca . " y90 w150", SettingsStore.Describe("TimingPreset").options)
        ddp.OnEvent("Change", (*) => this._OnPresetChange())
        this._setCtrls["TimingPreset"] := ddp
        this._Hint(g, ca + 160, 94, 560, "Custom 일 때만 ⏱ 칸을 고칠 수 있습니다. 전달이 어긋나면 Safe 로 올려 보세요")

        ; 머리줄 - 옅은 바탕에 굵은 글씨, 열마다 가운데. 아래 줄은 단계 사이 줄보다 진하다.
        ; (색은 Progress 가 칠한다 - Tab3 안에서는 Text 배경색이 칠해지지 않는다)
        this._Fill(g, 25, 118, 910, 24, SettingsWindow.HeadBg)
        g.SetFont("s9 bold c303030")
        g.Add("Text", "x25 y118 w" . (ca - 25) . " h24 Center 0x200 BackgroundTrans", "단계")
        g.Add("Text", "x" . ca . " y118 w" . (cr - ca) . " h24 Center 0x200 BackgroundTrans", "누르는 키 · 값")
        g.Add("Text", "x" . cr . " y118 w" . (935 - cr) . " h24 Center 0x200 BackgroundTrans", "⏱ 대기")
        g.SetFont("s9 norm c000000")
        this._Fill(g, 25, 142, 910, 1, SettingsWindow.HeadLine)

        y := 148
        rh := 27
        ka := ca + SettingsWindow.Indent      ; 누르는 키 · 값 칸의 내용이 시작하는 곳
        kw := cr - ka - 12                    ; 그 칸에서 쓸 수 있는 폭 (세로 줄 앞까지)
        ; ① 전달 창 열기
        this._StepName(g, y, "① 전달 창 열기")
        dd := g.Add("DropDownList", "x" . ka . " y" . (y - 2) . " w150", SettingsWindow.KeyChoices())
        dd.OnEvent("Change", (*) => this._UpdateSaveButton())
        this._setCtrls["ForwardKey"] := dd
        this._StepNote(g, ka + 160, y, kw - 160, "Outlook 의 전달 키")
        this._WaitCell(g, y, "ForwardOpenMs", "①")
        y += rh
        ; ② 받는 사람
        this._StepRule(g, y)
        this._StepName(g, y, "② 받는 사람")
        this._StepNote(g, ka, y, kw, "붙여넣기 → Enter (확정)", false)
        this._WaitCell(g, y, "ToPasteMs", "②")
        y += rh
        this._WaitCell(g, y, "ToCommitMs")
        y += rh
        ; ③ 참조 칸으로
        this._StepRule(g, y)
        this._StepName(g, y, "③ 참조 칸으로")
        this._StepNote(g, ka, y, kw, "Tab", false)
        this._WaitCell(g, y, "CcTabMs", "③")
        y += rh
        ; ④ 참조
        this._StepRule(g, y)
        this._StepName(g, y, "④ 참조")
        this._StepNote(g, ka, y, kw, "붙여넣기 → Enter (확정)", false)
        this._WaitCell(g, y, "CcPasteMs", "④")
        y += rh
        this._WaitCell(g, y, "CcCommitMs")
        y += rh
        ; ⑤ 본문 칸으로 - Tab 을 몇 번
        this._StepRule(g, y)
        this._StepName(g, y, "⑤ 본문 칸으로")
        g.Add("Text", "x" . ka . " y" . (y + 3) . " w44 h20", "Tab ×")
        tabs := g.Add("Edit", "x" . (ka + 44) . " y" . (y - 1) . " w40 h24 Number")
        tabs.OnEvent("Change", (*) => this._UpdateSaveButton())
        this._setCtrls["CcToBodyTabs"] := tabs
        this._StepNote(g, ka + 94, y, kw - 94, "Bcc 칸을 펼쳐 두셨다면 하나 더")
        this._WaitCell(g, y, "BodyTabMs", "⑤")
        y += rh
        ; ⑥ 본문
        this._StepRule(g, y)
        this._StepName(g, y, "⑥ 본문")
        this._StepNote(g, ka, y, kw, "붙여넣기", false)
        this._WaitCell(g, y, "BodyReadyMs", "⑥")
        y += rh
        this._WaitCell(g, y, "BodyPasteMs")
        y += rh
        ; ⑦ 클립보드 되돌리기
        this._StepRule(g, y)
        this._StepName(g, y, "⑦ 클립보드 되돌리기")
        chk := g.Add("CheckBox", "x" . ka . " y" . y . " w" . kw . " h22", "작업이 끝나면 클립보드를 되돌린다")
        chk.OnEvent("Click", (*) => this._UpdateSaveButton())
        this._setCtrls["RestoreClipboard"] := chk
        this._WaitCell(g, y, "ClipboardRestoreMs", "⑦")
        y += rh

        ; 세로 구분선 둘(단계 | 키 · 값, 키 · 값 | ⏱ 대기)과 표의 마지막 줄 - 전부 옅게
        this._Fill(g, ca, 143, 1, y - 147, SettingsWindow.RowLine)
        this._Fill(g, cr, 143, 1, y - 147, SettingsWindow.RowLine)
        this._Fill(g, 25, y - 4, 910, 1, SettingsWindow.LastLine)

        g.SetFont("s8 c707070")
        g.Add("Text", "x25 y" . (y + 4) . " w900 h32",
            "본문이 다른 칸(제목 등)에 들어가면 ⑤의 Tab 횟수를 하나 늘리거나 줄이세요.`n"
            . "받는 사람 · 참조 칸은 붙여넣기 전 · 붙여넣은 뒤 · Enter 뒤에 기다립니다 (붙여넣기 · Enter 뒤는 같은 값).")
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
    _StepName(g, y, text) {
        mark := SubStr(text, 1, 1)
        rest := LTrim(SubStr(text, 2))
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
        g.Add("Text", "x" . (cw + 130) . " y" . (y + 3) . " w190 h20", label)
    }

    ; [설정 저장] - 누를 수 있는 색 칸. 바뀐 값이 있으면 파랗게, 없으면 회색이다.
    ;
    ; ★ 색은 Progress 컨트롤이 칠하고, 글자는 그 위의 투명한 Text 가 쓴다 (누르기도 Text 가
    ;   받는다). Text 에 직접 Background 를 주면 Tab3 안에서는 칠해지지 않는다 - 탭이
    ;   테마 배경을 그려서다. 처음엔 그렇게 했다가 미리보기에서 흰 칸에 흰 글씨가 된 것을 봤다.
    _AddSaveButton(g, x, y, w, h) {
        pos := "x" . x . " y" . y . " w" . w . " h" . h
        this._saveBg := g.Add("Progress", pos . " Smooth Disabled", 100)
        ctl := g.Add("Text", pos . " Center 0x200 BackgroundTrans", "설정 저장")
        ctl.OnEvent("Click", (*) => this._SaveSettings())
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
                this._saveBtn.Text := "● 설정 저장"
            } else {
                this._saveBtn.SetFont("s9 norm c303030")
                this._saveBtn.Text := "설정 저장"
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

    ; 자동 백업 - 팀이 같이 쓰는 표 네 장과 본문을 덮어쓰기 직전마다 남긴 것
    _BuildBackupSection(g, y) {
        g.Add("Text", "x25 y" . y . " w910 h1 0x10")
        ; 무엇을 백업하는지 이름에 적는다 (사장님 제안) - 이 PC 설정은 들어가지 않는다
        this._SectionTitle(g, 25, y + 10, SettingsWindow.BackupTitle)
        g.SetFont("s8 c707070")
        g.Add("Text", "x25 y" . (y + 34) . " w910 h34",
            "설정 표 네 장과 본문을 덮어쓰기 직전마다(엑셀에서 읽어오기 · 본문 저장 · 되돌리기) 자동으로 한 벌씩 남깁니다."
            . " 최근 " . SettingsWindow.SnapshotKeep . "벌을 보관합니다. 이 PC 설정(settings.ini)은 들어가지 않습니다.`n"
            . "되돌리기는 누르는 즉시 실행되며, 되돌리기 직전의 설정도 한 벌 남깁니다.")
        g.SetFont("s9 c000000")
        this._Btn(g, "x25 y" . (y + 74) . " w340 h28", SettingsWindow.RestoreLabel, (*) => this._RestoreSnapshot())
        this._Btn(g, "x371 y" . (y + 74) . " w160 h28", "자동 백업 폴더 열기", (*) => this._OpenSnapshotsFolder())
    }

    _SectionTitle(g, x, y, text) {
        g.SetFont("s9 bold")
        g.Add("Text", "x" . x . " y" . y . " w300 h20", text)
        g.SetFont("s9 norm")
    }

    ; 라벨은 스키마의 label 을 쓴다. 화면에만 적어 두면 스키마와 어긋난다.
    _SetLabel(g, x, y, key, width := 185) {
        text := key
        try text := SettingsStore.Describe(key).label
        g.Add("Text", "x" . x . " y" . (y + 3) . " w" . width . " h20", text)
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
                items.Push(SettingsWindow.LevelLabel(this._ses.Levels[idx]))
            } else {
                ; menuLevel_current.tsv 에 없는 번호. 숨기면 고칠 수가 없으므로 그대로 보여준다.
                items.Push(s . "번 누름 - (단계가 등록되지 않았습니다)")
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
        rows := SettingsWindow.BuildMenuTable(this._ses, seq)
        this._menuIdx := []
        this._lvMenu.Opt("-Redraw")
        this._lvMenu.Delete()
        for r in rows {
            this._menuIdx.Push(r.Index)
            this._lvMenu.Add("", r.No, r.Level1, r.Level2, r.Action, r.To, r.Cc, r.Body,
                (r.Enabled ? "" : "[" . SettingsWindow.OffMark . "] ") . r.Note)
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
        this._lvGroup.ModifyCol(1, 190)
        this._lvGroup.ModifyCol(2, 50)
        this._lvGroup.ModifyCol(3, "50 Integer")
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
        for r in rows {
            this._memberIdx.Push(r.Index)
            this._lvMember.Add("", r.Email, r.Name, r.Note,
                r.Enabled ? SettingsWindow.OnMark : SettingsWindow.OffMark)
        }
        this._lvMember.ModifyCol(1, 250)
        this._lvMember.ModifyCol(2, 130)
        this._lvMember.ModifyCol(3, 140)
        this._lvMember.ModifyCol(4, 55)
        this._lvMember.Opt("+Redraw")
    }

    RefreshBodies() {
        keep := this._SelectedBodyId()
        rows := SettingsWindow.BuildBodyTable(this._ses)
        this._bodyIdx := []
        this._lvBody.Opt("-Redraw")
        this._lvBody.Delete()
        for r in rows {
            this._bodyIdx.Push(r.Index)
            full := this._BodyFullPath(r.FileName)
            exists := (full != "" && CsvStore.IsRegularFile(full))
            size := 0
            if exists
                try size := FileGetSize(full)
            this._lvBody.Add("", r.BodyId, r.Name, r.FileName,
                SettingsWindow.FileStateText(exists, size, exists && size > 0 && this._FileIsBlank(full)),
                r.UsedCount,
                r.Enabled ? SettingsWindow.OnMark : SettingsWindow.OffMark)
        }
        this._lvBody.ModifyCol(1, 80)
        this._lvBody.ModifyCol(2, 125)
        this._lvBody.ModifyCol(3, 140)
        this._lvBody.ModifyCol(4, 80)
        this._lvBody.ModifyCol(5, "45 Integer")
        this._lvBody.ModifyCol(6, 50)
        this._lvBody.Opt("+Redraw")

        pick := 0
        for i, idx in this._bodyIdx {
            if (StrCompare(this._ses.Bodies[idx].BodyId, keep, false) = 0)
                pick := i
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
        bid := this._SelectedBodyId()
        idx := (bid = "") ? 0 : this._ses.BodyIndexById(bid)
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
        this._bodyPreview.Value := SettingsWindow.BodyPreviewText(bod.FileName, exists, size, stamp, html)
    }

    ; ★ "저장하지 않은 변경" 이라는 말이 없어졌다. 이 창은 표를 고치지 않으므로
    ;   저장하지 않은 변경이 있을 수 없다. 상태 줄은 **지금 돌고 있는 설정이 말이
    ;   되는가**만 말한다.
    RefreshStatus() {
        txt := ""
        try {
            txt := SettingsWindow.StatusLine(this._ses.Validate(), this._EmptyBodyIds().Length)
        } catch as err {
            txt := "검증 중 오류: " . err.Message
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
        row := 0
        try row := this._lvBody.GetNext(0, "Focused")
        if (row < 1 || row > this._bodyIdx.Length)
            return ""
        bid := this._lvBody.GetText(row, 1)
        return (this._ses.BodyIndexById(bid) > 0) ? bid : ""
    }


    ; ★ 콜백은 반드시 .Call() 로 부른다. 속성에 담긴 함수를 메서드 문법으로 부르면
    ;   AHK v2 가 소유 객체를 첫 인자로 끼워 넣는다 (1.1.2 에서 나간 결함).
    ;   MGR-19 의 소스 검사가 이 규칙을 지킨다.
    _Note(text) {
        if IsObject(this._notify) {
            this._notify.Call(text)
            return
        }
        MsgBox(text, SettingsWindow.WindowTitle(this._version), "Iconi")
    }

    _NeedSelection(text) {
        MsgBox(text, "먼저 고르세요", "Iconi")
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
            this._NeedSelection("본문을 먼저 고르세요.")
            return ""
        }
        bod := this._ses.Bodies[this._ses.BodyIndexById(bid)]
        full := this._BodyFullPath(bod.FileName)
        if (full = "") {
            this._Note("설정 폴더를 알 수 없습니다.")
            return ""
        }
        if !CsvStore.IsRegularFile(full) {
            this._Note("HTML 파일이 아직 없습니다:`n" . full
                . "`n`n[" . Chr(0x2605) . " 클립보드에서 본문 가져오기] 로 만들 수 있습니다.")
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
        if (this._dataDir = "" || !SettingsPublisher.HasPending(this._dataDir))
            return false
        this._Note("앞서 하던 설정 적용이 **끝나지 않았습니다.**" . "`n`n"
            . "그래서 " . String(what) . "을(를) 하지 않았습니다."
            . " 지금 고치시면, 끝내지 못한 그 작업이 나중에 마무리되면서"
            . " 방금 고치신 것을 덮어쓸 수 있습니다." . "`n`n"
            . "앱을 다시 켜 주세요. 켜질 때 그 작업을 이어서 마무리합니다."
            . " 마무리하지 못하면 어떻게 하면 되는지 알려 드립니다." . "`n`n"
            . "    " . SettingsPublisher.PendingPathFor(this._dataDir))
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
    _EditBodyHtml() {
        bid := this._SelectedBodyId()
        if (bid = "") {
            this._NeedSelection("고칠 본문을 먼저 고르세요.")
            return
        }
        bod := this._ses.Bodies[this._ses.BodyIndexById(bid)]
        full := this._BodyFullPath(bod.FileName)
        if (full = "") {
            this._Note("설정 폴더를 알 수 없습니다.")
            return
        }

        exists := CsvStore.IsRegularFile(full)
        text := ""
        if exists {
            try {
                text := CsvStore.ReadText(full)
            } catch as err {
                MsgBox("파일을 읽지 못했습니다.`n`n" . err.Message
                    . "`n`n인코딩이 확실하지 않은 파일은 열지 않습니다."
                    . " 덮어쓰면 글자가 깨지기 때문입니다.", "HTML 직접 수정", "Icon!")
                return
            }
        }

        saved := false
        g := Gui("+Owner" . this._gui.Hwnd . " +Resize -MinimizeBox",
            "HTML 직접 수정 - " . bid . " (" . bod.FileName . ")")
        g.SetFont("s9", "Segoe UI")
        g.Add("Text", "x12 y10 w800 h18",
            exists ? full : (full . "   (새로 만듭니다)"))
        g.SetFont("s10", "Consolas")
        ed := g.Add("Edit", "x12 y32 w800 h420 Multi WantReturn WantTab +HScroll", text)
        g.SetFont("s8 c707070", "Segoe UI")
        g.Add("Text", "x12 y460 w800 h30",
            "글자만 다룹니다." . (exists ? " 저장하기 전에 지금 본문을 자동 백업으로 한 벌 남깁니다." : "")
            . " 서식을 크게 바꾸실 거면 [" . Chr(0x2605) . " 클립보드에서 본문 가져오기] 가 훨씬 쉽습니다.")
        g.SetFont("s9 c000000", "Segoe UI")
        ok := g.Add("Button", "x612 y494 w100 h30", "저장")
        no := g.Add("Button", "x722 y494 w90 h30 +Default", "취소")

        ; 쓰기에 실패하면 창을 닫지 않는다. 닫아 버리면 고친 글이 사라진다.
        ok.OnEvent("Click", (*) => (this._WriteBodyHtml(full, ed.Value, exists)
            ? (saved := true, g.Destroy()) : 0))
        no.OnEvent("Click", (*) => g.Destroy())
        g.OnEvent("Close", (*) => g.Destroy())
        g.OnEvent("Escape", (*) => g.Destroy())

        this._gui.Opt("+Disabled")
        g.Show("w824 h536")
        WinWaitClose("ahk_id " . g.Hwnd)
        this._gui.Opt("-Disabled")
        try WinActivate("ahk_id " . this._gui.Hwnd)

        if saved {
            ; 목록의 '파일' 칸과 상태 줄을 바로 새로 고친다 ("비어 있음" 표시가 남지 않게)
            this._RefreshBodyViews()
            this._Note("저장했습니다: " . full . "`n`n[미리 보기] 로 확인해 보세요.")
        }
    }

    ; 본문 파일이 바뀐 뒤 목록 · 미리 보기 · 상태 줄을 다시 그린다.
    _RefreshBodyViews() {
        try this.RefreshBodies()
        try this.RefreshStatus()
    }

    ; ★ 본문을 디스크에 쓰는 **유일한 자리**다. 그래서 여기 한 번만 막으면
    ;   [HTML 직접 수정] 과 [★ 클립보드에서 본문 가져오기] 가 함께 막힌다.
    ;
    ; ★★ 이 주석은 **한동안 거짓이었다.** _ImportBodyFromClipboard 가 여기를 거치지
    ;    않고 CsvStore.WriteTextAtomic 을 직접 불렀다. 그래서 "유일한 자리" 를 막아
    ;    두고도 클립보드 본문 가져오기는 pending 중에 그대로 썼다. 불변을 적어 둔
    ;    주석이 틀리면, 다음 사람은 **확인하지 않고 믿는다.** 그래서 더 나쁘다.
    ;    지금은 두 길이 정말로 여기 하나를 지난다 (제목만 갈아 끼운다).
    _WriteBodyHtml(full, text, exists, title := "HTML 직접 수정") {
        if this._BlockedByPending(title)
            return false
        if (Trim(text) = "") {
            if (MsgBox("본문이 비어 있습니다. 그대로 저장하면 붙여넣을 내용이 없어집니다."
                . "`n`n그래도 저장하겠습니까?", title, "YesNo Icon! Default2") != "Yes")
                return false
        }
        try {
            dir := ""
            SplitPath(full, , &dir)
            if (dir != "" && !DirExist(dir))
                DirCreate(dir)
            ; 본문 HTML 을 덮어쓰기 전에도 한 벌을 남긴다. .bak 이 여기를
            ; 지키고 있었으니, 그 그물을 조용히 없애지 않는다.
            ;
            ; ★ exists 는 **편집기를 열 때**의 값이다. 그 사이에 파일이 생겼을 수
            ;   있으므로(엑셀·다른 창·동기화 폴더) 쓰기 직전에 다시 본다. 낡은
            ;   값을 믿으면 덮어쓰는데도 그물이 없다.
            ; ★ full 을 넘긴다. 표에 적혀 있든 없든 **이 파일은 반드시** 뜬다.
            if (exists || CsvStore.IsRegularFile(full)) {
                snap := this._SnapshotLive(full)
                if (!snap.Ok && !this._Ask("직전 본문을 남겨 두지 못했습니다."
                    . "`n`n  " . snap.Reason
                    . "`n`n지금 저장하면 **옛 본문으로 되돌릴 자리가 없습니다.**"
                    . "`n`n[예]  그래도 저장합니다`n[아니요]  저장하지 않습니다 (고친 글은 창에 그대로 있습니다)",
                    title, true))
                    return false
            }
            CsvStore.WriteTextAtomic(full, text)
        } catch as err {
            MsgBox("파일을 쓰지 못했습니다.`n`n" . err.Message, title, "Icon!")
            return false
        }
        return true
    }

    _OpenDataDir() {
        if (this._dataDir = "" || !DirExist(this._dataDir)) {
            this._Note("설정 폴더를 찾을 수 없습니다.")
            return
        }
        this._RunShell((sh) => sh.OpenPath(this._dataDir, this._dataDir))
    }

    _RunShell(job) {
        if (!IsObject(this._shell)) {
            this._Note("이 창에서는 바깥 프로그램을 열 수 없습니다.")
            return
        }
        try {
            job.Call(this._shell)
        } catch as err {
            MsgBox("열지 못했습니다.`n`n" . err.Message,
                SettingsWindow.WindowTitle(this._version), "Icon!")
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
    static ImportPreviewText(bid, name, full, exists, currentHtml, saveDoc, removed, currentNote := "", textOnly := false) {
        rule := "━━━━━━━━━━━━━━━━━━━━"
        gone := IsObject(removed) ? HtmlTidy.RemovedText(removed) : ""
        head := bid . " (" . name . ") 의 본문을 " . (exists ? "덮어씁니다." : "새로 만듭니다.")
            . "`n파일: " . full
            . (exists ? "`n덮어쓰기 전에 지금 본문을 자동 백업으로 한 벌 남깁니다." : "")
            . (textOnly
                ? "`n★ 클립보드에 서식 없이 글자만 있어서 글자로 가져옵니다. 줄바꿈만 남고 굵기 · 색 같은 서식은 없습니다."
                : "`n걸러낸 것: " . (gone = "" ? "없음" : gone . " (서식은 그대로입니다)"))
            . "`n(HTML 의 줄바꿈은 읽기 쉽게 넣은 것입니다. 저장되는 내용은 ④ 그대로입니다)"

        curText := exists ? (currentNote != "" ? currentNote : HtmlTidy.ToText(currentHtml)) : "(새 파일입니다)"
        curHtml := exists ? (currentNote != "" ? currentNote : HtmlTidy.Readable(currentHtml)) : "(새 파일입니다)"

        return head
            . "`n`n" . rule . " ① 지금 본문 (글자만) " . rule . "`n" . curText
            . "`n`n" . rule . " ② 바뀔 본문 (글자만) " . rule . "`n" . HtmlTidy.ToText(saveDoc)
            . "`n`n" . rule . " ③ 지금 HTML (파일 그대로) " . rule . "`n" . curHtml
            . "`n`n" . rule . " ④ 저장될 HTML (걸러낸 뒤) " . rule . "`n" . HtmlTidy.Readable(saveDoc)
    }

    ; 클립보드의 내용을 본문 HTML 파일로 저장한다. 가장 많이 쓰는 길.
    ; Outlook 서식이 있으면 그대로, 없으면 글자만 (줄바꿈만 남는다).
    _ImportBodyFromClipboard() {
        ; ★ 쓰기 직전에도 _WriteBodyHtml 이 한 번 더 막지만, 여기서 먼저 막는다.
        ;   복사해 오고 덮어쓸지 답하신 **뒤에** 거절당하면 헛일이 된다.
        if this._BlockedByPending("클립보드에서 본문 가져오기")
            return
        bid := this._SelectedBodyId()
        if (bid = "") {
            this._NeedSelection("서식을 넣을 본문을 먼저 고르세요.")
            return
        }
        if (!IsObject(this._clip)) {
            this._Note("이 창에서는 클립보드를 읽을 수 없습니다.")
            return
        }

        html := ""
        try {
            html := this._clip.GetHtmlFragment()
        } catch as err {
            this._Note("클립보드를 읽지 못했습니다.`n`n" . err.Message)
            return
        }
        ; ★ 서식이 없으면 글자만이라도 가져온다 (1.5). 메모장 · 웹 · 엑셀에서 복사한 글은
        ;   HTML 이 없다. 줄바꿈만 살려 HtmlTidy.FromText 가 문서로 바꾸고, 같은 확인 창 · 백업 ·
        ;   쓰기 길을 지난다.
        textOnly := false
        plain := ""
        if (Trim(html) = "") {
            try plain := this._clip.GetText()
            if (Trim(plain, " `t`r`n") = "") {
                this._Note("클립보드에 가져올 내용이 없습니다."
                    . "`n`nOutlook 에서 본문을 고른 뒤 Ctrl+C 로 복사하거나,"
                    . " 어디서든 글자를 복사한 뒤 다시 눌러주세요.")
                return
            }
            textOnly := true
        }

        bod := this._ses.Bodies[this._ses.BodyIndexById(bid)]
        full := this._BodyFullPath(bod.FileName)
        if (full = "") {
            this._Note("설정 폴더를 알 수 없습니다.")
            return
        }

        exists := CsvStore.IsRegularFile(full)

        ; ★ 메일에서 아무 일도 하지 않는 것만 걸러낸다 (HtmlTidy.Clean, 1.4.2). 웹 · 전자 앱에서
        ;   복사하면 화면용 계산값(CSS 변수 · 앱 전용 속성 · data-)이 통째로 딸려 온다.
        ;   서식(나머지 style · class)은 그대로다 - 버튼 이름이 "서식 그대로" 다.
        ; 머리를 붙여 IE7 호환 모드를 벗어나고 인코딩을 못 박는다 (SPEC §6.3)
        if textOnly {
            tidy := ""
            doc := HtmlTidy.FromText(plain)
        } else {
            tidy := HtmlTidy.Clean(html)
            doc := HtmlTidy.WrapDocument(tidy.Html)
        }

        ; 지금 파일. 인코딩이 확실하지 않으면 읽지 않는다 - 보여주지 못한다고 말하고 넘어간다
        ; (덮어쓰기는 할 수 있다. 덮어쓰기 전에 자동 백업이 그 파일을 그대로 남긴다).
        currentHtml := ""
        currentNote := ""
        if exists {
            try {
                currentHtml := CsvStore.ReadText(full)
            } catch as err {
                currentNote := "(지금 파일을 읽지 못해 보여 드릴 수 없습니다: " . err.Message . ")"
            }
        }

        ; ★ 무엇이 무엇으로 바뀌는지 **전과 후를** 보여주고 묻는다 (1.4.2, 사장님 제안).
        ;   전에는 파일 이름과 글자 수만 보여줘서, 클립보드에 무엇이 들어 있는지 모르는 채로
        ;   [예] 를 눌러야 했다. 긴 글을 자르지 않는 창(_AskLongConfirm, 기본 [아니오])을
        ;   크게 띄운다.
        if !this._AskLongConfirm("클립보드에서 본문 가져오기"
            , SettingsWindow.ImportPreviewText(bid, bod.Name, full, exists, currentHtml, doc, tidy, currentNote, textOnly)
            , 940, 560)
            return

        ; ★★ **_WriteBodyHtml 을 지난다.** 전에는 여기서 폴더 만들기·스냅샷·원자적
        ;    쓰기를 **똑같이 베껴** 갖고 있었고, 그래서 pending 관문만 빠져 있었다.
        ;    같은 일을 두 벌 적어 두면 한쪽에만 생긴 관문은 반드시 빠진다.
        if !this._WriteBodyHtml(full, doc, exists, "클립보드에서 본문 가져오기")
            return
        this._RefreshBodyViews()
        this._Note("저장했습니다: " . full . "`n`n[미리 보기] 로 확인해 보세요.")
    }

    ; ==========================================================================
    ; 탭 4 동작: 이 PC 설정
    ; ==========================================================================

    ; 컨트롤의 값을 SettingsStore 에 넣고 파일에 쓴다.
    ; ★ 하나라도 거부되면 **아무것도 저장하지 않는다.** 반쯤 적용된 설정으로
    ;   Outlook 에 키를 보내는 것이 가장 위험하다. 그래서 먼저 사본에 전부 넣어 본다.
    _SaveSettings() {
        if !IsObject(this._settings) {
            this._Note("이 창에서는 설정을 고칠 수 없습니다.")
            return
        }

        wanted := Map()
        wanted.CaseSense := "Off"
        wanted["ForwardKey"] := SettingsWindow.KeyFromLabel(this._setCtrls["ForwardKey"].Text)
        wanted["TimingPreset"] := Trim(this._setCtrls["TimingPreset"].Text)
        wanted["CcToBodyTabs"] := Trim(this._setCtrls["CcToBodyTabs"].Text)
        wanted["RestoreClipboard"] := this._setCtrls["RestoreClipboard"].Value ? "1" : "0"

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
                bad.Push(err.Message)
            }
        }
        if (bad.Length > 0) {
            body := "고칠 수 없는 값이 있어 아무것도 저장하지 않았습니다.`n`n"
            for line in bad
                body .= "  - " . line . "`n"
            MsgBox(body, "설정 저장", "Icon!")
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
            this._Note("설정을 저장하지 못했습니다. 화면의 값은 그대로 두었습니다.`n`n" . err.Message)
            return
        }

        this.RefreshSettingsTab()
        this._Note("이 PC 설정을 저장했습니다. 다음 전달부터 적용됩니다.")
    }

    _ResetSettings() {
        if !IsObject(this._settings)
            return
        if (MsgBox("이 탭의 값을 전부 기본값으로 되돌리겠습니까?"
            . "`n`n아직 저장하지는 않습니다. [설정 저장] 을 눌러야 파일에 기록됩니다.",
            "기본값으로", "YesNo Icon? Default2") != "Yes")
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
        this._Note("기본값을 넣었습니다. [설정 저장] 을 누르면 기록됩니다.")
    }

    ; (1.4.1 에 [Tab 이동 테스트] 를 지웠다. 본문까지의 Tab 횟수 하나로 충분하다 -
    ;  본문이 다른 칸에 들어가면 ⑤의 횟수를 하나 늘리거나 줄인다.)

    ; ==========================================================================
    ; 프리셋 불러오기
    ;
    ; presets 폴더에 둔 변형 중에서 고른다. **네 칸 각각 "바꾸지 않음" 이 기본**이라,
    ; 수신자 그룹만 최신으로 받아 오는 것 같은 일이 된다.
    ;
    ; ★ 고르자마자 적용되지 않는다. 섞어서 후보를 만들고 → 무엇이 달라지는지 보여주고
    ;   → 받아들여야 작업 사본에 들어가고 → [저장] 을 눌러야 파일이 된다.
    ;   [엑셀 다시 읽기] 와 **같은 길**이다 (_AdoptParts).
    ; ==========================================================================

    static PresetTables := [ApprovalLevel, MenuRow, RecipientEntry, BodyTemplate]
    static KeepText := "(바꾸지 않음)"






    ; 읽어 온 네 표를 받아들일지 묻고, 받아들이면 작업 사본을 갈아 끼운다.
    ; ==========================================================================
    ; 자동 스냅샷 - 덮어쓰기 **직전에, 디스크에 있는 것을** 한 벌로 남긴다
    ;
    ; ★ .bak1~5 를 대신한다. 묻지 않는다 - 묻는 경고는 급할 때 눌러서 지나가게
    ;   되고, 그물은 바로 그때 가장 필요하다.
    ;
    ; ★★ 1.1.6 에서 두 가지를 바로잡았다. 둘 다 검수에서 지적받은 것이고, 둘 다
    ;    "그물이 있다고 말하면서 없었다" 는 같은 종류의 잘못이다.
    ;
    ;    1. **평소 [저장] 에는 스냅샷이 없었다.** _DoSave 는 완료 메시지에서
    ;       "직전 설정은 presets\_snapshots 에 한 벌 남겼습니다" 라고 말했지만
    ;       (없어진) 저장 길에는 스냅샷이 한 줄도 없었다. 프리셋을 불러올
    ;       때만 떴다. 즉 가장 흔한 덮어쓰기에 그물이 없었다
    ;
    ;    2. **화면을 떴다.** 작업 사본(= 화면 내용)을 써 냈으므로, 방금 잘못
    ;       고친 것이 스냅샷에도 들어갔다. 되돌리려고 여는 폴더에 틀린 것이 들어
    ;       있으면 그물이 아니라 함정이다
    ;
    ;    그래서 자리를 옮겼다: **디스크를 덮어쓰는 길 하나하나의 바로 앞**에서
    ;    **디스크에 있는 파일을 그대로 복사한다** (Repository.CopyLiveSet).
    ;    쓰는 곳이 _SaveNow · _WriteBodyHtml · _ImportBodyFromClipboard 셋이고,
    ;    셋 다 이 함수 하나를 지나간다.
    ;
    ; 되돌리기는 presets\_snapshots\<날짜시각>\ 의 파일을 설정 폴더로 복사하면
    ; 끝이다. 파일 이름이 같아서 이름을 바꿀 일이 없다. 그 방법은 그 폴더의
    ; README.txt 에 적혀 있다 - 정작 필요한 날에는 설명을 찾을 여유가 없다.
    ; ==========================================================================

    ; 남겨 둘 벌 수. 넘치면 오래된 것부터 휴지통으로 보낸다.
    static SnapshotKeep := 10

    ; 디스크에 있는 지금 설정을 한 벌 남긴다.
    ; 돌려주는 것: { Ok: true/false, Dir: "폴더", Reason: "못 뜬 이유" }
    ;
    ; mustInclude: "이 파일을 지금 덮어쓸 참이다" 라고 알려 주는 설정 폴더 안의 경로.
    ;   표에 적혀 있든 없든 반드시 뜬다.
    ;
    ; ★ 실패를 숨기지 않는다. 전에는 "" 를 돌려주고 "이어지는 저장도 같은 이유로
    ;   실패할 것이다" 라고 적어 두었는데, 그 추측이 틀렸다. _snapshots 폴더만
    ;   막혀 있고 설정 폴더는 멀쩡한 경우가 있다 - 그러면 그물 없이 조용히 덮어쓴다.
    ;
    ; ★★ **온전한 한 벌만 Ok 다.** 한 장이라도 못 떴으면(표가 빠졌든 본문 복사가
    ;    막혔든) false 다. 전에는 "하나라도 복사했으면 Ok" 였고, 그러면 표는 떴는데
    ;    본문이 빠진 벌을 들고 "남겼습니다" 라고 말했다. 되돌리는 날에야 본문이
    ;    없는 것을 알게 된다. 그런 벌은 **치우기(Prune)도 하지 않는다** - 온전한
    ;    옛 벌을 밀어내서는 안 된다.
    _SnapshotLive(mustInclude := "") {
        if (!IsObject(this._repo) || this._dataDir = "")
            return { Ok: false, Dir: "", Reason: "설정 폴더를 알 수 없습니다." }
        if !HasMethod(this._repo, "CopyLiveSet")
            return { Ok: false, Dir: "", Reason: "이 창에서는 자동 백업을 남길 수 없습니다." }
        dir := this._FreeSnapshotDir()
        if (dir = "")
            return { Ok: false, Dir: "", Reason: "남길 폴더 이름을 만들지 못했습니다." }
        res := ""
        try {
            res := this._repo.CopyLiveSet(dir, mustInclude)
        } catch as err {
            return { Ok: false, Dir: "", Reason: err.Message }
        }
        if !IsObject(res)
            return { Ok: false, Dir: "", Reason: "자동 백업 결과를 알 수 없습니다." }
        if (res.Copied.Length = 0) {
            why := (res.Incomplete.Length > 0)
                ? res.Incomplete[1]
                : "설정 폴더에 남길 파일이 없습니다."
            return { Ok: false, Dir: "", Reason: why }
        }
        if (res.Incomplete.Length > 0) {
            ; 일부만 떴다. 쌓인 온전한 벌을 밀어내지 않도록 치우지 않는다.
            why := res.Incomplete[1]
            if (res.Incomplete.Length > 1)
                why .= " (외 " . (res.Incomplete.Length - 1) . "건)"
            return { Ok: false, Dir: dir, Reason: "한 벌이 온전하지 않습니다 — " . why }
        }
        this._PruneSnapshots()
        return { Ok: true, Dir: dir, Reason: "" }
    }

    ; 아직 쓰이지 않은 스냅샷 폴더 경로. 못 찾으면 "".
    ;
    ; ★ 같은 초에 두 번 뜰 수 있다. [저장] 과 [HTML 직접 수정] 이 연달아 일어나면
    ;   AppPaths.NewSnapshotStamp() 는 같은 이름을 준다. 그 자리에 그대로 쓰면
    ;   **먼저 뜬 한 벌이 사라진다** - 그물이 그물을 지운다.
    _FreeSnapshotDir() {
        stamp := AppPaths.NewSnapshotStamp()
        base := AppPaths.SnapshotDir(this._dataDir, stamp)
        if (base = "")
            return ""
        if !DirExist(base)
            return base
        i := 2
        while (i <= 99) {
            cand := AppPaths.SnapshotDir(this._dataDir, stamp . "-" . i)
            if !DirExist(cand)
                return cand
            i += 1
        }
        return ""
    }

    ; 오래된 벌을 휴지통으로 보낸다.
    ; ★ 바로 지우지 않는다. 이것이 마지막 그물이므로, 그물을 치우는 일조차
    ;   되돌릴 수 있어야 한다.
    _PruneSnapshots() {
        sets := AppPaths.SnapshotSets(this._dataDir)
        i := SettingsWindow.SnapshotKeep + 1
        while (i <= sets.Length) {
            try FileRecycle(sets[i].Path)
            i += 1
        }
    }

    ; 스냅샷이 쌓이는 폴더를 연다. 지우는 화면을 만들지 않는다 -
    ; 무엇을 지우는지 눈으로 보면서 지우는 쪽이 안전하고, 버튼도 하나 덜 늘어난다.
    _OpenSnapshotsFolder() {
        dir := AppPaths.SnapshotsDir(this._dataDir)
        if (dir = "") {
            this._Note("설정 폴더를 알 수 없습니다.")
            return
        }
        if !DirExist(dir) {
            this._Note("아직 자동으로 남긴 것이 없습니다." . "`n`n"
                . "설정을 덮어쓸 때 이 폴더에 직전 상태를 한 벌씩 남깁니다." . "`n"
                . dir)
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
        answer := false
        g := Gui("+Owner" . this._gui.Hwnd . " -MinimizeBox", title)
        g.SetFont("s9", "Consolas")
        g.Add("Edit", "x12 y12 w" . w . " h" . h . " ReadOnly Multi -Wrap +HScroll", body)
        g.SetFont("s9", "Segoe UI")
        ok := g.Add("Button", "x" . (w - 208) . " y" . (h + 22) . " w110 h30", "예, 반영한다")
        no := g.Add("Button", "x" . (w - 88) . " y" . (h + 22) . " w100 h30 +Default", "아니오")
        ok.OnEvent("Click", (*) => (answer := true, g.Destroy()))
        no.OnEvent("Click", (*) => g.Destroy())
        g.OnEvent("Close", (*) => g.Destroy())
        g.OnEvent("Escape", (*) => g.Destroy())

        this._gui.Opt("+Disabled")
        g.Show("w" . (w + 24) . " h" . (h + 64))
        ; 처음 초점은 [아니오] 에 둔다. 글 칸이 초점을 받으면 글 전체가 선택된 채(파랗게)
        ; 열려 읽기 어렵다 - 서식 가져오기 확인 창을 미리 볼 때 찾았다. Enter 도 [아니오] 다.
        try no.Focus()
        WinWaitClose("ahk_id " . g.Hwnd)
        this._gui.Opt("-Disabled")
        try WinActivate("ahk_id " . this._gui.Hwnd)
        return answer
    }


    _ShowValidation() {
        res := ""
        try {
            res := this._ses.Validate()
        } catch as err {
            MsgBox("검증 중 오류가 났습니다.`n`n" . err.Message, "검증", "Icon!")
            return
        }
        ; 보이는 글자가 없는 본문은 오류가 아니라 경고다 (전달은 되지만 붙여넣을 글이 없다)
        for bid in this._EmptyBodyIds()
            res.AddWarning("본문 " . bid, "HTML 파일에 보이는 글자가 없습니다", "본문 탭에서 채워 주세요")
        if (res.Errors.Length = 0 && res.Warnings.Length = 0) {
            this._Note("지금 쓰이고 있는 설정에 문제가 없습니다.")
            return
        }
        body := ""
        if (res.Errors.Length > 0) {
            body .= "[고쳐야 저장됩니다]`n"
            for e in res.Errors
                body .= "  - " . e . "`n"
            body .= "`n"
        }
        if (res.Warnings.Length > 0) {
            body .= "[알아두면 좋은 것 — 저장은 됩니다]`n"
            for w in res.Warnings
                body .= "  - " . w . "`n"
        }
        this._ShowText("검증 결과", body)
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
        return (MsgBox(text, title, defaultNo ? "YesNo Icon! Default2" : "YesNo Icon? Default1") = "Yes")
    }


    ; 목록에서 하나 고르게 한다. 고른 번호(1부터) 또는 취소면 0.
    ; ★ [Tab 이동 테스트] 가 쓴다. 표 편집은 사라졌지만 이 물음은 남는다.
    _AskChoice(title, prompt, items, preselect := 1) {
        got := this._Form(title, [{ Key: "pick", Label: prompt, Type: "choice"
            , Items: items, Value: (items.Has(preselect) ? items[preselect] : "") }], 620)
        if !IsObject(got)
            return 0
        want := Trim(String(got["pick"]))
        for i, text in items {
            if (String(text) = want)
                return i
        }
        return 0
    }

    ; ==========================================================================
    ; 통합문서 - 이 판에서 표를 고치는 유일한 길
    ; ==========================================================================

    ; 통합문서를 열어 준다. 없으면 **지금 설정으로 만들어** 준다.
    ;
    ; ★ 시작할 때 조용히 만들지 않는다. 그러면 사용자가 모르는 사이에 "원본" 이
    ;   하나 더 생기고, 그 뒤에 앱에서 무엇을 고치면 둘이 어긋난다. 처음 누르실 때
    ;   확인을 받고 만든다.
    _EditInExcel() {
        if this._BlockedByPending("통합문서 열기")
            return
        if !this._AdoptLegacyWorkbook("엑셀에서 편집하기")
            return
        path := WorkbookService.PathFor(this._dataDir)
        if (path = "") {
            this._Note("설정 폴더를 찾을 수 없습니다.")
            return
        }

        if (FileExist(path) = "") {
            if !this._Ask("통합문서가 아직 없습니다. 지금 설정으로 만들까요?" . "`n`n"
                . "    " . path . "`n`n"
                . "만든 뒤로는 **이 통합문서가 설정의 원본**입니다."
                . " 고치고 저장하신 뒤 [엑셀에서 읽어오기] 를 누르시면 반영됩니다.",
                "엑셀에서 편집하기")
                return
            res := this._Workbook().Create(this._Parts(), path)
            if !res.Ok {
                this._Note(res.Problem)
                return
            }
        }

        this._Note("통합문서를 엽니다." . "`n`n" . "    " . path . "`n`n"
            . "고치신 뒤 **엑셀에서 저장하고 닫은 다음** [엑셀에서 읽어오기] 를"
            . " 눌러 주세요. 저장하지 않은 수정은 파일에 들어 있지 않아 빠집니다.")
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
        legacy := WorkbookService.LegacyPathFor(this._dataDir)
        if (legacy = "")
            return true
        if !this._Ask("앞선 판의 이름으로 된 통합문서가 있습니다." . "`n`n"
            . "    " . legacy . "`n`n"
            . "이 판부터 통합문서 이름은 " . WorkbookService.FileName . " 입니다."
            . " 이름만 바꿔서 계속 쓸까요? 내용은 그대로입니다." . "`n`n"
            . "[예]  이름을 바꾸고 계속합니다" . "`n"
            . "[아니요]  아무것도 하지 않습니다", title)
            return false
        res := WorkbookService.AdoptLegacy(this._dataDir)
        if !res.Ok {
            this._Note(res.Problem)
            return false
        }
        return true
    }

    ; 통합문서를 읽어 **검증 -> 차이 -> 승인 -> 발행** 한 걸음으로 끝낸다.
    _ImportFromExcel() {
        if this._BlockedByPending("읽어오기")
            return
        if !this._AdoptLegacyWorkbook("엑셀에서 읽어오기")
            return
        path := WorkbookService.PathFor(this._dataDir)
        got := this._Workbook().ReadCandidate(path)
        if !got.Ok {
            this._Note(got.Problem)
            return
        }

        ; 쓸 수 없는 설정이면 들여놓지 않는다 (본문 파일 누락 등).
        ;
        ; ★★ **검사가 터지는 것은 "문제 없음" 이 아니다.**
        ;
        ;    전에는 `try refusal := ...` 로 감싸 놓았다. 그러면 검사 자체가 던질 때
        ;    (예: `enabled` 칸에 `banana` 가 들어 있어 ParseBool 이 던진다) 예외가
        ;    삼켜지고 refusal 이 "" 로 남아 **그대로 발행된다.** 쓸 수 없는 설정이
        ;    디스크에 들어가고, 그다음 앱이 못 뜬다. 검토에서 잡았다.
        ;    검사는 **닫히는 쪽으로** 실패해야 한다.
        ; ★ CandidateCheck 가 **스냅샷 되돌리기와 같은 검사**다. 검사가 두 군데
        ;   있으면 어긋난다.
        ; ★ HTML 파일이 없는 본문은 **빈 본문 파일을 만들어 주겠다고 묻는다** (1.5). 새 본문을
        ;   더할 때 파일을 따로 만들어 넣던 번거로움을 없앤다. 파일은 **받아들이신 뒤에**
        ;   (발행 직전) 만든다 - 차이 확인에서 [아니오] 하면 아무것도 남지 않는다.
        ;   [아니오] 면 아래 검사가 전과 같은 문구로 거절한다. 되돌리기(스냅샷)는 이 길이 아니다.
        toCreate := []
        missing := []
        try {
            missing := CandidateCheck.MissingBodyFiles(this._dataDir, got.Parts.Bodies)
        } catch {
            missing := []
        }
        if (missing.Length > 0) {
            list := ""
            for m in missing
                list .= (list = "" ? "" : ", ") . m.BodyId . " (" . m.FileName . ")"
            if this._Ask("HTML 파일이 없는 본문이 " . missing.Length . "개 있습니다: " . list
                . ". 빈 본문 파일을 만들고 계속할까요?" . "`n`n"
                . "[예]  빈 파일을 만들고 읽어오기를 이어갑니다 (만든 뒤 본문 탭에서 채우세요)" . "`n"
                . "[아니요]  아무것도 하지 않습니다", "엑셀에서 읽어오기") {
                for m in missing {
                    ; ★ 후보의 둘째 자리(bodies 폴더 안)에 만든다. 첫째 자리는 설정 폴더 바로
                    ;   아래라서 옛 bodies.csv 의 "templates/…" 이름용이다 - 새 본문까지 거기
                    ;   만들면 설정 파일들 사이에 HTML 이 흩어진다. 어느 쪽이든 엔진 · 설정 창이
                    ;   두 자리를 다 보므로 만든 파일은 찾아진다.
                    cands := BodyTemplate.PathCandidates(this._dataDir, m.FileName)
                    if (cands.Length > 1)
                        toCreate.Push(cands[2])
                }
            }
        }

        refusal := ""
        try {
            willExist := []
            for p in toCreate
                willExist.Push(Trim(SubStr(p, StrLen(RTrim(this._dataDir, " `t\/")) + 1), " `t\"))
            refusal := CandidateCheck.Refusal(this._dataDir, got.Parts, willExist)
        } catch as err {
            this._Note("통합문서의 설정을 검사하다 막혔습니다. 들여놓지 않았습니다."
                . " 설정은 그대로입니다." . "`n`n" . err.Message)
            return
        }
        if (refusal != "") {
            this._Note("통합문서의 설정을 쓸 수 없어 들여놓지 않았습니다."
                . " 설정은 그대로입니다." . "`n`n" . refusal)
            return
        }

        ; ★ 차이를 못 내면 **보여줄 것이 없으므로 승인을 받을 수 없다.** 조용히
        ;   넘어가면 "무엇이 달라지는지 보여준다" 는 약속이 거짓이 된다.
        diff := ""
        try {
            diff := TableDiff.Compare(this._repo.Parts(), got.Parts)
        } catch as err {
            this._Note("무엇이 달라지는지 계산하다 막혔습니다. 들여놓지 않았습니다."
                . " 설정은 그대로입니다." . "`n`n" . err.Message)
            return
        }
        body := "통합문서를 읽었습니다." . "`n`n"
        if IsObject(diff) {
            if !diff.HasChanges {
                ; 표는 그대로여도, 위에서 승인하신 빈 본문 파일은 만든다. 발행은 하지 않는다.
                if (toCreate.Length > 0) {
                    made := []
                    if !this._CreateEmptyBodies(toCreate, made) {
                        this._RemoveCreatedBodies(made)
                        return
                    }
                    this._RefreshBodyViews()
                    this._Note("통합문서가 지금 설정과 같습니다. 바꿀 표는 없습니다." . "`n`n"
                        . "빈 본문 파일 " . made.Length . "개를 만들었습니다. 본문 탭에서 채워 주세요.")
                    return
                }
                this._Note("통합문서가 지금 설정과 같습니다. 바꿀 것이 없습니다.")
                return
            }
            body .= diff.Summary . "`n`n"
            for line in diff.Lines
                body .= line . "`n"
            for f in diff.Flags
                body .= "`n★ 실수로 보이는 것: " . f
        }
        for w in got.Parts.Warnings
            body .= "`n★ " . w
        body .= "`n`n받아들이면 표 네 장을 **함께** 기록하고, 직전 설정은 자동 백업으로"
            . " 한 벌 남깁니다. 잘못 들어갔으면 [일반] 탭의 [" . SettingsWindow.RestoreLabel . "] 로 돌아갈 수 있습니다."

        if !this._AskLongConfirm("엑셀에서 읽어오기", body)
            return

        ; 받아들이셨으니 빈 본문 파일을 만든다. 하나라도 못 만들면 표를 들여놓지 않는다
        ; (파일 없는 본문을 가리키는 표가 되므로).
        made := []
        if !this._CreateEmptyBodies(toCreate, made) {
            this._RemoveCreatedBodies(made)
            return
        }

        src := Map()
        src["kind"] := "workbook"
        src["path"] := SettingsPublisher.Relative(this._dataDir, path)
        src["sha256"] := got.Fingerprint
        ; ★ made 를 넘긴다: 직전 설정 백업은 **빈 파일이 생기기 전의 모습**이어야 한다.
        ;   백업에 빈 파일이 들어 있으면, 나중에 그 백업으로 되돌릴 때 그 사이 사용자가
        ;   채운 본문을 빈 파일로 덮어쓴다.
        ok := false
        try {
            ok := this._PublishParts(got.Parts, src, "workbook-import", "엑셀에서 읽어오기", made)
        } catch as err {
            this._CleanupAfterFailedImport(made)
            throw err
        }
        ; 발행이 실패하면 방금 만든 빈 파일을 남기지 않는다 (표는 그대로인데 파일만 남는다).
        if !ok
            this._CleanupAfterFailedImport(made)
    }

    ; ★ 발행이 실패했어도 **표가 이미 바뀌었을 수 있다.** 적용 기록을 못 쓰는 따위로 끝나면
    ;   하던 일(pending)이 남고, 다음 시작에 표를 다시 적용한다 - 그때 표는 방금 만든 파일을
    ;   가리킨다. 그러니 pending 이 남아 있으면 파일을 지우지 않는다.
    _CleanupAfterFailedImport(made) {
        if (this._dataDir != "" && SettingsPublisher.HasPending(this._dataDir))
            return
        this._RemoveCreatedBodies(made)
    }

    ; 빈 본문 파일을 만든다. 만든 것만 created 에 담는다. 하나라도 못 만들면 false.
    ;
    ; ★ **만들기는 덮어쓰지 않는다.** 임시 파일에 쓴 뒤 덮어쓰기 없는 이동으로 놓는다
    ;   (CsvStore.CreateTextIfAbsent). 사이에 사용자나 동기화가 만든 파일이 있으면 그
    ;   파일을 그대로 두고 건너뛴다 - 우리가 만든 것이 아니므로 created 에도 넣지 않는다.
    _CreateEmptyBodies(paths, created) {
        empty := HtmlTidy.EmptyDocument()
        for p in paths {
            if CsvStore.IsRegularFile(p)
                continue
            if (FileExist(p) != "") {
                this._Note("본문 파일을 만들 자리에 같은 이름의 폴더가 있습니다:`n" . p)
                return false
            }
            try {
                if CsvStore.CreateTextIfAbsent(p, empty)
                    created.Push(p)
            } catch as err {
                this._Note("본문 파일을 만들지 못했습니다.`n`n" . err.Message)
                return false
            }
        }
        return true
    }

    ; 이 읽어오기가 만든 파일을 지운다. **우리가 쓴 빈 문서 그대로일 때만** 지운다 -
    ; 그 사이 사용자가 채웠다면 그 글을 건드리지 않는다.
    _RemoveCreatedBodies(created) {
        empty := StrReplace(HtmlTidy.EmptyDocument(), "`r`n", "`n")
        for p in created {
            try {
                if (CsvStore.IsRegularFile(p)
                    && StrReplace(CsvStore.ReadText(p), "`r`n", "`n") == empty)
                    FileDelete(p)
            }
        }
    }

    ; 자동 백업 한 벌로 되돌린다. 표와 본문을 **한 묶음**으로 본다.
    ; (안에서는 여전히 snapshot 이라고 부른다 - 폴더 이름 presets\_snapshots 도 그대로다.
    ;  화면에 나오는 말만 "자동 백업" 이다. 1.4.1)
    _RestoreSnapshot() {
        if this._BlockedByPending("되돌리기")
            return
        sets := []
        try sets := AppPaths.SnapshotSets(this._dataDir)
        if (sets.Length = 0) {
            this._Note("되돌릴 수 있는 한 벌이 없습니다." . "`n`n"
                . "자동 백업은 설정을 덮어쓰기 직전에 저절로 남습니다."
                . " 아직 한 번도 바꾸지 않으셨다면 없는 것이 정상입니다.")
            return
        }

        labels := []
        for one in sets
            labels.Push(SettingsWindow.StampText(one.Stamp))
        pick := this._AskChoice(SettingsWindow.RestoreLabel
            , "어느 때로 되돌릴까요? (최근 것이 위에 있습니다)" . "`n"
            . "읽어오기 · 본문 저장 · 되돌리기 직전마다 자동으로 남긴 설정입니다.", labels, 1)
        if (pick = 0)
            return

        plan := SnapshotRestore().Plan(this._dataDir, sets[pick].Path)
        if !plan.Ok {
            this._Note(plan.Problem)
            return
        }
        if !plan.HasChanges {
            this._Note("그 한 벌은 지금 설정과 같습니다. 바꿀 것이 없습니다.")
            return
        }

        if !this._AskLongConfirm(SettingsWindow.RestoreLabel
            , SettingsWindow.StampText(sets[pick].Stamp) . " 로 되돌립니다." . "`n`n"
            . SnapshotRestore.Summary(plan) . "`n`n"
            . "되돌리기 직전의 설정도 자동 백업으로 한 벌 남깁니다.")
            return

        src := Map()
        src["kind"] := "snapshot"
        src["path"] := SettingsPublisher.Relative(this._dataDir, sets[pick].Path)
        this._PublishFiles(plan.Files, sets[pick].Path, src, "snapshot-restore"
            , SettingsWindow.RestoreLabel)
    }

    ; ==========================================================================
    ; 발행 - 두 길이 같은 함수를 지난다
    ;
    ; ★ 길이 둘이면 어긋난다. 읽어오기와 되돌리기가 **같은** 발행을 탄다.
    ; ==========================================================================

    ; 후보 한 벌(모델 배열)을 기록한다.
    ; justCreated: 이번 읽어오기가 막 만든 빈 본문 파일. 직전 설정 백업에서 뺀다.
    _PublishParts(parts, source, operation, title, justCreated := "") {
        stage := (dir) => this._repo.WriteParts(parts, dir)
        return this._Publish(AppPaths.NewTables, stage, source, operation, title, justCreated)
    }

    ; 자동 백업을 뜨되 justCreated(방금 만든 파일)는 백업에서 뺀다.
    _SnapshotLiveWithout(mustInclude, justCreated) {
        snap := this._SnapshotLive(mustInclude)
        if (!IsObject(justCreated) || !IsObject(snap) || snap.Dir = "")
            return snap
        root := RTrim(this._dataDir, " `t\/")
        for p in justCreated {
            rel := Trim(SubStr(p, StrLen(root) + 1), " `t\/")
            if (rel = "")
                continue
            try {
                if CsvStore.IsRegularFile(snap.Dir . "\" . rel)
                    FileDelete(snap.Dir . "\" . rel)
            }
        }
        return snap
    }

    ; 스냅샷의 파일들을 그대로 기록한다 (표 + 본문 HTML).
    _PublishFiles(files, fromDir, source, operation, title) {
        stage := (dir) => SettingsWindow.CopyInto(files, fromDir, dir)
        this._Publish(files, stage, source, operation, title)
    }

    static CopyInto(files, fromDir, toDir) {
        for rel in files {
            src := RTrim(fromDir, "\/") . "\" . rel
            dst := RTrim(toDir, "\/") . "\" . rel
            if (FileExist(src) = "")
                throw Error("되돌릴 파일이 없습니다: " . rel)
            parent := ""
            SplitPath(dst, , &parent)
            if (parent != "" && !DirExist(parent))
                DirCreate(parent)
            FileCopy(src, dst, true)
        }
    }

    _Publish(files, stage, source, operation, title, justCreated := "") {
        ; ★★ **덮어쓸 파일을 전부 스냅샷에 알려 준다.**
        ;
        ;    전에는 `this._SnapshotLive()` 를 인자 없이 불렀다. 그러면 CopyLiveSet 은
        ;    표 네 장과 `bodies\` 와 **지금 표가 참조하는** 본문만 뜬다. 복원이
        ;    덮어쓰는 본문 중 표가 참조하지 않는 것(아직 안 쓰는 새 본문, 뿌리에 떠
        ;    있는 옛 본문)은 **되돌릴 자리 없이 사라진다.**
        ;
        ;    Repository.CopyLiveSet 의 주석이 이미 그 규칙을 적고 있었다 - "부르는
        ;    쪽이 이 파일을 지금 덮어쓸 참이라고 알려 주는 경로. 표에 적혀 있든 없든
        ;    반드시 뜬다." 발행 쪽이 그것을 지키지 않고 있었다. 검토에서 잡았다.
        pub := SettingsPublisher({ AppVersion: this._version })
        res := pub.Publish(this._dataDir, files, stage
            , () => this._SnapshotLiveWithout(files, justCreated), source, operation)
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
        activated := true
        activateProblem := ""
        try {
            this._repo.Load()
            this._ses := this._repo.OpenDraft()
            ; ★ [일반] 탭은 다시 채우지 않는다. 저장하지 않은 이 PC 설정이 사라진다.
            this.RefreshTablesAndStatus()
        } catch as err {
            activated := false
            activateProblem := err.Message
        }
        if (activated && IsObject(this._onApplied)) {
            try this._onApplied.Call()
            catch as err {
                activated := false
                activateProblem := err.Message
            }
        }

        tail := ""
        if (res.SnapshotDir != "") {
            stampName := ""
            SplitPath(res.SnapshotDir, &stampName)
            tail := "`n`n직전 설정은 presets\_snapshots\" . stampName . " 에 한 벌 남겼습니다."
        }

        if !activated {
            this._Note("파일 " . res.Written.Length . "개를 기록했습니다."
                . " **그런데 지금 돌고 있는 설정으로 갈아 끼우지 못했습니다.**" . "`n`n"
                . activateProblem . "`n`n"
                . "디스크에는 새 설정이 들어갔지만 아직 쓰이지 않습니다."
                . " 앱을 다시 켜시면 적용됩니다. 그때도 같은 오류가 나면"
                . " [검증] 으로 무엇이 잘못됐는지 보세요." . tail)
            return true
        }
        this._Note("들여놓았습니다. 파일 " . res.Written.Length . "개를 기록했고"
            . " 바로 적용됩니다." . tail)
        return true
    }

    _Workbook() {
        return WorkbookService({ AppVersion: this._version })
    }

    ; 지금 돌고 있는 설정의 네 표 (통합문서를 만들 때 쓴다).
    _Parts() {
        return this._repo.Parts()
    }

    ; 창을 닫는다. ★ 저장하지 않은 이 PC 설정이 있으면 한 번 묻는다 (1.4.1).
    ;   표는 작업 사본이 없어 잃을 것이 없지만, [일반] 탭의 전달 동작 값은 [설정 저장] 을
    ;   눌러야 기록된다 - 묻지 않고 닫으면 고친 값이 말없이 사라진다.
    ;   돌려주는 true 는 "닫지 않는다" 다 (Gui Close 의 기본 동작을 막는다).
    _OnClose(*) {
        if this.SettingsDirty {
            ans := MsgBox("저장하지 않은 전달 동작 설정이 있습니다.`n`n저장하고 닫을까요?"
                , "설정", "YesNoCancel Icon? Default1")
            if (ans = "Cancel")
                return true
            if (ans = "Yes") {
                this._SaveSettings()
                if this.SettingsDirty
                    return true       ; 저장하지 못했다 - 창을 그대로 둔다
            }
        }
        this.Destroy()
    }


    ; --------------------------------------------------------------------------
    ; 범용 모달 입력 창
    ;   spec: [{ Key, Label, Type: text|multiline|choice, Value, Items, Hint }]
    ;   돌려주는 값: Map(Key -> 값) 또는 "" (취소)
    ;
    ; 모달은 주인 창을 잠그고 WinWaitClose 로 기다린다. 이 방식이 아니면 설정
    ; 화면이 뒤에서 함께 눌려 같은 줄을 두 번 고치는 일이 생긴다.
    ; --------------------------------------------------------------------------
    _Form(title, spec, width := 520) {
        out := ""
        g := Gui("+Owner" . this._gui.Hwnd . " -MinimizeBox -MaximizeBox", title)
        g.SetFont("s9", "Segoe UI")

        labelW := 80
        fieldX := 20 + labelW + 8
        fieldW := width - fieldX - 20
        y := 16
        ctrls := Map()

        for item in spec {
            lbl := item.HasProp("Label") ? item.Label : ""
            typ := item.HasProp("Type") ? item.Type : "text"
            val := item.HasProp("Value") ? item.Value : ""
            hint := item.HasProp("Hint") ? item.Hint : ""

            if (lbl != "")
                g.Add("Text", "x20 y" . (y + 4) . " w" . labelW . " h20", lbl)
            fx := (lbl != "") ? fieldX : 20
            fw := (lbl != "") ? fieldW : (width - 40)

            if (typ = "multiline") {
                ctrls[item.Key] := g.Add("Edit", "x" . fx . " y" . y . " w" . fw . " h150 Multi WantReturn", val)
                y += 156
            } else if (typ = "choice") {
                items := item.HasProp("Items") ? item.Items : []
                dd := g.Add("DropDownList", "x" . fx . " y" . y . " w" . fw, items)
                for i, it in items {
                    if (it == val)
                        dd.Value := i
                }
                if (dd.Value = 0 && items.Length > 0)
                    dd.Value := 1
                ctrls[item.Key] := dd
                y += 28
            } else {
                ctrls[item.Key] := g.Add("Edit", "x" . fx . " y" . y . " w" . fw . " h24", val)
                y += 30
            }

            if (hint != "") {
                g.SetFont("s8 c707070")
                h := 16 * (1 + this._CountLines(hint))
                g.Add("Text", "x" . fx . " y" . y . " w" . fw . " h" . h, hint)
                g.SetFont("s9 c000000")
                y += h + 4
            }
            y += 4
        }

        y += 6
        btnOk := g.Add("Button", "x" . (width - 190) . " y" . y . " w80 h28 +Default", "확인")
        btnCancel := g.Add("Button", "x" . (width - 100) . " y" . y . " w80 h28", "취소")

        btnOk.OnEvent("Click", (*) => (out := this._Harvest(ctrls), g.Destroy()))
        btnCancel.OnEvent("Click", (*) => g.Destroy())
        g.OnEvent("Close", (*) => g.Destroy())
        g.OnEvent("Escape", (*) => g.Destroy())

        this._gui.Opt("+Disabled")
        g.Show("w" . width . " h" . (y + 46))
        WinWaitClose("ahk_id " . g.Hwnd)
        this._gui.Opt("-Disabled")
        try WinActivate("ahk_id " . this._gui.Hwnd)
        return out
    }

    _Harvest(ctrls) {
        m := Map()
        m.CaseSense := "Off"
        for key, ctl in ctrls
            m[key] := ctl.Text
        return m
    }

    _CountLines(text) {
        n := 0
        for ch in StrSplit(text, "`n")
            n++
        return n - 1
    }

    ; 긴 글을 보여주는 읽기 전용 창 (검증 결과처럼 줄이 많은 것)
    _ShowText(title, body) {
        g := Gui("+Owner" . this._gui.Hwnd . " -MinimizeBox", title)
        g.SetFont("s9", "Consolas")
        g.Add("Edit", "x12 y12 w720 h420 ReadOnly Multi -Wrap +HScroll", body)
        btn := g.Add("Button", "x652 y442 w80 h28 +Default", "닫기")
        btn.OnEvent("Click", (*) => g.Destroy())
        g.OnEvent("Close", (*) => g.Destroy())
        g.OnEvent("Escape", (*) => g.Destroy())
        this._gui.Opt("+Disabled")
        g.Show("w744 h482")
        WinWaitClose("ahk_id " . g.Hwnd)
        this._gui.Opt("-Disabled")
        try WinActivate("ahk_id " . this._gui.Hwnd)
    }
}
