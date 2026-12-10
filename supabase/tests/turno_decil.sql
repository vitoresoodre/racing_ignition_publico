-- Teste dos turnos do PI (seção 30 da especificação): fechamento por decil,
-- desempates, avisos, histórico, reinício suave, correção atravessando o
-- reinício e modo_divisao 0 e 1.
--
-- Uso: npx supabase db query --linked -f supabase/tests/turno_decil.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: turno passou".
-- Os pilotos reais ficam fora do ranking durante o teste (última competitiva
-- antiga), também desfeito no fim.

create function pg_temp.como(p uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true);
end $$;

-- Variação de PI para pi_aplicar (o cálculo em TypeScript é substituído por valores à mão).
create function pg_temp.var(p uuid, antes numeric, corridas integer, delta numeric,
                            st_pi text, div text) returns jsonb language sql as $$
  select jsonb_build_object(
    'piloto_id', p, 'status', 'FIN', 'pi_antes', antes, 'corridas_antes', corridas,
    'k_usado', 32, 'media_confrontos', 0, 'delta_confrontos', delta, 'penalidade', 0,
    'delta_total', delta, 'pi_depois', antes + delta, 'corridas_depois', corridas + 1,
    'status_pi_depois', st_pi, 'divisao_depois', div, 'faltas_depois', 0)
$$;

-- Corrida competitiva gravada direto (lobby amistoso de apoio; o PI não importa aqui).
create function pg_temp.corrida(p_host uuid, p_ordem uuid[], p_dnf uuid[] default '{}',
                                p_processada boolean default true) returns uuid language plpgsql as $$
declare
  l uuid;
  c uuid;
begin
  perform pg_temp.como(p_host);
  l := criar_lobby('Teste Turno', 'Spa', 'amistosa', 16, now() + interval '2 hours', null, null, false);
  insert into corrida (lobby_id, tipo_final, publicado_por, modo_pi, pi_processado_em)
  values (l, 'competitiva', p_host, 'completo', case when p_processada then now() end)
  returning id into c;
  insert into resultado_corrida (corrida_id, piloto_id, nome_informado, posicao, status)
  select c, x.p, 'x', x.n, 'FIN' from unnest(p_ordem) with ordinality x(p, n);
  insert into resultado_corrida (corrida_id, piloto_id, nome_informado, posicao, status)
  select c, x.p, 'x', null, 'DNF' from unnest(p_dnf) x(p);
  return c;
end $$;

-- A trava de horário (seção 59) fica de fora deste teste: os lobbies dele são colados.
update parametros set valor = 0 where chave = 'modulo_agenda';

-- A fase de avaliação do novato (seção 68.4) fica de fora deste teste.
update parametros set valor = 0 where chave = 'modulo_avaliacao';

do $$
declare
  u    uuid[] := array[]::uuid[];
  r1 uuid; r2 uuid; r3 uuid; r4 uuid; r5 uuid;
  t1   turno;
  prox jsonb;
  v_ev bigint;
begin
  update parametros set valor = 1 where chave = 'modulo_pi';
  update parametros set valor = 1 where chave = 'modo_divisao';
  update parametros set valor = 1300 where chave = 'pi_inicial';
  -- As contas deste teste nascem em 1300 (o PI de entrada de verdade é 1200, testado em pi_entrada.sql).
  update parametros set valor = 1300 where chave = 'pi_entrada';
  update parametros set valor = 0.5 where chave = 'turno_compressao';
  update parametros set valor = 30 where chave = 'janela_ranking_dias';
  update parametros set valor = 0 where chave = 'modulo_planos';

  select * into t1 from turno where fechado_em is null;
  assert t1.numero is not null, 'há um turno aberto';

  -- u1..u10 no ranking, u11 nunca correu (fundador, Chama), u12 inativo (Combustão)
  for n in 1..12 loop
    u := u || gen_random_uuid();
    insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (u[n], format('turno%s@racing-ignition.test', n),
            jsonb_build_object('aceite_termos', true, 'psn_id', format('TurnoTeste_%s', n), 'nome_gt7', format('Turno %s', n)),
            'authenticated', 'authenticated');
  end loop;
  assert (select pi from piloto where id = u[1]) = 1300, 'conta nova nasce com o PI inicial 1300';

  -- Pilotos reais fora do ranking durante o teste.
  update piloto set ultima_competitiva_em = now() - interval '90 days'
  where ultima_competitiva_em is not null and not (id = any (u));

  update piloto p set pi = x.pi, corridas_competitivas = x.corridas, status_pi = x.st::status_pi,
                      divisao = x.div::divisao, ultima_competitiva_em = x.ult
  from (values
    (1, 1700, 10, 'estabelecido', 'chama', now()),
    (2, 1650, 10, 'estabelecido', 'chama', now()),
    (3, 1600, 10, 'estabelecido', 'chama', now()),
    (4, 1600, 10, 'estabelecido', 'chama', now()),
    (5, 1500, 10, 'estabelecido', 'chama', now()),
    (6, 1500, 10, 'estabelecido', 'chama', now()),
    (7, 1400, 10, 'estabelecido', 'chama', now()),
    (8, 1400, 10, 'estabelecido', 'chama', now()),
    (9, 1350, 2, 'provisorio', null, now()),
    (10, 1250, 1, 'provisorio', null, now()),
    (11, 1300, 0, 'estabelecido', 'chama', null),
    (12, 1600, 3, 'estabelecido', 'combustao', now() - interval '40 days')
  ) as x(n, pi, corridas, st, div, ult)
  where p.id = u[x.n];
  -- desempate c: u8 chegou antes ao PI 1400
  update piloto set pi_atualizado_em = now() where id = u[7];
  update piloto set pi_atualizado_em = now() - interval '1 day' where id = u[8];

  -- Ranking com 1 corrida: o provisório u10 (1 competitiva) entra; u11 e u12 não.
  assert (select count(*) from ranking where id = any (u)) = 10, 'ranking: 10 com competitiva nos últimos 30 dias';
  assert exists (select 1 from ranking where id = u[10] and status_pi = 'provisorio'), 'provisório com 1 corrida no ranking';
  assert not exists (select 1 from ranking where id in (u[11], u[12])), 'sem corrida e inativo fora';

  -- Corridas do turno: r1 (todos; u7 e u8 DNF), r2 (u4 e u2: u4 com 2 no turno)
  r1 := pg_temp.corrida(u[1], array[u[6], u[5], u[1], u[2], u[3], u[4], u[9], u[10]], array[u[7], u[8]]);
  r2 := pg_temp.corrida(u[1], array[u[4], u[2]]);
  -- r3: u9 e u10, ainda na fila do PI (o fechamento espera)
  r3 := pg_temp.corrida(u[1], array[u[9], u[10]], p_processada => false);

  update turno set inicio = now() - interval '30 days', fim = now() - interval '1 second' where numero = t1.numero;
  perform tick();
  assert (select fechado_em is null from turno where numero = t1.numero), 'fila do PI cheia: o fechamento espera';

  prox := pi_proxima_corrida();
  assert (prox ->> 'corrida_id')::uuid = r3, 'r3 é a próxima da fila';
  -- modo 1: a divisão mandada pela Edge Function é ignorada
  perform pi_aplicar(r3, jsonb_build_array(
    pg_temp.var(u[9], 1350, 2, 10, 'provisorio', 'ignicao'),
    pg_temp.var(u[10], 1250, 1, -10, 'provisorio', null)));
  assert (select pi = 1360 and divisao is null from piloto where id = u[9]), 'modo 1: corrida não dá divisão';

  -- ===== Fechamento do turno =====
  perform tick();
  assert (select fechado_em is not null and ranking_total = 10 from turno where numero = t1.numero),
    'turno fechado com o total do ranking';
  assert (select count(*) from turno_classificacao where turno_numero = t1.numero and not (piloto_id = any (u))) = 0,
    'pilotos reais fora do ranking não são classificados';
  assert (select inicio = (select fim from turno where numero = t1.numero)
             and fim = inicio + interval '30 days' and fechado_em is null and ordem_inicio = (select max(ordem) from corrida)
          from turno where numero = t1.numero + 1), 'turno seguinte aberto, a partir do fim do anterior';

  -- Posições com os desempates: a (u4 > u3), b (u6 > u5), c (u8 > u7)
  assert (select array_agg(piloto_id order by posicao) from turno_classificacao where turno_numero = t1.numero)
       = array[u[1], u[2], u[4], u[3], u[6], u[5], u[8], u[7], u[9], u[10]], 'ordem do fechamento com desempates';
  assert (select array_agg(divisao_nova::text order by posicao) from turno_classificacao where turno_numero = t1.numero)
       = array['ignicao', 'combustao', 'combustao', 'chama', 'chama', 'chama', 'faisca', 'faisca', 'faisca', 'faisca'],
    '10 pilotos: 1 / 2 / 3 / 4';
  assert (select percentual = 10 and decil = 1 and total = 10 and divisao_anterior = 'chama' and pi_fechamento = 1700
                 and pi_reinicio = 1500 and corridas_turno = 1
          from turno_classificacao where turno_numero = t1.numero and piloto_id = u[1]), 'linha do 1º';
  assert (select corridas_turno = 2 from turno_classificacao where turno_numero = t1.numero and piloto_id = u[4]),
    'u4 com 2 corridas no turno';
  assert (select resultado_medio = 0.1 from turno_classificacao where turno_numero = t1.numero and piloto_id = u[6]),
    'resultado médio: 1º de 10 = 0,1';
  assert (select resultado_medio = 1 from turno_classificacao where turno_numero = t1.numero and piloto_id = u[7]),
    'DNF conta como último';
  assert (select percentual = 100 and decil = 10 and divisao_anterior is null
          from turno_classificacao where turno_numero = t1.numero and piloto_id = u[10]), 'linha do último';

  -- Divisões gravadas; fora do ranking fica sem divisão
  assert (select divisao from piloto where id = u[1]) = 'ignicao', 'u1 na Ignição';
  assert (select divisao from piloto where id = u[9]) = 'faisca', 'provisório ganha divisão no fechamento';
  assert (select divisao is null from piloto where id = u[11]), 'nunca correu: sem divisão';
  assert (select divisao is null from piloto where id = u[12]), 'inativo: sem divisão';

  -- Reinício suave (1300 + 0,5 × (PI − 1300)), inclusive inativos; provisório/estabelecido não muda
  assert (select array_agg(pi order by n) from piloto, unnest(u) with ordinality x(id, n) where piloto.id = x.id)
       = array[1500, 1475, 1450, 1450, 1400, 1400, 1350, 1350, 1330, 1270, 1300, 1450]::numeric[],
    'PI depois do reinício';
  assert (select status_pi = 'provisorio' and corridas_competitivas = 3 from piloto where id = u[9]),
    'reinício não mexe em corridas nem no provisório';
  select id into v_ev from pi_evento where tipo = 'reinicio' and turno_numero = t1.numero + 1;
  assert (select count(*) from historico_pi where evento_id = v_ev and piloto_id = any (u)) = 11,
    'reinício no histórico de quem mudou (u11 já estava em 1300)';
  assert (select pi_antes = 1700 and pi_depois = 1500 and delta_total = -200 and corrida_id is null and status is null
          from historico_pi where evento_id = v_ev and piloto_id = u[1]), 'linha do reinício no histórico';
  assert (select bool_and(versao_calculo = param('versao_calculo_pi')) from historico_pi where evento_id = v_ev)
     and (select bool_and(versao_calculo = param('versao_calculo_pi')) from turno_classificacao where turno_numero = t1.numero),
    'linhas novas guardam a versão do cálculo em vigor';

  -- Avisos
  assert (select count(*) from notificacao where tipo = 'turno_fechado' and usuario_id = any (u)) = 12,
    'classificados + quem perdeu a divisão ou teve o PI ajustado';
  assert (select texto from notificacao where tipo = 'turno_fechado' and usuario_id = u[1])
       = format('Turno %s fechado: você subiu para a Ignição (Top 10%%). Turno %s começou: seu PI foi de 1700 para 1500 (todos se aproximam do meio, a ordem se mantém).',
                t1.numero, t1.numero + 1), 'aviso do 1º';
  assert (select texto from notificacao where tipo = 'turno_fechado' and usuario_id = u[3]) like '%você ficou na Chama (Top 40%%)%', 'ficou';
  assert (select texto from notificacao where tipo = 'turno_fechado' and usuario_id = u[7]) like '%você desceu para a Faísca%', 'desceu';
  assert (select texto from notificacao where tipo = 'turno_fechado' and usuario_id = u[10]) like '%você entrou na Faísca (Top 100%%)%', 'entrou';
  assert (select texto from notificacao where tipo = 'turno_fechado' and usuario_id = u[11]) like '%fora do ranking%saiu da Chama%'
     and (select texto from notificacao where tipo = 'turno_fechado' and usuario_id = u[11]) not like '%seu PI foi%', 'sem corrida: perde a divisão, PI igual';
  assert (select texto from notificacao where tipo = 'turno_fechado' and usuario_id = u[12]) like '%saiu da Combustão%PI foi de 1600 para 1450%', 'inativo';

  -- Ranking mostra o Top X% do último fechamento
  assert (select percentual = 10 and turno_numero = t1.numero and divisao = 'ignicao' from ranking where id = u[1]), 'ranking com Top X%';

  -- ===== Correção de uma corrida de antes do reinício (u10 passa a vencer r3) =====
  perform pi_desfazer_desde((select ordem from corrida where id = r3));
  assert (select pi = 1350 and corridas_competitivas = 2 and divisao = 'faisca' from piloto where id = u[9]),
    'desfaz reinício e corrida; a divisão do fechamento fica';
  assert (select pi = 1700 from piloto where id = u[1]), 'reinício de quem não correu r3 também é desfeito';
  assert (select aplicado_em is null from pi_evento where id = v_ev), 'reinício volta a ficar pendente';
  prox := pi_proxima_corrida();
  assert (prox ->> 'corrida_id')::uuid = r3, 'r3 volta antes do reinício';
  perform pi_aplicar(r3, jsonb_build_array(
    pg_temp.var(u[9], 1350, 2, -10, 'provisorio', null),
    pg_temp.var(u[10], 1250, 1, 10, 'provisorio', null)));
  assert pi_proxima_corrida() is null, 'fila vazia: reinício reaplicado';
  assert (select array_agg(pi order by n) from piloto, unnest(u) with ordinality x(id, n) where piloto.id = x.id)
       = array[1500, 1475, 1450, 1450, 1400, 1400, 1350, 1350, 1320, 1280, 1300, 1450]::numeric[],
    'PI depois da correção: r3 corrigida e o reinício na mesma posição';
  assert (select count(*) from notificacao where tipo = 'pi_recalculado' and usuario_id = any (u)) = 2,
    'avisa só quem teve o PI alterado pela correção (u9 e u10)';
  assert (select divisao from piloto where id = u[10]) = 'faisca', 'correção não mexe na divisão (modo 1)';

  -- ===== Comissário anula r3: sem corrida na fila, o tick reaplica o reinício =====
  update piloto set papel = 'supervisor' where id = u[1];
  perform pg_temp.como(u[1]);
  perform mudar_para_amistosa(r3);
  assert (select pi = 1350 from piloto where id = u[9]), 'anulação desfaz r3 e o reinício';
  perform tick();
  assert (select pi from piloto where id = u[9]) = 1325 and (select pi from piloto where id = u[10]) = 1275,
    'tick reaplica o reinício pendente';
  assert (select fechado_em is null from turno where numero = t1.numero + 1), 'turno novo continua aberto';

  -- ===== modo_divisao 0 (modelo antigo) =====
  update parametros set valor = 0 where chave = 'modo_divisao';
  assert not exists (select 1 from ranking where id = u[10]), 'modo 0: provisório fora do ranking';
  assert exists (select 1 from ranking where id = u[1]), 'modo 0: estabelecido ativo no ranking';
  r4 := pg_temp.corrida(u[1], array[u[1], u[2]], p_processada => false);
  perform pi_proxima_corrida();
  perform pi_aplicar(r4, jsonb_build_array(
    pg_temp.var(u[1], 1500, 10, 5, 'estabelecido', 'chama'),
    pg_temp.var(u[2], 1475, 10, -5, 'estabelecido', 'chama')));
  assert (select divisao from piloto where id = u[1]) = 'chama', 'modo 0: a corrida grava a divisão da faixa';
  update turno set inicio = now() - interval '30 days', fim = now() - interval '1 second' where numero = t1.numero + 1;
  perform tick();
  assert (select fechado_em is null from turno where numero = t1.numero + 1), 'modo 0: turno não fecha';

  -- ===== modo 1 de novo, compressão 1 (reinício desligado) =====
  update parametros set valor = 1 where chave = 'modo_divisao';
  update parametros set valor = 1 where chave = 'turno_compressao';
  r5 := pg_temp.corrida(u[1], array[u[2], u[1]], p_processada => false);
  perform pi_proxima_corrida();
  perform pi_aplicar(r5, jsonb_build_array(
    pg_temp.var(u[2], 1470, 11, 5, 'estabelecido', 'ignicao'),
    pg_temp.var(u[1], 1505, 11, -5, 'estabelecido', 'ignicao')));
  assert (select divisao from piloto where id = u[1]) = 'chama', 'modo 1: corrida não mexe na divisão';
  perform tick();
  assert (select fechado_em is not null from turno where numero = t1.numero + 1), 'segundo turno fechado';
  assert (select pi from piloto where id = u[1]) = 1500, 'compressão 1: PI não muda';
  assert not exists (select 1 from historico_pi h join pi_evento e on e.id = h.evento_id
                     where e.turno_numero = t1.numero + 2), 'compressão 1: nada no histórico';
  assert (select texto from notificacao where tipo = 'turno_fechado' and usuario_id = u[1]
          order by id desc limit 1) like format('%%Turno %s começou.', t1.numero + 2), 'aviso sem reinício';
  assert (select corridas_turno = 2 from turno_classificacao where turno_numero = t1.numero + 1 and piloto_id = u[1]),
    'corridas do segundo turno contadas a partir do fim do primeiro';

  -- ===== Atualização diária das divisões (seção 30.13) =====
  select * into t1 from turno where fechado_em is null;
  assert (select count(*) from ranking where id = any (u)) = 10, 'diária: 10 no ranking';
  assert (select divisao from piloto where id = u[10]) = 'faisca' and (select divisao from piloto where id = u[1]) = 'ignicao',
    'diária: ponto de partida';
  update piloto set pi = 1900 where id = u[10];
  perform tick();
  assert (select divisao from piloto where id = u[10]) = 'faisca', 'o fechamento de hoje já valeu como a atualização do dia';

  update turno set fechado_em = fechado_em - interval '2 days' where fechado_em is not null;
  r5 := pg_temp.corrida(u[1], array[u[1]], p_processada => false);
  perform tick();
  assert (select divisao from piloto where id = u[10]) = 'faisca', 'diária: espera a fila do PI esvaziar';
  delete from corrida where id = r5;

  update parametros set valor = 0 where chave = 'divisao_diaria';
  perform tick();
  assert (select divisao from piloto where id = u[10]) = 'faisca', 'divisao_diaria 0: só no fechamento';
  update parametros set valor = 1 where chave = 'divisao_diaria';

  perform tick();
  assert (select divisao = 'ignicao' and percentual = 10 from ranking where id = u[10]), 'diária: sobe com o PI de agora';
  assert (select divisao = 'combustao' and percentual = 20 from ranking where id = u[1]), 'diária: quem foi passado desce';
  assert (select texto from notificacao where usuario_id = u[10] order by id desc limit 1)
       = 'Divisões atualizadas: você subiu para a Ignição (Top 10%).', 'diária: aviso de quem subiu';
  assert (select texto from notificacao where usuario_id = u[1] order by id desc limit 1)
       = 'Divisões atualizadas: você desceu para a Combustão (Top 20%).', 'diária: aviso de quem desceu';
  assert (select count(*) from notificacao where usuario_id = any (u) and texto like 'Divisões atualizadas:%')
       = (select count(*) from turno_classificacao tc join piloto p on p.id = tc.piloto_id
          where tc.turno_numero = t1.numero - 1 and tc.piloto_id = any (u) and p.divisao <> tc.divisao_nova),
    'diária: avisa só quem mudou de divisão';
  assert (select pi from piloto where id = u[10]) = 1900, 'diária: não mexe no PI';
  assert (select divisoes_em is not null and fechado_em is null from turno where numero = t1.numero)
     and not exists (select 1 from turno_classificacao where turno_numero = t1.numero),
    'diária: o turno continua aberto, sem selo novo';

  -- No mesmo dia não roda de novo; no dia seguinte, quem saiu do ranking fica sem divisão.
  update piloto set pi = 1000 where id = u[10];
  update piloto set ultima_competitiva_em = now() - interval '40 days' where id = u[2];
  perform tick();
  assert (select divisao from piloto where id = u[10]) = 'ignicao' and (select divisao is not null from piloto where id = u[2]),
    'diária: uma vez por dia';
  update turno set divisoes_em = divisoes_em - interval '1 day' where numero = t1.numero;
  perform tick();
  assert (select divisao = 'faisca' and percentual = 100 from ranking where id = u[10]), 'diária: desce no dia seguinte';
  assert (select divisao is null and divisao_percentual is null from piloto where id = u[2]), 'diária: fora do ranking, sem divisão';
  assert (select texto from notificacao where usuario_id = u[2] order by id desc limit 1)
       like 'Divisões atualizadas: você ficou fora do ranking (sem competitiva nos últimos 30 dias) e saiu da %', 'diária: aviso de quem saiu';
  update piloto set ultima_competitiva_em = now() where id = u[2];

  -- ===== Seção 31: DNS que aparece no print fora da lista do lobby vai marcado para a Edge Function =====
  r5 := pg_temp.corrida(u[1], array[u[1]], p_processada => false);
  insert into resultado_corrida (corrida_id, piloto_id, nome_informado, posicao, status)
  values (r5, u[2], 'x', null, 'DNS'), (r5, u[3], 'x', null, 'DNS');
  update corrida set fora_do_lobby = array['  turnoteste_2 '] where id = r5;
  prox := pi_proxima_corrida();
  assert (prox ->> 'corrida_id')::uuid = r5, 'r5 na fila';
  assert (select bool_and(case x ->> 'piloto_id' when u[2]::text then (x ->> 'correu_fora_da_lista')::boolean
                                                 else not (x ->> 'correu_fora_da_lista')::boolean end)
          from jsonb_array_elements(prox -> 'participantes') x), 'só o DNS que aparece no print vai marcado';

  raise exception 'OK: turno passou';
end $$;
