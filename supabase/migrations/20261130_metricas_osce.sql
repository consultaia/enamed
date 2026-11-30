-- Métricas da Estação OSCE para o painel do admin.
-- Lê só a tabela public.funil (eventos que o app já grava; sem dados pessoais além do id anônimo do aparelho).
-- Eventos usados (extra = campos separados por "|"):
--   osce_aberta      extra = id_estacao|area
--   osce_modo        extra = modo|id_estacao        (ao_vivo, voz_aparelho, voz_aparelho_gravacao, texto)
--   osce_vivo_ok     extra = id_estacao
--   osce_vivo_falha  extra = motivo|id_estacao|mensagem  (credito, limite_google, limite_aluno, conexao, microfone_negado, outro)
--   osce_transcricao extra = id_estacao              (microfone por gravação + transcrição no worker)
--   osce_concluida   extra = nota_pct|id_estacao
-- Função nova e separada: não altera admin_metricas(). Só administradores (admin_check).

create or replace function public.admin_metricas_osce()
returns json
language plpgsql
security definer
set search_path to 'public'
as $function$
declare r json;
begin
  perform admin_check();
  select json_build_object(
    'gerado_em', now(),
    'periodos', (
      select coalesce(json_agg(json_build_object(
               'dias', x.dias, 'abertas', x.abertas, 'concluidas', x.concluidas, 'aparelhos', x.aparelhos,
               'nota_media', x.nota_media, 'vivo_ok', x.vivo_ok, 'vivo_falha', x.vivo_falha, 'transcricoes', x.transcricoes)
             order by x.dias), '[]'::json)
      from (
        select d.dias,
          count(f.id) filter (where f.evento = 'osce_aberta')                         as abertas,
          count(f.id) filter (where f.evento = 'osce_concluida')                      as concluidas,
          count(distinct f.sessao) filter (where f.evento = 'osce_aberta')            as aparelhos,
          round(avg(case when split_part(f.extra, '|', 1) ~ '^[0-9]+(\.[0-9]+)?$'
                         then split_part(f.extra, '|', 1)::numeric end)
                filter (where f.evento = 'osce_concluida'), 1)                        as nota_media,
          count(f.id) filter (where f.evento = 'osce_vivo_ok')                        as vivo_ok,
          count(f.id) filter (where f.evento = 'osce_vivo_falha')                     as vivo_falha,
          count(f.id) filter (where f.evento = 'osce_transcricao')                    as transcricoes
        from (values (7), (30)) as d(dias)
        left join funil f
          on f.criado_em > now() - make_interval(days => d.dias)
         and f.evento like 'osce\_%'
        group by d.dias
      ) x
    ),
    'modos_30d', (
      select coalesce(json_agg(json_build_object('modo', modo, 'n', n) order by n desc), '[]'::json)
      from (select split_part(extra, '|', 1) as modo, count(*) as n
            from funil where evento = 'osce_modo' and criado_em > now() - interval '30 days'
            group by 1) m
    ),
    'falhas_vivo_30d', (
      select coalesce(json_agg(json_build_object('motivo', motivo, 'n', n) order by n desc), '[]'::json)
      from (select split_part(extra, '|', 1) as motivo, count(*) as n
            from funil where evento = 'osce_vivo_falha' and criado_em > now() - interval '30 days'
            group by 1) fv
    ),
    'top_estacoes_30d', (
      select coalesce(json_agg(json_build_object('estacao', estacao, 'abertas', n, 'aparelhos', a) order by n desc), '[]'::json)
      from (select split_part(extra, '|', 1) as estacao, count(*) as n, count(distinct sessao) as a
            from funil where evento = 'osce_aberta' and criado_em > now() - interval '30 days'
            group by 1 order by 2 desc limit 10) t
    ),
    'por_dia_14d', (
      select coalesce(json_agg(json_build_object('dia', dia, 'abertas', abertas, 'vivo_ok', vivo_ok, 'vivo_falha', vivo_falha) order by dia), '[]'::json)
      from (select (criado_em at time zone 'America/Sao_Paulo')::date as dia,
                   count(*) filter (where evento = 'osce_aberta')     as abertas,
                   count(*) filter (where evento = 'osce_vivo_ok')    as vivo_ok,
                   count(*) filter (where evento = 'osce_vivo_falha') as vivo_falha
            from funil where evento like 'osce\_%' and criado_em > now() - interval '14 days'
            group by 1) z
    )
  ) into r;
  return r;
end $function$;

revoke all on function public.admin_metricas_osce() from public, anon;
grant execute on function public.admin_metricas_osce() to authenticated, service_role;
