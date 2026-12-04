#Requires AutoHotkey v2.0

; ==============================================================================
; TestHarness.ahk - Outlook Template 공용 테스트 러너
;
; 기존에는 테스트 파일마다 자기 Assert()를 정의하고 각자 .log 파일에 진행 상황을
; 덧붙였다. 사례별 PASS/FAIL이 없고, 한 사례만 골라 돌릴 수도 없었다.
; 이 하네스가 그 역할을 한 곳으로 모은다.
;
; 사용법:
;   #Include TestHarness.ahk
;   T.Init("csvstore")
;   T.Case("빈 파일은 거부한다", "F-001", (*) => (...))
;   ExitApp T.Summary()
;
; 선택 실행:
;   AutoHotkey64.exe tests\test_csvstore.ahk --case 인코딩
;   AutoHotkey64.exe tests\test_csvstore.ahk --feature F-001
;
; 종료 코드: 0 전원 통과 / 1 실패 있음 / 2 하네스 자체 오류 / 3 잡히지 않은 런타임 오류
; ARCHITECTURE.md §2.7
;
; ★ /ErrorStdOut 은 **로드 시점** 오류만 stdout 으로 보낸다.
;   사례 밖(파일 최상위)에서 난 런타임 오류는 그대로 모달 창이 떠서
;   빌드가 멈추고 사용자 화면을 막는다. 실제로 한 번 겪었다.
;   아래 핸들러가 그걸 stdout 으로 돌리고 종료 코드 3 으로 끝낸다.
; ==============================================================================

; ★ 경고를 창이 아니라 stdout 으로 보낸다.
;
;   AHK v2 의 기본값은 경고를 **모달 창**으로 띄우는 것이다. 테스트가 어떤 클래스를
;   #Include 하지 않은 채 참조하면 ("이 지역 변수에 값이 들어간 적이 없습니다")
;   그 창이 뜨고, 빌드는 사람이 누를 때까지 멈추며, 사용자 화면을 막는다.
;   실제로 세 번 겪었다 (ActionRegistry, WindowDriver).
;
;   이 한 줄이 그것을 테스트 출력의 한 줄로 바꾼다. 그리고 scripts/build.ps1 이
;   출력에서 "Warning:" 을 찾아 빌드를 실패시키므로, 조용히 넘어가지도 않는다.
;   경고 모드는 포함한 파일에도 적용되므로 여기 한 번만 적으면 된다.
#Warn All, StdOut

; LocalSameAsGlobal 만 끈다. 이 하네스의 클래스 이름(T)과 fixture 의 Fx 가
; 전역 이름공간을 차지하므로, 지역변수 t · fx 가 전부 여기 걸린다. 실제 코드에서는
; 그 함수들이 클래스 T 를 쓰지 않으므로 사고로 이어지지 않는 경고다.
; 이것까지 켜두면 진짜 신호(VarUnset = #Include 빠짐)가 묻힌다.
#Warn LocalSameAsGlobal, Off

OnError(THarnessFatal)

THarnessFatal(err, mode) {
    text := "`n=== 테스트가 중단됐습니다 (사례 밖에서 난 오류) ==="
        . "`n  " . Type(err) . ": " . err.Message
    if (HasProp(err, "What") && err.What != "")
        text .= "`n  위치: " . err.What
    if (HasProp(err, "Line") && err.Line != "")
        text .= "`n  줄: " . err.Line
    if (HasProp(err, "Extra") && err.Extra != "")
        text .= "`n  추가: " . err.Extra
    if (T.CurrentCase != "")
        text .= "`n  마지막 사례: " . T.CurrentCase
    FileAppend(text . "`n", "*", "UTF-8")      ; 빌드는 표준 출력을 UTF-8 로 읽는다 (기본 ANSI 면 한글이 깨진다)
    try T.Cleanup()
    ExitApp 3
}

class T {
    static Suite := ""
    static Total := 0
    static Passed := 0
    static Failed := 0
    static Skipped := 0
    static Failures := []
    static FilterCase := ""
    static FilterFeature := ""
    static TempDirs := []
    static CurrentCase := ""

    ; --------------------------------------------------------------------------
    ; 초기화 및 인자 처리
    ; --------------------------------------------------------------------------
    static Init(suiteName) {
        this.Suite := suiteName
        this.Total := 0
        this.Passed := 0
        this.Failed := 0
        this.Skipped := 0
        this.Failures := []
        this.TempDirs := []

        i := 1
        while (i <= A_Args.Length) {
            arg := A_Args[i]
            if (arg = "--case" && i < A_Args.Length) {
                this.FilterCase := A_Args[i + 1]
                i += 2
                continue
            }
            if (arg = "--feature" && i < A_Args.Length) {
                this.FilterFeature := A_Args[i + 1]
                i += 2
                continue
            }
            i++
        }

        this.Out("=== " . suiteName . " ===`n")
        if (this.FilterCase != "")
            this.Out("  (사례 필터: " . this.FilterCase . ")`n")
        if (this.FilterFeature != "")
            this.Out("  (기능 필터: " . this.FilterFeature . ")`n")
    }

    static Out(text) {
        try FileAppend(text, "*", "UTF-8")
    }

    ; --------------------------------------------------------------------------
    ; 사례 실행
    ; --------------------------------------------------------------------------
    static Case(name, featureId, callback) {
        if (this.FilterCase != "" && !InStr(name, this.FilterCase)) {
            this.Skipped++
            return
        }
        if (this.FilterFeature != "" && featureId != this.FilterFeature) {
            this.Skipped++
            return
        }

        this.Total++
        this.CurrentCase := name
        try {
            callback.Call()
            this.Passed++
            this.Out("  [PASS] " . name . (featureId != "" ? "  (" . featureId . ")" : "") . "`n")
        } catch as err {
            this.Failed++
            detail := name . ": " . err.Message
            this.Failures.Push(detail)
            this.Out("  [FAIL] " . name . (featureId != "" ? "  (" . featureId . ")" : "") . "`n")
            this.Out("         " . err.Message . "`n")
            if (err.HasProp("Line") && err.Line)
                this.Out("         (" . err.File . ":" . err.Line . ")`n")
        }
        this.CurrentCase := ""
    }

    ; --------------------------------------------------------------------------
    ; 단정 (Assertions)
    ; --------------------------------------------------------------------------
    static Assert(condition, message := "") {
        if !condition
            throw Error(message != "" ? message : "조건이 거짓입니다")
    }

    static True(value, message := "") {
        if !value
            throw Error((message != "" ? message . " / " : "") . "참을 기대했으나 거짓입니다")
    }

    static False(value, message := "") {
        if value
            throw Error((message != "" ? message . " / " : "") . "거짓을 기대했으나 참입니다")
    }

    ; 대소문자까지 구분하는 엄격 비교
    static Equal(actual, expected, message := "") {
        if (Type(actual) != Type(expected) || !(actual == expected)) {
            throw Error((message != "" ? message . " / " : "")
                . "기대값 <" . this.Show(expected) . "> 실제값 <" . this.Show(actual) . ">")
        }
    }

    static NotEqual(actual, unexpected, message := "") {
        if (actual == unexpected)
            throw Error((message != "" ? message . " / " : "") . "같지 않아야 하는데 같습니다: <" . this.Show(actual) . ">")
    }

    static ArrayEqual(actual, expected, message := "") {
        if !(actual is Array)
            throw Error((message != "" ? message . " / " : "") . "배열이 아닙니다: " . Type(actual))
        if (actual.Length != expected.Length) {
            throw Error((message != "" ? message . " / " : "")
                . "길이가 다릅니다. 기대 " . expected.Length . " 실제 " . actual.Length
                . " [" . this.Join(actual) . "]")
        }
        for idx, want in expected {
            if !(actual[idx] == want) {
                throw Error((message != "" ? message . " / " : "")
                    . idx . "번째가 다릅니다. 기대 <" . this.Show(want) . "> 실제 <" . this.Show(actual[idx]) . ">")
            }
        }
    }

    static Contains(haystack, needle, message := "") {
        if !InStr(haystack, needle, true)
            throw Error((message != "" ? message . " / " : "")
                . "<" . this.Show(needle) . "> 를 포함해야 하는데 없습니다: <" . this.Show(haystack) . ">")
    }

    ; 예외가 나야 하는 경우. 메시지 일부도 확인할 수 있다.
    ; ★ "예외가 났다" 와 "테스트가 깨졌다" 를 구분한다.
    ;
    ;   ★ AHK v2 의 **for 루프 변수는 화살표 함수로 넘어가지 않는다.** 평범한 지역
    ;   변수는 잘 잡히는데 루프 변수만 값 없이 들어간다. 그래서 이렇게 쓰면
    ;
    ;       for bad in [...]
    ;           T.Throws(() => Thing.Check(bad), "")        ; ← 함정
    ;
    ;   검증이 막아서가 아니라 **bad 를 읽지 못해서** 예외가 난다. 기대 문구를 비워
    ;   두면 그것도 통과로 세어져서, 아무것도 검증하지 않는 테스트가 초록으로 보인다.
    ;   7단계에서 이렇게 통과하던 테스트가 여섯 개 있었고, 그중 둘은 ShellRunner 의
    ;   경로 이탈·스킴 거부라는 ★ 보안 검사였다.
    ;
    ;   고치는 법: 루프 변수를 지역 변수에 복사해서 쓴다.
    ;
    ;       for bad in [...] {
    ;           one := bad
    ;           T.Throws(() => Thing.Check(one), "막혔다는 문구")
    ;       }
    ;
    ;   기대 문구도 되도록 적는다. 비워 두면 **어떤** 예외든 통과한다.
    ;
    ;   MemberError(없는 속성·메서드)는 걸러내지 않는다 - 오타가 조용히 넘어가지
    ;   않는 것을 확인하는 테스트와(F-021), 서비스가 빠졌을 때 PropertyError 를
    ;   던지는 ActionRegistry 가 실제로 그것을 기대한다(F-070).
    ;   AHK v2 에서 MemberError 는 UnsetError 를 **상속하므로** 따로 빼야 한다.
    static Throws(callback, expectedSubstring := "", message := "") {
        thrown := false
        actualMsg := ""
        broken := false
        try {
            callback.Call()
        } catch as err {
            thrown := true
            actualMsg := err.Message
            if ((err is UnsetError) && !(err is MemberError))
                broken := true
        }
        if !thrown
            throw Error((message != "" ? message . " / " : "") . "예외가 발생해야 하는데 통과했습니다")
        if broken {
            throw Error((message != "" ? message . " / " : "")
                . "테스트 자신이 깨졌습니다 (값이 들어간 적 없는 변수를 읽었습니다): " . actualMsg
                . "`n    AHK v2 의 for 루프 변수는 화살표 함수로 넘어가지 않습니다."
                . "`n    루프 변수를 지역 변수에 복사해서 쓰세요: one := bad")
        }
        if (expectedSubstring != "" && !InStr(actualMsg, expectedSubstring)) {
            throw Error((message != "" ? message . " / " : "")
                . "예외 메시지에 <" . expectedSubstring . "> 가 있어야 합니다. 실제: <" . actualMsg . ">")
        }
    }

    static NoThrow(callback, message := "") {
        try {
            callback.Call()
        } catch as err {
            throw Error((message != "" ? message . " / " : "") . "예외가 없어야 하는데 발생했습니다: " . err.Message)
        }
    }

    ; --------------------------------------------------------------------------
    ; 임시 폴더 (파일 테스트 격리)
    ; --------------------------------------------------------------------------
    static TempDir() {
        base := A_Temp . "\App08_test_" . this.Suite . "_" . A_TickCount . "_" . Random(100000, 999999)
        DirCreate(base)
        this.TempDirs.Push(base)
        return base
    }

    static TempFile(contentBytes := "", extension := ".tsv") {
        dir := this.TempDir()
        path := dir . "\case" . extension
        if (contentBytes != "")
            this.WriteRawBytes(path, contentBytes)
        return path
    }

    ; 인코딩 테스트용. 바이트 배열을 그대로 기록한다.
    static WriteRawBytes(path, byteArray) {
        f := FileOpen(path, "w")
        if !f
            throw Error("임시 파일을 만들 수 없습니다: " . path)
        try {
            for b in byteArray
                f.WriteUChar(b)
        } finally {
            f.Close()
        }
    }

    static ReadRawBytes(path) {
        out := []
        f := FileOpen(path, "r")
        if !f
            throw Error("임시 파일을 읽을 수 없습니다: " . path)
        try {
            ; BOM 건너뛰기를 무시하고 0번 바이트부터 읽는다
            f.Pos := 0
            while (f.Pos < f.Length)
                out.Push(f.ReadUChar())
        } finally {
            f.Close()
        }
        return out
    }

    ; UTF-8 바이트 배열로 변환 (테스트 자료 작성용)
    static Utf8Bytes(text, withBom := false) {
        out := []
        if withBom {
            out.Push(0xEF, 0xBB, 0xBF)
        }
        size := StrPut(text, "UTF-8")
        buf := Buffer(size, 0)
        StrPut(text, buf, "UTF-8")
        ; 마지막 NUL 종단은 제외
        loop size - 1
            out.Push(NumGet(buf, A_Index - 1, "UChar"))
        return out
    }

    ; cp1250(폴란드어) / cp949(한국어) 등 ANSI 코드페이지 바이트 배열
    static AnsiBytes(text, codePage) {
        out := []
        enc := "CP" . codePage
        size := StrPut(text, enc)
        buf := Buffer(size, 0)
        StrPut(text, buf, enc)
        loop size - 1
            out.Push(NumGet(buf, A_Index - 1, "UChar"))
        return out
    }

    static Cleanup() {
        for dir in this.TempDirs {
            try DirDelete(dir, true)
        }
        this.TempDirs := []
    }

    ; --------------------------------------------------------------------------
    ; 결과 요약 및 종료 코드
    ; --------------------------------------------------------------------------
    static Summary() {
        this.Cleanup()

        this.Out("`n--- " . this.Suite . " 결과 ---`n")
        this.Out("  실행 " . this.Total . " / 통과 " . this.Passed . " / 실패 " . this.Failed
            . (this.Skipped ? " / 건너뜀 " . this.Skipped : "") . "`n")

        if (this.Failed > 0) {
            this.Out("`n실패 목록:`n")
            for f in this.Failures
                this.Out("  - " . f . "`n")
            this.Out("`n=== " . this.Suite . " 실패 ===`n")
            return 1
        }

        if (this.Total = 0) {
            this.Out("실행된 사례가 없습니다. 필터를 확인하세요.`n")
            return 2
        }

        this.Out("=== " . this.Suite . " 전원 통과 ===`n")
        return 0
    }

    ; --------------------------------------------------------------------------
    ; 내부 표시 헬퍼
    ; --------------------------------------------------------------------------
    static Show(value) {
        if (value is Array)
            return "[" . this.Join(value) . "]"
        if (value = "")
            return "(빈 값)"
        return StrReplace(StrReplace(StrReplace(value, "`r", "\r"), "`n", "\n"), "`t", "\t")
    }

    static Join(arr, delim := ", ") {
        out := ""
        for idx, v in arr
            out .= (idx = 1 ? "" : delim) . v
        return out
    }
}
