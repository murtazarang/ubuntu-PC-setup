# Run the real ZEUS CAST script from a temporary folder with inert download, hash,
# registry and installer commands. Nothing is downloaded or installed.
$ErrorActionPreference = 'Stop'
$root = Join-Path ([IO.Path]::GetTempPath()) ('zeus-cast-' + [guid]::NewGuid())
$target = Join-Path $root 'windows\Install-ZeusCast.ps1'
$local = Join-Path $root 'assets\B580\ZEUS CAST - 3.3.1.4.exe'
$expected = 'AF1ECF3E0E6520A89F30263ADADA391FDAFE9202F30B0E1B1ECF94DDB3561506'
$ZeusFixture = @{}
function Assert-Zeus($Condition, [string]$Message) {
    if (-not $Condition) { throw "Assertion failed: $Message" }
}
function Get-ItemProperty {
    param($Path, $ErrorAction)
    if ($ZeusFixture.Installed) { return [pscustomobject]@{ DisplayName = $ZeusFixture.Installed } }
}
function Get-FileHash {
    param($LiteralPath, $Algorithm)
    $hash = if ($LiteralPath -eq $local) { $ZeusFixture.LocalHash } else { $ZeusFixture.DownloadHash }
    return [pscustomobject]@{ Hash = $hash }
}
function Invoke-WebRequest {
    param($Uri, $OutFile)
    $ZeusFixture.Downloads++
    if ($ZeusFixture.Offline) { throw 'fixture download failure' }
}
function Start-Process {
    param($FilePath, $ArgumentList, [switch]$PassThru)
    $ZeusFixture.Started += $FilePath
    $ZeusFixture.Arguments = $ArgumentList -join ' '
    $ZeusFixture.Installed = $ZeusFixture.Registers
    $process = [pscustomobject]@{ Handle = 1; ExitCode = $ZeusFixture.ExitCode; Finishes = $ZeusFixture.Finishes }
    $process | Add-Member -MemberType ScriptMethod -Name WaitForExit -Value { param($Milliseconds) return $this.Finishes }
    return $process
}
function Start-Sleep { param($Seconds) }
function Reset-Fixture {
    $ZeusFixture.Installed = ''
    $ZeusFixture.LocalHash = $expected
    $ZeusFixture.DownloadHash = $expected
    $ZeusFixture.Downloads = 0
    $ZeusFixture.Offline = $false
    $ZeusFixture.Started = @()
    $ZeusFixture.Arguments = ''
    $ZeusFixture.Registers = 'ZEUS CAST version 3.3.1.4'
    $ZeusFixture.Finishes = $true
    $ZeusFixture.ExitCode = 0
    Remove-Item -LiteralPath $local -ErrorAction SilentlyContinue
}
function Invoke-Zeus { return (& $target 3>&1 6>$null | Out-String -Width 4096) -replace '\s+', ' ' }

try {
    New-Item -ItemType Directory -Force -Path (Split-Path $target), (Split-Path $local) | Out-Null
    foreach ($script in @('Install-ZeusCast.ps1', 'Invoke-SilentInstaller.ps1')) {
        Copy-Item -LiteralPath (Join-Path (Split-Path $PSScriptRoot -Parent) $script) -Destination (Split-Path $target)
    }

    Reset-Fixture
    Set-Content -LiteralPath $local -Value 'fixture'
    $warning = Invoke-Zeus
    Assert-Zeus (-not $warning.Trim() -and $ZeusFixture.Downloads -eq 0) "The copied installer must be used without a download: $warning"
    Assert-Zeus ($ZeusFixture.Started.Count -eq 1 -and $ZeusFixture.Started[0] -eq $local) 'The copied installer must be started once.'
    Assert-Zeus ($ZeusFixture.Arguments -ceq '/VERYSILENT /SUPPRESSMSGBOXES /NORESTART /SP- /RESTARTEXITCODE=3010') "Wrong arguments: $($ZeusFixture.Arguments)"

    foreach ($damaged in @($false, $true)) {
        Reset-Fixture
        if ($damaged) { Set-Content -LiteralPath $local -Value 'fixture'; $ZeusFixture.LocalHash = '0' * 64 }
        $warning = Invoke-Zeus
        Assert-Zeus (-not $warning.Trim() -and $ZeusFixture.Downloads -eq 1) "A missing or damaged copy must be downloaded: $warning"
        Assert-Zeus ($ZeusFixture.Started.Count -eq 1 -and $ZeusFixture.Started[0] -ne $local) 'The download must be started, not the damaged copy.'
    }

    Reset-Fixture
    $ZeusFixture.DownloadHash = '0' * 64
    $warning = Invoke-Zeus
    Assert-Zeus ($warning.Contains('was not installed') -and $ZeusFixture.Started.Count -eq 0) 'An unexpected download must never be started.'

    Reset-Fixture
    $ZeusFixture.Offline = $true
    $warning = Invoke-Zeus
    Assert-Zeus ($warning.Contains('fixture download failure') -and $ZeusFixture.Started.Count -eq 0) 'A failed download must warn and let setup continue.'

    Reset-Fixture
    $ZeusFixture.ExitCode = 5
    Assert-Zeus ((Invoke-Zeus).Contains('failed with exit code 5')) 'A failed installer must be reported.'

    Reset-Fixture
    $ZeusFixture.ExitCode = 3010
    $warning = Invoke-Zeus
    Assert-Zeus (-not $warning.Trim()) "A needed restart is not a failure: $warning"

    # Neither a hanging installer nor a missing registration may stop the rest of setup.
    Reset-Fixture
    $ZeusFixture.Finishes = $false
    $ZeusFixture.Registers = ''
    Assert-Zeus ((Invoke-Zeus).Contains('did not finish within 30 minutes')) 'A hanging installer must be reported.'

    Reset-Fixture
    $ZeusFixture.Registers = ''
    Assert-Zeus ((Invoke-Zeus).Contains('no matching installation')) 'A missing installation must be reported.'

    Reset-Fixture
    $ZeusFixture.Installed = 'ZEUS CAST version 3.3.1.4'
    $warning = Invoke-Zeus
    Assert-Zeus (-not $warning.Trim() -and $ZeusFixture.Downloads -eq 0 -and $ZeusFixture.Started.Count -eq 0) 'An installed ZEUS CAST must be left alone.'
    Write-Host 'ZEUS CAST mock tests passed: copied file, download, damaged files, silent arguments, exit codes, time limit and rerun. Nothing was downloaded or installed.'
} finally {
    Remove-Item -LiteralPath $root -Recurse -Force -ErrorAction SilentlyContinue
}
