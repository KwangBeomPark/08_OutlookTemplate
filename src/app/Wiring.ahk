#Requires AutoHotkey v2.0

; ==============================================================================
; app/Wiring.ahk - 레지스트리와 바깥 세계를 잇는 두 어댑터 (L2 응용)
;
; 계층: L2. #Include 를 쓰지 않는다 (조립 루트가 포함한다).
;
; 이 파일에 있는 것:
;   BodyLoader     - 본문 파일 이름 -> 실제 HTML. L1 이 못 하는 파일 읽기를 대신한다.
;   ComposerBridge - ActionRegistry 가 요구하는 Composer 계약(FillDraft/PasteSnippet)을
;                    ComposeService 위에 얹는다.
;
; 조립 루트(OutlookTemplate.ahk)에 두지 않고 따로 뺀 이유는 하나다.
; 조립 루트는 테스트가 #Include 할 수 없다 (포함하면 앱이 떠버린다).
; 그래서 조립 루트에는 전역 상태와 배선만 남기고, 판단이 들어가는 코드는 전부 여기 둔다.
; ==============================================================================

; ------------------------------------------------------------------------------
; BodyLoader - draft.BodyFileName 을 읽어 draft.HtmlBody 를 채운다.
;
; L1 도메인(Catalog)은 파일을 읽을 수 없으므로 초안에는 파일 이름만 담겨 온다.
; 내용을 넣는 책임은 L2 에 있다.
;
; 경로 규칙 (둘 다 지원한다. 이관 전후가 섞여 있어도 동작해야 한다):
;   옛 형식 bodies.csv  - File 열이 data 폴더 기준 상대 경로  (templates/emailBody01.html)
;   새 형식 bodies_current.tsv  - file_name 열이 bodies 폴더 기준 상대 경로 (approval.html)
; data 폴더를 벗어나는 경로는 거부한다 (SPEC.md §5.6).
; ------------------------------------------------------------------------------
class BodyLoader {
    ; prepared: ActionRegistry.Prepare 결과. Draft 가 없으면 아무것도 하지 않는다.
    ; storeImpl: 생략하면 CsvStore 정적 클래스. 테스트는 가짜를 준다.
    ;   ★ 매개변수 이름을 'csvStore' 로 두면 안 된다 (docs/ARCHITECTURE.md §5 의 2번).
    static Fill(prepared, dataDir, storeImpl := "") {
        if (!IsObject(prepared) || !HasProp(prepared, "Draft") || !IsObject(prepared.Draft))
            return false

        draft := prepared.Draft
        rel := Trim(String(draft.BodyFileName))

        ; 이미 내용이 있거나 파일 이름이 없으면 건드리지 않는다.
        if (rel = "" || Trim(String(draft.HtmlBody)) != "")
            return false

        this.AssertSafeRelative(rel)

        store := IsObject(storeImpl) ? storeImpl : CsvStore
        base := RTrim(String(dataDir), "\/")

        ; ★ 자리 목록은 BodyTemplate 이 정한다. 설정 창(SettingsWindow)도 같은 것을
        ;   쓴다. 규칙을 두 군데 적어 두면 어긋난다 — 실제로 어긋나 있었다.
        path := ""
        for cand in BodyTemplate.PathCandidates(base, rel) {
            if CsvStore.IsRegularFile(cand) {      ; 폴더는 본문 파일이 아니다
                path := cand
                break
            }
        }
        if (path = "")
            throw I18n.Err("root.bodyFileNotFound", rel, base)

        html := store.ReadText(path)
        ; 앱이 만든 빈 본문은 파일에 HTML 틀이 있다. 빈 채로 두어야 넣는 쪽이 "비었다" 고 말한다.
        if HtmlTidy.IsEmptyDocument(html)
            return true
        draft.HtmlBody := html
        if (Trim(String(draft.PlainBody)) = "")
            draft.PlainBody := HtmlTidy.ToText(html)     ; 줄바꿈을 살린 글자만 (1.4.2)
        return true
    }

    ; data 폴더 밖을 가리키는 경로를 거부한다. 통과하면 조용히 돌아온다.
    static AssertSafeRelative(rel) {
        p := Trim(String(rel))
        if (p = "")
            throw I18n.Err("root.bodyNameEmpty")
        if InStr(p, "..")
            throw I18n.Err("root.bodyNoParent", p)
        if InStr(p, ":")
            throw I18n.Err("root.bodyNoDrive", p)
        first := SubStr(p, 1, 1)
        if (first = "\" || first = "/")
            throw I18n.Err("root.bodyNotRelative", p)
        return true
    }
}

; ------------------------------------------------------------------------------
; ComposerBridge - ActionRegistry 의 Composer 계약을 ComposeService 위에 얹는다.
;
; 레지스트리(L1)는 ComposeService 라는 이름을 모르고, 어댑터는 레지스트리를 모른다.
; 둘을 아는 것은 이 클래스뿐이다.
; ------------------------------------------------------------------------------
class ComposerBridge {
    _svc := ""
    _driver := ""
    _clip := ""
    _settings := ""
    _lang := ""

    ; useLang: Lang 객체 (결과 메시지 글자). 안 주면 한국어다.
    __New(service, driver, clipboard, settingsObj := "", useLang := 0) {
        this._lang := IsObject(useLang) ? useLang : Lang("ko")
        this._svc := service
        this._driver := driver
        this._clip := clipboard
        this._settings := settingsObj
    }

    ; 전달 초안 작성. 발송은 하지 않는다 (INV-01). 결과 객체를 그대로 돌려준다.
    FillDraft(draft) {
        return this._svc.Execute(draft)
    }

    ; 지금 커서가 있는 입력칸에 본문만 붙여넣는다.
    ; 창을 새로 열지 않고, Enter 도 보내지 않는다 (발송 키 조합을 만들 수 없다).
    PasteSnippet(draft) {
        hwnd := this._driver.ActiveWindow()
        if !hwnd
            throw I18n.Err("root.pasteNoWindow")

        html := Trim(String(draft.HtmlBody))
        plain := Trim(String(draft.PlainBody))
        if (html = "" && plain = "")
            throw I18n.Err("root.pasteEmpty")

        failed := false
        failure := ""
        session := this._clip.BeginSession()
        try {
            if (html != "")
                this._clip.PublishHtml(session, html, plain)
            else
                this._clip.PublishText(session, plain)
            this._clip.AssertUnchanged(session)
            this._driver.Paste(hwnd)
            ; 붙여넣기가 끝나기 전에 클립보드를 되돌리면 빈 내용이 들어간다.
            this._driver.Wait(this._RestoreMs(), hwnd)
        } catch Any as err {
            failed := true
            failure := err
        }
        ; 복원은 실패해도 작업을 깨지 않는다 (ClipboardService.Restore 가 안 던진다).
        this._clip.Restore(session)
        notice := ClipboardRestoreNotice(session, this._lang)
        if failed
            throw (notice = "") ? failure : Error(this._lang.ErrText(failure) . "`n`n" . notice)

        return { Ok: true, Stage: "Completed", Message: this._lang.Tr("root.pasted"), Notice: notice
            , ComposeHwnd: hwnd, DraftLeftOpen: false, Verified: false }
    }

    ; 설정을 못 읽으면 Balanced 프리셋의 기본값을 쓴다. 여기서 던지지 않는다.
    _RestoreMs() {
        ms := 800
        if IsObject(this._settings) {
            try ms := Integer(this._settings.TimingProfile().ClipboardRestoreMs)
        }
        return ms
    }
}
