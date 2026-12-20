; 3vpn Windows installer (Inno Setup 6)
;
; Build (from the project root, after `flutter build windows --release`
; and staging sing-box.exe / app_icon.ico / VC++ DLLs next to 3vpn.exe):
;   iscc /DMyAppVersion=1.0.4 windows\installer\3vpn.iss
; Output: windows\installer\Output\3vpn-Setup.exe
;
; MyAppVersion must be a numeric dotted version (e.g. 1.0.4); it is also
; used for VersionInfoVersion, which does not accept suffixes like -beta.

#ifndef MyAppVersion
  #define MyAppVersion "1.0.4"
#endif

#define MyAppName "3vpn"
#define MyAppPublisher "3vpn"
#define MyAppExeName "3vpn.exe"
#define MyCoreExeName "sing-box.exe"

[Setup]
; Fixed AppId: keep this GUID forever so upgrades replace the previous
; installation instead of installing side by side. Never change it.
AppId={{C9B9B280-77B9-4055-A45B-00C650DC3F23}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppVerName={#MyAppName} {#MyAppVersion}
AppPublisher={#MyAppPublisher}
VersionInfoVersion={#MyAppVersion}.0
VersionInfoProductName={#MyAppName}
VersionInfoCompany={#MyAppPublisher}
DefaultDirName={autopf}\{#MyAppName}
DefaultGroupName={#MyAppName}
DisableProgramGroupPage=yes
PrivilegesRequired=admin
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
OutputDir=Output
OutputBaseFilename=3vpn-Setup
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\app_icon.ico
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
; Ask Windows Restart Manager to close the running app before replacing
; files; the [Code] section below force-kills leftovers as a fallback.
CloseApplications=yes
RestartApplications=no
; NOTE: user data under %AppData%\3vpn (subscriptions, settings) is
; intentionally NOT deleted on uninstall, so reinstalling keeps it.

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "Create a &desktop shortcut"; GroupDescription: "Additional shortcuts:"
Name: "autostart"; Description: "Start 3vpn automatically when I sign in to Windows"; GroupDescription: "Startup:"; Flags: unchecked

[Files]
; Everything from the Flutter release bundle: 3vpn.exe, flutter DLLs,
; data\flutter_assets, plus sing-box.exe, app_icon.ico and the VC++
; runtime DLLs staged next to the exe by CI.
Source: "..\..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; IconFilename: "{app}\app_icon.ico"
Name: "{autodesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; IconFilename: "{app}\app_icon.ico"; Tasks: desktopicon

[Registry]
; Autostart for the current user. This installer runs elevated
; (PrivilegesRequired=admin); HKCU here is the hive of the account that
; approved the UAC prompt, which on a typical home PC is the same user
; who will run the app. If different admin credentials were entered,
; the entry lands in that admin's hive instead -- a known Inno Setup
; limitation; the user can then enable autostart from inside the app.
; uninsdeletevalue removes the entry on uninstall.
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueType: string; ValueName: "{#MyAppName}"; ValueData: """{app}\{#MyAppExeName}"" --minimized"; Flags: uninsdeletevalue; Tasks: autostart

[Run]
; runasoriginaluser: launch as the non-elevated user, not as admin.
Filename: "{app}\{#MyAppExeName}"; Description: "Launch {#MyAppName}"; Flags: nowait postinstall skipifsilent runasoriginaluser

[Code]
// Force-close the app and its core before install/upgrade/uninstall so
// locked files (3vpn.exe, sing-box.exe, DLLs) can be replaced/removed.
// Only these two exact image names are killed. taskkill exits non-zero
// when a process is not running; that is expected and ignored.
procedure KillAppProcesses;
var
  ResultCode: Integer;
begin
  Exec(ExpandConstant('{sys}\taskkill.exe'), '/IM {#MyAppExeName} /F',
    '', SW_HIDE, ewWaitUntilTerminated, ResultCode);
  Exec(ExpandConstant('{sys}\taskkill.exe'), '/IM {#MyCoreExeName} /F',
    '', SW_HIDE, ewWaitUntilTerminated, ResultCode);
  // Give Windows a moment to release file handles.
  Sleep(500);
end;

procedure CurStepChanged(CurStep: TSetupStep);
begin
  if CurStep = ssInstall then
    KillAppProcesses;
end;

function InitializeUninstall(): Boolean;
begin
  KillAppProcesses;
  Result := True;
end;
