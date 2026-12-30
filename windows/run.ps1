# One command for all three PCs: downloads this PC's setup file from the latest release and starts it.
# Runs in Windows PowerShell and PowerShell 7. Start-Setup.ps1 has the same Get-SetupHardware.
& {
    $ErrorActionPreference = 'Stop'
    # The progress bar of Windows PowerShell makes a large download many times slower.
    $ProgressPreference = 'SilentlyContinue'
    function Get-SetupHardware([string[]]$DeviceIds) {
        $ids = @($DeviceIds | Sort-Object -Unique)
        $arcB580 = @($ids -like 'PCI\VEN_8086&DEV_E20B&*').Count
        $rtx3080 = @($ids -like 'PCI\VEN_10DE&DEV_2206&*').Count
        $rtx3060 = @($ids -like 'PCI\VEN_10DE&DEV_2504&*').Count
        switch ("$rtx3080/$arcB580/$rtx3060") {
            '1/0/0' { return 'NvidiaSingle' }
            '0/1/0' { return 'Intel' }
            '0/0/2' { return 'NvidiaDual' }
        }
    }
    $hardware = Get-SetupHardware @(Get-CimInstance -ClassName Win32_VideoController | ForEach-Object { $_.PNPDeviceID })
    if (-not $hardware) { throw 'This setup is made for three specific PCs, and this is not one of them. Nothing was changed.' }
    $name = @{ NvidiaSingle = 'PC-3080-Setup.exe'; Intel = 'PC-B580-Setup.exe'; NvidiaDual = 'PC-3060-Setup.exe' }[$hardware]
    $file = Join-Path $env:TEMP $name
    Write-Host "Downloading $name ..."
    Invoke-WebRequest -UseBasicParsing -Uri "https://github.com/murtazarang/ubuntu-PC-setup/releases/latest/download/$name" -OutFile $file
    Write-Host 'Choose Yes when Windows asks for permission.'
    Start-Process -FilePath $file
}
