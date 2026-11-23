#Requires AutoHotkey v2.0

; ==============================================================================
; app/SettingsStore.ahk - 개인 환경설정(UserSetting\settings.ini) 저장소
;
; 계층: L2 응용. #Include 를 쓰지 않는다 (조립 루트가 CsvStore.ahk, WindowDriver.ahk 를
;       이 파일보다 먼저 포함한다). UI 를 참조하지 않고 OS 를 직접 건드리지 않는다.
;       파일 I/O 는 전부 CsvStore 를 거친다.
;
; 설계:
;   - 선언적 스키마(Schema)가 유일한 진실이다. 설정을 추가할 때는 스키마에 한 줄만 더하면
;     로드·저장·검증이 모두 된다.
;   - INI 를 IniRead/IniWrite 로 다루지 않고 텍스트로 직접 파싱한다. 그래야
;     (1) 모르는 키와 주석을 보존하고 (2) CsvStore 의 인코딩 안전 읽기·원자적 쓰기를
;     그대로 쓸 수 있다.
;   - Load 는 관대하다: 잘못된 값은 던지지 않고 클램핑/기본값 복귀 + 경고(Warnings).
;     Set 은 엄격하다: 잘못된 값이면 던진다 (UI 가 입력 시점에 잡아야 하므로).
;
; ★ 안전 (SPEC INV-01):
;   ForwardKey 는 사용자가 settings.ini 를 손으로 고칠 수 있는 값이다.
;   "key" 타입은 (1) WindowDriver.IsSendKeystroke 가 참이면 무조건 거부하고
;   (2) 허용 목록(AllowedKeys)에 있는 값만 받는다. 거부하면 기본값으로 되돌리고
;   경고를 남긴다. 이 경로로 발송 키가 들어올 수 없다.
;
; 한계: 인라인 주석("5 ; 메모")은 값의 일부로 읽힌다. 주석은 한 줄 전체로 쓴다.
; ==============================================================================

class SettingsStore {
    ; --------------------------------------------------------------------------
    ; 스키마. type: "enum" | "int" | "bool" | "string" | "key"
    ; --------------------------------------------------------------------------
    ; i18n-keep-begin - 스키마의 label · short 는 스키마 자신의 설명이다. 화면은 키로 번역해 보인다
    ;   (SettingsWindow._FieldText · settings.field*). 스키마는 언어를 모른다.
    static Schema := [
        ; Engine 키는 6단계에서 사라졌다. 엔진이 하나뿐이라 고를 것이 없다.
        ; 예전 settings.ini 에 남아 있는 Engine= 줄은 "모르는 키" 로 그대로 보존되고
        ; 무시된다 (_ParseText 참고). 지우려고 파일을 건드리지 않는다.
        ; OutlookProfile 키는 1.4.2 에서 사라졌다 (읽는 곳이 없었다). 예전 settings.ini 에
        ; 남은 그 줄은 모르는 키로 그대로 보존되고 무시된다.
        ; Language 키는 1.4.2 에서 한 번 지웠다가 화면 언어 기반(P0)과 함께 다시 만들었다.
        ;   auto | ko | en | pl, 기본값 auto (Windows 화면 언어를 따른다). 허용 값의 정본은 I18n.Settings.
        ;   모르는 값(옛 파일이 쓰던 다른 값 포함)은 auto 로 읽고 경고만 남긴다. 조립 루트가
        ;   설정을 읽기 **전에** PeekLanguage 로 이 값만 먼저 본다 (시작 시 복구 창이 뜨기 전).
        { key: "Language", section: "General", type: "enum", options: I18n.Settings.Clone(), default: I18n.DefaultSetting, label: "화면 언어 (Language)" },

        ; 이관을 마친 뒤 남은 옛 .csv 를 치울지 한 번 묻고, 답을 기억한다.
        ; 매번 물으면 잔소리다. "아니요" 를 고르셨으면 다시 묻지 않는다.
        { key: "LegacyTidyAsked", section: "General", type: "bool", default: false, label: "옛 .csv 정리를 물어봤는가" },
        ; 처음 한 번 "새 버전을 확인할까요?" 를 물었는가. 답과 상관없이 다시 묻지 않는다.
        { key: "UpdateAsked", section: "General", type: "bool", default: false, label: "업데이트 확인을 물어봤는가" },

        ; 업데이트 (SPEC §7.0 / DEC-07). Channel=GitHub 면 자동 확인이 켜져 있다.
        ; ★ 기본값은 Off 다. 업데이트는 고장나면 **고치는 수단까지 같이 잃는** 기능이라
        ;   켜겠다고 해야 켜진다. 새 엔진을 Legacy 로 두었던 것과 같은 이유다.
        ; ★ 허용 값과 옛 이름 별칭은 UpdatePlan 이 정본이다 (한 곳). 조립 루트가
        ;   UpdatePlan 을 이 파일보다 먼저 포함해야 한다.
        ; ★ 1.4.1 에서 Repository · SharePath · CheckIntervalHours 를 지웠다. 공개 저장소
        ;   하나만 보고 간격은 고정(UpdatePlan.CheckIntervalHours)이다. 옛 settings.ini 에
        ;   남은 그 줄들은 모르는 키로 보존되고 무시된다. 옛 값 LocalShare 는 Off 로 읽는다.
        { key: "Channel", section: "Update", type: "enum", options: UpdatePlan.Channels, aliases: UpdatePlan.ChannelAliases, default: "Off", label: "새 버전 자동 확인" },


        { key: "ForwardKey", section: "Automation", type: "key", default: "^f", label: "전달 열기 키" },
        { key: "TimingPreset", section: "Automation", type: "enum", options: ["Fast", "Balanced", "Safe", "Custom"], default: "Balanced", label: "입력 속도" },
        ; 참조 칸에서 본문 칸까지 Tab 을 몇 번 누르는가. Outlook 화면에 숨은 참조(Bcc) 칸을
        ; 펼쳐 두셨다면 칸이 하나 더 있으니 하나 더 크게 적는다.
        ; ★ 1.4.1 에서 BccVisibleExtraTab(추가 Tab) 을 이 값 하나로 합쳤다. 옛 settings.ini 에
        ;   그 줄이 0 보다 크게 남아 있으면 Load 가 이 값에 더하고 그 줄을 지운다 (_Migrate).
        { key: "CcToBodyTabs", section: "Automation", type: "int", min: 0, max: 8, default: 2, label: "참조에서 본문까지 Tab 횟수" },
        { key: "RestoreClipboard", section: "Automation", type: "bool", default: true, label: "클립보드 복원" },
        ; MultiPressWindowMs 는 두지 않는다.
        ; 결재 단계 선택은 Win+Shift 를 **누르고 있는 동안** Z 를 반복하는 방식이라
        ; 수정키를 쥐고 있는 것 자체가 시간 창이다. 별도 타이머를 두면 중복이고,
        ; 천천히 누르는 사용자를 중간에 끊어버리는 부작용만 생긴다.
        ; 아무도 읽지 않는 설정은 조정해도 효과가 없어 사용자를 헷갈리게 하므로 남기지 않는다.

        ; Custom 프리셋일 때만 쓰이는 단계별 지연값. **매크로가 도는 순서**다 (ComposeAdapter).
        ; short 는 설정 창 표의 ⏱ 칸 옆에 붙는 짧은 이름이다 (단계 이름이 앞에 있으므로).
        ; ★ 이름은 코드가 **실제로 기다리는 자리**를 말한다. 받는 사람 · 참조 칸은
        ;   클립보드에 올림 → [붙여넣기 전] → 붙여넣기 → [뒤] → Enter → [뒤] 순서다.
        ;   1.4.0 까지 "붙여넣기 후 대기" 라고 적혀 있었지만 실제로는 붙여넣기 **전**이었다.
        ;
        ; ★ 1.4.1: 전에는 6개를 여러 단계가 돌려 썼다 (붙여넣기 후 · 확정 후 · 칸 이동 후 를
        ;   받는 사람 · 참조 · 본문이 같이). 사장님이 단계마다 따로 고치고 싶다고 하셔서
        ;   단계마다 하나씩 10개로 나눴다. 옛 이름(FieldPasteMs · FieldCommitMs ·
        ;   TabTransitionMs)이 적힌 settings.ini 는 Load 가 새 이름으로 이어받는다 (_Migrate).
        { key: "ForwardOpenMs", section: "Timing", type: "int", min: 0, max: 60000, default: 900, label: "전달 창 열림 대기", short: "창 열림" },
        { key: "ToPasteMs", section: "Timing", type: "int", min: 0, max: 60000, default: 50, label: "받는 사람 붙여넣기 전 대기", short: "붙여넣기 전" },
        { key: "ToCommitMs", section: "Timing", type: "int", min: 0, max: 60000, default: 200, label: "받는 사람 붙여넣기 · Enter 뒤 대기", short: "붙여넣기 · Enter 뒤" },
        { key: "CcTabMs", section: "Timing", type: "int", min: 0, max: 60000, default: 250, label: "참조 칸으로 이동 후 대기", short: "이동 후" },
        { key: "CcPasteMs", section: "Timing", type: "int", min: 0, max: 60000, default: 50, label: "참조 붙여넣기 전 대기", short: "붙여넣기 전" },
        { key: "CcCommitMs", section: "Timing", type: "int", min: 0, max: 60000, default: 200, label: "참조 붙여넣기 · Enter 뒤 대기", short: "붙여넣기 · Enter 뒤" },
        { key: "BodyTabMs", section: "Timing", type: "int", min: 0, max: 60000, default: 250, label: "본문 칸으로 Tab 한 번마다 대기", short: "Tab 한 번마다" },
        { key: "BodyReadyMs", section: "Timing", type: "int", min: 0, max: 60000, default: 600, label: "본문 준비 대기", short: "본문 칸 준비" },
        { key: "BodyPasteMs", section: "Timing", type: "int", min: 0, max: 60000, default: 50, label: "본문 붙여넣기 전 대기", short: "붙여넣기 전" },
        { key: "ClipboardRestoreMs", section: "Timing", type: "int", min: 0, max: 60000, default: 800, label: "클립보드 복원 전 대기", short: "되돌리기 전" }
    ]
    ; i18n-keep-end

    ; 옛 [Timing] 이름 -> 그 값을 이어받는 새 이름들 (1.4.1). 새 이름이 파일에 없을 때만 쓴다.
    static LegacyTimingSources := Map(
        "ToPasteMs", "FieldPasteMs", "CcPasteMs", "FieldPasteMs", "BodyPasteMs", "FieldPasteMs",
        "ToCommitMs", "FieldCommitMs", "CcCommitMs", "FieldCommitMs",
        "CcTabMs", "TabTransitionMs", "BodyTabMs", "TabTransitionMs"
    )

    ; 한 설정의 정의. 없는 키면 "".
    ;
    ; 범위(min·max)를 화면이 읽을 때 쓴다. 숫자를 저쪽에 베껴 두면 어긋나고,
    ; 어긋나면 "바꿉니다" 라고 말한 뒤 거부당한다 - 사람은 영문을 모른다.
    static SpecFor(key) {
        want := Trim(String(key))
        for s in SettingsStore.Schema {
            if (StrCompare(s.key, want, false) = 0)
                return s
        }
        return ""
    }

    ; 화면 언어 설정(auto | ko | en | pl)만 먼저 읽는다. 파일이 없거나 못 읽거나 깨졌으면 auto.
    ; 시작할 때 복구 창이 뜨기 전에 언어를 정하려고 쓴다. 파일을 만들거나 고치지 않는다.
    static PeekLanguage(path) {
        try {
            probe := SettingsStore(path)
            probe.Load()
            return probe.Get("Language")
        }
        return I18n.DefaultSetting
    }

    ; "key" 타입이 받는 값. 전달 계열뿐이다. 소문자로 비교하고 이 표기로 저장한다.
    static AllowedKeys := ["^f", "^+f"]

    ; TimingProfile 이 돌려주는 필드 (= [Timing] 섹션의 키). 매크로 순서다.
    static TimingKeys := ["ForwardOpenMs", "ToPasteMs", "ToCommitMs", "CcTabMs"
        , "CcPasteMs", "CcCommitMs", "BodyTabMs", "BodyReadyMs", "BodyPasteMs", "ClipboardRestoreMs"]

    ; 프리셋 표 (소문자 이름 -> 값). Custom 은 여기 없고 [Timing] 을 쓴다.
    static Presets := Map(
        ; 값은 1.4.0 의 프리셋 그대로다 - 나누기만 했다. 단계마다 같은 숫자로 시작한다.
        "fast", { ForwardOpenMs: 600, ToPasteMs: 30, ToCommitMs: 120, CcTabMs: 150
            , CcPasteMs: 30, CcCommitMs: 120, BodyTabMs: 150, BodyReadyMs: 400, BodyPasteMs: 30, ClipboardRestoreMs: 500 },
        "balanced", { ForwardOpenMs: 900, ToPasteMs: 50, ToCommitMs: 200, CcTabMs: 250
            , CcPasteMs: 50, CcCommitMs: 200, BodyTabMs: 250, BodyReadyMs: 600, BodyPasteMs: 50, ClipboardRestoreMs: 800 },
        "safe", { ForwardOpenMs: 1500, ToPasteMs: 100, ToCommitMs: 350, CcTabMs: 450
            , CcPasteMs: 100, CcCommitMs: 350, BodyTabMs: 450, BodyReadyMs: 1000, BodyPasteMs: 100, ClipboardRestoreMs: 1200 }
    )

    ; --------------------------------------------------------------------------
    ; 인스턴스 상태
    ; --------------------------------------------------------------------------
    _path := ""
    _values := ""        ; Map(키 -> 검증된 값), 대소문자 무시
    _lines := []         ; 원본 INI 줄 구조 (모르는 키·주석 보존용)
    _warnings := []
    _listeners := []

    __New(iniPath) {
        this._path := iniPath
        this._values := Map()
        this._values.CaseSense := "Off"
        this._lines := []
        this._warnings := []
        this._listeners := []
        this._ApplyDefaults()
    }

    ; Load 중 발견한 문제. 항상 사본을 돌려준다.
    Warnings => this._warnings.Clone()

    ; ==========================================================================
    ; 1. 스키마 조회
    ; ==========================================================================

    ; 스키마 항목의 사본. UI 가 라벨·옵션을 읽을 때 쓴다. 없으면 던진다.
    static Describe(key) {
        item := SettingsStore._FindItem(key)
        if !IsObject(item)
            throw Error("Unknown setting key: " . key)
        copy := item.Clone()
        if item.HasProp("options")
            copy.options := item.options.Clone()
        return copy
    }

    static _FindItem(key) {
        key := String(key)
        for entry in SettingsStore.Schema {
            if (StrLower(entry.key) = StrLower(key))
                return entry
        }
        return ""
    }

    static _FindItemIn(section, key) {
        for entry in SettingsStore.Schema {
            if (StrLower(entry.section) = StrLower(section) && StrLower(entry.key) = StrLower(key))
                return entry
        }
        return ""
    }

    Has(key) {
        return IsObject(SettingsStore._FindItem(key))
    }

    ; ==========================================================================
    ; 2. 값 접근
    ; ==========================================================================

    Get(key) {
        item := SettingsStore._FindItem(key)
        if !IsObject(item)
            throw Error("Unknown setting key: " . key)
        return this._values[item.key]
    }

    ; 검증 후 보관한다. 잘못된 값이면 던진다 (클램핑하지 않는다). 파일에는 Save 에서 쓴다.
    Set(key, value) {
        item := SettingsStore._FindItem(key)
        if !IsObject(item)
            throw Error("Unknown setting key: " . key)
        res := SettingsStore._Coerce(item, value, true)
        if !res.ok
            throw I18n.Err(res.rk, item.key, res.ra*)
        this._values[item.key] := res.value
    }

    ; 현재 입력 속도 프로필. 프리셋이 Custom 이 아니면 [Timing] 값은 무시한다.
    TimingProfile() {
        preset := StrLower(String(this.Get("TimingPreset")))
        profile := {}
        if (preset != "custom" && SettingsStore.Presets.Has(preset)) {
            src := SettingsStore.Presets[preset]
            for name in SettingsStore.TimingKeys
                profile.%name% := src.%name%
            return profile
        }
        for name in SettingsStore.TimingKeys
            profile.%name% := this.Get(name)
        return profile
    }

    ; Save 후 호출할 콜백 등록. 콜백은 (settingsStore) 를 받는다.
    OnChanged(callback) {
        if !HasMethod(callback)
            throw Error("OnChanged: the callback is not callable.")
        this._listeners.Push(callback)
    }

    ; ==========================================================================
    ; 3. 로드
    ; ==========================================================================

    ; 파일이 없으면 전부 기본값이다. 파일을 만들지는 않는다.
    ; 인코딩이 불확실하면 CsvStore.ReadText 가 던진다 - 그대로 전파한다
    ; (읽지 못한 파일을 기본값으로 덮어쓰는 사고를 막기 위해).
    Load() {
        this._warnings := []
        this._lines := []
        this._ApplyDefaults()

        if !FileExist(this._path)
            return

        text := CsvStore.ReadText(this._path)
        this._ParseText(text)
        this._Migrate()
    }

    ; 옛 settings.ini 를 지금 이름으로 이어받는다 (1.4.1). 사용자가 잘못한 것이 아니므로
    ; 경고를 올리지 않는다. 다음 [설정 저장] 때 새 이름으로 쓰인다.
    ;
    ;   1. 나눈 대기: 새 이름이 파일에 없고 옛 이름(FieldPasteMs 등)이 있으면 그 값을 쓴다.
    ;      옛 줄은 모르는 키로 남는다 - 새 이름이 생긴 뒤에는 다시 읽히지 않는다
    ;   2. BccVisibleExtraTab: 0 보다 크면 CcToBodyTabs 에 더하고 **그 줄을 지운다.**
    ;      남겨 두면 다음 Load 가 또 더해서 Tab 이 계속 늘어난다
    _Migrate() {
        present := Map()
        present.CaseSense := "Off"
        legacy := Map()
        legacy.CaseSense := "Off"
        for ln in this._lines {
            if (ln.t != "kv")
                continue
            if ln.known
                present[ln.key] := true
            else
                legacy[ln.key] := { sec: ln.sec, text: ln.text }
        }

        for newKey, oldKey in SettingsStore.LegacyTimingSources {
            if (present.Has(newKey) || !legacy.Has(oldKey))
                continue
            if (StrLower(legacy[oldKey].sec) != "timing")
                continue
            raw := Trim(SubStr(legacy[oldKey].text, InStr(legacy[oldKey].text, "=") + 1))
            res := SettingsStore._Coerce(SettingsStore._FindItem(newKey), raw, false)
            if (res.msg = "")
                this._values[newKey] := res.value
        }

        if legacy.Has("BccVisibleExtraTab") {
            ln := legacy["BccVisibleExtraTab"]
            extra := 0
            try extra := Integer(Trim(SubStr(ln.text, InStr(ln.text, "=") + 1)))
            if (extra > 0) {
                item := SettingsStore._FindItem("CcToBodyTabs")
                this._values["CcToBodyTabs"] := Min(item.max, Integer(this._values["CcToBodyTabs"]) + extra)
            }
            kept := []
            for one in this._lines {
                if (one.t = "kv" && !one.known && StrLower(one.key) = "bccvisibleextratab")
                    continue
                kept.Push(one)
            }
            this._lines := kept
        }
    }

    _ApplyDefaults() {
        for item in SettingsStore.Schema
            this._values[item.key] := item.default
    }

    _ParseText(text) {
        if (SubStr(text, 1, 1) = Chr(0xFEFF))
            text := SubStr(text, 2)

        section := ""
        for rawLine in StrSplit(text, "`n") {
            line := RTrim(rawLine, "`r")
            trimmed := Trim(line)

            if (trimmed = "") {
                this._lines.Push({ t: "blank", sec: section, text: "" })
                continue
            }
            first := SubStr(trimmed, 1, 1)
            if (first = Chr(59) || first = "#") {
                this._lines.Push({ t: "comment", sec: section, text: line })
                continue
            }
            if (first = "[" && SubStr(trimmed, -1) = "]") {
                section := Trim(SubStr(trimmed, 2, StrLen(trimmed) - 2))
                this._lines.Push({ t: "section", sec: section, text: line })
                continue
            }
            ; 닫히지 않은 머리글("[Update")은 구역을 시작한 것이 아니다. 줄은 그대로 보존하되,
            ; 뒤따르는 키를 앞 구역의 것으로 읽지 않는다 - 어느 구역인지 알 수 없으므로 구역 없음이다.
            if (first = "[") {
                section := ""
                this._lines.Push({ t: "raw", sec: section, text: line })
                continue
            }
            eq := InStr(trimmed, "=")
            if (!eq) {
                ; 해석할 수 없는 줄도 버리지 않고 보존한다
                this._lines.Push({ t: "raw", sec: section, text: line })
                continue
            }
            k := Trim(SubStr(trimmed, 1, eq - 1))
            v := Trim(SubStr(trimmed, eq + 1))

            item := SettingsStore._FindItemIn(section, k)
            if !IsObject(item) {
                ; 모르는 키: 값은 건드리지 않고 그대로 보존한다
                this._lines.Push({ t: "kv", sec: section, key: k, known: false, text: line })
                continue
            }

            this._lines.Push({ t: "kv", sec: section, key: item.key, known: true, text: line })
            res := SettingsStore._Coerce(item, v, false)
            this._values[item.key] := res.value
            if (res.msg != "")
                this._warnings.Push("[" . item.section . "] " . res.msg)     ; msg 가 "설정이름: 이유" 다
        }
    }

    ; ==========================================================================
    ; 4. 저장
    ; ==========================================================================

    ; 기존 파일을 원자적으로 교체한다. 그 뒤 OnChanged 콜백을 부른다.
    Save() {
        text := this.ToIniText()
        CsvStore.WriteTextAtomic(this._path, text)

        for cb in this._listeners {
            try {
                cb.Call(this)
            } catch as err {
                ; 콜백 실패가 저장 자체를 깨면 안 된다. 조용히 넘기지 않고 경고로 남긴다.
                this._warnings.Push("OnChanged callback error: " . err.Message)
            }
        }
    }

    ; 저장할 INI 문자열. 원본의 주석·모르는 키·순서를 보존하고, 아는 키는 현재 값으로 바꾼다.
    ; 파일에 없던 아는 키는 해당 섹션 끝(섹션이 없으면 파일 끝)에 추가한다.
    ToIniText() {
        out := []
        written := Map()
        written.CaseSense := "Off"

        for ln in this._lines {
            if (ln.t = "kv" && ln.known) {
                id := ln.sec . "|" . ln.key
                if written.Has(id)
                    continue                      ; 중복 키는 첫 줄만 남긴다
                written[id] := true
                known := SettingsStore._FindItemIn(ln.sec, ln.key)
                out.Push({ t: "kv", sec: ln.sec, text: ln.key . "=" . SettingsStore._Format(known, this._values[ln.key]) })
            } else {
                out.Push({ t: ln.t, sec: ln.sec, text: ln.text })
            }
        }

        if (out.Length = 0)
            out.Push({ t: "comment", sec: "", text: Chr(59) . " Outlook Template 개인 환경설정" })  ; i18n-keep

        ; 파일에 없던 아는 키를 섹션별로 추가 (스키마 순서)
        for item in SettingsStore.Schema {
            if written.Has(item.section . "|" . item.key)
                continue
            entry := { t: "kv", sec: item.section, text: item.key . "=" . SettingsStore._Format(item, this._values[item.key]) }
            at := SettingsStore._LastIndexOfSection(out, item.section)
            if (at > 0) {
                out.InsertAt(at + 1, entry)
            } else {
                if (out.Length > 0 && out[out.Length].t != "blank")
                    out.Push({ t: "blank", sec: "", text: "" })
                out.Push({ t: "section", sec: item.section, text: "[" . item.section . "]" })
                out.Push(entry)
            }
            written[item.section . "|" . item.key] := true
        }

        result := ""
        for ln in out
            result .= ln.text . "`r`n"
        return result
    }

    ; 섹션 머리글 또는 키 줄 중 마지막 위치. 없으면 0.
    static _LastIndexOfSection(arr, section) {
        ; 줄마다 자기 구역(ln.sec)으로 판단한다. 닫히지 않은 머리글("[Broken") 뒤의 줄은
        ; 구역이 "" 라서 앞 구역에 들지 않는다 - 읽을 때(_ParseText)와 같은 경계다. 그래서
        ; 새 키는 앞 구역의 진짜 범위 끝(깨진 머리글 앞)에 들어간다.
        last := 0
        want := StrLower(section)
        for i, ln in arr {
            if ((ln.t = "section" || ln.t = "kv") && StrLower(ln.sec) = want)
                last := i
        }
        return last
    }

    ; INI 에 쓸 문자열. AHK 의 true/false 는 1/0 이라 값만으로는 bool 을 구별할 수 없으므로
    ; 스키마 type 으로 판단한다.
    static _Format(item, value) {
        if (item.type = "bool")
            return value ? "1" : "0"
        return String(value)
    }

    ; ==========================================================================
    ; 5. 검증. 순수 함수: 상태를 바꾸지 않는다.
    ;
    ; strict=false (Load): 범위 밖 int 는 클램핑, 나머지는 기본값 복귀. 항상 value 를 준다.
    ; strict=true  (Set) : 어느 쪽이든 ok=false 로 알린다 (호출자가 던진다).
    ; 반환: { ok, value, msg }  - msg 가 비어 있지 않으면 경고 대상이다.
    ; ==========================================================================
    static _Coerce(item, raw, strict) {
        kind := item.type
        if (kind = "int")
            return SettingsStore._CoerceInt(item, raw, strict)
        if (kind = "bool")
            return SettingsStore._CoerceBool(item, raw, strict)
        if (kind = "enum")
            return SettingsStore._CoerceEnum(item, raw, strict)
        if (kind = "key")
            return SettingsStore._CoerceKey(item, raw, strict)
        if (kind = "string")
            return SettingsStore._CoerceString(item, raw, strict)
        throw Error("Schema error: unknown type '" . kind . "' (" . item.key . ")")
    }

    ; 이유(rk = 표의 열쇠, ra = 설정 이름 뒤에 오는 인자들). 글은 "설정이름: 이유" 모양이다.
    ; ★ strict(Set)는 rk · ra 로 I18n.Err 를 던져 화면이 자기 언어로 보이게 하고,
    ;   Load 의 경고(msg)는 로그용이라 한국어로 남긴다.
    static _Why(item, rk, ra) {
        return SettingsStore._Ko(rk, item.key, ra*)
    }

    ; 로그용 한국어 글 (Load 의 경고). 화면에 보이는 글은 I18n.Err 가 맡는다.
    static _Ko(key, args*) {
        code := "ko"
        return I18n.Tr(code, key, args*)
    }

    static _Reject(item, strict, rk, ra*) {
        msg := SettingsStore._Why(item, rk, ra)
        if strict
            return { ok: false, value: item.default, msg: msg, rk: rk, ra: ra }
        return { ok: true, value: item.default, msg: msg . SettingsStore._Ko("data.valDefaulted"
            , SettingsStore._Format(item, item.default)), rk: rk, ra: ra }
    }

    static _CoerceInt(item, raw, strict) {
        s := Trim(String(raw))
        if !RegExMatch(s, "^[+-]?\d+$")
            return SettingsStore._Reject(item, strict, "data.valNotNumber", s)

        neg := (SubStr(s, 1, 1) = "-")
        digits := LTrim(s, "+-")
        digits := LTrim(digits, "0")
        lo := item.min
        hi := item.max

        ; 자리수가 너무 길면 정수 변환이 넘칠 수 있으므로 방향만 보고 경계로 보낸다
        if (StrLen(digits) > 9) {
            val := neg ? lo : hi
            tooLong := true
        } else {
            val := (digits = "") ? 0 : Integer(digits)
            if neg
                val := -val
            tooLong := false
        }

        if (tooLong || val < lo || val > hi) {
            clamped := (val < lo) ? lo : (val > hi ? hi : val)
            ra := [lo, hi, s]
            msg := SettingsStore._Why(item, "data.valRange", ra)
            if strict
                return { ok: false, value: item.default, msg: msg, rk: "data.valRange", ra: ra }
            return { ok: true, value: clamped, msg: msg . SettingsStore._Ko("data.valClamped", clamped)
                , rk: "data.valRange", ra: ra }
        }
        return { ok: true, value: val, msg: "" }
    }

    static _CoerceBool(item, raw, strict) {
        s := StrLower(Trim(String(raw)))
        if (s = "1" || s = "true" || s = "yes")
            return { ok: true, value: true, msg: "" }
        if (s = "0" || s = "false" || s = "no")
            return { ok: true, value: false, msg: "" }
        return SettingsStore._Reject(item, strict, "data.valNotBool", s)
    }

    static _CoerceEnum(item, raw, strict) {
        s := Trim(String(raw))
        for opt in item.options {
            if (StrLower(opt) = StrLower(s))
                return { ok: true, value: opt, msg: "" }     ; 목록의 표기로 정규화
        }
        ; ★ 옛 이름은 새 이름으로 받는다 (예: Channel=GitHubPrivate -> GitHub).
        ;   경고 없이 받는다 - 사용자가 잘못한 것이 아니다. 다음 저장 때 새 이름으로 쓰인다.
        if (item.HasProp("aliases") && item.aliases.Has(StrLower(s)))
            return { ok: true, value: item.aliases[StrLower(s)], msg: "" }
        return SettingsStore._Reject(item, strict, "data.valNotInList", s)
    }

    ; ★ 안전: 발송 키는 무조건 거부하고, 허용 목록 밖도 거부한다.
    static _CoerceKey(item, raw, strict) {
        s := Trim(String(raw))
        if WindowDriver.IsSendKeystroke(s)
            return SettingsStore._Reject(item, strict, "data.valSendKey", s)
        low := StrLower(s)
        for allowed in SettingsStore.AllowedKeys {
            if (low = allowed)
                return { ok: true, value: allowed, msg: "" }
        }
        return SettingsStore._Reject(item, strict, "data.valKeyNotAllowed", s)
    }

    static _CoerceString(item, raw, strict) {
        s := Trim(String(raw))
        ; 줄바꿈이 들어가면 INI 구조가 깨진다
        if (InStr(s, "`n") || InStr(s, "`r"))
            return SettingsStore._Reject(item, strict, "data.valNewline")
        return { ok: true, value: s, msg: "" }
    }
}
