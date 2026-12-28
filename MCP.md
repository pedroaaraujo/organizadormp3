# Servidor MCP — Organizador MP3 / FLAC

O `organizador_mp3_mcp` é um servidor **MCP (Model Context Protocol)** nativo em Free Pascal, 100% headless (sem dependência de LCL, GTK2 ou X11), operando sobre **stdio JSON-RPC 2.0**.

Ele compartilha o mesmo núcleo (`LibraryService.pas`) da interface gráfica, oferecendo suporte nativo a **MP3 e FLAC**, perfil **SnowSky Echo Mini**, detecção automática de capas locais, busca online de metadados/capas, **ensaios (dry-run) completos antes de aplicar** e reversão segura por histórico.

## Compilar

```sh
lazbuild organizador_mp3_mcp.lpi
# ou
make mcp
```

O executável é gerado em `bin/organizador_mp3_mcp`.

## Execução e sessão

```sh
./bin/organizador_mp3_mcp [--session /caminho/para/review.json]
```

Se `--session` não for informado, usa a variável `MP3ORG_SESSION` ou o caminho padrão de configuração do usuário. Logs informativos são enviados exclusivamente para `stderr`; `stdout` contém apenas mensagens JSON-RPC 2.0 válidas.

## Configuração em clientes MCP

Você também pode copiar o JSON pronto diretamente na aba **Servidor MCP** da janela **Preferências…** na aplicação desktop:

```json
{
  "mcpServers": {
    "organizador-mp3": {
      "command": "/home/araujo/Desenvolvimento/Source/OrganizadorMP3/bin/organizador_mp3_mcp",
      "args": [
        "--session",
        "/caminho/para/review.json"
      ]
    }
  }
}
```

## Perfil SnowSky Echo Mini

Passe `"device_profile": "snowsky_echo_mini"` em `configure_organization`, `fetch_cover`, `attach_folder_covers`, `rehearse_apply` ou `apply_changes` para ativar:

- MP3 gravado sempre em **ID3v2.3** (UTF-16LE BOM + `TYER`).
- Remoção de quadros problemáticos (`PRIV`, `GEOB`, `COMM`, `WXXX`, `WOAF`, `WOAR`, `WOAS`, `MCDI`, `UFID`).
- **Capa frontal única** em **Baseline JPEG (`SOF0`) 500 × 500 px** (não progressivo, qualidade ajustada automaticamente para ficar ≤ 280 KiB).
- FLAC com remoção de cabeçalho ID3v2 espúrio, limpeza de `COMMENT`/`DESCRIPTION` e alerta caso `max_block_size > 4096`.
- Alerta no ensaio se a biblioteca exceder 8.192 faixas.

## Fluxo recomendado (com ensaio obrigatório)

1. `scan_library` — analisa MP3 e FLAC da pasta raiz da biblioteca.
2. `list_tracks` / `get_track` — inspeciona tags atuais, sugestões, `flac_max_block_size` e conflitos.
3. `search_metadata` → `get_recording_releases` → `get_release_details` (ou `identify_by_audio`) — identifica músicas no catálogo online.
4. `attach_folder_covers` (capas locais por pasta), `fetch_cover` ou `apply_catalog_match` — padroniza e anexa capas.
5. `update_track_proposal` / `batch_update_album` / `infer_folder_artists` — ajusta propostas em sessão.
6. `configure_organization` — define `name_template`, `folder_template`, `organize_folders` e `device_profile`.
7. **`rehearse_apply`** — executa **ensaio (dry-run)** completo sem tocar no disco: valida hashes, permissões, colisões, subpastas a criar, avisos do Echo Mini e gravação ID3/FLAC em memória.
8. **`apply_changes`** com `confirm: true` — aplica com backup integral, staging atômico, verificação pós-escrita e histórico `operation.json`.
9. `list_histories` → **`rehearse_undo`** → `undo_operation` (`confirm: true`) — reverte operações com segurança.

## Lista completa de ferramentas (22)

| Ferramenta | Descrição |
|---|---|
| `scan_library` | Analisa recursivamente MP3 e FLAC e salva a sessão. |
| `list_tracks` | Lista e filtra músicas da sessão (`all`, `needs_review`, `selected`, `conflicts`, `no_cover`). |
| `get_track` | Detalhes completos, origens por campo, `flac_max_block_size` e padrões da pasta. |
| `update_track_proposal` | Edita proposta e seleção de uma faixa (somente em sessão). |
| `bulk_update_proposals` | Atualiza propostas em lote em memória com um único recálculo de plano e salvamento. |
| `batch_update_album` | Propaga artista, álbum, ano e/ou capa para o álbum ou pasta. |
| `infer_folder_artists` | Infere artista ausente por consenso (≥3 tags concordantes). |
| `configure_organization` | Configura e valida modelos de nome, pasta e `device_profile`. |
| `search_metadata` | Busca gravações no MusicBrainz. |
| `get_recording_releases` | Lista edições/álbuns de uma gravação. |
| `get_release_details` | Detalha álbum, faixa, disco e ano de uma edição. |
| `fetch_cover` | Baixa capa do Cover Art Archive ou carrega imagem local e padroniza. |
| `attach_folder_covers` | Detecta capas frontais em cada pasta (ignorando `verso`/`back`), padroniza e anexa. |
| `normalize_embedded_covers` | Normaliza capas frontais já incorporadas fora do padrão do perfil (PNG, >500 px, progressivo ou >280 KiB) com cache SHA-1. |
| `apply_catalog_match` | Aplica campos conferidos do MusicBrainz (e capa opcional) à faixa. |
| `identify_by_audio` | Gera fingerprint via `fpcalc` e consulta AcoustID. |
| `rehearse_apply` | **Ensaio (dry-run)** completo sem modificar o disco. |
| `apply_changes` | Aplica alterações com backup e histórico (`confirm: true` obrigatório). |
| `list_histories` | Lista históricos `operation.json` da biblioteca. |
| `rehearse_undo` | **Ensaio (dry-run)** de desfazer validando backups e conflitos. |
| `undo_operation` | Restaura arquivos originais (`confirm: true` obrigatório). |
| `export_review_csv` | Exporta revisão completa em CSV UTF-8. |

## Regras de segurança

- `apply_changes` e `undo_operation` **recusam executar sem `confirm: true`**.
- `rehearse_apply` e `rehearse_undo` nunca criam pastas nem alteram arquivos no disco.
- A organização em subpastas bloqueia path traversal (`..`), links simbólicos e a pasta reservada `.organizador-mp3`.
- Todos os originais são salvos em `.organizador-mp3/historico/<id>/*.original.bin` antes de qualquer gravação.
