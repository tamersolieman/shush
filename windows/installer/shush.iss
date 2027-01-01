; Builds Shush-Setup.exe from the published app folder. The app keeps its own file name inside
; the installation, which matters: WinUI looks up its screens by the exe's name, so a renamed
; download ("Shush-Windows (1).exe") crashed on start.
; Use: ISCC.exe /DSource=<publish folder> /DOutput=<folder> shush.iss
[Setup]
SetupIconFile=..\Shush.App\Assets\Shush.ico
AppId={{7C1B6B0E-5E57-4F0B-9F0C-6A2D6E0B4B2A}
AppName=Shush
AppVersion=0.1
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
