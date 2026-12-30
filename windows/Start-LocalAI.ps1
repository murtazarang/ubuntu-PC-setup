#Requires -Version 5.1
# Starts Qwen4 in inferzero, opens Unsloth Desktop and stops Qwen4 again when Unsloth is closed.
# Install-InferZero.ps1 copies this file next to inferzero; the desktop shortcut runs it.
[CmdletBinding()]
param(
    # Only start Qwen4 once and stop it: the first start prepares the model and takes minutes.
    [switch]$PrepareOnly
)
$ErrorActionPreference = 'Stop'
$app = Join-Path $env:LOCALAPPDATA 'Unsloth Studio (Desktop)\unsloth-studio.exe'
$log = Join-Path $PSScriptRoot 'start.log'
$mutex = [Threading.Mutex]::new($false, 'Local\PCSetup-LocalAI')
try { $first = $mutex.WaitOne(0) } catch [Threading.AbandonedMutexException] { $first = $true }
if (-not $first) {
    # Already running: a second click only brings the window back.
    if (-not $PrepareOnly) { Start-Process -FilePath $app -WorkingDirectory $env:USERPROFILE }
    return
}
try {
    $server = (Get-ChildItem -LiteralPath $PSScriptRoot -Recurse -Filter 'zero-server.ps1' | Select-Object -First 1).FullName
    $hub = if ($env:HF_HUB_CACHE) { $env:HF_HUB_CACHE } elseif ($env:HF_HOME) { Join-Path $env:HF_HOME 'hub' } else { Join-Path $env:USERPROFILE '.cache\huggingface\hub' }
    $model = (Get-ChildItem -Path (Join-Path $hub 'models--unsloth--Qwen4-35B-A3B-GGUF\snapshots\*\UD-Q4_K_M\*-00001-of-*.gguf') | Select-Object -First 1).FullName
    if (-not $server -or -not $model) { throw 'inferzero or the Qwen4 model is missing. Run PC Setup again.' }
    if (-not (Get-Process -Name serverz -ErrorAction SilentlyContinue)) {
        # 262144 also works on the 12 GB card, but writes at half the speed.
        Start-Process -FilePath powershell.exe -WindowStyle Hidden -RedirectStandardOutput $log -RedirectStandardError "$log.err" -ArgumentList @(
            '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$server`"", 'start', '-Model', "`"$model`"", '-Ctx', '131072', '-Mode', 'balanced')
    }
    if ($PrepareOnly) {
        $status = ''
        for ($i = 0; $i -lt 240 -and $status -ne 'ok'; $i++) {
            Start-Sleep -Seconds 5
            try { $status = (Invoke-RestMethod -Uri 'http://127.0.0.1:8090/health' -TimeoutSec 5).status } catch { $status = '' }
        }
        if ($status -ne 'ok') { throw "Qwen4 did not start within 20 minutes. See $log and $env:USERPROFILE\.inferzero\logs\server.log" }
    } else {
        Start-Process -FilePath $app -WorkingDirectory $env:USERPROFILE
        Start-Sleep -Seconds 10
        while (Get-Process -Name unsloth-studio -ErrorAction SilentlyContinue) { Start-Sleep -Seconds 3 }
    }
} finally {
    # Frees the graphics card, for example for games.
    Get-Process -Name serverz -ErrorAction SilentlyContinue | Stop-Process -Force
    $mutex.ReleaseMutex()
}
