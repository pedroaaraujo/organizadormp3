# Identificação online e consulta de capas

## O que foi implementado

A revisão agora tem o botão **Identificar online**, que abre uma consulta ao MusicBrainz por artista e título. A escolha da gravação é separada da escolha da edição do álbum. As mudanças voltam para a proposta local; a janela de consulta não escreve nem renomeia MP3. A gravação ocorre na etapa separada **Aplicar mudanças**.

É possível consultar a capa frontal de uma edição no Cover Art Archive. A imagem aparece como prévia e, se selecionada, é padronizada e guardada em memória junto da proposta. A referência HTTPS é exportada no CSV. Para incorporá-la ao MP3, use a etapa separada **Aplicar mudanças**. Consulte [Capas](CAPAS.md).

## Preparação

As consultas usam **TFPHTTPClient**, da unidade `fphttpclient`, com `opensslsockets` para HTTPS. Não dependem de curl. A execução exige bibliotecas OpenSSL compatíveis com o Free Pascal e uma coleção de certificados de autoridades confiáveis.

O cliente procura os certificados em `SSL_CERT_FILE`, depois em `cacert.pem` junto ao executável e, por fim, nos caminhos usuais do Linux/macOS. Se `SSL_CERT_FILE` estiver definido, esse arquivo precisa existir. No Windows, distribua uma coleção de certificados atualizada e as bibliotecas OpenSSL compatíveis. O pacote para cada sistema ainda precisa ser validado.

A tela pede um **e-mail ou URL HTTPS de contato da aplicação** para compor o User-Agent exigido pelo MusicBrainz: `araujo.organizadormp3/0.4 (contato)`. O identificador também acompanha os redirecionamentos de capas. Durante o desenvolvimento pessoal, informe um contato pelo qual o responsável pelo aplicativo possa ser alcançado; antes da distribuição, defina o contato oficial do projeto. Não há endereço fictício embutido na aplicação. O valor fica apenas em memória durante a sessão.

## Usar

1. Analise uma pasta e selecione a música.
2. Clique em **Identificar online**.
3. Confira artista e título da pesquisa, informe o contato e clique em **Pesquisar**.
4. Escolha uma gravação. São mostrados até 20 resultados, com artista, título, observações de versão e pontuação de relevância da busca. A pontuação não é probabilidade de identificação do áudio.
5. Para obter álbum, faixa, disco, ano e capa, clique em **Buscar edições desta gravação**. Escolha uma edição e clique em **Detalhar edição escolhida**. São exibidas até 100 edições e o total informado pelo catálogo.
6. Confira data, país, observações e código de barras. O programa verifica se a gravação está nas faixas da edição escolhida. Se aparecer mais de uma vez, não escolhe faixa/disco automaticamente.
7. Se desejar, clique em **Consultar capa desta edição**. Uma resposta sem imagem é tratada como capa indisponível.
8. Marque apenas os campos que deseja copiar e clique em **Copiar campos marcados para a proposta**. Campos desmarcados e valores não fornecidos pelo catálogo são preservados.
9. Revise os nomes propostos. Você pode exportar o CSV ou abrir **Aplicar mudanças** para revisar e gravar as alterações. Ano, disco, IDs do catálogo e referência de capa também são exportados no CSV.

Título e artista vêm da gravação selecionada. Álbum, faixa, disco e ano dependem de uma edição conferida. O ano é o da edição escolhida, não necessariamente o ano original da gravação.

Sem correspondência, é possível ajustar a pesquisa ou fechar a janela e continuar com a normalização local. Cancelar ou fechar a consulta não aplica propostas.

## Funcionamento

- Consultas em segundo plano, sem envio do áudio ou dos caminhos locais.
- Artista, título e contato da aplicação são enviados ao MusicBrainz; a consulta da capa envia o ID da edição ao Cover Art Archive e segue redirecionamentos HTTPS para a imagem.
- Intervalo mínimo de 1,1 segundo entre o início das consultas não atendidas pelo cache, dentro de uma instância do aplicativo.
- Cache em memória por 15 minutos, limitado a 16 respostas; resultados 200 e 404 são armazenados. Erros temporários não são armazenados e não provocam novas tentativas automáticas.
- HTTPS com `VerifySSLCertificate=True`, coleção de certificados configurada e no máximo cinco redirecionamentos, somente HTTPS e sem credenciais na URL. Proxy ainda não é configurável; variáveis de proxy anteriormente usadas pelo curl não são importadas.
- Limites de conexão e leitura de 6 segundos; prazo de 18 segundos verificado entre eventos de rede, e resposta limitada a 4 MiB, inclusive sem Content-Length. Cancelamento é cooperativo; pode aguardar uma operação de rede bloqueante terminar. O prazo não é um limite rígido para resolução DNS ou chamadas bloqueantes do sistema.
- Miniaturas JPEG/PNG verificadas quanto às dimensões antes da decodificação, limitadas a 1600 × 1600 pixels e 4 MiB. A solicitação ao serviço usa a variante de 500 pixels.

## Estado da validação

A aplicação e o teste de interface foram compilados no Linux. Além das 204 verificações anteriores, passaram 14 verificações do novo transporte HTTP; as 61 de catálogo e miniaturas foram novamente aprovadas. Esses testes usam respostas de exemplo e um transporte simulado: não comprovam disponibilidade dos serviços, conectividade real nem a instalação de OpenSSL e certificados em Windows/macOS. O teste de transporte substitui a chamada de rede para verificar cabeçalhos, configuração TLS, redirecionamentos, tamanho e cancelamento; não comprova uma negociação TLS real.

A execução gráfica continua pendente. A busca real e o download de capa também precisam ser confirmados em uma sessão com internet e contato válido. Não foram feitas consultas com dados da biblioteca do usuário.

## Próximas etapas

- Validar o fluxo completo em uma sessão gráfica e com conexão real.
- Persistir configurações e a sessão de revisão.
- Paginar pesquisas e edições, pesquisar por impressão digital e comparar duração do áudio.
- Tornar configuráveis o tamanho e a qualidade das capas e permitir reutilização por álbum.
- Ampliar formatos ID3 aceitos na escrita e validar aplicação/restauração nas demais plataformas.

## Documentação das integrações

- [API MusicBrainz](https://musicbrainz.org/doc/MusicBrainz_API)
- [Pesquisa e sintaxe de consulta](https://musicbrainz.org/doc/MusicBrainz_API/Search)
- [Limites de consulta e User-Agent](https://musicbrainz.org/doc/MusicBrainz_API/Rate_Limiting)
- [API Cover Art Archive](https://musicbrainz.org/doc/Cover_Art_Archive/API)
- [TFPHTTPClient](https://www.freepascal.org/daily/doc/fcl/fphttpclient/tfphttpclient.html)
