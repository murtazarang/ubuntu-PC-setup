#Requires -Version 7.0
# Runs the real data drive script against invented disks. No real disk, drive letter,
# registry key or page file setting is read or changed. Three things guarantee that:
# 1. The script is parsed first. It may only call commands that are replaced below,
#    its own functions and a short list of harmless commands and methods.
# 2. The Storage module is unloaded and automatic module loading is off, so a storage
#    command without a replacement cannot be found at all.
# 3. Before and after each run, every replacement must still be the one in this file.
$ErrorActionPreference = 'Stop'
$target = Join-Path (Split-Path $PSScriptRoot -Parent) 'Initialize-DataDrive.ps1'
$testFile = $PSCommandPath
$mocked = @(
    'Update-HostStorageCache', 'Get-Disk', 'Get-PhysicalDisk', 'Get-Partition', 'Get-Volume', 'Get-CimInstance', 'Test-Path', 'reagentc.exe', 'Read-Host',
    'Set-Disk', 'Clear-Disk', 'Initialize-Disk', 'New-Partition', 'Format-Volume', 'Set-Partition'
)
$helpers = @('Add-DataDriveCall', 'Copy-DataDriveItem', 'Get-DataDriveDisk')
$harmlessCommands = @('Set-StrictMode', 'ForEach-Object', 'Where-Object', 'Sort-Object', 'Out-String', 'Out-Null', 'Write-Host', 'Write-Warning')
$harmlessMethods = @('Trim', 'Matches')
$efi = '{c12a7328-f81f-11d2-ba4b-00a0c93ec93b}'
$reserved = '{e3c9e316-0b5c-4db8-817d-f92df00215ae}'
$basic = '{ebd0a0a2-b9e5-4433-87c0-68b6b72699c7}'
$recovery = '{de94bba4-06d1-4d40-a16a-bfd50179d6ac}'
$linux = '{0fc63daf-8483-4772-8e79-3d69d8477de4}'
$letterCall = 'Set-Partition disk 1 partition 2 letter H'
$rawCalls = @('Initialize-Disk 1 GPT', 'New-Partition 1 UseMaximumSize', 'Format-Volume disk 1 partition 2 NTFS Data', $letterCall)
$eraseCalls = @('Clear-Disk 1 RemoveData RemoveOEM') + $rawCalls

function Assert-That($Condition, [string]$Message) { if (-not $Condition) { throw "Assertion failed: $Message" } }
function Assert-OnlyMocks {
    Assert-That (-not (Get-Module -Name Storage)) 'The real Storage module must not be loaded'
    foreach ($name in $mocked) {
        $command = Get-Command -Name $name -ErrorAction SilentlyContinue
        Assert-That ($command -and "$($command.CommandType)" -eq 'Function' -and $command.ScriptBlock.File -eq $testFile) "$name must be the replacement from this test"
    }
}

$oldSystemDrive = $env:SystemDrive
$oldAutoLoading = Get-Variable -Name PSModuleAutoLoadingPreference -Scope Global -ValueOnly -ErrorAction SilentlyContinue
$global:DataDrive = @{}
try {
    Import-Module -Name 'Microsoft.PowerShell.Utility', 'Microsoft.PowerShell.Management'
    $global:PSModuleAutoLoadingPreference = 'None'
    Get-Module -Name Storage | Remove-Module -Force

    # Replacements. They follow the documented rules of the real commands, for example
    # that only an uninitialised disk can be initialised.
    function global:Add-DataDriveCall {
        param([string]$Name, $Bound, [string]$Text, [switch]$Prompts)
        if ("$($Bound['ErrorAction'])" -ne 'Stop') { throw "$Name was called without -ErrorAction Stop" }
        if ($Prompts -and (-not $Bound.ContainsKey('Confirm') -or [bool]$Bound['Confirm'])) { throw "$Name could stop at its own confirmation" }
        if ($Text) { $global:DataDrive.Calls.Add("$Name $Text") }
        if ($global:DataDrive.FailOn -eq $Name) { throw "fixture failure in $Name" }
    }
    # Real storage objects are snapshots, so the script must not see later changes in them.
    function global:Copy-DataDriveItem { process { $_.PSObject.Copy() } }
    function global:Get-DataDriveDisk {
        param([uint32]$Number, [switch]$Writable)
        $disk = @($global:DataDrive.Disks | Where-Object { $_.Number -eq $Number })
        if ($disk.Count -ne 1) { throw "No fixture disk $Number" }
        if ($Writable -and $disk[0].IsOffline) { throw 'The disk is offline.' }
        if ($Writable -and $disk[0].IsReadOnly) { throw 'The disk is read only.' }
        return $disk[0]
    }
    function global:Update-HostStorageCache {
        [CmdletBinding()] param()
        Add-DataDriveCall 'Update-HostStorageCache' $PSBoundParameters
    }
    function global:Get-Disk {
        [CmdletBinding()] param([uint32]$Number)
        Add-DataDriveCall 'Get-Disk' $PSBoundParameters
        if ($PSBoundParameters.ContainsKey('Number')) { return Get-DataDriveDisk $Number | Copy-DataDriveItem }
        $global:DataDrive.Disks | Copy-DataDriveItem
    }
    function global:Get-PhysicalDisk {
        [CmdletBinding()] param()
        Add-DataDriveCall 'Get-PhysicalDisk' $PSBoundParameters
        $global:DataDrive.Physical | Copy-DataDriveItem
    }
    function global:Get-Partition {
        [CmdletBinding()] param()
        Add-DataDriveCall 'Get-Partition' $PSBoundParameters
        $global:DataDrive.Partitions | Copy-DataDriveItem
    }
    function global:Get-Volume {
        [CmdletBinding()] param()
        Add-DataDriveCall 'Get-Volume' $PSBoundParameters
        $global:DataDrive.Volumes | Copy-DataDriveItem
    }
    function global:Get-CimInstance {
        [CmdletBinding()] param([string]$ClassName, [string]$Filter)
        Add-DataDriveCall 'Get-CimInstance' $PSBoundParameters
        if ($ClassName -eq 'Win32_PageFileUsage' -and -not $Filter) {
            foreach ($name in $global:DataDrive.PageFiles) { [pscustomobject]@{ Name = $name } }
        } elseif ($ClassName -eq 'Win32_LogicalDisk' -and $Filter -eq "DeviceID='H:'") {
            if ($global:DataDrive.OtherDriveType) {
                [pscustomobject]@{ DeviceID = 'H:'; DriveType = [uint32]$global:DataDrive.OtherDriveType }
            } elseif (@($global:DataDrive.Volumes | Where-Object { $_.DriveLetter -eq 'H' }).Count) {
                [pscustomobject]@{ DeviceID = 'H:'; DriveType = [uint32]3 }
            }
        } else { throw "Unexpected CIM request: $ClassName $Filter" }
    }
    function global:Test-Path {
        [CmdletBinding()] param([string]$LiteralPath)
        if ($LiteralPath -ne 'HKCU:\Network\H') { throw "Unexpected path check: $LiteralPath" }
        return $global:DataDrive.SavedNetworkDrive
    }
    function global:reagentc.exe {
        if (($args -join ' ') -ne '/info') { throw "Unexpected recovery command: $args" }
        $global:LASTEXITCODE = $global:DataDrive.RecoveryExit
        return $global:DataDrive.RecoveryText
    }
    function global:Read-Host {
        [CmdletBinding()] param([Parameter(Position = 0)][string]$Prompt)
        if ($global:DataDrive.Calls.Count) { throw 'A disk was changed before the confirmation' }
        $global:DataDrive.Prompts.Add($Prompt)
        if ($global:DataDrive.OnPrompt) { & $global:DataDrive.OnPrompt | Out-Null }
        return $global:DataDrive.Answer
    }
    function global:Set-Disk {
        [CmdletBinding()] param([Parameter(Mandatory)][uint32]$Number, [bool]$IsOffline, [bool]$IsReadOnly)
        $offlineGiven = $PSBoundParameters.ContainsKey('IsOffline')
        if ($offlineGiven -eq $PSBoundParameters.ContainsKey('IsReadOnly')) { throw 'Set-Disk accepts exactly one of these settings per call' }
        $text = if ($offlineGiven) { "$Number IsOffline=$IsOffline" } else { "$Number IsReadOnly=$IsReadOnly" }
        Add-DataDriveCall 'Set-Disk' $PSBoundParameters $text
        $disk = Get-DataDriveDisk $Number
        if ($offlineGiven) { $disk.IsOffline = $IsOffline; return }
        if ($disk.IsOffline) { throw 'The disk is offline.' }
        $disk.IsReadOnly = $IsReadOnly
    }
    function global:Clear-Disk {
        [CmdletBinding(SupportsShouldProcess)] param([Parameter(Mandatory)][uint32]$Number, [switch]$RemoveData, [switch]$RemoveOEM)
        $text = "$Number$(if ($RemoveData) { ' RemoveData' })$(if ($RemoveOEM) { ' RemoveOEM' })"
        Add-DataDriveCall 'Clear-Disk' $PSBoundParameters $text -Prompts
        $disk = Get-DataDriveDisk $Number -Writable
        if ($disk.PartitionStyle -eq 'RAW') { throw 'The disk has not been initialized.' }
        $disk.PartitionStyle = 'RAW'
        $global:DataDrive.Partitions = @($global:DataDrive.Partitions | Where-Object { $_.DiskNumber -ne $Number })
        $global:DataDrive.Volumes = @($global:DataDrive.Volumes | Where-Object { $_.Path -notlike "*{disk$Number-*" })
    }
    function global:Initialize-Disk {
        [CmdletBinding(SupportsShouldProcess)] param([Parameter(Mandatory)][uint32]$Number, [string]$PartitionStyle)
        Add-DataDriveCall 'Initialize-Disk' $PSBoundParameters "$Number $PartitionStyle" -Prompts
        $disk = Get-DataDriveDisk $Number -Writable
        if ($disk.PartitionStyle -ne 'RAW') { throw 'The disk has already been initialized.' }
        $disk.PartitionStyle = $PartitionStyle
        # Windows adds its small reserved partition by itself.
        Add-Partition $Number 1 $reserved '' 16MB
    }
    function global:New-Partition {
        [CmdletBinding()] param([Parameter(Mandatory)][uint32]$DiskNumber, [switch]$UseMaximumSize)
        Add-DataDriveCall 'New-Partition' $PSBoundParameters "$DiskNumber $(if ($UseMaximumSize) { 'UseMaximumSize' })"
        $disk = Get-DataDriveDisk $DiskNumber -Writable
        if ($disk.PartitionStyle -eq 'RAW') { throw 'The disk has not been initialized.' }
        $partitionNumber = 1 + @($global:DataDrive.Partitions | Where-Object { $_.DiskNumber -eq $DiskNumber }).Count
        Add-Partition $DiskNumber $partitionNumber $basic '' ($disk.Size - 17MB) @{ FileSystem = ''; Label = '' }
        $global:DataDrive.Partitions[-1] | Copy-DataDriveItem
    }
    function global:Format-Volume {
        [CmdletBinding(SupportsShouldProcess)] param([Parameter(Mandatory)]$Partition, [string]$FileSystem, [string]$NewFileSystemLabel)
        Add-DataDriveCall 'Format-Volume' $PSBoundParameters "disk $($Partition.DiskNumber) partition $($Partition.PartitionNumber) $FileSystem $NewFileSystemLabel" -Prompts
        [void](Get-DataDriveDisk $Partition.DiskNumber -Writable)
        $volume = @($global:DataDrive.Volumes | Where-Object { @($Partition.AccessPaths) -contains $_.Path })
        if ($volume.Count -ne 1) { throw 'The partition to format has no volume' }
        $volume[0].FileSystem = $FileSystem
        $volume[0].FileSystemLabel = $NewFileSystemLabel
        $volume[0].SizeRemaining = $volume[0].Size
        $volume[0].HealthStatus = $global:DataDrive.HealthAfterFormat
        $volume[0] | Copy-DataDriveItem
    }
    function global:Set-Partition {
        [CmdletBinding(SupportsShouldProcess)] param([Parameter(Mandatory)][uint32]$DiskNumber, [Parameter(Mandatory)][uint32]$PartitionNumber, [char]$NewDriveLetter)
        Add-DataDriveCall 'Set-Partition' $PSBoundParameters "disk $DiskNumber partition $PartitionNumber letter $NewDriveLetter" -Prompts
        if (@($global:DataDrive.Partitions | Where-Object { $_.DriveLetter -eq $NewDriveLetter }).Count) { throw 'The requested access path is already in use.' }
        $partition = @($global:DataDrive.Partitions | Where-Object { $_.DiskNumber -eq $DiskNumber -and $_.PartitionNumber -eq $PartitionNumber })[0]
        $partition.DriveLetter = $NewDriveLetter
        foreach ($volume in $global:DataDrive.Volumes) {
            if (@($partition.AccessPaths) -contains $volume.Path) { $volume.DriveLetter = $NewDriveLetter }
        }
    }

    function Add-Disk([uint32]$Number, [string]$Model, [string]$Serial, [uint64]$Size, [string]$Bus, [string]$Media, [string]$Style = 'GPT') {
        # Windows may pad serial numbers with spaces, and not in both lists.
        $global:DataDrive.Disks += [pscustomobject]@{
            Number = $Number; FriendlyName = $Model; SerialNumber = "$Serial "; UniqueId = "id-$Number"; Size = $Size; BusType = $Bus
            PartitionStyle = $Style; HealthStatus = 'Healthy'; IsOffline = $false; IsReadOnly = $false; IsSystem = $false; IsBoot = $false; BootFromDisk = $false
        }
        $global:DataDrive.Physical += [pscustomobject]@{
            DeviceId = "$Number"; FriendlyName = $Model; SerialNumber = "  $Serial"; UniqueId = "id-$Number"; Size = $Size; BusType = $Bus; MediaType = $Media
        }
    }
    function Add-Partition([uint32]$DiskNumber, [uint32]$Number, [string]$Type, [string]$Letter, [uint64]$Size, [hashtable]$Volume) {
        $path = "\\?\Volume{disk$DiskNumber-part$Number-$([guid]::NewGuid())}\"
        $character = if ($Letter) { [char]$Letter } else { [char]0 }
        $global:DataDrive.Partitions += [pscustomobject]@{
            DiskNumber = $DiskNumber; PartitionNumber = $Number; DriveLetter = $character; AccessPaths = $(if ($Volume) { @($path) } else { $null })
            Size = $Size; GptType = $Type; MbrType = $null; IsSystem = $false; IsBoot = $false
        }
        if ($Volume) {
            $global:DataDrive.Volumes += [pscustomobject]@{
                DriveLetter = $character; Path = $path; FileSystem = $Volume.FileSystem; FileSystemLabel = $Volume.Label
                Size = $Size; SizeRemaining = [uint64]($Size / 2); HealthStatus = 'Healthy'
            }
        }
    }
    # A Windows SSD (disk 0) and an internal hard drive (disk 1) without partitions.
    function Reset-Fixture {
        $global:DataDrive = @{
            Disks = @(); Physical = @(); Partitions = @(); Volumes = @(); PageFiles = @('C:\pagefile.sys'); OtherDriveType = 0; SavedNetworkDrive = $false
            RecoveryExit = 0; RecoveryText = 'Windows RE location: \\?\GLOBALROOT\device\harddisk0\partition4\Recovery\WindowsRE'
            Answer = ''; OnPrompt = $null; FailOn = ''; HealthAfterFormat = 'Healthy'
            Calls = [System.Collections.Generic.List[string]]::new(); Prompts = [System.Collections.Generic.List[string]]::new()
        }
        Add-Disk 0 'Fixture SSD' 'SSD-0' 1000GB 'NVMe' 'SSD'
        Add-Partition 0 1 $efi '' 100MB @{ FileSystem = 'FAT32'; Label = '' }
        Add-Partition 0 2 $reserved '' 16MB
        Add-Partition 0 3 $basic 'C' 990GB @{ FileSystem = 'NTFS'; Label = 'Windows' }
        Add-Partition 0 4 $recovery '' 700MB @{ FileSystem = 'NTFS'; Label = '' }
        $ssd = Get-DataDriveDisk 0
        $ssd.IsSystem = $true; $ssd.IsBoot = $true; $ssd.BootFromDisk = $true
        $global:DataDrive.Partitions[0].IsSystem = $true
        $global:DataDrive.Partitions[2].IsBoot = $true
        Add-Disk 1 'Fixture HDD' 'HDD-1' 931GB 'SATA' 'HDD'
    }
    function Set-OldContents {
        Reset-Fixture
        Add-Partition 1 1 $linux '' 500GB
        Add-Partition 1 2 $basic 'E' 400GB @{ FileSystem = 'NTFS'; Label = 'Old files' }
    }
    function Invoke-Target([string]$Answer = '', [switch]$NeverErase) {
        $global:DataDrive.Calls.Clear()
        $global:DataDrive.Prompts.Clear()
        $global:DataDrive.Answer = $Answer
        $lines = [System.Collections.Generic.List[string]]::new()
        $failure = ''
        Assert-OnlyMocks
        try { & $target -NeverErase:$NeverErase *>&1 | ForEach-Object { $lines.Add("$_") } } catch { $failure = $_.Exception.Message }
        Assert-OnlyMocks
        return [pscustomobject]@{ Text = $lines -join "`n"; Error = $failure; Calls = @($global:DataDrive.Calls); Prompts = @($global:DataDrive.Prompts) }
    }
    function Assert-Calls($Result, [string[]]$Expected, [string]$Case) {
        Assert-That (($Result.Calls -join ' > ') -ceq ($Expected -join ' > ')) "$Case made the wrong disk changes: $($Result.Calls -join ' > ') $($Result.Error)"
    }
    function Assert-Refused($Result, [string]$Reason, [string]$Case, [int]$Prompts = 0) {
        Assert-Calls $Result @() $Case
        Assert-That (-not $Result.Error) "$Case must let the setup continue, got: $($Result.Error)"
        Assert-That ($Result.Prompts.Count -eq $Prompts) "$Case must ask $Prompts times"
        Assert-That ($Result.Text.Contains($Reason) -and $Result.Text.Contains('Nothing was changed')) "$Case must explain itself, got: $($Result.Text)"
    }
    function Assert-Ready($Result, [string]$Case) {
        Assert-That (-not $Result.Error) "$Case must succeed, got: $($Result.Error)"
        Assert-That ($Result.Text.Contains('H: is ready: NTFS, named Data')) "$Case must confirm the drive, got: $($Result.Text)"
        $onDisk = @($global:DataDrive.Partitions | Where-Object { $_.DriveLetter -eq 'H' })
        Assert-That ($onDisk.Count -eq 1 -and $onDisk[0].DiskNumber -eq 1) "$Case must put H: on disk 1"
        Assert-That (@($global:DataDrive.Partitions | Where-Object { $_.DiskNumber -eq 0 }).Count -eq 4) "$Case must leave the Windows disk alone"
    }

    # The script must not be able to reach any other command.
    $parseErrors = $null
    $ast = [System.Management.Automation.Language.Parser]::ParseFile($target, [ref]$null, [ref]$parseErrors)
    Assert-That ($parseErrors.Count -eq 0) "The script must parse: $parseErrors"
    $ownFunctions = @($ast.FindAll({ param($node) $node -is [System.Management.Automation.Language.FunctionDefinitionAst] }, $true) | ForEach-Object { $_.Name })
    foreach ($name in $ownFunctions) { Assert-That ($name -notin $mocked) "The script must not define its own $name" }
    foreach ($command in $ast.FindAll({ param($node) $node -is [System.Management.Automation.Language.CommandAst] }, $true)) {
        $name = $command.GetCommandName()
        Assert-That ($name -and $name -in ($mocked + $ownFunctions + $harmlessCommands)) "The script calls a command this test does not replace: $($command.Extent.Text)"
    }
    foreach ($call in $ast.FindAll({ param($node) $node -is [System.Management.Automation.Language.InvokeMemberExpressionAst] }, $true)) {
        Assert-That ($call.Member.Extent.Text -in $harmlessMethods) "The script calls a method this test does not know: $($call.Extent.Text)"
    }
    $env:SystemDrive = 'C:'

    # Success, then a second run
    Set-OldContents
    $result = Invoke-Target 'ERASE DISK 1'
    Assert-Calls $result $eraseCalls 'A confirmed disk'
    Assert-Ready $result 'A confirmed disk'
    Assert-That ($result.Prompts.Count -eq 1 -and $result.Prompts[0].Contains('ERASE DISK 1')) 'The exact phrase must be shown once'
    foreach ($shown in @('Disk 1', 'Fixture HDD', 'HDD-1', '931', 'Partition 1: Linux partition', 'not readable by Windows', 'Partition 2: data partition', 'letter E:', 'NTFS', 'Old files', '200', 'EVERYTHING on disk 1 will be permanently erased')) {
        Assert-That ($result.Text.Contains($shown)) "The user must see '$shown' before confirming"
    }
    Assert-Refused (Invoke-Target 'ERASE DISK 1') 'already the NTFS drive Data' 'A finished disk'

    # Wrong confirmations
    foreach ($answer in @('', 'yes', 'erase disk 1', 'ERASE DISK 0', 'ERASE DISK 1 ', 'ERASE DISK 11')) {
        Set-OldContents
        Assert-Refused (Invoke-Target $answer) 'was not confirmed' "The answer '$answer'" 1
    }

    # Disks that are never offered, even with the right phrase ready
    $unsuitable = @(
        @{ Case = 'SSD only'; Reason = 'reports its type as SSD'; Change = { $global:DataDrive.Physical[1].MediaType = 'SSD' } }
        @{ Case = 'Unspecified media'; Reason = 'reports its type as Unspecified'; Change = { $global:DataDrive.Physical[1].MediaType = 'Unspecified' } }
        @{ Case = 'USB hard drive'; Reason = 'connected through USB'; Change = { $global:DataDrive.Physical[1].BusType = 'USB'; $global:DataDrive.Disks[1].BusType = 'USB' } }
        @{ Case = 'USB seen by only one list'; Reason = 'connected through USB'; Change = { $global:DataDrive.Disks[1].BusType = 'USB' } }
        @{ Case = 'Virtual disk'; Reason = 'connected through File Backed Virtual'; Change = { $global:DataDrive.Physical[1].BusType = 'File Backed Virtual' } }
        @{ Case = 'Unmatched serial'; Reason = 'exactly one matching disk'; Change = { $global:DataDrive.Disks[1].SerialNumber = 'OTHER' } }
        @{ Case = 'Unmatched number'; Reason = 'exactly one matching disk'; Change = { $global:DataDrive.Physical[1].DeviceId = '7' } }
        @{ Case = 'EFI partition in use'; Reason = 'this PC starts from it'; Change = {
            $global:DataDrive.Partitions[0].IsSystem = $false; $global:DataDrive.Disks[0].IsSystem = $false; $global:DataDrive.Disks[0].BootFromDisk = $false
            Add-Partition 1 3 $efi '' 100MB @{ FileSystem = 'FAT32'; Label = '' }
            $global:DataDrive.Partitions[-1].IsSystem = $true
        } }
        @{ Case = 'System disk'; Reason = 'this PC starts from it'; Change = { $global:DataDrive.Disks[1].IsSystem = $true } }
        @{ Case = 'Firmware boot disk'; Reason = 'this PC starts from it'; Change = { $global:DataDrive.Disks[1].BootFromDisk = $true } }
        @{ Case = 'Boot disk'; Reason = 'it holds Windows'; Change = { $global:DataDrive.Disks[1].IsBoot = $true } }
        @{ Case = 'Windows volume'; Reason = 'it holds Windows'; Change = { $global:DataDrive.Partitions[2].DriveLetter = [char]'D'; $global:DataDrive.Partitions[5].DriveLetter = [char]'C' } }
        @{ Case = 'Page file'; Reason = 'active Windows page file'; Change = { $global:DataDrive.PageFiles += 'E:\pagefile.sys' } }
        @{ Case = 'Recovery system in use'; Reason = 'recovery system of this Windows'; Change = { $global:DataDrive.RecoveryText = 'x: \\?\GLOBALROOT\device\harddisk1\partition3\Recovery\WindowsRE' } }
        @{ Case = 'Unknown recovery state'; Reason = 'did not report whether that is in use'; Change = { $global:DataDrive.RecoveryExit = 1; Add-Partition 1 3 $recovery '' 700MB @{ FileSystem = 'NTFS'; Label = '' } } }
        @{ Case = 'Unknown start disk'; Reason = 'did not report which disk this PC starts from'; Change = { $global:DataDrive.Partitions[0].IsSystem = $false; $global:DataDrive.Disks[0].IsSystem = $false } }
        @{ Case = 'Unknown Windows disk'; Reason = 'did not report which disk it is installed on'; Change = { $global:DataDrive.Partitions[2].DriveLetter = [char]0; $global:DataDrive.PageFiles = @() } }
        @{ Case = 'Unknown page file disk'; Reason = 'did not report which disk holds the page file'; Change = { $global:DataDrive.PageFiles += 'P:\pagefile.sys' } }
        @{ Case = 'Two hard drives'; Reason = 'More than one internal hard drive'; Change = { Add-Disk 2 'Second HDD' 'HDD-2' 2000GB 'SATA' 'HDD' 'RAW' } }
    )
    foreach ($item in $unsuitable) {
        Set-OldContents
        & $item.Change
        $result = Invoke-Target 'ERASE DISK 1'
        Assert-Refused $result $item.Reason $item.Case
        Assert-That ($result.Text.Contains('HDD-1')) "$($item.Case) must name the disk that was found"
    }
    Assert-That ($result.Text.Contains('HDD-2')) 'Both hard drives must be named'

    # Boot and recovery partitions left by an older Windows are shown, not protected
    Reset-Fixture
    Add-Partition 1 1 $efi '' 100MB @{ FileSystem = 'FAT32'; Label = '' }
    Add-Partition 1 2 $recovery '' 700MB @{ FileSystem = 'NTFS'; Label = '' }
    $result = Invoke-Target 'ERASE DISK 1'
    Assert-Calls $result $eraseCalls 'A disk with unused boot files'
    Assert-Ready $result 'A disk with unused boot files'
    Assert-That ($result.Text.Contains('Partition 1: EFI boot partition') -and $result.Text.Contains('Partition 2: recovery partition')) 'Unused boot and recovery partitions must be listed'

    # An existing Data drive only gets the letter
    foreach ($letter in @('E', '')) {
        Reset-Fixture
        Add-Partition 1 1 $reserved '' 16MB
        Add-Partition 1 2 $basic $letter 930GB @{ FileSystem = 'NTFS'; Label = 'Data' }
        $result = Invoke-Target
        Assert-Calls $result @($letterCall) "Data with letter '$letter'"
        Assert-Ready $result "Data with letter '$letter'"
        Assert-That ($result.Prompts.Count -eq 0) 'Changing only the letter must not ask to erase'
    }

    # -NeverErase never asks and never erases, whatever is on the disk
    foreach ($contents in @('old files', 'nothing', 'raw', 'offline')) {
        if ($contents -eq 'old files') { Set-OldContents } else { Reset-Fixture }
        if ($contents -eq 'raw') { $global:DataDrive.Disks[1].PartitionStyle = 'RAW' }
        if ($contents -eq 'offline') { $global:DataDrive.Disks[1].IsOffline = $true; $global:DataDrive.Disks[1].IsReadOnly = $true }
        $result = Invoke-Target 'ERASE DISK 1' -NeverErase
        Assert-Refused $result 'would have to be erased first' "-NeverErase with $contents"
        Assert-That (-not $result.Text.Contains('will be permanently erased')) '-NeverErase must not announce erasing'
    }
    Set-OldContents
    Add-Disk 2 'Second HDD' 'HDD-2' 2000GB 'SATA' 'HDD' 'RAW'
    Assert-Refused (Invoke-Target 'ERASE DISK 1' -NeverErase) 'More than one internal hard drive' '-NeverErase with two hard drives'
    # An existing Data drive still gets its letter
    Reset-Fixture
    Add-Partition 1 1 $reserved '' 16MB
    Add-Partition 1 2 $basic 'E' 930GB @{ FileSystem = 'NTFS'; Label = 'Data' }
    $result = Invoke-Target -NeverErase
    Assert-Calls $result @($letterCall) '-NeverErase with a Data drive'
    Assert-Ready $result '-NeverErase with a Data drive'

    # H: belongs to something else
    foreach ($existing in @('Old files', 'Data')) {
        foreach ($type in @(@(2, 'a removable drive'), @(3, 'another drive'), @(4, 'a network drive'), @(5, 'a CD/DVD drive'))) {
            Set-OldContents
            $global:DataDrive.Volumes[-1].FileSystemLabel = $existing
            $global:DataDrive.OtherDriveType = $type[0]
            Assert-Refused (Invoke-Target 'ERASE DISK 1') $type[1] "H: used by $($type[1]) with $existing"
        }
        Set-OldContents
        $global:DataDrive.Volumes[-1].FileSystemLabel = $existing
        $global:DataDrive.SavedNetworkDrive = $true
        Assert-Refused (Invoke-Target 'ERASE DISK 1') 'a saved network drive' "A saved network drive with $existing"
    }
    Reset-Fixture
    Add-Partition 1 1 $basic 'H' 100GB @{ FileSystem = 'NTFS'; Label = 'Old files' }
    Add-Partition 1 2 $basic 'E' 800GB @{ FileSystem = 'NTFS'; Label = 'Data' }
    Assert-Refused (Invoke-Target 'ERASE DISK 1') 'another partition on the same disk' 'H: beside Data on the same disk'

    # Without a Data drive, H: on the disk itself is part of what gets erased
    Reset-Fixture
    Add-Partition 1 1 $reserved '' 16MB
    Add-Partition 1 2 $basic 'H' 930GB @{ FileSystem = ''; Label = '' }
    $result = Invoke-Target 'ERASE DISK 1'
    Assert-Calls $result $eraseCalls 'An unformatted H: on the disk'
    Assert-Ready $result 'An unformatted H: on the disk'
    Assert-That ($result.Text.Contains('letter H:')) 'The old H: must be shown before the confirmation'

    # Something changes while the question is open
    $changes = @(
        @{ Case = 'Another serial'; Change = { $global:DataDrive.Disks[1].SerialNumber = 'HDD-9'; $global:DataDrive.Physical[1].SerialNumber = 'HDD-9' } }
        @{ Case = 'Another size'; Change = { $global:DataDrive.Disks[1].Size = 500GB } }
        @{ Case = 'Another number'; Change = { $global:DataDrive.Disks[1].Number = [uint32]2; $global:DataDrive.Physical[1].DeviceId = '2' } }
        @{ Case = 'A missing disk'; Change = { $global:DataDrive.Disks = @($global:DataDrive.Disks[0]); $global:DataDrive.Physical = @($global:DataDrive.Physical[0]) } }
        @{ Case = 'A new system disk'; Change = { $global:DataDrive.Disks[1].IsSystem = $true } }
        @{ Case = 'A new page file'; Change = { $global:DataDrive.PageFiles += 'E:\pagefile.sys' } }
        @{ Case = 'Another drive name'; Change = { $global:DataDrive.Volumes[-1].FileSystemLabel = 'New files' } }
        @{ Case = 'A second hard drive'; Change = { Add-Disk 2 'Second HDD' 'HDD-2' 931GB 'SATA' 'HDD' } }
        @{ Case = 'A USB stick at H:'; Change = { $global:DataDrive.OtherDriveType = 2 } }
    )
    foreach ($item in $changes) {
        Set-OldContents
        $global:DataDrive.OnPrompt = $item.Change
        Assert-Refused (Invoke-Target 'ERASE DISK 1') 'changed while waiting' $item.Case 1
    }

    # An uninitialised disk, and one that is offline and read-only
    Reset-Fixture
    $global:DataDrive.Disks[1].PartitionStyle = 'RAW'
    $result = Invoke-Target 'ERASE DISK 1'
    Assert-Calls $result $rawCalls 'An uninitialised disk'
    Assert-Ready $result 'An uninitialised disk'
    Assert-That ($result.Text.Contains('Windows shows no partitions on it')) 'An empty disk must be described as empty'
    foreach ($answer in @('ERASE DISK 1', 'no')) {
        Reset-Fixture
        Add-Partition 1 1 $basic '' 930GB
        $global:DataDrive.Disks[1].IsOffline = $true
        $global:DataDrive.Disks[1].IsReadOnly = $true
        $result = Invoke-Target $answer
        Assert-That ($result.Text.Contains('cannot show the files') -and $result.Text.Contains('read-only')) 'Offline and read-only must be shown'
        if ($answer -eq 'no') {
            Assert-Refused $result 'was not confirmed' 'A declined offline disk' 1
        } else {
            Assert-Calls $result (@('Set-Disk 1 IsOffline=False', 'Set-Disk 1 IsReadOnly=False') + $eraseCalls) 'An offline and read-only disk'
            Assert-Ready $result 'An offline and read-only disk'
        }
    }

    # Each failing step stops at once, names the state of the disk, and can be repeated
    $failures = @(
        @('Clear-Disk', 'may be partly erased'),
        @('Initialize-Disk', 'is empty and has no usable partition'),
        @('New-Partition', 'is empty and has no usable partition'),
        @('Format-Volume', 'not completely formatted'),
        @('Set-Partition', 'may not have the letter H: yet')
    )
    for ($index = 0; $index -lt $failures.Count; $index++) {
        $name, $stateText = $failures[$index]
        Set-OldContents
        $global:DataDrive.FailOn = $name
        $result = Invoke-Target 'ERASE DISK 1'
        Assert-Calls $result $eraseCalls[0..$index] "A failing $name"
        Assert-That ($result.Error.Contains("fixture failure in $name") -and $result.Error.Contains("Disk 1 ") -and $result.Error.Contains($stateText)) "A failing $name must report the disk state, got: $($result.Error)"
        $global:DataDrive.FailOn = ''
        $result = Invoke-Target 'ERASE DISK 1'
        Assert-Ready $result "A repeat after a failing $name"
        if ($name -eq 'Set-Partition') { Assert-Calls $result @($letterCall) 'A repeat that only misses the letter' }
    }
    Set-OldContents
    $global:DataDrive.Disks[1].IsReadOnly = $true
    $global:DataDrive.FailOn = 'Set-Disk'
    $result = Invoke-Target 'ERASE DISK 1'
    Assert-Calls $result @('Set-Disk 1 IsReadOnly=False') 'A disk that stays read-only'
    Assert-That ($result.Error.Contains('Disk 1 was not erased')) 'A disk that stays read-only must be reported as not erased'
    Set-OldContents
    $global:DataDrive.FailOn = 'Get-Partition'
    $result = Invoke-Target 'ERASE DISK 1'
    Assert-Calls $result @() 'Unreadable partitions'
    Assert-That ($result.Error.Contains('No disk was changed')) 'Unreadable partitions must stop without changes'
    Set-OldContents
    $global:DataDrive.HealthAfterFormat = 'Full Repair Needed'
    $result = Invoke-Target 'ERASE DISK 1'
    Assert-Calls $result $eraseCalls 'An unhealthy new drive'
    Assert-That ($result.Error.Contains('did not pass the final check') -and $result.Error.Contains('Full Repair Needed') -and -not $result.Text.Contains('H: is ready')) 'An unhealthy new drive must not be reported as ready'

    $global:LASTEXITCODE = 0
    Write-Host 'Data drive fixtures passed: erasing, refusals, -NeverErase, confirmation, letter changes, changed disks, uninitialised disks and failures. No real disk was used.'
} finally {
    foreach ($name in $mocked + $helpers) { Remove-Item -LiteralPath "Function:\$name" -ErrorAction SilentlyContinue }
    Remove-Variable -Name DataDrive -Scope Global -ErrorAction SilentlyContinue
    if ($null -eq $oldAutoLoading) { Remove-Variable -Name PSModuleAutoLoadingPreference -Scope Global -ErrorAction SilentlyContinue }
    else { $global:PSModuleAutoLoadingPreference = $oldAutoLoading }
    $env:SystemDrive = $oldSystemDrive
}
