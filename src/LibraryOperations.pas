unit LibraryOperations;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, LibraryCore, LibraryReview, FileSafety, TagWriter;

type
  TOperationItem = record
    Source: string;
    Target: string;
    BeforeHash: string;
    AfterHash: string;
    State: string;
    ErrorText: string;
    Proposal: TTrack;
  end;

  TOperationItems = array of TOperationItem;

  TLibraryOperation = class
  private
    FRoot: string;
    FID: string;
    FFolder: string;
    FManifest: string;
    FFields: TTagFields;
    FDeviceProfile: TDeviceProfile;
    FItems: TOperationItems;
    FDoneCount: LongInt;
    FLock: TFileStream;
    procedure AcquireRootLock;
    function SourceArtifact(Index: Integer; const Suffix: string): string;
    function TargetArtifact(Index: Integer; const Suffix: string): string;
    function Backup(Index: Integer): string;
    procedure SaveManifest;
    procedure LogState(Index: Integer);
    procedure ApplyOne(Index: Integer; Stop: TStopCheck);
    procedure RestoreOne(Index: Integer; Stop: TStopCheck);
    procedure CreateHistory;
  public
    constructor CreatePlan(const Tracks: TTracks; const Root, Template: string;
      Fields: TTagFields; RenameFiles: Boolean;
      const FolderTemplate: string = ''; OrganizeFolders: Boolean = False;
      DeviceProfile: TDeviceProfile = dpStandard);
    constructor Load(const Manifest: string);
    destructor Destroy; override;
    procedure Apply(Stop: TStopCheck = nil);
    procedure Undo(Stop: TStopCheck = nil);
    function Summary: string;
    function Progress: Integer;
    property Manifest: string read FManifest;
    property OperationID: string read FID;
    property Root: string read FRoot;
    property Items: TOperationItems read FItems;
  end;

  TOperationJob = class(TThread)
  private
    FOperation: TLibraryOperation;
    FUndo: Boolean;
    FDone: LongInt;
    function Stopped: Boolean;
  protected
    procedure Execute; override;
    procedure DoTerminate; override;
  public
    ErrorText: string;
    Cancelled: Boolean;
    constructor Create(Operation: TLibraryOperation; Undo: Boolean);
    function Done: Boolean;
  end;

implementation

uses
  fpjson, jsonparser;

function WithinRoot(const Path, Root: string): Boolean;
var
  P, R: string;
begin
  P := ExpandFileName(Path);
  R := IncludeTrailingPathDelimiter(ExpandFileName(Root));
  {$IFDEF WINDOWS}
  P := UTF8Encode(UnicodeLowerCase(UTF8Decode(P)));
  R := UTF8Encode(UnicodeLowerCase(UTF8Decode(R)));
  {$ENDIF}
  Result := Copy(P, 1, Length(R)) = R;
end;

function ValidDigest(const S: string): Boolean;
var
  I: Integer;
begin
  Result := False;
  if Length(S) <> 40 then
    Exit;
  for I := 1 to Length(S) do
    if not (S[I] in ['0'..'9', 'a'..'f', 'A'..'F']) then
      Exit;
  Result := True;
end;

procedure RemoveMatching(const Path, Hash: string);
begin
  if FileExists(Path) and (Hash <> '') and (FileDigest(Path) = Hash) then
    DeleteFile(Path);
end;

constructor TLibraryOperation.CreatePlan(const Tracks: TTracks; const Root, Template: string;
  Fields: TTagFields; RenameFiles: Boolean;
  const FolderTemplate: string = ''; OrganizeFolders: Boolean = False;
  DeviceProfile: TDeviceProfile = dpStandard);
var
  CopyTracks: TTracks;
  I, J, N: Integer;
  ID: TGUID;
  UseFolders: Boolean;
begin
  inherited Create;
  FRoot := ExcludeTrailingPathDelimiter(ExpandFileName(Root));
  FFields := Fields;
  FDeviceProfile := DeviceProfile;
  UseFolders := OrganizeFolders and (Trim(FolderTemplate) <> '');

  if (Fields = []) and not RenameFiles and not UseFolders then
    raise Exception.Create('Selecione tags, renomeação ou organização em pastas.');

  RequirePlainParents(IncludeTrailingPathDelimiter(FRoot) + 'placeholder');
  CopyTracks := Copy(Tracks, 0, Length(Tracks));

  if RenameFiles or UseFolders then
    ValidatePlan(CopyTracks, Template, FRoot, FolderTemplate, UseFolders, RenameFiles);

  for I := 0 to High(CopyTracks) do
  begin
    if not CopyTracks[I].Selected then
      Continue;

    if (RenameFiles or UseFolders) and (CopyTracks[I].Conflict <> '') then
      raise Exception.Create(ExtractFileName(CopyTracks[I].Path) + ': ' + CopyTracks[I].Conflict);

    if not WithinRoot(CopyTracks[I].Path, FRoot) then
      raise Exception.Create('Arquivo fora da pasta analisada.');

    if not ValidDigest(CopyTracks[I].SourceHash) then
      raise Exception.Create('Analise novamente o arquivo antes de aplicar: ' + CopyTracks[I].Path);

    N := Length(FItems);
    SetLength(FItems, N + 1);
    FItems[N].Proposal := CopyTracks[I];
    FItems[N].Source := ExpandFileName(CopyTracks[I].Path);

    if RenameFiles or UseFolders then
      FItems[N].Target := ExpandFileName(CopyTracks[I].SuggestedTargetPath)
    else
      FItems[N].Target := FItems[N].Source;

    if not WithinRoot(FItems[N].Target, FRoot) then
      raise Exception.Create('Destino fora da pasta analisada: ' + FItems[N].Target);

    for J := 0 to N - 1 do
    begin
      if (FItems[J].Source = FItems[N].Source) or (FItems[J].Target = FItems[N].Target) then
        raise Exception.Create('Arquivo ou destino repetido no plano.');
    end;

    FItems[N].BeforeHash := CopyTracks[I].SourceHash;
    FItems[N].State := 'pending';
  end;

  if Length(FItems) = 0 then
    raise Exception.Create('Nenhum arquivo selecionado.');

  ID := Default(TGUID);
  CreateGUID(ID);
  FID := Copy(GUIDToString(ID), 2, 36);
end;

function TLibraryOperation.SourceArtifact(Index: Integer; const Suffix: string): string;
begin
  Result := ExtractFilePath(FItems[Index].Source) + '.mp3org-' + FID + '-' + IntToStr(Index) + '.' + Suffix;
end;

function TLibraryOperation.TargetArtifact(Index: Integer; const Suffix: string): string;
begin
  Result := ExtractFilePath(FItems[Index].Target) + '.mp3org-' + FID + '-' + IntToStr(Index) + '.' + Suffix;
end;

function TLibraryOperation.Backup(Index: Integer): string;
begin
  Result := IncludeTrailingPathDelimiter(FFolder) + IntToStr(Index) + '.original.bin';
end;

destructor TLibraryOperation.Destroy;
begin
  FLock.Free;
  inherited Destroy;
end;

procedure TLibraryOperation.AcquireRootLock;
var
  Path: string;
  NewFile: TExclusiveStream;
begin
  if Assigned(FLock) then
    Exit;

  Path := FRoot + PathDelim + '.organizador-mp3' + PathDelim + 'operation.lock';
  RequirePlainParents(Path);
  if not FileExists(Path) then
  begin
    NewFile := TExclusiveStream.Create(Path);
    NewFile.Free;
  end;
  RequireRegularFile(Path);
  try
    FLock := TFileStream.Create(Path, fmOpenReadWrite or fmShareExclusive);
  except
    on E: Exception do
      raise Exception.Create('Outra operação está usando esta biblioteca ou o bloqueio não está acessível.');
  end;
end;

procedure TLibraryOperation.CreateHistory;
  procedure MakeDirChecked(const Path: string);
  begin
    RequirePlainParents(Path);
    if not DirectoryExists(Path) and not CreateDir(Path) then
      raise Exception.Create('Não foi possível criar histórico: ' + Path);
    RequirePlainParents(IncludeTrailingPathDelimiter(Path) + 'placeholder');
  end;
begin
  MakeDirChecked(FRoot + PathDelim + '.organizador-mp3');
  AcquireRootLock;
  MakeDirChecked(FRoot + PathDelim + '.organizador-mp3' + PathDelim + 'historico');
  FFolder := FRoot + PathDelim + '.organizador-mp3' + PathDelim + 'historico' + PathDelim + FID;
  if not CreateDir(FFolder) then
    raise Exception.Create('Não foi possível reservar uma pasta de histórico.');
  FManifest := IncludeTrailingPathDelimiter(FFolder) + 'operation.json';
  SaveManifest;
end;

procedure TLibraryOperation.SaveManifest;
var
  RootObj, Entry: TJSONObject;
  List: TJSONArray;
  I: Integer;
  S: RawByteString;
  Output: TExclusiveStream;
begin
  RootObj := TJSONObject.Create;
  try
    RootObj.Add('format', 1);
    RootObj.Add('id', FID);
    RootObj.Add('root', FRoot);
    List := TJSONArray.Create;
    RootObj.Add('files', List);
    for I := 0 to High(FItems) do
    begin
      Entry := TJSONObject.Create;
      Entry.Add('source', FItems[I].Source);
      Entry.Add('target', FItems[I].Target);
      Entry.Add('before', FItems[I].BeforeHash);
      List.Add(Entry);
    end;
    S := RootObj.AsJSON;
    Output := TExclusiveStream.Create(FManifest);
    try
      Output.WriteBuffer(S[1], Length(S));
      Output.Flush;
    finally
      Output.Free;
    end;
  finally
    RootObj.Free;
  end;
end;

procedure TLibraryOperation.LogState(Index: Integer);
var
  Entry: TJSONObject;
  S: RawByteString;
  Stream: TFileStream;
  C: Char;
  Path: string;
  NewFile: TExclusiveStream;
begin
  C := #0;
  Path := IncludeTrailingPathDelimiter(FFolder) + 'events.jsonl';
  if not FileExists(Path) then
  begin
    NewFile := TExclusiveStream.Create(Path);
    NewFile.Free;
  end;
  Stream := TFileStream.Create(Path, fmOpenReadWrite or fmShareExclusive);
  try
    { Discard only a trailing incomplete event left by an interrupted write. }
    while Stream.Size > 0 do
    begin
      Stream.Position := Stream.Size - 1;
      Stream.ReadBuffer(C, 1);
      if C = #10 then
        Break;
      Stream.Size := Stream.Size - 1;
    end;
    Stream.Position := Stream.Size;
    Entry := TJSONObject.Create;
    try
      Entry.Add('index', Index);
      Entry.Add('state', FItems[Index].State);
      Entry.Add('after', FItems[Index].AfterHash);
      Entry.Add('error', FItems[Index].ErrorText);
      S := Entry.AsJSON + #10;
      Stream.WriteBuffer(S[1], Length(S));
      if not FileFlush(Stream.Handle) then
        raise Exception.Create('Falha ao sincronizar o histórico.');
    finally
      Entry.Free;
    end;
  finally
    Stream.Free;
  end;
end;

constructor TLibraryOperation.Load(const Manifest: string);
var
  RootData: TJSONData;
  List: TJSONArray;
  Obj: TJSONObject;
  Lines: TStringList;
  I, J, P: Integer;
  Raw, Line, EventsPath: string;
  EventsStream: TFileStream;
begin
  inherited Create;
  FManifest := ExpandFileName(Manifest);
  FFolder := ExtractFileDir(FManifest);
  RequireRegularFile(FManifest);
  Lines := TStringList.Create;
  try
    Lines.LoadFromFile(FManifest);
    if Length(Lines.Text) > 16 * 1024 * 1024 then
      raise Exception.Create('Histórico muito grande.');

    RootData := GetJSON(Lines.Text);
    try
      if RootData.JSONType <> jtObject then
        raise Exception.Create('Histórico inválido.');
      Obj := TJSONObject(RootData);
      if Obj.Get('format', 0) <> 1 then
        raise Exception.Create('Formato de histórico não suportado.');
      FID := Obj.Get('id', '');
      FRoot := Obj.Get('root', '');
      if Length(FID) <> 36 then
        raise Exception.Create('Identificador de histórico inválido.');
      for I := 1 to Length(FID) do
        if not (FID[I] in ['0'..'9', 'a'..'f', 'A'..'F', '-']) then
          raise Exception.Create('Identificador inválido.');
      if (FRoot = '') or (FRoot <> ExcludeTrailingPathDelimiter(ExpandFileName(FRoot))) then
        raise Exception.Create('Pasta de origem inválida.');
      RequirePlainParents(IncludeTrailingPathDelimiter(FRoot) + 'placeholder');
      if FFolder <> FRoot + PathDelim + '.organizador-mp3' + PathDelim + 'historico' + PathDelim + FID then
        raise Exception.Create('Mantenha o histórico em sua pasta original.');

      List := Obj.Arrays['files'];
      if (List.Count = 0) or (List.Count > 100000) then
        raise Exception.Create('Lista do histórico inválida.');

      SetLength(FItems, List.Count);
      for I := 0 to List.Count - 1 do
      begin
        Obj := List.Objects[I];
        FItems[I].Source := Obj.Get('source', '');
        FItems[I].Target := Obj.Get('target', '');
        FItems[I].BeforeHash := Obj.Get('before', '');
        FItems[I].State := 'pending';
        if not WithinRoot(FItems[I].Source, FRoot) or
           (FItems[I].Source <> ExpandFileName(FItems[I].Source)) or
           not WithinRoot(FItems[I].Target, FRoot) or
           (FItems[I].Target <> ExpandFileName(FItems[I].Target)) or
           not ValidDigest(FItems[I].BeforeHash) then
          raise Exception.Create('Caminhos ou assinatura inválidos no histórico.');
        for J := 0 to I - 1 do
          if (FItems[J].Source = FItems[I].Source) or (FItems[J].Target = FItems[I].Target) then
            raise Exception.Create('Caminhos repetidos no histórico.');
      end;
    finally
      RootData.Free;
    end;

    AcquireRootLock;
    EventsPath := IncludeTrailingPathDelimiter(FFolder) + 'events.jsonl';
    if FileExists(EventsPath) then
    begin
      RequireRegularFile(EventsPath);
      Raw := '';
      { TStringList normalizes final newlines; read raw bytes to spot partial writes. }
      EventsStream := TFileStream.Create(EventsPath, fmOpenRead or fmShareDenyWrite);
      try
        if EventsStream.Size > 16 * 1024 * 1024 then
          raise Exception.Create('Diário muito grande.');
        SetLength(Raw, EventsStream.Size);
        if EventsStream.Size > 0 then
          EventsStream.ReadBuffer(Raw[1], EventsStream.Size);
      finally
        EventsStream.Free;
      end;

      P := Pos(#10, Raw);
      while P > 0 do
      begin
        Line := Copy(Raw, 1, P - 1);
        Delete(Raw, 1, P);
        RootData := GetJSON(Line);
        try
          if RootData.JSONType <> jtObject then
            raise Exception.Create('Evento inválido.');
          Obj := TJSONObject(RootData);
          I := Obj.Get('index', -1);
          if (I < 0) or (I > High(FItems)) then
            raise Exception.Create('Índice de evento inválido.');
          FItems[I].State := Obj.Get('state', '');
          FItems[I].AfterHash := Obj.Get('after', '');
          FItems[I].ErrorText := Obj.Get('error', '');
          if (FItems[I].AfterHash <> '') and not ValidDigest(FItems[I].AfterHash) then
            raise Exception.Create('Assinatura de evento inválida.');
        finally
          RootData.Free;
        end;
        P := Pos(#10, Raw);
      end;
    end;
  finally
    Lines.Free;
  end;
end;

procedure TLibraryOperation.ApplyOne(Index: Integer; Stop: TStopCheck);
var
  Item: TOperationItem;
  Output: TExclusiveStream;
  A, B: TFileStream;
  BeforeAudio, AfterAudio, StagePath, RollbackPath: string;
  Verified: TTrack;
begin
  Item := FItems[Index];
  CheckStop(Stop);
  RequireRegularFile(Item.Source);

  if (FileGetAttr(Item.Source) and faReadOnly) <> 0 then
    raise Exception.Create('Arquivo somente para leitura.');
  if FileDigest(Item.Source, Stop) <> Item.BeforeHash then
    raise Exception.Create('O arquivo mudou desde a análise. Analise novamente.');
  if (Item.Target <> Item.Source) and (FileExists(Item.Target) or DirectoryExists(Item.Target)) then
    raise Exception.Create('O destino já está ocupado.');

  CopyExclusive(Item.Source, Backup(Index), Stop);
  if FileDigest(Backup(Index), Stop) <> Item.BeforeHash then
    raise Exception.Create('O arquivo mudou durante a cópia de segurança.');

  if ExtractFileDir(Item.Source) <> ExtractFileDir(Item.Target) then
    EnsureSubdirectoriesWithinRoot(FRoot, ExtractFileDir(Item.Target));

  StagePath := TargetArtifact(Index, 'stage');
  RollbackPath := SourceArtifact(Index, 'rollback');

  if FFields = [] then
    CopyExclusive(Backup(Index), StagePath, Stop)
  else
  begin
    Output := TExclusiveStream.Create(StagePath);
    try
      WriteTagCopy(Backup(Index), Output, Item.Proposal, FFields, Stop, FDeviceProfile);
      Output.Flush;
    finally
      Output.Free;
    end;
    PreserveFileInfo(Backup(Index), StagePath);

    A := TFileStream.Create(Backup(Index), fmOpenRead or fmShareDenyWrite);
    try
      BeforeAudio := StreamDigest(A, AudioStart(Backup(Index)), Stop);
    finally
      A.Free;
    end;

    B := TFileStream.Create(StagePath, fmOpenRead or fmShareDenyWrite);
    try
      AfterAudio := StreamDigest(B, AudioStart(StagePath), Stop);
    finally
      B.Free;
    end;

    if BeforeAudio <> AfterAudio then
      raise Exception.Create('A verificação do áudio falhou; original preservado.');

    if (tfCover in FFields) and (Item.Proposal.ProposedCoverData <> '') and
       (ReadFrontCover(StagePath) <> Item.Proposal.ProposedCoverData) then
      raise Exception.Create('A releitura da capa divergiu da proposta; original preservado.');

    Verified := Default(TTrack);
    Verified.Path := StagePath;
    ReadTags(Verified);
    if ((tfTitle in FFields) and (Item.Proposal.SuggestedTitle <> '') and (Verified.Title <> Item.Proposal.SuggestedTitle)) or
       ((tfArtist in FFields) and (Item.Proposal.SuggestedArtist <> '') and (Verified.Artist <> Item.Proposal.SuggestedArtist)) or
       ((tfAlbum in FFields) and (Item.Proposal.SuggestedAlbum <> '') and (Verified.Album <> Item.Proposal.SuggestedAlbum)) or
       ((tfTrack in FFields) and (Item.Proposal.SuggestedTrack <> '') and (Verified.TrackNumber <> Item.Proposal.SuggestedTrack)) or
       ((tfDisc in FFields) and (Item.Proposal.SuggestedDisc <> '') and (Verified.DiscNumber <> Item.Proposal.SuggestedDisc)) or
       ((tfYear in FFields) and (Item.Proposal.SuggestedYear <> '') and (Verified.Year <> Item.Proposal.SuggestedYear)) then
      raise Exception.Create('A releitura das tags divergiu da proposta; original preservado.');
  end;

  FItems[Index].AfterHash := FileDigest(StagePath, Stop);
  if (FItems[Index].AfterHash = Item.BeforeHash) and (Item.Source = Item.Target) then
  begin
    FItems[Index].State := 'unchanged';
    RemoveMatching(StagePath, Item.BeforeHash);
    LogState(Index);
    Exit;
  end;

  CheckStop(Stop);
  FItems[Index].State := 'prepared';
  LogState(Index);

  RequireRegularFile(Item.Source);
  if FileDigest(Item.Source) <> Item.BeforeHash then
    raise Exception.Create('O arquivo mudou antes da substituição.');

  MoveExclusive(Item.Source, RollbackPath);
  if FileDigest(RollbackPath) <> Item.BeforeHash then
    raise Exception.Create('O original mudou durante a substituição; consulte o histórico.');

  MoveExclusive(StagePath, Item.Target);
  FItems[Index].State := 'applied';
  LogState(Index);
  RemoveMatching(RollbackPath, Item.BeforeHash);

  if ExtractFileDir(Item.Source) <> ExtractFileDir(Item.Target) then
    RemoveEmptyDirsUpToRoot(FRoot, ExtractFileDir(Item.Source));
end;

procedure TLibraryOperation.RestoreOne(Index: Integer; Stop: TStopCheck);
var
  Item: TOperationItem;
  Held, SkipTarget: Boolean;
  StagePath, RollbackPath, RestorePath, HoldPath: string;
begin
  Item := FItems[Index];
  CheckStop(Stop);
  if Item.AfterHash = '' then
    Exit;

  StagePath := TargetArtifact(Index, 'stage');
  RollbackPath := SourceArtifact(Index, 'rollback');
  RestorePath := SourceArtifact(Index, 'restore');
  HoldPath := TargetArtifact(Index, 'undo-hold');

  if ExtractFileDir(Item.Source) <> ExtractFileDir(Item.Target) then
    EnsureSubdirectoriesWithinRoot(FRoot, ExtractFileDir(Item.Source));

  RequirePlainParents(Item.Source);
  RequireRegularFile(Backup(Index));
  if FileDigest(Backup(Index), Stop) <> Item.BeforeHash then
    raise Exception.Create('Cópia de segurança alterada ou corrompida.');

  if FileExists(Item.Source) and (FileDigest(Item.Source, Stop) = Item.BeforeHash) then
  begin
    FItems[Index].State := 'restored';
    if (Item.Source <> Item.Target) and FileExists(Item.Target) then
      FItems[Index].ErrorText := 'Original já presente; destino existente foi preservado.';
    LogState(Index);
    RemoveMatching(RollbackPath, Item.BeforeHash);
    RemoveMatching(StagePath, Item.AfterHash);
    RemoveMatching(RestorePath, Item.BeforeHash);
    RemoveMatching(HoldPath, Item.AfterHash);
    Exit;
  end;

  if (Item.Source <> Item.Target) and (FileExists(Item.Source) or DirectoryExists(Item.Source)) then
    raise Exception.Create('O caminho original está ocupado; nada será sobrescrito.');

  SkipTarget := False;
  if FileExists(Item.Target) then
  begin
    RequireRegularFile(Item.Target);
    if FileDigest(Item.Target, Stop) <> Item.AfterHash then
    begin
      SkipTarget := (Item.Source <> Item.Target) and
                    FileExists(StagePath) and (FileDigest(StagePath, Stop) = Item.AfterHash) and
                    FileExists(RollbackPath) and (FileDigest(RollbackPath, Stop) = Item.BeforeHash);
      if not SkipTarget then
        raise Exception.Create('O arquivo foi alterado depois da operação; desfazer bloqueado.');
    end;
  end
  else if DirectoryExists(Item.Target) then
    raise Exception.Create('O destino agora é uma pasta.');

  if FileExists(RestorePath) then
  begin
    if FileDigest(RestorePath, Stop) <> Item.BeforeHash then
      raise Exception.Create('Arquivo temporário de restauração inesperado.');
  end
  else
    CopyExclusive(Backup(Index), RestorePath, Stop);

  CheckStop(Stop);
  Held := False;
  if FileExists(Item.Target) and not SkipTarget then
  begin
    MoveExclusive(Item.Target, HoldPath);
    Held := True;
    if FileDigest(HoldPath) <> Item.AfterHash then
      raise Exception.Create('Arquivo mudou durante a restauração; histórico preservado.');
  end;

  try
    MoveExclusive(RestorePath, Item.Source);
  except
    if Held and not FileExists(Item.Target) then
      MoveExclusive(HoldPath, Item.Target);
    raise;
  end;

  FItems[Index].State := 'restored';
  LogState(Index);
  RemoveMatching(HoldPath, Item.AfterHash);
  RemoveMatching(RollbackPath, Item.BeforeHash);
  RemoveMatching(StagePath, Item.AfterHash);

  if ExtractFileDir(Item.Source) <> ExtractFileDir(Item.Target) then
    RemoveEmptyDirsUpToRoot(FRoot, ExtractFileDir(Item.Target));
end;

procedure TLibraryOperation.Apply(Stop: TStopCheck);
var
  I: Integer;
begin
  if FManifest <> '' then
    raise Exception.Create('Esta operação já foi iniciada.');

  CheckStop(Stop);
  CreateHistory;
  for I := 0 to High(FItems) do
  begin
    CheckStop(Stop);
    try
      ApplyOne(I, Stop);
    except
      on E: EOperationCancelled do
      begin
        FItems[I].State := 'cancelled';
        LogState(I);
        raise;
      end;
      on E: Exception do
      begin
        FItems[I].ErrorText := E.Message;
        FItems[I].State := 'failed';
        if FItems[I].AfterHash <> '' then
        begin
          try
            RestoreOne(I, nil);
          except
            on R: Exception do
              FItems[I].ErrorText := FItems[I].ErrorText + ' | Recuperação: ' + R.Message;
          end;
          FItems[I].State := 'failed';
        end;
        LogState(I);
      end;
    end;
    InterlockedExchange(FDoneCount, I + 1);
  end;
end;

procedure TLibraryOperation.Undo(Stop: TStopCheck);
var
  I: Integer;
begin
  if FManifest = '' then
    raise Exception.Create('Operação ainda não possui histórico.');

  for I := High(FItems) downto 0 do
  begin
    CheckStop(Stop);
    try
      RestoreOne(I, Stop);
    except
      on E: EOperationCancelled do
        raise;
      on E: Exception do
      begin
        FItems[I].ErrorText := E.Message;
        FItems[I].State := 'restore_failed';
        LogState(I);
      end;
    end;
    InterlockedExchange(FDoneCount, Length(FItems) - I);
  end;
end;

function TLibraryOperation.Progress: Integer;
begin
  Result := InterlockedCompareExchange(FDoneCount, 0, 0);
end;

function TLibraryOperation.Summary: string;
var
  I: Integer;
  LabelText: string;
begin
  Result := 'Histórico: ' + FManifest + LineEnding;
  for I := 0 to High(FItems) do
  begin
    case FItems[I].State of
      'pending': LabelText := 'Pendente';
      'prepared': LabelText := 'Preparado';
      'applied': LabelText := 'Aplicado';
      'restored': LabelText := 'Restaurado';
      'unchanged': LabelText := 'Sem mudança';
      'cancelled': LabelText := 'Cancelado';
      'restore_failed': LabelText := 'Restauração bloqueada';
    else
      LabelText := 'Falhou';
    end;
    Result := Result + LabelText + ' | ' + FItems[I].Source + ' → ' +
              FItems[I].Target + ' | ' + FItems[I].ErrorText + LineEnding;
  end;
end;

constructor TOperationJob.Create(Operation: TLibraryOperation; Undo: Boolean);
begin
  inherited Create(True);
  FreeOnTerminate := False;
  FOperation := Operation;
  FUndo := Undo;
end;

function TOperationJob.Stopped: Boolean;
begin
  Result := Terminated;
end;

function TOperationJob.Done: Boolean;
begin
  Result := InterlockedCompareExchange(FDone, 0, 0) = 1;
end;

procedure TOperationJob.Execute;
begin
  try
    if FUndo then
      FOperation.Undo(@Stopped)
    else
      FOperation.Apply(@Stopped);
  except
    on E: EOperationCancelled do
      Cancelled := True;
    on E: Exception do
      ErrorText := E.Message;
  end;
end;

procedure TOperationJob.DoTerminate;
begin
  Cancelled := Cancelled or Terminated;
  InterlockedExchange(FDone, 1);
  inherited DoTerminate;
end;

end.
