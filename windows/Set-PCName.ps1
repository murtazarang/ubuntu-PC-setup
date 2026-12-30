#Requires -Version 7.0
# Give the PC a recognisable name, but only while it still has a name Windows made up.
[CmdletBinding()]
param([Parameter(Mandatory)][ValidateSet('NvidiaSingle','NvidiaDual','Intel')][string]$Hardware)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$name = @{ NvidiaSingle = 'PC-3080'; Intel = 'PC-B580'; NvidiaDual = 'PC-3060' }[$Hardware]
# The name from the next restart on, so a new name that is still waiting for it counts too.
$current = (Get-ItemProperty -LiteralPath 'HKLM:\SYSTEM\CurrentControlSet\Control\ComputerName\ComputerName').ComputerName
if ($current -notmatch '^(DESKTOP-.*|WIN-.*|PC)$') {
    Write-Host "This PC is named $current; keeping that name."
    return
}
# Without the preference it always warns that a restart is needed.
Rename-Computer -NewName $name -Force -WarningAction SilentlyContinue -ErrorAction Stop
Write-Host "This PC is named $name after its next restart."
