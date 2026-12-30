#Requires -Version 5.1
# Builds PC-3080-Setup.exe, PC-B580-Setup.exe and PC-3060-Setup.exe. Needs Windows and Inno Setup 6.
[CmdletBinding()]
param(
    [ValidateSet('3080','B580','3060')][string[]]$Only = @('3080','B580','3060'),
    # Pack the ZEUS CAST installer into the B580 file, for a USB stick. That file goes to dist\usb:
    # never publish it, because ZEUS CAST belongs to GAMDIAS.
    [switch]$IncludeZeusCast,
    [string]$OutDir = (Join-Path $PSScriptRoot 'dist'),
    [string]$InnoCompiler = (Join-Path ${env:ProgramFiles(x86)} 'Inno Setup 6\ISCC.exe')
)
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent (Split-Path -Parent $PSScriptRoot)
$hardware = @{ '3080' = 'NvidiaSingle'; 'B580' = 'Intel'; '3060' = 'NvidiaDual' }
if (-not (Test-Path -LiteralPath $InnoCompiler)) { throw 'Inno Setup 6 is missing. Install it with: winget install --exact --id JRSoftware.InnoSetup' }
if ($Only -contains '3080' -and -not (Test-Path -LiteralPath (Join-Path $repo 'windows\aida64_display\dist\AX206Panel-Setup.exe') -PathType Leaf)) {
    throw 'AX206Panel-Setup.exe is missing. Build it first with windows\aida64_display\build.ps1.'
}
if ($IncludeZeusCast -and $Only -notcontains 'B580') { throw '-IncludeZeusCast is only for the B580 file.' }

foreach ($pc in $Only) {
    $target = $OutDir
    $arguments = @('/Qp', "/DHardware=$($hardware[$pc])")
    if ($pc -eq 'B580' -and $IncludeZeusCast) {
        $target = Join-Path $OutDir 'usb'
        $arguments += '/DIncludeZeusCast'
    }
    New-Item -ItemType Directory -Force -Path $target | Out-Null
    & $InnoCompiler @arguments "/O$target" (Join-Path $PSScriptRoot 'PC-Setup.iss')
    if ($LASTEXITCODE -ne 0) { throw "Building the file for PC $pc failed with exit code $LASTEXITCODE" }
    Get-Item -LiteralPath (Join-Path $target "PC-$pc-Setup.exe")
}
