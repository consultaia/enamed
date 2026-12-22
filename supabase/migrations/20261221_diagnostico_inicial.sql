-- Ativação do teste grátis: diagnóstico de 10 questões logo após o cadastro.
-- 1) diagnostico_inicial: guarda o resultado (acerto e as 3 áreas mais fracas)
--    para o app mostrar em qualquer aparelho e para o aviso de fim de teste.
-- 2) avisos_pendentes ganha o aviso 'diagnostico_pendente': conta criada há 2 h
--    ou mais (até 48 h), nenhuma questão respondida, aceitou notificações.
-- Sem custo novo: usa o mesmo web push e o mesmo agendador de hora em hora.

create table if not exists public.diagnostico_inicial (
  user_id       uuid primary key references auth.users(id) on delete cascade,
  acerto_pct    int  not null check (acerto_pct between 0 and 100),
  acertos       int  not null check (acertos >= 0),
  total         int  not null check (total > 0),
  areas_fracas  text[] not null default '{}',
  feito_em      timestamptz not null default now()
);
alter table public.diagnostico_inicial enable row level security;
drop policy if exists diag_ini_le_proprio on public.diagnostico_inicial;
create policy diag_ini_le_proprio on public.diagnostico_inicial for select to authenticated
  using (user_id = auth.uid());
drop policy if exists diag_ini_insere_proprio on public.diagnostico_inicial;
create policy diag_ini_insere_proprio on public.diagnostico_inicial for insert to authenticated
  with check (user_id = auth.uid());
drop policy if exists diag_ini_atualiza_proprio on public.diagnostico_inicial;
create policy diag_ini_atualiza_proprio on public.diagnostico_inicial for update to authenticated
  using (user_id = auth.uid()) with check (user_id = auth.uid());

create or replace function public.avisos_pendentes()
returns table (user_id uuid, tipo text, endpoint text, p256dh text, auth text)
language sql stable security definer set search_path = public as $$
  with pagante as (
    select distinct a.user_id from assinaturas a
    where a.status = 'ativa' and a.plano <> 'free' and (a.expira_em is null or a.expira_em > now())
  ),
  alvo as (
    select t.user_id, 'teste_acabando'::text tipo from teste_gratis t
    where t.iniciado_em between now() - interval '24 hours' and now() - interval '20 hours'
    union all
    select t.user_id, 'teste_acabou' from teste_gratis t
    where t.iniciado_em between now() - interval '72 hours' and now() - interval '48 hours'
    union all
    select distinct c.user_id, 'checkout_abandonado' from checkout_aberto c
    where c.criado_em between now() - interval '26 hours' and now() - interval '2 hours'
    union all
    -- criou a conta e não respondeu nenhuma questão (o teste só começa na 1ª resposta)
    select u.id, 'diagnostico_pendente' from auth.users u
    where u.created_at between now() - interval '48 hours' and now() - interval '2 hours'
      and not exists (select 1 from teste_gratis t where t.user_id = u.id)
  )
  select al.user_id, al.tipo, p.endpoint, p.p256dh, p.auth
  from alvo al
  join push_inscricoes p on p.user_id = al.user_id
  where al.user_id not in (select user_id from pagante)
    and not exists (
      select 1 from avisos_enviados e
      where e.user_id = al.user_id and e.tipo = al.tipo
        and (al.tipo <> 'checkout_abandonado' or e.enviado_em > now() - interval '7 days')
    );
$$;
revoke all on function public.avisos_pendentes() from public, anon, authenticated;
grant execute on function public.avisos_pendentes() to service_role;
