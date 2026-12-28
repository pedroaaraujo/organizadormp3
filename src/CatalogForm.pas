unit CatalogForm;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, ExtCtrls, ComCtrls, Graphics,
  LibraryCore, MusicCatalog, CatalogClient;

type
  TCatalogAction = (caSearch, caReleases, caDetails, caCover);

  TCatalogForm = class(TForm)
    pnlQuery: TPanel;
    lblArtist: TLabel;
    edtArtist: TEdit;
    lblTitle: TLabel;
    edtTitle: TEdit;
    btnSearch: TButton;
    lblContact: TLabel;
    edtContact: TEdit;
    lblPrivacy: TLabel;
    pnlCenter: TPanel;
    pnlLeft: TPanel;
    gbRecordings: TGroupBox;
    lstRecordings: TListBox;
    pnlRecActions: TPanel;
    btnReleases: TButton;
    gbReleases: TGroupBox;
    lstReleases: TListBox;
    pnlRelActions: TPanel;
    btnDetails: TButton;
    splMiddle: TSplitter;
    pnlRight: TPanel;
    gbCover: TGroupBox;
    pnlCoverFrame: TPanel;
    imgCover: TImage;
    pnlCoverActions: TPanel;
    btnCover: TButton;
    gbInfo: TGroupBox;
    memInfo: TMemo;
    pnlBottom: TPanel;
    lblState: TLabel;
    pbBusy: TProgressBar;
    chkTitle: TCheckBox;
    chkArtist: TCheckBox;
    chkAlbum: TCheckBox;
    chkTrack: TCheckBox;
    chkYear: TCheckBox;
    chkCover: TCheckBox;
    btnUse: TButton;
    btnCancel: TButton;
    tmrPoll: TTimer;
    procedure btnSearchClick(Sender: TObject);
    procedure btnReleasesClick(Sender: TObject);
    procedure btnDetailsClick(Sender: TObject);
    procedure btnCoverClick(Sender: TObject);
    procedure lstRecordingsClick(Sender: TObject);
    procedure lstReleasesClick(Sender: TObject);
    procedure btnUseClick(Sender: TObject);
    procedure btnCancelClick(Sender: TObject);
    procedure tmrPollTimer(Sender: TObject);
  private
    FClient: TCatalogClient;
    FJob: TCatalogJob;
    FAction: TCatalogAction;
    FRecordings: TRecordings;
    FEditions: TReleases;
    FEdition: TReleaseMatch;
    FSource: TTrack;
    FResult: TTrack;
    FCoverAvailable: Boolean;
    FFromAudio: Boolean;
    FProposedCoverData: RawByteString;
    FCoverDescription: string;
    procedure StartJob(JobAction: TCatalogAction; const URL: string);
    procedure UpdateButtons;
    procedure ClearEdition;
    function SelectedRecording: Integer;
  public
    constructor CreateForTrack(AOwner: TComponent; const Track: TTrack;
      Client: TCatalogClient; const AContact: string);
    destructor Destroy; override;
    procedure UseAudioMatches(const Records: TRecordings);
    function Contact: string;
    property ProposedTrack: TTrack read FResult;
  end;

implementation

{$R *.lfm}

uses
  CoverValidation, CoverProcessor;

constructor TCatalogForm.CreateForTrack(AOwner: TComponent; const Track: TTrack;
  Client: TCatalogClient; const AContact: string);
begin
  inherited Create(AOwner);
  FSource := Track;
  FResult := Track;
  FClient := Client;
  edtArtist.Text := Track.SuggestedArtist;
  edtTitle.Text := Track.SuggestedTitle;
  edtContact.Text := AContact;
  memInfo.Lines.Text :=
    '1. Escolha a música na lista de cima. Os álbuns serão consultados.' + LineEnding +
    'A relevância (0 a 100) ordena os resultados do catálogo. Ela não garante correspondência exata.' + LineEnding +
    '2. Escolha um álbum na lista de baixo. Confira ano, país e faixa; depois use as informações na revisão.';
  UpdateButtons;
end;

destructor TCatalogForm.Destroy;
begin
  if Assigned(tmrPoll) then
    tmrPoll.Enabled := False;
  if Assigned(FJob) then
  begin
    FJob.Terminate;
    FJob.WaitFor;
    FreeAndNil(FJob);
  end;
  inherited Destroy;
end;

function TCatalogForm.Contact: string;
begin
  Result := Trim(edtContact.Text);
end;

function TCatalogForm.SelectedRecording: Integer;
begin
  Result := lstRecordings.ItemIndex;
  if (Result < 0) or (Result >= Length(FRecordings)) then
    Result := -1;
end;

procedure TCatalogForm.UpdateButtons;
var
  Busy, HasRecording, HasEdition: Boolean;
begin
  Busy := Assigned(FJob);
  HasRecording := SelectedRecording >= 0;
  HasEdition := FEdition.ReleaseID <> '';

  pbBusy.Visible := Busy;
  if Busy then
    pbBusy.Style := pbstMarquee
  else
    pbBusy.Style := pbstNormal;

  btnSearch.Enabled := not Busy;
  edtArtist.Enabled := not Busy;
  edtTitle.Enabled := not Busy;
  edtContact.Enabled := not Busy;
  lstRecordings.Enabled := not Busy;
  lstReleases.Enabled := not Busy;
  btnReleases.Enabled := not Busy and HasRecording;
  btnDetails.Enabled := not Busy and (lstReleases.ItemIndex >= 0);
  btnCover.Enabled := not Busy and HasEdition;
  btnUse.Enabled := not Busy and HasRecording;

  chkTitle.Enabled := btnUse.Enabled;
  chkArtist.Enabled := btnUse.Enabled;
  chkAlbum.Enabled := not Busy and HasEdition;
  chkTrack.Enabled := not Busy and HasEdition and (FEdition.MatchCount = 1);
  chkYear.Enabled := not Busy and HasEdition and (FEdition.Year <> '');
  chkCover.Enabled := not Busy and HasEdition and FCoverAvailable;

  if Busy then
    btnCancel.Caption := 'Cancelar consulta'
  else
    btnCancel.Caption := 'Fechar';
end;

procedure TCatalogForm.ClearEdition;
begin
  FEdition := Default(TReleaseMatch);
  FCoverAvailable := False;
  FProposedCoverData := '';
  FCoverDescription := '';
  chkCover.Checked := False;
  imgCover.Picture.Clear;
end;

procedure TCatalogForm.StartJob(JobAction: TCatalogAction; const URL: string);
begin
  if Assigned(FJob) then
    Exit;
  if not ValidContact(Contact) then
  begin
    lblState.Caption := 'Informe um e-mail ou URL HTTPS de contato da aplicação.';
    Exit;
  end;
  FAction := JobAction;
  FJob := TCatalogJob.Create(FClient, URL, Contact);
  FJob.Start;
  tmrPoll.Enabled := True;
  lblState.Caption := 'Consultando…';
  UpdateButtons;
end;

procedure TCatalogForm.btnSearchClick(Sender: TObject);
var
  URL: string;
begin
  try
    FFromAudio := False;
    URL := SearchURL(edtArtist.Text, edtTitle.Text);
    if not ValidContact(Contact) then
      raise Exception.Create('Informe um e-mail ou URL HTTPS de contato da aplicação.');
    FRecordings := nil;
    lstRecordings.Clear;
    FEditions := nil;
    lstReleases.Clear;
    ClearEdition;
    StartJob(caSearch, URL);
  except
    on E: Exception do
      lblState.Caption := E.Message;
  end;
end;

procedure TCatalogForm.lstRecordingsClick(Sender: TObject);
var
  I: Integer;
begin
  FEditions := nil;
  lstReleases.Clear;
  ClearEdition;
  I := SelectedRecording;
  if I >= 0 then
    memInfo.Lines.Text :=
      FRecordings[I].Title + LineEnding +
      FRecordings[I].Artist + LineEnding +
      FRecordings[I].Comment + LineEnding +
      'https://musicbrainz.org/recording/' + FRecordings[I].ID;
  UpdateButtons;
  if I >= 0 then
    btnReleasesClick(nil);
end;

procedure TCatalogForm.btnReleasesClick(Sender: TObject);
var
  I: Integer;
begin
  I := SelectedRecording;
  if I < 0 then
    Exit;
  FEditions := nil;
  lstReleases.Clear;
  ClearEdition;
  StartJob(caReleases, ReleasesURL(FRecordings[I].ID));
end;

procedure TCatalogForm.lstReleasesClick(Sender: TObject);
var
  I: Integer;
  R: TRelease;
begin
  ClearEdition;
  I := lstReleases.ItemIndex;
  if (I >= 0) and (I < Length(FEditions)) then
  begin
    R := FEditions[I];
    memInfo.Lines.Text :=
      R.Title + LineEnding + R.Artist + LineEnding +
      'Data: ' + R.Date + ' | País: ' + R.Country + ' | Status: ' + R.Status + LineEnding +
      'Código de barras: ' + R.Barcode + LineEnding + R.Comment + LineEnding +
      'https://musicbrainz.org/release/' + R.ID;
  end;
  UpdateButtons;
  if (I >= 0) and (I < Length(FEditions)) then
    btnDetailsClick(nil);
end;

procedure TCatalogForm.btnDetailsClick(Sender: TObject);
var
  I: Integer;
begin
  I := lstReleases.ItemIndex;
  if (I < 0) or (I >= Length(FEditions)) then
    Exit;
  ClearEdition;
  StartJob(caDetails, ReleaseURL(FEditions[I].ID));
end;

procedure TCatalogForm.btnCoverClick(Sender: TObject);
begin
  if FEdition.ReleaseID = '' then
    Exit;
  FCoverAvailable := False;
  chkCover.Checked := False;
  imgCover.Picture.Clear;
  StartJob(caCover, CoverURL(FEdition.ReleaseID));
end;

procedure TCatalogForm.btnCancelClick(Sender: TObject);
begin
  if Assigned(FJob) then
  begin
    FJob.Terminate;
    lblState.Caption := 'Cancelando…';
  end
  else
    ModalResult := mrCancel;
end;

procedure TCatalogForm.tmrPollTimer(Sender: TObject);
var
  Response: TCatalogResponse;
  Err: string;
  WasCancelled: Boolean;
  I, Total: Integer;
  Data: TMemoryStream;
begin
  if not Assigned(FJob) or not FJob.Done then
    Exit;
  tmrPoll.Enabled := False;
  FJob.WaitFor;
  Response := FJob.Response;
  Err := FJob.ErrorText;
  WasCancelled := FJob.Cancelled;
  FreeAndNil(FJob);
  try
    try
      if WasCancelled then
      begin
        lblState.Caption := 'Consulta cancelada. Você pode continuar a revisão local.';
        Exit;
      end;
      if Err <> '' then
        raise Exception.Create(Err);
      if (FAction = caCover) and (Response.Status = 404) then
      begin
        lblState.Caption := 'Não há capa frontal disponível para esta edição.';
        Exit;
      end;
      Err := HTTPProblem(Response.Status);
      if Err <> '' then
        raise Exception.Create(Err);

      case FAction of
        caSearch:
          begin
            FRecordings := ParseRecordings(Response.Body);
            for I := 0 to High(FRecordings) do
              lstRecordings.Items.Add(Format('[%d] %s — %s %s',
                [FRecordings[I].Score, FRecordings[I].Artist, FRecordings[I].Title, FRecordings[I].Comment]));
            lblState.Caption := Format('%d gravações encontradas (até 20). Escolha uma; a pontuação indica relevância da busca.',
              [Length(FRecordings)]);
            if Length(FRecordings) = 0 then
              lblState.Caption := 'Nenhuma correspondência. Ajuste a busca ou feche para continuar.';
          end;

        caReleases:
          begin
            FEditions := ParseReleases(Response.Body, Total);
            for I := 0 to High(FEditions) do
              lstReleases.Items.Add(FEditions[I].Title + ' | ' + FEditions[I].Date + ' | ' +
                FEditions[I].Country + ' | ' + FEditions[I].Status + ' | ' + FEditions[I].Comment);
            lblState.Caption := Format('%d de %d edições exibidas (limite de 100). Escolha a edição correspondente.',
              [Length(FEditions), Total]);
          end;

        caDetails:
          begin
            FEdition := ParseReleaseMatch(Response.Body, FEditions[lstReleases.ItemIndex].ID,
              FRecordings[SelectedRecording].ID);
            memInfo.Lines.Add('Álbum proposto: ' + FEdition.Album);
            memInfo.Lines.Add('Faixa: ' + FEdition.Track + ' | Disco: ' + FEdition.Disc + ' | Ano: ' + FEdition.Year);
            if FEdition.Note <> '' then
              memInfo.Lines.Add(FEdition.Note);
            lblState.Caption := 'Edição conferida. Selecione os campos e consulte a capa, se desejar.';
          end;

        caCover:
          begin
            Data := TMemoryStream.Create;
            try
              if not ValidCoverThumbnail(Response.Body) then
                raise Exception.Create('A resposta não é uma miniatura JPEG/PNG válida.');
              FProposedCoverData := NormalizeCover(Response.Body, FCoverDescription);
              Data.WriteBuffer(FProposedCoverData[1], Length(FProposedCoverData));
              Data.Position := 0;
              imgCover.Picture.LoadFromStream(Data);
              if (imgCover.Picture.Width = 0) or (imgCover.Picture.Height = 0) or
                 (imgCover.Picture.Width > 1600) or (imgCover.Picture.Height > 1600) then
              begin
                imgCover.Picture.Clear;
                raise Exception.Create('A imagem recebida não é uma miniatura válida.');
              end;
              FCoverAvailable := True;
              chkCover.Checked := True;
              lblState.Caption := FCoverDescription + '. A capa será gravada apenas na etapa Aplicar mudanças.';
            finally
              Data.Free;
            end;
          end;
      end;
    except
      on E: Exception do
        lblState.Caption := E.Message;
    end;
  finally
    UpdateButtons;
  end;
end;

procedure TCatalogForm.btnUseClick(Sender: TObject);
var
  Fields: TCatalogFields;
begin
  if SelectedRecording < 0 then
    Exit;
  Fields := [];
  if chkTitle.Checked and chkTitle.Enabled then Include(Fields, cfTitle);
  if chkArtist.Checked and chkArtist.Enabled then Include(Fields, cfArtist);
  if chkAlbum.Checked and chkAlbum.Enabled then Include(Fields, cfAlbum);
  if chkTrack.Checked and chkTrack.Enabled then Include(Fields, cfTrack);
  if chkYear.Checked and chkYear.Enabled then Include(Fields, cfYear);
  if chkCover.Checked and chkCover.Enabled then Include(Fields, cfCover);

  if Fields = [] then
  begin
    lblState.Caption := 'Marque pelo menos um campo para copiar.';
    Exit;
  end;

  FResult := FSource;
  ApplyCatalog(FResult, FRecordings[SelectedRecording], FEdition, Fields, FCoverAvailable);
  if (cfCover in Fields) and FCoverAvailable then
  begin
    FResult.ProposedCoverData := FProposedCoverData;
    FResult.CoverDescription := FCoverDescription;
    FResult.CoverSource := CoverURL(FEdition.ReleaseID);
  end;
  if FFromAudio then
    FResult.Evidence := 'AcoustID: candidato pelo áudio escolhido manualmente; confira versão e edição.';
  ModalResult := mrOK;
end;

procedure TCatalogForm.UseAudioMatches(const Records: TRecordings);
var
  I: Integer;
begin
  FFromAudio := True;
  FRecordings := Copy(Records, 0, Length(Records));
  lstRecordings.Clear;
  for I := 0 to High(Records) do
    lstRecordings.Items.Add(Format('[%d] %s — %s', [Records[I].Score, Records[I].Artist, Records[I].Title]));
  lblState.Caption := 'Candidatos pelo áudio. Confira a gravação e escolha a edição do álbum.';
  UpdateButtons;
end;

end.
