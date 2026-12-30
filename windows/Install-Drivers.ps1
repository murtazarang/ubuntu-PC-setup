# Install the GPU vendor's management app, not a fixed graphics driver.
# Exit code 3010: the app is installed, but Windows must restart to finish it.
[CmdletBinding()]
param([Parameter(Mandatory=$true)][ValidateSet('NvidiaSingle','NvidiaDual','Intel')][string]$Hardware)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'Invoke-SilentInstaller.ps1')
if ($Hardware -like 'Nvidia*') {
    $name = 'NVIDIA_app_x64.exe'
    $publisher = 'NVIDIA Corporation'
    $app = 'NVIDIA App'
    # Windows lists it with its version, for example "NVIDIA App 11.0.9.603".
    $displayPattern = '^NVIDIA App(?: [0-9.]+)?$'
    # Switches defined in the installer's own setup.cfg. NVIDIA documents exit code 1 as
    # success with a restart needed for its driver, which uses the same installer:
    # https://docs.nvidia.com/datacenter/tesla/driver-installation-guide/latest/windows.html
    $silentArguments = @('-s', '-noreboot')
    $restartCodes = @(1, 3010)
} else {
    $name = 'Intel-Driver-and-Support-Assistant-Installer.exe'
    $url = 'https://dsadata.intel.com/installer'
    $publisher = 'Intel Corporation'
    $app = 'Intel Driver & Support Assistant'
    $displayPattern = '^Intel.*Driver.*Support Assistant'
    # A WiX Burn bundle; these are its standard switches.
    $silentArguments = @('/quiet', '/norestart')
    $restartCodes = @(3010)
}
# Check both 64-bit and 32-bit uninstall registries, including the current user.
$uninstallPaths = @(
    'HKLM:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*',
    'HKLM:\Software\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall\*',
    'HKCU:\Software\Microsoft\Windows\CurrentVersion\Uninstall\*'
)
function Test-VendorAppInstalled {
    return @(Get-ItemProperty -Path $uninstallPaths -ErrorAction SilentlyContinue |
        Where-Object { $_.PSObject.Properties['DisplayName'] -and $_.DisplayName -match $displayPattern }).Count -gt 0
}
if (Test-VendorAppInstalled) {
    Write-Host "$app is already installed; leaving it unchanged."
    return
}
if ($Hardware -like 'Nvidia*') {
    # The download address contains the version, so read the current one from NVIDIA's page.
    $page = 'https://www.nvidia.com/en-us/software/nvidia-app/'
    $pattern = 'https://us\.download\.nvidia\.com/nvapp/client/([0-9]+(?:\.[0-9]+)+)/x64/NVIDIA_app_v\1_x64\.exe'
    $links = @([regex]::Matches((Invoke-WebRequest -Uri $page).Content, $pattern) |
        ForEach-Object { $_.Value } | Sort-Object -Unique)
    if ($links.Count -ne 1) {
        throw "Expected one 64-bit NVIDIA App download link on $page but found $($links.Count). Nothing was installed. Download and install NVIDIA App from that page, then run setup again."
    }
    $url = $links[0]
}
$file = Join-Path $env:TEMP $name
Invoke-WebRequest -Uri $url -OutFile $file
$signature = Get-AuthenticodeSignature -LiteralPath $file
$signer = 'nobody'
if ($signature.SignerCertificate) {
    $signer = $signature.SignerCertificate.GetNameInfo([Security.Cryptography.X509Certificates.X509NameType]::SimpleName, $false)
}
if ("$($signature.Status)" -ne 'Valid' -or $signer -cne $publisher) {
    throw "The downloaded $app installer does not have a valid signature from $publisher (status: $($signature.Status), signed by: $signer). It was not started."
}
$restartNeeded = $false
Invoke-SilentInstaller -Name $app -FilePath $file -ArgumentList $silentArguments -Installed { Test-VendorAppInstalled } -RestartCodes $restartCodes -RestartNeeded ([ref]$restartNeeded)
if ($restartNeeded) { exit 3010 }
