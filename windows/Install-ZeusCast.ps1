#Requires -Version 7.0
# Install GAMDIAS ZEUS CAST. Setup.ps1 runs this only on the Intel Arc B580 PC.
[CmdletBinding()]
param()
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Invoke-SilentInstaller.ps1')
# 3.4.1.2 crashes at every start on this PC (stack overflow, also reported on r/GamdiasOfficial).
# GAMDIAS no longer offers 3.3.1.4, so it comes from a driver archive. The hash below belongs
# to a file whose GAMDIAS signature Windows confirmed.
$name = 'ZEUS CAST - 3.3.1.4.exe'
$sha256 = 'AF1ECF3E0E6520A89F30263ADADA391FDAFE9202F30B0E1B1ECF94DDB3561506'
$page = 'https://www.touslesdrivers.com/index.php?v_page=23&v_code=86728&v_langue=en'
$url = 'https://fichiers.touslesdrivers.com/86728/ZEUS%20CAST%20-%203.3.1.4.exe'

function Test-ZeusCastInstalled {
    return @(Get-ItemProperty -Path @(
        'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
        'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*'
    ) -ErrorAction SilentlyContinue |
        Where-Object { $_.PSObject.Properties['DisplayName'] -and $_.DisplayName -match '^ZEUS CAST(?:$|\s)' }).Count -gt 0
}
if (Test-ZeusCastInstalled) { Write-Host 'ZEUS CAST is already installed; leaving it unchanged.'; return }

# The archive may remove this version at any time. That must not stop the rest of setup.
try {
    # Git does not hold the installer (over GitHub's 100 MB limit), but a copied setup folder may.
    $file = Join-Path (Split-Path $PSScriptRoot -Parent) "assets\B580\$name"
    if (-not (Test-Path -LiteralPath $file -PathType Leaf) -or (Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash -ne $sha256) {
        $file = Join-Path $env:TEMP $name
        Write-Host 'Downloading ZEUS CAST (345 MB) ...'
        Invoke-WebRequest -Uri $url -OutFile $file
        if ((Get-FileHash -LiteralPath $file -Algorithm SHA256).Hash -ne $sha256) {
            throw 'the downloaded file is not the expected ZEUS CAST 3.3.1.4 installer, so it was not started'
        }
    }
    # Inno Setup: https://jrsoftware.org/ishelp/topic_setupcmdline.htm
    # Its "launch ZEUS CAST" step is skipped in silent mode.
    Invoke-SilentInstaller -Name 'ZEUS CAST' -FilePath $file -Installed { Test-ZeusCastInstalled } -ArgumentList @(
        '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/SP-', '/RESTARTEXITCODE=3010')
} catch {
    Write-Warning "ZEUS CAST was not installed: $($_.Exception.Message.TrimEnd('.')). Setup continues; get it from $page or run setup again later."
}
