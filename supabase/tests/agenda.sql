-- Teste da Agenda e da trava de horário (especificação, seção 59).
--
-- Uso: npx supabase db query --linked -f supabase/tests/agenda.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: agenda passou".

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

-- A fase de avaliação do novato (seção 68.4) fica de fora deste teste.
update parametros set valor = 0 where chave = 'modulo_avaliacao';

do $$
declare
  u    uuid[] := array[]::uuid[];
  -- 15 min de qualificação + 30 de corrida + 1 volta + margem: cerca de 1 h por lobby
  conf jsonb := '{"pneus_permitidos":["Corrida|Médio"],"paradas":1,"minutos":30,"corrida_apos_min":20,"qualificacao_min":15}';
  t    timestamptz := date_trunc('minute', now()) + interval '3 hours';
  a    uuid;
  b    uuid;
  c    uuid;
  e    uuid;
  f    uuid;
  g    uuid;
  d    numeric;
begin
  update parametros set valor = 0 where chave = 'modulo_planos';
  update parametros set valor = 1 where chave = 'modulo_agenda';
  update parametros set valor = 15 where chave = 'agenda_qualificacao_padrao_min';
  update parametros set valor = 10 where chave = 'agenda_margem_min';
  update parametros set valor = 8 where chave = 'agenda_ritmo_corrida_pct';
  update parametros set valor = 120 where chave = 'agenda_volta_padrao_s';

  for n in 1..8 loop
    u := u || gen_random_uuid();
    insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (u[n], format('agenda%s@racing-ignition.test', n),
            jsonb_build_object('aceite_termos', true, 'psn_id', format('AgdTeste_%s', n), 'nome_gt7', format('Agd %s', n)),
            'authenticated', 'authenticated');
  end loop;

  -- Chave da pista e duração estimada
  assert pista_chave('Nürburgring 24H') = 'nordschleife', 'chave: 24h é a Nordschleife';
  assert pista_chave('Circuit de Spa-Francorchamps') = 'spa', 'chave: Spa';
  assert pista_chave('Sugo') = 'sugo' and pista_chave('Pista X') is null, 'chave: SUGO e desconhecida';
  d := lobby_duracao_min('Pista X', '{"voltas":10,"corrida_apos_min":20}');
  assert d = 20 + 10 * 120 * 1.08 / 60 + 10, format('voltas × volta padrão × ritmo + qualificação + margem (%s)', d);
  d := lobby_duracao_min('Pista X', '{"minutos":30}');
  assert d = 15 + 30 + 120 * 1.08 / 60 + 10, format('minutos + 1 volta, qualificação padrão (%s)', d);
  d := lobby_duracao_min('Pista X', '{"qualificacao_min":12,"corrida_apos_min":20,"minutos":30}');
  assert d = 12 + 30 + 120 * 1.08 / 60 + 10, format('qualificação informada vale mais que o início da corrida (%s)', d);
  d := lobby_duracao_min('Pista X', '{}');
  assert d = 15 + param('agenda_corrida_padrao_min') + 10, 'sem duração: padrão';

  -- Competitiva exige o tempo de qualificação; a duração da corrida é opcional
  perform pg_temp.como(u[1]);
  perform pg_temp.deve_falhar(format('select criar_lobby(%L, %L, %L, 8, %L, %L, p_configuracoes => %L)',
    'Sem qualy', 'Pista X', 'competitiva', t, 'Gr.3', conf - 'qualificacao_min'), 'informe o tempo de qualificação');
  perform pg_temp.deve_falhar(format('select criar_lobby(%L, %L, %L, 8, %L, %L, p_configuracoes => %L)',
    'Qualy zero', 'Pista X', 'competitiva', t, 'Gr.3', conf || '{"qualificacao_min":0}'), 'Tempo de qualificação');
  perform criar_lobby('Sem duração', 'Pista X', 'competitiva', 8, t + interval '20 days', 'Gr.3',
    p_configuracoes => conf - 'minutos');
  perform criar_lobby('Amistosa livre', 'Pista X', 'amistosa', 8, t + interval '10 days', p_bop => false,
    p_configuracoes => '{}');

  -- A (T, u1), B (T+40, u3, 2 vagas), C (T+120, u4)
  a := criar_lobby('Agenda A', 'Pista X', 'competitiva', 8, t, 'Gr.3', p_configuracoes => conf);
  perform pg_temp.como(u[3]);
  b := criar_lobby('Agenda B', 'Pista X', 'competitiva', 2, t + interval '40 minutes', 'Gr.3', p_configuracoes => conf);
  perform pg_temp.como(u[4]);
  c := criar_lobby('Agenda C', 'Pista X', 'competitiva', 8, t + interval '120 minutes', 'Gr.3', p_configuracoes => conf);

  -- Host não cria lobby que cruza com o dele
  perform pg_temp.como(u[1]);
  perform pg_temp.deve_falhar(format('select criar_lobby(%L, %L, %L, 8, %L, %L, p_configuracoes => %L)',
    'Agenda A2', 'Pista X', 'competitiva', t + interval '30 minutes', 'Gr.3', conf), 'Horário perto demais');

  -- u2 no grid de A: não entra no grid de B; entra em C
  perform pg_temp.como(u[2]);
  assert entrar_lobby(a) = 'grid', 'u2 no grid de A';
  perform pg_temp.como(u[5]);
  assert entrar_lobby(b) = 'grid', 'u5 no grid de B (lotou)';
  perform pg_temp.como(u[2]);
  assert entrar_lobby(b) = 'fila', 'B lotado: u2 pode ficar na fila mesmo com A perto';
  perform pg_temp.como(u[6]);
  assert entrar_lobby(b) = 'fila', 'u6 na fila de B, atrás de u2';
  perform pg_temp.como(u[2]);
  assert entrar_lobby(c) = 'grid', 'C não cruza com A';

  -- Vaga em B: a fila pula u2 (está no grid de A) e sobe u6
  perform pg_temp.como(u[5]);
  perform sair_lobby(b);
  assert (select situacao from inscricao where lobby_id = b and piloto_id = u[6]) = 'grid', 'u6 subiu';
  assert (select situacao from inscricao where lobby_id = b and piloto_id = u[2]) = 'fila', 'u2 continua na fila';

  -- Administrador fica de fora da trava: u6 (no grid de B) entra em A
  update piloto set papel = 'administrador' where id = u[6];
  perform pg_temp.como(u[6]);
  assert entrar_lobby(a) = 'grid', 'administrador entra mesmo com horário perto';
  update piloto set papel = 'piloto' where id = u[6];

  -- Entrou num grid: sai das filas que cruzam. u2 sai de A e entra em E (T+50), que cruza com B.
  perform pg_temp.como(u[2]);
  perform sair_lobby(a);
  perform pg_temp.como(u[5]);
  e := criar_lobby('Agenda E', 'Pista X', 'competitiva', 8, t + interval '50 minutes', 'Gr.3', p_configuracoes => conf);
  perform pg_temp.como(u[2]);
  assert entrar_lobby(e) = 'grid', 'u2 no grid de E';
  assert (select situacao from inscricao where lobby_id = b and piloto_id = u[2]) = 'saiu', 'u2 saiu da fila de B';
  assert exists (select 1 from notificacao where usuario_id = u[2] and lobby_id = b and tipo = 'agenda_saiu_fila'), 'aviso da fila';

  -- Meus compromissos: E e C, com o fim estimado
  assert (select count(*) from meus_compromissos()) = 2, 'u2 tem 2 compromissos';
  assert (select fim_estimado from meus_compromissos() where lobby_id = e)
       = (t + interval '50 minutes') + round(15 + 30 + 120 * 1.08 / 60 + 10) * interval '1 minute', 'fim estimado de E';

  -- Adiar não tira ninguém: E vai para T+80 e cruza com C; u2 fica nos dois e recebe aviso
  perform pg_temp.como(u[5]);
  perform adiar_lobby(e, t + interval '80 minutes');
  assert (select situacao from inscricao where lobby_id = e and piloto_id = u[2]) = 'grid', 'u2 segue em E';
  assert (select situacao from inscricao where lobby_id = c and piloto_id = u[2]) = 'grid', 'u2 segue em C';
  assert exists (select 1 from notificacao where usuario_id = u[2] and lobby_id = e and tipo = 'agenda_conflito'), 'aviso do conflito';
  assert not exists (select 1 from notificacao where usuario_id = u[5] and tipo = 'agenda_conflito'), 'host sem conflito não recebe';

  -- Lobby que já largou continua na trava (fica 'agendado' até o resultado):
  -- u8 está no grid de F, que largou há 5 min; não entra em G, que larga daqui a 15 min.
  perform pg_temp.como(u[7]);
  f := criar_lobby('Agenda F', 'Pista X', 'competitiva', 8, t + interval '30 days', 'Gr.3', p_configuracoes => conf);
  perform pg_temp.como(u[8]);
  assert entrar_lobby(f) = 'grid', 'u8 no grid de F';
  update lobby set criado_em = now() - interval '1 day', horario_original = now() - interval '5 minutes',
    horario_largada = now() - interval '5 minutes' where id = f;
  assert (select estado from lobby where id = f) = 'agendado', 'F largou e segue agendado';
  perform pg_temp.como(u[4]);
  g := criar_lobby('Agenda G', 'Pista X', 'competitiva', 8, date_trunc('minute', now()) + interval '15 minutes', 'Gr.3',
    p_configuracoes => conf);
  perform pg_temp.como(u[8]);
  perform pg_temp.deve_falhar(format('select entrar_lobby(%L)', g), 'Horário perto demais');

  -- Módulo desligado: sem trava (u3, host de B, entra em A)
  update parametros set valor = 0 where chave = 'modulo_agenda';
  perform pg_temp.como(u[3]);
  assert entrar_lobby(a) = 'grid', 'módulo 0: sem trava';

  raise exception 'OK: agenda passou';
end $$;
