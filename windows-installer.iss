; Inno Setup script for the Nudge Windows installer (built by GitHub Actions).
; The Start Menu shortcut carries the app's AppUserModelID, which Windows needs
; to show reminder notifications for an app that isn't from the Store.

#ifndef MyAppVersion
  #define MyAppVersion "1.0.0"
#endif

[Setup]
AppId={{8C5E2B1A-4D7F-4E2B-9A61-3F2C5D7E9B10}
AppName=Nudge
AppVersion={#MyAppVersion}
AppPublisher=Darkness36
DefaultDirName={autopf}\Nudge
DefaultGroupName=Nudge
DisableProgramGroupPage=yes
OutputDir=dist
OutputBaseFilename=Nudge-Setup
Compression=lzma
SolidCompression=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64
ArchitecturesInstallIn64BitMode=x64
UninstallDisplayIcon={app}\Nudge.exe

[Tasks]
Name: "desktopicon"; Description: "Create a desktop shortcut"; Flags: unchecked
Name: "startup"; Description: "Start Nudge when I sign in to Windows"; Flags: unchecked

[Files]
Source: "build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: recursesubdirs ignoreversion

[Icons]
Name: "{group}\Nudge"; Filename: "{app}\Nudge.exe"; AppUserModelID: "Darkness36.Nudge.Tasks"
Name: "{autodesktop}\Nudge"; Filename: "{app}\Nudge.exe"; Tasks: desktopicon; AppUserModelID: "Darkness36.Nudge.Tasks"
Name: "{userstartup}\Nudge"; Filename: "{app}\Nudge.exe"; Tasks: startup; AppUserModelID: "Darkness36.Nudge.Tasks"

[Run]
Filename: "{app}\Nudge.exe"; Description: "Open Nudge"; Flags: nowait postinstall skipifsilent
; In-app updates run the installer silently; reopen Nudge afterwards.
Filename: "{app}\Nudge.exe"; Flags: nowait; Check: WizardSilent
