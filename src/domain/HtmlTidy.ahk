#Requires AutoHotkey v2.0

; ==============================================================================
; domain/HtmlTidy.ahk - 본문 HTML 다듬기 (순수)
;
; 계층: L1 순수 도메인. #Include 금지, 파일 · 클립보드 · GUI 금지. 글자만 받고 글자만 돌려준다.
;
; 세 가지를 한 곳에서 한다 (1.4.2):
;
;   Clean(html)    - [★ 클립보드에서 본문 가져오기] 가 저장하기 전에, **메일에서 아무 일도
;                    하지 않는 것만** 걸러낸다. 서식(style 의 나머지 · class)은 그대로 둔다.
;   ToText(html)   - 글자만 뽑는다. 줄바꿈(<br> · 문단 · div · 표 줄)을 살린다.
;                    전달할 때 클립보드에 HTML 과 함께 올리는 "글자만 있는 대체본" 과
;                    서식 가져오기 확인 창의 "글자만" 칸이 같이 쓴다
;   Readable(html) - 확인 창에 HTML 을 보여줄 때만 줄을 바꾼다 (저장 내용은 그대로)
;
; ★ 왜 걸러내나: 웹 · 전자(Electron) 앱에서 복사하면 화면용 계산값이 통째로 딸려 온다.
;   이 앱에서 복사한 표본을 열어 보니 조각 17.5K 자 중 15.6K 자가 style 이었고, 그 안에
;   CSS 변수(--…) 선언이 101개, app-region · scrollbar-width · -electron-corner-smoothing
;   같은 앱 전용 속성, data-… 속성 11종이 있었다. 메일에서는 전부 아무 일도 하지 않는다.
;
; ★ 무엇을 걸러내나 (확실히 무해한 것만):
;   - HTML 주석 <!-- … --> (옛 Word 의 <!--[if mso]> 조건문 포함)
;   - data-… 속성 · xmlns 선언
;   - <meta> · <title> · <link> · <script> · Word 의 <o:p> 태그 (<o:p> 안의 글은 남긴다)
;   - style 안의 선언 중: CSS 변수 정의(--…), var(…) 를 쓰는 값(메일 프로그램은 CSS 변수를
;     모른다 - 이미 깨진 선언이다), app-region · scrollbar-* · -electron-*
;     비고 나면 style 속성째 뺀다. 선언은 괄호 · 따옴표 밖의 ';' 로만 나눈다
;     (url(data:…;base64,…) 가 잘리지 않게)
;
; ★ 걸러내지 않는 것: 나머지 style(글꼴 · 색 · 테두리 · 여백 …), class, 표 · 목록 구조.
;   그것이 "서식" 이다. 버튼 이름이 "서식 그대로 가져오기" 다.
; ==============================================================================

class HtmlTidy {
    ; 메일에서 아무 일도 하지 않는 style 속성 이름 (정확히 같은 것)
    static NoiseProps := ["app-region", "scrollbar-width", "scrollbar-color", "scrollbar-gutter"]
    ; 이 접두사로 시작하는 style 속성
    static NoisePrefixes := ["--", "-electron-"]

    ; 돌려주는 것: { Html, Comments, DataAttrs, StyleDecls, Tags }
    ;   (숫자는 걸러낸 개수 - 확인 창이 보여준다)
    static Clean(html) {
        s := String(html)
        counts := { Comments: 0, DataAttrs: 0, StyleDecls: 0, Tags: 0 }

        s := RegExReplace(s, "s)<!--.*?-->", "", &n)
        counts.Comments := n

        s := RegExReplace(s, "is)<script\b.*?</script\s*>", "", &n1)
        s := RegExReplace(s, "is)<title\b.*?</title\s*>", "", &n2)
        s := RegExReplace(s, "i)<(meta|link)\b[^>]*>", "", &n3)
        s := RegExReplace(s, "i)</?o:p\b[^>]*>", "", &n4)
        counts.Tags := n1 + n2 + n3 + n4

        ; ★ 속성은 **여는 태그 안에서만** 고친다. 본문 글에 " data-x=1" 같은 글자가 있어도
        ;   건드리지 않게 하려는 것이다.
        out := ""
        pos := 1
        while (found := RegExMatch(s, "<[A-Za-z][^<>]*>", &m, pos)) {
            out .= SubStr(s, pos, found - pos)
            tag := m[0]
            tag := RegExReplace(tag, "i)\s+xmlns(:[\w-]+)?\s*=\s*(`"[^`"]*`"|'[^']*'|[^\s>]+)", "")
            tag := RegExReplace(tag, "i)\s+data-[\w.:-]+(\s*=\s*(`"[^`"]*`"|'[^']*'|[^\s>]+))?(?=[\s/>])", "", &n)
            counts.DataAttrs += n
            cleaned := HtmlTidy._CleanStyles(tag)
            counts.StyleDecls += cleaned.Removed
            out .= cleaned.Html
            pos := found + m.Len
        }
        s := out . SubStr(s, pos)

        return { Html: s, Comments: counts.Comments, DataAttrs: counts.DataAttrs
            , StyleDecls: counts.StyleDecls, Tags: counts.Tags }
    }

    ; 걸러낸 것을 사람 말로. 하나도 없으면 "".
    ; useLang: 화면 언어(Lang). 안 주면 한국어.
    static RemovedText(res, useLang := "") {
        ul := IsObject(useLang) ? useLang : Lang("ko")
        parts := []
        if (res.Comments > 0)
            parts.Push(ul.Tr("dom.tidyComments", res.Comments))
        if (res.DataAttrs > 0)
            parts.Push(ul.Tr("dom.tidyDataAttrs", res.DataAttrs))
        if (res.StyleDecls > 0)
            parts.Push(ul.Tr("dom.tidyStyles", res.StyleDecls))
        if (res.Tags > 0)
            parts.Push(ul.Tr("dom.tidyTags", res.Tags))
        out := ""
        for p in parts
            out .= (out = "" ? "" : " · ") . p
        return out
    }

    ; 글자만. 줄바꿈을 살린다.
    static ToText(html) {
        s := String(html)
        ; HTML 안의 줄바꿈 글자는 빈칸이다 (보이는 줄바꿈은 태그가 만든다)
        s := StrReplace(StrReplace(s, "`r`n", " "), "`n", " ")
        s := RegExReplace(s, "s)<!--.*?-->", "")
        s := RegExReplace(s, "is)<(head|style|script|title)\b.*?</\1\s*>", "")
        s := RegExReplace(s, "i)<br\s*/?>", "`n")
        s := RegExReplace(s, "i)</(p|div|tr|li|h[1-6]|table|ul|ol|blockquote)\s*>", "`n")
        s := RegExReplace(s, "i)</t[dh]\s*>", "`t")
        s := RegExReplace(s, "s)<[^>]*>", "")
        s := HtmlTidy._DecodeEntities(s)
        s := RegExReplace(s, "[ \x{00A0}]+", " ")
        s := RegExReplace(s, "m)[ `t]+$", "")          ; 줄 끝 빈칸 · 탭
        s := RegExReplace(s, "m)^ +", "")              ; 줄 앞 빈칸
        s := RegExReplace(s, "\n{3,}", "`n`n")
        return Trim(s, " `t`r`n")
    }

    ; 본문 조각을 저장할 문서로 감싼다. 머리를 붙여 IE7 호환 모드를 벗어나고 인코딩을 못 박는다
    ; (SPEC §6.3). 서식 가져오기 · 글자만 가져오기 · 빈 본문 만들기가 모두 이 한 곳을 지난다.
    static WrapDocument(fragment) {
        return "<!DOCTYPE html>`n<html><head>`n"
            . "<meta http-equiv=`"X-UA-Compatible`" content=`"IE=edge`">`n"
            . "<meta charset=`"utf-8`">`n</head>`n<body>`n"
            . fragment . "`n</body></html>`n"
    }

    ; 글자가 하나도 없는 본문 문서. 본문을 더할 때와 [설정 가져오기…] 가 빠진 HTML 파일을 만들 때 쓴다.
    static EmptyDocument() {
        return HtmlTidy.WrapDocument("")
    }

    ; 앱이 만든 채로 채우지 않은 본문인가: 빈 파일이거나 EmptyDocument 그대로다 (BOM · 줄바꿈 종류 · 앞뒤 공백만 무시).
    ; ★ 다른 모양은 비어 보여도 거짓이다 - HTML 을 추측하다 틀리면 본문이 빠진다. 글자가 없는 것(ToText)과도 다르다.
    static IsEmptyDocument(html) {
        s := Trim(StrReplace(String(html), "`r`n", "`n"), " `t`n" . Chr(0xFEFF))
        return s == "" || s == Trim(HtmlTidy.EmptyDocument(), "`n")
    }

    ; 서식 없는 글자(메모장 등)를 본문 HTML 문서로. 줄바꿈만 살린다.
    ;
    ;   - CRLF · CR 은 LF 로 맞춘다
    ;   - & < > " 는 글자로 보이도록 바꾼다 (태그로 읽히지 않게)
    ;   - 빈 줄(하나 이상)이 문단을 나눈다. 문단은 <p>…</p>, 문단 안의 줄바꿈은 <br>
    ;   - 줄 앞의 빈칸은 &nbsp; 로 남긴다 (HTML 은 앞 빈칸을 지운다)
    ; 글자가 없으면 글자 없는 문서다. ToText(FromText(x)) 는 x 의 줄을 그대로 돌려준다
    ; (연속 빈칸은 하나로, 빈 줄은 줄바꿈 하나로 합쳐진다).
    static FromText(text) {
        s := StrReplace(StrReplace(String(text), "`r`n", "`n"), "`r", "`n")
        s := Trim(s, "`n")
        if (Trim(s, " `t`n") = "")
            return HtmlTidy.EmptyDocument()
        s := RegExReplace(s, "\n([ \t]*\n)+", "`n`n")
        paras := ""
        for para in StrSplit(s, "`n`n") {
            lines := ""
            for line in StrSplit(para, "`n") {
                line := RTrim(line, " `t")
                lead := 0
                if RegExMatch(line, "^[ \t]+", &m)
                    lead := StrLen(StrReplace(m[0], "`t", "    "))
                line := LTrim(line, " `t")
                line := StrReplace(line, "&", "&amp;")
                line := StrReplace(line, "<", "&lt;")
                line := StrReplace(line, ">", "&gt;")
                line := StrReplace(line, "`"", "&quot;")
                Loop lead
                    line := "&nbsp;" . line
                lines .= (lines = "" ? "" : "<br>`n") . line
            }
            paras .= (paras = "" ? "" : "`n") . "<p>" . lines . "</p>"
        }
        return HtmlTidy.WrapDocument(paras)
    }

    ; 보여주기용 줄바꿈. 이미 줄이 바뀌어 있는 곳에는 더 넣지 않는다. 내용은 바꾸지 않는다.
    static Readable(html) {
        out := String(html)
        out := RegExReplace(out, "i)(</p>|<br\s*/?>|</div>|</tr>|</li>|</table>|</h[1-6]>)(?!\r?\n)", "$1`r`n")
        return StrReplace(StrReplace(out, "`r`n", "`n"), "`n", "`r`n")
    }

    ; --------------------------------------------------------------------------
    ; 내부
    ; --------------------------------------------------------------------------

    ; style="…" / style='…' 마다 선언을 걸러낸다.
    static _CleanStyles(s) {
        out := ""
        pos := 1
        removed := 0
        while (found := RegExMatch(s, "i)(\s+)style\s*=\s*(`"([^`"]*)`"|'([^']*)')", &m, pos)) {
            out .= SubStr(s, pos, found - pos)
            quote := SubStr(m[2], 1, 1)
            body := (quote = "`"") ? m[3] : m[4]
            r := HtmlTidy._CleanStyleBody(body)
            removed += r.Removed
            if (r.Body != "")
                out .= m[1] . "style=" . quote . r.Body . quote
            pos := found + m.Len
        }
        out .= SubStr(s, pos)
        return { Html: out, Removed: removed }
    }

    static _CleanStyleBody(body) {
        kept := []
        removed := 0
        for decl in HtmlTidy._SplitDecls(body) {
            d := Trim(decl)
            if (d = "")
                continue
            colon := InStr(d, ":")
            if !colon {
                kept.Push(d)
                continue
            }
            prop := StrLower(Trim(SubStr(d, 1, colon - 1)))
            value := SubStr(d, colon + 1)
            if HtmlTidy._IsNoise(prop, value) {
                removed++
                continue
            }
            kept.Push(d)
        }
        out := ""
        for d in kept
            out .= (out = "" ? "" : "; ") . d
        return { Body: out, Removed: removed }
    }

    ; 선언을 ';' 로 나눈다. 단 괄호 · 따옴표 **안의** ';' 는 나누지 않는다 -
    ; url(data:image/png;base64,…) 나 font-family:"a;b" 가 잘리면 서식이 깨진다.
    static _SplitDecls(body) {
        parts := []
        cur := ""
        depth := 0
        quote := ""
        loop parse body {
            ch := A_LoopField
            if (quote != "") {
                if (ch = quote)
                    quote := ""
            } else if (ch = "`"" || ch = "'") {
                quote := ch
            } else if (ch = "(") {
                depth++
            } else if (ch = ")") {
                if (depth > 0)
                    depth--
            } else if (ch = ";" && depth = 0) {
                parts.Push(cur)
                cur := ""
                continue
            }
            cur .= ch
        }
        parts.Push(cur)
        return parts
    }

    static _IsNoise(prop, value) {
        if InStr(value, "var(")
            return true
        for one in HtmlTidy.NoiseProps {
            if (prop = one)
                return true
        }
        for pre in HtmlTidy.NoisePrefixes {
            if (SubStr(prop, 1, StrLen(pre)) = pre)
                return true
        }
        return false
    }

    static _DecodeEntities(s) {
        s := StrReplace(s, "&nbsp;", " ")
        s := StrReplace(s, "&lt;", "<")
        s := StrReplace(s, "&gt;", ">")
        s := StrReplace(s, "&quot;", '"')
        s := StrReplace(s, "&#39;", "'")
        s := StrReplace(s, "&apos;", "'")
        ; 숫자 엔티티 (&#160; &#x20AC;)
        pos := 1
        out := ""
        while (found := RegExMatch(s, "&#(x[0-9A-Fa-f]+|[0-9]+);", &m, pos)) {
            out .= SubStr(s, pos, found - pos)
            code := (SubStr(m[1], 1, 1) = "x") ? Integer("0" . m[1]) : Integer(m[1])
            out .= (code > 0 && code < 0x110000) ? Chr(code) : m[0]
            pos := found + m.Len
        }
        s := out . SubStr(s, pos)
        ; &amp; 는 맨 나중 - 이중 디코딩을 막는다
        return StrReplace(s, "&amp;", "&")
    }
}
