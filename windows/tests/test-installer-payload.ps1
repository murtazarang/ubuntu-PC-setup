#Requires -Version 7.0
# Reads PC-Setup.iss and checks that each of the three setup files holds every file its steps use.
# Nothing is built or installed.
$ErrorActionPreference = 'Stop'
$windows = Split-Path $PSScriptRoot -Parent
$repo = Split-Path $windows -Parent
$installer = Join-Path $windows 'installer'
$script = Get-Content -LiteralPath (Join-Path $installer 'PC-Setup.iss')
# Built or downloaded files that Git does not hold.
$external = @('windows\aida64_display\dist\AX206Panel-Setup.exe', 'assets\B580\ZEUS CAST - 3.3.1.4.exe')
function Assert-Payload($Condition, [string]$Message) { if (-not $Condition) { throw "Assertion failed: $Message" } }

# The files of one setup file, as paths below the repository.
function Get-Payload([string]$Hardware, [switch]$IncludeZeusCast) {
    $active = [System.Collections.Generic.Stack[bool]]::new()
    $active.Push($true)
    foreach ($line in $script) {
        if ($line -match '^\s*#if Hardware == "(\w+)"$') { $active.Push($active.Peek() -and $Matches[1] -eq $Hardware) }
        elseif ($line -match '^\s*#ifdef IncludeZeusCast$') { $active.Push($active.Peek() -and $IncludeZeusCast) }
        elseif ($line -match '^\s*#(elif|else)\b') { [void]$active.Pop(); $active.Push($false) } # only used for the file name
        elseif ($line -match '^\s*#endif$') { [void]$active.Pop() }
        elseif ($line -match '^\s*#if') { throw "This test cannot read: $line" }
        elseif ($active.Peek() -and $line -match '^Source: "([^"]+)"; DestDir: "\{app\}\\([^"]+)"') {
            $source = [IO.Path]::GetRelativePath($repo, [IO.Path]::GetFullPath((Join-Path $installer $Matches[1])))
            Assert-Payload ((Split-Path $source) -eq $Matches[2]) "$source must keep its place in the repository, not $($Matches[2])."
            if ($source -in $external) { $source; continue }
            $files = @(Get-ChildItem -Path (Join-Path $repo $source) -File -Recurse:($line -match 'recursesubdirs'))
            Assert-Payload ($files.Count) "$source does not exist."
            $files | ForEach-Object { [IO.Path]::GetRelativePath($repo, $_.FullName) }
        }
    }
    Assert-Payload ($active.Count -eq 1) 'Every #if must have its #endif.'
}

foreach ($hardware in 'NvidiaSingle', 'Intel', 'NvidiaDual') {
    $payload = @(Get-Payload $hardware)
    Assert-Payload ('windows\Start-Setup.ps1' -in $payload -and 'windows\Setup.ps1' -in $payload) 'The entry scripts must be included.'
    $unwanted = @($payload | Where-Object { $_ -match '__pycache__|\\tests?[\\-]|\\(Remove|Migrate|Retire)-|\.md$' })
    Assert-Payload (-not $unwanted.Count) "Not needed on $hardware`: $unwanted"

    # Steps limited to another PC must stay out; everything else a script names must be there.
    foreach ($file in @($payload | Where-Object { $_ -match '\.(ps1|py)$' })) {
        foreach ($line in Get-Content -LiteralPath (Join-Path $repo $file)) {
            if ($line -match '^\s*#') { continue }
            $elsewhere = $file -eq 'windows\Setup.ps1' -and $line -match "PC = '(\w+)'" -and $Matches[1] -ne $hardware
            $names = @([regex]::Matches($line, '[\w-]+\.(?:ps1|py)\b') | ForEach-Object { $_.Value })
            if ($file -like '*.py' -and $line -match '^\s*(?:from|import) (\w+)') { $names += "$($Matches[1]).py" }
            foreach ($name in $names) {
                foreach ($folder in 'windows', 'local_ai') {
                    if (-not (Test-Path -LiteralPath (Join-Path $repo "$folder\$name") -PathType Leaf)) { continue }
                    if ($elsewhere) { Assert-Payload ("$folder\$name" -notin $payload) "$name does not belong on $hardware." }
                    else { Assert-Payload ("$folder\$name" -in $payload) "$file uses $name, but the file for $hardware does not hold it." }
                }
            }
        }
    }
    foreach ($data in 'windows\signalrgb\layouts.json', 'windows\signalrgb\effects\dual-wave.html', 'docs\prompts\essay.txt',
        'docs\prompts\website.txt', 'docs\prompts\website\start-preview.bat', 'docs\prompts\website\package-lock.json',
        'docs\prompts\website\src\site.example.json', 'docs\prompts\website\src\pages\services\index.astro') {
        Assert-Payload ($data -in $payload) "$data is missing for $hardware."
    }
    foreach ($data in 'dist\AX206Panel-Setup.exe', 'usb-driver\usb-display.inf', 'usb-driver\USB-Display.cat', 'usb-driver\amd64\libusb0.sys') {
        Assert-Payload (("windows\aida64_display\$data" -in $payload) -eq ($hardware -eq 'NvidiaSingle')) "$data belongs only on the RTX 3080 PC."
    }
    Assert-Payload ($external[1] -notin $payload) 'The normal files must not hold the ZEUS CAST installer.'
    Assert-Payload (($external[1] -in @(Get-Payload $hardware -IncludeZeusCast)) -eq ($hardware -eq 'Intel')) 'Only the B580 file for the USB stick holds the ZEUS CAST installer.'
}
Write-Host 'Installer payload tests passed for all three PCs. Nothing was built or installed.'
