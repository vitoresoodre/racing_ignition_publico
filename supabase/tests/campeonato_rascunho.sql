-- Teste do campeonato em rascunho, de quem pode participar e do filtro por divisão
-- (especificação, seção 38.13).
--
-- Uso: npx supabase db query --linked -f supabase/tests/campeonato_rascunho.sql
-- Sucesso = "OK: campeonato rascunho passou" (o erro final desfaz os dados de teste).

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

create function pg_temp.ve(p uuid, p_sql text) returns bigint language plpgsql as $$
declare
  n bigint;
begin
  perform pg_temp.como(p);
  execute 'set local role authenticated';
  execute format('select count(*) from (%s) x', p_sql) into n;
  execute 'reset role';
  return n;
end $$;

create function pg_temp.calendario(n integer, p_dias integer default 2) returns jsonb language sql as $$
  select jsonb_agg(jsonb_build_object('inicio', now() + (p_dias + 7 * (i - 1)) * interval '1 day') order by i)
  from generate_series(1, n) i
$$;

update parametros set valor = 0 where chave in ('modulo_host_sem_codigo', 'modulo_avaliacao', 'modulo_teste_plus',
                                                'modulo_planos', 'modulo_agenda');

do $$
declare
  u    uuid[] := array[]::uuid[];   -- u1 líder, u2 moderador, u3..u8 membros, u9 e u10 de fora
  pad  uuid;
  camp uuid;
  molde uuid;
  e    text;
  v    jsonb;
begin
  update parametros set valor = 1 where chave in ('modulo_pi', 'modulo_lobby_salvo', 'modulo_campeonato');
  update parametros set valor = 2 where chave = 'modulo_paddock';

  for i in 1..10 loop
    u := u || gen_random_uuid();
    insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (u[i], format('camprasc%s@racing-ignition.test', i),
            jsonb_build_object('aceite_termos', true, 'psn_id', format('CampRasc_%s', i), 'nome_gt7', format('Rasc %s', i)),
            'authenticated', 'authenticated');
  end loop;
  update piloto set plano = 'lider' where id = u[1];
  insert into paddock (nome, sigla, lider_id) values ('Rasc Paddock', 'RSC', u[1]) returning id into pad;
  insert into paddock_membro (paddock_id, piloto_id, papel) values (pad, u[1], 'lider');
  insert into paddock_membro (paddock_id, piloto_id, papel, permissoes) values (pad, u[2], 'moderador', array['gerenciar_lobby']);
  for i in 3..8 loop
    insert into paddock_membro (paddock_id, piloto_id) values (pad, u[i]);
  end loop;
  -- Divisões: u3 Chama, u4 Ignição, u9 (de fora) Faísca; u10 (de fora) sem divisão.
  update piloto set status_pi = 'estabelecido', divisao = 'chama'   where id = u[3];
  update piloto set status_pi = 'estabelecido', divisao = 'ignicao' where id = u[4];
  update piloto set status_pi = 'estabelecido', divisao = 'faisca'  where id = u[9];
  update piloto set status_pi = 'provisorio',   divisao = null      where id = u[10];

  -- ===== 1. Rascunho: sem lobbies, sem aviso, só a organização vê =====
  perform pg_temp.como(u[1]);
  molde := salvar_lobby('Molde Rasc', 'Meu Gr.3', 'Monza', 'amistosa', 12, 'Gr.3', p_regiao => 'Brasil',
                        p_configuracoes => '{"voltas":10}');
  e := pg_temp.erro_de(format('select criar_campeonato(%L, %L, %L, 2, 8, p_calendario => %L, p_rascunho => true, p_acesso => %L)',
        pad, 'Copa Rasc', 'Gr.3', pg_temp.calendario(2), 'qualquer'));
  assert e like '%quem pode participar%', 'acesso inválido: ' || e;
  e := pg_temp.erro_de(format('select criar_campeonato(%L, %L, %L, 2, 8, p_calendario => %L, p_rascunho => true, p_divisoes => %L)',
        pad, 'Copa Rasc', 'Gr.3', pg_temp.calendario(2), '{ouro}'));
  assert e like '%Divisão inválida%', 'divisão inválida: ' || e;

  camp := criar_campeonato(pad, 'Copa Rasc', 'Gr.3', 2, 8,
            p_calendario => jsonb_build_array(jsonb_build_object('inicio', now() + interval '2 days', 'lobby_salvo', molde),
                                              jsonb_build_object('inicio', now() + interval '9 days')),
            p_rascunho => true);
  assert (select publicado_em is null and inscricoes_ate is null and acesso = 'membros' from campeonato where id = camp), 'rascunho salvo';
  assert not exists (select 1 from campeonato_lobby where campeonato_id = camp), 'rascunho não cria lobbies';
  assert not exists (select 1 from notificacao where usuario_id = u[3] and tipo = 'campeonato'), 'rascunho não avisa';
  assert pg_temp.ve(u[1], format('select 1 from campeonato where id = %L', camp)) = 1, 'líder vê o rascunho';
  assert pg_temp.ve(u[2], format('select 1 from campeonato where id = %L', camp)) = 1, 'moderador vê o rascunho';
  assert pg_temp.ve(u[3], format('select 1 from campeonato where id = %L', camp)) = 0, 'membro não vê o rascunho';

  perform pg_temp.como(u[2]);
  v := campeonato_previa(camp);
  assert jsonb_array_length(v) = 2, 'prévia com 2 etapas';
  assert v -> 0 ->> 'pista' = 'Monza' and v -> 0 ->> 'molde' = 'Molde Rasc', 'prévia: pista e molde';
  assert v -> 1 ->> 'pista' is null, 'prévia: etapa a completar';
  assert v -> 0 -> 'lobbies' -> 0 ->> 'nome' = 'Copa Rasc · Etapa 1', 'prévia: nome do lobby';
  e := pg_temp.erro_de(format('select publicar_campeonato(%L)', camp));
  assert e like '%Só o líder%', 'moderador não publica: ' || e;
  e := pg_temp.erro_de(format('select fechar_inscricoes_campeonato(%L)', camp));
  assert e like '%rascunho%', 'rascunho não fecha inscrições: ' || e;
  perform pg_temp.como(u[3]);
  e := pg_temp.erro_de(format('select inscrever_campeonato(%L)', camp));
  assert e like '%não encontrado%', 'rascunho não aceita inscrição: ' || e;
  e := pg_temp.erro_de(format('select campeonato_previa(%L)', camp));
  assert e like '%não encontrado%', 'membro não vê a prévia: ' || e;

  -- Outro campeonato com o rascunho aberto: não
  perform pg_temp.como(u[1]);
  e := pg_temp.erro_de(format('select criar_campeonato(%L, %L, %L, 2, 8, p_calendario => %L)', pad, 'Outra Copa', 'Gr.3', pg_temp.calendario(2)));
  assert e like '%já tem um campeonato%', 'um por vez, contando o rascunho: ' || e;

  -- ===== 2. Alterar o rascunho: aberto, só Chama, Faísca e sem divisão =====
  perform criar_campeonato(pad, 'Copa Aberta', 'Gr.3', 2, 8, p_calendario => pg_temp.calendario(2),
            p_rascunho => true, p_acesso => 'aberto', p_divisoes => array['faisca', 'chama', 'sem', 'chama'], p_campeonato => camp);
  assert (select nome = 'Copa Aberta' and acesso = 'aberto' and divisoes = array['chama', 'faisca', 'sem']
          from campeonato where id = camp), 'rascunho alterado e divisões em ordem';
  assert pg_temp.ve(u[9], format('select 1 from campeonato where id = %L', camp)) = 0, 'de fora não vê o rascunho aberto';
  perform pg_temp.como(u[1]);
  perform criar_campeonato(pad, 'Copa Aberta', 'Gr.3', 2, 8, p_calendario => pg_temp.calendario(2),
            p_rascunho => true, p_acesso => 'aberto', p_divisoes => array['ignicao', 'combustao', 'chama', 'faisca', 'sem'], p_campeonato => camp);
  assert (select divisoes is null from campeonato where id = camp), 'todas marcadas = sem filtro';
  perform criar_campeonato(pad, 'Copa Aberta', 'Gr.3', 2, 8, p_calendario => pg_temp.calendario(2),
            p_rascunho => true, p_acesso => 'aberto', p_divisoes => array['chama', 'faisca', 'sem'], p_campeonato => camp);

  -- ===== 3. Publicar: cria os lobbies, avisa e abre as inscrições =====
  perform publicar_campeonato(camp);
  assert (select publicado_em is not null and inscricoes_ate is not null from campeonato where id = camp), 'publicado com prazo';
  assert (select count(*) from campeonato_lobby where campeonato_id = camp) = 2, 'lobbies criados ao publicar';
  assert exists (select 1 from notificacao where usuario_id = u[3] and tipo = 'campeonato' and texto like '%aberto a todos%'), 'membros avisados';
  e := pg_temp.erro_de(format('select publicar_campeonato(%L)', camp));
  assert e like '%já foi publicado%', 'publica uma vez: ' || e;
  e := pg_temp.erro_de(format('select excluir_rascunho_campeonato(%L)', camp));
  assert e like '%só encerrar%', 'publicado não se exclui: ' || e;
  assert pg_temp.ve(u[9], format('select 1 from campeonato where id = %L', camp)) = 1, 'aberto: de fora vê';

  -- ===== 4. Inscrição no aberto com o filtro de divisão =====
  perform pg_temp.como(u[3]);
  perform inscrever_campeonato(camp);                               -- Chama, membro
  perform pg_temp.como(u[9]);
  perform inscrever_campeonato(camp);                               -- Faísca, de fora
  perform pg_temp.como(u[10]);
  perform inscrever_campeonato(camp);                               -- sem divisão, de fora
  perform pg_temp.como(u[4]);
  e := pg_temp.erro_de(format('select inscrever_campeonato(%L)', camp));
  assert e like '%só para: Chama, Faísca e sem divisão%', 'Ignição fora do filtro: ' || e;
  update piloto set plataforma = 'xbox', psn_id = 'CampRasc8' where id = u[8];
  perform pg_temp.como(u[8]);
  e := pg_temp.erro_de(format('select inscrever_campeonato(%L)', camp));
  assert e like '%Xbox%', 'Xbox não se inscreve: ' || e;
  assert pg_temp.ve(u[9], format('select 1 from campeonato_inscricao where campeonato_id = %L', camp)) = 3, 'de fora vê os inscritos';

  -- Fechar: o titular de fora entra no grid das etapas sem ser membro
  perform pg_temp.como(u[1]);
  perform fechar_inscricoes_campeonato(camp);
  assert (select count(*) from campeonato_lobby cl join inscricao i on i.lobby_id = cl.lobby_id and i.situacao = 'grid'
          where cl.campeonato_id = camp and i.piloto_id in (u[9], u[10])) = 4, 'de fora no grid das 2 etapas';
  -- Quem não é titular continua de fora do lobby do paddock
  perform pg_temp.como(u[4]);
  e := pg_temp.erro_de(format('insert into inscricao (lobby_id, piloto_id, situacao, entrou_grid_em) values (%L, %L, %L, now())',
        (select lobby_id from campeonato_lobby where campeonato_id = camp and etapa = 1), u[4], 'grid'));
  assert e like '%só os pilotos inscritos%', 'não titular não entra: ' || e;
  perform pg_temp.como(u[1]);
  perform encerrar_campeonato(camp);

  -- ===== 5. Só apoiadores =====
  camp := criar_campeonato(pad, 'Copa Apoio', 'Gr.3', 2, 8, p_calendario => pg_temp.calendario(2), p_acesso => 'apoiadores', p_avisar => false);
  assert pg_temp.ve(u[9], format('select 1 from campeonato where id = %L', camp)) = 0, 'apoiadores: de fora não vê';
  perform pg_temp.como(u[5]);
  e := pg_temp.erro_de(format('select inscrever_campeonato(%L)', camp));
  assert e like '%só para os pilotos apoiadores%', 'membro comum não entra: ' || e;
  update paddock_membro set apoiador_em = now() where paddock_id = pad and piloto_id = u[5];
  perform inscrever_campeonato(camp);
  perform pg_temp.como(u[2]);
  perform inscrever_campeonato(camp);                                -- moderador entra
  perform pg_temp.como(u[1]);
  perform encerrar_campeonato(camp);

  -- ===== 6. Excluir rascunho; rascunho não se encerra =====
  camp := criar_campeonato(pad, 'Copa Descartada', 'Gr.3', 2, 8, p_calendario => pg_temp.calendario(2), p_rascunho => true);
  e := pg_temp.erro_de(format('select encerrar_campeonato(%L)', camp));
  assert e like '%exclua o rascunho%', 'rascunho não se encerra: ' || e;
  perform pg_temp.como(u[2]);
  e := pg_temp.erro_de(format('select excluir_rascunho_campeonato(%L)', camp));
  assert e like '%Só o líder%', 'moderador não exclui: ' || e;
  perform pg_temp.como(u[1]);
  perform excluir_rascunho_campeonato(camp);
  assert not exists (select 1 from campeonato where id = camp), 'rascunho excluído';

  -- Rascunho com a data vencida: a publicação recusa e pede para editar
  camp := criar_campeonato(pad, 'Copa Velha', 'Gr.3', 2, 8, p_calendario => pg_temp.calendario(2), p_rascunho => true);
  update campeonato set calendario = jsonb_build_array(jsonb_build_object('inicio', now() - interval '1 day'),
                                                       jsonb_build_object('inicio', now() + interval '5 days'))
  where id = camp;
  e := pg_temp.erro_de(format('select publicar_campeonato(%L)', camp));
  assert e like '%já passou%', 'data vencida: ' || e;

  raise exception 'OK: campeonato rascunho passou (dados de teste desfeitos)';
end $$;
