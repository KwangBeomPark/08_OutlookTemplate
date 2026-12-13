#Requires AutoHotkey v2.0

; ==============================================================================
; src/ui/PreviewWindow.ahk  (L3 UI)
; 전달 미리보기 창: (결재 단계 x 실행 가능한 메뉴 행) 전부를 한 표에 펼쳐서
; Outlook 을 열지 않고 "어떤 메뉴를 누르면 누구에게 무엇이 가는지" 확인한다.
;
; - 이 파일에는 #Include 도 전역 변수도 없다. 조립 루트가 포함한다.
; - BuildRows / BuildSummary / BuildCsv 는 static 순수 함수다. GUI 를 만들지 않고
;   디스크도 건드리지 않으므로 창을 띄우지 않고 내용만 검증할 수 있다.
; - 디스크 쓰기는 사용자가 [CSV 로 내보내기] 로 고른 경로 한 곳뿐이다.
;   (화면에 동료 이메일 주소가 뜨는 창이므로 임시 캐시 등을 만들지 않는다.)
; - 매개변수 이름은 타입 이름(Catalog)과 겹치지 않게 cat 으로 짓는다. (ARCH 5-2)
; ==============================================================================

class PreviewWindow {
    ; --- 상수 ---
    static ShortMax := 2                 ; 표 안에서 보여줄 주소 수
    ; 경고 표시. ★ 번역하지 않는다: 비고 칸이 이 글자로 시작하는지로 행을 노랗게 칠한다.
    static IssueMark := Chr(0x26A0)
    ; 고정 폭 버튼 (px). 글자를 늘릴 때 이 폭 안에 들어가는지 tests\test_previewwindow.ahk 가 잰다.
    static BtnIssuesW := 140
    static BtnRefreshW := 100
    static BtnCsvW := 150
    static BtnCloseW := 90
    static _defaultLang := ""            ; Lang 을 안 받았을 때의 한국어 (처음 쓸 때 만든다)

    ; 동작 이름 · 수신자/본문 사용 규칙은 ActionRegistry 한 곳에서 정한다
    ; (DisplayName · UsesRecipients · UsesBody). 설정 창과 같은 규칙이다.

    ; --- 인스턴스 상태 ---
    _cat := ""
    _settings := ""
    _gui := ""
    _lv := ""
    _summaryTxt := ""
    _btnIssues := ""
    _detail := ""
    _hintTxt := ""
    _btnRefresh := ""
    _btnCsv := ""
    _btnClose := ""
    _rows := []
    _summary := ""
    _rowByKey := Map()
    _lang := ""
    _noShow := false

    ; useLang: 화면 언어(Lang). 안 주면 한국어다. (이름을 lang 으로 짓지 않는다: 클래스 Lang 을 가린다)
    __New(cat, settings := "", useLang := "") {
        this._cat := cat
        this._settings := settings
        this._lang := PreviewWindow._LangOf(useLang)
        this._rowByKey.CaseSense := "Off"
    }

    ; Lang 이 아니면(안 줬거나 잘못 줬으면) 한국어
    static _LangOf(useLang) {
        if (IsObject(useLang) && HasMethod(useLang, "Tr"))
            return useLang
        if (!IsObject(PreviewWindow._defaultLang))
            PreviewWindow._defaultLang := Lang("ko")
        return PreviewWindow._defaultLang
    }

    ; ==========================================================================
    ; 순수 함수 (GUI 없음, 디스크 없음, 입력을 바꾸지 않음)
    ; ==========================================================================

    ; 표에 들어갈 행 배열을 돌려준다. 구분선은 제외하고 활성 단계 x 실행 가능 행 전부.
    ; 조합이 0개이거나 cat 이 비정상이면 빈 배열을 돌려주고 던지지 않는다.
    ; useLang: 비고 · 본문 칸 글자의 언어 (안 주면 한국어). 동작 이름 · 초안 글자는 P2 라 아직 한국어다.
    static BuildRows(cat, useLang := "") {
        ui := PreviewWindow._LangOf(useLang)
        rows := []
        if (!IsObject(cat))
            return rows

        try {
            menuList := cat.MenuRows       ; 복사본이다
        } catch {
            return rows
        }

        ; DEC-10: 한 행이 곧 한 조합이다. 단계 x 행으로 곱하지 않는다.
        ; 행이 자기 seq 와 수신자·본문을 전부 들고 있으므로 그대로 한 줄씩 만든다.
        {
            for mr in menuList {
                if (!mr.IsActionable)
                    continue

                lv := cat.LevelBySeq(mr.Seq)

                ; 이 행이 무슨 동작인가. 전달이 아니면 쓰이는 칸이 다르다.
                action := ActionRegistry.ActionForRow(mr)
                usesTo := ActionRegistry.UsesRecipients(action)
                usesBody := ActionRegistry.UsesBody(action)

                ; 실행과 같은 함수. 여기 보이는 것이 실제로 들어갈 것이다.
                draft := cat.BuildComposeDraft(mr)

                toList := usesTo ? draft.To.Clone() : []
                ccList := usesTo ? draft.Cc.Clone() : []

                ; 본문 표시 이름
                bodyId := usesBody ? draft.BodyId : ""
                if (!usesBody) {
                    bodyName := ui.Tr("prev.notUsed")
                } else if (bodyId = "" || bodyId = "NONE") {
                    bodyName := ui.Tr("prev.noBody")
                } else if (draft.MissingBodyId != "") {
                    bodyName := ui.Tr("prev.missingBodyRef", draft.MissingBodyId)
                } else {
                    bodyObj := cat.BodyById(bodyId)
                    bodyName := bodyId
                    if (IsObject(bodyObj)) {
                        if (bodyObj.Name != "")
                            bodyName := bodyObj.Name
                        else if (bodyObj.FileName != "")
                            bodyName := bodyObj.FileName
                    }
                }

                ; 비고: 예외 적용, 모르는 토큰, 없는 본문, 받는 사람 없음
                ; 전달이 아닌 행에는 수신자·본문 관련 지적을 달지 않는다. 쓰이지 않는 칸이다.
                notes := []
                hasIssue := false
                if usesTo {
                    for ov in draft.UsedOverrides {
                        notes.Push(ov)
                        hasIssue := true
                    }
                    if (draft.UnknownTokens.Length > 0) {
                        notes.Push(ui.Tr("prev.flagUnknownToken", PreviewWindow._Join(draft.UnknownTokens, ", ")))
                        hasIssue := true
                    }
                    if (draft.PendingGroups.Length > 0) {
                        notes.Push(ui.Tr("prev.flagPendingGroup", PreviewWindow._Join(draft.PendingGroups, ", ")))
                        hasIssue := true
                    }
                    if (toList.Length = 0) {
                        notes.Push(ui.Tr("prev.flagNoRecipients"))
                        hasIssue := true
                    }
                }
                if (usesBody && draft.MissingBodyId != "") {
                    notes.Push(ui.Tr("prev.flagMissingBody", draft.MissingBodyId))
                    hasIssue := true
                }
                if (!usesTo)
                    notes.Push(ui.Tr("prev.flagNotRecipientAction"))

                rows.Push({
                    Seq: mr.Seq,
                    LevelName: IsObject(lv) ? lv.Name : ui.Tr("prev.levelUnknown", String(mr.Seq)),
                    Level1: mr.Level1,
                    Level2: mr.Level2,
                    Action: action,
                    ActionText: ActionRegistry.DisplayName(action, ui),
                    Target: PreviewWindow._TargetOf(mr),
                    ToList: toList,
                    CcList: ccList,
                    ToText: usesTo ? PreviewWindow._ShortList(toList, ui.Tr("prev.emptyList"), ui)
                        : ui.Tr("prev.notUsed"),
                    CcText: usesTo ? PreviewWindow._ShortList(ccList, "", ui)
                        : ui.Tr("prev.notUsed"),
                    BodyId: bodyId,
                    BodyName: bodyName,
                    Flags: PreviewWindow._Join(notes, " / "),
                    HasIssue: hasIssue
                })
            }
        }
        return rows
    }

    ; 상단 요약. rows 는 BuildRows 의 결과. Validate 결과의 오류·경고도 담는다.
    static BuildSummary(cat, rows, useLang := "") {
        ui := PreviewWindow._LangOf(useLang)
        issueCount := 0
        for r in rows {
            if (r.HasIssue)
                issueCount++
        }

        errs := []
        warns := []
        line1 := ui.Tr("prev.noCatalog")
        if (IsObject(cat)) {
            try {
                st := cat.Stats()
                line1 := ui.Tr("prev.counts", st.LevelCount, st.Level1Count
                    , st.EmailCount, st.GroupCount, rows.Length)
            }
            try {
                vr := cat.Validate(ui)
                errs := vr.Errors.Clone()
                warns := vr.Warnings.Clone()
            }
        }

        line2 := (issueCount > 0)
            ? PreviewWindow.IssueMark . " " . ui.Tr("prev.issues", issueCount)
            : ui.Tr("prev.noIssues")
        ; 오류 · 경고 건수는 0 이어도 보여 준다 (예전에는 버튼에 "오류 0 / 경고 0" 으로 늘 보였다)
        if (IsObject(cat))
            line2 .= " · " . ui.Tr("prev.validation", errs.Length, warns.Length)

        return {
            Line1: line1,
            Line2: line2,
            Text: line1 . "`n" . line2,
            IssueCount: issueCount,
            ErrorCount: errs.Length,
            WarningCount: warns.Length,
            Errors: errs,
            Warnings: warns
        }
    }

    ; CSV 본문 텍스트. 주소는 줄이지 않고 전부 넣는다. (BOM 은 쓰는 쪽에서 붙인다)
    ; 머리글 · "예" 는 화면 언어로 쓴다 (사람이 엑셀로 읽는 파일이고, 이 저장소에는 이 파일을 읽는 코드가 없다).
    static BuildCsv(rows, useLang := "") {
        ui := PreviewWindow._LangOf(useLang)
        eol := "`r`n"
        out := PreviewWindow._CsvLine([ui.Tr("prev.colStage"), ui.Tr("prev.csvLevelName")
            , ui.Tr("prev.colLevel1"), ui.Tr("prev.colLevel2"), ui.Tr("prev.colAction")
            , ui.Tr("prev.colTo"), ui.Tr("prev.colCc"), ui.Tr("prev.csvBodyId")
            , ui.Tr("prev.colBody"), ui.Tr("prev.csvTarget"), ui.Tr("prev.colNote")
            , ui.Tr("prev.csvIssue")]) . eol
        for r in rows {
            out .= PreviewWindow._CsvLine([
                r.Seq, r.LevelName, r.Level1, r.Level2, r.ActionText
                , PreviewWindow._Join(r.ToList, Chr(59) . " ")
                , PreviewWindow._Join(r.CcList, Chr(59) . " ")
                , r.BodyId, r.BodyName, r.Target, r.Flags, r.HasIssue ? ui.Tr("prev.csvYes") : ""
            ]) . eol
        }
        return out
    }

    static _CsvLine(cells) {
        q := Chr(34)
        line := ""
        for idx, c in cells {
            line .= (idx = 1 ? "" : ",") . q . StrReplace(String(c), q, q . q) . q
        }
        return line
    }

    ; openurl / runcommand 가 쓰는 target 열. 없으면 빈 문자열.
    static _TargetOf(mr) {
        if (!IsObject(mr))
            return ""
        if (HasProp(mr, "ExtraColumns") && IsObject(mr.ExtraColumns)) {
            for colKey, colVal in mr.ExtraColumns {
                if (StrLower(colKey) = "target")
                    return Trim(colVal)
            }
        }
        if HasProp(mr, "Target")
            return Trim(mr.Target)
        return ""
    }

    static _Join(items, sep) {
        out := ""
        for idx, v in items
            out .= (idx = 1 ? "" : sep) . v
        return out
    }

    ; "a@x; b@y 외 3명" 형태 (끝 글자는 prev.moreAddresses). 세미콜론은 공백 앞에 두지 않도록 Chr(59) 로 만든다.
    static _ShortList(items, emptyText, ui) {
        total := items.Length
        if (total = 0)
            return emptyText
        shown := []
        for v in items {
            if (A_Index > PreviewWindow.ShortMax)
                break
            shown.Push(v)
        }
        text := PreviewWindow._Join(shown, Chr(59) . " ")
        if (total > shown.Length)
            text .= ui.Tr("prev.moreAddresses", total - shown.Length)
        return text
    }

    ; 글 높이(px): 숨긴 창에 같은 글꼴로 놓고 폭에 맞춰 줄바꿈된 높이를 잰다. 같은 (글, 폭)은 한 번만 잰다.
    static _heightCache := Map()
    static HeightCacheMax := 64
    static _TextHeight(text, width) {
        cacheKey := width . "|" . text
        if PreviewWindow._heightCache.Has(cacheKey)
            return PreviewWindow._heightCache[cacheKey]
        mg := Gui("-Caption")
        mg.SetFont("s9", "Segoe UI")
        mc := mg.Add("Text", "x0 y0 w" . width, text)
        mx := 0, my := 0, mw := 0, mh := 0
        mc.GetPos(&mx, &my, &mw, &mh)
        mg.Destroy()
        ; 창 크기를 끌어 바꾸면 폭마다 한 칸씩 쌓인다 - 일정 수를 넘으면 비우고 다시 잰다
        if (PreviewWindow._heightCache.Count >= PreviewWindow.HeightCacheMax)
            PreviewWindow._heightCache := Map()
        PreviewWindow._heightCache[cacheKey] := mh
        return mh
    }

    static _Key(levelCell, l1, l2) {
        return levelCell . "|" . l1 . "|" . l2
    }

    ; ==========================================================================
    ; 공개 API
    ; ==========================================================================

    ; 창을 연다. 이미 열려 있으면 새로 만들지 않고 앞으로 가져온다.
    ; display := false 면 창을 띄우지 않고 컨트롤만 만든다 (테스트용).
    Show(display := true) {
        if (this._IsOpen()) {
            try this._gui.Restore()
            if (display)
                this._gui.Show()
            return
        }
        this._noShow := !display
        this._Build(display)
    }

    ; 설정 새로고침 후 새 스냅샷 반영. 창이 열려 있으면 즉시 다시 그린다.
    UpdateCatalog(cat) {
        this._cat := cat
        if (this._IsOpen())
            this._Refill()
    }

    Close() {
        if (IsObject(this._gui)) {
            guiObj := this._gui
            this._gui := ""
            this._lv := ""
            this._summaryTxt := ""
            this._btnIssues := ""
            this._detail := ""
            this._hintTxt := ""
            this._btnRefresh := ""
            this._btnCsv := ""
            this._btnClose := ""
            try guiObj.Destroy()
        }
    }

    ; ==========================================================================
    ; GUI 구성
    ; ==========================================================================

    _IsOpen() {
        if (!IsObject(this._gui))
            return false
        if (this._noShow)             ; 띄우지 않고 만든 창(테스트)은 만들어져 있으면 열린 것이다
            return true
        try {
            return WinExist("ahk_id " . this._gui.Hwnd) != 0
        } catch {
            return false
        }
    }

    _Build(display := true) {
        ui := this._lang
        guiObj := Gui("+Resize +MinSize820x480", ui.Tr("prev.winTitle"))
        guiObj.SetFont("s9", "Segoe UI")
        guiObj.OnEvent("Close", (*) => this.Close())
        guiObj.OnEvent("Escape", (*) => this.Close())
        guiObj.OnEvent("Size", (g, minMax, w, h) => this._OnResize(minMax, w, h))
        this._gui := guiObj

        this._summaryTxt := guiObj.Add("Text", "x12 y12 w600 h40", "")
        ; 오류 · 경고 건수는 버튼이 아니라 요약 글에 나온다 (버튼 글자를 짧게 두려고)
        this._btnIssues := guiObj.Add("Button", "x700 y16 w" . PreviewWindow.BtnIssuesW . " h30", ui.Tr("prev.btnIssues"))
        this._btnIssues.OnEvent("Click", (*) => this._ShowIssues())

        this._lv := guiObj.Add("ListView", "x12 y60 w800 h300 Grid -Multi LV0x10000"
            , [ui.Tr("prev.colStage"), ui.Tr("prev.colLevel1"), ui.Tr("prev.colLevel2"), ui.Tr("prev.colAction")
                , ui.Tr("prev.colTo"), ui.Tr("prev.colCc"), ui.Tr("prev.colBody"), ui.Tr("prev.colNote")])
        this._lv.OnNotify(-12, (ctrl, lp) => this._OnCustomDraw(ctrl, lp))   ; NM_CUSTOMDRAW
        this._lv.OnEvent("ItemSelect", (ctrl, item, selected) => this._OnSelect(ctrl, item, selected))

        this._detail := guiObj.Add("Edit", "x12 y370 w800 h120 ReadOnly VScroll", "")

        this._hintTxt := guiObj.Add("Text", "x12 y500 w300 h20 c6B7280", ui.Tr("prev.hintPickRow"))
        this._btnRefresh := guiObj.Add("Button", "x500 y496 w" . PreviewWindow.BtnRefreshW . " h30", ui.Tr("prev.btnRefresh"))
        this._btnCsv := guiObj.Add("Button", "x610 y496 w" . PreviewWindow.BtnCsvW . " h30", ui.Tr("prev.btnCsv"))
        this._btnClose := guiObj.Add("Button", "x770 y496 w" . PreviewWindow.BtnCloseW . " h30", ui.Tr("prev.btnClose"))
        this._btnRefresh.OnEvent("Click", (*) => this._Refill())
        this._btnCsv.OnEvent("Click", (*) => this._ExportCsv())
        this._btnClose.OnEvent("Click", (*) => this.Close())

        ; ★ 처음 채우기는 창이 보이는지(_IsOpen)와 무관하다. 띄우기 전에는 WinExist 가 거짓이라
        ;   _Refill 로 채우면 처음 열 때 표와 요약이 비었다. 그래서 _Fill 을 직접 부른다.
        this._Fill()
        if (display)
            guiObj.Show("w1000 h640")

        ; 최초 배치는 이벤트에 기대지 않고 직접 한 번 한다
        guiObj.GetClientPos(&cx, &cy, &cw, &ch)
        this._Layout(cw, ch)
    }

    ; 표와 요약을 다시 계산해서 채운다.
    _Refill() {
        if (!this._IsOpen())
            return
        this._Fill()
    }

    ; 창 컨트롤이 만들어져 있으면(보이든 아니든) 표와 요약을 채운다.
    ; ★ 채우는 동안 끊기지 않는다 (Critical). 끊기고 그 사이 새 설정으로 다시 채우면, 먼저 시작한 쪽이 이어서 옛 줄을
    ;   새 줄 뒤에 붙인다 - 새 주소 둘 뒤에 옛 주소 하나가 남는 표가 된다 (21라운드, 솔).
    _Fill() {
        if (!IsObject(this._gui) || !IsObject(this._lv))
            return
        was := A_IsCritical
        Critical "On"
        try
            this._FillNow()
        finally
            Critical was
    }

    _FillNow() {
        this._rows := PreviewWindow.BuildRows(this._cat, this._lang)
        this._summary := PreviewWindow.BuildSummary(this._cat, this._rows, this._lang)
        this._summaryTxt.Text := this._summary.Text

        this._rowByKey := Map()
        this._rowByKey.CaseSense := "Off"

        this._lv.Opt("-Redraw")
        this._lv.Delete()
        for r in this._rows {
            levelCell := r.Seq . ". " . r.LevelName
            flagCell := (r.HasIssue ? PreviewWindow.IssueMark . " " : "") . r.Flags
            this._lv.Add("", levelCell, r.Level1, r.Level2, r.ActionText
                , r.ToText, r.CcText, r.BodyName, flagCell)
            this._rowByKey[PreviewWindow._Key(levelCell, r.Level1, r.Level2)] := r
        }
        this._lv.Opt("+Redraw")
        this._detail.Value := this._lang.Tr("prev.detailInitial")

        this._gui.GetClientPos(&cx, &cy, &cw, &ch)
        this._Layout(cw, ch)
    }

    ; 창 크기가 바뀌면 ListView 가 남는 공간을 채우고 버튼은 오른쪽 아래에 고정한다.
    _OnResize(minMax, w, h) {
        if (minMax = -1)          ; 최소화
            return
        if (!IsObject(this._gui))
            return
        this._Layout(w, h)
    }

    _Layout(w, h) {
        if (!IsObject(this._lv))
            return
        m := 12
        btnH := 30
        detailH := 120
        valW := PreviewWindow.BtnIssuesW
        closeW := PreviewWindow.BtnCloseW
        csvW := PreviewWindow.BtnCsvW
        refW := PreviewWindow.BtnRefreshW

        ; 요약 글은 en · pl 에서 줄바꿈되어 길어진다 - 글 높이를 재서 칸을 키우고, 표는 그 아래에서 시작한다.
        sumW := Max(100, w - 3 * m - valW)
        sumH := Max(40, PreviewWindow._TextHeight(IsObject(this._summary) ? this._summary.Text : "", sumW))
        this._summaryTxt.Move(m, m, sumW, sumH)
        this._btnIssues.Move(w - m - valW, m + 4, valW, btnH)

        btnY := h - m - btnH
        detY := btnY - 8 - detailH
        lvY := m + sumH + 8
        lvH := Max(80, detY - 8 - lvY)
        lvW := Max(200, w - 2 * m)

        this._lv.Move(m, lvY, lvW, lvH)
        this._detail.Move(m, detY, lvW, detailH)

        closeX := w - m - closeW
        csvX := closeX - 8 - csvW
        refX := csvX - 8 - refW
        this._btnClose.Move(closeX, btnY, closeW, btnH)
        this._btnCsv.Move(csvX, btnY, csvW, btnH)
        this._btnRefresh.Move(refX, btnY, refW, btnH)
        this._hintTxt.Move(m, btnY + 6, Max(100, refX - m - 8), 20)

        ; 열 너비: 고정 열 + 남는 폭을 To / Cc / 비고가 나눠 갖는다
        fixedW := 130 + 100 + 120 + 90 + 140
        avail := Max(270, lvW - 24 - fixedW)
        this._lv.ModifyCol(1, 130)      ; 단계
        this._lv.ModifyCol(2, 100)      ; 1단 메뉴
        this._lv.ModifyCol(3, 120)      ; 2단 메뉴
        this._lv.ModifyCol(4, 90)       ; 동작
        this._lv.ModifyCol(5, Max(90, Floor(avail * 0.40)))   ; To
        this._lv.ModifyCol(6, Max(90, Floor(avail * 0.25)))   ; Cc
        this._lv.ModifyCol(7, 140)      ; 본문
        this._lv.ModifyCol(8, Max(90, Floor(avail * 0.35)))   ; 비고
    }

    ; 확인 필요한 행(비고 칸이 경고 표시로 시작)을 노란 배경으로 칠한다.
    ; NMLVCUSTOMDRAW 오프셋은 포인터 크기(32/64비트)에 맞춰 계산한다.
    _OnCustomDraw(ctrl, lp) {
        ptrSz := A_PtrSize
        stage := NumGet(lp, 3 * ptrSz, "UInt")
        if (stage = 0x1)              ; CDDS_PREPAINT -> 항목별 알림 요청
            return 0x20               ; CDRF_NOTIFYITEMDRAW
        if (stage = 0x10001) {        ; CDDS_ITEMPREPAINT
            offSpec := 5 * ptrSz + 16
            offText := offSpec + 3 * ptrSz
            try {
                item := NumGet(lp, offSpec, "UPtr")
                txt := ctrl.GetText(item + 1, 8)    ; 정렬돼도 안전하도록 화면 텍스트로 판정 (비고 열)
                if (SubStr(txt, 1, 1) = PreviewWindow.IssueMark) {
                    NumPut("UInt", 0x004B7A, lp, offText)         ; 글자색 (BGR)
                    NumPut("UInt", 0xCDF3FF, lp, offText + 4)     ; 배경색 (BGR)
                }
            }
        }
        return 0                      ; CDRF_DODEFAULT
    }

    ; 행을 고르면 아래 칸에 전체 주소(이름 포함)와 비고를 보여준다.
    _OnSelect(ctrl, item, selected) {
        if (!selected || item < 1)
            return
        key := PreviewWindow._Key(ctrl.GetText(item, 1), ctrl.GetText(item, 2), ctrl.GetText(item, 3))
        if (!this._rowByKey.Has(key))
            return
        r := this._rowByKey[key]
        nl := "`r`n"
        ui := this._lang

        text := "[" . r.Seq . ". " . r.LevelName . "]  " . r.Level1 . " > " . r.Level2 . nl
        text .= ui.Tr("prev.detailAction", r.ActionText) . nl

        if ActionRegistry.UsesRecipients(r.Action) {
            text .= ui.Tr("prev.detailTo", r.ToList.Length) . nl
            text .= this._AddrLines(r.ToList)
            text .= ui.Tr("prev.detailCc", r.CcList.Length) . nl
            text .= this._AddrLines(r.CcList)
        } else {
            text .= ui.Tr("prev.detailNotUsed") . nl
        }

        if ActionRegistry.UsesBody(r.Action)
            text .= (r.BodyId != "" ? ui.Tr("prev.detailBodyId", r.BodyName, r.BodyId)
                : ui.Tr("prev.detailBody", r.BodyName)) . nl
        if (r.Target != "")
            text .= ui.Tr("prev.detailTarget", r.Target) . nl
        if (r.Flags != "")
            text .= ui.Tr("prev.detailFlags", r.Flags) . nl
        this._detail.Value := text
    }

    _AddrLines(list) {
        out := ""
        for addr in list {
            nm := ""
            try nm := this._cat.NameForEmail(addr)
            out .= "    " . (nm != "" ? nm . " <" . addr . ">" : addr) . "`r`n"
        }
        return out
    }

    ; 검증 오류·경고 목록을 띄운다. 너무 길면 앞부분만 보여준다.
    _ShowIssues() {
        if (!IsObject(this._summary))
            return
        sm := this._summary
        ui := this._lang
        if (sm.ErrorCount = 0 && sm.WarningCount = 0) {
            MsgBox(ui.Tr("prev.valNone"), ui.Tr("prev.valTitle"), "Iconi Owner" . this._gui.Hwnd)
            return
        }
        maxLines := 30
        text := ""
        shown := 0
        total := sm.ErrorCount + sm.WarningCount
        for e in sm.Errors {
            if (shown >= maxLines)
                break
            text .= ui.Tr("prev.valError", e) . "`n"
            shown++
        }
        for wmsg in sm.Warnings {
            if (shown >= maxLines)
                break
            text .= ui.Tr("prev.valWarning", wmsg) . "`n"
            shown++
        }
        if (total > shown)
            text .= "`n" . ui.Tr("prev.valMore", total - shown)
        MsgBox(text, ui.Tr("prev.valTitleCounts", sm.ErrorCount, sm.WarningCount)
            , "Icon! Owner" . this._gui.Hwnd)
    }

    ; 표 전체를 CSV 로 저장. 이 창에서 디스크에 쓰는 유일한 경로다.
    _ExportCsv() {
        ui := this._lang
        if (this._rows.Length = 0) {
            MsgBox(ui.Tr("prev.csvNothing"), ui.Tr("prev.csvTitle"), "Iconi Owner" . this._gui.Hwnd)
            return
        }
        path := FileSelect("S16", A_MyDocuments . "\" . ui.Tr("prev.csvDefaultName"), ui.Tr("prev.csvTitle"), "CSV (*.csv)")
        if (path = "")
            return
        if (!RegExMatch(path, "i)\.csv$"))
            path .= ".csv"

        tmp := path . ".tmp"
        try {
            if (FileExist(tmp))
                FileDelete(tmp)
            ; 엑셀이 한글을 바로 읽도록 UTF-8 BOM 을 직접 붙이고 RAW 로 쓴다
            FileAppend(Chr(0xFEFF) . PreviewWindow.BuildCsv(this._rows, ui), tmp, "UTF-8-RAW")
            FileMove(tmp, path, 1)
        } catch as err {
            try FileDelete(tmp)
            MsgBox(ui.Tr("prev.csvSaveFailed") . "`n" . ui.ErrText(err), ui.Tr("prev.csvTitle"), "Icon! Owner" . this._gui.Hwnd)
            return
        }
        MsgBox(ui.Tr("prev.csvSaved") . "`n" . path, ui.Tr("prev.csvTitle"), "Iconi Owner" . this._gui.Hwnd)
    }
}
