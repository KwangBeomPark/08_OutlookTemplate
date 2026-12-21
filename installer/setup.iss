; Script for Outlook Template (App08)
; Per-user installer. UserSetting is never removed on uninstall.

#ifndef MyAppVersion
#define MyAppVersion "1.6.5"
#endif

#ifndef MyAppExeSource
#define MyAppExeSource "..\release\App08_OutlookTemplate_v" + MyAppVersion + ".exe"
#endif

#define MyAppName "Outlook Template"
#define MyAppPublisher "KwangBeomPark"
#define MyAppURL "https://github.com/KwangBeomPark/08_OutlookTemplate"
#define MyAppExeName "OutlookTemplate.exe"

[Setup]
AppId={{20A6D8AC-9FED-4282-9292-31F27A293EAE}
AppName={#MyAppName}
AppVersion={#MyAppVersion}
AppPublisher={#MyAppPublisher}
AppPublisherURL={#MyAppURL}
AppSupportURL={#MyAppURL}
AppUpdatesURL={#MyAppURL}
DefaultDirName={localappdata}\Programs\OutlookTemplate
DefaultGroupName=Outlook Template
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
OutputDir=..\build\installer
OutputBaseFilename=App08_OutlookTemplate-Setup_v{#MyAppVersion}
SetupIconFile=..\assets\OutlookTemplate.ico
UninstallDisplayIcon={app}\{#MyAppExeName}
Compression=lzma2/ultra64
SolidCompression=yes
#ifdef SignRelease
SignedUninstaller=yes
SignTool=ReleaseSign
SignedUninstallerDir={#MySignedUninstallerDir}
#endif
WizardStyle=modern
CloseApplications=yes
CloseApplicationsFilter=OutlookTemplate.exe
RestartApplications=no
UsePreviousAppDir=yes
VersionInfoVersion={#MyAppVersion}
VersionInfoProductVersion={#MyAppVersion}

; The setup language is chosen in the first dialog (it starts on the Windows display language).
; On a FIRST install it also becomes the app's display language - see WriteFirstRunLanguage.
; English is listed FIRST: when the Windows language is none of the three (German, French...),
; Inno preselects the first entry - and on a first install that choice becomes the app language.
[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"
Name: "korean"; MessagesFile: "compiler:Languages\Korean.isl"
Name: "polish"; MessagesFile: "compiler:Languages\Polish.isl"

[CustomMessages]
korean.StartupGroup=시작 옵션:
english.StartupGroup=Startup:
polish.StartupGroup=Uruchamianie:
korean.StartupTask=Windows 시작 시 자동 실행 (처음 설치할 때만 - 이후에는 트레이 메뉴에서 바꿉니다)
english.StartupTask=Run at Windows startup (first install only - later, change it from the tray menu)
polish.StartupTask=Uruchamiaj przy starcie systemu Windows (tylko przy pierwszej instalacji - później zmienisz to w menu w zasobniku)
korean.StillInUse=Outlook Template 이 아직 실행 중이거나 바꿀 수 없습니다. Outlook Template 을 닫고 다시 시도하세요. UserSetting 의 사용자 자료는 그대로 있습니다.
english.StillInUse=Outlook Template is still in use or cannot be replaced. Close Outlook Template and retry. Your user data in UserSetting has been preserved.
polish.StillInUse=Outlook Template nadal działa lub nie można go zastąpić. Zamknij Outlook Template i spróbuj ponownie. Twoje dane w folderze UserSetting zostały zachowane.

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked
; startupicon only decides a FIRST install. On an upgrade the app's own tray toggle
; owns the startup shortcut, so the existing state is kept (see WantStartupShortcut).
Name: "startupicon"; Description: "{cm:StartupTask}"; GroupDescription: "{cm:StartupGroup}"

[Files]
; Main application executable
Source: "{#MyAppExeSource}"; DestDir: "{app}"; DestName: "{#MyAppExeName}"; Flags: ignoreversion; BeforeInstall: EnsureUpgradeReady
; First-run seed: one example menu in the language picked in the installer. An existing data folder is kept.
Source: "..\templates\default_data\*"; DestDir: "{app}\data"; Languages: english; Flags: onlyifdoesntexist
Source: "..\templates\default_data_ko\*"; DestDir: "{app}\data"; Languages: korean; Flags: onlyifdoesntexist
Source: "..\templates\default_data_pl\*"; DestDir: "{app}\data"; Languages: polish; Flags: onlyifdoesntexist
; Assets
Source: "..\assets\*"; DestDir: "{app}\assets"; Flags: ignoreversion recursesubdirs createallsubdirs

[Dirs]
; UserSetting directory preservation (never deleted on uninstall or upgrade)
Name: "{app}\UserSetting"; Flags: uninsneveruninstall

[InstallDelete]
; Clean up legacy shortcuts from older portable runs before installing new shortcuts
Type: files; Name: "{userstartup}\Outlook Template.lnk"
Type: files; Name: "{userstartup}\OutlookTemplate.lnk"
Type: files; Name: "{userstartup}\App08_OutlookTemplate.lnk"
Type: files; Name: "{userstartup}\OutlookDock.lnk"
Type: files; Name: "{userstartup}\TM_Approval.lnk"
Type: files; Name: "{userdesktop}\Outlook Template.lnk"
Type: files; Name: "{userdesktop}\OutlookTemplate.lnk"
Type: files; Name: "{userdesktop}\App08_OutlookTemplate.lnk"
Type: files; Name: "{userdesktop}\OutlookDock.lnk"
Type: files; Name: "{userdesktop}\TM_Approval.lnk"
Type: files; Name: "{userprograms}\Outlook Template\*.lnk"
Type: files; Name: "{userprograms}\OutlookDock\*.lnk"

[Registry]
; Clean up legacy Run registry keys
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueName: "OutlookTemplate"; Flags: deletevalue uninsdeletevalue
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueName: "App08_OutlookTemplate"; Flags: deletevalue uninsdeletevalue
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueName: "OutlookDock"; Flags: deletevalue uninsdeletevalue
Root: HKCU; Subkey: "Software\Microsoft\Windows\CurrentVersion\Run"; ValueName: "TM_Approval"; Flags: deletevalue uninsdeletevalue

[Icons]
Name: "{userprograms}\Outlook Template\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"
Name: "{userdesktop}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; Tasks: desktopicon
Name: "{userstartup}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; Check: WantStartupShortcut

[Run]
Filename: "{app}\{#MyAppExeName}"; Description: "{cm:LaunchProgram,{#StringChange(MyAppName, '&', '&&')}}"; Flags: nowait postinstall skipifsilent
; The in-app updater closes the app, then runs this installer with
; /SILENT /NOCANCEL /NORESTART /UPDATE=1 (UpdateManager.InstallerArgs). Bring the app
; back exactly once. A silent install started by hand (no /UPDATE=1) does not launch it.
Filename: "{app}\{#MyAppExeName}"; Flags: nowait skipifnotsilent; Check: IsInAppUpdate

[Code]
var
  StartupStateKnown: Boolean;
  WasInstalled: Boolean;
  HadStartupShortcut: Boolean;

{ True when this installer was started by the app's own updater (/UPDATE=1). }
function IsInAppUpdate: Boolean;
begin
  Result := ExpandConstant('{param:UPDATE|0}') = '1';
end;

{ True when an earlier installed copy exists (per-user install, so HKCU). }
function IsUpgradeInstall: Boolean;
begin
  Result := RegKeyExists(HKCU, 'Software\Microsoft\Windows\CurrentVersion\Uninstall\{20A6D8AC-9FED-4282-9292-31F27A293EAE}_is1');
end;

{ Any startup shortcut the app itself would count as "autostart on"
  (src\infra\StartupManager.ahk: the current name plus the legacy names). }
function StartupShortcutExists: Boolean;
var
  Dir: String;
begin
  Dir := ExpandConstant('{userstartup}') + '\';
  Result := FileExists(Dir + 'Outlook Template.lnk')
    or FileExists(Dir + 'OutlookTemplate.lnk')
    or FileExists(Dir + 'App08_OutlookTemplate.lnk')
    or FileExists(Dir + 'OutlookDock.lnk')
    or FileExists(Dir + 'TM_Approval.lnk');
end;

{ Records both facts BEFORE the installation step: [InstallDelete] removes the old
  shortcuts, and the uninstall key may already be written by the time [Icons] runs
  on a first install. PrepareToInstall runs before either. }
function PrepareToInstall(var NeedsRestart: Boolean): String;
begin
  WasInstalled := IsUpgradeInstall;
  HadStartupShortcut := StartupShortcutExists;
  StartupStateKnown := True;
  Result := '';
end;

{ Whether to (re)create the startup shortcut.

  First install: the startupicon task decides.
  Upgrade: keep what the user has. The app's tray toggle adds and removes this
  shortcut without the installer knowing, and UsePreviousTasks would otherwise
  bring back the task choice from the FIRST install - so an update would
  silently turn autostart back on (or off). Updates are routine now that the
  app installs them itself, so this has to follow the user's current choice. }
function WantStartupShortcut: Boolean;
begin
  { An in-app update (/UPDATE=1) always follows the current state, even when the uninstall key
    went missing and the install looks like a first one: the startupicon task is on by default,
    so a user who had turned autostart off in the tray would get it back after an update. }
  if StartupStateKnown and (WasInstalled or IsInAppUpdate) then
    Result := HadStartupShortcut
  else
    Result := WizardIsTaskSelected('startupicon');
end;

{ Checks that the installed executable can actually be replaced.

  CloseApplications=yes closes the running app for us, but the file lock is
  released a few hundred milliseconds AFTER the process goes away. A single
  probe loses that race and aborts an install that would have worked a moment
  later. Automatic updates make this path routine, so it retries instead:
  12 attempts, 250 ms apart (3 seconds). The message is unchanged for the case
  where the app genuinely cannot be closed. }
procedure EnsureUpgradeReady;
var
  ExistingExe: String;
  Probe: TFileStream;
  Attempt: Integer;
  Ready: Boolean;
begin
  ExistingExe := ExpandConstant('{app}\{#MyAppExeName}');
  if FileExists(ExistingExe) then
  begin
    Ready := False;
    for Attempt := 1 to 12 do
    begin
      try
        Probe := TFileStream.Create(ExistingExe, fmOpenReadWrite or fmShareExclusive);
        Probe.Free;
        Ready := True;
      except
        Ready := False;
      end;
      if Ready then
        Break;
      Sleep(250);
    end;
    if not Ready then
      RaiseException(CustomMessage('StillInUse'));
  end;
end;

{ The app's display language code for the setup language chosen in the first dialog. }
function AppLanguageCode: String;
begin
  if ActiveLanguage = 'polish' then
    Result := 'pl'
  else if ActiveLanguage = 'english' then
    Result := 'en'
  else
    Result := 'ko';
end;

{ FIRST install only: the language picked for setup becomes the app's display language, so a
  Polish user who installs in Polish starts the app in Polish. It is written as the one line the
  app reads early (SettingsStore.PeekLanguage): [General] Language=xx in UserSetting\settings.ini.
  Never on an upgrade (the in-app updater runs setup silently - the user's own choice, or the
  "auto" of an older settings.ini, must stay), and never over an existing settings.ini (a
  reinstall keeps UserSetting, which uninstall never removes). The app adds the other keys
  with their defaults the first time settings are saved. ASCII only, so no encoding question. }
procedure WriteFirstRunLanguage;
var
  Dir, Path: String;
begin
  { An in-app update is never a first install, even if the uninstall key went missing: the app
    is relaunched by [Run] BEFORE ssPostInstall, so it could also read the file half-way. }
  if WasInstalled or IsInAppUpdate then
    Exit;
  Dir := ExpandConstant('{app}\UserSetting');
  Path := Dir + '\settings.ini';
  if FileExists(Path) then
    Exit;
  if not DirExists(Dir) then
    ForceDirectories(Dir);
  { Not fatal: without the file the app follows the Windows language ("auto"). Logged for support. }
  if not SaveStringToFile(Path, '[General]' + #13#10 + 'Language=' + AppLanguageCode + #13#10, False) then
    Log('Could not write the first-run display language to ' + Path + '; the app will follow the Windows language.');
end;

procedure CurStepChanged(CurStep: TSetupStep);
begin
  if CurStep = ssPostInstall then
    WriteFirstRunLanguage;
end;
