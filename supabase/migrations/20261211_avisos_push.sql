-- Avisos automáticos por notificação (web push), sem custo de terceiros.
-- 1) teste_acabando: 4 h antes do fim do teste grátis de 24 h.
-- 2) checkout_abandonado: abriu a tela de pagamento e não pagou em 2 h.
-- 3) teste_acabou: 1 dia depois do fim do teste, sem assinatura.
-- Só recebe quem aceitou o aviso no app. Cada aviso vai no máximo uma vez
-- por pessoa (o de checkout, no máximo uma vez a cada 7 dias).
-- As chaves VAPID e o segredo do agendador são gerados no próprio banco ou
-- pela função; nenhuma chave aparece neste arquivo.

-- Inscrições de notificação (uma por aparelho)
create table if not exists public.push_inscricoes (
  endpoint   text primary key,
  user_id    uuid not null references auth.users(id) on delete cascade,
  p256dh     text not null,
  auth       text not null,
  criado_em  timestamptz not null default now()
);
create index if not exists push_inscricoes_user on public.push_inscricoes(user_id);
alter table public.push_inscricoes enable row level security;
create policy push_insere_proprio on public.push_inscricoes for insert to authenticated
  with check (user_id = auth.uid());
create policy push_le_proprio on public.push_inscricoes for select to authenticated
  using (user_id = auth.uid());
create policy push_apaga_proprio on public.push_inscricoes for delete to authenticated
  using (user_id = auth.uid());

-- Quem abriu a tela de pagamento
create table if not exists public.checkout_aberto (
  id         bigint generated always as identity primary key,
  user_id    uuid not null references auth.users(id) on delete cascade,
  criado_em  timestamptz not null default now()
);
create index if not exists checkout_aberto_user on public.checkout_aberto(user_id, criado_em desc);
alter table public.checkout_aberto enable row level security;
create policy checkout_insere_proprio on public.checkout_aberto for insert to authenticated
  with check (user_id = auth.uid());

-- Registro do que já foi enviado (evita repetir)
create table if not exists public.avisos_enviados (
  id         bigint generated always as identity primary key,
  user_id    uuid not null references auth.users(id) on delete cascade,
  tipo       text not null,
  enviado_em timestamptz not null default now(),
  aparelhos  int not null default 0
);
create index if not exists avisos_enviados_user on public.avisos_enviados(user_id, tipo, enviado_em desc);
alter table public.avisos_enviados enable row level security;  -- sem policies: só a função (service role) acessa

-- Configuração privada: chaves VAPID (geradas pela função na 1ª execução) e segredo do agendador
create table if not exists public.push_config (
  id                 int primary key default 1 check (id = 1),
  vapid_publica      text,
  vapid_privada_jwk  jsonb,
  segredo_cron       text not null default encode(extensions.gen_random_bytes(24), 'hex')
);
insert into public.push_config (id) values (1) on conflict (id) do nothing;
alter table public.push_config enable row level security;  -- sem policies: ninguém de fora lê

-- Quem deve receber cada aviso agora (só a service role executa)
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

-- Agendador: chama a função de avisos de hora em hora (minuto 7)
select cron.schedule(
  'avisos-push',
  '7 * * * *',
  $cron$
  select net.http_post(
    url := 'https://jtkkqmqlydqenxwnttyi.supabase.co/functions/v1/avisos',
    headers := jsonb_build_object('Content-Type', 'application/json',
                                  'x-cron', (select segredo_cron from public.push_config where id = 1)),
    body := '{}'::jsonb,
    timeout_milliseconds := 30000
  );
  $cron$
);
