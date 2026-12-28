unit ReviewWorkflow;

{$mode objfpc}{$H+}

interface

uses
  SysUtils, LibraryCore;

type
  TBatchFields = set of (bfArtist, bfAlbum, bfYear, bfCover);

function AlbumKey(const T: TTrack): string;
function NeedsReview(const T: TTrack): Boolean;
function MatchesFilter(const T: TTrack; const Search, Album: string; Filter: Integer): Boolean;
function CopyAlbumFields(const Source: TTrack; var Target: TTrack;
  Fields: TBatchFields; OnlyEmpty: Boolean): Boolean;
function FieldOrigin(const T: TTrack; Index: Integer; const Proposed: string): string;

implementation

function AlbumKey(const T: TTrack): string;
begin
  Result := ExtractFilePath(T.Path) + ' | ' + Trim(T.SuggestedAlbum);
  if Trim(T.SuggestedAlbum) = '' then
    Result := Result + 'Sem álbum';
end;

function NeedsReview(const T: TTrack): Boolean;
begin
  Result := (T.Conflict <> '') or
            (T.Note <> '') or
            (T.SourceHash = '') or
            (Trim(T.SuggestedArtist) = '') or
            (Trim(T.SuggestedTitle) = '') or
            (Pos('conferir', T.Origins[0]) > 0) or
            (Pos('conferir', T.Origins[1]) > 0);
end;

function MatchesFilter(const T: TTrack; const Search, Album: string; Filter: Integer): Boolean;
var
  Haystack: string;
begin
  if (Album <> '') and (AlbumKey(T) <> Album) then
    Exit(False);

  if Search <> '' then
  begin
    Haystack := LowerCase(
      T.Path + ' ' + T.Title + ' ' + T.Artist + ' ' + T.Album + ' ' +
      T.SuggestedArtist + ' ' + T.SuggestedTitle + ' ' + T.SuggestedAlbum
    );
    if Pos(LowerCase(Search), Haystack) = 0 then
      Exit(False);
  end;

  Result := True;
  case Filter of
    1: Result := NeedsReview(T);
    2: Result := T.Selected;
    3: Result := T.Conflict <> '';
    4: Result := not T.HasCover and (T.ProposedCoverData = '');
  end;
end;

function FieldOrigin(const T: TTrack; Index: Integer; const Proposed: string): string;
begin
  if Proposed = '' then
    Exit('Sem informação');
  Result := T.Origins[Index];
  if Result = '' then
    Result := 'Origem não registrada — conferir';
end;

function CopyAlbumFields(const Source: TTrack; var Target: TTrack;
  Fields: TBatchFields; OnlyEmpty: Boolean): Boolean;

  procedure CopyValue(const Value: string; var Dest: string; Index: Integer);
  begin
    if (Value = '') or (Value = Dest) or (OnlyEmpty and (Dest <> '')) then
      Exit;
    Dest := Value;
    Target.Origins[Index] := 'Revisão de álbum — escolha manual';
    Result := True;
  end;

begin
  Result := False;
  if bfArtist in Fields then
    CopyValue(Source.SuggestedArtist, Target.SuggestedArtist, 1);
  if bfAlbum in Fields then
    CopyValue(Source.SuggestedAlbum, Target.SuggestedAlbum, 2);
  if bfYear in Fields then
    CopyValue(Source.SuggestedYear, Target.SuggestedYear, 4);

  if (bfCover in Fields) and
     (Source.ProposedCoverData <> '') and
     (Source.ProposedCoverData <> Target.ProposedCoverData) and
     (not OnlyEmpty or (not Target.HasCover and (Target.ProposedCoverData = ''))) then
  begin
    Target.ProposedCoverData := Source.ProposedCoverData;
    Target.CoverSource := Source.CoverSource;
    Target.CoverDescription := Source.CoverDescription;
    Target.SuggestedCoverURL := Source.SuggestedCoverURL;
    Target.Origins[6] := 'Revisão de álbum — escolha manual';
    Result := True;
  end;

  if Result then
  begin
    Target.ManuallyEdited := True;
    Target.Evidence := 'Dados comuns revisados em lote';
  end;
end;

end.
