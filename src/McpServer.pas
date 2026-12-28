unit McpServer;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpjson,
  LibraryService, CatalogClient, TagWriter, ReviewWorkflow, MusicCatalog;

type
  TMcpServer = class
  private
    FService: TLibraryService;
    FOwnsService: Boolean;
    function HandleInitialize(ID: TJSONData): string;
    function HandleToolsList(ID: TJSONData): string;
    function HandleToolsCall(ID: TJSONData; Params: TJSONObject): string;

    function ResolveTrack(Args: TJSONObject): Integer;
    function ParseTagFields(Args: TJSONObject): TTagFields;
    function ParseBatchFields(Args: TJSONObject): TBatchFields;
    function ParseCatalogFields(Args: TJSONObject): TCatalogFields;
  public
    constructor Create(const SessionFile: string = ''; Transport: TCatalogTransport = nil);
    destructor Destroy; override;
    function HandleMessage(const Line: string): string;
    procedure RunStdio;
    property Service: TLibraryService read FService;
  end;

implementation

uses
  jsonparser, McpProtocol, LibraryCore, LibraryReview, LibraryOperations,
  CoverProcessor;

constructor TMcpServer.Create(const SessionFile: string = ''; Transport: TCatalogTransport = nil);
begin
  inherited Create;
  FService := TLibraryService.Create(SessionFile, Transport);
  FOwnsService := True;
  try
    FService.LoadSessionFile;
  except
    on E: Exception do
      WriteLn(StdErr, '[organizador-mp3-mcp] Aviso ao carregar sessão: ', E.Message);
  end;
end;

destructor TMcpServer.Destroy;
begin
  if FOwnsService then
    FService.Free;
  inherited Destroy;
end;

function TMcpServer.HandleInitialize(ID: TJSONData): string;
var
  Res, Caps, ToolsCap, Info: TJSONObject;
begin
  Res := TJSONObject.Create;
  Res.Add('protocolVersion', '2024-11-05');

  Caps := TJSONObject.Create;
  ToolsCap := TJSONObject.Create;
  ToolsCap.Add('listChanged', False);
  Caps.Add('tools', ToolsCap);
  Res.Add('capabilities', Caps);

  Info := TJSONObject.Create;
  Info.Add('name', 'organizador-mp3');
  Info.Add('version', '1.0.0');
  Res.Add('serverInfo', Info);

  Res.Add('instructions',
    'Servidor MCP do Organizador MP3. Analise bibliotecas com scan_library, ' +
    'localize metadados/capas, ajuste propostas e modelos (incluindo organização em pastas), ' +
    'SEMPRE execute rehearse_apply antes de apply_changes (que exige confirm: true).');

  Result := BuildResult(ID, Res);
end;

function TMcpServer.HandleToolsList(ID: TJSONData): string;
var
  Res: TJSONObject;
  Tools: TJSONArray;
  P: TJSONObject;
begin
  Tools := TJSONArray.Create;

  { 1. scan_library }
  P := TJSONObject.Create;
  P.Add('root_path', PropString('Caminho absoluto da pasta raiz da biblioteca MP3.'));
  Tools.Add(BuildToolDef('scan_library',
    'Analisa recursivamente uma pasta MP3, lê tags ID3 e capas existentes, gera sugestões iniciais e salva a sessão.',
    P, ['root_path']));

  { 2. list_tracks }
  P := TJSONObject.Create;
  P.Add('search', PropString('Texto para filtrar por caminho, artista, título ou álbum.'));
  P.Add('album', PropString('Chave exata de álbum/pasta para filtrar.'));
  P.Add('filter', PropString('Filtro: all, needs_review, selected, conflicts ou no_cover.'));
  P.Add('offset', PropInteger('Deslocamento inicial (0-based).', 0));
  P.Add('limit', PropInteger('Quantidade máxima de itens retornados (máx. 500).', 50));
  Tools.Add(BuildToolDef('list_tracks',
    'Lista e filtra as músicas da sessão atual com tags atuais, propostas, conflitos e status de capa.',
    P, []));

  { 3. get_track }
  P := TJSONObject.Create;
  P.Add('index', PropInteger('Índice 0-based da música na sessão.', -1));
  P.Add('path', PropString('Caminho completo ou relativo do arquivo MP3.'));
  Tools.Add(BuildToolDef('get_track',
    'Retorna todos os detalhes de uma música, incluindo origens por campo, evidências, MBIDs e resumo dos padrões da pasta.',
    P, []));

  { 4. update_track_proposal }
  P := TJSONObject.Create;
  P.Add('index', PropInteger('Índice 0-based da música na sessão.', -1));
  P.Add('path', PropString('Caminho completo ou relativo do arquivo MP3.'));
  P.Add('title', PropString('Novo título proposto.'));
  P.Add('artist', PropString('Novo artista proposto.'));
  P.Add('album', PropString('Novo álbum proposto.'));
  P.Add('track', PropString('Nova faixa proposta (ex.: 3 ou 3/12).'));
  P.Add('disc', PropString('Novo disco proposto (ex.: 1 ou 1/2).'));
  P.Add('year', PropString('Novo ano proposto (4 dígitos).'));
  P.Add('selected', PropBoolean('Define se o arquivo será incluído nas operações.', True));
  Tools.Add(BuildToolDef('update_track_proposal',
    'Atualiza a proposta em memória/sessão de uma faixa sem modificar o arquivo MP3 no disco.',
    P, []));

  { 5. batch_update_album }
  P := TJSONObject.Create;
  P.Add('source_index', PropInteger('Índice 0-based da faixa usada como modelo.', -1));
  P.Add('source_path', PropString('Caminho da faixa usada como modelo.'));
  P.Add('fields', PropStringArray('Campos a propagar: artist, album, year, cover.'));
  P.Add('only_empty', PropBoolean('Se true, preenche apenas campos vazios e músicas sem capa.', True));
  P.Add('whole_folder', PropBoolean('Se true, aplica a todas as faixas selecionadas da mesma pasta.', False));
  Tools.Add(BuildToolDef('batch_update_album',
    'Propaga artista, álbum, ano e/ou capa proposta da faixa modelo para as demais faixas selecionadas do álbum ou pasta.',
    P, ['fields']));

  { 6. infer_folder_artists }
  P := TJSONObject.Create;
  P.Add('folder', PropString('Caminho da pasta específica (omitir se all_folders=true).'));
  P.Add('all_folders', PropBoolean('Se true, analisa todas as pastas presentes na sessão.', False));
  Tools.Add(BuildToolDef('infer_folder_artists',
    'Infere artista ausente usando consenso de pelo menos 3 tags concordantes na mesma pasta (sem sobrescrever edições manuais).',
    P, []));

  { 7. configure_organization }
  P := TJSONObject.Create;
  P.Add('name_template', PropString('Modelo de nome de arquivo. Tokens: {artista}, {titulo}, {album}, {faixa}, {faixa:02}. Ex.: {faixa:02} - {titulo}.'));
  P.Add('folder_template', PropString('Modelo de subpasta dentro da raiz. Tokens: {artista}, {album}, {ano}, {disco}. Ex.: {artista}/{album}.'));
  P.Add('organize_folders', PropBoolean('Habilita organização em subpastas conforme folder_template.', False));
  P.Add('device_profile', PropString('Perfil do player: standard ou snowsky_echo_mini (ID3v2.3 sanitizado, capa Baseline JPEG 500x500).'));
  Tools.Add(BuildToolDef('configure_organization',
    'Configura e valida os modelos de nome, pasta e perfil de dispositivo, recalculando destinos e conflitos.',
    P, []));

  { 8. search_metadata }
  P := TJSONObject.Create;
  P.Add('artist', PropString('Artista para pesquisar no MusicBrainz.'));
  P.Add('title', PropString('Título da música para pesquisar no MusicBrainz.'));
  P.Add('contact', PropString('E-mail ou URL HTTPS de contato exigido pelo MusicBrainz (usa o da sessão se omitido).'));
  Tools.Add(BuildToolDef('search_metadata',
    'Busca gravações candidatas no catálogo MusicBrainz (até 20 resultados).',
    P, ['title']));

  { 9. get_recording_releases }
  P := TJSONObject.Create;
  P.Add('recording_id', PropString('MBID (UUID) da gravação retornada por search_metadata.'));
  P.Add('contact', PropString('Contato opcional (e-mail ou URL HTTPS).'));
  Tools.Add(BuildToolDef('get_recording_releases',
    'Lista álbuns e edições que contêm uma gravação específica do MusicBrainz.',
    P, ['recording_id']));

  { 10. get_release_details }
  P := TJSONObject.Create;
  P.Add('release_id', PropString('MBID (UUID) da edição/álbum.'));
  P.Add('recording_id', PropString('MBID (UUID) da gravação.'));
  P.Add('contact', PropString('Contato opcional (e-mail ou URL HTTPS).'));
  Tools.Add(BuildToolDef('get_release_details',
    'Obtém álbum, faixa, disco e ano exatos de uma gravação dentro de uma edição do MusicBrainz.',
    P, ['release_id', 'recording_id']));

  { 11. fetch_cover }
  P := TJSONObject.Create;
  P.Add('release_id', PropString('MBID da edição para baixar capa frontal do Cover Art Archive.'));
  P.Add('local_image_path', PropString('Alternativamente, caminho local de imagem JPEG ou PNG para padronizar.'));
  P.Add('contact', PropString('Contato opcional para consulta online.'));
  P.Add('index', PropInteger('Índice opcional da faixa para anexar a capa padronizada à proposta.', -1));
  P.Add('path', PropString('Caminho opcional da faixa para anexar a capa padronizada à proposta.'));
  P.Add('attach', PropBoolean('Se true e houver faixa indicada, anexa a capa à proposta na sessão.', True));
  P.Add('device_profile', PropString('Perfil opcional: standard ou snowsky_echo_mini (500x500 Baseline JPEG).'));
  Tools.Add(BuildToolDef('fetch_cover',
    'Localiza/baixa uma capa no Cover Art Archive ou carrega imagem local, padroniza e opcionalmente anexa à faixa.',
    P, []));

  { 12. apply_catalog_match }
  P := TJSONObject.Create;
  P.Add('index', PropInteger('Índice 0-based da faixa.', -1));
  P.Add('path', PropString('Caminho do arquivo MP3.'));
  P.Add('recording_id', PropString('MBID da gravação no MusicBrainz.'));
  P.Add('release_id', PropString('MBID da edição no MusicBrainz.'));
  P.Add('fields', PropStringArray('Campos a aplicar: title, artist, album, track, year, cover.'));
  P.Add('include_cover', PropBoolean('Se true, também baixa e padroniza a capa frontal da edição.', False));
  P.Add('contact', PropString('Contato opcional (e-mail ou URL HTTPS).'));
  Tools.Add(BuildToolDef('apply_catalog_match',
    'Aplica metadados conferidos de uma gravação/edição do MusicBrainz (e capa opcional) à proposta da faixa na sessão.',
    P, ['recording_id', 'release_id']));

  { 13. identify_by_audio }
  P := TJSONObject.Create;
  P.Add('index', PropInteger('Índice 0-based da faixa.', -1));
  P.Add('path', PropString('Caminho do arquivo MP3.'));
  P.Add('acoustid_key', PropString('Chave de aplicação AcoustID (usa a da sessão se omitida).'));
  P.Add('fpcalc_path', PropString('Caminho do executável fpcalc (usa PATH/sessão se omitido).'));
  P.Add('contact', PropString('Contato opcional (e-mail ou URL HTTPS).'));
  Tools.Add(BuildToolDef('identify_by_audio',
    'Gera impressão digital de áudio via fpcalc e consulta candidatos no AcoustID (não envia o arquivo MP3).',
    P, []));

  { 14. rehearse_apply }
  P := TJSONObject.Create;
  P.Add('fields', PropStringArray('Campos de tag a ensaiar: title, artist, album, track, disc, year, cover.'));
  P.Add('rename_files', PropBoolean('Incluir renomeação de arquivos conforme modelo.', True));
  P.Add('organize_folders', PropBoolean('Incluir movimentação para subpastas conforme folder_template.', False));
  P.Add('name_template', PropString('Sobrescreve temporariamente o modelo de nome apenas neste ensaio.'));
  P.Add('folder_template', PropString('Sobrescreve temporariamente o modelo de pasta apenas neste ensaio.'));
  P.Add('device_profile', PropString('Perfil opcional: standard ou snowsky_echo_mini.'));
  P.Add('verify_id3', PropBoolean('Valida a gravação ID3/MPEG em memória sem tocar no disco.', True));
  Tools.Add(BuildToolDef('rehearse_apply',
    'ENSAIO (DRY-RUN) completo sem modificar nenhum arquivo. Valida hashes, permissões, colisões, pastas a criar, gravação ID3 em memória e retorna diffs detalhados e rehearsal_id.',
    P, []));

  { 15. apply_changes }
  P := TJSONObject.Create;
  P.Add('confirm', PropBoolean('DEVE ser true para executar gravações reais no disco. Execute rehearse_apply antes.', False));
  P.Add('fields', PropStringArray('Campos de tag a gravar: title, artist, album, track, disc, year, cover.'));
  P.Add('rename_files', PropBoolean('Renomear arquivos conforme modelo.', True));
  P.Add('organize_folders', PropBoolean('Organizar arquivos em subpastas conforme folder_template.', False));
  P.Add('name_template', PropString('Modelo de nome opcional (usa o da sessão se omitido).'));
  P.Add('folder_template', PropString('Modelo de pasta opcional (usa o da sessão se omitido).'));
  P.Add('device_profile', PropString('Perfil opcional: standard ou snowsky_echo_mini.'));
  Tools.Add(BuildToolDef('apply_changes',
    'Aplica as alterações planejadas nos MP3 com backup integral, staging atômico, verificação pós-escrita e histórico reversível. Exige confirm=true.',
    P, ['confirm']));

  { 16. list_histories }
  P := TJSONObject.Create;
  P.Add('root_path', PropString('Pasta raiz opcional da biblioteca (usa a da sessão se omitida).'));
  Tools.Add(BuildToolDef('list_histories',
    'Lista os históricos de operações (operation.json) salvos em .organizador-mp3/historico/.',
    P, []));

  { 17. rehearse_undo }
  P := TJSONObject.Create;
  P.Add('manifest_path', PropString('Caminho completo do arquivo operation.json a inspecionar.'));
  Tools.Add(BuildToolDef('rehearse_undo',
    'ENSAIO (DRY-RUN) de desfazer: valida integridade dos backups originais, conflitos e edições posteriores sem alterar o disco.',
    P, ['manifest_path']));

  { 18. undo_operation }
  P := TJSONObject.Create;
  P.Add('manifest_path', PropString('Caminho completo do arquivo operation.json a restaurar.'));
  P.Add('confirm', PropBoolean('DEVE ser true para restaurar os arquivos originais.', False));
  Tools.Add(BuildToolDef('undo_operation',
    'Restaura os arquivos e tags originais a partir de um histórico operation.json. Exige confirm=true.',
    P, ['manifest_path', 'confirm']));

  { 19. export_review_csv }
  P := TJSONObject.Create;
  P.Add('output_path', PropString('Caminho completo do arquivo .csv a gerar.'));
  Tools.Add(BuildToolDef('export_review_csv',
    'Exporta todas as propostas, origens, conflitos e destinos em um arquivo CSV UTF-8.',
    P, ['output_path']));

  { 20. attach_folder_covers }
  P := TJSONObject.Create;
  P.Add('only_missing', PropBoolean('Se true, anexa apenas às faixas sem capa incorporada/proposta.', True));
  P.Add('device_profile', PropString('Perfil opcional: standard ou snowsky_echo_mini (500x500 Baseline JPEG).'));
  Tools.Add(BuildToolDef('attach_folder_covers',
    'Detecta automaticamente capas frontais (.jpg/.jpeg/.png) em cada pasta (ignorando verso/back), padroniza e anexa às faixas selecionadas.',
    P, []));

  { 21. normalize_embedded_covers }
  P := TJSONObject.Create;
  P.Add('only_non_compliant', PropBoolean('Se true, normaliza apenas capas incorporadas fora do padrão do perfil (ex.: PNG, >500px, progressivo ou >280 KiB).', True));
  P.Add('device_profile', PropString('Perfil opcional: standard ou snowsky_echo_mini (500x500 Baseline JPEG <= 280 KiB).'));
  Tools.Add(BuildToolDef('normalize_embedded_covers',
    'Reencoda capas frontais já incorporadas fora do padrão do perfil ativo (com cache SHA-1 por imagem) e anexa como proposta.',
    P, []));

  { 22. bulk_update_proposals }
  P := TJSONObject.Create;
  P.Add('updates', PropObjectArray('Lista de objetos com index/path e campos opcionais (title, artist, album, track, disc, year, selected).'));
  Tools.Add(BuildToolDef('bulk_update_proposals',
    'Atualiza propostas de várias faixas em lote em memória com apenas um recálculo de plano e salvamento de sessão ao final.',
    P, ['updates']));

  Res := TJSONObject.Create;
  Res.Add('tools', Tools);
  Result := BuildResult(ID, Res);
end;

function TMcpServer.ResolveTrack(Args: TJSONObject): Integer;
var
  Idx: Integer;
  Path: string;
begin
  Idx := Args.Get('index', -1);
  Path := Args.Get('path', '');
  Result := FService.FindTrackIndex(Idx, Path);
  if Result < 0 then
    raise Exception.Create('Faixa não encontrada na sessão atual. Informe um index válido ou path.');
end;

function TMcpServer.ParseTagFields(Args: TJSONObject): TTagFields;
var
  D: TJSONData;
  I: Integer;
  Name: string;
begin
  D := Args.Find('fields');
  if (D = nil) or (D.JSONType <> jtArray) then
    Exit(AllTagFields);

  Result := [];
  for I := 0 to D.Count - 1 do
  begin
    Name := LowerCase(Trim(D.Items[I].AsString));
    if Name = 'title' then Include(Result, tfTitle)
    else if Name = 'artist' then Include(Result, tfArtist)
    else if Name = 'album' then Include(Result, tfAlbum)
    else if Name = 'track' then Include(Result, tfTrack)
    else if Name = 'disc' then Include(Result, tfDisc)
    else if Name = 'year' then Include(Result, tfYear)
    else if Name = 'cover' then Include(Result, tfCover)
    else if Name = 'all' then Result := AllTagFields;
  end;
end;

function TMcpServer.ParseBatchFields(Args: TJSONObject): TBatchFields;
var
  D: TJSONData;
  I: Integer;
  Name: string;
begin
  Result := [];
  D := Args.Find('fields');
  if (D = nil) or (D.JSONType <> jtArray) then
    Exit;

  for I := 0 to D.Count - 1 do
  begin
    Name := LowerCase(Trim(D.Items[I].AsString));
    if Name = 'artist' then Include(Result, bfArtist)
    else if Name = 'album' then Include(Result, bfAlbum)
    else if Name = 'year' then Include(Result, bfYear)
    else if Name = 'cover' then Include(Result, bfCover);
  end;
end;

function TMcpServer.ParseCatalogFields(Args: TJSONObject): TCatalogFields;
var
  D: TJSONData;
  I: Integer;
  Name: string;
begin
  D := Args.Find('fields');
  if (D = nil) or (D.JSONType <> jtArray) then
    Exit([cfTitle, cfArtist, cfAlbum, cfTrack, cfYear]);

  Result := [];
  for I := 0 to D.Count - 1 do
  begin
    Name := LowerCase(Trim(D.Items[I].AsString));
    if Name = 'title' then Include(Result, cfTitle)
    else if Name = 'artist' then Include(Result, cfArtist)
    else if Name = 'album' then Include(Result, cfAlbum)
    else if Name = 'track' then Include(Result, cfTrack)
    else if Name = 'year' then Include(Result, cfYear)
    else if Name = 'cover' then Include(Result, cfCover);
  end;
end;

function TMcpServer.HandleToolsCall(ID: TJSONData; Params: TJSONObject): string;
var
  ToolName, FilterStr, SearchStr, AlbumStr, ReleaseID, RecordingID, LocalImg, Contact, Desc: string;
  Args, Payload, ItemObj: TJSONObject;
  Arr: TJSONArray;
  Warnings: TStringArray;
  I, Offset, Limit, FilterIdx, Total, Matched, Returned, Idx, Count: Integer;
  Recs: TRecordings;
  Rels: TReleases;
  Match: TReleaseMatch;
  Report: TRehearsalReport;
  UndoReport: TUndoRehearsalReport;
  Op: TLibraryOperation;
  Histories: THistoryEntries;
  RawCover: RawByteString;
  OrgFolders, RenameFiles, VerifyID3: Boolean;
  NameTpl, FolderTpl: string;
begin
  if Params = nil then
    Exit(BuildError(ID, -32602, 'Parâmetros ausentes em tools/call.'));

  ToolName := Params.Get('name', '');
  if ToolName = '' then
    Exit(BuildError(ID, -32602, 'Nome da ferramenta ausente.'));

  Args := Params.Find('arguments') as TJSONObject;
  if Args = nil then
    Args := TJSONObject.Create;
  try
    try
      Payload := TJSONObject.Create;
      try
        if ToolName = 'scan_library' then
        begin
          FService.ScanLibrary(Args.Get('root_path', ''), Warnings);
          Payload.Add('root', FService.Preferences.Root);
          Payload.Add('total_tracks', Length(FService.Tracks));
          Payload.Add('session_file', FService.SessionFile);
          Arr := TJSONArray.Create;
          for I := 0 to High(Warnings) do
            Arr.Add(Warnings[I]);
          Payload.Add('warnings', Arr);
          Count := 0;
          for I := 0 to High(FService.Tracks) do
            if FService.Tracks[I].Conflict <> '' then
              Inc(Count);
          Payload.Add('conflict_count', Count);
          Result := BuildToolSuccess(ID, Payload);
          Payload := nil;
        end
        else if ToolName = 'list_tracks' then
        begin
          SearchStr := Args.Get('search', '');
          AlbumStr := Args.Get('album', '');
          FilterStr := LowerCase(Trim(Args.Get('filter', 'all')));
          FilterIdx := 0;
          if FilterStr = 'needs_review' then FilterIdx := 1
          else if FilterStr = 'selected' then FilterIdx := 2
          else if FilterStr = 'conflicts' then FilterIdx := 3
          else if FilterStr = 'no_cover' then FilterIdx := 4;

          Offset := Args.Get('offset', 0);
          if Offset < 0 then Offset := 0;
          Limit := Args.Get('limit', 50);
          if Limit < 1 then Limit := 1;
          if Limit > 500 then Limit := 500;

          Matched := 0;
          Returned := 0;
          Arr := TJSONArray.Create;
          for I := 0 to High(FService.Tracks) do
          begin
            if not MatchesFilter(FService.Tracks[I], SearchStr, AlbumStr, FilterIdx) then
              Continue;
            if (Matched >= Offset) and (Returned < Limit) then
            begin
              Arr.Add(TrackToJSON(I, FService.Tracks[I], False));
              Inc(Returned);
            end;
            Inc(Matched);
          end;

          Payload.Add('root', FService.Preferences.Root);
          Payload.Add('name_template', FService.Preferences.NameTemplate);
          Payload.Add('folder_template', FService.Preferences.FolderTemplate);
          Payload.Add('organize_folders', FService.Preferences.OrganizeFolders);
          Payload.Add('total_library', Length(FService.Tracks));
          Payload.Add('total_matched', Matched);
          Payload.Add('offset', Offset);
          Payload.Add('returned', Returned);
          Payload.Add('tracks', Arr);
          Result := BuildToolSuccess(ID, Payload);
          Payload := nil;
        end
        else if ToolName = 'get_track' then
        begin
          Idx := ResolveTrack(Args);
          Payload := TrackToJSON(Idx, FService.Tracks[Idx], True);
          Payload.Add('folder_summary', FolderSummary(FService.Tracks, ExtractFilePath(FService.Tracks[Idx].Path)));
          Result := BuildToolSuccess(ID, Payload);
          Payload := nil;
        end
        else if ToolName = 'update_track_proposal' then
        begin
          Idx := ResolveTrack(Args);
          FService.UpdateTrackProposal(
            Idx,
            Args.Find('title') <> nil, Args.Get('title', ''),
            Args.Find('artist') <> nil, Args.Get('artist', ''),
            Args.Find('album') <> nil, Args.Get('album', ''),
            Args.Find('track') <> nil, Args.Get('track', ''),
            Args.Find('disc') <> nil, Args.Get('disc', ''),
            Args.Find('year') <> nil, Args.Get('year', ''),
            Args.Find('selected') <> nil, Args.Get('selected', True)
          );
          Payload := TrackToJSON(Idx, FService.Tracks[Idx], True);
          Result := BuildToolSuccess(ID, Payload);
          Payload := nil;
        end
        else if ToolName = 'batch_update_album' then
        begin
          Idx := FService.FindTrackIndex(Args.Get('source_index', -1), Args.Get('source_path', ''));
          if Idx < 0 then
            raise Exception.Create('Informe source_index ou source_path válido.');
          Count := FService.BatchUpdateAlbum(
            Idx,
            ParseBatchFields(Args),
            Args.Get('only_empty', True),
            Args.Get('whole_folder', False)
          );
          Payload.Add('updated_count', Count);
          Result := BuildToolSuccess(ID, Payload);
          Payload := nil;
        end
        else if ToolName = 'infer_folder_artists' then
        begin
          Count := FService.InferFolderArtists(Args.Get('folder', ''), Args.Get('all_folders', False));
          Payload.Add('inferred_count', Count);
          Result := BuildToolSuccess(ID, Payload);
          Payload := nil;
        end
        else if ToolName = 'configure_organization' then
        begin
          if Args.Find('organize_folders') <> nil then
            OrgFolders := Args.Get('organize_folders', False)
          else
            OrgFolders := FService.Preferences.OrganizeFolders;

          NameTpl := Args.Get('name_template', FService.Preferences.NameTemplate);
          FolderTpl := Args.Get('folder_template', FService.Preferences.FolderTemplate);
          if Args.Find('device_profile') <> nil then
            FService.Preferences.DeviceProfile := StrToDeviceProfile(Args.Get('device_profile', 'standard'));
          FService.ConfigureOrganization(NameTpl, FolderTpl, OrgFolders);

          Count := 0;
          for I := 0 to High(FService.Tracks) do
            if FService.Tracks[I].Selected and (FService.Tracks[I].Conflict <> '') then
              Inc(Count);

          Payload.Add('name_template', FService.Preferences.NameTemplate);
          Payload.Add('folder_template', FService.Preferences.FolderTemplate);
          Payload.Add('organize_folders', FService.Preferences.OrganizeFolders);
          Payload.Add('device_profile', DeviceProfileToStr(FService.Preferences.DeviceProfile));
          Payload.Add('conflict_count', Count);
          Result := BuildToolSuccess(ID, Payload);
          Payload := nil;
        end
        else if ToolName = 'search_metadata' then
        begin
          Recs := FService.SearchCatalog(
            Args.Get('artist', ''),
            Args.Get('title', ''),
            Args.Get('contact', '')
          );
          Payload.Add('count', Length(Recs));
          Payload.Add('recordings', RecordingsToJSON(Recs));
          Result := BuildToolSuccess(ID, Payload);
          Payload := nil;
        end
        else if ToolName = 'get_recording_releases' then
        begin
          Rels := FService.GetRecordingReleases(
            Args.Get('recording_id', ''),
            Args.Get('contact', ''),
            Total
          );
          Payload.Add('total', Total);
          Payload.Add('count', Length(Rels));
          Payload.Add('releases', ReleasesToJSON(Rels));
          Result := BuildToolSuccess(ID, Payload);
          Payload := nil;
        end
        else if ToolName = 'get_release_details' then
        begin
          Match := FService.GetReleaseDetails(
            Args.Get('release_id', ''),
            Args.Get('recording_id', ''),
            Args.Get('contact', '')
          );
          Payload := ReleaseMatchToJSON(Match);
          Result := BuildToolSuccess(ID, Payload);
          Payload := nil;
        end
        else if ToolName = 'fetch_cover' then
        begin
          ReleaseID := Args.Get('release_id', '');
          LocalImg := Args.Get('local_image_path', '');
          Contact := Args.Get('contact', '');
          if (ReleaseID = '') and (LocalImg = '') then
            raise Exception.Create('Informe release_id ou local_image_path.');

          if Args.Find('device_profile') <> nil then
            FService.Preferences.DeviceProfile := StrToDeviceProfile(Args.Get('device_profile', 'standard'));
          if Args.Get('attach', True) and ((Args.Get('index', -1) >= 0) or (Args.Get('path', '') <> '')) then
          begin
            Idx := ResolveTrack(Args);
            if LocalImg <> '' then
              FService.AttachLocalCover(Idx, LocalImg, Desc)
            else
              FService.AttachOnlineCover(Idx, ReleaseID, Contact, Desc);
            Payload.Add('attached', True);
            Payload.Add('track_index', Idx);
            Payload.Add('description', Desc);
            Payload.Add('size_bytes', Length(FService.Tracks[Idx].ProposedCoverData));
            Payload.Add('source', FService.Tracks[Idx].CoverSource);
          end
          else
          begin
            if LocalImg <> '' then
            begin
              if not FileExists(LocalImg) then
                raise Exception.Create('Arquivo de imagem não encontrado: ' + LocalImg);
              RawCover := LoadCoverFile(LocalImg, Desc, FService.Preferences.DeviceProfile);
            end
            else
              FService.FetchOnlineCover(ReleaseID, Contact, RawCover, Desc);
            Payload.Add('attached', False);
            Payload.Add('description', Desc);
            Payload.Add('size_bytes', Length(RawCover));
            if ReleaseID <> '' then
              Payload.Add('source', CoverURL(ReleaseID))
            else
              Payload.Add('source', ExpandFileName(LocalImg));
          end;
          Result := BuildToolSuccess(ID, Payload);
          Payload := nil;
        end
        else if ToolName = 'apply_catalog_match' then
        begin
          Idx := ResolveTrack(Args);
          RecordingID := Args.Get('recording_id', '');
          ReleaseID := Args.Get('release_id', '');
          Contact := Args.Get('contact', '');
          FService.ApplyCatalogToTrack(
            Idx, RecordingID, ReleaseID,
            ParseCatalogFields(Args),
            Args.Get('include_cover', False),
            Contact
          );
          Payload := TrackToJSON(Idx, FService.Tracks[Idx], True);
          Result := BuildToolSuccess(ID, Payload);
          Payload := nil;
        end
        else if ToolName = 'identify_by_audio' then
        begin
          Idx := ResolveTrack(Args);
          Recs := FService.IdentifyTrackAudio(
            Idx,
            Args.Get('acoustid_key', ''),
            Args.Get('fpcalc_path', ''),
            Args.Get('contact', '')
          );
          Payload.Add('count', Length(Recs));
          Payload.Add('recordings', RecordingsToJSON(Recs));
          Result := BuildToolSuccess(ID, Payload);
          Payload := nil;
        end
        else if ToolName = 'rehearse_apply' then
        begin
          RenameFiles := Args.Get('rename_files', True);
          if Args.Find('organize_folders') <> nil then
            OrgFolders := Args.Get('organize_folders', False)
          else
            OrgFolders := FService.Preferences.OrganizeFolders;
          VerifyID3 := Args.Get('verify_id3', True);
          NameTpl := Args.Get('name_template', '');
          FolderTpl := Args.Get('folder_template', '');

          Report := FService.RehearseApply(
            ParseTagFields(Args), RenameFiles, OrgFolders, VerifyID3,
            NameTpl, FolderTpl, Args.Get('device_profile', '')
          );
          Payload := RehearsalReportToJSON(Report);
          Result := BuildToolSuccess(ID, Payload);
          Payload := nil;
        end
        else if ToolName = 'apply_changes' then
        begin
          if not Args.Get('confirm', False) then
            raise Exception.Create(
              'Confirmação necessária: execute rehearse_apply para revisar o plano e chame apply_changes com confirm: true.'
            );
          RenameFiles := Args.Get('rename_files', True);
          if Args.Find('organize_folders') <> nil then
            OrgFolders := Args.Get('organize_folders', False)
          else
            OrgFolders := FService.Preferences.OrganizeFolders;
          NameTpl := Args.Get('name_template', '');
          FolderTpl := Args.Get('folder_template', '');

          Op := FService.ApplyChanges(
            ParseTagFields(Args), RenameFiles, OrgFolders,
            NameTpl, FolderTpl, Args.Get('device_profile', '')
          );
          try
            Payload := OperationToJSON(Op);
          finally
            Op.Free;
          end;
          Result := BuildToolSuccess(ID, Payload);
          Payload := nil;
        end
        else if ToolName = 'list_histories' then
        begin
          Histories := FService.ListHistories(Args.Get('root_path', ''));
          Payload.Add('count', Length(Histories));
          Payload.Add('histories', HistoriesToJSON(Histories));
          Result := BuildToolSuccess(ID, Payload);
          Payload := nil;
        end
        else if ToolName = 'rehearse_undo' then
        begin
          UndoReport := FService.RehearseUndo(Args.Get('manifest_path', ''));
          Payload := UndoRehearsalToJSON(UndoReport);
          Result := BuildToolSuccess(ID, Payload);
          Payload := nil;
        end
        else if ToolName = 'undo_operation' then
        begin
          if not Args.Get('confirm', False) then
            raise Exception.Create(
              'Confirmação necessária: execute rehearse_undo para validar os backups e chame undo_operation com confirm: true.'
            );
          Op := FService.UndoChanges(Args.Get('manifest_path', ''));
          try
            Payload := OperationToJSON(Op);
          finally
            Op.Free;
          end;
          Result := BuildToolSuccess(ID, Payload);
          Payload := nil;
        end
        else if ToolName = 'export_review_csv' then
        begin
          FService.ExportCSV(Args.Get('output_path', ''));
          Payload.Add('output_path', ExpandFileName(Args.Get('output_path', '')));
          Payload.Add('exported_tracks', Length(FService.Tracks));
          Result := BuildToolSuccess(ID, Payload);
          Payload := nil;
        end
        else if ToolName = 'attach_folder_covers' then
        begin
          if Args.Find('device_profile') <> nil then
            FService.Preferences.DeviceProfile := StrToDeviceProfile(Args.Get('device_profile', 'standard'));
          Count := FService.AttachFolderCovers(Args.Get('only_missing', True));
          Payload.Add('attached_count', Count);
          Payload.Add('device_profile', DeviceProfileToStr(FService.Preferences.DeviceProfile));
          Result := BuildToolSuccess(ID, Payload);
          Payload := nil;
        end
        else if ToolName = 'normalize_embedded_covers' then
        begin
          if Args.Find('device_profile') <> nil then
            FService.Preferences.DeviceProfile := StrToDeviceProfile(Args.Get('device_profile', 'standard'));
          Count := FService.NormalizeEmbeddedCovers(Args.Get('only_non_compliant', True));
          Payload.Add('normalized_count', Count);
          Payload.Add('device_profile', DeviceProfileToStr(FService.Preferences.DeviceProfile));
          Result := BuildToolSuccess(ID, Payload);
          Payload := nil;
        end
        else if ToolName = 'bulk_update_proposals' then
        begin
          if (Args.Find('updates') = nil) or (Args.Find('updates').JSONType <> jtArray) then
            raise Exception.Create('Informe um array "updates".');
          Arr := Args.Arrays['updates'];
          Count := 0;
          for I := 0 to Arr.Count - 1 do
          begin
            if Arr.Items[I].JSONType <> jtObject then
              Continue;
            ItemObj := Arr.Objects[I];
            Idx := ResolveTrack(ItemObj);
            FService.UpdateTrackProposal(
              Idx,
              ItemObj.Find('title') <> nil, ItemObj.Get('title', ''),
              ItemObj.Find('artist') <> nil, ItemObj.Get('artist', ''),
              ItemObj.Find('album') <> nil, ItemObj.Get('album', ''),
              ItemObj.Find('track') <> nil, ItemObj.Get('track', ''),
              ItemObj.Find('disc') <> nil, ItemObj.Get('disc', ''),
              ItemObj.Find('year') <> nil, ItemObj.Get('year', ''),
              ItemObj.Find('selected') <> nil, ItemObj.Get('selected', True),
              True
            );
            Inc(Count);
          end;
          FService.FinishBulkUpdate;
          Payload.Add('updated_count', Count);
          Result := BuildToolSuccess(ID, Payload);
          Payload := nil;
        end
        else
          Result := BuildError(ID, -32602, 'Ferramenta desconhecida: ' + ToolName);
      finally
        Payload.Free;
      end;
    except
      on E: Exception do
        Result := BuildToolError(ID, E.Message);
    end;
  finally
    if Params.Find('arguments') = nil then
      Args.Free;
  end;
end;

function TMcpServer.HandleMessage(const Line: string): string;
var
  Data: TJSONData;
  Obj, Params: TJSONObject;
  ID: TJSONData;
  Method: string;
begin
  Result := '';
  if Trim(Line) = '' then
    Exit;

  try
    Data := GetJSON(Line);
  except
    on E: Exception do
      Exit(BuildError(nil, -32700, 'JSON inválido: ' + E.Message));
  end;

  try
    if Data.JSONType <> jtObject then
      Exit(BuildError(nil, -32600, 'Requisição JSON-RPC deve ser um objeto.'));

    Obj := TJSONObject(Data);
    Method := Obj.Get('method', '');
    ID := Obj.Find('id');
    Params := Obj.Find('params') as TJSONObject;

    if Method = '' then
      Exit(BuildError(ID, -32600, 'Campo method ausente.'));

    { Notifications have no id and expect no response }
    if (ID = nil) or (Copy(Method, 1, 14) = 'notifications/') then
      Exit('');

    if Method = 'initialize' then
      Result := HandleInitialize(ID)
    else if Method = 'ping' then
      Result := BuildResult(ID, TJSONObject.Create)
    else if Method = 'tools/list' then
      Result := HandleToolsList(ID)
    else if Method = 'tools/call' then
      Result := HandleToolsCall(ID, Params)
    else
      Result := BuildError(ID, -32601, 'Método não suportado: ' + Method);
  finally
    Data.Free;
  end;
end;

procedure TMcpServer.RunStdio;
var
  Line, Resp: string;
begin
  while not EOF(Input) do
  begin
    ReadLn(Input, Line);
    if Trim(Line) = '' then
      Continue;
    Resp := HandleMessage(Line);
    if Resp <> '' then
    begin
      WriteLn(Output, Resp);
      Flush(Output);
    end;
  end;
end;

end.
