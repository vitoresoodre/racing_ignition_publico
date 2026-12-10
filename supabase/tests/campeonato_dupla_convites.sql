-- Teste do campeonato em dupla, etapa 2 (especificação, seção 38.17): convites entre os inscritos,
-- o líder montando as duplas, a redivisão dos lobbies e quem fica sem par indo para a reserva
-- quando abre a confirmação da 1ª etapa.
--
-- Uso: npx supabase db query --remote --yes -f supabase/tests/campeonato_dupla_convites.sql
-- Sucesso = "OK: campeonato dupla convites passou" (o erro final desfaz os dados de teste).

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

create function pg_temp.hora(i integer, p_horas integer default 0) returns timestamptz language sql as $$
  select ((now() at time zone 'America/Sao_Paulo')::date + (2 + 7 * (i - 1)) + time '20:00' + p_horas * interval '1 hour')
         at time zone 'America/Sao_Paulo'
$$;

create function pg_temp.dupla_de(p_camp uuid, p uuid) returns smallint language sql as $$
  select dupla from campeonato_inscricao where campeonato_id = p_camp and piloto_id = p
$$;

update parametros set valor = 0 where chave in ('modulo_host_sem_codigo', 'modulo_avaliacao', 'modulo_teste_plus',
                                                'modulo_planos', 'modulo_agenda');

do $$
declare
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

  for i in 1..14 loop
    u := u || gen_random_uuid();
    insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (u[i], format('campconv%s@racing-ignition.test', i),
            jsonb_build_object('aceite_termos', true, 'psn_id', format('CampConv_%s', i), 'nome_gt7', format('Conv %s', i)),
            'authenticated', 'authenticated');
  end loop;
  for i in 2..14 loop
    update piloto set pi = 1000 + i * 10, corridas_competitivas = 1 where id = u[i];
  end loop;
  update piloto set plano = 'lider_plus' where id = u[1];
  insert into paddock (nome, sigla, lider_id) values ('Conv Paddock', 'CNV', u[1]) returning id into pad;
  insert into paddock (nome, sigla, lider_id) values ('Conv Paddock 2', 'CN2', u[1]) returning id into pad2;
  insert into paddock_membro (paddock_id, piloto_id, papel) values (pad, u[1], 'lider'), (pad2, u[1], 'lider');
  for i in 2..14 loop
    insert into paddock_membro (paddock_id, piloto_id, papel) values (pad, u[i], 'membro'), (pad2, u[i], 'membro');
  end loop;

  -- ===== 1. Escolha dos inscritos, um lobby =====
  perform pg_temp.como(u[1]);
  camp := criar_campeonato(pad, 'Copa Convite', 'Gr.3', 2, 16, p_rascunho => true,
    p_calendario => jsonb_build_array(jsonb_build_object('inicio', pg_temp.hora(1)), jsonb_build_object('inicio', pg_temp.hora(2))));
  perform definir_dupla_campeonato(camp, 'inscritos');
  perform publicar_campeonato(camp);
  for i in 2..10 loop
    perform pg_temp.como(u[i]);
    perform inscrever_campeonato(camp);
  end loop;

  perform pg_temp.como(u[11]);
  e := pg_temp.erro_de(format('select convidar_dupla_campeonato(%L, %L)', camp, u[2]));
  assert e like '%Só quem está inscrito%', 'quem não se inscreveu não convida: ' || e;

  -- u2 convida u3, u3 aceita
  perform pg_temp.como(u[2]);
  assert convidar_dupla_campeonato(camp, u[3]) = 'convite', 'convite enviado';
  assert exists (select 1 from notificacao where usuario_id = u[3] and texto like '%CampConv_2 convidou você%'), 'aviso do convite';
  perform pg_temp.como(u[3]);
  perform responder_convite_dupla_campeonato(camp, u[2], true);
  assert pg_temp.dupla_de(camp, u[2]) = pg_temp.dupla_de(camp, u[3]) and pg_temp.dupla_de(camp, u[2]) is not null, 'u2 e u3';
  assert not exists (select 1 from campeonato_dupla_convite where campeonato_id = camp), 'convite apagado';

  -- um convite recebido por vez; os dois se convidando formam na hora
  perform pg_temp.como(u[4]);
  perform convidar_dupla_campeonato(camp, u[5]);
  perform pg_temp.como(u[6]);
  e := pg_temp.erro_de(format('select convidar_dupla_campeonato(%L, %L)', camp, u[5]));
  assert e like '%já tem um convite esperando%', 'um recebido por vez: ' || e;
  e := pg_temp.erro_de(format('select convidar_dupla_campeonato(%L, %L)', camp, u[2]));
  assert e like '%não está disponível%', 'quem tem dupla não é convidado: ' || e;
  perform pg_temp.como(u[5]);
  assert convidar_dupla_campeonato(camp, u[4]) = 'dupla', 'convite cruzado forma a dupla';

  -- recusa
  perform pg_temp.como(u[6]);
  perform convidar_dupla_campeonato(camp, u[7]);
  perform pg_temp.como(u[7]);
  perform responder_convite_dupla_campeonato(camp, u[6], false);
  assert pg_temp.dupla_de(camp, u[6]) is null and pg_temp.dupla_de(camp, u[7]) is null, 'recusou';
  assert exists (select 1 from notificacao where usuario_id = u[6] and texto like '%recusou o convite%'), 'aviso da recusa';

  -- u8 e u9 em dupla; u8 cancela a inscrição: a dupla se desfaz
  perform pg_temp.como(u[8]);
  perform convidar_dupla_campeonato(camp, u[9]);
  perform pg_temp.como(u[9]);
  perform responder_convite_dupla_campeonato(camp, u[8], true);
  perform pg_temp.como(u[8]);
  perform cancelar_inscricao_campeonato(camp);
  assert pg_temp.dupla_de(camp, u[9]) is null, 'saiu, a dupla desfez';
  assert exists (select 1 from notificacao where usuario_id = u[9] and texto like '%saiu do campeonato e a sua dupla%'), 'aviso ao parceiro';

  -- desfazer: um da dupla desfaz; outro piloto não
  perform pg_temp.como(u[6]);
  e := pg_temp.erro_de(format('select desfazer_dupla_campeonato(%L, %L)', camp, u[2]));
  assert e like '%sua própria dupla%', 'só a própria: ' || e;
  perform pg_temp.como(u[3]);
  perform desfazer_dupla_campeonato(camp);
  assert pg_temp.dupla_de(camp, u[2]) is null, 'u3 desfez';
  perform pg_temp.como(u[2]);
  perform convidar_dupla_campeonato(camp, u[3]);
  perform pg_temp.como(u[3]);
  perform responder_convite_dupla_campeonato(camp, u[2], true);

  -- Fecha: titulares u2..u7, u9, u10 (8, par). Sem par: u6, u7, u9, u10. Depois do fechamento
  -- ainda convidam: u6 e u7 fecham a dupla.
  perform pg_temp.como(u[1]);
  perform fechar_inscricoes_campeonato(camp);
  assert (select count(*) from campeonato_inscricao where campeonato_id = camp and not reserva) = 8, '8 titulares';
  perform pg_temp.como(u[6]);
  perform convidar_dupla_campeonato(camp, u[7]);
  perform pg_temp.como(u[7]);
  perform responder_convite_dupla_campeonato(camp, u[6], true);
  assert pg_temp.dupla_de(camp, u[6]) = pg_temp.dupla_de(camp, u[7]), 'u6 e u7 depois do fechamento';

  -- Abre a confirmação da 1ª etapa: u9 e u10 sem par vão para a reserva e saem dos grids.
  lob := (select lobby_id from campeonato_lobby where campeonato_id = camp and etapa = 1);
  update lobby set horario_largada = now() + interval '10 minutes', horario_original = now() + interval '10 minutes' where id = lob;
  perform campeonato_duplas_vigiar();
  assert (select reserva from campeonato_inscricao where campeonato_id = camp and piloto_id = u[9]), 'u9 na reserva';
  assert (select reserva from campeonato_inscricao where campeonato_id = camp and piloto_id = u[10]), 'u10 na reserva';
  assert not exists (select 1 from inscricao i join campeonato_lobby cl on cl.lobby_id = i.lobby_id
                     where cl.campeonato_id = camp and i.piloto_id in (u[9], u[10]) and i.situacao = 'grid'), 'sem par sai dos grids';
  assert (select count(*) from inscricao where lobby_id = lob and situacao = 'grid') = 6, 'as 3 duplas no grid';
  assert exists (select 1 from notificacao where usuario_id = u[9] and texto like '%ficou sem par%'), 'aviso de quem ficou sem par';
  assert (select duplas_fechadas_em is not null from campeonato where id = camp), 'duplas fechadas';
  perform pg_temp.como(u[9]);
  e := pg_temp.erro_de(format('select convidar_dupla_campeonato(%L, %L)', camp, u[10]));
  assert e like '%já fecharam%' or e like '%Só quem está inscrito%', 'depois de fechar, nada muda: ' || e;

  -- ===== 2. Escolha do líder, 2 lobbies por PI =====
  perform pg_temp.como(u[1]);
  camp2 := criar_campeonato(pad2, 'Copa Lider', 'Gr.3', 2, 32, p_separacao => 'pi', p_rascunho => true,
    p_calendario => jsonb_build_array(
      jsonb_build_object('inicio', pg_temp.hora(1), 'inicio2', pg_temp.hora(1, 2)),
      jsonb_build_object('inicio', pg_temp.hora(2), 'inicio2', pg_temp.hora(2, 2))));
  perform definir_dupla_campeonato(camp2, 'lider');
  perform publicar_campeonato(camp2);
  for i in 2..13 loop
    perform pg_temp.como(u[i]);
    perform inscrever_campeonato(camp2);
  end loop;
  perform pg_temp.como(u[13]);
  e := pg_temp.erro_de(format('select convidar_dupla_campeonato(%L, %L)', camp2, u[2]));
  assert e like '%não escolhem a dupla%', 'no modo do líder ninguém convida: ' || e;
  perform pg_temp.como(u[1]);
  e := pg_temp.erro_de(format('select montar_dupla_campeonato(%L, %L, %L)', camp2, u[13], u[2]));
  assert e like '%depois que as inscrições fecham%', 'só depois do fechamento: ' || e;
  perform fechar_inscricoes_campeonato(camp2);
  -- u13 (maior PI, Ouro) e u2 (menor, Prata): ficam juntos num lobby só
  assert (select numero from campeonato_inscricao where campeonato_id = camp2 and piloto_id = u[13]) = 1, 'u13 no Ouro';
  assert (select numero from campeonato_inscricao where campeonato_id = camp2 and piloto_id = u[2]) = 2, 'u2 na Prata';
  perform pg_temp.como(u[13]);
  e := pg_temp.erro_de(format('select montar_dupla_campeonato(%L, %L, %L)', camp2, u[13], u[2]));
  assert e like '%Só o líder%', 'membro não monta: ' || e;
  perform pg_temp.como(u[1]);
  perform montar_dupla_campeonato(camp2, u[13], u[2]);
  assert (select count(distinct numero) from campeonato_inscricao where campeonato_id = camp2 and piloto_id in (u[13], u[2])) = 1,
    'a dupla no mesmo lobby';
  assert not exists (
    select 1 from inscricao i join campeonato_lobby cl on cl.lobby_id = i.lobby_id
    join campeonato_inscricao ci on ci.campeonato_id = cl.campeonato_id and ci.piloto_id = i.piloto_id
    where cl.campeonato_id = camp2 and i.situacao in ('grid', 'fila') and ci.numero is distinct from cl.numero), 'grids acertados';
  assert exists (select 1 from notificacao where usuario_id = u[2] and texto like '%sua dupla é CampConv_13%'), 'aviso da dupla';
  e := pg_temp.erro_de(format('select montar_dupla_campeonato(%L, %L, %L)', camp2, u[13], u[3]));
  assert e like '%já tem dupla%', 'um com dupla: ' || e;
  perform pg_temp.como(u[13]);
  e := pg_temp.erro_de(format('select desfazer_dupla_campeonato(%L)', camp2));
  assert e like '%Só o líder%', 'no modo do líder, o piloto não desfaz: ' || e;
  perform pg_temp.como(u[1]);
  perform desfazer_dupla_campeonato(camp2, u[2]);
  assert pg_temp.dupla_de(camp2, u[13]) is null, 'líder desfez';

  raise exception 'OK: campeonato dupla convites passou (dados de teste desfeitos)';
end $$;
