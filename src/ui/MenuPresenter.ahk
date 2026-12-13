#Requires AutoHotkey v2.0

; ==============================================================================
; src/ui/MenuPresenter.ahk
; L3 UI: Win+Shift+Z 상태 머신, 2단 팝업 메뉴, 트레이 메뉴
;
; - 실행을 모른다. 항목을 고르면 주입받은 콜백만 부른다.
; - 전역 단축키는 Win+Shift+Z 하나뿐이다 (설정창용 단축키 없음, DEC-08).
; - #Include 는 조립 루트가 한다.
; - 트레이의 주인은 이 파일 하나다 (6단계부터 엔진이 하나뿐이라 분기가 없다).
; ==============================================================================

class MenuPresenter {
    static MaxLevelTitleChars := 60    ; 팝업 맨 위 제목에 쓰는 단계 이름의 길이 (메뉴 항목은 260자까지)
    static HotkeyName := "+#z"

    ; --- 비공개 필드 (변수 이름에 타입 이름을 쓰지 않는다: ARCHITECTURE.md §5 의 2번) ---
    _cat := ""
    _cbs := ""
    _installed := false
    _busy := false
    _hotkeyFn := ""
    _levelIndex := 1
    _lang := ""

    ; cat: Catalog, cbs: { OnSelect, OnOpenManager, OnPreview, OnReload,
    ;   OnOpenDataDir, OnToggleAutoStart, IsAutoStart -> bool,
    ;   OnUpdate, UpdateLabel -> string, OnExit }
    ; 없는 콜백은 해당 항목이 비활성화되거나 아무 일도 하지 않는다.
    ; useLang: Lang 객체 (트레이 · 팝업 · 힌트 글자). 안 주면 한국어다.
    ; ★ 매개변수 이름을 lang 으로 짓지 않는다 - 대소문자를 가리지 않아 Lang 클래스를 가린다.
    __New(cat, cbs, useLang := 0) {
        this._cat := cat
        this._cbs := cbs
        this._lang := IsObject(useLang) ? useLang : Lang("ko")
        this._hotkeyFn := ObjBindMethod(this, "_OnHotkey")
    }

    ; 지금 선택된 단계 번호 (1부터, 표시용)
    CurrentLevelIndex => this._levelIndex

    ; ==========================================================================
    ; 1. 설치 / 해제
    ; ==========================================================================

    Install() {
        if this._installed
            return
        Hotkey(MenuPresenter.HotkeyName, this._hotkeyFn, "On")
        this._BuildTrayMenu()
        this._installed := true
    }

    Uninstall() {
        if !this._installed
            return
        try Hotkey(MenuPresenter.HotkeyName, "Off")
        A_TrayMenu.Delete()
        A_TrayMenu.AddStandard()
        this._installed := false
    }

    ; 설정 리로드 후 새 스냅샷 반영
    UpdateCatalog(cat) {
        this._cat := cat
        if (this._levelIndex > cat.Levels.Length)
            this._levelIndex := 1
    }

    ; 트레이를 현재 상태로 다시 그린다. 자동 실행을 켜고 끈 뒤 루트가 부른다 —
    ; 체크 표시와 실제가 어긋난 메뉴는 없느니만 못하다. 설치 전에는 아무 일도 하지 않는다.
    RefreshTray() {
        if this._installed
            this._BuildTrayMenu()
    }

    ; ==========================================================================
    ; 2. 단계 힌트 / 팝업 (테스트가 직접 부른다)
    ; ==========================================================================

    ; level: 단계 객체 또는 1부터의 번호
    LevelHintText(level) {
        lvlObj := this._ResolveLevel(level)
        levels := this._cat.Levels
        idx := this._IndexOfLevel(lvlObj)
        text := this._lang.Tr("root.levelHint", idx, levels.Length, lvlObj.Name)
        ; 단계가 하나뿐이면 Z 를 눌러도 바뀌지 않으므로 안내하지 않는다
        if (levels.Length > 1)
            text .= this._lang.Tr("root.hintCycle")
        else
            text .= this._lang.Tr("root.hintOnly")
        return text
    }

    ; 단계 객체가 단계 목록의 몇 번째인지. 목록에 없으면 지금 고른 번호.
    _IndexOfLevel(lvlObj) {
        for i, one in this._cat.Levels {
            if (one = lvlObj)
                return i
        }
        return this._levelIndex
    }

    ; -> Menu 객체. 항목을 고르면 OnSelect(level, menuRow) 만 부른다.
    BuildPopup(level) {
        lvlObj := this._ResolveLevel(level)
        root := Menu()
        ; 단계가 둘 이상이면 맨 위에 어느 단계인지 적어 둔다 (Win+Shift 를 떼면 힌트가 사라진다).
        ; 눌러지지 않는 항목이고, 하나뿐이면 군더더기라 두지 않는다.
        ; ★ 이름이 아주 길면 메뉴 항목 글자 수 제한(260)을 넘어 팝업 전체가 안 만들어진다 - 단계 이름을 자른다.
        ; ★ 같은 이름의 항목이 이미 있으면 Menu.Add 는 새로 더하지 않고 그 항목을 바꿔 버린다
        ;   (진짜 그룹이 비활성이 된다) - 겹치는 이름이면 제목을 두지 않는다. "같은 이름" 은 Windows 메뉴의
        ;   규칙이다 (Catalog.MenuNameSense - Straße 와 STRASSE 도 같다).
        entries := this._cat.Level1Entries(lvlObj.Seq)
        taken := Catalog.MenuNameMap()          ; 이 팝업에 들어가는 항목 이름들
        for entry in entries
            taken[this._Esc(entry)] := true
        ; ★ 맨 아래 앱 항목(설정 · 미리보기 · 다시 읽기)도 마찬가지다. 사용자 그룹과 이름이 같으면 Menu.Add 가 그
        ;   그룹을 앱 항목으로 바꿔 메뉴가 통째로 사라진다 - 앱 항목 쪽 이름에 표시를 붙여 둘 다 둔다.
        utils := []
        for one in [[this._lang.Tr("root.popupManager"), "OnOpenManager"], [this._lang.Tr("root.popupPreview"), "OnPreview"]
            , [this._lang.Tr("root.popupReload"), "OnReload"]] {
            label := one[1]
            while taken.Has(label)
                label .= " ·"
            taken[label] := true
            utils.Push({ Label: label, Callback: one[2] })
        }
        if (this._cat.Levels.Length > 1) {
            name := lvlObj.Name
            if (StrLen(name) > MenuPresenter.MaxLevelTitleChars)
                name := SubStr(name, 1, MenuPresenter.MaxLevelTitleChars) . "…"
            head := this._Esc(this._lang.Tr("root.popupLevel", this._IndexOfLevel(lvlObj), this._cat.Levels.Length, name))
            if !taken.Has(head) {
                root.Add(head, (*) => 0)
                root.Disable(head)
                root.Add()
            }
        }
        ; DEC-10: 메뉴는 누름 횟수마다 통째로 따로 있다. 그 단계의 행만 본다.
        ; ★ Level1Entries 다. Level1Names 는 구분선을 빼고 주므로, 그걸 쓰면
        ;   아래 구분선 가지가 영영 실행되지 않는다 (실제로 그랬다).
        for name in entries {
            if (name = MenuRow.SeparatorToken) {
                root.Add()
                continue
            }
            if (name = "")
                continue
            sub := Menu()
            added := 0
            for mRow in this._cat.ItemsInGroup(lvlObj.Seq, name) {
                if mRow.IsSeparator {
                    sub.Add()
                } else if (mRow.Level2 != "") {
                    sub.Add(this._Esc(mRow.Level2), this._FireSelect.Bind(this, lvlObj, mRow))
                    added += 1
                }
            }
            if (added > 0) {
                root.Add(this._Esc(name), sub)
            } else {
                ; 빈 하위 메뉴는 붙일 수 없으므로 비활성 항목으로 둔다
                root.Add(this._Esc(name), (*) => 0)
                root.Disable(this._Esc(name))
            }
        }
        root.Add()
        for one in utils
            this._AddUtility(root, one.Label, one.Callback)
        return root
    }

    ; ==========================================================================
    ; 3. Win+Shift+Z 상태 머신 (v0.5 복원, 단계 수는 Levels.Length)
    ; ==========================================================================

    _OnHotkey(*) {
        if this._busy
            return
        this._busy := true
        popup := ""
        try {
            levels := this._cat.Levels
            if (levels.Length = 0) {
                ToolTip(this._lang.Tr("root.noLevels"))
                SetTimer(() => ToolTip(), -2000)
                return
            }
            this._levelIndex := 1
            ToolTip(this.LevelHintText(levels[1]))
            KeyWait("z")
            cancelled := false
            while (GetKeyState("Shift", "P") && (GetKeyState("LWin", "P") || GetKeyState("RWin", "P"))) {
                if GetKeyState("Escape", "P") {
                    cancelled := true
                    break
                }
                if GetKeyState("z", "P") {
                    ; 단계가 1개면 순환하지 않는다
                    if (levels.Length > 1)
                        this._levelIndex := Mod(this._levelIndex, levels.Length) + 1
                    ToolTip(this.LevelHintText(levels[this._levelIndex]))
                    KeyWait("z")
                }
                Sleep(25)
            }
            ToolTip()
            if cancelled
                return
            ; INV-06: 수정키가 전부 떨어질 때까지 기다린다. 시간 초과면 팝업을 열지 않는다.
            if !this._WaitAllModifiersUp(3000) {
                ToolTip(this._lang.Tr("root.modsHeld"))
                SetTimer(() => ToolTip(), -2000)
                return
            }
            Sleep(60)
            popup := this.BuildPopup(levels[this._levelIndex])
        } finally {
            ToolTip()
            this._busy := false
        }
        ; 팝업은 busy 해제 뒤에 띄운다 (Show 는 선택/닫힘까지 블록된다)
        popup.Show()
    }

    _WaitAllModifiersUp(timeoutMs) {
        start := A_TickCount
        while true {
            anyDown := false
            for key in ["LShift", "RShift", "LCtrl", "RCtrl", "LAlt", "RAlt", "LWin", "RWin"] {
                if GetKeyState(key, "P") {
                    anyDown := true
                    break
                }
            }
            if !anyDown
                return true
            if ((A_TickCount - start) >= timeoutMs)
                return false
            Sleep(25)
        }
    }

    ; ==========================================================================
    ; 4. 트레이 메뉴
    ; ==========================================================================

    ; 네 묶음으로 나눈다. 묶음 안에서는 이름이 같은 말투로 끝난다 — 세 개가 전부
    ; "설정" 으로 시작하고 동사만 다르면, 무엇이 다른지 읽는 순간 알 수 있다.
    ;
    ;   설정   고치기 / 폴더 열기 / 다시 읽기   ← 같은 것을 다른 방식으로 다룬다
    ;   확인   전달 미리보기
    ;   이 PC  자동 실행
    ;   기타   정보 · 업데이트 / 종료
    _BuildTrayMenu() {
        A_TrayMenu.Delete()

        ; --- 설정 ---
        A_TrayMenu.Add(this._lang.Tr("tray.settings"), this._Trigger.Bind(this, "OnOpenManager"))
        ; 설정 파일들이 사는 폴더를 연다 (표 네 장 · settings.ini · 본문 HTML).
        ; 트레이에서 파일을 건드리는 길은 이 하나뿐이다 — 고치는 일은 설정 화면이 한다.
        this._AddUtility(A_TrayMenu, this._lang.Tr("tray.openDataDir"), "OnOpenDataDir")
        ; 디스크의 설정 파일을 다시 읽어 지금 돌고 있는 것과 바꿔 끼운다.
        ; (엑셀 등으로 파일을 직접 고친 뒤에 쓴다)
        this._AddUtility(A_TrayMenu, this._lang.Tr("tray.reload"), "OnReload")

        ; --- 확인 ---
        A_TrayMenu.Add()
        A_TrayMenu.Add(this._lang.Tr("tray.preview"), this._Trigger.Bind(this, "OnPreview"))

        ; --- 이 PC ---
        A_TrayMenu.Add()
        this._AddAutoStartItem()

        ; --- 기타 ---
        A_TrayMenu.Add()
        this._AddUpdateItem()
        this._AddUtility(A_TrayMenu, this._lang.Tr("tray.exit"), "OnExit")
    }

    ; 정보 · 업데이트 창을 연다. 1.4.1 에 [ℹ 정보] 와 [업데이트...] 를 이 하나로 합쳤다 -
    ; 둘 다 버전을 보여주고 둘 다 가끔 한 번 보는 것이다.
    ; (1.1.4 ~ 1.3.x 의 업데이트 항목은 릴리즈 페이지만 열었다)
    ;
    ; ★ 프레젠터는 업데이트 상태를 **모른다.** 글자는 루트가 UpdateLabel 로 준다 -
    ;   판단은 L1 에 있다. 콜백이 없거나 던지면 고정 글자다.
    ;   그래서 업데이터가 못 떴어도 트레이는 그려진다.
    _AddUpdateItem() {
        label := this._lang.Tr("tray.update")
        if HasProp(this._cbs, "UpdateLabel") {
            try {
                got := Trim(String(this._cbs.UpdateLabel.Call()))
                if (got != "")
                    label := got
            }
        }
        this._AddUtility(A_TrayMenu, label, "OnUpdate")
    }
    ; 한국어 기본 글자 (시험이 읽는다). 실제 글자는 화면 언어 표(tray.update)에서 온다.
    static UpdateLabelDefault => Lang("ko").Tr("tray.update")

    ; 체크 표시는 콜백이 알려주는 **실제 상태**로 그린다. 토글한 뒤에는 루트가
    ; RefreshTray() 를 불러 다시 짓는다 - 표시와 실제가 어긋난 메뉴는 없느니만 못하다.
    _AddAutoStartItem() {
        on := false
        if HasProp(this._cbs, "IsAutoStart") {
            try on := !!this._cbs.IsAutoStart.Call()
        }
        label := (on ? "✔ " : "　 ") . this._lang.Tr("tray.autostart")
        A_TrayMenu.Add(label, this._Trigger.Bind(this, "OnToggleAutoStart"))
        if !HasProp(this._cbs, "OnToggleAutoStart")
            A_TrayMenu.Disable(label)
    }

    ; ==========================================================================
    ; 5. 보조
    ; ==========================================================================

    _AddUtility(menuObj, label, cbName) {
        menuObj.Add(label, this._Trigger.Bind(this, cbName))
        if !HasProp(this._cbs, cbName)
            menuObj.Disable(label)
    }

    ; ★ 콜백은 **반드시 .Call() 로** 부른다. this._cbs.OnSelect(a, b) 처럼 메서드
    ;   문법으로 부르면 AHK v2 가 _cbs 객체를 **첫 인자로 끼워 넣어** 인자가 하나 더
    ;   간다. 받는 쪽이 (*) 로 받으면 조용히 넘어가지만, 인자 개수를 정확히 적은
    ;   함수는 "Too many parameters passed to function" 으로 터진다.
    ;
    ;   1.1.1 에서 실제로 터졌다: 조립 루트의 EngineSelect(level, menuRow) 가
    ;   인자 3개를 받아 메뉴 항목을 고르는 순간 죽었다. 나머지 셋은 받는 쪽이
    ;   (*) 라 들키지 않았을 뿐 똑같이 틀려 있었다.
    ;
    ;   obj.Prop(1,2) -> 3개 도착 / obj.Prop.Call(1,2) -> 2개 도착 (확인함)

    ; 이름으로 콜백을 찾아 부른다. 없으면 아무 일도 하지 않는다.
    _Trigger(cbName, *) {
        if !HasProp(this._cbs, cbName)
            return
        this._cbs.%cbName%.Call()
    }

    _FireSelect(lvlObj, mRow, *) {
        if !HasProp(this._cbs, "OnSelect")
            return
        this._cbs.OnSelect.Call(lvlObj, mRow)
    }


    _ResolveLevel(level) {
        if IsNumber(level)
            return this._cat.Levels[Integer(level)]
        return level
    }

    ; 메뉴 문구의 & 는 단축 문자 표시이므로 && 로 이스케이프한다
    _Esc(text) {
        return StrReplace(text, "&", "&&")
    }
}
