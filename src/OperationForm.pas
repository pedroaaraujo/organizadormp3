unit OperationForm;
{$mode objfpc}{$H+}
interface
uses Classes, SysUtils, Forms, Controls, StdCtrls, ExtCtrls,
  LibraryCore, LibraryOperations, TagWriter;
type
  TOperationForm = class(TForm)
  private
    FTracks: TTracks;
    FRoot, FTemplate: string;
    FUndo: Boolean;
    FOptions: TPanel;
    FFields: array[TTagField] of TCheckBox;
    FRename: TCheckBox;
    FText: TMemo;
    FRun, FCancel: TButton;
    FStatus: TLabel;
    FTimer: TTimer;
    FOperation: TLibraryOperation;
    FJob: TOperationJob;
    procedure BuildUI;
    function SelectedFields: TTagFields;
    procedure Preview(Sender: TObject);
    procedure ExecuteOperation(Sender: TObject);
    procedure CancelOperation(Sender: TObject);
    procedure Poll(Sender: TObject);
    procedure Closing(Sender: TObject; var CanClose: Boolean);
  public
    constructor CreateApply(AOwner: TComponent; const Tracks: TTracks; const Root, Template: string);
    constructor CreateUndo(AOwner: TComponent; const Manifest: string);
    destructor Destroy; override;
    function HistoryPath: string;
    procedure UpdateTracks(var Tracks: TTracks);
  end;
implementation
uses FileSafety;
constructor TOperationForm.CreateApply(AOwner: TComponent; const Tracks: TTracks; const Root, Template: string);
begin
  inherited CreateNew(AOwner,1); FTracks := Copy(Tracks,0,Length(Tracks)); FRoot := Root; FTemplate := Template;
  BuildUI; Preview(nil);
end;
constructor TOperationForm.CreateUndo(AOwner: TComponent; const Manifest: string);
begin
  inherited CreateNew(AOwner,1); FUndo := True; FOperation := TLibraryOperation.Load(Manifest); BuildUI;
  Caption := 'Desfazer alterações'; FOptions.Visible := False;
  FText.Lines.Text := 'Revise a operação abaixo. O desfazer verifica os arquivos atuais e não sobrescreve alterações posteriores.'+LineEnding+FOperation.Summary;
  FRun.Caption := 'Restaurar originais';
end;
procedure TOperationForm.BuildUI;
var BottomPanel: TPanel; Field: TTagField;
const Names: array[TTagField] of string = ('Título','Artista','Álbum','Faixa','Disco','Ano','Capa frontal');
begin
  Caption := 'Aplicar alterações — revisão final'; Width := 1050; Height := 720; Position := poScreenCenter;
  Constraints.MinWidth := 950; Constraints.MinHeight := 550; OnCloseQuery := @Closing;
  FOptions := TPanel.Create(Self); FOptions.Parent := Self; FOptions.Align := alTop; FOptions.Height := 90;
  for Field := Low(TTagField) to High(TTagField) do begin
    FFields[Field] := TCheckBox.Create(Self); FFields[Field].Parent := FOptions;
    FFields[Field].SetBounds(12+Ord(Field)*130,10,130,26); FFields[Field].Caption := Names[Field];
    FFields[Field].Checked := True; FFields[Field].OnChange := @Preview;
  end;
  FRename := TCheckBox.Create(Self); FRename.Parent := FOptions; FRename.SetBounds(12,48,800,26);
  FRename.Caption := 'Renomear arquivos conforme o modelo revisado'; FRename.Checked := True; FRename.OnChange := @Preview;
  BottomPanel := TPanel.Create(Self); BottomPanel.Parent := Self; BottomPanel.Align := alBottom; BottomPanel.Height := 95;
  FStatus := TLabel.Create(Self); FStatus.Parent := BottomPanel; FStatus.SetBounds(12,8,1000,34);
  FStatus.AutoSize := False; FStatus.WordWrap := True;
  FStatus.Caption := 'Campos vazios serão preservados. Uma nova capa marcada substituirá apenas a capa frontal; demais imagens serão mantidas.';
  FRun := TButton.Create(Self); FRun.Parent := BottomPanel; FRun.SetBounds(12,50,310,32);
  FRun.Caption := 'Aplicar com cópias de segurança'; FRun.OnClick := @ExecuteOperation;
  FCancel := TButton.Create(Self); FCancel.Parent := BottomPanel; FCancel.SetBounds(334,50,180,32);
  FCancel.Caption := 'Fechar'; FCancel.OnClick := @CancelOperation;
  FText := TMemo.Create(Self); FText.Parent := Self; FText.Align := alClient; FText.ReadOnly := True; FText.ScrollBars := ssAutoBoth;
  FTimer := TTimer.Create(Self); FTimer.Enabled := False; FTimer.Interval := 150; FTimer.OnTimer := @Poll;
end;
destructor TOperationForm.Destroy;
begin
  if Assigned(FTimer) then FTimer.Enabled := False;
  if Assigned(FJob) then begin FJob.Terminate; FJob.WaitFor; FJob.Free; end;
  FOperation.Free; inherited Destroy;
end;
function TOperationForm.SelectedFields: TTagFields;
var Field: TTagField;
begin Result := []; for Field := Low(TTagField) to High(TTagField) do if FFields[Field].Checked then Include(Result,Field); end;
procedure TOperationForm.Preview(Sender: TObject);
var I, Count: Integer; T: TTrack; PreviewText: string; Fields: TTagFields;
  procedure ShowField(Field: TTagField; const Name, Before, After: string);
  begin
    if (Field in Fields) and (After<>'') and (Before<>After) then PreviewText := PreviewText+'  '+Name+': '+Before+' → '+After+LineEnding;
  end;
begin
  if not Assigned(FText) or FUndo then Exit;
  PreviewText := 'Somente os arquivos selecionados serão processados. O original completo ficará no histórico da biblioteca.'+LineEnding+
    'Itens não suportados ou alterados desde a análise serão bloqueados individualmente.'+LineEnding+LineEnding;
  Fields := SelectedFields; Count := 0;
  for I := 0 to High(FTracks) do if FTracks[I].Selected then begin
    Inc(Count); T := FTracks[I]; PreviewText := PreviewText+T.Path+LineEnding;
    if FRename.Checked then PreviewText := PreviewText+'  Destino: '+ExtractFilePath(T.Path)+T.SuggestedName+LineEnding;
    ShowField(tfTitle,'Título',T.Title,T.SuggestedTitle); ShowField(tfArtist,'Artista',T.Artist,T.SuggestedArtist);
    ShowField(tfAlbum,'Álbum',T.Album,T.SuggestedAlbum); ShowField(tfTrack,'Faixa',T.TrackNumber,T.SuggestedTrack);
    ShowField(tfDisc,'Disco',T.DiscNumber,T.SuggestedDisc); ShowField(tfYear,'Ano',T.Year,T.SuggestedYear);
    if (tfCover in Fields) and (T.ProposedCoverData<>'') then
      PreviewText := PreviewText+'  Capa frontal: '+T.CoverDescription+' | '+T.CoverSource+LineEnding;
    if T.Note<>'' then PreviewText := PreviewText+'  Leitura: '+T.Note+LineEnding;
    PreviewText := PreviewText+LineEnding;
  end;
  FText.Lines.Text := IntToStr(Count)+' arquivos selecionados'+LineEnding+PreviewText;
  FRun.Enabled := (Count>0) and ((Fields<>[]) or FRename.Checked);
end;
procedure TOperationForm.ExecuteOperation(Sender: TObject);
begin
  if Assigned(FJob) then Exit;
  try
    if not FUndo then FOperation := TLibraryOperation.CreatePlan(FTracks,FRoot,FTemplate,SelectedFields,FRename.Checked);
    FJob := TOperationJob.Create(FOperation,FUndo); FJob.Start; FTimer.Enabled := True;
    FOptions.Enabled := False; FRun.Enabled := False; FCancel.Caption := 'Cancelar';
    FStatus.Caption := 'Processando…';
  except on E: Exception do FStatus.Caption := E.Message; end;
end;
procedure TOperationForm.CancelOperation(Sender: TObject);
begin
  if Assigned(FJob) then begin FJob.Terminate; FStatus.Caption := 'Cancelando após concluir a transição atual…'; end
  else ModalResult := mrClose;
end;
procedure TOperationForm.Closing(Sender: TObject; var CanClose: Boolean);
begin
  CanClose := not Assigned(FJob);
  if not CanClose then CancelOperation(nil);
end;
procedure TOperationForm.Poll(Sender: TObject);
var Err: string; WasCancelled: Boolean;
begin
  if not Assigned(FJob) then Exit;
  if not FJob.Done then begin FStatus.Caption := Format('%d de %d arquivos processados',[FOperation.Progress,Length(FOperation.Items)]); Exit; end;
  FTimer.Enabled := False; FJob.WaitFor; Err := FJob.ErrorText; WasCancelled := FJob.Cancelled; FreeAndNil(FJob);
  FText.Lines.Text := FOperation.Summary; FCancel.Caption := 'Fechar';
  FStatus.Caption := 'Operação encerrada. Confira o resultado de cada arquivo. As cópias de segurança foram mantidas.';
  if WasCancelled then FStatus.Caption := 'Operação cancelada. Os itens já concluídos constam no histórico.';
  if Err<>'' then FStatus.Caption := 'Operação interrompida: '+Err;
end;
function TOperationForm.HistoryPath: string;
begin Result := ''; if Assigned(FOperation) then Result := FOperation.Manifest; end;
procedure TOperationForm.UpdateTracks(var Tracks: TTracks);
var I,J: Integer; Item: TOperationItem; T: TTrack;
begin
  if not Assigned(FOperation) or Assigned(FJob) then Exit;
  for I := 0 to High(FOperation.Items) do begin
    Item := FOperation.Items[I];
    if (Item.State<>'applied') and (Item.State<>'restored') then Continue;
    for J := 0 to High(Tracks) do if (Tracks[J].Path=Item.Source) or (Tracks[J].Path=Item.Target) then begin
      T := Default(TTrack); if Item.State='applied' then T.Path := Item.Target else T.Path := Item.Source;
      try
        ReadTags(T); T.SourceHash := FileDigest(T.Path); Suggest(T); T.Selected := False;
        if Item.State='applied' then begin
          T.RecordingID := Tracks[J].RecordingID; T.ReleaseID := Tracks[J].ReleaseID;
          T.SuggestedCoverURL := Tracks[J].SuggestedCoverURL;
        end;
        Tracks[J] := T;
      except on E: Exception do begin Tracks[J].SourceHash := ''; Tracks[J].Note := 'Analise novamente: '+E.Message; end; end;
      Break;
    end;
  end;
end;
end.
