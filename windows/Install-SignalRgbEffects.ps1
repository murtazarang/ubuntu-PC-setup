#Requires -Version 7.0
# Copy this repository's own SignalRGB effects to the folder SignalRGB reads custom effects from.
[CmdletBinding()]
param()
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$sources = @(Get-ChildItem -LiteralPath (Join-Path $PSScriptRoot 'signalrgb\effects') -Filter '*.html' -File | Sort-Object Name)
if (-not $sources.Count) { throw 'The SignalRGB effect files are missing from this setup folder.' }
# Ask Windows for the folder: Documents may be redirected, for example to OneDrive.
$documents = [Environment]::GetFolderPath('MyDocuments')
if (-not $documents) { throw 'This Windows account has no accessible Documents folder.' }
$effects = Join-Path $documents 'WhirlwindFX\Effects'
$state = Join-Path $env:LOCALAPPDATA 'PCSetup'
$recordPath = Join-Path $state 'signalrgb-effects.json'

# SHA-256 of each file as this setup last installed it. Only a file that still
# matches may be replaced; anything else belongs to the user.
$record = @{}
if (Test-Path -LiteralPath $recordPath) {
    try {
        $saved = Get-Content -LiteralPath $recordPath -Raw | ConvertFrom-Json -AsHashtable
        foreach ($name in $saved.Keys) { $record[$name] = [string]$saved[$name] }
    } catch {
        $record = @{}
        Write-Warning "Could not read $recordPath. Effect files that differ from this version are kept."
    }
}
New-Item -ItemType Directory -Force -Path $effects, $state | Out-Null

$available = @()
foreach ($source in $sources) {
    $name = "PCSetup-$($source.Name)"
    $target = Join-Path $effects $name
    $hash = (Get-FileHash -LiteralPath $source.FullName -Algorithm SHA256).Hash
    $current = $null
    if (Test-Path -LiteralPath $target) { $current = (Get-FileHash -LiteralPath $target -Algorithm SHA256).Hash }
    if ($current -and $current -ne $hash -and $current -ne $record[$name]) {
        Write-Warning "Keeping your changed effect: $target. To get this setup's version, rename or delete the file and rerun."
        continue
    }
    if ($current -ne $hash) { Copy-Item -LiteralPath $source.FullName -Destination $target }
    if ($record[$name] -ne $hash) {
        $record[$name] = $hash
        $record | ConvertTo-Json | Set-Content -LiteralPath $recordPath -Encoding utf8
    }
    $available += [regex]::Match((Get-Content -LiteralPath $source.FullName -Raw), '<title>(.+?)</title>').Groups[1].Value
}

if ($available.Count) {
    Write-Host "SignalRGB effects are in $effects"
    Write-Host 'Restart SignalRGB (also exit it from its tray icon), then search for these effects by name:'
    foreach ($title in $available) { Write-Host "  $title" }
    Write-Host 'Place each fan at its own spot on the Layout page; fans that share a spot show the same colours.'
    Write-Host 'Zone Colours and Comet Trail use a grid of 3 columns and 2 rows; change it in the effect settings to match your fans.'
}
