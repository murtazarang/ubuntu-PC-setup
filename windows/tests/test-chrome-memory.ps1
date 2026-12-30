# Run the real Chrome and memory scripts against an in-memory registry and inert
# memory commands. No registry value, browser or Windows setting is touched.
$ErrorActionPreference = 'Stop'
$windows = Split-Path $PSScriptRoot -Parent
$chromeScript = Join-Path $windows 'Configure-Chrome.ps1'
$memoryScript = Join-Path $windows 'Configure-Memory.ps1'
$id = 'ddkjiahejlhfcafbddmgiahcphecmpfh'
$webStore = 'https://clients2.google.com/service/update2/crx'
$chrome = 'HKLM:\SOFTWARE\Policies\Google\Chrome'
$managed = "$chrome\3rdparty\extensions\$id\policy"
$rulesets = '["+default", "+ublock-badware", "+urlhaus-full", "+annoyances-cookies", "+annoyances-overlays", "+annoyances-social", "+annoyances-widgets", "+annoyances-others", "+annoyances-notifications"]'
$PolicyFixture = @{}
function Assert-Policy($Condition, [string]$Message) {
    if (-not $Condition) { throw "Assertion failed: $Message" }
}
function Assert-RegistryPath([string]$Path) {
    if (-not $Path.StartsWith($chrome)) { throw "Unexpected path in safe test: $Path" }
}
function Test-Path {
    param($LiteralPath)
    Assert-RegistryPath $LiteralPath
    return $PolicyFixture.Registry.ContainsKey($LiteralPath)
}
function Get-Item {
    param($LiteralPath)
    Assert-RegistryPath $LiteralPath
    $key = [pscustomobject]@{ Data = $PolicyFixture.Registry[$LiteralPath] }
    $key | Add-Member ScriptMethod GetValue { param($Name) $this.Data[$Name] }
    $key | Add-Member ScriptMethod GetValueNames { @($this.Data.Keys) }
    return $key
}
function New-Item {
    param($Path, [switch]$Force)
    Assert-RegistryPath $Path
    if ($PolicyFixture.Registry.ContainsKey($Path)) { throw "Creating an existing key would empty it: $Path" }
    $PolicyFixture.Registry[$Path] = @{}
    $PolicyFixture.Writes++
}
function New-ItemProperty {
    param($LiteralPath, $Name, $Value, $PropertyType, [switch]$Force)
    Assert-RegistryPath $LiteralPath
    if (-not $PolicyFixture.Registry.ContainsKey($LiteralPath)) { throw "Missing key: $LiteralPath" }
    $PolicyFixture.Registry[$LiteralPath][$Name] = $Value
    $PolicyFixture.Types["$LiteralPath|$Name"] = $PropertyType
    $PolicyFixture.Writes++
}
function Reset-Policy {
    $PolicyFixture.Registry = @{}
    $PolicyFixture.Types = @{}
    $PolicyFixture.Writes = 0
}
function Invoke-Chrome {
    try { & $chromeScript 6>$null | Out-Null; return '' } catch { return $_.Exception.Message }
}
function Assert-Installed([string]$Case) {
    $settings = $PolicyFixture.Registry[$chrome]['ExtensionSettings'] | ConvertFrom-Json
    Assert-Policy ($settings.$id.installation_mode -ceq 'normal_installed') "$Case installation mode."
    Assert-Policy ($settings.$id.update_url -ceq $webStore) "$Case update URL."
    Assert-Policy ($PolicyFixture.Registry[$managed]['rulesets'] -ceq $rulesets) "$Case filter lists."
    Assert-Policy ($PolicyFixture.Registry[$managed]['disableFirstRunPage'] -eq 1) "$Case first-run page."
}

# Fresh PC, then an unchanged rerun.
Reset-Policy
$failure = Invoke-Chrome
Assert-Policy (-not $failure) "Fresh policy should succeed: $failure"
Assert-Installed 'Fresh'
Assert-Policy ($PolicyFixture.Types["$chrome|ExtensionSettings"] -eq 'String') 'ExtensionSettings must be REG_SZ.'
Assert-Policy ($PolicyFixture.Types["$managed|rulesets"] -eq 'String') 'rulesets must be REG_SZ.'
Assert-Policy ($PolicyFixture.Types["$managed|disableFirstRunPage"] -eq 'DWord') 'disableFirstRunPage must be REG_DWORD.'
$PolicyFixture.Writes = 0
$failure = Invoke-Chrome
Assert-Policy (-not $failure) "Rerun should succeed: $failure"
Assert-Policy ($PolicyFixture.Writes -eq 0) 'Rerun must not write anything.'
Assert-Installed 'Rerun'

# Other Chrome and extension policies stay.
Reset-Policy
$PolicyFixture.Registry[$chrome] = @{
    HomepageLocation = 'https://example.org'
    ExtensionSettings = '{"*":{"allowed_types":["extension"],"blocked_permissions":[]},"abcdefghijklmnopabcdefghijklmnop":{"installation_mode":"blocked"}}'
}
$PolicyFixture.Registry[$managed] = @{ showBlockedCount = 0 }
$failure = Invoke-Chrome
Assert-Policy (-not $failure) "Merge should succeed: $failure"
Assert-Installed 'Merge'
Assert-Policy ($PolicyFixture.Registry[$chrome]['HomepageLocation'] -ceq 'https://example.org') 'Unrelated Chrome policy must stay.'
Assert-Policy ($PolicyFixture.Registry[$managed]['showBlockedCount'] -eq 0) 'Unrelated uBlock Origin Lite setting must stay.'
$merged = $PolicyFixture.Registry[$chrome]['ExtensionSettings']
Assert-Policy ($merged.Contains('"allowed_types":["extension"]') -and $merged.Contains('"blocked_permissions":[]')) "Default extension settings must stay: $merged"
Assert-Policy ($merged.Contains('"abcdefghijklmnopabcdefghijklmnop":{"installation_mode":"blocked"}')) "Other extension settings must stay: $merged"

# Every conflict stops before the first write.
$forced = '{"' + $id + '":{"installation_mode":"force_installed","update_url":"' + $webStore + '"}}'
$grouped = '{"abcdefghijklmnopabcdefghijklmnop,' + $id + '":{"installation_mode":"blocked"}}'
foreach ($case in @(
    @{ Key = $chrome; Name = 'ExtensionSettings'; Value = $forced; Message = '*already has a different setting*' },
    @{ Key = $chrome; Name = 'ExtensionSettings'; Value = $grouped; Message = '*already has a different setting*' },
    @{ Key = $chrome; Name = 'ExtensionSettings'; Value = 'not json'; Message = '*not a readable JSON object*' },
    @{ Key = $chrome; Name = 'ExtensionSettings'; Value = '[{}]'; Message = '*not a readable JSON object*' },
    @{ Key = "$chrome\ExtensionSettings"; Name = 'other'; Value = 'kept'; Message = '*already exist as a registry key*' },
    @{ Key = "$chrome\ExtensionInstallForcelist"; Name = '1'; Value = "$id;$webStore"; Message = '*ExtensionInstallForcelist already has*' },
    @{ Key = "$chrome\ExtensionInstallBlocklist"; Name = '1'; Value = $id; Message = '*ExtensionInstallBlocklist already has*' },
    @{ Key = $managed; Name = 'rulesets'; Value = '["-*", "+default"]'; Message = '*Different managed uBlock Origin Lite filter lists*' },
    @{ Key = $managed; Name = 'disableFirstRunPage'; Value = 0; Message = '*different disableFirstRunPage*' }
)) {
    Reset-Policy
    $PolicyFixture.Registry[$case.Key] = @{}
    $PolicyFixture.Registry[$case.Key][$case.Name] = $case.Value
    $failure = Invoke-Chrome
    Assert-Policy ($failure -like $case.Message -and $failure -like '*No Chrome policies were changed.') "Conflict in $($case.Key)|$($case.Name): $failure"
    Assert-Policy ($PolicyFixture.Writes -eq 0) "Conflict in $($case.Key)|$($case.Name) must not write."
    Assert-Policy ($PolicyFixture.Registry[$case.Key][$case.Name] -ceq $case.Value) "Conflicting $($case.Name) must be preserved."
}

# Memory compression.
$MemoryFixture = @{}
function Get-MMAgent { [pscustomobject]@{ MemoryCompression = $MemoryFixture.On } }
function Enable-MMAgent {
    param([switch]$MemoryCompression)
    if (-not $MemoryCompression -or $args.Count) { throw 'Only memory compression may be enabled.' }
    $MemoryFixture.Calls++
    $MemoryFixture.On = $MemoryFixture.Works
}
foreach ($case in @(
    @{ On = $true; Works = $true; Calls = 0; Message = '*already on*' },
    @{ On = $false; Works = $true; Calls = 1; Message = '*is off; turning it on*now on*' },
    @{ On = $false; Works = $false; Calls = 1; Message = '*still reports memory compression as off*' }
)) {
    $MemoryFixture.On = $case.On
    $MemoryFixture.Works = $case.Works
    $MemoryFixture.Calls = 0
    $output = (& $memoryScript 3>&1 6>&1 | ForEach-Object { "$_" }) -join ' '
    Assert-Policy ($MemoryFixture.Calls -eq $case.Calls) "Memory compression calls: $output"
    Assert-Policy ($output -like $case.Message) "Memory compression message: $output"
}
Write-Host 'Chrome policy and memory compression mock tests passed: fresh, rerun, merge, conflicts, compression on and off. Nothing on this PC was changed.'
