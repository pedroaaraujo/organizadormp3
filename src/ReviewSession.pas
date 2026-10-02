unit ReviewSession;
{$mode objfpc}{$H+}
interface
uses Classes, SysUtils, LibraryCore;
type
  TPreferences = record
    Contact, NameTemplate, Root, History, ProxyHost, AcoustIDKey, FPCalcPath: string;
    ProxyPort, RetryCount: Integer;
  end;
function SessionPath: string;
procedure SaveSession(const Path: string; const Tracks: TTracks; const Preferences: TPreferences);
procedure LoadSession(const Path: string; out Tracks: TTracks; out Preferences: TPreferences);
implementation
uses fpjson, jsonparser, base64, sha1, FileSafety, LibraryReview, HTTPSProxy
  {$IFDEF WINDOWS}, Windows{$ENDIF};
function SessionPath: string;
begin
  Result := GetEnvironmentVariable('MP3ORG_SESSION');
  if Result='' then Result := IncludeTrailingPathDelimiter(GetAppConfigDir(False))+'review.json';
end;
procedure SaveSession(const Path: string; const Tracks: TTracks; const Preferences: TPreferences);
var Root, P, O: TJSONObject; Items, Covers, Origins: TJSONArray;
    I,J,N: Integer; Keys: TStringList; Key, Data, Temp: string; Stream: TExclusiveStream; G: TGUID;
begin
  if Length(Tracks)>100000 then raise Exception.Create('A sessão excede 100 mil músicas.');
  Root := TJSONObject.Create; Keys := TStringList.Create;
  try
    Root.Add('version',1); P := TJSONObject.Create; Root.Add('preferences',P);
    P.Add('Contact',Preferences.Contact);
    P.Add('NameTemplate',Preferences.NameTemplate);
    P.Add('Root',Preferences.Root);
    P.Add('History',Preferences.History);
    P.Add('ProxyHost',Preferences.ProxyHost);
    P.Add('AcoustIDKey',Preferences.AcoustIDKey);
    P.Add('FPCalcPath',Preferences.FPCalcPath);
    P.Add('ProxyPort',Preferences.ProxyPort);
    P.Add('RetryCount',Preferences.RetryCount);
    Items := TJSONArray.Create; Root.Add('tracks',Items);
    Covers := TJSONArray.Create; Root.Add('covers',Covers);
    Keys.Sorted := True;
    for I := 0 to High(Tracks) do begin
      O := TJSONObject.Create; Items.Add(O);
      O.Add('Path',Tracks[I].Path);
      O.Add('Title',Tracks[I].Title);
      O.Add('Artist',Tracks[I].Artist);
      O.Add('Album',Tracks[I].Album);
      O.Add('TrackNumber',Tracks[I].TrackNumber);
      O.Add('DiscNumber',Tracks[I].DiscNumber);
      O.Add('Year',Tracks[I].Year);
      O.Add('Note',Tracks[I].Note);
      O.Add('SourceHash',Tracks[I].SourceHash);
      O.Add('CoverSource',Tracks[I].CoverSource);
      O.Add('CoverDescription',Tracks[I].CoverDescription);
      O.Add('SuggestedTitle',Tracks[I].SuggestedTitle);
      O.Add('SuggestedArtist',Tracks[I].SuggestedArtist);
      O.Add('SuggestedName',Tracks[I].SuggestedName);
      O.Add('Evidence',Tracks[I].Evidence);
      O.Add('SuggestedAlbum',Tracks[I].SuggestedAlbum);
      O.Add('SuggestedTrack',Tracks[I].SuggestedTrack);
      O.Add('PatternLabel',Tracks[I].PatternLabel);
      O.Add('Conflict',Tracks[I].Conflict);
      O.Add('SuggestedYear',Tracks[I].SuggestedYear);
      O.Add('SuggestedDisc',Tracks[I].SuggestedDisc);
      O.Add('RecordingID',Tracks[I].RecordingID);
      O.Add('ReleaseID',Tracks[I].ReleaseID);
      O.Add('SuggestedCoverURL',Tracks[I].SuggestedCoverURL);
      O.Add('HasCover',Tracks[I].HasCover);
      O.Add('Selected',Tracks[I].Selected);
      O.Add('ManuallyEdited',Tracks[I].ManuallyEdited);
      Origins := TJSONArray.Create; O.Add('origins',Origins);
      for J := 0 to 6 do Origins.Add(Tracks[I].Origins[J]);
      N := -1;
      if Tracks[I].ProposedCoverData<>'' then begin
        if Length(Tracks[I].ProposedCoverData)>4*1024*1024 then raise Exception.Create('Capa excede limite.');
        Key := SHA1Print(SHA1String(Tracks[I].ProposedCoverData));
        J := Keys.IndexOf(Key);
        if J<0 then begin
          N := Covers.Count; Covers.Add(EncodeStringBase64(Tracks[I].ProposedCoverData));
          Keys.AddObject(Key,TObject(PtrInt(N)));
        end else N := PtrInt(Keys.Objects[J]);
      end;
      O.Add('cover',N);
    end;
    Data := Root.AsJSON;
    if Length(Data)>128*1024*1024 then raise Exception.Create('Sessão excede 128 MiB.');
    if not ForceDirectories(ExtractFileDir(ExpandFileName(Path))) then raise Exception.Create('Não foi possível criar a pasta da sessão.');
    CreateGUID(G); Temp := Path+'.'+GUIDToString(G)+'.tmp';
    try
      Stream := TExclusiveStream.Create(Temp);
      try Stream.WriteBuffer(Data[1],Length(Data)); Stream.Flush; finally Stream.Free; end;
      {$IFDEF WINDOWS}
      if not MoveFileExW(PWideChar(UTF8Decode(Temp)),PWideChar(UTF8Decode(Path)),MOVEFILE_REPLACE_EXISTING or MOVEFILE_WRITE_THROUGH) then
      {$ELSE}
      if not RenameFile(Temp,Path) then
      {$ENDIF}
        raise Exception.Create('Não foi possível salvar a sessão. A versão anterior foi preservada.');
    finally if FileExists(Temp) then DeleteFile(Temp); end;
  finally Keys.Free; Root.Free; end;
end;
procedure LoadSession(const Path: string; out Tracks: TTracks; out Preferences: TPreferences);
var Root: TJSONData; P,O: TJSONObject; Items,Covers,Origins: TJSONArray;
    Stream: TFileStream; I,J,N: Integer; TempTracks: TTracks; TempPrefs: TPreferences;
    CoverData: array of RawByteString;
begin
  Tracks := nil; Preferences := Default(TPreferences);
  Stream := TFileStream.Create(Path,fmOpenRead or fmShareDenyWrite);
  try
    if Stream.Size>128*1024*1024 then raise Exception.Create('Sessão excede 128 MiB.');
    Root := GetJSON(Stream);
  finally Stream.Free; end;
  try
    if (Root.JSONType<>jtObject) or (TJSONObject(Root).Get('version',0)<>1) then raise Exception.Create('Formato de sessão desconhecido.');
    P := TJSONObject(Root).Objects['preferences']; TempPrefs := Default(TPreferences);
    TempPrefs.Contact := P.Get('Contact','');
    TempPrefs.NameTemplate := P.Get('NameTemplate','');
    TempPrefs.Root := P.Get('Root','');
    TempPrefs.History := P.Get('History','');
    TempPrefs.ProxyHost := P.Get('ProxyHost','');
    TempPrefs.AcoustIDKey := P.Get('AcoustIDKey','');
    TempPrefs.FPCalcPath := P.Get('FPCalcPath','');
    TempPrefs.ProxyPort := P.Get('ProxyPort',8080); TempPrefs.RetryCount := P.Get('RetryCount',1);
    if (TempPrefs.ProxyPort<1) or (TempPrefs.ProxyPort>65535) then TempPrefs.ProxyPort := 8080;
    if (TempPrefs.RetryCount<0) or (TempPrefs.RetryCount>2) then TempPrefs.RetryCount := 1;
    if ValidateTemplate(TempPrefs.NameTemplate)<>'' then TempPrefs.NameTemplate := DefaultTemplate;
    if not ValidProxyHost(TempPrefs.ProxyHost) then raise Exception.Create('Servidor proxy inválido na sessão.');
    Items := TJSONObject(Root).Arrays['tracks']; Covers := TJSONObject(Root).Arrays['covers'];
    if Items.Count>100000 then raise Exception.Create('Muitas músicas na sessão.');
    SetLength(CoverData,Covers.Count);
    for I := 0 to Covers.Count-1 do begin
      if Length(Covers.Strings[I])>6*1024*1024 then raise Exception.Create('Capa excede limite.');
      CoverData[I] := DecodeStringBase64(Covers.Strings[I]);
      if Length(CoverData[I])>4*1024*1024 then raise Exception.Create('Capa excede limite.');
    end;
    SetLength(TempTracks,Items.Count);
    for I := 0 to Items.Count-1 do begin
      O := Items.Objects[I];
      TempTracks[I].Path := O.Get('Path','');
      TempTracks[I].Title := O.Get('Title','');
      TempTracks[I].Artist := O.Get('Artist','');
      TempTracks[I].Album := O.Get('Album','');
      TempTracks[I].TrackNumber := O.Get('TrackNumber','');
      TempTracks[I].DiscNumber := O.Get('DiscNumber','');
      TempTracks[I].Year := O.Get('Year','');
      TempTracks[I].Note := O.Get('Note','');
      TempTracks[I].SourceHash := O.Get('SourceHash','');
      TempTracks[I].CoverSource := O.Get('CoverSource','');
      TempTracks[I].CoverDescription := O.Get('CoverDescription','');
      TempTracks[I].SuggestedTitle := O.Get('SuggestedTitle','');
      TempTracks[I].SuggestedArtist := O.Get('SuggestedArtist','');
      TempTracks[I].SuggestedName := O.Get('SuggestedName','');
      TempTracks[I].Evidence := O.Get('Evidence','');
      TempTracks[I].SuggestedAlbum := O.Get('SuggestedAlbum','');
      TempTracks[I].SuggestedTrack := O.Get('SuggestedTrack','');
      TempTracks[I].PatternLabel := O.Get('PatternLabel','');
      TempTracks[I].Conflict := O.Get('Conflict','');
      TempTracks[I].SuggestedYear := O.Get('SuggestedYear','');
      TempTracks[I].SuggestedDisc := O.Get('SuggestedDisc','');
      TempTracks[I].RecordingID := O.Get('RecordingID','');
      TempTracks[I].ReleaseID := O.Get('ReleaseID','');
      TempTracks[I].SuggestedCoverURL := O.Get('SuggestedCoverURL','');
      TempTracks[I].HasCover := O.Get('HasCover',False);
      TempTracks[I].Selected := O.Get('Selected',False);
      TempTracks[I].ManuallyEdited := O.Get('ManuallyEdited',False);
      Origins := O.Arrays['origins'];
      if Origins.Count<>7 then raise Exception.Create('Origens inválidas na sessão.');
      for J := 0 to 6 do TempTracks[I].Origins[J] := Origins.Strings[J];
      N := O.Get('cover',-1);
      if (N< -1) or (N>=Length(CoverData)) then raise Exception.Create('Referência de capa inválida.');
      if N>=0 then TempTracks[I].ProposedCoverData := CoverData[N];
    end;
    Tracks := TempTracks; Preferences := TempPrefs;
  finally Root.Free; end;
end;
end.
