#Requires AutoHotkey v2.0

; ==============================================================================
; infra/ClipboardService.ahk - 클립보드 경계 (테스트에서 통째로 갈아끼울 수 있는 얇은 층)
;
; 계층: L0 인프라. #Include 를 쓰지 않는다 (조립 루트가 HtmlClipboard.ahk 를
;       이 파일보다 먼저 포함한다).
;
; 기존 HtmlClipboard 정적 클래스는 잘 동작하므로 다시 구현하지 않고 감싸기만 한다.
; 어댑터는 이 클래스의 인스턴스를 주입받아 쓰고, 테스트는 같은 메서드를 가진 가짜로
; 바꿔 Outlook 도 실제 클립보드도 없이 검증한다.
;
; ★ 진단 이력(History)에는 길이만 남긴다.
;   본문이나 수신자 주소를 담으면 진단 로그에 동료 이메일 주소가 남는다.
; ==============================================================================

class ClipboardService {
    ; 이력이 무한히 자라지 않도록 상한을 둔다 (오래된 것부터 버린다)
    static MaxHistory := 500

    _history := []

    __New() {
        this._history := []
    }

    ; 이력의 사본. 항목({ Op, Size })도 각각 복사하므로 받은 쪽이 고쳐도 내부는 변하지 않는다.
    History {
        get {
            copy := []
            for entry in this._history
                copy.Push(entry.Clone())
            return copy
        }
    }

    ClearHistory() {
        this._history := []
    }

    ; ==========================================================================
    ; 감싼 호출. HtmlClipboard 의 동작을 바꾸지 않는다.
    ; ==========================================================================

    ; 현재 클립보드를 스냅샷한다. 세션 객체는 HtmlClipboard 것 그대로다.
    BeginSession() {
        try {
            session := HtmlClipboard.BeginSession()
        } catch as err {
            this._Record("BeginSessionFailed", 0)
            throw err
        }
        this._Record("BeginSession", 0)
        return session
    }

    PublishText(session, text) {
        HtmlClipboard.Publish(session, text)
        this._Record("PublishText", StrLen(text))
    }

    PublishHtml(session, html, plainText := "") {
        HtmlClipboard.Publish(session, plainText, html)
        this._Record("PublishHtml", StrLen(html))
    }

    ; 사람이 [복사] 를 눌렀을 때. 세션이 아니므로 되돌리지 않는다. 클립보드를 열지 못하면 던진다.
    CopyText(text) {
        A_Clipboard := text
        this._Record("CopyText", StrLen(text))
    }

    AssertUnchanged(session) => HtmlClipboard.AssertUnchanged(session)

    ; 복원은 절대 던지지 않는다. 복원 실패가 전달 작업 자체를 깨면 안 된다.
    ; session.Changed 가 거짓이면 HtmlClipboard 가 아무것도 하지 않는다.
    ; 반환: 복원했으면 true, 건너뛰었거나(다른 프로세스가 덮어씀 포함) 실패했으면 false.
    ; 둘을 구별해야 하는 쪽을 위해 **실패일 때만** 그 오류를 session.RestoreError 에 남긴다.
    Restore(session) {
        try {
            ok := HtmlClipboard.Restore(session)
        } catch as err {
            if IsObject(session)
                session.RestoreError := err
            this._Record("RestoreFailed")
            return false
        }
        this._Record("Restore", 0)
        return ok ? true : false
    }

    GetHtmlFragment() {
        fragment := HtmlClipboard.GetClipboardHtmlFragment()
        this._Record("GetHtmlFragment", StrLen(fragment))
        return fragment
    }

    ; 클립보드의 글자만 (서식 없는 내용). 이력에는 길이만 남긴다.
    GetText() {
        text := HtmlClipboard.GetClipboardText()
        this._Record("GetText", StrLen(text))
        return text
    }

    ; ==========================================================================
    ; 이력 기록. 내용은 받지 않는다 - 연산 이름과 길이뿐이다.
    ; ==========================================================================
    _Record(op, size := "") {
        entry := (size = "") ? { Op: op } : { Op: op, Size: size }
        this._history.Push(entry)
        if (this._history.Length > ClipboardService.MaxHistory)
            this._history.RemoveAt(1)
    }
}
