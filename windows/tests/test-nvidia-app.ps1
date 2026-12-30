# Run the real driver-app script with inert download, signature and installer commands.
# No network request, registry read or installer runs.
$ErrorActionPreference = 'Stop'
$target = Join-Path (Split-Path $PSScriptRoot -Parent) 'Install-Drivers.ps1'
$page = 'https://www.nvidia.com/en-us/software/nvidia-app/'
$DriverFixture = @{}
function Assert-Driver($Condition, [string]$Message) {
    if (-not $Condition) { throw "Assertion failed: $Message" }
}
function New-TestCertificate([string]$Name) {
    # In memory only; no certificate store is touched.
    $request = [Security.Cryptography.X509Certificates.CertificateRequest]::new(
        "CN=$Name, O=$Name", [Security.Cryptography.RSA]::Create(2048),
        [Security.Cryptography.HashAlgorithmName]::SHA256, [Security.Cryptography.RSASignaturePadding]::Pkcs1)
    return $request.CreateSelfSigned([DateTimeOffset]::UtcNow.AddDays(-1), [DateTimeOffset]::UtcNow.AddDays(1))
}
function Get-NvidiaLink([string]$Version, [string]$Architecture = 'x64') {
    return "https://us.download.nvidia.com/nvapp/client/$Version/$Architecture/NVIDIA_app_v${Version}_$Architecture.exe"
}
function Get-ItemProperty {
    param($Path, $ErrorAction)
    if ($DriverFixture.Installed) { return [pscustomobject]@{ DisplayName = $DriverFixture.Installed } }
}
function Invoke-WebRequest {
    param($Uri, $OutFile)
    if (-not $OutFile) {
        if ($Uri -ne $page) { throw "Unexpected page: $Uri" }
        $DriverFixture.PageReads++
        return [pscustomobject]@{ Content = $DriverFixture.Page }
    }
    $DriverFixture.Downloads.Add($Uri)
}
function Get-AuthenticodeSignature {
    param($LiteralPath)
    return [pscustomobject]@{ Status = $DriverFixture.Status; SignerCertificate = $DriverFixture.Certificate }
}
function Start-Process {
    param($FilePath, $ArgumentList, [switch]$PassThru)
    $DriverFixture.Starts++
    $DriverFixture.Arguments = $ArgumentList -join ' '
    if (-not $DriverFixture.RegisteredAfterSleeps) { $DriverFixture.Installed = $DriverFixture.Registers }
    $process = [pscustomobject]@{ Handle = 1; ExitCode = $DriverFixture.ExitCode; Finishes = $DriverFixture.Finishes; Limit = 0 }
    $process | Add-Member -MemberType ScriptMethod -Name WaitForExit -Value { param($Milliseconds) $this.Limit = $Milliseconds; return $this.Finishes }
    $DriverFixture.Process = $process
    return $process
}
function Start-Sleep {
    param($Seconds)
    $DriverFixture.Sleeps++
    if ($DriverFixture.Sleeps -eq $DriverFixture.RegisteredAfterSleeps) { $DriverFixture.Installed = $DriverFixture.Registers }
}
function Reset-Fixture {
    $DriverFixture.Installed = ''
    $DriverFixture.Page = "<a href=`"$(Get-NvidiaLink '12.0.1.100' 'arm64')`">ARM</a><a href=`"$(Get-NvidiaLink '12.0.1.100')`">x64</a>"
    $DriverFixture.PageReads = 0
    $DriverFixture.Downloads = [System.Collections.Generic.List[string]]::new()
    $DriverFixture.Starts = 0
    $DriverFixture.Arguments = ''
    $DriverFixture.Process = $null
    $DriverFixture.Registers = 'NVIDIA App 12.0.1.100'
    $DriverFixture.RegisteredAfterSleeps = 0
    $DriverFixture.Sleeps = 0
    $DriverFixture.ExitCode = 0
    $DriverFixture.Finishes = $true
    $DriverFixture.Output = ''
    $DriverFixture.Status = 'Valid'
    $DriverFixture.Certificate = $nvidia
}
function Invoke-Drivers([string]$Hardware) {
    try {
        $global:LASTEXITCODE = 0
        $DriverFixture.Output = (& $target -Hardware $Hardware 3>&1 6>&1 | Out-String -Width 4096) -replace '\s+', ' '
        return ''
    } catch { return $_.Exception.Message }
}
$nvidia = New-TestCertificate 'NVIDIA Corporation'
$intel = New-TestCertificate 'Intel Corporation'
$other = New-TestCertificate 'NVIDIA Corporation Fake'

foreach ($hardware in @('NvidiaSingle', 'NvidiaDual')) {
    Reset-Fixture
    # The same link twice still means one download.
    $DriverFixture.Page += Get-NvidiaLink '12.0.1.100'
    $failure = Invoke-Drivers $hardware
    Assert-Driver (-not $failure) "$hardware should succeed: $failure"
    Assert-Driver (($DriverFixture.Downloads -join '|') -ceq (Get-NvidiaLink '12.0.1.100')) "$hardware must download the x64 link."
    Assert-Driver ($DriverFixture.Starts -eq 1) "$hardware must start one installer."
    Assert-Driver ($DriverFixture.Arguments -ceq '-s -noreboot') "Wrong NVIDIA arguments: $($DriverFixture.Arguments)"
    Assert-Driver ($DriverFixture.Process.Limit -eq 1800000) 'The wait must be limited to 30 minutes.'
    Assert-Driver ($LASTEXITCODE -eq 0) 'A normal installation must not ask for a restart.'
}

foreach ($content in @(
    '<html>no links</html>',
    (Get-NvidiaLink '12.0.1.100' 'arm64'),
    'https://us.download.nvidia.com/nvapp/client/12.0.1.100/x64/NVIDIA_app_v12.0.1.99_x64.exe',
    "$(Get-NvidiaLink '12.0.1.100') $(Get-NvidiaLink '12.0.2.5')"
)) {
    Reset-Fixture
    $DriverFixture.Page = $content
    $failure = Invoke-Drivers 'NvidiaSingle'
    Assert-Driver ($failure -like "*$page*") "Refusal must name the page: $failure"
    Assert-Driver ($DriverFixture.Downloads.Count -eq 0 -and $DriverFixture.Starts -eq 0) 'Unclear links must not download or start anything.'
}

foreach ($case in @(
    @{ Hardware = 'NvidiaSingle'; Status = 'NotSigned'; Certificate = $null },
    @{ Hardware = 'NvidiaSingle'; Status = 'HashMismatch'; Certificate = $nvidia },
    @{ Hardware = 'NvidiaSingle'; Status = 'Valid'; Certificate = $other },
    @{ Hardware = 'Intel'; Status = 'Valid'; Certificate = $nvidia }
)) {
    Reset-Fixture
    $DriverFixture.Status = $case.Status
    $DriverFixture.Certificate = $case.Certificate
    $failure = Invoke-Drivers $case.Hardware
    Assert-Driver ($failure -like '*does not have a valid signature*was not started*') "Bad signature must be refused: $failure"
    Assert-Driver ($DriverFixture.Starts -eq 0) 'Bad signature must not start the installer.'
}

# Exit codes: 1 is NVIDIA's "restart needed" only; 3010 is the usual one.
foreach ($case in @(
    @{ Hardware = 'NvidiaSingle'; ExitCode = 1; Succeeds = $true },
    @{ Hardware = 'NvidiaSingle'; ExitCode = 3010; Succeeds = $true },
    @{ Hardware = 'NvidiaSingle'; ExitCode = -436207616; Succeeds = $false },
    @{ Hardware = 'Intel'; ExitCode = 3010; Succeeds = $true },
    @{ Hardware = 'Intel'; ExitCode = 1; Succeeds = $false }
)) {
    Reset-Fixture
    if ($case.Hardware -eq 'Intel') {
        $DriverFixture.Certificate = $intel
        $DriverFixture.Registers = 'Intel® Driver & Support Assistant'
    }
    $DriverFixture.ExitCode = $case.ExitCode
    $failure = Invoke-Drivers $case.Hardware
    if ($case.Succeeds) {
        Assert-Driver (-not $failure) "Exit code $($case.ExitCode) should succeed on $($case.Hardware): $failure"
        Assert-Driver ($LASTEXITCODE -eq 3010) 'A needed restart must be passed on with exit code 3010.'
    } else {
        Assert-Driver ($failure -like "*failed with exit code $($case.ExitCode)*") "A failed installer must stop the stage: $failure"
    }
}

Reset-Fixture
$DriverFixture.RegisteredAfterSleeps = 3
$failure = Invoke-Drivers 'NvidiaSingle'
Assert-Driver (-not $failure -and $DriverFixture.Sleeps -eq 3) "A late registration must be waited for: $failure"

Reset-Fixture
$DriverFixture.Registers = 'NVIDIA Graphics Driver 621.47'
$failure = Invoke-Drivers 'NvidiaSingle'
Assert-Driver ($failure -like '*no matching installation*' -and $DriverFixture.Sleeps -eq 120) "A missing app must fail after a limited wait: $failure"

foreach ($registered in @($false, $true)) {
    Reset-Fixture
    $DriverFixture.Finishes = $false
    if (-not $registered) { $DriverFixture.Registers = '' }
    $failure = Invoke-Drivers 'NvidiaSingle'
    if ($registered) { Assert-Driver (-not $failure -and $DriverFixture.Output -like '*still running*Setup continues*') "An installed app must not stop setup: $failure" }
    else { Assert-Driver ($failure -like '*did not finish within 30 minutes*') "A hanging installer must stop the stage: $failure" }
}

Reset-Fixture
$DriverFixture.Certificate = $intel
$DriverFixture.Registers = 'Intel® Driver & Support Assistant'
$failure = Invoke-Drivers 'Intel'
Assert-Driver (-not $failure) "Intel should succeed: $failure"
Assert-Driver ($DriverFixture.PageReads -eq 0) 'Intel must not read the NVIDIA page.'
Assert-Driver (($DriverFixture.Downloads -join '|') -ceq 'https://dsadata.intel.com/installer' -and $DriverFixture.Starts -eq 1) 'Intel must run its own installer once.'
Assert-Driver ($DriverFixture.Arguments -ceq '/quiet /norestart') "Wrong Intel arguments: $($DriverFixture.Arguments)"

foreach ($name in @('NVIDIA App', 'NVIDIA App 11.0.9.603')) {
    Reset-Fixture
    $DriverFixture.Installed = $name
    $failure = Invoke-Drivers 'NvidiaDual'
    Assert-Driver (-not $failure) "Installed app should be kept: $failure"
    Assert-Driver ($DriverFixture.PageReads -eq 0 -and $DriverFixture.Downloads.Count -eq 0 -and $DriverFixture.Starts -eq 0) 'Installed app must not be downloaded again.'
}
$global:LASTEXITCODE = 0
Write-Host 'GPU vendor app mock tests passed: links, signatures, silent arguments, exit codes, time limit, Intel and rerun. Nothing was downloaded or installed.'
