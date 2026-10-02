unit CatalogForm;
{$mode objfpc}{$H+}
interface
uses Classes, SysUtils, Forms, Controls, StdCtrls, ExtCtrls, Graphics,
  LibraryCore, MusicCatalog, CatalogClient;
type
  TCatalogAction = (caSearch, caReleases, caDetails, caCover);
  TCatalogForm = class(TForm)
  private
    FArtist, FTitle, FContact: TEdit;
    FSearch, FReleases, FDetailsButton, FCover, FUse, FCancel: TButton;
    FRecordList, FReleaseList: TListBox;
    FInfo: TMemo;
    FImage: TImage;
    FState: TLabel;
    FFields: array[0..5] of TCheckBox;
    FTimer: TTimer;
    FClient: TCatalogClient;
    FJob: TCatalogJob;
    FAction: TCatalogAction;
    FRecordings: TRecordings;
    FEditions: TReleases;
    FEdition: TReleaseMatch;
    FSource, FResult: TTrack;
    FCoverAvailable, FFromAudio: Boolean;
    FProposedCoverData: RawByteString;
    FCoverDescription: string;
    procedure Search(Sender: TObject);
    procedure FindReleases(Sender: TObject);
    procedure LoadEdition(Sender: TObject);
    procedure LoadCover(Sender: TObject);
    procedure RecordSelected(Sender: TObject);
    procedure EditionSelected(Sender: TObject);
    procedure CopyProposal(Sender: TObject);
    procedure Cancel(Sender: TObject);
    procedure Tick(Sender: TObject);
    procedure StartJob(JobAction: TCatalogAction; const URL: string);
    procedure UpdateButtons;
    procedure ClearEdition;
    function SelectedRecording: Integer;
  public
    constructor CreateForTrack(AOwner: TComponent; const Track: TTrack; Client: TCatalogClient; const Contact: string);
    destructor Destroy; override;
    procedure UseAudioMatches(const Records: TRecordings);
    function Contact: string;
    property ProposedTrack: TTrack read FResult;
  end;
implementation
uses CoverValidation, CoverProcessor;
constructor TCatalogForm.CreateForTrack(AOwner: TComponent; const Track: TTrack; Client: TCatalogClient; const Contact: string);
var QueryPanel, LeftPane, RightPane, BottomPane, ArtPanel, ChoicePanel: TPanel; L: TLabel; I: Integer;
const Labels: array[0..5] of string = ('Título','Artista','Álbum','Faixa e disco','Ano da edição','Capa consultada');
  function MakeButton(ParentPanel: TPanel; const Text: string; X,Y,W: Integer; Click: TNotifyEvent): TButton;
  begin
    Result := TButton.Create(Self); Result.Parent := ParentPanel;
    Result.SetBounds(X,Y,W,30); Result.Caption := Text; Result.OnClick := Click;
  end;
  function MakeEdit(const LabelText: string; X,Y,W: Integer): TEdit;
  var CaptionLabel: TLabel;
  begin
    CaptionLabel := TLabel.Create(Self); CaptionLabel.Parent := QueryPanel;
    CaptionLabel.SetBounds(X,Y,W,20); CaptionLabel.Caption := LabelText;
    Result := TEdit.Create(Self); Result.Parent := QueryPanel; Result.SetBounds(X,Y+21,W,28);
  end;
begin
  inherited CreateNew(AOwner,1); Caption := 'Encontrar informações para esta música';
  Width := 1120; Height := 790; Constraints.MinWidth := 1050; Constraints.MinHeight := 750;
  Position := poScreenCenter; FSource := Track; FResult := Track; FClient := Client;
  QueryPanel := TPanel.Create(Self); QueryPanel.Parent := Self; QueryPanel.Align := alTop; QueryPanel.Height := 146;
  FArtist := MakeEdit('Artista para pesquisar',12,5,300); FArtist.Text := Track.SuggestedArtist;
  FTitle := MakeEdit('Título para pesquisar',324,5,490); FTitle.Text := Track.SuggestedTitle;
  FSearch := MakeButton(QueryPanel,'Pesquisar',826,25,140,@Search);
  FContact := MakeEdit('Contato da aplicação (e-mail ou URL HTTPS; exigido pelo catálogo)',12,56,660); FContact.Text := Contact;
  L := TLabel.Create(Self); L.Parent := QueryPanel; L.SetBounds(12,114,1050,26);
  L.Caption := 'A busca envia artista, título e contato ao MusicBrainz. Áudio e caminhos locais não são enviados.';
  BottomPane := TPanel.Create(Self); BottomPane.Parent := Self; BottomPane.Align := alBottom; BottomPane.Height := 144;
  FState := TLabel.Create(Self); FState.Parent := BottomPane; FState.SetBounds(12,6,1060,34);
  FState.AutoSize := False; FState.WordWrap := True; FState.Caption := 'Pesquise e escolha uma gravação. Nenhuma proposta é aplicada automaticamente.';
  for I := 0 to 5 do begin
    FFields[I] := TCheckBox.Create(Self); FFields[I].Parent := BottomPane;
    FFields[I].SetBounds(12+I*165,48,165,25); FFields[I].Caption := Labels[I]; FFields[I].Checked := I<5;
  end;
  FUse := MakeButton(BottomPane,'Usar estas informações na revisão',12,93,380,@CopyProposal);
  FCancel := MakeButton(BottomPane,'Fechar',410,93,130,@Cancel);
  LeftPane := TPanel.Create(Self); LeftPane.Parent := Self; LeftPane.Align := alLeft; LeftPane.Width := 510;
  FRecordList := TListBox.Create(Self); FRecordList.Parent := LeftPane; FRecordList.Align := alTop; FRecordList.Height := 140;
  FRecordList.OnClick := @RecordSelected;
  ChoicePanel := TPanel.Create(Self); ChoicePanel.Parent := LeftPane; ChoicePanel.Align := alTop; ChoicePanel.Height := 46; ChoicePanel.Top := 140;
  FReleases := MakeButton(ChoicePanel,'Atualizar álbuns desta música',8,7,310,@FindReleases);
  ArtPanel := TPanel.Create(Self); ArtPanel.Parent := LeftPane; ArtPanel.Align := alBottom; ArtPanel.Height := 48;
  FDetailsButton := MakeButton(ArtPanel,'Atualizar detalhes do álbum',8,8,270,@LoadEdition);
  FReleaseList := TListBox.Create(Self); FReleaseList.Parent := LeftPane; FReleaseList.Align := alClient; FReleaseList.OnClick := @EditionSelected;
  RightPane := TPanel.Create(Self); RightPane.Parent := Self; RightPane.Align := alClient;
  ArtPanel := TPanel.Create(Self); ArtPanel.Parent := RightPane; ArtPanel.Align := alTop; ArtPanel.Height := 254;
  FImage := TImage.Create(Self); FImage.Parent := ArtPanel; FImage.Align := alClient;
  FImage.Proportional := True; FImage.Stretch := True; FImage.Center := True;
  FCover := MakeButton(ArtPanel,'Consultar capa desta edição',0,0,260,@LoadCover); FCover.Align := alBottom;
  FInfo := TMemo.Create(Self); FInfo.Parent := RightPane; FInfo.Align := alClient;
  FInfo.ReadOnly := True; FInfo.ScrollBars := ssAutoBoth;
  FInfo.Lines.Text := '1. Escolha a música na lista de cima. Os álbuns serão consultados.'+LineEnding+
    'A relevância (0 a 100) ordena os resultados do catálogo. Ela não garante que o áudio corresponda à gravação.'+LineEnding+
    '2. Escolha um álbum na lista de baixo. Confira ano, país e faixa; depois use as informações na revisão.';
  FTimer := TTimer.Create(Self); FTimer.Enabled := False; FTimer.Interval := 100; FTimer.OnTimer := @Tick;
  UpdateButtons;
end;
destructor TCatalogForm.Destroy;
begin
  if Assigned(FTimer) then FTimer.Enabled := False;
  if Assigned(FJob) then begin FJob.Terminate; FJob.WaitFor; FJob.Free; end;
  inherited Destroy;
end;
function TCatalogForm.Contact: string;
begin Result := Trim(FContact.Text); end;
function TCatalogForm.SelectedRecording: Integer;
begin
  Result := FRecordList.ItemIndex;
  if (Result<0) or (Result>=Length(FRecordings)) then Result := -1;
end;
procedure TCatalogForm.UpdateButtons;
var Busy, HasRecording, HasEdition: Boolean;
begin
  Busy := Assigned(FJob); HasRecording := SelectedRecording>=0; HasEdition := FEdition.ReleaseID<>'';
  FSearch.Enabled := not Busy; FArtist.Enabled := not Busy; FTitle.Enabled := not Busy; FContact.Enabled := not Busy;
  FRecordList.Enabled := not Busy; FReleaseList.Enabled := not Busy;
  FReleases.Enabled := not Busy and HasRecording;
  FDetailsButton.Enabled := not Busy and (FReleaseList.ItemIndex>=0);
  FCover.Enabled := not Busy and HasEdition;
  FUse.Enabled := not Busy and HasRecording;
  FFields[0].Enabled := FUse.Enabled; FFields[1].Enabled := FUse.Enabled;
  FFields[2].Enabled := not Busy and HasEdition;
  FFields[3].Enabled := not Busy and HasEdition and (FEdition.MatchCount=1);
  FFields[4].Enabled := not Busy and HasEdition and (FEdition.Year<>'');
  FFields[5].Enabled := not Busy and HasEdition and FCoverAvailable;
  if Busy then FCancel.Caption := 'Cancelar consulta' else FCancel.Caption := 'Fechar';
end;
procedure TCatalogForm.ClearEdition;
begin
  FEdition := Default(TReleaseMatch); FCoverAvailable := False; FProposedCoverData := ''; FCoverDescription := ''; FFields[5].Checked := False;
  FImage.Picture.Clear;
end;
procedure TCatalogForm.StartJob(JobAction: TCatalogAction; const URL: string);
begin
  if Assigned(FJob) then Exit;
  if not ValidContact(Contact) then begin FState.Caption := 'Informe um e-mail ou URL HTTPS de contato da aplicação.'; Exit; end;
  FAction := JobAction; FJob := TCatalogJob.Create(FClient,URL,Contact);
  FJob.Start; FTimer.Enabled := True; FState.Caption := 'Consultando…'; UpdateButtons;
end;
procedure TCatalogForm.Search(Sender: TObject);
var URL: string;
begin
  try
    FFromAudio := False; URL := SearchURL(FArtist.Text,FTitle.Text);
    if not ValidContact(Contact) then raise Exception.Create('Informe um e-mail ou URL HTTPS de contato da aplicação.');
    FRecordings := nil; FRecordList.Clear; FEditions := nil; FReleaseList.Clear; ClearEdition;
    StartJob(caSearch,URL);
  except on E: Exception do FState.Caption := E.Message; end;
end;
procedure TCatalogForm.RecordSelected(Sender: TObject);
var I: Integer;
begin
  FEditions := nil; FReleaseList.Clear; ClearEdition; I := SelectedRecording;
  if I>=0 then FInfo.Lines.Text := FRecordings[I].Title+LineEnding+FRecordings[I].Artist+LineEnding+
    FRecordings[I].Comment+LineEnding+'https://musicbrainz.org/recording/'+FRecordings[I].ID;
  UpdateButtons; if I>=0 then FindReleases(nil);
end;
procedure TCatalogForm.FindReleases(Sender: TObject);
var I: Integer;
begin
  I := SelectedRecording; if I<0 then Exit;
  FEditions := nil; FReleaseList.Clear; ClearEdition;
  StartJob(caReleases,ReleasesURL(FRecordings[I].ID));
end;
procedure TCatalogForm.EditionSelected(Sender: TObject);
var I: Integer; R: TRelease;
begin
  ClearEdition; I := FReleaseList.ItemIndex;
  if (I>=0) and (I<Length(FEditions)) then begin
    R := FEditions[I]; FInfo.Lines.Text := R.Title+LineEnding+R.Artist+LineEnding+
      'Data: '+R.Date+' | País: '+R.Country+' | Status: '+R.Status+LineEnding+
      'Código de barras: '+R.Barcode+LineEnding+R.Comment+LineEnding+
      'https://musicbrainz.org/release/'+R.ID+LineEnding+'Clique em Detalhar edição para conferir a faixa.';
  end;
  UpdateButtons; if (I>=0) and (I<Length(FEditions)) then LoadEdition(nil);
end;
procedure TCatalogForm.LoadEdition(Sender: TObject);
var I: Integer;
begin
  I := FReleaseList.ItemIndex; if (I<0) or (I>=Length(FEditions)) then Exit;
  ClearEdition; StartJob(caDetails,ReleaseURL(FEditions[I].ID));
end;
procedure TCatalogForm.LoadCover(Sender: TObject);
begin
  if FEdition.ReleaseID='' then Exit;
  FCoverAvailable := False; FFields[5].Checked := False; FImage.Picture.Clear;
  StartJob(caCover,CoverURL(FEdition.ReleaseID));
end;
procedure TCatalogForm.Cancel(Sender: TObject);
begin
  if Assigned(FJob) then begin FJob.Terminate; FState.Caption := 'Cancelando…'; end
  else ModalResult := mrCancel;
end;
procedure TCatalogForm.Tick(Sender: TObject);
var Response: TCatalogResponse; Err: string; WasCancelled: Boolean; I, Total: Integer; Data: TMemoryStream;
begin
  if not Assigned(FJob) or not FJob.Done then Exit;
  FTimer.Enabled := False; FJob.WaitFor; Response := FJob.Response;
  Err := FJob.ErrorText; WasCancelled := FJob.Cancelled; FreeAndNil(FJob);
  try
  try
    if WasCancelled then begin FState.Caption := 'Consulta cancelada. Você pode continuar a revisão local.'; Exit; end;
    if Err<>'' then raise Exception.Create(Err);
    if (FAction=caCover) and (Response.Status=404) then begin FState.Caption := 'Não há capa frontal disponível para esta edição.'; Exit; end;
    Err := HTTPProblem(Response.Status); if Err<>'' then raise Exception.Create(Err);
    case FAction of
      caSearch: begin
        FRecordings := ParseRecordings(Response.Body);
        for I := 0 to High(FRecordings) do FRecordList.Items.Add(Format('[%d] %s — %s %s',
          [FRecordings[I].Score,FRecordings[I].Artist,FRecordings[I].Title,FRecordings[I].Comment]));
        FState.Caption := Format('%d gravações encontradas (até 20). Escolha uma; a pontuação é relevância da busca.',[Length(FRecordings)]);
        if Length(FRecordings)=0 then FState.Caption := 'Nenhuma correspondência. Ajuste a busca ou feche para continuar a normalização local.';
      end;
      caReleases: begin
        FEditions := ParseReleases(Response.Body,Total);
        for I := 0 to High(FEditions) do FReleaseList.Items.Add(FEditions[I].Title+' | '+FEditions[I].Date+' | '+FEditions[I].Country+' | '+FEditions[I].Status+' | '+FEditions[I].Comment);
        FState.Caption := Format('%d de %d edições exibidas (limite de 100). Escolha o álbum e a edição que correspondem ao seu arquivo.',[Length(FEditions),Total]);
      end;
      caDetails: begin
        FEdition := ParseReleaseMatch(Response.Body,FEditions[FReleaseList.ItemIndex].ID,FRecordings[SelectedRecording].ID);
        FInfo.Lines.Add('Álbum proposto: '+FEdition.Album);
        FInfo.Lines.Add('Faixa: '+FEdition.Track+' | Disco: '+FEdition.Disc+' | Ano da edição: '+FEdition.Year);
        FInfo.Lines.Add(FEdition.Note); FState.Caption := 'Edição conferida. Selecione os campos e consulte a capa, se desejar.';
      end;
      caCover: begin
        Data := TMemoryStream.Create;
        try
          if not ValidCoverThumbnail(Response.Body) then raise Exception.Create('A resposta não é uma miniatura JPEG/PNG com dimensões permitidas.');
          Data.WriteBuffer(Response.Body[1],Length(Response.Body)); Data.Position := 0;
          FProposedCoverData := NormalizeCover(Response.Body,FCoverDescription);
          Data.Clear; Data.WriteBuffer(FProposedCoverData[1],Length(FProposedCoverData)); Data.Position := 0;
          FImage.Picture.LoadFromStream(Data);
          if (FImage.Picture.Width=0) or (FImage.Picture.Height=0) or (FImage.Picture.Width>1600) or (FImage.Picture.Height>1600) then begin
            FImage.Picture.Clear; raise Exception.Create('A imagem recebida não é uma miniatura válida.');
          end;
          FCoverAvailable := True;
          FState.Caption := FCoverDescription+'. Marque Capa consultada para incluí-la na proposta; a gravação será feita na etapa Aplicar mudanças.';
        finally Data.Free; end;
      end;
    end;
  except on E: Exception do FState.Caption := E.Message; end;
  finally UpdateButtons; end;
end;
procedure TCatalogForm.CopyProposal(Sender: TObject);
var Fields: TCatalogFields;
begin
  if SelectedRecording<0 then Exit;
  Fields := [];
  if FFields[0].Checked and FFields[0].Enabled then Include(Fields,cfTitle);
  if FFields[1].Checked and FFields[1].Enabled then Include(Fields,cfArtist);
  if FFields[2].Checked and FFields[2].Enabled then Include(Fields,cfAlbum);
  if FFields[3].Checked and FFields[3].Enabled then Include(Fields,cfTrack);
  if FFields[4].Checked and FFields[4].Enabled then Include(Fields,cfYear);
  if FFields[5].Checked and FFields[5].Enabled then Include(Fields,cfCover);
  if Fields=[] then begin FState.Caption := 'Marque pelo menos um campo para copiar.'; Exit; end;
  FResult := FSource;
  ApplyCatalog(FResult,FRecordings[SelectedRecording],FEdition,Fields,FCoverAvailable);
  if (cfCover in Fields) and FCoverAvailable then begin
    FResult.ProposedCoverData := FProposedCoverData; FResult.CoverDescription := FCoverDescription;
    FResult.CoverSource := CoverURL(FEdition.ReleaseID);
  end;
  if FFromAudio then FResult.Evidence := 'AcoustID: candidato pelo áudio escolhido manualmente; confira versão e edição.';
  ModalResult := mrOK;
end;
procedure TCatalogForm.UseAudioMatches(const Records: TRecordings);
var I: Integer;
begin
  FFromAudio := True; FRecordings := Copy(Records); FRecordList.Clear;
  for I := 0 to High(Records) do FRecordList.Items.Add(Format('[%d] %s — %s',[Records[I].Score,Records[I].Artist,Records[I].Title]));
  FState.Caption := 'Candidatos pelo áudio. Confira a gravação e escolha a edição do álbum. O índice de correspondência não é uma garantia.';
  UpdateButtons;
end;
end.
