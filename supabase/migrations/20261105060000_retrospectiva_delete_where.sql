-- Correção da retrospectiva (05/11): pelo site dava "DELETE requires a WHERE clause". O Supabase
-- liga o pg_safeupdate nas chamadas do PostgREST, que recusa delete sem where, e a função limpava
-- as tabelas temporárias com `delete from rt_base;` e `delete from rt_larg;`. Pelo `db query` a
-- proteção não vale, por isso o teste passou. Agora `where true`; o resto da função fica igual.

do $$
declare
  v_def  text := pg_get_functiondef('retrospectiva(integer, uuid)'::regprocedure);
  v_novo text;
begin
  v_novo := replace(replace(v_def,
    'delete from rt_base;', 'delete from rt_base where true;'),
    'delete from rt_larg;', 'delete from rt_larg where true;');
  if v_novo = v_def or v_novo ~ 'delete from rt_\w+;' then
    raise exception 'retrospectiva(): deletes não encontrados';
  end if;
  execute v_novo;
end
$$;

revoke execute on function retrospectiva(integer, uuid) from public, anon;
grant  execute on function retrospectiva(integer, uuid) to authenticated;
