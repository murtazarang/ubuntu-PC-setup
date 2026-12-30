; AX206Panel-Setup.exe. Built by build.ps1, which passes /DPayload=<folder with AX206Panel.exe>.
[Setup]
AppId=AX206Panel
AppName=AX206 Display Panel
AppVersion=1.0.0
AppPublisher=PC Setup
DefaultDirName={autopf}\AX206Panel
DisableDirPage=yes
DisableProgramGroupPage=yes
PrivilegesRequired=admin
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
CloseApplications=no
OutputBaseFilename=AX206Panel-Setup
UninstallDisplayIcon={app}\bin\AX206Panel.exe
WizardStyle=modern
SolidCompression=yes

[Files]
Source: "{#Payload}\*"; DestDir: "{app}\bin"; Flags: ignoreversion recursesubdirs createallsubdirs
; Your theme and rotation: never replaced by an upgrade, never removed by an uninstall.
Source: "portrait.yaml"; DestDir: "{app}"; Flags: onlyifdoesntexist uninsneveruninstall
Source: "service.json"; DestDir: "{app}"; Flags: onlyifdoesntexist uninsneveruninstall

[UninstallDelete]
Type: filesandordirs; Name: "{app}\logs"

[Code]
const
  Service = 'AX206Panel';

var
  OldCommand: String;   // the service's previous program; empty on a first install
  Pending: Boolean;     // the previous version is set aside and not yet replaced
  Failed: Boolean;

function Sc(Parameters: String): Boolean;
var
  Code: Integer;
begin
  Result := Exec(ExpandConstant('{sys}\sc.exe'), Parameters, '', SW_HIDE, ewWaitUntilTerminated, Code) and (Code = 0);
end;

// State is the number sc.exe prints: 1 stopped, 4 running.
function ServiceIs(State: String): Boolean;
var
  Code: Integer;
begin
  Result := Exec(ExpandConstant('{cmd}'), '/C sc query ' + Service + ' | findstr /C:": ' + State + '  "',
    '', SW_HIDE, ewWaitUntilTerminated, Code) and (Code = 0);
end;

function ProgramRuns: Boolean;
var
  Code: Integer;
begin
  Result := Exec(ExpandConstant('{cmd}'), '/C tasklist /FI "IMAGENAME eq AX206Panel.exe" | findstr /C:"AX206Panel.exe"',
    '', SW_HIDE, ewWaitUntilTerminated, Code) and (Code = 0);
end;

// Windows reports the service as stopped shortly before its program ends and releases its files.
function StopService: Boolean;
var
  Attempt: Integer;
begin
  Sc('stop ' + Service);
  for Attempt := 1 to 40 do begin
    Result := ServiceIs('1') and not ProgramRuns;
    if Result then Exit;
    Sleep(500);
  end;
end;

procedure RestorePrevious;
begin
  Pending := False;
  if OldCommand = '' then begin
    Sc('stop ' + Service);
    Sc('delete ' + Service);
    Exit;
  end;
  StopService;
  if DirExists(ExpandConstant('{app}\bin.old')) then begin
    DelTree(ExpandConstant('{app}\bin'), True, True, True);
    RenameFile(ExpandConstant('{app}\bin.old'), ExpandConstant('{app}\bin'));
  end;
  StringChangeEx(OldCommand, '"', '\"', True);
  Sc('config ' + Service + ' binPath= "' + OldCommand + '"');
  Sc('start ' + Service);
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
begin
  if not RegQueryStringValue(HKLM, 'SYSTEM\CurrentControlSet\Services\' + Service, 'ImagePath', OldCommand) then
    OldCommand := '';
  if (OldCommand <> '') and not StopService then begin
    Result := 'The display program did not stop. Close any AX206Panel window or restart the PC, then run this setup again.';
    Exit;
  end;
  Pending := True;
  DelTree(ExpandConstant('{app}\bin.old'), True, True, True);
  if DirExists(ExpandConstant('{app}\bin')) and not RenameFile(ExpandConstant('{app}\bin'), ExpandConstant('{app}\bin.old')) then
    Result := 'The installed version is in use. Close any AX206Panel window and run this setup again.';
end;

procedure CurStepChanged(CurStep: TSetupStep);
var
  Command, Outcome: String;
  Ready: Boolean;
begin
  if CurStep <> ssPostInstall then Exit;
  Command := ' binPath= "\"' + ExpandConstant('{app}\bin\AX206Panel.exe') + '\"" start= auto DisplayName= "AX206 Display Panel"';
  if OldCommand = '' then
    Ready := Sc('create ' + Service + Command)
  else
    Ready := Sc('config ' + Service + Command);
  Sc('description ' + Service + ' "Shows temperatures and load on the AX206 USB display."');
  Sc('failure ' + Service + ' reset= 86400 actions= restart/5000/restart/15000/restart/60000');
  Sc('failureflag ' + Service + ' 1');
  Ready := Ready and Sc('start ' + Service);
  Sleep(6000);
  if Ready and ServiceIs('4') then begin
    Pending := False;
    DelTree(ExpandConstant('{app}\bin.old'), True, True, True);
    Exit;
  end;
  Failed := True;
  if OldCommand = '' then
    Outcome := 'The display service did not start, so it was removed again.'
  else
    Outcome := 'The display service did not start, so the previous version was put back.';
  RestorePrevious;
  SuppressibleMsgBox(Outcome + ' Details are in ' + ExpandConstant('{app}\logs\service.log'), mbError, MB_OK, IDOK);
end;

function GetCustomSetupExitCode: Integer;
begin
  if Failed then Result := 1 else Result := 0;
end;

// Setup was cancelled or failed while copying files.
procedure DeinitializeSetup;
begin
  if Pending then RestorePrevious;
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
begin
  if CurUninstallStep <> usUninstall then Exit;
  StopService;
  Sc('delete ' + Service);
end;
