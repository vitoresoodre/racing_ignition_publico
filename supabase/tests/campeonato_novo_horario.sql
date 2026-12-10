-- Teste do novo horário do campeonato (especificação, seção 38.16): o líder acrescenta um lobby em
-- cada etapa, igual ao lobby 1 com outro horário no mesmo dia; a divisão por PI sai no fechamento e
-- tira cada piloto do lobby que não é o dele.
--
-- Uso: npx supabase db query --remote --yes -f supabase/tests/campeonato_novo_horario.sql
-- Sucesso = "OK: campeonato novo horário passou" (o erro final desfaz os dados de teste).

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
                                                'modulo_planos', 'modulo_agenda', 'modulo_campeonato_novo_horario');

do $$
declare
  -- u1 líder do paddock (host das etapas); u2..u20 membros
  u     uuid[] := array[]::uuid[];
  pad   uuid;
  camp  uuid;
  e     text;
  novos jsonb;
begin
  update parametros set valor = 1 where chave in ('modulo_pi', 'modulo_lobby_salvo', 'modulo_campeonato');
  update parametros set valor = 2 where chave = 'modulo_paddock';

  for i in 1..20 loop
    u := u || gen_random_uuid();
    insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (u[i], format('camphor%s@racing-ignition.test', i),
            jsonb_build_object('aceite_termos', true, 'psn_id', format('CampHor_%s', i), 'nome_gt7', format('Hor %s', i)),
            'authenticated', 'authenticated');
  end loop;
  -- PI crescente com o número: o u20 é o mais forte.
  for i in 2..20 loop
    update piloto set pi = 1000 + i * 10, corridas_competitivas = 1 where id = u[i];
  end loop;
  update piloto set plano = 'lider' where id = u[1];
  insert into paddock (nome, sigla, lider_id) values ('Horario Paddock', 'HOR', u[1]) returning id into pad;
  insert into paddock_membro (paddock_id, piloto_id, papel) values (pad, u[1], 'lider');
  for i in 2..20 loop
    insert into paddock_membro (paddock_id, piloto_id, papel) values (pad, u[i], 'membro');
  end loop;

  perform pg_temp.como(u[1]);
  camp := criar_campeonato(pad, 'Copa Horario', 'Gr.3', 2, 16,
    p_calendario => jsonb_build_array(jsonb_build_object('inicio', pg_temp.hora(1)), jsonb_build_object('inicio', pg_temp.hora(2))));

  -- 18 inscritos (o líder, host das etapas, também): 16 no grid do lobby 1, u17 e u18 na reserva.
  for i in 1..18 loop
    perform pg_temp.como(u[i]);
    perform inscrever_campeonato(camp);
  end loop;
  assert (select reserva from campeonato_inscricao where campeonato_id = camp and piloto_id = u[18]), 'u18 na reserva';

  novos := jsonb_build_array(pg_temp.hora(1, 2), pg_temp.hora(2, 2));

  -- ===== 1. Travas =====
  perform pg_temp.como(u[1]);
  e := pg_temp.erro_de(format('select abrir_horario_campeonato(%L, %L)', camp, novos));
  assert e like '%ainda não está liberado%', 'parâmetro em 0: ' || e;
  update parametros set valor = 1 where chave = 'modulo_campeonato_novo_horario';
  perform pg_temp.como(u[2]);
  e := pg_temp.erro_de(format('select abrir_horario_campeonato(%L, %L)', camp, novos));
  assert e like '%Só o líder%', 'membro não abre: ' || e;
  perform pg_temp.como(u[1]);
  e := pg_temp.erro_de(format('select abrir_horario_campeonato(%L, %L)', camp,
                              jsonb_build_array(pg_temp.hora(1, 24), pg_temp.hora(2, 2))));
  assert e like '%mesmo dia%', 'outro dia: ' || e;
  e := pg_temp.erro_de(format('select abrir_horario_campeonato(%L, %L)', camp, jsonb_build_array(pg_temp.hora(1, 2))));
  assert e like '%cada uma das 2 etapas%', 'um horário por etapa: ' || e;

  -- ===== 2. Abre o horário: Ouro e Prata, 32 vagas, reserva vira titular =====
  assert abrir_horario_campeonato(camp, novos) = 2, 'lobby 2';
  assert (select pilotos = 32 and separacao = 'pi' from campeonato where id = camp), '32 pilotos por PI';
  assert (select campeonato_vagas(pilotos, separacao) from campeonato where id = camp) = 30, '30 vagas (15 + host em cada)';
  assert (select count(*) from campeonato_lobby where campeonato_id = camp and numero = 2) = 2, 'um lobby novo por etapa';
  assert (select horario_largada = pg_temp.hora(1, 2) and nome = 'Copa Horario · Etapa 1 · Prata' and vagas = 16
          from lobby where id = (select lobby_id from campeonato_lobby where campeonato_id = camp and etapa = 1 and numero = 2)),
    'lobby 2 da etapa 1';
  assert (select nome from lobby where id = (select lobby_id from campeonato_lobby where campeonato_id = camp and etapa = 1 and numero = 1))
         = 'Copa Horario · Etapa 1 · Ouro', 'lobby 1 vira Ouro';
  assert not (select reserva from campeonato_inscricao where campeonato_id = camp and piloto_id = u[18]), 'u18 saiu da reserva';
  assert exists (select 1 from notificacao where usuario_id = u[2] and texto like '%abriu um novo horário%'), 'aviso aos membros';

  -- ===== 3. Até o fechamento: inscrição nova não entra nos grids; quem cancela sai =====
  perform pg_temp.como(u[19]);
  perform inscrever_campeonato(camp);
  assert not exists (select 1 from inscricao i join campeonato_lobby cl on cl.lobby_id = i.lobby_id
                     where cl.campeonato_id = camp and i.piloto_id = u[19] and i.situacao = 'grid'), 'u19 espera o fechamento';
  perform pg_temp.como(u[5]);
  perform cancelar_inscricao_campeonato(camp);
  assert not exists (select 1 from inscricao i join campeonato_lobby cl on cl.lobby_id = i.lobby_id
                     where cl.campeonato_id = camp and i.piloto_id = u[5] and i.situacao = 'grid'), 'u5 saiu dos grids';

  -- ===== 4. Fechamento: 18 titulares, Ouro (9, os de maior PI) e Prata (9), cada um só no seu lobby;
  --        o líder (sem competitiva, vai para a Prata) fica também no grid do Ouro, sem pontuar =====
  perform pg_temp.como(u[1]);
  perform fechar_inscricoes_campeonato(camp);
  assert (select count(*) from campeonato_inscricao where campeonato_id = camp and numero = 1) = 9, 'nove no Ouro';
  assert (select count(*) from campeonato_inscricao where campeonato_id = camp and numero = 2) = 9, 'nove na Prata';
  assert (select numero from campeonato_inscricao where campeonato_id = camp and piloto_id = u[19]) = 1, 'u19 (maior PI) no Ouro';
  assert (select numero from campeonato_inscricao where campeonato_id = camp and piloto_id = u[2]) = 2, 'u2 (menor PI) na Prata';
  assert not exists (
    select 1 from inscricao i join campeonato_lobby cl on cl.lobby_id = i.lobby_id
    join campeonato_inscricao ci on ci.campeonato_id = cl.campeonato_id and ci.piloto_id = i.piloto_id
    where cl.campeonato_id = camp and i.situacao in ('grid', 'fila') and ci.numero <> cl.numero and i.piloto_id <> u[1]), 'ninguém no lobby errado';
  assert (select count(*) from inscricao i join campeonato_lobby cl on cl.lobby_id = i.lobby_id
          where cl.campeonato_id = camp and i.situacao = 'grid' and i.piloto_id <> u[1]) = 34, '17 pilotos em 2 etapas';
  assert exists (select 1 from notificacao where usuario_id = u[2] and texto like '%lobby Prata (1ª etapa%'), 'aviso com o horário';
  assert (select numero from campeonato_inscricao where campeonato_id = camp and piloto_id = u[1]) = 2, 'líder na Prata';
  assert (select count(*) from inscricao i join campeonato_lobby cl on cl.lobby_id = i.lobby_id
          where cl.campeonato_id = camp and i.piloto_id = u[1] and i.situacao = 'grid' and cl.numero = 2 and not i.nao_pontua) = 2,
    'líder no grid da Prata, pontuando';
  assert (select count(*) from inscricao i join campeonato_lobby cl on cl.lobby_id = i.lobby_id
          where cl.campeonato_id = camp and i.piloto_id = u[1] and i.situacao = 'grid' and cl.numero = 1 and i.nao_pontua) = 2,
    'líder no grid do Ouro, só host';
  assert (select max(n) from (select count(*) n from inscricao i join campeonato_lobby cl on cl.lobby_id = i.lobby_id
          where cl.campeonato_id = camp and i.situacao = 'grid' group by i.lobby_id) x) <= 16, 'até 16 em cada lobby';
  assert (select bool_and(l.host_id = u[1]) from campeonato_lobby cl join lobby l on l.id = cl.lobby_id
          where cl.campeonato_id = camp), 'o dono é o host de todos os lobbies';

  raise exception 'OK: campeonato novo horário passou (dados de teste desfeitos)';
end $$;
