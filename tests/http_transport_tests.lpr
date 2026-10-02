program http_transport_tests;
{$mode objfpc}{$H+}
uses {$IFDEF UNIX}cthreads,{$ENDIF} Classes, SysUtils, fphttpclient, CatalogClient;
type
  TTestHTTP = class(TFPHTTPClient)
    procedure HTTPMethod(const Method, URL: string; Stream: TStream;
      const Codes: array of Integer); override;
  end;
  TTestTransport = class(TFPHTTPCatalogTransport)
    function CreateHTTPClient: TFPHTTPClient; override;
  end;
  TCancel = class
    Value: Boolean;
    function Check: Boolean;
  end;
var Mode, Checks: Integer; Transport: TTestTransport; Cancel: TCancel;
    Response: TCatalogResponse; Failed: Boolean;
procedure AssertTrue(Value: Boolean; const Msg: string);
begin Inc(Checks); if not Value then raise Exception.Create(Msg); end;
function TCancel.Check: Boolean;
begin Result := Value; end;
function TTestTransport.CreateHTTPClient: TFPHTTPClient;
begin Result := TTestHTTP.Create(nil); end;
procedure TTestHTTP.HTTPMethod(const Method, URL: string; Stream: TStream;
  const Codes: array of Integer);
var Dest: string; Data: RawByteString; I: Integer;
begin
  if Mode=0 then begin
    AssertTrue(GetHeader(RequestHeaders,'User-Agent')=
      'araujo.organizadormp3/0.4 (test@example.org)','identificador no User-Agent');
    AssertTrue(VerifySSLCertificate,'verificação TLS ativa');
    AssertTrue((ConnectTimeout=6000) and (IOTimeout=6000),'timeouts definidos');
    AssertTrue(AllowRedirect and (MaxRedirects=5),'limite de redirecionamentos');
    AssertTrue((Method='GET') and (Length(Codes)=0),'GET e status tratados pelo catálogo');
    Dest := '/ws/2/recording/?fmt=json'; OnRedirect(Self,URL,Dest);
    AssertTrue(Pos('https://musicbrainz.org/',Dest)=1,'redirecionamento relativo');
    Dest := 'https://archive.org/image.jpg'; OnRedirect(Self,URL,Dest);
    AssertTrue(Dest='https://archive.org/image.jpg','capa em outro servidor HTTPS');
    Data := 'abc'+#0+'xyz'; Stream.WriteBuffer(Data[1],Length(Data));
  end;
  if Mode=1 then begin Dest := 'http://archive.org/x'; OnRedirect(Self,URL,Dest); end;
  if Mode=2 then OnDataReceived(Self,4194305,0);
  if Mode=3 then begin
    Data := StringOfChar('x',65536);
    for I := 1 to 65 do Stream.WriteBuffer(Data[1],Length(Data));
  end;
  if Mode=4 then begin Cancel.Value := True; OnDataReceived(Self,-1,1); end;
  if Mode=5 then begin Dest := 'https://user:pass@archive.org/x'; OnRedirect(Self,URL,Dest); end;
end;
begin
  Transport := TTestTransport.Create; Cancel := TCancel.Create;
  try
    Mode := 0;
    Response := Transport.Get('https://musicbrainz.org/ws/2/recording/', 'test@example.org',@Cancel.Check);
    AssertTrue(Response.Body='abc'+#0+'xyz','resposta binária íntegra');
    for Mode := 1 to 5 do begin
      Cancel.Value := False; Failed := False;
      try Transport.Get('https://musicbrainz.org/ws/2/recording/', 'test@example.org',@Cancel.Check);
      except on E: Exception do Failed := True; end;
      AssertTrue(Failed,'proteção do transporte '+IntToStr(Mode));
    end;
    Cancel.Value := True; Failed := False;
    try Transport.Get('https://musicbrainz.org/ws/2/recording/', 'test@example.org',@Cancel.Check);
    except on E: ECatalogCancelled do Failed := True; end;
    AssertTrue(Failed,'cancelamento antes da consulta');
    WriteLn(Checks,' verificações do transporte HTTP passaram.');
  finally Cancel.Free; Transport.Free; end;
end.
