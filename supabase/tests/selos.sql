-- Eventos automáticos fora durante o teste (ex.: VICE CITY BABY pega Daytona); desfeito no fim.
update evento set encerrado_em = now() where inclui_ate is not null and encerrado_em is null;

-- Teste dos selos e indicadores do perfil (especificação, seção 40).
--
-- Uso: npx supabase db query --linked -f supabase/tests/selos.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: selos passou".

create function pg_temp.como(p uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true);
end $$;

-- Lobby que já largou, direto na tabela (o teste é da conta, não do ciclo do lobby).
create function pg_temp.lobby(p_host uuid, p_nome text, p_pista text, p_tipo tipo_corrida,
                              p_time text default null, p_paddock uuid default null) returns uuid
language plpgsql as $$
declare v uuid;
begin
  insert into lobby (host_id, nome, pista, tipo, categoria, bop, vagas, horario_largada, horario_original,
                     configuracoes, formato_time, paddock_id)
  values (p_host, p_nome, p_pista, p_tipo, 'Gr.3', true, 16, now() - interval '3 hours', now() - interval '3 hours',
          '{"pneus_permitidos":["Corrida|Médio"],"paradas":1,"pp_maximo":600}', p_time, p_paddock)
  returning id into v;
  return v;
end $$;

-- Corrida publicada, com o PI já "processado" (não entra na fila). Linhas: [piloto, status, posicao, volta].
create function pg_temp.corrida(p_lobby uuid, p_tipo tipo_corrida, p_modo text, p_linhas jsonb) returns uuid
language plpgsql as $$
declare v uuid;
begin
  insert into corrida (lobby_id, tipo_final, modo_pi, publicado_por, pi_processado_em)
  values (p_lobby, p_tipo, p_modo, (select host_id from lobby where id = p_lobby), now())
  returning id into v;
  insert into resultado_corrida (corrida_id, piloto_id, nome_informado, status, posicao, melhor_volta_ms)
  select v, (x ->> 0)::uuid, 'teste', (x ->> 1)::status_resultado, (x ->> 2)::smallint, (x ->> 3)::integer
  from jsonb_array_elements(p_linhas) x;
  return v;
end $$;

create function pg_temp.marco(p_piloto uuid, p_selo text) returns integer language sql as $$
  select (perfil_indicadores(p_piloto) -> 'marcos' ->> p_selo)::integer
$$;

-- A trava de horário (seção 59) fica de fora deste teste: os lobbies dele são colados.
update parametros set valor = 0 where chave = 'modulo_agenda';

-- Desde 24/10 a cobrança está aberta (conta nova nasce no Plus e as cotas valem): o teste começa com
-- as duas desligadas e liga o que precisar.
update parametros set valor = 0 where chave in ('modulo_teste_plus', 'modulo_planos', 'modulo_avaliacao');

do $$
declare
  u    uuid[] := array[]::uuid[];
  l1   uuid; l2 uuid; l3 uuid; l4 uuid; lam uuid; ltm uuid; le1 uuid; le2 uuid;
  c1   uuid; c2 uuid; c3 uuid;
  pad  uuid;
  camp uuid;
  t    jsonb;
begin
  -- u1 host; u2..u6 pilotos; u7 administrador
  for n in 1..7 loop
    u := u || gen_random_uuid();
    insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (u[n], format('selos%s@racing-ignition.test', n),
            jsonb_build_object('aceite_termos', true, 'psn_id', format('SelosTeste_%s', n), 'nome_gt7', format('Selos %s', n)),
            'authenticated', 'authenticated');
  end loop;
  update piloto set papel = 'administrador' where id = u[7];

  -- Parâmetros dos marcos: 9 selos × 4 níveis
  assert (select count(*) from parametros where chave like 'selo\_%') = 36, '36 marcos nos parâmetros';

  -- Três competitivas (Spa, Monza e Spa de novo, escrita diferente)
  l1 := pg_temp.lobby(u[1], 'Selos 1', 'Spa', 'competitiva');
  l2 := pg_temp.lobby(u[1], 'Selos 2', 'Monza', 'competitiva');
  l3 := pg_temp.lobby(u[1], 'Selos 3', ' spa ', 'competitiva');
  c1 := pg_temp.corrida(l1, 'competitiva', 'completo', jsonb_build_array(
    jsonb_build_array(u[1], 'FIN', 1, 90000), jsonb_build_array(u[2], 'FIN', 2, 89000),
    jsonb_build_array(u[3], 'FIN', 3, null),  jsonb_build_array(u[4], 'FIN', 4, null),
    jsonb_build_array(u[5], 'DNF', null, 88000), jsonb_build_array(u[6], 'DNS', null, null)));
  c2 := pg_temp.corrida(l2, 'competitiva', 'completo', jsonb_build_array(
    jsonb_build_array(u[2], 'FIN', 1, null), jsonb_build_array(u[1], 'FIN', 2, null),
    jsonb_build_array(u[3], 'FIN', 3, null), jsonb_build_array(u[5], 'FIN', 4, null),
    jsonb_build_array(u[6], 'FIN', 5, null), jsonb_build_array(u[4], 'DSQ', null, 70000)));
  c3 := pg_temp.corrida(l3, 'competitiva', 'completo', jsonb_build_array(
    jsonb_build_array(u[1], 'FIN', 1, 80000), jsonb_build_array(u[3], 'FIN', 2, 80000),
    jsonb_build_array(u[2], 'FIN', 3, 81000), jsonb_build_array(u[4], 'FIN', 4, null),
    jsonb_build_array(u[5], 'FIN', 5, null),  jsonb_build_array(u[6], 'FIN', 6, null)));
  -- Competitiva que virou amistosa (menos de 6): não conta, mas a falta quebra a sequência
  l4 := pg_temp.lobby(u[1], 'Selos 4', 'Suzuka', 'competitiva');
  perform pg_temp.corrida(l4, 'amistosa', 'so_dns', jsonb_build_array(
    jsonb_build_array(u[1], 'FIN', 1, 60000), jsonb_build_array(u[3], 'DNS', null, null)));

  -- PI de antes da corrida (para a Zebra)
  insert into historico_pi (corrida_id, piloto_id, status, pi_antes, status_pi_antes, corridas_competitivas_antes,
                            faltas_antes, delta_total, pi_depois)
  values (c1, u[1], 'FIN', 1200, 'provisorio', 0, 0, 25, 1225), (c1, u[2], 'FIN', 1300, 'provisorio', 0, 0, 20, 1320),
         (c1, u[3], 'FIN', 1400, 'provisorio', 0, 0, 15, 1415),
         (c2, u[2], 'FIN', 1300, 'provisorio', 1, 0, 25, 1325), (c2, u[1], 'FIN', 1300, 'provisorio', 1, 0, 20, 1320),
         (c2, u[3], 'FIN', 1300, 'provisorio', 1, 0, 15, 1315),
         (c3, u[1], 'FIN', 1300, 'provisorio', 2, 0, 25, 1325), (c3, u[3], 'FIN', 1300, 'provisorio', 2, 0, 20, 1320),
         (c3, u[2], 'FIN', 1250, 'provisorio', 2, 0, 15, 1265);

  -- Presença: u1 confirmado em tudo (host); u2 confirmado só em um; u6 confirmado na corrida em que faltou
  lam := pg_temp.lobby(u[1], 'Selos amistosa', 'Daytona', 'amistosa');
  insert into inscricao (lobby_id, piloto_id, situacao, entrou_grid_em) values
    (l1, u[1], 'grid', now()), (l2, u[1], 'grid', now()), (l3, u[1], 'grid', now()), (lam, u[1], 'grid', now());
  insert into inscricao (lobby_id, piloto_id, situacao, entrou_grid_em, presenca_confirmada_em, confirmado_por) values
    (l1, u[2], 'grid', now(), now(), 'piloto'), (l1, u[6], 'grid', now(), now(), 'piloto');
  insert into inscricao (lobby_id, piloto_id, situacao, entrou_grid_em) values (l2, u[2], 'grid', now());

  -- Corrida em time: dupla 1 (u1, u2), dupla 2 (u3, u4) e trio 3 (u5, u6, u7)
  ltm := pg_temp.lobby(u[1], 'Selos time', 'Daytona', 'amistosa', 'escolha');
  insert into inscricao (lobby_id, piloto_id, situacao, entrou_grid_em, time_numero) values
    (ltm, u[1], 'grid', now(), 1), (ltm, u[2], 'grid', now(), 1), (ltm, u[3], 'grid', now(), 2), (ltm, u[4], 'grid', now(), 2),
    (ltm, u[5], 'grid', now(), 3), (ltm, u[6], 'grid', now(), 3), (ltm, u[7], 'grid', now(), 3);
  assert corrida_time_vencedor(ltm) is null, 'corrida em time sem resultado: ninguém venceu';
  perform pg_temp.corrida(ltm, 'amistosa', 'nenhum', jsonb_build_array(
    jsonb_build_array(u[3], 'FIN', 1, null), jsonb_build_array(u[1], 'FIN', 2, null),
    jsonb_build_array(u[2], 'FIN', 3, null), jsonb_build_array(u[5], 'FIN', 4, null),
    jsonb_build_array(u[6], 'FIN', 5, null), jsonb_build_array(u[7], 'FIN', 6, null),
    jsonb_build_array(u[4], 'DNF', null, null)));
  -- 6 terminaram: time 1 = 20 + 15 = 35; time 2 = 25 + 0 = 25; trio = média (10, 5, 0) × 2 = 10
  assert corrida_time_vencedor(ltm) = 1, 'time 1 vence pela soma, mesmo sem o 1º lugar';

  -- Turnos: o top 10% do turno 1 vale o título; a classificação inicial (turno 0) não
  insert into turno_classificacao (turno_numero, piloto_id, posicao, total, pi_fechamento, decil, percentual, divisao_nova, corridas_turno)
  values (0, u[3], 1, 10, 1500, 1, 10, 'ignicao', 3), (1, u[3], 1, 10, 1500, 1, 10, 'ignicao', 3),
         (1, u[1], 5, 10, 1300, 5, 50, 'chama', 3);

  -- Só o administrador vê com o módulo desligado
  update parametros set valor = 0 where chave = 'modulo_selos';
  perform pg_temp.como(u[1]);
  assert not ve_selos() and perfil_indicadores(u[1]) is null, 'módulo desligado: piloto não vê';
  perform pg_temp.como(u[7]);
  assert ve_selos() and perfil_indicadores(u[1]) is not null, 'módulo desligado: administrador vê';
  update parametros set valor = 1 where chave = 'modulo_selos';
  perform pg_temp.como(u[2]);
  assert ve_selos() and perfil_indicadores(u[1]) is not null, 'módulo ligado: todos veem, de qualquer piloto';
  assert perfil_indicadores(gen_random_uuid()) is null, 'piloto que não existe';

  -- Marcos
  assert pg_temp.marco(u[1], 'largada') = 3,   'largada: só as competitivas que valeram';
  assert pg_temp.marco(u[6], 'largada') = 2,   'largada: falta não conta';
  assert pg_temp.marco(u[4], 'largada') = 3,   'largada: DSQ conta';
  assert pg_temp.marco(u[1], 'vencedor') = 2,  'vitórias (a que virou amistosa não conta)';
  assert pg_temp.marco(u[2], 'vencedor') = 1,  'vitória do u2';
  assert pg_temp.marco(u[1], 'podio') = 3,     'pódios';
  assert pg_temp.marco(u[4], 'podio') = 0,     'sem pódio';
  assert pg_temp.marco(u[1], 'sequencia') = 3, 'sequência limpa inteira';
  assert pg_temp.marco(u[4], 'sequencia') = 1, 'DSQ quebra a sequência';
  assert pg_temp.marco(u[5], 'sequencia') = 2, 'DNF quebra a sequência';
  assert pg_temp.marco(u[6], 'sequencia') = 2, 'DNS quebra a sequência';
  assert pg_temp.marco(u[3], 'sequencia') = 3, 'a falta na que virou amistosa vem depois: recorde continua 3';
  assert pg_temp.marco(u[5], 'volta') = 1,     'volta roxa de quem abandonou';
  assert pg_temp.marco(u[1], 'volta') = 1,     'volta roxa empatada vale';
  assert pg_temp.marco(u[3], 'volta') = 1,     'volta roxa empatada vale para os dois';
  assert pg_temp.marco(u[2], 'volta') = 0,     'segunda melhor volta não vale';
  assert pg_temp.marco(u[4], 'volta') = 0,     'volta de desclassificado não vale; corrida sem volta não dá selo';
  assert pg_temp.marco(u[1], 'viajante') = 2,  'pistas diferentes (Spa escrita de dois jeitos é uma só)';
  assert pg_temp.marco(u[1], 'anfitriao') = 3, 'competitivas criadas com resultado';
  assert pg_temp.marco(u[2], 'anfitriao') = 0, 'quem não criou';
  assert pg_temp.marco(u[1], 'presenca') = 5,  'presença: 3 competitivas, 1 amistosa e 1 em time';
  assert pg_temp.marco(u[2], 'presenca') = 1,  'presença: sem confirmar não conta';
  assert pg_temp.marco(u[6], 'presenca') = 0,  'presença: confirmou e faltou não conta';
  assert pg_temp.marco(u[1], 'dupla') = 1 and pg_temp.marco(u[2], 'dupla') = 1, 'dupla vencedora';
  assert pg_temp.marco(u[3], 'dupla') = 0,     'chegou em 1º, mas a dupla perdeu';

  -- Títulos
  t := perfil_indicadores(u[1]) -> 'titulos';
  assert (t ->> 'zebra')::integer = 1, 'zebra: venceu com o menor PI do pódio (empate de PI não vale)';
  assert jsonb_array_length(t -> 'ignicao') = 0 and jsonb_array_length(t -> 'campeao') = 0, 'u1 sem os outros títulos';
  assert (perfil_indicadores(u[2]) -> 'titulos' ->> 'zebra')::integer = 0, 'venceu com PI igual: não é zebra';
  assert perfil_indicadores(u[3]) -> 'titulos' -> 'ignicao' = '[1]'::jsonb, 'Ignição só do turno 1';

  -- Campeão: campeonato terminado, com 2 etapas publicadas. O título aparece para quem não é do paddock.
  insert into paddock (nome, sigla, lider_id) values ('Selos Paddock', 'SLP', u[1]) returning id into pad;
  insert into paddock_membro (paddock_id, piloto_id, papel) values (pad, u[1], 'lider');
  insert into campeonato (paddock_id, criado_por, nome, categoria, etapas, pilotos, pontuacao, pontos, inscricoes_ate, inscricoes_fechadas_em)
  values (pad, u[1], 'Copa Selos', 'Gr.3', 2, 6, 'padrao', array[25,18,15,12,10,8,6,4,2,1], now() - interval '5 hours', now() - interval '4 hours')
  returning id into camp;
  for n in 1..6 loop
    insert into campeonato_inscricao (campeonato_id, piloto_id, numero) values (camp, u[n], 1);
  end loop;
  le1 := pg_temp.lobby(u[1], 'Copa Selos · Etapa 1', 'Spa', 'amistosa', null, pad);
  le2 := pg_temp.lobby(u[1], 'Copa Selos · Etapa 2', 'Monza', 'amistosa', null, pad);
  insert into campeonato_lobby (lobby_id, campeonato_id, etapa, numero) values (le1, camp, 1, 1), (le2, camp, 2, 1);
  for n in 1..2 loop
    perform pg_temp.corrida(case n when 1 then le1 else le2 end, 'amistosa', 'nenhum', jsonb_build_array(
      jsonb_build_array(u[4], 'FIN', 1, null), jsonb_build_array(u[1], 'FIN', 2, null),
      jsonb_build_array(u[2], 'FIN', 3, null), jsonb_build_array(u[3], 'FIN', 4, null),
      jsonb_build_array(u[5], 'FIN', 5, null), jsonb_build_array(u[6], 'FIN', 6, null)));
  end loop;
  update lobby set estado = 'publicado' where id = le1;
  assert jsonb_array_length(perfil_indicadores(u[4]) -> 'titulos' -> 'campeao') = 0, 'campeonato em andamento: sem título';
  update lobby set estado = 'publicado' where id = le2;
  assert (select encerrado_em is not null from campeonato where id = camp), 'campeonato terminou com a última etapa';

  perform pg_temp.como(u[2]);  -- u2 não é membro do paddock
  t := perfil_indicadores(u[4]) -> 'titulos' -> 'campeao';
  assert jsonb_array_length(t) = 1 and t -> 0 ->> 'nome' = 'Copa Selos' and t -> 0 ->> 'sigla' = 'SLP', 'u4 campeão, visto por quem não é do paddock';
  assert jsonb_array_length(perfil_indicadores(u[1]) -> 'titulos' -> 'campeao') = 0, 'vice não leva o título';
  assert not exists (select 1 from campeonato_classificacao(camp)), 'classificação do site continua só para membros';
  perform pg_temp.como(u[1]);
  assert (select count(*) from campeonato_classificacao(camp)) = 6, 'membro vê a classificação';
  assert pg_temp.marco(u[4], 'vencedor') = 0 and pg_temp.marco(u[4], 'largada') = 3, 'etapa de campeonato não conta nos marcos';

  -- Correção de resultado refaz a conta: u1 deixa de vencer a corrida 3
  update resultado_corrida set posicao = 2 where corrida_id = c3 and piloto_id = u[1];
  update resultado_corrida set posicao = 1 where corrida_id = c3 and piloto_id = u[3];
  assert pg_temp.marco(u[1], 'vencedor') = 1 and pg_temp.marco(u[3], 'vencedor') = 1, 'correção muda o indicador';

  raise exception 'OK: selos passou (dados de teste desfeitos)';
end $$;
