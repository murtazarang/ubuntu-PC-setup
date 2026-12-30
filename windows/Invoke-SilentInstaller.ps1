# Run one silent installer and confirm the result with the caller's own installed-app check.
# Start-Process -Wait would also wait for every program the installer starts, so an app that
# opens itself after installation would stop setup. This waits for the installer only.
# RestartNeeded is set to $true when the installer asks for a restart.
function Invoke-SilentInstaller {
    param([string]$Name, [string]$FilePath, [string[]]$ArgumentList, [scriptblock]$Installed, [int[]]$RestartCodes = @(3010), [ref]$RestartNeeded)
    $minutes = 30
    Write-Host "Installing $Name without questions. This can take several minutes."
    $p = Start-Process -FilePath $FilePath -ArgumentList $ArgumentList -PassThru
    # Without an open handle, ExitCode can be empty once the installer has ended.
    $null = $p.Handle
    if (-not $p.WaitForExit($minutes * 60000)) {
        # Ending an installer halfway can damage the installation, so leave it running.
        if (& $Installed) {
            Write-Warning "$Name is installed, but its installer is still running after $minutes minutes. Setup continues."
            return
        }
        throw "The $Name installer did not finish within $minutes minutes and is still running. Finish or close it, then run setup again."
    }
    $code = $p.ExitCode
    if ($code -ne 0 -and $code -notin $RestartCodes) {
        throw "$Name installer failed with exit code $code ($('0x{0:X8}' -f $code))."
    }
    # SignalRGB's installer hands over to a copy without administrator rights and exits
    # at once, so allow up to 10 minutes for the installation to be registered.
    for ($i = 0; $i -lt 120 -and -not (& $Installed); $i++) { Start-Sleep -Seconds 5 }
    if (-not (& $Installed)) { throw "$Name installer finished, but no matching installation is registered. Check the PC before running setup again." }
    if ($code -in $RestartCodes) {
        Write-Host "$Name is installed. The next restart of this PC finishes it."
        if ($RestartNeeded) { $RestartNeeded.Value = $true }
    } else { Write-Host "$Name is installed." }
}
