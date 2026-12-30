# Install uBlock Origin Lite in Chrome through machine policy. Run as administrator.
# ExtensionSettings is one line of JSON in a REG_SZ value. normal_installed works
# on a PC that is not domain-joined when update_url is the Chrome Web Store.
# https://support.google.com/chrome/a/answer/7532015
# https://support.google.com/chrome/a/answer/9131254
# https://chromium.googlesource.com/chromium/src/+/main/components/policy/core/common/policy_loader_common.cc
# https://github.com/uBlockOrigin/uBOL-home/wiki/Managed-settings
[CmdletBinding()]
param()
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$id = 'ddkjiahejlhfcafbddmgiahcphecmpfh'
$webStore = 'https://clients2.google.com/service/update2/crx'
$chrome = 'HKLM:\SOFTWARE\Policies\Google\Chrome'
$managed = "$chrome\3rdparty\extensions\$id\policy"
# uBlock Origin Lite requires exactly comma and space between the entries.
$rulesets = '["+default", "+ublock-badware", "+urlhaus-full", "+annoyances-cookies", "+annoyances-overlays", "+annoyances-social", "+annoyances-widgets", "+annoyances-others", "+annoyances-notifications"]'
$unchanged = 'No Chrome policies were changed.'

function Get-PolicyValue([string]$Key, [string]$Name) {
    if (Test-Path -LiteralPath $Key) { return (Get-Item -LiteralPath $Key).GetValue($Name) }
    return $null
}
function Set-PolicyValue([string]$Key, [string]$Name, $Value, [string]$Type) {
    # New-Item -Force would empty a key that already exists.
    if (-not (Test-Path -LiteralPath $Key)) { New-Item -Path $Key -Force | Out-Null }
    New-ItemProperty -LiteralPath $Key -Name $Name -Value $Value -PropertyType $Type -Force | Out-Null
}

# Check everything before writing anything.
# Chrome ignores the JSON value when a registry key of the same name exists.
if (Test-Path -LiteralPath "$chrome\ExtensionSettings") {
    throw "Chrome extension settings already exist as a registry key: $chrome\ExtensionSettings. $unchanged"
}
# ExtensionSettings would override an entry for this extension in the older lists.
foreach ($list in @('ExtensionInstallForcelist', 'ExtensionInstallBlocklist')) {
    if (-not (Test-Path -LiteralPath "$chrome\$list")) { continue }
    $listKey = Get-Item -LiteralPath "$chrome\$list"
    foreach ($name in @($listKey.GetValueNames())) {
        if ("$($listKey.GetValue($name))" -like "$id*") {
            throw "The Chrome policy $list already has a setting for uBlock Origin Lite. $unchanged"
        }
    }
}
$settings = @{}
$current = Get-PolicyValue $chrome 'ExtensionSettings'
if ($null -ne $current) {
    $settings = $null
    if ($current -is [string]) {
        try { $settings = ConvertFrom-Json -InputObject $current -AsHashtable -NoEnumerate }
        catch { $settings = $null }
    }
    if ($settings -isnot [System.Collections.IDictionary]) {
        throw "The existing Chrome policy ExtensionSettings is not a readable JSON object. $unchanged"
    }
}
$present = $false
foreach ($name in @($settings.Keys)) {
    # One entry may cover several comma-separated extension IDs.
    if ($id -notin ($name -split ',')) { continue }
    $entry = $settings[$name]
    if ($entry -isnot [System.Collections.IDictionary] -or
        $entry['installation_mode'] -cne 'normal_installed' -or $entry['update_url'] -cne $webStore) {
        throw "The Chrome policy ExtensionSettings already has a different setting for uBlock Origin Lite. $unchanged"
    }
    $present = $true
}
$currentRulesets = Get-PolicyValue $managed 'rulesets'
if ($null -ne $currentRulesets -and $currentRulesets -cne $rulesets) {
    throw "Different managed uBlock Origin Lite filter lists already exist in $managed. $unchanged"
}
$currentFirstRun = Get-PolicyValue $managed 'disableFirstRunPage'
if ($null -ne $currentFirstRun -and $currentFirstRun -ne 1) {
    throw "A different disableFirstRunPage setting already exists in $managed. $unchanged"
}

# Write the filter settings first so they are in place when Chrome installs the extension.
if ($null -eq $currentRulesets) { Set-PolicyValue $managed 'rulesets' $rulesets 'String' }
if ($null -eq $currentFirstRun) { Set-PolicyValue $managed 'disableFirstRunPage' 1 'DWord' }
if (-not $present) {
    $settings[$id] = @{ installation_mode = 'normal_installed'; update_url = $webStore }
    Set-PolicyValue $chrome 'ExtensionSettings' (ConvertTo-Json -InputObject $settings -Depth 100 -Compress) 'String'
}
Write-Host 'Chrome is set to install uBlock Origin Lite from the Chrome Web Store. Restart Chrome if it is open.'
Write-Host 'Chrome will say it is managed. The preset filter lists are locked on; the extension itself can be turned off at chrome://extensions.'
