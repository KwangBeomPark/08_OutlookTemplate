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
    Write-Host ("Running " + ($discovered.Count + 1) + " AHK test files.")
    foreach ($test in (@('src\OutlookTemplate.ahk') + $discovered)) {
        $arguments = @('/ErrorStdOut=UTF-8', (Join-Path $quality $test))
        if ($test -eq 'src\OutlookTemplate.ahk') { $arguments += '--self-test' }
        # Each file gets a time limit: an error or message dialog in an unattended run waits forever
        # (it happened twice on 2026-11-22). Fail the build instead, and say why.
        $run = Invoke-NativeWithTimeout $BaseAhk $arguments $TestTimeoutSeconds
        $run.Lines | ForEach-Object { Write-Host "  $_" }
        if ($run.TimedOut) {
            throw "AHK test $test did not finish within $TestTimeoutSeconds s and was stopped. A dialog was probably waiting for a click (a MsgBox without an injected Notify/Confirm, or an AutoHotkey error window)."
        }
        if ($run.ExitCode -ne 0) { throw "AHK test $test failed with exit code $($run.ExitCode). $($run.Text)" }
        # Output still open after the test ended (a child process kept it): what came later - a warning,
        # a failure line - was not read. Do not count that as a pass.
        if (-not $run.Drained) { throw "AHK test $test ended but its output was still held open by another process; the result cannot be trusted." }
        # TestHarness routes #Warn to stdout instead of a modal dialog. A warning there is
        # almost always a missing #Include, which used to block the build on a dialog box
        # until someone clicked it. Fail on it instead of letting it scroll past.
        $warned = $run.Lines | Where-Object { $_ -match '==> Warning:' }
        if ($warned) { throw "AHK test $test produced warnings:`n$($warned -join "`n")" }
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
