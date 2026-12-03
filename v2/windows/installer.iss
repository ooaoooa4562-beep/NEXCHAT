[Setup]
AppId=NEXCHAT-v2
AppName=NEXCHAT
AppVersion=2.0.0
DefaultDirName={localappdata}\Programs\NEXCHAT-v2
DefaultGroupName=NEXCHAT
PrivilegesRequired=lowest
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
OutputDir=..\build\installer
OutputBaseFilename=NEXCHAT-v2-setup-x64
SetupIconFile=runner\resources\app_icon.ico
Compression=lzma2
SolidCompression=yes
[Files]
Source: "..\build\windows\x64\runner\Release\*"; DestDir: "{app}"; Flags: recursesubdirs createallsubdirs ignoreversion
[Icons]
Name: "{group}\NEXCHAT"; Filename: "{app}\nexchat.exe"
