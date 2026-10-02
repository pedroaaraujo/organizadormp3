program https_integration_tests;
{$mode objfpc}{$H+}
uses {$IFDEF UNIX}cthreads,{$ENDIF} Classes, SysUtils, fphttpclient, CatalogClient, HTTPSProxy;
type
  TLocalHTTP = class(TProxyHTTPClient)
    procedure HTTPMethod(const Method, URL: string; Stream: TStream; const Codes: array of Integer); override;
  end;
  TTransport = class(TFPHTTPCatalogTransport)
    function CreateHTTPClient: TFPHTTPClient; override;
  end;
var Port,LocalProxyPort,Mode,Count: Integer; T: TTransport; R: TCatalogResponse; Failed: Boolean;
procedure Check(Value: Boolean; const Msg: string);
begin Inc(Count); if not Value then raise Exception.Create(Msg); end;
function TTransport.CreateHTTPClient: TFPHTTPClient;
begin
  Result := TLocalHTTP.Create(nil);
  if Mode in [1,3,4] then begin Result.Proxy.Host := 'localhost'; Result.Proxy.Port := LocalProxyPort; end;
end;
procedure TLocalHTTP.HTTPMethod(const Method, URL: string; Stream: TStream; const Codes: array of Integer);
var Host,Path: string; RequestPort: Integer;
begin
  Host := 'localhost'; Path := '/ok'; RequestPort := Port;
  if Mode=5 then RequestPort := StrToInt(ParamStr(3));
  if Mode in [2,4] then Host := '127.0.0.1';
  if Mode=3 then Path := '/busy';
  inherited HTTPMethod(Method,'https://'+Host+':'+IntToStr(RequestPort)+Path,Stream,Codes);
end;
begin
  if ParamCount<2 then Halt(2);
  Port := StrToInt(ParamStr(1)); LocalProxyPort := StrToInt(ParamStr(2)); T := TTransport.Create;
  try
    Mode := 0; R := T.Get('https://musicbrainz.org/ws/2/recording/','local-test@example.invalid',nil);
    Check(R.Status=200,'HTTPS direto'); Check(R.Body='araujo.organizadormp3/0.4 (local-test@example.invalid)','cabeçalho recebido pelo servidor');
    Mode := 1; R := T.Get('https://musicbrainz.org/ws/2/recording/','local-test@example.invalid',nil);
    Check((R.Status=200) and (R.Body='araujo.organizadormp3/0.4 (local-test@example.invalid)'),'HTTPS pelo túnel CONNECT');
    Mode := 2; Failed := False;
    try T.Get('https://musicbrainz.org/ws/2/recording/','local-test@example.invalid',nil); except on E: Exception do Failed := True; end;
    Check(Failed,'certificado de outro hostname recusado');
    Mode := 4; Failed := False;
    try T.Get('https://musicbrainz.org/ws/2/recording/','local-test@example.invalid',nil); except on E: Exception do Failed := True; end;
    Check(Failed,'certificado de outro hostname recusado no proxy');
    Mode := 3; R := T.Get('https://musicbrainz.org/ws/2/recording/','local-test@example.invalid',nil);
    Check((R.Status=503) and (R.RetryAfter='7'),'status e Retry-After reais');
    Mode := 5; Failed := False;
    try T.Get('https://musicbrainz.org/ws/2/recording/','local-test@example.invalid',nil); except on E: Exception do Failed := True; end;
    Check(Failed,'certificado não confiável recusado');
    WriteLn(Count,' verificações HTTPS locais passaram.');
  finally T.Free; end;
end.
