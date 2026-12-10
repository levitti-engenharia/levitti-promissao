# App Levitti Promissão — Produção Diária

App web da obra **Nº 137 — Residencial Levitti (Promissão)**, da Levitti Engenharia/Construtora.
Usado pelas equipes de campo e pela engenharia para lançar e consultar a produção diária, as
conferências (FVS) e o estoque de gesso por lote.

- Endereço publicado: https://levitti-engenharia.github.io/levitti-promissao/
- Repositório: `levitti-engenharia/levitti-promissao` (branch `main`, publicado pelo GitHub Pages)
- Idioma da interface, dos textos e das mensagens de commit: **português do Brasil**

## Arquitetura

- **Front-end:** páginas HTML estáticas com JavaScript puro (sem framework e sem etapa de build).
  Cada página é autocontida (HTML + CSS + JS no mesmo arquivo).
- **Hospedagem:** GitHub Pages. Um push na `main` publica direto em produção.
- **PWA:** há um service worker para o app funcionar como aplicativo instalado. Depois de uma
  mudança, quem já está com o app aberto precisa recarregar (Ctrl+Shift+R no computador, fechar e
  abrir no celular). Se o service worker usar versão de cache, atualize a versão a cada mudança.
- **Back-end:** Supabase, projeto `producao-levitti-promissao` (ref `voaapesgpmhlklhaqpjc`).
  O front-end usa apenas a chave **anon** (pública). A segurança vem das políticas RLS.

## Estrutura

- `index.html`: app principal, com abas no topo:
  - **Produção**: lançamentos e indicadores de produção diária
  - **Conferências (FVS)**: conferências por lote (ex.: "11 / 128 aceitas")
  - **Gesso**: carrega `gesso/?embed=1` dentro de um iframe no `#gessoView`
  - A troca de abas usa `setTab(t)`. A última aba aberta é lembrada e restaurada ao reabrir.
- `gesso/index.html`: controle de estoque de gesso. Funciona sozinho em `/gesso/` e também
  embutido na aba. Com `?embed=1`, ganha a classe `embed`, que esconde o título e o link de voltar.
- `gesso/gesso.sql`: tabelas, políticas e índices do módulo de gesso.

## Login e permissões (padrão do app inteiro)

- Login por e-mail e senha (Supabase Auth). Uma conta só vale para todas as abas.
- Sem login, a pessoa só consulta. Para lançar, precisa ter acesso aprovado:
  - tabela `perfis`, com o campo `status` (ex.: `solicitado`, aprovado)
  - RPC `solicitar_acesso`: o usuário pede acesso, e um administrador aprova
  - função `is_editor()`: usada nas políticas RLS para liberar a escrita
- **Todo módulo novo deve reaproveitar esse padrão** (`is_editor()` nas políticas). Não crie outro
  sistema de login.
- Erros comuns aparecem traduzidos para o usuário (senha curta, e-mail não confirmado, falta de
  permissão/RLS, sem conexão).

## Módulo de gesso

- Mapa SVG do loteamento: **4 quadras (A, B, C, D), 128 lotes no total**. Cada lote recebe
  **28 sacos** de gesso aos poucos, conforme a obra pede.
- Cada lote é clicável, e a cor mostra o nível do estoque.
- Tipos de movimento: **entrada** (recebimento), **consumo** e **saída** (retirada/transferência).
  Uma transferência gera um par de movimentos ligados pelo campo `par`. Ao excluir um movimento
  com `par`, os dois são excluídos.
- Lançamento em lote: o mesmo movimento em vários lotes de uma vez (ex.: descarga de caminhão).
- Situação da casa: `não iniciada` / `em andamento` / `concluída`. Há um aviso se a casa for
  marcada como concluída ainda com gesso em estoque.
- Tabelas:
  - `gesso_movs`: `id, lote, tipo, qtd, data, obs, destino, par, t (timestamp ms), u (user id)`
  - `gesso_status`: `lote (único), s, data, t, u`, gravada com upsert em `lote`
  - `gesso_historico`: histórico de alterações
- A leitura é paginada de 1000 em 1000 linhas (limite do Supabase).

## Regras de trabalho

1. **Nunca** coloque no código ou no repositório a chave `service_role`, senhas ou tokens.
2. Não altere tabelas nem funções existentes do app de produção (`perfis`, `is_editor`,
   `solicitar_acesso`, etc.) sem pedir confirmação. Módulos novos usam tabelas novas com prefixo
   próprio (ex.: `gesso_`).
3. Toda mudança de banco vai para um arquivo `.sql` versionado no repositório. Prefira migrações
   do Supabase CLI em `supabase/migrations/`.
4. Teste localmente antes de publicar (ex.: `python3 -m http.server` na raiz) e confira que
   **todas** as abas continuam abrindo sem erro no console. Já aconteceu de uma mudança na aba de
   gesso quebrar a aba de Conferências.
5. Como push na `main` = produção, prefira trabalhar em branch e abrir pull request para revisão.
6. Mantenha o padrão do código atual: JavaScript puro, sem adicionar frameworks ou etapa de build
   sem combinar antes.
7. As mensagens para o usuário são curtas, em português e sem termos técnicos.

## Pendências conhecidas

- A estrutura original do banco (`perfis`, `is_editor()`, `solicitar_acesso` e as tabelas de
  produção/FVS) foi criada direto no painel do Supabase e pode não estar no repositório.
  Exportar para `supabase/` (ex.: `supabase db pull`) para ter o banco inteiro versionado.
