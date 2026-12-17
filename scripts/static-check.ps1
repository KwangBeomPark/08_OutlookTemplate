# scripts/static-check.ps1 - Static quality and contract checks for OutlookTemplate (App08)
[CmdletBinding()]
param()

$ErrorActionPreference = "Stop"
Set-StrictMode -Version Latest

. (Join-Path $PSScriptRoot "Common.ps1")

$repoRoot = Split-Path -Parent $PSScriptRoot
$failures = [Collections.Generic.List[string]]::new()

function Assert-Project {
    param([bool]$Condition, [string]$Message)
    if (-not $Condition) {
        $script:failures.Add($Message)
    }
}

Write-Host "Running static quality checks for OutlookTemplate (App08)..." -ForegroundColor Cyan

# 1. PowerShell Script Syntax Verification
$psScripts = @(
    (Join-Path $PSScriptRoot "Common.ps1"),
    (Join-Path $PSScriptRoot "ReleaseSafety.ps1"),
    (Join-Path $PSScriptRoot "build.ps1"),
    (Join-Path $PSScriptRoot "sign.ps1"),
    (Join-Path $PSScriptRoot "release.ps1"),
    (Join-Path $PSScriptRoot "publish.ps1"),
    (Join-Path $PSScriptRoot "test_release_safety.ps1"),
    (Join-Path $PSScriptRoot "Manage-UserData.ps1"),
    (Join-Path $PSScriptRoot "test_user_data_backup.ps1"),
    $PSCommandPath
)
foreach ($scriptPath in $psScripts) {
    if (Test-Path -LiteralPath $scriptPath) {
        $tokens = $null
        $parseErrors = $null
        $null = [Management.Automation.Language.Parser]::ParseFile($scriptPath, [ref]$tokens, [ref]$parseErrors)
        Assert-Project ($parseErrors.Count -eq 0) "PowerShell syntax errors in $scriptPath"
    }
}

# 2. Git Attributes & EOL Policy
$gitAttributesPath = Join-Path $repoRoot ".gitattributes"
$gitAttributes = if (Test-Path -LiteralPath $gitAttributesPath -PathType Leaf) { Get-Content -Raw -LiteralPath $gitAttributesPath } else { "" }
Assert-Project ($gitAttributes -match '(?m)^\*\s+text=auto\s+eol=lf') ".gitattributes must exist and pin '* text=auto eol=lf'."

# 3. Sensitive Data Leak Check
#
# ★ 특정 도메인을 찾지 않는다. 예전에는 사내 도메인을 검사 문자열로 들고 있어서,
#   **검사기 자신이 가장 큰 유출원**이었다. 게다가 자기 자신과
#   templates/default_data 를 검사에서 뺀 탓에 영영 못 봤다.
#
# 대신 **허용 목록 방식**이다. 이메일 모양을 전부 찾아서, 문서화된 예시용
# 도메인이 아니면 전부 신고한다. 새 사내 도메인이 들어와도 잡히고,
# 이 스크립트 자체는 어느 회사 것도 모른다.
# 사용자 로컬 업무 데이터(data/, OutlookTemplate.ini)는 .gitignore로 격리 보존되며,
# GitHub에 추적/커밋되는 모든 파일(templates/, src/, scripts/ 등)에 민감 정보가 없는지 검사합니다.
$trackedFiles = @()
try {
    $gitOutput = git -C $repoRoot ls-files --cached --others --exclude-standard 2>$null
    if ($LASTEXITCODE -eq 0 -and $gitOutput) {
        $trackedFiles = @($gitOutput | ForEach-Object { Join-Path $repoRoot $_ })
    }
} catch {}

if ($trackedFiles.Count -eq 0) {
    $targetDirs = @("src", "docs", "installer", "scripts", "templates", "tests")
    $filesToScan = @(Get-ChildItem -Path $repoRoot -File -Exclude "*.exe", "*.zip", "OutlookTemplate.ini")
    foreach ($dir in $targetDirs) {
        $dirPath = Join-Path $repoRoot $dir
        if (Test-Path $dirPath) {
            $filesToScan += @(Get-ChildItem -Path $dirPath -Recurse -File -Exclude "*.exe", "*.zip" -ErrorAction SilentlyContinue)
        }
    }
    $trackedFiles = @($filesToScan | ForEach-Object { $_.FullName })
}

# 문서화된 예시용 도메인만 허용한다 (RFC 2606 / RFC 6761 및 이 저장소의 관례).
$allowedMailDomains = @(
    'example.com', 'example.org', 'example.net', 'example.invalid',
    'corp.example', 'probe.invalid'
)
# The domain must end where the address ends: a letter, digit or hyphen right after it (including
# non-ASCII, "billing.example.comé.pl") means the real domain continues - take it all so a cut-off
# part cannot look like an allowed example name. A sentence-ending "." is fine.
$mailPattern = '[A-Za-z0-9._%+-]+@([\p{L}\p{N}.-]+\.[\p{L}]{2,})(?![\p{L}\p{N}-]|\.[\p{L}\p{N}])'

# Reserved names that can never be a real organisation's mail domain, with any subdomain:
# RFC 2606 / 6761 (.example .test .invalid .localhost, example.com/net/org).
# ★ .internal is NOT allowed as a whole: companies use it for their real internal mail
#   (finance.internal ...), which must not leak into this public repository. Only the fixed test
#   names below are allowed - the tests need addresses that are reserved but not "example" ones to
#   check Catalog.IsExampleAddress and a warning-free configuration.
$reservedMailSuffixes = @('.example', '.test', '.invalid', '.localhost',
    '.example.com', '.example.org', '.example.net')
#   They are allowed ONLY in tests\ - a real company may use corp.internal for its staff, and such an
#   address in a shipped table or a document would pass otherwise.
$testOnlyMailDomains = @('corp.internal', 'example.internal', 'myexample.internal', 'test.internal', 'x.example.internal')
$testsRoot = (Join-Path $repoRoot 'tests') + [IO.Path]::DirectorySeparatorChar
function Test-ReservedMailDomain([string]$domain) {
    foreach ($s in $reservedMailSuffixes) {
        if ($domain.EndsWith($s) -or ('.' + $domain) -eq $s) { return $true }
    }
    return $false
}

$leaks = @($trackedFiles |
    Where-Object {
        (Test-Path -LiteralPath $_ -PathType Leaf) -and
        ([IO.Path]::GetExtension($_) -notin @('.exe', '.zip', '.ico', '.png'))
    } |
    ForEach-Object {
        $pathToCheck = if ($_ -is [string]) { $_ } else { $_.FullName }
        $hits = Select-String -LiteralPath $pathToCheck -Pattern $mailPattern -AllMatches -ErrorAction SilentlyContinue
        foreach ($h in $hits) {
            foreach ($m in $h.Matches) {
                $domain = $m.Groups[1].Value.ToLowerInvariant()
                $inTests = ([IO.Path]::GetFullPath($pathToCheck)).StartsWith($testsRoot, [StringComparison]::OrdinalIgnoreCase)
                $testOnly = $inTests -and ($testOnlyMailDomains -contains $domain)
                if ($allowedMailDomains -notcontains $domain -and -not (Test-ReservedMailDomain $domain) -and -not $testOnly) {
                    "{0}:{1}  {2}" -f (Resolve-Path -Relative $pathToCheck), $h.LineNumber, $m.Value
                }
            }
        }
    })
Assert-Project ($leaks.Count -eq 0) ("Non-example email domain in tracked files:`n  " + ($leaks -join "`n  "))

# 3b. 1.6.0 에서 없앤 단추 이름이 사용 설명서에 되돌아오지 않게 한다.
$removedButtons = @('Import from Excel', 'Importuj z Excela', '엑셀에서 편집하기', '엑셀에서 읽어오기')
$guides = @('README.md', 'README.ko.md', 'README.pl.md', 'docs/INSTALL.md', 'docs/INSTALL.ko.md', 'docs/INSTALL.pl.md', 'templates/README.md')
$oldNames = @(foreach ($guide in $guides) {
        $text = [IO.File]::ReadAllText((Join-Path $repoRoot $guide), [Text.Encoding]::UTF8)
        foreach ($button in $removedButtons) { if ($text.Contains($button)) { "$guide : $button" } }
    })
Assert-Project ($oldNames.Count -eq 0) ("User guide names a removed button:`n  " + ($oldNames -join "`n  "))

# 4. Version Consistency
$versionFile = Join-Path $repoRoot "VERSION"
$version = if (Test-Path $versionFile) { (Get-Content $versionFile -Raw).Trim() } else { "" }
Assert-Project ($version -match '^\d+\.\d+\.\d+$') "VERSION file must contain valid semantic version (X.Y.Z)."
$mainSource = Get-Content -LiteralPath (Join-Path $repoRoot 'src\OutlookTemplate.ahk') -Raw
Assert-Project ($mainSource -match ('(?m)^;@Ahk2Exe-SetVersion\s+' + [regex]::Escape("$version.0") + '\s*$')) 'Compiled file version must match VERSION.'

$issPath = Join-Path $repoRoot "installer\setup.iss"
if (Test-Path $issPath) {
    $issContent = Get-Content -Raw $issPath
    Assert-Project ($issContent -match "AppId=\{\{20A6D8AC-9FED-4282-9292-31F27A293EAE\}") "installer/setup.iss AppId GUID must match standard."
    # The in-app updater (UpdateManager.InstallerArgs) closes the app and runs the
    # installer with /SILENT ... /UPDATE=1. The installer must bring the app back,
    # or an update leaves it off until the next logon.
    $updaterSource = Get-Content -Raw (Join-Path $repoRoot 'src\app\UpdateManager.ahk')
    Assert-Project ($updaterSource -match 'InstallerArgs := "[^"]*/UPDATE=1') 'UpdateManager.InstallerArgs must pass /UPDATE=1.'
    Assert-Project ($issContent -match '\{param:UPDATE\|0\}') 'installer/setup.iss must read the /UPDATE=1 switch.'
    Assert-Project ($issContent -match '(?m)^Filename: .*skipifnotsilent; Check: IsInAppUpdate') 'installer/setup.iss must relaunch the app after an in-app update.'
    # Upgrades keep the user's current autostart choice (the tray toggle owns it).
    Assert-Project ($issContent -match '(?m)^Name: "\{userstartup\}.*Check: WantStartupShortcut') 'installer/setup.iss must keep the current autostart state on upgrade.'
}

# 5. Core Files Existence
$requiredFiles = @(
    "src\OutlookTemplate.ahk",
    "src\infra\AppPaths.ahk",
    "src\infra\CsvStore.ahk",
    "src\app\Repository.ahk",
    "src\ui\SettingsWindow.ahk",
    "src\app\UpdateManager.ahk",
    "scripts\Verify-UpdateInstaller.ps1",
    "templates\default_data\menuLevel_current.tsv",
    "templates\default_data\menus_current.tsv",
    "templates\default_data\emailGroup_current.tsv",
    "templates\default_data\bodies_current.tsv",
    "templates\default_data_ko\menuLevel_current.tsv",
    "templates\default_data_ko\menus_current.tsv",
    "templates\default_data_ko\emailGroup_current.tsv",
    "templates\default_data_ko\bodies_current.tsv",
    "templates\default_data_pl\menuLevel_current.tsv",
    "templates\default_data_pl\menus_current.tsv",
    "templates\default_data_pl\emailGroup_current.tsv",
    "templates\default_data_pl\bodies_current.tsv",
    "docs\USER_DATA.md",
    "docs\CODE_MAP.md",
    ".gitignore"
)
foreach ($f in $requiredFiles) {
    Assert-Project (Test-Path (Join-Path $repoRoot $f)) "Required repository file missing: $f"
}

# 5b. UI localisation (P0): the tray menu and the About/Update window keep no Hangul
# string literals - their text lives in src\domain\Strings*.ahk (ko/en/pl). Comments are fine.
# Scope grows with each localisation phase (tests\test_i18n.ahk checks the same scope and the
# string tables themselves: three languages per key, matching {n} placeholders, no duplicates).
$hangulLiteral = '[ᄀ-ᇿ㄰-㆏가-힯]'
$stringLiteral = '"(?:[^"`]|`.)*"|''(?:[^''`]|`.)*'''
# Cut an AHK end-of-line comment (whitespace then ';', outside a "..." or '...' string) - quoted words
# inside a comment are not string literals.
function Remove-TrailingComment {
    param([string]$Line)
    $quote = [char]0
    for ($i = 0; $i -lt $Line.Length; $i++) {
        $c = $Line[$i]
        if ($c -eq '`') { $i++; continue }
        if ($quote -ne [char]0) { if ($c -eq $quote) { $quote = [char]0 }; continue }
        if ($c -eq '"' -or $c -eq "'") { $quote = $c; continue }
        if ($c -eq ';' -and ($i -eq 0 -or [char]::IsWhiteSpace($Line[$i - 1]))) {
            return $Line.Substring(0, $i)
        }
    }
    return $Line
}
# Hangul string literals in AHK source, line by line:
#   - full-line ';' comments and /* ... */ block comments are skipped;
#   - a continuation section ( a line starting with '(' right after a line ending in a quote, up to the
#     line starting with ')' ) is string content - every Hangul line in it is a literal;
#   - with -HonourKeep: '; i18n-keep' in the COMMENT part of a line, or a '; i18n-keep-begin' ...
#     '; i18n-keep-end' block, marks text that stays Korean on purpose. A marker inside a string
#     (it would become part of the text) is reported as an error, not honoured.
function Get-HangulLiterals {
    param([string]$Text, [switch]$HonourKeep)
    $found = [Collections.Generic.List[string]]::new()
    $inBlock = $false; $inCont = $false; $contComments = $false; $keep = $false; $prevCode = ''
    foreach ($line in ($Text -split "`r?`n")) {
        $t = $line.Trim()
        # /* ... */ : AHK ends a block comment with */ at the start of a line (code may follow it) or
        # at the end of a line; a */ in the middle of a comment line does not end it.
        if ($inBlock) {
            if ($t.StartsWith('*/')) { $inBlock = $false; $line = $t.Substring(2); $t = $line.Trim() }
            elseif ($t.EndsWith('*/')) { $inBlock = $false; continue }
            else { continue }
            if ($t -eq '') { continue }
        }
        if ($inCont) {
            if ($t.StartsWith(')')) {
                # the closing line may carry more code after the section: )" . "..."
                $inCont = $false; $line = $t.Substring(1); $t = $line.Trim()
                if ($t -eq '') { continue }
                $line = $line -replace '^\s*["'']', ''
            } else {
                if ($contComments) {
                    # with the Comments option AHK drops ';' comments inside the section: whole lines and
                    # ' ;' line endings (the section is raw text - no quotes to respect)
                    if ($t.StartsWith(';')) { continue }
                    $line = $line -replace '\s;.*$', ''
                }
                if ($line -match 'i18n-keep') { $found.Add("i18n-keep marker inside a string: $t") }
                elseif (-not $keep -and $line -match $hangulLiteral) { $found.Add($t) }
                continue
            }
        }
        if ($t.StartsWith('/*')) { if (-not $t.EndsWith('*/') -or $t.Length -lt 4) { $inBlock = $true }; continue }
        if ($t.StartsWith(';')) {
            if ($HonourKeep -and $t -match '^;\s*i18n-keep-begin') { $keep = $true }
            elseif ($HonourKeep -and $t -match '^;\s*i18n-keep-end') { $keep = $false }
            continue
        }
        if ($t.StartsWith('(') -and $prevCode -match '["'']\s*$') {
            $inCont = $true
            # the option may be written Comments, Comment, Com or C
            $contComments = ($t.Substring(1) -match '(?i)(^|\s)C(om(ments?)?)?(\s|$)')
            continue
        }
        $code = Remove-TrailingComment -Line $line
        $comment = $line.Substring($code.Length)
        if ($code.Trim() -ne '') { $prevCode = $code.TrimEnd() }
        foreach ($m in [regex]::Matches($code, $stringLiteral)) {
            # a marker that ended up inside a string becomes part of the text - always an error
            if ($m.Value -match 'i18n-keep') { $found.Add("i18n-keep marker inside a string: " + $m.Value); continue }
            if ($HonourKeep -and ($keep -or $comment -match 'i18n-keep\b')) { continue }
            if ($m.Value -match $hangulLiteral) { $found.Add($m.Value) }
        }
    }
    if ($keep) { $found.Add('i18n-keep-begin without i18n-keep-end') }
    return $found
}
function Get-Region {
    param([string]$Text, [string]$StartPattern, [string]$EndPattern = '')
    $s = [regex]::Match($Text, $StartPattern)
    if (-not $s.Success) { return '' }
    $rest = $Text.Substring($s.Index)
    if ($EndPattern -ne '') {
        $e = [regex]::Match($rest.Substring($s.Length), $EndPattern)
        if ($e.Success) { return $rest.Substring(0, $s.Length + $e.Index) }
    }
    return $rest
}
$localisedScopes = @(
    @{ Name = 'src\ui\UpdateWindow.ahk'; File = 'src\ui\UpdateWindow.ahk'; Start = '(?s)\A'; End = '' },
    @{ Name = 'src\ui\MenuPresenter.ahk (tray menu)'; File = 'src\ui\MenuPresenter.ahk'; Start = '(?m)^    _BuildTrayMenu\(\) \{'; End = '(?m)^    ; 5\.' },
    @{ Name = 'src\domain\UpdatePlan.ahk (status / tray text)'; File = 'src\domain\UpdatePlan.ahk'; Start = '(?m)^    ; 6\.'; End = '' },
    @{ Name = 'src\ui\SettingsWindow.ahk'; File = 'src\ui\SettingsWindow.ahk'; Start = '(?s)\A'; End = '' },
    @{ Name = 'src\ui\MenuTable.ahk'; File = 'src\ui\MenuTable.ahk'; Start = '(?s)\A'; End = '' },
    @{ Name = 'src\ui\MenuDialogs.ahk'; File = 'src\ui\MenuDialogs.ahk'; Start = '(?s)\A'; End = '' },
    @{ Name = 'src\ui\PreviewWindow.ahk'; File = 'src\ui\PreviewWindow.ahk'; Start = '(?s)\A'; End = '' }
)
foreach ($scope in $localisedScopes) {
    $path = Join-Path $repoRoot $scope.File
    if (-not (Test-Path -LiteralPath $path)) { Assert-Project $false "Localised source missing: $($scope.File)"; continue }
    $text = Get-Content -Raw -Encoding UTF8 -LiteralPath $path
    $region = Get-Region -Text $text -StartPattern $scope.Start -EndPattern $scope.End
    Assert-Project ($region.Length -gt 200) "Localisation scope not found (anchor moved?): $($scope.Name)"
    $hits = @(Get-HangulLiterals -Text $region)
    Assert-Project ($hits.Count -eq 0) ("Hangul string literal in $($scope.Name) - move it to src\domain\Strings*.ahk: " + ($hits | Select-Object -First 1))
}
# 5c. P2: no Hangul string literal anywhere in src\ outside the string tables. A literal that must stay
#     Korean (stored or compared values, workbook content, the schema's own labels, the Korean log text
#     beside an error key) is marked: a trailing '; i18n-keep' on its line, or a block between
#     '; i18n-keep-begin' and '; i18n-keep-end'. Anything else is new untranslated text - put it in a table.
foreach ($src in @(Get-ChildItem -LiteralPath (Join-Path $repoRoot 'src') -Recurse -Filter '*.ahk' -File | Where-Object { $_.Name -notlike 'Strings*.ahk' })) {
    $hits = @(Get-HangulLiterals -Text (Get-Content -Raw -Encoding UTF8 -LiteralPath $src.FullName) -HonourKeep)
    Assert-Project ($hits.Count -eq 0) ("Untranslated Hangul string literal in " + $src.FullName.Substring($repoRoot.Length + 1) + " - move it to src\domain\Strings*.ahk or mark it '; i18n-keep': " + ($hits | Select-Object -First 1))
}
# 5d. No MsgBox question (YesNo / OKCancel ...): its buttons follow the Windows language, not the app's.
#     Ask with ui\AskDialog.ahk, whose buttons are translated.
foreach ($src in @(Get-ChildItem -LiteralPath (Join-Path $repoRoot 'src') -Recurse -Filter '*.ahk' -File)) {
    $n = 0
    foreach ($line in (Get-Content -LiteralPath $src.FullName -Encoding UTF8)) {
        $n++
        if ($line.TrimStart().StartsWith(';')) { continue }
        $code = Remove-TrailingComment -Line $line
        $isQuestion = $code -match '"(YesNo|OKCancel|YesNoCancel|RetryCancel|AbortRetryIgnore|CancelTryContinue)\b'
        Assert-Project (-not $isQuestion) ("MsgBox question with Windows-language buttons in " + $src.FullName.Substring($repoRoot.Length + 1) + ":" + $n + " - use AskDialog")
    }
}
foreach ($f in @('src\domain\I18n.ahk', 'src\domain\StringsCore.ahk', 'src\domain\StringsSettings.ahk', 'src\domain\StringsPreview.ahk', 'src\domain\StringsRoot.ahk', 'src\domain\StringsWorkbook.ahk', 'src\domain\StringsData.ahk', 'src\domain\StringsDomain.ahk', 'tests\test_i18n.ahk')) {
    Assert-Project (Test-Path -LiteralPath (Join-Path $repoRoot $f)) "Required localisation file missing: $f"
}

# 5b. Every AutoHotkey source starts with its version directive. A scripted edit once dropped the
#     first characters ("equires ...") and the test run stopped on a modal error dialog instead of failing.
$ahkRoots = @('src', 'tests') | ForEach-Object { Join-Path $repoRoot $_ } | Where-Object { Test-Path -LiteralPath $_ }
foreach ($ahk in @(Get-ChildItem -LiteralPath $ahkRoots -Recurse -Filter '*.ahk' -File) + @(Get-Item -LiteralPath (Join-Path $repoRoot 'OutlookTemplate.ahk'))) {
    $first = (Get-Content -LiteralPath $ahk.FullName -TotalCount 1 -Encoding UTF8)
    if ($null -eq $first) { $first = '' }
    $first = $first.TrimStart([char]0xFEFF)
    Assert-Project ($first.StartsWith('#' + 'Requires AutoHotkey v2')) ("First line is not the AutoHotkey v2 directive (damaged header?): " + $ahk.FullName.Substring($repoRoot.Length + 1))
}

# 6. Data availability (local data or default templates must be present)
$dataAvailable = (Test-Path (Join-Path $repoRoot "data\menus_current.tsv")) -or (Test-Path (Join-Path $repoRoot "templates\default_data\menus_current.tsv"))
Assert-Project $dataAvailable "Either local data or default_data templates must be present."

if ($failures.Count -gt 0) {
    Write-Host "`nStatic checks FAILED with $($failures.Count) error(s):" -ForegroundColor Red
    foreach ($err in $failures) {
        Write-Host " - $err" -ForegroundColor Red
    }
    Exit 1
}

Write-Host "PASS: All static quality and contract checks passed cleanly." -ForegroundColor Green
Exit 0
