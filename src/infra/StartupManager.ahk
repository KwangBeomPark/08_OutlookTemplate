#Requires AutoHotkey v2.0

; ==============================================================================
; StartupManager.ahk - Windows 시작프로그램 자동 실행 관리 헬퍼
; ==============================================================================

class StartupManager {
    static ShortcutName := "Outlook Template.lnk"

    static GetStartupPath() {
        return A_Startup "\" this.ShortcutName
    }

    static GetLegacyPaths() {
        return [
            A_Startup "\OutlookTemplate.lnk",
            A_Startup "\App08_OutlookTemplate.lnk",
            A_Startup "\OutlookDock.lnk",
            A_Startup "\TM_Approval.lnk"
        ]
    }

    static IsEnabled() {
        if FileExist(this.GetStartupPath())
            return true

        for p in this.GetLegacyPaths() {
            if FileExist(p)
                return true
        }
        return false
    }

    static GetTargetExecutable() {
        if A_IsCompiled {
            return {Path: A_ScriptFullPath, Args: ""}
        }

        ; 소스 실행 환경: dist 또는 release의 컴파일 바이너리 탐색
        candidates := [
            A_ScriptDir "\..\dist\OutlookTemplate.exe",
            A_ScriptDir "\..\release\OutlookTemplate.exe",
            A_ScriptDir "\OutlookTemplate.exe"
        ]
        loop files A_ScriptDir "\..\dist\OutlookTemplate*.exe" {
            candidates.InsertAt(1, A_LoopFileFullPath)
        }
        loop files A_ScriptDir "\..\release\OutlookTemplate*.exe" {
            candidates.InsertAt(1, A_LoopFileFullPath)
        }

        for c in candidates {
            if FileExist(c) {
                return {Path: c, Args: ""}
            }
        }

        ; 컴파일 바이너리가 없을 경우 AutoHotkey 인터프리터 + 엔트리포인트 스크립트 연결
        rootScript := FileExist(A_ScriptDir "\..\OutlookTemplate.ahk") ? (A_ScriptDir "\..\OutlookTemplate.ahk") : A_ScriptFullPath
        return {Path: A_AhkPath, Args: '"' . rootScript . '"'}
    }

    static ResolveIcon() {
        p1 := A_ScriptDir "\..\assets\OutlookTemplate.ico"
        if FileExist(p1)
            return p1
        p2 := A_ScriptDir "\assets\OutlookTemplate.ico"
        if FileExist(p2)
            return p2
        return ""
    }

    static SetEnabled(enable) {
        shortcutPath := this.GetStartupPath()

        if enable {
            target := this.GetTargetExecutable()
            SplitPath target.Path, , &workDir
            iconPath := this.ResolveIcon()

            try {
                if !DirExist(A_Startup)
                    DirCreate(A_Startup)

                ; 이전 레거시 바로가기 정리
                for p in this.GetLegacyPaths() {
                    if FileExist(p)
                        try FileDelete(p)
                }

                FileCreateShortcut(target.Path, shortcutPath, workDir, target.Args, "Outlook Template - run at Windows startup", iconPath)
                return FileExist(shortcutPath) != ""
            } catch {
                return false
            }
        } else {
            success := true
            allPaths := [shortcutPath]
            for p in this.GetLegacyPaths()
                allPaths.Push(p)

            for p in allPaths {
                if FileExist(p) {
                    try FileDelete(p)
                    catch {
                        success := false
                    }
                }
            }
            return success
        }
    }

    static Toggle() {
        newState := !this.IsEnabled()
        this.SetEnabled(newState)
        return newState
    }
}
