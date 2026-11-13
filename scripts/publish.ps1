[CmdletBinding(SupportsShouldProcess)]
param(
    [switch]$Publish,
    [switch]$Resume
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
. (Join-Path $PSScriptRoot 'Common.ps1')
. (Join-Path $PSScriptRoot 'ReleaseSafety.ps1')
$repoRoot = Split-Path -Parent $PSScriptRoot
Push-Location -LiteralPath $repoRoot
try {
    if ((Test-GitWorkingTreeDirty $repoRoot) -ne $false) { throw 'Publication requires reviewed clean committed source.' }
    $branch = Invoke-NativeChecked git @('branch','--show-current') 'Branch lookup' -Quiet
    if (($branch.StdOut -join '') -ne 'main') { throw 'Publish only from main.' }
    $version = Get-AppVersion $repoRoot
    $origin = Invoke-NativeChecked git @('remote','get-url','origin') 'Origin lookup' -Quiet
    if (($origin.StdOut -join '') -notmatch '^(https://github\.com/|git@github\.com:)KwangBeomPark/08_OutlookTemplate(?:\.git)?$') { throw 'Origin does not match the verified repository.' }
    $tag = "v$version"
    $commit = Get-GitHeadCommit $repoRoot
    if (-not $commit) { throw 'Cannot resolve HEAD.' }
    $remoteMain = Invoke-NativeChecked git @('ls-remote','origin','refs/heads/main') 'Remote main lookup' -Quiet
    if ($remoteMain.StdOut.Count -ne 1 -or $remoteMain.StdOut[0] -notmatch "^$commit\s+refs/heads/main$") { throw 'Push the reviewed source commit to origin/main before publication. This script never pushes.' }
    $digest = Get-SuiteSourceDigest $repoRoot
    $release = Join-Path $repoRoot 'release'
    $null = Assert-SuiteRelease $release $version $commit $digest -RequireClean
    $null = Invoke-NativeChecked gh @('auth','status') 'GitHub authentication' -Quiet
    $existing = Get-SuiteRemoteRelease 'KwangBeomPark/08_OutlookTemplate' $tag
    if ($existing) {
        if (-not $existing.draft) { throw 'This release already exists. Bump APP_VERSION instead of replacing it.' }
        if (-not $Resume) { throw 'A draft release already exists. Preserve it and review its verified assets, or specify -Resume to complete it.' }
    } else {
        if ($Resume) { throw 'Cannot resume release that does not exist.' }
    }
    $localTag = Invoke-NativeChecked git @('tag','--list',$tag) 'Local tag lookup' -Quiet
    $remoteTag = Invoke-NativeChecked git @('ls-remote','--tags','origin',"refs/tags/$tag", "refs/tags/$tag^{}") 'Remote tag lookup' -Quiet
    if ((-not $existing -or -not $existing.draft) -and ($localTag.StdOut.Count -or $remoteTag.StdOut.Count)) { throw 'The version tag already exists. Choose a new version rather than replacing it.' }
    $remoteTagCommit = $null
    foreach ($line in $remoteTag.StdOut) {
        if ($line -match "^([0-9a-f]{40})\s+refs/tags/$([regex]::Escape($tag))(\^\{\})?$") {
            if (-not $remoteTagCommit -or $Matches[2]) { $remoteTagCommit = $Matches[1] }
        }
    }
    if ($existing -and ($remoteTagCommit -and $remoteTagCommit -cne $commit)) { throw 'Existing tag points to another commit. Tags are never moved or deleted.' }
    if ($existing -and -not $remoteTagCommit -and $existing.target_commitish -cne $commit) { throw 'Resume requires an immutable tag at HEAD or an unpublished draft targeting the exact HEAD SHA. Preserve branch-targeted drafts for review; do not move tags.' }
    $assets = @(@(Get-SuiteArtifactNames $version) + @('build-manifest.json','SHA256SUMS.txt') | ForEach-Object { Join-Path $release $_ })
    $notes = Join-Path $repoRoot "docs\release-notes\v$version.md"
    if (-not (Test-Path -LiteralPath $notes -PathType Leaf)) { throw 'Reviewed release notes are missing.' }
    if ($existing) { $null = @(Get-SuiteMissingAssets $assets $existing.assets) }
    if (-not $PSCmdlet.ShouldProcess($tag, 'Create or resume the verified draft release')) { return }
    if (-not $existing) {
        $null = Invoke-NativeChecked gh (@('release','create',$tag) + $assets + @('--repo','KwangBeomPark/08_OutlookTemplate','--draft','--target',$commit,'--title',"Outlook Template $tag",'--notes-file',$notes)) 'Create immutable draft release'
    } else {
        $missing = @(Get-SuiteMissingAssets $assets $existing.assets)
        if ($missing.Count -gt 0) {
            $null = Invoke-NativeChecked gh (@('release','upload',$tag,'--repo','KwangBeomPark/08_OutlookTemplate') + $missing) 'Upload missing assets to existing draft'
        } else {
            Write-Host "All assets already match existing draft $tag."
        }
    }
    $remote = Get-SuiteRemoteRelease 'KwangBeomPark/08_OutlookTemplate' $tag
    if (-not $remote -or $remote.tag_name -ne $tag -or $remote.draft -ne $true -or $remote.prerelease -ne $false -or @(Get-SuiteMissingAssets $assets $remote.assets).Count -or @($remote.assets).Count -ne $assets.Count) { throw 'Draft verification failed. Preserve the draft and all local signed files for inspection.' }
    if ($Publish) {
        $null = Invoke-NativeChecked gh @('release','edit',$tag,'--repo','KwangBeomPark/08_OutlookTemplate','--draft=false','--latest') 'Publish verified draft'
        $published = Get-SuiteRemoteRelease 'KwangBeomPark/08_OutlookTemplate' $tag
        if (-not $published -or $published.tag_name -ne $tag -or $published.draft -ne $false -or $published.prerelease -ne $false -or @($published.assets).Count -ne $assets.Count -or @(Get-SuiteMissingAssets $assets $published.assets).Count) { throw 'Published release verification failed. Preserve the existing release for inspection.' }
        Write-Host "Published and verified: $tag."
    }
    else { Write-Host "Verified draft prepared: $tag. Complete native install/upgrade acceptance before publishing." }
} finally { Pop-Location }
