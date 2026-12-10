-- Teste do campeonato em dupla, etapa 1 (especificação, seção 38.17): formato só no rascunho, duplas
-- pelo PI equilibradas no fechamento, ímpar para a reserva, dupla sempre no mesmo lobby, 14 vagas
-- por lobby com separação e a classificação das duplas.
--
-- Uso: npx supabase db query --remote --yes -f supabase/tests/campeonato_dupla.sql
-- Sucesso = "OK: campeonato dupla passou" (o erro final desfaz os dados de teste).

create function pg_temp.como(p uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true);
end $$;

create function pg_temp.erro_de(p_sql text) returns text language plpgsql as $$
begin
  execute p_sql;
  return '';
exception when others then
  return sqlerrm;
end $$;

-- Etapa i: daqui a (2 + 7(i-1)) dias, às 20:00 de Brasília (mais N horas).
create function pg_temp.hora(i integer, p_horas integer default 0) returns timestamptz language sql as $$
  select ((now() at time zone 'America/Sao_Paulo')::date + (2 + 7 * (i - 1)) + time '20:00' + p_horas * interval '1 hour')
         at time zone 'America/Sao_Paulo'
$$;

update parametros set valor = 0 where chave in ('modulo_host_sem_codigo', 'modulo_avaliacao', 'modulo_teste_plus',
                                                'modulo_planos', 'modulo_agenda');

do $$
declare
  -- u1 líder dos dois paddocks (host das etapas); u2..u20 membros, PI crescente (u20 o mais forte)
  u     uuid[] := array[]::uuid[];
  pad   uuid;
  pad2  uuid;
  camp  uuid;
  camp2 uuid;
  lob   uuid;
  e     text;
begin
  update parametros set valor = 1 where chave in ('modulo_pi', 'modulo_lobby_salvo', 'modulo_campeonato');
  update parametros set valor = 2 where chave = 'modulo_paddock';

  for i in 1..20 loop
    u := u || gen_random_uuid();
    insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (u[i], format('campdup%s@racing-ignition.test', i),
            jsonb_build_object('aceite_termos', true, 'psn_id', format('CampDup_%s', i), 'nome_gt7', format('Dup %s', i)),
            'authenticated', 'authenticated');
  end loop;
  for i in 2..20 loop
    update piloto set pi = 1000 + i * 10, corridas_competitivas = 1 where id = u[i];
  end loop;
  update piloto set plano = 'lider_plus' where id = u[1];
  insert into paddock (nome, sigla, lider_id) values ('Dupla Paddock', 'DUP', u[1]) returning id into pad;
  insert into paddock (nome, sigla, lider_id) values ('Dupla Paddock 2', 'DU2', u[1]) returning id into pad2;
  insert into paddock_membro (paddock_id, piloto_id, papel) values (pad, u[1], 'lider'), (pad2, u[1], 'lider');
  for i in 2..20 loop
    insert into paddock_membro (paddock_id, piloto_id, papel) values (pad, u[i], 'membro'), (pad2, u[i], 'membro');
  end loop;

  -- ===== 1. Formato: só o líder, só no rascunho =====
  perform pg_temp.como(u[1]);
  camp := criar_campeonato(pad, 'Copa Dupla', 'Gr.3', 2, 16, p_rascunho => true,
    p_calendario => jsonb_build_array(jsonb_build_object('inicio', pg_temp.hora(1)), jsonb_build_object('inicio', pg_temp.hora(2))));
  e := pg_temp.erro_de(format('select definir_dupla_campeonato(%L, %L)', camp, 'trio'));
  assert e like '%Escolha como formar as duplas%', 'modo inválido: ' || e;
  perform pg_temp.como(u[2]);
  e := pg_temp.erro_de(format('select definir_dupla_campeonato(%L, %L)', camp, 'pi'));
  assert e like '%Só o líder%', 'membro não define: ' || e;
  perform pg_temp.como(u[1]);
  perform definir_dupla_campeonato(camp, 'pi');
  perform publicar_campeonato(camp);
  e := pg_temp.erro_de(format('select definir_dupla_campeonato(%L, null)', camp));
  assert e like '%não muda depois de publicado%', 'travado depois de publicar: ' || e;
  assert (select dupla from campeonato where id = camp) = 'pi', 'em dupla pelo PI';
  assert campeonato_vagas_do(camp) = 16, '16 vagas com um lobby';

  -- ===== 2. Fechamento pelo PI: 7 inscritos, o último (u8) vai para a reserva; duplas equilibradas =====
  for i in 2..8 loop
    perform pg_temp.como(u[i]);
    perform inscrever_campeonato(camp);
  end loop;
  perform pg_temp.como(u[1]);
  perform fechar_inscricoes_campeonato(camp);
  assert (select reserva and dupla is null from campeonato_inscricao where campeonato_id = camp and piloto_id = u[8]), 'u8 (ímpar) na reserva';
  assert not exists (select 1 from inscricao i join campeonato_lobby cl on cl.lobby_id = i.lobby_id
                     where cl.campeonato_id = camp and i.piloto_id = u[8] and i.situacao = 'grid'), 'u8 saiu dos grids';
  assert exists (select 1 from notificacao where usuario_id = u[8] and texto like '%faltou par%'), 'aviso da reserva';
  -- PI: u7 > u6 > u5 > u4 > u3 > u2 → u7+u2, u6+u3, u5+u4
  assert (select count(distinct dupla) from campeonato_inscricao where campeonato_id = camp and not reserva) = 3, 'três duplas';
  assert (select a.dupla = b.dupla from campeonato_inscricao a, campeonato_inscricao b
          where a.campeonato_id = camp and b.campeonato_id = camp and a.piloto_id = u[7] and b.piloto_id = u[2]), 'u7 com u2';
  assert (select a.dupla = b.dupla from campeonato_inscricao a, campeonato_inscricao b
          where a.campeonato_id = camp and b.campeonato_id = camp and a.piloto_id = u[6] and b.piloto_id = u[3]), 'u6 com u3';
  assert (select a.dupla = b.dupla from campeonato_inscricao a, campeonato_inscricao b
          where a.campeonato_id = camp and b.campeonato_id = camp and a.piloto_id = u[5] and b.piloto_id = u[4]), 'u5 com u4';
  assert exists (select 1 from notificacao where usuario_id = u[7] and texto like '%Sua dupla: CampDup_2.%'), 'aviso com a dupla';

  -- ===== 3. Classificação das duplas: u7 1º, u2 2º, u6 3º, u3 DNF =====
  lob := (select lobby_id from campeonato_lobby where campeonato_id = camp and etapa = 1);
  update lobby set horario_largada = now() - interval '3 hours', horario_original = now() - interval '3 hours' where id = lob;
  perform tick();
  perform publicar_resultado(lob, jsonb_build_array(
    jsonb_build_object('piloto_id', u[7], 'nome', 'CampDup_7', 'posicao', 1, 'status', 'FIN'),
    jsonb_build_object('piloto_id', u[2], 'nome', 'CampDup_2', 'posicao', 2, 'status', 'FIN'),
    jsonb_build_object('piloto_id', u[6], 'nome', 'CampDup_6', 'posicao', 3, 'status', 'FIN'),
    jsonb_build_object('piloto_id', u[3], 'nome', 'CampDup_3', 'posicao', 4, 'status', 'DNF')));
  perform pg_temp.como(u[4]);
  assert (select count(*) from campeonato_classificacao_duplas(camp)) = 3, 'as três duplas na tabela';
  assert (select pontos = 43 and vitorias = 1 and posicao = 1 and etapas -> '1' ->> 'pts' = '43'
          from campeonato_classificacao_duplas(camp) where pilotos @> jsonb_build_array(jsonb_build_object('piloto_id', u[7]))),
    'u7 e u2: 25 + 18';
  assert (select pontos = 15 and posicao = 2 from campeonato_classificacao_duplas(camp)
          where pilotos @> jsonb_build_array(jsonb_build_object('piloto_id', u[3]))), 'u6 e u3: 15 + 0';
  assert (select pontos = 0 and posicao = 3 from campeonato_classificacao_duplas(camp)
          where pilotos @> jsonb_build_array(jsonb_build_object('piloto_id', u[5]))), 'u5 e u4: faltaram';
  assert (select pilotos -> 0 ->> 'psn_id' from campeonato_classificacao_duplas(camp) where posicao = 1) = 'CampDup_7', 'quem fez mais primeiro';
  assert (select count(*) from campeonato_classificacao(camp)) = 6, 'a classificação dos pilotos continua';

  -- ===== 4. Escolha do líder com 2 lobbies por PI: 14 vagas por lobby, a dupla fica junta =====
  perform pg_temp.como(u[1]);
  camp2 := criar_campeonato(pad2, 'Copa Dupla 2', 'Gr.3', 2, 32, p_separacao => 'pi', p_rascunho => true,
    p_calendario => jsonb_build_array(
      jsonb_build_object('inicio', pg_temp.hora(1), 'inicio2', pg_temp.hora(1, 2)),
      jsonb_build_object('inicio', pg_temp.hora(2), 'inicio2', pg_temp.hora(2, 2))));
  perform definir_dupla_campeonato(camp2, 'lider');
  perform publicar_campeonato(camp2);
  assert campeonato_vagas_do(camp2) = 28, '28 vagas (14 em cada lobby)';
  for i in 2..20 loop
    perform pg_temp.como(u[i]);
    perform inscrever_campeonato(camp2);
  end loop;
  -- Duplas já combinadas (a tela do líder vem na etapa 2): o mais forte com o mais fraco.
  update campeonato_inscricao set dupla = 1 where campeonato_id = camp2 and piloto_id in (u[20], u[2]);
  update campeonato_inscricao set dupla = 2 where campeonato_id = camp2 and piloto_id in (u[19], u[3]);
  perform pg_temp.como(u[1]);
  perform fechar_inscricoes_campeonato(camp2);
  -- 19 inscritos: o último sem par (u18) vai para a reserva.
  assert (select reserva from campeonato_inscricao where campeonato_id = camp2 and piloto_id = u[18]), 'u18 na reserva';
  assert (select count(*) from campeonato_inscricao where campeonato_id = camp2 and not reserva) = 18, '18 titulares';
  assert (select count(distinct numero) from campeonato_inscricao where campeonato_id = camp2 and dupla = 1) = 1, 'dupla 1 no mesmo lobby';
  assert (select count(distinct numero) from campeonato_inscricao where campeonato_id = camp2 and dupla = 2) = 1, 'dupla 2 no mesmo lobby';
  assert (select max(n) - min(n) <= 2 and max(n) <= 14 from (select count(*) n from campeonato_inscricao
          where campeonato_id = camp2 and not reserva group by numero) x), 'lobbies por igual';
  assert (select count(*) from campeonato_inscricao where campeonato_id = camp2 and not reserva and dupla is null) = 14,
    'os sem par esperam o líder';
  assert exists (select 1 from notificacao where usuario_id = u[10] and texto like '%Sua dupla ainda vai ser definida%'), 'aviso de quem está sem par';
  assert not exists (
    select 1 from inscricao i join campeonato_lobby cl on cl.lobby_id = i.lobby_id
    join campeonato_inscricao ci on ci.campeonato_id = cl.campeonato_id and ci.piloto_id = i.piloto_id
    where cl.campeonato_id = camp2 and i.situacao in ('grid', 'fila') and ci.numero is distinct from cl.numero), 'ninguém no lobby errado';

  raise exception 'OK: campeonato dupla passou (dados de teste desfeitos)';
end $$;
