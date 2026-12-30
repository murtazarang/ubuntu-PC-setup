#Requires -Version 7.0
#Requires -RunAsAdministrator
# Runs the real Setup.ps1 from a temporary folder in which every step is a small stand-in.
# Nothing is installed, renamed or restarted: Setup.ps1 only asks for a restart with its exit code.
$ErrorActionPreference = 'Stop'
$windows = Split-Path $PSScriptRoot -Parent
$root = Join-Path ([IO.Path]::GetTempPath()) ('setup-steps-' + [guid]::NewGuid())
$setup = Join-Path $root 'windows\Setup.ps1'
$logs = Join-Path $root 'logs'
$stateFile = Join-Path $root 'local\PCSetup\setup-state.json'
$standIn = @'
param([string]$Hardware = '', [switch]$NeverErase)
$name = [IO.Path]::GetFileNameWithoutExtension($PSCommandPath)
Add-Content -LiteralPath "$env:PCSETUP_TEST\calls.txt" -Value ("$name $Hardware$(if ($NeverErase) { 'NeverErase' })".Trim())
$mode = if (Test-Path "$env:PCSETUP_TEST\$name.mode") { Get-Content "$env:PCSETUP_TEST\$name.mode" }
if ($mode -eq 'fail') { throw 'fixture failure' }
if ($mode -eq 'warn') { Write-Warning 'fixture warning' }
if ($mode -eq 'restart') { exit 3010 }
Write-Host 'fixture output'
'@
function Assert-Steps($Condition, [string]$Message) { if (-not $Condition) { throw "Assertion failed: $Message" } }
function Set-Mode([string]$Step, [string]$Mode) { Set-Content -LiteralPath (Join-Path $root "$Step.mode") -Value $Mode }
function Reset-Fixture {
    Remove-Item -Path (Join-Path $root '*.mode') -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $stateFile -ErrorAction SilentlyContinue
}
function Invoke-Setup([string]$Hardware) {
    $calls = Join-Path $root 'calls.txt'
    Remove-Item -LiteralPath $calls -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $logs -Recurse -Force -ErrorAction SilentlyContinue
    New-Item -ItemType Directory -Path $logs | Out-Null
    $global:LASTEXITCODE = -1
    & $setup -Hardware $Hardware -LogFolder $logs *> (Join-Path $root 'screen.txt')
    $summary = Join-Path $logs 'summary.txt'
    return [pscustomobject]@{
        Code = $LASTEXITCODE
        Calls = @(if (Test-Path -LiteralPath $calls) { Get-Content -LiteralPath $calls })
        Screen = Get-Content -LiteralPath (Join-Path $root 'screen.txt') -Raw
        Summary = $(if (Test-Path -LiteralPath $summary) { Get-Content -LiteralPath $summary -Raw } else { '' })
        State = Get-Content -LiteralPath $stateFile -Raw | ConvertFrom-Json -AsHashtable
    }
}
function Assert-Calls($Run, [string[]]$Expected, [string]$Case) {
    Assert-Steps (($Run.Calls -join ', ') -ceq ($Expected -join ', ')) "$Case ran the wrong steps: $($Run.Calls -join ', ')"
}
function Get-Expected([string]$Hardware) {
    return @(
        'Install-Updates', "Install-Drivers $Hardware", "Set-PCName $Hardware", 'Install-Apps'
        if ($Hardware -eq 'NvidiaDual') { 'Initialize-DataDrive NeverErase' }
        if ($Hardware -eq 'Intel') { 'Install-ZeusCast' }
        'Configure-Memory', 'Configure-Desktop', 'Configure-Firefox', 'Configure-Chrome', 'Install-SignalRgbEffects', "Set-SignalRgbLayout $Hardware"
        if ($Hardware -eq 'NvidiaSingle') { 'Install-MiniDisplay' }
        "Install-UnslothAI $Hardware"
    )
}

$oldLocalAppData = $env:LOCALAPPDATA
$oldPath = $env:Path
try {
    New-Item -ItemType Directory -Force -Path (Split-Path $setup), (Join-Path $root 'local') | Out-Null
    $env:LOCALAPPDATA = Join-Path $root 'local'
    $env:PCSETUP_TEST = $root
    Copy-Item -LiteralPath (Join-Path $windows 'Setup.ps1') -Destination $setup
    $scripts = @([regex]::Matches((Get-Content -LiteralPath $setup -Raw), "Script = '([\w-]+\.ps1)'") | ForEach-Object { $_.Groups[1].Value })
    Assert-Steps ($scripts.Count -eq 14) "Setup.ps1 must list 14 steps, found $($scripts.Count)."
    foreach ($script in $scripts) { Set-Content -LiteralPath (Join-Path (Split-Path $setup) $script) -Value $standIn }

    # Each PC gets its own steps, in order; a finished setup that is started again checks all of them.
    foreach ($hardware in 'NvidiaSingle', 'Intel', 'NvidiaDual') {
        Reset-Fixture
        $run = Invoke-Setup $hardware
        Assert-Calls $run (Get-Expected $hardware) $hardware
        Assert-Steps ($run.Code -eq 0 -and $run.State.Finished) "$hardware must finish, got $($run.Code)."
        Assert-Steps ($run.Summary -like '*Ready:*Local AI*Please do this yourself:*Continue as Guest*Local AI (Qwen4)*' -and $run.Summary -notlike '*Did not work*' -and $run.Summary -notlike '*Please check*') "$hardware summary: $($run.Summary)"
        Assert-Steps ($run.Screen.Contains("Step $($run.Calls.Count) of $($run.Calls.Count): ") -and -not $run.Screen.Contains('fixture output')) "The screen must show progress, not the output of steps: $($run.Screen)"
    }
    Assert-Steps (@(Select-String -Path (Join-Path $logs '*.log') -Pattern 'fixture output').Count -eq $run.Calls.Count) 'The output of every step must be in the log folder.'
    Assert-Calls (Invoke-Setup 'NvidiaDual') (Get-Expected 'NvidiaDual') 'Starting a finished setup again'

    # A failed step does not stop the others and is tried again by the next run.
    Reset-Fixture
    Set-Mode 'Install-Apps' 'fail'
    Set-Mode 'Configure-Chrome' 'warn'
    $run = Invoke-Setup 'Intel'
    Assert-Calls $run (Get-Expected 'Intel') 'A run with a failed step'
    Assert-Steps ($run.Code -eq 0) 'A failed step must not end setup.'
    Assert-Steps ($run.Summary -like '*Ready:*Please check*- Chrome*Did not work:*- Apps*double-click the setup file again*') "The summary must name the failed step: $($run.Summary)"
    Assert-Steps ($run.Summary -notlike '*Continue as Guest*') 'Nobody can open an app that was not installed.'
    Assert-Steps ((Get-Content -Raw (Join-Path $logs '04-Install-Apps-errors.log')).Contains('fixture failure')) 'The reason must be in the log folder.'
    Set-Mode 'Install-Apps' 'ok'
    $run = Invoke-Setup 'Intel'
    Assert-Steps ($run.Calls -contains 'Install-Apps' -and $run.Summary -notlike '*Did not work*') 'The failed step must be tried again.'

    # After a restart, finished steps are skipped; the interrupted and the failed step run again.
    Reset-Fixture
    Set-Mode 'Install-Drivers' 'fail'
    Set-Mode 'Install-Apps' 'restart'
    $run = Invoke-Setup 'NvidiaSingle'
    Assert-Calls $run @('Install-Updates', 'Install-Drivers NvidiaSingle', 'Set-PCName NvidiaSingle', 'Install-Apps') 'A step that needs a restart'
    Assert-Steps ($run.Code -eq 3010 -and -not $run.Summary) 'A restart must be asked for at once.'
    Assert-Steps (-not $run.State.Finished -and $run.State.Restarts['Install-Apps.ps1'] -eq 1) 'The restart must be remembered.'
    Set-Mode 'Install-Drivers' 'ok'
    Set-Mode 'Install-Apps' 'ok'
    $run = Invoke-Setup 'NvidiaSingle'
    Assert-Calls $run @(Get-Expected 'NvidiaSingle' | Where-Object { $_ -notin 'Install-Updates', 'Set-PCName NvidiaSingle' }) 'Continuing after a restart'
    Assert-Steps ($run.Code -eq 0 -and $run.Screen -like '*Step 1 of 12: Windows updates*already done*') 'Continuing must finish setup.'

    # Windows may ask for a restart forever; setup must not.
    foreach ($case in @(@{ Step = 'Install-Updates'; Limit = 5 }, @{ Step = 'Install-Drivers'; Limit = 2 })) {
        Reset-Fixture
        Set-Mode $case.Step 'restart'
        for ($i = 1; $i -le $case.Limit; $i++) { Assert-Steps ((Invoke-Setup 'NvidiaDual').Code -eq 3010) "Restart $i of $($case.Step) must be allowed." }
        $run = Invoke-Setup 'NvidiaDual'
        Assert-Steps ($run.Code -eq 0 -and $run.Calls[-1] -eq 'Install-UnslothAI NvidiaDual') "$($case.Step) must not restart the PC more than $($case.Limit) times."
        Assert-Steps ($run.Summary -like '*Did not work:*') "$($case.Step) must be reported as unfinished."
    }

    # Damaged progress starts over.
    Reset-Fixture
    Set-Content -LiteralPath $stateFile -Value '{ "Finished": fal'
    Assert-Calls (Invoke-Setup 'Intel') (Get-Expected 'Intel') 'Damaged progress'

    # The PC name step, with the registry and the rename replaced
    $NameFixture = @{}
    function Get-ItemProperty { param($LiteralPath) return [pscustomobject]@{ ComputerName = $NameFixture.Current } }
    function Rename-Computer { [CmdletBinding()] param($NewName, [switch]$Force) $NameFixture.New = $NewName }
    foreach ($case in @(
        @('DESKTOP-AB12CD3', 'NvidiaSingle', 'PC-3080'), @('WIN-1234', 'Intel', 'PC-B580'), @('PC', 'NvidiaDual', 'PC-3060'),
        @('PC-3080', 'NvidiaSingle', ''), @('GAMING', 'Intel', ''), @('MYDESKTOP-1', 'Intel', ''), @('PCS', 'Intel', '')
    )) {
        $NameFixture.Current = $case[0]; $NameFixture.New = ''
        & (Join-Path $windows 'Set-PCName.ps1') -Hardware $case[1] 6>$null
        Assert-Steps ($NameFixture.New -ceq $case[2]) "$($case[0]) became '$($NameFixture.New)', expected '$($case[2])'."
    }
    $global:LASTEXITCODE = 0
    Write-Host 'Setup step tests passed: order, failures, continuing, restart limits, damaged progress and PC name. Nothing was installed, renamed or restarted.'
} finally {
    $env:LOCALAPPDATA = $oldLocalAppData
    $env:Path = $oldPath
    Remove-Item -LiteralPath Env:PCSETUP_TEST -ErrorAction SilentlyContinue
    Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
}
