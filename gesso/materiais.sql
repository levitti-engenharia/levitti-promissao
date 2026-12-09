-- Execute depois de supabase.sql e gesso/gesso.sql, no mesmo projeto.
begin;

create table if not exists public.materiais_movs (
  id uuid primary key,
  material text not null check (material in ('piso', 'revestimento', 'argamassa')),
  lote text not null check (public.gesso_lote_valido(lote)),
  tipo text not null check (tipo in ('entrada', 'consumo', 'saida', 'perda')),
  qtd numeric(10,2) not null,
  data date not null,
  obs text check (char_length(obs) <= 300),
  destino text check (public.gesso_lote_valido(destino) and destino <> lote),
  par uuid,
  t bigint not null,
  u uuid references auth.users(id) on delete set null,
  check (
    (par is null and destino is null)
    or (par is not null and ((tipo = 'saida' and destino is not null) or (tipo = 'entrada' and destino is null)))
  )
);
alter table public.materiais_movs
  add column if not exists qtd_caixas numeric(16,6),
  add column if not exists area_caixas_contadas numeric;
alter table public.materiais_movs
  drop constraint if exists materiais_movs_qtd_check,
  drop constraint if exists materiais_movs_caixas_check;
alter table public.materiais_movs
  add constraint materiais_movs_qtd_check check (
    qtd between 0.01 and 99999999.99 or (qtd = 0 and area_caixas_contadas is not null)
  ),
  add constraint materiais_movs_caixas_check check (
    (qtd_caixas is null and area_caixas_contadas is null)
    or (
      material in ('piso', 'revestimento') and qtd_caixas is not null and qtd_caixas between 0 and 9999999999
      and (
        (area_caixas_contadas is null and qtd_caixas > 0)
        or (
          area_caixas_contadas is not null and area_caixas_contadas >= 0 and tipo = 'consumo' and par is null
          and (area_caixas_contadas = 0) = (qtd_caixas = 0)
        )
      )
    )
  );
create index if not exists materiais_movs_saldo
  on public.materiais_movs (material, lote, data, t, id);
create index if not exists materiais_movs_ordem
  on public.materiais_movs (material, t);
create index if not exists materiais_movs_par
  on public.materiais_movs (material, par) where par is not null;

create table if not exists public.materiais_status (
  material text not null check (material in ('piso', 'revestimento', 'argamassa')),
  lote text not null check (public.gesso_lote_valido(lote)),
  s text not null check (s in ('nao', 'andamento', 'concluida')),
  data date,
  t bigint not null,
  u uuid references auth.users(id) on delete set null,
  primary key (material, lote)
);

create table if not exists public.materiais_previsoes (
  material text not null check (material in ('piso', 'revestimento', 'argamassa')),
  lote text not null check (public.gesso_lote_valido(lote)),
  qtd numeric(10,2) not null check (qtd between 0 and 99999999.99),
  u uuid references auth.users(id) on delete set null,
  primary key (material, lote)
);

create table if not exists public.materiais_historico (
  id bigint generated always as identity primary key,
  tabela text not null,
  acao text not null,
  dados jsonb not null,
  quem uuid,
  gravado_em timestamptz not null default now()
);

create or replace function public.materiais_registrar_historico() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.materiais_historico (tabela, acao, dados, quem)
  values (tg_table_name, lower(tg_op), to_jsonb(case when tg_op = 'DELETE' then old else new end), auth.uid());
  return null;
end $$;

-- Confere o saldo em cada ponto do histórico, inclusive depois de uma correção retroativa.
create or replace function public.materiais_validar_saldo(p_material text, p_lotes text[]) returns void
language plpgsql set search_path = '' as $$
declare lote_negativo text;
begin
  select lote into lote_negativo
  from (
    select lote, sum(case when tipo = 'entrada' then qtd else -qtd end) over (
      partition by lote order by data, t, id rows unbounded preceding
    ) as saldo
    from public.materiais_movs
    where material = p_material and lote = any(p_lotes)
  ) as saldos
  where saldo < 0 limit 1;
  if found then
    raise exception 'O lançamento deixaria o estoque do lote % negativo. Confira o saldo e a data.', lote_negativo;
  end if;
end $$;

create or replace function public.registrar_movimentos_materiais(p_material text, p_movimentos jsonb) returns void
language plpgsql security definer set search_path = '' as $$
declare
  movimento record;
  saldo numeric;
  transacao bigint := (extract(epoch from clock_timestamp()) * 1000000)::bigint;
  lotes text[] := '{}';
  pares uuid[] := '{}';
begin
  if not public.is_editor() then raise exception 'Seu acesso para lançar não está aprovado.' using errcode = '42501'; end if;
  if p_material is null or p_material not in ('piso', 'revestimento', 'argamassa') then
    raise exception 'Material inválido.';
  end if;
  if jsonb_typeof(p_movimentos) is distinct from 'array' then raise exception 'Lançamentos inválidos.'; end if;
  if jsonb_array_length(p_movimentos) not between 1 and 128 then raise exception 'Envie de 1 a 128 lançamentos.'; end if;
  perform pg_advisory_xact_lock(hashtextextended('materiais:' || p_material, 0));
  transacao := greatest(transacao, coalesce((select max(t) + 1 from public.materiais_movs where material = p_material), transacao));
  for movimento in
    select * from jsonb_to_recordset(p_movimentos) as m(
      id uuid, lote text, tipo text, qtd numeric, data date, obs text, destino text, par uuid,
      saldo_contagem numeric, qtd_caixas numeric
    )
  loop
    -- O mesmo identificador é reutilizado quando a resposta de rede se perde.
    if exists (select 1 from public.materiais_movs where id = movimento.id and material = p_material and u = auth.uid()) then
      continue;
    end if;
    if movimento.saldo_contagem is not null then
      select coalesce(sum(case when tipo = 'entrada' then qtd else -qtd end), 0)
      into saldo from public.materiais_movs
      where material = p_material and lote = movimento.lote and data <= movimento.data;
      if saldo <> movimento.saldo_contagem then
        raise exception 'O saldo do lote % mudou. Confira o estoque antes de confirmar a contagem novamente.', movimento.lote;
      end if;
    end if;
    if movimento.qtd_caixas <> round(movimento.qtd_caixas, 6) then
      raise exception 'Informe até seis casas decimais para a quantidade de caixas.';
    end if;
    insert into public.materiais_movs (id, material, lote, tipo, qtd, data, obs, destino, par, t, u,
                                      qtd_caixas, area_caixas_contadas)
    values (movimento.id, p_material, movimento.lote, movimento.tipo, movimento.qtd, movimento.data,
            movimento.obs, movimento.destino, movimento.par, transacao, auth.uid(), movimento.qtd_caixas,
            case when movimento.qtd_caixas is not null then movimento.saldo_contagem - round(movimento.qtd, 2) end);
    lotes := array_append(lotes, movimento.lote);
    if movimento.par is not null then pares := array_append(pares, movimento.par); end if;
    transacao := transacao + 1;
  end loop;
  if exists (
    select 1 from public.materiais_movs
    where material = p_material and par = any(pares)
    group by par
    having count(*) <> 2 or count(distinct tipo) <> 2 or count(distinct data) <> 1
        or count(distinct qtd) <> 1
        or count(qtd_caixas) not in (0, 2) or count(distinct qtd_caixas) > 1
        or max(destino) is distinct from max(lote) filter (where tipo = 'entrada')
  ) then
    raise exception 'A entrada e a saída da transferência precisam corresponder.';
  end if;
  perform public.materiais_validar_saldo(p_material, lotes);
end $$;

create or replace function public.excluir_movimento_materiais(p_material text, p_id uuid) returns void
language plpgsql security definer set search_path = '' as $$
declare
  par_movimento uuid;
  lotes text[];
begin
  if not public.is_editor() then raise exception 'Seu acesso para lançar não está aprovado.' using errcode = '42501'; end if;
  perform pg_advisory_xact_lock(hashtextextended('materiais:' || p_material, 0));
  select par into par_movimento from public.materiais_movs where material = p_material and id = p_id;
  with excluidos as (
    delete from public.materiais_movs
    where material = p_material and (id = p_id or par = par_movimento)
    returning lote
  )
  select array_agg(lote) into lotes from excluidos;
  perform public.materiais_validar_saldo(p_material, lotes);
end $$;

revoke all on function public.materiais_registrar_historico(), public.materiais_validar_saldo(text,text[]),
  public.registrar_movimentos_materiais(text,jsonb), public.excluir_movimento_materiais(text,uuid)
  from public, anon, authenticated;
grant execute on function public.registrar_movimentos_materiais(text,jsonb),
  public.excluir_movimento_materiais(text,uuid) to authenticated;

alter table public.materiais_movs enable row level security;
alter table public.materiais_status enable row level security;
alter table public.materiais_previsoes enable row level security;
alter table public.materiais_historico enable row level security;

revoke all on public.materiais_movs, public.materiais_status, public.materiais_previsoes,
  public.materiais_historico from anon, authenticated;
grant select on public.materiais_movs, public.materiais_status, public.materiais_previsoes to anon, authenticated;
grant insert, update on public.materiais_status, public.materiais_previsoes to authenticated;
grant select on public.materiais_historico to authenticated;

drop policy if exists materiais_movs_ler on public.materiais_movs;
create policy materiais_movs_ler on public.materiais_movs for select to anon, authenticated using (true);
drop policy if exists materiais_historico_ler on public.materiais_historico;
create policy materiais_historico_ler on public.materiais_historico for select to authenticated using (public.is_editor());

do $$
declare
  tabela text;
begin
  foreach tabela in array array['materiais_status', 'materiais_previsoes'] loop
    execute format('drop policy if exists estoque_ler on public.%I', tabela);
    execute format('create policy estoque_ler on public.%I for select to anon, authenticated using (true)', tabela);
    execute format('drop policy if exists estoque_inserir on public.%I', tabela);
    execute format('create policy estoque_inserir on public.%I for insert to authenticated with check (public.is_editor() and u = auth.uid())', tabela);
    execute format('drop policy if exists estoque_atualizar on public.%I', tabela);
    execute format('create policy estoque_atualizar on public.%I for update to authenticated using (public.is_editor()) with check (public.is_editor() and u = auth.uid())', tabela);
  end loop;

  foreach tabela in array array['materiais_movs', 'materiais_status', 'materiais_previsoes'] loop
    execute format('drop trigger if exists estoque_auditar on public.%I', tabela);
    execute format('create trigger estoque_auditar after insert or update or delete on public.%I for each row execute function public.materiais_registrar_historico()', tabela);
    begin
      execute format('alter publication supabase_realtime add table public.%I', tabela);
    exception when duplicate_object then null;
    end;
  end loop;
end $$;

notify pgrst, 'reload schema';
commit;
