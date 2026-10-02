# Organizador MP3

Aplicação desktop em Lazarus / Free Pascal com interface LCL em português. Analisa bibliotecas MP3, sugere normalizações, consulta metadados online e permite gravar tags, capas e nomes mediante revisão, com cópias de segurança e desfazer.

## Abrir e executar

Abra `organizador_mp3.lpi` no Lazarus e execute com F9. Pelo terminal:

```sh
lazbuild organizador_mp3.lpi
```

O executável é criado em `bin/`. A compilação foi validada no Linux x86_64 com Free Pascal 3.2.3 e LCL GTK2. Windows e macOS precisam de compilação, testes e empacotamento próprios.

As funções locais usam Free Pascal/LCL. Consultas online usam `fphttpclient` e exigem OpenSSL e certificados confiáveis; consulte [configuração HTTPS](ONLINE.md). FFmpeg não é necessário para executar o aplicativo; foi usado apenas na validação independente dos testes.

## Fluxo de uso

1. **Selecionar pasta:** analise a biblioteca e subpastas. A contagem de MP3 acompanha a varredura em segundo plano.
2. **Revisar sugestões:** selecione uma linha, edite artista, título, álbum, faixa, ano e disco e marque os arquivos desejados.
3. **Atualizar modelo:** escolha ou digite o modelo de nome e confira os conflitos.
4. **Identificar online:** opcionalmente compare gravações e edições e escolha os campos a copiar para a proposta.
5. **Importar capa:** opcionalmente prepare uma imagem local ou consulte a capa da edição online.
6. **Exportar revisão CSV:** guarde uma lista das propostas, valores originais, fontes e conflitos.
7. **Aplicar mudanças:** escolha os campos e a renomeação, confira a revisão final e aplique com backup.
8. **Desfazer…:** abra o histórico de uma operação para restaurar os originais, desde que os caminhos e arquivos não tenham mudanças conflitantes.

Analisar, consultar e editar propostas não modifica os MP3. A escrita só acontece na etapa de aplicação. As propostas não aplicadas ficam em memória: nova análise ou encerramento as descarta. O CSV não é importável nesta versão.

Guias: [Aplicar e desfazer](APLICAR.md) · [Capas](CAPAS.md) · [Identificação online](ONLINE.md).

## Modelos de nomes

Campos disponíveis: `{artista}`, `{titulo}`, `{album}`, `{faixa}` e `{faixa:02}`. Não inclua extensão nem pastas. `{titulo}` é obrigatório.

Exemplos:

- `{artista} - {titulo}`
- `{faixa:02} - {titulo}`
- `{artista} - {faixa:02} - {titulo}`
- `{album} - {titulo}`

O modelo padrão usa apenas título quando falta artista. Os demais sinalizam campos ausentes. Uma faixa `3/12` gera `3` com `{faixa}` e `03` com `{faixa:02}`.

Caracteres incompatíveis são substituídos, espaços/pontos finais removidos e nomes reservados comuns do Windows recebem um prefixo. Nomes acima de 240 bytes ficam sinalizados. A revisão verifica colisões sem diferenciar maiúsculas/minúsculas, incluindo acentos. Um arquivo desmarcado deixa de gerar destino, mas continua ocupando seu caminho atual.

## Normalização sem correspondência online

O programa reconhece nomes simples, `Artista - Título`, `03 - Título` e `Artista - 03 - Título`. Mantém qualificadores como `Live` e `Remix`, prioriza tags existentes e normaliza espaços e sublinhados.

O painel mostra a frequência dos padrões da mesma pasta. **Sugerir artista da pasta** exige ao menos três tags de artista concordantes, sem artista divergente. Preenche somente propostas selecionadas com artista ausente e não editadas manualmente. A origem é marcada como inferida.

## Limitações atuais

- Identificação por impressão digital, persistência da revisão e organização em novas pastas ainda não foram implementadas.
- A leitura cobre ID3v1 e ID3v2.3/v2.4 básicos. Tags não lidas podem aparecer vazias, sem comprovar ausência. A escrita é mais restritiva e bloqueia estruturas especiais; consulte o guia de aplicação.
- A detecção de padrões é heurística, sem interpretação configurável de todos os separadores ambíguos.
- A análise verifica arquivos com extensão MP3, mas somente a etapa de escrita de tags faz a verificação básica de quadros de áudio.
- Os resultados são publicados ao terminar ou cancelar a varredura. A revisão de bibliotecas grandes ainda precisa de otimização e testes de desempenho.
- Pastas não enumeradas geram avisos; conforme o sistema, uma pasta vazia também pode gerar aviso.
- A execução gráfica, consultas reais aos serviços e testes em Windows/macOS permanecem pendentes. O catálogo foi testado com transporte simulado.

## Organização do código

- `MainForm.pas`: revisão da biblioteca e acesso às operações.
- `LibraryCore.pas` / `LibraryScanner.pas`: leitura, sugestões e varredura cancelável.
- `LibraryReview.pas`: modelos, conflitos, consenso por pasta e CSV.
- `MusicCatalog.pas` / `CatalogClient.pas` / `CatalogForm.pas`: catálogo e consulta HTTPS.
- `CoverValidation.pas` / `CoverProcessor.pas` / `CoverPreview.pas`: validação, padronização e prévia de capas.
- `TagWriter.pas` / `FileSafety.pas` / `LibraryOperations.pas` / `OperationForm.pas`: escrita, cópias, histórico, restauração e revisão final.

Essas unidades ficam em `src/`. As interfaces são construídas em código, sem arquivos LFM. O [plano de desenvolvimento](PLANO.md) registra as etapas restantes.

## Testes

Crie as pastas `lib/tests` e `bin` dentro do projeto. Para cada nome abaixo, compile e execute a suíte correspondente:

```sh
fpc -B -Cr -Co -Ci -gl -Fusrc -FUlib/tests -FEbin tests/core_tests.lpr
./bin/core_tests
```

Substitua `core_tests` por `review_tests`, `catalog_tests`, `operation_tests` , `cover_tests` e `http_transport_tests` para executar as demais suítes, mantendo a pasta do projeto como diretório atual.

As cinco suítes anteriores somam 204 verificações aprovadas no Linux: 14 do núcleo, 40 de revisão, 61 de catálogo, 67 de operações e 22 de capas. A troca do transporte acrescentou 14 verificações HTTP e repetiu as 61 de catálogo com sucesso (218 verificações no conjunto). A contagem da suíte de operações é menor em sistemas não Unix, porque os testes de links são condicionais. Os testes usam pastas temporárias próprias e os arquivos em `tests/fixtures`; não acessam a biblioteca do usuário.

O MP3 de teste é silêncio gerado para o projeto. Os testes de capa geram suas próprias imagens em memória. FFprobe confirmou tags e imagens incorporadas; FFmpeg confirmou áudio decodificado idêntico antes e depois.

`tests/ui_tests.lpi` compila um teste de integração da interface para execução em sessão gráfica. Sua execução bem-sucedida ainda não está confirmada; o ambiente não permitiu iniciar um servidor gráfico isolado.
