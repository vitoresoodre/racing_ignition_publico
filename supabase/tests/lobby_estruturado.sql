-- Teste do lobby estruturado: 2 corridas em sequência (especificação, seção 61).
--
-- Uso: npx supabase db query --linked -f supabase/tests/lobby_estruturado.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: lobby estruturado passou".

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

-- Bloco competitivo de teste: Pista X (volta padrão), 15 min de qualificação e 30 min de corrida em cada.
create function pg_temp.bloco(p_nome text, p_inicio timestamptz, p_vagas int default 8, p_codigo text default 'SALA1',
                              p_tipo tipo_corrida default 'competitiva') returns uuid language plpgsql as $$
begin
  return criar_lobby_estruturado(p_nome, p_tipo, p_vagas, p_inicio,
    'Pista X', '{"pneus_permitidos":["Corrida|Médio"],"paradas":1,"minutos":30,"qualificacao_min":15}',
    'Pista Y', '{"pneus_permitidos":["Corrida|Médio"],"paradas":0,"minutos":30,"qualificacao_min":15}',
    'Gr.3', p_configuracoes => '{"regras_host":["Sem toque"]}', p_codigo_sala => p_codigo, p_intervalo_min => 10);
end $$;

create function pg_temp.c2(p_c1 uuid) returns uuid language sql as $$
  select o.id from lobby l join lobby o on o.estrutura_id = l.estrutura_id and o.estrutura_ordem = 2 where l.id = p_c1
$$;

create function pg_temp.sit(p_lobby uuid, p_piloto uuid) returns text language sql as $$
  select situacao::text from inscricao where lobby_id = p_lobby and piloto_id = p_piloto
$$;

update parametros set valor = 0 where chave in ('modulo_planos', 'modulo_lobby_estruturado');
update parametros set valor = 1 where chave in ('modulo_pi', 'modulo_agenda', 'modulo_host_sem_codigo', 'modulo_lobby_secundario');
update parametros set valor = 6 where chave = 'minimo_pilotos_competitiva';
update parametros set valor = 15 where chave = 'agenda_qualificacao_padrao_min';
update parametros set valor = 10 where chave = 'agenda_margem_min';
update parametros set valor = 8 where chave = 'agenda_ritmo_corrida_pct';
update parametros set valor = 120 where chave = 'agenda_volta_padrao_s';

-- Desde 24/10 a cobrança está aberta (conta nova nasce no Plus e as cotas valem): o teste começa com
-- as duas desligadas e liga o que precisar.
update parametros set valor = 0 where chave in ('modulo_teste_plus', 'modulo_planos', 'modulo_avaliacao');

do $$
declare
  u    uuid[] := array[]::uuid[];
  t    timestamptz := date_trunc('minute', now()) + interval '5 hours';
  c1   uuid;
  c2   uuid;
  x    uuid;
  k    integer;
  lin  jsonb := '[]';
  v_c2_antes timestamptz;
begin
  -- u1 host; u2..u8 pilotos; u9 comissário; u10 administrador; u11 piloto com outra prova
  for n in 1..11 loop
    u := u || gen_random_uuid();
    insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (u[n], format('estrut%s@racing-ignition.test', n),
            jsonb_build_object('aceite_termos', true, 'psn_id', format('Estrut_%s', n), 'nome_gt7', format('Estrut %s', n)),
            'authenticated', 'authenticated');
  end loop;
  update piloto set papel = 'supervisor' where id = u[9];
  update piloto set papel = 'administrador' where id = u[10];

  -- 1. Liberação: com o módulo em 0, só o administrador cria
  perform pg_temp.como(u[1]);
  perform pg_temp.deve_falhar(format('select pg_temp.bloco(%L, %L)', 'Bloco', t), 'ainda não está liberado');
  perform pg_temp.como(u[10]);
  perform pg_temp.bloco('Bloco do admin', t + interval '3 days');
  update parametros set valor = 1 where chave = 'modulo_lobby_estruturado';

  -- 2. Criação: duas corridas ligadas; a 2 começa no fim estimado da 1 + 10 min; código nas duas; host nas duas
  perform pg_temp.como(u[1]);
  c1 := pg_temp.bloco('Bloco', t);
  c2 := pg_temp.c2(c1);
  assert c2 is not null, 'Corrida 2 criada';
  assert (select nome from lobby where id = c1) = 'Bloco · Corrida 1' and (select nome from lobby where id = c2) = 'Bloco · Corrida 2', 'nomes';
  assert (select horario_largada from lobby where id = c2)
       = (select lobby_fim_estimado(horario_largada, pista, configuracoes) + interval '10 minutes' from lobby where id = c1), 'início da Corrida 2';
  assert (select pista from lobby where id = c2) = 'Pista Y' and (select (configuracoes ->> 'paradas')::int from lobby where id = c2) = 0,
    'configuração própria da Corrida 2';
  assert (select configuracoes -> 'regras_host' from lobby where id = c2) = '["Sem toque"]', 'regras comuns';
  assert (select codigo from lobby_codigo where lobby_id = c2) = 'SALA1', 'código nas duas';
  assert pg_temp.sit(c2, u[1]) = 'grid', 'host no grid da Corrida 2';
  perform pg_temp.deve_falhar($q$select criar_lobby_estruturado('Multi', 'competitiva', 8, now() + interval '9 days',
    'Pista X', '{"pneus_permitidos":["Corrida|Médio"],"paradas":1,"qualificacao_min":15,"multiclasse":true}',
    'Pista Y', '{"pneus_permitidos":["Corrida|Médio"],"paradas":1,"qualificacao_min":15}', 'Gr.3')$q$, 'multiclasse');

  -- 3. Inscrição única: entrar na 1 põe na 2; a 2 não aceita entrada nem saída própria antes da largada da 1
  for n in 2..7 loop
    perform pg_temp.como(u[n]);
    assert entrar_lobby(c1) = 'grid', 'grid da Corrida 1';
    assert pg_temp.sit(c2, u[n]) = 'grid', 'espelhado na Corrida 2';
  end loop;
  perform pg_temp.como(u[8]);
  perform pg_temp.deve_falhar(format('select entrar_lobby(%L)', c2), 'entre pela Corrida 1');
  perform pg_temp.como(u[7]);
  perform pg_temp.deve_falhar(format('select sair_lobby(%L)', c2), 'pela Corrida 1');
  perform pg_temp.como(u[1]);
  perform pg_temp.deve_falhar(format('select adiar_lobby(%L, %L)', c2, t + interval '1 day'), 'pela Corrida 1');
  perform pg_temp.deve_falhar(format('update lobby set vagas = 9 where id = %L', c2), 'pela Corrida 1');
  perform pg_temp.deve_falhar(format('update lobby set host_id = %L where id = %L', u[2], c2), 'pela Corrida 1');
  -- A tela (lobby_status) enxerga o bloco; o fim estimado de uma corrida é o do bloco inteiro
  assert (select estrutura_ordem from lobby_status where id = c2) = 2
     and (select estrutura_id from lobby_status where id = c1) = (select estrutura_id from lobby where id = c2), 'lobby_status com o bloco';
  assert (select fim_estimado from lobbies_fim_estimado(array[c1]))
       = (select lobby_fim_estimado(horario_largada, pista, configuracoes) from lobby where id = c2), 'fim estimado do bloco';

  -- 4. Sair da 1 antes da largada sai das duas
  perform pg_temp.como(u[7]);
  perform sair_lobby(c1);
  assert pg_temp.sit(c1, u[7]) = 'saiu' and pg_temp.sit(c2, u[7]) = 'saiu', 'saiu das duas';
  perform entrar_lobby(c1);
  assert pg_temp.sit(c2, u[7]) = 'grid', 'voltou às duas';

  -- 5. Trava de horário: o bloco é uma janela só
  perform pg_temp.como(u[11]);
  x := criar_lobby('Outra prova', 'Pista X', 'competitiva', 8, (select horario_largada from lobby where id = c2) + interval '5 minutes',
    'Gr.3', p_configuracoes => '{"pneus_permitidos":["Corrida|Médio"],"paradas":1,"minutos":30,"qualificacao_min":15}');
  perform pg_temp.deve_falhar(format('select entrar_lobby(%L)', c1), 'Horário perto demais');
  perform pg_temp.como(u[2]);
  perform pg_temp.deve_falhar(format('select entrar_lobby(%L)', x), 'Horário perto demais');
  assert agenda_conflito(u[2], c1) is null, 'as corridas do bloco não conflitam entre si';

  -- 6. Fila do bloco com conflito: avisada uma vez (pela Corrida 1)
  update lobby set vagas = 7 where id = c1;   -- lotado (7 no grid)
  assert (select vagas from lobby where id = c2) = 7, 'vagas andam juntas';
  perform pg_temp.como(u[11]);
  assert entrar_lobby(c1) = 'fila', 'u11 na fila do bloco';
  assert pg_temp.sit(c2, u[11]) = 'fila', 'fila espelhada';
  assert (select count(*) from notificacao where usuario_id = u[11] and tipo = 'agenda_fila_conflito') = 1, 'um aviso só';
  perform pg_temp.como(u[11]);
  perform sair_lobby(c1);

  -- 7. Código e adiamento pela Corrida 1
  perform pg_temp.como(u[1]);
  perform definir_codigo_sala(c1, 'SALA2');
  assert (select codigo from lobby_codigo where lobby_id = c2) = 'SALA2', 'código espelhado';
  select horario_largada into v_c2_antes from lobby where id = c2;
  perform adiar_lobby(c1, t + interval '30 minutes');
  assert (select horario_largada from lobby where id = c2) = v_c2_antes + interval '30 minutes', 'adiar a 1 empurra a 2';

  -- 8. Largada da Corrida 1 (todos confirmados): fila encerrada, grid da 2 travado, continua competitiva
  -- (o relógio é simulado: a 1 vem para daqui a 20 min e a 2 anda junto; o horário original da 2
  -- acompanha, como se não tivesse havido adiamento)
  update lobby set horario_largada = now() + interval '20 minutes', horario_original = now() + interval '20 minutes' where id = c1;
  update lobby set horario_original = horario_largada where id = c2;
  for n in 2..7 loop
    perform pg_temp.como(u[n]);
    perform confirmar_presenca(c1);
  end loop;
  assert (select presenca_confirmada_em is not null from inscricao where lobby_id = c2 and piloto_id = u[2]), 'confirmação vale nas duas';
  perform pg_temp.como(u[8]);
  assert entrar_lobby(c1) = 'fila', 'u8 na fila';
  update lobby set horario_largada = now() - interval '1 minute', horario_original = now() - interval '1 minute' where id = c1;
  perform tick();
  assert (select fechado_em is not null and tipo = 'competitiva' from lobby where id = c1), 'Corrida 1 largou competitiva';
  assert pg_temp.sit(c2, u[8]) = 'fila_encerrada', 'fila da 2 encerrada junto';
  assert (select horario_largada > now() and fechado_em is null from lobby where id = c2), 'Corrida 2 ainda por largar';

  -- 9. Entre as corridas: sair da 2 gera DNS nela; ninguém entra na 2
  perform pg_temp.como(u[7]);
  perform sair_lobby(c2);
  assert (select situacao = 'saiu' and gera_dns from inscricao where lobby_id = c2 and piloto_id = u[7]), 'saiu da 2 com DNS';
  assert pg_temp.sit(c1, u[7]) = 'grid', 'continua no grid da 1';
  perform pg_temp.como(u[8]);
  perform pg_temp.deve_falhar(format('select entrar_lobby(%L)', c2), 'entre pela Corrida 1');

  -- 10. Resultado: a 2 só depois da 1
  foreach k in array array[1, 2, 3, 4, 5, 6] loop
    lin := lin || jsonb_build_array(jsonb_build_object('piloto_id', u[k], 'nome', format('Estrut_%s', k), 'posicao', jsonb_array_length(lin) + 1));
  end loop;
  update lobby set horario_largada = now() - interval '1 minute', horario_original = now() - interval '1 minute' where id = c2;
  perform tick();
  perform pg_temp.como(u[9]);
  perform pg_temp.deve_falhar(format('select publicar_resultado(%L, %L)', c2, lin), 'corrida anterior');
  perform publicar_resultado(c1, lin || jsonb_build_array(jsonb_build_object('piloto_id', u[7], 'nome', 'Estrut_7', 'posicao', 7)));
  perform publicar_resultado(c2, lin);
  assert (select count(*) from corrida where lobby_id in (c1, c2)) = 2, 'um resultado por corrida';
  assert exists (select 1 from resultado_corrida r join corrida c on c.id = r.corrida_id
                 where c.lobby_id = c2 and r.piloto_id = u[7] and r.status = 'DNS'), 'DNS na Corrida 2';

  -- 11. Cancelar a 1 antes da largada cancela o bloco
  perform pg_temp.como(u[1]);
  c1 := pg_temp.bloco('Bloco cancelado', t + interval '1 day');
  c2 := pg_temp.c2(c1);
  perform cancelar_lobby(c1);
  assert (select estado = 'cancelado' and cancelado_por = 'host' from lobby where id = c2), 'cancelou as duas';

  -- 12. Sem código no início: o bloco cai, uma punição só (aqui abaixo do mínimo: nenhuma)
  c1 := pg_temp.bloco('Bloco sem código', t + interval '2 days', p_codigo => null);
  c2 := pg_temp.c2(c1);
  update lobby set horario_largada = now() - interval '1 minute', horario_original = now() - interval '1 minute' where id = c1;
  perform tick();
  assert (select estado = 'cancelado' and sem_codigo_em is not null from lobby where id = c1)
     and (select estado = 'cancelado' and sem_codigo_em is not null from lobby where id = c2), 'sem código: as duas canceladas';
  assert not exists (select 1 from pi_evento where lobby_id = c2), 'sem punição na Corrida 2';

  -- 13. Corrida 1 com menos de 6: as duas viram amistosa
  c1 := pg_temp.bloco('Bloco curto', t + interval '4 days');
  c2 := pg_temp.c2(c1);
  update lobby set horario_largada = now() - interval '1 minute', horario_original = now() - interval '1 minute' where id = c1;
  perform tick();
  assert (select tipo from lobby where id = c1) = 'amistosa' and (select tipo from lobby where id = c2) = 'amistosa', 'as duas amistosas';

  -- 14. Sem lobby secundário
  c1 := pg_temp.bloco('Bloco sem secundário', t + interval '5 days');
  perform pg_temp.como(u[2]);
  perform pg_temp.deve_falhar(format('select criar_lobby_secundario(%L)', c1), 'secundário');

  -- 15. Plano: só do Elite para cima (24/10); e o bloco conta como 2 competitivas
  -- (cota de 2 por semana no Elite só para o teste, como a do Plus)
  update parametros set valor = 1 where chave = 'modulo_planos';
  insert into parametros (chave, valor, descricao) values ('lobby_competitiva_semana_elite', 2, 'só no teste')
  on conflict (chave) do update set valor = 2;
  perform pg_temp.como(u[10]);
  perform definir_plano(u[3], 'plus');
  perform pg_temp.como(u[3]);
  assert not pode_lobby_estruturado(), 'Plus não cria lobby estruturado';
  perform pg_temp.deve_falhar(format('select pg_temp.bloco(%L, %L)', 'Bloco do Plus', t + interval '6 days'), 'Piloto Elite');
  perform pg_temp.como(u[10]);
  perform definir_plano(u[3], 'elite');
  perform definir_plano(u[4], 'elite');
  perform pg_temp.como(u[3]);
  assert pode_lobby_estruturado(), 'Elite cria lobby estruturado';
  perform pg_temp.bloco('Bloco do Elite', t + interval '6 days');
  assert (minhas_cotas() -> 'competitiva_semana' ->> 'usadas')::int = 2, 'o bloco gastou 2 competitivas';
  perform pg_temp.como(u[4]);
  perform criar_lobby('Uma do Elite', 'Pista X', 'competitiva', 8, t + interval '8 days', 'Gr.3',
    p_configuracoes => '{"pneus_permitidos":["Corrida|Médio"],"paradas":1,"qualificacao_min":15}');
  perform pg_temp.deve_falhar(format('select pg_temp.bloco(%L, %L)', 'Bloco sem cota', t + interval '7 days'), 'conta como 2 lobbies');
  update parametros set valor = 0 where chave = 'modulo_planos';

  raise exception 'OK: lobby estruturado passou';
end $$;
