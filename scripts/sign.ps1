[CmdletBinding()]
param(
    [string]$CertificateThumbprint = 'E9C72CF5090840A1805296525D56BE680622A7FD',
    [string]$PrimaryTimestamp = 'http://timestamp.digicert.com',
    [string]$FallbackTimestamp = 'http://time.certum.pl',
    [string]$BuildOutputDir = '',
    [string]$ReleaseDir = 'release',
    [string]$SignToolPath = $env:SIGNTOOL_PATH,
    [string]$InnoFilePath = '',
    [string]$UninstallerArchiveDirectory = '',
    [switch]$SkipBuild,
    [switch]$VerifyOnly
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest
. (Join-Path $PSScriptRoot 'Common.ps1')
. (Join-Path $PSScriptRoot 'ReleaseSafety.ps1')
$projectRoot = Split-Path -Parent $PSScriptRoot
function Find-SuiteSignTool {
    param([string]$RequestedPath)
    if ($RequestedPath) {
        if (-not (Test-Path -LiteralPath $RequestedPath -PathType Leaf)) {
            throw 'The specified SignTool path does not exist.'
        }
        $candidateSignature = Get-AuthenticodeSignature -LiteralPath $RequestedPath
        if ($candidateSignature.Status -ne 'Valid' -or $candidateSignature.SignerCertificate.Subject -notlike '*Microsoft Corporation*') { throw 'Microsoft-signed SignTool is required.' }
        return (Resolve-Path -LiteralPath $RequestedPath).Path
    }
    $candidates = @()
    $onPath = Get-Command signtool.exe -ErrorAction SilentlyContinue
    if ($onPath) { $candidates += $onPath.Source }
    $candidates += Join-Path $projectRoot 'tools\signtool\signtool.exe'
    foreach ($sdkRoot in @(${env:ProgramFiles(x86)}, $env:ProgramFiles)) {
        if (-not $sdkRoot) { continue }
        $sdkBin = Join-Path $sdkRoot 'Windows Kits\10\bin'
        $versions = @(Get-ChildItem -LiteralPath $sdkBin -Directory -ErrorAction SilentlyContinue |
            Where-Object { $_.Name -match '^\d+\.\d+\.\d+\.\d+$' } |
            Sort-Object { [version]$_.Name } -Descending)
        foreach ($directory in $versions) {
            $candidates += Join-Path $directory.FullName 'x64\signtool.exe'
        }
        $candidates += Join-Path $sdkBin 'x64\signtool.exe'
    }
    foreach ($candidate in $candidates) {
        if ($candidate -and (Test-Path -LiteralPath $candidate -PathType Leaf)) {
            $candidateSignature = Get-AuthenticodeSignature -LiteralPath $candidate
            if ($candidateSignature.Status -eq 'Valid' -and $candidateSignature.SignerCertificate.Subject -like '*Microsoft Corporation*') { return (Resolve-Path -LiteralPath $candidate).Path }
        }
    }
    throw 'Provide -SignToolPath, SIGNTOOL_PATH, SignTool on PATH, or install the Windows SDK.'
}

function Invoke-SignBinary {
    param([string]$FilePath, [string]$Description = 'Outlook Template')
    foreach ($timestamp in @($PrimaryTimestamp, $FallbackTimestamp)) {
        $arguments = @('sign', '/s', 'my', '/sha1', $thumbprint, '/fd', 'sha256', '/tr', $timestamp, '/td', 'sha256', '/d', $Description)
        if ($certificateStore -eq 'LocalMachine') { $arguments += '/sm' }
        $result = Invoke-Native $signtool ($arguments + $FilePath) -MergeStdErr
        if ($result.ExitCode -eq 0) {
            $verified = Assert-SuiteSignature $FilePath
            if ($verified.signerThumbprint -ne $thumbprint) { throw 'Unexpected signing certificate.' }
            Write-Host "  Successfully signed: $(Split-Path $FilePath -Leaf)" -ForegroundColor Green
            return
        }
        Write-Warning "Signing failed with timestamp endpoint $timestamp : $($result.Text)"
    }
    throw "Signing failed: $FilePath"
}


$version = Get-AppVersion $projectRoot
$commit = Get-GitHeadCommit $projectRoot
$digest = Get-SuiteSourceDigest $projectRoot
$releasePath = Resolve-RepoPath $projectRoot $ReleaseDir
Assert-SuiteWorkspacePath $projectRoot $releasePath
if ($releasePath -ne (Join-Path $projectRoot 'release')) { throw 'Official output must be the repository release directory.' }
if ($VerifyOnly) {
    $null = Assert-SuiteRelease $releasePath $version $commit $digest -RequireClean
    Write-Host 'Verified official installer signature, timestamp, hashes, test receipt and commit.'
    return
}
if ((Test-GitWorkingTreeDirty $projectRoot) -ne $false) { throw 'Commit the reviewed source changes before official signing; no dirty source waiver is available.' }
$thumbprint = ConvertTo-CertificateThumbprint $CertificateThumbprint
$certificateStore = 'CurrentUser'
$cert = Get-Item "Cert:\CurrentUser\My\$thumbprint" -ErrorAction SilentlyContinue
if (-not $cert) {
    $certificateStore = 'LocalMachine'
    $cert = Get-Item "Cert:\LocalMachine\My\$thumbprint" -ErrorAction SilentlyContinue
}
if (-not $cert -or -not $cert.HasPrivateKey -or $cert.NotAfter -le (Get-Date) -or $cert.NotBefore -gt (Get-Date) -or $cert.Issuer -notlike 'CN=Certum Code Signing*' -or $cert.Subject -eq $cert.Issuer) { throw 'A valid Certum store certificate and private key are required in the interactive SimplySign session.' }
$signtool = Find-SuiteSignTool $SignToolPath
if ($InnoFilePath) {
    Assert-SuiteWorkspacePath $projectRoot $InnoFilePath
    Invoke-SignBinary $InnoFilePath 'Outlook Template Installer Component'
    # Inno deletes its signed uninst*.tmp after embedding it; preserve a verified copy here.
    if ([IO.Path]::GetFileName($InnoFilePath) -match '^uninst.*\.tmp$') {
        if (-not $UninstallerArchiveDirectory) { throw 'Uninstaller verification archive is required.' }
        Assert-SuiteWorkspacePath $projectRoot $UninstallerArchiveDirectory
        $archive = Join-Path $UninstallerArchiveDirectory ('verified-uninstaller-' + [guid]::NewGuid().ToString('N') + '.exe')
        Copy-Item -LiteralPath $InnoFilePath -Destination $archive
        if ((Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash -ne (Get-FileHash -LiteralPath $InnoFilePath -Algorithm SHA256).Hash -or (Assert-SuiteSignature $archive).signerThumbprint -ne $thumbprint) { throw 'Signed uninstaller archive differs from the embedded bytes.' }
    }
    return
}
$stagePath = Join-Path $projectRoot ('build\release-stage-' + [guid]::NewGuid().ToString('N'))
$applicationDir = Join-Path $projectRoot ('build\signed-app-' + [guid]::NewGuid().ToString('N'))
foreach ($path in @($stagePath, $applicationDir)) { Assert-SuiteWorkspacePath $projectRoot $path; New-Item -ItemType Directory -Path $path | Out-Null }
try {
    if (-not $BuildOutputDir) { $BuildOutputDir = 'build\unsigned-' + [guid]::NewGuid().ToString('N') }
    $distDir = Resolve-RepoPath $projectRoot $BuildOutputDir
    Assert-SuiteWorkspacePath $projectRoot $distDir
    if (-not $SkipBuild) { & (Join-Path $PSScriptRoot 'build.ps1') -OutputDirectory $distDir -SkipInstaller }
    $distExe = Join-Path $distDir "App08_OutlookTemplate_v$version.exe"
    $receipt = Get-Content -LiteralPath (Join-Path $distDir 'build-receipt.json') -Raw | ConvertFrom-Json
    if ($receipt.version -ne $version -or $receipt.commit -ne $commit -or $receipt.sourceDigest -ne $digest -or $receipt.workingTreeDirty -ne $false -or $receipt.testsPassed -ne $true -or $receipt.executableSha256 -cne (Get-FileHash -LiteralPath $distExe -Algorithm SHA256).Hash.ToLowerInvariant()) { throw 'Build receipt is stale, untested, dirty or does not match the application.' }
    $signedApp = Join-Path $applicationDir 'OutlookTemplate.exe'
    Copy-Item -LiteralPath $distExe -Destination $signedApp
    Copy-Item -LiteralPath (Join-Path $projectRoot 'templates\default_data') -Destination (Join-Path $applicationDir 'data') -Recurse
    Invoke-SignBinary $signedApp 'Outlook Template'
    $null = Invoke-NativeChecked $signedApp @('--self-test') 'Signed compiled application self-test'
    $payloadHash = (Get-FileHash -LiteralPath $signedApp -Algorithm SHA256).Hash.ToLowerInvariant()
    $isccCandidates = @(
        (Join-Path $env:LOCALAPPDATA 'Programs\Inno Setup 6\ISCC.exe'),
        (Join-Path ${env:ProgramFiles(x86)} 'Inno Setup 6\ISCC.exe'),
        (Join-Path $env:ProgramFiles 'Inno Setup 6\ISCC.exe'))
    $iscc = $isccCandidates | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } | Select-Object -First 1
    if (-not $iscc) { throw 'Inno Setup is required to create the official installer.' }
    $uninstallerDir = Join-Path $applicationDir 'signed-uninstaller'
    New-Item -ItemType Directory -Path $uninstallerDir | Out-Null
    $callback = 'powershell.exe -NoProfile -ExecutionPolicy Bypass -File $q' + (Join-Path $PSScriptRoot 'sign.ps1') + '$q -InnoFilePath $f -CertificateThumbprint ' + $thumbprint + ' -SignToolPath $q' + $signtool + '$q -UninstallerArchiveDirectory $q' + $uninstallerDir + '$q'
    $null = Invoke-NativeChecked $iscc @("/DMyAppVersion=$version", "/DMyAppExeSource=$signedApp", "/DMySignedUninstallerDir=$uninstallerDir", '/DSignRelease', "/SReleaseSign=$callback", "/O$stagePath", (Join-Path $projectRoot 'installer\setup.iss')) 'Inno Setup with signed payload/uninstaller'
    if ((Get-FileHash -LiteralPath $signedApp -Algorithm SHA256).Hash.ToLowerInvariant() -cne $payloadHash) { throw 'Signed application changed while packaging.' }
    $installer = Join-Path $stagePath (Get-SuiteArtifactNames $version)
    if ((Assert-SuiteSignature $installer).signerThumbprint -ne $thumbprint) { throw 'Installer callback used an unexpected signing certificate.' }
    $uninstallers = @(Get-ChildItem -LiteralPath $uninstallerDir -File -Filter '*.exe')
    if ($uninstallers.Count -eq 0) { throw 'Signed uninstaller cache is missing.' }
    foreach ($uninstaller in $uninstallers) {
        if ((Assert-SuiteSignature $uninstaller.FullName).signerThumbprint -ne $thumbprint) { throw 'Uninstaller signature differs from the selected certificate.' }
    }
    $provenance = [ordered]@{ commit=$commit; sourceDigest=$digest; workingTreeDirty=$false; testsPassed=$true }
    Write-SuiteReleaseMetadata $stagePath $version $provenance -Signed
    $manifestPath = Join-Path $stagePath 'build-manifest.json'
    $manifest = Get-Content -LiteralPath $manifestPath -Raw | ConvertFrom-Json
    foreach ($entry in @{
        signerThumbprint=$thumbprint; signingMethod='store-signtool'; timestampType='rfc3161'; compiledHealthCheck='passed'
        applicationSha256=$payloadHash; applicationSignature=(Assert-SuiteSignature $signedApp); signedUninstaller=$true
    }.GetEnumerator()) { $manifest | Add-Member -NotePropertyName $entry.Key -NotePropertyValue $entry.Value }
    [IO.File]::WriteAllText($manifestPath, ($manifest | ConvertTo-Json -Depth 8), [Text.UTF8Encoding]::new($false))
    if ((Get-GitHeadCommit $projectRoot) -ne $commit -or (Get-SuiteSourceDigest $projectRoot) -ne $digest -or (Test-GitWorkingTreeDirty $projectRoot) -ne $false) { throw 'Source changed before promotion.' }
    # Consumed synchronously below; keep script-local helpers visible to the callback.
    $validate = { param($directory) Assert-SuiteRelease $directory $version $commit $digest -RequireClean }
    Move-SuiteRelease $projectRoot $stagePath $releasePath $validate
    Write-Host 'Signed installer prepared and verified. Installation acceptance and GitHub publication remain pending.'
} catch {
    Write-Warning "Release failed. Diagnostic files retained at $stagePath and $applicationDir. Existing official files were preserved."
    throw
}
