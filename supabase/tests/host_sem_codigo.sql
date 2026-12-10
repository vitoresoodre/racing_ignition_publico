-- Teste do lobby que chega ao início sem código da sala (especificação, seção 5.11).
--
-- Uso: npx supabase db query --linked -f supabase/tests/host_sem_codigo.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: host sem código passou".
-- O relógio é simulado mudando horario_largada e chamando tick() à mão.

create function pg_temp.como(p uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true);
end $$;

-- A trava de horário (seção 59) fica de fora deste teste: os lobbies dele são colados.
update parametros set valor = 0 where chave = 'modulo_agenda';

-- A fase de avaliação do novato (seção 68.4) fica de fora deste teste.
update parametros set valor = 0 where chave = 'modulo_avaliacao';

do $$
declare
  u       uuid[] := array[]::uuid[];
  sem     uuid;   -- competitiva com 6 no grid, sem código: cancela e pune o host
  curta   uuid;   -- competitiva abaixo do mínimo, sem código: só cancela (24/10, cálculo 4.8)
  amist   uuid;   -- amistosa sem código: só cancela (24/10, cálculo 4.8)
  com     uuid;   -- com código: começa normal
  so_canc uuid;   -- punição 0: só cancela
  deslig  uuid;   -- módulo desligado: começa normal, mesmo sem código
  v_pi    numeric;
  v_fila  boolean;
begin
  update parametros set valor = 1 where chave in ('modulo_pi', 'modulo_host_sem_codigo');
  update parametros set valor = 25 where chave = 'punicao_host_sem_codigo';
  update parametros set valor = 0 where chave in ('modulo_planos', 'amistosa_exige_resultado');
  update parametros set valor = 6 where chave = 'minimo_pilotos_competitiva';

  -- u1 host; u2..u6 completam os 6 do grid de "sem"; u7 e u8 na fila
  for n in 1..8 loop
    u := u || gen_random_uuid();
    insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (u[n], format('semcod%s@racing-ignition.test', n),
            jsonb_build_object('aceite_termos', true, 'psn_id', format('SemCodTeste_%s', n), 'nome_gt7', format('SemCod %s', n)),
            'authenticated', 'authenticated');
  end loop;

  perform pg_temp.como(u[1]);
  sem     := criar_lobby('SemCod Sem', 'Spa', 'competitiva', 6, now() + interval '2 hours', 'Gr.3',
               p_configuracoes => '{"pneus_permitidos":["Corrida|Médio"],"paradas":1,"qualificacao_min":10}');
  curta   := criar_lobby('SemCod Curta', 'Spa', 'competitiva', 6, now() + interval '2 hours', 'Gr.3',
               p_configuracoes => '{"pneus_permitidos":["Corrida|Médio"],"paradas":1,"qualificacao_min":10}');
  amist   := criar_lobby('SemCod Amistosa', 'Spa', 'amistosa', 8, now() + interval '2 hours');
  com     := criar_lobby('SemCod Com', 'Fuji', 'amistosa', 4, now() + interval '2 hours');
  so_canc := criar_lobby('SemCod Zero', 'Monza', 'amistosa', 4, now() + interval '2 hours');
  deslig  := criar_lobby('SemCod Desligado', 'Suzuka', 'amistosa', 4, now() + interval '2 hours');
  perform definir_codigo_sala(com, 'SALA12');
  for n in 2..8 loop
    perform pg_temp.como(u[n]);
    perform entrar_lobby(sem);   -- u2..u6 no grid (6 com o host); u7 e u8 na fila
    perform entrar_lobby(amist);
  end loop;
  for n in 2..4 loop
    perform pg_temp.como(u[n]);
    perform entrar_lobby(com);
  end loop;
  perform pg_temp.como(u[2]);
  perform entrar_lobby(curta);   -- 2 no grid: abaixo do mínimo
  select pi into v_pi from piloto where id = u[1];

  -- 1. 30 min antes: o host sem código é avisado da consequência
  update lobby set horario_largada = now() + interval '20 minutes', horario_original = now() + interval '20 minutes'
  where id in (sem, com, curta, amist);
  perform tick();
  assert exists (select 1 from notificacao where usuario_id = u[1] and lobby_id = sem and tipo = 'codigo_pendente'
                 and texto like '%cancelado e, com 6 ou mais pilotos no grid, você perde 25 PI.'), 'host avisado aos 30 min';
  assert exists (select 1 from notificacao where usuario_id = u[1] and lobby_id = amist and tipo = 'codigo_pendente'
                 and texto like '%o lobby é cancelado.'), 'amistosa: aviso sem PI';
  for n in 2..6 loop
    perform pg_temp.como(u[n]);
    perform confirmar_presenca(sem);
  end loop;
  assert not exists (select 1 from notificacao where lobby_id = com and tipo = 'codigo_pendente'), 'com código: sem aviso';

  -- 2. 5 min antes: último aviso ao host
  update lobby set horario_largada = now() + interval '3 minutes', horario_original = now() + interval '3 minutes'
  where id in (sem, com, curta, amist);
  perform tick();
  assert (select count(*) from notificacao where usuario_id = u[1] and lobby_id = sem and tipo = 'codigo_pendente') = 2,
    'host avisado de novo aos 5 min';

  -- 3. Início sem código: cancelado pelo sistema; só o host perde 25 PI; ninguém do grid é punido
  -- (os do grid confirmaram, para continuarem os 6 depois dos 5 min)
  update lobby set horario_largada = now() - interval '1 minute', horario_original = now() - interval '1 minute'
  where id in (sem, com, curta, amist);
  perform tick();
  assert (select estado = 'cancelado' and cancelado_por = 'sistema' and sem_codigo_em is not null and fechado_em is not null
          from lobby where id = sem), 'sem código: cancelado no início';
  assert (select status = 'cancelado' and sem_codigo_em is not null from lobby_status where id = sem), 'a tela enxerga o motivo';
  assert (select estado = 'agendado' and fechado_em is not null and sem_codigo_em is null from lobby where id = com),
    'com código: começou normal';
  assert exists (select 1 from pi_evento where tipo = 'sem_codigo' and lobby_id = sem and piloto_id = u[1] and valor = -25),
    'evento do PI do host';
  select not exists (select 1 from corrida where pi_processado_em is null) into v_fila;
  if v_fila then
    assert (select pi from piloto where id = u[1]) = v_pi - 25, 'host perdeu 25 PI';
    assert (select delta_total = -25 from historico_pi h join pi_evento e on e.id = h.evento_id
            where e.lobby_id = sem and h.piloto_id = u[1]), 'no histórico do PI do host';
  end if;
  assert not exists (select 1 from historico_pi where piloto_id = any (u[2:8])), 'grid e fila sem mudança de PI';
  assert not exists (select 1 from inscricao where lobby_id = sem and gera_dns), 'ninguém leva DNS';
  assert (select count(*) from notificacao where lobby_id = sem and tipo = 'lobby_cancelado' and usuario_id = any (u[2:8]))
       = (select count(*) from inscricao where lobby_id = sem and situacao in ('grid', 'fila') and piloto_id <> u[1])
    and exists (select 1 from inscricao where lobby_id = sem and situacao = 'fila'),
    'grid e fila avisados';
  assert exists (select 1 from notificacao where lobby_id = sem and tipo = 'lobby_cancelado' and usuario_id = u[1]
                 and texto like '%Você perdeu 25 PI.'), 'host avisado da punição';
  assert exists (select 1 from lobby_registro where lobby_id = sem and evento = 'sem_codigo'), 'anotado no registro';

  -- 3a. Competitiva abaixo do mínimo e amistosa: canceladas, sem punição (24/10, cálculo 4.8)
  assert (select estado = 'cancelado' and sem_codigo_em is not null from lobby where id = curta), 'curta: cancelada';
  assert not exists (select 1 from pi_evento where lobby_id = curta), 'curta: host sem punição';
  assert exists (select 1 from notificacao where lobby_id = curta and tipo = 'lobby_cancelado' and usuario_id = u[1]
                 and texto like '%não tinha os 6 pilotos da competitiva, você não perdeu PI.'), 'curta: host avisado sem punição';
  assert exists (select 1 from lobby_registro where lobby_id = curta and evento = 'sem_codigo' and detalhe like '%host sem punição'),
    'curta: anotado no registro';
  assert (select estado = 'cancelado' and sem_codigo_em is not null from lobby where id = amist), 'amistosa: cancelada';
  assert not exists (select 1 from pi_evento where lobby_id = amist), 'amistosa: host sem punição';
  assert exists (select 1 from notificacao where lobby_id = amist and tipo = 'lobby_cancelado' and usuario_id = u[1]
                 and texto not like '%PI%'), 'amistosa: aviso ao host sem falar de PI';

  -- 4. Punição 0: só cancela, sem evento do PI
  update parametros set valor = 0 where chave = 'punicao_host_sem_codigo';
  update lobby set horario_largada = now() - interval '1 minute', horario_original = now() - interval '1 minute' where id = so_canc;
  perform tick();
  assert (select estado = 'cancelado' and sem_codigo_em is not null from lobby where id = so_canc), 'punição 0: cancelado';
  assert not exists (select 1 from pi_evento where lobby_id = so_canc), 'punição 0: sem evento do PI';

  -- 5. Módulo desligado: começa normal, mesmo sem código
  update parametros set valor = 0 where chave = 'modulo_host_sem_codigo';
  update lobby set horario_largada = now() - interval '1 minute', horario_original = now() - interval '1 minute' where id = deslig;
  perform tick();
  assert (select estado = 'agendado' and fechado_em is not null and sem_codigo_em is null from lobby where id = deslig),
    'módulo desligado: começou normal';

  raise exception 'OK: host sem código passou';
end $$;
