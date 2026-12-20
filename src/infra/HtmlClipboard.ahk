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
                throw I18n.Err("dom.clipOpen")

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
        throw I18n.Err("dom.clipChanged")
    }

    static AssertUnchanged(session) {
        sequence := DllCall("GetClipboardSequenceNumber", "UInt")
        if (!sequence || sequence != session.Seq)
            throw I18n.Err("dom.clipChangedDuringDraft")
    }

    ; 클립보드가 이미 Open 상태인 것으로 가정
    static SetEncodedFormat(formatId, text, encoding) {
        count := StrPut(text, encoding)
        size := count * (encoding = "UTF-16" ? 2 : 1)

        h := DllCall("GlobalAlloc", "UInt", 0x42, "UPtr", size, "Ptr")
        if !h
            throw Error("GlobalAlloc failed (memory allocation)")

        p := 0
        try {
            p := DllCall("GlobalLock", "Ptr", h, "Ptr")
            if !p
                throw Error("GlobalLock failed (memory lock)")

            StrPut(text, p, count, encoding)
            DllCall("GlobalUnlock", "Ptr", h)
            p := 0

            if !DllCall("SetClipboardData", "UInt", formatId, "Ptr", h, "Ptr")
                throw Error("SetClipboardData failed (could not set clipboard data)")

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
                throw Error("RegisterClipboardFormat failed")
        }

        oldCritical := A_IsCritical
        Critical "On"
        opened := false
        changed := false

        try {
            this.Open()
            opened := true
            this.AssertUnchanged(session)

            if !DllCall("EmptyClipboard", "Int")
                throw Error("EmptyClipboard failed")

            changed := true
            session.Changed := true

            this.SetEncodedFormat(13, plainText, "UTF-16") ; CF_UNICODETEXT

            if htmlFormat
                this.SetEncodedFormat(htmlFormat, htmlText, "UTF-8")
        } finally {
            if opened {
                if changed
                    session.Seq := DllCall("GetClipboardSequenceNumber", "UInt")
                DllCall("CloseClipboard")
                if changed {
                    ; Windows may add text formats on close. Only adopt that sequence
                    ; while this script still owns the clipboard.
                    closedSeq := DllCall("GetClipboardSequenceNumber", "UInt")
                    if (closedSeq && DllCall("GetClipboardOwner", "Ptr") = A_ScriptHwnd)
                        session.Seq := closedSeq
                }
            }
            Critical oldCritical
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

            if (!expectedSeq || DllCall("GetClipboardSequenceNumber", "UInt") != expectedSeq)
                return false ; 다른 프로세스가 이미 클립보드를 새로 덮어썼으므로 복원 생략

            A_Clipboard := savedClip
            return true
        } finally {
            if opened
                DllCall("CloseClipboard")
            Critical oldCritical
        }
    }

    ; 클립보드의 글자(CF_UNICODETEXT). 없으면 "".
    static GetClipboardText() {
        text := ""
        try text := A_Clipboard
        return text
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

        ; ★ 서식이 없으면 "" 이다. 예전에는 여기서 글자만 <p> 로 감싸 돌려줬는데, & < > 를
        ;   바꾸지 않아 메모장에서 복사한 `<b>` 같은 글이 태그가 되었고, 설정 창은 서식 없는
        ;   내용인지 알 수 없었다. 글자만 있을 때는 GetClipboardText 로 읽어 HtmlTidy.FromText 가 바꾼다.
        if (rawHtml = "")
            return ""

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

    ; (StripHtml 은 1.4.2 에 domain/HtmlTidy.ToText 로 옮겼다. 여기 있던 것은 단계마다
    ;  앞 단계 결과가 아니라 원문을 다시 처리해서 줄바꿈이 사라지고 <style> 글이 남았다.)
}
