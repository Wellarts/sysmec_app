; Instalador do SysMec para Windows (Inno Setup 6).
; Uso: ISCC.exe /DVersao=0.6.0 windows\instalador\sysmec.iss
; Antes, extraia build\entrega\SysMec-<versao>-Windows.zip em build\instalador.
#ifndef Versao
  #error Informe a versao: /DVersao=0.6.0
#endif
#define Raiz "..\.."

[Setup]
; Nunca troque o AppId: e ele que faz a versao nova atualizar a antiga.
AppId={{7D0B5C1E-3F5A-4C7B-9A54-5E0C6B1F2A90}
AppName=SysMec
AppVersion={#Versao}
AppPublisher=Wsys Sistemas
AppPublisherURL=https://sysmec.wsys-app.com.br/site/
VersionInfoVersion={#Versao}
; Instala so para o usuario atual, sem pedir senha de administrador.
PrivilegesRequired=lowest
DefaultDirName={autopf}\SysMec
DisableDirPage=yes
DisableProgramGroupPage=yes
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
CloseApplications=yes
SetupIconFile={#Raiz}\windows\runner\resources\app_icon.ico
UninstallDisplayIcon={app}\sysmec.exe
WizardStyle=modern
Compression=lzma2
SolidCompression=yes
OutputDir={#Raiz}\build\entrega
OutputBaseFilename=SysMec-{#Versao}-Instalador

[Languages]
Name: "ptbr"; MessagesFile: "compiler:Languages\BrazilianPortuguese.isl"

[Tasks]
Name: "atalho"; Description: "{cm:CreateDesktopIcon}"

[InstallDelete]
; Recursos da versao anterior. Os dados da oficina nao ficam nesta pasta.
Type: filesandordirs; Name: "{app}\data"

[Files]
Source: "{#Raiz}\build\instalador\SysMec\*"; DestDir: "{app}"; Flags: recursesubdirs ignoreversion

[Icons]
Name: "{autoprograms}\SysMec"; Filename: "{app}\sysmec.exe"
Name: "{autodesktop}\SysMec"; Filename: "{app}\sysmec.exe"; Tasks: atalho

[Run]
Filename: "{app}\sysmec.exe"; Description: "{cm:LaunchProgram,SysMec}"; Flags: nowait postinstall skipifsilent
