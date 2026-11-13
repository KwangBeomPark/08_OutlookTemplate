#Requires AutoHotkey v2.0

; ==============================================================================
; HtmlClipboard.ahk - Windows CF_HTML 클립보드 서식 주입 및 안전 세션 복원
; ==============================================================================

class HtmlClipboard {
    static Open(timeoutMs := 500) {
        started := A_TickCount
        loop {
            if DllCall("OpenClipboard", "Ptr", A_ScriptHwnd, "Int")
                return

            if (A_TickCount - started >= timeoutMs)
                throw Error("클립보드를 열 수 없습니다 (Timeout/사용 중).")

            Sleep 10
        }
    }

    static BeginSession() {
        loop 3 {
            before := DllCall("GetClipboardSequenceNumber", "UInt")
            saved := ClipboardAll()
            after := DllCall("GetClipboardSequenceNumber", "UInt")

            if (before && before = after)
                return {Saved: saved, Seq: after, Changed: false}
            
            Sleep 10
        }
        throw Error("클립보드 스냅샷을 캡처하는 동안 내용이 변경되었습니다.")
    }

    ; 클립보드가 이미 Open 상태인 것으로 가정
    static SetEncodedFormat(formatId, text, encoding) {
        count := StrPut(text, encoding)
        size := count * (encoding = "UTF-16" ? 2 : 1)

        h := DllCall("GlobalAlloc", "UInt", 0x42, "UPtr", size, "Ptr")
        if !h
            throw Error("GlobalAlloc 메모리 할당 실패")

        p := 0
        try {
            p := DllCall("GlobalLock", "Ptr", h, "Ptr")
            if !p
                throw Error("GlobalLock 메모리 잠금 실패")

            StrPut(text, p, count, encoding)
            DllCall("GlobalUnlock", "Ptr", h)
            p := 0

            if !DllCall("SetClipboardData", "UInt", formatId, "Ptr", h, "Ptr")
                throw Error("SetClipboardData 클립보드 데이터 설정 실패")

            h := 0 ; Windows가 메모리 소유권을 가져감
        } finally {
            if p
                DllCall("GlobalUnlock", "Ptr", h)
            if h
                DllCall("GlobalFree", "Ptr", h, "Ptr")
        }
    }

    ; 세션 기반 클립보드 주입 (원자적 실행 및 시퀀스 추적)
    static Publish(session, plainText, htmlFragment := "") {
        htmlFormat := 0
        htmlText := ""

        if (htmlFragment != "") {
            htmlText := this.BuildClipboardHtml(htmlFragment)
            htmlFormat := DllCall("RegisterClipboardFormatW", "Str", "HTML Format", "UInt")
            if !htmlFormat
                throw Error("RegisterClipboardFormat 실패")
        }

        oldCritical := A_IsCritical
        Critical "On"
        opened := false
        changed := false

        try {
            this.Open()
            opened := true

            if !DllCall("EmptyClipboard", "Int")
                throw Error("EmptyClipboard 실패")

            changed := true
            session.Changed := true

            this.SetEncodedFormat(13, plainText, "UTF-16") ; CF_UNICODETEXT

            if htmlFormat
                this.SetEncodedFormat(htmlFormat, htmlText, "UTF-8")
        } finally {
            if opened
                DllCall("CloseClipboard")
            Critical oldCritical
        }

        if (changed) {
            session.Seq := DllCall("GetClipboardSequenceNumber", "UInt")
        }
    }

    ; 클립보드 안전 복원
    static Restore(session) {
        if (!session.Changed)
            return true

        savedClip := session.Saved
        expectedSeq := session.Seq

        oldCritical := A_IsCritical
        Critical "On"
        opened := false

        try {
            this.Open()
            opened := true

            if (DllCall("GetClipboardSequenceNumber", "UInt") != expectedSeq)
                return false ; 다른 프로세스가 이미 클립보드를 새로 덮어썼으므로 복원 생략

            A_Clipboard := savedClip
            return true
        } finally {
            if opened
                DllCall("CloseClipboard")
            Critical oldCritical
        }
    }

    ; 클립보드 안전 복원 (레거시 및 명시적 인자 지원)
    static SafeRestore(savedClip, expectedSeq := 0) {
        return this.Restore({Saved: savedClip, Seq: expectedSeq, Changed: true})
    }

    ; 클립보드에 복사된 서식 있는 HTML(CF_HTML)에서 Fragment 본문을 추출
    static GetClipboardHtmlFragment() {
        htmlFormat := DllCall("RegisterClipboardFormatW", "Str", "HTML Format", "UInt")
        if !htmlFormat
            return ""

        if !DllCall("OpenClipboard", "Ptr", 0)
            return ""

        rawHtml := ""
        try {
            hData := DllCall("GetClipboardData", "UInt", htmlFormat, "Ptr")
            if hData {
                pData := DllCall("GlobalLock", "Ptr", hData, "Ptr")
                if pData {
                    rawHtml := StrGet(pData, "UTF-8")
                    DllCall("GlobalUnlock", "Ptr", hData)
                }
            }
        } finally {
            DllCall("CloseClipboard")
        }

        if (rawHtml = "") {
            plain := A_Clipboard
            if (plain != "") {
                return "<p>" . StrReplace(StrReplace(plain, "`r`n", "<br>`n"), "`n", "<br>`n") . "</p>"
            }
            return ""
        }

        startPos := InStr(rawHtml, "<!--StartFragment-->")
        endPos := InStr(rawHtml, "<!--EndFragment-->")

        if (startPos && endPos && endPos > startPos) {
            startPos += StrLen("<!--StartFragment-->")
            return SubStr(rawHtml, startPos, endPos - startPos)
        }

        bodyStart := InStr(rawHtml, "<body", false)
        if bodyStart {
            contentStart := InStr(rawHtml, ">", false, bodyStart) + 1
            bodyEnd := InStr(rawHtml, "</body>", false)
            if (bodyEnd && bodyEnd > contentStart)
                return SubStr(rawHtml, contentStart, bodyEnd - contentStart)
        }

        return rawHtml
    }

    static BuildClipboardHtml(htmlFragment) {
        prefixTemplate := "Version:1.0`r`nStartHTML:0000000000`r`nEndHTML:0000000000`r`nStartFragment:0000000000`r`nEndFragment:0000000000`r`n"
        beforeFragment := "<html><body><!--StartFragment-->"
        afterFragment := "<!--EndFragment--></body></html>"
        startHtml := this.Utf8ByteLength(prefixTemplate)
        startFragment := startHtml + this.Utf8ByteLength(beforeFragment)
        endFragment := startFragment + this.Utf8ByteLength(htmlFragment)
        endHtml := endFragment + this.Utf8ByteLength(afterFragment)

        prefix := "Version:1.0`r`n"
        prefix .= "StartHTML:" . Format("{:010}", startHtml) . "`r`n"
        prefix .= "EndHTML:" . Format("{:010}", endHtml) . "`r`n"
        prefix .= "StartFragment:" . Format("{:010}", startFragment) . "`r`n"
        prefix .= "EndFragment:" . Format("{:010}", endFragment) . "`r`n"
        return prefix . beforeFragment . htmlFragment . afterFragment
    }

    static Utf8ByteLength(text) {
        return StrPut(text, "UTF-8") - 1
    }

    static StripHtml(html) {
        text := RegExReplace(html, "i)<br\s*/?>", "`n")
        text := RegExReplace(html, "i)</p\s*>", "`n")
        text := RegExReplace(html, "i)</div\s*>", "`n")
        text := RegExReplace(html, "is)<style.*?</style>", "")
        text := RegExReplace(html, "is)<script.*?</script>", "")
        text := RegExReplace(html, "s)<[^>]+>", "")
        ; 이중 디코딩 방지를 위해 &amp; 는 가장 마지막에 치환
        text := StrReplace(text, "&nbsp;", " ")
        text := StrReplace(text, "&lt;", "<")
        text := StrReplace(text, "&gt;", ">")
        text := StrReplace(text, "&quot;", '"')
        text := StrReplace(text, "&#39;", "'")
        text := StrReplace(text, "&amp;", "&")
        text := RegExReplace(text, "[ `t]+\n", "`n")
        text := RegExReplace(text, "\n{3,}", "`n`n")
        return Trim(text, " `t`r`n")
    }
}
