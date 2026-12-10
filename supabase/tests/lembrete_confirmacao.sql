-- Teste do lembrete de que a confirmação de presença está acabando (especificação, seção 5.2).
--
-- Uso: npx supabase db query --linked -f supabase/tests/lembrete_confirmacao.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: lembrete passou".
-- O relógio é simulado mudando horario_largada e chamando lembrete_confirmacao() à mão.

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
  u        uuid[] := array[]::uuid[];
  com_fila uuid;   -- 2 vagas: u2 no grid, u3 na fila
  sem_fila uuid;   -- 4 vagas: u2 e u3 no grid, u3 confirma
begin
  update parametros set valor = 10 where chave = 'lembrete_confirmacao_min_antes';
  update parametros set valor = 5  where chave = 'remocao_min_antes';
  update parametros set valor = 0  where chave = 'modulo_planos';

  for n in 1..3 loop
    u := u || gen_random_uuid();
    insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (u[n], format('lembrete%s@racing-ignition.test', n),
            jsonb_build_object('aceite_termos', true, 'psn_id', format('LembreteTeste_%s', n), 'nome_gt7', format('Lembrete %s', n)),
            'authenticated', 'authenticated');
  end loop;

  perform pg_temp.como(u[1]);
  com_fila := criar_lobby('Lembrete Fila', 'Spa', 'amistosa', 2, now() + interval '2 hours');
  sem_fila := criar_lobby('Lembrete Sem Fila', 'Fuji', 'amistosa', 4, now() + interval '2 hours');
  for n in 2..3 loop
    perform pg_temp.como(u[n]);
    perform entrar_lobby(com_fila);
    perform entrar_lobby(sem_fila);
  end loop;
  update inscricao set presenca_confirmada_em = now(), confirmado_por = 'piloto'
  where lobby_id = sem_fila and piloto_id = u[3];

  -- 1. Antes da janela (20 min): nada
  update lobby set horario_largada = now() + interval '20 minutes', horario_original = now() + interval '20 minutes'
  where id in (com_fila, sem_fila);
  perform lembrete_confirmacao();
  assert not exists (select 1 from notificacao where tipo = 'confirmacao_acabando' and lobby_id in (com_fila, sem_fila)),
    'antes dos 10 min: sem lembrete';

  -- 2. 8 min antes: só quem está no grid sem confirmar; o texto fala da fila quando há fila
  update lobby set horario_largada = now() + interval '8 minutes', horario_original = now() + interval '8 minutes'
  where id in (com_fila, sem_fila);
  perform lembrete_confirmacao();
  assert exists (select 1 from notificacao where tipo = 'confirmacao_acabando' and lobby_id = com_fila and usuario_id = u[2]
                 and texto like '%a vaga vai para a fila.'), 'com fila: lembrete com o aviso da vaga';
  assert not exists (select 1 from notificacao where tipo = 'confirmacao_acabando' and lobby_id = com_fila and usuario_id = u[3]),
    'quem está na fila não recebe';
  assert exists (select 1 from notificacao where tipo = 'confirmacao_acabando' and lobby_id = sem_fila and usuario_id = u[2]
                 and texto like 'Você ainda não confirmou%'), 'sem fila: lembrete simples';
  assert not exists (select 1 from notificacao where tipo = 'confirmacao_acabando' and lobby_id = sem_fila and usuario_id = u[3]),
    'quem confirmou não recebe';
  assert not exists (select 1 from notificacao where tipo = 'confirmacao_acabando' and usuario_id = u[1]), 'host não recebe';

  -- 3. Uma vez só por horário
  perform lembrete_confirmacao();
  assert (select count(*) from notificacao where tipo = 'confirmacao_acabando' and lobby_id = com_fila) = 1, 'não repete';

  -- 4. Adiado: o lembrete vale de novo para o novo horário
  update lobby set horario_largada = now() + interval '9 minutes', horario_original = now() + interval '9 minutes'
  where id = com_fila;
  perform lembrete_confirmacao();
  assert (select count(*) from notificacao where tipo = 'confirmacao_acabando' and lobby_id = com_fila) = 2,
    'novo horário: lembrete de novo';

  -- 5. Depois da remoção (menos de 5 min): nada
  delete from notificacao where tipo = 'confirmacao_acabando' and lobby_id = sem_fila;
  update lobby set horario_largada = now() + interval '3 minutes', horario_original = now() + interval '3 minutes',
    lembrete_confirmacao_para = null
  where id = sem_fila;
  perform lembrete_confirmacao();
  assert not exists (select 1 from notificacao where tipo = 'confirmacao_acabando' and lobby_id = sem_fila),
    'depois dos 5 min: sem lembrete';

  -- 6. Parâmetro 0 desliga
  update parametros set valor = 0 where chave = 'lembrete_confirmacao_min_antes';
  update lobby set horario_largada = now() + interval '7 minutes', horario_original = now() + interval '7 minutes'
  where id = sem_fila;
  perform lembrete_confirmacao();
  assert not exists (select 1 from notificacao where tipo = 'confirmacao_acabando' and lobby_id = sem_fila),
    'parâmetro 0: desligado';

  raise exception 'OK: lembrete passou';
end $$;
