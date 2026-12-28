unit FileSafety;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils;

type
  TStopCheck = function: Boolean of object;
  EOperationCancelled = class(Exception);

  TExclusiveStream = class(THandleStream)
  public
    constructor Create(const Path: string);
    destructor Destroy; override;
    procedure Flush;
  end;

procedure CheckStop(Stop: TStopCheck);
function FileDigest(const Path: string; Stop: TStopCheck = nil): string;
function StreamDigest(Stream: TStream; Offset: Int64; Stop: TStopCheck = nil): string;
procedure RequireRegularFile(const Path: string);
procedure RequirePlainParents(const Path: string);
procedure CopyExclusive(const Source, Target: string; Stop: TStopCheck = nil);
procedure MoveExclusive(const Source, Target: string);
procedure PreserveFileInfo(const Source, Target: string);
procedure EnsureSubdirectoriesWithinRoot(const Root, TargetDir: string);
procedure RemoveEmptyDirsUpToRoot(const Root, StartDir: string);

implementation

uses
  sha1,
  {$IFDEF UNIX}BaseUnix{$ELSE}Windows{$ENDIF};

function NormalizedDir(const Path: string): string;
begin
  Result := ExcludeTrailingPathDelimiter(ExpandFileName(Path));
end;

function IsPathInsideRoot(const Candidate, Root: string): Boolean;
var
  C, R: string;
begin
  C := NormalizedDir(Candidate);
  R := NormalizedDir(Root);
  {$IFDEF WINDOWS}
  C := UTF8Encode(UnicodeLowerCase(UTF8Decode(C)));
  R := UTF8Encode(UnicodeLowerCase(UTF8Decode(R)));
  {$ENDIF}
  if C = R then
    Exit(True);
  Result := Copy(C, 1, Length(R) + 1) = (R + PathDelim);
end;

procedure CheckStop(Stop: TStopCheck);
begin
  if Assigned(Stop) and Stop() then
    raise EOperationCancelled.Create('Operação cancelada.');
end;

constructor TExclusiveStream.Create(const Path: string);
var
  H: THandle;
begin
  {$IFDEF UNIX}
  H := fpOpen(PChar(Path), O_WRONLY or O_CREAT or O_EXCL, &600);
  {$ELSE}
  H := CreateFileW(PWideChar(UTF8Decode(Path)), GENERIC_WRITE, 0, nil,
    CREATE_NEW, FILE_ATTRIBUTE_NORMAL, 0);
  {$ENDIF}
  if H = THandle(-1) then
    raise Exception.Create('Não foi possível criar sem sobrescrever: ' + Path);
  inherited Create(H);
end;

destructor TExclusiveStream.Destroy;
begin
  FileClose(Handle);
  inherited Destroy;
end;

procedure TExclusiveStream.Flush;
begin
  if not FileFlush(Handle) then
    raise Exception.Create('Falha ao sincronizar arquivo com o disco.');
end;

procedure RequirePlainParents(const Path: string);
var
  Parent, Previous: string;
  Attr: LongInt;
begin
  Parent := ExcludeTrailingPathDelimiter(ExtractFilePath(ExpandFileName(Path)));
  while Parent <> '' do
  begin
    Attr := FileGetAttr(Parent);
    if (Attr < 0) or ((Attr and faDirectory) = 0) then
      raise Exception.Create('Pasta não acessível: ' + Parent);
    {$IFDEF UNIX}
    if (Attr and faSymLink) <> 0 then
      raise Exception.Create('Pastas com links simbólicos não são aceitas para gravação.');
    {$ELSE}
    if (GetFileAttributesW(PWideChar(UTF8Decode(Parent))) and FILE_ATTRIBUTE_REPARSE_POINT) <> 0 then
      raise Exception.Create('Pastas com redirecionamentos não são aceitas para gravação.');
    {$ENDIF}
    Previous := Parent;
    Parent := ExcludeTrailingPathDelimiter(ExtractFilePath(Parent));
    if Parent = Previous then
      Break;
  end;
end;

procedure RequireRegularFile(const Path: string);
{$IFDEF UNIX}
var
  Info: Stat;
{$ELSE}
var
  Attr: DWORD;
{$ENDIF}
begin
  RequirePlainParents(Path);
  {$IFDEF UNIX}
  Info := Default(Stat);
  if (fpLStat(PChar(Path), Info) <> 0) or not FPS_ISREG(Info.st_mode) then
    raise Exception.Create('Não é um arquivo regular: ' + Path);
  if Info.st_nlink <> 1 then
    raise Exception.Create('Arquivo com múltiplos links não pode ser alterado: ' + Path);
  {$ELSE}
  Attr := GetFileAttributesW(PWideChar(UTF8Decode(Path)));
  if (Attr = INVALID_FILE_ATTRIBUTES) or
     ((Attr and (FILE_ATTRIBUTE_DIRECTORY or FILE_ATTRIBUTE_REPARSE_POINT)) <> 0) then
    raise Exception.Create('Não é um arquivo regular: ' + Path);
  {$ENDIF}
end;

function StreamDigest(Stream: TStream; Offset: Int64; Stop: TStopCheck): string;
var
  Context: TSHA1Context;
  Digest: TSHA1Digest;
  Buffer: array[0..65535] of Byte;
  N: Integer;
begin
  Buffer[0] := 0;
  SHA1Init(Context);
  Stream.Position := Offset;
  repeat
    CheckStop(Stop);
    N := Stream.Read(Buffer, SizeOf(Buffer));
    if N > 0 then
      SHA1Update(Context, Buffer, N);
  until N = 0;
  SHA1Final(Context, Digest);
  Result := SHA1Print(Digest);
end;

function FileDigest(const Path: string; Stop: TStopCheck): string;
var
  Stream: TFileStream;
begin
  Stream := TFileStream.Create(Path, fmOpenRead or fmShareDenyWrite);
  try
    Result := StreamDigest(Stream, 0, Stop);
  finally
    Stream.Free;
  end;
end;

procedure PreserveFileInfo(const Source, Target: string);
{$IFDEF UNIX}
var
  Info: Stat;
{$ENDIF}
begin
  {$IFDEF UNIX}
  Info := Default(Stat);
  if fpStat(PChar(Source), Info) <> 0 then
    raise Exception.Create('Não foi possível ler as permissões originais.');
  if fpChmod(PChar(Target), Info.st_mode and &777) <> 0 then
    raise Exception.Create('Não foi possível preservar as permissões.');
  {$ENDIF}
  if FileSetDate(Target, FileAge(Source)) <> 0 then
    raise Exception.Create('Não foi possível preservar a data do arquivo.');
end;

procedure CopyExclusive(const Source, Target: string; Stop: TStopCheck);
var
  Input: TFileStream;
  Output: TExclusiveStream;
  Buffer: array[0..65535] of Byte;
  N: Integer;
begin
  Buffer[0] := 0;
  Input := TFileStream.Create(Source, fmOpenRead or fmShareDenyWrite);
  try
    Output := TExclusiveStream.Create(Target);
    try
      repeat
        CheckStop(Stop);
        N := Input.Read(Buffer, SizeOf(Buffer));
        if N > 0 then
          Output.WriteBuffer(Buffer, N);
      until N = 0;
      Output.Flush;
    finally
      Output.Free;
    end;
  finally
    Input.Free;
  end;
  PreserveFileInfo(Source, Target);
end;

procedure MoveExclusive(const Source, Target: string);
begin
  {$IFDEF UNIX}
  { link creates the destination atomically only if the path is unoccupied. }
  if fpLink(PChar(Source), PChar(Target)) <> 0 then
    raise Exception.Create('Destino ocupado ou movimento não permitido: ' + Target);
  if fpUnlink(PChar(Source)) <> 0 then
    raise Exception.Create('Destino criado, mas origem não removida. Consulte o histórico: ' + Source);
  {$ELSE}
  if not MoveFileW(PWideChar(UTF8Decode(Source)), PWideChar(UTF8Decode(Target))) then
    raise Exception.Create('Destino ocupado ou movimento não permitido: ' + Target);
  {$ENDIF}
end;

procedure EnsureSubdirectoriesWithinRoot(const Root, TargetDir: string);
var
  NormRoot, NormTarget, Rel, Current, Segment: string;
  P: Integer;
begin
  NormRoot := NormalizedDir(Root);
  NormTarget := NormalizedDir(TargetDir);

  if not IsPathInsideRoot(NormTarget, NormRoot) then
    raise Exception.Create('Pasta de destino fora da biblioteca analisada: ' + NormTarget);

  RequirePlainParents(IncludeTrailingPathDelimiter(NormRoot) + 'placeholder');
  if NormTarget = NormRoot then
    Exit;

  Rel := Copy(NormTarget, Length(NormRoot) + 2, MaxInt);
  Current := NormRoot;
  while Rel <> '' do
  begin
    P := Pos(PathDelim, Rel);
    if P > 0 then
    begin
      Segment := Copy(Rel, 1, P - 1);
      Delete(Rel, 1, P);
    end
    else
    begin
      Segment := Rel;
      Rel := '';
    end;

    if (Segment = '') or (Segment = '.') or (Segment = '..') then
      raise Exception.Create('Segmento de pasta inválido: ' + Segment);
    if SameText(Segment, '.organizador-mp3') then
      raise Exception.Create('A pasta .organizador-mp3 é reservada.');

    Current := IncludeTrailingPathDelimiter(Current) + Segment;
    RequirePlainParents(Current);
    if not DirectoryExists(Current) then
    begin
      if not CreateDir(Current) then
        raise Exception.Create('Não foi possível criar pasta de destino: ' + Current);
    end;
    RequirePlainParents(IncludeTrailingPathDelimiter(Current) + 'placeholder');
  end;
end;

function IsDirEmpty(const Dir: string): Boolean;
var
  Rec: TSearchRec;
begin
  Result := True;
  if FindFirst(IncludeTrailingPathDelimiter(Dir) + '*', faAnyFile, Rec) <> 0 then
    Exit;
  try
    repeat
      if (Rec.Name <> '.') and (Rec.Name <> '..') then
        Exit(False);
    until FindNext(Rec) <> 0;
  finally
    FindClose(Rec);
  end;
end;

procedure RemoveEmptyDirsUpToRoot(const Root, StartDir: string);
var
  NormRoot, Current, Parent: string;
begin
  NormRoot := NormalizedDir(Root);
  Current := NormalizedDir(StartDir);

  while (Current <> '') and (Current <> NormRoot) and IsPathInsideRoot(Current, NormRoot) do
  begin
    if SameText(ExtractFileName(Current), '.organizador-mp3') then
      Break;
    if not DirectoryExists(Current) then
      Break;
    if not IsDirEmpty(Current) then
      Break;
    if not RemoveDir(Current) then
      Break;
    Parent := ExcludeTrailingPathDelimiter(ExtractFilePath(Current));
    if Parent = Current then
      Break;
    Current := Parent;
  end;
end;

end.
