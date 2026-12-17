-- Kiwify: registra eventos e libera/corta acesso (mesma regra da Hotmart).
-- R$ 89,90 -> novo_bonus (212 dias); R$ 149,90 -> anual (365 dias).

create table if not exists public.kiwify_eventos (
  id          bigserial primary key,
  recebido_em timestamptz not null default now(),
  evento      text,
  pedido      text,
  email       text,
  valor       numeric,
  produto_id  text,
  resultado   text,
  expira_em   timestamptz,
  payload     jsonb
);
alter table public.kiwify_eventos enable row level security;
revoke all on public.kiwify_eventos from anon, authenticated;

create or replace function public.kiwify_processar(p jsonb)
returns text
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  ev    text := lower(coalesce(nullif(p->>'webhook_event_type', ''), p->>'order_status', ''));
  tx    text := nullif(coalesce(p->>'order_id', p->>'order_ref'), '');
  mail  text := lower(trim(coalesce(p #>> '{Customer,email}', p #>> '{customer,email}', '')));
  prod  text := coalesce(p #>> '{Product,product_id}', p #>> '{product,id}');
  bruto numeric := nullif(regexp_replace(coalesce(
                     p #>> '{Commissions,product_base_price}',
                     p #>> '{Commissions,charge_amount}', ''), '[^0-9.]', '', 'g'), '')::numeric;
  val   numeric;
  oferta text := lower(coalesce(p #>> '{Product,product_offer_name}', p #>> '{Product,offer_name}',
                                p #>> '{offer,name}', p #>> '{Subscription,plan,name}', ''));
  anual boolean;
  dur   interval;
  pln   text;
  uid   uuid;
  venc  timestamptz;
  res   text;
  ant   record;
begin
  -- Kiwify manda valores em centavos (8990); aceita também reais (89.90)
  val := case when bruto is null then null when bruto > 1000 then bruto / 100 else bruto end;
  anual := oferta like '%anual%' or coalesce(val, 0) >= 120;
  dur := case when anual then interval '365 days' else interval '212 days' end;
  pln := case when anual then 'anual' else 'novo_bonus' end;

  if tx is null or mail = '' then
    res := 'ignorado_sem_dados';
  elsif ev in ('order_approved', 'paid', 'approved') then
    if exists (select 1 from assinaturas where gateway = 'kiwify' and payment_id = tx)
       or exists (select 1 from kiwify_eventos where pedido = tx and resultado in ('liberado_conta','liberado_pendente')) then
      res := 'duplicado';
    else
      venc := now() + dur;
      select id into uid from auth.users where lower(email) = mail limit 1;
      if uid is not null then
        select greatest(venc, coalesce(max(expira_em) + dur, venc)) into venc
          from assinaturas
         where user_id = uid and status = 'ativa' and plano <> 'free' and expira_em > now();
        insert into assinaturas (user_id, plano, status, expira_em, gateway, payment_id, valor_pago, referencia)
        values (uid, pln, 'ativa', venc, 'kiwify', tx, val, 'kiwify');
        res := 'liberado_conta';
      else
        insert into cortesias_pendentes (email, expira_em)
        values (mail, venc)
        on conflict (email) do update
          set expira_em = greatest(cortesias_pendentes.expira_em, excluded.expira_em),
              aplicada_em = null;
        res := 'liberado_pendente';
      end if;
    end if;
  elsif ev in ('order_refunded', 'refunded', 'chargeback', 'chargedback') then
    select * into ant from kiwify_eventos
     where pedido = tx and resultado in ('liberado_conta','liberado_pendente')
     order by id desc limit 1;
    if not found then
      res := 'cancelamento_sem_compra';
    else
      update assinaturas set status = 'cancelada', expira_em = now()
       where gateway = 'kiwify' and payment_id = tx;
      update assinaturas a set status = 'cancelada', expira_em = now()
        from auth.users u
       where a.user_id = u.id and lower(u.email) = mail
         and a.plano = 'cortesia' and a.expira_em = ant.expira_em;
      delete from cortesias_pendentes
       where lower(email) = mail and aplicada_em is null and expira_em = ant.expira_em;
      res := 'acesso_cortado';
    end if;
  else
    res := 'evento_ignorado';
  end if;

  insert into kiwify_eventos (evento, pedido, email, valor, produto_id, resultado, expira_em, payload)
  values (ev, tx, nullif(mail, ''), val, prod, res, venc, p);
  return res;
end $function$;

revoke all on function public.kiwify_processar(jsonb) from public, anon, authenticated;
grant execute on function public.kiwify_processar(jsonb) to service_role;
