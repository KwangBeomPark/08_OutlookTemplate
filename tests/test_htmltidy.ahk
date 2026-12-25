#Requires AutoHotkey v2.0

; ==============================================================================
; test_htmltidy.ahk - domain/HtmlTidy.ahk 검증
;
; ★ 지키려는 것:
;   1. Clean 은 **메일에서 아무 일도 하지 않는 것만** 걸러낸다. 서식(나머지 style · class ·
;      표 · 목록)은 그대로다. 걸러낸 뒤에도 **글자는 한 글자도 바뀌지 않는다**
;   2. ToText 는 줄바꿈을 살린다 (옛 StripHtml 은 "안녕<br>하세요" 를 "안녕하세요" 로 붙였다)
;   3. Readable 은 보여주기용 줄바꿈만 넣는다
; ==============================================================================

#Include TestHarness.ahk
#Include ..\src\domain\I18n.ahk
#Include ..\src\domain\StringsCore.ahk
#Include ..\src\domain\StringsSettings.ahk
#Include ..\src\domain\StringsPreview.ahk
#Include ..\src\domain\StringsRoot.ahk
#Include ..\src\domain\StringsWorkbook.ahk
#Include ..\src\domain\StringsData.ahk
#Include ..\src\domain\StringsDomain.ahk
#Include ..\src\domain\HtmlTidy.ahk

T.Init("HtmlTidy")

; 웹 · 전자 앱에서 복사했을 때 딸려 오는 것 (이 앱에서 복사한 표본의 모양을 줄였다)
WebAppSample() {
    return '<div class="prose" data-not-prose="true" style="box-sizing:border-box; margin:0px; '
        . '--diffs-font-size:13px; --cds-font-axis-wght:400; app-region:no-drag; scrollbar-width:thin; '
        . '-electron-corner-smoothing:system-ui; color:var(--diffs-fg); font-family:Aptos, sans-serif">'
        . '<p data-line="1" data-line-type="context">안녕하세요, <strong>팀장님</strong>.</p>'
        . '<p style="--x:1; --y:2">결재 부탁드립니다.</p></div>'
}

; 옛 Word · Outlook 에서 복사했을 때 딸려 오는 것
WordSample() {
    return '<!--[if gte mso 9]><xml><o:OfficeDocumentSettings></o:OfficeDocumentSettings></xml><![endif]-->'
        . '<meta name="Generator" content="Microsoft Word 15"><title>무제</title>'
        . '<p class="MsoNormal" xmlns:o="urn:schemas-microsoft-com:office:office" '
        . 'style="margin:0cm;font-size:11pt;font-family:&quot;맑은 고딕&quot;">아래 건 보고드립니다.<o:p></o:p></p>'
        . '<table style="border-collapse:collapse"><tr><td style="border:1px solid #999">품목</td>'
        . '<td style="border:1px solid #999">금액</td></tr><tr><td>노트북</td><td>1,250 PLN</td></tr></table>'
}

; ------------------------------------------------------------------------------
; 1. Clean - 걸러내는 것
; ------------------------------------------------------------------------------

CaseCleanDropsWebAppNoise() {
    r := HtmlTidy.Clean(WebAppSample())
    for gone in ["--diffs-font-size", "--cds-font-axis-wght", "app-region", "scrollbar-width"
        , "-electron-corner-smoothing", "var(--diffs-fg)", "data-not-prose", "data-line"]
        T.False(InStr(r.Html, gone) > 0, "★ 메일에 쓰이지 않는 것이 남았습니다: " . gone)
    T.Equal(r.DataAttrs, 3, "data- 속성 개수")
    T.True(r.StyleDecls >= 8, "걸러낸 스타일 개수가 너무 적습니다: " . r.StyleDecls)
    ; 비고 나면 style 속성째 뺀다
    T.False(InStr(r.Html, 'style=""') > 0, "빈 style 속성을 남겼습니다")
    T.Contains(r.Html, "<p>결재 부탁드립니다.</p>", "다 걸러진 style 이 빈 채로 남았습니다")
}
T.Case("★ 웹 앱에서 딸려 온 CSS 변수 · 앱 전용 속성 · data- 를 걸러낸다", "TIDY-01", CaseCleanDropsWebAppNoise)

CaseCleanDropsWordMeta() {
    r := HtmlTidy.Clean(WordSample())
    T.False(InStr(r.Html, "<!--") > 0, "주석이 남았습니다")
    T.False(InStr(r.Html, "<meta") > 0, "meta 가 남았습니다")
    T.False(InStr(r.Html, "<title") > 0, "title 이 남았습니다")
    T.False(InStr(r.Html, "o:p") > 0, "Word 의 o:p 태그가 남았습니다")
    T.False(InStr(r.Html, "xmlns") > 0, "xmlns 가 남았습니다")
    T.Equal(r.Comments, 1)
    T.True(r.Tags >= 3, "메타 태그 개수")
}
T.Case("★ 옛 Word 의 주석 · meta · title · o:p · xmlns 를 걸러낸다", "TIDY-01", CaseCleanDropsWordMeta)

; ------------------------------------------------------------------------------
; 2. ★ Clean - 남기는 것 (서식 그대로)
; ------------------------------------------------------------------------------

CaseCleanKeepsFormatting() {
    w := HtmlTidy.Clean(WebAppSample()).Html
    T.Contains(w, 'class="prose"', "★ class 를 지웠습니다 - 서식이 거기 걸려 있을 수 있습니다")
    T.Contains(w, "box-sizing:border-box", "★ 메일에 쓰일 수 있는 style 을 지웠습니다")
    T.Contains(w, "font-family:Aptos, sans-serif", "★ 글꼴을 지웠습니다")
    T.Contains(w, "<strong>팀장님</strong>")

    m := HtmlTidy.Clean(WordSample()).Html
    T.Contains(m, 'class="MsoNormal"')
    T.Contains(m, "font-size:11pt", "★ 글자 크기를 지웠습니다")
    T.Contains(m, "border:1px solid #999", "★ 표 테두리를 지웠습니다")
    T.Contains(m, "border-collapse:collapse")
}
T.Case("★ 서식(style 의 나머지 · class · 표)은 그대로 둔다", "TIDY-02", CaseCleanKeepsFormatting)

; ★★ 가장 중요한 성질 - 걸러내도 **글자는 한 글자도 바뀌지 않는다**
CaseCleanNeverChangesText() {
    for sample in [WebAppSample(), WordSample()
        , '<p>본문에 " data-x=1 " 같은 글자가 있어도 <b>그대로</b> 둔다</p>'
        , '<p>그냥 글</p>'] {
        one := sample
        T.Equal(HtmlTidy.ToText(HtmlTidy.Clean(one).Html), HtmlTidy.ToText(one)
            , "★★ 걸러냈더니 글자가 바뀌었습니다")
    }
    ; 본문 글 속의 'data-' 글자는 속성이 아니다 - 건드리지 않는다
    T.Contains(HtmlTidy.Clean('<p>값 data-x=1 끝</p>').Html, "값 data-x=1 끝")
}
T.Case("★★ 걸러내도 글자는 그대로다", "TIDY-02", CaseCleanNeverChangesText)

; ★ 괄호 · 따옴표 안의 ';' 는 선언 구분이 아니다. url(data:…;base64,…) 를 자르면 그림이 깨진다.
CaseCleanSplitsOnlyOutsideParens() {
    ; style 을 작은따옴표로 감싼 HTML (안의 큰따옴표가 값의 일부다)
    html := "<div style='background:url(data:image/png;base64,AAAA); --x:1; font-family:`"A;B`", serif'>a</div>"
    out := HtmlTidy.Clean(html).Html
    T.Contains(out, "background:url(data:image/png;base64,AAAA)", "★ url( 안의 `; 에서 잘랐습니다")
    T.Contains(out, 'font-family:"A;B", serif', "★ 따옴표 안의 `; 에서 잘랐습니다")
    T.False(InStr(out, "--x") > 0, "url( 이 있다고 CSS 변수를 그냥 두었습니다")
}
T.Case("★ 괄호 · 따옴표 안의 `; 로는 자르지 않는다", "TIDY-02", CaseCleanSplitsOnlyOutsideParens)

CaseCleanNothingToRemove() {
    html := '<div style="color:#333">안녕하세요</div>'
    r := HtmlTidy.Clean(html)
    T.Equal(r.Html, html, "걸러낼 것이 없는데 바꿨습니다")
    T.Equal(HtmlTidy.RemovedText(r), "")
    T.Contains(HtmlTidy.RemovedText(HtmlTidy.Clean(WebAppSample())), "data- 속성 3개")
}
T.Case("걸러낼 것이 없으면 그대로이고, 걸러낸 것은 사람 말로 보여준다", "TIDY-02", CaseCleanNothingToRemove)

; ------------------------------------------------------------------------------
; 3. ToText - 줄바꿈을 살린다
; ------------------------------------------------------------------------------

CaseToTextKeepsLineBreaks() {
    ; ★ 옛 StripHtml 은 이것을 "안녕하세요" 로 붙였다 (그 한계를 기록한 시험이 있었다)
    T.Equal(HtmlTidy.ToText("<p>안녕<br>하세요</p>"), "안녕`n하세요")
    T.Equal(HtmlTidy.ToText("<div>첫 줄</div><div>둘째 줄</div>"), "첫 줄`n둘째 줄")
    T.Equal(HtmlTidy.ToText("<b>굵은</b> 글씨"), "굵은 글씨")
    T.Equal(HtmlTidy.ToText(""), "")
}
T.Case("★ 글자만 뽑을 때 줄바꿈을 살린다", "TIDY-03", CaseToTextKeepsLineBreaks)

CaseToTextTablesAndEntities() {
    txt := HtmlTidy.ToText(WordSample())
    T.Contains(txt, "품목`t금액", "표 칸을 탭으로 나누지 않았습니다")
    T.Contains(txt, "노트북`t1,250 PLN")
    T.Equal(HtmlTidy.ToText("A&amp;B &lt;C&gt; &#8364; &#x20AC;"), "A&B <C> € €")
    T.Equal(HtmlTidy.ToText("&amp;lt;"), "&lt;", "★ 두 번 풀었습니다")
}
T.Case("표는 탭으로, 엔티티는 글자로", "TIDY-03", CaseToTextTablesAndEntities)

CaseToTextDropsHeadStyleScript() {
    html := "<html><head><title>제목</title><style>p{color:red}</style></head>"
        . "<body><script>alert(1)</script><p>본문</p></body></html>"
    T.Equal(HtmlTidy.ToText(html), "본문", "★ head · style · script 의 글이 섞여 나옵니다")
}
T.Case("★ head · style · script 안의 글은 글자가 아니다", "TIDY-03", CaseToTextDropsHeadStyleScript)

; HTML 파일 안의 줄바꿈 글자는 빈칸이다 - 보이는 줄바꿈은 태그가 만든다
CaseToTextSourceNewlinesAreSpaces() {
    T.Equal(HtmlTidy.ToText("<p>한 문장이`n이어진다</p>"), "한 문장이 이어진다")
}
T.Case("HTML 파일 안의 줄바꿈 글자는 빈칸으로 본다", "TIDY-03", CaseToTextSourceNewlinesAreSpaces)

; ------------------------------------------------------------------------------
; 4. Readable - 보여주기용 줄바꿈
; ------------------------------------------------------------------------------

CaseReadableOnlyAddsLineBreaks() {
    frag := '<p class="x">안녕 <b>a</b></p><table><tr><td>A&amp;B</td></tr></table><div>끝</div>'
    readable := HtmlTidy.Readable(frag)
    T.True(InStr(readable, "</p>`r`n") > 0, "문단 끝에서 줄을 바꾸지 않았습니다")
    T.Equal(StrReplace(readable, "`r`n", ""), frag, "★ 줄바꿈 말고 내용이 바뀌었습니다")
    T.Equal(HtmlTidy.Readable("<p>a</p>`r`n<p>b</p>"), "<p>a</p>`r`n<p>b</p>`r`n")
}
T.Case("★ Readable 은 줄바꿈만 넣는다", "TIDY-04", CaseReadableOnlyAddsLineBreaks)

; ------------------------------------------------------------------------------
; 4b. FromText - 서식 없는 글자를 본문 문서로
; ------------------------------------------------------------------------------

CaseFromTextParagraphsAndBreaks() {
    doc := HtmlTidy.FromText("첫 줄`r`n둘째 줄`r`n`r`n`r`n`r`n새 문단`n  들여쓴 줄")
    T.Contains(doc, "<p>첫 줄<br>`n둘째 줄</p>", "한 줄 바꿈이 <br> 이 되지 않았습니다")
    T.Contains(doc, "<p>새 문단<br>`n&nbsp;&nbsp;들여쓴 줄</p>", "빈 줄이 문단을 나누지 않았거나 앞 빈칸이 사라졌습니다")
    T.Equal(StrSplit(doc, "<p>").Length, 3, "문단이 둘이어야 합니다 (빈 줄 여럿은 하나로)")
    T.Contains(doc, "<meta charset=`"utf-8`">", "저장 문서의 머리가 없습니다")
    T.Contains(doc, "X-UA-Compatible", "호환 모드 머리가 없습니다")
    T.Contains(doc, "<body>", "본문이 없습니다")
    T.False(InStr(doc, "`r") > 0, "CR 이 남았습니다")
}
T.Case("FromText 는 빈 줄로 문단을 나누고 줄바꿈은 <br> 로 둔다", "TIDY-06", CaseFromTextParagraphsAndBreaks)

CaseFromTextEscapes() {
    doc := HtmlTidy.FromText("<b>굵게</b> & `"따옴표`" a>b")
    T.Contains(doc, "&lt;b&gt;굵게&lt;/b&gt; &amp; &quot;따옴표&quot; a&gt;b", "★ & < > `" 를 바꾸지 않았습니다")
    T.False(InStr(doc, "<b>") > 0, "★ 입력의 글자가 태그가 되었습니다")
    ; 이중으로 바꾸지 않는다 (&amp; 의 & 를 또 바꾸면 &amp;amp; 가 된다)
    T.False(InStr(doc, "&amp;amp;") > 0, "이중 변환입니다")
    ; 눈에 보이는 글자는 입력과 같다
    T.Equal(HtmlTidy.ToText(doc), "<b>굵게</b> & `"따옴표`" a>b")
}
T.Case("★ FromText 는 & < > `" 를 글자로 남긴다", "TIDY-07", CaseFromTextEscapes)

CaseFromTextKeepsLines() {
    for sample in ["한 줄", "a`nb`nc", "가`n`n나`n다`n`n`n라", "  앞 빈칸`n끝 빈칸  "] {
        want := ""
        for ln in StrSplit(StrReplace(sample, "`t", " "), "`n") {
            if (Trim(ln) != "")
                want .= (want = "" ? "" : "`n") . Trim(ln)
        }
        got := HtmlTidy.ToText(HtmlTidy.FromText(sample))
        T.Equal(got, want, "★ ToText(FromText(x)) 가 줄을 그대로 돌려주지 않습니다: " . sample)
    }
}
T.Case("★ ToText(FromText(x)) 는 x 의 줄을 그대로 돌려준다", "TIDY-08", CaseFromTextKeepsLines)

CaseFromTextEmptyAndEmptyDocument() {
    for blank in ["", "   ", "`r`n`r`n", " `t`n "] {
        T.Equal(HtmlTidy.FromText(blank), HtmlTidy.EmptyDocument(), "빈 글이 글자 없는 문서가 아닙니다")
    }
    empty := HtmlTidy.EmptyDocument()
    T.Equal(HtmlTidy.ToText(empty), "", "★ 빈 문서에 보이는 글자가 있습니다")
    T.Contains(empty, "<meta charset=`"utf-8`">")
    T.Contains(empty, "</html>")
    T.Equal(HtmlTidy.WrapDocument("<p>x</p>"), HtmlTidy.FromText("x"), "두 길이 같은 문서 머리를 쓰지 않습니다")
}
T.Case("빈 글은 글자 없는 문서가 된다", "TIDY-09", CaseFromTextEmptyAndEmptyDocument)

CaseIsEmptyDocument() {
    for doc in ["", " `r`n", HtmlTidy.EmptyDocument(), Chr(0xFEFF) . StrReplace(HtmlTidy.EmptyDocument(), "`n", "`r`n") . "`r`n"]
        T.True(HtmlTidy.IsEmptyDocument(doc), "빈 문서를 비었다고 하지 않습니다: " . doc)
    for inner in ["<p>글</p>", "<img src='cid:a'>", "<br><br>", "<p>&nbsp;</p>", "<hr>", "<head></head><p>글</p><head></head>"]
        T.False(HtmlTidy.IsEmptyDocument(HtmlTidy.WrapDocument(inner)), "★ 붙여넣을 것이 있는데 비었다고 합니다: " . inner)
    T.False(HtmlTidy.IsEmptyDocument("<html><head><p>본문</p></head><body></body></html>"), "★ 머리 안에 잘못 적힌 본문을 비었다고 합니다")
    T.False(HtmlTidy.IsEmptyDocument(StrReplace(HtmlTidy.EmptyDocument(), "<body>", "< body>")), "글자로 보일 틀을 비었다고 합니다")
    long := ""
    loop 20000
        long .= " "
    T.False(HtmlTidy.IsEmptyDocument(HtmlTidy.WrapDocument(long . "글")), "긴 공백 뒤의 글을 놓칩니다")
    T.False(HtmlTidy.IsEmptyDocument('<body data-note="<!--"><img src="logo.png" alt="-->"></body>'), "★ 속성 안의 주석 글자에 속아 그림을 지웠습니다")
}
T.Case("★ 앱이 만든 빈 문서만 비었다 (그림 · 빈 줄은 아니다)", "TIDY-10", CaseIsEmptyDocument)

; ------------------------------------------------------------------------------
; 5. 계층
; ------------------------------------------------------------------------------

CaseLayer() {
    src := FileRead(A_ScriptDir . "\..\src\domain\HtmlTidy.ahk", "UTF-8")
    T.False(RegExMatch(src, "im)^\s*#Include") > 0, "L1 에 #Include 가 있습니다")
    for bad in ["FileRead(", "FileAppend(", "A_Clipboard", "DllCall(", "MsgBox(", "Gui("]
        T.False(InStr(src, bad) > 0, "L1 이 바깥을 건드립니다: " . bad)
}
T.Case("HtmlTidy 는 순수 도메인이다", "TIDY-05", CaseLayer)

ExitApp T.Summary()
