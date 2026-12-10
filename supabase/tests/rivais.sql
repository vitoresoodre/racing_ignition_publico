-- Teste dos rivais e do arquétipo (seção 70). Usa os dados reais, só lendo, e termina com erro
-- "OK: rivais passou", que desfaz o que mudou (parâmetros e planos).
do $$
declare
  v_admin uuid := (select id from piloto where papel = 'administrador' order by criado_em limit 1);
  v_alvo  uuid;
  v_outro uuid;
  j jsonb; k jsonb; a jsonb;
  v_n int; v_eu int; v_ele int;
  v_erro text;
begin
  select b.piloto_id into v_alvo from estatisticas_turno_base(1) b join piloto p on p.id = b.piloto_id
  where p.papel <> 'administrador' and b.corridas >= 5 order by b.corridas desc limit 1;

  -- 1. Administrador vê a de outro piloto; o placar bate dos dois lados e com as corridas juntos.
  perform set_config('request.jwt.claims', json_build_object('sub', v_admin, 'role', 'authenticated')::text, true);
  j := rivais(null, v_alvo);
  if (j ->> 'bloqueado')::boolean or jsonb_array_length(j -> 'lista') = 0 then raise exception 'FALHA: lista vazia'; end if;
  v_outro := (j -> 'lista' -> 0 ->> 'piloto_id')::uuid;
  v_n := (j -> 'lista' -> 0 ->> 'n')::int; v_eu := (j -> 'lista' -> 0 ->> 'eu')::int; v_ele := (j -> 'lista' -> 0 ->> 'ele')::int;
  k := rivais(null, v_outro);
  select (x ->> 'eu')::int, (x ->> 'ele')::int into v_ele, v_eu
  from jsonb_array_elements(k -> 'lista') x where (x ->> 'piloto_id')::uuid = v_alvo;
  if v_eu <> (j -> 'lista' -> 0 ->> 'eu')::int or v_ele <> (j -> 'lista' -> 0 ->> 'ele')::int then
    raise exception 'FALHA: placar diferente dos dois lados';
  end if;
  if jsonb_array_length(duelos_com(v_outro, null, v_alvo) -> 'corridas') <> v_n then raise exception 'FALHA: corridas juntos'; end if;
  if (j -> 'rival') is null then raise exception 'FALHA: sem rival'; end if;

  -- 2. Arquétipo aberto a todos, com os números do turno.
  a := arquetipo(v_alvo);
  if (a ->> 'corridas')::int < 1 or a -> 'pct' is null then raise exception 'FALHA: arquétipo (%)', a; end if;

  -- 3. Piloto: módulo desligado não abre; ligado, plano Piloto só o convite; Plus vê; pedir outro devolve o próprio.
  update parametros set valor = 0 where chave = 'modulo_rivais';
  perform set_config('request.jwt.claims', json_build_object('sub', v_alvo, 'role', 'authenticated')::text, true);
  begin
    perform rivais(null);
    raise exception 'FALHA: abriu com o módulo desligado';
  exception when others then
    get stacked diagnostics v_erro = message_text;
    if v_erro like 'FALHA%' then raise; end if;
  end;
  update parametros set valor = 1 where chave in ('modulo_rivais', 'modulo_planos');
  update piloto set plano = 'piloto', plano_ate = null where id = v_alvo;
  if not (rivais(null) ->> 'bloqueado')::boolean then raise exception 'FALHA: plano Piloto viu os rivais'; end if;
  if not (duelos_com(v_outro) ->> 'bloqueado')::boolean then raise exception 'FALHA: plano Piloto viu os duelos'; end if;
  update piloto set plano = 'plus', plano_ate = null where id = v_alvo;
  j := rivais(null, v_outro);
  if (j ->> 'bloqueado')::boolean or j ->> 'psn' <> (select psn_id from piloto where id = v_alvo) then raise exception 'FALHA: Plus / outro piloto'; end if;

  raise exception 'OK: rivais passou (dados de teste desfeitos)';
end $$;
