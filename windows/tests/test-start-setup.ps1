# Runs single functions of Start-Setup.ps1 with inert replacements. The script itself never runs:
# no task, message window, download or restart. Works in Windows PowerShell 5.1 and PowerShell 7.
$ErrorActionPreference = 'Stop'
$windows = Split-Path $PSScriptRoot -Parent
function Assert-Start($Condition, [string]$Message) { if (-not $Condition) { throw "Assertion failed: $Message" } }
function Get-FunctionText([string]$File, [string]$Name) {
    $errors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile((Join-Path $windows $File), [ref]$null, [ref]$errors)
    Assert-Start ($errors.Count -eq 0) "$File must parse: $errors"
    $found = @($ast.FindAll({ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] -and $node.Name -eq $Name }, $true))
    Assert-Start ($found.Count -eq 1) "$File must define $Name once."
    return $found[0].Extent.Text
}
foreach ($name in 'Get-SetupHardware', 'Get-WrongPCReason', 'Restart-ForSetup', 'Register-SetupTask') {
    Invoke-Expression (Get-FunctionText 'Start-Setup.ps1' $name)
}
Assert-Start (((Get-FunctionText 'run.ps1' 'Get-SetupHardware') -replace '\s+', ' ') -ceq ((Get-FunctionText 'Start-Setup.ps1' 'Get-SetupHardware') -replace '\s+', ' ')) 'run.ps1 and Start-Setup.ps1 must recognise PCs in the same way.'

# Which PC is it?
$arc = 'PCI\VEN_8086&DEV_E20B&SUBSYS_60011849&REV_00\6&1'
$uhd730 = 'PCI\VEN_8086&DEV_4682&SUBSYS_7D911462&REV_0C\3&1'
$rtx3080 = 'PCI\VEN_10DE&DEV_2206&SUBSYS_38971462&REV_A1\4&1'
$rtx3060 = 'PCI\VEN_10DE&DEV_2504&SUBSYS_39731462&REV_A1\4&1'
$otherRtx3060 = 'PCI\VEN_10DE&DEV_2504&SUBSYS_39731462&REV_A1\5&2'
$rtx4090 = 'PCI\VEN_10DE&DEV_2684&SUBSYS_1&REV_A1\4&1'
$remoteDisplay = 'SWD\REMOTEDISPLAYENUM\RDPIDD_INDIRECTDISPLAY'
foreach ($case in @(
    @{ Cards = @($rtx3080); PC = 'NvidiaSingle' },
    @{ Cards = @($uhd730, $arc); PC = 'Intel' },
    @{ Cards = @($arc); PC = 'Intel' },
    @{ Cards = @($rtx3060, $otherRtx3060, $remoteDisplay); PC = 'NvidiaDual' },
    @{ Cards = @($null, $rtx3080); PC = 'NvidiaSingle' },
    @{ Cards = @($rtx3060); PC = '' },
    @{ Cards = @($rtx3060, $rtx3060); PC = '' },
    @{ Cards = @($uhd730); PC = '' },
    @{ Cards = @($rtx4090); PC = '' },
    @{ Cards = @($rtx3080, $arc); PC = '' },
    @{ Cards = @(); PC = '' }
)) {
    $found = Get-SetupHardware $case.Cards
    Assert-Start ("$found" -ceq $case.PC) "Cards '$($case.Cards -join ', ')' gave '$found', expected '$($case.PC)'."
}

# The right file on the wrong PC
$files = @{ NvidiaSingle = 'PC-3080-Setup.exe'; Intel = 'PC-B580-Setup.exe'; NvidiaDual = 'PC-3060-Setup.exe' }
foreach ($expected in $files.Keys) {
    Assert-Start (-not (Get-WrongPCReason $expected $expected)) "$expected must be accepted on its own PC."
    Assert-Start ((Get-WrongPCReason $expected '') -like '*not one of them*Nothing was changed*') 'An unknown PC must be refused.'
    foreach ($found in @($files.Keys | Where-Object { $_ -ne $expected })) {
        $reason = Get-WrongPCReason $expected $found
        Assert-Start ($reason.Contains($files[$found]) -and -not $reason.Contains($files[$expected])) "The file for $found must be named: $reason"
    }
}

# The restart: announced first, done once, and explained if Windows refuses it
$StartFixture = @{ Lines = @(); Seconds = 0; Restarts = 0; Refuse = $false; Stopped = '' }
function Show-Line([string]$Text) { $StartFixture.Lines += $Text }
function Write-Log { }
function Start-Sleep { param($Seconds) $StartFixture.Seconds += $Seconds }
function Stop-Setup([string]$Text) { $StartFixture.Stopped = $Text }
function Restart-Computer {
    [CmdletBinding()] param([switch]$Force)
    Assert-Start (($StartFixture.Lines -join ' ') -like '*save anything*sign in again*') 'The restart must be announced first.'
    Assert-Start ($StartFixture.Seconds -ge 30) 'There must be time to save work.'
    $StartFixture.Restarts++
    if ($StartFixture.Refuse) { throw 'fixture refusal' }
}
Restart-ForSetup 6>$null
Assert-Start ($StartFixture.Restarts -eq 1 -and -not $StartFixture.Stopped) 'Windows must be restarted exactly once.'
$StartFixture.Refuse = $true
Restart-ForSetup 6>$null
Assert-Start ($StartFixture.Restarts -eq 2 -and $StartFixture.Stopped -like '*restart this PC now*') 'A refused restart must be explained, not repeated.'

# The task that continues after a restart
$TaskFixture = @{ Exists = $false; Registered = 0 }
$taskName = 'PC Setup'; $windowsPowerShell = 'fixture.exe'; $selfArguments = 'fixture arguments'
function Get-ScheduledTask { [CmdletBinding()] param($TaskName) if ($TaskFixture.Exists) { 'task' } }
function New-ScheduledTaskAction { param($Execute, $Argument) "$Execute $Argument" }
function New-ScheduledTaskTrigger { param([switch]$AtLogOn, $User) "logon=$AtLogOn $User" }
function New-ScheduledTaskPrincipal { param($UserId, $LogonType, $RunLevel) "$UserId $LogonType $RunLevel" }
function New-ScheduledTaskSettingsSet {
    param([switch]$AllowStartIfOnBatteries, [switch]$DontStopIfGoingOnBatteries, [TimeSpan]$ExecutionTimeLimit, $MultipleInstances, $Priority)
    "$AllowStartIfOnBatteries $DontStopIfGoingOnBatteries $($ExecutionTimeLimit.TotalSeconds)"
}
function Register-ScheduledTask {
    [CmdletBinding()] param($TaskName, $Action, $Trigger, $Principal, $Settings)
    $TaskFixture.Registered++
    $TaskFixture.Text = "$TaskName|$Action|$Trigger|$Principal|$Settings"
}
Register-SetupTask 'S-1-5-21-1'
Assert-Start ($TaskFixture.Text -ceq 'PC Setup|fixture.exe fixture arguments|logon=True S-1-5-21-1|S-1-5-21-1 Interactive Highest|True True 0') "Wrong task: $($TaskFixture.Text)"
$TaskFixture.Exists = $true
Register-SetupTask 'S-1-5-21-1'
Assert-Start ($TaskFixture.Registered -eq 1) 'A task that is running this setup must not be replaced.'
Write-Host 'Start-Setup tests passed: PC detection, wrong files, restart and task. Nothing was installed, scheduled or restarted.'
