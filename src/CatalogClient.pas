unit CatalogClient;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fphttpclient;

type
  TCancelCheck = function: Boolean of object;
  ECatalogCancelled = class(Exception);

  TCatalogResponse = record
    Status: Integer;
    Body: RawByteString;
    RetryAfter: string;
  end;

  TCatalogTransport = class
  public
    function LookupAudio(const Body, Contact: string; Cancelled: TCancelCheck): TCatalogResponse; virtual;
    function Get(const URL, Contact: string; Cancelled: TCancelCheck): TCatalogResponse; virtual; abstract;
  end;

  TFPHTTPCatalogTransport = class(TCatalogTransport)
  public
    ProxyHost: string;
    ProxyPort: Word;
  protected
    function CreateHTTPClient: TFPHTTPClient; virtual;
    function Request(const URL, Body, Contact: string; Cancelled: TCancelCheck): TCatalogResponse;
  public
    function LookupAudio(const Body, Contact: string; Cancelled: TCancelCheck): TCatalogResponse; override;
    function Get(const URL, Contact: string; Cancelled: TCancelCheck): TCatalogResponse; override;
  end;

  TCatalogClient = class
  private
    FTransport: TCatalogTransport;
    FCache: TStringList;
    FRetryCount: Integer;
  public
    constructor Create(Transport: TCatalogTransport = nil);
    destructor Destroy; override;
    procedure ConfigureProxy(const Host: string; Port: Integer);
    function LookupAudio(const Body, Contact: string; Cancelled: TCancelCheck): TCatalogResponse;
    function Get(const URL, Contact: string; Cancelled: TCancelCheck): TCatalogResponse;
    property RetryCount: Integer read FRetryCount write FRetryCount;
  end;

  TCatalogJob = class(TThread)
  private
    FClient: TCatalogClient;
    FURL: string;
    FContact: string;
    FDone: LongInt;
    function WasCancelled: Boolean;
  protected
    procedure Execute; override;
    procedure DoTerminate; override;
  public
    Response: TCatalogResponse;
    ErrorText: string;
    Cancelled: Boolean;
    constructor Create(Client: TCatalogClient; const URL, Contact: string);
    function Done: Boolean;
  end;

function ValidContact(const S: string): Boolean;
function AllowedCatalogURL(const URL: string): Boolean;
function HTTPProblem(Status: Integer): string;
function RetryDelay(const Header: string; Attempt: Integer; UTCNow: TDateTime): Integer;

implementation

uses
  MusicCatalog, opensslsockets, sslsockets, ssockets, URIParser, DateUtils, HTTPSProxy;

const
  MaxResponseBytes = 4 * 1024 * 1024;
  ApplicationID = 'araujo.organizadormp3';

type
  TCacheEntry = class
    Response: TCatalogResponse;
    Created: QWord;
  end;

var
  RateLock: TRTLCriticalSection;
  NextRequest: QWord;

function ValidContact(const S: string): Boolean;
var
  I: Integer;
begin
  Result := False;
  if (Length(S) < 5) or (Length(S) > 250) then
    Exit;
  for I := 1 to Length(S) do
    if (Ord(S[I]) <= 32) or (S[I] in ['(', ')']) then
      Exit;
  Result := (Pos('https://', S) = 1) or ((Pos('@', S) > 1) and (Pos('@', S) < Length(S)));
end;

function AllowedCatalogURL(const URL: string): Boolean;
var
  ID: string;
begin
  if Pos('https://musicbrainz.org/ws/2/', URL) = 1 then
    Exit(True);
  if Pos('https://coverartarchive.org/release/', URL) <> 1 then
    Exit(False);
  ID := Copy(URL, Length('https://coverartarchive.org/release/') + 1, 36);
  Result := ValidMBID(ID) and (URL = CoverURL(ID));
end;

procedure CheckCancelled(Cancelled: TCancelCheck);
begin
  if Assigned(Cancelled) and Cancelled() then
    raise ECatalogCancelled.Create('Consulta cancelada.');
end;

procedure WaitForSlot(Cancelled: TCancelCheck);
var
  Allowed: Boolean;
  NowTick: QWord;
begin
  repeat
    CheckCancelled(Cancelled);
    EnterCriticalSection(RateLock);
    try
      NowTick := GetTickCount64;
      Allowed := NowTick >= NextRequest;
      if Allowed then
        NextRequest := NowTick + 1100;
    finally
      LeaveCriticalSection(RateLock);
    end;
    if not Allowed then
      Sleep(25);
  until Allowed;
end;

function HTTPProblem(Status: Integer): string;
begin
  case Status of
    200: Result := '';
    404: Result := 'Não encontrado no serviço (HTTP 404).';
    429, 503: Result := 'Serviço ocupado ou limite de consultas atingido. Aguarde e tente novamente.';
    400: Result := 'O catálogo recusou os parâmetros da consulta.';
    401, 403: Result := 'Acesso recusado. Confira o contato da aplicação e tente mais tarde.';
  else
    Result := Format('O serviço respondeu com HTTP %d.', [Status]);
  end;
end;

type
  TRequestGuard = class
    Cancelled: TCancelCheck;
    Started: QWord;
    procedure Check;
    procedure Progress(Sender: TObject; const ContentLength, CurrentPos: Int64);
    procedure Redirect(Sender: TObject; const Source: string; var Destination: string);
    procedure SocketCreated(Sender: TObject; Handler: TSocketHandler);
  end;

  TLimitedResponse = class(TMemoryStream)
    Guard: TRequestGuard;
    function Write(const Buffer; Count: LongInt): LongInt; override;
  end;

procedure TRequestGuard.Check;
begin
  CheckCancelled(Cancelled);
  if GetTickCount64 - Started > 18000 then
    raise Exception.Create('Tempo de consulta esgotado. Tente novamente.');
end;

procedure TRequestGuard.Progress(Sender: TObject; const ContentLength, CurrentPos: Int64);
begin
  Check;
  if (ContentLength > MaxResponseBytes) or (CurrentPos > MaxResponseBytes) then
    raise Exception.Create('Resposta excede o limite de tamanho.');
end;

procedure TRequestGuard.Redirect(Sender: TObject; const Source: string; var Destination: string);
var
  Resolved: string;
  U: TURI;
begin
  Check;
  if not ResolveRelativeURI(Source, Destination, Resolved) then
    raise Exception.Create('Redirecionamento inválido.');
  U := ParseURI(Resolved);
  if (LowerCase(U.Protocol) <> 'https') or (U.Host = '') or
     (U.Username <> '') or (U.Password <> '') then
    raise Exception.Create('Redirecionamento exige HTTPS sem credenciais.');
  Destination := Resolved;
end;

procedure TRequestGuard.SocketCreated(Sender: TObject; Handler: TSocketHandler);
var
  CA: string;
begin
  Check;
  if not (Handler is TSSLSocketHandler) then
    raise Exception.Create('A consulta exige HTTPS.');
  CA := GetEnvironmentVariable('SSL_CERT_FILE');
  if CA = '' then
  begin
    CA := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0))) + 'cacert.pem';
    if not FileExists(CA) then
      CA := '/etc/ssl/certs/ca-certificates.crt';
    if not FileExists(CA) then
      CA := '/etc/pki/tls/certs/ca-bundle.crt';
    if not FileExists(CA) then
      CA := '/etc/ssl/cert.pem';
  end;
  if not FileExists(CA) then
    raise Exception.Create('Certificados HTTPS ausentes. Configure SSL_CERT_FILE ou coloque cacert.pem junto ao aplicativo.');
  TSSLSocketHandler(Handler).CertificateData.CertCA.FileName := CA;
end;

function TLimitedResponse.Write(const Buffer; Count: LongInt): LongInt;
begin
  Guard.Check;
  if (Count < 0) or (Position + Count > MaxResponseBytes) then
    raise Exception.Create('Resposta excede o limite de tamanho.');
  Result := inherited Write(Buffer, Count);
end;

function TFPHTTPCatalogTransport.CreateHTTPClient: TFPHTTPClient;
begin
  Result := TProxyHTTPClient.Create(nil);
  Result.Proxy.Host := ProxyHost;
  Result.Proxy.Port := ProxyPort;
end;

function TFPHTTPCatalogTransport.Request(const URL, Body, Contact: string;
  Cancelled: TCancelCheck): TCatalogResponse;
var
  HTTP: TFPHTTPClient;
  Data: TLimitedResponse;
  Guard: TRequestGuard;
  RequestData: TStringStream;
begin
  Result := Default(TCatalogResponse);
  if not AllowedCatalogURL(URL) and (URL <> 'https://api.acoustid.org/v2/lookup') then
    raise Exception.Create('Endereço de catálogo não permitido.');
  if not ValidContact(Contact) then
    raise Exception.Create('Informe um e-mail ou URL HTTPS de contato da aplicação.');

  WaitForSlot(Cancelled);
  Guard := TRequestGuard.Create;
  try
    Guard.Cancelled := Cancelled;
    Guard.Started := GetTickCount64;
    Data := TLimitedResponse.Create;
    try
      Data.Guard := Guard;
      HTTP := CreateHTTPClient;
      try
        HTTP.ConnectTimeout := 6000;
        HTTP.IOTimeout := 6000;
        HTTP.VerifySSLCertificate := True;
        HTTP.AllowRedirect := Body = '';
        HTTP.MaxRedirects := 5;
        HTTP.OnDataReceived := @Guard.Progress;
        HTTP.OnRedirect := @Guard.Redirect;
        HTTP.AfterSocketHandlerCreate := @Guard.SocketCreated;
        HTTP.AddHeader('User-Agent', ApplicationID + '/0.4 (' + Contact + ')');
        HTTP.AddHeader('Accept-Encoding', 'identity');
        Guard.Check;

        if Body = '' then
          HTTP.HTTPMethod('GET', URL, Data, [])
        else
        begin
          HTTP.AddHeader('Content-Type', 'application/x-www-form-urlencoded');
          RequestData := TStringStream.Create(Body);
          try
            HTTP.RequestBody := RequestData;
            HTTP.HTTPMethod('POST', URL, Data, []);
          finally
            HTTP.RequestBody := nil;
            RequestData.Free;
          end;
        end;

        Guard.Check;
        Result.Status := HTTP.ResponseStatusCode;
        Result.RetryAfter := HTTP.GetHeader(HTTP.ResponseHeaders, 'Retry-After');
        SetLength(Result.Body, Data.Size);
        if Data.Size > 0 then
          Move(Data.Memory^, Result.Body[1], Data.Size);
      finally
        HTTP.Free;
      end;
    finally
      Data.Free;
    end;
  finally
    Guard.Free;
  end;
end;

function TCatalogTransport.LookupAudio(const Body, Contact: string; Cancelled: TCancelCheck): TCatalogResponse;
begin
  raise Exception.Create('Transporte sem suporte à identificação pelo áudio.');
end;

function TFPHTTPCatalogTransport.Get(const URL, Contact: string; Cancelled: TCancelCheck): TCatalogResponse;
begin
  if not AllowedCatalogURL(URL) then
    raise Exception.Create('Endereço de catálogo não permitido.');
  Result := Request(URL, '', Contact, Cancelled);
end;

function TFPHTTPCatalogTransport.LookupAudio(const Body, Contact: string; Cancelled: TCancelCheck): TCatalogResponse;
begin
  Result := Request('https://api.acoustid.org/v2/lookup', Body, Contact, Cancelled);
end;

function RetryDelay(const Header: string; Attempt: Integer; UTCNow: TDateTime): Integer;
const
  Months = 'JanFebMarAprMayJunJulAugSepOctNovDec';
var
  Seconds: Int64;
  D, M, Y, H, N, S: Integer;
  DT: TDateTime;
begin
  Result := -1;
  if Header = '' then
    Exit(1 shl Attempt);

  if TryStrToInt64(Trim(Header), Seconds) then
  begin
    if (Seconds >= 0) and (Seconds <= 60) then
      Result := Seconds;
    Exit;
  end;

  { IMF-fixdate. Unknown or long waits return control to the user without retry. }
  if (Length(Header) <> 29) or (Copy(Header, 26, 4) <> ' GMT') then
    Exit;

  D := StrToIntDef(Copy(Header, 6, 2), 0);
  M := Pos(Copy(Header, 9, 3), Months);
  if (M = 0) or ((M - 1) mod 3 <> 0) then
    Exit;
  M := (M - 1) div 3 + 1;
  Y := StrToIntDef(Copy(Header, 13, 4), 0);
  H := StrToIntDef(Copy(Header, 18, 2), -1);
  N := StrToIntDef(Copy(Header, 21, 2), -1);
  S := StrToIntDef(Copy(Header, 24, 2), -1);
  if (D < 1) or (Y < 1) or (H < 0) or (N < 0) or (S < 0) then
    Exit;

  if not TryEncodeDateTime(Y, M, D, H, N, S, 0, DT) then
    Exit;

  Seconds := Trunc((DT - UTCNow) * 86400 + 0.999);
  if Seconds < 0 then
    Seconds := 0;
  if Seconds <= 60 then
    Result := Seconds;
end;

procedure WaitRetry(Seconds: Integer; Cancelled: TCancelCheck);
var
  Finish: QWord;
begin
  Finish := GetTickCount64 + QWord(Seconds) * 1000;
  repeat
    CheckCancelled(Cancelled);
    if GetTickCount64 >= Finish then
      Break;
    Sleep(25);
  until False;
end;

function TCatalogClient.LookupAudio(const Body, Contact: string; Cancelled: TCancelCheck): TCatalogResponse;
var
  Attempt, Delay: Integer;
begin
  CheckCancelled(Cancelled);
  if not ValidContact(Contact) then
    raise Exception.Create('Informe um contato válido.');
  Attempt := 0;
  repeat
    Result := FTransport.LookupAudio(Body, Contact, Cancelled);
    CheckCancelled(Cancelled);
    if ((Result.Status <> 429) and (Result.Status <> 503)) or
       (Attempt >= FRetryCount) or (Attempt >= 2) then
      Exit;
    Delay := RetryDelay(Result.RetryAfter, Attempt, LocalTimeToUniversal(Now));
    if Delay < 0 then
      Exit;
    WaitRetry(Delay, Cancelled);
    Inc(Attempt);
  until False;
end;

procedure TCatalogClient.ConfigureProxy(const Host: string; Port: Integer);
begin
  if not ValidProxyHost(Host) or (Port < 1) or (Port > 65535) then
    raise Exception.Create('Informe somente o nome do servidor proxy e uma porta entre 1 e 65535.');
  if FTransport is TFPHTTPCatalogTransport then
  begin
    TFPHTTPCatalogTransport(FTransport).ProxyHost := Host;
    TFPHTTPCatalogTransport(FTransport).ProxyPort := Port;
  end;
end;

constructor TCatalogClient.Create(Transport: TCatalogTransport);
begin
  inherited Create;
  FTransport := Transport;
  if FTransport = nil then
    FTransport := TFPHTTPCatalogTransport.Create;
  FCache := TStringList.Create;
end;

destructor TCatalogClient.Destroy;
var
  I: Integer;
begin
  for I := 0 to FCache.Count - 1 do
    FCache.Objects[I].Free;
  FCache.Free;
  FTransport.Free;
  inherited Destroy;
end;

function TCatalogClient.Get(const URL, Contact: string; Cancelled: TCancelCheck): TCatalogResponse;
var
  I, Attempt, Delay: Integer;
  Entry: TCacheEntry;
begin
  CheckCancelled(Cancelled);
  if not AllowedCatalogURL(URL) then
    raise Exception.Create('Endereço de catálogo não permitido.');
  if not ValidContact(Contact) then
    raise Exception.Create('Informe um contato válido para a aplicação.');

  I := FCache.IndexOf(URL);
  if I >= 0 then
  begin
    Entry := TCacheEntry(FCache.Objects[I]);
    if GetTickCount64 - Entry.Created < 15 * 60 * 1000 then
      Exit(Entry.Response);
    Entry.Free;
    FCache.Delete(I);
  end;

  Attempt := 0;
  repeat
    Result := FTransport.Get(URL, Contact, Cancelled);
    CheckCancelled(Cancelled);
    if ((Result.Status <> 429) and (Result.Status <> 503)) or
       (Attempt >= FRetryCount) or (Attempt >= 2) then
      Break;
    Delay := RetryDelay(Result.RetryAfter, Attempt, LocalTimeToUniversal(Now));
    if Delay < 0 then
      Break;
    WaitRetry(Delay, Cancelled);
    Inc(Attempt);
  until False;

  if ((Result.Status = 200) or (Result.Status = 404)) and (Length(Result.Body) <= 4 * 1024 * 1024) then
  begin
    if FCache.Count >= 16 then
    begin
      FCache.Objects[0].Free;
      FCache.Delete(0);
    end;
    Entry := TCacheEntry.Create;
    Entry.Response := Result;
    Entry.Created := GetTickCount64;
    FCache.AddObject(URL, Entry);
  end;
end;

constructor TCatalogJob.Create(Client: TCatalogClient; const URL, Contact: string);
begin
  inherited Create(True);
  FreeOnTerminate := False;
  FClient := Client;
  FURL := URL;
  FContact := Contact;
end;

function TCatalogJob.WasCancelled: Boolean;
begin
  Result := Terminated;
end;

function TCatalogJob.Done: Boolean;
begin
  Result := InterlockedCompareExchange(FDone, 0, 0) = 1;
end;

procedure TCatalogJob.Execute;
begin
  try
    Response := FClient.Get(FURL, FContact, @WasCancelled);
  except
    on E: ECatalogCancelled do
      Cancelled := True;
    on E: Exception do
      ErrorText := E.Message;
  end;
end;

procedure TCatalogJob.DoTerminate;
begin
  Cancelled := Cancelled or Terminated;
  InterlockedExchange(FDone, 1);
  inherited DoTerminate;
end;

initialization
  InitCriticalSection(RateLock);

finalization
  DoneCriticalSection(RateLock);

end.
