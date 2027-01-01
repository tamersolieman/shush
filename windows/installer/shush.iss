; Builds Shush-Setup.exe from the published app folder. The app keeps its own file name inside
; the installation, which matters: WinUI looks up its screens by the exe's name, so a renamed
; download ("Shush-Windows (1).exe") crashed on start.
; Use: ISCC.exe /DSource=<publish folder> /DOutput=<folder> /DVersion=<number> shush.iss
[Setup]
SetupIconFile=..\Shush.App\Assets\Shush.ico
AppId={{7C1B6B0E-5E57-4F0B-9F0C-6A2D6E0B4B2A}
AppName=Shush
AppVersion={#Version}
AppPublisher=Tamer Solieman
; Installs for the current user, so Windows asks for no administrator password.
PrivilegesRequired=lowest
DefaultDirName={autopf}\Shush
DisableProgramGroupPage=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir={#Output}
OutputBaseFilename=Shush-Setup
Compression=lzma2
SolidCompression=yes
CloseApplications=yes

[Tasks]
Name: "desktopicon"; Description: "Add a desktop shortcut"

[Files]
Source: "{#Source}\*"; DestDir: "{app}"; Flags: recursesubdirs ignoreversion

[Icons]
Name: "{autoprograms}\Shush"; Filename: "{app}\Shush.App.exe"
Name: "{autodesktop}\Shush"; Filename: "{app}\Shush.App.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\Shush.App.exe"; Description: "Open Shush"; Flags: nowait postinstall skipifsilent

; Shush stays running by the clock, so it is closed before its files are replaced or removed.
[Code]
procedure CloseShush;
var
  Code: Integer;
begin
  Exec(ExpandConstant('{sys}\taskkill.exe'), '/IM Shush.App.exe /F', '', SW_HIDE, ewWaitUntilTerminated, Code);
end;

function PrepareToInstall(var NeedsRestart: Boolean): String;
begin
  CloseShush;
  Result := '';
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
begin
  if CurUninstallStep = usUninstall then CloseShush;
end;
