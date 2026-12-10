-- Retrospectiva do Turno 1 para todos que correram (seção 69, decisão do Vitor em 05/11): de
-- presente no primeiro turno, o plano Piloto também vê a dele; nos próximos turnos volta a ser
-- do Piloto Plus para cima. Parâmetro `retrospectiva_todos_turno` (o turno aberto a todos os
-- planos; 0 = nenhum) e a retrospectiva ligada (`modulo_retrospectiva` = 1).

insert into parametros (chave, valor, descricao) values
  ('retrospectiva_todos_turno', 1, 'Retrospectiva (seção 69): turno aberto a todos os planos, inclusive o Piloto (0 = nenhum; os outros turnos só do Plus para cima)')
on conflict (chave) do update set valor = excluded.valor, descricao = excluded.descricao;

-- Só a condição do plano muda; o resto da função fica como está.
do $$
declare
  v_def  text := pg_get_functiondef('retrospectiva(integer, uuid)'::regprocedure);
  v_novo text;
begin
  v_novo := replace(v_def,
    $a$if not v_admin and param('modulo_planos') >= 1 and plano_vigente(v_eu) = 'piloto' then$a$,
    $b$if not v_admin and param('modulo_planos') >= 1 and plano_vigente(v_eu) = 'piloto'
     and coalesce(param('retrospectiva_todos_turno'), 0)::integer <> v_turno then$b$);
  if v_novo = v_def then
    raise exception 'retrospectiva(): condição do plano não encontrada';
  end if;
  execute v_novo;
end
$$;

revoke execute on function retrospectiva(integer, uuid) from public, anon;
grant  execute on function retrospectiva(integer, uuid) to authenticated;

update parametros set valor = 1 where chave = 'modulo_retrospectiva';
