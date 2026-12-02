-- =====================================================================
-- Produção de Campo · Levitti Promissão — banco de dados no Supabase
-- Cole tudo no SQL Editor do projeto e clique em "Run". Pode rodar de novo
-- sem perder dados (o script só cria o que falta e recria as funções).
-- =====================================================================

-- ---------- Perfis e permissões ----------
create table if not exists public.perfis (
  id            uuid primary key references auth.users(id) on delete cascade,
  email         text,
  nome          text,
  status        text not null default 'pendente'
                check (status in ('pendente','solicitado','aprovado','recusado')),
  admin         boolean not null default false,
  criado_em     timestamptz not null default now(),
  solicitado_em timestamptz,
  decidido_em   timestamptz,
  decidido_por  uuid references auth.users(id) on delete set null
);

-- ---------- Lançamentos (último valor de cada serviço × lote) ----------
-- tipo 'c' = execução (v = data AAAA-MM-DD, 'and' = em andamento, '' = removido)
-- tipo 'r' = conferência (v = 'f' conferido, 'p' pendência, '' = removido; o = observação)
create table if not exists public.lancamentos (
  atv   text   not null,
  lote  text   not null,
  tipo  text   not null check (tipo in ('c','r')),
  v     text   not null default '',
  o     text,
  src   text,
  t     bigint not null,
  u     uuid references auth.users(id) on delete set null,
  primary key (atv, lote, tipo)
);

-- ---------- Histórico completo (cada gravação fica registrada) ----------
create table if not exists public.historico (
  id         bigserial primary key,
  atv        text not null,
  lote       text not null,
  tipo       text not null,
  v          text,
  o          text,
  src        text,
  t          bigint,
  u          uuid,
  gravado_em timestamptz not null default now()
);

-- ---------- Funções auxiliares ----------
create or replace function public.is_editor() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from perfis where id = auth.uid() and status = 'aprovado');
$$;

create or replace function public.is_admin() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from perfis where id = auth.uid() and admin and status = 'aprovado');
$$;

-- Cria o perfil de quem se cadastra. O PRIMEIRO cadastro do projeto vira administrador.
create or replace function public.novo_usuario() returns trigger
language plpgsql security definer set search_path = public as $$
declare primeiro boolean;
begin
  select not exists (select 1 from perfis) into primeiro;
  insert into perfis (id, email, nome, status, admin, decidido_em)
  values (new.id, new.email,
          nullif(trim(coalesce(new.raw_user_meta_data->>'nome','')), ''),
          case when primeiro then 'aprovado' else 'pendente' end,
          primeiro,
          case when primeiro then now() end)
  on conflict (id) do nothing;
  return new;
end $$;

drop trigger if exists ao_criar_usuario on auth.users;
create trigger ao_criar_usuario after insert on auth.users
  for each row execute function public.novo_usuario();

-- Registra no histórico cada gravação de lançamento
create or replace function public.registrar_historico() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into historico (atv, lote, tipo, v, o, src, t, u)
  values (new.atv, new.lote, new.tipo, new.v, new.o, new.src, new.t, new.u);
  return new;
end $$;

drop trigger if exists ao_gravar_lancamento on public.lancamentos;
create trigger ao_gravar_lancamento after insert or update on public.lancamentos
  for each row execute function public.registrar_historico();

-- Pedido de acesso feito pela própria pessoa
create or replace function public.solicitar_acesso(p_nome text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then raise exception 'Entre com sua conta primeiro'; end if;
  update perfis
     set nome = coalesce(nullif(trim(p_nome), ''), nome),
         status = case when status = 'aprovado' then status else 'solicitado' end,
         solicitado_em = now()
   where id = auth.uid();
end $$;

-- Decisão do administrador: 'aprovado', 'recusado' ou 'pendente' (retirar acesso)
create or replace function public.definir_acesso(p_id uuid, p_status text, p_admin boolean default null) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not is_admin() then raise exception 'Somente administradores podem mudar acessos'; end if;
  if p_status not in ('aprovado','recusado','pendente') then raise exception 'Situação inválida'; end if;
  if p_id = auth.uid() and (p_status <> 'aprovado' or p_admin = false) then
    raise exception 'Você não pode retirar o seu próprio acesso de administrador';
  end if;
  update perfis
     set status = p_status,
         admin = case when p_status <> 'aprovado' then false else coalesce(p_admin, admin) end,
         decidido_em = now(),
         decidido_por = auth.uid()
   where id = p_id;
end $$;

-- Nomes de quem lançou (só o nome, nunca o e-mail), para o registro de lançamentos
create or replace function public.nomes(ids uuid[]) returns table (id uuid, nome text)
language sql stable security definer set search_path = public as $$
  select p.id, coalesce(p.nome, 'Equipe') from perfis p where p.id = any(ids);
$$;

-- ---------- Segurança por linha (RLS) ----------
alter table public.perfis      enable row level security;
alter table public.lancamentos enable row level security;
alter table public.historico   enable row level security;

drop policy if exists perfis_ler        on public.perfis;
drop policy if exists lanc_ler          on public.lancamentos;
drop policy if exists lanc_inserir      on public.lancamentos;
drop policy if exists lanc_atualizar    on public.lancamentos;
drop policy if exists hist_ler          on public.historico;

-- Cada pessoa vê o próprio perfil; administradores veem todos
create policy perfis_ler on public.perfis for select to authenticated
  using (id = auth.uid() or public.is_admin());

-- Qualquer pessoa com o link vê os lançamentos
create policy lanc_ler on public.lancamentos for select to anon, authenticated
  using (true);

-- Só quem foi aprovado grava, e sempre em nome próprio
create policy lanc_inserir on public.lancamentos for insert to authenticated
  with check (public.is_editor() and u = auth.uid());
create policy lanc_atualizar on public.lancamentos for update to authenticated
  using (public.is_editor()) with check (public.is_editor() and u = auth.uid());

-- Histórico: só a equipe aprovada consulta
create policy hist_ler on public.historico for select to authenticated
  using (public.is_editor());

-- Acesso às tabelas pela API (as políticas acima decidem o que cada um pode fazer)
grant usage on schema public to anon, authenticated;
grant select on public.lancamentos to anon, authenticated;
grant insert, update on public.lancamentos to authenticated;
grant select on public.perfis, public.historico to authenticated;

-- Ninguém apaga lançamentos nem altera perfis diretamente (só pelas funções acima)
revoke delete on public.lancamentos from anon, authenticated;
revoke insert, update, delete on public.perfis from anon, authenticated;
revoke insert, update, delete on public.historico from anon, authenticated;

grant execute on function public.solicitar_acesso(text)               to authenticated;
grant execute on function public.definir_acesso(uuid, text, boolean)  to authenticated;
grant execute on function public.nomes(uuid[])                        to anon, authenticated;
grant execute on function public.is_editor()                          to anon, authenticated;
grant execute on function public.is_admin()                           to anon, authenticated;

-- ---------- Atualização em tempo real ----------
do $$ begin
  alter publication supabase_realtime add table public.lancamentos;
exception when duplicate_object then null; end $$;
