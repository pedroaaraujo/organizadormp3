unit MainForm;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, ExtCtrls, ComCtrls, Grids,
  Dialogs, Menus, ActnList, Graphics,
  LibraryCore, LibraryScanner, LibraryReview, CatalogClient, ReviewSession, MusicCatalog;

type
  TLibraryForm = class(TForm)
    pnlHeader: TPanel;
    lblAppTitle: TLabel;
    lblAppSubtitle: TLabel;
    lblStats: TLabel;
    lblSaveState: TLabel;
    pbScan: TProgressBar;
    btnChoose: TButton;
    btnIdentify: TButton;
    btnApply: TButton;
    btnCancelScan: TButton;
    btnUndo: TButton;
    btnPreferences: TButton;
    btnMcpConfig: TButton;
    pnlFilters: TPanel;
    lblSearch: TLabel;
    SearchLibrary: TEdit;
    lblFilter: TLabel;
    cbFilter: TComboBox;
    lblAlbumFilter: TLabel;
    cbAlbumFilter: TComboBox;
    btnSelectPage: TButton;
    UnselectPage: TButton;
    PreviousPage: TButton;
    NextPage: TButton;
    btnToggleOrg: TButton;
    pnlOrganization: TPanel;
    lblNameTpl: TLabel;
    NameTemplate: TComboBox;
    chkOrganizeFolders: TCheckBox;
    lblFolderTpl: TLabel;
    cbFolderTemplate: TComboBox;
    ApplyTemplate: TButton;
    btnInferArtist: TButton;
    btnExportCSV: TButton;
    btnDetectCovers: TButton;
    pnlWorkspace: TPanel;
    pnlMainArea: TPanel;
    LibraryGrid: TStringGrid;
    splBottom: TSplitter;
    pcDetails: TPageControl;
    tsComparison: TTabSheet;
    ComparisonGrid: TStringGrid;
    tsDetails: TTabSheet;
    DetailsMemo: TMemo;
    splRight: TSplitter;
    pnlInspector: TPanel;
    gbCover: TGroupBox;
    pnlCoverFrame: TPanel;
    imgCover: TImage;
    lblCoverStatus: TLabel;
    btnImportCover: TButton;
    btnDiscardCover: TButton;
    lblCoverHint: TLabel;
    pnlEditor: TPanel;
    ReviewSelected: TCheckBox;
    lblPropTitle: TLabel;
    ProposedTitle: TEdit;
    lblPropArtist: TLabel;
    ProposedArtist: TEdit;
    lblPropAlbum: TLabel;
    ProposedAlbum: TEdit;
    lblPropTrack: TLabel;
    ProposedTrack: TEdit;
    lblPropDisc: TLabel;
    ProposedDisc: TEdit;
    lblPropYear: TLabel;
    ProposedYear: TEdit;
    lblTargetPreview: TLabel;
    btnBatchAlbum: TButton;
    btnIdentifyAudio: TButton;
    StatusBar: TStatusBar;
    MainMenu: TMainMenu;
    mnuFile: TMenuItem;
    miOpenFolder: TMenuItem;
    miSaveSession: TMenuItem;
    miExportCSV: TMenuItem;
    miSep1: TMenuItem;
    miExit: TMenuItem;
    mnuTools: TMenuItem;
    miIdentifyOnline: TMenuItem;
    miIdentifyAudio: TMenuItem;
    miBatchAlbum: TMenuItem;
    miInferArtist: TMenuItem;
    miDetectCovers: TMenuItem;
    miSep2: TMenuItem;
    miRehearseApply: TMenuItem;
    miUndoHistory: TMenuItem;
    mnuConfig: TMenuItem;
    miPreferences: TMenuItem;
    miMcpConfig: TMenuItem;
    ActionList: TActionList;
    actOpenFolder: TAction;
    actSaveSession: TAction;
    actExportCSV: TAction;
    actIdentifyOnline: TAction;
    actIdentifyAudio: TAction;
    actBatchAlbum: TAction;
    actRehearseAndApply: TAction;
    actUndoHistory: TAction;
    actPreferences: TAction;
    actMcpConfig: TAction;
    tmrScan: TTimer;
    tmrSave: TTimer;
    tmrRefresh: TTimer;
    procedure actOpenFolderExecute(Sender: TObject);
    procedure actSaveSessionExecute(Sender: TObject);
    procedure actExportCSVExecute(Sender: TObject);
    procedure actIdentifyOnlineExecute(Sender: TObject);
    procedure actIdentifyAudioExecute(Sender: TObject);
    procedure actBatchAlbumExecute(Sender: TObject);
    procedure actRehearseAndApplyExecute(Sender: TObject);
    procedure actUndoHistoryExecute(Sender: TObject);
    procedure actPreferencesExecute(Sender: TObject);
    procedure actMcpConfigExecute(Sender: TObject);
    procedure miExitClick(Sender: TObject);
    procedure btnCancelScanClick(Sender: TObject);
    procedure btnToggleOrgClick(Sender: TObject);
    procedure btnInferArtistClick(Sender: TObject);
    procedure btnDetectCoversClick(Sender: TObject);
    procedure btnImportCoverClick(Sender: TObject);
    procedure btnDiscardCoverClick(Sender: TObject);
    procedure ApplyTemplateClick(Sender: TObject);
    procedure chkOrganizeFoldersChange(Sender: TObject);
    procedure FilterChanged(Sender: TObject);
    procedure SelectPageClick(Sender: TObject);
    procedure PageClick(Sender: TObject);
    procedure EditorChanged(Sender: TObject);
    procedure LibraryGridSelectCell(Sender: TObject; ACol, ARow: Integer; var CanSelect: Boolean);
    procedure LibraryGridMouseDown(Sender: TObject; Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
    procedure LibraryGridPrepareCanvas(Sender: TObject; aCol, aRow: Integer; aState: TGridDrawState);
    procedure ComparisonGridPrepareCanvas(Sender: TObject; aCol, aRow: Integer; aState: TGridDrawState);
    procedure tmrScanTimer(Sender: TObject);
    procedure tmrSaveTimer(Sender: TObject);
    procedure tmrRefreshTimer(Sender: TObject);
    procedure FormCloseQuery(Sender: TObject; var CanClose: Boolean);
  private
    FPreferences: TPreferences;
    FVisible: array of Integer;
    FPage: Integer;
    FMatches: Integer;
    FDirty: Boolean;
    FSessionBlocked: Boolean;
    FWorker: TLibraryScanner;
    FTracks: TTracks;
    FCatalog: TCatalogClient;
    FContact: string;
    FRootPath: string;
    FLastHistory: string;
    FCurrent: Integer;
    FLoading: Boolean;
    FActiveTemplate: string;
    FActiveFolderTemplate: string;
    FOrganizeFolders: Boolean;
    FScanNote: string;
    FLastCoverTrack: Integer;
    procedure SetupGrids;
    procedure ScheduleSave;
    procedure SaveWork;
    procedure UpdateAlbums;
    procedure UpdateComparison;
    procedure UpdateCoverPreview(const T: TTrack; ForceReload: Boolean);
    procedure RefreshPlan;
    procedure LoadEditor;
    procedure UpdateTargetPreview;
    procedure SetScanningUI(Scanning: Boolean);
  public
    constructor Create(AOwner: TComponent); override;
    destructor Destroy; override;
    procedure AnalyzeFolder(const Folder: string);
    function IsScanning: Boolean;
  end;

var
  LibraryForm: TLibraryForm;

implementation

{$R *.lfm}

uses
  CatalogForm, OperationForm, HistoryForm, CoverProcessor, CoverPreview,
  ReviewWorkflow, WorkflowDialogs, TagWriter, LibraryService;

procedure TLibraryForm.SetupGrids;
const
  Headers: array[0..7] of string = (
    'Usar', 'Música / arquivo', 'Artista atual', 'Título atual',
    'Álbum', 'Nome / destino proposto', 'Capa', 'O que conferir'
  );
var
  I: Integer;
begin
  LibraryGrid.ColCount := 8;
  LibraryGrid.RowCount := 2;
  LibraryGrid.FixedCols := 0;
  for I := 0 to 7 do
  begin
    LibraryGrid.Cells[I, 0] := Headers[I];
    LibraryGrid.ColWidths[I] := 140;
  end;
  LibraryGrid.ColWidths[0] := 52;
  LibraryGrid.ColWidths[1] := 215;
  LibraryGrid.ColWidths[2] := 0;
  LibraryGrid.ColWidths[3] := 0;
  LibraryGrid.ColWidths[4] := 145;
  LibraryGrid.ColWidths[5] := 240;
  LibraryGrid.ColWidths[6] := 92;
  LibraryGrid.ColWidths[7] := 190;

  ComparisonGrid.ColCount := 4;
  ComparisonGrid.RowCount := 8;
  ComparisonGrid.FixedCols := 0;
  ComparisonGrid.Cells[0, 0] := 'Campo';
  ComparisonGrid.Cells[1, 0] := 'Como está';
  ComparisonGrid.Cells[2, 0] := 'Como ficará';
  ComparisonGrid.Cells[3, 0] := 'Origem / o que conferir';
  ComparisonGrid.ColWidths[0] := 86;
  ComparisonGrid.ColWidths[1] := 230;
  ComparisonGrid.ColWidths[2] := 250;
  ComparisonGrid.ColWidths[3] := 360;
end;

constructor TLibraryForm.Create(AOwner: TComponent);
var
  I: Integer;
begin
  inherited Create(AOwner);
  FCurrent := -1;
  FLastCoverTrack := -1;
  FActiveTemplate := DefaultTemplate;
  FActiveFolderTemplate := '';
  FOrganizeFolders := False;

  FPreferences := Default(TPreferences);
  FPreferences.NameTemplate := DefaultTemplate;
  FPreferences.RetryCount := 1;
  FPreferences.ProxyPort := 8080;

  FCatalog := TCatalogClient.Create;
  SetupGrids;

  if FileExists(SessionPath) then
  begin
    try
      LoadSession(SessionPath, FTracks, FPreferences);
      FContact := FPreferences.Contact;
      FRootPath := FPreferences.Root;
      FLastHistory := FPreferences.History;
      FActiveTemplate := FPreferences.NameTemplate;
      FActiveFolderTemplate := FPreferences.FolderTemplate;
      FOrganizeFolders := FPreferences.OrganizeFolders;

      FLoading := True;
      try
        NameTemplate.Text := FActiveTemplate;
        if FActiveFolderTemplate <> '' then
          cbFolderTemplate.Text := FActiveFolderTemplate
        else
          cbFolderTemplate.Text := DefaultFolderTemplate;
        chkOrganizeFolders.Checked := FOrganizeFolders;
      finally
        FLoading := False;
      end;

      if Length(FTracks) > 0 then
        FCurrent := 0;
      lblSaveState.Caption := 'Revisão retomada. Os arquivos serão conferidos novamente antes de gravar.';
    except
      on E: Exception do
      begin
        FPreferences := Default(TPreferences);
        FPreferences.ProxyPort := 8080;
        FPreferences.RetryCount := 1;
        FPreferences.NameTemplate := DefaultTemplate;
        FSessionBlocked := True;
        lblSaveState.Caption := 'Não foi possível retomar: ' + E.Message + ' Use Exportar CSV para guardar novas propostas.';
      end;
    end;
  end;

  FCatalog.RetryCount := FPreferences.RetryCount;
  FCatalog.ConfigureProxy(FPreferences.ProxyHost, FPreferences.ProxyPort);

  for I := 0 to High(FTracks) do
    if not FileExists(FTracks[I].Path) then
      FTracks[I].Note := 'Arquivo da sessão não encontrado; confira a pasta.';

  UpdateAlbums;
  RefreshPlan;
  LoadEditor;
end;

destructor TLibraryForm.Destroy;
begin
  if Assigned(tmrScan) then tmrScan.Enabled := False;
  if Assigned(tmrSave) then tmrSave.Enabled := False;
  if Assigned(tmrRefresh) then tmrRefresh.Enabled := False;
  if Assigned(FWorker) then
  begin
    FWorker.Terminate;
    FWorker.WaitFor;
    FreeAndNil(FWorker);
  end;
  FCatalog.Free;
  inherited Destroy;
end;

function TLibraryForm.IsScanning: Boolean;
begin
  Result := Assigned(FWorker);
end;

procedure TLibraryForm.SetScanningUI(Scanning: Boolean);
begin
  pbScan.Visible := Scanning;
  if Scanning then
    pbScan.Style := pbstMarquee
  else
    pbScan.Style := pbstNormal;

  btnCancelScan.Enabled := Scanning;
  actOpenFolder.Enabled := not Scanning;
  actPreferences.Enabled := not Scanning;
  actUndoHistory.Enabled := not Scanning;
  actMcpConfig.Enabled := not Scanning;
  SearchLibrary.Enabled := not Scanning;
  cbFilter.Enabled := not Scanning;
  cbAlbumFilter.Enabled := not Scanning;

  if Scanning then
  begin
    pnlEditor.Enabled := False;
    actExportCSV.Enabled := False;
    actIdentifyOnline.Enabled := False;
    actIdentifyAudio.Enabled := False;
    actBatchAlbum.Enabled := False;
    actRehearseAndApply.Enabled := False;
    btnInferArtist.Enabled := False;
    btnImportCover.Enabled := False;
    btnDiscardCover.Enabled := False;
    btnSelectPage.Enabled := False;
    UnselectPage.Enabled := False;
    PreviousPage.Enabled := False;
    NextPage.Enabled := False;
  end;
end;

procedure TLibraryForm.actOpenFolderExecute(Sender: TObject);
var
  Folder: string;
begin
  if (Length(FTracks) > 0) and
     (MessageDlg('Nova análise',
       'A nova pasta substituirá a revisão atual. Exporte o CSV se precisar guardar esta revisão. Continuar?',
       mtConfirmation, [mbYes, mbNo], 0) <> mrYes) then
    Exit;
  Folder := '';
  if not SelectDirectory('Selecionar biblioteca MP3 / FLAC', '', Folder) then
    Exit;
  AnalyzeFolder(Folder);
end;

procedure TLibraryForm.AnalyzeFolder(const Folder: string);
begin
  if IsScanning then
    raise Exception.Create('Aguarde ou cancele a análise atual.');
  if FDirty then
  begin
    try
      SaveWork;
    except
      on E: Exception do
      begin
        ShowMessage('Não foi possível guardar a revisão atual: ' + E.Message);
        Exit;
      end;
    end;
  end;

  tmrSave.Enabled := False;
  tmrRefresh.Enabled := False;
  FPage := 0;
  FLastCoverTrack := -1;
  SearchLibrary.Text := '';
  cbFilter.ItemIndex := 0;
  FRootPath := ExpandFileName(Folder);
  FTracks := nil;
  FCurrent := -1;
  LibraryGrid.RowCount := 2;
  LibraryGrid.Rows[1].Clear;
  DetailsMemo.Clear;
  imgCover.Picture.Clear;
  lblCoverStatus.Caption := 'Analisando biblioteca…';
  FScanNote := '';

  FWorker := TLibraryScanner.Create(Folder);
  SetScanningUI(True);
  StatusBar.Panels[0].Text := 'Analisando: ' + Folder;
  FWorker.Start;
  tmrScan.Enabled := True;
end;

procedure TLibraryForm.btnCancelScanClick(Sender: TObject);
begin
  if Assigned(FWorker) then
    FWorker.Terminate;
  btnCancelScan.Enabled := False;
  StatusBar.Panels[0].Text := 'Cancelando análise…';
end;

procedure TLibraryForm.tmrScanTimer(Sender: TObject);
var
  WasCancelled: Boolean;
  WarningsText: string;
begin
  if not Assigned(FWorker) then
    Exit;
  if not FWorker.Done then
  begin
    if btnCancelScan.Enabled then
      StatusBar.Panels[0].Text := Format('Analisando… %d MP3 encontrados.', [FWorker.Found]);
    Exit;
  end;

  tmrScan.Enabled := False;
  FWorker.WaitFor;
  WasCancelled := not btnCancelScan.Enabled;
  FTracks := FWorker.Tracks;
  if WasCancelled then
    FScanNote := 'Análise cancelada. ';
  if FWorker.ScanError <> '' then
    FScanNote := 'Análise incompleta: ' + FWorker.ScanError + '. ';
  WarningsText := FWorker.Warnings.Text;
  if WarningsText <> '' then
    FScanNote := FScanNote + IntToStr(FWorker.Warnings.Count) + ' aviso(s) de pasta. ';
  FreeAndNil(FWorker);

  SetScanningUI(False);
  if Length(FTracks) > 0 then
    FCurrent := 0;

  UpdateAlbums;
  RefreshPlan;
  LoadEditor;
  ScheduleSave;

  if WarningsText <> '' then
    ShowMessage('Avisos da análise:' + LineEnding + WarningsText);
end;

procedure TLibraryForm.RefreshPlan;
var
  I, J, R, SelectedCount, ConflictCount, NoCoverCount, Start: Integer;
  T: TTrack;
  Album, RelDest: string;
begin
  if IsScanning then
    Exit;

  ValidatePlan(FTracks, FActiveTemplate, FRootPath, FActiveFolderTemplate, FOrganizeFolders, True);
  Album := '';
  if cbAlbumFilter.ItemIndex > 0 then
    Album := cbAlbumFilter.Text;

  FLoading := True;
  LibraryGrid.BeginUpdate;
  try
    SetLength(FVisible, Length(FTracks));
    FMatches := 0;
    SelectedCount := 0;
    ConflictCount := 0;
    NoCoverCount := 0;

    for I := 0 to High(FTracks) do
    begin
      if not FTracks[I].HasCover and (FTracks[I].ProposedCoverData = '') then
        Inc(NoCoverCount);
      if FTracks[I].Selected then
      begin
        Inc(SelectedCount);
        if FTracks[I].Conflict <> '' then
          Inc(ConflictCount);
      end;
      if MatchesFilter(FTracks[I], Trim(SearchLibrary.Text), Album, cbFilter.ItemIndex) then
      begin
        FVisible[FMatches] := I;
        Inc(FMatches);
      end;
    end;
    SetLength(FVisible, FMatches);

    if FPage * 200 >= FMatches then
      FPage := 0;
    Start := FPage * 200;
    R := FMatches - Start;
    if R > 200 then
      R := 200;

    if R = 0 then
    begin
      LibraryGrid.RowCount := 2;
      LibraryGrid.Rows[1].Clear;
    end
    else
      LibraryGrid.RowCount := R + 1;

    J := -1;
    for I := 0 to R - 1 do
    begin
      T := FTracks[FVisible[Start + I]];
      if T.Selected then
        LibraryGrid.Cells[0, I + 1] := 'Sim'
      else
        LibraryGrid.Cells[0, I + 1] := 'Não';
      LibraryGrid.Cells[1, I + 1] := ExtractFileName(T.Path);
      LibraryGrid.Cells[2, I + 1] := T.Artist;
      LibraryGrid.Cells[3, I + 1] := T.Title;
      LibraryGrid.Cells[4, I + 1] := T.SuggestedAlbum;

      if FOrganizeFolders and (FActiveFolderTemplate <> '') and (T.SuggestedTargetPath <> '') and
         (FRootPath <> '') and (Pos(IncludeTrailingPathDelimiter(FRootPath), T.SuggestedTargetPath) = 1) then
      begin
        RelDest := Copy(T.SuggestedTargetPath, Length(IncludeTrailingPathDelimiter(FRootPath)) + 1, MaxInt);
        LibraryGrid.Cells[5, I + 1] := RelDest;
      end
      else
        LibraryGrid.Cells[5, I + 1] := T.SuggestedName;

      if T.ProposedCoverData <> '' then
        LibraryGrid.Cells[6, I + 1] := 'Nova capa'
      else if T.HasCover then
        LibraryGrid.Cells[6, I + 1] := 'Com capa'
      else
        LibraryGrid.Cells[6, I + 1] := 'Sem capa';

      LibraryGrid.Cells[7, I + 1] := T.Conflict;
      if T.Note <> '' then
        LibraryGrid.Cells[7, I + 1] := Trim(LibraryGrid.Cells[7, I + 1] + ' ' + T.Note);
      if (LibraryGrid.Cells[7, I + 1] = '') and NeedsReview(T) then
        LibraryGrid.Cells[7, I + 1] := 'Conferir dados sugeridos';

      if FVisible[Start + I] = FCurrent then
        J := I;
    end;

    if (J < 0) and (R > 0) then
    begin
      J := 0;
      FCurrent := FVisible[Start];
    end;
    if R = 0 then
      FCurrent := -1;
    if J >= 0 then
      LibraryGrid.Row := J + 1;

    lblStats.Caption := Format('%d música(s)  |  %d selecionada(s)  |  %d conflito(s)  |  %d sem capa',
      [Length(FTracks), SelectedCount, ConflictCount, NoCoverCount]);

    if Length(FTracks) = 0 then
      StatusBar.Panels[0].Text := 'Adicione uma pasta para ver suas músicas e sugestões.'
    else
      StatusBar.Panels[0].Text := FScanNote + FRootPath;

    StatusBar.Panels[1].Text := Format('%d selecionada(s) • %d neste filtro', [SelectedCount, FMatches]);
    StatusBar.Panels[2].Text := Format('%d conflito(s)', [ConflictCount]);
    StatusBar.Panels[3].Text := Format('Página %d/%d', [FPage + 1, (FMatches + 199) div 200]);

    PreviousPage.Enabled := FPage > 0;
    NextPage.Enabled := (FPage + 1) * 200 < FMatches;
    actIdentifyOnline.Enabled := FCurrent >= 0;
    actIdentifyAudio.Enabled := FCurrent >= 0;
    actBatchAlbum.Enabled := FCurrent >= 0;
    actRehearseAndApply.Enabled := SelectedCount > 0;
    actExportCSV.Enabled := Length(FTracks) > 0;
    btnInferArtist.Enabled := FCurrent >= 0;
    btnDetectCovers.Enabled := Length(FTracks) > 0;
    btnSelectPage.Enabled := R > 0;
    UnselectPage.Enabled := R > 0;
  finally
    LibraryGrid.EndUpdate;
    FLoading := False;
  end;
end;

procedure TLibraryForm.UpdateCoverPreview(const T: TTrack; ForceReload: Boolean);
var
  Data: RawByteString;
  Stream: TMemoryStream;
begin
  if not ForceReload and (FLastCoverTrack = FCurrent) then
    Exit;
  FLastCoverTrack := FCurrent;
  imgCover.Picture.Clear;

  if T.ProposedCoverData <> '' then
  begin
    Data := T.ProposedCoverData;
    lblCoverStatus.Caption := 'Nova capa proposta' + LineEnding + T.CoverDescription;
  end
  else if T.HasCover and FileExists(T.Path) then
  begin
    try
      Data := ReadFrontCover(T.Path);
      if Data <> '' then
        lblCoverStatus.Caption := Format('Capa atual incorporada (%d KiB)', [(Length(Data) + 1023) div 1024])
      else
        lblCoverStatus.Caption := 'Possui APIC, mas sem capa frontal legível';
    except
      Data := '';
      lblCoverStatus.Caption := 'Não foi possível ler a capa atual';
    end;
  end
  else
  begin
    Data := '';
    lblCoverStatus.Caption := 'Sem capa incorporada';
  end;

  if Data <> '' then
  begin
    Stream := TMemoryStream.Create;
    try
      Stream.WriteBuffer(Data[1], Length(Data));
      Stream.Position := 0;
      try
        imgCover.Picture.LoadFromStream(Stream);
      except
        imgCover.Picture.Clear;
      end;
    finally
      Stream.Free;
    end;
  end;
end;

procedure TLibraryForm.UpdateTargetPreview;
var
  T: TTrack;
begin
  if (FCurrent < 0) or (FCurrent >= Length(FTracks)) then
  begin
    lblTargetPreview.Caption := 'Destino: —';
    lblTargetPreview.Font.Color := clGrayText;
    Exit;
  end;
  T := FTracks[FCurrent];
  if T.Conflict <> '' then
  begin
    lblTargetPreview.Caption := 'Conflito: ' + T.Conflict;
    lblTargetPreview.Font.Color := clRed;
  end
  else if FOrganizeFolders and (FActiveFolderTemplate <> '') then
  begin
    lblTargetPreview.Caption := 'Destino: ' + T.SuggestedTargetPath;
    lblTargetPreview.Font.Color := clGreen;
  end
  else
  begin
    lblTargetPreview.Caption := 'Nome: ' + T.SuggestedName;
    lblTargetPreview.Font.Color := clNavy;
  end;
end;

procedure TLibraryForm.LoadEditor;
var
  T: TTrack;
begin
  pnlEditor.Enabled := (FCurrent >= 0) and (FCurrent < Length(FTracks));
  if not pnlEditor.Enabled then
  begin
    btnImportCover.Enabled := False;
    btnDiscardCover.Enabled := False;
    imgCover.Picture.Clear;
    lblCoverStatus.Caption := 'Nenhuma música selecionada';
    FLastCoverTrack := -1;
    UpdateTargetPreview;
    UpdateComparison;
    Exit;
  end;

  T := FTracks[FCurrent];
  FLoading := True;
  btnImportCover.Enabled := True;
  btnDiscardCover.Enabled := (T.ProposedCoverData <> '') or (T.SuggestedCoverURL <> '');
  try
    ReviewSelected.Checked := T.Selected;
    ProposedTitle.Text := T.SuggestedTitle;
    ProposedArtist.Text := T.SuggestedArtist;
    ProposedAlbum.Text := T.SuggestedAlbum;
    ProposedTrack.Text := T.SuggestedTrack;
    ProposedDisc.Text := T.SuggestedDisc;
    ProposedYear.Text := T.SuggestedYear;

    DetailsMemo.Lines.Text :=
      'Arquivo: ' + T.Path + LineEnding +
      'Nome proposto: ' + T.SuggestedName + LineEnding +
      'Destino completo: ' + T.SuggestedTargetPath + LineEnding +
      'Origem: ' + T.Evidence + LineEnding +
      'Capa proposta: ' + T.CoverDescription + ' | ' + T.CoverSource + LineEnding +
      'MusicBrainz: rec=' + T.RecordingID + ' | rel=' + T.ReleaseID + LineEnding +
      FolderSummary(FTracks, ExtractFilePath(T.Path)) + LineEnding +
      'Conflitos: ' + T.Conflict + LineEnding +
      'Leitura: ' + T.Note;
  finally
    FLoading := False;
  end;

  UpdateCoverPreview(T, True);
  UpdateTargetPreview;
  UpdateComparison;
end;

procedure TLibraryForm.LibraryGridSelectCell(Sender: TObject; ACol, ARow: Integer; var CanSelect: Boolean);
begin
  if FLoading or (ARow < 1) or (FPage * 200 + ARow > Length(FVisible)) then
    Exit;
  FCurrent := FVisible[FPage * 200 + ARow - 1];
  LoadEditor;
end;

procedure TLibraryForm.LibraryGridMouseDown(Sender: TObject; Button: TMouseButton;
  Shift: TShiftState; X, Y: Integer);
var
  ACol, ARow, Idx: Integer;
begin
  if (Button <> mbLeft) or FLoading or IsScanning then
    Exit;
  LibraryGrid.MouseToCell(X, Y, ACol, ARow);
  if (ACol = 0) and (ARow >= 1) and (FPage * 200 + ARow <= Length(FVisible)) then
  begin
    Idx := FVisible[FPage * 200 + ARow - 1];
    FTracks[Idx].Selected := not FTracks[Idx].Selected;
    FCurrent := Idx;
    RefreshPlan;
    LoadEditor;
    ScheduleSave;
  end;
end;

procedure TLibraryForm.LibraryGridPrepareCanvas(Sender: TObject; aCol, aRow: Integer; aState: TGridDrawState);
var
  Idx, DataIdx: Integer;
begin
  if (aRow = 0) or (gdSelected in aState) then
    Exit;
  Idx := FPage * 200 + aRow - 1;
  if (Idx >= 0) and (Idx < Length(FVisible)) then
  begin
    DataIdx := FVisible[Idx];
    if (DataIdx >= 0) and (DataIdx < Length(FTracks)) then
    begin
      if FTracks[DataIdx].Selected and (FTracks[DataIdx].Conflict <> '') then
        LibraryGrid.Canvas.Brush.Color := $00E8E8FF
      else if FTracks[DataIdx].ProposedCoverData <> '' then
        LibraryGrid.Canvas.Brush.Color := $00E8F8E8
      else if NeedsReview(FTracks[DataIdx]) then
        LibraryGrid.Canvas.Brush.Color := $00E8F8FF
      else if (aRow mod 2) = 0 then
        LibraryGrid.Canvas.Brush.Color := $00F7F7F7;
    end;
  end;
end;

procedure TLibraryForm.ComparisonGridPrepareCanvas(Sender: TObject; aCol, aRow: Integer; aState: TGridDrawState);
var
  BeforeText, AfterText: string;
begin
  if (aRow = 0) or (gdSelected in aState) then
    Exit;
  BeforeText := ComparisonGrid.Cells[1, aRow];
  AfterText := ComparisonGrid.Cells[2, aRow];
  if (AfterText <> '') and (AfterText <> '(preservar original)') and (BeforeText <> AfterText) then
    ComparisonGrid.Canvas.Brush.Color := $00E8F8E8
  else if (aRow mod 2) = 0 then
    ComparisonGrid.Canvas.Brush.Color := $00F7F7F7;
end;

procedure TLibraryForm.EditorChanged(Sender: TObject);
begin
  if FLoading or (FCurrent < 0) or (FCurrent >= Length(FTracks)) then
    Exit;
  FTracks[FCurrent].Selected := ReviewSelected.Checked;
  if Sender <> ReviewSelected then
  begin
    FTracks[FCurrent].SuggestedTitle := ProposedTitle.Text;
    FTracks[FCurrent].SuggestedArtist := ProposedArtist.Text;
    FTracks[FCurrent].SuggestedAlbum := ProposedAlbum.Text;
    FTracks[FCurrent].SuggestedTrack := ProposedTrack.Text;
    FTracks[FCurrent].SuggestedDisc := ProposedDisc.Text;
    FTracks[FCurrent].SuggestedYear := ProposedYear.Text;
    if Sender = ProposedTitle then FTracks[FCurrent].Origins[0] := 'Editado por você';
    if Sender = ProposedArtist then FTracks[FCurrent].Origins[1] := 'Editado por você';
    if Sender = ProposedAlbum then FTracks[FCurrent].Origins[2] := 'Editado por você';
    if Sender = ProposedTrack then FTracks[FCurrent].Origins[3] := 'Editado por você';
    if Sender = ProposedYear then FTracks[FCurrent].Origins[4] := 'Editado por você';
    if Sender = ProposedDisc then FTracks[FCurrent].Origins[5] := 'Editado por você';
    FTracks[FCurrent].ManuallyEdited := True;
    FTracks[FCurrent].Evidence := 'Proposta editada manualmente';
  end;

  { Do not reload edits while typing, so the caret remains in place. }
  tmrRefresh.Enabled := False;
  tmrRefresh.Enabled := True;
  UpdateTargetPreview;
  UpdateComparison;
  ScheduleSave;
end;

procedure TLibraryForm.ApplyTemplateClick(Sender: TObject);
var
  Problem, FolderTpl: string;
begin
  Problem := ValidateTemplate(NameTemplate.Text);
  if Problem <> '' then
  begin
    ShowMessage(Problem);
    Exit;
  end;

  FolderTpl := Trim(cbFolderTemplate.Text);
  if chkOrganizeFolders.Checked and (FolderTpl = '') then
    FolderTpl := DefaultFolderTemplate;
  if FolderTpl <> '' then
  begin
    Problem := ValidateFolderTemplate(FolderTpl);
    if Problem <> '' then
    begin
      ShowMessage(Problem);
      Exit;
    end;
  end;

  FActiveTemplate := Trim(NameTemplate.Text);
  FActiveFolderTemplate := FolderTpl;
  FOrganizeFolders := chkOrganizeFolders.Checked and (FolderTpl <> '');
  ScheduleSave;
  if not Assigned(FWorker) then
  begin
    RefreshPlan;
    LoadEditor;
  end;
end;

procedure TLibraryForm.chkOrganizeFoldersChange(Sender: TObject);
begin
  if FLoading then
    Exit;
  ApplyTemplateClick(nil);
end;

procedure TLibraryForm.SelectPageClick(Sender: TObject);
var
  I, Last: Integer;
begin
  Last := FPage * 200 + 199;
  if Last >= Length(FVisible) then
    Last := High(FVisible);
  for I := FPage * 200 to Last do
    FTracks[FVisible[I]].Selected := Sender = btnSelectPage;
  RefreshPlan;
  LoadEditor;
  ScheduleSave;
end;

procedure TLibraryForm.btnInferArtistClick(Sender: TObject);
var
  Count: Integer;
begin
  if FCurrent < 0 then
    Exit;
  Count := SuggestFolderArtist(FTracks, ExtractFilePath(FTracks[FCurrent].Path));
  RefreshPlan;
  LoadEditor;
  ScheduleSave;
  ShowMessage(Format(
    '%d proposta(s) receberam um artista. São necessárias pelo menos três tags concordantes na mesma pasta.',
    [Count]
  ));
end;

procedure TLibraryForm.btnDetectCoversClick(Sender: TObject);
var
  Service: TLibraryService;
  Count: Integer;
begin
  if (Length(FTracks) = 0) or IsScanning then
    Exit;
  Service := TLibraryService.Create(SessionPath);
  try
    Service.Tracks := Copy(FTracks, 0, Length(FTracks));
    Service.Preferences := FPreferences;
    Service.Preferences.DeviceProfile := FPreferences.DeviceProfile;
    Count := Service.AttachFolderCovers(True);
    FTracks := Copy(Service.Tracks, 0, Length(Service.Tracks));
  finally
    Service.Free;
  end;
  RefreshPlan;
  LoadEditor;
  ScheduleSave;
  ShowMessage(Format('%d música(s) receberam capa local detectada automaticamente nas pastas.', [Count]));
end;

procedure TLibraryForm.actExportCSVExecute(Sender: TObject);
var
  Dialog: TSaveDialog;
begin
  if Trim(NameTemplate.Text) <> FActiveTemplate then
  begin
    ShowMessage('Clique em "Atualizar modelos" antes de exportar ou restaure: ' + FActiveTemplate);
    Exit;
  end;
  RefreshPlan;
  Dialog := TSaveDialog.Create(Self);
  try
    Dialog.Title := 'Exportar revisão (propostas, destinos e conflitos)';
    Dialog.Filter := 'Revisão CSV UTF-8|*.csv';
    Dialog.DefaultExt := 'csv';
    Dialog.FileName := 'revisao-mp3.csv';
    Dialog.Options := Dialog.Options + [ofOverwritePrompt];
    if Dialog.Execute then
    begin
      try
        ExportReview(FTracks, Dialog.FileName);
        ShowMessage('Revisão exportada. Nenhum MP3 foi alterado.');
      except
        on E: Exception do
          ShowMessage('Não foi possível exportar: ' + E.Message);
      end;
    end;
  finally
    Dialog.Free;
  end;
end;

procedure TLibraryForm.actIdentifyOnlineExecute(Sender: TObject);
var
  Dialog: TCatalogForm;
begin
  if (FCurrent < 0) or IsScanning then
    Exit;
  Dialog := TCatalogForm.CreateForTrack(Self, FTracks[FCurrent], FCatalog, FContact);
  try
    if Dialog.ShowModal = mrOK then
    begin
      FTracks[FCurrent] := Dialog.ProposedTrack;
      RefreshPlan;
      LoadEditor;
    end;
    FContact := Dialog.Contact;
    FPreferences.Contact := FContact;
    UpdateAlbums;
    ScheduleSave;
  finally
    Dialog.Free;
  end;
end;

procedure TLibraryForm.actRehearseAndApplyExecute(Sender: TObject);
var
  Dialog: TOperationForm;
begin
  if IsScanning then
    Exit;
  if Trim(NameTemplate.Text) <> FActiveTemplate then
  begin
    ShowMessage('Clique em "Atualizar modelos" antes de ensaiar e aplicar.');
    Exit;
  end;
  RefreshPlan;
  Dialog := TOperationForm.CreateApply(
    Self, FTracks, FRootPath, FActiveTemplate,
    FActiveFolderTemplate, FOrganizeFolders, FPreferences.DeviceProfile
  );
  try
    Dialog.ShowModal;
    Dialog.UpdateTracks(FTracks);
    if Dialog.HistoryPath <> '' then
      FLastHistory := Dialog.HistoryPath;
  finally
    Dialog.Free;
  end;
  UpdateAlbums;
  RefreshPlan;
  LoadEditor;
  ScheduleSave;
end;

procedure TLibraryForm.actUndoHistoryExecute(Sender: TObject);
var
  HistDlg: THistoryForm;
  OpDlg: TOperationForm;
  Manifest: string;
begin
  if IsScanning then
    Exit;
  HistDlg := THistoryForm.Create(Self);
  try
    if not HistDlg.PickManifest(FRootPath, FLastHistory, Manifest) then
      Exit;
  finally
    HistDlg.Free;
  end;

  try
    OpDlg := TOperationForm.CreateUndo(Self, Manifest);
    try
      OpDlg.ShowModal;
      OpDlg.UpdateTracks(FTracks);
      FLastHistory := Manifest;
    finally
      OpDlg.Free;
    end;
    UpdateAlbums;
    RefreshPlan;
    LoadEditor;
    ScheduleSave;
  except
    on E: Exception do
      ShowMessage('Não foi possível abrir o histórico: ' + E.Message);
  end;
end;

procedure TLibraryForm.btnImportCoverClick(Sender: TObject);
var
  Picker: TOpenDialog;
  Data: RawByteString;
  Description: string;
begin
  if (FCurrent < 0) or IsScanning then
    Exit;
  Picker := TOpenDialog.Create(Self);
  try
    Picker.Title := 'Importar capa JPEG ou PNG';
    Picker.Filter := 'Imagens JPEG e PNG|*.jpg;*.jpeg;*.png';
    if Picker.Execute then
    begin
      try
        Data := LoadCoverFile(Picker.FileName, Description, FPreferences.DeviceProfile);
        if ConfirmCover(Self, Data, Description) then
        begin
          FTracks[FCurrent].ProposedCoverData := Data;
          FTracks[FCurrent].CoverDescription := Description;
          FTracks[FCurrent].Origins[6] := 'Imagem escolhida por você';
          FTracks[FCurrent].CoverSource := Picker.FileName;
          FTracks[FCurrent].SuggestedCoverURL := '';
          RefreshPlan;
          LoadEditor;
          ScheduleSave;
        end;
      except
        on E: Exception do
          ShowMessage('Não foi possível preparar a capa: ' + E.Message);
      end;
    end;
  finally
    Picker.Free;
  end;
end;

procedure TLibraryForm.btnDiscardCoverClick(Sender: TObject);
begin
  if (FCurrent < 0) or IsScanning then
    Exit;
  FTracks[FCurrent].ProposedCoverData := '';
  FTracks[FCurrent].CoverDescription := '';
  FTracks[FCurrent].CoverSource := '';
  FTracks[FCurrent].SuggestedCoverURL := '';
  FTracks[FCurrent].Origins[6] := 'Capa existente';
  RefreshPlan;
  LoadEditor;
  ScheduleSave;
end;

procedure TLibraryForm.actPreferencesExecute(Sender: TObject);
begin
  FPreferences.Contact := FContact;
  FPreferences.NameTemplate := FActiveTemplate;
  FPreferences.FolderTemplate := FActiveFolderTemplate;
  FPreferences.OrganizeFolders := FOrganizeFolders;
  if EditPreferences(Self, FPreferences, False) then
  begin
    FContact := FPreferences.Contact;
    FActiveTemplate := FPreferences.NameTemplate;
    FActiveFolderTemplate := FPreferences.FolderTemplate;
    FOrganizeFolders := FPreferences.OrganizeFolders;
    FLoading := True;
    try
      NameTemplate.Text := FActiveTemplate;
      if FActiveFolderTemplate <> '' then
        cbFolderTemplate.Text := FActiveFolderTemplate;
      chkOrganizeFolders.Checked := FOrganizeFolders;
    finally
      FLoading := False;
    end;
    FCatalog.RetryCount := FPreferences.RetryCount;
    FCatalog.ConfigureProxy(FPreferences.ProxyHost, FPreferences.ProxyPort);
    RefreshPlan;
    LoadEditor;
    ScheduleSave;
  end;
end;

procedure TLibraryForm.actMcpConfigExecute(Sender: TObject);
begin
  FPreferences.Contact := FContact;
  FPreferences.NameTemplate := FActiveTemplate;
  FPreferences.FolderTemplate := FActiveFolderTemplate;
  FPreferences.OrganizeFolders := FOrganizeFolders;
  if EditPreferences(Self, FPreferences, True) then
  begin
    FContact := FPreferences.Contact;
    FActiveTemplate := FPreferences.NameTemplate;
    FActiveFolderTemplate := FPreferences.FolderTemplate;
    FOrganizeFolders := FPreferences.OrganizeFolders;
    ScheduleSave;
  end;
end;

procedure TLibraryForm.actBatchAlbumExecute(Sender: TObject);
begin
  if (FCurrent < 0) or IsScanning then
    Exit;
  if ReviewAlbum(Self, FTracks, FCurrent) then
  begin
    UpdateAlbums;
    RefreshPlan;
    LoadEditor;
    ScheduleSave;
  end;
end;

procedure TLibraryForm.actIdentifyAudioExecute(Sender: TObject);
var
  Records: TRecordings;
  Dialog: TCatalogForm;
begin
  if (FCurrent < 0) or IsScanning then
    Exit;
  FPreferences.Contact := FContact;
  if (FPreferences.AcoustIDKey = '') or not ValidContact(FContact) then
  begin
    ShowMessage('Preencha contato e chave AcoustID em Preferências. Instale fpcalc para analisar o áudio.');
    actPreferencesExecute(nil);
    Exit;
  end;
  if not IdentifyAudio(Self, FCatalog, FTracks[FCurrent], FPreferences, Records) then
    Exit;
  if Length(Records) = 0 then
  begin
    ShowMessage('Nenhuma correspondência pelo áudio. Continue revisando as sugestões locais.');
    Exit;
  end;
  Dialog := TCatalogForm.CreateForTrack(Self, FTracks[FCurrent], FCatalog, FContact);
  try
    Dialog.UseAudioMatches(Records);
    if Dialog.ShowModal = mrOK then
    begin
      FTracks[FCurrent] := Dialog.ProposedTrack;
      UpdateAlbums;
      RefreshPlan;
      LoadEditor;
      ScheduleSave;
    end;
    FContact := Dialog.Contact;
    ScheduleSave;
  finally
    Dialog.Free;
  end;
end;

procedure TLibraryForm.actSaveSessionExecute(Sender: TObject);
begin
  if IsScanning then
    Exit;
  try
    SaveWork;
  except
    on E: Exception do
      ShowMessage('Não foi possível salvar a revisão: ' + E.Message);
  end;
end;

procedure TLibraryForm.miExitClick(Sender: TObject);
begin
  Close;
end;

procedure TLibraryForm.btnToggleOrgClick(Sender: TObject);
begin
  pnlOrganization.Visible := not pnlOrganization.Visible;
  if pnlOrganization.Visible then
    btnToggleOrg.Caption := 'Organização e CSV ▴'
  else
    btnToggleOrg.Caption := 'Organização e CSV ▾';
end;

procedure TLibraryForm.FilterChanged(Sender: TObject);
begin
  if FLoading or IsScanning then
    Exit;
  FPage := 0;
  tmrRefresh.Enabled := False;
  tmrRefresh.Enabled := True;
end;

procedure TLibraryForm.PageClick(Sender: TObject);
begin
  if Sender = NextPage then
    Inc(FPage)
  else if FPage > 0 then
    Dec(FPage);
  RefreshPlan;
  LoadEditor;
end;

procedure TLibraryForm.UpdateAlbums;
var
  Keys: TStringList;
  I: Integer;
  Selected: string;
begin
  Selected := cbAlbumFilter.Text;
  Keys := TStringList.Create;
  FLoading := True;
  try
    Keys.Sorted := True;
    Keys.Duplicates := dupIgnore;
    for I := 0 to High(FTracks) do
      Keys.Add(AlbumKey(FTracks[I]));
    cbAlbumFilter.Items.BeginUpdate;
    try
      cbAlbumFilter.Items.Clear;
      cbAlbumFilter.Items.Add('Todos os álbuns / pastas');
      cbAlbumFilter.Items.AddStrings(Keys);
      cbAlbumFilter.ItemIndex := cbAlbumFilter.Items.IndexOf(Selected);
      if cbAlbumFilter.ItemIndex < 0 then
        cbAlbumFilter.ItemIndex := 0;
    finally
      cbAlbumFilter.Items.EndUpdate;
    end;
  finally
    FLoading := False;
    Keys.Free;
  end;
end;

procedure TLibraryForm.UpdateComparison;
var
  T: TTrack;
  I: Integer;
  OldValue, NewValue: array[0..6] of string;
const
  Names: array[0..6] of string = ('Título', 'Artista', 'Álbum', 'Faixa', 'Ano', 'Disco', 'Capa');
begin
  if (FCurrent < 0) or (FCurrent >= Length(FTracks)) then
  begin
    for I := 1 to 7 do
      ComparisonGrid.Rows[I].Clear;
    Exit;
  end;

  T := FTracks[FCurrent];
  OldValue[0] := T.Title;
  OldValue[1] := T.Artist;
  OldValue[2] := T.Album;
  OldValue[3] := T.TrackNumber;
  OldValue[4] := T.Year;
  OldValue[5] := T.DiscNumber;
  if T.HasCover then
    OldValue[6] := 'Capa incorporada'
  else
    OldValue[6] := 'Sem capa';

  NewValue[0] := T.SuggestedTitle;
  NewValue[1] := T.SuggestedArtist;
  NewValue[2] := T.SuggestedAlbum;
  NewValue[3] := T.SuggestedTrack;
  NewValue[4] := T.SuggestedYear;
  NewValue[5] := T.SuggestedDisc;
  if T.ProposedCoverData <> '' then
    NewValue[6] := T.CoverDescription
  else
    NewValue[6] := OldValue[6];

  for I := 0 to 6 do
  begin
    ComparisonGrid.Cells[0, I + 1] := Names[I];
    ComparisonGrid.Cells[1, I + 1] := OldValue[I];
    if NewValue[I] = '' then
      ComparisonGrid.Cells[2, I + 1] := '(preservar original)'
    else
      ComparisonGrid.Cells[2, I + 1] := NewValue[I];
    ComparisonGrid.Cells[3, I + 1] := FieldOrigin(T, I, NewValue[I]);
  end;
end;

procedure TLibraryForm.ScheduleSave;
begin
  FDirty := True;
  tmrSave.Enabled := False;
  tmrSave.Enabled := True;
  if not FSessionBlocked then
    lblSaveState.Caption := 'Salvando sua revisão…';
end;

procedure TLibraryForm.SaveWork;
begin
  if FSessionBlocked then
    raise Exception.Create('Sessão anterior não pôde ser lida. Preserve ou remova ' + SessionPath);
  FPreferences.Contact := FContact;
  FPreferences.NameTemplate := FActiveTemplate;
  FPreferences.FolderTemplate := FActiveFolderTemplate;
  FPreferences.OrganizeFolders := FOrganizeFolders;
  FPreferences.Root := FRootPath;
  FPreferences.History := FLastHistory;
  SaveSession(SessionPath, FTracks, FPreferences);
  FDirty := False;
  lblSaveState.Caption := 'Revisão salva neste computador. Arquivos MP3 permanecem intactos até aplicar.';
end;

procedure TLibraryForm.tmrSaveTimer(Sender: TObject);
begin
  tmrSave.Enabled := False;
  if IsScanning or not FDirty then
    Exit;
  try
    SaveWork;
  except
    on E: Exception do
      lblSaveState.Caption := 'Não foi possível salvar: ' + E.Message;
  end;
end;

procedure TLibraryForm.tmrRefreshTimer(Sender: TObject);
var
  PreviousIndex: Integer;
begin
  tmrRefresh.Enabled := False;
  if IsScanning then
    Exit;
  PreviousIndex := FCurrent;
  RefreshPlan;
  if PreviousIndex <> FCurrent then
    LoadEditor
  else
    UpdateComparison;
end;

procedure TLibraryForm.FormCloseQuery(Sender: TObject; var CanClose: Boolean);
begin
  CanClose := True;
  if FDirty and not IsScanning then
  begin
    try
      SaveWork;
    except
      on E: Exception do
        CanClose := MessageDlg('Revisão não salva',
          E.Message + LineEnding + 'Fechar sem salvar?',
          mtConfirmation, [mbYes, mbNo], 0) = mrYes;
    end;
  end;
end;

end.
