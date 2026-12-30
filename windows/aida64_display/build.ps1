#Requires -Version 5.1
# Builds AX206Panel.exe and AX206Panel-Setup.exe. Needs Windows x64, uv and Inno Setup 6.
[CmdletBinding()]
param(
    [string]$OutDir = (Join-Path $PSScriptRoot 'dist'),
    [string]$InnoCompiler = (Join-Path ${env:ProgramFiles(x86)} 'Inno Setup 6\ISCC.exe')
)
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$commit = '11280756789f1d61b80b49383b255acde62a9c60' # github.com/mechcow/win-ax206-display
$sensorLibrary = '0.9.6'                             # LibreHardwareMonitorLib

function Invoke-Checked {
    param([string]$File, [string[]]$Arguments)
    & $File @Arguments
    if ($LASTEXITCODE -ne 0) { throw "$File failed with exit code $LASTEXITCODE" }
}
if (-not (Test-Path -LiteralPath $InnoCompiler)) { throw 'Inno Setup 6 is missing. Install it with: winget install --exact --id JRSoftware.InnoSetup' }
if (-not (Get-Command uv.exe -ErrorAction SilentlyContinue)) { throw 'uv is missing. See https://docs.astral.sh/uv/getting-started/installation/' }

$work = Join-Path ([IO.Path]::GetTempPath()) ('ax206-build-' + [guid]::NewGuid())
$saved = $env:UV_PYTHON_INSTALL_DIR
New-Item -ItemType Directory -Path $work | Out-Null
try {
    $env:UV_PYTHON_INSTALL_DIR = Join-Path $work 'python'
    $zip = Join-Path $work 'source.zip'
    Invoke-WebRequest "https://github.com/mechcow/win-ax206-display/archive/$commit.zip" -OutFile $zip -UseBasicParsing
    Expand-Archive -LiteralPath $zip -DestinationPath $work
    $source = Join-Path $work "win-ax206-display-$commit"

    $venv = Join-Path $work 'venv'
    $python = Join-Path $venv 'Scripts\python.exe'
    Invoke-Checked 'uv.exe' @('--no-config', 'venv', '--managed-python', '--python', '3.11', $venv)
    Invoke-Checked 'uv.exe' @('--no-config', 'pip', 'install', '--python', $python, '-r', (Join-Path $PSScriptRoot 'requirements.txt'))
    Invoke-Checked $python @('-c', 'import sys; sys.path.insert(0, sys.argv[1]); import fetch_lhm as f; f.LIB_DIR.mkdir(exist_ok=True); f.fetch(f.ROOT_PACKAGE, sys.argv[2], set())', (Join-Path $source 'tools'), $sensorLibrary)

    # One folder, not one file: a one-file service would unpack itself to a temp folder at every start.
    Invoke-Checked $python @('-m', 'PyInstaller', '--noconfirm', '--onedir', '--console', '--noupx', '--name', 'AX206Panel',
        '--paths', (Join-Path $source 'src'), '--paths', $PSScriptRoot,
        '--hidden-import', 'usb.backend.libusb0', '--hidden-import', 'usb.backend.libusb1',
        '--exclude-module', 'tkinter', '--exclude-module', 'pystray',
        '--distpath', (Join-Path $work 'dist'), '--workpath', (Join-Path $work 'build'), '--specpath', $work,
        (Join-Path $PSScriptRoot 'service_host.py'))
    $payload = Join-Path $work 'dist\AX206Panel'
    Copy-Item -LiteralPath (Join-Path $source 'lib') -Destination (Join-Path $payload 'lib') -Recurse
    Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'LICENSE') -Destination $payload

    New-Item -ItemType Directory -Force -Path $OutDir | Out-Null
    Invoke-Checked $InnoCompiler @('/Qp', "/DPayload=$payload", "/O$OutDir", (Join-Path $PSScriptRoot 'setup.iss'))
    Get-Item (Join-Path $OutDir 'AX206Panel-Setup.exe')
} finally {
    $env:UV_PYTHON_INSTALL_DIR = $saved
    Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
}
