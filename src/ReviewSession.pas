unit ReviewSession;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, LibraryCore;

type
  TPreferences = record
    Contact: string;
    NameTemplate: string;
    FolderTemplate: string;
    OrganizeFolders: Boolean;
    DeviceProfile: TDeviceProfile;
    Root: string;
    History: string;
    ProxyHost: string;
    AcoustIDKey: string;
    FPCalcPath: string;
    ProxyPort: Integer;
    RetryCount: Integer;
  end;

function SessionPath: string;
procedure SaveSession(const Path: string; const Tracks: TTracks; const Preferences: TPreferences);
procedure LoadSession(const Path: string; out Tracks: TTracks; out Preferences: TPreferences);

implementation

uses
  fpjson, jsonparser, base64, sha1, FileSafety, LibraryReview, HTTPSProxy
  {$IFDEF WINDOWS}, Windows{$ENDIF};

function SessionPath: string;
begin
  Result := GetEnvironmentVariable('MP3ORG_SESSION');
  if Result = '' then
    Result := IncludeTrailingPathDelimiter(GetAppConfigDir(False)) + 'review.json';
end;

procedure SaveSession(const Path: string; const Tracks: TTracks; const Preferences: TPreferences);
var
  RootObj, PrefsObj, ItemObj: TJSONObject;
  Items, Covers, Origins: TJSONArray;
  I, J, CoverIdx: Integer;
  Keys: TStringList;
  Key, Data, Temp: string;
  Stream: TExclusiveStream;
  G: TGUID;
begin
  if Length(Tracks) > 100000 then
    raise Exception.Create('A sessão excede 100 mil músicas.');

  RootObj := TJSONObject.Create;
  Keys := TStringList.Create;
  try
    RootObj.Add('version', 1);

    PrefsObj := TJSONObject.Create;
    RootObj.Add('preferences', PrefsObj);
    PrefsObj.Add('Contact', Preferences.Contact);
    PrefsObj.Add('NameTemplate', Preferences.NameTemplate);
    PrefsObj.Add('FolderTemplate', Preferences.FolderTemplate);
    PrefsObj.Add('OrganizeFolders', Preferences.OrganizeFolders);
    PrefsObj.Add('DeviceProfile', DeviceProfileToStr(Preferences.DeviceProfile));
    PrefsObj.Add('Root', Preferences.Root);
    PrefsObj.Add('History', Preferences.History);
    PrefsObj.Add('ProxyHost', Preferences.ProxyHost);
    PrefsObj.Add('AcoustIDKey', Preferences.AcoustIDKey);
    PrefsObj.Add('FPCalcPath', Preferences.FPCalcPath);
    PrefsObj.Add('ProxyPort', Preferences.ProxyPort);
    PrefsObj.Add('RetryCount', Preferences.RetryCount);

    Items := TJSONArray.Create;
    RootObj.Add('tracks', Items);
    Covers := TJSONArray.Create;
    RootObj.Add('covers', Covers);
    Keys.Sorted := True;

    for I := 0 to High(Tracks) do
    begin
      ItemObj := TJSONObject.Create;
      Items.Add(ItemObj);
      ItemObj.Add('Path', Tracks[I].Path);
      ItemObj.Add('Title', Tracks[I].Title);
      ItemObj.Add('Artist', Tracks[I].Artist);
      ItemObj.Add('Album', Tracks[I].Album);
      ItemObj.Add('TrackNumber', Tracks[I].TrackNumber);
      ItemObj.Add('DiscNumber', Tracks[I].DiscNumber);
      ItemObj.Add('Year', Tracks[I].Year);
      ItemObj.Add('Note', Tracks[I].Note);
      ItemObj.Add('SourceHash', Tracks[I].SourceHash);
      ItemObj.Add('CoverSource', Tracks[I].CoverSource);
      ItemObj.Add('CoverDescription', Tracks[I].CoverDescription);
      ItemObj.Add('SuggestedTitle', Tracks[I].SuggestedTitle);
      ItemObj.Add('SuggestedArtist', Tracks[I].SuggestedArtist);
      ItemObj.Add('SuggestedName', Tracks[I].SuggestedName);
      ItemObj.Add('SuggestedTargetPath', Tracks[I].SuggestedTargetPath);
      ItemObj.Add('Evidence', Tracks[I].Evidence);
      ItemObj.Add('SuggestedAlbum', Tracks[I].SuggestedAlbum);
      ItemObj.Add('SuggestedTrack', Tracks[I].SuggestedTrack);
      ItemObj.Add('PatternLabel', Tracks[I].PatternLabel);
      ItemObj.Add('Conflict', Tracks[I].Conflict);
      ItemObj.Add('SuggestedYear', Tracks[I].SuggestedYear);
      ItemObj.Add('SuggestedDisc', Tracks[I].SuggestedDisc);
      ItemObj.Add('RecordingID', Tracks[I].RecordingID);
      ItemObj.Add('ReleaseID', Tracks[I].ReleaseID);
      ItemObj.Add('SuggestedCoverURL', Tracks[I].SuggestedCoverURL);
      ItemObj.Add('HasCover', Tracks[I].HasCover);
      ItemObj.Add('Selected', Tracks[I].Selected);
      ItemObj.Add('ManuallyEdited', Tracks[I].ManuallyEdited);
      ItemObj.Add('FlacMaxBlockSize', Tracks[I].FlacMaxBlockSize);

      Origins := TJSONArray.Create;
      ItemObj.Add('origins', Origins);
      for J := 0 to 6 do
        Origins.Add(Tracks[I].Origins[J]);

      CoverIdx := -1;
      if Tracks[I].ProposedCoverData <> '' then
      begin
        if Length(Tracks[I].ProposedCoverData) > 4 * 1024 * 1024 then
          raise Exception.Create('Capa excede limite.');
        Key := SHA1Print(SHA1String(Tracks[I].ProposedCoverData));
        J := Keys.IndexOf(Key);
        if J < 0 then
        begin
          CoverIdx := Covers.Count;
          Covers.Add(EncodeStringBase64(Tracks[I].ProposedCoverData));
          Keys.AddObject(Key, TObject(PtrInt(CoverIdx)));
        end
        else
          CoverIdx := PtrInt(Keys.Objects[J]);
      end;
      ItemObj.Add('cover', CoverIdx);
    end;

    Data := RootObj.AsJSON;
    if Length(Data) > 128 * 1024 * 1024 then
      raise Exception.Create('Sessão excede 128 MiB.');

    if not ForceDirectories(ExtractFileDir(ExpandFileName(Path))) then
      raise Exception.Create('Não foi possível criar a pasta da sessão.');

    G := Default(TGUID);
    CreateGUID(G);
    Temp := Path + '.' + GUIDToString(G) + '.tmp';
    try
      Stream := TExclusiveStream.Create(Temp);
      try
        Stream.WriteBuffer(Data[1], Length(Data));
        Stream.Flush;
      finally
        Stream.Free;
      end;
      {$IFDEF WINDOWS}
      if not MoveFileExW(PWideChar(UTF8Decode(Temp)), PWideChar(UTF8Decode(Path)),
                         MOVEFILE_REPLACE_EXISTING or MOVEFILE_WRITE_THROUGH) then
      {$ELSE}
      if not RenameFile(Temp, Path) then
      {$ENDIF}
        raise Exception.Create('Não foi possível salvar a sessão. A versão anterior foi preservada.');
    finally
      if FileExists(Temp) then
        DeleteFile(Temp);
    end;
  finally
    Keys.Free;
    RootObj.Free;
  end;
end;

procedure LoadSession(const Path: string; out Tracks: TTracks; out Preferences: TPreferences);
var
  RootData: TJSONData;
  PrefsObj, ItemObj: TJSONObject;
  Items, Covers, Origins: TJSONArray;
  Stream: TFileStream;
  I, J, CoverIdx: Integer;
  TempTracks: TTracks;
  TempPrefs: TPreferences;
  CoverData: array of RawByteString;
begin
  Tracks := nil;
  Preferences := Default(TPreferences);

  Stream := TFileStream.Create(Path, fmOpenRead or fmShareDenyWrite);
  try
    if Stream.Size > 128 * 1024 * 1024 then
      raise Exception.Create('Sessão excede 128 MiB.');
    RootData := GetJSON(Stream);
  finally
    Stream.Free;
  end;

  try
    if (RootData.JSONType <> jtObject) or (TJSONObject(RootData).Get('version', 0) <> 1) then
      raise Exception.Create('Formato de sessão desconhecido.');

    PrefsObj := TJSONObject(RootData).Objects['preferences'];
    TempPrefs := Default(TPreferences);
    TempPrefs.Contact := PrefsObj.Get('Contact', '');
    TempPrefs.NameTemplate := PrefsObj.Get('NameTemplate', '');
    TempPrefs.FolderTemplate := PrefsObj.Get('FolderTemplate', '');
    TempPrefs.OrganizeFolders := PrefsObj.Get('OrganizeFolders', False);
    TempPrefs.DeviceProfile := StrToDeviceProfile(PrefsObj.Get('DeviceProfile', 'standard'));
    TempPrefs.Root := PrefsObj.Get('Root', '');
    TempPrefs.History := PrefsObj.Get('History', '');
    TempPrefs.ProxyHost := PrefsObj.Get('ProxyHost', '');
    TempPrefs.AcoustIDKey := PrefsObj.Get('AcoustIDKey', '');
    TempPrefs.FPCalcPath := PrefsObj.Get('FPCalcPath', '');
    TempPrefs.ProxyPort := PrefsObj.Get('ProxyPort', 8080);
    TempPrefs.RetryCount := PrefsObj.Get('RetryCount', 1);

    if (TempPrefs.ProxyPort < 1) or (TempPrefs.ProxyPort > 65535) then
      TempPrefs.ProxyPort := 8080;
    if (TempPrefs.RetryCount < 0) or (TempPrefs.RetryCount > 2) then
      TempPrefs.RetryCount := 1;
    if ValidateTemplate(TempPrefs.NameTemplate) <> '' then
      TempPrefs.NameTemplate := DefaultTemplate;
    if ValidateFolderTemplate(TempPrefs.FolderTemplate) <> '' then
    begin
      TempPrefs.FolderTemplate := '';
      TempPrefs.OrganizeFolders := False;
    end;
    if not ValidProxyHost(TempPrefs.ProxyHost) then
      raise Exception.Create('Servidor proxy inválido na sessão.');

    Items := TJSONObject(RootData).Arrays['tracks'];
    Covers := TJSONObject(RootData).Arrays['covers'];
    if Items.Count > 100000 then
      raise Exception.Create('Muitas músicas na sessão.');

    SetLength(CoverData, Covers.Count);
    for I := 0 to Covers.Count - 1 do
    begin
      if Length(Covers.Strings[I]) > 6 * 1024 * 1024 then
        raise Exception.Create('Capa excede limite.');
      CoverData[I] := DecodeStringBase64(Covers.Strings[I]);
      if Length(CoverData[I]) > 4 * 1024 * 1024 then
        raise Exception.Create('Capa excede limite.');
    end;

    SetLength(TempTracks, Items.Count);
    for I := 0 to Items.Count - 1 do
    begin
      ItemObj := Items.Objects[I];
      TempTracks[I] := Default(TTrack);
      TempTracks[I].Path := ItemObj.Get('Path', '');
      TempTracks[I].Title := ItemObj.Get('Title', '');
      TempTracks[I].Artist := ItemObj.Get('Artist', '');
      TempTracks[I].Album := ItemObj.Get('Album', '');
      TempTracks[I].TrackNumber := ItemObj.Get('TrackNumber', '');
      TempTracks[I].DiscNumber := ItemObj.Get('DiscNumber', '');
      TempTracks[I].Year := ItemObj.Get('Year', '');
      TempTracks[I].Note := ItemObj.Get('Note', '');
      TempTracks[I].SourceHash := ItemObj.Get('SourceHash', '');
      TempTracks[I].CoverSource := ItemObj.Get('CoverSource', '');
      TempTracks[I].CoverDescription := ItemObj.Get('CoverDescription', '');
      TempTracks[I].SuggestedTitle := ItemObj.Get('SuggestedTitle', '');
      TempTracks[I].SuggestedArtist := ItemObj.Get('SuggestedArtist', '');
      TempTracks[I].SuggestedName := ItemObj.Get('SuggestedName', '');
      TempTracks[I].SuggestedTargetPath := ItemObj.Get('SuggestedTargetPath', '');
      TempTracks[I].Evidence := ItemObj.Get('Evidence', '');
      TempTracks[I].SuggestedAlbum := ItemObj.Get('SuggestedAlbum', '');
      TempTracks[I].SuggestedTrack := ItemObj.Get('SuggestedTrack', '');
      TempTracks[I].PatternLabel := ItemObj.Get('PatternLabel', '');
      TempTracks[I].Conflict := ItemObj.Get('Conflict', '');
      TempTracks[I].SuggestedYear := ItemObj.Get('SuggestedYear', '');
      TempTracks[I].SuggestedDisc := ItemObj.Get('SuggestedDisc', '');
      TempTracks[I].RecordingID := ItemObj.Get('RecordingID', '');
      TempTracks[I].ReleaseID := ItemObj.Get('ReleaseID', '');
      TempTracks[I].SuggestedCoverURL := ItemObj.Get('SuggestedCoverURL', '');
      TempTracks[I].HasCover := ItemObj.Get('HasCover', False);
      TempTracks[I].Selected := ItemObj.Get('Selected', False);
      TempTracks[I].ManuallyEdited := ItemObj.Get('ManuallyEdited', False);
      TempTracks[I].FlacMaxBlockSize := ItemObj.Get('FlacMaxBlockSize', 0);

      Origins := ItemObj.Arrays['origins'];
      if Origins.Count <> 7 then
        raise Exception.Create('Origens inválidas na sessão.');
      for J := 0 to 6 do
        TempTracks[I].Origins[J] := Origins.Strings[J];

      CoverIdx := ItemObj.Get('cover', -1);
      if (CoverIdx < -1) or (CoverIdx >= Length(CoverData)) then
        raise Exception.Create('Referência de capa inválida.');
      if CoverIdx >= 0 then
        TempTracks[I].ProposedCoverData := CoverData[CoverIdx];
    end;

    Tracks := TempTracks;
    Preferences := TempPrefs;
  finally
    RootData.Free;
  end;
end;

end.
