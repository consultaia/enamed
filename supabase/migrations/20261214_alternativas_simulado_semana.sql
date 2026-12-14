-- 14/12/2026
-- 1) Porcentagem de alunos por alternativa: a resposta passa a guardar a letra marcada.
-- 2) Simulado da semana: mesmas 30 questões para todos (segunda a domingo, horário de Brasília),
--    corrigido no servidor, com ranking. Cada aluno escolhe se aparece com nome ou fica anônimo.

alter table public.respostas add column if not exists alternativa smallint;

/* Quantos alunos marcaram cada alternativa da questão. Só devolve com 5+ respostas,
   para a porcentagem não ser de 1 ou 2 pessoas. Não expõe quem respondeu. */
create or replace function public.stats_alternativas(p_questao text)
returns table(alternativa smallint, n bigint)
language sql stable security definer set search_path = public as $$
  with r as (
    select r.alternativa from respostas r
    where r.questao_id = p_questao and r.alternativa is not null
  )
  select r.alternativa, count(*)::bigint from r
  where (select count(*) from r) >= 5
  group by r.alternativa;
$$;
revoke all on function public.stats_alternativas(text) from public, anon;
grant execute on function public.stats_alternativas(text) to authenticated;

/* Segunda-feira da semana atual em Brasília */
create or replace function public.semana_atual()
returns date language sql stable set search_path = public as $$
  select date_trunc('week', (now() at time zone 'America/Sao_Paulo'))::date;
$$;

/* 30 questões da semana: 6 por área, só de provas oficiais identificadas (etiqueta com ano),
   com gabarito, sem imagem. A escolha depende só da semana: igual para todo mundo. */
create or replace function public.simulado_semana_ids(p_semana date default null)
returns table(id text, area text)
language sql stable security definer set search_path = public as $$
  with s as (select coalesce(p_semana, semana_atual()) d),
  elig as (
    select q.id, q.area,
      row_number() over (partition by q.area order by md5(q.id || (select d from s)::text)) rn
    from questoes q
    where q.organizacao_id is null and q.correta >= 0 and q.imagem is null
      and jsonb_array_length(q.alternativas) between 4 and 5
      and q.comentario is not null and length(q.comentario) > 40
      and exists (select 1 from unnest(q.transv) t where t ~ '_[0-9]{4}')
  )
  select id, area from elig where rn <= 6 order by md5(id || (select d from s)::text);
$$;
revoke all on function public.simulado_semana_ids(date) from public, anon;
grant execute on function public.simulado_semana_ids(date) to authenticated;

create table if not exists public.simulado_semana_resultados (
  user_id uuid not null references auth.users(id) on delete cascade,
  semana date not null,
  acertos integer not null,
  total integer not null,
  segundos integer not null default 0,
  publico boolean not null default false,
  apelido text,
  criado_em timestamptz not null default now(),
  primary key (user_id, semana)
);
alter table public.simulado_semana_resultados enable row level security;
drop policy if exists "ver o proprio resultado" on public.simulado_semana_resultados;
create policy "ver o proprio resultado" on public.simulado_semana_resultados
  for select to authenticated using (user_id = auth.uid());
-- sem policy de insert/update: só pelas funções abaixo (nota corrigida no servidor)

/* Envia o simulado: corrige no servidor. Vale só a 1ª tentativa da semana (refazer não muda a nota). */
create or replace function public.enviar_simulado_semana(p_resp jsonb, p_segundos integer, p_publico boolean, p_apelido text)
returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_uid uuid := auth.uid();
  v_sem date := semana_atual();
  v_ac int; v_tot int; v_ja simulado_semana_resultados;
  v_ap text := nullif(left(btrim(regexp_replace(coalesce(p_apelido,''), '\s+', ' ', 'g')), 30), '');
begin
  if v_uid is null then raise exception 'sem login'; end if;
  select * into v_ja from simulado_semana_resultados where user_id = v_uid and semana = v_sem;
  if found then
    return jsonb_build_object('ok', true, 'repetido', true, 'acertos', v_ja.acertos, 'total', v_ja.total);
  end if;
  select count(*), count(*) filter (where (p_resp ->> s.id) is not null and (p_resp ->> s.id)::int = q.correta)
    into v_tot, v_ac
  from simulado_semana_ids(v_sem) s join questoes q on q.id = s.id;
  insert into simulado_semana_resultados(user_id, semana, acertos, total, segundos, publico, apelido)
  values (v_uid, v_sem, v_ac, v_tot, greatest(0, least(coalesce(p_segundos,0), 86400)), coalesce(p_publico,false), v_ap);
  return jsonb_build_object('ok', true, 'repetido', false, 'acertos', v_ac, 'total', v_tot);
end $$;
revoke all on function public.enviar_simulado_semana(jsonb, integer, boolean, text) from public, anon;
grant execute on function public.enviar_simulado_semana(jsonb, integer, boolean, text) to authenticated;

/* Muda a visibilidade no ranking depois de enviar */
create or replace function public.visibilidade_simulado_semana(p_publico boolean, p_apelido text)
returns void language sql security definer set search_path = public as $$
  update simulado_semana_resultados
     set publico = coalesce(p_publico,false),
         apelido = coalesce(nullif(left(btrim(regexp_replace(coalesce(p_apelido,''), '\s+', ' ', 'g')), 30), ''), apelido)
   where user_id = auth.uid() and semana = semana_atual();
$$;
revoke all on function public.visibilidade_simulado_semana(boolean, text) from public, anon;
grant execute on function public.visibilidade_simulado_semana(boolean, text) to authenticated;

/* Ranking: posição de todos (por acertos, depois menor tempo). Nome só de quem escolheu aparecer;
   os outros viram "Anônimo". O próprio aluno sempre vê a sua linha marcada. */
create or replace function public.ranking_simulado_semana(p_semana date default null)
returns table(posicao bigint, nome text, acertos integer, total integer, segundos integer, eu boolean, participantes bigint)
language sql stable security definer set search_path = public as $$
  with r as (
    select s.*, rank() over (order by s.acertos desc, s.segundos asc) pos, count(*) over () qtd
    from simulado_semana_resultados s
    where s.semana = coalesce(p_semana, semana_atual())
  )
  select pos, case when publico then coalesce(apelido, 'Aluno') else 'Anônimo' end,
         acertos, total, segundos, user_id = auth.uid(), qtd
  from r
  where pos <= 50 or user_id = auth.uid()
  order by pos, segundos;
$$;
revoke all on function public.ranking_simulado_semana(date) from public, anon;
grant execute on function public.ranking_simulado_semana(date) to authenticated;
