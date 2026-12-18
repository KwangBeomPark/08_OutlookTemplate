[CmdletBinding()]
param(
    [string]$CertificateThumbprint = 'E9C72CF5090840A1805296525D56BE680622A7FD',
    [string]$SignToolPath = $env:SIGNTOOL_PATH,
    [switch]$SkipTests,
    [switch]$VerifyOnly,
    [switch]$Publish
)
$ErrorActionPreference = 'Stop'
if ($SkipTests) { throw 'Official releases cannot skip tests.' }
if ($Publish -and $VerifyOnly) { throw 'Choose either -Publish or -VerifyOnly.' }

# Use the same Windows PowerShell sorting rules for source digests as the signing callback.
if ($PSVersionTable.PSEdition -eq 'Core') {
    $options = @('-CertificateThumbprint', $CertificateThumbprint)
    if ($SignToolPath) { $options += @('-SignToolPath', $SignToolPath) }
    if ($Publish) { $options += '-Publish' }
    if ($VerifyOnly) { $options += '-VerifyOnly' }
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $PSCommandPath @options
    if ($LASTEXITCODE -ne 0) { throw "Windows PowerShell release command failed with exit code $LASTEXITCODE." }
    return
}

$sign = Join-Path $PSScriptRoot 'sign.ps1'
if (-not $Publish) {
    & $sign -CertificateThumbprint $CertificateThumbprint -SignToolPath $SignToolPath -VerifyOnly:$VerifyOnly
    return
}

Set-StrictMode -Version Latest
. (Join-Path $PSScriptRoot 'Common.ps1')
. (Join-Path $PSScriptRoot 'ReleaseSafety.ps1')
$repoRoot = Split-Path -Parent $PSScriptRoot
$repository = 'KwangBeomPark/08_OutlookTemplate'
$originPattern = '^(https://github\.com/|git@github\.com:)KwangBeomPark/08_OutlookTemplate(?:\.git)?$'
$previousToken = $env:GH_TOKEN
$previousGitPrompt = $env:GIT_TERMINAL_PROMPT

Push-Location -LiteralPath $repoRoot
try {
    if ((Test-GitWorkingTreeDirty $repoRoot) -ne $false) { throw 'Commit the reviewed source changes before release.' }
    $branch = Invoke-NativeChecked git @('branch', '--show-current') 'Branch lookup' -Quiet
    if (($branch.StdOut -join '') -ne 'main') { throw 'Publish only from main.' }
    $origin = Invoke-NativeChecked git @('remote', 'get-url', 'origin') 'Origin lookup' -Quiet
    $pushOrigin = Invoke-NativeChecked git @('remote', 'get-url', '--push', '--all', 'origin') 'Push origin lookup' -Quiet
    if ($origin.StdOut.Count -ne 1 -or $origin.StdOut[0] -notmatch $originPattern -or
        $pushOrigin.StdOut.Count -ne 1 -or $pushOrigin.StdOut[0] -notmatch $originPattern) {
        throw 'Origin fetch and push URLs must both refer to the OutlookTemplate GitHub repository.'
    }
    $version = Get-AppVersion $repoRoot
    $tag = "v$version"
    $commit = Get-GitHeadCommit $repoRoot
    if (-not $commit) { throw 'Cannot resolve HEAD.' }
    if (-not (Test-Path -LiteralPath (Join-Path $repoRoot "docs\release-notes\$tag.md") -PathType Leaf)) {
        throw "Reviewed release notes are missing for $tag."
    }

    $env:GIT_TERMINAL_PROMPT = '0'
    $authentication = Invoke-Native gh @('auth', 'status', '--hostname', 'github.com')
    if ($authentication.ExitCode -ne 0) {
        # Git credential output can contain a password. Keep it out of the console and logs.
        $previousErrorPreference = $ErrorActionPreference
        $ErrorActionPreference = 'Continue'
        try {
            $savedCredential = @("url=https://github.com/$repository.git", '') |
                & git -c credential.interactive=never credential fill 2>$null
        } finally {
            $ErrorActionPreference = $previousErrorPreference
        }
        $passwordLine = $savedCredential | Where-Object { $_ -match '^password=\S' } | Select-Object -First 1
        if (-not $passwordLine) { throw 'GitHub authentication failed. Run from a PowerShell session with an existing Git or GitHub CLI login.' }
        $env:GH_TOKEN = $passwordLine.Substring(9)
        $savedCredential = $null
        $passwordLine = $null
        $null = Invoke-NativeChecked gh @('auth', 'status', '--hostname', 'github.com') 'GitHub authentication' -Quiet
    }

    $remoteRelease = Get-SuiteRemoteRelease $repository $tag
    if ($remoteRelease -and -not $remoteRelease.draft) {
        throw "$tag is already public. Set the next version before building another release."
    }
    $remoteMain = Invoke-NativeChecked git @('ls-remote', 'origin', 'refs/heads/main') 'Remote main lookup' -Quiet
    if ($remoteMain.StdOut.Count -ne 1 -or $remoteMain.StdOut[0] -notmatch '^([0-9a-f]{40})\s+refs/heads/main$') {
        throw 'Cannot resolve origin/main.'
    }
    $needsPush = $Matches[1] -ne $commit
    if ($needsPush) {
        $null = Invoke-NativeChecked git @('merge-base', '--is-ancestor', $Matches[1], $commit) 'Fast-forward check' -Quiet -FailureHint 'Update local main from origin before releasing.'
    }

    $release = Join-Path $repoRoot 'release'
    $manifestPath = Join-Path $release 'build-manifest.json'
    $reuseSignedBuild = $false
    if (Test-Path -LiteralPath $manifestPath -PathType Leaf) {
        $manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
        $reuseSignedBuild = $manifest.version -eq $version
    }
    if (-not $reuseSignedBuild) {
        & $sign -CertificateThumbprint $CertificateThumbprint -SignToolPath $SignToolPath
    }
    $null = Assert-SuiteRelease $release $version $commit (Get-SuiteSourceDigest $repoRoot) -RequireClean
    if ((Get-GitHeadCommit $repoRoot) -ne $commit -or (Test-GitWorkingTreeDirty $repoRoot) -ne $false) {
        throw 'Source changed before publication.'
    }
    if ($needsPush) {
        $gitOptions = @()
        if ($pushOrigin.StdOut[0] -like 'https://*') {
            # Reuse the authenticated CLI for this push without changing Git configuration.
            $gitOptions += @('-c', 'credential.helper=', '-c', 'credential.helper=!gh auth git-credential')
        }
        $null = Invoke-NativeChecked git ($gitOptions + @('push', 'origin', "${commit}:refs/heads/main")) 'Push verified commit'
    }
    & (Join-Path $PSScriptRoot 'publish.ps1') -Publish -Resume:([bool]$remoteRelease)
} finally {
    $env:GH_TOKEN = $previousToken
    $env:GIT_TERMINAL_PROMPT = $previousGitPrompt
    Pop-Location
}
