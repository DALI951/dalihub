; DaliHub Windows Installer Script (Inno Setup 6)
; Preserves user preferences, pinned repos, and secure vault storage across updates & uninstalls.

#ifndef AppVersion
  #define AppVersion "1.1.0"
#endif

#ifndef SourceDir
  #define SourceDir "..\..\build\windows\x64\runner\Release"
#endif

#ifndef OutputDir
  #define OutputDir "..\..\dist-windows"
#endif

#ifndef OutputBaseName
  #define OutputBaseName "DaliHub-Setup"
#endif

[Setup]
AppId={{8D4F5C1E-7A2E-4C19-9E0B-7F2D951D4A11}
AppName=DaliHub
AppVersion={#AppVersion}
AppVerName=DaliHub {#AppVersion}
AppPublisher=Mohamed Ali Othman (@DALI951)
AppPublisherURL=https://dali951.github.io/dalihub/
AppSupportURL=https://github.com/DALI951/dalihub/releases
AppUpdatesURL=https://github.com/DALI951/dalihub/releases
DefaultDirName={autopf}\DaliHub
DefaultGroupName=DaliHub
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir={#OutputDir}
OutputBaseFilename={#OutputBaseName}
SetupIconFile=..\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\dalihub.exe
Compression=lzma2/max
SolidCompression=yes
WizardStyle=modern
CloseApplications=yes
RestartApplications=yes

[Languages]
Name: "english"; MessagesFile: "compiler:Default.isl"

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked

[Files]
Source: "{#SourceDir}\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\DaliHub"; Filename: "{app}\dalihub.exe"
Name: "{autodesktop}\DaliHub"; Filename: "{app}\dalihub.exe"; Tasks: desktopicon

[Run]
Filename: "{app}\dalihub.exe"; Description: "{cm:LaunchProgram,DaliHub}"; Flags: nowait postinstall skipifsilent
