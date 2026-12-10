-- Teste da competitiva em dupla (especificação, seção 35.9).
--
-- Uso: npx supabase db query --linked -f supabase/tests/competitiva_dupla.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: competitiva em dupla passou".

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

create function pg_temp.competitiva(p_nome text, p_vagas int, p_formato text, p_cfg jsonb default '{}') returns uuid language plpgsql as $$
begin
  return criar_lobby(p_nome, 'Spa', 'competitiva', p_vagas, now() + interval '2 hours', 'Gr.3',
    p_configuracoes => '{"pneus_permitidos":["Corrida|Médio"],"paradas":1}'::jsonb || p_cfg, p_formato_time => p_formato);
end $$;

-- Regras com teste próprio ficam de fora: código da sala no início (5.11) e trava de horário (59).
update parametros set valor = 0 where chave = 'modulo_host_sem_codigo';
update parametros set valor = 0 where chave = 'modulo_agenda';

-- Desde 24/10 a cobrança está aberta (conta nova nasce no Plus e as cotas valem): o teste começa com
-- as duas desligadas e liga o que precisar.
update parametros set valor = 0 where chave in ('modulo_teste_plus', 'modulo_planos', 'modulo_avaliacao');

do $$
declare
  u      uuid[] := array[]::uuid[];
  lob    uuid;
  curta  uuid;
  corr   uuid;
  prox   jsonb;
  linhas jsonb := '[]';
  k      integer;
begin
  update parametros set valor = 1 where chave = 'modulo_pi';
  update parametros set valor = 1 where chave = 'modulo_corrida_time';
  update parametros set valor = 1 where chave = 'modulo_multiclasse';
  update parametros set valor = 0 where chave = 'modulo_planos';
  update parametros set valor = 6 where chave = 'minimo_pilotos_competitiva';
  update parametros set valor = 0 where chave = 'modulo_competitiva_dupla';

  -- u1 host; u2..u7 grid; u8 comissário; u9 administrador
  for n in 1..9 loop
    u := u || gen_random_uuid();
    insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (u[n], format('compdupla%s@racing-ignition.test', n),
            jsonb_build_object('aceite_termos', true, 'psn_id', format('CompDupla_%s', n), 'nome_gt7', format('CompDupla %s', n)),
            'authenticated', 'authenticated');
  end loop;
  update piloto set papel = 'supervisor' where id = u[8];
  update piloto set papel = 'administrador' where id = u[9];

  -- Liberação: com o módulo em 0, só o administrador cria; a amistosa em dupla segue livre
  perform pg_temp.como(u[1]);
  perform pg_temp.deve_falhar($q$select pg_temp.competitiva('Dupla', 8, 'aleatorio')$q$, 'A competitiva em dupla ainda não está liberada');
  perform criar_lobby('Amistosa em dupla', 'Spa', 'amistosa', 8, now() + interval '2 hours', p_formato_time => 'escolha');
  perform pg_temp.como(u[9]);
  perform pg_temp.competitiva('Dupla do admin', 8, 'escolha');
  update parametros set valor = 1 where chave = 'modulo_competitiva_dupla';

  -- Multiclasse continua sem dupla
  perform pg_temp.como(u[1]);
  perform pg_temp.deve_falhar($q$select pg_temp.competitiva('Multi', 8, 'escolha', '{"multiclasse":true}')$q$, 'não combina com corrida em time');

  -- Lobby salvo guarda a competitiva em dupla
  lob := salvar_lobby('Competitiva em dupla', 'Dupla de quinta', 'Spa', 'competitiva', 8, 'Gr.3',
    p_configuracoes => '{"pneus_permitidos":["Corrida|Médio"],"paradas":1}', p_formato_time => 'aleatorio');
  assert (select tipo = 'competitiva' and formato_time = 'aleatorio' from lobby_salvo where id = lob), 'modelo com a dupla';

  -- ----- Competitiva em dupla com 7: duas duplas e um trio, PI individual -----
  lob := pg_temp.competitiva('Competitiva em dupla', 8, 'aleatorio');
  assert (select tipo = 'competitiva' and formato_time = 'aleatorio' from lobby where id = lob), 'competitiva em dupla criada';
  for n in 2..7 loop
    perform pg_temp.como(u[n]);
    perform entrar_lobby(lob);
  end loop;
  update lobby set horario_largada = now() + interval '20 minutes', horario_original = now() + interval '20 minutes' where id = lob;
  for n in 2..7 loop
    perform pg_temp.como(u[n]);
    perform confirmar_presenca(lob);
  end loop;
  update lobby set horario_largada = now() - interval '1 minute', horario_original = now() - interval '1 minute' where id = lob;
  perform tick();
  assert (select tipo from lobby where id = lob) = 'competitiva', 'com 7 continua competitiva';
  assert (select times_formados_em is not null from lobby where id = lob), 'times formados na competitiva';
  assert (select count(*) from inscricao where lobby_id = lob and time_numero is not null) = 7, 'todos com time';
  assert (select count(distinct time_numero) from inscricao where lobby_id = lob) = 3, 'duas duplas e um trio';

  -- O comissário publica (sem print); vale PI, cada piloto na fila do PI pela própria posição
  foreach k in array array[1, 2, 3, 4, 5, 6, 7] loop
    linhas := linhas || jsonb_build_array(jsonb_build_object('piloto_id', u[k], 'nome', format('CompDupla_%s', k), 'posicao', jsonb_array_length(linhas) + 1));
  end loop;
  perform pg_temp.como(u[8]);
  corr := publicar_resultado(lob, linhas);
  assert (select tipo_final from corrida where id = corr) = 'competitiva', 'resultado competitivo';
  prox := pi_proxima_corrida();
  assert (prox ->> 'corrida_id')::uuid = corr and prox ->> 'modo' = 'completo', 'competitiva em dupla vale PI';
  assert jsonb_array_length(prox -> 'participantes') = 7, 'os 7, cada um com a própria linha';
  assert (select (x ->> 'posicao')::int from jsonb_array_elements(prox -> 'participantes') x
          where (x ->> 'piloto_id')::uuid = u[7]) = 7, 'posição individual';

  -- ----- Larga com menos de 6: vira amistosa e as duplas continuam -----
  perform pg_temp.como(u[1]);
  curta := pg_temp.competitiva('Curta em dupla', 8, 'aleatorio');
  for n in 2..4 loop
    perform pg_temp.como(u[n]);
    perform entrar_lobby(curta);
  end loop;
  update lobby set horario_largada = now() - interval '1 minute', horario_original = now() - interval '1 minute' where id = curta;
  perform tick();
  assert (select tipo from lobby where id = curta) = 'amistosa', 'curta vira amistosa';
  assert (select times_formados_em is not null from lobby where id = curta), 'duplas formadas na curta';

  -- ----- Cotas ligadas: o Piloto não cria; o Plus cria e conta nas competitivas da semana -----
  update parametros set valor = 1 where chave = 'modulo_planos';
  perform pg_temp.como(u[2]);
  perform pg_temp.deve_falhar($q$select pg_temp.competitiva('Dupla do Piloto', 8, 'aleatorio')$q$, 'do plano Piloto Plus em diante');
  perform pg_temp.como(u[9]);
  perform definir_plano(u[3], 'plus');
  perform pg_temp.como(u[3]);
  perform pg_temp.competitiva('Dupla do Plus', 8, 'escolha');
  assert (minhas_cotas() -> 'competitiva_semana' ->> 'usadas')::int = 1, 'a dupla conta nas competitivas da semana';
  update parametros set valor = 0 where chave = 'modulo_planos';

  raise exception 'OK: competitiva em dupla passou';
end $$;
