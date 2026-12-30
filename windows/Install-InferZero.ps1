#Requires -Version 7.0
# Run Qwen4 in inferzero behind Unsloth Desktop. On the Arc B580 it reads text about six times as
# fast as Unsloth's own engine. Setup.ps1 runs this only on that PC, after Install-UnslothAI.ps1.
[CmdletBinding()]
param()
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$name = 'inferzero-2026.12.30.01-ef22676b-win64'
$url = "https://github.com/rizagp/inferzero/releases/download/2026.12.30.01/$name.zip"
$sha256 = '069797D8B6F550AAF930032AA2CA85E1DAB6BC398A35E6DD981FE55882E23456'
$repo = Split-Path -Parent $PSScriptRoot
$root = Join-Path $env:LOCALAPPDATA 'PCSetup\inferzero'
$unslothPython = Join-Path $env:USERPROFILE '.unsloth\studio\unsloth_studio\Scripts\python.exe'
if (-not (Test-Path -LiteralPath $unslothPython -PathType Leaf)) { throw 'Unsloth is not ready. Open it once, let it finish and rerun.' }

New-Item -ItemType Directory -Force -Path $root | Out-Null
if (-not (Get-ChildItem -LiteralPath $root -Directory -Filter $name)) {
    Write-Host 'Downloading inferzero ...'
    $zip = Join-Path $root "$name.zip"
    Invoke-WebRequest -Uri $url -OutFile $zip -MaximumRetryCount 3 -RetryIntervalSec 10
    if ((Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash -ne $sha256) { throw 'The inferzero download is damaged or was changed. Rerun to download it again.' }
    Get-ChildItem -LiteralPath $root -Directory | Remove-Item -Recurse -Force
    # Unpack beside the final name: an interrupted run must not leave half a copy.
    $unpacked = Join-Path $root 'new'
    Expand-Archive -LiteralPath $zip -DestinationPath $unpacked
    $inner = @(Get-ChildItem -LiteralPath $unpacked)
    if ($inner.Count -eq 1 -and $inner[0].PSIsContainer) {
        Move-Item -LiteralPath $inner[0].FullName -Destination (Join-Path $root $name)
        Remove-Item -LiteralPath $unpacked
    } else { Move-Item -LiteralPath $unpacked -Destination (Join-Path $root $name) }
    Remove-Item -LiteralPath $zip
}
$starter = Join-Path $root 'Start-LocalAI.ps1'
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'Start-LocalAI.ps1') -Destination $starter -Force

Write-Host 'Preparing Qwen4 for the graphics card. The first time takes a few minutes ...'
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $starter -PrepareOnly
if ($LASTEXITCODE -ne 0) { throw 'Qwen4 did not start in inferzero; see the message above.' }

# Unsloth does not start from a Windows system folder.
Push-Location -LiteralPath $env:USERPROFILE
try {
    & $unslothPython (Join-Path $repo 'local_ai\unsloth_connection.py')
    if ($LASTEXITCODE -ne 0) { throw 'Could not add the connection to Unsloth; see the message above.' }
} finally { Pop-Location }

# The shortcut of Install-UnslothAI.ps1 would load the model a second time, in Unsloth's own engine.
$desktop = [Environment]::GetFolderPath('DesktopDirectory')
$shortcut = (New-Object -ComObject WScript.Shell).CreateShortcut((Join-Path $desktop 'Local AI (Qwen4).lnk'))
$shortcut.TargetPath = Join-Path $env:SystemRoot 'System32\conhost.exe'
$shortcut.Arguments = "--headless powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$starter`""
$shortcut.WorkingDirectory = $env:USERPROFILE
$shortcut.IconLocation = "$(Join-Path $env:LOCALAPPDATA 'Unsloth Studio (Desktop)\unsloth-studio.exe'),0"
$shortcut.Description = 'Start Qwen4 and open Unsloth'
$shortcut.Save()
Remove-Item -LiteralPath (Join-Path $desktop 'Local AI (Qwen4).url') -ErrorAction SilentlyContinue
Write-Host 'Open "Local AI (Qwen4)" on the desktop. The first time, choose the model under the cloud symbol and turn on Search and Tools.'
