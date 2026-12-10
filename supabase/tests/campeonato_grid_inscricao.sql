-- Teste do grid na inscrição do campeonato (especificação, seção 38.14): quem se inscreve já entra
-- no grid de todas as etapas; quem passa das vagas fica na reserva e sobe quando alguém sai.
--
-- Uso: npx supabase db query --linked -f supabase/tests/campeonato_grid_inscricao.sql
-- Sucesso = "OK: campeonato grid na inscrição passou" (o erro final desfaz os dados de teste).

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

create function pg_temp.calendario(n integer, p_dias integer default 2) returns jsonb language sql as $$
  select jsonb_agg(jsonb_build_object('inicio', now() + (p_dias + 7 * (i - 1)) * interval '1 day') order by i)
  from generate_series(1, n) i
$$;

update parametros set valor = 0 where chave in ('modulo_host_sem_codigo', 'modulo_avaliacao', 'modulo_teste_plus',
                                                'modulo_planos', 'modulo_agenda');

do $$
declare
  -- u1 líder do paddock (host das etapas); u2..u9 pilotos de fora (campeonato aberto, 6 vagas); no fim, u2 lidera um paddock só de membros
  u    uuid[] := array[]::uuid[];
  pad  uuid;
  camp uuid;
  e    text;
begin
  update parametros set valor = 1 where chave in ('modulo_pi', 'modulo_lobby_salvo', 'modulo_campeonato');
  update parametros set valor = 2 where chave = 'modulo_paddock';

  for i in 1..9 loop
    u := u || gen_random_uuid();
    insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (u[i], format('campgrid%s@racing-ignition.test', i),
            jsonb_build_object('aceite_termos', true, 'psn_id', format('CampGrid_%s', i), 'nome_gt7', format('Grid %s', i)),
            'authenticated', 'authenticated');
  end loop;
  update piloto set plano = 'lider' where id = u[1];
  insert into paddock (nome, sigla, lider_id) values ('Grid Paddock', 'GRD', u[1]) returning id into pad;
  insert into paddock_membro (paddock_id, piloto_id, papel) values (pad, u[1], 'lider');

  perform pg_temp.como(u[1]);
  camp := criar_campeonato(pad, 'Copa Grid', 'Gr.3', 2, 6, p_calendario => pg_temp.calendario(2), p_acesso => 'aberto');
  assert (select count(*) from campeonato_lobby where campeonato_id = camp) = 2, 'duas etapas';

  -- ===== 1. Inscrição: já no grid das duas etapas =====
  for i in 2..7 loop
    perform pg_temp.como(u[i]);
    perform inscrever_campeonato(camp);
  end loop;
  assert (select count(*) from inscricao i join campeonato_lobby cl on cl.lobby_id = i.lobby_id
          where cl.campeonato_id = camp and i.situacao = 'grid' and i.piloto_id = any (u[2:7])) = 12,
    'seis titulares no grid das duas etapas';
  assert (select bool_and(numero = 1 and not reserva) from campeonato_inscricao where campeonato_id = camp), 'titulares';

  -- ===== 2. Passou das vagas: reserva, fora dos grids =====
  perform pg_temp.como(u[8]);
  perform inscrever_campeonato(camp);
  assert (select reserva from campeonato_inscricao where campeonato_id = camp and piloto_id = u[8]), 'u8 na reserva';
  assert not exists (select 1 from inscricao i join campeonato_lobby cl on cl.lobby_id = i.lobby_id
                     where cl.campeonato_id = camp and i.piloto_id = u[8]), 'reserva fora dos grids';

  -- ===== 3. Titular sai: sai dos grids e a reserva sobe =====
  perform pg_temp.como(u[3]);
  perform cancelar_inscricao_campeonato(camp);
  assert (select count(*) from inscricao i join campeonato_lobby cl on cl.lobby_id = i.lobby_id
          where cl.campeonato_id = camp and i.piloto_id = u[3] and i.situacao = 'grid') = 0, 'u3 saiu dos grids';
  assert not (select reserva from campeonato_inscricao where campeonato_id = camp and piloto_id = u[8]), 'u8 subiu';
  assert (select count(*) from inscricao i join campeonato_lobby cl on cl.lobby_id = i.lobby_id
          where cl.campeonato_id = camp and i.piloto_id = u[8] and i.situacao = 'grid') = 2, 'u8 nos dois grids';
  assert exists (select 1 from notificacao where usuario_id = u[8] and texto like '%saiu da reserva%'), 'aviso da vaga';

  -- ===== 4. Volta a se inscrever: vai para a reserva (vagas cheias) =====
  perform pg_temp.como(u[3]);
  perform inscrever_campeonato(camp);
  assert (select reserva from campeonato_inscricao where campeonato_id = camp and piloto_id = u[3]), 'u3 agora na reserva';

  -- ===== 5. Fechamento: mantém os mesmos titulares e grids =====
  perform pg_temp.como(u[1]);
  perform fechar_inscricoes_campeonato(camp);
  assert (select count(*) from inscricao i join campeonato_lobby cl on cl.lobby_id = i.lobby_id
          where cl.campeonato_id = camp and i.situacao = 'grid' and i.piloto_id <> u[1]) = 12, 'doze no grid depois de fechar';
  assert (select reserva from campeonato_inscricao where campeonato_id = camp and piloto_id = u[3]), 'u3 segue na reserva';

  -- ===== 6. Campeonato só de membros: sair do paddock (ou ser removido) cancela a inscrição =====
  update piloto set plano = 'lider' where id = u[2];
  insert into paddock (nome, sigla, lider_id) values ('Grid Membros', 'GRM', u[2]) returning id into pad;
  insert into paddock_membro (paddock_id, piloto_id, papel) values (pad, u[2], 'lider');
  for i in 3..9 loop
    insert into paddock_membro (paddock_id, piloto_id, papel) values (pad, u[i], 'membro');
  end loop;
  perform pg_temp.como(u[2]);
  camp := criar_campeonato(pad, 'Copa Membros', 'Gr.3', 2, 6, p_calendario => pg_temp.calendario(2), p_acesso => 'membros');
  for i in 3..9 loop
    perform pg_temp.como(u[i]);
    perform inscrever_campeonato(camp);
  end loop;
  assert (select reserva from campeonato_inscricao where campeonato_id = camp and piloto_id = u[9]), 'u9 na reserva (membros)';

  perform pg_temp.como(u[3]);
  perform sair_paddock(pad);
  assert not exists (select 1 from campeonato_inscricao where campeonato_id = camp and piloto_id = u[3]), 'u3 sem inscrição';
  assert not exists (select 1 from inscricao i join campeonato_lobby cl on cl.lobby_id = i.lobby_id
                     where cl.campeonato_id = camp and i.piloto_id = u[3] and i.situacao = 'grid'), 'u3 fora dos grids';
  assert not (select reserva from campeonato_inscricao where campeonato_id = camp and piloto_id = u[9]), 'u9 subiu da reserva';
  assert (select count(*) from inscricao i join campeonato_lobby cl on cl.lobby_id = i.lobby_id
          where cl.campeonato_id = camp and i.piloto_id = u[9] and i.situacao = 'grid') = 2, 'u9 nos dois grids (membros)';
  assert exists (select 1 from notificacao where usuario_id = u[3] and texto like '%não faz mais parte do paddock%'), 'aviso ao u3';

  perform pg_temp.como(u[2]);
  perform remover_membro_paddock(pad, u[4]);
  assert not exists (select 1 from campeonato_inscricao where campeonato_id = camp and piloto_id = u[4]), 'u4 removido sem inscrição';
  assert (select count(*) from campeonato_inscricao where campeonato_id = camp) = 5, 'cinco inscritos';

  -- ===== 7. Campeonato só de apoiadores: deixou de ser apoiador (ou moderador) perde a inscrição =====
  update piloto set plano = 'lider' where id = u[3];
  insert into paddock (nome, sigla, lider_id) values ('Grid Apoio', 'GRA', u[3]) returning id into pad;
  insert into paddock_membro (paddock_id, piloto_id, papel) values (pad, u[3], 'lider');
  insert into paddock_membro (paddock_id, piloto_id, papel) values (pad, u[4], 'moderador');
  for i in 5..9 loop
    insert into paddock_membro (paddock_id, piloto_id, papel, apoiador_em) values (pad, u[i], 'membro', now());
  end loop;
  perform pg_temp.como(u[3]);
  camp := criar_campeonato(pad, 'Copa Apoio', 'Gr.3', 2, 6, p_calendario => pg_temp.calendario(2), p_acesso => 'apoiadores');
  for i in 4..9 loop
    perform pg_temp.como(u[i]);
    perform inscrever_campeonato(camp);
  end loop;
  assert (select count(*) from campeonato_inscricao where campeonato_id = camp) = 6, 'seis inscritos (apoio)';

  perform pg_temp.como(u[3]);
  perform definir_apoiador(pad, u[5], false);
  assert not exists (select 1 from campeonato_inscricao where campeonato_id = camp and piloto_id = u[5]), 'u5 sem inscrição';
  assert not exists (select 1 from inscricao i join campeonato_lobby cl on cl.lobby_id = i.lobby_id
                     where cl.campeonato_id = camp and i.piloto_id = u[5] and i.situacao = 'grid'), 'u5 fora dos grids';
  assert exists (select 1 from notificacao where usuario_id = u[5] and texto like '%não é mais apoiador%'), 'aviso ao u5';

  -- Moderador sem apoio que vira membro comum também sai; apoiador que vira moderador fica.
  update paddock_membro set papel = 'membro' where paddock_id = pad and piloto_id = u[4];
  assert not exists (select 1 from campeonato_inscricao where campeonato_id = camp and piloto_id = u[4]), 'u4 sem inscrição';
  update paddock_membro set papel = 'moderador' where paddock_id = pad and piloto_id = u[6];
  assert exists (select 1 from campeonato_inscricao where campeonato_id = camp and piloto_id = u[6]), 'u6 segue inscrito';
  assert (select count(*) from campeonato_inscricao where campeonato_id = camp) = 4, 'quatro inscritos (apoio)';

  raise exception 'OK: campeonato grid na inscrição passou (dados de teste desfeitos)';
end $$;
