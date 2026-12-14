[Setup]
AppId=io.github.chriexpe.Papo.Desktop
AppName=Papo
AppVersion={#Version}
AppPublisher=chriexpe
AppPublisherURL=https://github.com/chriexpe/papo-frontend
DefaultDirName={localappdata}\Programs\Papo
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0.19045
DisableProgramGroupPage=yes
DisableDirPage=yes
WizardStyle=modern
SetupIconFile={#Stage}\Papo.ico
UninstallDisplayIcon={app}\bin\Papo.ico
Compression=lzma2/fast
SolidCompression=yes
CloseApplications=yes
RestartApplications=no
OutputBaseFilename=Papo-{#Version}-windows-x86_64
OutputDir={#Output}

[Languages]
Name: "en"; MessagesFile: "compiler:Default.isl"
Name: "ptBR"; MessagesFile: "compiler:Languages\BrazilianPortuguese.isl"

[Files]
Source: "{#Stage}\bin\*"; DestDir: "{app}\bin"; Excludes: "gst-inspect-1.0.exe"; Flags: ignoreversion
Source: "{#Stage}\Papo.ico"; DestDir: "{app}\bin"; Flags: ignoreversion
Source: "{#Stage}\lib\*"; DestDir: "{app}\lib"; Flags: ignoreversion recursesubdirs
Source: "{#Stage}\libexec\*"; DestDir: "{app}\libexec"; Flags: ignoreversion recursesubdirs
Source: "{#Stage}\share\*"; DestDir: "{app}\share"; Flags: ignoreversion recursesubdirs

[Icons]
Name: "{userprograms}\Papo"; Filename: "{app}\bin\Papo.exe"; IconFilename: "{app}\bin\Papo.ico"; AppUserModelID: "io.github.chriexpe.Papo"

[Run]
Filename: "{app}\bin\Papo.exe"; Description: "{cm:LaunchProgram,Papo}"; Flags: nowait postinstall skipifsilent

[Code]
const
  AppId = 'io.github.chriexpe.Papo';
  RunKey = 'Software\Microsoft\Windows\CurrentVersion\Run';
  ProtocolKey = 'Software\Classes\papo-notification';
  IdentityKey = 'Software\Classes\AppUserModelId\io.github.chriexpe.Papo';

// Other builds can take over these registrations. Only remove our own.
procedure CurUninstallStepChanged(CurUninstallStep: TUninstallStep);
var
  Exe, Command: String;
begin
  if CurUninstallStep <> usUninstall then Exit;
  Exe := '"' + ExpandConstant('{app}\bin\Papo.exe') + '"';
  if RegQueryStringValue(HKCU, RunKey, AppId, Command) and
     (Pos(Lowercase(Exe + ' '), Lowercase(Command)) = 1) then
    RegDeleteValue(HKCU, RunKey, AppId);
  if RegQueryStringValue(HKCU, ProtocolKey + '\shell\open\command', '', Command) and
     (CompareText(Command, Exe + ' "%1"') = 0) then begin
    RegDeleteKeyIncludingSubkeys(HKCU, ProtocolKey);
    RegDeleteValue(HKCU, IdentityKey, 'DisplayName');
    RegDeleteKeyIfEmpty(HKCU, IdentityKey);
  end;
end;
