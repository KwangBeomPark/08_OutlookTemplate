[CmdletBinding()]
param(
    [string]$OutputDirectory = "dist",
    [string]$CompilerPath = "C:\Program Files\AutoHotkey\Compiler\Ahk2Exe.exe",
    [string]$BaseAhk = "C:\Program Files\AutoHotkey\v2\AutoHotkey64.exe",
    [switch]$SkipTests,
    [switch]$SkipInstaller,
    # The slowest file (test_settings_window) takes about a minute; five gives room on a slow PC.
    [ValidateRange(1, 86400)][int]$TestTimeoutSeconds = 300
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
. (Join-Path $PSScriptRoot 'Common.ps1')
. (Join-Path $PSScriptRoot 'ReleaseSafety.ps1')
$repoRoot = Split-Path -Parent $PSScriptRoot
$outputDir = Resolve-RepoPath $repoRoot $OutputDirectory
Assert-SuiteWorkspacePath $repoRoot $outputDir
$version = Get-AppVersion $repoRoot
foreach ($tool in @($CompilerPath, $BaseAhk)) {
    if (-not (Test-Path -LiteralPath $tool -PathType Leaf)) { throw "Required build tool missing: $tool" }
}
$commit = Get-GitHeadCommit $repoRoot
$digest = Get-SuiteSourceDigest $repoRoot
$dirty = Test-GitWorkingTreeDirty $repoRoot
if (-not $SkipTests) {
    & (Join-Path $PSScriptRoot 'test_release_safety.ps1')
    & (Join-Path $PSScriptRoot 'test_user_data_backup.ps1')
    & (Join-Path $PSScriptRoot 'test_hangul_check.ps1')
    & (Join-Path $PSScriptRoot 'test_native_timeout.ps1')
    $check = Start-Process powershell.exe -ArgumentList @('-NoProfile', '-File', ('"' + (Join-Path $PSScriptRoot 'static-check.ps1') + '"')) -Wait -PassThru -WindowStyle Hidden
    if ($check.ExitCode -ne 0) { throw 'Static checks failed.' }
    # All test writes and GUI fixtures operate on this new isolated copy.
    $quality = Join-Path $repoRoot ('build\quality-' + [guid]::NewGuid().ToString('N'))
    Assert-SuiteWorkspacePath $repoRoot $quality
    New-Item -ItemType Directory -Path $quality | Out-Null
    # docs is copied because the schema fixture tables under docs\schema-examples are test
    # fixtures for test_csvstore / test_models, and SPEC.md is the data-contract reference.
    # installer is copied because test_i18n checks the settings.ini a first install writes
    # (setup.iss WriteFirstRunLanguage) against what the app reads.
    foreach ($name in @('src', 'tests', 'templates', 'assets', 'docs', 'installer', 'VERSION')) {
        Copy-Item -LiteralPath (Join-Path $repoRoot $name) -Destination (Join-Path $quality $name) -Recurse
    }
    # The test list is DISCOVERED, never written down here.
    #
    # It used to be a hard-coded array. The workbook cutover deleted
    # tests\test_manager_window.ahk and added six new files, and this list knew about
    # none of it: the build would have died on the missing file, and had it survived,
    # it would have shipped without running the new tests at all. A release build that
    # silently tests less than the developer does is worse than one that fails.
    #
    # Anything matching tests\test_*.ahk runs. Adding a test file is enough.
    $discovered = Get-ChildItem -LiteralPath (Join-Path $quality 'tests') -Filter 'test_*.ahk' |
        Sort-Object Name | ForEach-Object { 'tests\' + $_.Name }
    if ($discovered.Count -lt 1) { throw 'No test files were discovered; the quality copy is wrong.' }
    $testPaths = @('src\OutlookTemplate.ahk') + $discovered
    $failedTests = [Collections.Generic.List[string]]::new()
    Write-Host "Running $($testPaths.Count) AHK test files."
    foreach ($test in $testPaths) {
        Write-Host "Testing $test"
        try {
            $arguments = @('/ErrorStdOut=UTF-8', (Join-Path $quality $test))
            if ($test -eq 'src\OutlookTemplate.ahk') { $arguments += '--self-test' }
            $run = Invoke-NativeWithTimeout $BaseAhk $arguments $TestTimeoutSeconds
            $run.Lines | ForEach-Object { Write-Host "  $_" }

            # Incomplete output or runtime warnings invalidate an otherwise successful run.
            if ($run.TimedOut) { throw "Timed out after $TestTimeoutSeconds seconds." }
            if ($run.ExitCode -ne 0) { throw "Exit code $($run.ExitCode)." }
            if (-not $run.Drained) { throw 'Output was still held open after the test ended.' }
            $warned = @($run.Lines | Where-Object { $_ -match '==> Warning:' })
            if ($warned.Count -gt 0) { throw "AutoHotkey warnings: $($warned -join ([Environment]::NewLine))" }
        } catch {
            $message = "${test}: $($_.Exception.Message)"
            $failedTests.Add($message)
            Write-Host "[FAIL] $message"
        }
    }
    $passed = $testPaths.Count - $failedTests.Count
    Write-Host "AHK test files: $passed passed, $($failedTests.Count) failed, $($testPaths.Count) total."
    if ($failedTests.Count -gt 0) {
        $summary = $failedTests -join [Environment]::NewLine
        throw ("AHK validation failed. Test copy: $quality" + [Environment]::NewLine + $summary)
    }
}
New-Item -ItemType Directory -Path $outputDir -Force | Out-Null
$targetExe = Join-Path $outputDir "App08_OutlookTemplate_v$version.exe"
if (Test-Path -LiteralPath $targetExe) { throw 'Build destination already contains an executable; use a new build directory.' }
$null = Invoke-NativeChecked $CompilerPath @('/in', (Join-Path $repoRoot 'src\OutlookTemplate.ahk'), '/out', $targetExe, '/icon', (Join-Path $repoRoot 'assets\OutlookTemplate.ico'), '/base', $BaseAhk) 'Ahk2Exe compilation'
if (-not (Test-Path -LiteralPath $targetExe -PathType Leaf)) { throw 'Compiler did not produce the executable.' }
if ((Get-GitHeadCommit $repoRoot) -ne $commit -or (Get-SuiteSourceDigest $repoRoot) -ne $digest) { throw 'Source changed during the build.' }
$receipt = [ordered]@{
    version=$version; commit=$commit; sourceDigest=$digest; workingTreeDirty=$dirty; testsPassed=(-not [bool]$SkipTests)
    executableSha256=(Get-FileHash -LiteralPath $targetExe -Algorithm SHA256).Hash.ToLowerInvariant()
    compiledHealthCheck='pending-signature'
}
[IO.File]::WriteAllText((Join-Path $outputDir 'build-receipt.json'), ($receipt | ConvertTo-Json), [Text.UTF8Encoding]::new($false))
if (-not $SkipInstaller) {
    Write-Warning 'Unsigned development build only. Official installer creation takes place in sign.ps1 AFTER the application has been signed and tested.'
}
Write-Host "Unsigned application and test receipt prepared at $outputDir. Official installation/signing remain pending."
