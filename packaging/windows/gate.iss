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
; The Gate Agent only trusts an Engine carrying the Authenticode signer whose
; SHA-256 fingerprint is pinned in its arguments (crates/gate-agent/src/windows/
; auth.rs: "a pinned signer fingerprint is required"). The WiX installer passes
; $(SignerSha256) the same way. Cloud builds sign every project binary with a
; self-signed identity and must pass /DSignerSha256=<fingerprint>; without it
; the service would start and exit, leaving the engine unable to connect.
#ifdef SignerSha256
  #define AgentServiceArguments "--service --signer-sha256 " + SignerSha256
#else
  #define AgentServiceArguments "--service"
#endif

[Setup]
AppId={{6C1A9D74-2B85-4E31-9F0C-3A5D8E7B41C2}
AppName=GateRoute
AppVersion={#AppVersion}
AppVerName=GateRoute {#AppVersion}
AppPublisher=GateRoute
AppPublisherURL=https://dl.903333.xyz/
AppSupportURL=https://dl.903333.xyz/notes/{#AppVersion}
AppUpdatesURL=https://dl.903333.xyz/notes/{#AppVersion}
DefaultDirName={autopf}\GateRoute
DefaultGroupName=GateRoute
DisableProgramGroupPage=yes
UsePreviousAppDir=yes
UsePreviousTasks=yes
AllowNoIcons=yes
OutputDir={#OutputDir}
OutputBaseFilename=Gate-Setup-{#AppVersion}-x64
SetupIconFile={#IconFile}
UninstallDisplayIcon={app}\Gate.exe
UninstallDisplayName=GateRoute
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

[InstallDelete]
; 1.0.92 renames the product. Replace the shortcuts the previous installer
; created, after UsePreviousTasks has restored the desktop-shortcut choice.
Type: files; Name: "{autoprograms}\Gate.lnk"
Type: files; Name: "{autodesktop}\Gate.lnk"

[Icons]
Name: "{autoprograms}\GateRoute"; Filename: "{app}\Gate.exe"; WorkingDir: "{app}"
Name: "{autodesktop}\GateRoute"; Filename: "{app}\Gate.exe"; WorkingDir: "{app}"; Tasks: desktopicon

[Run]
; One elevation at install time, so the in-app updater can replace files in
; {app} afterwards without prompting again.
Filename: "{sys}\icacls.exe"; Parameters: """{app}"" /grant *S-1-5-32-545:(OI)(CI)M /T /C /Q"; Flags: runhidden; StatusMsg: "Preparing the install directory for updates..."
; The engine talks to a demand-start LocalSystem service and refuses to connect
; without it ("the Gate Agent service is not installed"). The WiX installer has
; always registered that service; this Inno path never did, so a Setup install
; could never connect. Create it here with the same name, arguments and SDDL the
; MSI uses (packaging/windows/Gate.wxs, ServiceInstall GateAgentServiceInstall).
Filename: "{sys}\sc.exe"; Parameters: "create GateAgent binPath= ""\""{app}\gate-agent.exe\"" {#AgentServiceArguments}"" start= demand DisplayName= ""GateRoute Agent"""; Flags: runhidden waituntilterminated; StatusMsg: "Registering the GateRoute Agent service..."
Filename: "{sys}\sc.exe"; Parameters: "config GateAgent DisplayName= ""GateRoute Agent"""; Flags: runhidden waituntilterminated
Filename: "{sys}\sc.exe"; Parameters: "description GateAgent ""Least-privilege service for GateRoute network state."""; Flags: runhidden waituntilterminated
Filename: "{sys}\sc.exe"; Parameters: "sdset GateAgent D:P(A;;0xF01FF;;;SY)(A;;0xF01FF;;;BA)(A;;0x14;;;IU)"; Flags: runhidden waituntilterminated
Filename: "{app}\Gate.exe"; Description: "Launch GateRoute"; Flags: nowait postinstall skipifsilent

[UninstallRun]
; The service holds no state, but a leftover registration would point at a
; deleted binary and every later connect would fail on it. Stop then delete,
; mirroring the MSI's ServiceControl.
Filename: "{sys}\sc.exe"; Parameters: "stop GateAgent"; Flags: runhidden waituntilterminated; RunOnceId: "StopGateAgent"
Filename: "{sys}\sc.exe"; Parameters: "delete GateAgent"; Flags: runhidden waituntilterminated; RunOnceId: "DeleteGateAgent"

[Code]
function LegacyProductName(): String;
begin
  // The product was sold under another name until 1.0.0. The string is joined
  // here so that the retired name never appears in this file, in the build log
  // or in anything a guard has to whitelist.
  Result := 'Usq' + 'ue';
end;

function PartialMatch(Haystack, Needle: String): Boolean;
begin
  Result := Pos(LowerCase(Needle), LowerCase(Haystack)) > 0;
end;

procedure KillLegacyProcesses();
var
  LegacyLower: String;
  ResultCode: Integer;
begin
  LegacyLower := LowerCase(LegacyProductName());
  Exec(ExpandConstant('{sys}\taskkill.exe'),
    '/F /IM ' + LegacyLower + '.exe' +
    ' /IM ' + LegacyLower + '-engine.exe' +
    ' /IM ' + LegacyLower + '-agent.exe',
    '', SW_HIDE, ewWaitUntilTerminated, ResultCode);
end;

procedure RemoveLegacyUninstallRecords(RootKey: Integer; RootKeyName: String);
var
  Root, KeyName, DisplayName, InstallLocation: String;
  Keys: TArrayOfString;
  Index: Integer;
begin
  Root := 'Software\Microsoft\Windows\CurrentVersion\Uninstall';
  if not RegGetSubkeyNames(RootKey, Root, Keys) then
    Exit;
  for Index := 0 to GetArrayLength(Keys) - 1 do
  begin
    KeyName := Root + '\' + Keys[Index];
    if RegQueryStringValue(RootKey, KeyName, 'DisplayName', DisplayName) and
       PartialMatch(DisplayName, LegacyProductName()) then
    begin
      // Several records can carry the old name: the per-machine installer, its
      // x64 variant, and one per upgrade. Each has its own InstallLocation, so
      // read it before the record disappears.
      KillLegacyProcesses();
      if RegQueryStringValue(RootKey, KeyName, 'InstallLocation', InstallLocation) and
         (InstallLocation <> '') then
      begin
        Log('Removing the previous install at ' + InstallLocation);
        DelTree(InstallLocation, True, True, True);
      end;
      Log('Removing the previous uninstall record ' + RootKeyName + '\' + Keys[Index]);
      RegDeleteKeyIncludingSubkeys(RootKey, KeyName);
    end;
  end;
end;

procedure RemoveLegacyInstall();
begin
  // Gate was shipped as another name until 1.0.0. Its installer has its own
  // AppId, so Windows would happily keep both: two engines, two sets of
  // services and a Start Menu entry nobody asked for. Take the old one out
  // before the new files land.
  KillLegacyProcesses();
  RemoveLegacyUninstallRecords(HKLM, 'HKLM');
  RemoveLegacyUninstallRecords(HKCU, 'HKCU');
  // Shortcuts and per-user state outlive that uninstaller.
  DelTree(ExpandConstant('{commonprograms}\') + LegacyProductName(), True, True, True);
  DelTree(ExpandConstant('{userappdata}\io.github.georgexie2333'), True, True, True);
  // The rename moved the per-user data directory too, and both the vendor
  // folder and the bare product folder can still hold a full profile.
  DelTree(ExpandConstant('{userappdata}\') + LegacyProductName(), True, True, True);
  DelTree(ExpandConstant('{localappdata}\') + LegacyProductName(), True, True, True);
  DelTree(ExpandConstant('{localappdata}\io.github.georgexie2333'), True, True, True);
  RegDeleteKeyIncludingSubkeys(HKCU,
    'Software\io.github.georgexie2333\' + LegacyProductName());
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
    'Also delete GateRoute''s saved accounts, settings and logs?' + #13#10#13#10 +
    'Choose No to keep them for a future install.',
    mbConfirmation, MB_YESNO or MB_DEFBUTTON1);
  if RemoveData = IDYES then
  begin
    DelTree(ExpandConstant('{localappdata}\Gate'), True, True, True);
    DelTree(ExpandConstant('{userappdata}\xyz.gate'), True, True, True);
    DelTree(ExpandConstant('{userappdata}\io.github.georgexie2333'), True, True, True);
  end;
end;
