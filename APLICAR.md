# Aplicar alterações e desfazer

O programa agora grava as propostas aprovadas nos MP3 e permite renomeá-los. A análise, a edição das sugestões e a consulta online continuam sem modificar os arquivos; a escrita começa somente em **Aplicar mudanças → Aplicar com cópias de segurança**.

## Aplicação

1. Analise a pasta e revise as sugestões.
2. Marque os arquivos que deseja processar.
3. Clique em **Aplicar mudanças**.
4. Na revisão final, escolha quais campos gravar: título, artista, álbum, faixa, disco, ano e capa frontal. Escolha também se deseja renomear os arquivos.
5. Confira os valores anteriores/propostos e os caminhos de destino. Campos vazios são preservados, não apagados. Uma capa só é escrita quando existe uma proposta de imagem e **Capa frontal** está marcada.
6. Clique em **Aplicar com cópias de segurança** e acompanhe o resultado de cada arquivo.

Apenas os itens selecionados entram na operação. Uma falha em um arquivo não desfaz automaticamente os anteriores: o resultado mostra quais foram aplicados, bloqueados ou ficaram pendentes. Cancelar interrompe o lote depois de concluir a transição de arquivo em andamento; os itens já aplicados permanecem registrados.

## Como os arquivos são protegidos

A análise registra uma assinatura do conteúdo de cada arquivo. Antes de aplicar, o programa confirma que o arquivo ainda corresponde à análise e que o destino está livre.

Para cada item, cria uma cópia integral do original e prepara uma versão temporária. Na escrita de tags, verifica se todos os bytes após o cabeçalho ID3 permaneceram idênticos e relê os campos e a capa que serão gravados. Só então substitui o arquivo, usando movimentos que recusam destinos ocupados.

Um bloqueio por biblioteca impede duas operações deste aplicativo de serem executadas simultaneamente. Arquivos com links simbólicos, múltiplos links ou pastas redirecionadas são recusados nessa etapa.

O histórico fica em:

```text
PASTA_DA_BIBLIOTECA/.organizador-mp3/historico/ID_DA_OPERACAO/
  operation.json
  events.jsonl
  0.original.bin
  1.original.bin
  ...
```

As cópias `.original.bin` contêm os arquivos anteriores completos. O programa não as apaga após aplicar ou desfazer. A pasta do histórico é ignorada pela varredura da biblioteca.

É necessário espaço para os backups acumulados e para a cópia temporária do arquivo em processamento. Se a preparação falhar, o original não é substituído.

## Desfazer e recuperar

Clique em **Desfazer…**, abra o `operation.json` indicado no resultado, revise a operação e clique em **Restaurar originais**. É possível fazer isso após reiniciar o aplicativo.

Antes de restaurar, o programa verifica o backup e o arquivo atual. Se o arquivo foi editado depois da operação ou o caminho original foi ocupado, a restauração desse item é bloqueada para evitar sobrescrita. O resultado identifica o motivo.

O mesmo comando pode recuperar operações interrompidas entre a remoção do caminho original e a publicação da nova versão. Arquivos temporários reconhecidos pelo histórico são removidos após uma restauração bem-sucedida. Cópias de segurança continuam disponíveis.

Mantenha o histórico em sua pasta original e não edite seus arquivos. Nesta versão, não há ferramenta para transferir históricos para outro caminho. O mecanismo foi testado com interrupções simuladas do processo; não há garantia de durabilidade contra falhas do dispositivo ou perda de energia em qualquer sistema de arquivos.

## Compatibilidade da gravação

- Escrita de ID3v2.3 e ID3v2.4 básicos; a versão existente é mantida. Arquivos sem ID3v2 recebem v2.4 quando necessário.
- Texto Unicode e campos de faixa/disco no formato positivo `número` ou `número/total`. Novos anos devem ter quatro dígitos.
- Campos não marcados, quadros não editados, contracapas e outras imagens são preservados.
- Tags ID3v1 finais e outros dados após o início do áudio são preservados byte a byte. Ao criar ID3v2 em um arquivo com apenas ID3v1, os campos legados, comentário e gênero também são promovidos para a nova tag. O bloco ID3v1 não é sincronizado; leitores antigos que usam apenas esse bloco podem exibir os valores anteriores.
- Tags com extensão, rodapé, dessincronização, flags especiais ou certos quadros dependentes de posição/estrutura são bloqueadas. Arquivos truncados e áudio não reconhecido também são bloqueados para escrita de tags. Renomeação isolada não reinterpreta o áudio.
- O teste do áudio reconhece dois quadros MPEG Layer III consecutivos no início esperado. Não substitui uma análise completa de integridade do MP3.
- Permissões básicas no Unix e data de modificação são preservadas. ACLs, atributos estendidos e todos os metadados específicos de cada sistema de arquivos ainda não são preservados.
- Renomeações que diferem apenas por maiúsculas/minúsculas podem ser bloqueadas em sistemas que tratam esses caminhos como equivalentes.

## Validação

No Linux passaram 204 verificações nas cinco suítes do projeto, incluindo 67 de operações e 22 de capas. Foram testados restauração byte a byte, conflitos tardios, arquivos alterados externamente, backups corrompidos, cancelamento, lotes parcialmente aplicados, links e recuperação de interrupções simuladas.

FFprobe reconheceu as tags e as imagens incorporadas, e FFmpeg produziu o mesmo SHA-256 do áudio decodificado antes e depois. Os testes usam arquivos temporários e um MP3 de silêncio gerado para essa finalidade, sem acessar uma biblioteca real do usuário.

A compilação Linux está validada. A interação gráfica e a execução em Windows/macOS continuam pendentes.

## Referências técnicas

- [Estrutura ID3v2.3](https://id3.org/id3v2.3.0)
- [Estrutura ID3v2.4](https://id3.org/id3v2.4.0-structure)
