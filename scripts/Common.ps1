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
function Invoke-NativeWithTimeout {
    param(
        [Parameter(Mandatory = $true)][string]$FilePath,
        [string[]]$Arguments = @(),
        [Parameter(Mandatory = $true)][int]$TimeoutSeconds
    )
    $quoted = foreach ($a in $Arguments) {
        if ($a -match '[\s"]') { '"' + ($a -replace '"', '\"') + '"' } else { $a }
    }
    $psi = [Diagnostics.ProcessStartInfo]::new($FilePath, ($quoted -join ' '))
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.StandardOutputEncoding = [Text.UTF8Encoding]::new($false)
    $psi.StandardErrorEncoding = [Text.UTF8Encoding]::new($false)
    $proc = [Diagnostics.Process]::Start($psi)
    $outTask = $proc.StandardOutput.ReadToEndAsync()
    $errTask = $proc.StandardError.ReadToEndAsync()
    $timedOut = -not $proc.WaitForExit($TimeoutSeconds * 1000)
    if ($timedOut) {
        & taskkill.exe /PID $proc.Id /T /F 2>&1 | Out-Null
        $null = $proc.WaitForExit(10000)
    } else {
        $proc.WaitForExit()      # flush the redirected streams
    }
    $all = @((($outTask.Result + "`n" + $errTask.Result) -split "`r?`n") | ForEach-Object { $_.Trim() } | Where-Object { $_ })
    return [pscustomobject]@{
        ExitCode = $(if ($timedOut) { -1 } else { $proc.ExitCode })
        TimedOut = $timedOut
        Lines    = $all
        Text     = ($all -join "`n")
    }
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
