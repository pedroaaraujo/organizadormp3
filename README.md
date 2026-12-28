# Organizador MP3

Aplicação desktop em Lazarus / Free Pascal com formulários `.lfm` (interface LCL em português) e **servidor MCP nativo headless** (`organizador_mp3_mcp`). Analisa bibliotecas MP3, sugere normalizações, localiza metadados e capas online, organiza arquivos em subpastas, oferece **ensaio (dry-run) completo antes de aplicar** e permite gravar/desfazer com cópias de segurança integrais.

## Compilar e executar

```sh
make all          # compila a GUI (bin/organizador_mp3) e o MCP (bin/organizador_mp3_mcp)
make test         # compila e executa as 9 suítes console (incluindo service_tests e mcp_tests)
make test-ui      # compila e executa o teste gráfico de todos os formulários .lfm
```

Ou diretamente via Lazarus / `lazbuild`:

```sh
lazbuild organizador_mp3.lpi       # GUI em bin/organizador_mp3
lazbuild organizador_mp3_mcp.lpi   # MCP headless em bin/organizador_mp3_mcp
```

## Recursos principais

- **Interface Lazarus com formulários `.lfm`:** `MainForm`, `CatalogForm`, `OperationForm`, `PreferencesForm`, `AlbumReviewForm`, `CoverPreviewForm`, `AudioIdentifyForm` e `HistoryForm`, com `TSplitter`, `TPageControl`, `TMainMenu`, `TActionList`, `TStatusBar`, `TProgressBar`, prévia visual de capa (atual e proposta) e grades coloridas por status.
- **Organização em subpastas e renomeação:**
  - Modelo de nome: `{artista}`, `{titulo}`, `{album}`, `{faixa}`, `{faixa:02}`.
  - Modelo de pasta: `{artista}`, `{album}`, `{ano}`, `{disco}` (ex.: `{artista}/{album}` ou `{artista}/{ano} - {album}`).
  - Criação segura de subpastas dentro da biblioteca e remoção automática de pastas vazias ao mover ou desfazer.
- **Ensaio (Dry-Run) antes de aplicar:** valida hashes SHA-1, permissões, colisões Unicode, subpastas a criar e gravação ID3/MPEG **em memória** sem modificar nenhum byte no disco.
- **Servidor MCP nativo (`organizador_mp3_mcp`):** 19 ferramentas stdio JSON-RPC 2.0 sem dependência de GTK2/X11. Consulte [MCP.md](MCP.md).
- **Histórico e restauração:** cópias integrais em `.organizador-mp3/historico/<id>/`, ensaio de desfazer (`rehearse_undo`) e navegador visual de históricos (`HistoryForm`).

## Fluxo de uso (GUI)

1. **Adicionar pasta (`Ctrl+O`):** analisa a biblioteca e subpastas em segundo plano.
2. **Revisar sugestões:** edite título, artista, álbum, faixa, disco e ano no inspetor lateral; marque/desmarque arquivos clicando na coluna **Usar**.
3. **Organização e CSV:** expanda a barra de modelos para configurar nome de arquivo e subpastas (`{artista}/{album}`), inferir artista da pasta ou exportar CSV.
4. **Buscar metadados (`Ctrl+M`) / Áudio (`Ctrl+I`):** consulte MusicBrainz, Cover Art Archive e AcoustID.
5. **Revisar álbum (`Ctrl+B`):** propague artista, álbum, ano e capa para faixas selecionadas.
6. **Ensaiar e aplicar (`Ctrl+Enter`):** abre a revisão com **Ensaio (Dry-Run)**, diffs por arquivo e pastas a criar antes de confirmar a gravação com backup.
7. **Histórico / Desfazer (`Ctrl+Z`):** lista operações da biblioteca, ensaia a restauração e restaura os originais.
8. **Config. MCP…:** exibe e copia o JSON pronto para clientes MCP com o caminho do executável e da sessão.

Guias adicionais: [MCP.md](MCP.md) · [Aplicar e desfazer](APLICAR.md) · [Capas](CAPAS.md) · [Identificação online](ONLINE.md).

## Arquitetura do código (`src/`)

- **Núcleo headless (sem LCL):**
  - `LibraryCore.pas`, `LibraryScanner.pas`, `LibraryReview.pas`, `ReviewWorkflow.pas`, `ReviewSession.pas`
  - `FileSafety.pas`, `TagWriter.pas`, `LibraryOperations.pas`
  - `CoverValidation.pas`, `CoverProcessor.pas`
  - `MusicCatalog.pas`, `CatalogClient.pas`, `AudioIdentity.pas`, `HTTPSProxy.pas`
  - `LibraryService.pas` (fachada unificada + motor de ensaio `RehearseApply` / `RehearseUndo` + `ListHistories`)
- **Servidor MCP (headless):** `McpProtocol.pas`, `McpServer.pas` + `organizador_mp3_mcp.lpr/.lpi`
- **Interface LCL com `.lfm`:**
  - `MainForm.pas/.lfm`, `CatalogForm.pas/.lfm`, `OperationForm.pas/.lfm`, `PreferencesForm.pas/.lfm`
  - `AlbumReviewForm.pas/.lfm`, `CoverPreviewForm.pas/.lfm`, `AudioIdentifyForm.pas/.lfm`, `HistoryForm.pas/.lfm`
  - `CoverPreview.pas` e `WorkflowDialogs.pas` (fachadas de compatibilidade)

## Testes

As 9 suítes console (`core_tests`, `review_tests`, `catalog_tests`, `operation_tests`, `cover_tests`, `http_transport_tests`, `workflow_tests`, `service_tests`, `mcp_tests`) são executadas com `make test`. O teste gráfico `make test-ui` valida o carregamento de todos os formulários `.lfm` e o fluxo principal da interface.
