unit LibraryService;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils,
  LibraryCore, LibraryScanner, LibraryReview, LibraryOperations,
  ReviewSession, ReviewWorkflow, TagWriter,
  MusicCatalog, CatalogClient, AudioIdentity;

type
  TStringArray = array of string;

  TRehearsalStatus = (rsReady, rsUnchanged, rsBlocked);

  TRehearsalFieldDiff = record
    FieldName: string;
    BeforeValue: string;
    AfterValue: string;
    Origin: string;
  end;

  TRehearsalFieldDiffs = array of TRehearsalFieldDiff;

  TRehearsalItem = record
    TrackIndex: Integer;
    SourcePath: string;
    TargetPath: string;
    Status: TRehearsalStatus;
    Reason: string;
    WillRename: Boolean;
    WillMoveFolder: Boolean;
    WillWriteTags: Boolean;
    WillUpdateCover: Boolean;
    FieldDiffs: TRehearsalFieldDiffs;
    CoverBefore: string;
    CoverAfter: string;
  end;

  TRehearsalItems = array of TRehearsalItem;

  TRehearsalReport = record
    RehearsalID: string;
    Root: string;
    NameTemplate: string;
    FolderTemplate: string;
    DeviceProfile: TDeviceProfile;
    RenameFiles: Boolean;
    OrganizeFolders: Boolean;
    VerifyID3: Boolean;
    TotalSelected: Integer;
    ReadyCount: Integer;
    UnchangedCount: Integer;
    BlockedCount: Integer;
    DirectoriesToCreate: TStringArray;
    Warnings: TStringArray;
    Items: TRehearsalItems;
  end;

  TUndoRehearsalItem = record
    Index: Integer;
    SourcePath: string;
    TargetPath: string;
    CurrentState: string;
    Action: string;
    Reason: string;
    CanRestore: Boolean;
  end;

  TUndoRehearsalItems = array of TUndoRehearsalItem;

  TUndoRehearsalReport = record
    ManifestPath: string;
    OperationID: string;
    Root: string;
    RestorableCount: Integer;
    AlreadyRestoredCount: Integer;
    BlockedCount: Integer;
    Items: TUndoRehearsalItems;
  end;

  THistoryEntry = record
    OperationID: string;
    ManifestPath: string;
    ModifiedAt: TDateTime;
    FileCount: Integer;
    AppliedCount: Integer;
    RestoredCount: Integer;
    FailedCount: Integer;
  end;

  THistoryEntries = array of THistoryEntry;

  TLibraryService = class
  private
    FCatalog: TCatalogClient;
    FSessionFile: string;
    FLastRehearsalID: string;
    function EffectiveContact(const Contact: string): string;
    procedure SyncTracksFromOperation(Op: TLibraryOperation);
  public
    Tracks: TTracks;
    Preferences: TPreferences;
    constructor Create(const ASessionFile: string = ''; Transport: TCatalogTransport = nil);
    destructor Destroy; override;

    function LoadSessionFile(const Path: string = ''): Boolean;
    procedure SaveSessionFile(const Path: string = '');

    procedure ScanLibrary(const RootPath: string; out Warnings: TStringArray);
    procedure RefreshPlan;
    function FindTrackIndex(Index: Integer; const Path: string): Integer;
    procedure ConfigureOrganization(const NameTemplate, FolderTemplate: string; OrganizeFolders: Boolean);

    procedure UpdateTrackProposal(TrackIndex: Integer;
      SetTitle: Boolean; const Title: string;
      SetArtist: Boolean; const Artist: string;
      SetAlbum: Boolean; const Album: string;
      SetTrack: Boolean; const TrackNum: string;
      SetDisc: Boolean; const DiscNum: string;
      SetYear: Boolean; const Year: string;
      SetSelected: Boolean; Selected: Boolean;
      SkipRefreshAndSave: Boolean = False);
    procedure FinishBulkUpdate;

    function BatchUpdateAlbum(SourceIndex: Integer; Fields: TBatchFields;
      OnlyEmpty, WholeFolder: Boolean): Integer;
    function InferFolderArtists(const Folder: string; AllFolders: Boolean): Integer;
    function AttachFolderCovers(OnlyMissing: Boolean): Integer;
    function NormalizeEmbeddedCovers(OnlyNonCompliant: Boolean): Integer;

    function SearchCatalog(const Artist, Title, Contact: string): TRecordings;
    function GetRecordingReleases(const RecordingID, Contact: string; out Total: Integer): TReleases;
    function GetReleaseDetails(const ReleaseID, RecordingID, Contact: string): TReleaseMatch;
    procedure FetchOnlineCover(const ReleaseID, Contact: string; out CoverData: RawByteString; out Description: string);
    procedure AttachOnlineCover(TrackIndex: Integer; const ReleaseID, Contact: string; out Description: string);
    procedure AttachLocalCover(TrackIndex: Integer; const ImagePath: string; out Description: string);
    procedure DiscardTrackCover(TrackIndex: Integer);
    procedure ApplyCatalogToTrack(TrackIndex: Integer; const RecordingID, ReleaseID: string;
      Fields: TCatalogFields; IncludeCover: Boolean; const Contact: string);
    function IdentifyTrackAudio(TrackIndex: Integer; const AcoustIDKey, FPCalcPath, Contact: string): TRecordings;

    function RehearseApply(Fields: TTagFields; RenameFiles, OrganizeFolders, VerifyID3: Boolean;
      const NameTemplateOverride: string = ''; const FolderTemplateOverride: string = '';
      const DeviceProfileOverride: string = ''): TRehearsalReport;
    function ApplyChanges(Fields: TTagFields; RenameFiles, OrganizeFolders: Boolean;
      const NameTemplateOverride: string = ''; const FolderTemplateOverride: string = '';
      const DeviceProfileOverride: string = ''): TLibraryOperation;

    function ListHistories(const RootPath: string = ''): THistoryEntries;
    function RehearseUndo(const ManifestPath: string): TUndoRehearsalReport;
    function UndoChanges(const ManifestPath: string): TLibraryOperation;

    procedure ExportCSV(const OutputPath: string);

    property Catalog: TCatalogClient read FCatalog;
    property SessionFile: string read FSessionFile write FSessionFile;
    property LastRehearsalID: string read FLastRehearsalID;
  end;

function FindFolderCoverImage(const Folder: string): string;
function RehearsalStatusText(Status: TRehearsalStatus): string;
function FormatRehearsalReport(const Report: TRehearsalReport): string;
function FormatUndoRehearsalReport(const Report: TUndoRehearsalReport): string;

implementation

uses
  sha1, fpjson, jsonparser, FileSafety, CoverValidation, CoverProcessor, HTTPSProxy;

function FindFolderCoverImage(const Folder: string): string;
var
  Dir, LowerName, BaseName, Ext: string;
  Rec: TSearchRec;
  BestPath: string;
  BestScore: Integer;
  Score: Integer;
  Size: Int64;
  BestSize: Int64;
begin
  Result := '';
  BestPath := '';
  BestScore := -1;
  BestSize := -1;
  Dir := IncludeTrailingPathDelimiter(Folder);
  if FindFirst(Dir + '*', faAnyFile, Rec) <> 0 then
    Exit;
  try
    repeat
      if (Rec.Name = '.') or (Rec.Name = '..') or ((Rec.Attr and faDirectory) <> 0) then
        Continue;
      Ext := LowerCase(ExtractFileExt(Rec.Name));
      if (Ext <> '.jpg') and (Ext <> '.jpeg') and (Ext <> '.png') then
        Continue;
      LowerName := LowerCase(Rec.Name);
      BaseName := ChangeFileExt(LowerName, '');

      { Ignore back covers and tiny thumbnails }
      if (Pos('verso', LowerName) > 0) or (Pos('back', LowerName) > 0) or
         (Pos('contra', LowerName) > 0) or (Pos('inlay', LowerName) > 0) or
         (Pos('tray', LowerName) > 0) or (Pos('small', LowerName) > 0) then
        Continue;

      Size := Rec.Size;
      if (Size <= 0) or (Size > 4 * 1024 * 1024) then
        Continue;

      if BaseName = 'folder' then
        Score := 100
      else if BaseName = 'cover' then
        Score := 95
      else if BaseName = 'front' then
        Score := 90
      else if (Pos('albumart', LowerName) > 0) and (Pos('large', LowerName) > 0) then
        Score := 80
      else
        Score := 50;

      if (Score > BestScore) or ((Score = BestScore) and (Size > BestSize)) then
      begin
        BestScore := Score;
        BestSize := Size;
        BestPath := Dir + Rec.Name;
      end;
    until FindNext(Rec) <> 0;
  finally
    FindClose(Rec);
  end;
  Result := BestPath;
end;

function TLibraryService.AttachFolderCovers(OnlyMissing: Boolean): Integer;
var
  Folders: TStringList;
  I, J: Integer;
  Dir, CoverFile, Desc: string;
  Data: RawByteString;
  AnyTarget: Boolean;
begin
  Result := 0;
  Folders := TStringList.Create;
  try
    Folders.Sorted := True;
    Folders.Duplicates := dupIgnore;
    for I := 0 to High(Tracks) do
      if Tracks[I].Selected then
        Folders.Add(ExtractFilePath(Tracks[I].Path));

    for I := 0 to Folders.Count - 1 do
    begin
      Dir := Folders[I];
      AnyTarget := False;
      for J := 0 to High(Tracks) do
      begin
        if (ExtractFilePath(Tracks[J].Path) = Dir) and Tracks[J].Selected and
           (not OnlyMissing or (not Tracks[J].HasCover and (Tracks[J].ProposedCoverData = ''))) then
        begin
          AnyTarget := True;
          Break;
        end;
      end;
      if not AnyTarget then
        Continue;

      CoverFile := FindFolderCoverImage(Dir);
      if CoverFile = '' then
        Continue;

      try
        Data := LoadCoverFile(CoverFile, Desc, Preferences.DeviceProfile);
      except
        Continue;
      end;

      for J := 0 to High(Tracks) do
      begin
        if (ExtractFilePath(Tracks[J].Path) = Dir) and Tracks[J].Selected and
           (not OnlyMissing or (not Tracks[J].HasCover and (Tracks[J].ProposedCoverData = ''))) then
        begin
          Tracks[J].ProposedCoverData := Data;
          Tracks[J].CoverDescription := Desc;
          Tracks[J].CoverSource := CoverFile;
          Tracks[J].SuggestedCoverURL := '';
          Tracks[J].Origins[6] := 'Capa local da pasta — automática';
          Inc(Result);
        end;
      end;
    end;
  finally
    Folders.Free;
  end;

  SaveSessionFile;
end;

function TLibraryService.NormalizeEmbeddedCovers(OnlyNonCompliant: Boolean): Integer;
var
  I: Integer;
  RawCover, NormCover: RawByteString;
  Desc, Key: string;
  W, H: LongWord;
  Compliant: Boolean;
  Cache: TStringList;
  CacheData: array of RawByteString;
  CacheDesc: array of string;
  CacheIdx, N: Integer;
begin
  Result := 0;
  Cache := TStringList.Create;
  CacheData := nil;
  CacheDesc := nil;
  try
    for I := 0 to High(Tracks) do
    begin
      if not Tracks[I].Selected or not Tracks[I].HasCover or (Tracks[I].ProposedCoverData <> '') then
        Continue;
      try
        RawCover := ReadFrontCover(Tracks[I].Path);
      except
        Continue;
      end;
      if RawCover = '' then
        Continue;

      if OnlyNonCompliant then
      begin
        Compliant := False;
        if GetImageDimensions(RawCover, W, H) then
        begin
          if Preferences.DeviceProfile = dpSnowSkyEchoMini then
            Compliant := IsBaselineJPEG(RawCover) and (W = 500) and (H = 500) and
                         (Length(RawCover) <= 280 * 1024)
          else
            Compliant := (Copy(RawCover, 1, 2) = #$FF#$D8) and ValidCoverThumbnail(RawCover, 600);
        end;
        if Compliant then
          Continue;
      end;

      Key := SHA1Print(SHA1Buffer(RawCover[1], Length(RawCover)));
      CacheIdx := Cache.IndexOf(Key);
      if CacheIdx >= 0 then
      begin
        NormCover := CacheData[PtrInt(Cache.Objects[CacheIdx])];
        Desc := CacheDesc[PtrInt(Cache.Objects[CacheIdx])];
      end
      else
      begin
        try
          NormCover := NormalizeCover(RawCover, Desc, Preferences.DeviceProfile);
        except
          Continue;
        end;
        N := Length(CacheData);
        SetLength(CacheData, N + 1);
        SetLength(CacheDesc, N + 1);
        CacheData[N] := NormCover;
        CacheDesc[N] := Desc;
        Cache.AddObject(Key, TObject(PtrInt(N)));
      end;

      Tracks[I].ProposedCoverData := NormCover;
      Tracks[I].CoverDescription := Desc;
      Tracks[I].CoverSource := 'embedded:' + Tracks[I].Path;
      Tracks[I].SuggestedCoverURL := '';
      Tracks[I].Origins[6] := 'Capa incorporada normalizada';
      Inc(Result);
    end;
  finally
    Cache.Free;
  end;

  SaveSessionFile;
end;

function RehearsalStatusText(Status: TRehearsalStatus): string;
begin
  case Status of
    rsReady: Result := 'Pronto';
    rsUnchanged: Result := 'Sem mudança';
    rsBlocked: Result := 'Bloqueado';
  else
    Result := 'Desconhecido';
  end;
end;

function FormatRehearsalReport(const Report: TRehearsalReport): string;
var
  I, J: Integer;
  Item: TRehearsalItem;
  Lines: TStringList;
begin
  Lines := TStringList.Create;
  try
    Lines.Add('=== ENSAIO (DRY-RUN) — NENHUM ARQUIVO FOI ALTERADO ===');
    Lines.Add('ID do ensaio: ' + Report.RehearsalID);
    Lines.Add('Biblioteca: ' + Report.Root);
    Lines.Add('Modelo de nome: ' + Report.NameTemplate + ' | Renomear: ' + BoolToStr(Report.RenameFiles, 'Sim', 'Não'));
    if Report.OrganizeFolders then
      Lines.Add('Modelo de pasta: ' + Report.FolderTemplate + ' | Organizar pastas: Sim')
    else
      Lines.Add('Organizar pastas: Não');
    Lines.Add(Format('Selecionados: %d | Prontos: %d | Sem mudança: %d | Bloqueados: %d',
      [Report.TotalSelected, Report.ReadyCount, Report.UnchangedCount, Report.BlockedCount]));

    if Length(Report.DirectoriesToCreate) > 0 then
    begin
      Lines.Add('');
      Lines.Add(Format('Subpastas a criar (%d):', [Length(Report.DirectoriesToCreate)]));
      for I := 0 to High(Report.DirectoriesToCreate) do
        Lines.Add('  + ' + Report.DirectoriesToCreate[I]);
    end;

    Lines.Add('');
    for I := 0 to High(Report.Items) do
    begin
      Item := Report.Items[I];
      Lines.Add(Format('[%s] %s', [RehearsalStatusText(Item.Status), Item.SourcePath]));
      if Item.TargetPath <> Item.SourcePath then
        Lines.Add('  Destino: ' + Item.TargetPath);
      if Item.Reason <> '' then
        Lines.Add('  Motivo: ' + Item.Reason);
      for J := 0 to High(Item.FieldDiffs) do
        Lines.Add(Format('  %s: "%s" -> "%s" (%s)',
          [Item.FieldDiffs[J].FieldName, Item.FieldDiffs[J].BeforeValue,
           Item.FieldDiffs[J].AfterValue, Item.FieldDiffs[J].Origin]));
      if Item.WillUpdateCover then
        Lines.Add(Format('  Capa frontal: %s -> %s', [Item.CoverBefore, Item.CoverAfter]));
      Lines.Add('');
    end;
    Result := Lines.Text;
  finally
    Lines.Free;
  end;
end;

function FormatUndoRehearsalReport(const Report: TUndoRehearsalReport): string;
var
  I: Integer;
  Item: TUndoRehearsalItem;
  Lines: TStringList;
begin
  Lines := TStringList.Create;
  try
    Lines.Add('=== ENSAIO DE DESFAZER (DRY-RUN) — NENHUM ARQUIVO FOI ALTERADO ===');
    Lines.Add('Operação: ' + Report.OperationID);
    Lines.Add('Histórico: ' + Report.ManifestPath);
    Lines.Add(Format('Restauráveis: %d | Já restaurados: %d | Bloqueados: %d',
      [Report.RestorableCount, Report.AlreadyRestoredCount, Report.BlockedCount]));
    Lines.Add('');
    for I := 0 to High(Report.Items) do
    begin
      Item := Report.Items[I];
      Lines.Add(Format('[%s] %s -> %s', [Item.Action, Item.TargetPath, Item.SourcePath]));
      if Item.Reason <> '' then
        Lines.Add('  Motivo: ' + Item.Reason);
    end;
    Result := Lines.Text;
  finally
    Lines.Free;
  end;
end;

function WithinRootLocal(const Path, Root: string): Boolean;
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

function ValidDigestLocal(const S: string): Boolean;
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

constructor TLibraryService.Create(const ASessionFile: string = ''; Transport: TCatalogTransport = nil);
begin
  inherited Create;
  FCatalog := TCatalogClient.Create(Transport);
  if ASessionFile <> '' then
    FSessionFile := ASessionFile
  else
    FSessionFile := SessionPath;
  Preferences := Default(TPreferences);
  Preferences.NameTemplate := DefaultTemplate;
  Preferences.FolderTemplate := '';
  Preferences.OrganizeFolders := False;
  Preferences.RetryCount := 1;
  Preferences.ProxyPort := 8080;
  FCatalog.RetryCount := Preferences.RetryCount;
end;

destructor TLibraryService.Destroy;
begin
  FCatalog.Free;
  inherited Destroy;
end;

function TLibraryService.EffectiveContact(const Contact: string): string;
begin
  Result := Trim(Contact);
  if Result = '' then
    Result := Trim(Preferences.Contact);
  if not ValidContact(Result) then
    raise Exception.Create('Informe um contato válido (e-mail ou URL HTTPS) ou configure em Preferências.');
end;

function TLibraryService.LoadSessionFile(const Path: string = ''): Boolean;
var
  Target: string;
begin
  Result := False;
  if Path <> '' then
    Target := Path
  else
    Target := FSessionFile;

  if (Target = '') or not FileExists(Target) then
    Exit;

  LoadSession(Target, Tracks, Preferences);
  FCatalog.RetryCount := Preferences.RetryCount;
  if ValidProxyHost(Preferences.ProxyHost) and (Preferences.ProxyPort >= 1) and (Preferences.ProxyPort <= 65535) then
    FCatalog.ConfigureProxy(Preferences.ProxyHost, Preferences.ProxyPort);
  RefreshPlan;
  Result := True;
end;

procedure TLibraryService.SaveSessionFile(const Path: string = '');
var
  Target: string;
begin
  if Path <> '' then
    Target := Path
  else
    Target := FSessionFile;

  if Target = '' then
    raise Exception.Create('Caminho da sessão não definido.');

  SaveSession(Target, Tracks, Preferences);
end;

procedure TLibraryService.ScanLibrary(const RootPath: string; out Warnings: TStringArray);
var
  CleanRoot: string;
  Scanner: TLibraryScanner;
  I: Integer;
begin
  Warnings := nil;
  CleanRoot := ExcludeTrailingPathDelimiter(ExpandFileName(Trim(RootPath)));
  if (CleanRoot = '') or not DirectoryExists(CleanRoot) then
    raise Exception.Create('Pasta não encontrada: ' + RootPath);

  Scanner := TLibraryScanner.Create(CleanRoot);
  try
    Scanner.Start;
    Scanner.WaitFor;
    if Scanner.ScanError <> '' then
      raise Exception.Create('Falha na varredura: ' + Scanner.ScanError);
    Tracks := Scanner.Tracks;
    SetLength(Warnings, Scanner.Warnings.Count);
    for I := 0 to Scanner.Warnings.Count - 1 do
      Warnings[I] := Scanner.Warnings[I];
  finally
    Scanner.Free;
  end;

  Preferences.Root := CleanRoot;
  if ValidateTemplate(Preferences.NameTemplate) <> '' then
    Preferences.NameTemplate := DefaultTemplate;
  RefreshPlan;
  SaveSessionFile;
end;

procedure TLibraryService.RefreshPlan;
begin
  if ValidateTemplate(Preferences.NameTemplate) <> '' then
    Preferences.NameTemplate := DefaultTemplate;
  ValidatePlan(Tracks, Preferences.NameTemplate, Preferences.Root,
    Preferences.FolderTemplate, Preferences.OrganizeFolders, True);
end;

function TLibraryService.FindTrackIndex(Index: Integer; const Path: string): Integer;
var
  I: Integer;
  Target, Candidate: string;
begin
  Result := -1;
  if Path <> '' then
  begin
    Target := ExpandFileName(Path);
    for I := 0 to High(Tracks) do
    begin
      Candidate := ExpandFileName(Tracks[I].Path);
      if Candidate = Target then
        Exit(I);
    end;
    { Also try relative to Preferences.Root }
    if Preferences.Root <> '' then
    begin
      Target := ExpandFileName(IncludeTrailingPathDelimiter(Preferences.Root) + Path);
      for I := 0 to High(Tracks) do
        if ExpandFileName(Tracks[I].Path) = Target then
          Exit(I);
    end;
    { Try exact path string match as fallback (useful for synthetic tests) }
    for I := 0 to High(Tracks) do
      if Tracks[I].Path = Path then
        Exit(I);
    Exit(-1);
  end;

  if (Index >= 0) and (Index < Length(Tracks)) then
    Result := Index;
end;

procedure TLibraryService.ConfigureOrganization(const NameTemplate, FolderTemplate: string;
  OrganizeFolders: Boolean);
var
  Err, CleanName, CleanFolder: string;
begin
  CleanName := Trim(NameTemplate);
  if CleanName = '' then
    CleanName := Preferences.NameTemplate;
  if CleanName = '' then
    CleanName := DefaultTemplate;

  Err := ValidateTemplate(CleanName);
  if Err <> '' then
    raise Exception.Create(Err);

  CleanFolder := Trim(FolderTemplate);
  if OrganizeFolders and (CleanFolder = '') then
    CleanFolder := DefaultFolderTemplate;
  if CleanFolder <> '' then
  begin
    Err := ValidateFolderTemplate(CleanFolder);
    if Err <> '' then
      raise Exception.Create(Err);
  end;

  Preferences.NameTemplate := CleanName;
  Preferences.FolderTemplate := CleanFolder;
  Preferences.OrganizeFolders := OrganizeFolders and (CleanFolder <> '');
  RefreshPlan;
  SaveSessionFile;
end;

procedure TLibraryService.UpdateTrackProposal(TrackIndex: Integer;
  SetTitle: Boolean; const Title: string;
  SetArtist: Boolean; const Artist: string;
  SetAlbum: Boolean; const Album: string;
  SetTrack: Boolean; const TrackNum: string;
  SetDisc: Boolean; const DiscNum: string;
  SetYear: Boolean; const Year: string;
  SetSelected: Boolean; Selected: Boolean;
  SkipRefreshAndSave: Boolean);
var
  ChangedMeta: Boolean;
begin
  if (TrackIndex < 0) or (TrackIndex >= Length(Tracks)) then
    raise Exception.Create('Índice de faixa inválido.');

  ChangedMeta := False;
  if SetTitle then
  begin
    Tracks[TrackIndex].SuggestedTitle := Title;
    Tracks[TrackIndex].Origins[0] := 'Editado via serviço';
    ChangedMeta := True;
  end;
  if SetArtist then
  begin
    Tracks[TrackIndex].SuggestedArtist := Artist;
    Tracks[TrackIndex].Origins[1] := 'Editado via serviço';
    ChangedMeta := True;
  end;
  if SetAlbum then
  begin
    Tracks[TrackIndex].SuggestedAlbum := Album;
    Tracks[TrackIndex].Origins[2] := 'Editado via serviço';
    ChangedMeta := True;
  end;
  if SetTrack then
  begin
    Tracks[TrackIndex].SuggestedTrack := TrackNum;
    Tracks[TrackIndex].Origins[3] := 'Editado via serviço';
    ChangedMeta := True;
  end;
  if SetDisc then
  begin
    Tracks[TrackIndex].SuggestedDisc := DiscNum;
    Tracks[TrackIndex].Origins[5] := 'Editado via serviço';
    ChangedMeta := True;
  end;
  if SetYear then
  begin
    Tracks[TrackIndex].SuggestedYear := Year;
    Tracks[TrackIndex].Origins[4] := 'Editado via serviço';
    ChangedMeta := True;
  end;
  if ChangedMeta then
  begin
    Tracks[TrackIndex].ManuallyEdited := True;
    Tracks[TrackIndex].Evidence := 'Proposta editada manualmente';
  end;
  if SetSelected then
    Tracks[TrackIndex].Selected := Selected;

  if not SkipRefreshAndSave then
  begin
    RefreshPlan;
    SaveSessionFile;
  end;
end;

procedure TLibraryService.FinishBulkUpdate;
begin
  RefreshPlan;
  SaveSessionFile;
end;

function TLibraryService.BatchUpdateAlbum(SourceIndex: Integer; Fields: TBatchFields;
  OnlyEmpty, WholeFolder: Boolean): Integer;
var
  I: Integer;
  Source: TTrack;
begin
  Result := 0;
  if (SourceIndex < 0) or (SourceIndex >= Length(Tracks)) then
    raise Exception.Create('Índice de faixa de referência inválido.');
  if Fields = [] then
    raise Exception.Create('Informe ao menos um campo para propagar.');

  Source := Tracks[SourceIndex];
  for I := 0 to High(Tracks) do
  begin
    if (I = SourceIndex) or not Tracks[I].Selected then
      Continue;
    if (AlbumKey(Tracks[I]) = AlbumKey(Source)) or
       (WholeFolder and (ExtractFilePath(Tracks[I].Path) = ExtractFilePath(Source.Path))) then
    begin
      if CopyAlbumFields(Source, Tracks[I], Fields, OnlyEmpty) then
        Inc(Result);
    end;
  end;

  RefreshPlan;
  SaveSessionFile;
end;

function TLibraryService.InferFolderArtists(const Folder: string; AllFolders: Boolean): Integer;
var
  Folders: TStringList;
  I: Integer;
  Dir: string;
begin
  Result := 0;
  if not AllFolders then
  begin
    if Trim(Folder) = '' then
      raise Exception.Create('Informe a pasta ou habilite all_folders.');
    Dir := IncludeTrailingPathDelimiter(ExpandFileName(Folder));
    Result := SuggestFolderArtist(Tracks, Dir);
  end
  else
  begin
    Folders := TStringList.Create;
    try
      Folders.Sorted := True;
      Folders.Duplicates := dupIgnore;
      for I := 0 to High(Tracks) do
        Folders.Add(ExtractFilePath(Tracks[I].Path));
      for I := 0 to Folders.Count - 1 do
        Inc(Result, SuggestFolderArtist(Tracks, Folders[I]));
    finally
      Folders.Free;
    end;
  end;

  RefreshPlan;
  SaveSessionFile;
end;

function TLibraryService.SearchCatalog(const Artist, Title, Contact: string): TRecordings;
var
  URL, EffContact, Problem: string;
  Response: TCatalogResponse;
begin
  EffContact := EffectiveContact(Contact);
  URL := SearchURL(Artist, Title);
  Response := FCatalog.Get(URL, EffContact, nil);
  Problem := HTTPProblem(Response.Status);
  if Problem <> '' then
    raise Exception.Create(Problem);
  Result := ParseRecordings(Response.Body);
end;

function TLibraryService.GetRecordingReleases(const RecordingID, Contact: string;
  out Total: Integer): TReleases;
var
  URL, EffContact, Problem: string;
  Response: TCatalogResponse;
begin
  EffContact := EffectiveContact(Contact);
  URL := ReleasesURL(RecordingID);
  Response := FCatalog.Get(URL, EffContact, nil);
  Problem := HTTPProblem(Response.Status);
  if Problem <> '' then
    raise Exception.Create(Problem);
  Result := ParseReleases(Response.Body, Total);
end;

function TLibraryService.GetReleaseDetails(const ReleaseID, RecordingID, Contact: string): TReleaseMatch;
var
  URL, EffContact, Problem: string;
  Response: TCatalogResponse;
begin
  EffContact := EffectiveContact(Contact);
  URL := ReleaseURL(ReleaseID);
  Response := FCatalog.Get(URL, EffContact, nil);
  Problem := HTTPProblem(Response.Status);
  if Problem <> '' then
    raise Exception.Create(Problem);
  Result := ParseReleaseMatch(Response.Body, ReleaseID, RecordingID);
end;

procedure TLibraryService.FetchOnlineCover(const ReleaseID, Contact: string;
  out CoverData: RawByteString; out Description: string);
var
  URL, EffContact, Problem: string;
  Response: TCatalogResponse;
begin
  CoverData := '';
  Description := '';
  EffContact := EffectiveContact(Contact);
  URL := CoverURL(ReleaseID);
  Response := FCatalog.Get(URL, EffContact, nil);
  if Response.Status = 404 then
    raise Exception.Create('Não há capa frontal disponível para esta edição (HTTP 404).');
  Problem := HTTPProblem(Response.Status);
  if Problem <> '' then
    raise Exception.Create(Problem);
  if not ValidCoverThumbnail(Response.Body) then
    raise Exception.Create('A resposta do catálogo não é uma miniatura JPEG/PNG válida.');
  CoverData := NormalizeCover(Response.Body, Description, Preferences.DeviceProfile);
end;

procedure TLibraryService.AttachOnlineCover(TrackIndex: Integer; const ReleaseID, Contact: string;
  out Description: string);
var
  Data: RawByteString;
begin
  if (TrackIndex < 0) or (TrackIndex >= Length(Tracks)) then
    raise Exception.Create('Índice de faixa inválido.');
  FetchOnlineCover(ReleaseID, Contact, Data, Description);
  Tracks[TrackIndex].ProposedCoverData := Data;
  Tracks[TrackIndex].CoverDescription := Description;
  Tracks[TrackIndex].CoverSource := CoverURL(ReleaseID);
  Tracks[TrackIndex].SuggestedCoverURL := CoverURL(ReleaseID);
  Tracks[TrackIndex].Origins[6] := 'Cover Art Archive — capa consultada';
  SaveSessionFile;
end;

procedure TLibraryService.AttachLocalCover(TrackIndex: Integer; const ImagePath: string;
  out Description: string);
var
  Data: RawByteString;
begin
  if (TrackIndex < 0) or (TrackIndex >= Length(Tracks)) then
    raise Exception.Create('Índice de faixa inválido.');
  if not FileExists(ImagePath) then
    raise Exception.Create('Imagem de capa não encontrada: ' + ImagePath);
  Data := LoadCoverFile(ImagePath, Description, Preferences.DeviceProfile);
  Tracks[TrackIndex].ProposedCoverData := Data;
  Tracks[TrackIndex].CoverDescription := Description;
  Tracks[TrackIndex].CoverSource := ExpandFileName(ImagePath);
  Tracks[TrackIndex].SuggestedCoverURL := '';
  Tracks[TrackIndex].Origins[6] := 'Imagem local escolhida';
  SaveSessionFile;
end;

procedure TLibraryService.DiscardTrackCover(TrackIndex: Integer);
begin
  if (TrackIndex < 0) or (TrackIndex >= Length(Tracks)) then
    raise Exception.Create('Índice de faixa inválido.');
  Tracks[TrackIndex].ProposedCoverData := '';
  Tracks[TrackIndex].CoverDescription := '';
  Tracks[TrackIndex].CoverSource := '';
  Tracks[TrackIndex].SuggestedCoverURL := '';
  Tracks[TrackIndex].Origins[6] := 'Capa existente';
  SaveSessionFile;
end;

procedure TLibraryService.ApplyCatalogToTrack(TrackIndex: Integer;
  const RecordingID, ReleaseID: string; Fields: TCatalogFields;
  IncludeCover: Boolean; const Contact: string);
var
  EffContact, CoverDesc: string;
  Edition: TReleaseMatch;
  Rec: TRecording;
  CoverData: RawByteString;
  CoverOK: Boolean;
begin
  if (TrackIndex < 0) or (TrackIndex >= Length(Tracks)) then
    raise Exception.Create('Índice de faixa inválido.');
  if not ValidMBID(RecordingID) then
    raise Exception.Create('recording_id inválido.');

  EffContact := EffectiveContact(Contact);
  Rec := Default(TRecording);
  Rec.ID := RecordingID;
  Rec.Score := 100;
  Edition := Default(TReleaseMatch);
  CoverData := '';
  CoverDesc := '';
  CoverOK := False;

  if ReleaseID <> '' then
  begin
    Edition := GetReleaseDetails(ReleaseID, RecordingID, EffContact);
    if Edition.Title <> '' then
      Rec.Title := Edition.Title;
    if Edition.Artist <> '' then
      Rec.Artist := Edition.Artist;
    if IncludeCover then
    begin
      FetchOnlineCover(ReleaseID, EffContact, CoverData, CoverDesc);
      CoverOK := CoverData <> '';
      Include(Fields, cfCover);
    end;
  end
  else
  begin
    { Fetch recording metadata minimally if title/artist requested without release }
    raise Exception.Create('Informe release_id para aplicar os detalhes conferidos da edição.');
  end;

  ApplyCatalog(Tracks[TrackIndex], Rec, Edition, Fields, CoverOK);
  if CoverOK then
  begin
    Tracks[TrackIndex].ProposedCoverData := CoverData;
    Tracks[TrackIndex].CoverDescription := CoverDesc;
    Tracks[TrackIndex].CoverSource := CoverURL(ReleaseID);
  end;

  RefreshPlan;
  SaveSessionFile;
end;

function TLibraryService.IdentifyTrackAudio(TrackIndex: Integer;
  const AcoustIDKey, FPCalcPath, Contact: string): TRecordings;
var
  Key, Exe, EffContact, Problem: string;
  FP: TFingerprint;
  Response: TCatalogResponse;
begin
  if (TrackIndex < 0) or (TrackIndex >= Length(Tracks)) then
    raise Exception.Create('Índice de faixa inválido.');
  EffContact := EffectiveContact(Contact);
  Key := Trim(AcoustIDKey);
  if Key = '' then
    Key := Trim(Preferences.AcoustIDKey);
  if Key = '' then
    raise Exception.Create('Configure a chave de aplicação AcoustID em Preferências.');
  Exe := Trim(FPCalcPath);
  if Exe = '' then
    Exe := Trim(Preferences.FPCalcPath);

  FP := CalculateFingerprint(Tracks[TrackIndex].Path, Exe, nil);
  Response := FCatalog.LookupAudio(AudioLookupBody(FP, Key), EffContact, nil);
  Problem := HTTPProblem(Response.Status);
  if Problem <> '' then
    raise Exception.Create(Problem);
  Result := ParseAudioMatches(Response.Body);
end;

function TLibraryService.RehearseApply(Fields: TTagFields;
  RenameFiles, OrganizeFolders, VerifyID3: Boolean;
  const NameTemplateOverride: string = '';
  const FolderTemplateOverride: string = '';
  const DeviceProfileOverride: string = ''): TRehearsalReport;
var
  CopyTracks: TTracks;
  NameTpl, FolderTpl, Err, Dir, CurrentDir, RootDir, Reason, CoverDesc: string;
  I, N, D, W: Integer;
  UseFolders: Boolean;
  Profile: TDeviceProfile;
  CW, CH: LongWord;
  Item: TRehearsalItem;
  Mem: TMemoryStream;
  DirsToCreate, SeenTargets: TStringList;
  HashCtx: TSHA1Context;
  Digest: TSHA1Digest;
  HashInput: string;
  DiskHash, DestPath: string;
  Attr: LongInt;

  procedure AddDiff(const FieldName, BeforeVal, AfterVal: string; OriginIdx: Integer);
  var
    K: Integer;
  begin
    if (AfterVal = '') or (BeforeVal = AfterVal) then
      Exit;
    K := Length(Item.FieldDiffs);
    SetLength(Item.FieldDiffs, K + 1);
    Item.FieldDiffs[K].FieldName := FieldName;
    Item.FieldDiffs[K].BeforeValue := BeforeVal;
    Item.FieldDiffs[K].AfterValue := AfterVal;
    Item.FieldDiffs[K].Origin := FieldOrigin(CopyTracks[I], OriginIdx, AfterVal);
    Item.WillWriteTags := True;
  end;

  procedure AppendBlock(const Msg: string);
  begin
    if Reason <> '' then
      Reason := Reason + '; ';
    Reason := Reason + Msg;
  end;

  procedure RecordDirs(const TargetDir: string);
  var
    NormDir, Parent: string;
    Pending: TStringList;
    K: Integer;
  begin
    if not WithinRootLocal(TargetDir, RootDir) then
      Exit;
    NormDir := ExcludeTrailingPathDelimiter(ExpandFileName(TargetDir));
    Pending := TStringList.Create;
    try
      while (NormDir <> '') and (NormDir <> RootDir) and not DirectoryExists(NormDir) do
      begin
        Pending.Add(NormDir);
        Parent := ExcludeTrailingPathDelimiter(ExtractFilePath(NormDir));
        if Parent = NormDir then
          Break;
        NormDir := Parent;
      end;
      for K := Pending.Count - 1 downto 0 do
        DirsToCreate.Add(Pending[K]);
    finally
      Pending.Free;
    end;
  end;

begin
  Result := Default(TRehearsalReport);
  NameTpl := Trim(NameTemplateOverride);
  if NameTpl = '' then
    NameTpl := Preferences.NameTemplate;
  if NameTpl = '' then
    NameTpl := DefaultTemplate;

  FolderTpl := Trim(FolderTemplateOverride);
  if FolderTpl = '' then
    FolderTpl := Preferences.FolderTemplate;
  UseFolders := OrganizeFolders and (FolderTpl <> '');

  if (Fields = []) and not RenameFiles and not UseFolders then
    raise Exception.Create('Selecione tags, renomeação ou organização em pastas para o ensaio.');

  if RenameFiles then
  begin
    Err := ValidateTemplate(NameTpl);
    if Err <> '' then
      raise Exception.Create(Err);
  end;
  if UseFolders then
  begin
    Err := ValidateFolderTemplate(FolderTpl);
    if Err <> '' then
      raise Exception.Create(Err);
  end;

  if Trim(DeviceProfileOverride) <> '' then
    Profile := StrToDeviceProfile(DeviceProfileOverride)
  else
    Profile := Preferences.DeviceProfile;

  RootDir := ExcludeTrailingPathDelimiter(ExpandFileName(Preferences.Root));
  Result.Root := RootDir;
  Result.NameTemplate := NameTpl;
  Result.FolderTemplate := FolderTpl;
  Result.DeviceProfile := Profile;
  Result.RenameFiles := RenameFiles;
  Result.OrganizeFolders := UseFolders;
  Result.VerifyID3 := VerifyID3;

  if (Profile = dpSnowSkyEchoMini) and (Length(Tracks) > 8192) then
  begin
    W := Length(Result.Warnings);
    SetLength(Result.Warnings, W + 1);
    Result.Warnings[W] := Format('Biblioteca com %d faixas excede o limite típico de 8192 do SnowSky Echo Mini.', [Length(Tracks)]);
  end;

  CopyTracks := Copy(Tracks, 0, Length(Tracks));
  if RenameFiles or UseFolders then
    ValidatePlan(CopyTracks, NameTpl, RootDir, FolderTpl, UseFolders, RenameFiles);

  DirsToCreate := TStringList.Create;
  SeenTargets := TStringList.Create;
  try
    DirsToCreate.Sorted := True;
    DirsToCreate.Duplicates := dupIgnore;
    SeenTargets.Sorted := True;
    SeenTargets.Duplicates := dupError;

    SHA1Init(HashCtx);
    HashInput := RootDir + '|' + NameTpl + '|' + FolderTpl + '|' +
                 BoolToStr(RenameFiles, True) + '|' + BoolToStr(UseFolders, True) + '|' +
                 BoolToStr(VerifyID3, True);
    SHA1Update(HashCtx, HashInput[1], Length(HashInput));

    for I := 0 to High(CopyTracks) do
    begin
      if not CopyTracks[I].Selected then
        Continue;

      Inc(Result.TotalSelected);
      Item := Default(TRehearsalItem);
      Item.TrackIndex := I;
      Item.SourcePath := ExpandFileName(CopyTracks[I].Path);
      if RenameFiles or UseFolders then
      begin
        if CopyTracks[I].SuggestedTargetPath <> '' then
          DestPath := ExpandFileName(CopyTracks[I].SuggestedTargetPath)
        else
          DestPath := Item.SourcePath;
      end
      else
        DestPath := Item.SourcePath;
      Item.TargetPath := DestPath;

      Reason := '';
      if (RenameFiles or UseFolders) and (CopyTracks[I].Conflict <> '') then
        AppendBlock(CopyTracks[I].Conflict);

      if not WithinRootLocal(Item.SourcePath, RootDir) then
        AppendBlock('Arquivo fora da pasta analisada');

      if not WithinRootLocal(Item.TargetPath, RootDir) then
        AppendBlock('Destino fora da pasta analisada');

      if not ValidDigestLocal(CopyTracks[I].SourceHash) then
        AppendBlock('Sem hash válido — analise novamente o arquivo');

      if (RenameFiles or UseFolders) and (Item.TargetPath <> '') then
      begin
        try
          SeenTargets.Add(UTF8Encode(UnicodeLowerCase(UTF8Decode(Item.TargetPath))));
        except
          AppendBlock('Destino duplicado no plano');
        end;
      end;

      if not FileExists(Item.SourcePath) then
        AppendBlock('Arquivo não encontrado no disco')
      else
      begin
        try
          RequireRegularFile(Item.SourcePath);
        except
          on E: Exception do
            AppendBlock(E.Message);
        end;

        Attr := FileGetAttr(Item.SourcePath);
        if (Attr >= 0) and ((Attr and faReadOnly) <> 0) then
          AppendBlock('Arquivo somente para leitura');

        if ValidDigestLocal(CopyTracks[I].SourceHash) then
        begin
          try
            DiskHash := FileDigest(Item.SourcePath);
            if DiskHash <> CopyTracks[I].SourceHash then
              AppendBlock('O arquivo mudou desde a análise');
          except
            on E: Exception do
              AppendBlock('Erro ao ler arquivo: ' + E.Message);
          end;
        end;
      end;

      if (Item.TargetPath <> Item.SourcePath) and
         (FileExists(Item.TargetPath) or DirectoryExists(Item.TargetPath)) then
        AppendBlock('Destino já existe no disco');

      Item.WillRename := ExtractFileName(Item.SourcePath) <> ExtractFileName(Item.TargetPath);
      Item.WillMoveFolder := ExtractFileDir(Item.SourcePath) <> ExtractFileDir(Item.TargetPath);

      if tfTitle in Fields then
        AddDiff('Título', CopyTracks[I].Title, CopyTracks[I].SuggestedTitle, 0);
      if tfArtist in Fields then
        AddDiff('Artista', CopyTracks[I].Artist, CopyTracks[I].SuggestedArtist, 1);
      if tfAlbum in Fields then
        AddDiff('Álbum', CopyTracks[I].Album, CopyTracks[I].SuggestedAlbum, 2);
      if tfTrack in Fields then
        AddDiff('Faixa', CopyTracks[I].TrackNumber, CopyTracks[I].SuggestedTrack, 3);
      if tfYear in Fields then
        AddDiff('Ano', CopyTracks[I].Year, CopyTracks[I].SuggestedYear, 4);
      if tfDisc in Fields then
        AddDiff('Disco', CopyTracks[I].DiscNumber, CopyTracks[I].SuggestedDisc, 5);

      if CopyTracks[I].HasCover then
        Item.CoverBefore := 'Capa incorporada'
      else
        Item.CoverBefore := 'Sem capa';

      if (tfCover in Fields) and (CopyTracks[I].ProposedCoverData <> '') then
      begin
        if (Profile = dpSnowSkyEchoMini) and
           (not IsBaselineJPEG(CopyTracks[I].ProposedCoverData) or
            not GetImageDimensions(CopyTracks[I].ProposedCoverData, CW, CH) or
            (CW <> 500) or (CH <> 500)) then
        begin
          try
            CopyTracks[I].ProposedCoverData := NormalizeCover(CopyTracks[I].ProposedCoverData, CoverDesc, dpSnowSkyEchoMini);
            CopyTracks[I].CoverDescription := CoverDesc;
          except
            on E: Exception do
              AppendBlock('Capa inválida para Echo Mini: ' + E.Message);
          end;
        end;
        Item.WillUpdateCover := True;
        Item.CoverAfter := CopyTracks[I].CoverDescription;
      end
      else
        Item.CoverAfter := Item.CoverBefore;

      if (Reason = '') and (Profile = dpSnowSkyEchoMini) and (CopyTracks[I].FlacMaxBlockSize > 4096) then
      begin
        W := Length(Result.Warnings);
        SetLength(Result.Warnings, W + 1);
        Result.Warnings[W] := Format('%s: FLAC max_block_size=%d (>4096 pode falhar no SnowSky Echo Mini).',
          [ExtractFileName(Item.SourcePath), CopyTracks[I].FlacMaxBlockSize]);
      end;

      if (Reason = '') and VerifyID3 and (Fields <> []) and FileExists(Item.SourcePath) then
      begin
        Mem := TMemoryStream.Create;
        try
          try
            WriteTagCopy(Item.SourcePath, Mem, CopyTracks[I], Fields, nil, Profile);
          except
            on E: Exception do
              AppendBlock('Verificação ID3 falhou: ' + E.Message);
          end;
        finally
          Mem.Free;
        end;
      end;

      Item.Reason := Reason;
      if Reason <> '' then
      begin
        Item.Status := rsBlocked;
        Inc(Result.BlockedCount);
      end
      else if Item.WillRename or Item.WillMoveFolder or Item.WillWriteTags or Item.WillUpdateCover then
      begin
        Item.Status := rsReady;
        Inc(Result.ReadyCount);
        if Item.WillMoveFolder then
        begin
          Dir := ExtractFileDir(Item.TargetPath);
          CurrentDir := ExtractFileDir(Item.SourcePath);
          if Dir <> CurrentDir then
            RecordDirs(Dir);
        end;
      end
      else
      begin
        Item.Status := rsUnchanged;
        Inc(Result.UnchangedCount);
      end;

      HashInput := Item.SourcePath + '|' + Item.TargetPath + '|' + CopyTracks[I].SourceHash + '|' +
                   IntToStr(Ord(Item.Status)) + '|';
      SHA1Update(HashCtx, HashInput[1], Length(HashInput));

      N := Length(Result.Items);
      SetLength(Result.Items, N + 1);
      Result.Items[N] := Item;
    end;

    SetLength(Result.DirectoriesToCreate, DirsToCreate.Count);
    for D := 0 to DirsToCreate.Count - 1 do
      Result.DirectoriesToCreate[D] := DirsToCreate[D];

    SHA1Final(HashCtx, Digest);
    Result.RehearsalID := SHA1Print(Digest);
    FLastRehearsalID := Result.RehearsalID;
  finally
    SeenTargets.Free;
    DirsToCreate.Free;
  end;
end;

procedure TLibraryService.SyncTracksFromOperation(Op: TLibraryOperation);
var
  I, J: Integer;
  Item: TOperationItem;
  T: TTrack;
begin
  for I := 0 to High(Op.Items) do
  begin
    Item := Op.Items[I];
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

function TLibraryService.ApplyChanges(Fields: TTagFields;
  RenameFiles, OrganizeFolders: Boolean;
  const NameTemplateOverride: string = '';
  const FolderTemplateOverride: string = '';
  const DeviceProfileOverride: string = ''): TLibraryOperation;
var
  NameTpl, FolderTpl, CoverDesc: string;
  Profile: TDeviceProfile;
  I: Integer;
  CW, CH: LongWord;
begin
  NameTpl := Trim(NameTemplateOverride);
  if NameTpl = '' then
    NameTpl := Preferences.NameTemplate;
  if NameTpl = '' then
    NameTpl := DefaultTemplate;

  FolderTpl := Trim(FolderTemplateOverride);
  if FolderTpl = '' then
    FolderTpl := Preferences.FolderTemplate;

  if Trim(DeviceProfileOverride) <> '' then
    Profile := StrToDeviceProfile(DeviceProfileOverride)
  else
    Profile := Preferences.DeviceProfile;

  if (Profile = dpSnowSkyEchoMini) and (tfCover in Fields) then
  begin
    for I := 0 to High(Tracks) do
      if Tracks[I].Selected and (Tracks[I].ProposedCoverData <> '') and
         (not IsBaselineJPEG(Tracks[I].ProposedCoverData) or
          not GetImageDimensions(Tracks[I].ProposedCoverData, CW, CH) or
          (CW <> 500) or (CH <> 500)) then
      begin
        Tracks[I].ProposedCoverData := NormalizeCover(Tracks[I].ProposedCoverData, CoverDesc, dpSnowSkyEchoMini);
        Tracks[I].CoverDescription := CoverDesc;
      end;
  end;

  Result := TLibraryOperation.CreatePlan(Tracks, Preferences.Root, NameTpl,
    Fields, RenameFiles, FolderTpl, OrganizeFolders, Profile);
  try
    Result.Apply(nil);
    if Result.Manifest <> '' then
      Preferences.History := Result.Manifest;
    SyncTracksFromOperation(Result);
    RefreshPlan;
    SaveSessionFile;
  except
    Result.Free;
    raise;
  end;
end;

function TLibraryService.ListHistories(const RootPath: string = ''): THistoryEntries;
var
  RootDir, HistDir, Manifest: string;
  Rec: TSearchRec;
  I, J, N: Integer;
  Tmp: THistoryEntry;
  Lines: TStringList;
  RootData: TJSONData;
  FilesArr: TJSONArray;
  EventsPath, Raw, Line: string;
  EventsStream: TFileStream;
  P, Idx: Integer;
  States: array of string;
begin
  Result := nil;
  RootDir := Trim(RootPath);
  if RootDir = '' then
    RootDir := Preferences.Root;
  if RootDir = '' then
    Exit;

  HistDir := IncludeTrailingPathDelimiter(ExcludeTrailingPathDelimiter(ExpandFileName(RootDir))) +
             '.organizador-mp3' + PathDelim + 'historico';
  if not DirectoryExists(HistDir) then
    Exit;

  if FindFirst(IncludeTrailingPathDelimiter(HistDir) + '*', faDirectory, Rec) <> 0 then
    Exit;
  try
    repeat
      if (Rec.Name = '.') or (Rec.Name = '..') or ((Rec.Attr and faDirectory) = 0) then
        Continue;
      Manifest := IncludeTrailingPathDelimiter(HistDir) + Rec.Name + PathDelim + 'operation.json';
      if not FileExists(Manifest) then
        Continue;

      Tmp := Default(THistoryEntry);
      Tmp.OperationID := Rec.Name;
      Tmp.ManifestPath := Manifest;
      Tmp.ModifiedAt := FileDateToDateTime(FileAge(Manifest));

      try
        Lines := TStringList.Create;
        try
          Lines.LoadFromFile(Manifest);
          RootData := GetJSON(Lines.Text);
          try
            if RootData.JSONType = jtObject then
            begin
              Tmp.OperationID := TJSONObject(RootData).Get('id', Rec.Name);
              FilesArr := TJSONObject(RootData).Find('files') as TJSONArray;
              if Assigned(FilesArr) then
                Tmp.FileCount := FilesArr.Count;
            end;
          finally
            RootData.Free;
          end;
        finally
          Lines.Free;
        end;

        if Tmp.FileCount > 0 then
        begin
          SetLength(States, Tmp.FileCount);
          for I := 0 to High(States) do
            States[I] := 'pending';

          EventsPath := IncludeTrailingPathDelimiter(HistDir) + Rec.Name + PathDelim + 'events.jsonl';
          if FileExists(EventsPath) then
          begin
            Raw := '';
            EventsStream := TFileStream.Create(EventsPath, fmOpenRead or fmShareDenyWrite);
            try
              if EventsStream.Size <= 16 * 1024 * 1024 then
              begin
                SetLength(Raw, EventsStream.Size);
                if EventsStream.Size > 0 then
                  EventsStream.ReadBuffer(Raw[1], EventsStream.Size);
              end;
            finally
              EventsStream.Free;
            end;

            P := Pos(#10, Raw);
            while P > 0 do
            begin
              Line := Copy(Raw, 1, P - 1);
              Delete(Raw, 1, P);
              try
                RootData := GetJSON(Line);
                try
                  if RootData.JSONType = jtObject then
                  begin
                    Idx := TJSONObject(RootData).Get('index', -1);
                    if (Idx >= 0) and (Idx <= High(States)) then
                      States[Idx] := TJSONObject(RootData).Get('state', '');
                  end;
                finally
                  RootData.Free;
                end;
              except
                { Ignore malformed trailing journal line in listing }
              end;
              P := Pos(#10, Raw);
            end;
          end;

          for I := 0 to High(States) do
          begin
            if States[I] = 'applied' then
              Inc(Tmp.AppliedCount)
            else if States[I] = 'restored' then
              Inc(Tmp.RestoredCount)
            else if (States[I] = 'failed') or (States[I] = 'restore_failed') then
              Inc(Tmp.FailedCount);
          end;
        end;
      except
        { Still show entry with basic metadata }
      end;

      N := Length(Result);
      SetLength(Result, N + 1);
      Result[N] := Tmp;
    until FindNext(Rec) <> 0;
  finally
    FindClose(Rec);
  end;

  { Sort newest first }
  for I := 0 to High(Result) - 1 do
    for J := I + 1 to High(Result) do
      if Result[J].ModifiedAt > Result[I].ModifiedAt then
      begin
        Tmp := Result[I];
        Result[I] := Result[J];
        Result[J] := Tmp;
      end;
end;

function TLibraryService.RehearseUndo(const ManifestPath: string): TUndoRehearsalReport;
var
  Op: TLibraryOperation;
  I: Integer;
  Item: TOperationItem;
  Entry: TUndoRehearsalItem;
  BackupPath, Reason: string;
begin
  Result := Default(TUndoRehearsalReport);
  Op := TLibraryOperation.Load(ManifestPath);
  try
    Result.ManifestPath := Op.Manifest;
    Result.OperationID := Op.OperationID;
    Result.Root := Op.Root;
    SetLength(Result.Items, Length(Op.Items));

    for I := 0 to High(Op.Items) do
    begin
      Item := Op.Items[I];
      Entry := Default(TUndoRehearsalItem);
      Entry.Index := I;
      Entry.SourcePath := Item.Source;
      Entry.TargetPath := Item.Target;
      Entry.CurrentState := Item.State;
      Reason := '';

      if Item.AfterHash = '' then
      begin
        Entry.Action := 'Ignorar';
        Entry.Reason := 'Item não foi aplicado';
        Entry.CanRestore := False;
        Inc(Result.AlreadyRestoredCount);
      end
      else
      begin
        BackupPath := IncludeTrailingPathDelimiter(ExtractFileDir(Op.Manifest)) +
                      IntToStr(I) + '.original.bin';
        if not FileExists(BackupPath) then
          Reason := 'Backup original ausente'
        else
        begin
          try
            if FileDigest(BackupPath) <> Item.BeforeHash then
              Reason := 'Backup original corrompido ou alterado';
          except
            on E: Exception do
              Reason := 'Erro ao ler backup: ' + E.Message;
          end;
        end;

        if Reason = '' then
        begin
          if FileExists(Item.Source) and (FileDigest(Item.Source) = Item.BeforeHash) then
          begin
            Entry.Action := 'Já restaurado';
            Entry.CanRestore := True;
            Inc(Result.AlreadyRestoredCount);
          end
          else if (Item.Source <> Item.Target) and
                  (FileExists(Item.Source) or DirectoryExists(Item.Source)) then
          begin
            Reason := 'Caminho original ocupado por outro arquivo/pasta';
          end
          else if FileExists(Item.Target) then
          begin
            try
              RequireRegularFile(Item.Target);
              if FileDigest(Item.Target) <> Item.AfterHash then
                Reason := 'Arquivo modificado após a operação';
            except
              on E: Exception do
                Reason := E.Message;
            end;
          end
          else if DirectoryExists(Item.Target) then
            Reason := 'Destino agora é uma pasta';
        end;

        if Entry.Action = '' then
        begin
          if Reason <> '' then
          begin
            Entry.Action := 'Bloqueado';
            Entry.Reason := Reason;
            Entry.CanRestore := False;
            Inc(Result.BlockedCount);
          end
          else
          begin
            Entry.Action := 'Restaurar';
            Entry.CanRestore := True;
            Inc(Result.RestorableCount);
          end;
        end;
      end;

      Result.Items[I] := Entry;
    end;
  finally
    Op.Free;
  end;
end;

function TLibraryService.UndoChanges(const ManifestPath: string): TLibraryOperation;
begin
  Result := TLibraryOperation.Load(ManifestPath);
  try
    Result.Undo(nil);
    Preferences.History := Result.Manifest;
    SyncTracksFromOperation(Result);
    RefreshPlan;
    SaveSessionFile;
  except
    Result.Free;
    raise;
  end;
end;

procedure TLibraryService.ExportCSV(const OutputPath: string);
begin
  RefreshPlan;
  ExportReview(Tracks, OutputPath);
end;

end.
