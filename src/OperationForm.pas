unit OperationForm;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, ExtCtrls, ComCtrls, Grids, Graphics,
  LibraryCore, LibraryOperations, LibraryService, TagWriter;

type
  TOperationForm = class(TForm)
    pnlOptions: TPanel;
    lblFields: TLabel;
    chkTitle: TCheckBox;
    chkArtist: TCheckBox;
    chkAlbum: TCheckBox;
    chkTrack: TCheckBox;
    chkDisc: TCheckBox;
    chkYear: TCheckBox;
    chkCover: TCheckBox;
    chkRename: TCheckBox;
    chkOrganizeFolders: TCheckBox;
    chkVerifyID3: TCheckBox;
    btnRehearse: TButton;
    pnlSummaryBar: TPanel;
    lblSummary: TLabel;
    pcResults: TPageControl;
    tsSummary: TTabSheet;
    gridItems: TStringGrid;
    tsDetails: TTabSheet;
    memDetails: TMemo;
    pnlBottom: TPanel;
    lblStatus: TLabel;
    pbProgress: TProgressBar;
    btnRun: TButton;
    btnCancel: TButton;
    tmrPoll: TTimer;
    procedure OptionChanged(Sender: TObject);
    procedure btnRehearseClick(Sender: TObject);
    procedure btnRunClick(Sender: TObject);
    procedure btnCancelClick(Sender: TObject);
    procedure tmrPollTimer(Sender: TObject);
    procedure FormCloseQuery(Sender: TObject; var CanClose: Boolean);
    procedure gridItemsPrepareCanvas(Sender: TObject; aCol, aRow: Integer; aState: TGridDrawState);
  private
    FTracks: TTracks;
    FRoot: string;
    FManifest: string;
    FTemplate: string;
    FFolderTemplate: string;
    FDeviceProfile: TDeviceProfile;
    FUndo: Boolean;
    FOperation: TLibraryOperation;
    FJob: TOperationJob;
    procedure SetupGridHeaders;
    function SelectedFields: TTagFields;
    procedure RunRehearsal;
    procedure RefreshUndoRehearsal;
    procedure PopulateOperationGrid;
  public
    constructor CreateApply(AOwner: TComponent; const Tracks: TTracks;
      const Root, Template: string;
      const FolderTemplate: string = ''; OrganizeFolders: Boolean = False;
      DeviceProfile: TDeviceProfile = dpStandard);
    constructor CreateUndo(AOwner: TComponent; const Manifest: string);
    destructor Destroy; override;
    function HistoryPath: string;
    procedure UpdateTracks(var Tracks: TTracks);
  end;

implementation

{$R *.lfm}

uses
  FileSafety;

procedure TOperationForm.SetupGridHeaders;
begin
  gridItems.ColCount := 5;
  gridItems.Cells[0, 0] := 'Status';
  gridItems.Cells[1, 0] := 'Origem';
  gridItems.Cells[2, 0] := 'Destino';
  gridItems.Cells[3, 0] := 'Ações';
  gridItems.Cells[4, 0] := 'Observação / Motivo';
  gridItems.ColWidths[0] := 125;
  gridItems.ColWidths[1] := 260;
  gridItems.ColWidths[2] := 290;
  gridItems.ColWidths[3] := 150;
  gridItems.ColWidths[4] := 210;
end;

constructor TOperationForm.CreateApply(AOwner: TComponent; const Tracks: TTracks;
  const Root, Template: string;
  const FolderTemplate: string = ''; OrganizeFolders: Boolean = False;
  DeviceProfile: TDeviceProfile = dpStandard);
begin
  inherited Create(AOwner);
  FTracks := Copy(Tracks, 0, Length(Tracks));
  FRoot := Root;
  FTemplate := Template;
  FFolderTemplate := Trim(FolderTemplate);
  FDeviceProfile := DeviceProfile;
  FUndo := False;

  if FDeviceProfile = dpSnowSkyEchoMini then
    Caption := 'Ensaio e aplicação — Perfil SnowSky Echo Mini'
  else
    Caption := 'Ensaio e aplicação — revisão final';
  SetupGridHeaders;

  chkOrganizeFolders.Enabled := FFolderTemplate <> '';
  chkOrganizeFolders.Checked := OrganizeFolders and (FFolderTemplate <> '');
  if FFolderTemplate <> '' then
    chkOrganizeFolders.Caption := 'Organizar em subpastas (' + FFolderTemplate + ')'
  else
    chkOrganizeFolders.Caption := 'Organizar em subpastas (modelo não configurado)';

  RunRehearsal;
end;

constructor TOperationForm.CreateUndo(AOwner: TComponent; const Manifest: string);
begin
  inherited Create(AOwner);
  FUndo := True;
  FManifest := ExpandFileName(Manifest);
  Caption := 'Ensaio e desfazer alterações';
  pnlOptions.Visible := False;
  btnRun.Caption := 'Restaurar originais';
  SetupGridHeaders;
  RefreshUndoRehearsal;
end;

destructor TOperationForm.Destroy;
begin
  if Assigned(tmrPoll) then
    tmrPoll.Enabled := False;
  if Assigned(FJob) then
  begin
    FJob.Terminate;
    FJob.WaitFor;
    FreeAndNil(FJob);
  end;
  FOperation.Free;
  inherited Destroy;
end;

function TOperationForm.SelectedFields: TTagFields;
begin
  Result := [];
  if chkTitle.Checked then Include(Result, tfTitle);
  if chkArtist.Checked then Include(Result, tfArtist);
  if chkAlbum.Checked then Include(Result, tfAlbum);
  if chkTrack.Checked then Include(Result, tfTrack);
  if chkDisc.Checked then Include(Result, tfDisc);
  if chkYear.Checked then Include(Result, tfYear);
  if chkCover.Checked then Include(Result, tfCover);
end;

procedure TOperationForm.OptionChanged(Sender: TObject);
begin
  if FUndo or not Assigned(gridItems) then
    Exit;
  RunRehearsal;
end;

procedure TOperationForm.btnRehearseClick(Sender: TObject);
begin
  RunRehearsal;
end;

procedure TOperationForm.RunRehearsal;
var
  Service: TLibraryService;
  Report: TRehearsalReport;
  Fields: TTagFields;
  I: Integer;
  ActionsText: string;
begin
  if FUndo then
    Exit;

  Fields := SelectedFields;
  if (Fields = []) and not chkRename.Checked and not chkOrganizeFolders.Checked then
  begin
    lblSummary.Caption := 'Selecione ao menos um campo de tag, renomeação ou organização em pastas.';
    gridItems.RowCount := 2;
    gridItems.Rows[1].Clear;
    memDetails.Clear;
    btnRun.Enabled := False;
    Exit;
  end;

  Service := TLibraryService.Create('');
  try
    Service.Tracks := Copy(FTracks, 0, Length(FTracks));
    Service.Preferences.Root := FRoot;
    Service.Preferences.NameTemplate := FTemplate;
    Service.Preferences.FolderTemplate := FFolderTemplate;
    Service.Preferences.OrganizeFolders := chkOrganizeFolders.Checked;
    Service.Preferences.DeviceProfile := FDeviceProfile;

    try
      Report := Service.RehearseApply(
        Fields,
        chkRename.Checked,
        chkOrganizeFolders.Checked,
        chkVerifyID3.Checked,
        FTemplate,
        FFolderTemplate
      );
    except
      on E: Exception do
      begin
        lblSummary.Caption := 'Erro no ensaio: ' + E.Message;
        memDetails.Lines.Text := E.Message;
        btnRun.Enabled := False;
        Exit;
      end;
    end;

    lblSummary.Caption := Format(
      'ENSAIO (sem alterar o disco): %d selecionado(s) | %d pronto(s) | %d sem mudança | %d bloqueado(s) | %d pasta(s) a criar',
      [Report.TotalSelected, Report.ReadyCount, Report.UnchangedCount,
       Report.BlockedCount, Length(Report.DirectoriesToCreate)]
    );

    if Length(Report.Items) = 0 then
    begin
      gridItems.RowCount := 2;
      gridItems.Rows[1].Clear;
    end
    else
    begin
      gridItems.RowCount := Length(Report.Items) + 1;
      for I := 0 to High(Report.Items) do
      begin
        gridItems.Cells[0, I + 1] := RehearsalStatusText(Report.Items[I].Status);
        gridItems.Cells[1, I + 1] := ExtractFileName(Report.Items[I].SourcePath);
        if Report.Items[I].TargetPath <> Report.Items[I].SourcePath then
          gridItems.Cells[2, I + 1] := Report.Items[I].TargetPath
        else
          gridItems.Cells[2, I + 1] := '(mesmo caminho)';

        ActionsText := '';
        if Report.Items[I].WillWriteTags then ActionsText := ActionsText + 'Tags ';
        if Report.Items[I].WillUpdateCover then ActionsText := ActionsText + 'Capa ';
        if Report.Items[I].WillRename then ActionsText := ActionsText + 'Nome ';
        if Report.Items[I].WillMoveFolder then ActionsText := ActionsText + 'Pasta';
        if ActionsText = '' then ActionsText := 'Nenhuma';
        gridItems.Cells[3, I + 1] := Trim(ActionsText);
        gridItems.Cells[4, I + 1] := Report.Items[I].Reason;
      end;
    end;

    memDetails.Lines.Text := FormatRehearsalReport(Report);
    btnRun.Enabled := (Report.TotalSelected > 0) and (Report.BlockedCount = 0) and
                      ((Fields <> []) or chkRename.Checked or chkOrganizeFolders.Checked);
    if Report.BlockedCount > 0 then
      lblStatus.Caption := Format('Há %d arquivo(s) bloqueado(s). Corrija ou desmarque-os antes de aplicar.', [Report.BlockedCount])
    else
      lblStatus.Caption := 'Ensaio aprovado. Nenhum arquivo foi modificado ainda. Clique em "Aplicar com cópias de segurança" para gravar.';
  finally
    Service.Free;
  end;
end;

procedure TOperationForm.RefreshUndoRehearsal;
var
  Service: TLibraryService;
  Report: TUndoRehearsalReport;
  I: Integer;
begin
  Service := TLibraryService.Create('');
  try
    try
      Report := Service.RehearseUndo(FManifest);
    except
      on E: Exception do
      begin
        lblSummary.Caption := 'Erro ao inspecionar histórico: ' + E.Message;
        memDetails.Lines.Text := E.Message;
        btnRun.Enabled := False;
        Exit;
      end;
    end;

    lblSummary.Caption := Format(
      'ENSAIO DE DESFAZER (sem alterar o disco): %d restaurável(is) | %d já restaurado(s) | %d bloqueado(s)',
      [Report.RestorableCount, Report.AlreadyRestoredCount, Report.BlockedCount]
    );

    if Length(Report.Items) = 0 then
    begin
      gridItems.RowCount := 2;
      gridItems.Rows[1].Clear;
    end
    else
    begin
      gridItems.RowCount := Length(Report.Items) + 1;
      for I := 0 to High(Report.Items) do
      begin
        gridItems.Cells[0, I + 1] := Report.Items[I].Action;
        gridItems.Cells[1, I + 1] := ExtractFileName(Report.Items[I].TargetPath);
        gridItems.Cells[2, I + 1] := Report.Items[I].SourcePath;
        gridItems.Cells[3, I + 1] := Report.Items[I].CurrentState;
        gridItems.Cells[4, I + 1] := Report.Items[I].Reason;
      end;
    end;

    memDetails.Lines.Text := FormatUndoRehearsalReport(Report);
    btnRun.Enabled := (Report.RestorableCount > 0) or (Report.AlreadyRestoredCount > 0);
    if Report.BlockedCount > 0 then
      lblStatus.Caption := 'Alguns itens estão bloqueados (alteração posterior ou backup inválido) e serão preservados.'
    else
      lblStatus.Caption := 'Histórico íntegro. Clique em "Restaurar originais" para desfazer esta operação.';
  finally
    Service.Free;
  end;
end;

procedure TOperationForm.PopulateOperationGrid;
var
  I: Integer;
  StateLabel: string;
begin
  if not Assigned(FOperation) then
    Exit;

  if Length(FOperation.Items) = 0 then
  begin
    gridItems.RowCount := 2;
    gridItems.Rows[1].Clear;
    Exit;
  end;

  gridItems.RowCount := Length(FOperation.Items) + 1;
  for I := 0 to High(FOperation.Items) do
  begin
    case FOperation.Items[I].State of
      'pending': StateLabel := 'Pendente';
      'prepared': StateLabel := 'Preparado';
      'applied': StateLabel := 'Aplicado';
      'restored': StateLabel := 'Restaurado';
      'unchanged': StateLabel := 'Sem mudança';
      'cancelled': StateLabel := 'Cancelado';
      'restore_failed': StateLabel := 'Restauração bloqueada';
    else
      StateLabel := 'Falhou';
    end;
    gridItems.Cells[0, I + 1] := StateLabel;
    gridItems.Cells[1, I + 1] := ExtractFileName(FOperation.Items[I].Source);
    gridItems.Cells[2, I + 1] := FOperation.Items[I].Target;
    gridItems.Cells[3, I + 1] := FOperation.Items[I].State;
    gridItems.Cells[4, I + 1] := FOperation.Items[I].ErrorText;
  end;
end;

procedure TOperationForm.btnRunClick(Sender: TObject);
begin
  if Assigned(FJob) then
    Exit;
  try
    if not FUndo then
    begin
      FreeAndNil(FOperation);
      FOperation := TLibraryOperation.CreatePlan(
        FTracks, FRoot, FTemplate, SelectedFields,
        chkRename.Checked, FFolderTemplate, chkOrganizeFolders.Checked, FDeviceProfile
      );
    end
    else if not Assigned(FOperation) then
      FOperation := TLibraryOperation.Load(FManifest);
    pbProgress.Min := 0;
    pbProgress.Max := Length(FOperation.Items);
    pbProgress.Position := 0;
    FJob := TOperationJob.Create(FOperation, FUndo);
    FJob.Start;
    tmrPoll.Enabled := True;
    pnlOptions.Enabled := False;
    btnRun.Enabled := False;
    btnCancel.Caption := 'Cancelar';
    lblStatus.Caption := 'Processando com backup integral…';
  except
    on E: Exception do
      lblStatus.Caption := E.Message;
  end;
end;

procedure TOperationForm.btnCancelClick(Sender: TObject);
begin
  if Assigned(FJob) then
  begin
    FJob.Terminate;
    lblStatus.Caption := 'Cancelando após concluir a transição atual…';
  end
  else
    ModalResult := mrClose;
end;

procedure TOperationForm.FormCloseQuery(Sender: TObject; var CanClose: Boolean);
begin
  CanClose := not Assigned(FJob);
  if not CanClose then
    btnCancelClick(nil);
end;

procedure TOperationForm.tmrPollTimer(Sender: TObject);
var
  Err: string;
  WasCancelled: Boolean;
begin
  if not Assigned(FJob) then
    Exit;
  if not FJob.Done then
  begin
    pbProgress.Position := FOperation.Progress;
    lblStatus.Caption := Format('%d de %d arquivo(s) processado(s)…',
      [FOperation.Progress, Length(FOperation.Items)]);
    Exit;
  end;

  tmrPoll.Enabled := False;
  FJob.WaitFor;
  Err := FJob.ErrorText;
  WasCancelled := FJob.Cancelled;
  FreeAndNil(FJob);

  pbProgress.Position := pbProgress.Max;
  PopulateOperationGrid;
  memDetails.Lines.Text := FOperation.Summary;
  btnCancel.Caption := 'Fechar';
  lblSummary.Caption := 'Operação concluída — confira o resultado de cada arquivo abaixo.';
  lblStatus.Caption := 'As cópias de segurança originais foram mantidas no histórico da biblioteca.';
  if WasCancelled then
    lblStatus.Caption := 'Operação cancelada. Os itens já concluídos constam no histórico.';
  if Err <> '' then
    lblStatus.Caption := 'Operação interrompida: ' + Err;
end;

procedure TOperationForm.gridItemsPrepareCanvas(Sender: TObject; aCol, aRow: Integer; aState: TGridDrawState);
var
  StatusText: string;
begin
  if (aRow = 0) or (gdSelected in aState) then
    Exit;
  StatusText := LowerCase(gridItems.Cells[0, aRow]);
  if (Pos('bloqueado', StatusText) > 0) or (Pos('falhou', StatusText) > 0) then
    gridItems.Canvas.Brush.Color := $00E8E8FF
  else if (Pos('pronto', StatusText) > 0) or (Pos('aplicado', StatusText) > 0) or
          (Pos('restaurado', StatusText) > 0) or (Pos('restaurar', StatusText) > 0) then
    gridItems.Canvas.Brush.Color := $00E8F8E8
  else if (aRow mod 2) = 0 then
    gridItems.Canvas.Brush.Color := $00F7F7F7;
end;

function TOperationForm.HistoryPath: string;
begin
  Result := FManifest;
  if Assigned(FOperation) and (FOperation.Manifest <> '') then
    Result := FOperation.Manifest;
end;

procedure TOperationForm.UpdateTracks(var Tracks: TTracks);
var
  I, J: Integer;
  Item: TOperationItem;
  T: TTrack;
begin
  if not Assigned(FOperation) or Assigned(FJob) then
    Exit;
  for I := 0 to High(FOperation.Items) do
  begin
    Item := FOperation.Items[I];
    if (Item.State <> 'applied') and (Item.State <> 'restored') then
      Continue;
    for J := 0 to High(Tracks) do
    begin
      if (ExpandFileName(Tracks[J].Path) = Item.Source) or
         (ExpandFileName(Tracks[J].Path) = Item.Target) then
      begin
        T := Default(TTrack);
        if Item.State = 'applied' then
          T.Path := Item.Target
        else
          T.Path := Item.Source;
        try
          ReadTags(T);
          T.SourceHash := FileDigest(T.Path);
          Suggest(T);
          T.Selected := False;
          if Item.State = 'applied' then
          begin
            T.RecordingID := Tracks[J].RecordingID;
            T.ReleaseID := Tracks[J].ReleaseID;
            T.SuggestedCoverURL := Tracks[J].SuggestedCoverURL;
          end;
          Tracks[J] := T;
        except
          on E: Exception do
          begin
            Tracks[J].SourceHash := '';
            Tracks[J].Note := 'Analise novamente: ' + E.Message;
          end;
        end;
        Break;
      end;
    end;
  end;
end;

end.
