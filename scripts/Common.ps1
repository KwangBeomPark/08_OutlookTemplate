# scripts/Common.ps1 - Shared helpers for OutlookTemplate (App08) scripts.
# Dot-source with: . (Join-Path $PSScriptRoot "Common.ps1")

function Invoke-Native {
    param(
        [Parameter(Mandatory = $true)][string]$FilePath,
        [string[]]$Arguments = @(),
        [switch]$MergeStdErr
    )

    if (-not (Get-Command $FilePath -ErrorAction SilentlyContinue)) {
        throw "Executable not found: $FilePath"
    }
    $previousPreference = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    $previousEncoding = $null
    try {
        $previousEncoding = [Console]::OutputEncoding
        [Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
    } catch {
        $previousEncoding = $null
    }
    try {
        $stdout = [Collections.Generic.List[string]]::new()
        $stderr = [Collections.Generic.List[string]]::new()
        $all = [Collections.Generic.List[string]]::new()
        $global:LASTEXITCODE = 0
        & $FilePath @Arguments 2>&1 | ForEach-Object {
            $text = ([string]$_).Trim()
            if (-not $text) {
                return
            }
            $all.Add($text)
            if ($_ -is [Management.Automation.ErrorRecord]) {
                $stderr.Add($text)
            } else {
                $stdout.Add($text)
            }
        }
        $exitCode = $LASTEXITCODE
    } finally {
        if ($null -ne $previousEncoding) {
            try { [Console]::OutputEncoding = $previousEncoding } catch { }
        }
        $ErrorActionPreference = $previousPreference
    }
    $lines = if ($MergeStdErr) { $all.ToArray() } else { $stdout.ToArray() }
    return [pscustomobject]@{
        ExitCode = $exitCode
        StdOut   = $stdout.ToArray()
        StdErr   = $stderr.ToArray()
        Lines    = @($lines)
        Text     = (@($lines) -join "`n")
    }
}

# Same result shape as Invoke-Native (stdout and stderr merged), but the process gets a time limit.
# A GUI program (AutoHotkey) that shows a modal dialog waits for a click that never comes in an
# unattended run - a test once hung for hours on such a dialog, and a release build would hang the
# same way. On timeout the whole process tree is killed and TimedOut is true.
#
# The process is started with Process.Start (it owns its handle from the start, so ExitCode is never
# lost - Start-Process can lose it when the program exits very fast, PowerShell issue 20400). Both
# pipes are copied asynchronously into memory buffers. The wait is on the PROCESS, never on the pipes:
# a child that inherited the pipes keeps them open after the parent exits, so after the exit we give
# the copies at most PipeDrainSeconds and then take what has arrived.
function Invoke-NativeWithTimeout {
    param(
        [Parameter(Mandatory = $true)][string]$FilePath,
        [string[]]$Arguments = @(),
        [Parameter(Mandatory = $true)][int]$TimeoutSeconds,
        [int]$PipeDrainSeconds = 5
    )
    if ($TimeoutSeconds -lt 1) { throw "TimeoutSeconds must be at least 1 (got $TimeoutSeconds)." }
    $argLine = (@($Arguments) | ForEach-Object { ConvertTo-WindowsArgument $_ }) -join ' '
    $psi = [Diagnostics.ProcessStartInfo]::new($FilePath, $argLine)
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $proc = [Diagnostics.Process]::Start($psi)
    $outBuf = [IO.MemoryStream]::new()
    $errBuf = [IO.MemoryStream]::new()
    $copies = @($proc.StandardOutput.BaseStream.CopyToAsync($outBuf), $proc.StandardError.BaseStream.CopyToAsync($errBuf))
    $timedOut = -not $proc.WaitForExit($TimeoutSeconds * 1000)
    if ($timedOut) {
        $previous = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'      # a taskkill error must not hide the timeout itself
        try { & taskkill.exe /PID $proc.Id /T /F 2>&1 | Out-Null } catch { }
        try { if (-not $proc.HasExited) { $proc.Kill() } } catch { }
        $ErrorActionPreference = $previous
        $null = $proc.WaitForExit(10000)
    }
    $drained = [Threading.Tasks.Task]::WaitAll([Threading.Tasks.Task[]]$copies, $PipeDrainSeconds * 1000)
    if ($drained) {
        foreach ($c in $copies) {
            if ($c.IsFaulted) { throw "Could not read the output of ${FilePath}: $($c.Exception.InnerException.Message)" }
        }
    } else {
        # A child still holds the pipes. Close our ends so the copies STOP (no more writes into the
        # buffers while we read them, no growth after we return); the caller sees Drained = false.
        try { $proc.StandardOutput.Close() } catch { }
        try { $proc.StandardError.Close() } catch { }
        try { $null = [Threading.Tasks.Task]::WaitAll([Threading.Tasks.Task[]]$copies, 2000) } catch { }
    }
    $utf8 = [Text.UTF8Encoding]::new($false)
    $text = $utf8.GetString($outBuf.ToArray()) + "`n" + $utf8.GetString($errBuf.ToArray())
    $all = @(($text -split "`r?`n") | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    return [pscustomobject]@{
        ExitCode = $(if ($timedOut) { -1 } else { $proc.ExitCode })
        TimedOut = $timedOut
        Drained  = $drained
        Lines    = $all
        Text     = ($all -join "`n")
    }
}

# One argument for a Windows command line (CommandLineToArgvW rules): quote when it has spaces,
# tabs or quotes; backslashes before a quote - and at the end of a quoted argument - are doubled,
# so "D:\Shared Folder\" stays one argument instead of eating the next one.
function ConvertTo-WindowsArgument([string]$Value) {
    if ($Value -ne '' -and $Value -notmatch '[\s"]') { return $Value }
    $sb = [Text.StringBuilder]::new('"')
    $slashes = 0
    foreach ($c in $Value.ToCharArray()) {
        if ($c -eq '\') { $slashes++; continue }
        if ($c -eq '"') { [void]$sb.Append('\', 2 * $slashes + 1) } elseif ($slashes) { [void]$sb.Append('\', $slashes) }
        $slashes = 0
        [void]$sb.Append($c)
    }
    if ($slashes) { [void]$sb.Append('\', 2 * $slashes) }
    return $sb.Append('"').ToString()
}

function Invoke-Git {
    param(
        [Parameter(Mandatory = $true)][string]$RepoRoot,
        [Parameter(Mandatory = $true)][string[]]$Arguments,
        [switch]$Checked
    )
    $git = Get-Command git.exe -ErrorAction SilentlyContinue
    if (-not $git) {
        throw "git.exe is not available on PATH."
    }
    $result = Invoke-Native $git.Source (@('-C', $RepoRoot) + $Arguments) -MergeStdErr
    if ($Checked -and $result.ExitCode -ne 0) {
        throw "git $(@($Arguments) -join ' ') failed (code $($result.ExitCode)):`n$($result.Text)"
    }
    return $result
}

function Resolve-RepoPath {
    param(
        [Parameter(Mandatory = $true)][string]$RepoRoot,
        [Parameter(Mandatory = $true)][string]$Path
    )
    if ([System.IO.Path]::IsPathRooted($Path)) {
        return [System.IO.Path]::GetFullPath($Path)
    }
    return [System.IO.Path]::GetFullPath((Join-Path $RepoRoot $Path))
}

function Get-AppVersion {
    param([string]$RepoRoot)
    $versionFile = Join-Path $RepoRoot "VERSION"
    if (-not (Test-Path -LiteralPath $versionFile)) {
        throw "VERSION file not found: $versionFile"
    }
    $raw = (Get-Content -LiteralPath $versionFile -Raw).Trim()
    if ($raw -notmatch '^\d+\.\d+\.\d+$') {
        throw "Invalid version format in VERSION file: '$raw'"
    }
    return $raw
}

function ConvertTo-CertificateThumbprint {
    param([Parameter(Mandatory = $true)][string]$InputThumbprint)
    $normalized = ($InputThumbprint -replace '[^0-9A-Fa-f]', '').ToUpperInvariant()
    if ($normalized.Length -ne 40) {
        throw "A 40-character SHA-1 certificate thumbprint is required. Received '$InputThumbprint'."
    }
    return $normalized
}

function Invoke-NativeChecked {
    param(
        [Parameter(Mandatory = $true)][string]$FilePath,
        [string[]]$Arguments = @(),
        [string]$Description = "Command",
        [string]$FailureHint = "",
        [switch]$Quiet
    )

    $result = Invoke-Native $FilePath $Arguments -MergeStdErr
    if (-not $Quiet) {
        $result.Lines | ForEach-Object { Write-Host "  $_" }
    }
    if ($result.ExitCode -ne 0) {
        $message = "$Description failed with exit code $($result.ExitCode). $($result.Text)"
        if ($FailureHint) {
            $message = "$message $FailureHint"
        }
        throw $message
    }
    return $result
}


function Test-GitAvailable { [bool](Get-Command git.exe -ErrorAction SilentlyContinue) }

function Get-GitHeadCommit {
    param([Parameter(Mandatory = $true)][string]$RepoRoot)

    if (-not (Test-GitAvailable)) {
        return $null
    }
    $query = Invoke-Git $RepoRoot @("rev-parse", "HEAD")
    if ($query.ExitCode -ne 0 -or $query.StdOut.Count -eq 0 -or $query.StdOut[0] -notmatch '^[0-9a-f]{40}$') {
        return $null
    }
    return $query.StdOut[0]
}

# $true when the working tree has uncommitted changes, $false when clean, $null when unknown.
function Test-GitWorkingTreeDirty {
    param([Parameter(Mandatory = $true)][string]$RepoRoot)

    if (-not (Test-GitAvailable)) {
        return $null
    }
    $query = Invoke-Git $RepoRoot @("status", "--porcelain")
    if ($query.ExitCode -ne 0) {
        return $null
    }
    return ($query.StdOut.Count -gt 0)
}

# Full path of the working tree that contains $RepoRoot; throws (with git's message) when git cannot
# answer, so "not a git repository" and a broken repository are both reported, never guessed.
