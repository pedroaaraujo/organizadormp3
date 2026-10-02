unit MainForm;
{$mode objfpc}{$H+}
interface
uses Classes, SysUtils, Forms, Controls, StdCtrls, ExtCtrls, Grids, Dialogs,
  LibraryCore, LibraryScanner, LibraryReview, CatalogClient, ReviewSession, MusicCatalog;
type
  TLibraryForm = class(TForm)
  private
    FChoose, FCancel, FExport, FFolder, FAll, FNone, FIdentify, FApply, FUndo, FImportCover, FDiscardCover: TButton;
    FStatus, FSaveState: TLabel;
    FComparison: TStringGrid;
    FSearch: TEdit;
    FFilter, FAlbumFilter: TComboBox;
    FAdvanced: TPanel;
    FBatch, FAudio, FPreferencesButton, FPrevious, FNext: TButton;
    FSaveTimer, FRefreshTimer: TTimer;
    FPreferences: TPreferences;
    FVisible: array of Integer;
    FPage, FMatches: Integer;
    FDirty, FSessionBlocked: Boolean;
    FGrid: TStringGrid;
    FDetails: TMemo;
    FEditor: TPanel;
    FArtist, FTitle, FAlbum, FTrack, FYear, FDisc: TEdit;
    FSelected: TCheckBox;
    FTemplate: TComboBox;
    FTimer: TTimer;
    FWorker: TLibraryScanner;
    FTracks: TTracks;
    FCatalog: TCatalogClient;
    FContact, FRootPath, FLastHistory: string;
    FCurrent: Integer;
    FLoading: Boolean;
    FActiveTemplate, FScanNote: string;
    procedure ChooseFolder(Sender: TObject);
    procedure CancelScan(Sender: TObject);
    procedure Poll(Sender: TObject);
    procedure SelectTrack(Sender: TObject; ACol, ARow: Integer; var CanSelect: Boolean);
    procedure EditorChanged(Sender: TObject);
    procedure ApplyTemplate(Sender: TObject);
    procedure SelectAll(Sender: TObject);
    procedure UseFolder(Sender: TObject);
    procedure ExportPlan(Sender: TObject);
    procedure IdentifyTrack(Sender: TObject);
    procedure ApplyChanges(Sender: TObject);
    procedure UndoChanges(Sender: TObject);
    procedure ImportCover(Sender: TObject);
    procedure DiscardCover(Sender: TObject);
    procedure PreferencesClick(Sender: TObject);
    procedure BatchClick(Sender: TObject);
    procedure AudioClick(Sender: TObject);
    procedure AdvancedClick(Sender: TObject);
    procedure FilterChanged(Sender: TObject);
    procedure PageClick(Sender: TObject);
    procedure SaveTick(Sender: TObject);
    procedure RefreshTick(Sender: TObject);
    procedure CloseQueryHandler(Sender: TObject; var CanClose: Boolean);
    procedure ScheduleSave;
    procedure SaveWork;
    procedure UpdateAlbums;
    procedure UpdateComparison;
    procedure RefreshPlan;
    procedure LoadEditor;
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure AnalyzeFolder(const Folder: string);
    function IsScanning: Boolean;
  end;
var LibraryForm: TLibraryForm;
implementation
uses CatalogForm, OperationForm, CoverProcessor, CoverPreview, ReviewWorkflow, WorkflowDialogs;
constructor TLibraryForm.Create(AOwner: TComponent);
var Toolbar, Actions, Filters: TPanel; I: Integer; B: TButton; L: TLabel;
const Headers: array[0..7] of string = ('Usar','Música / arquivo','Artista atual','Título atual','Álbum','Nome após aplicar','Capa','O que conferir');
  function Button(ParentPanel: TPanel; const Text: string; X,Y,W: Integer; Handler: TNotifyEvent): TButton;
  begin
    Result := TButton.Create(Self); Result.Parent := ParentPanel; Result.SetBounds(X,Y,W,32);
    Result.Caption := Text; Result.OnClick := Handler;
  end;
  function EditField(const Text, ComponentName: string; X,Y,W: Integer): TEdit;
  var Lab: TLabel;
  begin
    Lab := TLabel.Create(Self); Lab.Parent := FEditor; Lab.SetBounds(X,Y,W,20); Lab.Caption := Text;
    Result := TEdit.Create(Self); Result.Name := ComponentName; Result.Parent := FEditor;
    Result.SetBounds(X,Y+22,W,28); Result.OnChange := @EditorChanged;
  end;
begin
  inherited CreateNew(AOwner,1);
  Caption := 'Organizador MP3'; Width := 1320; Height := 900;
  Constraints.MinWidth := 1180; Constraints.MinHeight := 800;
  Font.Size := 10; Position := poScreenCenter; FCurrent := -1; FActiveTemplate := DefaultTemplate;
  FPreferences.NameTemplate := DefaultTemplate; FPreferences.RetryCount := 1; FPreferences.ProxyPort := 8080;
  FCatalog := TCatalogClient.Create;
  Toolbar := TPanel.Create(Self); Toolbar.Parent := Self; Toolbar.Align := alTop; Toolbar.Height := 112; Toolbar.BevelOuter := bvNone;
  L := TLabel.Create(Self); L.Parent := Toolbar; L.SetBounds(18,12,600,26); L.Caption := 'Sua música, organizada com você'; L.Font.Size := 17;
  FSaveState := TLabel.Create(Self); FSaveState.Parent := Toolbar; FSaveState.SetBounds(18,44,850,22);
  FSaveState.Caption := 'Escolha uma pasta para começar. Você revisa antes de gravar.';
  FChoose := Button(Toolbar,'1. Adicionar pasta',18,72,190,@ChooseFolder);
  FIdentify := Button(Toolbar,'2. Buscar informações',220,72,205,@IdentifyTrack); FIdentify.Enabled := False;
  FApply := Button(Toolbar,'3. Revisar e aplicar',438,72,205,@ApplyChanges); FApply.Enabled := False;
  FCancel := Button(Toolbar,'Parar análise',656,72,145,@CancelScan); FCancel.Enabled := False;
  FPreferencesButton := Button(Toolbar,'Preferências',818,72,145,@PreferencesClick);
  FUndo := Button(Toolbar,'Desfazer…',976,72,145,@UndoChanges);
  FStatus := TLabel.Create(Self); FStatus.Parent := Self; FStatus.Align := alBottom; FStatus.Height := 26;
  FStatus.Caption := 'Nenhuma pasta carregada. Seus arquivos permanecem intactos até aplicar.';
  FAdvanced := TPanel.Create(Self); FAdvanced.Parent := Self; FAdvanced.Align := alTop; FAdvanced.Height := 50; FAdvanced.Top := 112;
  FTemplate := TComboBox.Create(Self); FTemplate.Name := 'NameTemplate'; FTemplate.Parent := FAdvanced; FTemplate.SetBounds(16,10,445,28);
  FTemplate.Items.Add(DefaultTemplate); FTemplate.Items.Add('{faixa:02} - {titulo}');
  FTemplate.Items.Add('{artista} - {faixa:02} - {titulo}'); FTemplate.Items.Add('{album} - {titulo}'); FTemplate.Items.Add('{titulo}'); FTemplate.Text := FActiveTemplate;
  FTemplate.Hint := 'Modelo de nome: {artista}, {titulo}, {album}, {faixa}, {faixa:02}. Sem extensão.'; FTemplate.ShowHint := True;
  B := Button(FAdvanced,'Atualizar nomes',474,8,160,@ApplyTemplate); B.Name := 'ApplyTemplate';
  FExport := Button(FAdvanced,'Exportar CSV',648,8,160,@ExportPlan); FExport.Enabled := False;
  FFolder := Button(FAdvanced,'Inferir artista da pasta',820,8,235,@UseFolder); FFolder.Enabled := False;
  FAdvanced.Visible := False;
  Filters := TPanel.Create(Self); Filters.Parent := Self; Filters.Align := alTop; Filters.Height := 70; Filters.Top := 170;
  L := TLabel.Create(Self); L.Parent := Filters; L.SetBounds(16,7,295,20); L.Caption := 'Buscar música, artista ou arquivo';
  L := TLabel.Create(Self); L.Parent := Filters; L.SetBounds(325,7,210,20); L.Caption := 'Mostrar';
  L := TLabel.Create(Self); L.Parent := Filters; L.SetBounds(549,7,380,20); L.Caption := 'Álbum / pasta';
  FSearch := TEdit.Create(Self); FSearch.Name := 'SearchLibrary'; FSearch.Parent := Filters; FSearch.SetBounds(16,32,295,28); FSearch.TextHint := 'Buscar música, artista ou arquivo'; FSearch.OnChange := @FilterChanged;
  FFilter := TComboBox.Create(Self); FFilter.Parent := Filters; FFilter.SetBounds(325,32,210,28); FFilter.Style := csDropDownList;
  FFilter.Items.Add('Todas as músicas'); FFilter.Items.Add('Precisam de revisão'); FFilter.Items.Add('Selecionadas'); FFilter.Items.Add('Conflitos de nome'); FFilter.Items.Add('Sem capa'); FFilter.ItemIndex := 0; FFilter.OnChange := @FilterChanged;
  FAlbumFilter := TComboBox.Create(Self); FAlbumFilter.Parent := Filters; FAlbumFilter.SetBounds(549,32,380,28); FAlbumFilter.Style := csDropDownList; FAlbumFilter.Items.Add('Todos os álbuns / pastas'); FAlbumFilter.ItemIndex := 0; FAlbumFilter.OnChange := @FilterChanged;
  B := Button(Filters,'Mais opções',945,29,175,@AdvancedClick);
  Actions := TPanel.Create(Self); Actions.Parent := Self; Actions.Align := alTop; Actions.Height := 50; Actions.Top := 230;
  FAll := Button(Actions,'Marcar página',16,8,145,@SelectAll); FAll.Enabled := False;
  FNone := Button(Actions,'Desmarcar página',171,8,165,@SelectAll); FNone.Enabled := False;
  FBatch := Button(Actions,'Revisar este álbum…',346,8,210,@BatchClick); FBatch.Enabled := False;
  FAudio := Button(Actions,'Identificar pelo áudio…',566,8,225,@AudioClick); FAudio.Enabled := False;
  FPrevious := Button(Actions,'← Página',805,8,135,@PageClick);
  FNext := Button(Actions,'Página →',951,8,135,@PageClick); FNext.Name := 'NextPage'; FPrevious.Name := 'PreviousPage'; FNone.Name := 'UnselectPage';
  FComparison := TStringGrid.Create(Self); FComparison.Name := 'ComparisonGrid'; FComparison.Parent := Self; FComparison.Align := alBottom; FComparison.Height := 228;
  FComparison.ColCount := 4; FComparison.RowCount := 8; FComparison.FixedCols := 0; FComparison.Options := [goFixedVertLine,goFixedHorzLine,goRowSelect,goColSizing];
  FComparison.Cells[0,0] := 'Campo'; FComparison.Cells[1,0] := 'Como está'; FComparison.Cells[2,0] := 'Como ficará'; FComparison.Cells[3,0] := 'Por que sugerimos / o que conferir';
  FComparison.ColWidths[0] := 90; FComparison.ColWidths[1] := 265; FComparison.ColWidths[2] := 310; FComparison.ColWidths[3] := 480;
  FDetails := TMemo.Create(Self); FDetails.Parent := Self; FDetails.Visible := False;
  FEditor := TPanel.Create(Self); FEditor.Parent := Self; FEditor.Align := alRight; FEditor.Width := 350;
  FSelected := TCheckBox.Create(Self); FSelected.Name := 'ReviewSelected'; FSelected.Parent := FEditor;
  FSelected.SetBounds(14,10,322,25); FSelected.Caption := 'Incluir nas alterações'; FSelected.OnChange := @EditorChanged;
  FTitle := EditField('Título proposto','ProposedTitle',14,42,320);
  FArtist := EditField('Artista proposto','ProposedArtist',14,100,320);
  FAlbum := EditField('Álbum proposto','ProposedAlbum',14,158,320);
  FTrack := EditField('Faixa','ProposedTrack',14,216,96); FDisc := EditField('Disco','ProposedDisc',124,216,96); FYear := EditField('Ano','ProposedYear',234,216,100);
  FImportCover := Button(FEditor,'Escolher capa…',14,282,155,@ImportCover); FImportCover.Enabled := False;
  FDiscardCover := Button(FEditor,'Retirar proposta',181,282,155,@DiscardCover); FDiscardCover.Enabled := False;
  L := TLabel.Create(Self); L.Parent := FEditor; L.SetBounds(14,330,320,66); L.AutoSize := False; L.WordWrap := True;
  L.Caption := 'Edite a proposta e compare abaixo. Campos vazios preservam a tag original. Aplicar abre uma última revisão com backup.';
  FEditor.Enabled := False;
  FGrid := TStringGrid.Create(Self); FGrid.Name := 'LibraryGrid'; FGrid.Parent := Self; FGrid.Align := alClient;
  FGrid.ColCount := 8; FGrid.RowCount := 2; FGrid.FixedCols := 0;
  FGrid.Options := [goFixedVertLine,goFixedHorzLine,goRowSelect,goColSizing]; FGrid.OnSelectCell := @SelectTrack;
  for I := 0 to 7 do begin FGrid.Cells[I,0] := Headers[I]; FGrid.ColWidths[I] := 170; end;
  FGrid.ColWidths[0] := 46; FGrid.ColWidths[1] := 205; FGrid.ColWidths[2] := 0; FGrid.ColWidths[3] := 0; FGrid.ColWidths[4] := 125; FGrid.ColWidths[5] := 210; FGrid.ColWidths[6] := 90; FGrid.ColWidths[7] := 160;
  FTimer := TTimer.Create(Self); FTimer.Enabled := False; FTimer.Interval := 150; FTimer.OnTimer := @Poll;
  FSaveTimer := TTimer.Create(Self); FSaveTimer.Enabled := False; FSaveTimer.Interval := 1400; FSaveTimer.OnTimer := @SaveTick;
  FRefreshTimer := TTimer.Create(Self); FRefreshTimer.Enabled := False; FRefreshTimer.Interval := 300; FRefreshTimer.OnTimer := @RefreshTick;
  OnCloseQuery := @CloseQueryHandler;
  if FileExists(SessionPath) then begin
    try
      LoadSession(SessionPath,FTracks,FPreferences);
      FContact := FPreferences.Contact; FRootPath := FPreferences.Root; FLastHistory := FPreferences.History;
      FActiveTemplate := FPreferences.NameTemplate; FTemplate.Text := FActiveTemplate;
      if Length(FTracks)>0 then FCurrent := 0;
      FSaveState.Caption := 'Revisão retomada. Os arquivos serão conferidos novamente antes de gravar.';
    except on E: Exception do begin FPreferences := Default(TPreferences); FPreferences.ProxyPort := 8080; FPreferences.RetryCount := 1; FPreferences.NameTemplate := DefaultTemplate; FSessionBlocked := True; FSaveState.Caption := 'Não foi possível retomar: '+E.Message+' Use Exportar CSV para guardar novas propostas.'; end; end;
  end;
  FCatalog.RetryCount := FPreferences.RetryCount;
  FCatalog.ConfigureProxy(FPreferences.ProxyHost,FPreferences.ProxyPort);
  for I := 0 to High(FTracks) do if not FileExists(FTracks[I].Path) then FTracks[I].Note := 'Arquivo da sessão não encontrado; confira a pasta.';
  UpdateAlbums; RefreshPlan; LoadEditor;
end;
destructor TLibraryForm.Destroy;
begin
  if Assigned(FTimer) then FTimer.Enabled := False;
  if Assigned(FWorker) then begin FWorker.Terminate; FWorker.WaitFor; FWorker.Free; end;
  if Assigned(FSaveTimer) then FSaveTimer.Enabled := False;
  if Assigned(FRefreshTimer) then FRefreshTimer.Enabled := False;
  FCatalog.Free;
  inherited Destroy;
end;
procedure TLibraryForm.ChooseFolder(Sender: TObject);
var Folder: string;
begin
  if (Length(FTracks)>0) and
    (MessageDlg('Nova análise','A nova pasta substituirá a revisão atual. Exporte o CSV se precisar guardar também esta revisão. Continuar?',mtConfirmation,[mbYes,mbNo],0)<>mrYes) then Exit;
  Folder := '';
  if not SelectDirectory('Selecionar biblioteca MP3','',Folder) then Exit;
  AnalyzeFolder(Folder);
end;
function TLibraryForm.IsScanning: Boolean;
begin Result := Assigned(FWorker); end;
procedure TLibraryForm.AnalyzeFolder(const Folder: string);
begin
  if IsScanning then raise Exception.Create('Aguarde ou cancele a análise atual.');
  if FDirty then try SaveWork; except on E: Exception do begin ShowMessage('Não foi possível guardar a revisão atual: '+E.Message); Exit; end; end;
  FSaveTimer.Enabled := False; FRefreshTimer.Enabled := False;
  FPage := 0; FSearch.Text := ''; FFilter.ItemIndex := 0;
  FRootPath := ExpandFileName(Folder);
  FTracks := nil; FCurrent := -1; FGrid.RowCount := 2; FGrid.Rows[1].Clear; FDetails.Clear;
  FEditor.Enabled := False; FExport.Enabled := False; FIdentify.Enabled := False; FApply.Enabled := False; FUndo.Enabled := False; FFolder.Enabled := False;
  FImportCover.Enabled := False; FDiscardCover.Enabled := False; FBatch.Enabled := False; FAudio.Enabled := False;
  FSearch.Enabled := False; FFilter.Enabled := False; FAlbumFilter.Enabled := False; FPrevious.Enabled := False; FNext.Enabled := False;
  FAll.Enabled := False; FNone.Enabled := False; FScanNote := '';
  FWorker := TLibraryScanner.Create(Folder);
  FChoose.Enabled := False; FPreferencesButton.Enabled := False; FCancel.Enabled := True;
  FStatus.Caption := 'Analisando: '+Folder; FWorker.Start; FTimer.Enabled := True;
end;
procedure TLibraryForm.CancelScan(Sender: TObject);
begin
  if Assigned(FWorker) then FWorker.Terminate;
  FCancel.Enabled := False; FStatus.Caption := 'Cancelando análise…';
end;
procedure TLibraryForm.Poll(Sender: TObject);
var WasCancelled: Boolean; WarningsText: string;
begin
  if not Assigned(FWorker) then Exit;
  if not FWorker.Done then begin
    if FCancel.Enabled then FStatus.Caption := Format('Analisando… %d MP3 encontrados.',[FWorker.Found]);
    Exit;
  end;
  FTimer.Enabled := False; FWorker.WaitFor; WasCancelled := not FCancel.Enabled;
  FTracks := FWorker.Tracks;
  if WasCancelled then FScanNote := 'Análise cancelada. ';
  if FWorker.ScanError<>'' then FScanNote := 'Análise incompleta: '+FWorker.ScanError+'. ';
  WarningsText := FWorker.Warnings.Text;
  if WarningsText<>'' then FScanNote := FScanNote+IntToStr(FWorker.Warnings.Count)+' avisos de pastas. ';
  FreeAndNil(FWorker); FUndo.Enabled := True; FPreferencesButton.Enabled := True; FChoose.Enabled := True; FCancel.Enabled := False;
  if Length(FTracks)>0 then FCurrent := 0;
  FSearch.Enabled := True; FFilter.Enabled := True; FAlbumFilter.Enabled := True;
  UpdateAlbums; RefreshPlan; LoadEditor; ScheduleSave;
  if WarningsText<>'' then ShowMessage('Avisos da análise:'+LineEnding+WarningsText);
end;
procedure TLibraryForm.RefreshPlan;
var I,J,R,SelectedCount,ConflictCount,Start: Integer; T: TTrack; Album: string;
begin
  if IsScanning then Exit;
  ValidatePlan(FTracks,FActiveTemplate); Album := '';
  if FAlbumFilter.ItemIndex>0 then Album := FAlbumFilter.Text;
  FLoading := True; FGrid.BeginUpdate;
  try
    SetLength(FVisible,Length(FTracks)); FMatches := 0; SelectedCount := 0; ConflictCount := 0;
    for I := 0 to High(FTracks) do begin
      if FTracks[I].Selected then begin Inc(SelectedCount); if FTracks[I].Conflict<>'' then Inc(ConflictCount); end;
      if MatchesFilter(FTracks[I],Trim(FSearch.Text),Album,FFilter.ItemIndex) then begin FVisible[FMatches] := I; Inc(FMatches); end;
    end;
    SetLength(FVisible,FMatches);
    if FPage*200>=FMatches then FPage := 0;
    Start := FPage*200; R := FMatches-Start; if R>200 then R := 200;
    FGrid.RowCount := R+1; if R=0 then begin FGrid.RowCount := 2; FGrid.Rows[1].Clear; end;
    J := -1;
    for I := 0 to R-1 do begin
      T := FTracks[FVisible[Start+I]];
      if T.Selected then FGrid.Cells[0,I+1] := 'Sim' else FGrid.Cells[0,I+1] := 'Não';
      FGrid.Cells[1,I+1] := ExtractFileName(T.Path); FGrid.Cells[2,I+1] := T.Artist; FGrid.Cells[3,I+1] := T.Title;
      FGrid.Cells[4,I+1] := T.SuggestedAlbum; FGrid.Cells[5,I+1] := T.SuggestedName;
      if T.HasCover then FGrid.Cells[6,I+1] := 'Com capa' else FGrid.Cells[6,I+1] := 'Sem capa';
      if T.ProposedCoverData<>'' then FGrid.Cells[6,I+1] := 'Nova capa';
      FGrid.Cells[7,I+1] := T.Conflict;
      if T.Note<>'' then FGrid.Cells[7,I+1] := Trim(FGrid.Cells[7,I+1]+' '+T.Note);
      if (FGrid.Cells[7,I+1]='') and NeedsReview(T) then FGrid.Cells[7,I+1] := 'Conferir dados sugeridos';
      if FVisible[Start+I]=FCurrent then J := I;
    end;
    if (J<0) and (R>0) then begin J := 0; FCurrent := FVisible[Start]; end;
    if R=0 then FCurrent := -1;
    if J>=0 then FGrid.Row := J+1;
    FStatus.Caption := FScanNote+Format('%d músicas • %d selecionadas na biblioteca • %d conflitos • %d neste filtro • página %d/%d',
      [Length(FTracks),SelectedCount,ConflictCount,FMatches,FPage+1,(FMatches+199) div 200]);
    if Length(FTracks)=0 then FStatus.Caption := 'Adicione uma pasta para ver suas músicas e as sugestões.';
    FPrevious.Enabled := FPage>0; FNext.Enabled := (FPage+1)*200<FMatches;
    FIdentify.Enabled := FCurrent>=0; FAudio.Enabled := FCurrent>=0; FBatch.Enabled := FCurrent>=0;
    FApply.Enabled := SelectedCount>0; FExport.Enabled := Length(FTracks)>0; FFolder.Enabled := FCurrent>=0;
    FAll.Enabled := R>0; FNone.Enabled := R>0;
  finally FGrid.EndUpdate; FLoading := False; end;
end;
procedure TLibraryForm.LoadEditor;
var T: TTrack;
begin
  FEditor.Enabled := (FCurrent>=0) and (FCurrent<Length(FTracks));
  if not FEditor.Enabled then begin UpdateComparison; Exit; end;
  T := FTracks[FCurrent]; FLoading := True;
  FImportCover.Enabled := True; FDiscardCover.Enabled := (T.ProposedCoverData<>'') or (T.SuggestedCoverURL<>'');
  try
    FSelected.Checked := T.Selected; FArtist.Text := T.SuggestedArtist;
    FTitle.Text := T.SuggestedTitle; FAlbum.Text := T.SuggestedAlbum; FTrack.Text := T.SuggestedTrack;
    FYear.Text := T.SuggestedYear; FDisc.Text := T.SuggestedDisc;
    FDetails.Lines.Text := T.Path+LineEnding+
      'Nome proposto: '+T.SuggestedName+LineEnding+
      'Origem: '+T.Evidence+LineEnding+
      'Capa proposta: '+T.CoverDescription+' | '+T.CoverSource+LineEnding+
      FolderSummary(FTracks,ExtractFilePath(T.Path))+LineEnding+
      'Conflitos: '+T.Conflict+LineEnding+'Leitura: '+T.Note;
  finally FLoading := False; end;
  UpdateComparison;
end;
procedure TLibraryForm.SelectTrack(Sender: TObject; ACol, ARow: Integer; var CanSelect: Boolean);
begin
  if FLoading or (ARow<1) or (FPage*200+ARow>Length(FVisible)) then Exit;
  FCurrent := FVisible[FPage*200+ARow-1]; LoadEditor;
end;
procedure TLibraryForm.EditorChanged(Sender: TObject);
begin
  if FLoading or (FCurrent<0) or (FCurrent>=Length(FTracks)) then Exit;
  FTracks[FCurrent].Selected := FSelected.Checked;
  if Sender<>FSelected then begin
    FTracks[FCurrent].SuggestedArtist := FArtist.Text;
    FTracks[FCurrent].SuggestedTitle := FTitle.Text;
    FTracks[FCurrent].SuggestedAlbum := FAlbum.Text;
    FTracks[FCurrent].SuggestedTrack := FTrack.Text;
    FTracks[FCurrent].SuggestedYear := FYear.Text;
    FTracks[FCurrent].SuggestedDisc := FDisc.Text;
    if Sender=FTitle then FTracks[FCurrent].Origins[0] := 'Editado por você';
    if Sender=FArtist then FTracks[FCurrent].Origins[1] := 'Editado por você';
    if Sender=FAlbum then FTracks[FCurrent].Origins[2] := 'Editado por você';
    if Sender=FTrack then FTracks[FCurrent].Origins[3] := 'Editado por você';
    if Sender=FYear then FTracks[FCurrent].Origins[4] := 'Editado por você';
    if Sender=FDisc then FTracks[FCurrent].Origins[5] := 'Editado por você';
    FTracks[FCurrent].ManuallyEdited := True;
    FTracks[FCurrent].Evidence := 'Proposta editada manualmente';
  end;
  FRefreshTimer.Enabled := False; FRefreshTimer.Enabled := True; UpdateComparison; ScheduleSave;
  { Do not reload edits while typing, so the caret remains in place. }
  FDetails.Lines.Text := FTracks[FCurrent].Path+LineEnding+
    'Nome proposto: '+FTracks[FCurrent].SuggestedName+LineEnding+
    'Origem: '+FTracks[FCurrent].Evidence+LineEnding+
    'Conflitos: '+FTracks[FCurrent].Conflict+LineEnding+'Leitura: '+FTracks[FCurrent].Note;
end;
procedure TLibraryForm.ApplyTemplate(Sender: TObject);
var Problem: string;
begin
  Problem := ValidateTemplate(FTemplate.Text);
  if Problem<>'' then begin ShowMessage(Problem); Exit; end;
  FActiveTemplate := Trim(FTemplate.Text); ScheduleSave;
  if not Assigned(FWorker) then begin RefreshPlan; LoadEditor; end;
end;
procedure TLibraryForm.SelectAll(Sender: TObject);
var I,Last: Integer;
begin
  Last := FPage*200+199; if Last>=Length(FVisible) then Last := High(FVisible);
  for I := FPage*200 to Last do FTracks[FVisible[I]].Selected := Sender=FAll;
  RefreshPlan; LoadEditor; ScheduleSave;
end;
procedure TLibraryForm.UseFolder(Sender: TObject);
var Count: Integer;
begin
  if FCurrent<0 then Exit;
  Count := SuggestFolderArtist(FTracks,ExtractFilePath(FTracks[FCurrent].Path));
  RefreshPlan; LoadEditor; ScheduleSave;
  ShowMessage(Format('%d propostas receberam um artista. São necessárias pelo menos três tags existentes concordantes na mesma pasta. Campos preenchidos ou editados manualmente são preservados.',[Count]));
end;
procedure TLibraryForm.ExportPlan(Sender: TObject);
var Dialog: TSaveDialog;
begin
  if Trim(FTemplate.Text)<>FActiveTemplate then begin
    ShowMessage('Atualize o modelo antes de exportar ou restaure o modelo ativo: '+FActiveTemplate); Exit;
  end;
  RefreshPlan;
  Dialog := TSaveDialog.Create(Self);
  try
    Dialog.Title := 'Exportar revisão (inclui propostas e conflitos)';
    Dialog.Filter := 'Revisão CSV UTF-8|*.csv'; Dialog.DefaultExt := 'csv'; Dialog.FileName := 'revisao-mp3.csv';
    Dialog.Options := Dialog.Options+[ofOverwritePrompt];
    if Dialog.Execute then begin
      try ExportReview(FTracks,Dialog.FileName); ShowMessage('Revisão exportada. Nenhum MP3 foi alterado.');
      except on E: Exception do ShowMessage('Não foi possível exportar: '+E.Message); end;
    end;
  finally Dialog.Free; end;
end;
procedure TLibraryForm.IdentifyTrack(Sender: TObject);
var Dialog: TCatalogForm;
begin
  if (FCurrent<0) or IsScanning then Exit;
  Dialog := TCatalogForm.CreateForTrack(Self,FTracks[FCurrent],FCatalog,FContact);
  try
    if Dialog.ShowModal=mrOK then begin
      FTracks[FCurrent] := Dialog.ProposedTrack; RefreshPlan; LoadEditor;
    end;
    FContact := Dialog.Contact; FPreferences.Contact := FContact; UpdateAlbums; ScheduleSave;
  finally Dialog.Free; end;
end;
procedure TLibraryForm.ApplyChanges(Sender: TObject);
var Dialog: TOperationForm;
begin
  if IsScanning then Exit;
  if Trim(FTemplate.Text)<>FActiveTemplate then begin ShowMessage('Atualize o modelo de nome antes de aplicar.'); Exit; end;
  RefreshPlan;
  Dialog := TOperationForm.CreateApply(Self,FTracks,FRootPath,FActiveTemplate);
  try
    Dialog.ShowModal; Dialog.UpdateTracks(FTracks);
    if Dialog.HistoryPath<>'' then FLastHistory := Dialog.HistoryPath;
  finally Dialog.Free; end;
  UpdateAlbums; RefreshPlan; LoadEditor; ScheduleSave;
end;
procedure TLibraryForm.UndoChanges(Sender: TObject);
var Picker: TOpenDialog; Dialog: TOperationForm;
begin
  if IsScanning then Exit;
  Picker := TOpenDialog.Create(Self);
  try
    Picker.Title := 'Escolher histórico para restaurar'; Picker.Filter := 'Histórico da operação|operation.json';
    Picker.FileName := FLastHistory;
    if Picker.Execute then begin
      try
        Dialog := TOperationForm.CreateUndo(Self,Picker.FileName);
        try Dialog.ShowModal; Dialog.UpdateTracks(FTracks); FLastHistory := Picker.FileName; finally Dialog.Free; end;
        UpdateAlbums; RefreshPlan; LoadEditor; ScheduleSave;
      except on E: Exception do ShowMessage('Não foi possível abrir o histórico: '+E.Message); end;
    end;
  finally Picker.Free; end;
end;
procedure TLibraryForm.ImportCover(Sender: TObject);
var Picker: TOpenDialog; Data: RawByteString; Description: string;
begin
  if (FCurrent<0) or IsScanning then Exit;
  Picker := TOpenDialog.Create(Self);
  try
    Picker.Title := 'Importar capa JPEG ou PNG'; Picker.Filter := 'Imagens JPEG e PNG|*.jpg;*.jpeg;*.png';
    if Picker.Execute then begin
      try
        Data := LoadCoverFile(Picker.FileName,Description);
        if ConfirmCover(Self,Data,Description) then begin
          FTracks[FCurrent].ProposedCoverData := Data; FTracks[FCurrent].CoverDescription := Description;
          FTracks[FCurrent].Origins[6] := 'Imagem escolhida por você';
          FTracks[FCurrent].CoverSource := Picker.FileName; FTracks[FCurrent].SuggestedCoverURL := '';
          RefreshPlan; LoadEditor; ScheduleSave;
        end;
      except on E: Exception do ShowMessage('Não foi possível preparar a capa: '+E.Message); end;
    end;
  finally Picker.Free; end;
end;
procedure TLibraryForm.DiscardCover(Sender: TObject);
begin
  if (FCurrent<0) or IsScanning then Exit;
  FTracks[FCurrent].ProposedCoverData := ''; FTracks[FCurrent].CoverDescription := '';
  FTracks[FCurrent].CoverSource := ''; FTracks[FCurrent].SuggestedCoverURL := '';
  FTracks[FCurrent].Origins[6] := 'Capa existente'; RefreshPlan; LoadEditor; ScheduleSave;
end;
procedure TLibraryForm.PreferencesClick(Sender: TObject);
begin
  FPreferences.Contact := FContact;
  if EditPreferences(Self,FPreferences) then begin FContact := FPreferences.Contact; FCatalog.RetryCount := FPreferences.RetryCount; FCatalog.ConfigureProxy(FPreferences.ProxyHost,FPreferences.ProxyPort); ScheduleSave; end;
end;
procedure TLibraryForm.BatchClick(Sender: TObject);
begin
  if (FCurrent<0) or IsScanning then Exit;
  if ReviewAlbum(Self,FTracks,FCurrent) then begin UpdateAlbums; RefreshPlan; LoadEditor; ScheduleSave; end;
end;
procedure TLibraryForm.AudioClick(Sender: TObject);
var Records: TRecordings; Dialog: TCatalogForm;
begin
  if (FCurrent<0) or IsScanning then Exit;
  FPreferences.Contact := FContact;
  if (FPreferences.AcoustIDKey='') or not ValidContact(FContact) then begin
    ShowMessage('Preencha contato e chave de aplicação AcoustID em Preferências. Instale fpcalc para analisar o áudio.'); PreferencesClick(nil); Exit;
  end;
  if not IdentifyAudio(Self,FCatalog,FTracks[FCurrent],FPreferences,Records) then Exit;
  if Length(Records)=0 then begin ShowMessage('Nenhuma correspondência pelo áudio. Você pode revisar as sugestões do nome ou editar os campos.'); Exit; end;
  Dialog := TCatalogForm.CreateForTrack(Self,FTracks[FCurrent],FCatalog,FContact);
  try
    Dialog.UseAudioMatches(Records);
    if Dialog.ShowModal=mrOK then begin FTracks[FCurrent] := Dialog.ProposedTrack; UpdateAlbums; RefreshPlan; LoadEditor; ScheduleSave; end;
    FContact := Dialog.Contact; ScheduleSave;
  finally Dialog.Free; end;
end;
procedure TLibraryForm.AdvancedClick(Sender: TObject);
begin FAdvanced.Visible := not FAdvanced.Visible; end;
procedure TLibraryForm.FilterChanged(Sender: TObject);
begin
  if FLoading or IsScanning then Exit;
  FPage := 0; FRefreshTimer.Enabled := False; FRefreshTimer.Enabled := True;
end;
procedure TLibraryForm.PageClick(Sender: TObject);
begin
  if Sender=FNext then Inc(FPage) else if FPage>0 then Dec(FPage);
  RefreshPlan; LoadEditor;
end;
procedure TLibraryForm.UpdateAlbums;
var Keys: TStringList; I: Integer; Selected: string;
begin
  Selected := FAlbumFilter.Text; Keys := TStringList.Create; FLoading := True;
  try
    Keys.Sorted := True; Keys.Duplicates := dupIgnore;
    for I := 0 to High(FTracks) do Keys.Add(AlbumKey(FTracks[I]));
    FAlbumFilter.Items.BeginUpdate;
    try FAlbumFilter.Items.Clear; FAlbumFilter.Items.Add('Todos os álbuns / pastas'); FAlbumFilter.Items.AddStrings(Keys);
      FAlbumFilter.ItemIndex := FAlbumFilter.Items.IndexOf(Selected); if FAlbumFilter.ItemIndex<0 then FAlbumFilter.ItemIndex := 0;
    finally FAlbumFilter.Items.EndUpdate; end;
  finally FLoading := False; Keys.Free; end;
end;
procedure TLibraryForm.UpdateComparison;
var T: TTrack; I: Integer; OldValue,NewValue: array[0..6] of string;
const Names: array[0..6] of string = ('Título','Artista','Álbum','Faixa','Ano','Disco','Capa');
begin
  if (FCurrent<0) or (FCurrent>=Length(FTracks)) then begin for I := 1 to 7 do FComparison.Rows[I].Clear; Exit; end;
  T := FTracks[FCurrent];
  OldValue[0] := T.Title; OldValue[1] := T.Artist; OldValue[2] := T.Album; OldValue[3] := T.TrackNumber; OldValue[4] := T.Year; OldValue[5] := T.DiscNumber;
  if T.HasCover then OldValue[6] := 'Capa incorporada' else OldValue[6] := 'Sem capa';
  NewValue[0] := T.SuggestedTitle; NewValue[1] := T.SuggestedArtist; NewValue[2] := T.SuggestedAlbum; NewValue[3] := T.SuggestedTrack; NewValue[4] := T.SuggestedYear; NewValue[5] := T.SuggestedDisc;
  if T.ProposedCoverData<>'' then NewValue[6] := T.CoverDescription else NewValue[6] := OldValue[6];
  for I := 0 to 6 do begin
    FComparison.Cells[0,I+1] := Names[I]; FComparison.Cells[1,I+1] := OldValue[I];
    if NewValue[I]='' then FComparison.Cells[2,I+1] := '(preservar original)' else FComparison.Cells[2,I+1] := NewValue[I];
    FComparison.Cells[3,I+1] := FieldOrigin(T,I,NewValue[I]);
  end;
end;
procedure TLibraryForm.ScheduleSave;
begin
  FDirty := True; FSaveTimer.Enabled := False; FSaveTimer.Enabled := True;
  if not FSessionBlocked then FSaveState.Caption := 'Salvando sua revisão…';
end;
procedure TLibraryForm.SaveWork;
begin
  if FSessionBlocked then raise Exception.Create('Sessão anterior não pôde ser lida. Preserve ou remova o arquivo '+SessionPath+' antes de salvar uma nova sessão.');
  FPreferences.Contact := FContact; FPreferences.NameTemplate := FActiveTemplate; FPreferences.Root := FRootPath; FPreferences.History := FLastHistory;
  SaveSession(SessionPath,FTracks,FPreferences); FDirty := False; FSaveState.Caption := 'Revisão salva neste computador. MP3 alterados somente após aplicar.';
end;
procedure TLibraryForm.SaveTick(Sender: TObject);
begin
  FSaveTimer.Enabled := False; if IsScanning or not FDirty then Exit;
  try SaveWork; except on E: Exception do FSaveState.Caption := 'Não foi possível salvar: '+E.Message; end;
end;
procedure TLibraryForm.RefreshTick(Sender: TObject);
var PreviousIndex: Integer;
begin
  FRefreshTimer.Enabled := False; if IsScanning then Exit; PreviousIndex := FCurrent;
  RefreshPlan; if PreviousIndex<>FCurrent then LoadEditor else UpdateComparison;
end;
procedure TLibraryForm.CloseQueryHandler(Sender: TObject; var CanClose: Boolean);
begin
  CanClose := True;
  if FDirty and not IsScanning then try SaveWork;
  except on E: Exception do CanClose := MessageDlg('Revisão não salva',E.Message+LineEnding+'Fechar sem salvar?',mtConfirmation,[mbYes,mbNo],0)=mrYes; end;
end;
end.
