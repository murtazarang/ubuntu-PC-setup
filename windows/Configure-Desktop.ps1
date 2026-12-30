# Configure native Windows equivalents to the requested GNOME utilities.
[CmdletBinding()]
param([string]$PowerToysPath = '', [string]$EverythingPath = '')
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$registry = 'HKCU:\Software\Microsoft\Clipboard'
New-Item -Path $registry -Force | Out-Null
New-ItemProperty -Path $registry -Name 'EnableClipboardHistory' -Value 1 -PropertyType DWord -Force | Out-Null

$candidates = @(
    (Join-Path $env:ProgramFiles 'PowerToys\PowerToys.exe'),
    (Join-Path $env:LOCALAPPDATA 'PowerToys\PowerToys.exe')
)
if (${env:ProgramFiles(x86)}) { $candidates += Join-Path ${env:ProgramFiles(x86)} 'PowerToys\PowerToys.exe' }
. (Join-Path $PSScriptRoot 'Find-DesktopExecutable.ps1')
$runner = Find-DesktopExecutable -Name 'PowerToys.exe' -Fallbacks $candidates -ExplicitPath $PowerToysPath
$settings = Join-Path $env:LOCALAPPDATA 'Microsoft\PowerToys'
function Test-PowerToysRunning { return [bool](Get-Process -Name PowerToys,PowerToys.Settings -ErrorAction SilentlyContinue) }
# PowerToys' own installer starts it, and a running PowerToys can overwrite its settings files.
# Ask it to exit normally, as its updater does, by closing its tray window. Never end it by force.
# https://github.com/microsoft/PowerToys/blob/v0.103.3622/src/Update/PowerToys.Update.cpp
if (Test-PowerToysRunning) {
    Write-Host 'Closing PowerToys to configure it. It is started again afterwards.'
    $native = Add-Type -Namespace PCSetup -Name TrayWindow -PassThru -MemberDefinition @'
[DllImport("user32.dll", CharSet = CharSet.Unicode)]
public static extern IntPtr FindWindow(string className, string windowName);
[DllImport("user32.dll")]
public static extern bool PostMessage(IntPtr window, uint message, IntPtr wParam, IntPtr lParam);
'@
    for ($i = 0; $i -lt 60 -and (Test-PowerToysRunning); $i++) {
        $window = $native::FindWindow('PToyTrayIconWindow', [NullString]::Value)
        # 0x10 is WM_CLOSE.
        if ($window -ne [IntPtr]::Zero) { [void]$native::PostMessage($window, 0x10, [IntPtr]::Zero, [IntPtr]::Zero) }
        Start-Sleep -Seconds 1
    }
}
if (Test-PowerToysRunning) {
    throw 'PowerToys is still running; settings were not changed. Exit it from its tray icon, then run setup again.'
}
# Merge source-defined JSON to retain existing plugin configuration and all
# unrelated settings; this path does not require enabling DSC. PowerToys uses its
# own defaults for every setting that is missing, so it need not run first.
$uv = (Get-Command uv.exe -CommandType Application -ErrorAction Stop).Source
& $uv run --no-project python (Join-Path $PSScriptRoot 'configure_powertoys.py') $settings
if ($LASTEXITCODE -ne 0) { throw 'PowerToys settings merge failed.' }
& (Join-Path $PSScriptRoot 'Install-Everything.ps1') -EverythingPath $EverythingPath
Start-Process -FilePath $runner
Write-Host 'Configured clipboard history (Win+V), PowerToys Run (Win+F2), and the Awake tray utility.'
Write-Host 'Awake is enabled; select a keep-awake duration from its tray menu when needed.'
