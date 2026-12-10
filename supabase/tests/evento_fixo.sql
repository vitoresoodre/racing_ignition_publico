-- Eventos automáticos fora durante o teste (ex.: VICE CITY BABY pega Daytona); desfeito no fim.
update evento set encerrado_em = now() where inclui_ate is not null and encerrado_em is null;

-- Teste do evento fixo com rodada por turno (especificação, seção 42.7).
--
-- Uso: npx supabase db query --linked -f supabase/tests/evento_fixo.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: evento fixo passou".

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

-- Regras com teste próprio ficam de fora: trava de horário (59); cobrança aberta (24/10).
update parametros set valor = 0 where chave = 'modulo_agenda';
update parametros set valor = 0 where chave in ('modulo_teste_plus', 'modulo_planos', 'modulo_avaliacao');

do $$
declare
  u      uuid[] := array[]::uuid[];
  conf   jsonb := '{"pneus_permitidos":["Corrida|Médio","Corrida|Macio"],"paradas":1,"qualificacao_min":10}';
  n_at   integer;
  lob1   uuid;
  lob2   uuid;
  lob3   uuid;
  serie  uuid;
  rod1   uuid;
  rod2   uuid;
  corr   uuid;
  linhas jsonb := '[]';
begin
  update parametros set valor = 1 where chave = 'modulo_pi';
  assert not exists (select 1 from corrida where pi_processado_em is null), 'fila do PI vazia antes do teste';

  -- O turno aberto termina amanhã (só neste teste): +2 h é deste turno, +3 dias do próximo.
  select numero into n_at from turno where fechado_em is null;
  update turno set fim = now() + interval '1 day' where numero = n_at;

  -- u1 host; u2..u6 grid; u7 administrador; u8 comissário
  for n in 1..8 loop
    u := u || gen_random_uuid();
    insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (u[n], format('eventofixo%s@racing-ignition.test', n),
            jsonb_build_object('aceite_termos', true, 'psn_id', format('EventoFixo_%s', n), 'nome_gt7', format('Fixo %s', n)),
            'authenticated', 'authenticated');
  end loop;
  update piloto set papel = 'administrador' where id = u[7];
  update piloto set papel = 'supervisor' where id = u[8];

  perform pg_temp.como(u[1]);
  lob1 := criar_lobby('Fixo corrida 1', 'Daytona', 'competitiva', 8, now() + interval '2 hours', 'Gr.3', p_configuracoes => conf);
  lob2 := criar_lobby('Fixo corrida 2', 'Daytona', 'competitiva', 8, now() + interval '3 days', 'Gr.3', p_configuracoes => conf);
  lob3 := criar_lobby('Fixo corrida 3', 'Daytona', 'competitiva', 8, now() + interval '40 days', 'Gr.3', p_configuracoes => conf);
  for n in 2..6 loop
    perform pg_temp.como(u[n]);
    perform entrar_lobby(lob1);
  end loop;

  -- Só o administrador; nome até 48
  perform pg_temp.como(u[1]);
  perform pg_temp.deve_falhar(format('select salvar_evento_serie(null, %L, 2, array[]::uuid[])', 'Coruja'), 'Só o administrador');
  perform pg_temp.como(u[7]);
  perform pg_temp.deve_falhar(format('select salvar_evento_serie(null, %L, 2, array[]::uuid[])', repeat('a', 49)), 'de 3 a 48');
  perform pg_temp.deve_falhar(format('select salvar_evento_serie(null, %L, 2, array[%L]::uuid[])', 'Coruja Teste', lob3), 'depois do próximo turno');

  -- Cada corrida vai para a rodada do turno da largada
  serie := salvar_evento_serie(null, ' Coruja   Teste ', 2, array[lob1, lob2]);
  assert (select nome from evento_serie where id = serie) = 'Coruja Teste', 'nome limpo';
  select id into rod1 from evento where serie_id = serie and turno_numero = n_at;
  select id into rod2 from evento where serie_id = serie and turno_numero = n_at + 1;
  assert (select nome from evento where id = rod1) = format('Coruja Teste · Turno %s', n_at), 'nome da rodada';
  assert exists (select 1 from evento_lobby where lobby_id = lob1 and evento_id = rod1), 'corrida 1 na rodada do turno aberto';
  assert exists (select 1 from evento_lobby where lobby_id = lob2 and evento_id = rod2), 'corrida 2 na rodada do próximo turno';
  assert evento_multiplicador(lob1) = 2, 'vale 2×';
  assert exists (select 1 from notificacao where usuario_id = u[2] and lobby_id = lob1 and tipo = 'lobby_alterado'
                 and texto like format('%%evento "Coruja Teste · Turno %s"%%valem 2×%%', n_at)), 'grid avisado';

  -- Um lobby, um evento
  perform pg_temp.deve_falhar(format('select salvar_evento(null, %L, 2, array[%L]::uuid[])', 'Outro', lob1), 'já está em outro evento');

  -- Adiado para o próximo turno: muda de rodada; para longe: sai
  update lobby set horario_largada = now() + interval '3 days' where id = lob1;
  assert exists (select 1 from evento_lobby where lobby_id = lob1 and evento_id = rod2), 'adiado muda de rodada';
  update lobby set horario_largada = now() + interval '2 hours' where id = lob1;
  assert exists (select 1 from evento_lobby where lobby_id = lob1 and evento_id = rod1), 'trazido de volta';
  update lobby set horario_largada = now() + interval '40 days' where id = lob2;
  assert not exists (select 1 from evento_lobby where lobby_id = lob2), 'longe demais sai';
  update lobby set horario_largada = now() + interval '3 days' where id = lob2;

  -- Multiplicador e nome mudam nas rodadas abertas; tirar da lista tira a corrida
  perform salvar_evento_serie(serie, 'Coruja Nova', 3, array[lob1]);
  assert (select multiplicador from evento where id = rod1) = 3, 'multiplicador nas rodadas abertas';
  assert (select nome from evento where id = rod1) = format('Coruja Nova · Turno %s', n_at), 'nome acompanha';
  perform salvar_evento_serie(serie, 'Coruja Nova', 3, array[lob1, lob2]);
  assert exists (select 1 from evento_lobby where lobby_id = lob2 and evento_id = rod2), 'corrida 2 de volta';

  -- Largou: o multiplicador da rodada não muda mais; a seguinte muda
  update lobby set horario_largada = now() - interval '2 hours', horario_original = now() - interval '2 hours' where id = lob1;
  perform salvar_evento_serie(serie, 'Coruja Nova', 2, array[lob2]);
  assert (select multiplicador from evento where id = rod1) = 3, 'rodada em andamento fica com o de antes';
  assert (select multiplicador from evento where id = rod2) = 2, 'rodada seguinte muda';
  assert exists (select 1 from evento_lobby where lobby_id = lob1), 'corrida que começou fica';
  perform pg_temp.deve_falhar(format('select excluir_evento_serie(%L)', serie), 'já teve corrida');

  -- Antes do fechamento do turno, a rodada não encerra à mão
  perform pg_temp.deve_falhar(format('select encerrar_evento(%L)', rod1), 'fecha sozinha');

  -- Resultado e PI (direto no histórico): u1 50, u2 40
  for n in 1..6 loop
    linhas := linhas || jsonb_build_array(jsonb_build_object('piloto_id', u[n], 'nome', format('EventoFixo_%s', n), 'posicao', n));
  end loop;
  perform pg_temp.como(u[8]);
  corr := publicar_resultado(lob1, linhas);
  insert into historico_pi (corrida_id, piloto_id, status, pi_antes, status_pi_antes, corridas_competitivas_antes,
                            faltas_antes, delta_total, pi_depois)
  values (corr, u[1], 'FIN', 1300, 'provisorio', 0, 0, 50, 1350),
         (corr, u[2], 'FIN', 1300, 'provisorio', 0, 0, 40, 1340);
  update corrida set pi_processado_em = now() where id = corr;

  -- Turno aberto ainda: nada encerra
  perform evento_serie_encerrar_pendentes();
  assert (select encerrado_em is null from evento where id = rod1), 'turno aberto: rodada aberta';

  -- Turno fechado: a rodada encerra sozinha e dá a insígnia
  update turno set fechado_em = now() where numero = n_at;
  perform evento_serie_encerrar_pendentes();
  assert (select encerrado_em is not null from evento where id = rod1), 'rodada encerrada sozinha';
  assert (select array_agg(piloto_id) from evento_selo where evento_id = rod1) = array[u[1]], 'insígnia para o primeiro';
  assert exists (select 1 from notificacao where usuario_id = u[1] and tipo = 'evento_selo'), 'campeão avisado';
  assert (select encerrado_em is null from evento where id = rod2), 'rodada seguinte segue aberta';

  -- Refazer a conta continua com o administrador
  update historico_pi set delta_total = 60 where corrida_id = corr and piloto_id = u[2];
  perform pg_temp.como(u[7]);
  perform encerrar_evento(rod1);
  assert (select array_agg(piloto_id) from evento_selo where evento_id = rod1) = array[u[2]], 'conta refeita';

  -- Faixa: vale além dos 7 dias, até o turno seguinte fechar
  update evento_selo set ganho_em = now() - interval '20 days' where evento_id = rod1;
  assert carta_faixa(u[2]) ->> 'nome' = format('Coruja Nova · Turno %s', n_at), 'faixa até o turno seguinte';
  if exists (select 1 from turno where numero = n_at + 1) then
    update turno set fechado_em = now() where numero = n_at + 1;
  else
    insert into turno (numero, inicio, fim, ordem_inicio, fechado_em)
    values (n_at + 1, now() + interval '1 day', now() + interval '31 days', 0, now());
  end if;
  assert carta_faixa(u[2]) is null, 'turno seguinte fechou: faixa sai';

  -- Rodada sem pontos (corrida cancelada): encerra sem insígnia
  perform pg_temp.como(u[1]);
  perform cancelar_lobby(lob2);
  perform evento_serie_encerrar_pendentes();
  assert (select encerrado_em is not null from evento where id = rod2), 'rodada sem pontos encerrada';
  assert not exists (select 1 from evento_selo where evento_id = rod2), 'sem insígnia';

  raise exception 'OK: evento fixo passou (dados de teste desfeitos)';
end $$;
