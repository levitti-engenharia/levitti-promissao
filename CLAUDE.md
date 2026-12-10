# App Levitti Promissão — Produção Diária

App web da obra **Nº 137 — Residencial Levitti (Promissão)**, da Levitti Engenharia/Construtora.
Usado pelas equipes de campo e pela engenharia para lançar e consultar a produção diária, as
conferências (FVS) e o estoque de materiais por lote (gesso, piso, revestimento e argamassa).

- Endereço publicado: https://levitti-engenharia.github.io/levitti-promissao/
  (o `README.md` ainda cita `thiagonyoha.github.io`, endereço antigo)
- Repositório: `levitti-engenharia/levitti-promissao` (branch `main`, publicado pelo GitHub Pages)
- Idioma da interface, dos textos e das mensagens de commit: **português do Brasil**

## Arquitetura

- **Front-end:** páginas HTML estáticas com JavaScript puro (sem framework e sem etapa de build).
  Cada página é autocontida (HTML + CSS + JS no mesmo arquivo).
- **Hospedagem:** GitHub Pages. Um push na `main` publica direto em produção.
- **PWA:** `sw.js` (service worker) + `manifest.webmanifest` + `icons/`. O app funciona instalado e
  sem internet (usa a última cópia guardada). O cache tem versão na constante `CACHE`
  (hoje `levitti-v3`): **suba a versão a cada mudança** nos arquivos guardados. Depois de uma
  mudança, quem já está com o app aberto precisa recarregar (Ctrl+Shift+R no computador, fechar e
  abrir no celular). O banco (Supabase) nunca passa pelo service worker.
- **Back-end:** Supabase, projeto `producao-levitti-promissao` (ref `voaapesgpmhlklhaqpjc`).
  O front-end usa apenas a chave **anon** (pública). A segurança vem das políticas RLS.

## Estrutura

- `index.html`: app principal, com abas no topo:
  - **Produção**: lançamentos e indicadores de produção diária
  - **Conferências (FVS)**: conferências por lote (ex.: "11 / 128 aceitas")
  - **Estoque**: carrega `gesso/?embed=1` dentro de um iframe (`name="estoqueMateriais"`)
  - A troca de abas usa `setTab(t)`. A última aba aberta é lembrada (`localStorage`, chave `lvTab`)
    e restaurada ao reabrir.
- `gesso/index.html`: controle de estoque de materiais. Funciona sozinho em `/gesso/` e também
  embutido na aba. Com `?embed=1`, ganha a classe `embed`, que esconde o título e o link de voltar.
  O material vem de `?material=` (`piso`, `revestimento`, `argamassa`); sem o parâmetro, é gesso.
- `supabase.sql`: banco do app principal (`perfis`, `lancamentos`, `historico`, `is_editor()`,
  `is_admin()`, `solicitar_acesso`, `definir_acesso`). Pode ser rodado de novo sem perder dados.
- `gesso/gesso.sql`: tabelas, políticas e índices do gesso (`gesso_*`).
- `gesso/materiais.sql`: tabelas e funções dos demais materiais (`materiais_*`).
- `gesso/entregas-obra.sql`: entregas da obra (`entregas_obra`, `entregas_obra_totais`, schema
  `estoque_privado`).
- `fvs.json`: dados das conferências. `zoom-mapa.js`: zoom do mapa.
- `cron.json` e `cron-meta.json`: prazos do cronograma do Prevision, atualizados pela tarefa diária.

## Login e permissões (padrão do app inteiro)

- Login por e-mail e senha (Supabase Auth). Uma conta só vale para todas as abas.
- O primeiro cadastro do projeto vira administrador.
- Sem login, a pessoa só consulta. Para lançar, precisa ter acesso aprovado:
  - tabela `perfis`, com o campo `status` (`solicitado`, `aprovado`, `recusado`, `pendente`)
  - RPC `solicitar_acesso`: o usuário pede acesso; o administrador decide com `definir_acesso`
  - função `is_editor()`: usada nas políticas RLS para liberar a escrita
- **Todo módulo novo deve reaproveitar esse padrão** (`is_editor()` nas políticas). Não crie outro
  sistema de login.
- Erros comuns aparecem traduzidos para o usuário (senha curta, e-mail não confirmado, falta de
  permissão/RLS, sem conexão).

## Módulo de estoque (gesso e demais materiais)

- Mapa SVG do loteamento: **4 quadras, 128 lotes** (A 01–32, B 01–22, C 01–36, D 01–38).
  Cada lote é clicável, e a cor mostra o nível do estoque (faixas: sem estoque, 1–9, 10–27 e
  28 ou mais sacos).
- Materiais (definidos em `gesso/index.html`): **gesso** (sacos, previsto 28 por lote), **piso**
  (m²), **revestimento** (m²) e **argamassa** (sacos).
- **Gesso** usa as tabelas `gesso_movs`, `gesso_status` e `gesso_historico`.
  **Demais materiais** usam `materiais_movs`, `materiais_status`, `materiais_previsoes` e
  `materiais_historico`, com as colunas extras `material`, `qtd_caixas` e `area_caixas_contadas`.
  Os lançamentos e as exclusões dos demais materiais passam pelas RPCs
  `registrar_movimentos_materiais` e `excluir_movimento_materiais` (a primeira valida o saldo com
  `materiais_validar_saldo`).
- Tipos de movimento do gesso: **entrada**, **consumo**, **saída** e **perda** (saco empedrado,
  rasgado ou molhado). A quantidade aceita decimais (ex.: 2,5 sacos).
  Uma transferência gera um par de movimentos ligados pelo campo `par`. Ao excluir um movimento
  com `par`, os dois são excluídos.
- Na tela também há: consumo previsto, estoque contado (calcula o consumo) e a lista
  "Entregas da obra".
- Lançamento em lote: o mesmo movimento em vários lotes de uma vez (ex.: descarga de caminhão).
- Situação da casa: `nao` (não iniciada) / `andamento` (em andamento) / `concluida` (concluída).
  Há um aviso se a casa for marcada como concluída ainda com estoque.
- Colunas de `gesso_movs`: `id, lote, tipo, qtd, data, obs, destino, par, t (timestamp ms), u (user id), criado_em`.
  `gesso_status`: `lote (único), s, data, t, u`, gravada com upsert em `lote`
  (nos demais materiais, a chave é `material,lote`).
- A leitura é paginada de 1000 em 1000 linhas (limite do Supabase).

## Regras de trabalho

1. **Nunca** coloque no código ou no repositório a chave `service_role`, senhas ou tokens.
2. Não altere tabelas nem funções existentes do app de produção (`perfis`, `is_editor`,
   `solicitar_acesso`, etc.) sem pedir confirmação. Módulos novos usam tabelas novas com prefixo
   próprio (ex.: `gesso_`, `materiais_`).
3. Toda mudança de banco vai para um arquivo `.sql` versionado no repositório. Prefira migrações
   do Supabase CLI em `supabase/migrations/` (hoje ainda não existe essa pasta).
4. Teste localmente antes de publicar (ex.: `python3 -m http.server` na raiz) e confira que
   **todas** as abas continuam abrindo sem erro no console. Já aconteceu de uma mudança na aba de
   estoque quebrar a aba de Conferências.
5. Como push na `main` = produção, prefira trabalhar em branch e abrir pull request para revisão.
6. Mantenha o padrão do código atual: JavaScript puro, sem adicionar frameworks ou etapa de build
   sem combinar antes.
7. As mensagens para o usuário são curtas, em português e sem termos técnicos.
8. Ao mexer em arquivos guardados pelo service worker, suba a versão de `CACHE` em `sw.js`.

## Pendências conhecidas

- O banco está versionado em `.sql` soltos, mas não em `supabase/migrations/`. Falta conferir se o
  painel do Supabase está igual a esses arquivos e, se possível, exportar com `supabase db pull`.
- Atualizar a URL antiga no `README.md` (`thiagonyoha.github.io`).
