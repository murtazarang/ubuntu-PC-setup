#Requires -Version 7.0
# Delete the Hermes + llama.cpp stack and offline Wikipedia that earlier versions of this setup installed.
[CmdletBinding()]
param([switch]$InventoryOnly)
Set-StrictMode -Version Latest
$ErrorActionPreference='Stop'
if(-not $IsWindows){throw 'Native Windows is required.'}
$stack=Join-Path $env:LOCALAPPDATA 'PCSetup\local-ai'
$wikipedia=Join-Path $env:LOCALAPPDATA 'OpenZIM'
$archive='wikipedia_en_all_nopic_2026-06.zim'
# The old installer kept its downloaded checksum as .sha256.download.
$archiveFiles=@($archive,"$archive.part","$archive.sha256","$archive.sha256.download")

function Test-UnderPath([string]$Path,[string]$Root){
    $p=[IO.Path]::GetFullPath($Path).TrimEnd('\')
    $r=[IO.Path]::GetFullPath($Root).TrimEnd('\')
    return $p.Equals($r,[StringComparison]::OrdinalIgnoreCase) -or $p.StartsWith($r+'\',[StringComparison]::OrdinalIgnoreCase)
}
function Get-LinkedPart([string]$Path){
    $item=Get-Item -LiteralPath $Path -Force
    while($null -ne $item){
        if($item.Attributes -band [IO.FileAttributes]::ReparsePoint){return $item.FullName}
        $item=if($item -is [IO.DirectoryInfo]){$item.Parent}else{$item.Directory}
    }
}
function Assert-InternalLink([IO.FileSystemInfo]$Link,[string]$Root){
    $inside=$false
    $target=@($Link.Target)
    if($Link.LinkType -in @('Junction','SymbolicLink') -and $target.Count -eq 1 -and $target[0]){
        # Some tools store the extended form (\\?\C:\... or \??\C:\...) of an ordinary path.
        $path=[string]$target[0] -replace '^\\[\\?]\?\\(?=[A-Za-z]:\\)',''
        if($Link.LinkType -eq 'SymbolicLink' -and -not [IO.Path]::IsPathFullyQualified($path)){
            $path=[IO.Path]::Combine([IO.Path]::GetDirectoryName($Link.FullName),$path)
        }
        $inside=[IO.Path]::IsPathFullyQualified($path) -and (Test-UnderPath $path $Root)
    }
    if(-not $inside){throw "Refusing a link that leaves the old setup: $($Link.FullName). Nothing was deleted. Remove that link yourself, then rerun."}
}
# One walk gives the size and the links. Links are checked but never entered: the npm, uv and
# Hermes package folders link to each other, and those links must stay inside the same target.
function Get-TargetContent([string]$Path){
    $linked=Get-LinkedPart $Path
    if($linked){throw "Refusing linked path: $linked. Nothing was deleted."}
    $bytes=[long]0
    $links=[Collections.Generic.List[System.IO.FileSystemInfo]]::new()
    $pending=[Collections.Generic.Stack[System.IO.FileSystemInfo]]::new()
    $pending.Push((Get-Item -LiteralPath $Path -Force))
    while($pending.Count){
        $item=$pending.Pop()
        if($item.Attributes -band [IO.FileAttributes]::ReparsePoint){
            Assert-InternalLink $item $Path
            $links.Add($item)
        }elseif($item -is [IO.FileInfo]){
            $bytes+=$item.Length
        }else{
            foreach($child in $item.EnumerateFileSystemInfos()){$pending.Push($child)}
        }
    }
    [pscustomobject]@{Path=$Path;Bytes=$bytes;Links=$links}
}
function Get-CustomArchivePaths{
    $reference=Join-Path $wikipedia 'reference.json'
    if(-not(Test-Path -LiteralPath $reference -PathType Leaf)){return}
    $directory=$null
    try{
        $record=Get-Content -LiteralPath $reference -Raw|ConvertFrom-Json -AsHashtable
        if($record -is [Collections.IDictionary] -and $record['archive_directory'] -is [string] -and
           [IO.Path]::IsPathFullyQualified($record['archive_directory'])){
            $directory=[IO.Path]::GetFullPath($record['archive_directory'])
        }
    }catch{Write-Warning $_.Exception.Message}
    if(-not $directory){
        Write-Warning "Could not read the Wikipedia folder from $reference. If you kept the archive in another folder, delete $archive there yourself."
        return
    }
    if((Test-UnderPath $directory $wikipedia) -or (Test-UnderPath $directory $stack)){return}
    if(-not [IO.Directory]::Exists($directory)){
        Write-Warning "The recorded Wikipedia folder is not available: $directory. An archive on a disconnected drive is not deleted."
        return
    }
    foreach($name in $archiveFiles){
        $path=[IO.Path]::Combine($directory,$name)
        if([IO.File]::Exists($path)){$path}
    }
}
function Get-ShortcutPaths{
    $shell=New-Object -ComObject WScript.Shell
    $desktop=[string]$shell.SpecialFolders.Item('Desktop')
    if(-not $desktop){return}
    foreach($name in @('Start Local AI.lnk','Stop Local AI.lnk')){
        $path=Join-Path $desktop $name
        if(-not(Test-Path -LiteralPath $path -PathType Leaf)){continue}
        if(Get-LinkedPart $path){Write-Warning "Keeping a shortcut in a linked folder; delete it yourself: $path";continue}
        if($shell.CreateShortcut($path).Description -cne 'Ubuntu PC Setup Hermes local AI shortcut'){
            Write-Warning "Keeping unrecognized shortcut: $path"
            continue
        }
        $path
    }
}
function Get-StackTargets{
    $folders=@(foreach($path in @($wikipedia,$stack)){if(Test-Path -LiteralPath $path){Get-TargetContent $path}})
    # Outside archives come first: deleting OpenZIM also deletes the record that locates them.
    foreach($path in @(Get-CustomArchivePaths)){Get-TargetContent $path}
    $folders
    foreach($path in @(Get-ShortcutPaths)){Get-TargetContent $path}
}
function Get-UnknownWikipediaItems{
    if(Test-Path -LiteralPath $wikipedia -PathType Container){
        Get-ChildItem -LiteralPath $wikipedia -Force|Where-Object {$_.Name -notin @('tools','bin','archives','reference.json')}
    }
    $archives=Join-Path $wikipedia 'archives'
    if(Test-Path -LiteralPath $archives -PathType Container){
        Get-ChildItem -LiteralPath $archives -Force|Where-Object {$_.Name -notin $archiveFiles}
    }
}
function Get-OtherSkillFolders{
    $skills=Join-Path $stack 'hermes-home\skills'
    if(-not(Test-Path -LiteralPath $skills -PathType Container)){return}
    $known=@('offline-wikipedia')
    $record=Join-Path $stack 'hermes-home\pc-setup-skills.json'
    try{
        $known+=@(Get-Content -LiteralPath $record -Raw|ConvertFrom-Json|ForEach-Object {[string]$_.destination})
    }catch{Write-Warning "Could not read the list of installed skills ($record); every skill folder will be backed up."}
    Get-ChildItem -LiteralPath $skills -Directory -Force|Where-Object {$_.Name -notin $known}
}
function Assert-CopyableSkills([object[]]$Folders,[object[]]$Targets){
    foreach($link in @($Targets|ForEach-Object {$_.Links})){
        foreach($folder in $Folders){
            if(Test-UnderPath $link.FullName $folder.FullName){
                throw "This skill contains a link and cannot be backed up automatically: $($link.FullName). Nothing was deleted. Move the skill elsewhere yourself, then rerun."
            }
        }
    }
}
function Backup-Skills([object[]]$Folders){
    $backup=Join-Path $env:USERPROFILE 'Documents\Hermes skills backup'
    New-Item -ItemType Directory -Force -Path $backup|Out-Null
    foreach($folder in $Folders){
        $destination=Join-Path $backup $folder.Name
        for($copy=2;Test-Path -LiteralPath $destination;$copy++){$destination=Join-Path $backup "$($folder.Name) ($copy)"}
        Copy-Item -LiteralPath $folder.FullName -Destination $destination -Recurse -Force
        Write-Host "Backed up skill: $destination"
    }
}
function Stop-SetupEngine{
    $localSetup=Join-Path $stack 'scripts\local_setup.py'
    $settings=Join-Path $stack 'desktop.json'
    foreach($path in @($localSetup,$settings,(Join-Path $stack 'engine\process.json'))){
        # Without all three this setup never started an engine; the process check still follows.
        if(-not(Test-Path -LiteralPath $path -PathType Leaf)){return}
    }
    $hardware=[string](Get-Content -LiteralPath $settings -Raw|ConvertFrom-Json).profile
    $uv=(Get-Command uv.exe -CommandType Application -ErrorAction Stop).Source
    & $uv run --no-project --managed-python --python 3.12 python $localSetup stop --root $stack --profile $hardware|Out-Host
    if($LASTEXITCODE -ne 0){throw 'The old Local AI engine could not be stopped. Nothing was deleted. Restart Windows, then rerun.'}
}
function Get-StackProcesses([string[]]$Paths){
    foreach($process in @(Get-CimInstance Win32_Process -ErrorAction Stop)){
        foreach($path in $Paths){
            if(($process.ExecutablePath -and (Test-UnderPath $process.ExecutablePath $path)) -or
               ($process.CommandLine -and $process.CommandLine.Replace('/','\').IndexOf($path,[StringComparison]::OrdinalIgnoreCase) -ge 0)){
                "$($process.Name) (PID $($process.ProcessId))"
                break
            }
        }
    }
}
function Assert-StackStopped([string[]]$Paths){
    # The engine needs a moment to exit after it was told to stop.
    for($attempt=1;$attempt -le 10;$attempt++){
        $running=@(Get-StackProcesses $Paths)
        if(-not $running.Count){return}
        Start-Sleep -Seconds 1
    }
    throw "Still running from the old setup: $($running -join ', '). Nothing was deleted. Close Hermes and Open WebUI or restart Windows, then rerun."
}
function Format-Size([long]$Bytes){
    if($Bytes -ge 1GB){return '{0:N1} GB' -f ($Bytes/1GB)}
    return '{0:N1} MB' -f ($Bytes/1MB)
}

$targets=@(Get-StackTargets)
if(-not $targets.Count){Write-Host 'No old Hermes or offline Wikipedia setup was found. Nothing to delete.';return}
$paths=@($targets|ForEach-Object {$_.Path})
$total=[long]($targets|Measure-Object -Property Bytes -Sum).Sum
Write-Host 'Old Hermes and offline Wikipedia setup:'
foreach($target in $targets){Write-Host ('{0,12}  {1}' -f (Format-Size $target.Bytes),$target.Path)}
Write-Host ('{0,12}  total' -f (Format-Size $total))
foreach($item in @(Get-UnknownWikipediaItems)){Write-Warning "Not from this setup, but inside a listed folder and deleted with it: $($item.FullName). Move it first to keep it."}
$skills=@(Get-OtherSkillFolders)
if($skills.Count){
    Write-Host "Skill folders this setup did not install; they are copied to $(Join-Path $env:USERPROFILE 'Documents\Hermes skills backup') first:"
    foreach($folder in $skills){Write-Host "              $($folder.Name)"}
}
Write-Warning 'Deleting is permanent. Hermes chats, Hermes settings and the downloaded models inside these folders are lost and cannot be restored.'
if($InventoryOnly){Write-Host 'Inventory only. Nothing was changed.';return}
Assert-CopyableSkills $skills $targets
if((Read-Host 'Type DELETE HERMES AND WIKIPEDIA to delete everything listed; anything else keeps it') -cne 'DELETE HERMES AND WIKIPEDIA'){
    Write-Host 'Not confirmed. Nothing was deleted; the old Hermes and Wikipedia setup was kept.'
    return
}

Stop-SetupEngine
Assert-StackStopped $paths
# Check again: files may have changed while the question was open.
$targets=@(foreach($path in $paths){if(Test-Path -LiteralPath $path){Get-TargetContent $path}})
$skills=@(Get-OtherSkillFolders)
Assert-CopyableSkills $skills $targets
if($skills.Count){Backup-Skills $skills}
$deleted=@()
foreach($target in $targets){
    try{
        # Deleting a link itself never touches what it points to.
        foreach($link in $target.Links){$link.Delete()}
        Remove-Item -LiteralPath $target.Path -Recurse -Force -ErrorAction Stop
    }catch{
        throw "Deletion stopped at $($target.Path), which may be partly deleted. Already deleted: $($deleted -join '; '). Close programs using it or restart Windows, then rerun. Cause: $($_.Exception.Message)"
    }
    $deleted+=$target.Path
    Write-Host "Deleted: $($target.Path)"
}
Write-Host 'The old Hermes and offline Wikipedia setup was removed.'
