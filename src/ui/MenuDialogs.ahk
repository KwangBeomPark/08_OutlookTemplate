#Requires AutoHotkey v2.0

; ==============================================================================
; src/ui/MenuDialogs.ahk - 메뉴 편집이 띄우는 작은 창 둘 (L3)
;   AskTexts     글자 한두 칸을 묻는다 (누름 횟수 이름 · 새 본문의 ID 와 이름)
;   RenameLevel1 [1단 이름 바꾸기…] (docs/design/menu-editor.md §2.7)
; 셈과 판단은 MenuDraft 가 한다. 창은 모두 AskDialog.WaitModal 을 지난다 (그동안 설정 창을 잠근다).
; 시험은 설정 창의 Prompt · AskRename 주입으로 창 없이 답한다.
; ==============================================================================

class MenuDialogs {
    ; fields: [{ Label, Value }]. 돌려주는 것: 넣은 글자들(순서대로), 취소면 "".
    static AskTexts(ownerGui, useLang, title, fields) {
        res := { Values: "" }
        g := MenuDialogs._Window(ownerGui, title)
        boxes := []
        y := 14
        for one in fields {
            t := g.Add("Text", "x20 y" . y . " w380 +0x80", one.Label)
            px := 0, py := 0, pw := 0, ph := 0
            t.GetPos(&px, &py, &pw, &ph)
            y += ph + 4
            box := g.Add("Edit", "x20 y" . y . " w380 h24", "")
            box.Value := one.Value
            boxes.Push(box)
            y += 36
        }
        take(*) {
            got := []
            for box in boxes
                got.Push(box.Value)
            res.Values := got
            g.Destroy()
        }
        MenuDialogs._Buttons(g, 400, y + 2, useLang.Tr("settings.btnOk"), useLang.Tr("settings.btnCancel"), take)
        AskDialog.WaitModal(ownerGui, g, "w420 h" . (y + 44), boxes[1])
        return res.Values
    }

    ; 돌려주는 것: { Old, New, All }, 취소면 "".
    ;   current: 처음에 골라 둘 1단 (고른 줄의 것)
    static RenameLevel1(ownerGui, useLang, draft, seq, current) {
        res := { Answer: "" }
        names := draft.Level1Choices(seq)
        g := MenuDialogs._Window(ownerGui, RTrim(useLang.Tr("settings.btnLevel1Rename"), "…"))
        g.Add("Text", "x20 y18 w120 h20", useLang.Tr("settings.r1Old"))
        dd := g.Add("DropDownList", "x145 y14 w315", names)
        dd.Value := 1
        for i, name in names {
            if (StrCompare(name, Trim(current), Catalog.MenuNameSense) = 0)
                dd.Value := i
        }
        g.Add("Text", "x20 y50 w120 h20", useLang.Tr("settings.r1New"))
        box := g.Add("Edit", "x145 y46 w315 h24", "")
        chk := g.Add("CheckBox", "x20 y82 w440 h20", useLang.Tr("settings.r1All"))
        scope := g.Add("Text", "x38 y104 w422 h18 c606060", "")
        note := g.Add("Text", "x20 y128 w440 h48 cA05000 +0x80", "")
        take(*) {
            res.Answer := { Old: dd.Text, New: box.Value, All: chk.Value ? true : false }
            g.Destroy()
        }
        ok := MenuDialogs._Buttons(g, 460, 184, useLang.Tr("settings.r1Ok"), useLang.Tr("settings.btnCancel"), take)
        show(*) {
            view := MenuDialogs.RenameView(draft, seq, dd.Text, box.Value, chk.Value ? true : false, useLang)
            scope.Value := view.Scope
            note.Value := view.Note
            ok.Enabled := view.CanApply
        }
        for ctl in [dd, box]
            ctl.OnEvent("Change", show)
        chk.OnEvent("Click", show)
        show()
        AskDialog.WaitModal(ownerGui, g, "w480 h226", box)
        return res.Answer
    }

    ; 그 창이 보이는 것 (순수 함수). { CanApply, Scope, Note }
    static RenameView(draft, seq, oldName, newName, allSeqs, useLang) {
        found := draft.Level1RenameScope(seq, oldName, newName, allSeqs)
        why := MenuDraft.Level1NameProblem(oldName, newName)
        note := ""
        if (why != "") {
            if (Trim(newName) != "")                  ; 아직 안 적은 것은 잘못이 아니다
                note := useLang.Tr(why, Catalog.MenuNameLimit)
        } else if (found.MergesWith != "") {
            note := "⚠ " . useLang.Tr("settings.r1Merge", found.MergesWith)
            if (found.NewDuplicates > 0)
                note .= " " . useLang.Tr("settings.r1Dup", found.NewDuplicates)
        }
        return { CanApply: why = "", Scope: useLang.Tr("settings.r1Scope", found.Here, found.All), Note: note }
    }

    static _Window(ownerGui, title) {
        g := Gui("+Owner" . ownerGui.Hwnd . " -MinimizeBox -MaximizeBox", title)
        g.SetFont("s9", "Segoe UI")
        g.OnEvent("Close", (*) => g.Destroy())
        g.OnEvent("Escape", (*) => g.Destroy())
        return g
    }

    ; 오른쪽 끝(right)에 맞춘 [확인] [취소]. 돌려주는 것: [확인]
    static _Buttons(g, right, y, okLabel, cancelLabel, take) {
        bw := [AskDialog.ButtonWidths(g, [okLabel], 90)[1], AskDialog.ButtonWidths(g, [cancelLabel], 90)[1]]
        ok := g.Add("Button", "x" . (right - bw[2] - 8 - bw[1]) . " y" . y . " w" . bw[1] . " h28 +Default", okLabel)
        no := g.Add("Button", "x" . (right - bw[2]) . " y" . y . " w" . bw[2] . " h28", cancelLabel)
        ok.OnEvent("Click", take)
        no.OnEvent("Click", (*) => g.Destroy())
        return ok
    }
}
