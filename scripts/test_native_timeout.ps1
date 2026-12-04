# scripts/test_native_timeout.ps1 - Invoke-NativeWithTimeout (Common.ps1), which build.ps1 uses for
# every AHK test file. If the time limit stops working, a test that shows a dialog hangs the release
# build again (2026-11-22: hours, twice).
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Common.ps1')
$ps = (Get-Command powershell.exe).Source
$bad = 0
function Check([bool]$ok, [string]$what) { if (-not $ok) { $script:bad++; Write-Host "FAIL: $what" } }

# A process that runs too long is stopped, flagged, and its earlier output is kept
$t0 = Get-Date
$r = Invoke-NativeWithTimeout $ps @('-NoProfile', '-Command', 'Write-Output started; Start-Sleep -Seconds 60') 3
$secs = ((Get-Date) - $t0).TotalSeconds
Check $r.TimedOut 'a 60 s process was not flagged as timed out'
Check ($secs -lt 20) "the time limit did not stop the process (took $([int]$secs) s)"
Check ($r.ExitCode -ne 0) 'a timed-out run reported exit code 0'
Check ($r.Text -match 'started') 'output written before the time limit was lost'

# A normal run keeps its exit code, stdout and stderr
$r = Invoke-NativeWithTimeout $ps @('-NoProfile', '-Command', '[Console]::Out.WriteLine(''out line''); [Console]::Error.WriteLine(''err line''); exit 3') 60
Check (-not $r.TimedOut) 'a quick process was flagged as timed out'
Check ($r.ExitCode -eq 3) "exit code not kept (got $($r.ExitCode))"
Check (($r.Text -match 'out line') -and ($r.Text -match 'err line')) 'stdout or stderr was lost'

# An argument with spaces reaches the program as one argument
$echo = Join-Path ([IO.Path]::GetTempPath()) ('echo-arg-' + [guid]::NewGuid().ToString('N') + '.ps1')
[IO.File]::WriteAllText($echo, 'Write-Output ("[" + $args[0] + "]")')
try {
    $r = Invoke-NativeWithTimeout $ps @('-NoProfile', '-File', $echo, 'two words') 60
    Check ($r.Text -match '\[two words\]') "an argument with spaces was split: $($r.Text)"
} finally {
    Remove-Item -LiteralPath $echo -ErrorAction SilentlyContinue
}

if ($bad -gt 0) { throw "Invoke-NativeWithTimeout cases failed: $bad" }
Write-Host 'PASS: Invoke-NativeWithTimeout cases (3).'
