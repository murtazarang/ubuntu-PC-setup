#Requires -Version 7.0
# Runs the real effect installer, but only against temporary folders.
# SignalRGB and the user's Documents folder are never touched.
$ErrorActionPreference = 'Stop'
$windows = Split-Path $PSScriptRoot -Parent
function Assert-Effects($Condition, [string]$Message) {
    if (-not $Condition) { throw "Assertion failed: $Message" }
}
function New-Fixture([string]$Name) {
    $script:base = Join-Path $temp $Name
    foreach ($folder in 'setup\signalrgb', 'local', 'documents') {
        New-Item -ItemType Directory -Force -Path (Join-Path $base $folder) | Out-Null
    }
    Copy-Item -LiteralPath (Join-Path $windows 'signalrgb\effects') -Destination (Join-Path $base 'setup\signalrgb') -Recurse
    $script:target = Join-Path $base 'setup\Install-SignalRgbEffects.ps1'
    Set-Content -LiteralPath $target -Value $source.Replace($lookup, '$env:TEST_DOCUMENTS') -Encoding utf8
    $env:LOCALAPPDATA = Join-Path $base 'local'
    $env:TEST_DOCUMENTS = Join-Path $base 'documents'
    $script:shipped = Join-Path $base 'setup\signalrgb\effects'
    $script:installed = Join-Path $env:TEST_DOCUMENTS 'WhirlwindFX\Effects'
    $script:record = Join-Path $env:LOCALAPPDATA 'PCSetup\signalrgb-effects.json'
}
function Invoke-Installer {
    $output = @(& $target *>&1)
    return @{
        Warnings = @($output | Where-Object { $_ -is [Management.Automation.WarningRecord] } | ForEach-Object { $_.Message })
        Text = ($output | Out-String -Width 1000)
    }
}
function Get-Hash([string]$Path) { return (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash }
function Assert-Installed([string]$Name) {
    Assert-Effects ((Get-Hash (Join-Path $installed "PCSetup-$Name")) -eq (Get-Hash (Join-Path $shipped $Name))) "$Name must match the shipped file."
}

$temp = Join-Path ([IO.Path]::GetTempPath()) ('signalrgb-effects-' + [guid]::NewGuid())
$old = @{}
foreach ($key in 'LOCALAPPDATA', 'TEST_DOCUMENTS') { $old[$key] = [Environment]::GetEnvironmentVariable($key, 'Process') }
try {
    # Only the Documents lookup is redirected; everything else is the shipped script.
    $source = Get-Content -LiteralPath (Join-Path $windows 'Install-SignalRgbEffects.ps1') -Raw
    $lookup = "[Environment]::GetFolderPath('MyDocuments')"
    Assert-Effects ($source.Contains($lookup)) 'Documents lookup must be redirected for this test.'
    $names = @('aurora-drift.html', 'comet-trail.html', 'dual-wave.html', 'ocean-ripple.html', 'zone-colours.html')

    # Fresh copy
    New-Fixture 'main'
    $result = Invoke-Installer
    Assert-Effects (-not $result.Warnings.Count) "A fresh copy must not warn: $($result.Warnings)"
    $files = @(Get-ChildItem -LiteralPath $installed | Sort-Object Name | ForEach-Object { $_.Name })
    Assert-Effects (($files -join ',') -ceq (($names | ForEach-Object { "PCSetup-$_" }) -join ',')) "Installed files: $files"
    foreach ($name in $names) { Assert-Installed $name }
    foreach ($text in 'Restart SignalRGB', 'Layout page', 'Aurora Drift', 'Dual Wave', 'Zone Colours', 'Comet Trail', 'Ocean Ripple') {
        Assert-Effects ($result.Text.Contains($text)) "The closing message must mention: $text"
    }

    # A rerun writes nothing. Old timestamps reveal any rewrite.
    $past = [datetime]::new(2020, 1, 1, 0, 0, 0, [DateTimeKind]::Utc)
    $written = @(Get-ChildItem -LiteralPath $installed | ForEach-Object { $_.FullName }) + $record
    foreach ($path in $written) { [IO.File]::SetLastWriteTimeUtc($path, $past) }
    $result = Invoke-Installer
    Assert-Effects (-not $result.Warnings.Count) 'A rerun must not warn.'
    foreach ($path in $written) { Assert-Effects ([IO.File]::GetLastWriteTimeUtc($path) -eq $past) "A rerun must not rewrite $path" }

    # A new setup version updates its own files, but not one the user changed.
    $mine = Join-Path $installed 'PCSetup-aurora-drift.html'
    Set-Content -LiteralPath $mine -Value 'my own version'
    foreach ($name in 'aurora-drift.html', 'dual-wave.html') { Add-Content -LiteralPath (Join-Path $shipped $name) -Value '<!-- newer -->' }
    foreach ($attempt in 1, 2) {
        $result = Invoke-Installer
        Assert-Effects ($result.Warnings.Count -eq 1 -and $result.Warnings[0].Contains($mine)) "Run $attempt must warn about the changed file only: $($result.Warnings)"
        Assert-Effects ((Get-Content -LiteralPath $mine -Raw).Trim() -ceq 'my own version') "Run $attempt must keep the changed file."
        Assert-Installed 'dual-wave.html'
    }
    Remove-Item -LiteralPath $mine
    $result = Invoke-Installer
    Assert-Effects (-not $result.Warnings.Count) 'After deleting the changed file the rerun must not warn.'
    Assert-Installed 'aurora-drift.html'

    # A file that was there before the first run is not ours, and other files are ignored.
    New-Fixture 'foreign'
    New-Item -ItemType Directory -Path $installed | Out-Null
    foreach ($name in 'PCSetup-dual-wave.html', 'other.html') { Set-Content -LiteralPath (Join-Path $installed $name) -Value 'foreign' }
    $result = Invoke-Installer
    Assert-Effects ($result.Warnings.Count -eq 1) 'An unknown file with the same name must be reported.'
    foreach ($name in 'PCSetup-dual-wave.html', 'other.html') {
        Assert-Effects ((Get-Content -LiteralPath (Join-Path $installed $name) -Raw).Trim() -ceq 'foreign') "$name must be kept."
    }
    Assert-Installed 'comet-trail.html'

    # Without a readable record nothing that differs may be replaced.
    foreach ($damaged in '{broken', '') {
        New-Fixture ('damaged-' + $damaged.Length)
        Invoke-Installer | Out-Null
        Set-Content -LiteralPath $record -Value $damaged -NoNewline
        Add-Content -LiteralPath (Join-Path $shipped 'dual-wave.html') -Value '<!-- newer -->'
        $before = Get-Hash (Join-Path $installed 'PCSetup-dual-wave.html')
        $result = Invoke-Installer
        Assert-Effects ($result.Warnings -match 'PCSetup-dual-wave.html') 'A damaged record must lead to a warning.'
        Assert-Effects ((Get-Hash (Join-Path $installed 'PCSetup-dual-wave.html')) -eq $before) 'A damaged record must not allow replacing files.'
    }

    New-Fixture 'no-documents'
    $env:TEST_DOCUMENTS = ''
    $failure = ''
    try { Invoke-Installer | Out-Null } catch { $failure = $_.Exception.Message }
    Assert-Effects ($failure -like '*no accessible Documents folder*') "Missing Documents folder: $failure"

    Write-Host 'SignalRGB effect installer checks passed: fresh copy, rerun, update, changed and unknown files kept, damaged record.'
    $global:LASTEXITCODE = 0
} finally {
    foreach ($key in $old.Keys) { [Environment]::SetEnvironmentVariable($key, $old[$key], 'Process') }
    Remove-Item -LiteralPath $temp -Recurse -Force -ErrorAction SilentlyContinue
}
