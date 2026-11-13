param()
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
. (Join-Path $PSScriptRoot 'Common.ps1')
. (Join-Path $PSScriptRoot 'ReleaseSafety.ps1')
$repo = Split-Path -Parent $PSScriptRoot
$fixture = Join-Path $repo ('build\release-tests-' + [guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $fixture | Out-Null
$script:passed = 0
function Check($Condition, $Message) {
    if (-not $Condition) { throw $Message }
    $script:passed++
}
function Reject([scriptblock]$Action, $Message) {
    $rejected = $false
    try { & $Action | Out-Null } catch { $rejected = $true }
    Check $rejected $Message
}
Check ((Get-SuiteArtifactNames '1.0.0') -ceq 'App08_OutlookTemplate-Setup_v1.0.0.exe') 'Single installer name'
Reject { Get-SuiteArtifactNames '../bad' } 'Unsafe version accepted'
Reject { Assert-SuiteWorkspacePath $repo 'C:\Windows\test.exe' } 'Outside repository accepted'
Reject { Assert-SuiteWorkspacePath $repo $repo } 'Repository root accepted'
$stage = Join-Path $fixture 'stage'
New-Item -ItemType Directory -Path $stage | Out-Null
$name = Get-SuiteArtifactNames '1.0.0'
[IO.File]::WriteAllText((Join-Path $stage $name), 'fixture')
$thumb = 'A' * 40
function Assert-SuiteSignature { param([string]$Path) @{ status='Valid'; signerThumbprint=('A' * 40); timestampThumbprint=('B' * 40) } }
function Get-AuthenticodeSignature {
    param([string]$LiteralPath)
    [pscustomobject]@{ SignerCertificate=[pscustomobject]@{ Subject='CN=Release Fixture'; Issuer='CN=Certum Code Signing Fixture'; Thumbprint=('A' * 40) } }
}
$provenance = @{ commit=('c' * 40); sourceDigest=('d' * 64); testsPassed=$true; workingTreeDirty=$false }
Write-SuiteReleaseMetadata $stage '1.0.0' $provenance -Signed
$path = Join-Path $stage 'build-manifest.json'
$manifest = Get-Content -LiteralPath $path -Raw | ConvertFrom-Json
foreach ($entry in @{
    signerThumbprint=$thumb; compiledHealthCheck='passed'; signingMethod='store-signtool'; timestampType='rfc3161'
    applicationSha256=('e' * 64); applicationSignature=@{status='Valid'; signerThumbprint=$thumb}; signedUninstaller=$true
}.GetEnumerator()) { $manifest | Add-Member -NotePropertyName $entry.Key -NotePropertyValue $entry.Value }
function Save-Manifest { [IO.File]::WriteAllText($path, ($manifest | ConvertTo-Json -Depth 8)) }
Save-Manifest
$null = Assert-SuiteRelease $stage '1.0.0' ('c' * 40) ('d' * 64) -RequireClean
Check $true 'Valid fixture rejected'
# Exercise the production callback in a fresh script scope, as release.ps1 invokes sign.ps1.
# Global helper definitions would hide the GetNewClosure command-resolution regression.
$callbackScript = Join-Path $fixture 'promotion-script-scope.ps1'
$callbackSource = @'
param([string]$Scripts, [string]$RepoRoot, [string]$Stage, [string]$Release, [string]$Commit)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
. (Join-Path $Scripts 'Common.ps1')
. (Join-Path $Scripts 'ReleaseSafety.ps1')
function Assert-SuiteSignature {
    param([string]$Path)
    @{ status='Valid'; signerThumbprint=('A' * 40); timestampThumbprint=('B' * 40) }
}
function Get-AuthenticodeSignature {
    param([string]$LiteralPath)
    [pscustomobject]@{ SignerCertificate=[pscustomobject]@{ Subject='CN=Release Fixture'; Issuer='CN=Certum Code Signing Fixture'; Thumbprint=('A' * 40) } }
}
$version = '1.0.0'
$commit = $Commit
$digest = 'd' * 64
$tokens = $null
$errors = $null
$ast = [Management.Automation.Language.Parser]::ParseFile((Join-Path $Scripts 'sign.ps1'), [ref]$tokens, [ref]$errors)
if ($errors.Count) { throw 'Production signing script has syntax errors.' }
$assignments = @($ast.FindAll({
    param($node)
    $node -is [Management.Automation.Language.AssignmentStatementAst] -and
    $node.Left -is [Management.Automation.Language.VariableExpressionAst] -and
    $node.Left.VariablePath.UserPath -eq 'validate'
}, $true))
if ($assignments.Count -ne 1) { throw 'Expected one production promotion callback assignment.' }
Invoke-Expression $assignments[0].Extent.Text
Move-SuiteRelease $RepoRoot $Stage $Release $validate
'SCRIPT_SCOPE_PROMOTION_OK'
'@
[IO.File]::WriteAllText($callbackScript, $callbackSource, [Text.UTF8Encoding]::new($false))
$callbackLauncher = Join-Path $fixture 'promotion-wrapper.ps1'
$launcherSource = @'
param([string]$Scripts, [string]$RepoRoot, [string]$Stage, [string]$Release, [string]$Commit)
$ErrorActionPreference = 'Stop'
& (Join-Path $PSScriptRoot 'promotion-script-scope.ps1') @PSBoundParameters
'@
[IO.File]::WriteAllText($callbackLauncher, $launcherSource, [Text.UTF8Encoding]::new($false))
foreach ($scenario in @('valid', 'wrong-commit', 'tampered')) {
    $scopeRepo = Join-Path $fixture ('scope-' + $scenario)
    $scopeOfficial = Join-Path $scopeRepo 'release'
    $scopeStage = Join-Path $scopeRepo 'build\stage'
    New-Item -ItemType Directory -Path $scopeOfficial,$scopeStage -Force | Out-Null
    [IO.File]::WriteAllText((Join-Path $scopeOfficial 'previous.txt'), 'previous-exact-bytes')
    Copy-Item -LiteralPath (Join-Path $stage $name),(Join-Path $stage 'build-manifest.json'),(Join-Path $stage 'SHA256SUMS.txt') -Destination $scopeStage
    if ($scenario -eq 'tampered') { [IO.File]::WriteAllText((Join-Path $scopeStage $name), 'tampered') }
    $expectedCommit = if ($scenario -eq 'wrong-commit') { 'f' * 40 } else { 'c' * 40 }
    $scopeResult = Invoke-Native powershell.exe @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $callbackLauncher, '-Scripts', $PSScriptRoot, '-RepoRoot', $scopeRepo, '-Stage', $scopeStage, '-Release', $scopeOfficial, '-Commit', $expectedCommit) -MergeStdErr
    if ($scenario -eq 'valid') {
        Check ($scopeResult.ExitCode -eq 0) "Production callback failed in script scope: $($scopeResult.Text)"
        Check (Test-Path -LiteralPath (Join-Path $scopeOfficial $name)) 'Script-scope callback did not promote'
        $scopeHistory = @(Get-ChildItem -LiteralPath (Join-Path $scopeRepo 'build\release-history') -Recurse -File -Filter previous.txt)
        Check ($scopeHistory.Count -eq 1 -and (Get-Content -LiteralPath $scopeHistory[0].FullName -Raw) -ceq 'previous-exact-bytes') 'Script-scope promotion did not preserve previous bytes'
    } else {
        Check ($scopeResult.ExitCode -ne 0) "Script-scope callback accepted $scenario"
        $expectedFailure = if ($scenario -eq 'wrong-commit') { 'Release commit differs from HEAD.' } else { 'Artifact hash/size mismatch:' }
        Check ($scopeResult.Text.Contains($expectedFailure)) "Expected release validation did not run for $scenario : $($scopeResult.Text)"
        Check ((Get-Content -LiteralPath (Join-Path $scopeOfficial 'previous.txt') -Raw) -ceq 'previous-exact-bytes') "Script-scope failure changed previous bytes: $scenario"
        Check ((Test-Path -LiteralPath $scopeStage) -and -not (Test-Path -LiteralPath (Join-Path $scopeRepo 'build\release-history'))) "Script-scope failure moved files: $scenario"
    }
}
$extra = Join-Path $stage 'uninstaller-cache.exe'
[IO.File]::WriteAllText($extra, 'unexpected')
Reject { Assert-SuiteRelease $stage '1.0.0' } 'Unexpected fourth file accepted'
# This is the newly-created fixture file only.
[IO.File]::Delete($extra)
Reject { Assert-SuiteRelease $stage '1.0.0' ('f' * 40) ('d' * 64) -RequireClean } 'Wrong commit accepted'
Reject { Assert-SuiteRelease $stage '1.0.0' ('c' * 40) ('f' * 64) -RequireClean } 'Wrong source digest accepted'
$manifest.provenance.workingTreeDirty=$true; Save-Manifest
Reject { Assert-SuiteRelease $stage '1.0.0' -RequireClean } 'Dirty source accepted'
$manifest.provenance.workingTreeDirty=$false
$manifest.provenance.testsPassed=$false; Save-Manifest
Reject { Assert-SuiteRelease $stage '1.0.0' } 'Untested source accepted'
$manifest.provenance.testsPassed=$true
$manifest.signedUninstaller=$false; Save-Manifest
Reject { Assert-SuiteRelease $stage '1.0.0' } 'Unsigned uninstaller provenance accepted'
$manifest.signedUninstaller=$true
$manifest.applicationSignature.signerThumbprint='F' * 40; Save-Manifest
Reject { Assert-SuiteRelease $stage '1.0.0' } 'Wrong payload signer accepted'
$manifest.applicationSignature.signerThumbprint=$thumb; Save-Manifest
[IO.File]::WriteAllText((Join-Path $stage $name), 'tampered')
Reject { Assert-SuiteRelease $stage '1.0.0' } 'Tampered installer accepted'
# A previous official set is archived only after a new set validates, without deleting originals.
$subrepo = Join-Path $fixture 'repo'
$official = Join-Path $subrepo 'release'
$new = Join-Path $subrepo 'build\stage'
New-Item -ItemType Directory -Path $official,$new -Force | Out-Null
[IO.File]::WriteAllText((Join-Path $official 'old.exe'), 'old-signed-bytes')
[IO.File]::WriteAllText((Join-Path $new 'new.exe'), 'new-fixture')
Reject { Move-SuiteRelease $subrepo $new $official { throw 'Injected validation failure' } } 'Failed validation promoted'
Check ((Get-Content (Join-Path $official 'old.exe') -Raw) -eq 'old-signed-bytes') 'Previous release changed on failure'
Move-SuiteRelease $subrepo $new $official { param($Directory) if (-not (Test-Path (Join-Path $Directory 'new.exe'))) { throw 'missing' } }
Check (Test-Path (Join-Path $official 'new.exe')) 'New set not promoted'
$history = @(Get-ChildItem (Join-Path $subrepo 'build\release-history') -Recurse -File -Filter old.exe)
Check ($history.Count -eq 1 -and (Get-Content $history[0].FullName -Raw) -eq 'old-signed-bytes') 'Previous exact bytes not preserved'
Write-Host "PASS: $script:passed release safety checks (mock signatures; no actual signing)."
