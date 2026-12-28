unit AlbumReviewForm;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, ExtCtrls,
  LibraryCore, ReviewWorkflow;

type
  TAlbumReviewForm = class(TForm)
    pnlTop: TPanel;
    lblHeader: TLabel;
    chkArtist: TCheckBox;
    chkAlbum: TCheckBox;
    chkYear: TCheckBox;
    chkCover: TCheckBox;
    chkOnlyEmpty: TCheckBox;
    chkWholeFolder: TCheckBox;
    memPreview: TMemo;
    pnlBottom: TPanel;
    btnApply: TButton;
    btnCancel: TButton;
    lblSummary: TLabel;
    procedure OptionChanged(Sender: TObject);
  private
    FOriginal: TTracks;
    FProposed: TTracks;
    FSourceIndex: Integer;
    procedure RefreshPreview;
  public
    function ExecuteReview(var Tracks: TTracks; SourceIndex: Integer): Boolean;
  end;

implementation

{$R *.lfm}

procedure TAlbumReviewForm.OptionChanged(Sender: TObject);
begin
  RefreshPreview;
end;

procedure TAlbumReviewForm.RefreshPreview;
var
  Fields: TBatchFields;
  I, Count: Integer;
  Source, OldTrack: TTrack;
begin
  if (FSourceIndex < 0) or (FSourceIndex >= Length(FOriginal)) then
    Exit;

  Fields := [];
  if chkArtist.Checked then Include(Fields, bfArtist);
  if chkAlbum.Checked then Include(Fields, bfAlbum);
  if chkYear.Checked then Include(Fields, bfYear);
  if chkCover.Checked then Include(Fields, bfCover);

  FProposed := Copy(FOriginal, 0, Length(FOriginal));
  Source := FOriginal[FSourceIndex];
  Count := 0;

  memPreview.Lines.BeginUpdate;
  try
    memPreview.Clear;
    if chkWholeFolder.Checked then
      memPreview.Lines.Add('Escopo: músicas selecionadas da mesma pasta, inclusive álbuns diferentes.')
    else
      memPreview.Lines.Add('Escopo: somente músicas selecionadas da mesma pasta e do mesmo álbum proposto.');
    memPreview.Lines.Add('Referência: ' + ExtractFileName(Source.Path));
    memPreview.Lines.Add('');

    for I := 0 to High(FOriginal) do
    begin
      if (I = FSourceIndex) or not FOriginal[I].Selected then
        Continue;
      if (AlbumKey(FOriginal[I]) = AlbumKey(Source)) or
         (chkWholeFolder.Checked and (ExtractFilePath(FOriginal[I].Path) = ExtractFilePath(Source.Path))) then
      begin
        OldTrack := FOriginal[I];
        if CopyAlbumFields(Source, FProposed[I], Fields, chkOnlyEmpty.Checked) then
        begin
          Inc(Count);
          memPreview.Lines.Add(ExtractFileName(OldTrack.Path));
          if OldTrack.SuggestedArtist <> FProposed[I].SuggestedArtist then
            memPreview.Lines.Add('  Artista: ' + OldTrack.SuggestedArtist + ' → ' + FProposed[I].SuggestedArtist);
          if OldTrack.SuggestedAlbum <> FProposed[I].SuggestedAlbum then
            memPreview.Lines.Add('  Álbum: ' + OldTrack.SuggestedAlbum + ' → ' + FProposed[I].SuggestedAlbum);
          if OldTrack.SuggestedYear <> FProposed[I].SuggestedYear then
            memPreview.Lines.Add('  Ano: ' + OldTrack.SuggestedYear + ' → ' + FProposed[I].SuggestedYear);
          if OldTrack.ProposedCoverData <> FProposed[I].ProposedCoverData then
            memPreview.Lines.Add('  Capa: usar ' + Source.CoverDescription);
        end;
      end;
    end;

    btnApply.Enabled := Count > 0;
    btnApply.Caption := Format('Aplicar em %d proposta(s)', [Count]);
    if Count = 0 then
      memPreview.Lines.Add('Nenhuma mudança com estas opções. Selecione outras músicas ou desmarque "apenas campos vazios".');
  finally
    memPreview.Lines.EndUpdate;
  end;
end;

function TAlbumReviewForm.ExecuteReview(var Tracks: TTracks; SourceIndex: Integer): Boolean;
begin
  Result := False;
  if (SourceIndex < 0) or (SourceIndex >= Length(Tracks)) then
    Exit;

  FOriginal := Copy(Tracks, 0, Length(Tracks));
  FSourceIndex := SourceIndex;
  Caption := 'Revisar álbum a partir de ' + ExtractFileName(Tracks[SourceIndex].Path);
  RefreshPreview;
  Result := ShowModal = mrOK;
  if Result then
    Tracks := FProposed;
end;

end.
