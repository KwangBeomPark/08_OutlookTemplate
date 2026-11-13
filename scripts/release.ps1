[CmdletBinding()]
param(
    [string]$CertificateThumbprint = 'E9C72CF5090840A1805296525D56BE680622A7FD',
    [string]$SignToolPath = $env:SIGNTOOL_PATH,
    [switch]$SkipTests,
    [switch]$VerifyOnly
)
$ErrorActionPreference = 'Stop'
if ($SkipTests) { throw 'Official releases cannot skip tests.' }
& (Join-Path $PSScriptRoot 'sign.ps1') -CertificateThumbprint $CertificateThumbprint -SignToolPath $SignToolPath -VerifyOnly:$VerifyOnly
