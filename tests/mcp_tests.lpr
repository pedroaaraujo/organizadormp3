program mcp_tests;

{$mode objfpc}{$H+}

uses
  {$IFDEF UNIX}cthreads, cwstring,{$ENDIF}
  Classes, SysUtils, Process, Pipes, fpjson, jsonparser, FPImage, FPWritePNG,
  McpServer, CatalogClient, MusicCatalog, LibraryCore, FileSafety;

type
  TFakeTransport = class(TCatalogTransport)
  public
    function Get(const URL, Contact: string; Cancelled: TCancelCheck): TCatalogResponse; override;
  end;

var
  Root, SessionFile, CoverPath, Audio, OrigHash, ManifestPath, Err: string;
  Server: TMcpServer;
  Fake: TFakeTransport;
  RespObj, ResObj, StructObj: TJSONObject;
  Arr: TJSONArray;
  Checks: Integer;
  Proc: TProcess;

procedure Check(OK: Boolean; const Msg: string);
begin
  Inc(Checks);
  if not OK then
    raise Exception.Create('Falha MCP: ' + Msg);
end;

function ReadBytes(const Path: string): RawByteString;
var
  S: TFileStream;
begin
  Result := '';
  S := TFileStream.Create(Path, fmOpenRead or fmShareDenyWrite);
  try
    SetLength(Result, S.Size);
    if S.Size > 0 then
      S.ReadBuffer(Result[1], S.Size);
  finally
    S.Free;
  end;
end;

procedure WriteBytes(const Path: string; const Data: RawByteString);
var
  S: TFileStream;
begin
  S := TFileStream.Create(Path, fmCreate);
  try
    if Data <> '' then
      S.WriteBuffer(Data[1], Length(Data));
  finally
    S.Free;
  end;
end;

procedure CreateSamplePNG(const Path: string);
var
  Img: TFPMemoryImage;
  Writer: TFPWriterPNG;
  X, Y: Integer;
  C: TFPColor;
begin
  Img := TFPMemoryImage.Create(32, 32);
  Writer := TFPWriterPNG.Create;
  try
    C.Alpha := 65535;
    for Y := 0 to 31 do
      for X := 0 to 31 do
      begin
        C.Red := 50000;
        C.Green := X * 1500;
        C.Blue := Y * 1500;
        Img.Colors[X, Y] := C;
      end;
    Img.SaveToFile(Path, Writer);
  finally
    Writer.Free;
    Img.Free;
  end;
end;

procedure CleanDir(const Folder: string);
var
  R: TSearchRec;
  P: string;
begin
  if FindFirst(IncludeTrailingPathDelimiter(Folder) + '*', faAnyFile, R) <> 0 then
    Exit;
  try
    repeat
      if (R.Name = '.') or (R.Name = '..') then
        Continue;
      P := IncludeTrailingPathDelimiter(Folder) + R.Name;
      if (R.Attr and faDirectory) <> 0 then
      begin
        CleanDir(P);
        RemoveDir(P);
      end
      else
        DeleteFile(P);
    until FindNext(R) <> 0;
  finally
    FindClose(R);
  end;
end;

function TFakeTransport.Get(const URL, Contact: string; Cancelled: TCancelCheck): TCatalogResponse;
begin
  Result := Default(TCatalogResponse);
  Result.Status := 200;
  if Pos('/recording/', URL) > 0 then
    Result.Body := ReadBytes('tests/fixtures/catalog-search.json')
  else if Pos('release?recording=', URL) > 0 then
    Result.Body := ReadBytes('tests/fixtures/catalog-releases.json')
  else if Pos('front-500', URL) > 0 then
    Result.Body := ReadBytes(CoverPath)
  else
    Result.Body := ReadBytes('tests/fixtures/catalog-release.json');
end;

function ParseJSONObj(const S: string): TJSONObject;
var
  D: TJSONData;
begin
  D := GetJSON(S);
  if D.JSONType <> jtObject then
  begin
    D.Free;
    raise Exception.Create('Esperado objeto JSON: ' + S);
  end;
  Result := TJSONObject(D);
end;

function SendProcLine(P: TProcess; const Line: string): TJSONObject;
var
  Payload, Buf, Acc: string;
  NL: Integer;
  Ch: Char;
  Started: QWord;
begin
  Payload := Line + #10;
  P.Input.WriteBuffer(Payload[1], Length(Payload));
  Acc := '';
  Ch := #0;
  Started := GetTickCount64;
  repeat
    if P.Output.NumBytesAvailable > 0 then
    begin
      if P.Output.Read(Ch, 1) = 1 then
      begin
        if Ch = #10 then
        begin
          if Trim(Acc) <> '' then
            Break;
        end
        else if Ch <> #13 then
          Acc := Acc + Ch;
      end;
    end
    else
    begin
      if not P.Running then
        Break;
      if GetTickCount64 - Started > 10000 then
        raise Exception.Create('Timeout lendo resposta do servidor MCP.');
      Sleep(5);
    end;
  until False;
  NL := Pos(#10, Acc);
  if NL > 0 then
    Buf := Copy(Acc, 1, NL - 1)
  else
    Buf := Acc;
  Result := ParseJSONObj(Buf);
end;

begin
  Audio := ReadBytes('tests/fixtures/silence.mp3');
  Root := GetTempFileName(GetTempDir, 'mcp');
  DeleteFile(Root);
  CreateDir(Root);
  Root := IncludeTrailingPathDelimiter(Root);
  SessionFile := Root + 'mcp-session.json';
  CoverPath := Root + 'cover.png';

  try
    WriteBytes(Root + 'Cantor - 01 - Minha Musica.mp3', Audio);
    CreateSamplePNG(CoverPath);
    OrigHash := FileDigest(Root + 'Cantor - 01 - Minha Musica.mp3');

    { 1. In-memory tests with fake HTTP transport }
    Fake := TFakeTransport.Create;
    Server := TMcpServer.Create(SessionFile, Fake);
    try
      Check(Server.HandleMessage('{"jsonrpc":"2.0","method":"notifications/initialized"}') = '',
        'notificação não deve gerar resposta');

      RespObj := ParseJSONObj(Server.HandleMessage('{"jsonrpc":"2.0","id":1,"method":"initialize","params":{}}'));
      try
        ResObj := RespObj.Objects['result'];
        Check(ResObj.Objects['serverInfo'].Get('name', '') = 'organizador-mp3', 'serverInfo name');
      finally
        RespObj.Free;
      end;

      RespObj := ParseJSONObj(Server.HandleMessage('{"jsonrpc":"2.0","id":2,"method":"tools/list","params":{}}'));
      try
        Arr := RespObj.Objects['result'].Arrays['tools'];
        Check(Arr.Count = 22, '22 ferramentas MCP registradas (encontrado: ' + IntToStr(Arr.Count) + ')');
      finally
        RespObj.Free;
      end;

      RespObj := ParseJSONObj(Server.HandleMessage(
        '{"jsonrpc":"2.0","id":3,"method":"tools/call","params":{"name":"search_metadata","arguments":{"artist":"Cantor","title":"Musica","contact":"test@example.org"}}}'));
      try
        StructObj := RespObj.Objects['result'].Objects['structuredContent'];
        Check(StructObj.Get('count', 0) > 0, 'search_metadata retornou gravações simuladas');
      finally
        RespObj.Free;
      end;

      RespObj := ParseJSONObj(Server.HandleMessage(
        '{"jsonrpc":"2.0","id":4,"method":"tools/call","params":{"name":"fetch_cover","arguments":{"local_image_path":"' + CoverPath + '","attach":false}}}'));
      try
        Check(not RespObj.Objects['result'].Get('isError', True), 'fetch_cover local sem attach funciona');
        Check(RespObj.Objects['result'].Objects['structuredContent'].Get('size_bytes', 0) > 0, 'capa retornou bytes');
      finally
        RespObj.Free;
      end;
    finally
      Server.Free;
    end;

    { 2. Real stdio process tests against bin/organizador_mp3_mcp }
    if FileExists('bin/organizador_mp3_mcp') then
    begin
      Proc := TProcess.Create(nil);
      try
        Proc.Executable := ExpandFileName('bin/organizador_mp3_mcp');
        Proc.Parameters.Add('--session');
        Proc.Parameters.Add(SessionFile);
        Proc.Options := [poUsePipes];
        Proc.Execute;

        RespObj := SendProcLine(Proc, '{"jsonrpc":"2.0","id":10,"method":"initialize","params":{}}');
        try
          Check(RespObj.Objects['result'].Objects['serverInfo'].Get('name', '') = 'organizador-mp3',
            'stdio initialize');
        finally
          RespObj.Free;
        end;

        RespObj := SendProcLine(Proc,
          '{"jsonrpc":"2.0","id":11,"method":"tools/call","params":{"name":"scan_library","arguments":{"root_path":"' + Root + '"}}}');
        try
          Check(RespObj.Objects['result'].Objects['structuredContent'].Get('total_tracks', 0) = 1,
            'stdio scan_library');
        finally
          RespObj.Free;
        end;

        RespObj := SendProcLine(Proc,
          '{"jsonrpc":"2.0","id":12,"method":"tools/call","params":{"name":"update_track_proposal","arguments":{"index":0,"artist":"Artista MCP","title":"Faixa MCP","album":"Album MCP","track":"1","year":"2025"}}}');
        try
          Check(not RespObj.Objects['result'].Get('isError', True), 'stdio update_track_proposal');
        finally
          RespObj.Free;
        end;

        RespObj := SendProcLine(Proc,
          '{"jsonrpc":"2.0","id":121,"method":"tools/call","params":{"name":"bulk_update_proposals","arguments":{"updates":[{"index":0,"title":"Faixa MCP"}]}}}');
        try
          Check(RespObj.Objects['result'].Objects['structuredContent'].Get('updated_count', 0) = 1,
            'stdio bulk_update_proposals');
        finally
          RespObj.Free;
        end;

        RespObj := SendProcLine(Proc,
          '{"jsonrpc":"2.0","id":13,"method":"tools/call","params":{"name":"configure_organization","arguments":{"name_template":"{faixa:02} - {titulo}","folder_template":"{artista}/{album}","organize_folders":true}}}');
        try
          Check(RespObj.Objects['result'].Objects['structuredContent'].Get('organize_folders', False),
            'stdio configure_organization');
        finally
          RespObj.Free;
        end;

        RespObj := SendProcLine(Proc,
          '{"jsonrpc":"2.0","id":14,"method":"tools/call","params":{"name":"fetch_cover","arguments":{"index":0,"local_image_path":"' + CoverPath + '","attach":true}}}');
        try
          Check(RespObj.Objects['result'].Objects['structuredContent'].Get('attached', False),
            'stdio fetch_cover anexado');
        finally
          RespObj.Free;
        end;

        RespObj := SendProcLine(Proc,
          '{"jsonrpc":"2.0","id":15,"method":"tools/call","params":{"name":"rehearse_apply","arguments":{"rename_files":true,"organize_folders":true,"verify_id3":true}}}');
        try
          StructObj := RespObj.Objects['result'].Objects['structuredContent'];
          Check(StructObj.Get('ready_count', 0) = 1, 'stdio rehearse_apply pronto');
          Check(StructObj.Arrays['directories_to_create'].Count = 2, 'stdio rehearse_apply pastas');
          Check(FileExists(Root + 'Cantor - 01 - Minha Musica.mp3'), 'stdio ensaio não moveu arquivo');
          Check(FileDigest(Root + 'Cantor - 01 - Minha Musica.mp3') = OrigHash, 'stdio ensaio não alterou bytes');
        finally
          RespObj.Free;
        end;

        { Apply without confirm MUST be refused }
        RespObj := SendProcLine(Proc,
          '{"jsonrpc":"2.0","id":16,"method":"tools/call","params":{"name":"apply_changes","arguments":{"rename_files":true,"organize_folders":true}}}');
        try
          Check(RespObj.Objects['result'].Get('isError', False), 'stdio apply_changes recusa sem confirm');
        finally
          RespObj.Free;
        end;

        { Apply with confirm=true }
        RespObj := SendProcLine(Proc,
          '{"jsonrpc":"2.0","id":17,"method":"tools/call","params":{"name":"apply_changes","arguments":{"confirm":true,"rename_files":true,"organize_folders":true}}}');
        try
          StructObj := RespObj.Objects['result'].Objects['structuredContent'];
          Check(StructObj.Get('applied_count', 0) = 1, 'stdio apply_changes aplicou');
          ManifestPath := StructObj.Get('manifest_path', '');
          Check(FileExists(Root + 'Artista MCP' + PathDelim + 'Album MCP' + PathDelim + '01 - Faixa MCP.mp3'),
            'stdio arquivo movido para subpasta');
        finally
          RespObj.Free;
        end;

        { List histories }
        RespObj := SendProcLine(Proc,
          '{"jsonrpc":"2.0","id":18,"method":"tools/call","params":{"name":"list_histories","arguments":{}}}');
        try
          Check(RespObj.Objects['result'].Objects['structuredContent'].Get('count', 0) = 1,
            'stdio list_histories');
        finally
          RespObj.Free;
        end;

        { Rehearse undo }
        RespObj := SendProcLine(Proc,
          '{"jsonrpc":"2.0","id":19,"method":"tools/call","params":{"name":"rehearse_undo","arguments":{"manifest_path":"' + ManifestPath + '"}}}');
        try
          Check(RespObj.Objects['result'].Objects['structuredContent'].Get('restorable_count', 0) = 1,
            'stdio rehearse_undo');
        finally
          RespObj.Free;
        end;

        { Undo with confirm=true }
        RespObj := SendProcLine(Proc,
          '{"jsonrpc":"2.0","id":20,"method":"tools/call","params":{"name":"undo_operation","arguments":{"manifest_path":"' + ManifestPath + '","confirm":true}}}');
        try
          Check(RespObj.Objects['result'].Objects['structuredContent'].Get('restored_count', 0) = 1,
            'stdio undo_operation');
          Check(FileExists(Root + 'Cantor - 01 - Minha Musica.mp3'), 'stdio arquivo restaurado');
          Check(FileDigest(Root + 'Cantor - 01 - Minha Musica.mp3') = OrigHash,
            'stdio bytes originais exatos após undo');
        finally
          RespObj.Free;
        end;

        Proc.CloseInput;
        Proc.WaitOnExit;
      finally
        if Proc.Running then
        begin
          Proc.Terminate(0);
          Proc.WaitOnExit;
        end;
        Proc.Free;
      end;
    end;

    Err := '';
    if Err = '' then ;
    WriteLn(Checks, ' verificações MCP passaram.');
  finally
    CleanDir(Root);
    RemoveDir(Root);
  end;
end.
