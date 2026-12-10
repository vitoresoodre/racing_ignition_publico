-- Teste da corrida em time, etapa 1 (especificação, seção 35).
--
-- Uso: npx supabase db query --linked -f supabase/tests/corrida_time.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: time passou".

create function pg_temp.como(p uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true);
end $$;

-- Executa o comando e confere que ele falha com a mensagem esperada (trecho).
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

-- Estes lobbies chegam ao início sem código da sala: a regra da seção 5.11 tem teste próprio (host_sem_codigo.sql).
update parametros set valor = 0 where chave = 'modulo_host_sem_codigo';

-- A trava de horário (seção 59) fica de fora deste teste: os lobbies dele são colados.
update parametros set valor = 0 where chave = 'modulo_agenda';

-- A fase de avaliação do novato (seção 68.4) fica de fora deste teste.
update parametros set valor = 0 where chave = 'modulo_avaliacao';

do $$
declare
  u      uuid[] := array[]::uuid[];
  lob    uuid;
  ale    uuid;
  comum  uuid;
  corr   uuid;
  linhas jsonb := '[]';
  k      integer;
begin
  update parametros set valor = 1 where chave = 'modulo_pi';
  update parametros set valor = 0 where chave = 'print_amistosa';
  update parametros set valor = 0 where chave = 'modulo_corrida_time';

  -- u1 host; u2..u8 grid; u9 fila; u10 administrador
  for n in 1..10 loop
    u := u || gen_random_uuid();
    insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (u[n], format('time%s@racing-ignition.test', n),
            jsonb_build_object('aceite_termos', true, 'psn_id', format('TimeTeste_%s', n), 'nome_gt7', format('Time %s', n)),
            'authenticated', 'authenticated');
  end loop;
  update piloto set papel = 'administrador' where id = u[10];
  -- PI: a dupla sorteada entre u1, u4 e u6 tem a menor média e recebe o trio.
  update piloto set pi = 1500 where id in (u[2], u[3]);
  update piloto set pi = 1400 where id in (u[7], u[9]);
  update piloto set pi = 1300 where id in (u[1], u[4], u[6]);

  -- Liberação: com o módulo em 0, só o administrador cria
  perform pg_temp.como(u[1]);
  perform pg_temp.deve_falhar(format(
    $q$select criar_lobby('Time', 'Spa', 'amistosa', 8, now() + interval '2 hours', p_formato_time => 'escolha')$q$),
    'ainda não está liberada');
  -- (Desde 24/10 a competitiva também aceita dupla: teste próprio em competitiva_dupla.sql.)
  update parametros set valor = 1 where chave = 'modulo_corrida_time';

  -- ----- Modo escolha -----
  perform pg_temp.como(u[1]);
  lob := criar_lobby('Duplas escolhidas', 'Spa', 'amistosa', 8, now() + interval '2 hours', p_formato_time => 'escolha');
  assert (select formato_time from lobby_status where id = lob) = 'escolha', 'formato na visão';
  for n in 2..9 loop
    perform pg_temp.como(u[n]);
    perform entrar_lobby(lob);
  end loop;
  assert (select situacao from inscricao where lobby_id = lob and piloto_id = u[9]) = 'fila', 'u9 na fila';

  -- 1. Convite aceito
  perform pg_temp.como(u[2]);
  perform convidar_parceiro(lob, u[3]);
  assert exists (select 1 from notificacao where usuario_id = u[3] and tipo = 'convite_dupla' and lobby_id = lob), 'u3 avisado do convite';
  perform pg_temp.como(u[3]);
  perform responder_convite_dupla(lob, u[2], true);
  assert (select parceiro_id from inscricao where lobby_id = lob and piloto_id = u[2]) = u[3], 'u2 com u3';
  assert (select parceiro_id from inscricao where lobby_id = lob and piloto_id = u[3]) = u[2], 'u3 com u2';
  assert not exists (select 1 from dupla_convite where lobby_id = lob and (de_piloto = u[2] or para_piloto = u[2])), 'convite apagado';

  -- 2. Os dois se convidam: dupla na hora
  perform pg_temp.como(u[4]);
  perform convidar_parceiro(lob, u[5]);
  perform pg_temp.como(u[5]);
  perform convidar_parceiro(lob, u[4]);
  assert (select parceiro_id from inscricao where lobby_id = lob and piloto_id = u[4]) = u[5], 'u4 com u5';

  -- 3. Novo convite substitui o anterior
  perform pg_temp.como(u[6]);
  perform convidar_parceiro(lob, u[7]);
  perform convidar_parceiro(lob, u[8]);
  assert (select count(*) from dupla_convite where lobby_id = lob and de_piloto = u[6]) = 1, 'um convite por piloto';
  assert (select para_piloto from dupla_convite where lobby_id = lob and de_piloto = u[6]) = u[8], 'convite trocado';
  perform pg_temp.como(u[8]);
  perform responder_convite_dupla(lob, u[6], true);

  -- 4. Quem já tem dupla não é convidado
  perform pg_temp.como(u[7]);
  perform pg_temp.deve_falhar(format('select convidar_parceiro(%L, %L)', lob, u[2]), 'já tem dupla');

  -- 5. Fila não combina dupla (08/10): nem convida, nem é convidada, nem aceita
  perform pg_temp.como(u[9]);
  perform pg_temp.deve_falhar(format('select convidar_parceiro(%L, %L)', lob, u[7]), 'Na fila');
  perform pg_temp.como(u[7]);
  perform pg_temp.deve_falhar(format('select convidar_parceiro(%L, %L)', lob, u[9]), 'não está no grid');
  insert into dupla_convite (lobby_id, de_piloto, para_piloto) values (lob, u[7], u[9]);  -- convite antigo
  perform pg_temp.como(u[9]);
  perform pg_temp.deve_falhar(format('select responder_convite_dupla(%L, %L, true)', lob, u[7]), 'Só quem está no grid');
  perform responder_convite_dupla(lob, u[7], false);  -- recusar continua possível

  -- Recusa entre pilotos do grid
  perform pg_temp.como(u[7]);
  perform convidar_parceiro(lob, u[1]);
  perform pg_temp.como(u[1]);
  perform responder_convite_dupla(lob, u[7], false);
  assert not exists (select 1 from dupla_convite where lobby_id = lob and de_piloto = u[7]), 'recusado';

  -- 6. Saída desfaz a dupla; quem sobe da fila passa a combinar
  perform pg_temp.como(u[5]);
  perform sair_lobby(lob);
  assert (select parceiro_id from inscricao where lobby_id = lob and piloto_id = u[4]) is null, 'u4 sem par';
  assert (select parceiro_id from inscricao where lobby_id = lob and piloto_id = u[5]) is null, 'u5 sem par';
  assert exists (select 1 from notificacao where usuario_id = u[4] and tipo = 'dupla_desfeita' and lobby_id = lob), 'u4 avisado';
  assert (select situacao from inscricao where lobby_id = lob and piloto_id = u[9]) = 'grid', 'u9 subiu';
  perform pg_temp.como(u[9]);
  perform convidar_parceiro(lob, u[7]);
  -- Já convidado por outro: não recebe segundo convite
  perform pg_temp.como(u[4]);
  perform pg_temp.deve_falhar(format('select convidar_parceiro(%L, %L)', lob, u[7]), 'já foi convidado');
  perform pg_temp.como(u[7]);
  perform responder_convite_dupla(lob, u[9], true);
  assert (select parceiro_id from inscricao where lobby_id = lob and piloto_id = u[9]) = u[7], 'u9 (subiu da fila) com u7';

  -- 7. Desfazer e combinar de novo
  perform pg_temp.como(u[2]);
  perform desfazer_dupla(lob);
  assert (select parceiro_id from inscricao where lobby_id = lob and piloto_id = u[3]) is null, 'desfeita';
  assert exists (select 1 from notificacao where usuario_id = u[3] and tipo = 'dupla_desfeita' and lobby_id = lob), 'u3 avisado';
  perform pg_temp.como(u[3]);
  perform convidar_parceiro(lob, u[2]);
  perform pg_temp.como(u[2]);
  perform responder_convite_dupla(lob, u[3], true);

  -- Confirmação (u8 não confirma): participantes u1, u2, u3, u4, u6, u7, u9 (7, ímpar)
  update lobby set horario_largada = now() + interval '20 minutes', horario_original = now() + interval '20 minutes' where id = lob;
  foreach k in array array[2, 3, 4, 6, 7, 9] loop
    perform pg_temp.como(u[k]);
    perform confirmar_presenca(lob);
  end loop;

  -- Início do lobby: o tick forma os times
  update lobby set horario_largada = now() - interval '1 minute', horario_original = now() - interval '1 minute' where id = lob;
  perform tick();
  assert (select times_formados_em is not null from lobby where id = lob), 'times formados';
  assert (select count(distinct time_numero) from inscricao where lobby_id = lob) = 3, '3 times';
  assert (select time_numero from inscricao where lobby_id = lob and piloto_id = u[8]) is null, 'u8 não confirmou: sem time';
  assert (select time_numero from inscricao where lobby_id = lob and piloto_id = u[2])
       = (select time_numero from inscricao where lobby_id = lob and piloto_id = u[3]), 'dupla u2-u3';
  assert (select time_numero from inscricao where lobby_id = lob and piloto_id = u[7])
       = (select time_numero from inscricao where lobby_id = lob and piloto_id = u[9]), 'dupla u7-u9';
  assert (select count(distinct time_numero) from inscricao where lobby_id = lob and piloto_id in (u[1], u[4], u[6])) = 1,
    'trio u1-u4-u6 (dupla de menor PI recebe quem sobrou)';
  assert (select count(*) from notificacao where lobby_id = lob and tipo = 'times_formados') = 7, '7 avisos';
  assert exists (select 1 from notificacao where lobby_id = lob and tipo = 'times_formados' and usuario_id = u[1] and texto like 'Seu trio%'), 'aviso do trio';

  -- Depois do início, não se combina mais dupla
  perform pg_temp.como(u[4]);
  perform pg_temp.deve_falhar(format('select convidar_parceiro(%L, %L)', lob, u[6]), 'até o início do lobby');

  -- Print liberado na corrida em time; amistosa comum continua sem
  assert print_permitido_lobby(lob), 'print na corrida em time';
  perform pg_temp.como(u[1]);
  comum := criar_lobby('Amistosa comum', 'Spa', 'amistosa', 8, now() + interval '2 hours');
  assert not print_permitido_lobby(comum), 'amistosa comum sem print';

  -- Resultado publicado pelo host (amistosa, sem PI)
  foreach k in array array[1, 2, 3, 4, 6, 7, 9] loop
    linhas := linhas || jsonb_build_array(jsonb_build_object('piloto_id', u[k], 'nome', format('TimeTeste_%s', k), 'posicao', jsonb_array_length(linhas) + 1));
  end loop;
  corr := publicar_resultado(lob, linhas);
  assert (select tipo_final from corrida where id = corr) = 'amistosa', 'amistosa';
  assert (select count(*) from resultado_corrida where corrida_id = corr) = 7, '7 no resultado';

  -- ----- Host sorteia quem ficou sem dupla (08/10) -----
  perform pg_temp.como(u[1]);
  ale := criar_lobby('Sorteio do host', 'Spa', 'amistosa', 7, now() + interval '2 hours', p_formato_time => 'escolha');
  for n in 2..8 loop
    perform pg_temp.como(u[n]);
    perform entrar_lobby(ale);
  end loop;
  -- grid: u1..u7; fila: u8
  perform pg_temp.como(u[2]);
  perform convidar_parceiro(ale, u[3]);
  perform pg_temp.como(u[3]);
  perform responder_convite_dupla(ale, u[2], true);
  perform pg_temp.como(u[4]);
  perform convidar_parceiro(ale, u[5]);  -- convite pendente some no sorteio
  perform pg_temp.deve_falhar(format('select sortear_duplas(%L)', ale), 'host');
  perform pg_temp.como(u[1]);
  assert sortear_duplas(ale) = 2, 'u1, u4, u5, u6, u7: 2 duplas';
  assert (select count(*) from inscricao where lobby_id = ale and situacao = 'grid' and parceiro_id is null) = 1, 'sobra 1';
  assert (select parceiro_id from inscricao where lobby_id = ale and piloto_id = u[8]) is null, 'fila fora do sorteio';
  assert (select parceiro_id from inscricao where lobby_id = ale and piloto_id = u[2]) = u[3], 'dupla escolhida mantida';
  assert not exists (select 1 from dupla_convite where lobby_id = ale), 'convites apagados';
  assert (select count(*) from notificacao where lobby_id = ale and tipo = 'dupla_formada' and texto like 'O host sorteou%') = 4, '4 avisos';
  perform pg_temp.deve_falhar(format('select sortear_duplas(%L)', ale), 'pelo menos 2');
  -- Com a confirmação aberta, só os confirmados entram
  perform pg_temp.como(u[6]);
  perform desfazer_dupla(ale);
  perform pg_temp.como(u[1]);
  perform desfazer_dupla(ale);
  update lobby set horario_largada = now() + interval '20 minutes', horario_original = now() + interval '20 minutes',
                   aviso_confirmacao_em = now() where id = ale;
  perform pg_temp.como(u[6]);
  perform confirmar_presenca(ale);
  perform pg_temp.como(u[1]);
  assert sortear_duplas(ale) = 1, 'só os confirmados (host e u6)';
  assert (select parceiro_id from inscricao where lobby_id = ale and piloto_id = u[1]) = u[6], 'host com u6';

  -- ----- Modo aleatório -----
  perform pg_temp.como(u[1]);
  ale := criar_lobby('Duplas sorteadas', 'Spa', 'amistosa', 4, now() + interval '2 hours', p_formato_time => 'aleatorio');
  for n in 2..4 loop
    perform pg_temp.como(u[n]);
    perform entrar_lobby(ale);
  end loop;
  perform pg_temp.deve_falhar(format('select convidar_parceiro(%L, %L)', ale, u[2]), 'não são escolhidas');
  update lobby set horario_largada = now() + interval '20 minutes', horario_original = now() + interval '20 minutes' where id = ale;
  for n in 2..4 loop
    perform pg_temp.como(u[n]);
    perform confirmar_presenca(ale);
  end loop;
  update lobby set horario_largada = now() - interval '1 minute', horario_original = now() - interval '1 minute' where id = ale;
  perform tick();
  assert (select count(*) from inscricao where lobby_id = ale and time_numero is not null) = 4, 'todos com time';
  assert (select count(distinct time_numero) from inscricao where lobby_id = ale) = 2, '2 duplas';

  raise exception 'OK: time passou (dados de teste desfeitos)';
end $$;
