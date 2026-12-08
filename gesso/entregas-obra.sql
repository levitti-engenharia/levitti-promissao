-- Entregas recebidas pela obra como um todo, independentes da distribuição por lote.
begin;

create schema if not exists estoque_privado;
revoke all on schema estoque_privado from public, anon, authenticated;

create table if not exists public.entregas_obra (
  id uuid primary key default gen_random_uuid(),
  material text not null check (material in ('gesso', 'piso', 'revestimento', 'argamassa')),
  tipo text not null check (tipo in ('entrega', 'anterior')),
  data date not null,
  qtd numeric(10,2) not null check (qtd between 0.01 and 99999999.99),
  obs text check (char_length(obs) <= 300),
  u uuid references auth.users(id) on delete set null default auth.uid(),
  criado_em timestamptz not null default now()
);

create unique index if not exists entregas_obra_total_anterior
  on public.entregas_obra (material) where tipo = 'anterior';
create index if not exists entregas_obra_historico
  on public.entregas_obra (material, tipo, data desc, criado_em desc);

create table if not exists public.entregas_obra_totais (
  material text primary key check (material in ('gesso', 'piso', 'revestimento', 'argamassa')),
  qtd numeric not null check (qtd >= 0)
);

create or replace function estoque_privado.atualizar_total_entregas() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  if tg_op = 'INSERT' then
    insert into public.entregas_obra_totais (material, qtd) values (new.material, new.qtd)
    on conflict (material) do update set qtd = public.entregas_obra_totais.qtd + excluded.qtd;
  elsif tg_op = 'DELETE' then
    update public.entregas_obra_totais set qtd = qtd - old.qtd where material = old.material;
  elsif new.material = old.material then
    update public.entregas_obra_totais set qtd = qtd + new.qtd - old.qtd where material = old.material;
  else
    update public.entregas_obra_totais set qtd = qtd - old.qtd where material = old.material;
    insert into public.entregas_obra_totais (material, qtd) values (new.material, new.qtd)
    on conflict (material) do update set qtd = public.entregas_obra_totais.qtd + excluded.qtd;
  end if;
  return null;
end $$;

revoke all on function estoque_privado.atualizar_total_entregas() from public, anon, authenticated;

drop trigger if exists entregas_obra_total on public.entregas_obra;
create trigger entregas_obra_total after insert or update of qtd, material or delete on public.entregas_obra
  for each row execute function estoque_privado.atualizar_total_entregas();

drop trigger if exists entregas_obra_auditoria on public.entregas_obra;
create trigger entregas_obra_auditoria after insert or update or delete on public.entregas_obra
  for each row execute function public.materiais_registrar_historico();

alter table public.entregas_obra enable row level security;
alter table public.entregas_obra_totais enable row level security;

revoke all on public.entregas_obra, public.entregas_obra_totais from public, anon, authenticated;
grant select on public.entregas_obra_totais to anon, authenticated;
grant select on public.entregas_obra to authenticated;
grant insert (id, material, tipo, data, qtd, obs), update (data, qtd, obs) on public.entregas_obra to authenticated;

drop policy if exists entregas_obra_ler on public.entregas_obra;
create policy entregas_obra_ler on public.entregas_obra for select to authenticated
  using ((select public.is_editor()));
drop policy if exists entregas_obra_inserir on public.entregas_obra;
create policy entregas_obra_inserir on public.entregas_obra for insert to authenticated
  with check ((select public.is_editor()) and u = (select auth.uid()));
drop policy if exists entregas_obra_editar on public.entregas_obra;
create policy entregas_obra_editar on public.entregas_obra for update to authenticated
  using ((select public.is_editor())) with check ((select public.is_editor()));

drop policy if exists entregas_obra_total_ler on public.entregas_obra_totais;
create policy entregas_obra_total_ler on public.entregas_obra_totais for select to anon, authenticated using (true);

do $$ begin
  alter publication supabase_realtime add table public.entregas_obra_totais;
exception when duplicate_object then null; end $$;

notify pgrst, 'reload schema';
commit;
