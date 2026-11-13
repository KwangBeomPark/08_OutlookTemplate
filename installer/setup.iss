; Script for Outlook Template (App08)
; Per-user installer. UserSetting is never removed on uninstall.

#ifndef MyAppVersion
#define MyAppVersion "1.4.0"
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

[Languages]
Name: "korean"; MessagesFile: "compiler:Languages\Korean.isl"
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked
Name: "startupicon"; Description: "Windows 시작 시 자동 실행 (Run at Windows startup)"; GroupDescription: "시작 옵션 (Startup):"

[Files]
; Main application executable
Source: "{#MyAppExeSource}"; DestDir: "{app}"; DestName: "{#MyAppExeName}"; Flags: ignoreversion; BeforeInstall: EnsureUpgradeReady
; Default data seeds and assets (Use neutral templates/default_data for safe distribution)
Source: "..\templates\default_data\*"; DestDir: "{app}\data"; Flags: onlyifdoesntexist recursesubdirs createallsubdirs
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
Name: "{userstartup}\{#MyAppName}"; Filename: "{app}\{#MyAppExeName}"; Tasks: startupicon

[Run]
Filename: "{app}\{#MyAppExeName}"; Description: "{cm:LaunchProgram,{#StringChange(MyAppName, '&', '&&')}}"; Flags: nowait postinstall skipifsilent

[Code]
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
      RaiseException('Outlook Template is still in use or cannot be replaced. Close Outlook Template and retry. Your user data in UserSetting has been preserved.');
  end;
end;
