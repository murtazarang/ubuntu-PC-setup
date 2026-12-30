# No application is executed. Registry/PATH discovery is mocked; files are fixtures.
$ErrorActionPreference = 'Stop'
. (Join-Path (Split-Path $PSScriptRoot -Parent) 'Find-DesktopExecutable.ps1')
$DiscoveryFixture = @{ Command = $null; Registered = $null }
function Get-Command { param($Name, $CommandType, $ErrorAction) $DiscoveryFixture.Command }
function Test-Path {
    param($LiteralPath, $PathType)
    if ($LiteralPath -like 'HK*:*') { return [bool]$DiscoveryFixture.Registered }
    Microsoft.PowerShell.Management\Test-Path -LiteralPath $LiteralPath -PathType Leaf
}
function Get-Item {
    param($LiteralPath)
    $item = [pscustomobject]@{ Value = $DiscoveryFixture.Registered }
    $item | Add-Member -MemberType ScriptMethod -Name GetValue -Value { param($Name) $this.Value }
    return $item
}
$dir = Join-Path ([IO.Path]::GetTempPath()) ('desktop-discovery-' + [guid]::NewGuid())
New-Item -ItemType Directory -Path $dir | Out-Null
try {
    $exe = Join-Path $dir 'Everything.exe'
    New-Item -ItemType File -Path $exe | Out-Null
    $DiscoveryFixture.Command = [pscustomobject]@{ Source = $exe }
    if ((Find-DesktopExecutable -Name 'Everything.exe') -ne $exe) { throw 'PATH discovery failed' }
    $DiscoveryFixture.Command = $null
    $DiscoveryFixture.Registered = $exe
    if ((Find-DesktopExecutable -Name 'Everything.exe') -ne $exe) { throw 'App Paths discovery failed' }
    $DiscoveryFixture.Registered = $null
    if ((Find-DesktopExecutable -Name 'Everything.exe' -Fallbacks @($exe)) -ne $exe) { throw 'Fallback discovery failed' }
    if ((Find-DesktopExecutable -Name 'Everything.exe' -ExplicitPath $exe) -ne $exe) { throw 'Explicit discovery failed' }
    try { Find-DesktopExecutable -Name 'PowerToys.exe' -ExplicitPath $exe; throw 'Expected name rejection' }
    catch { if ($_.Exception.Message -notlike 'Expected an existing*') { throw } }
    try { Find-DesktopExecutable -Name 'Everything.exe'; throw 'Expected missing rejection' }
    catch { if ($_.Exception.Message -notlike 'Everything.exe not found*') { throw } }
    Write-Host 'Six desktop discovery fixture cases passed; no application was run.'
} finally { Remove-Item -LiteralPath $dir -Recurse -Force }

# Run the real Configure-Desktop.ps1 from a temporary folder. The window calls, registry
# changes, uv and the Everything step are stand-ins.
class FakeTrayWindow {
    static [int]$Closes = 0
    static [bool]$Responds = $true
    static [IntPtr] FindWindow([string]$ClassName, [string]$WindowName) {
        if ($ClassName -cne 'PToyTrayIconWindow') { throw "Unexpected window: $ClassName" }
        return [IntPtr]::new(1)
    }
    static [bool] PostMessage([IntPtr]$Window, [uint32]$Message, [IntPtr]$W, [IntPtr]$L) {
        if ($Message -ne 0x10) { throw "Unexpected message: $Message" }
        [FakeTrayWindow]::Closes++
        return $true
    }
}
function Get-Process {
    param($Name, $ErrorAction)
    if ($DiscoveryFixture.PowerToysOpen -and -not ([FakeTrayWindow]::Responds -and [FakeTrayWindow]::Closes)) { return [pscustomobject]@{ Id = 1 } }
}
function Add-Type { param($Namespace, $Name, [switch]$PassThru, $MemberDefinition) return [FakeTrayWindow] }
function Start-Sleep { param($Seconds) }
function New-ItemProperty { param($Path, $Name, $Value, $PropertyType, [switch]$Force) }
function Read-Host { throw 'Setup must not ask anything here.' }
function Start-Process { param($FilePath) $DiscoveryFixture.Steps += 'start' }
function fake-uv { $DiscoveryFixture.Steps += 'merge'; $global:LASTEXITCODE = 0 }
$dir = Join-Path ([IO.Path]::GetTempPath()) ('desktop-setup-' + [guid]::NewGuid())
Microsoft.PowerShell.Management\New-Item -ItemType Directory -Path $dir | Out-Null
try {
    foreach ($script in @('Configure-Desktop.ps1', 'Find-DesktopExecutable.ps1')) {
        Copy-Item -LiteralPath (Join-Path (Split-Path $PSScriptRoot -Parent) $script) -Destination $dir
    }
    Set-Content -LiteralPath (Join-Path $dir 'Install-Everything.ps1') -Value 'param($EverythingPath) $DiscoveryFixture.Steps += "everything"'
    $exe = Join-Path $dir 'PowerToys.exe'
    Set-Content -LiteralPath $exe -Value 'fixture'
    function New-Item { param($Path, [switch]$Force) }
    $DiscoveryFixture.Command = [pscustomobject]@{ Source = 'fake-uv' }
    foreach ($case in @(
        @{ Open = $false; Responds = $true; Closes = 0; Steps = 'merge everything start' },
        @{ Open = $true; Responds = $true; Closes = 1; Steps = 'merge everything start' },
        @{ Open = $true; Responds = $false; Closes = 60; Steps = '' }
    )) {
        $DiscoveryFixture.PowerToysOpen = $case.Open
        $DiscoveryFixture.Steps = @()
        [FakeTrayWindow]::Closes = 0
        [FakeTrayWindow]::Responds = $case.Responds
        $failure = ''
        try { & (Join-Path $dir 'Configure-Desktop.ps1') -PowerToysPath $exe 6>$null | Out-Null } catch { $failure = $_.Exception.Message }
        if ($case.Steps -and $failure) { throw "PowerToys setup should succeed: $failure" }
        if (-not $case.Steps -and $failure -notlike '*settings were not changed*') { throw "Running PowerToys must stop the change: $failure" }
        if (($DiscoveryFixture.Steps -join ' ') -ne $case.Steps) { throw "Wrong steps: $($DiscoveryFixture.Steps)" }
        if ([FakeTrayWindow]::Closes -ne $case.Closes) { throw "Wrong number of close requests: $([FakeTrayWindow]::Closes)" }
    }
    Write-Host 'Three PowerToys setup cases passed; no application, window or registry key was touched.'
} finally { Remove-Item -LiteralPath $dir -Recurse -Force }
$global:LASTEXITCODE = 0
