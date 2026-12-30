#Requires -Version 7.0
# Install Unsloth Desktop, its Qwen4 model and the writing/science/education skills.
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateSet('NvidiaSingle','NvidiaDual','Intel')][string]$Hardware,
    [switch]$SkipModel
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
if (-not $IsWindows) { throw 'Native Windows is required.' }
$repo = Split-Path -Parent $PSScriptRoot
$root = Join-Path $env:LOCALAPPDATA 'PCSetup\unsloth'
$model = 'unsloth/Qwen4-35B-A3B-GGUF'
$quant = @{ Intel = 'UD-Q4_K_M'; NvidiaSingle = 'UD-Q4_K_XL'; NvidiaDual = 'UD-Q6_K_XL' }[$Hardware]
# Unsloth picks the F16 projector for this repository on all three PCs.
$files = @(
    "$quant/Qwen4-35B-A3B-$quant-00001-of-00002.gguf",
    "$quant/Qwen4-35B-A3B-$quant-00002-of-00002.gguf",
    'mmproj-F16.gguf'
)

# Check the shortcut first: a conflict must not surface after a long download.
$desktop = [Environment]::GetFolderPath('DesktopDirectory')
if (-not $desktop -or -not (Test-Path -LiteralPath $desktop -PathType Container)) { throw 'This Windows account has no accessible desktop.' }
$shortcut = Join-Path $desktop 'Local AI (Qwen4).url'
$modelLink = "unsloth://open_from_hf?model=$model"
if (Test-Path -LiteralPath $shortcut) {
    $urls = @(Get-Content -LiteralPath $shortcut | Where-Object { $_ -like 'URL=*' })
    if ($urls.Count -ne 1 -or -not $urls[0].Substring(4).StartsWith($modelLink, [StringComparison]::Ordinal)) {
        throw "Unrelated shortcut preserved: $shortcut. Rename or move it, then rerun."
    }
}
$uv = (Get-Command uv.exe -CommandType Application -ErrorAction Stop).Source
Get-Command git.exe -CommandType Application -ErrorAction Stop | Out-Null

Write-Host 'Installing Unsloth Desktop ...'
& winget.exe install --exact --id UnslothAI.Unsloth --source winget --accept-source-agreements --accept-package-agreements --disable-interactivity --no-upgrade
$code = '0x{0:X8}' -f ([long]$LASTEXITCODE -band 0xFFFFFFFFL)
if ($code -notin @('0x00000000', '0x8A150061', '0x8A15010D')) { throw "winget UnslothAI.Unsloth failed, exit code $code" }

& $uv python install --no-bin --no-registry 3.12
if ($LASTEXITCODE -ne 0) { throw 'Could not provision managed Python 3.12.' }
$python = (& $uv python find --managed-python --no-project 3.12 | Out-String).Trim()
if ($LASTEXITCODE -ne 0 -or -not (Test-Path -LiteralPath $python -PathType Leaf)) { throw 'Managed Python 3.12 is unavailable.' }

Write-Host 'Installing the writing, science and education skills ...'
New-Item -ItemType Directory -Force -Path $root | Out-Null
foreach ($name in 'unsloth_skills.py','hermes_config.py') {
    Copy-Item -LiteralPath (Join-Path $repo "local_ai\$name") -Destination $root
}
$skillRepos = Join-Path $root 'skill-repos'
& $uv run --no-project --python $python python (Join-Path $root 'unsloth_skills.py') install --repos $skillRepos --skills (Join-Path $env:USERPROFILE '.agents\skills') --state (Join-Path $root 'skills.json')
if ($LASTEXITCODE -ne 0) { throw "Skill installation failed; see the message above. If a skill download was cut off, delete $skillRepos and rerun." }

if (-not $SkipModel) {
    # huggingface_hub resolves HF_HOME and HF_HUB_CACHE and knows which files are
    # already complete. Keep this free of double quotes for native argument passing.
    $planner = @'
import json, os, shutil, sys
from huggingface_hub import constants, snapshot_download
repo, *files = sys.argv[1:]
plan = snapshot_download(repo, revision='main', allow_patterns=files, dry_run=True)
missing = sorted(set(files) - {item.filename for item in plan})
if missing:
    sys.exit('No longer published in ' + repo + ': ' + ', '.join(missing))
cache = os.path.abspath(constants.HF_HUB_CACHE)
os.makedirs(cache, exist_ok=True)
print(json.dumps({'cache': cache, 'free': shutil.disk_usage(cache).free,
                  'needed': sum(item.file_size for item in plan if item.will_download)}))
'@
    $planText = (& $uv run --no-project --python $python --with 'huggingface_hub==2.8.0' python -c $planner $model @files | Out-String)
    if ($LASTEXITCODE -ne 0) { throw 'Could not check the model files on Hugging Face; see the message above, check the connection and rerun.' }
    $plan = $planText | ConvertFrom-Json
    # Leave room for Windows and for what Unsloth itself downloads on first launch.
    if ($plan.needed -gt 0 -and $plan.free -lt ($plan.needed + 10GB)) {
        throw ('The model download needs {0:N1} GiB plus 10 GiB to spare, but only {1:N1} GiB is free for {2}. Free some space and rerun.' -f ($plan.needed / 1GB), ($plan.free / 1GB), $plan.cache)
    }
    Write-Host ('Downloading Qwen4-35B-A3B {0}: {1:N1} GiB remaining, into {2}' -f $quant, ($plan.needed / 1GB), $plan.cache)
    & $uv tool run --python $python --from 'huggingface_hub==2.8.0' hf download $model @files --revision main
    if ($LASTEXITCODE -ne 0) { throw 'Model download failed. Rerun to continue; files that finished are kept.' }
}

Set-Content -LiteralPath $shortcut -Encoding ascii -Value @('[InternetShortcut]', "URL=$modelLink&file=$($files[0])")

# Unsloth keeps the start settings of a model in its database, which exists only after its first launch.
if (-not $SkipModel) {
    $studio = Join-Path $env:USERPROFILE '.unsloth\studio'
    $unslothPython = Join-Path $studio 'unsloth_studio\Scripts\python.exe'
    $ready = Join-Path $studio 'studio.db.verified'
    if (-not (Test-Path -LiteralPath $ready)) {
        Write-Host 'Opening Unsloth, which now downloads its own engine ...'
        # Otherwise its first launch waits for someone to allow this change.
        Set-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\FileSystem' -Name LongPathsEnabled -Value 1
        # Explorer starts it without administrator rights.
        explorer.exe $shortcut
        for ($i = 0; $i -lt 360 -and -not (Test-Path -LiteralPath $ready); $i++) { Start-Sleep -Seconds 10 }
    }
    if (-not (Test-Path -LiteralPath $ready)) { throw 'Unsloth did not finish its first launch within an hour. Open "Local AI (Qwen4)", let it finish and rerun.' }
    # Unsloth does not start from a Windows system folder.
    Push-Location -LiteralPath $env:USERPROFILE
    try {
        & $unslothPython (Join-Path $repo 'local_ai\unsloth_settings.py') $Hardware
        if ($LASTEXITCODE -ne 0) { throw 'Could not save the start settings of the model in Unsloth; see the message above.' }
    } finally { Pop-Location }
}
Write-Host 'Open "Local AI (Qwen4)" on the desktop. If Unsloth is still setting itself up, let it finish and stay online.'
if ($SkipModel) { Write-Host 'The model was not downloaded; Unsloth needs it before you can chat.' }
Write-Host 'To use a skill, mention it in your message, for example @scientific-writing.'
