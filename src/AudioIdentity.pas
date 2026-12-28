unit AudioIdentity;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, MusicCatalog, CatalogClient;

type
  TFingerprint = record
    Duration: Integer;
    Value: string;
  end;

  TAudioIdentityJob = class(TThread)
  private
    FClient: TCatalogClient;
    FPath: string;
    FExecutable: string;
    FKey: string;
    FContact: string;
    FDone: LongInt;
    function Stopped: Boolean;
  protected
    procedure Execute; override;
    procedure DoTerminate; override;
  public
    Records: TRecordings;
    ErrorText: string;
    Cancelled: Boolean;
    constructor Create(Client: TCatalogClient; const Path, Executable, Key, Contact: string);
    function Done: Boolean;
  end;

function ParseFingerprint(const JSON: string): TFingerprint;
function AudioLookupBody(const Fingerprint: TFingerprint; const Key: string): string;
function ParseAudioMatches(const JSON: string): TRecordings;
function CalculateFingerprint(const Path, Executable: string; Cancelled: TCancelCheck): TFingerprint;

implementation

uses
  fpjson, jsonparser, Process, Pipes, FileSafety;

procedure CheckCancelled(Cancelled: TCancelCheck);
begin
  if Assigned(Cancelled) and Cancelled() then
    raise ECatalogCancelled.Create('Identificação cancelada.');
end;

function ParseFingerprint(const JSON: string): TFingerprint;
var
  D: TJSONData;
  O: TJSONObject;
  Duration: Double;
  I: Integer;
begin
  Result := Default(TFingerprint);
  D := GetJSON(JSON);
  try
    if D.JSONType <> jtObject then
      raise Exception.Create('Resposta inválida do fpcalc.');
    O := TJSONObject(D);
    Duration := O.Get('duration', 0.0);
    if (Duration < 1) or (Duration > 86400) then
      raise Exception.Create('Duração inválida do áudio.');
    Result.Duration := Round(Duration);
    Result.Value := O.Get('fingerprint', '');
    if (Length(Result.Value) < 8) or (Length(Result.Value) > 20000) then
      raise Exception.Create('Impressão digital inválida.');
    for I := 1 to Length(Result.Value) do
      if not (Result.Value[I] in ['a'..'z', 'A'..'Z', '0'..'9', '_', '-', '=']) then
        raise Exception.Create('Impressão digital inválida.');
  finally
    D.Free;
  end;
end;

function EncodeParam(const S: string): string;
var
  I: Integer;
begin
  Result := '';
  for I := 1 to Length(S) do
  begin
    if S[I] in ['a'..'z', 'A'..'Z', '0'..'9', '_', '-', '.'] then
      Result := Result + S[I]
    else
      Result := Result + '%' + IntToHex(Ord(S[I]), 2);
  end;
end;

function AudioLookupBody(const Fingerprint: TFingerprint; const Key: string): string;
begin
  if (Trim(Key) = '') or (Length(Key) > 200) then
    raise Exception.Create('Configure a chave de aplicação AcoustID em Preferências.');
  Result := 'format=json&meta=recordings&client=' + EncodeParam(Trim(Key)) +
            '&duration=' + IntToStr(Fingerprint.Duration) +
            '&fingerprint=' + EncodeParam(Fingerprint.Value);
end;

function ParseAudioMatches(const JSON: string): TRecordings;
var
  D, R, A, V, Artists: TJSONData;
  O, Rec: TJSONObject;
  I, J, K, N: Integer;
  ID, Artist: string;
  Seen: TStringList;
begin
  Result := nil;
  D := GetJSON(JSON);
  Seen := TStringList.Create;
  try
    if D.JSONType <> jtObject then
      raise Exception.Create('Resposta inválida do AcoustID.');
    O := TJSONObject(D);
    if O.Get('status', '') <> 'ok' then
      raise Exception.Create('AcoustID recusou a consulta. Confira a chave da aplicação e tente novamente.');

    R := O.Find('results');
    if (R = nil) or (R.JSONType <> jtArray) then
      Exit;

    for I := 0 to R.Count - 1 do
    begin
      if R.Items[I].JSONType <> jtObject then
        Continue;
      A := TJSONObject(R.Items[I]).Find('recordings');
      if (A = nil) or (A.JSONType <> jtArray) then
        Continue;

      for J := 0 to A.Count - 1 do
      begin
        if Length(Result) >= 20 then
          Exit;
        if A.Items[J].JSONType <> jtObject then
          Continue;
        Rec := TJSONObject(A.Items[J]);
        ID := Rec.Get('id', '');
        if not ValidMBID(ID) or (Seen.IndexOf(ID) >= 0) then
          Continue;

        Artist := '';
        Artists := Rec.Find('artists');
        if (Artists <> nil) and (Artists.JSONType = jtArray) then
        begin
          for K := 0 to Artists.Count - 1 do
          begin
            V := Artists.Items[K];
            if V.JSONType <> jtObject then
              Continue;
            if Artist <> '' then
              Artist := Artist + ' / ';
            Artist := Artist + TJSONObject(V).Get('name', '');
          end;
        end;

        Seen.Add(ID);
        N := Length(Result);
        SetLength(Result, N + 1);
        Result[N].ID := ID;
        Result[N].Title := Rec.Get('title', '');
        Result[N].Artist := Artist;
        Result[N].Score := Round(TJSONObject(R.Items[I]).Get('score', 0.0) * 100);
        if Result[N].Score < 0 then
          Result[N].Score := 0
        else if Result[N].Score > 100 then
          Result[N].Score := 100;
        Result[N].Comment := 'Candidato pelo áudio — confira versão e edição';
      end;
    end;
  finally
    Seen.Free;
    D.Free;
  end;
end;

function CalculateFingerprint(const Path, Executable: string; Cancelled: TCancelCheck): TFingerprint;
var
  Proc: TProcess;
  OutputData, Errors: RawByteString;
  Started: QWord;

  procedure Drain(Stream: TInputPipeStream; var Data: RawByteString);
  var
    Buffer: array[0..8191] of Byte;
    N, L: Integer;
  begin
    Buffer[0] := 0;
    while Stream.NumBytesAvailable > 0 do
    begin
      CheckCancelled(Cancelled);
      N := Stream.Read(Buffer, SizeOf(Buffer));
      if N <= 0 then
        Break;
      L := Length(Data);
      if L + N > 1024 * 1024 then
        raise Exception.Create('Saída do fpcalc excedeu o limite.');
      SetLength(Data, L + N);
      Move(Buffer[0], Data[L + 1], N);
    end;
  end;

begin
  OutputData := '';
  Errors := '';
  RequireRegularFile(Path);
  CheckCancelled(Cancelled);
  Proc := TProcess.Create(nil);
  try
    Proc.Executable := Executable;
    if Proc.Executable = '' then
      Proc.Executable := 'fpcalc';
    Proc.Options := [poUsePipes];
    {$IFDEF WINDOWS}
    Proc.ShowWindow := swoHIDE;
    {$ENDIF}
    Proc.Parameters.Add('-json');
    Proc.Parameters.Add('-length');
    Proc.Parameters.Add('120');
    Proc.Parameters.Add(ExpandFileName(Path));

    try
      Proc.Execute;
    except
      raise Exception.Create('fpcalc não encontrado. Instale Chromaprint e configure o caminho em Preferências.');
    end;

    Started := GetTickCount64;
    repeat
      CheckCancelled(Cancelled);
      Drain(Proc.Output, OutputData);
      Drain(Proc.Stderr, Errors);
      if not Proc.Running then
        Break;
      if GetTickCount64 - Started > 60000 then
        raise Exception.Create('Tempo de análise do áudio esgotado.');
      Sleep(20);
    until False;

    Drain(Proc.Output, OutputData);
    Drain(Proc.Stderr, Errors);
    if Proc.ExitStatus <> 0 then
      raise Exception.Create('fpcalc não conseguiu analisar este áudio.');
    Result := ParseFingerprint(OutputData);
  finally
    if Proc.Running then
    begin
      Proc.Terminate(1);
      Proc.WaitOnExit;
    end;
    Proc.Free;
  end;
end;

constructor TAudioIdentityJob.Create(Client: TCatalogClient; const Path, Executable, Key, Contact: string);
begin
  inherited Create(True);
  FreeOnTerminate := False;
  FClient := Client;
  FPath := Path;
  FExecutable := Executable;
  FKey := Key;
  FContact := Contact;
end;

function TAudioIdentityJob.Stopped: Boolean;
begin
  Result := Terminated;
end;

function TAudioIdentityJob.Done: Boolean;
begin
  Result := InterlockedCompareExchange(FDone, 0, 0) = 1;
end;

procedure TAudioIdentityJob.Execute;
var
  Fingerprint: TFingerprint;
  Response: TCatalogResponse;
  Problem: string;
begin
  try
    if not ValidContact(FContact) then
      raise Exception.Create('Configure o contato da aplicação em Preferências.');
    if Trim(FKey) = '' then
      raise Exception.Create('Configure a chave de aplicação AcoustID em Preferências.');
    Fingerprint := CalculateFingerprint(FPath, FExecutable, @Stopped);
    Response := FClient.LookupAudio(AudioLookupBody(Fingerprint, FKey), FContact, @Stopped);
    Problem := HTTPProblem(Response.Status);
    if Problem <> '' then
      raise Exception.Create(Problem);
    Records := ParseAudioMatches(Response.Body);
  except
    on E: ECatalogCancelled do
      Cancelled := True;
    on E: Exception do
      ErrorText := E.Message;
  end;
end;

procedure TAudioIdentityJob.DoTerminate;
begin
  Cancelled := Cancelled or Terminated;
  InterlockedExchange(FDone, 1);
  inherited DoTerminate;
end;

end.
