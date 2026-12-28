# Organizador MP3 / FLAC

Aplicação desktop em Lazarus / Free Pascal com formulários `.lfm` (interface LCL em português) e **servidor MCP nativo headless** (`organizador_mp3_mcp`). Analisa bibliotecas **MP3 e FLAC**, sugere normalizações inteligentes, localiza metadados e capas online ou nas próprias pastas, oferece perfil otimizado para **SnowSky Echo Mini**, organiza arquivos em subpastas, executa **ensaio (dry-run) completo antes de aplicar** e permite gravar/desfazer com cópias de segurança integrais.

## Compilar e executar

```sh
make all          # compila a GUI (bin/organizador_mp3) e o MCP (bin/organizador_mp3_mcp)
make test         # compila e executa as 10 suítes console (incluindo service_tests, mcp_tests e flac_tests)
make test-ui      # compila e executa o teste gráfico de todos os formulários .lfm
```

Ou diretamente via Lazarus / `lazbuild`:

```sh
lazbuild organizador_mp3.lpi       # GUI em bin/organizador_mp3
lazbuild organizador_mp3_mcp.lpi   # MCP headless em bin/organizador_mp3_mcp
```

## Recursos principais

- **Suporte nativo a MP3 e FLAC (sem `metaflac` externo):**
  - MP3: leitura/escrita ID3v2.3/v2.4 (incluindo ID3v2.4 com dessincronização `$80`, flags DLI `$01`/`$03`, `TXXX` seguro, padding tolerante após `#0`, cabeçalhos ID3v2 empilhados, marcadores VBR `Info`/`Xing` órfãos e MP3 encapsulado em `RIFF`), leitura e upgrade de ID3v2.2 para ID3v2.3, tolerância a status flags benignos (`TLEN`), quadros vazios de 0 byte (`WOAF`/`WOAR`/`WOAS`) e padding nulo inicial (até 64 KiB) antes do primeiro quadro MPEG.
  - FLAC: leitura/escrita de `STREAMINFO`, `VORBIS_COMMENT` UTF-8 e `METADATA_BLOCK_PICTURE`, remoção de cabeçalho ID3v2 espúrio antes de `fLaC`, detecção de `max_block_size > 4096` (alerta para Echo Mini) e preservação byte-a-byte do áudio.
- **Perfil SnowSky Echo Mini (`snowsky_echo_mini`):**
  - Converte/grava MP3 em **ID3v2.3** (UTF-16LE + `TYER`).
  - Sanitiza quadros problemáticos (`PRIV`, `GEOB`, `COMM`, `WXXX`, `WOAF`, `WOAR`, `WOAS`, `MCDI`, `UFID`).
  - Garante **capa frontal única** em **Baseline JPEG (`SOF0`) 500 × 500 px** (não progressivo, ≤ 280 KiB, padding preto para imagens não quadradas).
  - Emite aviso se a biblioteca exceder o limite típico de 8.192 faixas ou se algum FLAC tiver `max_block_size > 4096`.
- **Interface Lazarus com formulários `.lfm`:** `MainForm`, `CatalogForm`, `OperationForm`, `PreferencesForm` (com seletor de perfil do player e aba MCP), `AlbumReviewForm`, `CoverPreviewForm`, `AudioIdentifyForm` e `HistoryForm`.
- **Detecção automática de capas locais e limpeza inteligente:**
  - Ignora contracapas (`verso`, `back`, `contra`, `inlay`, `tray`, `small`), prioriza `folder.*`, `cover.*`, `front.*`, `albumart*large*` e padroniza automaticamente conforme o perfil ativo.
  - Limpa anos sujos (`1974/15º` → `1974`), substitui placeholders (`Track 16`, `Faixa 01`) e reconhece padrões `NN. Título`, `NN-Título-Artista`, `NN Título` e `Título-Artista`.
- **Organização em subpastas e renomeação:**
  - Modelo de nome: `{artista}`, `{titulo}`, `{album}`, `{faixa}`, `{faixa:02}` (preserva `.mp3`/`.flac`).
  - Modelo de pasta: `{artista}`, `{album}`, `{ano}`, `{disco}` (ex.: `{artista}/{album}` ou `{artista}/{ano} - {album}`).
  - Criação segura de subpastas dentro da biblioteca e remoção automática de pastas vazias ao mover ou desfazer.
- **Ensaio (Dry-Run) antes de aplicar:** valida hashes SHA-1, permissões, colisões Unicode, subpastas a criar e gravação ID3/FLAC **em memória** sem modificar nenhum byte no disco.
- **Servidor MCP nativo (`organizador_mp3_mcp`):** 22 ferramentas stdio JSON-RPC 2.0 (incluindo `attach_folder_covers`, `normalize_embedded_covers` e `bulk_update_proposals`) sem dependência de GTK2/X11. Consulte [MCP.md](MCP.md).
- **Histórico e restauração:** cópias integrais em `.organizador-mp3/historico/<id>/`, ensaio de desfazer (`rehearse_undo`) e navegador visual de históricos (`HistoryForm`).

## Fluxo de uso (GUI)

1. **Adicionar pasta (`Ctrl+O`):** analisa arquivos MP3 e FLAC em segundo plano.
2. **Revisar sugestões:** edite título, artista, álbum, faixa, disco e ano no inspetor lateral; marque/desmarque arquivos clicando na coluna **Usar**.
3. **Organização e CSV:** expanda a barra para configurar nome de arquivo, subpastas, inferir artista da pasta, **Detectar capas** das pastas ou exportar CSV.
4. **Buscar metadados (`Ctrl+M`) / Áudio (`Ctrl+I`):** consulte MusicBrainz, Cover Art Archive e AcoustID.
5. **Revisar álbum (`Ctrl+B`):** propague artista, álbum, ano e capa para faixas selecionadas.
6. **Preferências (`Ctrl+,`):** escolha o perfil **SnowSky Echo Mini** se usar esse player e copie o JSON pronto na aba **Servidor MCP**.
7. **Ensaiar e aplicar (`Ctrl+Enter`):** abre a revisão com **Ensaio (Dry-Run)**, diffs por arquivo e pastas a criar antes de confirmar a gravação com backup.
8. **Histórico / Desfazer (`Ctrl+Z`):** lista operações da biblioteca, ensaia a restauração e restaura os originais.

Guias adicionais: [MCP.md](MCP.md) · [Aplicar e desfazer](APLICAR.md) · [Capas](CAPAS.md) · [Identificação online](ONLINE.md).

## Arquitetura do código (`src/`)

- **Núcleo headless (sem LCL):**
  - `LibraryCore.pas`, `FlacSupport.pas`, `LibraryScanner.pas`, `LibraryReview.pas`, `ReviewWorkflow.pas`, `ReviewSession.pas`
  - `FileSafety.pas`, `TagWriter.pas`, `LibraryOperations.pas`
  - `CoverValidation.pas`, `CoverProcessor.pas`
  - `MusicCatalog.pas`, `CatalogClient.pas`, `AudioIdentity.pas`, `HTTPSProxy.pas`
  - `LibraryService.pas` (fachada unificada + motor de ensaio `RehearseApply` / `RehearseUndo` + `AttachFolderCovers` + `ListHistories`)
- **Servidor MCP (headless):** `McpProtocol.pas`, `McpServer.pas` + `organizador_mp3_mcp.lpr/.lpi`
- **Interface LCL com `.lfm`:**
  - `MainForm.pas/.lfm`, `CatalogForm.pas/.lfm`, `OperationForm.pas/.lfm`, `PreferencesForm.pas/.lfm`
  - `AlbumReviewForm.pas/.lfm`, `CoverPreviewForm.pas/.lfm`, `AudioIdentifyForm.pas/.lfm`, `HistoryForm.pas/.lfm`
  - `CoverPreview.pas` e `WorkflowDialogs.pas` (fachadas de compatibilidade)

## Testes

As 10 suítes console (`core_tests`, `review_tests`, `catalog_tests`, `operation_tests`, `cover_tests`, `http_transport_tests`, `workflow_tests`, `service_tests`, `mcp_tests`, `flac_tests`) são executadas com `make test`. O teste gráfico `make test-ui` valida o carregamento de todos os formulários `.lfm` e o fluxo principal da interface.
