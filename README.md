# Conferência de Mercadorias

Sistema web para conferir mercadorias recebidas, feito em HTML, CSS e JavaScript puro, com login e banco de dados no [Supabase](https://supabase.com).

## Funcionalidades

- Login com três perfis: **conferente**, **compras** e **administrador**
- Nova conferência com leitura de código de barras pela câmera, foto, quantidade e observação (aceita produto sem código de barras)
- Histórico de conferências com busca e exportação para Excel e PDF com fotos
- Pedidos de compra
- Preço de venda por item de uma conferência salva (administrador e compras), com Excel para cadastro. Execute `supabase-precos.sql` antes
- Preço de compra (opcional) por item, na mesma tela de preços. Só o administrador vê e altera, e ele não sai no PDF com fotos nem no Excel. O botão "Imprimir PDF com preços" dessa tela mostra a compra (só para o administrador) e a venda, com a soma de quantidade x preço no final. No celular, o botão "Imprimir / salvar PDF" dessa lista abre o menu de compartilhar. Execute `supabase-preco-compra.sql` antes
- PDF com fotos: no celular o botão gera o arquivo PDF e abre o menu de compartilhar (WhatsApp, e-mail...); no computador abre na tela para imprimir ou salvar
- Aviso de quantidade alterada: quando uma conferência salva é aberta e a quantidade de um item muda, o item mostra "ALTERADO: 10 → 12" com quem alterou e quando (também no histórico e na tela de preços). Execute `supabase-historico-alteracoes.sql` antes
- Salvar só o que mudou: ao salvar uma conferência já existente, o banco passa a mexer apenas nos itens alterados, incluídos ou removidos (antes apagava e gravava todos de novo). Execute `supabase-salvar-so-alterados.sql` no SQL Editor do Supabase, depois do `supabase-historico-alteracoes.sql`. Para voltar ao modo anterior, rode de novo o `supabase-historico-alteracoes.sql`.
- Produtos do ERP: a pasta `importar-erp/` tem os 4 passos para trazer produtos do ERP (código de barras, descrição, preço de venda e referência) para a tabela de produtos, com cópia de segurança antes. Os arquivos com os dados em si (`2-dados-*.sql`) não ficam no GitHub, porque o repositório é público. A tela de produtos mostra "Preço no ERP" e "Referência". Produtos do ERP sem código de barras entram com um código provisório (aparece como "Sem código de barras"); o conferente lê o código da embalagem, procura o produto pela referência ou nome em "Esse produto já existe com outro código?" e o código passa a valer para ele.
- Consultar preço: aba "Consultar preço" (conferente, compras e administrador). Procura pelo código de barras (leitor ou foto), código extra, nome ou referência e mostra o preço do ERP da última importação. Precisa dos produtos do ERP importados.
- Consulta de preço sem senha: página `preco.html`, para o pessoal da loja. Qualquer pessoa com o endereço consegue ver nome, referência e preço. Execute `supabase-consulta-publica.sql` antes
- Comparação entre pedido e conferência (falta, sobra e quantidade divergente), visível só para o administrador
- Perdas acumuladas por período, que só o administrador pode zerar
- Cadastro de produtos (preenchido automaticamente ao salvar as conferências)
- Cadastro de conferentes pela aba Usuários, usando uma função segura do Supabase

## Como o acesso funciona

- O conferente vê apenas as conferências que ele mesmo criou
- Compras vê as conferências e os pedidos
- O administrador vê tudo
- Essas regras ficam no banco (RLS, triggers e funções SQL), e não só na tela

## Estrutura do projeto

| Arquivo | O que faz |
| --- | --- |
| `index.html` | Telas do sistema |
| `app.js` | Lógica do sistema |
| `styles.css` | Visual |
| `supabase-*.sql` | Ajustes do banco de dados, para rodar no SQL Editor do Supabase |
| `supabase-funcao-criar-conferente.md` | Como publicar a função que cadastra conferentes |
| `supabase/functions/criar-conferente/` | Código da função que cadastra conferentes |

## Como configurar

1. Crie um projeto no Supabase.
2. No `app.js`, confira `supabaseUrl` e `supabaseKey` no topo do arquivo. A chave `sb_publishable_...` é a chave pública, feita para ficar no navegador. **Nunca** coloque a chave `service_role` neste arquivo.
3. No **SQL Editor** do Supabase, rode os arquivos `supabase-*.sql`.
   - `supabase-salvar-conferencia.sql` cria a função `save_conference`: salva a conferência inteira de uma vez (tudo ou nada) e recusa o salvamento se outra pessoa alterou a mesma conferência depois que você a abriu. Sem ela o app continua salvando do jeito antigo, sem essa proteção.
4. Publique a função `criar-conferente`, seguindo o passo a passo em `supabase-funcao-criar-conferente.md`.
5. Abra o `index.html` no navegador, ou publique a pasta em um serviço de hospedagem de sites estáticos.

> Atenção: este repositório tem só os ajustes do banco. As tabelas base (`conferences`, `conference_items`, `purchase_orders`, `profiles`), a função `my_role()` e o bucket de fotos `mercadoria-fotos` precisam existir no projeto do Supabase. Confirme também que o RLS está ligado em todas as tabelas.

## Produto com mais de um código de barras

Para produtos (ex.: importados) que chegam com códigos diferentes, execute uma vez `supabase-codigos-extras.sql` no SQL Editor do Supabase (depois de `supabase-produtos.sql`). Na tela de conferência, abra "Esse produto já existe com outro código?", procure o produto e toque nele. A partir daí, ler qualquer código conta no mesmo item, e os PDFs/planilhas mostram todos os códigos na mesma linha. O administrador pode desvincular um código na lista de produtos cadastrados.

## Atualizar produtos do ERP pela tela

Em **Produtos cadastrados** (admin) há o bloco **Atualizar produtos do ERP**: escolha o CSV exportado do ERP (as mesmas colunas da primeira importação), confira o resumo e toque em **Atualizar produtos**. Não precisa colar SQL. Antes, execute **uma vez** `importar-erp/atualizar-pela-tela.sql` no SQL Editor do Supabase. As regras são as de `importar-erp/4-aplicar.sql`; vínculos de códigos feitos no sistema nunca são desfeitos.
