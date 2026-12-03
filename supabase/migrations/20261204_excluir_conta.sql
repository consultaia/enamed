-- Exclusão de conta pelo próprio aluno (exigência do Google Play e da Apple; LGPD, art. 18, VI).
-- O login (auth.users) é compartilhado com outros produtos neste mesmo projeto (tabelas ritmo_*, precep_* e o schema coordenador).
-- Por isso a função:
--   1) apaga TODOS os dados do Preceptor da pessoa (lista explícita abaixo);
--   2) apaga o login SOMENTE se a pessoa não tiver dados em nenhum outro produto;
--      caso contrário, mantém o login (sem nenhum dado do Preceptor) e avisa.
-- Registros de pagamento (public.assinaturas): são apagados junto, como os demais dados.
--   Os comprovantes fiscais continuam no meio de pagamento (Mercado Pago), que é onde a obrigação legal de guarda se cumpre.
--   Se preferir manter uma cópia anonimizada para controle financeiro, ajuste antes de aplicar.
-- Só a própria pessoa logada pode executar (usa auth.uid()); anon não executa.

create or replace function public.excluir_minha_conta()
returns json
language plpgsql
security definer
set search_path to 'public'
as $function$
declare
  u uuid := auth.uid();
  outros int := 0;
begin
  if u is null then
    raise exception 'não autenticado';
  end if;

  -- 1) dados do Preceptor
  delete from public.respostas            where user_id = u;
  delete from public.srs                  where user_id = u;
  delete from public.caderno_erros        where user_id = u;
  delete from public.questoes_marcadas    where user_id = u;
  delete from public.dominio              where user_id = u;
  delete from public.flashcard_progresso  where user_id = u;
  delete from public.flashcard_streak     where user_id = u;
  delete from public.meta_diaria          where user_id = u;
  delete from public.meta_dias            where user_id = u;
  delete from public.streak               where user_id = u;
  delete from public.dias_guardados       where user_id = u;
  delete from public.pesquisas            where user_id = u;
  delete from public.suporte              where user_id = u;
  delete from public.teste_gratis         where user_id = u;
  delete from public.turma_alunos         where user_id = u;
  delete from public.assinaturas          where user_id = u;

  -- 2) a pessoa usa outro produto com o mesmo login?
  select
      (select count(*) from public.ritmo_estado        where user_id = u)
    + (select count(*) from public.ritmo_assinaturas   where user_id = u)
    + (select count(*) from public.ritmo_grupo_membros where user_id = u)
    + (select count(*) from public.precep_perfis       where user_id = u)
    + (select count(*) from public.precep_membros      where user_id = u)
    + (select count(*) from public.org_coordenadores   where user_id = u)
    + (select count(*) from coordenador.estados        where user_id = u)
    + (select count(*) from coordenador.assinaturas    where user_id = u)
  into outros;

  if outros = 0 then
    -- tabelas sem ON DELETE CASCADE que poderiam travar a exclusão do login
    delete from public.ritmo_trials            where user_id = u;
    delete from public.precep_tentativas_pasta where user_id = u;
    delete from auth.users where id = u;
    return json_build_object('ok', true, 'login_excluido', true);
  end if;

  return json_build_object('ok', true, 'login_excluido', false);
end
$function$;

revoke all on function public.excluir_minha_conta() from public, anon;
grant execute on function public.excluir_minha_conta() to authenticated;
