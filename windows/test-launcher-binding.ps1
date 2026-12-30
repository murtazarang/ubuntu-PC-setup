# Runs run.ps1 the way "irm | iex" does, with inert device, download and start commands.
# Nothing is downloaded or started.
$ErrorActionPreference = 'Stop'
$source = Get-Content -Raw (Join-Path $PSScriptRoot 'run.ps1')
$LauncherFixture = @{}
function Get-CimInstance {
    param($ClassName)
    if ($ClassName -ne 'Win32_VideoController') { throw "Unexpected CIM request: $ClassName" }
    foreach ($id in $LauncherFixture.Cards) { [pscustomobject]@{ PNPDeviceID = $id } }
}
function Invoke-WebRequest {
    param($Uri, $OutFile, [switch]$UseBasicParsing)
    if ($LauncherFixture.Offline) { throw 'fixture download failure' }
    $LauncherFixture.Uri = $Uri
    $LauncherFixture.File = $OutFile
}
function Start-Process { param($FilePath) $LauncherFixture.Started += @($FilePath) }
function Reset-Fixture([string[]]$Cards) {
    $LauncherFixture.Cards = $Cards
    $LauncherFixture.Uri = ''
    $LauncherFixture.File = ''
    $LauncherFixture.Started = @()
    $LauncherFixture.Offline = $false
}
$rtx3060 = 'PCI\VEN_10DE&DEV_2504&SUBSYS_1&REV_A1\'
# These names belong to the caller and must survive the launcher.
$hardware = 'caller'; $name = 'caller'; $file = 'caller'
foreach ($case in @(
    @{ File = 'PC-3080-Setup.exe'; Cards = @('PCI\VEN_10DE&DEV_2206&SUBSYS_1&REV_A1\4') },
    @{ File = 'PC-B580-Setup.exe'; Cards = @('PCI\VEN_8086&DEV_4682&SUBSYS_1&REV_0C\3', 'PCI\VEN_8086&DEV_E20B&SUBSYS_1&REV_00\6') },
    @{ File = 'PC-3060-Setup.exe'; Cards = @("${rtx3060}4", "${rtx3060}5") }
)) {
    Reset-Fixture $case.Cards
    Invoke-Expression $source
    if ($LauncherFixture.Uri -cne "https://github.com/murtazarang/ubuntu-PC-setup/releases/latest/download/$($case.File)") { throw "Wrong download: $($LauncherFixture.Uri)" }
    if ($LauncherFixture.Started.Count -ne 1 -or $LauncherFixture.Started[0] -ne $LauncherFixture.File) { throw 'The downloaded file must be started once.' }
}
Reset-Fixture @("${rtx3060}4")
$message = ''
try { Invoke-Expression $source } catch { $message = $_.Exception.Message }
if ($message -notlike '*not one of them*' -or $LauncherFixture.Uri -or $LauncherFixture.Started.Count) { throw "An unknown PC must be left alone: $message" }
Reset-Fixture @("${rtx3060}4", "${rtx3060}5")
$LauncherFixture.Offline = $true
$message = ''
try { Invoke-Expression $source } catch { $message = $_.Exception.Message }
if ($message -notlike '*fixture download failure*' -or $LauncherFixture.Started.Count) { throw 'A failed download must not start anything.' }
if ($hardware -ne 'caller' -or $name -ne 'caller' -or $file -ne 'caller') { throw 'Launcher modified caller variables.' }
Write-Host 'Launcher chose the right file for each PC and refused others; nothing was downloaded or started.'
