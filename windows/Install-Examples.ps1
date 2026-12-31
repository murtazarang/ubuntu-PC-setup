#Requires -Version 7.0
# Put the example texts for the local AI in Documents\AI\prompts, and prepare the folder that the website text uses.
# Files that are already there are kept.
[CmdletBinding()]
param()
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$source = Join-Path (Split-Path -Parent $PSScriptRoot) 'docs\prompts'
$documents = [Environment]::GetFolderPath('MyDocuments')
if (-not $documents) { throw 'This Windows account has no accessible Documents folder.' }
$prompts = Join-Path $documents 'AI\prompts'
$site = Join-Path $env:USERPROFILE 'Websites\my-website'

New-Item -ItemType Directory -Force -Path $prompts | Out-Null
foreach ($name in 'essay.txt', 'website.txt') {
    if (-not (Test-Path -LiteralPath (Join-Path $prompts $name))) { Copy-Item -LiteralPath (Join-Path $source $name) -Destination $prompts }
}

Write-Host 'Installing Node.js for the website ...'
& winget.exe install --exact --id OpenJS.NodeJS.LTS --source winget --accept-source-agreements --accept-package-agreements --disable-interactivity --no-upgrade
$code = '0x{0:X8}' -f ([long]$LASTEXITCODE -band 0xFFFFFFFFL)
if ($code -notin @('0x00000000', '0x8A150061', '0x8A15010D')) { throw "winget OpenJS.NodeJS.LTS failed, exit code $code" }
$node = Join-Path $env:ProgramFiles 'nodejs'
if (-not (Test-Path -LiteralPath (Join-Path $node 'npm.cmd') -PathType Leaf)) { throw 'Node.js was installed, but npm is missing.' }

if (-not (Test-Path -LiteralPath (Join-Path $site 'package.json') -PathType Leaf)) {
    if (Test-Path -LiteralPath $site) { throw "Unrelated folder preserved: $site. Rename or move it, then rerun." }
    New-Item -ItemType Directory -Force -Path (Split-Path $site) | Out-Null
    Copy-Item -LiteralPath (Join-Path $source 'website') -Destination $site -Recurse
}

if (-not (Test-Path -LiteralPath (Join-Path $site 'node_modules\.package-lock.json') -PathType Leaf)) {
    Write-Host 'Installing the parts of the website ...'
    # npm starts node.exe through PATH, which this process read before Node.js was installed.
    $env:Path = "$node;$env:Path"
    Push-Location -LiteralPath $site
    try {
        & (Join-Path $node 'npm.cmd') ci --no-audit --no-fund --loglevel=error
        if ($LASTEXITCODE -ne 0) { throw 'The parts of the website could not be installed. Rerun to try again.' }
    } finally { Pop-Location }
}
Write-Host "Example texts: $prompts. Website folder: $site."
