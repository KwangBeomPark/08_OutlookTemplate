# scripts/test_hangul_check.ps1 - cases for the Hangul-literal scanner in static-check.ps1 (section 5b/5c).
# The scanner decides what counts as an untranslated string. If it misses a form of string, new Korean
# text slips into the UI; if it reads comments as strings, the build fails for nothing. Each case below
# was a real gap or false alarm (P2 review, 2026-11-23).
$ErrorActionPreference = 'Stop'
$src = Get-Content -Raw -Encoding UTF8 (Join-Path $PSScriptRoot 'static-check.ps1')
$start = $src.IndexOf('$hangulLiteral =')
$end = $src.IndexOf('function Get-Region')
if ($start -lt 0 -or $end -le $start) { throw 'Hangul scanner not found in static-check.ps1' }
Invoke-Expression $src.Substring($start, $end - $start)

$q = [char]34
$k = [string][char]0xC800 + [char]0xC7A5   # two Hangul syllables (kept out of this file's own text)
$cases = @(
    @{ Name = 'single-quoted literal';      Want = 1; Text = "MsgBox('$k')" },
    @{ Name = 'double-quoted literal';      Want = 1; Text = "MsgBox($q$k$q)" },
    @{ Name = 'marker inside the string';   Want = 1; Text = "MsgBox($q$k ; i18n-keep$q)" },
    @{ Name = 'marker in the comment';      Want = 0; Text = "MsgBox($q$k$q)  ; i18n-keep" },
    @{ Name = 'quoted word in a comment';   Want = 0; Text = "x := 1  ; $q$k$q" },
    @{ Name = 'block comment';              Want = 0; Text = "/*`nMsgBox($q$k$q)`n*/`nx := 1" },
    @{ Name = 'continuation section';       Want = 1; Text = "t := $q`n(`n$k`n)$q" },
    @{ Name = 'continuation inside keep';   Want = 0; Text = "; i18n-keep-begin`nt := $q`n(`n$k`n)$q`n; i18n-keep-end" },
    @{ Name = 'marker inside continuation'; Want = 1; Text = "; i18n-keep-begin`nt := $q`n(`n$k  ; i18n-keep`n)$q`n; i18n-keep-end" },
    @{ Name = 'unclosed keep block';        Want = 1; Text = "; i18n-keep-begin`nx := 1" },
    @{ Name = 'keep block';                 Want = 0; Text = "; i18n-keep-begin`nMsgBox($q$k$q)`n; i18n-keep-end" },
    # round 2: code after a continuation section, (Comments sections, block comment edges, markers in plain strings
    @{ Name = 'text after section close';   Want = 1; Text = "t := $q`n(`nx`n)$q . $q$k$q" },
    @{ Name = '(Comments section comment';  Want = 0; Text = "t := $q`n(Comments`n; $k`nx`n)$q" },
    @{ Name = 'code after */';              Want = 1; Text = "/*`nnote`n*/ s := $q$k$q" },
    @{ Name = '*/ mid-line does not close'; Want = 0; Text = "/*`nExample */ in the middle`nMsgBox($q$k$q)`n*/" },
    @{ Name = 'marker in a plain string';   Want = 1; Text = "MsgBox(${q}Save; i18n-keep$q)" },
    @{ Name = 'marker in string in keep';   Want = 1; Text = "; i18n-keep-begin`nMsgBox($q$k; i18n-keep$q)`n; i18n-keep-end" },
    # round 3: line-end comments in a Comments section, and the short option spellings
    @{ Name = '(Comments line-end comment'; Want = 0; Text = "t := $q`n(Comments`nEnglish text ; $k`n)$q" },
    @{ Name = '(Comment option spelling';   Want = 0; Text = "t := $q`n(Comment`n; $k`n)$q" },
    @{ Name = '(Com option spelling';       Want = 0; Text = "t := $q`n(Com`n; $k`n)$q" },
    @{ Name = 'no Comments: ; is text';     Want = 1; Text = "t := $q`n(`nEnglish text ; $k`n)$q" }
)
$bad = 0
foreach ($c in $cases) {
    $n = @(Get-HangulLiterals -Text $c.Text -HonourKeep).Count
    $ok = ($c.Want -eq 0 -and $n -eq 0) -or ($c.Want -gt 0 -and $n -gt 0)
    if (-not $ok) { $bad++; Write-Host ("FAIL: {0} (hits={1})" -f $c.Name, $n) }
}
if ($bad -gt 0) { throw "Hangul scanner cases failed: $bad" }
Write-Host "PASS: Hangul scanner cases ($($cases.Count))."
