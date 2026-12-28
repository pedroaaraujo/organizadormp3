program organizador_mp3_mcp;

{$mode objfpc}{$H+}
{$IFDEF WINDOWS}
  {$APPTYPE CONSOLE}
{$ENDIF}

uses
  {$IFDEF UNIX}cthreads, cwstring,{$ENDIF}
  Classes, SysUtils, McpServer;

var
  Server: TMcpServer;
  SessionFile: string;
  I: Integer;
begin
  SessionFile := '';
  I := 1;
  while I <= ParamCount do
  begin
    if (ParamStr(I) = '--session') and (I < ParamCount) then
    begin
      Inc(I);
      SessionFile := ParamStr(I);
    end
    else if (ParamStr(I) = '--help') or (ParamStr(I) = '-h') then
    begin
      WriteLn(StdErr, 'Uso: organizador_mp3_mcp [--session <arquivo.json>]');
      WriteLn(StdErr, 'Servidor MCP (stdio JSON-RPC 2.0) para organizar bibliotecas MP3.');
      Halt(0);
    end;
    Inc(I);
  end;

  Server := TMcpServer.Create(SessionFile);
  try
    Server.RunStdio;
  finally
    Server.Free;
  end;
end.
