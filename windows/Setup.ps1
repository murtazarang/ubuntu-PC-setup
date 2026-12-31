#Requires -Version 7.0
#Requires -RunAsAdministrator
# Runs all setup steps of one PC in order. Start-Setup.ps1 starts this and restarts the PC.
# Exit code 0: finished, summary.txt in the log folder says how. 3010: restart Windows, then run this again.
#
# A step is a script that returns on success and throws on failure. It exits with 3010 when
# Windows must restart before the step can be finished; it then runs again after the restart.
# A step that writes a warning is listed as "please check" instead of "ready".
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateSet('NvidiaSingle','NvidiaDual','Intel')][string]$Hardware,
    [Parameter(Mandatory)][string]$LogFolder
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$driverApp = if ($Hardware -eq 'Intel') { 'Intel Driver & Support Assistant' } else { 'NVIDIA App' }
$steps = @(
    @{ Script = 'Install-Updates.ps1'; Name = 'Windows updates (can take long)'; Restarts = 5 }
    @{ Script = 'Install-Drivers.ps1'; Name = $driverApp; Arguments = "-Hardware $Hardware"
       Later = "If you like: open $driverApp and install the newest graphics driver." }
    @{ Script = 'Install-Apps.ps1'; Name = 'Apps'
       Later = 'Open SignalRGB once and choose "Continue as Guest".' }
    @{ Script = 'Initialize-DataDrive.ps1'; Name = 'Hard drive H:'; Arguments = '-NeverErase'; PC = 'NvidiaDual' }
    @{ Script = 'Install-ZeusCast.ps1'; Name = 'ZEUS CAST (temperature display)'; PC = 'Intel' }
    @{ Script = 'Configure-Memory.ps1'; Name = 'Memory' }
    @{ Script = 'Configure-Desktop.ps1'; Name = 'Search and desktop tools' }
    @{ Script = 'Configure-Firefox.ps1'; Name = 'Firefox' }
    @{ Script = 'Configure-Chrome.ps1'; Name = 'Chrome' }
    @{ Script = 'Install-SignalRgbEffects.ps1'; Name = 'Light effects' }
    @{ Script = 'Set-SignalRgbLayout.ps1'; Name = 'Fan lights'; Arguments = "-Hardware $Hardware" }
    @{ Script = 'Install-MiniDisplay.ps1'; Name = 'Mini display'; PC = 'NvidiaSingle' }
    @{ Script = 'Install-Examples.ps1'; Name = 'Example texts and website folder' }
    @{ Script = 'Install-UnslothAI.ps1'; Name = 'Local AI (can take hours)'; Arguments = "-Hardware $Hardware"
       Later = 'Open "Local AI (Qwen4)" on the desktop. If it is still installing, let it finish. Stay online.' }
    @{ Script = 'Install-FastQwen.ps1'; Name = 'Faster local AI (can take an hour)'; Arguments = "-Hardware $Hardware"
       Later = 'In "Local AI (Qwen4)", click "Select model", the cloud symbol and the model there. Then turn on Search and Tools.' }
)
$steps = @($steps | Where-Object { -not $_['PC'] -or $_['PC'] -eq $Hardware })
$pwsh = Join-Path $PSHOME 'pwsh.exe'
$log = Join-Path $LogFolder 'setup.log'
# Its progress bar would fill the log with thousands of lines.
$env:HF_HUB_DISABLE_PROGRESS_BARS = '1'

function Write-Log([string]$Text) {
    Add-Content -LiteralPath $log -Value "$(Get-Date -Format 'HH:mm:ss') $Text" -Encoding utf8
}

# Remembers the result of each step, so that a restart does not repeat finished work.
# A finished run is not continued: starting setup again then checks every step.
$stateFile = Join-Path $env:LOCALAPPDATA 'PCSetup\setup-state.json'
$state = @{ Finished = $false; Results = @{}; Restarts = @{} }
if (Test-Path -LiteralPath $stateFile -PathType Leaf) {
    try {
        $saved = Get-Content -LiteralPath $stateFile -Raw | ConvertFrom-Json -AsHashtable
        if (-not $saved.Finished) { $state = @{ Finished = $false; Results = $saved.Results; Restarts = $saved.Restarts } }
    } catch { Write-Log "The saved progress is not readable, so every step runs again: $($_.Exception.Message)" }
}
function Save-State {
    New-Item -ItemType Directory -Force -Path (Split-Path $stateFile) | Out-Null
    # Replace the file in one go: a power cut must not leave half a file.
    $state | ConvertTo-Json | Set-Content -LiteralPath "$stateFile.new" -Encoding utf8
    Move-Item -LiteralPath "$stateFile.new" -Destination $stateFile -Force
}

# Each step runs in its own PowerShell that writes to files. Its output is for a helper, not for
# the screen, and a program that a step leaves running cannot hold up setup.
function Invoke-Step($Step, [string]$Label, [string]$OutputFile, [string]$ErrorFile) {
    try {
        $arguments = "-NoProfile -NonInteractive -ExecutionPolicy Bypass -File `"$(Join-Path $PSScriptRoot $Step.Script)`" $($Step['Arguments'])"
        $process = Start-Process -FilePath $pwsh -ArgumentList $arguments -NoNewWindow -PassThru -RedirectStandardOutput $OutputFile -RedirectStandardError $ErrorFile
        # Without an open handle, ExitCode can be empty once the step has ended.
        $null = $process.Handle
        $timer = [Diagnostics.Stopwatch]::StartNew()
        while (-not $process.WaitForExit(1000)) {
            Write-Host ("`r$Label - {0:h\:mm\:ss}" -f $timer.Elapsed) -NoNewline
        }
        return $process.ExitCode
    } catch {
        Write-Log "The step could not run: $($_.Exception.Message)"
        return -1
    }
}

for ($i = 0; $i -lt $steps.Count; $i++) {
    $step = $steps[$i]
    $label = "Step $($i + 1) of $($steps.Count): $($step.Name)"
    if ($state.Results[$step.Script] -in 'Ready', 'Check') {
        Write-Host "$label - already done"
        continue
    }

    # Refresh persisted paths without discarding process-only entries or precedence.
    $pathEntries = [System.Collections.Generic.List[string]]::new()
    foreach ($pathSource in @(
        $env:Path,
        [Environment]::GetEnvironmentVariable('Path','Machine'),
        [Environment]::GetEnvironmentVariable('Path','User'),
        (Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Links'),
        (Join-Path $env:USERPROFILE '.local\bin')
    )) {
        foreach ($entry in ($pathSource -split ';')) {
            if ($entry -and $entry -notin $pathEntries) { $pathEntries.Add($entry) }
        }
    }
    $env:Path = $pathEntries -join ';'
    # End persisted PATH merge

    Write-Host $label -NoNewline
    Write-Log "$($step.Script) started"
    $file = Join-Path $LogFolder ('{0:00}-{1}' -f ($i + 1), [IO.Path]::GetFileNameWithoutExtension($step.Script))
    $code = Invoke-Step $step $label "$file.log" "$file-errors.log"
    Write-Log "$($step.Script) ended with code $code"

    if ($code -eq 3010) {
        $limit = if ($step['Restarts']) { $step['Restarts'] } else { 2 }
        $restarts = 1 + [int]$state.Restarts[$step.Script]
        if ($restarts -le $limit) {
            $state.Restarts[$step.Script] = $restarts
            Save-State
            Write-Host "`r$("$label - needs a restart".PadRight(78))"
            exit 3010
        }
        Write-Log "$($step.Script) still asks for a restart after $limit restarts; setup goes on without it."
    }
    if ($code -ne 0) { $result = 'Failed'; $text = 'did not work' }
    elseif (Select-String -LiteralPath "$file.log" -Pattern '^(\x1b\[[0-9;]*m)*WARNING: ' -CaseSensitive -Quiet) { $result = 'Check'; $text = 'please check' }
    else { $result = 'Ready'; $text = 'ready' }
    $state.Results[$step.Script] = $result
    Save-State
    Write-Host "`r$("$label - $text".PadRight(78))"
}

function Get-StepNames([string]$Result) {
    return @($steps | Where-Object { $state.Results[$_.Script] -eq $Result } | ForEach-Object { "  - $($_.Name -replace ' \(can take .*\)$')" })
}
$ready = @(Get-StepNames 'Ready')
$check = @(Get-StepNames 'Check')
$failed = @(Get-StepNames 'Failed')
$summary = @(if ($failed.Count) { 'PC Setup is finished, but not everything worked.' } else { 'PC Setup is finished.' })
if ($ready.Count) { $summary += @('', 'Ready:') + $ready }
if ($check.Count) { $summary += @('', 'Please check (a part was skipped or left as it was):') + $check }
if ($failed.Count) { $summary += @('', 'Did not work:') + $failed }
if ($check.Count + $failed.Count) {
    $summary += @('', 'To try again, double-click the setup file again. What is ready stays as it is.',
        'If that does not help, send your helper this folder:', "  $LogFolder")
}
$later = @($steps | Where-Object { $_['Later'] -and $state.Results[$_.Script] -ne 'Failed' } | ForEach-Object { "  - $($_.Later)" })
if ($later.Count) { $summary += @('', 'Please do this yourself:') + $later }
Set-Content -LiteralPath (Join-Path $LogFolder 'summary.txt') -Value $summary -Encoding utf8
$state.Finished = $true
Save-State
Write-Host ''
$summary | ForEach-Object { Write-Host $_ }
exit 0
