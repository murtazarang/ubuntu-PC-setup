# Install offered, non-hidden Windows software updates using Windows Update Agent.
# Exit code 3010: restart Windows, then run this again. More updates may follow a restart.
[CmdletBinding()]
param()
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$systemInfo = New-Object -ComObject Microsoft.Update.SystemInfo
if ($systemInfo.RebootRequired) {
    Write-Host 'Windows must restart to finish earlier updates.'
    exit 3010
}
$session = New-Object -ComObject Microsoft.Update.Session
$search = $session.CreateUpdateSearcher()
$result = $search.Search("IsInstalled=0 and IsHidden=0 and Type='Software'")
if ($result.ResultCode -ne 2) {
    throw "Windows Update search did not fully succeed (code $($result.ResultCode)). Open Windows Update, finish or retry its scan, then run setup again."
}
$updates = New-Object -ComObject Microsoft.Update.UpdateColl
$manual = @()
foreach ($update in $result.Updates) {
    # WUA exclusive updates cannot share a batch with other updates. Leave them
    # to Windows Update rather than silently mixing them into this batch.
    if ($update.InstallationBehavior.Impact -eq 2) {
        $manual += "$($update.Title) (requires a separate installation)"
        continue
    }
    if (-not $update.EulaAccepted -or $update.InstallationBehavior.CanRequestUserInput) {
        $manual += $update.Title
        continue
    }
    [void]$updates.Add($update)
}
# Report deferred items before a later operation can stop this step.
if ($manual.Count -gt 0) {
    Write-Warning 'Some updates require separate installation, user interaction or a license response; finish them in Windows Update:'
    $manual | ForEach-Object { Write-Warning $_ }
}
if ($updates.Count -gt 0) {
    Write-Host "Downloading $($updates.Count) Windows updates."
    $downloader = $session.CreateUpdateDownloader()
    $downloader.Updates = $updates
    $downloadResult = $downloader.Download()
    if ($downloadResult.ResultCode -ne 2) { throw "Windows Update download did not fully succeed (code $($downloadResult.ResultCode))." }
    $installer = $session.CreateUpdateInstaller()
    $installer.Updates = $updates
    # A new Windows installs updates by itself shortly after the first sign-in.
    for ($i = 0; $i -lt 120 -and $installer.IsBusy; $i++) {
        if ($i -eq 0) { Write-Host 'Windows is already installing updates by itself. Waiting up to an hour for that.' }
        Start-Sleep -Seconds 30
    }
    if ($installer.IsBusy) {
        throw 'Another Windows Update installation is still in progress. Let it finish, then run setup again.'
    }
    if ($installer.RebootRequiredBeforeInstallation) {
        Write-Host 'Windows must restart before it can install these updates.'
        exit 3010
    }
    $result = $installer.Install()
    $problem = if ($result.ResultCode -ne 2) { "Windows Update installation did not fully succeed (code $($result.ResultCode))." } else { '' }
    if ($result.RebootRequired) {
        if ($problem) { Write-Host $problem }
        Write-Host 'Windows must restart to finish these updates.'
        exit 3010
    }
    if ($problem) { throw "$problem Open Windows Update for details." }
} else { Write-Host 'No automatically installable Windows software updates found.' }

