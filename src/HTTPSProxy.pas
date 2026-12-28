unit HTTPSProxy;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fphttpclient, ssockets, URIParser;

type
  { Adds HTTP CONNECT tunnelling without forwarding proxy settings to the origin. }
  TProxyHTTPClient = class(TFPHTTPClient)
  private
    FTarget: TURI;
    procedure CheckProgress(Sender: TObject);
  protected
    procedure DoNormalRequest(const AURI: TURI; const AMethod: string; AStream: TStream;
      const AAllowedResponseCodes: array of Integer; AHeadersOnly, AIsHttps: Boolean); override;
    function GetSocketHandler(const UseSSL: Boolean): TSocketHandler; override;
    procedure SendRequest(const AMethod: string; URI: TURI); override;
  end;

function ValidProxyHost(const Host: string): Boolean;

implementation

uses
  sslsockets, openssl, fpopenssl, sslbase;

type
  TConnectHandler = class(TSSLSocketHandler)
  private
    FContext: TSSLContext;
    FTLS: TSSL;
    FError: Integer;
  protected
    function GetLastSSLErrorString: string; override;
    function GetLastSSLErrorCode: Integer; override;
  public
    OnProgress: TNotifyEvent;
    TargetHost: string;
    TargetPort: Integer;
    constructor Create; override;
    destructor Destroy; override;
    function CreateCertGenerator: TX509Certificate; override;
    function Connect: Boolean; override;
    function Send(const Buffer; Count: Integer): Integer; override;
    function Recv(const Buffer; Count: Integer): Integer; override;
    function BytesAvailable: Integer; override;
    function Close: Boolean; override;
  end;

function ValidProxyHost(const Host: string): Boolean;
var
  I: Integer;
begin
  Result := Length(Host) <= 253;
  if not Result then
    Exit;
  for I := 1 to Length(Host) do
    if not (Host[I] in ['a'..'z', 'A'..'Z', '0'..'9', '-', '.']) then
      Exit(False);
end;

function TConnectHandler.CreateCertGenerator: TX509Certificate;
begin
  Result := TOpenSSLX509Certificate.Create;
end;

constructor TConnectHandler.Create;
begin
  inherited Create;
  if not InitSSLInterface then
    raise Exception.Create('OpenSSL indisponível.');
end;

destructor TConnectHandler.Destroy;
begin
  FTLS.Free;
  FContext.Free;
  inherited Destroy;
end;

function TConnectHandler.GetLastSSLErrorString: string;
begin
  Result := 'Falha TLS no túnel do proxy: ' + IntToStr(FError);
end;

function TConnectHandler.GetLastSSLErrorCode: Integer;
begin
  Result := FError;
end;

function TConnectHandler.Connect: Boolean;
var
  Request, Header, Destination: RawByteString;
  N, Offset: Integer;
  C: Char;
begin
  Result := False;
  C := #0;
  if not ValidProxyHost(TargetHost) or (TargetHost = '') then
    raise Exception.Create('Destino inválido para o proxy.');

  Destination := TargetHost + ':' + IntToStr(TargetPort);
  Request := 'CONNECT ' + Destination + ' HTTP/1.1' + #13#10 +
             'Host: ' + Destination + #13#10 +
             'User-Agent: araujo.organizadormp3/0.4' + #13#10 + #13#10;
  Offset := 1;
  while Offset <= Length(Request) do
  begin
    if Assigned(OnProgress) then
      OnProgress(Self);
    N := inherited Send(Request[Offset], Length(Request) - Offset + 1);
    if N <= 0 then
      raise Exception.Create('Não foi possível enviar a conexão ao proxy.');
    Inc(Offset, N);
  end;

  Header := '';
  repeat
    if Assigned(OnProgress) then
      OnProgress(Self);
    if inherited Recv(C, 1) <> 1 then
      raise Exception.Create('O proxy não respondeu à conexão.');
    Header := Header + C;
    if Length(Header) > 16384 then
      raise Exception.Create('Cabeçalho do proxy excedeu o limite.');
  until (Length(Header) >= 4) and (Copy(Header, Length(Header) - 3, 4) = #13#10#13#10);

  if not ((Copy(Header, 1, 13) = 'HTTP/1.1 200 ') or (Copy(Header, 1, 13) = 'HTTP/1.0 200 ')) then
    raise Exception.Create('O proxy recusou o túnel HTTPS. Verifique servidor, porta e permissão de acesso; autenticação de proxy não é suportada.');

  FContext := TSSLContext.Create(stAny);
  FContext.SetVerify(SSL_VERIFY_PEER, nil);
  if FContext.LoadVerifyLocations(CertificateData.CertCA.FileName, '') <> 1 then
    raise Exception.Create('Não foi possível carregar os certificados HTTPS.');

  FTLS := TSSL.Create(FContext);
  if FTLS.SetFd(Socket.Handle) <> 1 then
    raise Exception.Create('Não foi possível iniciar TLS.');
  if FTLS.Set1Host(TargetHost) <> 1 then
    raise Exception.Create('Não foi possível validar o nome do servidor.');
  if FTLS.Ctrl(SSL_CTRL_SET_TLSEXT_HOSTNAME, TLSEXT_NAMETYPE_host_name,
               PAnsiChar(AnsiString(TargetHost))) <> 1 then
    raise Exception.Create('Não foi possível configurar o destino TLS.');

  N := FTLS.Connect;
  FError := FTLS.GetError(N);
  if (N <> 1) or (FTLS.VerifyResult <> 0) then
    raise Exception.Create('Certificado HTTPS inválido ou conexão TLS recusada pelo destino.');

  SetSSLActive(True);
  Result := True;
end;

function TConnectHandler.Send(const Buffer; Count: Integer): Integer;
begin
  Result := FTLS.Write(@Buffer, Count);
  FError := FTLS.GetError(Result);
  if (Result <= 0) and (FError <> SSL_ERROR_ZERO_RETURN) then
    raise Exception.Create('Falha ou tempo esgotado ao enviar dados HTTPS pelo proxy.');
end;

function TConnectHandler.Recv(const Buffer; Count: Integer): Integer;
begin
  Result := FTLS.Read(@Buffer, Count);
  FError := FTLS.GetError(Result);
  if FError = SSL_ERROR_ZERO_RETURN then
    Result := 0
  else if Result <= 0 then
    raise Exception.Create('Falha ou tempo esgotado ao receber dados HTTPS pelo proxy.');
end;

function TConnectHandler.BytesAvailable: Integer;
begin
  if Assigned(FTLS) then
    Result := FTLS.Pending
  else
    Result := 0;
end;

function TConnectHandler.Close: Boolean;
begin
  FreeAndNil(FTLS);
  FreeAndNil(FContext);
  SetSSLActive(False);
  Result := inherited Close;
end;

procedure TProxyHTTPClient.CheckProgress(Sender: TObject);
begin
  if Assigned(OnDataReceived) then
    OnDataReceived(Self, 0, 0);
end;

procedure TProxyHTTPClient.DoNormalRequest(const AURI: TURI; const AMethod: string; AStream: TStream;
  const AAllowedResponseCodes: array of Integer; AHeadersOnly, AIsHttps: Boolean);
begin
  FTarget := AURI;
  inherited DoNormalRequest(AURI, AMethod, AStream, AAllowedResponseCodes, AHeadersOnly, AIsHttps);
end;

function TProxyHTTPClient.GetSocketHandler(const UseSSL: Boolean): TSocketHandler;
var
  Handler: TConnectHandler;
begin
  if not ProxyActive then
    Exit(inherited GetSocketHandler(UseSSL));
  if not UseSSL then
    raise Exception.Create('Proxy permitido apenas para HTTPS.');

  Handler := TConnectHandler.Create;
  try
    Handler.OnProgress := @CheckProgress;
    Handler.TargetHost := FTarget.Host;
    Handler.TargetPort := FTarget.Port;
    if Handler.TargetPort = 0 then
      Handler.TargetPort := 443;
    Handler.VerifyPeerCert := True;
    if Assigned(AfterSocketHandlerCreate) then
      AfterSocketHandlerCreate(Self, Handler);
    Result := Handler;
  except
    Handler.Free;
    raise;
  end;
end;

procedure TProxyHTTPClient.SendRequest(const AMethod: string; URI: TURI);
var
  Host: string;
begin
  Host := Proxy.Host;
  Proxy.Host := '';
  try
    inherited SendRequest(AMethod, URI);
  finally
    Proxy.Host := Host;
  end;
end;

end.
