#Requires -Version 7.0
#Requires -RunAsAdministrator
# Prepares the PC's only internal hard drive as one NTFS drive: H:, named Data.
# Erases that disk, but only after showing its contents and a typed confirmation.
# With -NeverErase it does not ask and leaves a disk alone that would have to be erased.
[CmdletBinding()]
param([switch]$NeverErase)
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'
$driveLetter = 'H'
$driveLabel = 'Data'
$internalBuses = @('SATA', 'SAS', 'RAID', 'ATA')
$partitionKinds = @{
    'c12a7328-f81f-11d2-ba4b-00a0c93ec93b' = 'EFI boot partition'
    'e3c9e316-0b5c-4db8-817d-f92df00215ae' = 'Microsoft reserved partition'
    'ebd0a0a2-b9e5-4433-87c0-68b6b72699c7' = 'data partition'
    'de94bba4-06d1-4d40-a16a-bfd50179d6ac' = 'recovery partition'
    '0fc63daf-8483-4772-8e79-3d69d8477de4' = 'Linux partition'
}

# Says why the drive was not set up. Unattended setup shows a warning to the person afterwards.
function Write-Refusal([string]$Text) { if ($NeverErase) { Write-Warning $Text } else { Write-Host $Text } }
function Format-Size($Bytes) { return '{0:N1} GB' -f ($Bytes / 1GB) }
# Windows reports "no letter" as an empty value or as character 0.
function Get-Letter($Item) { return "$($Item.DriveLetter)".Trim([char]0) }

# Storage cmdlets are module functions, so they ignore this script's
# $ErrorActionPreference. Each call therefore needs its own -ErrorAction Stop.
function Get-StorageState {
    Update-HostStorageCache -ErrorAction Stop
    $disks = @(Get-Disk -ErrorAction Stop)
    $partitions = @(Get-Partition -ErrorAction Stop)
    $volumes = @(Get-Volume -ErrorAction Stop)

    # Find out where Windows, its boot files and its page files really are.
    # When Windows cannot say, no disk is safe to erase.
    $unknown = @()
    $windowsDisks = @($partitions | Where-Object { (Get-Letter $_) -eq "$env:SystemDrive".Trim(':') } | ForEach-Object { $_.DiskNumber })
    if ($windowsDisks.Count -eq 0) { $unknown += 'Windows did not report which disk it is installed on' }
    $systemDisks = @($disks | Where-Object { $_.IsSystem } | ForEach-Object { $_.Number })
    $systemDisks += @($partitions | Where-Object { $_.IsSystem } | ForEach-Object { $_.DiskNumber })
    if ($systemDisks.Count -eq 0) { $unknown += 'Windows did not report which disk this PC starts from' }
    $pageFileDisks = @()
    foreach ($pageFile in @(Get-CimInstance -ClassName Win32_PageFileUsage -ErrorAction Stop)) {
        $holders = @($partitions | Where-Object { (Get-Letter $_) -and "$($pageFile.Name)" -like "$(Get-Letter $_):*" } | ForEach-Object { $_.DiskNumber })
        if ($holders.Count -eq 0) { $unknown += "Windows did not report which disk holds the page file $($pageFile.Name)" }
        $pageFileDisks += $holders
    }
    # The location is printed as \\?\GLOBALROOT\device\harddisk0\partition4\... in every language.
    $recoveryInfo = reagentc.exe /info 2>&1 | Out-String
    $recoveryKnown = $LASTEXITCODE -eq 0
    $recoveryDisks = @([regex]::Matches($recoveryInfo, 'harddisk(\d+)\\partition', 'IgnoreCase') | ForEach-Object { [uint32]$_.Groups[1].Value })

    $candidates = @()
    $skipped = @()
    foreach ($physical in @(Get-PhysicalDisk -ErrorAction Stop)) {
        $bus = "$($physical.BusType)"
        $media = "$($physical.MediaType)"
        $model = "$($physical.FriendlyName)".Trim()
        $serial = "$($physical.SerialNumber)".Trim()
        # The number alone could point to another disk: the serial number (or, if a
        # disk reports none, the unique ID) must agree as well.
        $matched = @($disks | Where-Object {
            $diskSerial = "$($_.SerialNumber)".Trim()
            $sameDisk = if ($serial -and $diskSerial) { $serial -eq $diskSerial } else { $physical.UniqueId -and $physical.UniqueId -eq $_.UniqueId }
            "$($_.Number)" -eq "$($physical.DeviceId)" -and $sameDisk
        })
        $reasons = @()
        if ($bus -notin $internalBuses) {
            $reasons += "it is connected through $bus, not as an internal hard drive"
        } elseif ($media -ne 'HDD') {
            $reasons += "Windows reports its type as $media, not as a hard drive (HDD)"
        } elseif ($matched.Count -ne 1) {
            $reasons += 'Windows does not list exactly one matching disk that can be partitioned'
        } else {
            $disk = $matched[0]
            $own = @($partitions | Where-Object { $_.DiskNumber -eq $disk.Number })
            $reasons += $unknown
            if ("$($disk.BusType)" -notin $internalBuses) { $reasons += "it is connected through $($disk.BusType), not as an internal hard drive" }
            if ($disk.IsBoot -or $windowsDisks -contains $disk.Number -or @($own | Where-Object { $_.IsBoot }).Count) { $reasons += 'it holds Windows' }
            if ($disk.BootFromDisk -or $systemDisks -contains $disk.Number) { $reasons += 'this PC starts from it (it holds the EFI or system partition)' }
            if ($pageFileDisks -contains $disk.Number) { $reasons += 'it holds an active Windows page file' }
            if ($recoveryDisks -contains $disk.Number) { $reasons += 'it holds the recovery system of this Windows' }
            if (-not $recoveryKnown -and @($own | Where-Object { "$($_.GptType)" -like '*de94bba4-06d1-4d40-a16a-bfd50179d6ac*' -or $_.MbrType -eq 39 }).Count) {
                $reasons += 'it has a recovery partition and Windows did not report whether that is in use'
            }
        }
        if ($reasons.Count -gt 0) {
            $skipped += "Disk $($physical.DeviceId): $model, serial $serial, $(Format-Size $physical.Size). Skipped: $($reasons -join '; ')."
            continue
        }

        $contents = @()
        foreach ($partition in @($own | Sort-Object -Property PartitionNumber)) {
            $letter = Get-Letter $partition
            $kind = $partitionKinds["$($partition.GptType)" -replace '[{}]', '']
            $entry = [pscustomobject]@{
                Number = $partition.PartitionNumber
                Kind = $(if ($kind) { $kind } else { 'partition' })
                Letter = $letter
                Size = $partition.Size
                FileSystem = ''
                Label = ''
                Used = 0
                Health = ''
            }
            foreach ($volume in $volumes) {
                if (@($partition.AccessPaths) -contains $volume.Path -or ($letter -and (Get-Letter $volume) -eq $letter)) {
                    $entry.FileSystem = "$($volume.FileSystem)"
                    $entry.Label = "$($volume.FileSystemLabel)"
                    $entry.Used = $volume.Size - $volume.SizeRemaining
                    $entry.Health = "$($volume.HealthStatus)"
                }
            }
            $contents += $entry
        }
        $identity = @($disk.Number, $serial, $disk.UniqueId, $disk.Size, $disk.PartitionStyle, $disk.IsOffline, $disk.IsReadOnly)
        $identity += @($contents | ForEach-Object { "$($_.Number)/$($_.Kind)/$($_.Letter)/$($_.Size)/$($_.FileSystem)/$($_.Label)" })
        $candidates += [pscustomobject]@{
            Number = $disk.Number
            Model = $model
            Serial = $serial
            Size = $disk.Size
            Health = "$($disk.HealthStatus)"
            IsOffline = $disk.IsOffline
            IsReadOnly = $disk.IsReadOnly
            Partitions = $contents
            Identity = $identity -join '|'
        }
    }
    return [pscustomobject]@{ Candidates = $candidates; Skipped = $skipped }
}

# Names what else uses the drive letter, or returns an empty text when it is free.
# A partition of the given disk does not count: it is shown before that disk is erased.
function Get-LetterUser($Disk) {
    # Saved network drives are recorded here even while they are disconnected.
    if (Test-Path -LiteralPath "HKCU:\Network\$driveLetter") { return 'a saved network drive' }
    if (@($Disk.Partitions | Where-Object { $_.Letter -eq $driveLetter }).Count) { return '' }
    foreach ($logical in @(Get-CimInstance -ClassName Win32_LogicalDisk -Filter "DeviceID='${driveLetter}:'" -ErrorAction Stop)) {
        switch ($logical.DriveType) {
            2 { return 'a removable drive' }
            4 { return 'a network drive' }
            5 { return 'a CD/DVD drive' }
            default { return 'another drive' }
        }
    }
    return ''
}

function Confirm-DataDrive($DiskNumber) {
    Update-HostStorageCache -ErrorAction Stop
    $onDisk = @(Get-Partition -ErrorAction Stop | Where-Object { $_.DiskNumber -eq $DiskNumber -and (Get-Letter $_) -eq $driveLetter })
    $volume = @(Get-Volume -ErrorAction Stop | Where-Object { (Get-Letter $_) -eq $driveLetter })
    if ($onDisk.Count -ne 1 -or $volume.Count -ne 1) { throw "The final check did not find ${driveLetter}: on disk $DiskNumber." }
    $volume = $volume[0]
    if ($volume.FileSystem -ne 'NTFS' -or $volume.FileSystemLabel -ne $driveLabel -or "$($volume.HealthStatus)" -ne 'Healthy') {
        throw "${driveLetter}: did not pass the final check (file system '$($volume.FileSystem)', name '$($volume.FileSystemLabel)', health '$($volume.HealthStatus)')."
    }
    Write-Host "${driveLetter}: is ready: NTFS, named $driveLabel, $(Format-Size $volume.Size), healthy. Windows connects it automatically at each start."
}

$progress = 'No disk was changed.'
try {
    $state = Get-StorageState
    if ($state.Candidates.Count -ne 1) {
        foreach ($line in $state.Skipped) { Write-Host $line }
        foreach ($found in $state.Candidates) {
            Write-Host "Disk $($found.Number): $($found.Model), serial $($found.Serial), $(Format-Size $found.Size). Skipped: it is not the only internal hard drive."
        }
        $summary = if ($state.Candidates.Count -eq 0) { 'No suitable internal hard drive was found' } else { 'More than one internal hard drive was found, so none was chosen' }
        Write-Refusal "$summary for ${driveLetter}:. Nothing was changed."
        return
    }

    $target = $state.Candidates[0]
    $number = $target.Number
    $dataPartitions = @($target.Partitions | Where-Object { $_.FileSystem -eq 'NTFS' -and $_.Label -eq $driveLabel })
    foreach ($partition in $dataPartitions) {
        if ($partition.Letter -eq $driveLetter) {
            Write-Host "${driveLetter}: is already the NTFS drive $driveLabel on disk $number ($(Format-Size $partition.Size), health: $($partition.Health)). Nothing was changed."
            return
        }
    }
    $letterUser = Get-LetterUser $target
    if (-not $letterUser -and $dataPartitions.Count -eq 1 -and @($target.Partitions | Where-Object { $_.Letter -eq $driveLetter }).Count) {
        $letterUser = 'another partition on the same disk'
    }
    if ($letterUser) {
        Write-Refusal "The letter ${driveLetter}: is already used by $letterUser. Nothing was changed. Give that drive another letter and run this again."
        return
    }
    if ($dataPartitions.Count -eq 1) {
        $progress = "Disk $number was not erased; only the letter of its drive $driveLabel may have changed."
        Write-Host "Disk $number already has the NTFS drive $driveLabel. Its files stay; it only gets the letter ${driveLetter}:."
        Set-Partition -DiskNumber $number -PartitionNumber $dataPartitions[0].Number -NewDriveLetter $driveLetter -Confirm:$false -ErrorAction Stop
        Confirm-DataDrive $number
        return
    }

    Write-Host "Disk $number can be prepared as ${driveLetter}: ($driveLabel)."
    Write-Host "  Model: $($target.Model)"
    Write-Host "  Serial number: $(if ($target.Serial) { $target.Serial } else { 'not reported' })"
    Write-Host "  Size: $(Format-Size $target.Size)"
    Write-Host "  Health: $($target.Health)"
    if ($target.IsOffline) { Write-Host '  This disk is offline, so Windows cannot show the files or drives that may be on it.' }
    if ($target.IsReadOnly) { Write-Host '  This disk is set to read-only. That is switched off if you continue.' }
    if ($target.Partitions.Count -eq 0) { Write-Host '  Windows shows no partitions on it.' }
    foreach ($partition in $target.Partitions) {
        $letterText = if ($partition.Letter) { "letter $($partition.Letter):" } else { 'no letter' }
        $contentText = if ($partition.FileSystem) { "$($partition.FileSystem), name '$($partition.Label)', $(Format-Size $partition.Used) used" } else { 'contents not readable by Windows' }
        Write-Host "  Partition $($partition.Number): $($partition.Kind), $(Format-Size $partition.Size), $letterText, $contentText"
    }
    if ($NeverErase) {
        Write-Refusal "${driveLetter}: was not set up, because disk $number would have to be erased first. Nothing was changed. To erase it, run Initialize-DataDrive.ps1 without -NeverErase."
        return
    }
    Write-Host "EVERYTHING on disk $number will be permanently erased, including all partitions listed above."
    $phrase = "ERASE DISK $number"
    $answer = Read-Host "Type $phrase to erase it, or press Enter to leave it as it is"
    if ($answer -cne $phrase) {
        Write-Host "Disk $number was not confirmed. Nothing was changed."
        return
    }

    # Time has passed at the prompt: read everything again and erase only the disk that was shown.
    $state = Get-StorageState
    if ($state.Candidates.Count -ne 1 -or $state.Candidates[0].Identity -cne $target.Identity -or (Get-LetterUser $state.Candidates[0])) {
        Write-Host 'The disks or drive letters changed while waiting for the confirmation. Nothing was changed. Run this again to see the current state.'
        return
    }

    $progress = "Disk $number was not erased, but it may have been switched online or to writable."
    if ($target.IsOffline) { Set-Disk -Number $number -IsOffline $false -ErrorAction Stop }
    if ((Get-Disk -Number $number -ErrorAction Stop).IsReadOnly) { Set-Disk -Number $number -IsReadOnly $false -ErrorAction Stop }
    # Clear-Disk rejects a disk that is not initialised, and Initialize-Disk one that is.
    if ((Get-Disk -Number $number -ErrorAction Stop).PartitionStyle -ne 'RAW') {
        $progress = "Disk $number may be partly erased; treat everything that was on it as lost."
        Clear-Disk -Number $number -RemoveData -RemoveOEM -Confirm:$false -ErrorAction Stop
    }
    $progress = "Disk $number is empty and has no usable partition."
    Initialize-Disk -Number $number -PartitionStyle GPT -Confirm:$false -ErrorAction Stop
    $created = New-Partition -DiskNumber $number -UseMaximumSize -ErrorAction Stop
    # The letter comes last, so Explorer does not see an unformatted drive and offer to format it.
    $progress = "Disk $number is erased and has one new partition without a letter that is not completely formatted."
    Format-Volume -Partition $created -FileSystem NTFS -NewFileSystemLabel $driveLabel -Confirm:$false -ErrorAction Stop | Out-Null
    $progress = "Disk $number is erased and formatted as NTFS with the name $driveLabel, but may not have the letter ${driveLetter}: yet."
    Set-Partition -DiskNumber $number -PartitionNumber $created.PartitionNumber -NewDriveLetter $driveLetter -Confirm:$false -ErrorAction Stop
    $progress = "Disk $number is erased, formatted and was given the letter ${driveLetter}:, but could not be confirmed as ready."
    Confirm-DataDrive $number
} catch {
    throw "Preparing the hard drive for ${driveLetter}: failed: $($_.Exception.Message) State: $progress Fix the reported problem, then run this again."
}
