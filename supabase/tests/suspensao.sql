-- Teste da suspensão (especificação, seções 26.4 e 26.11).
--
-- Uso: npx supabase db query --linked -f supabase/tests/suspensao.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: suspensão passou".

create function pg_temp.como(p uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true);
end $$;

create function pg_temp.espera_erro(p_sql text, p_trecho text) returns void language plpgsql as $$
declare
  v_passou boolean := false;
begin
  begin
    execute p_sql;
    v_passou := true;
  exception when others then
    if position(p_trecho in sqlerrm) = 0 then
      raise exception 'Erro inesperado em [%]: %', p_sql, sqlerrm;
    end if;
  end;
  if v_passou then
    raise exception 'Deveria ter falhado: %', p_sql;
  end if;
end $$;

-- Incidente procedente contra p no lobby l (direto nas tabelas; a decisão dispara o acúmulo).
create function pg_temp.procedente(l uuid, autor uuid, p uuid) returns void language plpgsql as $$
declare
  k uuid;
begin
  insert into incidente (lobby_id, autor_id, apontado_id, tipo, descricao, prova_caminho)
  values (l, autor, p, 'corte', 'x', format('%s/%s/%s.mp4', l, autor, gen_random_uuid()))
  returning id into k;
  update incidente set estado = 'advertencia', decidido_em = now(), resposta = 'x' where id = k;
end $$;

-- A trava de horário (seção 59) fica de fora deste teste: os lobbies dele são colados.
update parametros set valor = 0 where chave = 'modulo_agenda';

-- A fase de avaliação do novato (seção 68.4) fica de fora deste teste.
update parametros set valor = 0 where chave = 'modulo_avaliacao';

do $$
declare
  u     uuid[] := array[]::uuid[];
  l0    uuid;
  l1    uuid;
  l2    uuid;
  l3    uuid;
  s     uuid;
  conf  jsonb := '{"pneus_permitidos":["Corrida|Médio"],"paradas":1}';
begin
  update parametros set valor = 1 where chave in ('modulo_pi', 'modulo_incidente');
  update parametros set valor = 0 where chave = 'modulo_planos';

  -- u1 host; u2 réu; u3..u7 pilotos; u8 comissário; u9 administrador
  for n in 1..9 loop
    u := u || gen_random_uuid();
    insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (u[n], format('susp%s@racing-ignition.test', n),
            jsonb_build_object('aceite_termos', true, 'psn_id', format('SuspTeste_%s', n), 'nome_gt7', format('Susp %s', n)),
            'authenticated', 'authenticated');
  end loop;
  update piloto set papel = 'supervisor' where id = u[8];
  update piloto set papel = 'administrador' where id = u[9];

  -- l0: corrida que já foi (onde aconteceram os incidentes); l1: competitiva de u1 com u2 no grid e u7 na fila;
  -- l2: competitiva em que u2 é o host; l3: competitiva nova
  perform pg_temp.como(u[1]);
  l0 := criar_lobby('Susp Passada', 'Spa', 'competitiva', 8, now() + interval '2 hours', 'Gr.3', p_configuracoes => conf);
  l1 := criar_lobby('Susp Grid', 'Spa', 'competitiva', 6, now() + interval '3 hours', 'Gr.3', p_configuracoes => conf);
  l3 := criar_lobby('Susp Nova', 'Monza', 'competitiva', 8, now() + interval '3 hours', 'Gr.3', p_configuracoes => conf);
  update lobby set horario_largada = now() - interval '1 hour', horario_original = now() - interval '1 hour' where id = l0;
  for n in 2..6 loop
    perform pg_temp.como(u[n]);
    perform entrar_lobby(l1);
  end loop;
  perform pg_temp.como(u[7]);
  perform entrar_lobby(l1);
  assert (select situacao from inscricao where lobby_id = l1 and piloto_id = u[7]) = 'fila', 'u7 na fila';
  perform pg_temp.como(u[2]);
  l2 := criar_lobby('Susp Host', 'Fuji', 'competitiva', 8, now() + interval '3 hours', 'Gr.3', p_configuracoes => conf);
  for n in 3..7 loop
    perform pg_temp.como(u[n]);
    perform entrar_lobby(l2);
  end loop;

  -- 1. Dois procedentes não suspendem; o terceiro suspende por 2 dias
  perform pg_temp.procedente(l0, u[3], u[2]);
  perform pg_temp.procedente(l0, u[4], u[2]);
  assert suspenso_ate(u[2]) is null, 'dois não suspendem';
  perform pg_temp.procedente(l0, u[5], u[2]);
  assert suspenso_ate(u[2]) between now() + interval '47 hours' and now() + interval '49 hours', 'suspenso por 2 dias';
  assert (select automatica and motivo = '3 incidentes procedentes em 60 dias' from suspensao where piloto_id = u[2]), 'automática';

  -- 2. Sai sem penalidade do grid da competitiva que não largou; a fila anda
  assert (select situacao = 'saiu' and not gera_dns from inscricao where lobby_id = l1 and piloto_id = u[2]), 'u2 saiu sem DNS';
  assert (select situacao from inscricao where lobby_id = l1 and piloto_id = u[7]) = 'grid', 'u7 subiu da fila';
  -- Host: o lobby continua, ele não pontua
  assert (select situacao = 'grid' and nao_pontua from inscricao where lobby_id = l2 and piloto_id = u[2]), 'host fica, não pontua';
  assert (select estado from lobby where id = l2) = 'agendado', 'lobby do host continua';
  assert (select texto like 'Você está suspenso de competitivas até %' from notificacao where usuario_id = u[2] and tipo = 'suspensao'), 'aviso';

  -- 3. Suspenso não entra nem cria competitiva; amistosa pode
  perform pg_temp.como(u[2]);
  perform pg_temp.espera_erro(format('select entrar_lobby(%L)', l3), 'suspenso de competitivas');
  perform pg_temp.espera_erro(format($q$select criar_lobby('X', 'Spa', 'competitiva', 8, now() + interval '5 hours', 'Gr.3', p_configuracoes => %L)$q$, conf),
    'suspenso de competitivas');
  perform criar_lobby('Amistosa ok', 'Spa', 'amistosa', 8, now() + interval '5 hours', null, null, false);

  -- 4. Resultado do lobby do host suspenso: ele fica de fora, sem DNS
  update lobby set horario_largada = now() - interval '1 hour', horario_original = now() - interval '1 hour' where id = l2;
  perform pg_temp.como(u[8]);
  perform publicar_resultado(l2, (
    select jsonb_agg(jsonb_build_object('piloto_id', u[x.p], 'nome', format('SuspTeste_%s', x.p), 'posicao', x.pos) order by x.pos)
    from unnest(array[2, 3, 4, 5, 6, 7]) with ordinality as x(p, pos)));
  assert not exists (select 1 from resultado_corrida r join corrida c on c.id = r.corrida_id
                     where c.lobby_id = l2 and r.piloto_id = u[2]), 'host que não pontua fora do resultado';
  assert (select count(*) from resultado_corrida r join corrida c on c.id = r.corrida_id where c.lobby_id = l2) = 5, 'os outros 5';

  -- 5. A contagem recomeça depois da suspensão
  perform pg_temp.procedente(l0, u[6], u[2]);
  assert (select count(*) from suspensao where piloto_id = u[2]) = 1, 'um procedente depois não suspende de novo';

  -- 6. Suspensão direta pelo comissário
  perform pg_temp.como(u[3]);
  perform pg_temp.espera_erro(format($q$select suspender_piloto(%L, 2, 'x')$q$, u[4]), 'Só um comissário');
  perform pg_temp.como(u[8]);
  perform pg_temp.espera_erro(format($q$select suspender_piloto(%L, 0, 'x')$q$, u[4]), 'de 1 a 30 dias');
  perform pg_temp.espera_erro(format($q$select suspender_piloto(%L, 2, '  ')$q$, u[4]), 'Escreva o motivo');
  perform pg_temp.espera_erro(format($q$select suspender_piloto(%L, 2, 'x')$q$, u[9]), 'administrador não pode');
  s := suspender_piloto(u[4], 1, 'Ofensa no chat');
  perform pg_temp.como(u[4]);
  perform pg_temp.espera_erro(format('select entrar_lobby(%L)', l3), 'suspenso de competitivas');
  assert (ficha_conduta(u[4]) -> 'suspensao' ->> 'motivo') = 'Ofensa no chat', 'ficha mostra a suspensão ao dono';
  perform pg_temp.como(u[5]);
  assert ficha_conduta(u[4]) -> 'suspensao' is null, 'outro piloto não vê a suspensão';

  -- 7. O administrador cancela; o comissário não
  perform pg_temp.como(u[8]);
  perform pg_temp.espera_erro(format('select cancelar_suspensao(%L)', s), 'Só o administrador');
  perform pg_temp.como(u[9]);
  perform cancelar_suspensao(s);
  assert suspenso_ate(u[4]) is null, 'cancelada';
  perform pg_temp.como(u[4]);
  perform entrar_lobby(l3);

  raise exception 'OK: suspensão passou';
end $$;
