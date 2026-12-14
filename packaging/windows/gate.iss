; Gate setup. Build groups the portable directory into one installer so a
; Windows user gets a Start Menu entry, an uninstall entry and a directory they
; can pick themselves. The default is C:\Gate rather than a per-user folder:
; the desktop updater replaces the files in place, so the install directory has
; to be writable afterwards, and [Run] below grants that once, at install time,
; instead of asking for elevation on every update.
;
; Build with:
;   ISCC.exe /DAppVersion=1.0.4 /DSourceDir=<Release> /DOutputDir=<dist> ^
;            /DIconFile=<app_icon.ico> packaging/windows/gate.iss

#ifndef AppVersion
  #define AppVersion "0.0.0"
#endif
#ifndef SourceDir
  #define SourceDir "..\..\apps\gate_gui\build\windows\x64\runner\Release"
#endif
#ifndef OutputDir
  #define OutputDir "..\..\dist"
#endif
#ifndef IconFile
  #define IconFile "..\..\apps\gate_gui\windows\runner\resources\app_icon.ico"
#endif

[Setup]
AppId={{6C1A9D74-2B85-4E31-9F0C-3A5D8E7B41C2}
AppName=Gate
AppVersion={#AppVersion}
AppVerName=Gate {#AppVersion}
AppPublisher=Gate
AppPublisherURL=https://dl.903333.xyz/
AppSupportURL=https://dl.903333.xyz/notes/{#AppVersion}
AppUpdatesURL=https://dl.903333.xyz/notes/{#AppVersion}
DefaultDirName={autopf}\Gate
DefaultGroupName=Gate
DisableProgramGroupPage=yes
UsePreviousAppDir=yes
AllowNoIcons=yes
OutputDir={#OutputDir}
OutputBaseFilename=Gate-Setup-{#AppVersion}-x64
SetupIconFile={#IconFile}
UninstallDisplayIcon={app}\Gate.exe
UninstallDisplayName=Gate
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
PrivilegesRequired=admin
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
CloseApplications=yes
RestartApplications=no
MinVersion=10.0

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "Create a desktop shortcut"; GroupDescription: "Shortcuts:"

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\Gate"; Filename: "{app}\Gate.exe"; WorkingDir: "{app}"
Name: "{autodesktop}\Gate"; Filename: "{app}\Gate.exe"; WorkingDir: "{app}"; Tasks: desktopicon

[Run]
; One elevation at install time, so the in-app updater can replace files in
; {app} afterwards without prompting again.
Filename: "{sys}\icacls.exe"; Parameters: """{app}"" /grant *S-1-5-32-545:(OI)(CI)M /T /C /Q"; Flags: runhidden; StatusMsg: "Preparing the install directory for updates..."
Filename: "{app}\Gate.exe"; Description: "Launch Gate"; Flags: nowait postinstall skipifsilent

[Code]
procedure RemoveLegacyInstall();
var
  LegacyLocation: String;
  ResultCode: Integer;
begin
  // Gate was shipped as another name until 1.0.0. Its installer has its own
  // AppId, so Windows would happily keep both: two engines, two sets of
  // services and a Start Menu entry nobody asked for. Take the old one out
  // before the new files land.
  if RegQueryStringValue(HKLM,
       'Software\Microsoft\Windows\CurrentVersion\Uninstall\Usque', // legacy-sweep
       'InstallLocation', LegacyLocation) then
  begin
    Log('Removing the previous install at ' + LegacyLocation);
    Exec(ExpandConstant('{sys}\taskkill.exe'),
      '/F /IM usque.exe /IM usque-engine.exe /IM usque-agent.exe', // legacy-sweep
      '', SW_HIDE, ewWaitUntilTerminated, ResultCode);
    DelTree(LegacyLocation, True, True, True);
    RegDeleteKeyIncludingSubkeys(HKLM,
      'Software\Microsoft\Windows\CurrentVersion\Uninstall\Usque'); // legacy-sweep
  end;
  // Shortcuts and per-user state outlive that uninstaller.
  DelTree(ExpandConstant('{commonprograms}\Usque'), True, True, True); // legacy-sweep
  DelTree(ExpandConstant('{userappdata}\io.github.georgexie2333'), True, True, True);
  RegDeleteKeyIncludingSubkeys(HKCU, 'Software\io.github.georgexie2333\Usque'); // legacy-sweep
end;

procedure CurStepChanged(CurStep: TSetupStep);
begin
  if CurStep = ssInstall then
    RemoveLegacyInstall();
end;

procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
var
  RemoveData: Integer;
begin
  if CurUninstallStep <> usUninstall then
    Exit;
  // Accounts, settings and logs live outside the install directory. A reinstall
  // would adopt them and skip onboarding, so the uninstaller asks first.
  RemoveData := MsgBox(
    'Also delete Gate''s saved accounts, settings and logs?' + #13#10#13#10 +
    'Choose No to keep them for a future install.',
    mbConfirmation, MB_YESNO or MB_DEFBUTTON1);
  if RemoveData = IDYES then
  begin
    DelTree(ExpandConstant('{localappdata}\Gate'), True, True, True);
    DelTree(ExpandConstant('{userappdata}\xyz.gate'), True, True, True);
    DelTree(ExpandConstant('{userappdata}\io.github.georgexie2333'), True, True, True);
  end;
end;
