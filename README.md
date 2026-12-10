# Produção de Campo · Residencial Levitti Promissão

App de produção diária da obra (128 casas, quadras A–D).

- Site: https://levitti-engenharia.github.io/levitti-promissao/
- Dados e login: Supabase (projeto `producao-levitti-promissao`).
- Qualquer pessoa com o link vê o app; só contas aprovadas pelo administrador lançam datas e conferências.
- `cron.json` e `cron-meta.json`: prazos do cronograma do Prevision, atualizados pela tarefa diária.
- `supabase.sql`: estrutura do banco e regras de acesso (pode ser rodado de novo sem perder dados).
