#Requires AutoHotkey v2.0

; ==============================================================================
; src/domain/I18n.ahk
; L1 도메인: 화면 글자 조회 (한국어 · 영어 · 폴란드어)
;
; - 순수하다. 디스크 · 창 · OS 를 보지 않고, 바뀌는 전역 상태("지금 언어")도 없다.
;   조회는 (언어, 키, 인자) 의 함수다. OS 언어를 읽는 일과 settings.ini 를 읽는 일은
;   조립 루트(L4)와 SettingsStore(L2)가 하고, 여기서는 그 결과를 받아 판단만 한다.
; - 글자 표는 StringsCore 처럼 영역별 파일에 있다 (Sources 가 그 목록).
;   한 줄 = [키, 한국어, 영어, 폴란드어].
; - 없는 키는 "[[키]]" 로 **눈에 띄게** 돌려준다. 던지지 않는다.
; - 그 언어의 글자가 비어 있으면 영어 -> 한국어 순으로 대신한다.
; - 화면은 Lang 인스턴스 하나를 받아 .Tr(키, 인자...) 로 쓴다. 조립 루트가 만들어
;   deps 로 넘긴다 (ARCHITECTURE §2.6: 싱글톤 대신 인스턴스).
;
; ★ 함수 이름을 T 로 짓지 않는다. AHK v2 는 대소문자를 가리지 않아 시험 도구 T 와
;   지역 변수 T 를 가린다. 그래서 조회 이름이 Tr 이다.
; ==============================================================================

class I18n {
    ; 표의 열 순서 (행의 2~4번째 칸). 코드로 쓰는 값이기도 하다.
    static Codes := ["ko", "en", "pl"]
    ; settings.ini 의 Language 가 받는 값
    static Settings := ["auto", "ko", "en", "pl"]
    static DefaultSetting := "auto"
    ; 그 언어의 글자가 비었을 때 차례로 찾는 언어
    static FallbackOrder := ["en", "ko"]

    ; 글자 표를 든 클래스들. 영역을 더하면 여기에 한 줄 더한다.
    ; (클래스 이름은 부를 때 처음 읽는다 - 포함 순서와 무관하다)
    static Sources() {
        return [StringsCore, StringsSettings, StringsPreview
            , StringsRoot, StringsWorkbook, StringsData, StringsDomain]
    }

    ; 이 표는 폴란드어 칸을 비워 둘 수 있는가 (비우면 영어가 보인다 - "영어가 기본" 원칙, 2026-11-21).
    ;   드문 · 기술적인 오류 글이 모인 P2 표만 static EnglishDefault := true 로 연다.
    ;   한국어 · 영어는 어느 표든 반드시 있다.
    static AllowsEmptyPl(src) {
        return HasProp(src, "EnglishDefault") && src.EnglishDefault
    }

    ; --------------------------------------------------------------------------
    ; 사용자 언어로 옮길 수 있는 오류
    ;   throw I18n.Err("data.errNoFile", path)
    ; Message 는 **한국어 글**이다 (로그 · 예전 시험 · 키를 모르는 받는 쪽은 그대로 동작한다).
    ; MsgKey · MsgArgs 를 달아 두면 화면이 Lang.ErrText(err) 로 그 사람의 언어로 보인다.
    ; UpdateManager.Fail 이 먼저 쓰던 약속(MsgKey/MsgArgs)과 같다.
    ; --------------------------------------------------------------------------
    static Err(key, args*) {
        e := Error(I18n.Tr("ko", key, args*))
        e.MsgKey := key
        e.MsgArgs := args
        return e
    }

    ; --------------------------------------------------------------------------
    ; 언어 정하기
    ; --------------------------------------------------------------------------

    static IsCode(code) {
        for one in I18n.Codes {
            if (one = code)
                return true
        }
        return false
    }

    ; 언어 고르기 목록에 쓰는 그 언어 자신의 이름. ★ 번역하지 않는다 - 읽지 못하는 언어로 바뀐
    ;   사람도 자기 언어를 찾아 되돌릴 수 있어야 한다 (그래서 글자 표가 아니라 여기 있다).
    static NativeName(code) {
        switch code {
            case "ko": return "한국어"  ; i18n-keep
            case "en": return "English"
            case "pl": return "Polski"
        }
        return String(code)
    }

    ; settings.ini 의 값 -> auto | ko | en | pl. 모르는 값은 auto 다 (옛 파일을 깨지 않는다).
    static Normalize(setting) {
        low := StrLower(Trim(String(setting)))
        for one in I18n.Settings {
            if (one = low)
                return one
        }
        return I18n.DefaultSetting
    }

    ; Windows 의 LANGID -> 코드. 아래 10비트가 주 언어다: 0x12 한국어, 0x15 폴란드어, 나머지는 영어.
    static FromLangId(langId) {
        primary := 0
        try primary := Integer(langId) & 0x3FF
        if (primary = 0x12)
            return "ko"
        if (primary = 0x15)
            return "pl"
        return "en"
    }

    ; 설정값 + OS 언어 -> 화면 언어 코드
    static Resolve(setting, langId) {
        norm := I18n.Normalize(setting)
        if (norm = "auto")
            return I18n.FromLangId(langId)
        return norm
    }

    ; --------------------------------------------------------------------------
    ; 표
    ; --------------------------------------------------------------------------

    ; 모든 표의 행 (소스 순서대로)
    static Rows() {
        out := []
        for src in I18n.Sources() {
            for row in src.Rows
                out.Push(row.Clone())      ; 사본: 받은 쪽이 고쳐도 표(와 다른 Lang)는 그대로다
        }
        return out
    }

    ; 키 -> 행. 키가 겹치면 먼저 나온 행이 이긴다 (겹침은 Duplicates 가 따로 알린다).
    static Index() {
        idx := Map()
        for row in I18n.Rows() {
            if !idx.Has(row[1])
                idx[row[1]] := row
        }
        return idx
    }

    ; 두 번 이상 나온 키들
    static Duplicates() {
        seen := Map()
        dupes := []
        for row in I18n.Rows() {
            if seen.Has(row[1])
                dupes.Push(row[1])
            seen[row[1]] := true
        }
        return dupes
    }

    ; 행의 몇 번째 칸이 그 언어인가 (키가 1번이라 한국어가 2번)
    static Column(code) {
        for i, one in I18n.Codes {
            if (one = code)
                return i + 1
        }
        return 0
    }

    ; --------------------------------------------------------------------------
    ; 조회
    ; --------------------------------------------------------------------------

    ; 편의 호출. 부를 때마다 색인을 새로 만든다 - 자주 부를 화면은 Lang 을 쓴다.
    static Tr(code, key, args*) {
        return I18n.Translate(I18n.Index(), code, key, args)
    }

    ; index: I18n.Index() 의 결과, args: 자리 표시자에 채울 값 배열
    static Translate(index, code, key, args := "") {
        if !index.Has(key)
            return "[[" . key . "]]"
        row := index[key]
        order := [code]
        for fallback in I18n.FallbackOrder {
            if (fallback != code)
                order.Push(fallback)
        }
        for one in order {
            col := I18n.Column(one)
            if (col = 0 || col > row.Length)
                continue
            text := row[col]
            if (text != "")
                return I18n.Fill(text, IsObject(args) ? args : [])
        }
        return "[[" . key . "]]"
    }

    ; {1} {2} ... 를 인자로 채운다. 인자가 모자라면 자리 표시자를 그대로 둔다.
    ; 한 번에 훑으므로, 인자 안에 {2} 가 들어 있어도 다시 채우지 않는다.
    static Fill(text, args) {
        out := ""
        pos := 1
        while RegExMatch(text, "\{(\d+)\}", &m, pos) {
            out .= SubStr(text, pos, m.Pos - pos)
            n := Integer(m[1])
            if (n >= 1 && n <= args.Length && args.Has(n))
                out .= String(args[n])
            else
                out .= m[0]
            pos := m.Pos + m.Len
        }
        return out . SubStr(text, pos)
    }

    ; 글자에 든 자리 표시자 번호 집합을 "1,2" 처럼 돌려준다 (번호 순, 중복 없음).
    static Placeholders(text) {
        found := Map()
        pos := 1
        while RegExMatch(text, "\{(\d+)\}", &m, pos) {
            found[Integer(m[1])] := true
            pos := m.Pos + m.Len
        }
        list := ""
        for n, _ in found
            list .= (list = "" ? "" : "`n") . n
        if (list = "")
            return ""
        return StrReplace(Sort(list, "N"), "`n", ",")
    }
}

; 화면이 들고 쓰는 얼굴. 만든 뒤에는 바뀌지 않는다.
;   Lang("pl").Tr("tray.exit")
; 모르는 코드는 영어로 본다. 설정값(auto 포함)을 코드로 풀어 주는 것은 I18n.Resolve 다.
class Lang {
    Code := "ko"
    _index := ""

    __New(code := "ko") {
        low := StrLower(Trim(String(code)))
        this.Code := I18n.IsCode(low) ? low : "en"
        this._index := I18n.Index()
    }

    Tr(key, args*) {
        return I18n.Translate(this._index, this.Code, key, args)
    }

    ; 오류를 이 언어의 글로. I18n.Err 가 만든 오류(MsgKey 가 있음)는 옮기고, 아니면 Message 그대로.
    ; ★ 오류를 화면에 보이는 곳은 err.Message 대신 이것을 쓴다.
    ErrText(err) {
        if (IsObject(err) && HasProp(err, "MsgKey") && err.MsgKey != "") {
            args := (HasProp(err, "MsgArgs") && IsObject(err.MsgArgs)) ? err.MsgArgs : []
            return this.Tr(err.MsgKey, args*)
        }
        return (IsObject(err) && HasProp(err, "Message")) ? err.Message : String(err)
    }
}
