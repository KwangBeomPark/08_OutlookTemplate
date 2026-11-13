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
    static NoBodyText := "(본문 없음)"
    static NotUsedText := "(안 씀)"      ; 이 동작이 수신자를 쓰지 않을 때
    static ShortMax := 2                 ; 표 안에서 보여줄 주소 수
    static IssueMark := Chr(0x26A0)      ; 경고 표시 (사용자 화면용)

    ; 동작 이름 -> 화면 표시. 모르는 동작은 이름을 그대로 보여준다.
    static ActionLabels := Map(
        "forward", "전달",
        "pastesnippet", "상용구 삽입",
        "openurl", "URL 열기",
        "runcommand", "명령 실행"
    )

    ; 받는 사람·참조를 **실제로 쓰는** 동작. 나머지는 표에서 수신자 칸을 비운다.
    ; 전달이 아닌 행에 결재 단계의 수신자가 찍히면, 미리보기를 보는 사람이
    ; "상용구를 넣으면 이 사람들에게 간다"고 읽는다. 그런 일은 없다.
    static UsesRecipients(action) {
        return (action = "" || action = "forward")
    }

    ; 본문을 실제로 쓰는 동작 (전달 본문 / 삽입할 상용구)
    static UsesBody(action) {
        return (action = "" || action = "forward" || action = "pastesnippet")
    }

    static ActionLabel(action) {
        if (action = "")
            return PreviewWindow.ActionLabels["forward"]
        if PreviewWindow.ActionLabels.Has(action)
            return PreviewWindow.ActionLabels[action]
        return action
    }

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

    __New(cat, settings := "") {
        this._cat := cat
        this._settings := settings
        this._rowByKey.CaseSense := "Off"
    }

    ; ==========================================================================
    ; 순수 함수 (GUI 없음, 디스크 없음, 입력을 바꾸지 않음)
    ; ==========================================================================

    ; 표에 들어갈 행 배열을 돌려준다. 구분선은 제외하고 활성 단계 x 실행 가능 행 전부.
    ; 조합이 0개이거나 cat 이 비정상이면 빈 배열을 돌려주고 던지지 않는다.
    static BuildRows(cat) {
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
                usesTo := PreviewWindow.UsesRecipients(action)
                usesBody := PreviewWindow.UsesBody(action)

                ; 실행과 같은 함수. 여기 보이는 것이 실제로 들어갈 것이다.
                draft := cat.BuildComposeDraft(mr)

                toList := usesTo ? draft.To.Clone() : []
                ccList := usesTo ? draft.Cc.Clone() : []

                ; 본문 표시 이름
                bodyId := usesBody ? draft.BodyId : ""
                if (!usesBody) {
                    bodyName := PreviewWindow.NotUsedText
                } else if (bodyId = "" || bodyId = "NONE") {
                    bodyName := PreviewWindow.NoBodyText
                } else if (draft.MissingBodyId != "") {
                    bodyName := "(bodies 에 없음: " . draft.MissingBodyId . ")"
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
                        notes.Push("모르는 토큰: " . PreviewWindow._Join(draft.UnknownTokens, ", "))
                        hasIssue := true
                    }
                    if (toList.Length = 0) {
                        notes.Push("받는 사람 없음")
                        hasIssue := true
                    }
                }
                if (usesBody && draft.MissingBodyId != "") {
                    notes.Push("없는 본문: " . draft.MissingBodyId)
                    hasIssue := true
                }
                if (!usesTo)
                    notes.Push("받는 사람을 쓰지 않는 동작입니다")

                rows.Push({
                    Seq: mr.Seq,
                    LevelName: IsObject(lv) ? lv.Name : ("seq=" . String(mr.Seq) . " (menuLevel_current.tsv 에 없음)"),
                    Level1: mr.Level1,
                    Level2: mr.Level2,
                    Action: action,
                    ActionText: PreviewWindow.ActionLabel(action),
                    Target: PreviewWindow._TargetOf(mr),
                    ToList: toList,
                    CcList: ccList,
                    ToText: usesTo ? PreviewWindow._ShortList(toList, "(없음)")
                        : PreviewWindow.NotUsedText,
                    CcText: usesTo ? PreviewWindow._ShortList(ccList, "")
                        : PreviewWindow.NotUsedText,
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
    static BuildSummary(cat, rows) {
        issueCount := 0
        for r in rows {
            if (r.HasIssue)
                issueCount++
        }

        errs := []
        warns := []
        line1 := "카탈로그 없음"
        if (IsObject(cat)) {
            try {
                st := cat.Stats()
                line1 := "결재 단계 " . st.LevelCount . "개 · 1단 메뉴 " . st.Level1Count
                    . "개 · 담당자 " . st.EmailCount . "명 · 수신자 그룹 " . st.GroupCount
                    . "개 · 조합 " . rows.Length . "개"
            }
            try {
                vr := cat.Validate()
                errs := vr.Errors.Clone()
                warns := vr.Warnings.Clone()
            }
        }

        line2 := (issueCount > 0)
            ? PreviewWindow.IssueMark . " 확인 필요 " . issueCount . "건"
            : "확인 필요한 조합 없음"
        if (errs.Length > 0 || warns.Length > 0)
            line2 .= " · 검증 오류 " . errs.Length . "건 · 경고 " . warns.Length . "건"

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
    static BuildCsv(rows) {
        eol := "`r`n"
        out := PreviewWindow._CsvLine(["단계", "단계명", "1단 메뉴", "2단 메뉴", "동작"
            , "받는 사람 (To)", "참조 (Cc)", "본문 ID", "본문", "대상", "비고", "확인 필요"]) . eol
        for r in rows {
            out .= PreviewWindow._CsvLine([
                r.Seq, r.LevelName, r.Level1, r.Level2, r.ActionText
                , PreviewWindow._Join(r.ToList, Chr(59) . " ")
                , PreviewWindow._Join(r.CcList, Chr(59) . " ")
                , r.BodyId, r.BodyName, r.Target, r.Flags, r.HasIssue ? "예" : ""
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

    ; "a@x; b@y 외 3명" 형태. 세미콜론은 공백 앞에 두지 않도록 Chr(59) 로 만든다.
    static _ShortList(items, emptyText) {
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
            text .= " 외 " . (total - shown.Length) . "명"
        return text
    }

    static _Key(levelCell, l1, l2) {
        return levelCell . "|" . l1 . "|" . l2
    }

    ; ==========================================================================
    ; 공개 API
    ; ==========================================================================

    ; 창을 연다. 이미 열려 있으면 새로 만들지 않고 앞으로 가져온다.
    Show() {
        if (this._IsOpen()) {
            try this._gui.Restore()
            this._gui.Show()
            return
        }
        this._Build()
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
        try {
            return WinExist("ahk_id " . this._gui.Hwnd) != 0
        } catch {
            return false
        }
    }

    _Build() {
        guiObj := Gui("+Resize +MinSize820x480", "전달 미리보기 (Outlook 없이 확인)")
        guiObj.SetFont("s9", "Segoe UI")
        guiObj.OnEvent("Close", (*) => this.Close())
        guiObj.OnEvent("Escape", (*) => this.Close())
        guiObj.OnEvent("Size", (g, minMax, w, h) => this._OnResize(minMax, w, h))
        this._gui := guiObj

        this._summaryTxt := guiObj.Add("Text", "x12 y12 w600 h40", "")
        this._btnIssues := guiObj.Add("Button", "x700 y16 w220 h30", "검증 결과 보기")
        this._btnIssues.OnEvent("Click", (*) => this._ShowIssues())

        this._lv := guiObj.Add("ListView", "x12 y60 w800 h300 Grid -Multi LV0x10000"
            , ["단계", "1단 메뉴", "2단 메뉴", "동작", "받는 사람 (To)", "참조 (Cc)", "본문", "비고"])
        this._lv.OnNotify(-12, (ctrl, lp) => this._OnCustomDraw(ctrl, lp))   ; NM_CUSTOMDRAW
        this._lv.OnEvent("ItemSelect", (ctrl, item, selected) => this._OnSelect(ctrl, item, selected))

        this._detail := guiObj.Add("Edit", "x12 y370 w800 h120 ReadOnly VScroll", "")

        this._hintTxt := guiObj.Add("Text", "x12 y500 w300 h20 c6B7280", "행을 고르면 전체 주소가 위 칸에 표시됩니다.")
        this._btnRefresh := guiObj.Add("Button", "x500 y496 w100 h30", "새로고침")
        this._btnCsv := guiObj.Add("Button", "x610 y496 w150 h30", "CSV 로 내보내기")
        this._btnClose := guiObj.Add("Button", "x770 y496 w90 h30", "닫기")
        this._btnRefresh.OnEvent("Click", (*) => this._Refill())
        this._btnCsv.OnEvent("Click", (*) => this._ExportCsv())
        this._btnClose.OnEvent("Click", (*) => this.Close())

        this._Refill()
        guiObj.Show("w1000 h640")

        ; 최초 배치는 이벤트에 기대지 않고 직접 한 번 한다
        guiObj.GetClientPos(&cx, &cy, &cw, &ch)
        this._Layout(cw, ch)
    }

    ; 표와 요약을 다시 계산해서 채운다.
    _Refill() {
        if (!this._IsOpen())
            return
        this._rows := PreviewWindow.BuildRows(this._cat)
        this._summary := PreviewWindow.BuildSummary(this._cat, this._rows)
        this._summaryTxt.Text := this._summary.Text
        this._btnIssues.Text := "검증 결과 보기 (오류 " . this._summary.ErrorCount
            . " / 경고 " . this._summary.WarningCount . ")"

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
        this._detail.Value := "행을 고르면 받는 사람·참조 전체와 비고가 여기에 표시됩니다."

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
        valW := 220

        this._summaryTxt.Move(m, m, Max(100, w - 3 * m - valW), 40)
        this._btnIssues.Move(w - m - valW, m + 4, valW, btnH)

        btnY := h - m - btnH
        detY := btnY - 8 - detailH
        lvY := 60
        lvH := Max(80, detY - 8 - lvY)
        lvW := Max(200, w - 2 * m)

        this._lv.Move(m, lvY, lvW, lvH)
        this._detail.Move(m, detY, lvW, detailH)

        closeX := w - m - 90
        csvX := closeX - 8 - 150
        refX := csvX - 8 - 100
        this._btnClose.Move(closeX, btnY, 90, btnH)
        this._btnCsv.Move(csvX, btnY, 150, btnH)
        this._btnRefresh.Move(refX, btnY, 100, btnH)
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

        text := "[" . r.Seq . ". " . r.LevelName . "]  " . r.Level1 . " > " . r.Level2 . nl
        text .= "동작: " . r.ActionText . nl

        if PreviewWindow.UsesRecipients(r.Action) {
            text .= "받는 사람 (To) " . r.ToList.Length . "명" . nl
            text .= this._AddrLines(r.ToList)
            text .= "참조 (Cc) " . r.CcList.Length . "명" . nl
            text .= this._AddrLines(r.CcList)
        } else {
            text .= "받는 사람·참조: 이 동작은 쓰지 않습니다 (메일을 만들지 않습니다)" . nl
        }

        if PreviewWindow.UsesBody(r.Action)
            text .= "본문: " . r.BodyName . (r.BodyId != "" ? "  (" . r.BodyId . ")" : "") . nl
        if (r.Target != "")
            text .= "대상: " . r.Target . nl
        if (r.Flags != "")
            text .= "비고: " . r.Flags . nl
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
        if (sm.ErrorCount = 0 && sm.WarningCount = 0) {
            MsgBox("검증 오류와 경고가 없습니다.", "검증 결과", "Iconi Owner" . this._gui.Hwnd)
            return
        }
        maxLines := 30
        text := ""
        shown := 0
        total := sm.ErrorCount + sm.WarningCount
        for e in sm.Errors {
            if (shown >= maxLines)
                break
            text .= "오류: " . e . "`n"
            shown++
        }
        for wmsg in sm.Warnings {
            if (shown >= maxLines)
                break
            text .= "경고: " . wmsg . "`n"
            shown++
        }
        if (total > shown)
            text .= "`n... 외 " . (total - shown) . "건"
        MsgBox(text, "검증 결과 (오류 " . sm.ErrorCount . " / 경고 " . sm.WarningCount . ")"
            , "Icon! Owner" . this._gui.Hwnd)
    }

    ; 표 전체를 CSV 로 저장. 이 창에서 디스크에 쓰는 유일한 경로다.
    _ExportCsv() {
        if (this._rows.Length = 0) {
            MsgBox("내보낼 조합이 없습니다.", "CSV 로 내보내기", "Iconi Owner" . this._gui.Hwnd)
            return
        }
        path := FileSelect("S16", A_MyDocuments . "\전달_미리보기.csv", "CSV 로 내보내기", "CSV (*.csv)")
        if (path = "")
            return
        if (!RegExMatch(path, "i)\.csv$"))
            path .= ".csv"

        tmp := path . ".tmp"
        try {
            if (FileExist(tmp))
                FileDelete(tmp)
            ; 엑셀이 한글을 바로 읽도록 UTF-8 BOM 을 직접 붙이고 RAW 로 쓴다
            FileAppend(Chr(0xFEFF) . PreviewWindow.BuildCsv(this._rows), tmp, "UTF-8-RAW")
            FileMove(tmp, path, 1)
        } catch as err {
            try FileDelete(tmp)
            MsgBox("저장하지 못했습니다.`n" . err.Message, "CSV 로 내보내기", "Icon! Owner" . this._gui.Hwnd)
            return
        }
        MsgBox("저장했습니다.`n" . path, "CSV 로 내보내기", "Iconi Owner" . this._gui.Hwnd)
    }
}
