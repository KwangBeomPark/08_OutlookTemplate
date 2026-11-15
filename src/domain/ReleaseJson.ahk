#Requires AutoHotkey v2.0

; ==============================================================================
; domain/ReleaseJson.ahk - 릴리즈 메타데이터용 엄격한 JSON 읽기
;
; 계층: L1 순수 도메인. #Include 금지, 파일 I/O 금지, GUI 금지, OS 제어 금지.
;
; 출처: 02_SwiftDeck/src/lib/ReleaseJson.ahk 를 그대로 가져왔다. 스위트의 다른 앱이
;       같은 build-manifest.json 을 이미 이 코드로 읽고 있으므로, 새로 쓰면 두 앱이
;       같은 파일을 다르게 해석할 자리가 생긴다 (SPEC §7.0).
;
; ★ 이것은 **신뢰할 수 없는 입력**을 읽는다. 네트워크에서 온 바이트다. 그래서:
;   - 1 MiB 를 넘으면 거부한다 (메모리 폭탄)
;   - 중첩 32단계를 넘으면 거부한다 (스택 폭탄)
;   - 중복 키 · 제어문자 · 짝 없는 서로게이트 · NUL 이스케이프를 전부 거부한다
;   - 스크립트를 평가하지 않는다. 문자열과 숫자와 Map/Array 만 돌려준다
;
; 설정 자료(.tsv)에는 쓰지 않는다. 사용자가 엑셀로 여는 형식을 JSON 으로 바꾸지
; 않는다는 원칙(ARCHITECTURE.md §4 의 7번)은 그대로다 - 이건 릴리즈 메타데이터 전용이다.
; ==============================================================================

class ReleaseJson {
    static Parse(text) {
        if (Type(text) != "String" || StrLen(text) > 1048576)
            throw Error("Release JSON must be a string smaller than 1 MiB.")
        reader := this(text)
        value := reader.ReadValue(0)
        reader.SkipWhitespace()
        if (reader.Pos <= reader.Length)
            throw Error("Trailing data in release JSON.")
        return value
    }

    __New(text) {
        this.Text := text
        this.Length := StrLen(text)
        this.Pos := 1
    }

    SkipWhitespace() {
        while (this.Pos <= this.Length && InStr(" `t`r`n", SubStr(this.Text, this.Pos, 1)))
            this.Pos++
    }

    ReadValue(depth) {
        if (depth > 32)
            throw Error("Release JSON nesting is too deep.")
        this.SkipWhitespace()
        char := SubStr(this.Text, this.Pos, 1)
        if (char == "{")
            return this.ReadObject(depth + 1)
        if (char == "[")
            return this.ReadArray(depth + 1)
        if (char == '"')
            return this.ReadString()
        for literal, value in Map("true", 1, "false", 0, "null", {JsonNull: true}) {
            if (SubStr(this.Text, this.Pos, StrLen(literal)) == literal) {
                this.Pos += StrLen(literal)
                return value
            }
        }
        if !RegExMatch(SubStr(this.Text, this.Pos), '^-?(?:0|[1-9][0-9]*)(?:\.[0-9]+)?(?:[eE][+-]?[0-9]+)?', &match)
            throw Error("Invalid value in release JSON.")
        this.Pos += StrLen(match[0])
        return RegExMatch(match[0], '[.eE]') ? Float(match[0]) : Integer(match[0])
    }

    ReadObject(depth) {
        value := Map()
        value.CaseSense := "On"
        this.Pos++
        this.SkipWhitespace()
        if (SubStr(this.Text, this.Pos, 1) == "}") {
            this.Pos++
            return value
        }
        loop {
            this.SkipWhitespace()
            key := this.ReadString()
            if value.Has(key)
                throw Error("Duplicate key in release JSON.")
            this.SkipWhitespace()
            this.Consume(":")
            value[key] := this.ReadValue(depth)
            this.SkipWhitespace()
            if (SubStr(this.Text, this.Pos, 1) == "}") {
                this.Pos++
                return value
            }
            this.Consume(",")
        }
    }

    ReadArray(depth) {
        value := []
        this.Pos++
        this.SkipWhitespace()
        if (SubStr(this.Text, this.Pos, 1) == "]") {
            this.Pos++
            return value
        }
        loop {
            value.Push(this.ReadValue(depth))
            this.SkipWhitespace()
            if (SubStr(this.Text, this.Pos, 1) == "]") {
                this.Pos++
                return value
            }
            this.Consume(",")
        }
    }

    ReadString() {
        this.Consume('"')
        value := ""
        while (this.Pos <= this.Length) {
            char := SubStr(this.Text, this.Pos++, 1)
            if (char == '"')
                return value
            if (Ord(char) < 32)
                throw Error("Unescaped control character in release JSON.")
            if (char != "\") {
                value .= char
                continue
            }
            escaped := SubStr(this.Text, this.Pos++, 1)
            switch escaped, true {
                case '"', "\", "/": value .= escaped
                case "b": value .= Chr(8)
                case "f": value .= Chr(12)
                case "n": value .= "`n"
                case "r": value .= "`r"
                case "t": value .= "`t"
                case "u":
                    code := this.ReadUnicode()
                    if (code >= 0xD800 && code <= 0xDBFF) {
                        this.Consume("\u")
                        low := this.ReadUnicode()
                        if (low < 0xDC00 || low > 0xDFFF)
                            throw Error("Invalid Unicode surrogate pair in release JSON.")
                        value .= Chr(0x10000 + ((code - 0xD800) << 10) + low - 0xDC00)
                    } else if (code >= 0xDC00 && code <= 0xDFFF) {
                        throw Error("Unpaired Unicode surrogate in release JSON.")
                    } else {
                        if (code == 0)
                            throw Error("NUL escapes are unsupported in release JSON.")
                        value .= Chr(code)
                    }
                default: throw Error("Invalid escape in release JSON.")
            }
        }
        throw Error("Unterminated string in release JSON.")
    }

    ReadUnicode() {
        digits := SubStr(this.Text, this.Pos, 4)
        if !RegExMatch(digits, '^[0-9a-fA-F]{4}$')
            throw Error("Invalid Unicode escape in release JSON.")
        this.Pos += 4
        return Integer("0x" . digits)
    }

    Consume(expected) {
        if (SubStr(this.Text, this.Pos, StrLen(expected)) !== expected)
            throw Error("Invalid delimiter in release JSON.")
        this.Pos += StrLen(expected)
    }
}
