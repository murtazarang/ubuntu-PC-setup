# Executes the real orchestration block with inert helper files and real Python fixtures.
$ErrorActionPreference='Stop'
$text=Get-Content -LiteralPath (Join-Path $PSScriptRoot 'Migrate-ExistingAI.ps1') -Raw
$start=$text.IndexOf('# BEGIN migration stages');$end=$text.IndexOf('# END migration stages')
if($start -lt 0 -or $end -le $start){throw 'Migration stage markers missing'}
$block=$text.Substring($start,$end-$start)
foreach($forbidden in @('Setup.ps1','Install-Apps.ps1','Configure-Firefox.ps1','Install-Drivers.ps1','Configure-Desktop.ps1')){
    if($block.Contains($forbidden)){throw "Unrelated stage in AI migration: $forbidden"}
}
$temp=Join-Path ([IO.Path]::GetTempPath()) ('ai-migration-flow-'+[guid]::NewGuid())
New-Item -ItemType Directory -Path $temp|Out-Null
$old=@{};foreach($key in @('TEST_AI_ROOT','TEST_AI_LOG','TEST_FAIL_INSTALL','TEST_FAIL_LEGACY','TEST_DECLINE_REMOVAL','TEST_LEGACY_ROOT','LOCALAPPDATA')){$old[$key]=[Environment]::GetEnvironmentVariable($key,'Process')}
try {
    $root=Join-Path $temp 'root';$env:TEST_AI_ROOT=$root
    $env:LOCALAPPDATA=$temp
    New-Item -ItemType Directory -Path (Join-Path $temp 'Colibri-PC-Setup')|Out-Null
    Set-Content (Join-Path $temp 'Colibri-PC-Setup\settings.json') '{"models":"C:\\fixture-models"}'
    Copy-Item (Join-Path $PSScriptRoot 'Assert-MigrationPaths.ps1') $temp
    Copy-Item (Join-Path $PSScriptRoot 'Assert-NoCorpus.ps1') $temp
    Copy-Item (Join-Path $PSScriptRoot 'openwebui_desktop.py') $temp
    & python -m venv (Join-Path $root 'venv')
    if($LASTEXITCODE -ne 0){throw 'Fixture Python creation failed'}
    $oldLauncher="import os,sys; open(os.environ['TEST_AI_LOG'],'a').write(sys.argv[1]+'\n')"
    $newLauncher=Get-Content (Join-Path $temp 'openwebui_desktop.py') -Raw
    Set-Content (Join-Path $temp 'Install-UnslothAI.ps1') 'param([string]$Hardware,[switch]$SkipModel);if($Hardware -ne "NvidiaSingle"){throw "Lost installation arguments"};$stage=if($SkipModel){"install-app"}else{"install-model"};Add-Content $env:TEST_AI_LOG $stage;if($env:TEST_FAIL_INSTALL -eq $stage){throw "Installer failed fixture"}'
    Set-Content (Join-Path $temp 'Remove-HermesStack.ps1') 'Add-Content $env:TEST_AI_LOG remove-hermes;if($env:TEST_DECLINE_REMOVAL -ne "1"){Remove-Item (Join-Path $env:LOCALAPPDATA "OpenZIM") -Recurse -Force}'
    Set-Content (Join-Path $temp 'Retire-LegacyText.ps1') 'param([string]$Root);if($Root -ne $env:TEST_AI_ROOT){throw "Wrong old root"};Add-Content $env:TEST_AI_LOG retire'
    Set-Content (Join-Path $temp 'Remove-LegacyAI.ps1') 'param([switch]$Apply,[switch]$RequireRemoval,[switch]$SkipOmpConfig); if($MyInvocation.InvocationName -eq "."){function Assert-LegacyCorpusAbsent($Candidates) {& (Join-Path $PSScriptRoot "Assert-NoCorpus.ps1") -CandidatePaths @($Candidates|ForEach-Object {$_.Path})}; function Get-LegacyCandidates {if($env:TEST_LEGACY_ROOT){return [pscustomobject]@{Path=$env:TEST_LEGACY_ROOT}};return @()};return}; if(-not($Apply -and $RequireRemoval -and $SkipOmpConfig)){throw "Missing migration guards"}; Add-Content $env:TEST_AI_LOG legacy; if($env:TEST_FAIL_LEGACY -eq "1"){throw "Declined fixture"}'
    Set-Content (Join-Path $temp 'Remove-VerifiedOMP.ps1') 'param([switch]$CleanupAuthorizedThisRun,[switch]$InventoryOnly);if(-not $CleanupAuthorizedThisRun){throw "Missing authorization gate"};if($InventoryOnly){Add-Content $env:TEST_AI_LOG omp-inventory}else{Add-Content $env:TEST_AI_LOG omp}'
    Set-Content (Join-Path $temp 'Remove-OMPBinary.ps1') '# inert fixture'
    Set-Content (Join-Path $temp 'Remove-OldSkillCollections.ps1') 'param([switch]$CleanupAuthorizedThisRun,[string[]]$ProtectedPaths,[switch]$InventoryOnly);if(-not $CleanupAuthorizedThisRun){throw "Missing gate"};if($InventoryOnly){Add-Content $env:TEST_AI_LOG old-inventory}else{Add-Content $env:TEST_AI_LOG old-skills}'
    $driver=Join-Path $temp 'driver.ps1'
    Set-Content $driver ('$ErrorActionPreference="Stop";$root=$env:TEST_AI_ROOT;$Hardware="NvidiaSingle"'+[Environment]::NewLine+$block)
    foreach($case in @('app-fails','model-fails','legacy-declines','removal-declines','success','linked-weights','unregistered-zim','unregistered-part')){
        $env:TEST_AI_LOG=Join-Path $temp ($case+'.log')
        # A correct protection preflight can reject the run before any stage emits an event.
        [IO.File]::WriteAllText($env:TEST_AI_LOG,'')
        $env:TEST_LEGACY_ROOT=''
        New-Item -ItemType Directory -Path (Join-Path $temp 'OpenZIM') -Force|Out-Null
        Set-Content (Join-Path $root 'openwebui_desktop.py') $oldLauncher
        Set-Content (Join-Path $root 'desktop.json') '{"text_model":"C:\\fixture-models\\text","image_model":"C:\\fixture-models\\image","webui_command":["C:\\fixture\\open-webui.exe","serve"],"mcpo_command":["C:\\fixture\\mcpo.exe"],"webui_environment":{"WEBUI_AUTH":"true"}}'
        if($case -eq 'linked-weights'){
            $env:TEST_LEGACY_ROOT='C:\fixture-legacy'
            $activeModel=Join-Path $root 'custom-model'
            New-Item -ItemType Directory -Path $activeModel -Force|Out-Null
            @{format='colibri-gguf-v1';gguf='C:\fixture-legacy\weights\model.gguf'}|ConvertTo-Json|Set-Content (Join-Path $activeModel 'gguf.json')
            @{text_model=$activeModel;image_model='C:\fixture-models\image'}|ConvertTo-Json|Set-Content (Join-Path $root 'desktop.json')
        }

        if($case -in @('unregistered-zim','unregistered-part')){
            $env:TEST_LEGACY_ROOT=Join-Path $temp $case
            $nested=Join-Path $env:TEST_LEGACY_ROOT 'nested';New-Item -ItemType Directory $nested -Force|Out-Null
            $name=if($case -eq 'unregistered-zim'){'WIKIPEDIA.ZIM'}else{'wikipedia.ZIM.PART'}
            Set-Content (Join-Path $nested $name) 'preserve even without manifest'
        }

        $env:TEST_FAIL_INSTALL=if($case -eq 'app-fails'){'install-app'}elseif($case -eq 'model-fails'){'install-model'}else{'0'}
        $env:TEST_FAIL_LEGACY=if($case -eq 'legacy-declines'){'1'}else{'0'}
        $env:TEST_DECLINE_REMOVAL=if($case -eq 'removal-declines'){'1'}else{'0'}
        $previousErrorAction=$ErrorActionPreference
        try {
            # PS5.1 surfaces redirected native stderr as ErrorRecords; expected child failures must reach explicit exit assertions.
            $ErrorActionPreference='Continue'
            '' | & (Get-Process -Id $PID).Path -NoProfile -ExecutionPolicy Bypass -File $driver 2>$null
            $code=$LASTEXITCODE
        } finally {$ErrorActionPreference=$previousErrorAction}
        $events=@(Get-Content $env:TEST_AI_LOG)
        if('text' -in $events -or 'image' -in $events){throw 'Migration must not start or switch a model'}
        $launcherText=Get-Content (Join-Path $root 'openwebui_desktop.py') -Raw
        $webui=Get-Content (Join-Path $root 'desktop.json') -Raw|ConvertFrom-Json
        $hasBridge=$webui.PSObject.Properties.Name -contains 'mcpo_command'
        if($case -in @('success','model-fails')){
            if($launcherText.Trim() -cne $newLauncher.Trim() -or $hasBridge){throw "$case must update Open WebUI after Wikipedia was removed"}
            if($webui.image_model -cne 'C:\fixture-models\image' -or (@($webui.webui_command) -join '|') -cne 'C:\fixture\open-webui.exe|serve' -or $webui.webui_environment.WEBUI_AUTH -cne 'true'){throw 'Other Open WebUI settings must be kept'}
            if(Test-Path (Join-Path $root 'desktop.json.new')){throw 'Temporary Open WebUI settings were left behind'}
        }elseif($launcherText.Trim() -cne $oldLauncher -or ($case -ne 'linked-weights' -and -not $hasBridge)){throw "$case must leave Open WebUI unchanged"}
        if($case -in @('success','removal-declines','app-fails','model-fails')){
            $expected=@('old-inventory','omp-inventory','legacy','old-skills','omp','install-app')
            if($case -ne 'app-fails'){$expected+=@('remove-hermes','install-model')}
            if($case -in @('success','removal-declines')){$expected+='retire'}
            if(($events -join ',') -cne ($expected -join ',')){throw "$case ran the wrong stages: $($events -join ',')"}
            if($case -in @('success','removal-declines') -and $code -ne 0){throw "$case must finish the migration"}
            if($case -in @('app-fails','model-fails') -and $code -eq 0){throw 'Replacement install failure was falsely reported as complete'}
        }else{
            if($code -eq 0 -or 'omp' -in $events -or 'old-skills' -in $events -or 'install-app' -in $events -or 'remove-hermes' -in $events){throw "$case must block later cleanup and installation"}
            if($case -in @('linked-weights','unregistered-zim','unregistered-part') -and 'legacy' -in $events){throw 'Active linked weights must block ALL deletion'}
        }
    }
    & (Join-Path $PSScriptRoot 'Assert-MigrationPaths.ps1') -CandidatePaths @('C:\legacy') -ProtectedPaths @('C:\wiki')
    $blocked=$false
    try {& (Join-Path $PSScriptRoot 'Assert-MigrationPaths.ps1') -CandidatePaths @('C:\legacy') -ProtectedPaths @('C:\legacy\wiki.zim')}catch{$blocked=$true}
    if(-not $blocked){throw 'Active corpus overlap was not blocked'}
    Write-Host 'AI-only migration stages passed: stage order, legacy and Hermes decline, failed installs, Open WebUI update and no unrelated stage.'
}finally{
    foreach($key in $old.Keys){[Environment]::SetEnvironmentVariable($key,$old[$key],'Process')}
    Remove-Item $temp -Recurse -Force -ErrorAction SilentlyContinue
}
