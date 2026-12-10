-- Teste da micro carta do grid do lobby (especificação, seção 52): cartas_mini.
--
-- Uso: npx supabase db query --linked -f supabase/tests/micro_carta.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: micro carta passou".
-- 1. Com os dados reais (só leitura): a nota em lote bate com a de carta_piloto para todos.
-- 2. Com pilotos de teste (os reais ficam fora do ranking): módulos, recortada, material e limites.

create function pg_temp.como(p uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true);
end $$;

create function pg_temp.lobby(p_host uuid, p_pista text, p_categoria text) returns uuid language plpgsql as $$
declare v uuid;
begin
  insert into lobby (host_id, nome, pista, tipo, categoria, bop, vagas, horario_largada, horario_original, configuracoes)
  values (p_host, 'Micro teste', p_pista, 'competitiva', p_categoria, true, 16, now() - interval '3 hours',
          now() - interval '3 hours', '{"pneus_permitidos":["Corrida|Médio"],"paradas":1}')
  returning id into v;
  return v;
end $$;

create function pg_temp.corrida(p_lobby uuid, p_linhas jsonb) returns uuid language plpgsql as $$
declare v uuid;
begin
  insert into corrida (lobby_id, tipo_final, modo_pi, publicado_por, pi_processado_em)
  values (p_lobby, 'competitiva', 'completo', (select host_id from lobby where id = p_lobby), now())
  returning id into v;
  insert into resultado_corrida (corrida_id, piloto_id, nome_informado, status, posicao, melhor_volta_ms)
  select v, (x ->> 0)::uuid, 'teste', (x ->> 1)::status_resultado, (x ->> 2)::smallint, (x ->> 3)::integer
  from jsonb_array_elements(p_linhas) x;
  return v;
end $$;

-- A fase de avaliação do novato (seção 68.4) fica de fora deste teste.
update parametros set valor = 0 where chave = 'modulo_avaliacao';

do $$
declare
  u   uuid[] := array[]::uuid[];
  la  uuid; lb uuid; lc uuid;
  r   record;
  n   integer;
  c   jsonb;
  ids uuid[];
  t0  timestamptz;
begin
  update parametros set valor = 1 where chave in ('modulo_carta', 'modulo_nota_carta');
  update parametros set valor = 0 where chave in ('modulo_planos', 'modulo_incidente');

  -- u1..u5 de teste; u6 sem corrida; u7 administrador
  for i in 1..7 loop
    u := u || gen_random_uuid();
    insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (u[i], format('micro%s@racing-ignition.test', i),
            jsonb_build_object('aceite_termos', true, 'psn_id', format('MicroTeste_%s', i), 'nome_gt7', format('Micro %s', i)),
            'authenticated', 'authenticated');
  end loop;
  update piloto set papel = 'administrador' where id = u[7];

  -- 1. Dados reais: para cada piloto, a nota em lote é a mesma de carta_piloto (uma chamada só para todos).
  perform pg_temp.como(u[7]);
  select array_agg(id order by pi desc) into ids from (select id, pi from piloto where removido_em is null order by pi desc limit 100) x;
  n := 0;
  for r in select * from cartas_mini(ids) loop
    c := carta_piloto(r.piloto_id);
    assert r.ve_nota, 'administrador vê a nota';
    assert r.nota is not distinct from (c -> 'nota' ->> 'nota')::integer,
      format('nota em lote %s x carta_piloto %s (piloto %s)', r.nota, c -> 'nota' ->> 'nota', r.piloto_id);
    assert r.divisao is not distinct from (c ->> 'divisao')::divisao, 'divisão igual à da carta';
    assert r.material = c ->> 'material', 'material igual ao da carta';
    assert r.sem_foto = c ->> 'sem_foto', 'sem foto igual ao da carta';
    assert r.foto_sem_fundo is not distinct from c ->> 'foto_sem_fundo', 'recortada igual à da carta';
    n := n + 1;
  end loop;
  assert n = coalesce(cardinality(ids), 0), format('uma linha por piloto: %s de %s', n, cardinality(ids));

  -- Rapidez: grid de 16 + fila, numa chamada (com folga para o banco de teste).
  t0 := clock_timestamp();
  perform * from cartas_mini(ids[1:24]);
  assert clock_timestamp() - t0 < interval '1 second', format('cartas_mini demorou %s', clock_timestamp() - t0);

  -- 2. Pilotos de teste: os reais saem do ranking.
  update piloto set ultima_competitiva_em = now() - interval '90 days'
  where ultima_competitiva_em is not null and not (id = any (u));
  update piloto p set pi = x.pi, corridas_competitivas = x.n, ultima_competitiva_em = now(), divisao = x.d::divisao
  from (values (u[1], 1500, 3, 'ignicao'), (u[2], 1400, 3, 'chama'), (u[3], 1300, 3, 'faisca'),
               (u[4], 1200, 3, null), (u[5], 1250, 1, 'faisca')) as x(id, pi, n, d)
  where p.id = x.id;

  la := pg_temp.lobby(u[1], 'Interlagos', 'Gr.3');
  lb := pg_temp.lobby(u[1], 'Spa-Francorchamps', 'Gr.3');
  lc := pg_temp.lobby(u[1], 'Suzuka', 'Gr.4');
  perform pg_temp.corrida(la, jsonb_build_array(
    jsonb_build_array(u[1], 'FIN', 1, 100000), jsonb_build_array(u[2], 'FIN', 2, 101000),
    jsonb_build_array(u[3], 'FIN', 3, 102000), jsonb_build_array(u[5], 'FIN', 4, 105000),
    jsonb_build_array(u[4], 'FIN', 5, 130000)));
  perform pg_temp.corrida(lb, jsonb_build_array(
    jsonb_build_array(u[1], 'FIN', 1, 100000), jsonb_build_array(u[2], 'FIN', 2, 101000),
    jsonb_build_array(u[3], 'FIN', 3, 102000), jsonb_build_array(u[4], 'FIN', 4, 130000),
    jsonb_build_array(u[6], 'DNS', null, null)));
  perform pg_temp.corrida(lc, jsonb_build_array(
    jsonb_build_array(u[1], 'FIN', 1, 100000), jsonb_build_array(u[2], 'FIN', 2, 101000),
    jsonb_build_array(u[3], 'FIN', 3, 102000), jsonb_build_array(u[4], 'DNF', null, 130000)));
  insert into incidente (lobby_id, autor_id, apontado_id, tipo, descricao, prova_caminho, estado, decidido_em, resposta)
  values (la, u[1], u[4], 'corte', 'x', format('%s/%s/%s.mp4', la, u[1], gen_random_uuid()), 'advertencia', now(), 'x');

  -- Piloto comum, tudo aberto: uma linha por piloto, nota igual à da carta, u6 (só DNS) sem nota.
  perform pg_temp.como(u[3]);
  n := 0;
  for r in select * from cartas_mini(u[1:6] || u[1]) loop  -- repetido conta uma vez
    c := carta_piloto(r.piloto_id);
    assert r.ve_nota, 'nota aberta: piloto vê';
    assert r.nota is not distinct from (c -> 'nota' ->> 'nota')::integer,
      format('teste: nota em lote %s x carta %s', r.nota, c -> 'nota' ->> 'nota');
    n := n + 1;
  end loop;
  assert n = 6, format('seis pilotos, sem repetir: %s', n);
  assert (select nota from cartas_mini(array[u[1]])) = 94, 'u1 com nota 94 (a mesma do nota_carta.sql)';
  assert (select nota from cartas_mini(array[u[4]])) = 45, 'u4 com nota 45 (DNF e incidente)';
  assert (select nota from cartas_mini(array[u[6]])) is null, 'só DNS: sem nota';
  assert (select divisao from cartas_mini(array[u[4]])) is null, 'sem divisão: moldura neutra';
  assert (select material from cartas_mini(array[u[1]])) = 'piloto', 'com modulo_planos = 0, material do Piloto';

  -- Recortada: só com a opção ligada, com foto e no plano.
  update piloto set avatar_caminho = u[2] || '/a.webp', avatar_sem_fundo_caminho = u[2] || '/b.webp', carta_sem_fundo = true
  where id = u[2];
  assert (select foto_sem_fundo from cartas_mini(array[u[2]])) = u[2] || '/b.webp', 'recortada com a opção ligada';
  update piloto set carta_sem_fundo = false where id = u[2];
  assert (select foto_sem_fundo from cartas_mini(array[u[2]])) is null, 'opção desligada: a original';
  assert (select avatar_caminho from cartas_mini(array[u[2]])) = u[2] || '/a.webp', 'foto original vem junto';

  -- Sem a nota (modulo_nota_carta = 0): o piloto vê a micro carta sem o número; o administrador vê.
  update parametros set valor = 0 where chave = 'modulo_nota_carta';
  assert (select not ve_nota and nota is null from cartas_mini(array[u[1]])), 'nota fechada: sem o número';
  perform pg_temp.como(u[7]);
  assert (select ve_nota and nota = 94 from cartas_mini(array[u[1]])), 'nota fechada: o administrador vê';

  -- Sem a carta (modulo_carta = 0): o piloto não recebe nada (fica o Avatar); o administrador recebe.
  update parametros set valor = 0 where chave = 'modulo_carta';
  assert (select count(*) from cartas_mini(u[1:6])) = 6, 'carta fechada: o administrador vê';
  perform pg_temp.como(u[3]);
  assert (select count(*) from cartas_mini(u[1:6])) = 0, 'carta fechada: piloto não recebe nada';

  -- Lista vazia e nula não quebram.
  update parametros set valor = 1 where chave = 'modulo_carta';
  assert (select count(*) from cartas_mini(array[]::uuid[])) = 0, 'lista vazia';
  assert (select count(*) from cartas_mini(null)) = 0, 'lista nula';

  -- Permissões: só quem tem login.
  assert has_function_privilege('authenticated', 'cartas_mini(uuid[])', 'execute'), 'cartas_mini aberta para o site';
  assert not has_function_privilege('anon', 'cartas_mini(uuid[])', 'execute'), 'cartas_mini fechada sem login';

  raise exception 'OK: micro carta passou';
end $$;
