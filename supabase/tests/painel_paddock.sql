-- Teste do painel do paddock (especificação, seção 78, etapas 1 e 2).
--
-- Uso: npx supabase db query --linked -f supabase/tests/painel_paddock.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: painel do paddock passou".

create function pg_temp.como(p uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true);
end $$;

create function pg_temp.espera_erro(p_sql text, p_trecho text) returns void language plpgsql as $$
declare
  v_passou boolean := false;
begin
  begin
    execute p_sql;
    v_passou := true;
  exception when others then
    if position(p_trecho in sqlerrm) = 0 then
      raise exception 'Erro inesperado em [%]: %', p_sql, sqlerrm;
    end if;
  end;
  if v_passou then
    raise exception 'Deveria ter falhado: %', p_sql;
  end if;
end $$;

-- Lobby já corrido (amistosa, direto na tabela): host, paddock (nulo = público), dias atrás, cancelado.
create function pg_temp.lobby(p_host uuid, p_paddock uuid, p_dias integer, p_cancelado boolean default false)
returns uuid language plpgsql as $$
declare
  v uuid;
  t timestamptz := now() - make_interval(days => p_dias);
begin
  insert into lobby (host_id, criado_por, nome, pista, tipo, bop, vagas, horario_largada, horario_original, paddock_id,
                     estado, cancelado_por, cancelado_em, criado_em)
  values (p_host, p_host, 'Teste Painel', 'Spa', 'amistosa', false, 8, t, t, p_paddock,
          case when p_cancelado then 'cancelado' else 'agendado' end::estado_lobby,
          case when p_cancelado then 'host' end::origem_cancelamento, case when p_cancelado then t end, t - interval '1 day')
  returning id into v;
  return v;
end $$;

-- Inscrição: situação, se entrou no grid.
create function pg_temp.ins(p_lobby uuid, p_piloto uuid, p_situacao text) returns void language plpgsql as $$
begin
  insert into inscricao (lobby_id, piloto_id, situacao, entrou_grid_em, saiu_em)
  values (p_lobby, p_piloto, p_situacao::situacao_inscricao, now() - interval '90 days',
          case when p_situacao in ('saiu', 'removido') then now() - interval '90 days' end);
end $$;

-- Resultado: lista de (piloto, posição, status, melhor volta).
create function pg_temp.resultado(p_lobby uuid, p_por uuid, p_linhas jsonb) returns void language plpgsql as $$
declare
  c uuid;
  r jsonb;
begin
  insert into corrida (lobby_id, tipo_final, publicado_por, pi_processado_em) values (p_lobby, 'amistosa', p_por, now())
  returning id into c;
  for r in select * from jsonb_array_elements(p_linhas) loop
    insert into resultado_corrida (corrida_id, piloto_id, nome_informado, posicao, status, melhor_volta_ms)
    values (c, (r->>'p')::uuid, 'x', (r->>'pos')::smallint, (r->>'st')::status_resultado, (r->>'ms')::integer);
  end loop;
end $$;

update parametros set valor = 0 where chave = 'modulo_agenda';
update parametros set valor = 0 where chave in ('modulo_teste_plus', 'modulo_planos', 'modulo_avaliacao');

do $$
declare
  u   uuid[] := array[]::uuid[];
  pad uuid;
  l1 uuid; l2 uuid; l3 uuid; l4 uuid; l5 uuid; l6 uuid;
  j   jsonb;
  m   jsonb;
begin
  -- u1 líder, u2 moderador sem "painel", u3 moderador com "painel", u4 membro, u5 de fora, u6 administrador
  for n in 1..6 loop
    u := u || gen_random_uuid();
    insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (u[n], format('painel%s@racing-ignition.test', n),
            jsonb_build_object('aceite_termos', true, 'psn_id', format('PainelTeste_%s', n), 'nome_gt7', format('Painel %s', n)),
            'authenticated', 'authenticated');
  end loop;
  update parametros set valor = 2 where chave = 'modulo_paddock';
  update piloto set papel = 'administrador' where id = u[6];

  insert into paddock (nome, sigla, lider_id, criado_em) values ('Paddock Painel', 'PNL', u[1], now() - interval '100 days')
  returning id into pad;
  insert into paddock_membro (paddock_id, piloto_id, papel, entrou_em) values (pad, u[1], 'lider', now() - interval '100 days');
  insert into paddock_membro (paddock_id, piloto_id, papel, permissoes, entrou_em)
  values (pad, u[2], 'moderador', '{recado}', now() - interval '60 days'),
         (pad, u[3], 'moderador', '{painel}', now() - interval '60 days');
  insert into paddock_membro (paddock_id, piloto_id, entrou_em) values (pad, u[4], now() - interval '60 days');

  -- 1. Permissão nova
  assert 'painel' = any (permissoes_paddock_todas()), 'painel entre as permissões';
  perform pg_temp.como(u[1]);
  perform definir_permissoes_moderador(pad, u[2], array['recado', 'painel']);
  assert (select 'painel' = any (permissoes) from paddock_membro where paddock_id = pad and piloto_id = u[2]), 'líder marca painel';
  perform definir_permissoes_moderador(pad, u[2], array['recado']);

  -- 2. Lobbies
  l1 := pg_temp.lobby(u[4], pad, 3);          -- do paddock, criado pelo membro
  perform pg_temp.ins(l1, u[1], 'grid');
  perform pg_temp.ins(l1, u[4], 'grid');
  -- u5 (de fora) só aparece no resultado: não entra no painel
  perform pg_temp.ins(l1, u[3], 'saiu');       -- saiu antes da largada
  perform pg_temp.resultado(l1, u[4], jsonb_build_array(
    jsonb_build_object('p', u[1], 'pos', 1, 'st', 'FIN', 'ms', 88000),
    jsonb_build_object('p', u[4], 'pos', 2, 'st', 'FIN', 'ms', 90000),
    jsonb_build_object('p', u[5], 'pos', 3, 'st', 'FIN')));

  l2 := pg_temp.lobby(u[1], null, 10);        -- público do líder
  perform pg_temp.ins(l2, u[1], 'grid');
  perform pg_temp.ins(l2, u[3], 'grid');
  perform pg_temp.ins(l2, u[4], 'saiu');       -- saiu e levou DNS
  perform pg_temp.resultado(l2, u[1], jsonb_build_array(
    jsonb_build_object('p', u[3], 'pos', 1, 'st', 'FIN'),
    jsonb_build_object('p', u[1], 'pos', 2, 'st', 'FIN'),
    jsonb_build_object('p', u[4], 'st', 'DNS')));

  l3 := pg_temp.lobby(u[4], null, 5);         -- público de um membro: não conta
  perform pg_temp.ins(l3, u[4], 'grid');
  l4 := pg_temp.lobby(u[4], pad, 4, true);    -- cancelado: não conta
  perform pg_temp.ins(l4, u[4], 'grid');
  l5 := pg_temp.lobby(u[4], pad, 2);          -- amistosa sem resultado: largou quem ficou no grid
  perform pg_temp.ins(l5, u[4], 'grid');
  l6 := pg_temp.lobby(u[1], pad, 40);         -- fora dos 30 dias
  perform pg_temp.ins(l6, u[4], 'grid');

  -- 3. Quem vê
  perform pg_temp.como(u[2]);
  perform pg_temp.espera_erro(format($q$select painel_paddock(%L, '30d')$q$, pad), 'veem o painel');
  perform pg_temp.como(u[4]);
  perform pg_temp.espera_erro(format($q$select painel_paddock(%L, '30d')$q$, pad), 'veem o painel');
  perform pg_temp.como(u[5]);
  perform pg_temp.espera_erro(format($q$select painel_paddock_membro(%L, %L, '30d')$q$, pad, u[4]), 'veem o painel');
  perform pg_temp.como(u[6]);
  perform painel_paddock(pad, 'tudo');
  perform pg_temp.como(u[3]);
  perform painel_paddock(pad, 'turno');
  perform pg_temp.espera_erro(format($q$select painel_paddock(%L, 'semana')$q$, pad), 'Período desconhecido');

  -- 4. Números (30 dias)
  perform pg_temp.como(u[1]);
  j := painel_paddock(pad, '30d');
  assert (j->'lobbies'->>'priv')::int = 2, format('lobbies do paddock: %s', j->'lobbies');
  assert (j->'lobbies'->>'lid')::int = 1, format('lobbies do líder: %s', j->'lobbies');
  assert jsonb_array_length(j->'membros') = 4, 'só os membros';
  assert jsonb_array_length(j->'semanas') = 8, '8 semanas';
  assert (select sum((s->>'priv')::int + (s->>'lid')::int) from jsonb_array_elements(j->'semanas') s) >= 3, 'semanas contam os lobbies';

  select x into m from jsonb_array_elements(j->'membros') x where x->>'piloto_id' = u[4]::text;
  assert (m->'origens'->'priv'->>'corridas')::int = 2, format('membro: 2 no paddock: %s', m->'origens');
  assert (m->'origens'->'priv'->>'pos_soma')::int = 2 and (m->'origens'->'priv'->>'pos_n')::int = 1, 'posição só de quem terminou';
  assert (m->'origens'->'lid'->>'corridas')::int = 0 and (m->'origens'->'lid'->>'dns')::int = 1, 'DNS no lobby do líder';
  assert (m->'origens'->'lid'->>'saiu')::int = 0, 'DNS não conta como saída';
  assert (m->'host'->>'priv')::int = 2, 'host de 2 lobbies do paddock';
  assert (m->>'ultima_em')::timestamptz > now() - interval '3 days', 'última corrida';

  select x into m from jsonb_array_elements(j->'membros') x where x->>'piloto_id' = u[3]::text;
  assert (m->'origens'->'priv'->>'saiu')::int = 1 and (m->'origens'->'priv'->>'corridas')::int = 0, 'saiu antes';
  assert (m->'origens'->'lid'->>'vitorias')::int = 1, 'vitória no lobby do líder';

  select x into m from jsonb_array_elements(j->'membros') x where x->>'piloto_id' = u[1]::text;
  assert (m->'host'->>'lid')::int = 1, 'líder host do público';
  assert (m->'origens'->'priv'->>'corridas')::int = 1 and (m->'origens'->'lid'->>'corridas')::int = 1, 'líder nas duas';

  -- 5. Desde a criação: a de 40 dias entra
  j := painel_paddock(pad, 'tudo');
  select x into m from jsonb_array_elements(j->'membros') x where x->>'piloto_id' = u[4]::text;
  assert (m->'origens'->'priv'->>'corridas')::int = 3, 'tudo: 3 no paddock';
  assert j->'lobbies_anterior' = 'null'::jsonb, 'tudo: sem período anterior';

  -- 6. Ficha
  j := painel_paddock_membro(pad, u[4], '30d');
  assert jsonb_array_length(j->'ultimas') = 3, format('últimas: %s', j->'ultimas');
  assert jsonb_array_length(j->'semanas') = 12, '12 semanas';
  assert (j->'ritmo'->>'media_ms')::int = 90000 and j->'ritmo'->>'pista' = 'Spa', format('ritmo: %s', j->'ritmo');
  perform pg_temp.espera_erro(format($q$select painel_paddock_membro(%L, %L, '30d')$q$, pad, u[5]), 'não é membro');

  -- 7. Ritmo por pista (etapa 2)
  j := painel_paddock_ritmo(pad, '30d');
  assert jsonb_array_length(j) = 2, format('ritmo: um por membro com tempo: %s', j);
  assert (select (x->>'media_ms')::int from jsonb_array_elements(j) x where x->>'piloto_id' = u[1]::text) = 88000, 'ritmo do líder';
  perform pg_temp.como(u[2]);
  perform pg_temp.espera_erro(format($q$select painel_paddock_ritmo(%L, '30d')$q$, pad), 'veem o painel');

  raise exception 'OK: painel do paddock passou';
end $$;
