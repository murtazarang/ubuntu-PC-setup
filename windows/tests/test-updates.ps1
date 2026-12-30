# Safe runtime tests: all Windows Update COM objects are replaced with fixtures.
# No scan, download, installation, registry change or restart is performed.
$ErrorActionPreference = 'Stop'
$target = Join-Path (Split-Path $PSScriptRoot -Parent) 'Install-Updates.ps1'
# One shared reference is resolved through parent scopes. Do not use $script:
# inside mocks: invocation from the production script changes script scope.
$WindowsUpdateTestFixture = @{}

function Assert-True($Condition, [string]$Message) {
    if (-not $Condition) { throw "Assertion failed: $Message" }
}
function Reset-Fixture {
    $WindowsUpdateTestFixture.SearchResultCode = 2
    $WindowsUpdateTestFixture.DownloadResultCode = 2
    $WindowsUpdateTestFixture.InstallResultCode = 2
    $WindowsUpdateTestFixture.BusyChecks = 0
    $WindowsUpdateTestFixture.Sleeps = 0
    $WindowsUpdateTestFixture.RestartBeforeInstall = $false
    $WindowsUpdateTestFixture.PendingRestart = $false
    $WindowsUpdateTestFixture.InstallRestart = $false
    $WindowsUpdateTestFixture.SessionCalls = 0
    $WindowsUpdateTestFixture.DownloadCalls = 0
    $WindowsUpdateTestFixture.InstallCalls = 0
    $WindowsUpdateTestFixture.OfferedUpdates = @()
    $WindowsUpdateTestFixture.SelectedUpdates = [System.Collections.ArrayList]::new()
}
function Start-Sleep { param($Seconds) $WindowsUpdateTestFixture.Sleeps++ }
# Returns the exit code; 3010 means that Windows must restart first.
function Invoke-Updates {
    $global:LASTEXITCODE = 0
    & $target 3>$null 6>$null
    return $LASTEXITCODE
}
function New-FixtureUpdate([string]$Title, [int]$Impact = 0) {
    [pscustomobject]@{
        Title = $Title
        EulaAccepted = $true
        InstallationBehavior = [pscustomobject]@{
            Impact = $Impact
            CanRequestUserInput = $false
        }
    }
}
# This locally scoped function intercepts only the COM creation used by the
# production script. Unknown COM objects fail closed instead of reaching Windows.
function New-Object {
    param([string]$ComObject)
    switch ($ComObject) {
        'Microsoft.Update.SystemInfo' {
            return [pscustomobject]@{ RebootRequired = $WindowsUpdateTestFixture.PendingRestart }
        }
        'Microsoft.Update.UpdateColl' { return ,$WindowsUpdateTestFixture.SelectedUpdates }
        'Microsoft.Update.Session' {
            $WindowsUpdateTestFixture.SessionCalls++
            $session = [pscustomobject]@{}
            $session | Add-Member ScriptMethod CreateUpdateSearcher {
                $searcher = [pscustomobject]@{}
                $searcher | Add-Member ScriptMethod Search {
                    param($Criteria)
                    return [pscustomobject]@{ Updates = $WindowsUpdateTestFixture.OfferedUpdates; ResultCode = $WindowsUpdateTestFixture.SearchResultCode }
                }
                return $searcher
            }
            $session | Add-Member ScriptMethod CreateUpdateDownloader {
                $downloader = [pscustomobject]@{ Updates = $null }
                $downloader | Add-Member ScriptMethod Download {
                    $WindowsUpdateTestFixture.DownloadCalls++
                    return [pscustomobject]@{ ResultCode = $WindowsUpdateTestFixture.DownloadResultCode }
                }
                return $downloader
            }
            $session | Add-Member ScriptMethod CreateUpdateInstaller {
                $installer = [pscustomobject]@{
                    Updates = $null
                    RebootRequiredBeforeInstallation = $WindowsUpdateTestFixture.RestartBeforeInstall
                }
                $installer | Add-Member ScriptProperty IsBusy { return $WindowsUpdateTestFixture.Sleeps -lt $WindowsUpdateTestFixture.BusyChecks }
                $installer | Add-Member ScriptMethod Install {
                    $WindowsUpdateTestFixture.InstallCalls++
                    return [pscustomobject]@{
                        ResultCode = $WindowsUpdateTestFixture.InstallResultCode
                        RebootRequired = $WindowsUpdateTestFixture.InstallRestart
                    }
                }
                return $installer
            }
            return $session
        }
        default { throw "Unexpected COM request in safe test: $ComObject" }
    }
}

Reset-Fixture
$WindowsUpdateTestFixture.PendingRestart = $true
Assert-True ((Invoke-Updates) -eq 3010) 'A pending restart must be asked for.'
Assert-True ($WindowsUpdateTestFixture.SessionCalls -eq 0) 'Pending restart must stop before scanning.'

Reset-Fixture
$WindowsUpdateTestFixture.OfferedUpdates = @((New-FixtureUpdate 'Exclusive' 2))
& $target -WarningVariable warnings 3>$null
Assert-True ($WindowsUpdateTestFixture.SelectedUpdates.Count -eq 0) 'Exclusive update must not enter the batch.'
Assert-True ($WindowsUpdateTestFixture.DownloadCalls -eq 0 -and $WindowsUpdateTestFixture.InstallCalls -eq 0) 'Exclusive-only scan must not download or install.'
Assert-True (($warnings | Out-String) -like '*Exclusive*separate installation*') 'Deferred exclusive update must be named.'

Reset-Fixture
$WindowsUpdateTestFixture.OfferedUpdates = @((New-FixtureUpdate 'Regular'), (New-FixtureUpdate 'Exclusive' 2))
& $target 3>$null
Assert-True ($WindowsUpdateTestFixture.SelectedUpdates.Count -eq 1) 'Mixed batch must retain only the regular update.'
Assert-True ($WindowsUpdateTestFixture.SelectedUpdates[0].Title -eq 'Regular') 'Wrong update selected.'
Assert-True ($WindowsUpdateTestFixture.DownloadCalls -eq 1 -and $WindowsUpdateTestFixture.InstallCalls -eq 1) 'Regular update must be processed once.'

Reset-Fixture
$WindowsUpdateTestFixture.OfferedUpdates = @((New-FixtureUpdate 'Regular'))
$WindowsUpdateTestFixture.InstallRestart = $true
Assert-True ((Invoke-Updates) -eq 3010) 'Installed updates that need a restart must ask for it.'

Reset-Fixture
$WindowsUpdateTestFixture.OfferedUpdates = @((New-FixtureUpdate 'Regular'))
Assert-True ((Invoke-Updates) -eq 0 -and $WindowsUpdateTestFixture.InstallCalls -eq 1) 'Updates without a restart must simply finish.'
foreach ($searchCode in @(3, 4)) {
    Reset-Fixture
    $WindowsUpdateTestFixture.SearchResultCode = $searchCode
    $WindowsUpdateTestFixture.OfferedUpdates = @((New-FixtureUpdate 'Must not install'))
    $caught = $false
    try { & $target } catch { $caught = $_.Exception.Message -like '*search did not fully succeed*run setup again*' }
    Assert-True $caught 'Partial or failed search must stop with retry guidance.'
    Assert-True ($WindowsUpdateTestFixture.DownloadCalls -eq 0 -and $WindowsUpdateTestFixture.InstallCalls -eq 0) 'Failed search must not download or install.'
}
Reset-Fixture
$WindowsUpdateTestFixture.RestartBeforeInstall = $true
$WindowsUpdateTestFixture.OfferedUpdates = @((New-FixtureUpdate 'Regular'))
Assert-True ((Invoke-Updates) -eq 3010 -and $WindowsUpdateTestFixture.InstallCalls -eq 0) 'A restart needed before installation must be asked for.'

# Windows installs updates by itself after the first sign-in: wait for it, but not forever.
Reset-Fixture
$WindowsUpdateTestFixture.OfferedUpdates = @((New-FixtureUpdate 'Regular'))
$WindowsUpdateTestFixture.BusyChecks = 3
Assert-True ((Invoke-Updates) -eq 0 -and $WindowsUpdateTestFixture.Sleeps -eq 3 -and $WindowsUpdateTestFixture.InstallCalls -eq 1) 'Setup must install its updates once Windows is done.'
Reset-Fixture
$WindowsUpdateTestFixture.OfferedUpdates = @((New-FixtureUpdate 'Regular'))
$WindowsUpdateTestFixture.BusyChecks = 100000
$caught = $false
try { $null = Invoke-Updates } catch { $caught = $_.Exception.Message -like '*still in progress*run setup again*' }
Assert-True ($caught -and $WindowsUpdateTestFixture.InstallCalls -eq 0) 'An installation that never ends must stop this step.'
# Deferred names must survive an unrelated download failure.
Reset-Fixture
$WindowsUpdateTestFixture.OfferedUpdates = @((New-FixtureUpdate 'Regular'), (New-FixtureUpdate 'Deferred exclusive' 2))
$WindowsUpdateTestFixture.DownloadResultCode = 4
$warnings = @()
$caught = $false
try { & $target -WarningVariable warnings 3>$null } catch { $caught = $_.Exception.Message -like '*download did not fully succeed*' }
Assert-True $caught 'Failed download must still stop the step.'
Assert-True (($warnings | Out-String) -like '*Deferred exclusive*') 'Deferred names must be shown before download failure.'
Assert-True ($WindowsUpdateTestFixture.InstallCalls -eq 0) 'Failed download must not install.'

# A partially successful install that needs a restart is tried again after it.
Reset-Fixture
$WindowsUpdateTestFixture.OfferedUpdates = @((New-FixtureUpdate 'Regular'))
$WindowsUpdateTestFixture.InstallResultCode = 3
$WindowsUpdateTestFixture.InstallRestart = $true
Assert-True ((Invoke-Updates) -eq 3010) 'A partial install that needs a restart must ask for it.'

Reset-Fixture
$WindowsUpdateTestFixture.OfferedUpdates = @((New-FixtureUpdate 'Regular'))
$WindowsUpdateTestFixture.InstallResultCode = 4
$caught = $false
try { $null = Invoke-Updates } catch { $caught = $_.Exception.Message -like '*installation did not fully succeed*' }
Assert-True $caught 'Failed install without restart must fail, not ask for a restart.'
$global:LASTEXITCODE = 0
Write-Host 'Mocked Windows Update runtime cases passed; no Windows Update operation ran.'  

