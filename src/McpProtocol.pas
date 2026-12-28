unit McpProtocol;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpjson,
  LibraryCore, LibraryOperations, LibraryService, MusicCatalog;

function BuildResult(ID: TJSONData; ResultObj: TJSONObject): string;
function BuildError(ID: TJSONData; Code: Integer; const Msg: string): string;
function BuildToolSuccess(ID: TJSONData; Payload: TJSONObject): string;
function BuildToolError(ID: TJSONData; const Msg: string): string;

function PropString(const Desc: string): TJSONObject;
function PropInteger(const Desc: string; DefaultVal: Integer): TJSONObject;
function PropBoolean(const Desc: string; DefaultVal: Boolean): TJSONObject;
function PropStringArray(const Desc: string): TJSONObject;
function PropObjectArray(const Desc: string): TJSONObject;
function BuildToolDef(const Name, Description: string; Props: TJSONObject;
  const Required: array of string): TJSONObject;

function TrackToJSON(Index: Integer; const T: TTrack; IncludeDetails: Boolean = False): TJSONObject;
function RehearsalReportToJSON(const Report: TRehearsalReport): TJSONObject;
function UndoRehearsalToJSON(const Report: TUndoRehearsalReport): TJSONObject;
function OperationToJSON(Op: TLibraryOperation): TJSONObject;
function RecordingsToJSON(const Recs: TRecordings): TJSONArray;
function ReleasesToJSON(const Rels: TReleases): TJSONArray;
function ReleaseMatchToJSON(const Match: TReleaseMatch): TJSONObject;
function HistoriesToJSON(const Items: THistoryEntries): TJSONArray;

implementation

uses
  DateUtils, ReviewWorkflow;

function CloneID(ID: TJSONData): TJSONData;
begin
  if ID = nil then
    Result := TJSONNull.Create
  else
    Result := ID.Clone;
end;

function BuildResult(ID: TJSONData; ResultObj: TJSONObject): string;
var
  Env: TJSONObject;
begin
  Env := TJSONObject.Create;
  try
    Env.Add('jsonrpc', '2.0');
    Env.Add('id', CloneID(ID));
    Env.Add('result', ResultObj);
    Result := Env.AsJSON;
  finally
    Env.Free;
  end;
end;

function BuildError(ID: TJSONData; Code: Integer; const Msg: string): string;
var
  Env, ErrObj: TJSONObject;
begin
  Env := TJSONObject.Create;
  try
    Env.Add('jsonrpc', '2.0');
    Env.Add('id', CloneID(ID));
    ErrObj := TJSONObject.Create;
    ErrObj.Add('code', Code);
    ErrObj.Add('message', Msg);
    Env.Add('error', ErrObj);
    Result := Env.AsJSON;
  finally
    Env.Free;
  end;
end;

function BuildToolSuccess(ID: TJSONData; Payload: TJSONObject): string;
var
  ResObj, ContentItem: TJSONObject;
  ContentArr: TJSONArray;
  TextStr: string;
begin
  ResObj := TJSONObject.Create;
  try
    TextStr := Payload.FormatJSON([], 2);
    ContentArr := TJSONArray.Create;
    ContentItem := TJSONObject.Create;
    ContentItem.Add('type', 'text');
    ContentItem.Add('text', TextStr);
    ContentArr.Add(ContentItem);
    ResObj.Add('content', ContentArr);
    ResObj.Add('structuredContent', Payload);
    ResObj.Add('isError', False);
    Result := BuildResult(ID, ResObj);
  except
    ResObj.Free;
    raise;
  end;
end;

function BuildToolError(ID: TJSONData; const Msg: string): string;
var
  ResObj, ContentItem: TJSONObject;
  ContentArr: TJSONArray;
begin
  ResObj := TJSONObject.Create;
  try
    ContentArr := TJSONArray.Create;
    ContentItem := TJSONObject.Create;
    ContentItem.Add('type', 'text');
    ContentItem.Add('text', Msg);
    ContentArr.Add(ContentItem);
    ResObj.Add('content', ContentArr);
    ResObj.Add('isError', True);
    Result := BuildResult(ID, ResObj);
  except
    ResObj.Free;
    raise;
  end;
end;

function PropString(const Desc: string): TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.Add('type', 'string');
  Result.Add('description', Desc);
end;

function PropInteger(const Desc: string; DefaultVal: Integer): TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.Add('type', 'integer');
  Result.Add('description', Desc);
  Result.Add('default', DefaultVal);
end;

function PropBoolean(const Desc: string; DefaultVal: Boolean): TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.Add('type', 'boolean');
  Result.Add('description', Desc);
  Result.Add('default', DefaultVal);
end;

function PropStringArray(const Desc: string): TJSONObject;
var
  ItemsObj: TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.Add('type', 'array');
  ItemsObj := TJSONObject.Create;
  ItemsObj.Add('type', 'string');
  Result.Add('items', ItemsObj);
  Result.Add('description', Desc);
end;

function PropObjectArray(const Desc: string): TJSONObject;
var
  ItemsObj: TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.Add('type', 'array');
  ItemsObj := TJSONObject.Create;
  ItemsObj.Add('type', 'object');
  Result.Add('items', ItemsObj);
  Result.Add('description', Desc);
end;

function BuildToolDef(const Name, Description: string; Props: TJSONObject;
  const Required: array of string): TJSONObject;
var
  Schema: TJSONObject;
  ReqArr: TJSONArray;
  I: Integer;
begin
  Result := TJSONObject.Create;
  Result.Add('name', Name);
  Result.Add('description', Description);
  Schema := TJSONObject.Create;
  Schema.Add('type', 'object');
  if Props <> nil then
    Schema.Add('properties', Props)
  else
    Schema.Add('properties', TJSONObject.Create);
  if Length(Required) > 0 then
  begin
    ReqArr := TJSONArray.Create;
    for I := 0 to High(Required) do
      ReqArr.Add(Required[I]);
    Schema.Add('required', ReqArr);
  end;
  Result.Add('inputSchema', Schema);
end;

function TrackToJSON(Index: Integer; const T: TTrack; IncludeDetails: Boolean = False): TJSONObject;
var
  OriginsObj: TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.Add('index', Index);
  Result.Add('path', T.Path);
  Result.Add('file_name', ExtractFileName(T.Path));
  Result.Add('selected', T.Selected);
  Result.Add('needs_review', NeedsReview(T));
  Result.Add('conflict', T.Conflict);
  Result.Add('title', T.Title);
  Result.Add('artist', T.Artist);
  Result.Add('album', T.Album);
  Result.Add('track', T.TrackNumber);
  Result.Add('disc', T.DiscNumber);
  Result.Add('year', T.Year);
  Result.Add('suggested_title', T.SuggestedTitle);
  Result.Add('suggested_artist', T.SuggestedArtist);
  Result.Add('suggested_album', T.SuggestedAlbum);
  Result.Add('suggested_track', T.SuggestedTrack);
  Result.Add('suggested_disc', T.SuggestedDisc);
  Result.Add('suggested_year', T.SuggestedYear);
  Result.Add('suggested_name', T.SuggestedName);
  Result.Add('suggested_target_path', T.SuggestedTargetPath);
  Result.Add('has_cover', T.HasCover);
  Result.Add('has_proposed_cover', T.ProposedCoverData <> '');
  if T.FlacMaxBlockSize > 0 then
    Result.Add('flac_max_block_size', T.FlacMaxBlockSize);

  if IncludeDetails then
  begin
    Result.Add('source_hash', T.SourceHash);
    Result.Add('note', T.Note);
    Result.Add('evidence', T.Evidence);
    Result.Add('pattern_label', T.PatternLabel);
    Result.Add('manually_edited', T.ManuallyEdited);
    Result.Add('recording_id', T.RecordingID);
    Result.Add('release_id', T.ReleaseID);
    Result.Add('cover_source', T.CoverSource);
    Result.Add('cover_description', T.CoverDescription);
    Result.Add('suggested_cover_url', T.SuggestedCoverURL);
    OriginsObj := TJSONObject.Create;
    OriginsObj.Add('title', T.Origins[0]);
    OriginsObj.Add('artist', T.Origins[1]);
    OriginsObj.Add('album', T.Origins[2]);
    OriginsObj.Add('track', T.Origins[3]);
    OriginsObj.Add('year', T.Origins[4]);
    OriginsObj.Add('disc', T.Origins[5]);
    OriginsObj.Add('cover', T.Origins[6]);
    Result.Add('origins', OriginsObj);
  end;
end;

function RehearsalReportToJSON(const Report: TRehearsalReport): TJSONObject;
var
  DirsArr, ItemsArr, DiffsArr: TJSONArray;
  ItemObj, DiffObj: TJSONObject;
  I, J: Integer;
begin
  Result := TJSONObject.Create;
  Result.Add('dry_run', True);
  Result.Add('rehearsal_id', Report.RehearsalID);
  Result.Add('root', Report.Root);
  Result.Add('name_template', Report.NameTemplate);
  Result.Add('folder_template', Report.FolderTemplate);
  Result.Add('device_profile', DeviceProfileToStr(Report.DeviceProfile));
  Result.Add('rename_files', Report.RenameFiles);
  Result.Add('organize_folders', Report.OrganizeFolders);
  Result.Add('verify_id3', Report.VerifyID3);
  Result.Add('total_selected', Report.TotalSelected);
  Result.Add('ready_count', Report.ReadyCount);
  Result.Add('unchanged_count', Report.UnchangedCount);
  Result.Add('blocked_count', Report.BlockedCount);

  DirsArr := TJSONArray.Create;
  for I := 0 to High(Report.Warnings) do
    DirsArr.Add(Report.Warnings[I]);
  Result.Add('warnings', DirsArr);

  DirsArr := TJSONArray.Create;
  for I := 0 to High(Report.DirectoriesToCreate) do
    DirsArr.Add(Report.DirectoriesToCreate[I]);
  Result.Add('directories_to_create', DirsArr);

  ItemsArr := TJSONArray.Create;
  for I := 0 to High(Report.Items) do
  begin
    ItemObj := TJSONObject.Create;
    ItemObj.Add('track_index', Report.Items[I].TrackIndex);
    ItemObj.Add('source_path', Report.Items[I].SourcePath);
    ItemObj.Add('target_path', Report.Items[I].TargetPath);
    ItemObj.Add('status', RehearsalStatusText(Report.Items[I].Status));
    ItemObj.Add('reason', Report.Items[I].Reason);
    ItemObj.Add('will_rename', Report.Items[I].WillRename);
    ItemObj.Add('will_move_folder', Report.Items[I].WillMoveFolder);
    ItemObj.Add('will_write_tags', Report.Items[I].WillWriteTags);
    ItemObj.Add('will_update_cover', Report.Items[I].WillUpdateCover);
    ItemObj.Add('cover_before', Report.Items[I].CoverBefore);
    ItemObj.Add('cover_after', Report.Items[I].CoverAfter);

    DiffsArr := TJSONArray.Create;
    for J := 0 to High(Report.Items[I].FieldDiffs) do
    begin
      DiffObj := TJSONObject.Create;
      DiffObj.Add('field', Report.Items[I].FieldDiffs[J].FieldName);
      DiffObj.Add('before', Report.Items[I].FieldDiffs[J].BeforeValue);
      DiffObj.Add('after', Report.Items[I].FieldDiffs[J].AfterValue);
      DiffObj.Add('origin', Report.Items[I].FieldDiffs[J].Origin);
      DiffsArr.Add(DiffObj);
    end;
    ItemObj.Add('field_diffs', DiffsArr);
    ItemsArr.Add(ItemObj);
  end;
  Result.Add('items', ItemsArr);
end;

function UndoRehearsalToJSON(const Report: TUndoRehearsalReport): TJSONObject;
var
  ItemsArr: TJSONArray;
  ItemObj: TJSONObject;
  I: Integer;
begin
  Result := TJSONObject.Create;
  Result.Add('dry_run', True);
  Result.Add('manifest_path', Report.ManifestPath);
  Result.Add('operation_id', Report.OperationID);
  Result.Add('root', Report.Root);
  Result.Add('restorable_count', Report.RestorableCount);
  Result.Add('already_restored_count', Report.AlreadyRestoredCount);
  Result.Add('blocked_count', Report.BlockedCount);

  ItemsArr := TJSONArray.Create;
  for I := 0 to High(Report.Items) do
  begin
    ItemObj := TJSONObject.Create;
    ItemObj.Add('index', Report.Items[I].Index);
    ItemObj.Add('source_path', Report.Items[I].SourcePath);
    ItemObj.Add('target_path', Report.Items[I].TargetPath);
    ItemObj.Add('current_state', Report.Items[I].CurrentState);
    ItemObj.Add('action', Report.Items[I].Action);
    ItemObj.Add('can_restore', Report.Items[I].CanRestore);
    ItemObj.Add('reason', Report.Items[I].Reason);
    ItemsArr.Add(ItemObj);
  end;
  Result.Add('items', ItemsArr);
end;

function OperationToJSON(Op: TLibraryOperation): TJSONObject;
var
  ItemsArr: TJSONArray;
  ItemObj: TJSONObject;
  I, AppliedCount, RestoredCount, UnchangedCount, FailedCount: Integer;
begin
  Result := TJSONObject.Create;
  Result.Add('operation_id', Op.OperationID);
  Result.Add('manifest_path', Op.Manifest);
  Result.Add('root', Op.Root);

  AppliedCount := 0;
  RestoredCount := 0;
  UnchangedCount := 0;
  FailedCount := 0;

  ItemsArr := TJSONArray.Create;
  for I := 0 to High(Op.Items) do
  begin
    if Op.Items[I].State = 'applied' then
      Inc(AppliedCount)
    else if Op.Items[I].State = 'restored' then
      Inc(RestoredCount)
    else if Op.Items[I].State = 'unchanged' then
      Inc(UnchangedCount)
    else if (Op.Items[I].State = 'failed') or (Op.Items[I].State = 'restore_failed') then
      Inc(FailedCount);

    ItemObj := TJSONObject.Create;
    ItemObj.Add('source', Op.Items[I].Source);
    ItemObj.Add('target', Op.Items[I].Target);
    ItemObj.Add('state', Op.Items[I].State);
    ItemObj.Add('error', Op.Items[I].ErrorText);
    ItemsArr.Add(ItemObj);
  end;

  Result.Add('applied_count', AppliedCount);
  Result.Add('restored_count', RestoredCount);
  Result.Add('unchanged_count', UnchangedCount);
  Result.Add('failed_count', FailedCount);
  Result.Add('items', ItemsArr);
end;

function RecordingsToJSON(const Recs: TRecordings): TJSONArray;
var
  I: Integer;
  Obj: TJSONObject;
begin
  Result := TJSONArray.Create;
  for I := 0 to High(Recs) do
  begin
    Obj := TJSONObject.Create;
    Obj.Add('id', Recs[I].ID);
    Obj.Add('title', Recs[I].Title);
    Obj.Add('artist', Recs[I].Artist);
    Obj.Add('score', Recs[I].Score);
    Obj.Add('comment', Recs[I].Comment);
    Result.Add(Obj);
  end;
end;

function ReleasesToJSON(const Rels: TReleases): TJSONArray;
var
  I: Integer;
  Obj: TJSONObject;
begin
  Result := TJSONArray.Create;
  for I := 0 to High(Rels) do
  begin
    Obj := TJSONObject.Create;
    Obj.Add('id', Rels[I].ID);
    Obj.Add('title', Rels[I].Title);
    Obj.Add('artist', Rels[I].Artist);
    Obj.Add('date', Rels[I].Date);
    Obj.Add('country', Rels[I].Country);
    Obj.Add('status', Rels[I].Status);
    Obj.Add('barcode', Rels[I].Barcode);
    Obj.Add('comment', Rels[I].Comment);
    Result.Add(Obj);
  end;
end;

function ReleaseMatchToJSON(const Match: TReleaseMatch): TJSONObject;
begin
  Result := TJSONObject.Create;
  Result.Add('release_id', Match.ReleaseID);
  Result.Add('recording_id', Match.RecordingID);
  Result.Add('album', Match.Album);
  Result.Add('title', Match.Title);
  Result.Add('artist', Match.Artist);
  Result.Add('track', Match.Track);
  Result.Add('disc', Match.Disc);
  Result.Add('year', Match.Year);
  Result.Add('match_count', Match.MatchCount);
  Result.Add('note', Match.Note);
end;

function HistoriesToJSON(const Items: THistoryEntries): TJSONArray;
var
  I: Integer;
  Obj: TJSONObject;
begin
  Result := TJSONArray.Create;
  for I := 0 to High(Items) do
  begin
    Obj := TJSONObject.Create;
    Obj.Add('operation_id', Items[I].OperationID);
    Obj.Add('manifest_path', Items[I].ManifestPath);
    Obj.Add('modified_at', DateToISO8601(Items[I].ModifiedAt, False));
    Obj.Add('file_count', Items[I].FileCount);
    Obj.Add('applied_count', Items[I].AppliedCount);
    Obj.Add('restored_count', Items[I].RestoredCount);
    Obj.Add('failed_count', Items[I].FailedCount);
    Result.Add(Obj);
  end;
end;

end.
