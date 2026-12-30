#Requires -Version 7.0
# Runs the real removal script, but only against disposable folders. Never touches user data.
$ErrorActionPreference='Stop'
$target=Join-Path (Split-Path $PSScriptRoot -Parent) 'Remove-HermesStack.ps1'
$phrase='DELETE HERMES AND WIKIPEDIA'
$archive='wikipedia_en_all_nopic_2026-06.zim'
$temp=Join-Path ([IO.Path]::GetTempPath()) ('remove-hermes-test-'+[guid]::NewGuid())
New-Item -ItemType Directory -Path $temp|Out-Null
# Expand a short 8.3 TEMP path so that printed paths can be compared.
$temp=[IO.Path]::GetFullPath($temp)
$old=@{};foreach($key in @('LOCALAPPDATA','USERPROFILE')){$old[$key]=[Environment]::GetEnvironmentVariable($key)}
$global:RemoveHermesFixture=@{Answer='';Prompts=0;Processes=@();EngineCalls=@();EngineExit=0;Desktop='';Shell=(New-Object -ComObject WScript.Shell)}
function global:Read-Host {param($Prompt) $global:RemoveHermesFixture.Prompts++;return $global:RemoveHermesFixture.Answer}
function global:Start-Sleep {param($Seconds)}
function global:Get-CimInstance {param($ClassName,$ErrorAction) return $global:RemoveHermesFixture.Processes}
function global:Get-Command {param($Name,$CommandType,$ErrorAction) if($Name -eq 'uv.exe'){return [pscustomobject]@{Source='Invoke-RemoveHermesFixtureUv'}};throw "Unexpected tool: $Name"}
function global:Invoke-RemoveHermesFixtureUv {
    $global:RemoveHermesFixture.EngineCalls+=($args -join ' ')
    $global:RemoveHermesFixture.Processes=@($global:RemoveHermesFixture.Processes|Where-Object {$_.Name -ne 'llama-server.exe'})
    $global:LASTEXITCODE=$global:RemoveHermesFixture.EngineExit
}
# Real .lnk files, but in the fixture desktop instead of the user's desktop.
function global:New-Object {
    param([string]$ComObject)
    if($ComObject -ne 'WScript.Shell'){throw "Unexpected object: $ComObject"}
    $shell=[pscustomobject]@{SpecialFolders=@{Desktop=$global:RemoveHermesFixture.Desktop}}
    $shell|Add-Member -MemberType ScriptMethod -Name CreateShortcut -Value {param($Path) return $global:RemoveHermesFixture.Shell.CreateShortcut($Path)}
    return $shell
}
function Assert-That($Condition,[string]$Message){if(-not $Condition){throw "Assertion failed: $Message"}}
function Add-File([string]$Path,[string]$Text='fixture'){
    New-Item -ItemType Directory -Force -Path (Split-Path $Path -Parent)|Out-Null
    Set-Content -LiteralPath $Path -Value $Text
}
function Add-Shortcut([string]$Path,[string]$Description){
    $link=$global:RemoveHermesFixture.Shell.CreateShortcut($Path)
    $link.TargetPath=Join-Path $env:SystemRoot 'System32\cmd.exe'
    $link.Description=$Description
    $link.Save()
}
function New-Fixture([string]$Name){
    $base=Join-Path $temp $Name
    $f=@{Base=$base;Local=(Join-Path $base 'local');User=(Join-Path $base 'user');Desktop=(Join-Path $base 'desktop');Custom=(Join-Path $base 'my archives');Outside=(Join-Path $base 'outside')}
    $f.Stack=Join-Path $f.Local 'PCSetup\local-ai'
    $f.Wikipedia=Join-Path $f.Local 'OpenZIM'
    $f.Backup=Join-Path $f.User 'Documents\Hermes skills backup'
    foreach($path in @($f.Local,$f.User,$f.Desktop)){New-Item -ItemType Directory -Path $path|Out-Null}
    $env:LOCALAPPDATA=$f.Local;$env:USERPROFILE=$f.User
    Add-File (Join-Path $f.Stack 'desktop.json') '{"profile":"NvidiaSingle"}'
    Add-File (Join-Path $f.Stack 'scripts\local_setup.py')
    Add-File (Join-Path $f.Stack 'engine\process.json') '{}'
    Add-File (Join-Path $f.Stack 'models\model.gguf')
    $hermes=Join-Path $f.Stack 'hermes-home'
    Add-File (Join-Path $hermes 'state.db') 'chats'
    Add-File (Join-Path $hermes 'pc-setup-skills.json') '[{"destination":"science--1"},{"destination":"offline-wikipedia"}]'
    foreach($skill in @('science--1','offline-wikipedia','my-skill')){Add-File (Join-Path $hermes "skills\$skill\SKILL.md") $skill}
    Add-File (Join-Path $hermes 'skills\my-skill\references\notes.md') 'my own notes'
    # Git objects are read-only, and package folders link to each other.
    $object=Join-Path $hermes 'hermes-agent\.git\objects\object';Add-File $object
    (Get-Item -LiteralPath $object).IsReadOnly=$true
    Add-File (Join-Path $hermes 'hermes-agent\packages\shared\index.js')
    New-Item -ItemType Directory -Path (Join-Path $hermes 'hermes-agent\node_modules')|Out-Null
    New-Item -ItemType Junction -Path (Join-Path $hermes 'hermes-agent\node_modules\shared') -Target (Join-Path $hermes 'hermes-agent\packages\shared')|Out-Null
    Add-File (Join-Path $f.Wikipedia 'bin\openzim-mcp.exe')
    Add-File (Join-Path $f.Wikipedia 'tools\openzim-mcp\pyvenv.cfg')
    Add-File (Join-Path $f.Wikipedia 'archives\extra.zim')
    Add-File (Join-Path $f.Wikipedia 'reference.json') (@{archive_directory=$f.Custom;archive=(Join-Path $f.Custom $archive)}|ConvertTo-Json)
    foreach($file in @($archive,"$archive.part","$archive.sha256","$archive.sha256.download",'other.zim','notes.txt')){Add-File (Join-Path $f.Custom $file)}
    Add-File (Join-Path $f.Outside 'keep.txt') 'keep'
    Add-File (Join-Path $f.User '.hermes\config.yaml') 'unmanaged'
    Add-File (Join-Path $f.Local 'PCSetup\unsloth\skills.json')
    Add-Shortcut (Join-Path $f.Desktop 'Start Local AI.lnk') 'Ubuntu PC Setup Hermes local AI shortcut'
    Add-Shortcut (Join-Path $f.Desktop 'Stop Local AI.lnk') 'My own shortcut'
    $global:RemoveHermesFixture.Desktop=$f.Desktop
    $global:RemoveHermesFixture.Answer=$phrase
    $global:RemoveHermesFixture.Prompts=0
    $global:RemoveHermesFixture.EngineCalls=@()
    $global:RemoveHermesFixture.EngineExit=0
    $global:RemoveHermesFixture.Processes=@([pscustomobject]@{Name='llama-server.exe';ProcessId=11;ExecutablePath=(Join-Path $f.Stack 'engine\llama-server.exe');CommandLine=$null},[pscustomobject]@{Name='notepad.exe';ProcessId=12;ExecutablePath='C:\Windows\notepad.exe';CommandLine='notepad.exe'})
    return $f
}
function Get-Snapshot($Fixture){return (@(Get-ChildItem -LiteralPath $Fixture.Base -Recurse -Force|ForEach-Object {$_.FullName}|Sort-Object) -join "`n")}
function Invoke-Removal([switch]$InventoryOnly){return (& $target -InventoryOnly:$InventoryOnly *>&1|Out-String -Width 1000)}
function Assert-Refused($Fixture,[string]$Message,[string]$Case){
    $before=Get-Snapshot $Fixture
    $failure=$null
    try{Invoke-Removal|Out-Null}catch{$failure=$_.Exception.Message}
    Assert-That ($failure -like "*$Message*") "$Case must be refused, got: $failure"
    Assert-That ((Get-Snapshot $Fixture) -ceq $before) "$Case must delete nothing"
}
try{
    # Listing and declining
    $f=New-Fixture 'decline';$before=Get-Snapshot $f
    $output=Invoke-Removal -InventoryOnly
    foreach($expected in @($f.Stack,$f.Wikipedia,(Join-Path $f.Custom $archive),(Join-Path $f.Desktop 'Start Local AI.lnk'),'my-skill','extra.zim','total')){
        Assert-That ($output.Contains($expected)) "Inventory must name $expected"
    }
    foreach($unexpected in @('other.zim','notes.txt','science--1')){Assert-That (-not $output.Contains($unexpected)) "Inventory must not name $unexpected"}
    Assert-That ($global:RemoveHermesFixture.Prompts -eq 0) 'Inventory must not ask for confirmation'
    foreach($answer in @('','yes',$phrase.ToLowerInvariant(),"$phrase ")){
        $global:RemoveHermesFixture.Answer=$answer
        $output=Invoke-Removal
        Assert-That ($output.Contains('Nothing was deleted')) 'Declining must be reported'
    }
    Assert-That ((Get-Snapshot $f) -ceq $before) 'Inventory and wrong confirmations must delete nothing'
    Assert-That (-not $global:RemoveHermesFixture.EngineCalls.Count) 'Declining must not stop the engine'

    # Running programs
    $f=New-Fixture 'running'
    $global:RemoveHermesFixture.Processes+=[pscustomobject]@{Name='python.exe';ProcessId=13;ExecutablePath='C:\Python\python.exe';CommandLine='python "'+(Join-Path $f.Wikipedia 'tools\openzim-mcp\run.py')+'"'}
    Assert-Refused $f 'python.exe (PID 13)' 'A running program of the old setup'
    $f=New-Fixture 'engine-fails';$global:RemoveHermesFixture.EngineExit=1
    Assert-Refused $f 'could not be stopped' 'An engine that does not stop'

    # Links that leave the old setup, and a linked parent folder
    $f=New-Fixture 'escape'
    $link=Join-Path $f.Stack 'hermes-home\escape'
    New-Item -ItemType Junction -Path $link -Target $f.Outside|Out-Null
    try{Assert-Refused $f 'leaves the old setup' 'An escaping link'}finally{[IO.Directory]::Delete($link)}
    Assert-That ($global:RemoveHermesFixture.Prompts -eq 0) 'An escaping link must be refused before the confirmation'
    $f=New-Fixture 'linked-parent'
    $moved=Join-Path $f.Base 'moved'
    Move-Item -LiteralPath $f.Wikipedia -Destination $moved
    New-Item -ItemType Junction -Path $f.Wikipedia -Target $moved|Out-Null
    try{Assert-Refused $f 'Refusing linked path' 'A linked target'}finally{[IO.Directory]::Delete($f.Wikipedia)}

    # Confirmed removal
    $f=New-Fixture 'confirmed'
    Add-File (Join-Path $f.Backup 'my-skill\SKILL.md') 'earlier backup'
    $output=Invoke-Removal
    Assert-That ($global:RemoveHermesFixture.EngineCalls.Count -eq 1 -and $global:RemoveHermesFixture.EngineCalls[0].Contains((Join-Path $f.Stack 'scripts\local_setup.py')+' stop') -and $global:RemoveHermesFixture.EngineCalls[0].Contains('--profile NvidiaSingle')) 'The installed setup must stop its engine'
    foreach($path in @($f.Stack,$f.Wikipedia,(Join-Path $f.Desktop 'Start Local AI.lnk'))+@('','.part','.sha256','.sha256.download'|ForEach-Object {Join-Path $f.Custom ($archive+$_)})){
        Assert-That (-not(Test-Path -LiteralPath $path)) "Must be deleted: $path"
    }
    foreach($path in @((Join-Path $f.Custom 'other.zim'),(Join-Path $f.Custom 'notes.txt'),(Join-Path $f.Outside 'keep.txt'),(Join-Path $f.User '.hermes\config.yaml'),(Join-Path $f.Local 'PCSetup\unsloth\skills.json'),(Join-Path $f.Desktop 'Stop Local AI.lnk'))){
        Assert-That (Test-Path -LiteralPath $path) "Must survive: $path"
    }
    Assert-That ((Get-Content -LiteralPath (Join-Path $f.Backup 'my-skill\SKILL.md') -Raw).Trim() -ceq 'earlier backup') 'An earlier backup must not be overwritten'
    Assert-That ((Get-Content -LiteralPath (Join-Path $f.Backup 'my-skill (2)\references\notes.md') -Raw).Trim() -ceq 'my own notes') 'A user-made skill must be backed up completely'
    Assert-That (@(Get-ChildItem -LiteralPath $f.Backup).Count -eq 2) 'Skills installed by the setup must not be backed up'
    $global:RemoveHermesFixture.Prompts=0
    $output=Invoke-Removal
    Assert-That ($output.Contains('Nothing to delete') -and $global:RemoveHermesFixture.Prompts -eq 0) 'A second run must find nothing'

    # A damaged record never leads outside the default folders
    $number=0
    foreach($text in @('{broken','','[]','{}','{"archive_directory":"..\\my archives"}','{"archive_directory":["C:\\"]}','{"archive_directory":null}')){
        $number++
        $f=New-Fixture "malformed-$number"
        Set-Content -LiteralPath (Join-Path $f.Wikipedia 'reference.json') -Value $text
        $before=@(Get-ChildItem -LiteralPath $f.Custom).Count
        $output=Invoke-Removal
        Assert-That ($output.Contains('Could not read the Wikipedia folder')) "Damaged record $number must be reported"
        Assert-That (@(Get-ChildItem -LiteralPath $f.Custom).Count -eq $before) "Damaged record $number must not delete outside files"
        Assert-That (-not(Test-Path -LiteralPath $f.Wikipedia) -and -not(Test-Path -LiteralPath $f.Stack)) "Damaged record $number must still remove the default folders"
    }
    $global:LASTEXITCODE=0
    Write-Host 'Hermes and Wikipedia removal fixtures passed: listing, confirmation, exact scope, links, running programs, skill backup and damaged records.'
}finally{
    foreach($name in @('Read-Host','Start-Sleep','Get-CimInstance','Get-Command','Invoke-RemoveHermesFixtureUv','New-Object')){Remove-Item ('Function:\'+$name) -ErrorAction SilentlyContinue}
    Remove-Variable RemoveHermesFixture -Scope Global -ErrorAction SilentlyContinue
    foreach($key in $old.Keys){[Environment]::SetEnvironmentVariable($key,$old[$key],'Process')}
    Remove-Item -LiteralPath $temp -Recurse -Force -ErrorAction SilentlyContinue
}
