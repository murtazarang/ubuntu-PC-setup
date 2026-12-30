#Requires -Version 7.0
# Give SignalRGB this PC's fan layout and the Dual Wave effect, and start it right at sign-in.
# SignalRGB does not document its registry format; this was worked out and tested with 2.5.86.
[CmdletBinding()]
param([Parameter(Mandatory)][ValidateSet('NvidiaSingle','NvidiaDual','Intel')][string]$Hardware)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$settings = 'HKCU:\Software\WhirlwindFX\SignalRgb'
$run = 'HKCU:\Software\Microsoft\Windows\CurrentVersion\Run'
$launcher = Join-Path $env:LOCALAPPDATA 'VortxEngine\SignalRgbLauncher.exe'
$layout = (Get-Content -LiteralPath (Join-Path $PSScriptRoot 'signalrgb\layouts.json') -Raw | ConvertFrom-Json).$Hardware
if (-not (Test-Path -LiteralPath $launcher -PathType Leaf)) { throw 'SignalRGB is not installed.' }

# SignalRGB names a USB device vendor:product:serial. Build the name from Windows' own
# device list, so that the layout is ready before SignalRGB runs for the first time.
$usbIds = @{ fans = 'VID_16D2&PID_1F01'; board = 'VID_1462&PID_7D91' }
$present = @(Get-PnpDevice -PresentOnly -ErrorAction Stop | ForEach-Object { $_.InstanceId })
$deviceKeys = @{}
foreach ($device in @($layout.parts.device | Sort-Object -Unique)) {
    $serials = @($present | ForEach-Object { if ($_ -match "^USB\\$($usbIds[$device])\\([^\\&]+)$") { $Matches[1] } })
    if ($serials.Count -ne 1) { throw "Expected one light controller of type '$device' but found $($serials.Count)." }
    $id = $usbIds[$device].ToLowerInvariant() -replace 'vid_|pid_' -replace '&', ':'
    $deviceKeys[$device] = "$settings\devices\${id}:$($serials[0])"
}

function Get-PortValue([string]$Key, [string]$Port) {
    if (-not (Test-Path -LiteralPath $Key)) { return $null }
    return (Get-Item -LiteralPath $Key).GetValue($Port)
}
# SignalRGB fills unused ports with a "Default Strip". Anything else was set up on purpose.
function Test-PortInUse([string]$Value) {
    if (-not $Value) { return $false }
    return @($Value | ConvertFrom-Json | Where-Object { $_.DisplayName -notlike 'Default Strip*' }).Count -gt 0
}
function Set-RegistryValue([string]$Key, [string]$Name, $Value, [string]$Type = 'String') {
    # New-Item -Force would empty an existing key.
    if (-not (Test-Path -LiteralPath $Key)) { New-Item -Path $Key -Force | Out-Null }
    Set-ItemProperty -LiteralPath $Key -Name $Name -Value $Value -Type $Type
}
function Set-Position([string]$Id, [int]$X, [int]$Y, [double]$Scale) {
    $key = "$settings\lighting\endpoint\$Id"
    $number = $Scale.ToString([Globalization.CultureInfo]::InvariantCulture)
    Set-RegistryValue $key 'scale' "{`"x`":$number,`"y`":$number}"
    Set-RegistryValue "$key\position" 'x' $X 'DWord'
    Set-RegistryValue "$key\position" 'y' $Y 'DWord'
}
function New-Component($Part) {
    # The same name always gives the same ID, so a second run changes nothing.
    $id = [guid]::new([Security.Cryptography.MD5]::HashData([Text.Encoding]::UTF8.GetBytes("$Hardware/$($Part.port)/$($Part.name)"))).ToString()
    if ($Part.shape -eq 'strip') {
        $width = 1; $height = $Part.lights
        $points = @(0..($Part.lights - 1) | ForEach-Object { , @(0, $_) })
    } else {
        # The lights of a fan, clockwise from the top.
        $width = $height = if ($Part.lights -le 8) { 9 } else { 13 }
        $radius = ($width - 1) / 2
        $points = @(0..($Part.lights - 1) | ForEach-Object {
            $angle = 2 * [math]::PI * $_ / $Part.lights
            , @([int][math]::Round($radius + $radius * [math]::Sin($angle)), [int][math]::Round($radius - $radius * [math]::Cos($angle)))
        })
    }
    return [ordered]@{
        Brand = 'PCSetup'; ComponentId = $id; DisplayName = $Part.name; Height = $height; ImageUrl = ''
        LedCoordinates = $points; LedCount = $Part.lights; LedMapping = @(0..($Part.lights - 1))
        LedNames = @(1..$Part.lights | ForEach-Object { "Led $_" }); ProductName = $Part.name
        Type = $(if ($Part.shape -eq 'strip') { 'Strip' } else { 'Fan' }); Width = $width
    }
}

$ports = @($layout.parts | Group-Object device, port)
$inUse = @($ports | Where-Object { Test-PortInUse (Get-PortValue $deviceKeys[$_.Group[0].device] $_.Group[0].port) })
$processes = @(Get-Process -Name SignalRgb, SignalRgbLauncher -ErrorAction SilentlyContinue)
# SignalRGB writes its settings when it closes, so it must not run while they change.
if ($processes.Count) { $processes | Stop-Process -Force; Start-Sleep -Seconds 4 }

if ($inUse.Count) {
    Write-Host 'The fans are already set up in SignalRGB; keeping that layout and effect.'
} else {
    if (Test-Path -LiteralPath $settings) {
        $backup = Join-Path ([Environment]::GetFolderPath('MyDocuments')) "backups\signalrgb\$(Get-Date -Format yyyyMMdd-HHmmss)-before-layout"
        New-Item -ItemType Directory -Force -Path $backup | Out-Null
        & reg.exe export 'HKCU\Software\WhirlwindFX\SignalRgb' (Join-Path $backup 'SignalRGB-settings.reg') /y | Out-Null
        if ($LASTEXITCODE -ne 0) { throw 'The current SignalRGB settings could not be backed up, so they were not changed.' }
    }
    foreach ($port in $ports) {
        $components = @($port.Group | ForEach-Object { New-Component $_ })
        for ($i = 0; $i -lt $components.Count; $i++) {
            $part = $port.Group[$i]
            Set-Position $components[$i].ComponentId $part.x $part.y ($part.size / $components[$i].Height)
        }
        Set-RegistryValue $deviceKeys[$port.Group[0].device] $port.Group[0].port (ConvertTo-Json -InputObject $components -Depth 5 -Compress)
    }
    foreach ($stick in $layout.memory) { Set-Position $stick.id $stick.x $stick.y $stick.scale }
    $effect = "$settings\effects\PCSetup-dual-wave.html"
    Set-RegistryValue $effect 'speed' 50 'DWord'
    Set-RegistryValue $effect 'direction' $layout.direction
    Set-RegistryValue $effect 'firstColor' '#00b4ff'
    Set-RegistryValue $effect 'secondColor' '#ff1464'
    Set-RegistryValue "$settings\effects\selected" 'id' 'PCSetup-dual-wave.html'
    Set-RegistryValue "$settings\effects\selected" 'name' 'Dual Wave'
    Write-Host 'The fan layout and the Dual Wave effect are set.'
}

# Windows delays normal startup apps. SignalRGB documents a sign-in task instead, with its own
# "Startup Behavior" off so that it does not start twice:
# https://docs.signalrgb.com/troubleshooting/common-issues/app-wont-start-with-windows/
# The account's ID stays the same when the PC gets a new name; its name does not.
$user = [Security.Principal.WindowsIdentity]::GetCurrent().User.Value
Register-ScheduledTask -TaskName 'SignalRGB' -Force `
    -Action (New-ScheduledTaskAction -Execute $launcher -Argument '--silent') `
    -Trigger (New-ScheduledTaskTrigger -AtLogOn -User $user) `
    -Principal (New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Limited) `
    -Settings (New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero) -Priority 5) | Out-Null
Set-RegistryValue $settings 'StartupLaunch' 'false'
Remove-ItemProperty -LiteralPath $run -Name 'SignalRgb' -ErrorAction SilentlyContinue
if ($processes.Count) { Start-ScheduledTask -TaskName 'SignalRGB' }
Write-Host 'SignalRGB starts by itself at sign-in.'
