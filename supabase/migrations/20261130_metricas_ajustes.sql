-- Ajustes no painel de métricas (admin_metricas), a partir da análise de 29/11/2026.
-- O que muda em relação à versão atual:
--  1) "Hoje", "últimos 14 dias" e "metas batidas" passam a usar o dia de Brasília (antes era o dia UTC:
--     das 21h à meia-noite o painel já contava como "amanhã" e mostrava "Ativos hoje 0").
--  2) Receita: usa o valor que a pessoa realmente pagou (valor_pago) e, quando falta, o preço do plano.
--     Antes o plano novo era contado a R$ 79,90 (o preço é R$ 89,90) e o mensal (R$ 19,90) não entrava.
--     Plano institucional continua fora da receita (valor não registrado).
--  3) "Questões mais erradas": exige pelo menos 3 alunos diferentes e devolve quantos alunos.
--     Antes 1 aluno repetindo a mesma questão 5 vezes já entrava na lista.
--  4) Funil 30 d: a questão da landing (lp-*) não conta como "respondeu", igual ao bloco de ativação.
--  5) Novos números: pagantes sem responder questão há 14 dias e pagantes que nunca responderam.
-- Nada é apagado. Só substitui a função (create or replace), mesmas permissões.

create or replace function public.admin_metricas()
returns json
language plpgsql
security definer
set search_path to 'public'
as $function$
declare r json;
        hoje date := (now() at time zone 'America/Sao_Paulo')::date;
begin
  perform admin_check();
  select json_build_object(
    'gerado_em', now(),
    -- usuários
    'usuarios_total',   (select count(*) from auth.users),
    'novos_7d',         (select count(*) from auth.users where created_at > now() - interval '7 days'),
    'novos_30d',        (select count(*) from auth.users where created_at > now() - interval '30 days'),
    'ativos_hoje',      (select count(distinct user_id) from respostas where (criado_em at time zone 'America/Sao_Paulo')::date = hoje),
    'ativos_7d',        (select count(distinct user_id) from respostas where criado_em > now() - interval '7 days'),
    'ativos_30d',       (select count(distinct user_id) from respostas where criado_em > now() - interval '30 days'),
    -- assinaturas
    'pagos_ativos',     (select count(distinct user_id) from assinaturas where status='ativa' and plano not in ('free','cortesia') and (expira_em is null or expira_em > now())),
    'cortesias_ativas', (select count(distinct user_id) from assinaturas where status='ativa' and plano='cortesia' and (expira_em is null or expira_em > now())),
    'pagos_30d',        (select count(*) from assinaturas where status='ativa' and plano not in ('free','cortesia') and coalesce(gateway,'') <> 'devolucao' and criado_em > now() - interval '30 days'),
    'expiram_30d',      (select count(distinct user_id) from assinaturas where status='ativa' and plano not in ('free','cortesia') and expira_em between now() and now() + interval '30 days'),
    -- ⚠️ Preços de reserva (quando valor_pago falta): mantenha iguais a PRECO_CFG no index.html e ao worker.js.
    'receita_ativa',    (select coalesce(sum(coalesce(a.valor_pago::numeric,
                                                 case when a.plano in ('semestral','semestral_bonus') then 49.90
                                                      when a.plano in ('novo','novo_bonus') then 89.90
                                                      when a.plano = 'mensal' then 19.90
                                                      else 0 end)),0)
                          from (select distinct on (user_id) user_id, plano, valor_pago from assinaturas
                                where status='ativa' and plano not in ('free','cortesia','institucional')
                                  and (expira_em is null or expira_em>now())
                                order by user_id, criado_em desc) a),
    'pagos_fundador',   (select count(*) from (select distinct on (user_id) user_id, plano from assinaturas
                          where status='ativa' and plano not in ('free','cortesia') and (expira_em is null or expira_em>now())
                          order by user_id, criado_em desc) a where a.plano in ('semestral','semestral_bonus')),
    'pagos_novo_preco', (select count(*) from (select distinct on (user_id) user_id, plano from assinaturas
                          where status='ativa' and plano not in ('free','cortesia') and (expira_em is null or expira_em>now())
                          order by user_id, criado_em desc) a where a.plano in ('novo','novo_bonus')),
    'pagos_outros',     (select count(*) from (select distinct on (user_id) user_id, plano from assinaturas
                          where status='ativa' and plano not in ('free','cortesia') and (expira_em is null or expira_em>now())
                          order by user_id, criado_em desc) a where a.plano not in ('semestral','semestral_bonus','novo','novo_bonus')),
    'pagos_parados_14d',(select count(*) from (select distinct user_id from assinaturas where status='ativa' and plano not in ('free','cortesia')
                          and (expira_em is null or expira_em>now())) p
                          where not exists (select 1 from respostas r where r.user_id=p.user_id and r.criado_em > now() - interval '14 days')),
    'pagos_nunca_resp', (select count(*) from (select distinct user_id from assinaturas where status='ativa' and plano not in ('free','cortesia')
                          and (expira_em is null or expira_em>now())) p
                          where not exists (select 1 from respostas r where r.user_id=p.user_id and r.questao_id not like 'lp-%')),
    'trials_ativas',    (select count(*) from auth.users u where not exists (select 1 from teste_gratis tg where tg.user_id=u.id and tg.iniciado_em <= now() - interval '24 hours')
                           and not exists (select 1 from assinaturas a where a.user_id=u.id and a.status='ativa' and a.plano<>'free' and (a.expira_em is null or a.expira_em>now()))),
    'free_sem_plano',   (select count(*) from auth.users u where exists (select 1 from teste_gratis tg where tg.user_id=u.id and tg.iniciado_em <= now() - interval '24 hours')
                           and not exists (select 1 from assinaturas a where a.user_id=u.id and a.status='ativa' and a.plano<>'free' and (a.expira_em is null or a.expira_em>now()))),
    -- uso
    'respostas_hoje',   (select count(*) from respostas where (criado_em at time zone 'America/Sao_Paulo')::date = hoje),
    'respostas_7d',     (select count(*) from respostas where criado_em > now() - interval '7 days'),
    'respostas_30d',    (select count(*) from respostas where criado_em > now() - interval '30 days'),
    'respostas_total',  (select count(*) from respostas),
    'acuracia_30d',     (select round(100.0*sum(case when acertou then 1 else 0 end)/nullif(count(*),0),1) from respostas where criado_em > now() - interval '30 days'),
    'metas_batidas_7d', (select count(*) from meta_dias where dia > hoje - 7),
    'por_area_30d',     (select coalesce(json_agg(json_build_object('area',area,'n',n,'acuracia',ac) order by area),'[]'::json) from (
                           select area, count(*) n, round(100.0*sum(case when acertou then 1 else 0 end)/count(*),1) ac
                           from respostas where criado_em > now() - interval '30 days' group by area) x),
    'mais_erradas',     (select coalesce(json_agg(json_build_object('questao_id',questao_id,'tema',tema,'area',area,'n',n,'alunos',al,'erro',erro) order by erro desc, n desc),'[]'::json) from (
                           select r.questao_id, max(r.tema) tema, max(r.area) area, count(*) n, count(distinct r.user_id) al,
                                  round(100.0*sum(case when r.acertou then 0 else 1 end)/count(*),0) erro
                           from respostas r where r.criado_em > now() - interval '90 days'
                           group by r.questao_id having count(*) >= 5 and count(distinct r.user_id) >= 3
                           order by erro desc, n desc limit 10) y),
    'por_dia_14d',      (select coalesce(json_agg(json_build_object('dia',d,'respostas',n,'alunos',a) order by d),'[]'::json) from (
                           select (criado_em at time zone 'America/Sao_Paulo')::date d, count(*) n, count(distinct user_id) a
                           from respostas where criado_em > now() - interval '14 days' group by 1) z),
    -- pesquisa de adesão
    'pesquisa_intencao',(select coalesce(json_agg(json_build_object('intencao',intencao,'n',n)),'[]'::json) from (
                           select intencao, count(*) n from pesquisas group by 1) p),
    'pesquisa_motivos', (select coalesce(json_agg(json_build_object('intencao',intencao,'motivo',motivo,'n',n) order by n desc),'[]'::json) from (
                           select intencao, unnest(motivos) motivo, count(*) n from pesquisas group by 1,2 order by 3 desc limit 20) m),
    -- ativação por semana de cadastro
    'ativacao_semanas', (select coalesce(json_agg(json_build_object('semana',semana,'cadastros',cad,'q1',q1,'q5',q5) order by semana desc),'[]'::json) from (
                           select (date_trunc('week', u.created_at at time zone 'America/Sao_Paulo'))::date semana, count(*) cad,
                                  count(*) filter (where x.n >= 1) q1, count(*) filter (where x.n >= 5) q5
                           from auth.users u
                           left join lateral (select count(*) n from respostas r where r.user_id = u.id and r.questao_id not like 'lp-%') x on true
                           where u.created_at > now() - interval '8 weeks'
                           group by 1) w),
    -- funil dos cadastros dos últimos 30 dias (sem a questão da landing)
    'funil_30d',        (select json_build_object(
                           'cadastrados', count(*),
                           'responderam_1', count(*) filter (where q >= 1),
                           'responderam_10', count(*) filter (where q >= 10),
                           'voltaram_dia2', count(*) filter (where dias >= 2),
                           'pagaram', count(*) filter (where pago)
                         ) from (
                           select u.id,
                             (select count(*) from respostas r where r.user_id=u.id and r.questao_id not like 'lp-%') q,
                             (select count(distinct (criado_em at time zone 'America/Sao_Paulo')::date) from respostas r where r.user_id=u.id and r.questao_id not like 'lp-%') dias,
                             exists(select 1 from assinaturas a where a.user_id=u.id and a.status='ativa' and a.plano not in ('free','cortesia')) pago
                           from auth.users u where u.created_at > now() - interval '30 days') f)
  ) into r;
  return r;
end $function$;
