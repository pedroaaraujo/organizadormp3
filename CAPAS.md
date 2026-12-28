# Importar, padronizar e gravar capas

É possível preparar uma capa a partir de um arquivo local ou da consulta online. A proposta é exibida antes da aplicação e pode ser descartada sem alterar a imagem já incorporada ao MP3.

## Arquivo local

Selecione uma música e clique em **Importar capa…**. Escolha JPEG ou PNG e confira a prévia. **Usar na proposta** associa a imagem padronizada à música atual.

Para desistir dessa imagem, use **Descartar capa proposta**. Isso não remove a capa existente no arquivo.

## Capa online

Em **Identificar online**, escolha uma gravação, uma edição do álbum e detalhe a edição. Clique em **Consultar capa desta edição**, confira a imagem e marque **Capa consultada** antes de copiar os campos para a proposta.

A imagem consultada é preparada em memória. A aplicação posterior não precisa baixar a capa novamente, evitando que uma imagem diferente seja usada entre a revisão e a escrita.

## Padrão atual

- Entrada: JPEG ou PNG, até 4 MiB e até 4096 × 4096 pixels para imagens locais.
- Saída: JPEG com qualidade 90 e lado máximo de 600 pixels.
- Proporção mantida, sem recorte e sem ampliar imagens menores.
- Transparência composta sobre fundo branco.
- Reamostragem bilinear ao reduzir a imagem.

As dimensões de entrada são verificadas antes da decodificação. Arquivos inválidos ou acima do limite são recusados. O padrão de tamanho/qualidade é fixo nesta versão; orientação EXIF e gerenciamento de perfis de cor ainda não são tratados, então confira a prévia.

## Gravar no MP3

Marque o arquivo na revisão, clique em **Aplicar mudanças** e mantenha **Capa frontal** marcada na revisão final. O programa substitui os quadros de capa frontal e preserva contracapas e demais imagens. Os outros campos só serão gravados se também estiverem marcados.

O original completo, incluindo todas as capas anteriores, fica no histórico. **Desfazer…** restaura esse arquivo original, conforme as verificações descritas em [Aplicar alterações e desfazer](APLICAR.md).

O CSV registra origem e descrição da capa, mas não inclui a imagem. Propostas ainda não aplicadas ficam apenas em memória e são perdidas ao encerrar o programa. Não há aplicação automática de uma capa a todo um álbum nem exportação de `folder.jpg` nesta versão.
