unit WorkflowDialogs;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils,
  LibraryCore, ReviewSession, CatalogClient, MusicCatalog;

function EditPreferences(Owner: TComponent; var P: TPreferences; OpenMcpTab: Boolean = False): Boolean;
function ReviewAlbum(Owner: TComponent; var Tracks: TTracks; SourceIndex: Integer): Boolean;
function IdentifyAudio(Owner: TComponent; Client: TCatalogClient; const Track: TTrack;
  const P: TPreferences; out Records: TRecordings): Boolean;

implementation

uses
  PreferencesForm, AlbumReviewForm, AudioIdentifyForm;

function EditPreferences(Owner: TComponent; var P: TPreferences; OpenMcpTab: Boolean = False): Boolean;
var
  Dlg: TPreferencesForm;
begin
  Dlg := TPreferencesForm.Create(Owner);
  try
    Result := Dlg.EditPrefs(P, OpenMcpTab);
  finally
    Dlg.Free;
  end;
end;

function ReviewAlbum(Owner: TComponent; var Tracks: TTracks; SourceIndex: Integer): Boolean;
var
  Dlg: TAlbumReviewForm;
begin
  Dlg := TAlbumReviewForm.Create(Owner);
  try
    Result := Dlg.ExecuteReview(Tracks, SourceIndex);
  finally
    Dlg.Free;
  end;
end;

function IdentifyAudio(Owner: TComponent; Client: TCatalogClient; const Track: TTrack;
  const P: TPreferences; out Records: TRecordings): Boolean;
var
  Dlg: TAudioIdentifyForm;
begin
  Dlg := TAudioIdentifyForm.Create(Owner);
  try
    Result := Dlg.ExecuteLookup(Client, Track, P, Records);
  finally
    Dlg.Free;
  end;
end;

end.
