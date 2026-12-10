-- Teste do incidente de corrida, etapa 2: procedente com pontos de PI, posições ou DSQ
-- (especificação, seção 26.9; cálculo do PI 4.5).
--
-- Uso: npx supabase db query --linked -f supabase/tests/incidente_penalidade.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: penalidade passou".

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

-- Abre um incidente como p (arquivo gravado direto no Storage).
create function pg_temp.abre(p uuid, p_lobby uuid, p_apontado uuid) returns uuid language plpgsql as $$
declare
  v_nome text := format('%s/%s/%s.mp4', p_lobby, p, gen_random_uuid());
begin
  perform pg_temp.como(p);
  insert into storage.objects (bucket_id, name, owner_id) values ('incidentes', v_nome, p::text);
  return abrir_incidente(p_lobby, p_apontado, 'batida_intencional', 'Lance de teste', v_nome);
end $$;

-- Processa a fila do PI como a Edge Function faria, com +10 para todos (a conta não importa aqui).
create function pg_temp.processar() returns void language plpgsql as $$
declare
  prox jsonb;
  v    jsonb;
begin
  loop
    prox := pi_proxima_corrida();
    exit when prox is null;
    select jsonb_agg(jsonb_build_object(
      'piloto_id', x ->> 'piloto_id', 'status', x ->> 'status',
      'pi_antes', (x ->> 'pi')::numeric, 'corridas_antes', (x ->> 'corridas_competitivas')::int,
      'k_usado', null, 'media_confrontos', null, 'delta_confrontos', 10, 'penalidade', 0,
      'bonus_pole', 0, 'bonus_posicoes', 0, 'delta_total', 10,
      'pi_depois', (x ->> 'pi')::numeric + 10, 'corridas_depois', (x ->> 'corridas_competitivas')::int + 1,
      'status_pi_depois', x ->> 'status_pi', 'divisao_depois', x -> 'divisao', 'faltas_depois', (x ->> 'faltas')::int))
    into v from jsonb_array_elements(prox -> 'participantes') x;
    perform pi_aplicar((prox ->> 'corrida_id')::uuid, v);
  end loop;
end $$;

-- A trava de horário (seção 59) fica de fora deste teste: os lobbies dele são colados.
update parametros set valor = 0 where chave = 'modulo_agenda';
-- A tabela padrão de punições (seção 26.14) tem o teste dela; aqui a decisão é a livre.
update parametros set valor = 0 where chave = 'modulo_tabela_punicoes';
-- Desde 31/10 o incidente é decidido por votação (seção 26.13, teste em votacao_incidente.sql); aqui, um comissário decide.
update parametros set valor = 0 where chave = 'modulo_votacao_incidente';

-- A fase de avaliação do novato (seção 68.4) fica de fora deste teste.
update parametros set valor = 0 where chave = 'modulo_avaliacao';

do $$
declare
  u     uuid[] := array[]::uuid[];
  lob   uuid;
  corr  uuid;
  k_imp uuid;
  k_pts uuid;
  k_pos uuid;
  k_dsq uuid;
  base  numeric;
  conf  jsonb := '{"pneus_permitidos":["Corrida|Médio"],"paradas":1}';
begin
  update parametros set valor = 1 where chave in ('modulo_pi', 'modulo_incidente');
  update parametros set valor = 0 where chave = 'modulo_planos';
  assert (select valor from parametros where chave = 'versao_calculo_pi') >= 4.5, 'cálculo 4.5';
  assert not exists (select 1 from corrida where pi_processado_em is null), 'fila do PI vazia antes do teste';

  -- u1 host; u2..u6 grid; u7 comissário de fora
  for n in 1..7 loop
    u := u || gen_random_uuid();
    insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (u[n], format('penal%s@racing-ignition.test', n),
            jsonb_build_object('aceite_termos', true, 'psn_id', format('PenalTeste_%s', n), 'nome_gt7', format('Penal %s', n)),
            'authenticated', 'authenticated');
  end loop;
  update piloto set papel = 'supervisor' where id = u[7];

  perform pg_temp.como(u[1]);
  lob := criar_lobby('Penal Teste', 'Spa', 'competitiva', 10, now() + interval '2 hours', 'Gr.3', p_configuracoes => conf);
  for n in 2..6 loop
    perform pg_temp.como(u[n]);
    perform entrar_lobby(lob);
  end loop;
  update lobby set horario_largada = now() - interval '2 hours', horario_original = now() - interval '2 hours' where id = lob;

  k_imp := pg_temp.abre(u[2], lob, u[4]);
  k_pts := pg_temp.abre(u[2], lob, u[4]);
  k_pos := pg_temp.abre(u[3], lob, u[5]);
  k_dsq := pg_temp.abre(u[3], lob, u[6]);

  -- 1. Antes do resultado: punir no resultado não dá; advertência e improcedente dão
  perform pg_temp.como(u[7]);
  perform pg_temp.espera_erro(format($q$select decidir_incidente(%L, 'dsq', 'x')$q$, k_dsq), 'Aguarde o resultado');
  perform pg_temp.espera_erro(format($q$select decidir_incidente(%L, 'penalidade', 'x')$q$, k_pts), 'informe as posições ou os pontos');
  perform pg_temp.espera_erro(format($q$select decidir_incidente(%L, 'penalidade', 'x', 2, 5)$q$, k_pts), 'informe as posições ou os pontos');
  perform pg_temp.espera_erro(format($q$select decidir_incidente(%L, 'advertencia', 'x', 2)$q$, k_pts), 'só na penalidade');
  perform decidir_incidente(k_imp, 'incidente_corrida', 'Lance normal de corrida.');
  assert (select texto like '%improcedente%' and texto not like '%recurso%' from notificacao where usuario_id = u[4] and tipo = 'incidente_decidido'),
    'improcedente, sem recurso';

  -- Resultado: u1, u5, u2, u3, u4, u6 (publicado pelo comissário, sem print), PI processado
  corr := publicar_resultado(lob, (
    select jsonb_agg(jsonb_build_object('piloto_id', u[x.p], 'nome', format('PenalTeste_%s', x.p), 'posicao', x.pos) order by x.pos)
    from unnest(array[1, 5, 2, 3, 4, 6]) with ordinality as x(p, pos)));
  perform pg_temp.processar();
  base := (select pi from piloto where id = u[4]);

  -- 2. Pontos de PI: evento 'conduta' logo depois da corrida, refeito na fila
  perform pg_temp.espera_erro(format($q$select decidir_incidente(%L, 'penalidade', 'x', null, 101)$q$, k_pts), 'Tirar de 0,01 a 100');
  perform decidir_incidente(k_pts, 'penalidade', 'Batida evitável.', null, 5);
  assert (select pontos_pi = 5 and posicoes is null and estado = 'penalidade' from incidente where id = k_pts), 'pontos guardados';
  assert (select tipo = 'conduta' and valor = -5 and aplicado_em is null from pi_evento where incidente_id = k_pts), 'evento criado';
  assert (select pi_processado_em is null from corrida where id = corr), 'corrida volta para a fila';
  perform pg_temp.processar();
  assert (select pi from piloto where id = u[4]) = base - 5, 'perdeu 5 PI';
  assert (select delta_total = -5 from historico_pi h join pi_evento e on e.id = h.evento_id
          where e.incidente_id = k_pts and h.piloto_id = u[4]), 'histórico do evento';
  assert (select texto like '%perde 5 PI%recurso%' from notificacao where usuario_id = u[4] and tipo = 'incidente_decidido'
          and texto like '%procedente, perde%'), 'aviso dos pontos';

  -- 3. Posições: u5 (2º) perde 2 e vai a 4º; u2 e u3 sobem
  perform pg_temp.espera_erro(format($q$select decidir_incidente(%L, 'penalidade', 'x', 0)$q$, k_pos), 'de 1 a 30');
  perform decidir_incidente(k_pos, 'penalidade', 'Empurrou para fora.', 2);
  assert (select array_agg(piloto_id order by posicao) from resultado_corrida where corrida_id = corr and status = 'FIN')
         = array[u[1], u[2], u[3], u[5], u[4], u[6]], 'nova ordem';
  assert (select posicao from resultado_corrida where corrida_id = corr and piloto_id = u[5]) = 4, 'u5 em 4º';
  assert exists (select 1 from log_edicao_resultado where corrida_id = corr and acao = 'correcao'), 'correção registrada';
  assert (select pi_processado_em is null from corrida where id = corr), 'PI refeito';
  perform pg_temp.processar();
  assert (select pi from piloto where id = u[4]) = base - 5, 'o evento dos pontos sobrevive ao reprocessamento';

  -- 4. DSQ
  perform decidir_incidente(k_dsq, 'dsq', 'Bloqueio perigoso.');
  assert (select status from resultado_corrida where corrida_id = corr and piloto_id = u[6]) = 'DSQ', 'u6 DSQ';
  perform pg_temp.processar();
  perform pg_temp.como(u[7]);

  -- 5. Posições só para quem terminou; o último não desce
  k_pos := pg_temp.abre(u[4], lob, u[6]);
  perform pg_temp.como(u[7]);
  perform pg_temp.espera_erro(format($q$select decidir_incidente(%L, 'penalidade', 'x', 1)$q$, k_pos), 'só vale para quem terminou');
  perform pg_temp.espera_erro(format($q$select decidir_incidente(%L, 'dsq', 'x')$q$, k_pos), 'já está como DSQ');
  k_dsq := pg_temp.abre(u[5], lob, u[4]);
  perform pg_temp.como(u[7]);
  perform pg_temp.espera_erro(format($q$select decidir_incidente(%L, 'penalidade', 'x', 1)$q$, k_dsq), 'já é o último');

  -- 6. Corrida sem PI (virou amistosa): pontos não, posições sim
  update corrida set modo_pi = 'nenhum', tipo_final = 'amistosa' where id = corr;
  perform pg_temp.espera_erro(format($q$select decidir_incidente(%L, 'penalidade', 'x', null, 3)$q$, k_dsq), 'só vale em competitiva que valeu PI');

  raise exception 'OK: penalidade passou';
end $$;
