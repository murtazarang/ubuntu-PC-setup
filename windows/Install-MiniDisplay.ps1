#Requires -Version 7.0
#Requires -RunAsAdministrator
# Install the AX206 mini display of the RTX 3080 PC: USB driver, sensor driver and display service.
[CmdletBinding()]
param()
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$folder = Join-Path $PSScriptRoot 'aida64_display'
$setup = Join-Path $folder 'dist\AX206Panel-Setup.exe'
if (-not (Test-Path -LiteralPath $setup -PathType Leaf)) { throw 'AX206Panel-Setup.exe is missing from this setup.' }

function Get-Display {
    return @(Get-PnpDevice -PresentOnly -ErrorAction Stop | Where-Object { $_.InstanceId -like 'USB\VID_1908&PID_0102\*' })
}
function Test-DisplayDriver($Display) {
    # A device without a driver has no Service value.
    return (Get-Item -LiteralPath "HKLM:\SYSTEM\CurrentControlSet\Enum\$($Display.InstanceId)").GetValue('Service') -eq 'libusb0'
}
$display = Get-Display
if ($display.Count -ne 1) { throw 'The mini display was not found. Check its USB cable, then run this setup again.' }

if (Test-DisplayDriver $display[0]) {
    Write-Host 'The USB driver of the mini display is already installed.'
} else {
    # The libusb-win32 driver as Zadig made it for this display. Zadig signs each driver with a
    # certificate it creates and trusts on the spot; the same certificate is trusted here.
    $driver = Join-Path $folder 'usb-driver'
    $signature = Get-AuthenticodeSignature -LiteralPath (Join-Path $driver 'USB-Display.cat')
    if (-not $signature.SignerCertificate -or $signature.SignerCertificate.Thumbprint -ne '74D1476FD8502C2305B44DBAA9508A2C70702F8A') {
        throw 'The USB driver of the mini display is not the expected file, so it was not installed.'
    }
    foreach ($name in 'Root', 'TrustedPublisher') {
        $store = [Security.Cryptography.X509Certificates.X509Store]::new($name, 'LocalMachine')
        $store.Open('ReadWrite')
        try { $store.Add($signature.SignerCertificate) } finally { $store.Close() }
    }
    & pnputil.exe /add-driver (Join-Path $driver 'usb-display.inf') /install | Out-Host
    # 259: already up to date; 3010: installed, restart needed
    if ($LASTEXITCODE -notin 0, 259, 3010) { throw "The USB driver of the mini display could not be installed (code $LASTEXITCODE)." }
    for ($i = 0; $i -lt 15; $i++) {
        Start-Sleep -Seconds 2
        $display = Get-Display
        if ($display.Count -eq 1 -and (Test-DisplayDriver $display[0])) { break }
    }
    if ($display.Count -ne 1 -or -not (Test-DisplayDriver $display[0])) { throw 'Windows did not use the USB driver for the mini display.' }
    Write-Host 'The USB driver of the mini display is installed.'
}

# Reads the CPU temperature.
& winget.exe install --exact --id namazso.PawnIO --source winget --accept-source-agreements --accept-package-agreements --disable-interactivity --no-upgrade
$code = '0x{0:X8}' -f ([long]$LASTEXITCODE -band 0xFFFFFFFFL)
if ($code -notin @('0x00000000', '0x8A150061', '0x8A15010D')) { throw "winget namazso.PawnIO failed, exit code $code" }

# Also upgrades; a changed theme or rotation is kept. It ends with 1 if the service does not start.
$process = Start-Process -FilePath $setup -ArgumentList '/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART' -Wait -PassThru
if ($process.ExitCode -ne 0) {
    throw "The mini display program could not be installed (code $($process.ExitCode)). See $env:ProgramFiles\AX206Panel\logs\service.log"
}
Write-Host 'The mini display is ready.'
