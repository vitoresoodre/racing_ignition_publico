-- Eventos automáticos fora durante o teste (ex.: VICE CITY BABY pega Daytona); desfeito no fim.
update evento set encerrado_em = now() where inclui_ate is not null and encerrado_em is null;

-- Teste da fila com conflito de horário (especificação, seção 59; 24/10).
--
-- Uso: npx supabase db query --linked -f supabase/tests/fila_conflito.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: fila conflito passou".
-- Reproduz o "Paddock Exemplo Blue Moon 40": quem está na fila e no grid de outro lobby no mesmo
-- horário é avisado ao entrar e ao ser pulado, e não tira ninguém do grid na remoção dos 5 min.

create function pg_temp.como(p uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true);
end $$;

update parametros set valor = 0 where chave = 'modulo_host_sem_codigo';

-- A fase de avaliação do novato (seção 68.4) fica de fora deste teste.
update parametros set valor = 0 where chave = 'modulo_avaliacao';

do $$
declare
  u    uuid[] := array[]::uuid[];
  conf jsonb := '{"pneus_permitidos":["Corrida|Médio"],"paradas":1,"minutos":30,"qualificacao_min":15}';
  t    timestamptz := date_trunc('minute', now()) + interval '3 hours';
  a    uuid;   -- lobby cheio, com fila
  b    uuid;   -- lobby 40 min depois, que cruza com A
begin
  update parametros set valor = 0 where chave = 'modulo_planos';
  update parametros set valor = 1 where chave = 'modulo_agenda';

  -- u1 host de A; u2 e u3 no grid de A; u4 host de B e na fila de A; u5 no grid de B e na fila de A
  for n in 1..6 loop
    u := u || gen_random_uuid();
    insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (u[n], format('filaconf%s@racing-ignition.test', n),
            jsonb_build_object('aceite_termos', true, 'psn_id', format('FilaConf_%s', n), 'nome_gt7', format('FilaConf %s', n)),
            'authenticated', 'authenticated');
  end loop;

  perform pg_temp.como(u[1]);
  a := criar_lobby('FilaConf A', 'Pista X', 'competitiva', 3, t, 'Gr.3', p_configuracoes => conf);
  perform pg_temp.como(u[4]);
  b := criar_lobby('FilaConf B', 'Pista X', 'competitiva', 8, t + interval '40 minutes', 'Gr.3', p_configuracoes => conf);
  perform pg_temp.como(u[5]);
  perform entrar_lobby(b);
  for n in 2..3 loop
    perform pg_temp.como(u[n]);
    assert entrar_lobby(a) = 'grid', 'grid de A';
  end loop;

  -- 1. Entrar na fila com conflito: aviso na hora
  perform pg_temp.como(u[4]);
  assert entrar_lobby(a) = 'fila', 'u4 na fila de A';
  perform pg_temp.como(u[5]);
  assert entrar_lobby(a) = 'fila', 'u5 na fila de A';
  assert (select count(*) from notificacao where lobby_id = a and tipo = 'agenda_fila_conflito'
          and usuario_id in (u[4], u[5]) and texto like 'Você entrou na fila de "FilaConf A", mas já está no grid de "FilaConf B"%') = 2,
    'os dois avisados ao entrar na fila';

  -- 2. Abre vaga: os dois são pulados e avisados uma vez só
  perform pg_temp.como(u[3]);
  perform sair_lobby(a);
  assert (select count(*) from inscricao where lobby_id = a and situacao = 'grid') = 2, 'vaga continua aberta';
  assert (select count(*) from notificacao where lobby_id = a and tipo = 'agenda_vaga_pulada' and usuario_id in (u[4], u[5])) = 2,
    'os dois avisados da vaga pulada';
  perform promover_fila(a);
  assert (select count(*) from notificacao where lobby_id = a and tipo = 'agenda_vaga_pulada') = 2, 'aviso da vaga pulada só uma vez';

  -- 3. Remoção dos 5 min: a fila só tem quem não pode subir, então u2 (sem confirmar) fica no grid
  perform pg_temp.como(u[3]);
  perform entrar_lobby(a);   -- volta ao grid (lotado de novo)
  assert (select situacao from inscricao where lobby_id = a and piloto_id = u[3]) = 'grid', 'u3 de volta ao grid';
  -- (B anda junto, para continuar cruzando com A)
  update lobby set horario_largada = now() + interval '3 minutes', horario_original = now() + interval '3 minutes' where id = a;
  update lobby set horario_largada = now() + interval '43 minutes', horario_original = now() + interval '43 minutes' where id = b;
  perform tick();
  assert (select situacao from inscricao where lobby_id = a and piloto_id = u[2]) = 'grid', 'não confirmado sem substituto fica no grid';
  assert (select situacao from inscricao where lobby_id = a and piloto_id = u[3]) = 'grid', 'u3 também fica';
  assert not exists (select 1 from inscricao where lobby_id = a and situacao = 'removido'), 'ninguém removido';

  -- 4. Controle: com alguém da fila que pode subir, a remoção volta a valer para um
  update lobby set horario_largada = t, horario_original = t, remocao_feita_em = null, aviso_confirmacao_em = null where id = a;
  update lobby set horario_largada = t + interval '40 minutes', horario_original = t + interval '40 minutes' where id = b;
  perform pg_temp.como(u[6]);
  assert entrar_lobby(a) = 'fila', 'u6 na fila, sem conflito';
  assert not exists (select 1 from notificacao where usuario_id = u[6] and tipo = 'agenda_fila_conflito'), 'u6 sem aviso de conflito';
  update lobby set horario_largada = now() + interval '3 minutes', horario_original = now() + interval '3 minutes' where id = a;
  update lobby set horario_largada = now() + interval '43 minutes', horario_original = now() + interval '43 minutes' where id = b;
  perform tick();
  assert (select count(*) from inscricao where lobby_id = a and situacao = 'removido') = 1, 'um não confirmado dá lugar a u6';
  assert (select situacao from inscricao where lobby_id = a and piloto_id = u[6]) = 'grid', 'u6 subiu';
  assert (select situacao from inscricao where lobby_id = a and piloto_id = u[4]) = 'fila'
     and (select situacao from inscricao where lobby_id = a and piloto_id = u[5]) = 'fila', 'os com conflito seguem na fila';

  raise exception 'OK: fila conflito passou';
end $$;
