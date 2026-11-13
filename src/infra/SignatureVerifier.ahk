#Requires AutoHotkey v2.0

; ==============================================================================
; infra/SignatureVerifier.ahk - 내려받은 설치 파일의 출처를 OS 에 물어본다
;
; 계층: L0 인프라. 다른 어떤 파일도 #Include 하지 않는다 (ARCHITECTURE.md §2.1).
;
; 왜 ShellRunner 가 아닌가:
;   ShellRunner 는 **사용자가 고른 것을 여는** 경계다 - 주소, 설정 폴더 안의 파일,
;   확인을 거친 명령. 여기는 그것과 성격이 다르다. 경로를 사용자가 주지 않고,
;   명령이 고정돼 있고, 결과가 "열렸다" 가 아니라 **참/거짓**이다.
;   둘을 한 클래스에 넣으면 ShellRunner 의 "설정 폴더 밖은 열지 않는다" 규칙이
;   이쪽 경로 때문에 느슨해진다. 그래서 경계를 따로 둔다.
;
; ★ 해시는 파일이 그 파일인지만 말한다. **출처 인증은 여기가 한다** (SPEC §7.0-2).
;   매니페스트와 설치 파일을 같은 곳에서 받았으므로, 둘 다 바꾼 공격자는 해시도
;   맞춰 놓는다. 서명은 그렇게 할 수 없다.
;
; 판정 규칙은 "이 지문을 믿어라" 가 아니라 **"지금 돌고 있는 exe 와 같은 서명자인가"**
; 다. 인증서 지문을 소스에 적지 않아도 되고(DEC-09), 사용자가 이미 설치해 쓰고 있는
; 것에 기준을 둔다. 인증서를 교체하면 자동 업데이트가 멈추고 한 번은 손으로 설치해야
; 하는데, 그게 맞다 - 교체 시점이야말로 공격자가 새 서명자를 조용히 통과시키고 싶은
; 때다.
; ==============================================================================

class SignatureVerifier {
    ; 검증 도우미가 돌 수 있는 최대 시간. 넘으면 실패로 본다.
    static TimeoutMs := 60000

    ; 통과하면 조용히 돌아온다. 아니면 던진다.
    ;
    ; ★ 컴파일되지 않은 소스 실행에서는 **검증할 수 없으므로 거부한다.** 서명되지
    ;   않은 개발 실행에 "현재 exe 의 서명자" 가 없기 때문이다. 조용히 통과시키면
    ;   검증이 있는 척하는 코드가 된다.
    static Verify(installerPath, currentExePath := "") {
        if !A_IsCompiled
            throw Error("자동 설치는 서명된 정식 빌드에서만 됩니다."
                . "`n`n소스로 실행 중일 때는 확인만 할 수 있습니다.")

        exePath := Trim(String(currentExePath))
        if (exePath = "")
            exePath := A_ScriptFullPath
        if (FileExist(installerPath) = "" || FileExist(exePath) = "")
            throw Error("검증할 파일을 찾지 못했습니다.")

        helper := A_Temp . "\OutlookTemplate-verify-" . DllCall("GetCurrentProcessId")
            . "-" . A_TickCount . "-" . Random(100000, 999999) . ".ps1"
        owns := false
        try {
            ; ★ 경로는 **컴파일하는 주 스크립트**(src\OutlookTemplate.ahk) 기준이다.
            ;   이 파일(src\infra\)이 아니라 src\ 에서 센다. 두 칸 올라가면 저장소 밖을
            ;   가리켜 컴파일이 조용히 엉뚱한 파일을 넣는다.
            ;   FileInstall 은 리터럴만 받으므로 변수로 조립할 수 없다.
            FileInstall("..\scripts\Verify-UpdateInstaller.ps1", helper, false)
            owns := true

            psPath := A_WinDir . "\System32\WindowsPowerShell\v1.0\powershell.exe"
            if (FileExist(psPath) = "")
                throw Error("Windows PowerShell 을 찾지 못해 서명을 확인할 수 없습니다.")

            cmd := SignatureVerifier._Quote(psPath)
                . " -NoProfile -NonInteractive -ExecutionPolicy Bypass -File "
                . SignatureVerifier._Quote(helper)
                . " -InstallerPath " . SignatureVerifier._Quote(installerPath)
                . " -CurrentExecutable " . SignatureVerifier._Quote(exePath)

            if (RunWait(cmd, , "Hide") != 0)
                throw Error("설치 파일의 서명이나 게시자를 확인하지 못했습니다."
                    . "`n`n프로그램을 바꾸지 않았습니다. 인증서가 바뀐 경우라면"
                    . " 직접 받은 설치 파일로 한 번 설치해 주세요.")
        } finally {
            if (owns && FileExist(helper) != "")
                try FileDelete(helper)
        }
        return true
    }

    static _Quote(value) {
        return '"' . StrReplace(String(value), '"', '\"') . '"'
    }
}
