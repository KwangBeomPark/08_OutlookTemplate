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

# A child process that outlives the parent does not stretch the wait (pipes used to keep it open)
$t0 = Get-Date
$r = Invoke-NativeWithTimeout $ps @('-NoProfile', '-Command', 'Start-Process powershell.exe -ArgumentList ''-NoProfile'',''-Command'',''Start-Sleep 20'' -WindowStyle Hidden; Write-Output parent-done') 15
$secs = ((Get-Date) - $t0).TotalSeconds
Check (-not $r.TimedOut) 'a parent that finished was flagged as timed out'
Check ($secs -lt 12) "a lingering child stretched the wait to $([int]$secs) s"
Check ($r.Text -match 'parent-done') 'the parent output was lost'

# A child that inherits the pipes and keeps them open: the run returns, and says it is not complete
# (build.ps1 fails on Drained = false - later output such as a warning would not have been read)
$t0 = Get-Date
#   (ping inherits the pipes from cmd and keeps writing to them for about 15 s after cmd has exited)
$r = Invoke-NativeWithTimeout 'cmd.exe' @('/c', 'echo', 'parent', '&', 'start', '/b', 'ping', '-n', '15', '127.0.0.1') 30 -PipeDrainSeconds 2
$secs = ((Get-Date) - $t0).TotalSeconds
Check (-not $r.TimedOut) 'a parent that finished was flagged as timed out (inherited pipes)'
Check ($secs -lt 10) "a child holding the pipes stretched the wait to $([int]$secs) s"
Check (-not $r.Drained) 'output held open by a child was reported as complete'
Check ($r.Text -match 'parent') 'the parent output was lost (inherited pipes)'

# Arguments ending in a backslash, with quotes, or empty stay separate
$echo2 = Join-Path ([IO.Path]::GetTempPath()) ('echo-args-' + [guid]::NewGuid().ToString('N') + '.ps1')
[IO.File]::WriteAllText($echo2, '$args | ForEach-Object { Write-Output ("<" + $_ + ">") }')
try {
    $r = Invoke-NativeWithTimeout $ps @('-NoProfile', '-File', $echo2, 'D:\Shared Folder\', 'next', 'say "hi"', 'plain') 60
    $got = @($r.Lines)
    Check ($got.Count -eq 4) "arguments were merged or split: $($got -join ' ')"
    Check (($got -join '|') -eq '<D:\Shared Folder\>|<next>|<say "hi">|<plain>') "arguments changed: $($got -join '|')"
} finally {
    Remove-Item -LiteralPath $echo2 -ErrorAction SilentlyContinue
}

# A program that exits at once still reports its exit code (Start-Process could lose it)
$codes = foreach ($i in 1..5) { (Invoke-NativeWithTimeout $ps @('-NoProfile', '-Command', 'exit 7') 30).ExitCode }
Check (@($codes | Where-Object { $_ -ne 7 }).Count -eq 0) "a fast exit lost its exit code: $($codes -join ',')"

# A time limit below 1 s is refused before anything starts
$threw = $false
try { $null = Invoke-NativeWithTimeout $ps @('-NoProfile', '-Command', 'exit 0') 0 } catch { $threw = $true }
Check $threw 'a zero time limit was accepted'

# The timeout is still reported when the kill step itself fails (Stop preference, process already gone)
$ErrorActionPreference = 'Stop'
$r = Invoke-NativeWithTimeout $ps @('-NoProfile', '-Command', 'Start-Sleep -Seconds 30') 2
Check $r.TimedOut 'timeout not reported under ErrorActionPreference Stop'

if ($bad -gt 0) { throw "Invoke-NativeWithTimeout cases failed: $bad" }
Write-Host 'PASS: Invoke-NativeWithTimeout cases (9).'
