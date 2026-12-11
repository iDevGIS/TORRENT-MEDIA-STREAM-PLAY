; Windows installer (Inno Setup 6). Build it with:  python tools/package.py
; It packs dist\TORRENT-MEDIA-STREAM-PLAY\ (the PyInstaller folder) into one Setup .exe.
; - Installs for the current user by default (no admin prompt); the first page can switch to all users.
; - Start menu shortcut, an optional desktop shortcut, and "Open with" for .torrent files and magnet links.
;   It only becomes the default for .torrent/magnet when no other app has claimed them.
; - Uninstalling keeps the library, settings and downloaded videos (they live outside the app folder).
; Keep this file UTF-8 with a BOM: Inno Setup needs it for the Thai, Japanese and Korean text.

#ifndef AppVersion
  #error Pass the version: ISCC /DAppVersion=1.22.0 installer.iss (tools/package.py does)
#endif
#define AppName "TORRENT-MEDIA-STREAM-PLAY"
#define AppExe "TORRENT-MEDIA-STREAM-PLAY.exe"
; Start menu / desktop shortcut name: Windows search matches the shortcut's name, so it carries both names
; ("torrent", "stream" and "P2P" all find it).
#define ShortcutName "TORRENT-MEDIA-STREAM-PLAY (P2P Stream Play)"
#define ProgId "P2PStreamPlay.torrent"
#ifndef DistDir
  #define DistDir "dist"
#endif

[Setup]
; Never change AppId: it is how an update finds the installed copy.
AppId={{FDCCD140-B9D0-4203-AE0E-AF2FABDD87C6}
AppName={#AppName}
AppVersion={#AppVersion}
AppVerName={#AppName} {#AppVersion}
AppPublisher={#AppName}
AppPublisherURL=https://github.com/iDevGIS/TORRENT-MEDIA-STREAM-PLAY
AppSupportURL=https://github.com/iDevGIS/TORRENT-MEDIA-STREAM-PLAY/issues
AppUpdatesURL=https://github.com/iDevGIS/TORRENT-MEDIA-STREAM-PLAY/releases
VersionInfoVersion={#AppVersion}
DefaultDirName={autopf}\{#AppName}
DisableProgramGroupPage=yes
PrivilegesRequired=lowest
PrivilegesRequiredOverridesAllowed=dialog
ArchitecturesAllowed=x64compatible
ArchitecturesInstallIn64BitMode=x64compatible
MinVersion=10.0
; The app holds this mutex while it runs (p2pstream/single.py): setup and uninstall ask to quit it first.
AppMutex=TORRENT-MEDIA-STREAM-PLAY
CloseApplications=yes
RestartApplications=no
ChangesAssociations=yes
SetupIconFile=assets\p2pstream.ico
UninstallDisplayIcon={app}\{#AppExe}
UninstallDisplayName={#AppName}
WizardStyle=modern
Compression=lzma2/max
SolidCompression=yes
OutputDir={#DistDir}
OutputBaseFilename={#AppName}-{#AppVersion}-windows-x64-setup

[Languages]
Name: "en"; MessagesFile: "compiler:Default.isl"
Name: "th"; MessagesFile: "compiler:Languages\Thai.isl"
Name: "ja"; MessagesFile: "compiler:Languages\Japanese.isl"
Name: "ko"; MessagesFile: "compiler:Languages\Korean.isl"

[CustomMessages]
en.Associate=Open .torrent files and magnet links with {#AppName}
th.Associate=เปิดไฟล์ .torrent และลิงก์ magnet ด้วย {#AppName}
ja.Associate=.torrent ファイルと magnet リンクを {#AppName} で開く
ko.Associate=.torrent 파일과 magnet 링크를 {#AppName}(으)로 열기
en.TorrentFile=BitTorrent file
th.TorrentFile=ไฟล์ BitTorrent
ja.TorrentFile=BitTorrent ファイル
ko.TorrentFile=BitTorrent 파일

[Tasks]
Name: "desktopicon"; Description: "{cm:CreateDesktopIcon}"; GroupDescription: "{cm:AdditionalIcons}"; Flags: unchecked
Name: "associate"; Description: "{cm:Associate}"

[InstallDelete]
; An update replaces the bundled libraries instead of mixing old and new ones.
Type: filesandordirs; Name: "{app}\_internal"
; Shortcuts from 1.4.2 and older were named just {#AppName}: an update renames them instead of adding a second one.
Type: files; Name: "{autoprograms}\{#AppName}.lnk"
Type: files; Name: "{autodesktop}\{#AppName}.lnk"

[Files]
Source: "{#DistDir}\TORRENT-MEDIA-STREAM-PLAY\*"; DestDir: "{app}"; Flags: ignoreversion recursesubdirs createallsubdirs

[Icons]
Name: "{autoprograms}\{#ShortcutName}"; Filename: "{app}\{#AppExe}"; Comment: "P2P Stream Play: watch videos over BitTorrent while they download"
Name: "{autodesktop}\{#ShortcutName}"; Filename: "{app}\{#AppExe}"; Comment: "P2P Stream Play: watch videos over BitTorrent while they download"; Tasks: desktopicon

[Registry]
; .torrent: always listed under "Open with"; the default only if no app has claimed .torrent yet.
Root: HKA; Subkey: "Software\Classes\{#ProgId}"; ValueType: string; ValueData: "{cm:TorrentFile}"; Flags: uninsdeletekey; Tasks: associate
Root: HKA; Subkey: "Software\Classes\{#ProgId}\DefaultIcon"; ValueType: string; ValueData: """{app}\{#AppExe}"",0"; Tasks: associate
Root: HKA; Subkey: "Software\Classes\{#ProgId}\shell\open\command"; ValueType: string; ValueData: """{app}\{#AppExe}"" ""%1"""; Tasks: associate
; (in this order: uninstall goes backwards, so OpenWithProgids is removed first and .torrent can go if empty)
Root: HKA; Subkey: "Software\Classes\.torrent"; ValueType: string; ValueData: "{#ProgId}"; Flags: uninsdeletevalue uninsdeletekeyifempty; Tasks: associate; Check: Unclaimed('.torrent')
Root: HKA; Subkey: "Software\Classes\.torrent\OpenWithProgids"; ValueType: string; ValueName: "{#ProgId}"; ValueData: ""; Flags: uninsdeletevalue uninsdeletekeyifempty; Tasks: associate
; magnet: only if no other app (a torrent client) handles magnet links already.
Root: HKA; Subkey: "Software\Classes\magnet"; ValueType: string; ValueData: "URL:Magnet link"; Flags: uninsdeletekey; Tasks: associate; Check: Unclaimed('magnet')
Root: HKA; Subkey: "Software\Classes\magnet"; ValueType: string; ValueName: "URL Protocol"; ValueData: ""; Tasks: associate; Check: Unclaimed('magnet')
Root: HKA; Subkey: "Software\Classes\magnet\DefaultIcon"; ValueType: string; ValueData: """{app}\{#AppExe}"",0"; Tasks: associate; Check: Unclaimed('magnet')
Root: HKA; Subkey: "Software\Classes\magnet\shell\open\command"; ValueType: string; ValueData: """{app}\{#AppExe}"" ""%1"""; Tasks: associate; Check: Unclaimed('magnet')

[Run]
Filename: "{app}\{#AppExe}"; Description: "{cm:LaunchProgram,{#AppName}}"; Flags: nowait postinstall skipifsilent
; An update started from the app (updater.py passes /relaunch=1) starts the app again when it is done.
Filename: "{app}\{#AppExe}"; Flags: nowait runasoriginaluser; Check: Relaunch

[Code]
// The app asked Setup to start it again (an update from inside the app).
function Relaunch(): Boolean;
begin
  Result := ExpandConstant('{param:relaunch|0}') = '1';
end;

// A running program's file can't be opened for writing (appending nothing changes nothing).
function AppBusy(Exe: String): Boolean;
begin
  Result := FileExists(Exe) and not SaveStringToFile(Exe, '', True);
end;

// An update from inside the app: the app starts Setup as it quits, and an older version can take up to 10 s to
// leave (1.29-1.31 with a phone connected). Setup would find it running, fail to close it and, being silent, give
// up. So wait for it here, before anything else, for at most 30 s.
function InitializeSetup(): Boolean;
var
  Exe: String;
  I: Integer;
begin
  Result := True;
  if Relaunch() and (ExpandConstant('{param:DIR|}') <> '') then
  begin
    Exe := AddBackslash(ExpandConstant('{param:DIR|}')) + '{#AppExe}';
    I := 0;
    while (I < 120) and AppBusy(Exe) do
    begin
      Sleep(250);
      I := I + 1;
    end;
    if I > 0 then
      Log(Format('Waited %d ms for the app to quit.', [I * 250]));
  end;
end;

// True when no app handles this key yet, or when it is ours (an update or a reinstall).
function Unclaimed(Key: String): Boolean;
var
  Value, Command: String;
begin
  if Key = 'magnet' then
  begin
    Result := not RegQueryStringValue(HKCR, 'magnet\shell\open\command', '', Command)
              or (Pos(Lowercase('{#AppExe}'), Lowercase(Command)) > 0);
  end
  else
  begin
    Result := not RegQueryStringValue(HKCR, Key, '', Value) or (Value = '') or (Value = '{#ProgId}');
  end;
end;
