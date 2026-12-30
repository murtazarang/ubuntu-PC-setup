# Turn on Windows memory compression only when it is off. Run as administrator.
[CmdletBinding()]
param()
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
if ((Get-MMAgent).MemoryCompression) {
    Write-Host 'Memory compression is already on; nothing was changed.'
    return
}
Write-Host 'Memory compression is off; turning it on.'
Enable-MMAgent -MemoryCompression
if ((Get-MMAgent).MemoryCompression) { Write-Host 'Memory compression is now on.' }
else { Write-Warning 'Windows still reports memory compression as off. Restart the PC, then check with: (Get-MMAgent).MemoryCompression' }
