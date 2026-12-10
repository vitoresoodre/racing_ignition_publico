-- Teste do lobby multiclasse Gr.3 + Gr.1 (especificação, seção 55).
--
-- Uso: npx supabase db query --linked -f supabase/tests/multiclasse.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: multiclasse passou".

create function pg_temp.como(p uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true);
end $$;

create function pg_temp.deve_falhar(p_sql text, p_trecho text) returns void language plpgsql as $$
begin
  execute p_sql;
  raise exception 'Deveria ter falhado: %', p_sql using errcode = 'P0099';
exception
  when sqlstate 'P0099' then raise;
  when others then
    if position(p_trecho in sqlerrm) = 0 then
      raise exception 'Erro inesperado em "%": %', p_sql, sqlerrm;
    end if;
end $$;

-- A trava de horário (seção 59) fica de fora deste teste: os lobbies dele são colados.
update parametros set valor = 0 where chave = 'modulo_agenda';

-- A fase de avaliação do novato (seção 68.4) fica de fora deste teste.
update parametros set valor = 0 where chave = 'modulo_avaliacao';

do $$
declare
  u    uuid[] := array[]::uuid[];
  conf jsonb := '{"pneus_permitidos":["Corrida|Médio"],"paradas":1,"multiclasse":true,"regras_host":["Sem toque"]}';
  lob  uuid;
  corr uuid;
  l    lobby;
  prox jsonb;
  linhas jsonb;
  qtd  integer;
begin
  update parametros set valor = 0 where chave = 'modulo_planos';
  update parametros set valor = 3 where chave = 'minimo_pilotos_competitiva';

  -- u1 host; u2..u10 pilotos; u11 comissário
  for n in 1..11 loop
    u := u || gen_random_uuid();
    insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (u[n], format('multiclasse%s@racing-ignition.test', n),
            jsonb_build_object('aceite_termos', true, 'psn_id', format('MultiTeste_%s', n), 'nome_gt7', format('Multi %s', n)),
            'authenticated', 'authenticated');
  end loop;
  update piloto set papel = 'supervisor' where id = u[11];

  -- Módulo fechado: só o administrador cria
  update parametros set valor = 0 where chave = 'modulo_multiclasse';
  perform pg_temp.como(u[1]);
  assert not pode_multiclasse(), 'módulo fechado';
  perform pg_temp.deve_falhar(format('select criar_lobby(%L, %L, %L, 8, %L, %L, p_configuracoes => %L)',
    'Multi', 'Spa', 'competitiva', now() + interval '3 hours', 'Gr.1 + Gr.3', conf), 'ainda não está liberado');
  update parametros set valor = 1 where chave = 'modulo_multiclasse';
  assert pode_multiclasse(), 'módulo aberto, cotas desligadas: todos criam';

  -- Com as cotas ligadas, só Elite e Líder
  update parametros set valor = 1 where chave = 'modulo_planos';
  assert not pode_multiclasse(), 'plano Piloto não cria com as cotas ligadas';
  update piloto set plano = 'elite', plano_ate = null where id = u[1];
  assert pode_multiclasse(), 'Elite cria';
  update parametros set valor = 0 where chave = 'modulo_planos';

  -- Vagas ímpares não dividem meio a meio
  perform pg_temp.deve_falhar(format('select criar_lobby(%L, %L, %L, 7, %L, %L, p_configuracoes => %L)',
    'Multi', 'Spa', 'competitiva', now() + interval '3 hours', 'Gr.1 + Gr.3', conf), 'número par');

  -- 8 vagas: 4 + 4. BoP ligado, categoria das duas classes, regra dos VGT em primeiro
  lob := criar_lobby('Multi', 'Spa', 'competitiva', 8, now() + interval '3 hours', 'Gr.3', p_bop => true, p_configuracoes => conf);
  select * into l from lobby where id = lob;
  assert l.categoria = 'Gr.1 + Gr.3' and l.bop, 'categoria e BoP do multiclasse';
  assert l.configuracoes -> 'regras_host' = '["Proibido usar carros Gr.1 VGT", "Sem toque"]'::jsonb, 'regra dos VGT sempre, em primeiro';
  assert (select classe from inscricao where lobby_id = lob and piloto_id = u[1]) = 'Gr.3', 'host começa na Gr.3';

  -- A regra não sai na edição; o multiclasse não desliga
  perform editar_lobby(lob, 'Multi', 'Spa', 8, 'Gr.3', null, true, null,
    '{"pneus_permitidos":["Corrida|Médio"],"paradas":1,"multiclasse":true,"regras_host":["Sem toque"]}');
  assert (select configuracoes -> 'regras_host' ->> 0 from lobby where id = lob) = 'Proibido usar carros Gr.1 VGT', 'regra continua';
  perform pg_temp.deve_falhar(format('select editar_lobby(%L, %L, %L, 8, %L, null, true, null, %L)',
    lob, 'Multi', 'Spa', 'Gr.3', '{"pneus_permitidos":["Corrida|Médio"],"paradas":1}'), 'não muda depois');

  -- Host troca para a Gr.1
  assert trocar_classe(lob, 'Gr.1') = 'grid', 'host na Gr.1';

  -- Entrar sem escolher a classe não dá
  perform pg_temp.como(u[2]);
  perform pg_temp.deve_falhar(format('select entrar_lobby(%L)', lob), 'Escolha a classe');

  -- Gr.1: host, u2, u3, u4 (cheia); u5 vai para a fila da Gr.1
  for n in 2..4 loop
    perform pg_temp.como(u[n]);
    assert entrar_lobby_classe(lob, 'Gr.1') = 'grid', format('u%s no grid da Gr.1', n);
  end loop;
  perform pg_temp.como(u[5]);
  assert entrar_lobby_classe(lob, 'Gr.1') = 'fila', 'Gr.1 cheia: fila da Gr.1';
  -- Gr.3: u6..u9 (cheia); u10 na fila da Gr.3
  for n in 6..9 loop
    perform pg_temp.como(u[n]);
    assert entrar_lobby_classe(lob, 'Gr.3') = 'grid', format('u%s no grid da Gr.3', n);
  end loop;
  perform pg_temp.como(u[10]);
  assert entrar_lobby_classe(lob, 'Gr.3') = 'fila', 'Gr.3 cheia: fila da Gr.3';

  -- Grid cheio na outra classe: quem está no grid não troca
  perform pg_temp.como(u[6]);
  perform pg_temp.deve_falhar(format('select trocar_classe(%L, %L)', lob, 'Gr.1'), 'está cheia');

  -- Vaga na Gr.3 puxa a fila da Gr.3, não a da Gr.1
  perform pg_temp.como(u[9]);
  perform sair_lobby(lob);
  assert (select situacao from inscricao where lobby_id = lob and piloto_id = u[10]) = 'grid', 'u10 (fila da Gr.3) sobe';
  assert (select situacao from inscricao where lobby_id = lob and piloto_id = u[5]) = 'fila', 'u5 (fila da Gr.1) continua na fila';

  -- Vaga na Gr.1: sobe o u5
  perform pg_temp.como(u[4]);
  perform sair_lobby(lob);
  assert (select situacao from inscricao where lobby_id = lob and piloto_id = u[5]) = 'grid', 'u5 sobe na Gr.1';
  perform pg_temp.como(u[4]);
  assert entrar_lobby_classe(lob, 'Gr.1') = 'fila', 'u4 volta para a fila da Gr.1';
  -- Na fila, pode ir para a fila da outra classe
  assert trocar_classe(lob, 'Gr.3') = 'fila', 'u4 vai para a fila da Gr.3';
  assert exists (select 1 from lobby_registro where lobby_id = lob and evento = 'trocou_classe' and piloto_id = u[4]), 'registro da troca';
  assert exists (select 1 from lobby_registro where lobby_id = lob and evento = 'escolheu_classe' and piloto_id = u[2]), 'registro da classe';

  -- Grid na largada: Gr.1 = u1, u2, u3, u5; Gr.3 = u6, u7, u8, u10
  update lobby set horario_largada = now() - interval '2 hours', horario_original = now() - interval '2 hours' where id = lob;

  -- Ordem geral do GT7 e a largada geral
  linhas := jsonb_build_array(
    jsonb_build_object('piloto_id', u[6],  'nome', 'MultiTeste_6',  'posicao', 1, 'status', 'FIN', 'posicao_largada', 2),
    jsonb_build_object('piloto_id', u[1],  'nome', 'MultiTeste_1',  'posicao', 2, 'status', 'FIN', 'posicao_largada', 1),
    jsonb_build_object('piloto_id', u[7],  'nome', 'MultiTeste_7',  'posicao', 3, 'status', 'FIN', 'posicao_largada', 4),
    jsonb_build_object('piloto_id', u[2],  'nome', 'MultiTeste_2',  'posicao', 4, 'status', 'FIN', 'posicao_largada', 3),
    jsonb_build_object('piloto_id', u[8],  'nome', 'MultiTeste_8',  'posicao', 5, 'status', 'FIN', 'posicao_largada', 6),
    jsonb_build_object('piloto_id', u[3],  'nome', 'MultiTeste_3',  'posicao', 6, 'status', 'FIN', 'posicao_largada', 5),
    jsonb_build_object('piloto_id', u[10], 'nome', 'MultiTeste_10', 'posicao', 7, 'status', 'FIN', 'posicao_largada', 8),
    jsonb_build_object('piloto_id', u[5],  'nome', 'MultiTeste_5',  'posicao', 8, 'status', 'DNF', 'posicao_largada', 7));
  perform pg_temp.como(u[11]);
  corr := publicar_resultado(lob, linhas);

  -- Dois vencedores e duas poles
  assert (select string_agg(p.psn_id, ',' order by r.posicao) from resultado_corrida r join piloto p on p.id = r.piloto_id
          where r.corrida_id = corr and r.classe = 'Gr.3') = 'MultiTeste_6,MultiTeste_7,MultiTeste_8,MultiTeste_10', 'ordem da Gr.3';
  assert (select string_agg(p.psn_id, ',' order by r.posicao) from resultado_corrida r join piloto p on p.id = r.piloto_id
          where r.corrida_id = corr and r.classe = 'Gr.1') = 'MultiTeste_1,MultiTeste_2,MultiTeste_3,MultiTeste_5', 'ordem da Gr.1';
  assert (select posicao_geral from resultado_corrida where corrida_id = corr and piloto_id = u[1]) = 2, 'ordem geral guardada';
  assert (select posicao_largada_geral from resultado_corrida where corrida_id = corr and piloto_id = u[6]) = 2, 'largada geral guardada';
  assert (select count(*) from resultado_corrida where corrida_id = corr and posicao = 1) = 2, 'dois 1º';
  assert (select count(*) from resultado_corrida where corrida_id = corr and posicao_largada = 1) = 2, 'duas poles';
  assert (select posicao_largada from resultado_corrida where corrida_id = corr and piloto_id = u[6]) = 1, 'u6 é a pole da Gr.3';
  assert (select modo_pi from corrida where id = corr) = 'completo', 'as duas classes chegaram ao mínimo (3)';

  -- A fila do PI recebe a classe
  select pi_proxima_corrida() into prox;
  if prox ->> 'corrida_id' = corr::text then
    assert (select bool_and((x ->> 'classe') is not null and (x ->> 'classe_vale_pi')::boolean)
            from jsonb_array_elements(prox -> 'participantes') x), 'participantes com a classe';
  end if;

  -- Correção com mínimo 5: nenhuma classe chega; vira "só DNS"
  update parametros set valor = 5 where chave = 'minimo_pilotos_competitiva';
  corr := publicar_resultado(lob, linhas);
  assert (select modo_pi from corrida where id = corr) = 'so_dns', 'nenhuma classe no mínimo: só DNS';
  -- Mínimo 4: as duas chegam (Gr.1 tem 4 contando o DNF)
  update parametros set valor = 4 where chave = 'minimo_pilotos_competitiva';
  corr := publicar_resultado(lob, linhas);
  assert (select modo_pi from corrida where id = corr) = 'completo', 'mínimo 4: vale';
  assert multiclasse_classe_vale(corr, 'Gr.1') and multiclasse_classe_vale(corr, 'Gr.3'), 'as duas valem';

  -- Carros de cada classe (seção 55.4): normalizados, só no multiclasse, só Gr.3 e Gr.1
  perform pg_temp.como(u[1]);
  lob := criar_lobby('Multi carros', 'Spa', 'amistosa', 8, now() + interval '5 days', 'Gr.3', p_bop => true,
    p_configuracoes => '{"multiclasse":true,"carros_por_classe":{"Gr.3":["  Audi R8 LMS  Evo ''19 "],"Gr.1":["Porsche 963 ''24","Porsche 963 ''24","Mazda 787B ''91"]}}');
  assert (select configuracoes -> 'carros_por_classe' from lobby where id = lob)
       = '{"Gr.3":["Audi R8 LMS Evo ''19"],"Gr.1":["Porsche 963 ''24","Mazda 787B ''91"]}'::jsonb,
    'carros de cada classe sem espaço sobrando nem repetição: ' || (select configuracoes -> 'carros_por_classe' from lobby where id = lob)::text;
  perform pg_temp.deve_falhar(format('select criar_lobby(%L, %L, %L, 8, %L, %L, p_bop => true, p_configuracoes => %L)',
    'Multi Gr.2', 'Spa', 'amistosa', now() + interval '5 days', 'Gr.3', '{"multiclasse":true,"carros_por_classe":{"Gr.2":["X"]}}'), 'Classe desconhecida');
  perform pg_temp.deve_falhar(format('select criar_lobby(%L, %L, %L, 8, %L, %L, p_bop => true, p_configuracoes => %L)',
    'Multi vazio', 'Spa', 'amistosa', now() + interval '5 days', 'Gr.3', '{"multiclasse":true,"carros_por_classe":{"Gr.1":[]}}'), 'pelo menos um carro da Gr.1');
  lob := criar_lobby('Sem multi', 'Spa', 'amistosa', 8, now() + interval '5 days', 'Gr.3', p_bop => true,
    p_configuracoes => '{"carros_por_classe":{"Gr.1":["Mazda 787B ''91"]}}');
  assert not (select configuracoes ? 'carros_por_classe' from lobby where id = lob), 'fora do multiclasse a chave sai';

  raise exception 'OK: multiclasse passou';
end $$;
