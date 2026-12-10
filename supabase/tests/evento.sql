-- Eventos automáticos fora durante o teste (ex.: VICE CITY BABY pega Daytona); desfeito no fim.
update evento set encerrado_em = now() where inclui_ate is not null and encerrado_em is null;

-- Teste do Evento (especificação, seção 42).
--
-- Uso: npx supabase db query --linked -f supabase/tests/evento.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: evento passou".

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
-- A competitiva com carro livre (seção 75) fica como só do administrador.
update parametros set valor = 0 where chave in ('modulo_agenda', 'modulo_carro_livre');

-- A fase de avaliação do novato (seção 68.4) fica de fora deste teste.
update parametros set valor = 0 where chave = 'modulo_avaliacao';

do $$
declare
  u      uuid[] := array[]::uuid[];
  conf   jsonb := '{"pneus_permitidos":["Corrida|Médio","Corrida|Macio"],"paradas":1,"pp_maximo":600}';
  lob    uuid;
  lob2   uuid;
  amis   uuid;
  livre  uuid;
  ev     uuid;
  ev2    uuid;
  ev3    uuid;
  corr   uuid;
  prox   jsonb;
  linhas jsonb := '[]';
begin
  update parametros set valor = 1 where chave = 'modulo_pi';
  -- A fila do PI precisa estar vazia para a corrida do teste ser a próxima.
  assert not exists (select 1 from corrida where pi_processado_em is null), 'fila do PI vazia antes do teste';

  -- u1 host; u2..u6 grid; u7 administrador; u8 comissário (publica sem print)
  for n in 1..8 loop
    u := u || gen_random_uuid();
    insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (u[n], format('evento%s@racing-ignition.test', n),
            jsonb_build_object('aceite_termos', true, 'psn_id', format('EventoTeste_%s', n), 'nome_gt7', format('Evento %s', n)),
            'authenticated', 'authenticated');
  end loop;
  update piloto set papel = 'administrador' where id = u[7];
  update piloto set papel = 'supervisor' where id = u[8];

  perform pg_temp.como(u[1]);
  lob  := criar_lobby('Evento corrida 1', 'Daytona', 'competitiva', 8, now() + interval '2 hours', 'Gr.3', p_configuracoes => conf);
  lob2 := criar_lobby('Evento corrida 2', 'Daytona', 'competitiva', 8, now() + interval '3 hours', 'Gr.3', p_configuracoes => conf);
  amis := criar_lobby('Evento amistosa', 'Daytona', 'amistosa', 8, now() + interval '2 hours');
  for n in 2..6 loop
    perform pg_temp.como(u[n]);
    perform entrar_lobby(lob);
  end loop;

  -- Competitiva com carro livre e sem BoP: só o administrador (seção 43)
  perform pg_temp.deve_falhar(format($q$select criar_lobby('Livre', 'Daytona', 'competitiva', 8, now() + interval '2 hours', null, p_bop => false, p_configuracoes => %L)$q$, conf),
    'exige uma categoria');
  perform pg_temp.como(u[7]);
  livre := criar_lobby('Competitiva livre', 'Daytona', 'competitiva', 8, now() + interval '2 hours', null, p_bop => false, p_configuracoes => conf);
  assert (select categoria is null and not bop and tipo = 'competitiva' from lobby where id = livre), 'competitiva livre e sem BoP';
  perform editar_lobby(livre, 'Competitiva livre 2', 'Daytona', 8, null, p_bop => false, p_configuracoes => conf);
  assert (select categoria is null and not bop from lobby where id = livre), 'editar mantém livre e sem BoP';
  perform salvar_lobby_de(livre, 'Modelo livre');
  assert (select categoria is null and not bop and tipo = 'competitiva' from lobby_salvo where piloto_id = u[7] and nome = 'Modelo livre'),
    'competitiva livre vira modelo';

  -- Só o administrador; nome, multiplicador e tipo do lobby conferidos
  perform pg_temp.como(u[1]);
  perform pg_temp.deve_falhar(format('select salvar_evento(null, %L, 2, array[%L]::uuid[])', 'Ignition 500', lob), 'Só o administrador');
  perform pg_temp.como(u[7]);
  perform pg_temp.deve_falhar(format('select salvar_evento(null, %L, 2, array[%L]::uuid[])', 'ab', lob), 'de 3 a 60');
  perform pg_temp.deve_falhar(format('select salvar_evento(null, %L, 1, array[%L]::uuid[])', 'Ignition 500', lob), 'Multiplicador');
  perform pg_temp.deve_falhar(format('select salvar_evento(null, %L, 9, array[%L]::uuid[])', 'Ignition 500', lob), 'Multiplicador');
  perform pg_temp.deve_falhar(format('select salvar_evento(null, %L, 2, array[%L]::uuid[])', 'Ignition 500', amis), 'não é competitiva');

  ev := salvar_evento(null, '  Ignition   500 ', 2, array[lob, lob2]);
  assert (select nome from evento where id = ev) = 'Ignition 500', 'nome limpo';
  assert (select count(*) from evento_lobby where evento_id = ev) = 2, 'dois lobbies no evento';
  assert exists (select 1 from notificacao where usuario_id = u[2] and lobby_id = lob and tipo = 'lobby_alterado'
                 and texto like '%evento "Ignition 500"%valem 2×%'), 'grid avisado da entrada';

  -- Um lobby só fica em um evento; tirar da lista avisa
  perform pg_temp.deve_falhar(format('select salvar_evento(null, %L, 1.5, array[%L]::uuid[])', 'Outro evento', lob2), 'já está em outro evento');
  perform salvar_evento(ev, 'Ignition 500', 2, array[lob]);
  assert not exists (select 1 from evento_lobby where lobby_id = lob2), 'lobby 2 saiu';
  ev2 := salvar_evento(null, 'Outro evento', 1.5, array[lob2]);
  perform excluir_evento(ev2);
  assert not exists (select 1 from evento where id = ev2), 'evento sem corrida excluído';

  -- Depois da largada: não entra, não sai, multiplicador e exclusão travados
  update lobby set horario_largada = now() - interval '2 hours', horario_original = now() - interval '2 hours' where id = lob;
  perform salvar_evento(ev, 'Ignition 500', 2, array[]::uuid[]);
  assert exists (select 1 from evento_lobby where lobby_id = lob), 'lobby que começou fica no evento';
  perform pg_temp.deve_falhar(format('select salvar_evento(%L, %L, 3, array[]::uuid[])', ev, 'Ignition 500'), 'multiplicador não muda');
  perform pg_temp.deve_falhar(format('select excluir_evento(%L)', ev), 'já teve corrida');
  perform pg_temp.deve_falhar(format('select encerrar_evento(%L)', ev), 'sem resultado publicado');

  -- Resultado publicado: a fila do PI entrega os pontos da posição em dobro
  for n in 1..6 loop
    linhas := linhas || jsonb_build_array(jsonb_build_object('piloto_id', u[n], 'nome', format('EventoTeste_%s', n), 'posicao', n));
  end loop;
  perform pg_temp.como(u[8]);
  corr := publicar_resultado(lob, linhas);
  prox := pi_proxima_corrida();
  assert prox ->> 'corrida_id' = corr::text, 'corrida do evento na fila';
  assert (prox -> 'parametros' ->> 'pontos_maximo')::numeric = 2 * param('pontos_maximo'), 'pontos da posição em dobro';
  assert (prox -> 'parametros' ->> 'pontos_dnf')::numeric = param('pontos_dnf'), 'DNF igual';
  assert (prox -> 'parametros' ->> 'pontos_dns')::numeric = param('pontos_dns'), 'DNS igual';

  -- PI processado (aqui, direto no histórico): u1 fez 50, u2 fez 40
  insert into historico_pi (corrida_id, piloto_id, status, pi_antes, status_pi_antes, corridas_competitivas_antes,
                            faltas_antes, delta_total, pi_depois)
  values (corr, u[1], 'FIN', 1300, 'provisorio', 0, 0, 50, 1350),
         (corr, u[2], 'FIN', 1300, 'provisorio', 0, 0, 40, 1340),
         (corr, u[3], 'FIN', 1300, 'provisorio', 0, 0, 30, 1330);
  update corrida set pi_processado_em = now() where id = corr;
  assert (select pontos from evento_classificacao(ev) limit 1) = 50, 'classificação pela soma dos pontos';

  -- Prêmio de carta (seção 42.9): Top 1 só do Plus para cima; u1 (o 1º) é do plano Piloto
  update evento set premio_item = 'escudo_vice_city', premio_top = 1, premio_so_plus = true where id = ev;
  update piloto set plano = 'piloto', plano_ate = null where id = u[1];
  update piloto set plano = 'plus', plano_ate = null where id = u[2];
  update piloto set plano = 'elite', plano_ate = null where id = u[3];

  -- Encerrar dá o selo ao primeiro; só o administrador
  perform pg_temp.deve_falhar(format('select encerrar_evento(%L)', ev), 'Só o administrador');
  perform pg_temp.como(u[7]);
  perform encerrar_evento(ev);
  assert (select array_agg(piloto_id) from evento_selo where evento_id = ev) = array[u[1]], 'selo para o primeiro';
  assert exists (select 1 from notificacao where usuario_id = u[1] and tipo = 'evento_selo'), 'vencedor avisado';
  assert (select encerrado_em is not null from evento where id = ev), 'evento encerrado';
  assert (select array_agg(piloto_id) from loja_posse where item_id = 'escudo_vice_city' and piloto_id = any(u)) = array[u[2]],
    'carta para o melhor do Plus para cima';
  assert exists (select 1 from notificacao where usuario_id = u[2] and tipo = 'loja' and texto like '%Minhas cartas%'), 'premiado avisado';
  assert (select premio_entregue_em is not null from evento where id = ev), 'prêmio marcado como entregue';
  perform pg_temp.deve_falhar(format('select salvar_evento(%L, %L, 2, array[%L]::uuid[])', ev, 'Ignition 500', lob2), 'já foi encerrado');
  perform salvar_evento(ev, 'Ignition 500 Brasil', 2, array[]::uuid[]);
  assert (select nome from evento where id = ev) = 'Ignition 500 Brasil', 'nome muda depois de encerrado';

  -- Correção que muda o primeiro: encerrar de novo troca o selo
  update historico_pi set delta_total = 60 where corrida_id = corr and piloto_id = u[2];
  perform encerrar_evento(ev);
  assert (select array_agg(piloto_id) from evento_selo where evento_id = ev) = array[u[2]], 'selo refeito depois da correção';
  assert (select count(*) from notificacao where usuario_id = u[2] and tipo = 'loja') = 1, 'prêmio entregue uma vez só';

  -- Empate no corte entra; sem o filtro do plano, o plano Piloto concorre
  update historico_pi set delta_total = 60 where corrida_id = corr and piloto_id = u[1];
  update evento set premio_so_plus = false, premio_top = 2 where id = ev;
  assert (select count(*) from evento_premiados(ev)) = 2, 'top 2 com empate no 1º: ' || (select count(*) from evento_premiados(ev));
  update historico_pi set delta_total = 30 where corrida_id = corr and piloto_id = u[1];
  assert (select count(*) from evento_premiados(ev)) = 3, 'empate no 2º lugar entra';

  -- Evento com prêmio e prazo encerra sozinho (sem corrida e ninguém pontuou: sem insígnia nem prêmio)
  insert into evento (nome, multiplicador, inclui_ate, inclui_pistas, premio_item, premio_top)
  values ('Prêmio vencido', 2, now() - interval '1 day', array['%nada%'], 'escudo_vice_city', 5) returning id into ev2;
  insert into evento (nome, multiplicador, inclui_ate, inclui_pistas, premio_item, premio_top)
  values ('Prêmio no prazo', 2, now() + interval '1 day', array['%nada%'], 'escudo_vice_city', 5) returning id into ev3;
  perform evento_premio_encerrar_pendentes();
  assert (select encerrado_em is not null from evento where id = ev2), 'passou o prazo: encerra sozinho';
  assert (select encerrado_em is null from evento where id = ev3), 'no prazo: continua aberto';

  raise exception 'OK: evento passou (dados de teste desfeitos)';
end $$;
