-- Indique e ganhe: cada colega que ASSINA (primeiro pagamento) pelo link de um
-- assinante dá 30 dias a mais para quem indicou.
-- Regras: quem indica precisa já ter pago alguma vez; indicado precisa ser conta
-- nova (até 7 dias) e sem pagamento anterior; ninguém indica a si mesmo; cada
-- indicado vale uma vez. O prêmio entra como uma linha nova em assinaturas
-- (plano 'indicacao'), somando 30 dias ao vencimento atual, então o app e as
-- renovações enxergam o novo vencimento sem mexer no pagamento original.
-- O gatilho nunca bloqueia o registro de um pagamento: qualquer erro vira aviso.

create table if not exists public.indicacao_codigos (
  user_id   uuid primary key references auth.users(id) on delete cascade,
  codigo    text not null unique,
  criado_em timestamptz not null default now()
);
alter table public.indicacao_codigos enable row level security;
create policy codigo_le_proprio on public.indicacao_codigos for select to authenticated using (user_id = auth.uid());

create table if not exists public.indicacoes (
  indicado      uuid primary key references auth.users(id) on delete cascade,
  indicador     uuid not null references auth.users(id) on delete cascade,
  criado_em     timestamptz not null default now(),
  recompensado_em timestamptz
);
create index if not exists indicacoes_indicador on public.indicacoes(indicador);
alter table public.indicacoes enable row level security;  -- sem policies: acesso só pelas funções abaixo

-- Código do próprio usuário (cria na primeira vez)
create or replace function public.meu_codigo_indicacao()
returns text language plpgsql security definer set search_path = public as $$
declare c text;
begin
  if auth.uid() is null then return null; end if;
  select codigo into c from indicacao_codigos where user_id = auth.uid();
  if c is not null then return c; end if;
  loop
    c := lower(substr(encode(extensions.gen_random_bytes(6), 'hex'), 1, 7));
    begin
      insert into indicacao_codigos(user_id, codigo) values (auth.uid(), c);
      return c;
    exception when unique_violation then
      select codigo into c from indicacao_codigos where user_id = auth.uid();
      if c is not null then return c; end if;
    end;
  end loop;
end $$;

-- Registra que a conta atual veio pelo link de alguém
create or replace function public.registrar_indicacao(p_codigo text)
returns text language plpgsql security definer set search_path = public as $$
declare ind uuid; criado timestamptz;
begin
  if auth.uid() is null then return 'sem_login'; end if;
  select user_id into ind from indicacao_codigos where codigo = lower(trim(p_codigo));
  if ind is null then return 'codigo_invalido'; end if;
  if ind = auth.uid() then return 'proprio'; end if;
  select created_at into criado from auth.users where id = auth.uid();
  if criado < now() - interval '7 days' then return 'conta_antiga'; end if;
  if exists (select 1 from assinaturas where user_id = auth.uid() and coalesce(valor_pago,0) > 0) then return 'ja_pagou'; end if;
  insert into indicacoes(indicado, indicador) values (auth.uid(), ind) on conflict (indicado) do nothing;
  return 'ok';
end $$;

-- Resumo para o cartão do app
create or replace function public.minhas_indicacoes()
returns table (indicados int, recompensados int) language sql stable security definer set search_path = public as $$
  select count(*)::int, count(recompensado_em)::int from indicacoes where indicador = auth.uid();
$$;

revoke all on function public.meu_codigo_indicacao(), public.registrar_indicacao(text), public.minhas_indicacoes() from public, anon;
grant execute on function public.meu_codigo_indicacao(), public.registrar_indicacao(text), public.minhas_indicacoes() to authenticated;

-- Prêmio no primeiro pagamento do indicado
create or replace function public.premiar_indicacao()
returns trigger language plpgsql security definer set search_path = public as $$
declare i record; venc timestamptz;
begin
  begin
    if coalesce(new.valor_pago, 0) <= 0 then return new; end if;
    if exists (select 1 from assinaturas a where a.user_id = new.user_id and a.id <> new.id and coalesce(a.valor_pago,0) > 0) then
      return new;  -- só o primeiro pagamento conta
    end if;
    select * into i from indicacoes where indicado = new.user_id and recompensado_em is null for update;
    if not found then return new; end if;
    if not exists (select 1 from assinaturas a where a.user_id = i.indicador and coalesce(a.valor_pago,0) > 0) then
      return new;  -- quem indicou nunca pagou: sem prêmio
    end if;
    select greatest(now(), coalesce(max(expira_em), now())) into venc
      from assinaturas where user_id = i.indicador and status = 'ativa' and plano <> 'free';
    insert into assinaturas(user_id, plano, status, expira_em, gateway, referencia)
      values (i.indicador, 'indicacao', 'ativa', coalesce(venc, now()) + interval '30 days', 'indicacao', new.user_id::text);
    update indicacoes set recompensado_em = now() where indicado = new.user_id;
  exception when others then
    raise warning 'premiar_indicacao falhou: %', sqlerrm;
  end;
  return new;
end $$;

drop trigger if exists premiar_indicacao on public.assinaturas;
create trigger premiar_indicacao after insert on public.assinaturas
  for each row execute function public.premiar_indicacao();
