-- =====================================================================
-- Controle de Gesso · Levitti Promissão: tabelas no MESMO projeto Supabase
-- do app de Produção de Campo (usa as mesmas contas e aprovações).
-- Cole tudo no SQL Editor e clique em "Run". Pode rodar de novo sem perder
-- dados. NÃO altera nenhuma tabela do app de produção.
-- =====================================================================

-- Lotes válidos: A 01-32, B 01-22, C 01-36, D 01-38
create or replace function public.gesso_lote_valido(l text) returns boolean
language sql immutable as $$
  select l ~ '^[ABCD]-[0-9]{2}$' and substr(l,3,2)::int >= 1 and substr(l,3,2)::int <=
    case left(l,1) when 'A' then 32 when 'B' then 22 when 'C' then 36 when 'D' then 38 end;
$$;

-- ---------- Movimentos de gesso (entrada, consumo, saída) ----------
create table if not exists public.gesso_movs (
  id        uuid primary key default gen_random_uuid(),
  lote      text not null check (public.gesso_lote_valido(lote)),
  tipo      text not null check (tipo in ('entrada','consumo','saida','perda')),  -- perda: saco empedrado, rasgado ou molhado
  qtd       numeric(8,2) not null check (qtd > 0 and qtd <= 5000),  -- aceita número quebrado (ex.: 2,5 sacos)
  data      date not null,
  obs       text check (obs is null or char_length(obs) <= 300),
  destino   text check (destino is null or public.gesso_lote_valido(destino)),
  par       uuid,            -- liga a saída e a entrada de uma transferência
  t         bigint not null,
  u         uuid references auth.users(id) on delete set null,
  criado_em timestamptz not null default now()
);
-- 04/12/2026: quantidade passou a aceitar casas decimais
alter table public.gesso_movs alter column qtd type numeric(8,2);
-- 05/12/2026: novo tipo 'perda' (sacos inutilizados)
alter table public.gesso_movs drop constraint if exists gesso_movs_tipo_check;
alter table public.gesso_movs add constraint gesso_movs_tipo_check check (tipo in ('entrada','consumo','saida','perda'));
create index if not exists gesso_movs_lote on public.gesso_movs (lote);
create index if not exists gesso_movs_par  on public.gesso_movs (par);

-- ---------- Situação de cada casa ----------
create table if not exists public.gesso_status (
  lote text primary key check (public.gesso_lote_valido(lote)),
  s    text not null check (s in ('nao','andamento','concluida')),
  data date,
  t    bigint not null,
  u    uuid references auth.users(id) on delete set null
);

-- ---------- Registro de tudo (inclusive exclusões) ----------
create table if not exists public.gesso_historico (
  id         bigserial primary key,
  tabela     text not null,
  acao       text not null,
  dados      jsonb not null,
  quem       uuid,
  gravado_em timestamptz not null default now()
);

create or replace function public.gesso_registrar() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into gesso_historico (tabela, acao, dados, quem)
  values (tg_table_name, lower(tg_op),
          to_jsonb(case when tg_op = 'DELETE' then old else new end), auth.uid());
  return case when tg_op = 'DELETE' then old else new end;
end $$;

drop trigger if exists gesso_movs_reg on public.gesso_movs;
create trigger gesso_movs_reg after insert or delete on public.gesso_movs
  for each row execute function public.gesso_registrar();
drop trigger if exists gesso_status_reg on public.gesso_status;
create trigger gesso_status_reg after insert or update on public.gesso_status
  for each row execute function public.gesso_registrar();

-- ---------- Segurança por linha (usa is_editor() do app de produção) ----------
alter table public.gesso_movs      enable row level security;
alter table public.gesso_status    enable row level security;
alter table public.gesso_historico enable row level security;

drop policy if exists gm_ler      on public.gesso_movs;
drop policy if exists gm_inserir  on public.gesso_movs;
drop policy if exists gm_excluir  on public.gesso_movs;
drop policy if exists gs_ler      on public.gesso_status;
drop policy if exists gs_inserir  on public.gesso_status;
drop policy if exists gs_atualiz  on public.gesso_status;
drop policy if exists gh_ler      on public.gesso_historico;

-- Qualquer pessoa com o link vê o estoque
create policy gm_ler on public.gesso_movs for select to anon, authenticated using (true);
create policy gs_ler on public.gesso_status for select to anon, authenticated using (true);

-- Só quem foi aprovado lança, sempre em nome próprio
create policy gm_inserir on public.gesso_movs for insert to authenticated
  with check (public.is_editor() and u = auth.uid());
create policy gm_excluir on public.gesso_movs for delete to authenticated
  using (public.is_editor());
create policy gs_inserir on public.gesso_status for insert to authenticated
  with check (public.is_editor() and u = auth.uid());
create policy gs_atualiz on public.gesso_status for update to authenticated
  using (public.is_editor()) with check (public.is_editor() and u = auth.uid());

-- Histórico: só a equipe aprovada consulta
create policy gh_ler on public.gesso_historico for select to authenticated
  using (public.is_editor());

grant select on public.gesso_movs, public.gesso_status to anon, authenticated;
grant insert, delete on public.gesso_movs to authenticated;
grant insert, update on public.gesso_status to authenticated;
grant select on public.gesso_historico to authenticated;
revoke update on public.gesso_movs from anon, authenticated;
revoke insert, update, delete on public.gesso_historico from anon, authenticated;

-- ---------- Atualização em tempo real ----------
do $$ begin alter publication supabase_realtime add table public.gesso_movs;
exception when duplicate_object then null; end $$;
do $$ begin alter publication supabase_realtime add table public.gesso_status;
exception when duplicate_object then null; end $$;
