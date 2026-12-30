# Run the real installer from a temporary copy with inert winget and uv commands.
# No application, network request, model or user file is touched.
$ErrorActionPreference = 'Stop'
$windows = Split-Path $PSScriptRoot -Parent
$UnslothFixture = @{}
function Assert-Unsloth($Condition, $Message) {
    if (-not $Condition) { throw "Assertion failed: $Message" }
}
function Get-Command {
    param($Name, $CommandType, $ErrorAction)
    switch ($Name) {
        'uv.exe' { [pscustomobject]@{Source='Invoke-UnslothUv'} }
        'git.exe' { [pscustomobject]@{Source='unused-git'} }
        default { throw "Unexpected command lookup: $Name" }
    }
}
function winget.exe {
    $UnslothFixture.Winget.Add($args -join ' ')
    $global:LASTEXITCODE = $UnslothFixture.WingetExit
}
function Invoke-UnslothUv {
    $global:LASTEXITCODE = 0
    if ($args[0] -eq 'python') {
        $UnslothFixture.Uv.Add("python $($args[1])")
        if ($args[1] -eq 'find') { $UnslothFixture.Python }
    } elseif ($args[0] -eq 'run' -and $args -contains 'install') {
        $UnslothFixture.Uv.Add('skills')
        $UnslothFixture.SkillArguments = @($args)
        $global:LASTEXITCODE = $UnslothFixture.SkillsExit
    } elseif ($args[0] -eq 'run' -and $args -contains '-c') {
        $UnslothFixture.Uv.Add('plan')
        $global:LASTEXITCODE = $UnslothFixture.PlanExit
        if ($UnslothFixture.PlanExit -eq 0) {
            @{cache='C:\fixture\hub'; free=$UnslothFixture.Free; needed=$UnslothFixture.Needed} | ConvertTo-Json -Compress
        }
    } elseif ($args[0] -eq 'tool') {
        $UnslothFixture.Uv.Add('download')
        $UnslothFixture.Download = $args -join ' '
        $global:LASTEXITCODE = $UnslothFixture.DownloadExit
    } else { throw "Unexpected uv call: $args" }
}
function Set-ItemProperty {
    param($LiteralPath, $Name, $Value)
    $UnslothFixture.Registry = "$LiteralPath $Name=$Value"
}
function explorer.exe {
    $UnslothFixture.Opened = $args -join ' '
    if ($UnslothFixture.Launches) { New-Item -ItemType File -Force -Path $verified | Out-Null }
}
function Start-Sleep { param($Seconds) $UnslothFixture.Waited += $Seconds }
function Invoke-UnslothPython {
    $UnslothFixture.Settings = $args -join ' '
    $UnslothFixture.SettingsFolder = (Get-Location).Path
    $global:LASTEXITCODE = $UnslothFixture.SettingsExit
}
function Reset-Fixture {
    $UnslothFixture.Winget = [System.Collections.Generic.List[string]]::new()
    $UnslothFixture.Uv = [System.Collections.Generic.List[string]]::new()
    $UnslothFixture.Download = ''
    $UnslothFixture.SkillArguments = @()
    foreach ($key in 'Registry','Opened','Settings','SettingsFolder') { $UnslothFixture[$key] = '' }
    $UnslothFixture.Launches = $true
    foreach ($key in 'WingetExit','SkillsExit','PlanExit','DownloadExit','SettingsExit','Waited') { $UnslothFixture[$key] = 0 }
    $UnslothFixture.Needed = 40GB
    $UnslothFixture.Free = 100GB
    Remove-Item -LiteralPath $shortcut, $verified -Force -ErrorAction SilentlyContinue
}
function Invoke-Installer([hashtable]$Arguments) {
    try { & $target @Arguments | Out-Null; return '' } catch { return $_.Exception.Message }
}
$temp = Join-Path ([IO.Path]::GetTempPath()) ('unsloth-install-' + [guid]::NewGuid())
$old = @{}
foreach ($key in 'LOCALAPPDATA','USERPROFILE','TEST_DESKTOP') { $old[$key] = [Environment]::GetEnvironmentVariable($key, 'Process') }
try {
    foreach ($folder in 'repo\windows','repo\local_ai','local','user','desktop') {
        New-Item -ItemType Directory -Force -Path (Join-Path $temp $folder) | Out-Null
    }
    # Only the desktop lookup and Unsloth's Python are redirected; everything else is the shipped script.
    $source = Get-Content -LiteralPath (Join-Path $windows 'Install-UnslothAI.ps1') -Raw
    $lookup = "[Environment]::GetFolderPath('DesktopDirectory')"
    Assert-Unsloth ($source.Contains($lookup)) 'Desktop lookup must be redirected for this test.'
    $target = Join-Path $temp 'repo\windows\Install-UnslothAI.ps1'
    Assert-Unsloth ($source.Contains('& $unslothPython (')) "Unsloth's Python must be redirected for this test."
    $source = $source.Replace($lookup, '$env:TEST_DESKTOP').Replace('& $unslothPython (', 'Invoke-UnslothPython (')
    Set-Content -LiteralPath $target -Value $source -Encoding utf8
    foreach ($name in 'unsloth_skills.py','hermes_config.py') {
        Copy-Item -LiteralPath (Join-Path (Split-Path $windows -Parent) "local_ai\$name") -Destination (Join-Path $temp 'repo\local_ai')
    }
    $env:LOCALAPPDATA = Join-Path $temp 'local'
    $env:USERPROFILE = Join-Path $temp 'user'
    $env:TEST_DESKTOP = Join-Path $temp 'desktop'
    $state = Join-Path $env:LOCALAPPDATA 'PCSetup\unsloth'
    $verified = Join-Path $env:USERPROFILE '.unsloth\studio\studio.db.verified'
    $settings = "$(Join-Path $temp 'repo\local_ai\unsloth_settings.py')"
    $shortcut = Join-Path $env:TEST_DESKTOP 'Local AI (Qwen4).url'
    $UnslothFixture.Python = Join-Path $temp 'python.exe'
    Set-Content -LiteralPath $UnslothFixture.Python -Value 'inert'
    $wingetCall = 'install --exact --id UnslothAI.Unsloth --source winget --accept-source-agreements --accept-package-agreements --disable-interactivity --no-upgrade'

    foreach ($case in @(@('Intel','UD-Q4_K_M'), @('NvidiaSingle','UD-Q4_K_XL'), @('NvidiaDual','UD-Q6_K_XL'))) {
        $hardware, $quant = $case
        Reset-Fixture
        $failure = Invoke-Installer @{Hardware=$hardware}
        Assert-Unsloth (-not $failure) "$hardware should succeed: $failure"
        Assert-Unsloth (($UnslothFixture.Winget -join '|') -eq $wingetCall) "$hardware WinGet arguments."
        Assert-Unsloth (($UnslothFixture.Uv -join ',') -eq 'python install,python find,skills,plan,download') "$hardware stage order."
        $shard = "$quant/Qwen4-35B-A3B-$quant-0000{0}-of-00002.gguf"
        $expected = "tool run --python $($UnslothFixture.Python) --from huggingface_hub==2.8.0 hf download unsloth/Qwen4-35B-A3B-GGUF $($shard -f 1) $($shard -f 2) mmproj-F16.gguf --revision main"
        Assert-Unsloth ($UnslothFixture.Download -ceq $expected) "$hardware download: $($UnslothFixture.Download)"
        Assert-Unsloth ($UnslothFixture.Opened -eq $shortcut -and $UnslothFixture.Registry -like '*FileSystem LongPathsEnabled=1') "$hardware must open Unsloth once."
        Assert-Unsloth ($UnslothFixture.Settings -eq "$settings $hardware") "$hardware settings: $($UnslothFixture.Settings)"
        Assert-Unsloth ($UnslothFixture.SettingsFolder -eq $env:USERPROFILE) "Unsloth's Python must run in the user's folder."
        $lines = @(Get-Content -LiteralPath $shortcut)
        Assert-Unsloth ($lines[0] -ceq '[InternetShortcut]' -and $lines[1] -ceq "URL=unsloth://open_from_hf?model=unsloth/Qwen4-35B-A3B-GGUF&file=$($shard -f 1)") "$hardware shortcut: $lines"
        foreach ($path in @((Join-Path $state 'skill-repos'), (Join-Path $env:USERPROFILE '.agents\skills'), (Join-Path $state 'skills.json'))) {
            Assert-Unsloth ($UnslothFixture.SkillArguments -contains $path) "$hardware skill path: $path"
        }
        foreach ($name in 'unsloth_skills.py','hermes_config.py') {
            Assert-Unsloth (Test-Path -LiteralPath (Join-Path $state $name) -PathType Leaf) "$name must be copied to the state folder."
        }
    }

    # Unsloth that is already set up is not opened again; one that never finishes stops setup.
    Reset-Fixture
    New-Item -ItemType File -Force -Path $verified | Out-Null
    $failure = Invoke-Installer @{Hardware='NvidiaDual'}
    Assert-Unsloth (-not $failure -and -not $UnslothFixture.Opened -and $UnslothFixture.Settings) "Ready Unsloth: $failure"
    Reset-Fixture
    $UnslothFixture.Launches = $false
    $failure = Invoke-Installer @{Hardware='NvidiaSingle'}
    Assert-Unsloth ($failure -like 'Unsloth did not finish*' -and $UnslothFixture.Waited -eq 3600 -and -not $UnslothFixture.Settings) "Unfinished Unsloth: $failure"
    Reset-Fixture
    $UnslothFixture.SettingsExit = 1
    $failure = Invoke-Installer @{Hardware='NvidiaSingle'}
    Assert-Unsloth ($failure -like 'Could not save the start settings*') "Settings failure: $failure"

    # An installed app and this setup's own shortcut must not block a rerun.
    foreach ($status in @(0x8A150061L, 0x8A15010DL)) {
        Reset-Fixture
        Set-Content -LiteralPath $shortcut -Value @('[InternetShortcut]', 'URL=unsloth://open_from_hf?model=unsloth/Qwen4-35B-A3B-GGUF&file=old.gguf')
        $UnslothFixture.WingetExit = $status
        $UnslothFixture.Needed = 0
        $UnslothFixture.Free = 1GB
        $failure = Invoke-Installer @{Hardware='Intel'}
        Assert-Unsloth (-not $failure) "Rerun should succeed: $failure"
        Assert-Unsloth ((Get-Content -LiteralPath $shortcut -Raw).Contains('UD-Q4_K_M')) 'Own shortcut should be updated.'
    }

    Reset-Fixture
    $failure = Invoke-Installer @{Hardware='Intel'; SkipModel=$true}
    Assert-Unsloth (-not $failure) "SkipModel should succeed: $failure"
    Assert-Unsloth (($UnslothFixture.Uv -join ',') -eq 'python install,python find,skills') 'SkipModel must not contact Hugging Face.'
    Assert-Unsloth (Test-Path -LiteralPath $shortcut) 'SkipModel still creates the shortcut.'

    # Every failure stops the stages after it and leaves no shortcut.
    foreach ($case in @(
        @{Key='WingetExit'; Value=1; Stages=''; Message='winget UnslothAI.Unsloth failed*'},
        @{Key='SkillsExit'; Value=1; Stages='python install,python find,skills'; Message='Skill installation failed*'},
        @{Key='PlanExit'; Value=1; Stages='python install,python find,skills,plan'; Message='Could not check the model files*'},
        @{Key='Free'; Value=45GB; Stages='python install,python find,skills,plan'; Message='The model download needs*'},
        @{Key='DownloadExit'; Value=1; Stages='python install,python find,skills,plan,download'; Message='Model download failed*'}
    )) {
        Reset-Fixture
        $UnslothFixture[$case.Key] = $case.Value
        $failure = Invoke-Installer @{Hardware='Intel'}
        Assert-Unsloth ($failure -like $case.Message) "$($case.Key) failure: $failure"
        Assert-Unsloth (($UnslothFixture.Uv -join ',') -eq $case.Stages) "$($case.Key) must stop later stages."
        Assert-Unsloth (-not (Test-Path -LiteralPath $shortcut)) "$($case.Key) must not create a shortcut."
    }

    foreach ($url in 'https://example.org/', 'unsloth://open_from_hf?model=unsloth/Other-GGUF') {
        Reset-Fixture
        Set-Content -LiteralPath $shortcut -Value @('[InternetShortcut]', "URL=$url")
        $before = Get-Content -LiteralPath $shortcut -Raw
        $failure = Invoke-Installer @{Hardware='Intel'}
        Assert-Unsloth ($failure -like 'Unrelated shortcut preserved*') "Foreign shortcut failure: $failure"
        Assert-Unsloth ((Get-Content -LiteralPath $shortcut -Raw) -ceq $before) 'Foreign shortcut must stay unchanged.'
        Assert-Unsloth ($UnslothFixture.Winget.Count -eq 0 -and $UnslothFixture.Uv.Count -eq 0) 'Foreign shortcut must stop before installing.'
    }
    Write-Host 'Unsloth installer mock tests passed: model per PC, rerun, skipped model, failure gating, disk space and shortcut ownership.'
    $global:LASTEXITCODE = 0
} finally {
    foreach ($key in $old.Keys) { [Environment]::SetEnvironmentVariable($key, $old[$key], 'Process') }
    Remove-Item -LiteralPath $temp -Recurse -Force -ErrorAction SilentlyContinue
}
