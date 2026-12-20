-- Plano decidido pela oferta, não pelo preço (preços subiram em 19/12/2026 e há cupom TURMA2027 de 50%).
CREATE OR REPLACE FUNCTION public.hotmart_processar(p jsonb)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  ev    text := upper(coalesce(p->>'event', ''));
  tx    text := nullif(p #>> '{data,purchase,transaction}', '');
  mail  text := lower(trim(coalesce(p #>> '{data,buyer,email}', '')));
  val   numeric := nullif(p #>> '{data,purchase,price,value}', '')::numeric;
  prod  text := p #>> '{data,product,id}';
  uid   uuid;
  venc  timestamptz;
  res   text;
  -- Plano pelo código da oferta (preço muda com cupom e aumento). 869k0lrs = Anual (12 meses).
  ofc   text := nullif(p #>> '{data,purchase,offer,code}', '');
  anual boolean := case
                     when ofc is not null then ofc = '869k0lrs'
                     else coalesce(val, 0) >= 240 or coalesce(val, 0) between 120 and 170
                   end;
  dur   interval := case when anual then interval '365 days' else interval '212 days' end;
  pln   text := case when anual then 'anual' else 'novo_bonus' end;
  ant   record;
begin
  if tx is null or mail = '' then
    res := 'ignorado_sem_dados';
  elsif ev = 'PURCHASE_APPROVED' then
    if exists (select 1 from assinaturas where gateway = 'hotmart' and payment_id = tx)
       or exists (select 1 from hotmart_eventos where transacao = tx and resultado in ('liberado_conta','liberado_pendente')) then
      res := 'duplicado';
    else
      venc := now() + dur;
      select id into uid from auth.users where lower(email) = mail limit 1;
      if uid is not null then
        -- soma ao acesso pago que já existir
        select greatest(venc, coalesce(max(expira_em) + dur, venc)) into venc
          from assinaturas
         where user_id = uid and status = 'ativa' and plano <> 'free' and expira_em > now();
        insert into assinaturas (user_id, plano, status, expira_em, gateway, payment_id, valor_pago, referencia)
        values (uid, pln, 'ativa', venc, 'hotmart', tx, val, 'hotmart');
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
  elsif ev in ('PURCHASE_REFUNDED', 'PURCHASE_CHARGEBACK', 'PURCHASE_CANCELED', 'PURCHASE_PROTEST') then
    select * into ant from hotmart_eventos
     where transacao = tx and resultado in ('liberado_conta','liberado_pendente')
     order by id desc limit 1;
    if not found then
      res := 'cancelamento_sem_compra';
    else
      update assinaturas set status = 'cancelada', expira_em = now()
       where gateway = 'hotmart' and payment_id = tx;
      -- compra que entrou como pendente e virou cortesia no cadastro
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

  insert into hotmart_eventos (evento, transacao, email, valor, produto_id, resultado, expira_em, payload)
  values (ev, tx, nullif(mail, ''), val, prod, res, venc, p);
  return res;
end $function$;

CREATE OR REPLACE FUNCTION public.kiwify_processar(p jsonb)
 RETURNS text
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
  -- Plano pelo nome da oferta; valor só se o nome não vier (preço muda com cupom e aumento).
  anual := case
             when oferta <> '' then oferta like '%anual%' or oferta like '%12 meses%'
             else coalesce(val, 0) >= 240 or coalesce(val, 0) between 120 and 170
           end;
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
