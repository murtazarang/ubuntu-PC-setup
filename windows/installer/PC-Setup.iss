; PC-3080-Setup.exe, PC-B580-Setup.exe and PC-3060-Setup.exe: each holds only what its PC needs.
; Built by build.ps1, which passes /DHardware=<name> and, for the USB stick, /DIncludeZeusCast.
; tests\test-installer-payload.ps1 reads the [Files] section; keep to its "#if" and "Source" forms.
#if Hardware == "NvidiaSingle"
  #define FileName "PC-3080-Setup"
#elif Hardware == "Intel"
  #define FileName "PC-B580-Setup"
#elif Hardware == "NvidiaDual"
  #define FileName "PC-3060-Setup"
#else
  #error Hardware must be NvidiaSingle, Intel or NvidiaDual.
#endif
#define PowerShell "{sys}\WindowsPowerShell\v1.0\powershell.exe"
; Quotes are doubled here because this is used inside quoted parameters below.
#define StartSetup '-NoProfile -ExecutionPolicy Bypass -File ""{app}\windows\Start-Setup.ps1"" -Hardware ' + Hardware

[Setup]
AppId=PCSetup
AppName=PC Setup
AppVersion=1.5.0
AppPublisher=PC Setup
; Always Program Files: a task with administrator rights runs these scripts, so no one else may change them.
DefaultDirName={autopf}\PC Setup
UsePreviousAppDir=no
DisableDirPage=yes
DisableProgramGroupPage=yes
DisableFinishedPage=yes
PrivilegesRequired=admin
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
CloseApplications=no
; Programs started from here would inherit this protection, and uv then fails with "untrusted
; mount point (os error 448)": https://jrsoftware.org/ishelp/topic_setup_redirectionguard.htm
RedirectionGuard=no
OutputBaseFilename={#FileName}
WizardStyle=modern
SolidCompression=yes

[InstallDelete]
; Leave nothing of an older version behind.
Type: filesandordirs; Name: "{app}\windows"
Type: filesandordirs; Name: "{app}\local_ai"
Type: filesandordirs; Name: "{app}\assets"
Type: filesandordirs; Name: "{app}\docs"

[Files]
; First, because InitializeSetup needs it before anything is installed.
Source: "..\Start-Setup.ps1"; DestDir: "{app}\windows"; Flags: ignoreversion
Source: "..\Setup.ps1"; DestDir: "{app}\windows"; Flags: ignoreversion
Source: "..\Install-Updates.ps1"; DestDir: "{app}\windows"; Flags: ignoreversion
Source: "..\Install-Drivers.ps1"; DestDir: "{app}\windows"; Flags: ignoreversion
Source: "..\Invoke-SilentInstaller.ps1"; DestDir: "{app}\windows"; Flags: ignoreversion
Source: "..\Install-Apps.ps1"; DestDir: "{app}\windows"; Flags: ignoreversion
Source: "..\Configure-Memory.ps1"; DestDir: "{app}\windows"; Flags: ignoreversion
Source: "..\Configure-Desktop.ps1"; DestDir: "{app}\windows"; Flags: ignoreversion
Source: "..\Find-DesktopExecutable.ps1"; DestDir: "{app}\windows"; Flags: ignoreversion
Source: "..\configure_powertoys.py"; DestDir: "{app}\windows"; Flags: ignoreversion
Source: "..\Install-Everything.ps1"; DestDir: "{app}\windows"; Flags: ignoreversion
Source: "..\configure_everything.py"; DestDir: "{app}\windows"; Flags: ignoreversion
Source: "..\Configure-Firefox.ps1"; DestDir: "{app}\windows"; Flags: ignoreversion
Source: "..\apply_firefox_policy.py"; DestDir: "{app}\windows"; Flags: ignoreversion
Source: "..\firefox-policy.py"; DestDir: "{app}\windows"; Flags: ignoreversion
Source: "..\Configure-Chrome.ps1"; DestDir: "{app}\windows"; Flags: ignoreversion
Source: "..\Install-SignalRgbEffects.ps1"; DestDir: "{app}\windows"; Flags: ignoreversion
Source: "..\Set-SignalRgbLayout.ps1"; DestDir: "{app}\windows"; Flags: ignoreversion
Source: "..\signalrgb\layouts.json"; DestDir: "{app}\windows\signalrgb"; Flags: ignoreversion
Source: "..\signalrgb\effects\*.html"; DestDir: "{app}\windows\signalrgb\effects"; Flags: ignoreversion
Source: "..\Install-Examples.ps1"; DestDir: "{app}\windows"; Flags: ignoreversion
Source: "..\..\docs\prompts\*.txt"; DestDir: "{app}\docs\prompts"; Flags: ignoreversion
Source: "..\..\docs\prompts\website\*"; DestDir: "{app}\docs\prompts\website"; Flags: ignoreversion recursesubdirs
Source: "..\Install-UnslothAI.ps1"; DestDir: "{app}\windows"; Flags: ignoreversion
Source: "..\..\local_ai\unsloth_skills.py"; DestDir: "{app}\local_ai"; Flags: ignoreversion
Source: "..\..\local_ai\unsloth_settings.py"; DestDir: "{app}\local_ai"; Flags: ignoreversion
Source: "..\..\local_ai\unsloth_connection.py"; DestDir: "{app}\local_ai"; Flags: ignoreversion
Source: "..\Install-FastQwen.ps1"; DestDir: "{app}\windows"; Flags: ignoreversion
Source: "..\Start-LocalAI.ps1"; DestDir: "{app}\windows"; Flags: ignoreversion
Source: "..\..\local_ai\hermes_config.py"; DestDir: "{app}\local_ai"; Flags: ignoreversion
#if Hardware == "NvidiaSingle"
Source: "..\Install-MiniDisplay.ps1"; DestDir: "{app}\windows"; Flags: ignoreversion
Source: "..\aida64_display\dist\AX206Panel-Setup.exe"; DestDir: "{app}\windows\aida64_display\dist"; Flags: ignoreversion
Source: "..\aida64_display\usb-driver\*"; DestDir: "{app}\windows\aida64_display\usb-driver"; Flags: ignoreversion recursesubdirs
#endif
#if Hardware == "NvidiaDual"
Source: "..\Initialize-DataDrive.ps1"; DestDir: "{app}\windows"; Flags: ignoreversion
#endif
#if Hardware == "Intel"
Source: "..\Install-ZeusCast.ps1"; DestDir: "{app}\windows"; Flags: ignoreversion
#ifdef IncludeZeusCast
Source: "..\..\assets\B580\ZEUS CAST - 3.3.1.4.exe"; DestDir: "{app}\assets\B580"; Flags: ignoreversion nocompression
#endif
#endif

[Icons]
Name: "{autoprograms}\PC Setup"; Filename: "{#PowerShell}"; Parameters: "{#StartSetup}"; WorkingDir: "{app}"

[Run]
; A task of an older version could start something that no longer exists. Setup makes a new one.
Filename: "{sys}\schtasks.exe"; Parameters: "/Delete /TN ""PC Setup"" /F"; Flags: runhidden
Filename: "{#PowerShell}"; Parameters: "{#StartSetup}"; WorkingDir: "{app}"; Flags: nowait

[UninstallRun]
Filename: "{sys}\schtasks.exe"; Parameters: "/Delete /TN ""PC Setup"" /F"; Flags: runhidden; RunOnceId: "DeleteTask"

[UninstallDelete]
; Also removes the caches Python writes next to its files.
Type: filesandordirs; Name: "{app}\windows"
Type: filesandordirs; Name: "{app}\local_ai"
Type: filesandordirs; Name: "{app}\assets"
Type: filesandordirs; Name: "{app}\docs"

[Code]
function InitializeSetup: Boolean;
var
  Code: Integer;
  Script, Answer: String;
  Reason: AnsiString;
begin
  // Right PC, right account, and not already running? Ask before anything is copied.
  ExtractTemporaryFile('Start-Setup.ps1');
  Script := ExpandConstant('{tmp}\Start-Setup.ps1');
  Answer := ExpandConstant('{tmp}\check.txt');
  Result := Exec(ExpandConstant('{#PowerShell}'), '-NoProfile -NonInteractive -ExecutionPolicy Bypass -File "' + Script +
    '" -Hardware {#Hardware} -CheckFile "' + Answer + '"', '', SW_HIDE, ewWaitUntilTerminated, Code) and (Code = 0);
  if Result then Exit;
  if not LoadStringFromFile(Answer, Reason) then
    Reason := 'PC Setup could not check this PC. Restart the PC and double-click the file again.';
  MsgBox(String(Reason), mbError, MB_OK);
end;

// Setup always shows one page, "Ready to Install". There is nothing to choose, so press its
// Install button ($F5 is BM_CLICK).
procedure CurPageChanged(CurPageID: Integer);
begin
  if (CurPageID = wpReady) and not WizardSilent then
    PostMessage(WizardForm.NextButton.Handle, $F5, 0, 0);
end;

function InitializeUninstall: Boolean;
begin
  Result := not CheckForMutexes('Global\PCSetup');
  if not Result then MsgBox('PC Setup is running. Wait until it is finished, then uninstall it.', mbError, MB_OK);
end;
