#Requires -Version 5.1
# Starts PC Setup and continues it after a restart. Runs in the Windows PowerShell of a new Windows.
# Keep this file plain ASCII: Windows PowerShell 5.1 misreads other characters.
[CmdletBinding()]
param(
    # The PC this setup file was made for.
    [Parameter(Mandatory = $true)][ValidateSet('NvidiaSingle','NvidiaDual','Intel')][string]$Hardware,
    # Only check whether setup can run here and change nothing. The installer uses this before it
    # copies anything; if setup cannot run, the reason is written to this file.
    [string]$CheckFile = ''
)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'
$taskName = 'PC Setup'
$windowsPowerShell = Join-Path $env:SystemRoot 'System32\WindowsPowerShell\v1.0\powershell.exe'
$selfArguments = "-NoProfile -ExecutionPolicy Bypass -File `"$PSCommandPath`" -Hardware $Hardware"
$log = ''
$alone = $false

function Write-Log([string]$Text) {
    if ($log) { Add-Content -LiteralPath $log -Value "$(Get-Date -Format 'HH:mm:ss') $Text" -Encoding UTF8 }
}
function Show-Line([string]$Text) {
    Write-Host $Text
    Write-Log $Text
}
# The last message asks the person to double-click the file again if something failed. That must
# work while the message is still open.
function Exit-SetupLock {
    if ($alone) { $mutex.ReleaseMutex(); $script:alone = $false }
}
function Stop-Setup([string]$Text) {
    if ($CheckFile) {
        Set-Content -LiteralPath $CheckFile -Value $Text -Encoding ASCII
    } else {
        Show-Line $Text
        Exit-SetupLock
        [PCSetup.Native]::ShowMessage($Text, $true)
    }
    exit 1
}

# Which of the three PCs this is, from the hardware IDs of its graphics cards. Windows knows
# these before a graphics driver is installed. Returns nothing for any other PC.
# run.ps1 has the same function, because it runs without any other file.
function Get-SetupHardware([string[]]$DeviceIds) {
    $ids = @($DeviceIds | Sort-Object -Unique)
    $arcB580 = @($ids -like 'PCI\VEN_8086&DEV_E20B&*').Count
    $rtx3080 = @($ids -like 'PCI\VEN_10DE&DEV_2206&*').Count
    $rtx3060 = @($ids -like 'PCI\VEN_10DE&DEV_2504&*').Count
    switch ("$rtx3080/$arcB580/$rtx3060") {
        '1/0/0' { return 'NvidiaSingle' }
        '0/1/0' { return 'Intel' }
        '0/0/2' { return 'NvidiaDual' }
    }
}
# Why this setup file must not run on the PC that was found; nothing if it is the right one.
function Get-WrongPCReason([string]$Expected, [string]$Found) {
    if ($Found -eq $Expected) { return }
    $files = @{ NvidiaSingle = 'PC-3080-Setup.exe'; Intel = 'PC-B580-Setup.exe'; NvidiaDual = 'PC-3060-Setup.exe' }
    if ($Found) { return "This setup file belongs to another PC. Please use $($files[$Found]) on this one. Nothing was changed." }
    return 'This setup is made for three specific PCs, and this is not one of them. Nothing was changed.'
}

function Register-SetupTask([string]$UserSid) {
    if (Get-ScheduledTask -TaskName $taskName -ErrorAction SilentlyContinue) { return }
    # The account is given by its ID, because its full name changes when setup renames the PC.
    # Without a priority, Windows runs a task's programs and downloads with low priority.
    Register-ScheduledTask -TaskName $taskName -ErrorAction Stop `
        -Action (New-ScheduledTaskAction -Execute $windowsPowerShell -Argument $selfArguments) `
        -Trigger (New-ScheduledTaskTrigger -AtLogOn -User $UserSid) `
        -Principal (New-ScheduledTaskPrincipal -UserId $UserSid -LogonType Interactive -RunLevel Highest) `
        -Settings (New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit ([TimeSpan]::Zero) -MultipleInstances IgnoreNew -Priority 5) | Out-Null
}

function Test-Internet {
    # The first address is the one Windows itself uses to find out whether it is online.
    try {
        if ((Invoke-WebRequest -UseBasicParsing -TimeoutSec 15 -Uri 'http://www.msftconnecttest.com/connecttest.txt').Content -eq 'Microsoft Connect Test') { return $true }
    } catch { Write-Log "Internet check: $($_.Exception.Message)" }
    try { return (Invoke-WebRequest -UseBasicParsing -TimeoutSec 15 -Uri 'https://github.com').StatusCode -eq 200 }
    catch { Write-Log "Internet check: $($_.Exception.Message)"; return $false }
}
function Wait-Internet {
    if (Test-Internet) { return }
    Show-Line 'There is no internet yet. Please connect this PC to the internet; setup then goes on by itself.'
    while (-not (Test-Internet)) { Start-Sleep -Seconds 10 }
    Show-Line 'The internet works.'
}

function Test-WinGet {
    if (-not (Get-Command winget.exe -CommandType Application -ErrorAction SilentlyContinue)) { return $false }
    try { & winget.exe --version | Out-Null; return $LASTEXITCODE -eq 0 } catch { return $false }
}
function Wait-WinGet {
    # Windows adds WinGet in the background after the first sign-in. Asking for it is documented at
    # https://learn.microsoft.com/windows/package-manager/winget/
    for ($i = 0; -not (Test-WinGet); $i++) {
        if ($i -eq 0) { Show-Line 'Windows is still getting ready to install apps. This can take a few minutes.' }
        if ($i -eq 60) {
            Stop-Setup 'Windows is not ready to install apps yet. Open the Microsoft Store, let it install its updates, restart the PC and sign in. If PC Setup does not start by itself, double-click the setup file again.'
        }
        if ($i % 6 -eq 0) {
            try { Add-AppxPackage -RegisterByFamilyName -MainPackage Microsoft.DesktopAppInstaller_8wekyb3d8bbwe -ErrorAction Stop }
            catch { Write-Log "WinGet registration: $($_.Exception.Message)" }
        }
        Start-Sleep -Seconds 10
    }
}

# WinGet defaults to MSIX from PowerShell 7.6; support MSIX and MSI.
function Test-PowerShell7Candidate([string]$Path) {
    if (-not $Path -or -not (Test-Path -LiteralPath $Path -PathType Leaf)) { return $false }
    try {
        $version = @(& $Path -NoProfile -NonInteractive -Command '$PSVersionTable.PSVersion.Major' 2>$null)
        return $LASTEXITCODE -eq 0 -and $version.Count -eq 1 -and "$($version[0])" -match '^[0-9]+$' -and [int]$version[0] -ge 7
    } catch { return $false }
}
function Find-PowerShell7 {
    $command = Get-Command pwsh.exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($command -and (Test-PowerShell7Candidate $command.Source)) { return $command.Source }
    $msi = Join-Path $env:ProgramFiles 'PowerShell\7\pwsh.exe'
    if (Test-PowerShell7Candidate $msi) { return $msi }
    if (Get-Command Get-AppxPackage -ErrorAction SilentlyContinue) {
        $packages = @(Get-AppxPackage -Name Microsoft.PowerShell -ErrorAction Stop | Sort-Object Version -Descending)
        foreach ($package in $packages) {
            if (-not $package.InstallLocation) { continue }
            $exe = Join-Path $package.InstallLocation 'pwsh.exe'
            if (Test-PowerShell7Candidate $exe) { return $exe }
        }
    }
    return $null
}
function Get-PowerShell7 {
    $candidate = Find-PowerShell7
    if ($candidate) { return $candidate }
    Show-Line 'Getting a tool that setup needs. This takes a few minutes.'
    $output = @(& winget.exe install --id Microsoft.PowerShell --exact --source winget --accept-source-agreements --accept-package-agreements --no-upgrade --disable-interactivity)
    $code = '0x{0:X8}' -f ([long]$LASTEXITCODE -band 0xFFFFFFFFL)
    # Skip the lines that only draw a progress bar.
    $output | Where-Object { $_ -match '[A-Za-z]{3}' } | ForEach-Object { Write-Log $_ }
    if ($code -notin @('0x00000000','0x8A150061','0x8A15010D')) { throw "PowerShell 7 installation failed ($code)." }
    $candidate = Find-PowerShell7
    if (-not $candidate) { throw 'PowerShell 7 was not located after installation.' }
    return $candidate
}

function Restart-ForSetup {
    Show-Line ''
    Show-Line 'Windows needs to restart now. Please save anything you have open.'
    Show-Line 'After the restart, just sign in again. Setup goes on by itself.'
    foreach ($left in 60, 50, 40, 30, 20, 10) {
        Write-Host "Restart in $left seconds"
        Start-Sleep -Seconds 10
    }
    try { Restart-Computer -Force -ErrorAction Stop }
    catch {
        Write-Log "Restart: $($_.Exception.Message)"
        Stop-Setup 'Please restart this PC now and sign in again. Setup then goes on by itself.'
    }
}

Add-Type -TypeDefinition @'
using System;
using System.Runtime.InteropServices;
namespace PCSetup {
    public static class Native {
        [DllImport("kernel32.dll")] static extern uint SetThreadExecutionState(uint flags);
        [DllImport("kernel32.dll")] static extern IntPtr GetStdHandle(int id);
        [DllImport("kernel32.dll")] static extern bool GetConsoleMode(IntPtr console, out uint mode);
        [DllImport("kernel32.dll")] static extern bool SetConsoleMode(IntPtr console, uint mode);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)] static extern int MessageBoxW(IntPtr owner, string text, string title, uint type);
        [DllImport("wtsapi32.dll", CharSet = CharSet.Unicode)] static extern bool WTSQuerySessionInformationW(IntPtr server, int session, int info, out IntPtr buffer, out int bytes);
        [DllImport("wtsapi32.dll")] static extern void WTSFreeMemory(IntPtr buffer);

        // ES_CONTINUOUS | ES_SYSTEM_REQUIRED: no sleep until this program ends. No setting is changed.
        public static void KeepAwake() { SetThreadExecutionState(0x80000001); }

        // Without this, one click in the window (QuickEdit, 0x40) stops all output, and setup with it.
        public static void IgnoreClicks() {
            IntPtr input = GetStdHandle(-10);
            uint mode;
            if (GetConsoleMode(input, out mode)) SetConsoleMode(input, (mode & ~0x40u) | 0x80u);
        }

        // In front of other windows (0x50000), with a warning (0x30) or information (0x40) sign.
        public static void ShowMessage(string text, bool warning) {
            MessageBoxW(IntPtr.Zero, text, "PC Setup", 0x50000u | (warning ? 0x30u : 0x40u));
        }

        static string SessionText(int info) {
            IntPtr buffer; int bytes;
            if (!WTSQuerySessionInformationW(IntPtr.Zero, -1, info, out buffer, out bytes)) return "";
            try { return Marshal.PtrToStringUni(buffer); } finally { WTSFreeMemory(buffer); }
        }
        // DOMAIN\name of the person signed in to this Windows session.
        public static string SignedInUser() { return SessionText(7) + "\\" + SessionText(5); }
    }
}
'@

try {
    $identity = [Security.Principal.WindowsIdentity]::GetCurrent()
    $principal = New-Object Security.Principal.WindowsPrincipal($identity)
    if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
        # The Start menu entry starts without administrator rights, so ask Windows for them.
        try { Start-Process -FilePath $windowsPowerShell -Verb RunAs -ArgumentList $selfArguments }
        catch { Stop-Setup 'PC Setup needs your permission. Please start it again and choose Yes when Windows asks.' }
        exit 0
    }
    if ([PCSetup.Native]::SignedInUser() -ne $identity.Name) {
        Stop-Setup 'Your Windows account may not install apps for this PC. Sign in with an administrator account and start PC Setup there. Nothing was changed.'
    }
    # Windows releases this when the program ends, however it ends.
    $mutex = New-Object Threading.Mutex($false, 'Global\PCSetup')
    try { $alone = $mutex.WaitOne(0) } catch [Threading.AbandonedMutexException] { $alone = $true }
    if (-not $alone) { Stop-Setup 'PC Setup is already running. Please look for its window and leave it open.' }

    # A card can be missing for a moment while Windows installs its driver.
    for ($i = 0; ; $i++) {
        $found = Get-SetupHardware @(Get-CimInstance -ClassName Win32_VideoController | ForEach-Object { $_.PNPDeviceID })
        if ($found -or $i -eq 5) { break }
        Start-Sleep -Seconds 3
    }
    $reason = Get-WrongPCReason $Hardware $found
    if ($reason) { Stop-Setup $reason }
    if ($CheckFile) { exit 0 }

    $logFolder = Join-Path $env:ProgramData ('PC-Setup\Logs\' + (Get-Date -Format 'yyyy-MM-dd_HHmmss'))
    New-Item -ItemType Directory -Force -Path $logFolder | Out-Null
    $log = Join-Path $logFolder 'setup.log'
    [PCSetup.Native]::KeepAwake()
    [PCSetup.Native]::IgnoreClicks()
    # WinGet and uv write UTF-8. The programs started from here use the same console.
    [Console]::OutputEncoding = New-Object Text.UTF8Encoding($false)
    $Host.UI.RawUI.WindowTitle = 'PC Setup'

    Show-Line 'PC Setup'
    Show-Line 'Everything installs by itself. This can take several hours.'
    Show-Line 'Please leave this window open and the PC connected to the internet.'
    Show-Line 'If the PC restarts, just sign in again. Setup goes on by itself.'
    Show-Line ''
    Register-SetupTask $identity.User.Value
    Wait-Internet
    Wait-WinGet
    $pwsh = Get-PowerShell7
    & $pwsh -NoProfile -NonInteractive -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'Setup.ps1') -Hardware $Hardware -LogFolder $logFolder
    $code = $LASTEXITCODE
    if ($code -eq 3010) { Restart-ForSetup; exit 0 }
    if ($code -ne 0) { throw "Setup.ps1 ended with code $code." }
    # First remove the task: the PC may be switched off while the message is still open.
    Unregister-ScheduledTask -TaskName $taskName -Confirm:$false -ErrorAction Stop
    Exit-SetupLock
    [PCSetup.Native]::ShowMessage((Get-Content -LiteralPath (Join-Path $logFolder 'summary.txt') -Raw -Encoding UTF8), $false)
} catch {
    Write-Log "$($_ | Out-String)$($_.ScriptStackTrace)"
    $help = if ($log) { " If this happens again, send your helper this folder: $logFolder" } else { '' }
    Stop-Setup "Something went wrong and setup had to stop. Restart the PC and sign in. If PC Setup does not start by itself, double-click the setup file again.$help"
}
