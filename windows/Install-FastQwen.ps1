#Requires -Version 7.0
# Run Qwen4 in a faster engine behind Unsloth Desktop. Unsloth keeps its own engine and models.
# RTX 3080: Basalt-Ampere. Arc B580 and two RTX 3060s: Strata, with the model files Unsloth already has.
# Setup.ps1 runs this after Install-UnslothAI.ps1.
[CmdletBinding()]
param([Parameter(Mandatory)][ValidateSet('NvidiaSingle','NvidiaDual','Intel')][string]$Hardware)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$repo = Split-Path -Parent $PSScriptRoot
$scripts = Join-Path $env:LOCALAPPDATA 'PCSetup\local-ai'
$unslothPython = Join-Path $env:USERPROFILE '.unsloth\studio\unsloth_studio\Scripts\python.exe'
if (-not (Test-Path -LiteralPath $unslothPython -PathType Leaf)) { throw 'Unsloth is not ready. Open it once, let it finish and rerun.' }
$uv = (Get-Command uv.exe -CommandType Application -ErrorAction Stop).Source

function Install-Basalt {
    $name = 'basalt-v0.12.0-ampere.2-windows-x64'
    $root = Join-Path $env:LOCALAPPDATA 'PCSetup\basalt'
    $engine = Join-Path $root "engine\$name"
    New-Item -ItemType Directory -Force -Path (Join-Path $root 'engine') | Out-Null
    # get-cublas.ps1 comes last, so its files show that an earlier run finished.
    if (-not (Test-Path -LiteralPath (Join-Path $engine 'bin\cublasLt64_13.dll'))) {
        Write-Host 'Downloading Basalt-Ampere ...'
        $zip = Join-Path $root 'engine.zip'
        Invoke-WebRequest -Uri "https://github.com/dunkman/Basalt-Ampere/releases/download/v0.12.0-ampere.2/$name.zip" -OutFile $zip -MaximumRetryCount 3 -RetryIntervalSec 10
        if ((Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash -ne '47933A9ED767DBE67500962605293BD3536410D838C37E984D51792BB0A65ACB') {
            throw 'The Basalt-Ampere download is damaged or was changed. Rerun to download it again.'
        }
        Get-ChildItem -LiteralPath (Join-Path $root 'engine') | Remove-Item -Recurse -Force
        Expand-Archive -LiteralPath $zip -DestinationPath (Join-Path $root 'engine')
        Remove-Item -LiteralPath $zip
        Push-Location -LiteralPath $engine
        try {
            & $uv sync
            if ($LASTEXITCODE -ne 0) { throw 'Could not install the Python packages of Basalt-Ampere.' }
            & powershell.exe -NoProfile -ExecutionPolicy Bypass -File 'tools\get-cublas.ps1'
            if ($LASTEXITCODE -ne 0) { throw 'Could not download the NVIDIA library that Basalt-Ampere needs.' }
        } finally { Pop-Location }
    }
    Write-Host 'Downloading Qwen4 for Basalt-Ampere: 34 GB ...'
    $models = Join-Path $root 'models'
    & $uv tool run --from 'huggingface_hub==2.8.0' hf download jesdga/Qwen4-35B-A3B-Basalt Qwen4-35B-A3B-NVFP4.basalt --local-dir $models
    if ($LASTEXITCODE -ne 0) { throw 'Model download failed. Rerun to continue.' }
    # DFlash 2, the default drafter, froze a Windows PC with an RTX 3080 (dunkman/Basalt-Ampere#98). MTP did not.
    [ordered]@{
        version = 2
        models = @([ordered]@{
            model = "$models\Qwen4-35B-A3B-NVFP4.basalt".Replace('\', '/'); alias = 'qwen4-35b-a3b'; gpu = 0; kv = 'int8'
            'max-context' = 262144; drafter = 'mtp'; 'ple-io' = 'direct'; vision = 'dynamic'; 'ram-reserve-mib' = 4096
        })
        server = [ordered]@{ host = '127.0.0.1'; port = 8090 }
    } | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Join-Path $root 'basalt_config.json') -Encoding utf8NoBOM
}

function Install-Strata {
    $strata = Join-Path $env:LOCALAPPDATA 'Strata\terminal\current\bin\strata.cmd'
    $env:STRATA_NO_PATH = '1'
    $env:STRATA_NO_AUTO_UPDATE = '1'
    # Strata takes its engine from the newest release unless this names another one. Engine 0.1.100 of the next release
    # wrote random text on two RTX 3060s; 0.1.99 of this release works.
    $env:STRATA_UPDATE_FEED = 'https://github.com/Niko1221/Strata/releases/download/v0.2.47'
    if (-not (Test-Path -LiteralPath $strata)) {
        Write-Host 'Installing Strata ...'
        # Its installer checks the signature of everything it downloads from this release.
        $env:STRATA_FEED = $env:STRATA_UPDATE_FEED
        $installer = Join-Path ([IO.Path]::GetTempPath()) 'strata-install.ps1'
        Invoke-WebRequest -Uri "$env:STRATA_FEED/install.ps1" -OutFile $installer -MaximumRetryCount 3 -RetryIntervalSec 10
        & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $installer
        if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $strata)) { throw 'Strata could not be installed; see the message above.' }
        Remove-Item -LiteralPath $installer
    }
    $hub = if ($env:HF_HUB_CACHE) { $env:HF_HUB_CACHE } elseif ($env:HF_HOME) { Join-Path $env:HF_HOME 'hub' } else { Join-Path $env:USERPROFILE '.cache\huggingface\hub' }
    $quant = @{ Intel = 'UD-Q4_K_M'; NvidiaDual = 'UD-Q6_K_XL' }[$Hardware]
    $model = Get-ChildItem -Path (Join-Path $hub "models--unsloth--Qwen4-35B-A3B-GGUF\snapshots\*\$quant") -Directory | Select-Object -First 1
    if (-not $model) { throw "The Qwen4 model $quant is missing. Run Install-UnslothAI.ps1 first." }
    $options = if ($Hardware -eq 'Intel') {
        # The Arc engine cannot read this model file directly (Niko1221/Strata#12320), so Strata prepares a copy.
        $env:STRATA_QWEN4_DIRECT_GGUF = '0'
        # RAM holds only the experts that are not on the card, so 6 GB stay free with 32 GB of RAM. The engine must not lock
        # this copy for the card: with 262144 and with 196608 tokens it then stopped with UR_RESULT_ERROR_OUT_OF_DEVICE_MEMORY.
        '--context', '262144', '--drafting', 'dflash2', '--set', 'resident-experts=on', '--set', 'STRATA_RESIDENT_PIN=0'
    } else { '--context', '524288', '--gpu', '0,1' }
    Write-Host 'Preparing Qwen4 for Strata. The first time takes about ten minutes ...'
    & $strata launch --model-path $model.FullName --parallel 1 --vision on --port 8090 --access local @options --save-preset Qwen4 --restart --yes --no-tui
    if ($LASTEXITCODE -ne 0) { throw 'Strata could not start Qwen4; see the message above.' }
    & $strata launch --stop --preset Qwen4
}

if ($Hardware -eq 'NvidiaSingle') { Install-Basalt } else { Install-Strata }
New-Item -ItemType Directory -Force -Path $scripts | Out-Null
$starter = Join-Path $scripts 'Start-LocalAI.ps1'
Copy-Item -LiteralPath (Join-Path $PSScriptRoot 'Start-LocalAI.ps1') -Destination $starter -Force
Write-Host 'Checking that Qwen4 starts ...'
$served = & powershell.exe -NoProfile -ExecutionPolicy Bypass -File $starter -PrepareOnly | Select-Object -Last 1
if ($LASTEXITCODE -ne 0 -or -not $served) { throw 'Qwen4 did not start; see the message above.' }

# Unsloth does not start from a Windows system folder.
Push-Location -LiteralPath $env:USERPROFILE
try {
    $connection = @((Join-Path $repo 'local_ai\unsloth_connection.py'), $served)
    if ($Hardware -eq 'NvidiaSingle') { $connection += '32768' }
    & $unslothPython @connection
    if ($LASTEXITCODE -ne 0) { throw 'Could not add the connection to Unsloth; see the message above.' }
} finally { Pop-Location }

$desktop = [Environment]::GetFolderPath('DesktopDirectory')
function Set-Icon([string]$Name, [string]$Description, [string]$Switch) {
    $shortcut = (New-Object -ComObject WScript.Shell).CreateShortcut((Join-Path $desktop "$Name.lnk"))
    $shortcut.TargetPath = Join-Path $env:SystemRoot 'System32\conhost.exe'
    $shortcut.Arguments = "--headless powershell.exe -NoProfile -ExecutionPolicy Bypass -File `"$starter`" $Switch".TrimEnd()
    $shortcut.WorkingDirectory = $env:USERPROFILE
    $shortcut.IconLocation = "$(Join-Path $env:LOCALAPPDATA 'Unsloth Studio (Desktop)\unsloth-studio.exe'),0"
    $shortcut.Description = $Description
    $shortcut.Save()
}
Set-Icon 'Local AI (Qwen4)' 'Start Qwen4 and open Unsloth' ''
# The normal Unsloth icon leaves Qwen4 on the graphics card, so Unsloth's own models would not fit.
Set-Icon 'Unsloth' 'Open Unsloth for its own models' '-OwnModels'
# The shortcut of Install-UnslothAI.ps1 loads Qwen4 in Unsloth's own engine.
Remove-Item -LiteralPath (Join-Path $desktop 'Local AI (Qwen4).url') -ErrorAction SilentlyContinue
# Without this, the desktop keeps showing the removed shortcut until the next sign-in.
Add-Type -Namespace PCSetup -Name Shell -MemberDefinition '[DllImport("shell32.dll")] public static extern void SHChangeNotify(int id, uint flags, IntPtr a, IntPtr b);'
[PCSetup.Shell]::SHChangeNotify(0x08000000, 0, [IntPtr]::Zero, [IntPtr]::Zero)
Write-Host 'Open "Local AI (Qwen4)" on the desktop. The first time, choose the model under the cloud symbol and turn on Search and Tools.'
