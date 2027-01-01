#Requires -Version 5.1
# Starts Qwen4 in its fast engine and opens Unsloth Desktop as the window. Closing Unsloth stops Qwen4.
# Install-FastQwen.ps1 copies this file to %LOCALAPPDATA%\PCSetup\local-ai; the desktop icons run it.
[CmdletBinding()]
param(
    # Free the graphics card and open Unsloth for its own models.
    [switch]$OwnModels,
    # Only start Qwen4, print the name of the model and stop it again.
    [switch]$PrepareOnly
)
$ErrorActionPreference = 'Stop'
$url = 'http://127.0.0.1:8090'
$app = Join-Path $env:LOCALAPPDATA 'Unsloth Studio (Desktop)\unsloth-studio.exe'
$log = Join-Path $PSScriptRoot 'engine.log'
$basalt = Join-Path $env:LOCALAPPDATA 'PCSetup\basalt'
$strata = Join-Path $env:LOCALAPPDATA 'Strata\terminal\current\bin\strata.cmd'
# An engine that works must not change by itself. The first switch does not stop the update check of Strata's own setup step.
$env:STRATA_NO_AUTO_UPDATE = '1'
$env:STRATA_NO_ACQUIRE = '1'

function Test-Engine {
    try { return [bool](Invoke-RestMethod -Uri "$url/health" -TimeoutSec 3).loaded } catch { return $false }
}
function Start-Engine {
    if (Test-Path -LiteralPath $basalt) {
        $folder = (Get-ChildItem -LiteralPath (Join-Path $basalt 'engine') -Directory | Select-Object -First 1).FullName
        Start-Process -FilePath (Join-Path $folder 'bin\basalt.exe') -WorkingDirectory $folder -WindowStyle Hidden -RedirectStandardOutput $log `
            -RedirectStandardError "$log.err" -ArgumentList "serve --config `"$(Join-Path $basalt 'basalt_config.json')`""
    } else {
        Start-Process -FilePath $strata -WorkingDirectory $env:USERPROFILE -WindowStyle Hidden -RedirectStandardOutput $log `
            -RedirectStandardError "$log.err" -ArgumentList 'launch --preset Qwen4 --yes --no-tui'
    }
}
function Stop-Engine {
    if (Test-Path -LiteralPath $basalt) {
        Get-CimInstance Win32_Process -Filter "Name='basalt.exe'" | Where-Object { $_.CommandLine -match ' serve --config ' } |
            ForEach-Object { taskkill.exe /PID $_.ProcessId /T /F | Out-Null }
    } else {
        cmd.exe /c "`"$strata`" launch --stop --preset Qwen4 >nul 2>&1"
    }
}
function Open-Unsloth { Start-Process -FilePath $app -WorkingDirectory $env:USERPROFILE }

if ($OwnModels) {
    if (Test-Engine) { Stop-Engine }
    Open-Unsloth
    return
}
if (-not $PrepareOnly -and (Test-Engine)) { Open-Unsloth; return }

# A second click during the start changes nothing.
$mutex = [Threading.Mutex]::new($false, 'Local\PCSetup-LocalAI')
try { $first = $mutex.WaitOne(0) } catch [Threading.AbandonedMutexException] { $first = $true }
if (-not $first) { return }
$window = $null
try {
    if (-not $PrepareOnly) {
        Add-Type -AssemblyName System.Windows.Forms, System.Drawing
        [Windows.Forms.Application]::EnableVisualStyles()
        $window = New-Object Windows.Forms.Form -Property @{ Text = 'Local AI'; Width = 440; Height = 150; StartPosition = 'CenterScreen'
            FormBorderStyle = 'FixedDialog'; ControlBox = $false; TopMost = $true; BackColor = [Drawing.Color]::White }
        $window.Controls.Add((New-Object Windows.Forms.Label -Property @{ Text = 'Qwen4 is starting. This takes one to two minutes.'
            Font = New-Object Drawing.Font('Segoe UI', 11); Left = 20; Top = 20; Width = 390; Height = 28 }))
        $window.Controls.Add((New-Object Windows.Forms.ProgressBar -Property @{ Style = 'Marquee'; Left = 20; Top = 60; Width = 385; Height = 18 }))
        $window.Show()
        # A model that Unsloth itself has loaded fills the graphics card. Closing Unsloth unloads it.
        if (Get-Process -Name llama-server -ErrorAction SilentlyContinue) {
            $unsloth = @(Get-Process -Name unsloth-studio -ErrorAction SilentlyContinue)
            $unsloth | ForEach-Object { [void]$_.CloseMainWindow() }
            # With a loaded model, Unsloth first asks a question that can stay hidden behind other windows.
            for ($i = 0; $i -lt 25 -and @($unsloth | Where-Object { -not $_.HasExited }).Count; $i++) {
                [Windows.Forms.Application]::DoEvents()
                Start-Sleep -Milliseconds 200
            }
            $unsloth | Where-Object { -not $_.HasExited } | Stop-Process -Force
            Start-Sleep -Seconds 2
            Get-Process -Name llama-server -ErrorAction SilentlyContinue | Stop-Process -Force
            Start-Sleep -Seconds 3
        }
    }
    if (-not (Test-Engine)) { Start-Engine }
    $end = (Get-Date).AddMinutes(10)
    while (-not (Test-Engine) -and (Get-Date) -lt $end) {
        for ($i = 0; $i -lt 10; $i++) {
            if ($window) { [Windows.Forms.Application]::DoEvents() }
            Start-Sleep -Milliseconds 100
        }
    }
    $ready = Test-Engine
    if ($window) { $window.Close(); $window = $null }
    if (-not $ready) {
        Stop-Engine
        if ($PrepareOnly) { throw "Qwen4 did not start. See $log" }
        [void][Windows.Forms.MessageBox]::Show('Qwen4 did not start. Restart the PC and try again. The "Unsloth" icon still works.', 'Local AI')
        return
    }
    if ($PrepareOnly) {
        @((Invoke-RestMethod -Uri "$url/v1/models" -TimeoutSec 10).data)[0].id
        Stop-Engine
        return
    }
    Open-Unsloth
} finally {
    if ($window) { $window.Close() }
    $mutex.ReleaseMutex()
}
Start-Sleep -Seconds 10
while (Get-Process -Name unsloth-studio -ErrorAction SilentlyContinue) { Start-Sleep -Seconds 3 }
# Frees the graphics card, for example for games.
Stop-Engine
