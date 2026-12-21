[Setup]
AppId={{74A948FB-EC5C-41ED-B551-ED6A99DF34DA}
AppName=轻取
AppVersion={#AppVersion}
VersionInfoVersion={#FileVersion}
DefaultDirName={localappdata}\Programs\QingQu
DisableDirPage=no
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed={#SetupArch}
ArchitecturesInstallIn64BitMode={#SetupArch}
SetupIconFile=runner\resources\app_icon.ico
UninstallDisplayIcon={app}\download_app.exe
WizardStyle=modern
Compression=lzma2
SolidCompression=yes
OutputBaseFilename={#SetupName}

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"

[Files]
#ifdef ArmBundle
Source: "{#Bundle}\*"; DestDir: "{app}"; Excludes: "*.pdb,*.ilk,*.exp,*.lib"; Flags: ignoreversion recursesubdirs createallsubdirs; Check: not IsArm64
Source: "{#ArmBundle}\*"; DestDir: "{app}"; Excludes: "*.pdb,*.ilk,*.exp,*.lib"; Flags: ignoreversion recursesubdirs createallsubdirs; Check: IsArm64
#else
Source: "{#Bundle}\*"; DestDir: "{app}"; Excludes: "*.pdb,*.ilk,*.exp,*.lib"; Flags: ignoreversion recursesubdirs createallsubdirs
#endif

#ifdef ArmBundle
[InstallDelete]
Type: files; Name: "{app}\download-windows-x64.dll"
Type: files; Name: "{app}\download-windows-arm64.dll"
Type: files; Name: "{app}\download-kernel-windows-x64.dll"; Check: IsArm64
Type: files; Name: "{app}\download-kernel-windows-arm64.dll"; Check: not IsArm64
#endif

[Icons]
Name: "{userprograms}\轻取"; Filename: "{app}\download_app.exe"; WorkingDir: "{app}"
Name: "{userdesktop}\轻取"; Filename: "{app}\download_app.exe"; WorkingDir: "{app}"; Tasks: desktopicon

[Run]
Filename: "{app}\download_app.exe"; Description: "{cm:LaunchProgram,轻取}"; Flags: nowait postinstall skipifsilent
