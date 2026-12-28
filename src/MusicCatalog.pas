unit MusicCatalog;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, LibraryCore;

type
  TRecording = record
    ID: string;
    Title: string;
    Artist: string;
    Comment: string;
    Score: Integer;
  end;

  TRecordings = array of TRecording;

  TRelease = record
    ID: string;
    Title: string;
    Artist: string;
    Date: string;
    Country: string;
    Status: string;
    Barcode: string;
    Comment: string;
  end;

  TReleases = array of TRelease;

  TReleaseMatch = record
    ReleaseID: string;
    RecordingID: string;
    Album: string;
    Title: string;
    Artist: string;
    Track: string;
    Disc: string;
    Year: string;
    Note: string;
    MatchCount: Integer;
  end;

  TCatalogFields = set of (cfTitle, cfArtist, cfAlbum, cfTrack, cfYear, cfCover);

function ValidMBID(const S: string): Boolean;
function SearchURL(const Artist, Title: string): string;
function ReleasesURL(const RecordingID: string): string;
function ReleaseURL(const ReleaseID: string): string;
function CoverURL(const ReleaseID: string): string;
function ParseRecordings(const JSON: string): TRecordings;
function ParseReleases(const JSON: string; out Total: Integer): TReleases;
function ParseReleaseMatch(const JSON, ReleaseID, RecordingID: string): TReleaseMatch;
procedure ApplyCatalog(var Track: TTrack; const Recording: TRecording;
  const Edition: TReleaseMatch; Fields: TCatalogFields; CoverAvailable: Boolean);

implementation

uses
  {$IFDEF UNIX}cwstring,{$ENDIF}
  fpjson, jsonparser;

function ValidMBID(const S: string): Boolean;
var
  I: Integer;
begin
  Result := False;
  if Length(S) <> 36 then
    Exit;
  for I := 1 to 36 do
  begin
    if I in [9, 14, 19, 24] then
    begin
      if S[I] <> '-' then
        Exit;
    end
    else if not (S[I] in ['0'..'9', 'a'..'f', 'A'..'F']) then
      Exit;
  end;
  Result := True;
end;

procedure RequireID(const S: string);
begin
  if not ValidMBID(S) then
    raise Exception.Create('Identificador MusicBrainz inválido.');
end;

function EscapeQuery(const S: string): string;
var
  I: Integer;
begin
  Result := '';
  for I := 1 to Length(S) do
  begin
    if Ord(S[I]) < 32 then
    begin
      Result := Result + ' ';
      Continue;
    end;
    if S[I] in ['+', '-', '&', '|', '!', '(', ')', '{', '}', '[', ']', '^', '"', '~', '*', '?', ':', '\', '/'] then
      Result := Result + '\';
    Result := Result + S[I];
  end;
end;

function EncodeURL(const S: string): string;
var
  I: Integer;
begin
  Result := '';
  for I := 1 to Length(S) do
  begin
    if S[I] in ['a'..'z', 'A'..'Z', '0'..'9', '-', '_', '.', '~'] then
      Result := Result + S[I]
    else
      Result := Result + '%' + IntToHex(Ord(S[I]), 2);
  end;
end;

function SearchURL(const Artist, Title: string): string;
var
  Q: string;
begin
  if Trim(Title) = '' then
    raise Exception.Create('Informe um título para pesquisar.');
  if Length(Artist) + Length(Title) > 1000 then
    raise Exception.Create('Artista e título excedem o limite da pesquisa.');
  Q := 'recording:"' + EscapeQuery(Trim(Title)) + '"';
  if Trim(Artist) <> '' then
    Q := Q + ' AND artist:"' + EscapeQuery(Trim(Artist)) + '"';
  Result := 'https://musicbrainz.org/ws/2/recording/?fmt=json&limit=20&query=' + EncodeURL(Q);
end;

function ReleasesURL(const RecordingID: string): string;
begin
  RequireID(RecordingID);
  Result := 'https://musicbrainz.org/ws/2/release?recording=' + RecordingID + '&inc=artist-credits&limit=100&fmt=json';
end;

function ReleaseURL(const ReleaseID: string): string;
begin
  RequireID(ReleaseID);
  Result := 'https://musicbrainz.org/ws/2/release/' + ReleaseID + '?inc=recordings+artist-credits&fmt=json';
end;

function CoverURL(const ReleaseID: string): string;
begin
  RequireID(ReleaseID);
  Result := 'https://coverartarchive.org/release/' + ReleaseID + '/front-500';
end;

function Field(D: TJSONData; const Name: string): TJSONData;
begin
  Result := nil;
  if Assigned(D) and (D.JSONType = jtObject) then
    Result := TJSONObject(D).Find(Name);
end;

function TextField(D: TJSONData; const Name: string): string;
var
  V: TJSONData;
begin
  Result := '';
  V := Field(D, Name);
  if Assigned(V) and (V.JSONType in [jtString, jtNumber]) then
    Result := V.AsString;
end;

function ArrayField(D: TJSONData; const Name: string): TJSONArray;
var
  V: TJSONData;
begin
  Result := nil;
  V := Field(D, Name);
  if Assigned(V) and (V.JSONType = jtArray) then
    Result := TJSONArray(V);
end;

function ArtistCredit(D: TJSONData): string;
var
  A: TJSONArray;
  I: Integer;
  Name: string;
begin
  Result := '';
  A := ArrayField(D, 'artist-credit');
  if A = nil then
    Exit;
  for I := 0 to A.Count - 1 do
  begin
    Name := TextField(A[I], 'name');
    if Name = '' then
      Name := TextField(Field(A[I], 'artist'), 'name');
    Result := Result + Name + TextField(A[I], 'joinphrase');
  end;
end;

function ReadRoot(const JSON: string): TJSONData;
begin
  if Length(JSON) > 4 * 1024 * 1024 then
    raise Exception.Create('Resposta do catálogo excede o limite.');
  Result := GetJSON(JSON);
  if Result.JSONType <> jtObject then
  begin
    Result.Free;
    raise Exception.Create('Resposta inesperada do catálogo.');
  end;
  if Field(Result, 'error') <> nil then
  begin
    Result.Free;
    raise Exception.Create('O catálogo retornou um erro.');
  end;
end;

function ParseRecordings(const JSON: string): TRecordings;
var
  Root, D: TJSONData;
  A: TJSONArray;
  I, N: Integer;
  R: TRecording;
begin
  Result := nil;
  Root := ReadRoot(JSON);
  try
    A := ArrayField(Root, 'recordings');
    if A = nil then
      raise Exception.Create('Resposta sem lista de gravações.');
    for I := 0 to A.Count - 1 do
    begin
      D := A[I];
      R := Default(TRecording);
      R.ID := TextField(D, 'id');
      R.Title := TextField(D, 'title');
      if not ValidMBID(R.ID) or (R.Title = '') then
        Continue;
      R.Artist := ArtistCredit(D);
      R.Comment := TextField(D, 'disambiguation');
      R.Score := StrToIntDef(TextField(D, 'score'), 0);
      if R.Score < 0 then
        R.Score := 0
      else if R.Score > 100 then
        R.Score := 100;
      N := Length(Result);
      SetLength(Result, N + 1);
      Result[N] := R;
      if Length(Result) >= 20 then
        Break;
    end;
  finally
    Root.Free;
  end;
end;

function ParseReleases(const JSON: string; out Total: Integer): TReleases;
var
  Root, D: TJSONData;
  A: TJSONArray;
  I, N: Integer;
  R: TRelease;
begin
  Result := nil;
  Total := 0;
  Root := ReadRoot(JSON);
  try
    A := ArrayField(Root, 'releases');
    if A = nil then
      raise Exception.Create('Resposta sem lista de edições.');
    Total := StrToIntDef(TextField(Root, 'release-count'), A.Count);
    for I := 0 to A.Count - 1 do
    begin
      D := A[I];
      R := Default(TRelease);
      R.ID := TextField(D, 'id');
      if not ValidMBID(R.ID) then
        Continue;
      R.Title := TextField(D, 'title');
      R.Artist := ArtistCredit(D);
      R.Date := TextField(D, 'date');
      R.Country := TextField(D, 'country');
      R.Status := TextField(D, 'status');
      R.Barcode := TextField(D, 'barcode');
      R.Comment := TextField(D, 'disambiguation');
      N := Length(Result);
      SetLength(Result, N + 1);
      Result[N] := R;
      if Length(Result) >= 100 then
        Break;
    end;
  finally
    Root.Free;
  end;
end;

function ParseReleaseMatch(const JSON, ReleaseID, RecordingID: string): TReleaseMatch;
var
  Root, Medium, Track, Rec: TJSONData;
  Media, Tracks: TJSONArray;
  I, J, YearNumber: Integer;
  DateStr: string;
begin
  RequireID(ReleaseID);
  RequireID(RecordingID);
  Result := Default(TReleaseMatch);
  Root := ReadRoot(JSON);
  try
    if not SameText(TextField(Root, 'id'), ReleaseID) then
      raise Exception.Create('A edição recebida não corresponde à escolhida.');

    Result.ReleaseID := ReleaseID;
    Result.RecordingID := RecordingID;
    Result.Album := TextField(Root, 'title');
    DateStr := Copy(TextField(Root, 'date'), 1, 4);
    if (Length(DateStr) = 4) and TryStrToInt(DateStr, YearNumber) and (YearNumber > 0) then
      Result.Year := DateStr;

    Media := ArrayField(Root, 'media');
    if Assigned(Media) then
    begin
      for I := 0 to Media.Count - 1 do
      begin
        Medium := Media[I];
        Tracks := ArrayField(Medium, 'tracks');
        if Tracks = nil then
          Continue;
        for J := 0 to Tracks.Count - 1 do
        begin
          Track := Tracks[J];
          Rec := Field(Track, 'recording');
          if not SameText(TextField(Rec, 'id'), RecordingID) then
            Continue;
          Inc(Result.MatchCount);
          Result.Title := TextField(Track, 'title');
          if Result.Title = '' then
            Result.Title := TextField(Rec, 'title');
          Result.Artist := ArtistCredit(Track);
          if Result.Artist = '' then
            Result.Artist := ArtistCredit(Rec);
          Result.Track := TextField(Track, 'number');
          if Result.Track = '' then
            Result.Track := TextField(Track, 'position');
          Result.Disc := TextField(Medium, 'position');
        end;
      end;
    end;

    if Result.MatchCount = 0 then
      raise Exception.Create('A gravação escolhida não foi encontrada nas faixas desta edição.');
    if Result.MatchCount > 1 then
    begin
      Result.Track := '';
      Result.Disc := '';
      Result.Title := '';
      Result.Artist := '';
      Result.Note := 'Gravação repetida nesta edição: faixa e disco precisam de escolha manual.';
    end;
  finally
    Root.Free;
  end;
end;

procedure ApplyCatalog(var Track: TTrack; const Recording: TRecording;
  const Edition: TReleaseMatch; Fields: TCatalogFields; CoverAvailable: Boolean);
begin
  RequireID(Recording.ID);
  if Edition.ReleaseID <> '' then
    RequireID(Edition.ReleaseID);
  if (Edition.ReleaseID <> '') and (not SameText(Edition.RecordingID, Recording.ID) or (Edition.MatchCount = 0)) then
    raise Exception.Create('Gravação e edição não correspondem.');
  if Fields = [] then
    Exit;

  if (cfTitle in Fields) and (Recording.Title <> '') then
  begin
    Track.SuggestedTitle := Recording.Title;
    Track.Origins[0] := 'Catálogo — escolha manual';
  end;
  if (cfArtist in Fields) and (Recording.Artist <> '') then
  begin
    Track.SuggestedArtist := Recording.Artist;
    Track.Origins[1] := 'Catálogo — escolha manual';
  end;
  if Edition.ReleaseID <> '' then
  begin
    if (cfAlbum in Fields) and (Edition.Album <> '') then
    begin
      Track.SuggestedAlbum := Edition.Album;
      Track.Origins[2] := 'Catálogo — escolha manual';
    end;
    if (cfTrack in Fields) and (Edition.Track <> '') then
    begin
      Track.SuggestedTrack := Edition.Track;
      Track.SuggestedDisc := Edition.Disc;
      Track.Origins[3] := 'Catálogo — escolha manual';
      Track.Origins[5] := 'Catálogo — escolha manual';
    end;
    if (cfYear in Fields) and (Edition.Year <> '') then
    begin
      Track.SuggestedYear := Edition.Year;
      Track.Origins[4] := 'Catálogo — escolha manual';
    end;
    if (cfCover in Fields) and CoverAvailable then
    begin
      Track.SuggestedCoverURL := CoverURL(Edition.ReleaseID);
      Track.Origins[6] := 'Catálogo — escolha manual';
    end;
  end;

  Track.RecordingID := Recording.ID;
  Track.ReleaseID := Edition.ReleaseID;
  Track.ManuallyEdited := True;
  Track.Evidence := 'MusicBrainz: escolha manual; relevância da busca ' +
                    IntToStr(Recording.Score) + '/100 (não é certeza de identificação).';
  if Edition.Note <> '' then
    Track.Evidence := Track.Evidence + ' ' + Edition.Note;
end;

end.
