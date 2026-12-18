[CmdletBinding()]
param()
$ErrorActionPreference = 'Stop'
if ($PSVersionTable.PSEdition -eq 'Core') {
    & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $PSCommandPath
    if ($LASTEXITCODE -ne 0) { throw 'Windows PowerShell release orchestration tests failed.' }
    return
}
Set-StrictMode -Version Latest
$repo = Split-Path -Parent $PSScriptRoot
# The checkout directory can have a suffix or a user-selected name.
$project = '08_OutlookTemplate'
$repository = "KwangBeomPark/$project"
$isApp08 = $project.StartsWith('08_')
$fixture = Join-Path $repo ('build\publish-tests-' + [guid]::NewGuid().ToString('N'))
$scripts = Join-Path $fixture 'scripts'
$releasePath = Join-Path $fixture 'release'
New-Item -ItemType Directory -Path $scripts,$releasePath,(Join-Path $fixture 'docs\release-notes') -Force | Out-Null
$installer = if ($project.StartsWith('01_')) { 'App01_ClipOCR-Pro_Setup_v1.0.0.exe' } elseif ($project.StartsWith('02_')) { 'App02_SwiftDeck_Setup_v1.0.0.exe' } else { 'App08_OutlookTemplate-Setup_v1.0.0.exe' }
$manifest = @{ signed=$true; timestampType='rfc3161'; signerThumbprint=('a'*40); signerSubject='Fixture'; signerIssuer='Fixture'; artifacts=@(@{name=$installer}) }
[IO.File]::WriteAllText((Join-Path $releasePath $installer), 'installer-fixture')
[IO.File]::WriteAllText((Join-Path $releasePath 'build-manifest.json'), ($manifest | ConvertTo-Json -Depth 8))
[IO.File]::WriteAllText((Join-Path $releasePath 'SHA256SUMS.txt'), 'checksum-fixture')
[IO.File]::WriteAllText((Join-Path $fixture 'docs\release-notes\v1.0.0.md'), 'Fixture reviewed notes')
foreach ($entryPoint in @('publish.ps1', 'release.ps1')) {
    Copy-Item -LiteralPath (Join-Path $repo "scripts\$entryPoint") -Destination $scripts
}
$sign = @'
param($CertificateThumbprint, $SignToolPath, [switch]$VerifyOnly)
$global:PublishFixtureState.Mutations.Add('sign')
if ($global:PublishFixtureState.Scenario -eq 'pipeline-sign-failure') { throw 'Injected signing failure.' }
'@
[IO.File]::WriteAllText((Join-Path $scripts 'sign.ps1'), $sign, [Text.UTF8Encoding]::new($false))
# Execute the unchanged production publisher and asset comparer. Replace only external
# git/gh and local signing/provenance boundaries; no native command is invoked.
$helperPath = (Join-Path $repo 'scripts\ReleaseSafety.ps1').Replace("'", "''")
$helper = ". '$helperPath'`r`n" + @'
function Assert-SuiteRelease {
    param($Directory,$Version,$Commit,$SourceDigest,[switch]$RequireClean)
    if ($global:PublishFixtureState.Scenario -eq 'pipeline-stale-local') { throw 'Injected stale signed installer.' }
}
function Assert-SuiteOrigin { param($Directory,$Repository) }
function Get-SuiteSourceDigest { param($Directory) 'd' * 64 }
'@
[IO.File]::WriteAllText((Join-Path $scripts 'ReleaseSafety.ps1'), $helper, [Text.UTF8Encoding]::new($false))
$common = @'
function Get-AppVersion { param($Path) '1.0.0' }
function Resolve-RepoPath { param($Root,$Path) Join-Path $Root $Path }
function Test-GitWorkingTreeDirty { param($Root) $global:PublishFixtureState.Scenario -eq 'pipeline-dirty' }
function Get-GitHeadCommit { param($Root) 'c' * 40 }
function Get-BuildOutputPaths { param($Root) @{Manifest=(Join-Path $Root 'build-manifest.json'); Checksums=(Join-Path $Root 'SHA256SUMS.txt')} }
function New-MockAsset {
    param($Path)
    [pscustomobject]@{name=(Split-Path -Leaf $Path); size=(Get-Item -LiteralPath $Path).Length; digest=('sha256:' + (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()); state='uploaded'}
}
function Invoke-Native {
    param($File,$Arguments,[switch]$Quiet,[switch]$MergeStdErr)
    $s = $global:PublishFixtureState
    $lines = @()
    if ($File -eq 'git') {
        if ($Arguments[0] -eq 'branch') { $lines = @('main') }
        elseif ($Arguments[0] -eq 'remote') {
            $lines = @("https://github.com/$($s.Repository).git")
            if ($Arguments -contains '--push' -and $s.Scenario -eq 'pipeline-wrong-push-origin') {
                $lines += 'https://github.com/example/unexpected.git'
            }
        }
        elseif ($Arguments[0] -eq 'ls-remote' -and $Arguments -contains 'refs/heads/main') { $lines = @($s.RemoteMain + "`trefs/heads/main") }
        elseif ($Arguments[0] -eq 'ls-remote' -and $s.TagCommit) { $lines = @($s.TagCommit + "`trefs/tags/v1.0.0^{}") }
        elseif ($Arguments -contains 'push') {
            if ($s.Scenario -notlike 'pipeline-*') { throw 'Standalone publisher attempted a source push.' }
            if ($Arguments[-1] -cne (('c' * 40) + ':refs/heads/main')) { throw 'Push did not pin the signed commit.' }
            if ($Arguments -contains '--force' -or $Arguments -contains '--force-with-lease') { throw 'Push tried to force the branch.' }
            $s.Mutations.Add('push')
            if ($s.Scenario -eq 'pipeline-push-failure') { throw 'Injected push failure.' }
            $s.RemoteMain = 'c' * 40
        }
    } elseif ($File -eq 'gh') {
        if ($Arguments[0] -eq 'auth' -and $s.Scenario -in @('pipeline-auth-fallback','pipeline-no-credentials') -and $env:GH_TOKEN -ne 'mock-git-token') {
            return [pscustomobject]@{ExitCode=1; StdOut=@(); StdErr=@(); Text='Injected missing GitHub CLI login.'}
        }
        if ($Arguments[0] -eq 'api') { $lines = @('[' + $(if ($null -ne $s.Release) { '[' + ($s.Release | ConvertTo-Json -Depth 12 -Compress) + ']' } else { '[]' }) + ']') }
        elseif ($Arguments[0] -eq 'release') {
            $verb = $Arguments[1]
            if ($Arguments -notcontains '--repo') { throw 'Mutation has no explicit repository.' }
            $repoIndex = [Array]::IndexOf($Arguments, '--repo') + 1
            if ($Arguments[$repoIndex] -notin @($s.Repository, "github.com/$($s.Repository)")) { throw 'Mutation targets another repository.' }
            $s.Mutations.Add($verb)
            if ($verb -eq 'upload' -and $s.Scenario -eq 'upload-failure') { throw 'Injected transfer failure.' }
            if ($verb -eq 'create') {
                if ($Arguments -notcontains '--draft') { throw 'Create exposed an unverified public release.' }
                $paths = @($Arguments | Where-Object { (Test-Path -LiteralPath $_ -PathType Leaf) -and [IO.Path]::GetExtension($_) -in @('.exe','.json','.txt') })
                $s.Release = [pscustomobject]@{tag_name='v1.0.0'; target_commitish=('c'*40); draft=$true; prerelease=$false; assets=@($paths | ForEach-Object { New-MockAsset $_ })}
                if ($s.Scenario -eq 'create-failure') { $s.Release.assets=@($s.Release.assets[0..1]); throw 'Injected partial-create failure.' }
                if ($s.Scenario -eq 'pending-after-create') { $s.Release.assets[0].state='pending' }
            } elseif ($verb -eq 'upload') {
                foreach ($path in @($Arguments | Where-Object { (Test-Path -LiteralPath $_ -PathType Leaf) -and [IO.Path]::GetExtension($_) -in @('.exe','.json','.txt') })) { $s.Release.assets += (New-MockAsset $path) }
            } elseif ($verb -eq 'edit') {
                if ($Arguments -notcontains '--draft=false' -or $Arguments -notcontains '--latest') { throw 'Publication flags missing.' }
                $s.Release.draft=$false
                if ($s.Scenario -eq 'post-public-conflict') { $s.Release.assets[0].digest='sha256:' + ('f'*64) }
            } else { throw "Unexpected mutation $verb" }
        }
    } else { throw "Unexpected native command $File" }
    [pscustomobject]@{ExitCode=0; StdOut=@($lines); StdErr=@(); Text=($lines -join "`n")}
}
function Invoke-NativeChecked {
    param($File,$Arguments,$Description,[switch]$Quiet,$FailureHint)
    $result = Invoke-Native $File $Arguments
    if ($result.ExitCode -ne 0) { throw $result.Text }
    $result
}
function git {
    if ($args -notcontains 'credential' -or $args -notcontains 'fill') { throw 'Unexpected direct Git command.' }
    if ($global:PublishFixtureState.Scenario -eq 'pipeline-auth-fallback') { 'password=mock-git-token' }
}
function Invoke-Git { param($Root,$Arguments,[switch]$Checked) Invoke-Native git $Arguments }
'@
[IO.File]::WriteAllText((Join-Path $scripts 'Common.ps1'), $common, [Text.UTF8Encoding]::new($false))
. (Join-Path $scripts 'Common.ps1')
$passed = 0
function Check($Condition,$Message) { if (-not $Condition) { throw $Message }; $script:passed++ }
$names = @($installer,'build-manifest.json','SHA256SUMS.txt')
foreach ($scenario in @('new-public','new-draft','new-whatif','resume-complete','resume-whatif','resume-missing','resume-missing-whatif','public-existing','wrong-tag','wrong-draft-target','branch-draft-target','no-tag-exact-target','remote-extra','remote-duplicate','remote-pending','remote-size','remote-digest','draft-prerelease','create-failure','upload-failure','pending-after-create','post-public-conflict')) {
    $isNew = $scenario -in @('new-public','new-draft','new-whatif','create-failure','pending-after-create')
    $remote = if ($isNew) { $null } else { [pscustomobject]@{tag_name='v1.0.0'; target_commitish=('c'*40); draft=$true; prerelease=$false; assets=@($names | ForEach-Object { New-MockAsset (Join-Path $releasePath $_) })} }
    $global:PublishFixtureState = [pscustomobject]@{Repository=$repository; Scenario=$scenario; Release=$remote; RemoteMain=('c'*40); TagCommit=$(if($isNew){$null}else{'c'*40}); Mutations=[Collections.Generic.List[string]]::new()}
    if ($scenario -in @('resume-missing','resume-missing-whatif','upload-failure')) { $remote.assets=@($remote.assets[0..1]) }
    if ($scenario -eq 'public-existing') { $remote.draft=$false }
    if ($scenario -eq 'wrong-tag') { $global:PublishFixtureState.TagCommit='f'*40 }
    if ($scenario -in @('wrong-draft-target','branch-draft-target','no-tag-exact-target')) { $global:PublishFixtureState.TagCommit=$null }
    if ($scenario -eq 'wrong-draft-target') { $remote.target_commitish='f'*40 }
    if ($scenario -eq 'branch-draft-target') { $remote.target_commitish='main' }
    if ($scenario -eq 'remote-extra') { $remote.assets += [pscustomobject]@{name='unexpected.zip';state='uploaded'} }
    if ($scenario -eq 'remote-duplicate') { $remote.assets += $remote.assets[0] }
    if ($scenario -eq 'remote-pending') { $remote.assets[0].state='pending' }
    if ($scenario -eq 'remote-size') { $remote.assets[0].size++ }
    if ($scenario -eq 'remote-digest') { $remote.assets[0].digest='sha256:' + ('f'*64) }
    if ($scenario -eq 'draft-prerelease') { $remote.prerelease=$true }
    $options = @{Confirm=$false}
    if (-not $isNew) { $options.Resume=$true }
    if ($scenario -like '*whatif') { $options.WhatIf=$true }
    if ($isApp08) { if ($scenario -ne 'new-draft') { $options.Publish=$true } } elseif ($scenario -eq 'new-draft') { $options.Draft=$true }
    $failed = $false
    try { & (Join-Path $scripts 'publish.ps1') @options | Out-Null } catch { $failed=$true; Write-Host "$scenario rejected: $($_.Exception.Message)" }
    $expectFailure = $scenario -in @('public-existing','wrong-tag','wrong-draft-target','branch-draft-target','remote-extra','remote-duplicate','remote-pending','remote-size','remote-digest','draft-prerelease','create-failure','upload-failure','pending-after-create','post-public-conflict')
    Check ($failed -eq $expectFailure) "Unexpected result in $scenario (failed=$failed)"
    $mutations = $global:PublishFixtureState.Mutations
    if ($scenario -like '*whatif' -or ($expectFailure -and $scenario -notin @('create-failure','upload-failure','pending-after-create','post-public-conflict'))) { Check ($mutations.Count -eq 0) "Mutation during rejected/WhatIf scenario $scenario : $mutations" }
    elseif ($scenario -eq 'new-draft') { Check (($mutations -join ',') -eq 'create' -and $global:PublishFixtureState.Release.draft) 'Draft-only request published' }
    elseif ($scenario -in @('create-failure','upload-failure','pending-after-create')) { Check ($mutations -notcontains 'edit') "Transfer failure published $scenario"; if ($scenario -eq 'create-failure') { Check ($global:PublishFixtureState.Release.draft -and @($global:PublishFixtureState.Release.assets).Count -eq 2) 'Partial draft was not preserved' } }
    elseif (-not $expectFailure) { Check ($mutations -contains 'edit' -and @($global:PublishFixtureState.Release.assets).Count -eq 3 -and -not $global:PublishFixtureState.Release.draft) "Valid scenario did not publish exact set: $scenario" }
    if ($scenario -eq 'resume-missing') { Check (($mutations -join ',') -eq 'upload,edit') 'Resume did not upload only missing assets before publication' }
}
$pipelineCases = @{
    'pipeline-new'               = @{ Expected = 'sign,push,create,edit'; Build = $true }
    'pipeline-resume'            = @{ Expected = 'upload,edit'; Resume = $true }
    'pipeline-auth-fallback'     = @{ Expected = 'push,create,edit' }
    'pipeline-no-credentials'    = @{ Expected = ''; Failure = 'GitHub authentication failed' }
    'pipeline-sign-failure'      = @{ Expected = 'sign'; Build = $true; Failure = 'Injected signing failure' }
    'pipeline-push-failure'      = @{ Expected = 'push'; Failure = 'Injected push failure' }
    'pipeline-wrong-push-origin' = @{ Expected = ''; Failure = 'Origin fetch and push URLs' }
    'pipeline-stale-local'       = @{ Expected = ''; Failure = 'Injected stale signed installer' }
    'pipeline-dirty'             = @{ Expected = ''; Failure = 'Commit the reviewed source changes' }
    'pipeline-public'            = @{ Expected = ''; Failure = 'already public'; Public = $true }
}
$previousFixtureToken = $env:GH_TOKEN
$previousFixturePrompt = $env:GIT_TERMINAL_PROMPT
try {
    foreach ($scenario in $pipelineCases.Keys) {
        $case = $pipelineCases[$scenario]
        $env:GH_TOKEN = 'existing-fixture-token'
        $env:GIT_TERMINAL_PROMPT = '1'
        $manifest['version'] = if ($case['Build']) { '0.9.9' } else { '1.0.0' }
        [IO.File]::WriteAllText((Join-Path $releasePath 'build-manifest.json'), ($manifest | ConvertTo-Json -Depth 8))
        $remote = $null
        if ($case['Resume'] -or $case['Public']) {
            $remote = [pscustomobject]@{tag_name='v1.0.0'; target_commitish=('c'*40); draft=(-not $case['Public'])
                prerelease=$false; assets=@($names | ForEach-Object { New-MockAsset (Join-Path $releasePath $_) })}
            if ($case['Resume']) { $remote.assets = @($remote.assets[0..1]) }
        }
        $global:PublishFixtureState = [pscustomobject]@{Repository=$repository; Scenario=$scenario; Release=$remote
            RemoteMain=$(if ($case['Resume']) { 'c'*40 } else { 'a'*40 }); TagCommit=$null
            Mutations=[Collections.Generic.List[string]]::new()}
        $failure = ''
        try { & (Join-Path $scripts 'release.ps1') -Publish | Out-Null } catch { $failure = $_.Exception.Message }
        if ($case['Failure']) { Check ($failure -like "*$($case['Failure'])*") "$scenario returned an unexpected error: $failure" }
        else { Check (-not $failure) "$scenario did not publish: $failure" }
        $mutations = $global:PublishFixtureState.Mutations -join ','
        Check ($mutations -ceq $case['Expected']) "$scenario performed unexpected operations: $mutations"
        Check ($env:GH_TOKEN -ceq 'existing-fixture-token' -and $env:GIT_TERMINAL_PROMPT -eq '1') "$scenario altered caller credentials or prompts"
    }
} finally {
    $env:GH_TOKEN = $previousFixtureToken
    $env:GIT_TERMINAL_PROMPT = $previousFixturePrompt
    Remove-Variable -Name PublishFixtureState -Scope Global
}
Write-Host "PASS: $passed release and publisher orchestration checks (mock git/gh/signature boundaries; no network, signing, installation or publication). Fixture retained: $fixture"
