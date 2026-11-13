[CmdletBinding()]
param(
    [string]$InstallerPath,
    [string]$CurrentExecutable,
    [switch]$LibraryOnly
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version Latest

# Authenticode verification for a downloaded update.
#
# The rule is deliberately NOT "trust this thumbprint": no certificate
# thumbprint is written down here. The downloaded installer must be signed by
# the SAME publisher as the copy of the app that is running right now. That
# keeps the decision anchored to something the user already installed and
# trusted, and keeps signing secrets out of the source tree entirely (DEC-09).
#
# A deliberate consequence: when the signing certificate is rotated, automatic
# update stops and the user must install that release by hand once. That is the
# correct trade - a rotation is exactly when an attacker would want us to accept
# a new publisher silently.

function Assert-UpdateSignatures {
    param($InstallerSignature, $CurrentSignature)
    foreach ($signature in @($InstallerSignature, $CurrentSignature)) {
        if (-not $signature -or $signature.Status -ne 'Valid' -or -not $signature.SignerCertificate -or -not $signature.TimeStamperCertificate) {
            throw 'A valid, timestamped Authenticode signature is required for both the installed app and its update.'
        }
    }
    if ($InstallerSignature.SignerCertificate.Thumbprint -cne $CurrentSignature.SignerCertificate.Thumbprint) {
        throw 'Update publisher certificate differs from the installed app. Install that release manually after reviewing it.'
    }
}

if ($LibraryOnly) { return }
try {
    if (-not $InstallerPath -or -not $CurrentExecutable -or -not (Test-Path -LiteralPath $InstallerPath -PathType Leaf) -or -not (Test-Path -LiteralPath $CurrentExecutable -PathType Leaf)) {
        throw 'Update and installed executable paths must both exist.'
    }
    Assert-UpdateSignatures (Get-AuthenticodeSignature -LiteralPath $InstallerPath) (Get-AuthenticodeSignature -LiteralPath $CurrentExecutable)
    exit 0
} catch {
    [Console]::Error.WriteLine($_.Exception.Message)
    exit 13
}
