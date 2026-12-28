# Plano de desenvolvimento

## Objetivo

Organizar bibliotecas MP3 por identificação das músicas e atualização de tags, nomes e capas. Sem correspondência externa, oferecer normalização baseada nas tags, nomes e padrões recorrentes da biblioteca.

## Decisão técnica

Lazarus, Free Pascal e LCL. Núcleo independente da interface. Processamento local; acesso à internet será necessário somente para serviços de identificação e capas. Plataformas pretendidas: Windows, Linux e macOS, com testes e empacotamento separados.

## Marco 1 — protótipo de análise (implementado)

Projeto Lazarus compilável, seleção de pasta, análise em segundo plano, leitura básica de ID3, sugestões individuais e comparação somente para leitura. Compilação Linux e testes do núcleo executados. Validação visual e testes nos demais sistemas pendentes.

## Marco 2 — revisão e padrões (em andamento)

Implementado:

- Edição de propostas de título, artista, álbum e faixa, com seleção por arquivo e em lote.
- Modelos de nome configuráveis e prévia atualizada sem descartar edições manuais.
- Extração `Artista - 03 - Título`, preservando qualificadores adicionais.
- Resumo das frequências de padrões por pasta e sugestão de artista por consenso de pelo menos três tags existentes.
- Verificação de campos ausentes, nomes reservados comuns, destinos duplicados e caminhos ocupados.
- Exportação de revisão CSV com evidências e conflitos.
- Contagem de arquivos durante a análise, avisos de enumeração e crescimento da lista em blocos.
- 54 verificações de núcleo/revisão aprovadas e compilação Linux concluída.

Pendente:

- Confirmar execução do teste gráfico e revisar disposição visual e acessibilidade.
- Persistência das escolhas de campos entre sessões (seleção na revisão final já implementada).
- Interpretadores configuráveis para separadores ambíguos, como `Faixa - Artista - Título`.
- Persistência e recuperação da sessão de revisão; atualmente o CSV é apenas exportado.
- Publicação incremental das linhas, otimização da revisão para bibliotecas grandes e testes de desempenho.
- Modelos de organização de pastas e suporte a número de disco/artista do álbum.

## Marco 3 — identificação e capas (em andamento)

Implementado:

- Pesquisa por artista/título no MusicBrainz, em segundo plano, com até 20 gravações.
- Escolha separada de edição, com até 100 resultados, observações, data, país e código de barras.
- Conferência de pertencimento da gravação à edição e tratamento de gravações repetidas sem atribuir faixa arbitrariamente.
- Seleção individual dos campos do catálogo: título, artista, álbum, faixa/disco, ano e referência de capa.
- Consulta e prévia de capa frontal no Cover Art Archive, com tratamento de ausência e validação das dimensões da miniatura.
- Cache temporário, intervalo entre consultas, cancelamento e mensagens de erro.
- Referências do catálogo e da capa no CSV; edição local de ano e disco.
- Na conclusão desta etapa, compilação Linux e 115 verificações aprovadas (61 de catálogo, usando transporte simulado). O total atual, após operações e capas, é 204.

Pendente:

- Validar consultas HTTPS reais e interação gráfica; definir contato oficial do projeto para distribuição.
- Avaliar identificação por impressão digital e suas dependências por plataforma.
- Paginar os resultados e comparar versões com duração do áudio.
- Persistir configurações e revisão, incluindo referências das capas.
- Tornar configuráveis os parâmetros das capas e permitir reutilização por álbum (importação, padronização fixa e incorporação já implementadas).
- Revisar licenças e condições de redistribuição dos dados, imagens e dependências antes de distribuir o produto.

## Marco 4 — aplicação e restauração (implementado para o subconjunto suportado)

- Revisão final com seleção de título, artista, álbum, faixa, disco, ano, capa frontal e renomeação.
- Escrita nativa em Free Pascal para ID3v2.3/v2.4 básicos; versões e estruturas avançadas são bloqueadas.
- Preservação de quadros não editados, áudio e tags finais; promoção dos dados ID3v1 ao criar ID3v2.
- Cópias integrais, preparação temporária, verificação do áudio e releitura das tags/capa antes da publicação.
- Histórico por operação, bloqueio por biblioteca, checagem de mudanças desde a análise e recusa de destinos ocupados.
- Desfazer após reiniciar, detecção de modificações posteriores e recuperação de interrupções simuladas.
- Operações em segundo plano, cancelamento entre transições e relatório por arquivo.

## Etapa adicional — padronização e incorporação de capas (implementada)

- Importação local de JPEG/PNG com prévia e descarte da proposta.
- Preparação da imagem online em memória, sem novo download durante a aplicação.
- JPEG qualidade 90, lado máximo de 600 pixels, proporção mantida, sem ampliação e transparência sobre branco.
- Substituição apenas das capas frontais, preservando contracapas e demais imagens.
- Verificação dos bytes incorporados e restauração da capa original pelo histórico.

No Linux, 204 verificações passaram nas cinco suítes. FFprobe reconheceu tags e imagens; a decodificação por FFmpeg manteve o mesmo hash do áudio. Execução gráfica e validação em outras plataformas continuam pendentes.

## Marco 5 — distribuição

Validar interface e acessibilidade, caminhos Unicode, links/junções, bibliotecas grandes e arquivos danificados. Compilar e testar em cada sistema. Preparar instaladores, versionamento e documentação.

## Critérios permanentes

Nenhuma alteração na fase de análise; aprovação sobre prévia concreta; dados inferidos identificados; arquivos não identificados continuam elegíveis para normalização; ausência de evidência não gera álbum/ano/gênero inventados; gravação futura deve preservar áudio e permitir reversão.


## Transporte HTTP nativo — implementado

- `TFPHTTPClient` com OpenSSL, validação de certificados e User-Agent `araujo.organizadormp3/0.4 (contato)`.
- Cache e intervalo de consultas preservados; limites de resposta, redirecionamentos e cancelamento cooperativo.
- 14 testes do transporte, além das 204 verificações anteriores.
- Próximas prioridades: validar HTTPS real e empacotamento por plataforma; persistir preferências e propostas; configurar proxy e novas tentativas com Retry-After; identificação por impressão digital de áudio; revisão em lote com confiança por campo; desempenho em bibliotecas grandes.
