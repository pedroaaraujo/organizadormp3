unit LibraryOperations;
{$mode objfpc}{$H+}
interface
uses Classes, SysUtils, LibraryCore, LibraryReview, FileSafety, TagWriter;
type
  TOperationItem = record
    Source, Target, BeforeHash, AfterHash, State, ErrorText: string;
    Proposal: TTrack;
  end;
  TOperationItems = array of TOperationItem;
  TLibraryOperation = class
  private
    FRoot, FID, FFolder, FManifest: string;
    FFields: TTagFields;
    FItems: TOperationItems;
    FDoneCount: LongInt;
    FLock: TFileStream;
    procedure AcquireRootLock;
    function Artifact(Index: Integer; const Suffix: string): string;
    function Backup(Index: Integer): string;
    procedure SaveManifest;
    procedure LogState(Index: Integer);
    procedure ApplyOne(Index: Integer; Stop: TStopCheck);
    procedure RestoreOne(Index: Integer; Stop: TStopCheck);
    procedure CreateHistory;
  public
    constructor CreatePlan(const Tracks: TTracks; const Root, Template: string; Fields: TTagFields; RenameFiles: Boolean);
    constructor Load(const Manifest: string);
    destructor Destroy; override;
    procedure Apply(Stop: TStopCheck = nil);
    procedure Undo(Stop: TStopCheck = nil);
    function Summary: string;
    function Progress: Integer;
    property Manifest: string read FManifest;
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
uses fpjson, jsonparser;
function WithinRoot(const Path, Root: string): Boolean;
var P, R: string;
begin
  P := ExpandFileName(Path); R := IncludeTrailingPathDelimiter(ExpandFileName(Root));
  {$IFDEF WINDOWS}P := UTF8Encode(UnicodeLowerCase(UTF8Decode(P))); R := UTF8Encode(UnicodeLowerCase(UTF8Decode(R)));{$ENDIF}
  Result := Copy(P,1,Length(R))=R;
end;
function ValidDigest(const S: string): Boolean;
var I: Integer;
begin
  Result := False; if Length(S)<>40 then Exit;
  for I := 1 to Length(S) do if not (S[I] in ['0'..'9','a'..'f','A'..'F']) then Exit;
  Result := True;
end;
procedure RemoveMatching(const Path, Hash: string);
begin
  if FileExists(Path) and (Hash<>'') and (FileDigest(Path)=Hash) then DeleteFile(Path);
end;
constructor TLibraryOperation.CreatePlan(const Tracks: TTracks; const Root, Template: string; Fields: TTagFields; RenameFiles: Boolean);
var CopyTracks: TTracks; I, J, N: Integer; ID: TGUID;
begin
  inherited Create; FRoot := ExcludeTrailingPathDelimiter(ExpandFileName(Root)); FFields := Fields;
  if (Fields=[]) and not RenameFiles then raise Exception.Create('Selecione tags ou renomeação.');
  RequirePlainParents(IncludeTrailingPathDelimiter(FRoot)+'placeholder');
  CopyTracks := Copy(Tracks,0,Length(Tracks)); if RenameFiles then ValidatePlan(CopyTracks,Template);
  for I := 0 to High(CopyTracks) do if CopyTracks[I].Selected then begin
    if RenameFiles and (CopyTracks[I].Conflict<>'') then raise Exception.Create(ExtractFileName(CopyTracks[I].Path)+': '+CopyTracks[I].Conflict);
    if not WithinRoot(CopyTracks[I].Path,FRoot) then raise Exception.Create('Arquivo fora da pasta analisada.');
    if not ValidDigest(CopyTracks[I].SourceHash) then raise Exception.Create('Analise novamente o arquivo antes de aplicar: '+CopyTracks[I].Path);
    N := Length(FItems); SetLength(FItems,N+1); FItems[N].Proposal := CopyTracks[I];
    FItems[N].Source := ExpandFileName(CopyTracks[I].Path); FItems[N].Target := FItems[N].Source;
    if RenameFiles then FItems[N].Target := ExtractFilePath(FItems[N].Source)+CopyTracks[I].SuggestedName;
    for J := 0 to N-1 do if (FItems[J].Source=FItems[N].Source) or (FItems[J].Target=FItems[N].Target) then
      raise Exception.Create('Arquivo ou destino repetido no plano.');
    FItems[N].BeforeHash := CopyTracks[I].SourceHash; FItems[N].State := 'pending';
  end;
  if Length(FItems)=0 then raise Exception.Create('Nenhum arquivo selecionado.');
  CreateGUID(ID); FID := Copy(GUIDToString(ID),2,36);
end;
function TLibraryOperation.Artifact(Index: Integer; const Suffix: string): string;
begin Result := ExtractFilePath(FItems[Index].Source)+'.mp3org-'+FID+'-'+IntToStr(Index)+'.'+Suffix; end;
function TLibraryOperation.Backup(Index: Integer): string;
begin Result := IncludeTrailingPathDelimiter(FFolder)+IntToStr(Index)+'.original.bin'; end;
destructor TLibraryOperation.Destroy;
begin FLock.Free; inherited Destroy; end;
procedure TLibraryOperation.AcquireRootLock;
var Path: string; NewFile: TExclusiveStream;
begin
  if Assigned(FLock) then Exit;
  Path := FRoot+PathDelim+'.organizador-mp3'+PathDelim+'operation.lock';
  RequirePlainParents(Path);
  if not FileExists(Path) then begin NewFile := TExclusiveStream.Create(Path); NewFile.Free; end;
  RequireRegularFile(Path);
  try FLock := TFileStream.Create(Path,fmOpenReadWrite or fmShareExclusive);
  except on E: Exception do raise Exception.Create('Outra operação está usando esta biblioteca ou o bloqueio não está acessível.'); end;
end;
procedure TLibraryOperation.CreateHistory;
  procedure Make(const Path: string);
  begin
    RequirePlainParents(Path);
    if not DirectoryExists(Path) and not CreateDir(Path) then raise Exception.Create('Não foi possível criar histórico: '+Path);
    RequirePlainParents(IncludeTrailingPathDelimiter(Path)+'placeholder');
  end;
begin
  Make(FRoot+PathDelim+'.organizador-mp3'); AcquireRootLock; Make(FRoot+PathDelim+'.organizador-mp3'+PathDelim+'historico');
  FFolder := FRoot+PathDelim+'.organizador-mp3'+PathDelim+'historico'+PathDelim+FID;
  if not CreateDir(FFolder) then raise Exception.Create('Não foi possível reservar uma pasta de histórico.');
  FManifest := IncludeTrailingPathDelimiter(FFolder)+'operation.json'; SaveManifest;
end;
procedure TLibraryOperation.SaveManifest;
var Root, Entry: TJSONObject; List: TJSONArray; I: Integer; S: RawByteString; Output: TExclusiveStream;
begin
  Root := TJSONObject.Create;
  try
    Root.Add('format',1); Root.Add('id',FID); Root.Add('root',FRoot);
    List := TJSONArray.Create; Root.Add('files',List);
    for I := 0 to High(FItems) do begin
      Entry := TJSONObject.Create; Entry.Add('source',FItems[I].Source); Entry.Add('target',FItems[I].Target);
      Entry.Add('before',FItems[I].BeforeHash); List.Add(Entry);
    end;
    S := Root.AsJSON; Output := TExclusiveStream.Create(FManifest);
    try Output.WriteBuffer(S[1],Length(S)); Output.Flush; finally Output.Free; end;
  finally Root.Free; end;
end;
procedure TLibraryOperation.LogState(Index: Integer);
var Entry: TJSONObject; S: RawByteString; F: TFileStream; C: Char; Path: string; NewFile: TExclusiveStream;
begin
  Path := IncludeTrailingPathDelimiter(FFolder)+'events.jsonl';
  if not FileExists(Path) then begin NewFile := TExclusiveStream.Create(Path); NewFile.Free; end;
  F := TFileStream.Create(Path,fmOpenReadWrite or fmShareExclusive);
  try
    { Discard only a trailing incomplete event left by an interrupted write. }
    while F.Size>0 do begin
      F.Position := F.Size-1; F.ReadBuffer(C,1); if C=#10 then Break; F.Size := F.Size-1;
    end;
    F.Position := F.Size; Entry := TJSONObject.Create;
    try
      Entry.Add('index',Index); Entry.Add('state',FItems[Index].State);
      Entry.Add('after',FItems[Index].AfterHash); Entry.Add('error',FItems[Index].ErrorText);
      S := Entry.AsJSON+#10; F.WriteBuffer(S[1],Length(S));
      if not FileFlush(F.Handle) then raise Exception.Create('Falha ao sincronizar o histórico.');
    finally Entry.Free; end;
  finally F.Free; end;
end;
constructor TLibraryOperation.Load(const Manifest: string);
var Root: TJSONData; List: TJSONArray; O: TJSONObject; L: TStringList; I, J, P: Integer; S, Line, Path: string;
begin
  inherited Create; FManifest := ExpandFileName(Manifest); FFolder := ExtractFileDir(FManifest);
  RequireRegularFile(FManifest); L := TStringList.Create;
  try
    L.LoadFromFile(FManifest); if Length(L.Text)>16*1024*1024 then raise Exception.Create('Histórico muito grande.');
    Root := GetJSON(L.Text);
    try
      if Root.JSONType<>jtObject then raise Exception.Create('Histórico inválido.'); O := TJSONObject(Root);
      if O.Get('format',0)<>1 then raise Exception.Create('Formato de histórico não suportado.');
      FID := O.Get('id',''); FRoot := O.Get('root','');
      if Length(FID)<>36 then raise Exception.Create('Identificador de histórico inválido.');
      for I := 1 to Length(FID) do if not (FID[I] in ['0'..'9','a'..'f','A'..'F','-']) then raise Exception.Create('Identificador inválido.');
      if (FRoot='') or (FRoot<>ExcludeTrailingPathDelimiter(ExpandFileName(FRoot))) then raise Exception.Create('Pasta de origem inválida.');
      RequirePlainParents(IncludeTrailingPathDelimiter(FRoot)+'placeholder');
      if FFolder<>FRoot+PathDelim+'.organizador-mp3'+PathDelim+'historico'+PathDelim+FID then raise Exception.Create('Mantenha o histórico em sua pasta original.');
      List := O.Arrays['files']; if (List.Count=0) or (List.Count>100000) then raise Exception.Create('Lista do histórico inválida.');
      SetLength(FItems,List.Count);
      for I := 0 to List.Count-1 do begin
        O := List.Objects[I]; FItems[I].Source := O.Get('source',''); FItems[I].Target := O.Get('target','');
        FItems[I].BeforeHash := O.Get('before',''); FItems[I].State := 'pending';
        if not WithinRoot(FItems[I].Source,FRoot) or (FItems[I].Source<>ExpandFileName(FItems[I].Source)) or
          (ExtractFilePath(FItems[I].Source)<>ExtractFilePath(FItems[I].Target)) or
          (FItems[I].Target<>ExpandFileName(FItems[I].Target)) or not ValidDigest(FItems[I].BeforeHash) then raise Exception.Create('Caminhos ou assinatura inválidos no histórico.');
        for J := 0 to I-1 do if (FItems[J].Source=FItems[I].Source) or (FItems[J].Target=FItems[I].Target) then raise Exception.Create('Caminhos repetidos no histórico.');
      end;
    finally Root.Free; end;
    AcquireRootLock;
    Path := IncludeTrailingPathDelimiter(FFolder)+'events.jsonl';
    if FileExists(Path) then begin
      RequireRegularFile(Path); L.LoadFromFile(Path); S := L.Text;
      { TStringList normalizes final newlines; read raw bytes to spot partial writes. }
      with TFileStream.Create(Path,fmOpenRead or fmShareDenyWrite) do
      try
        if Size>16*1024*1024 then raise Exception.Create('Diário muito grande.');
        SetLength(S,Size); if Size>0 then ReadBuffer(S[1],Size);
      finally Free; end;
      P := Pos(#10,S);
      while P>0 do begin
        Line := Copy(S,1,P-1); Delete(S,1,P); Root := GetJSON(Line);
        try
          if Root.JSONType<>jtObject then raise Exception.Create('Evento inválido.'); O := TJSONObject(Root); I := O.Get('index',-1);
          if (I<0) or (I>High(FItems)) then raise Exception.Create('Índice de evento inválido.');
          FItems[I].State := O.Get('state',''); FItems[I].AfterHash := O.Get('after',''); FItems[I].ErrorText := O.Get('error','');
          if (FItems[I].AfterHash<>'') and not ValidDigest(FItems[I].AfterHash) then raise Exception.Create('Assinatura de evento inválida.');
        finally Root.Free; end;
        P := Pos(#10,S);
      end;
    end;
  finally L.Free; end;
end;
procedure TLibraryOperation.ApplyOne(Index: Integer; Stop: TStopCheck);
var Item: TOperationItem; Output: TExclusiveStream; A,B: TFileStream; BeforeAudio, AfterAudio: string; Verified: TTrack;
begin
  Item := FItems[Index]; CheckStop(Stop); RequireRegularFile(Item.Source);
  if (FileGetAttr(Item.Source) and faReadOnly)<>0 then raise Exception.Create('Arquivo somente para leitura.');
  if FileDigest(Item.Source,Stop)<>Item.BeforeHash then raise Exception.Create('O arquivo mudou desde a análise. Analise novamente.');
  if (Item.Target<>Item.Source) and (FileExists(Item.Target) or DirectoryExists(Item.Target)) then raise Exception.Create('O destino já está ocupado.');
  CopyExclusive(Item.Source,Backup(Index),Stop);
  if FileDigest(Backup(Index),Stop)<>Item.BeforeHash then raise Exception.Create('O arquivo mudou durante a cópia de segurança.');
  if FFields=[] then CopyExclusive(Backup(Index),Artifact(Index,'stage'),Stop)
  else begin
    Output := TExclusiveStream.Create(Artifact(Index,'stage'));
    try WriteTagCopy(Backup(Index),Output,Item.Proposal,FFields,Stop); Output.Flush; finally Output.Free; end;
    PreserveFileInfo(Backup(Index),Artifact(Index,'stage'));
    A := TFileStream.Create(Backup(Index),fmOpenRead or fmShareDenyWrite);
    try BeforeAudio := StreamDigest(A,AudioStart(Backup(Index)),Stop); finally A.Free; end;
    B := TFileStream.Create(Artifact(Index,'stage'),fmOpenRead or fmShareDenyWrite);
    try AfterAudio := StreamDigest(B,AudioStart(Artifact(Index,'stage')),Stop); finally B.Free; end;
    if BeforeAudio<>AfterAudio then raise Exception.Create('A verificação do áudio falhou; original preservado.');
    if (tfCover in FFields) and (Item.Proposal.ProposedCoverData<>'') and
      (ReadFrontCover(Artifact(Index,'stage'))<>Item.Proposal.ProposedCoverData) then
      raise Exception.Create('A releitura da capa divergiu da proposta; original preservado.');
    Verified := Default(TTrack); Verified.Path := Artifact(Index,'stage'); ReadTags(Verified);
    if ((tfTitle in FFields) and (Item.Proposal.SuggestedTitle<>'') and (Verified.Title<>Item.Proposal.SuggestedTitle)) or
      ((tfArtist in FFields) and (Item.Proposal.SuggestedArtist<>'') and (Verified.Artist<>Item.Proposal.SuggestedArtist)) or
      ((tfAlbum in FFields) and (Item.Proposal.SuggestedAlbum<>'') and (Verified.Album<>Item.Proposal.SuggestedAlbum)) or
      ((tfTrack in FFields) and (Item.Proposal.SuggestedTrack<>'') and (Verified.TrackNumber<>Item.Proposal.SuggestedTrack)) or
      ((tfDisc in FFields) and (Item.Proposal.SuggestedDisc<>'') and (Verified.DiscNumber<>Item.Proposal.SuggestedDisc)) or
      ((tfYear in FFields) and (Item.Proposal.SuggestedYear<>'') and (Verified.Year<>Item.Proposal.SuggestedYear)) then
      raise Exception.Create('A releitura das tags divergiu da proposta; original preservado.');
  end;
  FItems[Index].AfterHash := FileDigest(Artifact(Index,'stage'),Stop);
  if (FItems[Index].AfterHash=Item.BeforeHash) and (Item.Source=Item.Target) then begin
    FItems[Index].State := 'unchanged'; RemoveMatching(Artifact(Index,'stage'),Item.BeforeHash); LogState(Index); Exit;
  end;
  CheckStop(Stop); FItems[Index].State := 'prepared'; LogState(Index);
  RequireRegularFile(Item.Source);
  if FileDigest(Item.Source)<>Item.BeforeHash then raise Exception.Create('O arquivo mudou antes da substituição.');
  MoveExclusive(Item.Source,Artifact(Index,'rollback'));
  if FileDigest(Artifact(Index,'rollback'))<>Item.BeforeHash then raise Exception.Create('O original mudou durante a substituição; consulte o histórico.');
  MoveExclusive(Artifact(Index,'stage'),Item.Target);
  FItems[Index].State := 'applied'; LogState(Index);
  RemoveMatching(Artifact(Index,'rollback'),Item.BeforeHash);
end;
procedure TLibraryOperation.RestoreOne(Index: Integer; Stop: TStopCheck);
var Item: TOperationItem; Held, SkipTarget: Boolean;
begin
  Item := FItems[Index]; CheckStop(Stop);
  if Item.AfterHash='' then Exit;
  RequirePlainParents(Item.Source); RequireRegularFile(Backup(Index));
  if FileDigest(Backup(Index),Stop)<>Item.BeforeHash then raise Exception.Create('Cópia de segurança alterada ou corrompida.');
  if FileExists(Item.Source) and (FileDigest(Item.Source,Stop)=Item.BeforeHash) then begin
    FItems[Index].State := 'restored';
    if (Item.Source<>Item.Target) and FileExists(Item.Target) then FItems[Index].ErrorText := 'Original já presente; destino existente foi preservado.';
    LogState(Index); RemoveMatching(Artifact(Index,'rollback'),Item.BeforeHash);
    RemoveMatching(Artifact(Index,'stage'),Item.AfterHash); RemoveMatching(Artifact(Index,'restore'),Item.BeforeHash);
    RemoveMatching(Artifact(Index,'undo-hold'),Item.AfterHash); Exit;
  end;
  if (Item.Source<>Item.Target) and (FileExists(Item.Source) or DirectoryExists(Item.Source)) then raise Exception.Create('O caminho original está ocupado; nada será sobrescrito.');
  SkipTarget := False;
  if FileExists(Item.Target) then begin
    RequireRegularFile(Item.Target);
    if FileDigest(Item.Target,Stop)<>Item.AfterHash then begin
      SkipTarget := (Item.Source<>Item.Target) and FileExists(Artifact(Index,'stage')) and
        (FileDigest(Artifact(Index,'stage'),Stop)=Item.AfterHash) and FileExists(Artifact(Index,'rollback')) and
        (FileDigest(Artifact(Index,'rollback'),Stop)=Item.BeforeHash);
      if not SkipTarget then raise Exception.Create('O arquivo foi alterado depois da operação; desfazer bloqueado.');
    end;
  end else if DirectoryExists(Item.Target) then raise Exception.Create('O destino agora é uma pasta.');
  if FileExists(Artifact(Index,'restore')) then begin
    if FileDigest(Artifact(Index,'restore'),Stop)<>Item.BeforeHash then raise Exception.Create('Arquivo temporário de restauração inesperado.');
  end else CopyExclusive(Backup(Index),Artifact(Index,'restore'),Stop);
  CheckStop(Stop); Held := False;
  if FileExists(Item.Target) and not SkipTarget then begin
    MoveExclusive(Item.Target,Artifact(Index,'undo-hold')); Held := True;
    if FileDigest(Artifact(Index,'undo-hold'))<>Item.AfterHash then raise Exception.Create('Arquivo mudou durante a restauração; histórico preservado.');
  end;
  try MoveExclusive(Artifact(Index,'restore'),Item.Source);
  except
    if Held and not FileExists(Item.Target) then MoveExclusive(Artifact(Index,'undo-hold'),Item.Target);
    raise;
  end;
  FItems[Index].State := 'restored'; LogState(Index);
  RemoveMatching(Artifact(Index,'undo-hold'),Item.AfterHash); RemoveMatching(Artifact(Index,'rollback'),Item.BeforeHash);
  RemoveMatching(Artifact(Index,'stage'),Item.AfterHash);
end;
procedure TLibraryOperation.Apply(Stop: TStopCheck);
var I: Integer;
begin
  if FManifest<>'' then raise Exception.Create('Esta operação já foi iniciada.');
  CheckStop(Stop); CreateHistory;
  for I := 0 to High(FItems) do begin
    CheckStop(Stop);
    try ApplyOne(I,Stop);
    except
      on E: EOperationCancelled do begin FItems[I].State := 'cancelled'; LogState(I); raise; end;
      on E: Exception do begin
        FItems[I].ErrorText := E.Message; FItems[I].State := 'failed';
        if FItems[I].AfterHash<>'' then begin
          try RestoreOne(I,nil); except on R: Exception do FItems[I].ErrorText := FItems[I].ErrorText+' | Recuperação: '+R.Message; end;
          FItems[I].State := 'failed';
        end;
        LogState(I);
      end;
    end;
    InterlockedExchange(FDoneCount,I+1);
  end;
end;
procedure TLibraryOperation.Undo(Stop: TStopCheck);
var I: Integer;
begin
  if FManifest='' then raise Exception.Create('Operação ainda não possui histórico.');
  for I := High(FItems) downto 0 do begin
    CheckStop(Stop);
    try RestoreOne(I,Stop);
    except
      on E: EOperationCancelled do raise;
      on E: Exception do begin FItems[I].ErrorText := E.Message; FItems[I].State := 'restore_failed'; LogState(I); end;
    end;
    InterlockedExchange(FDoneCount,Length(FItems)-I);
  end;
end;
function TLibraryOperation.Progress: Integer;
begin Result := InterlockedCompareExchange(FDoneCount,0,0); end;
function TLibraryOperation.Summary: string;
var I: Integer; LabelText: string;
begin
  Result := 'Histórico: '+FManifest+LineEnding;
  for I := 0 to High(FItems) do begin
    case FItems[I].State of
      'pending': LabelText := 'Pendente'; 'prepared': LabelText := 'Preparado';
      'applied': LabelText := 'Aplicado'; 'restored': LabelText := 'Restaurado';
      'unchanged': LabelText := 'Sem mudança'; 'cancelled': LabelText := 'Cancelado';
      'restore_failed': LabelText := 'Restauração bloqueada';
    else LabelText := 'Falhou'; end;
    Result := Result+LabelText+' | '+FItems[I].Source+' → '+FItems[I].Target+' | '+FItems[I].ErrorText+LineEnding;
  end;
end;
constructor TOperationJob.Create(Operation: TLibraryOperation; Undo: Boolean);
begin inherited Create(True); FreeOnTerminate := False; FOperation := Operation; FUndo := Undo; end;
function TOperationJob.Stopped: Boolean;
begin Result := Terminated; end;
function TOperationJob.Done: Boolean;
begin Result := InterlockedCompareExchange(FDone,0,0)=1; end;
procedure TOperationJob.Execute;
begin
  try if FUndo then FOperation.Undo(@Stopped) else FOperation.Apply(@Stopped);
  except on E: EOperationCancelled do Cancelled := True; on E: Exception do ErrorText := E.Message; end;
end;
procedure TOperationJob.DoTerminate;
begin Cancelled := Cancelled or Terminated; InterlockedExchange(FDone,1); inherited DoTerminate; end;
end.
