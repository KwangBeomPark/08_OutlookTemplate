#Requires AutoHotkey v2.0

; ==============================================================================
; infra/ShellRunner.ahk - 바깥 프로그램을 띄우는 유일한 경계 (L0 인프라)
;
; 계층: L0. #Include 를 쓰지 않는다 (조립 루트가 포함한다).
;
; openurl / runcommand 액션이 실제로 OS 를 건드리는 지점은 여기뿐이다.
; 도메인(L1)은 Run 을 모르고, 이 클래스만 안다.
;
; ★ 두 가지를 기본 거부로 둔다.
;   1. OpenUrl 은 http / https 만 받는다. file:, ms-msdt:, javascript: 같은 것은
;      브라우저가 아니라 로컬 프로그램을 띄울 수 있어 전부 막는다.
;   2. RunCommand 는 확인 절차(confirmFn)를 주입받지 않으면 아예 실행하지 않는다.
;      설정 파일만 고쳐서 임의 명령을 조용히 돌리는 길이 없어야 한다 (SPEC NG-05).
;
; 실행 자체는 runFn 으로 바꿔 끼울 수 있다. 테스트는 Run 을 부르지 않고 기록만 한다.
; ==============================================================================

class ShellRunner {
    _confirmFn := ""
    _runFn := ""

    ; confirmFn: (cmd) -> true/false. 없으면 RunCommand 는 항상 거부한다.
    ; runFn:     (target) -> void.    없으면 AHK 의 Run 을 쓴다.
    __New(confirmFn := "", runFn := "") {
        this._confirmFn := confirmFn
        this._runFn := runFn
    }

    ; http / https 주소만 띄운다.
    OpenUrl(url) {
        target := Trim(String(url))
        if (target = "")
            throw Error("열 주소가 비어 있습니다.")
        if !RegExMatch(target, "i)^https?://[^\s]+$")
            throw Error("http 또는 https 주소만 열 수 있습니다: " . target)
        this._Run(target)
    }

    ; 확인을 받은 명령만 실행한다. 확인 절차가 없으면 거부한다.
    RunCommand(cmd) {
        target := Trim(String(cmd))
        if (target = "")
            throw Error("실행할 명령이 비어 있습니다.")

        if !this.HasConfirm
            throw Error("명령 실행은 확인 절차가 있을 때만 됩니다."
                . " 이 설정으로는 실행하지 않았습니다: " . target)

        if !this._Confirm(target)
            throw Error("사용자가 명령 실행을 취소했습니다.")

        this._Run(target)
    }

    ; --------------------------------------------------------------------------
    ; 로컬 파일·폴더 열기 (설정 화면이 본문 HTML 과 설정 폴더를 열 때 쓴다)
    ;
    ; ★ allowedRoot 안에 있고 실제로 존재할 때만 연다.
    ;   bodies_current.tsv 에 적힌 아무 경로나 열 수 있으면 OpenUrl 을 막은 뜻이 없어진다.
    ;   `..` 같은 상대 표기를 먼저 없앤 뒤에 비교하므로 경로 이탈이 통하지 않는다.
    ; --------------------------------------------------------------------------
    OpenPath(path, allowedRoot) {
        full := this._SafeFull(path, allowedRoot)
        this._Run(full)
        return full
    }

    ; --------------------------------------------------------------------------
    ; 표 파일을 엑셀로 연다.
    ;
    ; ★ .tsv 에는 Windows 연결 프로그램이 없다. 그냥 Run 하면 엑셀이 아니라
    ;   "이 파일을 어떻게 열까요?" 창이 뜬다. 그래서 엑셀을 직접 띄운다.
    ;   엑셀 경로는 레지스트리 App Paths 에서 읽는다 — 설정 파일이 아니라 설치
    ;   정보이므로, 설정을 고쳐서 아무 프로그램이나 띄우는 길이 생기지 않는다.
    ;   엑셀이 없으면 평소대로 연결 프로그램에 맡긴다 (.csv 는 그래도 열린다).
    ; --------------------------------------------------------------------------
    OpenSpreadsheet(path, allowedRoot) {
        full := this._SafeFull(path, allowedRoot)
        this._Run(ShellRunner.BuildSpreadsheetCommand(ShellRunner.FindExcel(), full))
        return full
    }

    ; 설치된 엑셀의 실행 파일 경로. 없으면 "".
    static FindExcel() {
        for hive in ["HKLM", "HKCU"] {
            try {
                p := RegRead(hive . "\SOFTWARE\Microsoft\Windows\CurrentVersion\App Paths\EXCEL.EXE")
                p := Trim(String(p), " `t`"")
                if (p != "" && FileExist(p))
                    return p
            }
        }
        return ""
    }

    ; Run 에 줄 문자열. 엑셀을 못 찾았으면 파일만 돌려준다.
    ; ★ 순수 함수라 테스트가 두 갈래를 모두 통과시켜 볼 수 있다 (SHL-05).
    static BuildSpreadsheetCommand(excelPath, fullPath) {
        exe := Trim(String(excelPath), " `t`"")
        file := Trim(String(fullPath))
        if (file = "")
            throw Error("열 파일 경로가 비어 있습니다.")
        if (exe = "")
            return file
        return "`"" . exe . "`" `"" . file . "`""
    }

    ; 메모장으로 연다. HTML 을 브라우저가 아니라 편집기로 띄우기 위한 것이고,
    ; 내용이 실행되지 않는다는 점에서도 안전한 선택이다.
    EditPath(path, allowedRoot) {
        full := this._SafeFull(path, allowedRoot)
        this._Run("notepad.exe `"" . full . "`"")
        return full
    }

    HasConfirm => IsObject(this._confirmFn)

    _SafeFull(path, allowedRoot) {
        target := Trim(String(path))
        root := Trim(String(allowedRoot))
        if (target = "")
            throw Error("열 경로가 비어 있습니다.")
        if (root = "")
            throw Error("허용된 상위 폴더가 지정되지 않았습니다.")

        full := this._Canon(target)
        rootFull := this._Canon(root)
        if (full = "" || rootFull = "")
            throw Error("경로를 확인할 수 없습니다: " . target)

        ; 같은 폴더이거나, 그 아래여야 한다. 접두사만 보면 C:\Data 와 C:\DataX 가
        ; 통과하므로 구분자까지 붙여서 본다.
        inside := (StrCompare(full, rootFull, false) = 0)
            || (StrCompare(SubStr(full, 1, StrLen(rootFull) + 1), rootFull . "\", false) = 0)
        if !inside
            throw Error("설정 폴더 밖은 열지 않습니다: " . target)

        if (FileExist(full) = "")
            throw Error("그 경로에 파일이나 폴더가 없습니다: " . full)
        return full
    }

    ; 파일에 접근하지 않고 경로 문자열만 정규화한다 (`..`, `.`, 상대경로 해소).
    _Canon(p) {
        need := DllCall("GetFullPathNameW", "Str", p, "UInt", 0, "Ptr", 0, "Ptr", 0, "UInt")
        if (need = 0)
            return ""
        buf := Buffer(need * 2, 0)
        len := DllCall("GetFullPathNameW", "Str", p, "UInt", need, "Ptr", buf, "Ptr", 0, "UInt")
        if (len = 0)
            return ""
        return RTrim(StrGet(buf, "UTF-16"), "\/")
    }

    _Confirm(target) {
        return this._confirmFn.Call(target) ? true : false
    }

    _Run(target) {
        if IsObject(this._runFn)
            this._runFn.Call(target)
        else
            Run(target)
    }
}
