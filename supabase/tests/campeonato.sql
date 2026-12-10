-- Teste do campeonato do paddock (especificação, seções 27 e 38).
--
-- Uso: npx supabase db query --linked -f supabase/tests/campeonato.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: campeonato passou".

create function pg_temp.como(p uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true);
end $$;

-- Roda o comando e devolve a mensagem de erro ('' se passou).
create function pg_temp.erro_de(p_sql text) returns text language plpgsql as $$
begin
  execute p_sql;
  return '';
exception when others then
  return sqlerrm;
end $$;

-- Conta as linhas que o usuário p enxerga (RLS de verdade, como o site).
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

-- Calendário de n etapas, uma por semana a partir de daqui a p_dias (com 2 lobbies, o 2º 1 h depois).
create function pg_temp.calendario(n integer, dois boolean, p_dias integer default 2) returns jsonb language sql as $$
  select jsonb_agg(jsonb_build_object('inicio', now() + (p_dias + 7 * (i - 1)) * interval '1 day')
                   || case when dois then jsonb_build_object('inicio2', now() + (p_dias + 7 * (i - 1)) * interval '1 day' + interval '1 hour')
                           else '{}'::jsonb end order by i)
  from generate_series(1, n) i
$$;

-- Calendário com N lobbies por etapa (seção 38.12): inicio, inicio2, inicio3, inicio4, 1 h entre eles.
create function pg_temp.calendario_n(n integer, lobbies integer) returns jsonb language sql as $$
  select jsonb_agg((select jsonb_object_agg(case when k = 1 then 'inicio' else 'inicio' || k end,
                                            now() + (2 + 7 * (i - 1)) * interval '1 day' + (k - 1) * interval '1 hour')
                    from generate_series(1, lobbies) k) order by i)
  from generate_series(1, n) i
$$;

-- Estes lobbies chegam ao início sem código da sala: a regra da seção 5.11 tem teste próprio (host_sem_codigo.sql).
update parametros set valor = 0 where chave = 'modulo_host_sem_codigo';

-- A fase de avaliação do novato (seção 68.4) fica de fora deste teste.
update parametros set valor = 0 where chave = 'modulo_avaliacao';

do $$
declare
  u     uuid[] := array[]::uuid[];   -- u1 líder, u2 moderador, u3..u21 membros, u22 de fora
  adm   uuid := gen_random_uuid();
  pad   uuid;
  camp  uuid;
  camp2 uuid;
  molde uuid;
  lob   uuid;
  lobP  uuid;
  e     text;
  cal   jsonb;
  r     record;
begin
  update parametros set valor = 1 where chave in ('modulo_pi', 'modulo_lobby_salvo');
  update parametros set valor = 2 where chave = 'modulo_paddock';
  update parametros set valor = 0 where chave in ('modulo_campeonato', 'modulo_planos', 'amistosa_exige_resultado', 'print_amistosa');

  for i in 1..22 loop
    u := u || gen_random_uuid();
    insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (u[i], format('camp%s@racing-ignition.test', i),
            jsonb_build_object('aceite_termos', true, 'psn_id', format('CampTeste_%s', i), 'nome_gt7', format('Camp %s', i)),
            'authenticated', 'authenticated');
  end loop;
  insert into auth.users (id, email, raw_user_meta_data, aud, role)
  values (adm, 'camp-adm@racing-ignition.test',
          '{"aceite_termos":true,"psn_id":"CampTeste_Adm","nome_gt7":"Camp Adm"}', 'authenticated', 'authenticated');
  update piloto set papel = 'administrador' where id = adm;
  update piloto set plano = 'lider' where id = u[1];
  -- PI: u3 o maior ... u21 o menor; u20 e u21 nunca correram competitiva
  for i in 3..21 loop
    update piloto set pi = 2000 - i * 10, corridas_competitivas = case when i >= 20 then 0 else 3 end where id = u[i];
  end loop;

  insert into paddock (nome, sigla, lider_id) values ('Camp Paddock', 'CPK', u[1]) returning id into pad;
  insert into paddock_membro (paddock_id, piloto_id, papel) values (pad, u[1], 'lider');
  insert into paddock_membro (paddock_id, piloto_id, papel, permissoes) values (pad, u[2], 'moderador', array['gerenciar_lobby']);
  for i in 3..21 loop
    insert into paddock_membro (paddock_id, piloto_id) values (pad, u[i]);
  end loop;

  -- ===== 1. Quem cria =====
  cal := pg_temp.calendario(3, false);
  perform pg_temp.como(u[1]);
  e := pg_temp.erro_de(format('select criar_campeonato(%L, %L, %L, 3, 8, p_calendario => %L)', pad, 'Copa Teste', 'Gr.3', cal));
  assert e like '%não está liberado%', 'módulo fechado: ' || e;
  update parametros set valor = 1 where chave = 'modulo_campeonato';
  perform pg_temp.como(u[2]);
  e := pg_temp.erro_de(format('select criar_campeonato(%L, %L, %L, 3, 8, p_calendario => %L)', pad, 'Copa Teste', 'Gr.3', cal));
  assert e like '%Só o líder%', 'moderador não cria: ' || e;

  -- ===== 2. Validação =====
  perform pg_temp.como(u[1]);
  e := pg_temp.erro_de(format('select criar_campeonato(%L, %L, %L, 3, 8, p_calendario => %L)', pad, 'ab', 'Gr.3', cal));
  assert e like '%3 a 40%', 'nome: ' || e;
  e := pg_temp.erro_de(format('select criar_campeonato(%L, %L, %L, 3, 8, p_calendario => %L)', pad, 'Copa Teste', 'Rua', cal));
  assert e like '%categoria%', 'categoria: ' || e;
  e := pg_temp.erro_de(format('select criar_campeonato(%L, %L, %L, 1, 8, p_calendario => %L)', pad, 'Copa Teste', 'Gr.3', cal));
  assert e like '%Etapas: de 2 a 12%', 'etapas: ' || e;
  e := pg_temp.erro_de(format('select criar_campeonato(%L, %L, %L, 3, 40, p_calendario => %L)', pad, 'Copa Teste', 'Gr.3', cal));
  assert e like '%de 6 a 32%', 'pilotos: ' || e;
  e := pg_temp.erro_de(format('select criar_campeonato(%L, %L, %L, 3, 20, p_calendario => %L)', pad, 'Copa Teste', 'Gr.3', pg_temp.calendario(3, true)));
  assert e like '%como separar%', 'separação obrigatória: ' || e;
  e := pg_temp.erro_de(format('select criar_campeonato(%L, %L, %L, 3, 8, p_pontos => %L, p_calendario => %L)', pad, 'Copa Teste', 'Gr.3', '{10,12,5}', cal));
  assert e like '%igual ou menos%', 'tabela subindo: ' || e;
  e := pg_temp.erro_de(format('select criar_campeonato(%L, %L, %L, 3, 8, p_pontos => %L, p_calendario => %L)', pad, 'Copa Teste', 'Gr.3', '{120,12,5}', cal));
  assert e like '%0 a 100%', 'pontos fora da faixa: ' || e;
  e := pg_temp.erro_de(format('select criar_campeonato(%L, %L, %L, 4, 8, p_calendario => %L)', pad, 'Copa Teste', 'Gr.3', cal));
  assert e like '%data e a hora de cada etapa%', 'calendário incompleto: ' || e;
  e := pg_temp.erro_de(format('select criar_campeonato(%L, %L, %L, 2, 8, p_calendario => %L)', pad, 'Copa Teste', 'Gr.3',
        jsonb_build_array(jsonb_build_object('inicio', now() + interval '9 days'), jsonb_build_object('inicio', now() + interval '2 days'))));
  assert e like '%ordem de data%', 'etapas fora de ordem: ' || e;
  e := pg_temp.erro_de(format('select criar_campeonato(%L, %L, %L, 3, 8, p_calendario => %L, p_inscricoes_ate => %L)', pad, 'Copa Teste', 'Gr.3', cal, now() + interval '5 days'));
  assert e like '%antes da 1ª etapa%', 'inscrições depois da 1ª etapa: ' || e;
  e := pg_temp.erro_de(format('select criar_campeonato(%L, %L, %L, 3, 8, p_regras => %L, p_calendario => %L)', pad, 'Copa Teste', 'Gr.3',
        array(select 'regra ' || i from generate_series(1, 11) i), cal));
  assert e like '%No máximo 10 regras%', 'regras demais: ' || e;

  -- ===== 3. Criar com 1 lobby por etapa: molde na etapa 1, pista trocada na 2, "A completar" na 3 =====
  molde := salvar_lobby('Molde Gr.4', 'Meu Gr.4', 'Monza', 'amistosa', 12, 'Gr.4', p_regiao => 'Brasil',
                        p_configuracoes => '{"voltas":10,"regras_host":["Sem toque"],"carros_permitidos":["Carro X"]}');
  cal := jsonb_build_array(
    jsonb_build_object('inicio', now() + interval '2 days', 'lobby_salvo', molde),
    jsonb_build_object('inicio', now() + interval '9 days', 'lobby_salvo', molde, 'pista', 'Suzuka Circuit'),
    jsonb_build_object('inicio', now() + interval '16 days'));
  camp := criar_campeonato(pad, '  Copa Teste ', 'Gr.3', 3, 8, p_regras => array[' Largada limpa ', ''], p_calendario => cal);
  assert (select nome = 'Copa Teste' and pontuacao = 'padrao' and pontos[1] = 25 and pontos[10] = 1 and separacao is null
                 and regras = array['Largada limpa']
                 and inscricoes_ate = (select min(l.horario_largada) from campeonato_lobby cl join lobby l on l.id = cl.lobby_id
                                       where cl.campeonato_id = camp) - interval '60 minutes'
          from campeonato where id = camp), 'campeonato gravado';
  assert (select count(*) from campeonato_lobby where campeonato_id = camp) = 3, '1 lobby por etapa';
  select l.* into r from campeonato_lobby cl join lobby l on l.id = cl.lobby_id where cl.campeonato_id = camp and cl.etapa = 1;
  assert r.nome = 'Copa Teste · Etapa 1' and r.pista = 'Monza' and r.tipo = 'amistosa' and r.categoria = 'Gr.3' and r.bop
     and r.vagas = 8 and r.paddock_id = pad and r.host_id = u[1] and r.regiao = 'Brasil'
     and r.configuracoes -> 'voltas' = '10' and r.configuracoes -> 'regras_host' = '["Sem toque"]'
     and not r.configuracoes ? 'carros_permitidos', 'etapa 1 veio do molde, com a categoria do campeonato';
  assert (select l.pista = 'Suzuka Circuit' and not cl.a_completar from campeonato_lobby cl join lobby l on l.id = cl.lobby_id
          where cl.campeonato_id = camp and cl.etapa = 2), 'etapa 2: pista trocada';
  assert (select l.pista = 'A definir' and cl.a_completar from campeonato_lobby cl join lobby l on l.id = cl.lobby_id
          where cl.campeonato_id = camp and cl.etapa = 3), 'etapa 3: a completar';
  assert (select count(*) from notificacao where paddock_id = pad and tipo = 'campeonato' and texto like '%campeonato novo%') = 20,
    'membros avisados (menos quem criou)';
  assert (select count(*) from inscricao i join campeonato_lobby cl on cl.lobby_id = i.lobby_id where cl.campeonato_id = camp) = 0,
    'ninguém no grid antes de fechar as inscrições';

  -- Um por vez
  e := pg_temp.erro_de(format('select criar_campeonato(%L, %L, %L, 3, 8, p_calendario => %L)', pad, 'Outro', 'Gr.3', pg_temp.calendario(3, false)));
  assert e like '%já tem um campeonato em andamento%', 'um por vez: ' || e;

  -- Quem vê: membros e administrador
  assert pg_temp.ve(u[3], format('select 1 from campeonato where id = %L', camp)) = 1, 'membro vê';
  assert pg_temp.ve(u[22], format('select 1 from campeonato where id = %L', camp)) = 0, 'de fora não vê';
  assert pg_temp.ve(adm, format('select 1 from campeonato where id = %L', camp)) = 1, 'administrador vê';
  assert pg_temp.ve(u[22], format('select 1 from campeonato_lobby where campeonato_id = %L', camp)) = 3, 'lobby da etapa é público';

  -- ===== 4. Inscrição =====
  select cl.lobby_id into lob from campeonato_lobby cl where cl.campeonato_id = camp and cl.etapa = 1;
  perform pg_temp.como(u[22]);
  e := pg_temp.erro_de(format('select inscrever_campeonato(%L)', camp));
  assert e like '%Só membros do paddock%', 'de fora não se inscreve: ' || e;
  perform pg_temp.como(u[3]);
  e := pg_temp.erro_de(format('select entrar_lobby(%L)', lob));
  assert e like '%só os pilotos inscritos%', 'membro não entra direto no lobby da etapa: ' || e;
  for i in 1..11 loop      -- 10 pilotos (u1, u3..u11): 8 titulares e 2 reservas; u2 fica de fora
    continue when i = 2;
    perform pg_temp.como(u[i]);
    perform inscrever_campeonato(camp);
  end loop;
  e := pg_temp.erro_de(format('select inscrever_campeonato(%L)', camp));
  assert e like '%já está inscrito%', 'duas vezes: ' || e;
  perform pg_temp.como(u[9]);   -- 8º inscrito sai: o 9º (u10) vira titular
  perform cancelar_inscricao_campeonato(camp);

  -- Fechar: só quem gerencia
  perform pg_temp.como(u[3]);
  e := pg_temp.erro_de(format('select fechar_inscricoes_campeonato(%L)', camp));
  assert e like '%gerenciam o campeonato%', 'membro não fecha: ' || e;
  perform pg_temp.como(u[2]);
  perform fechar_inscricoes_campeonato(camp);
  assert (select inscricoes_fechadas_em is not null from campeonato where id = camp), 'fechadas';
  assert (select count(*) from campeonato_inscricao where campeonato_id = camp and not reserva and numero = 1) = 8, '8 titulares';
  assert (select array_agg(piloto_id) from campeonato_inscricao where campeonato_id = camp and reserva) = array[u[11]], '1 reserva: o último';
  assert (select count(*) from inscricao i join campeonato_lobby cl on cl.lobby_id = i.lobby_id
          where cl.campeonato_id = camp and i.situacao = 'grid') = 24, 'titulares no grid das 3 etapas';
  assert (select count(*) from notificacao where tipo = 'campeonato' and paddock_id = pad and texto like '%inscrições fechadas%') = 8, 'titulares avisados';
  assert exists (select 1 from notificacao where usuario_id = u[11] and texto like '%ficou na reserva%'), 'reserva avisada';
  perform pg_temp.como(u[12]);
  e := pg_temp.erro_de(format('select inscrever_campeonato(%L)', camp));
  assert e like '%estão fechadas%', 'depois de fechar: ' || e;
  perform pg_temp.como(u[3]);
  e := pg_temp.erro_de(format('select cancelar_inscricao_campeonato(%L)', camp));
  assert e like '%já fecharam%', 'não sai depois de fechar: ' || e;
  perform pg_temp.como(u[11]);
  e := pg_temp.erro_de(format('select entrar_lobby(%L)', lob));
  assert e like '%só os pilotos inscritos%', 'reserva não entra: ' || e;

  -- ===== 5. Etapa "A completar": lembrete, confirmação travada, completar pelo Editar lobby =====
  select cl.lobby_id into lobP from campeonato_lobby cl where cl.campeonato_id = camp and cl.etapa = 3;
  update lobby set horario_largada = now() + interval '20 hours', horario_original = now() + interval '20 hours' where id = lobP;
  perform campeonato_tick();
  assert (select count(*) from notificacao where usuario_id = u[1] and lobby_id = lobP and tipo = 'campeonato_completar') = 1, 'lembrete das 24 h';
  perform campeonato_tick();
  assert (select count(*) from notificacao where usuario_id = u[1] and lobby_id = lobP and tipo = 'campeonato_completar') = 1, 'lembrete uma vez só';
  update lobby set horario_largada = now() + interval '20 minutes', horario_original = now() + interval '20 minutes' where id = lobP;
  perform campeonato_tick();
  assert (select count(*) from notificacao where usuario_id = u[1] and lobby_id = lobP and tipo = 'campeonato_completar') = 2, 'aviso na abertura da confirmação';
  perform pg_temp.como(u[3]);
  e := pg_temp.erro_de(format('select confirmar_presenca(%L)', lobP));
  assert e like '%ainda não tem a pista definida%', 'confirmação travada: ' || e;
  perform pg_temp.como(u[2]);   -- moderador completa
  e := pg_temp.erro_de(format('select editar_lobby(%L, %L, %L, 8, %L)', lobP, 'Copa Teste · Etapa 3', 'Fuji', 'Gr.4'));
  assert e like '%categoria da etapa é a do campeonato%', 'categoria travada: ' || e;
  perform editar_lobby(lobP, 'Copa Teste · Etapa 3', 'Fuji International Speedway', 8, 'Gr.3');
  assert (select not a_completar from campeonato_lobby where lobby_id = lobP), 'completada';
  perform pg_temp.como(u[3]);
  perform confirmar_presenca(lobP);
  update lobby set horario_largada = now() + interval '16 days', horario_original = now() + interval '16 days',
                   aviso_confirmacao_em = null where id = lobP;

  -- ===== 6. Resultado e classificação =====
  -- Etapa 1 começou: não encerra sozinha (resultado obrigatório) e aceita print
  update lobby set horario_largada = now() - interval '3 hours', horario_original = now() - interval '3 hours' where id = lob;
  perform tick();
  assert (select encerrado_em is null from lobby where id = lob), 'etapa não encerra sozinha';
  assert (select status from lobby_status where id = lob) = 'aguardando_resultado', 'aguardando resultado';
  assert print_permitido_lobby(lob), 'print liberado na etapa';
  perform pg_temp.como(u[2]);
  e := pg_temp.erro_de(format('select publicar_resultado(%L, %L)', lob, '[{"nome":"x","posicao":1}]'));
  assert e like '%Só o host%', 'moderador não publica: ' || e;
  perform pg_temp.como(u[1]);
  -- u3 vence, u4 2º, u1 3º, u5 DNF; os outros faltaram. Liga (seção 38.17): com o grid de largada (u1 na pole).
  assert lobby_eh_liga(lob), 'a etapa é Liga';
  perform publicar_resultado(lob, jsonb_build_array(
    jsonb_build_object('piloto_id', u[3], 'nome', 'CampTeste_3', 'posicao', 1, 'status', 'FIN', 'posicao_largada', 2),
    jsonb_build_object('piloto_id', u[4], 'nome', 'CampTeste_4', 'posicao', 2, 'status', 'FIN', 'posicao_largada', 3),
    jsonb_build_object('piloto_id', u[1], 'nome', 'CampTeste_1', 'posicao', 3, 'status', 'FIN', 'posicao_largada', 1, 'tempo_classificacao_ms', 95123),
    jsonb_build_object('piloto_id', u[5], 'nome', 'CampTeste_5', 'posicao', 4, 'status', 'DNF', 'posicao_largada', 4)));
  assert (select rc.posicao_largada from resultado_corrida rc join corrida co on co.id = rc.corrida_id
          where co.lobby_id = lob and rc.piloto_id = u[1]) = 1, 'Liga guarda a pole';
  assert (select modo_pi from corrida where lobby_id = lob) = 'nenhum', 'Liga sem PI';
  assert (select pi from piloto where id = u[3]) = 1970, 'o PI não muda';
  -- Liga: quem está no resultado contesta.
  perform pg_temp.como(u[4]);
  assert contestar_resultado(lob, (enum_range(null::tipo_contestacao))[1], 'Teste da Liga') is not null, 'Liga contestada';
  perform pg_temp.como(u[6]);
  assert (select count(*) from campeonato_classificacao(camp)) = 8, 'os 8 titulares na tabela';
  assert (select array_agg(piloto_id order by posicao) from campeonato_classificacao(camp) where posicao <= 3) = array[u[3], u[4], u[1]], 'pódio';
  assert (select pontos = 25 and vitorias = 1 and etapas -> '1' ->> 'pos' = '1' from campeonato_classificacao(camp) where piloto_id = u[3]), '1º: 25';
  assert (select pontos from campeonato_classificacao(camp) where piloto_id = u[4]) = 18, '2º: 18';
  assert (select pontos = 0 and etapas -> '1' ->> 'status' = 'DNF' from campeonato_classificacao(camp) where piloto_id = u[5]), 'DNF: 0';
  assert (select pontos = 0 and etapas = '{}' from campeonato_classificacao(camp) where piloto_id = u[6]), 'falta: 0';
  assert (select grupo from campeonato_classificacao(camp) limit 1) = 1, 'classificação única';
  perform pg_temp.como(u[22]);
  assert (select count(*) from campeonato_classificacao(camp)) = 0, 'de fora não vê a classificação';

  -- Etapa 2 com 1 piloto só: abaixo do mínimo, não pontua
  select cl.lobby_id into lobP from campeonato_lobby cl where cl.campeonato_id = camp and cl.etapa = 2;
  update lobby set horario_largada = now() - interval '1 hour', horario_original = now() - interval '1 hour' where id = lobP;
  perform pg_temp.como(u[1]);
  perform publicar_resultado(lobP, jsonb_build_array(
    jsonb_build_object('piloto_id', u[4], 'nome', 'CampTeste_4', 'posicao', 1, 'status', 'FIN')));
  assert (select pontos = 18 and etapas -> '2' ->> 'pts' = '0' from campeonato_classificacao(camp) where piloto_id = u[4]), 'abaixo do mínimo não pontua';
  assert (select encerrado_em is null from campeonato where id = camp), 'ainda falta a etapa 3';

  -- ===== 7. Fim: a última etapa publicada encerra o campeonato =====
  select cl.lobby_id into lobP from campeonato_lobby cl where cl.campeonato_id = camp and cl.etapa = 3;
  update lobby set horario_largada = now() - interval '1 hour', horario_original = now() - interval '1 hour' where id = lobP;
  perform publicar_resultado(lobP, jsonb_build_array(
    jsonb_build_object('piloto_id', u[4], 'nome', 'CampTeste_4', 'posicao', 1, 'status', 'FIN'),
    jsonb_build_object('piloto_id', u[3], 'nome', 'CampTeste_3', 'posicao', 2, 'status', 'FIN')));
  assert (select encerrado_em is not null from campeonato where id = camp), 'campeonato terminou';
  -- u3 e u4 com 43 pontos e 1 vitória válida cada (a da etapa 2 não conta): desempata quem se inscreveu antes
  assert (select array_agg(piloto_id order by posicao) from campeonato_classificacao(camp) where posicao <= 2) = array[u[3], u[4]],
    'empate: vitórias válidas, melhor resultado e ordem de inscrição';
  assert (select vitorias from campeonato_classificacao(camp) where piloto_id = u[4]) = 1, 'vitória abaixo do mínimo não conta';
  assert exists (select 1 from notificacao where paddock_id = pad and texto like '%terminou%'), 'membros avisados do fim';

  -- ===== 8. Segundo campeonato: 2 lobbies por PI (Ouro e Prata), tabela por posição =====
  camp2 := criar_campeonato(pad, 'Temporada 2', 'Gr.4', 2, 20, 'pi', array[10, 6, 3], p_calendario => pg_temp.calendario(2, true), p_avisar => false);
  assert (select count(*) from campeonato_lobby where campeonato_id = camp2) = 4, '2 lobbies por etapa';
  assert (select array_agg(l.nome order by cl.numero) from campeonato_lobby cl join lobby l on l.id = cl.lobby_id
          where cl.campeonato_id = camp2 and cl.etapa = 1) = array['Temporada 2 · Etapa 1 · Ouro', 'Temporada 2 · Etapa 1 · Prata'], 'nomes Ouro e Prata';
  assert (select bool_and(l.vagas = 16) from campeonato_lobby cl join lobby l on l.id = cl.lobby_id where cl.campeonato_id = camp2), '16 vagas cada';
  for i in 12..21 loop   -- 10 inscritos: u12..u19 com PI (u12 o maior), u20 e u21 sem PI
    perform pg_temp.como(u[i]);
    perform inscrever_campeonato(camp2);
  end loop;
  update campeonato set inscricoes_ate = now() - interval '1 minute' where id = camp2;
  perform campeonato_tick();   -- o relógio fecha no prazo
  assert (select inscricoes_fechadas_em is not null from campeonato where id = camp2), 'fechou no prazo';
  assert (select array_agg(piloto_id order by pi_na_divisao desc) from campeonato_inscricao where campeonato_id = camp2 and numero = 1)
         = array[u[12], u[13], u[14], u[15], u[16]], 'Ouro: a metade de maior PI';
  assert (select count(*) from campeonato_inscricao where campeonato_id = camp2 and numero = 2) = 5, 'Prata: o resto';
  assert (select bool_and(numero = 2) from campeonato_inscricao where campeonato_id = camp2 and piloto_id in (u[20], u[21])), 'sem PI vai para o Prata';
  select cl.lobby_id into lob from campeonato_lobby cl where cl.campeonato_id = camp2 and cl.etapa = 1 and cl.numero = 1;
  select cl.lobby_id into lobP from campeonato_lobby cl where cl.campeonato_id = camp2 and cl.etapa = 1 and cl.numero = 2;
  assert (select count(*) from inscricao where lobby_id = lob and situacao = 'grid') = 5
     and (select count(*) from inscricao where lobby_id = lobP and situacao = 'grid') = 5, 'cada um no grid do lobby dele';
  perform pg_temp.como(u[20]);
  perform sair_lobby(lobP);
  e := pg_temp.erro_de(format('select entrar_lobby(%L)', lob));
  assert e like '%só os pilotos inscritos neste lobby%', 'sem troca de lobby: ' || e;
  perform entrar_lobby(lobP);   -- no dele, volta

  -- Cada divisão com a sua classificação e os seus pontos
  update lobby set horario_largada = now() - interval '1 hour', horario_original = now() - interval '1 hour' where id in (lob, lobP);
  perform pg_temp.como(u[1]);
  perform publicar_resultado(lob, jsonb_build_array(
    jsonb_build_object('piloto_id', u[13], 'nome', 'CampTeste_13', 'posicao', 1, 'status', 'FIN'),
    jsonb_build_object('piloto_id', u[12], 'nome', 'CampTeste_12', 'posicao', 2, 'status', 'FIN')));
  perform publicar_resultado(lobP, jsonb_build_array(
    jsonb_build_object('piloto_id', u[21], 'nome', 'CampTeste_21', 'posicao', 1, 'status', 'FIN'),
    jsonb_build_object('piloto_id', u[17], 'nome', 'CampTeste_17', 'posicao', 2, 'status', 'FIN'),
    jsonb_build_object('piloto_id', u[18], 'nome', 'CampTeste_18', 'posicao', 3, 'status', 'FIN'),
    jsonb_build_object('piloto_id', u[19], 'nome', 'CampTeste_19', 'posicao', 4, 'status', 'FIN')));
  assert (select piloto_id = u[13] and pontos = 10 from campeonato_classificacao(camp2) where grupo = 1 and posicao = 1), 'líder do Ouro';
  assert (select piloto_id = u[21] and pontos = 10 from campeonato_classificacao(camp2) where grupo = 2 and posicao = 1), 'líder do Prata';
  assert (select pontos from campeonato_classificacao(camp2) where piloto_id = u[18]) = 3, '3º: 3';
  assert (select pontos from campeonato_classificacao(camp2) where piloto_id = u[19]) = 0, '4º fora da tabela: 0';

  -- ===== 9. Encerrar antes do fim: só o líder; as etapas que faltam são canceladas =====
  perform pg_temp.como(u[2]);
  e := pg_temp.erro_de(format('select encerrar_campeonato(%L)', camp2));
  assert e like '%Só o líder do paddock encerra%', 'moderador não encerra: ' || e;
  perform pg_temp.como(u[1]);
  perform encerrar_campeonato(camp2);
  assert (select encerrado_em is not null from campeonato where id = camp2), 'encerrado';
  assert (select count(*) from campeonato_lobby cl join lobby l on l.id = cl.lobby_id
          where cl.campeonato_id = camp2 and cl.etapa = 2 and l.estado = 'cancelado') = 2, 'etapa 2 cancelada';

  -- ===== 10. Por inscrição com poucos inscritos: o lobby 2 vazio é cancelado; o administrador cria em qualquer paddock =====
  perform pg_temp.como(adm);
  camp := criar_campeonato(pad, 'Temporada 3', 'Gr.3', 2, 24, 'inscricao', p_calendario => pg_temp.calendario(2, true), p_avisar => false);
  for i in 3..8 loop
    perform pg_temp.como(u[i]);
    perform inscrever_campeonato(camp);
  end loop;
  perform pg_temp.como(adm);
  perform fechar_inscricoes_campeonato(camp);
  assert (select bool_and(numero = 1) from campeonato_inscricao where campeonato_id = camp), 'todos no lobby 1';
  assert (select count(*) from campeonato_lobby cl join lobby l on l.id = cl.lobby_id
          where cl.campeonato_id = camp and cl.numero = 2 and l.estado = 'cancelado') = 2, 'lobby 2 sem pilotos: cancelado';
  assert (select encerrado_em is null from campeonato where id = camp), 'cancelar o lobby vazio não termina o campeonato';

  -- ===== 11. Líder do Paddock Plus: até 64 pilotos, até 4 lobbies (Ouro, Prata, Bronze, Cobre) =====
  perform encerrar_campeonato(camp);
  perform pg_temp.como(u[1]);
  assert campeonato_pilotos_teto(pad) = 32, 'Líder: até 32 pilotos';
  e := pg_temp.erro_de(format('select criar_campeonato(%L, %L, %L, 2, 40, %L, p_calendario => %L)', pad, 'Temporada 4', 'Gr.3', 'pi', pg_temp.calendario_n(2, 3)));
  assert e like '%de 6 a 32%', 'Líder não passa de 32: ' || e;
  update piloto set plano = 'lider_plus' where id = u[1];
  assert campeonato_pilotos_teto(pad) = 64, 'Líder Plus: até 64 pilotos';
  e := pg_temp.erro_de(format('select criar_campeonato(%L, %L, %L, 2, 64, %L, p_calendario => %L)', pad, 'Temporada 4', 'Gr.3', 'pi', pg_temp.calendario(2, true)));
  assert e like '%Falta a data ou a hora%', 'um horário por lobby: ' || e;
  e := pg_temp.erro_de(format('select criar_campeonato(%L, %L, %L, 2, 65, %L, p_calendario => %L)', pad, 'Temporada 4', 'Gr.3', 'pi', pg_temp.calendario_n(2, 4)));
  assert e like '%de 6 a 64%', 'até 64: ' || e;
  camp := criar_campeonato(pad, 'Temporada 4', 'Gr.3', 2, 64, 'pi', p_calendario => pg_temp.calendario_n(2, 4), p_avisar => false);
  assert (select count(*) from campeonato_lobby where campeonato_id = camp) = 8, '4 lobbies por etapa';
  assert (select array_agg(l.nome order by cl.numero) from campeonato_lobby cl join lobby l on l.id = cl.lobby_id
          where cl.campeonato_id = camp and cl.etapa = 1)
         = array['Temporada 4 · Etapa 1 · Ouro', 'Temporada 4 · Etapa 1 · Prata', 'Temporada 4 · Etapa 1 · Bronze', 'Temporada 4 · Etapa 1 · Cobre'],
    'nomes Ouro, Prata, Bronze e Cobre';
  assert (select array_agg(extract(epoch from l.horario_largada - l0.horario_largada)::integer order by cl.numero)
          from campeonato_lobby cl join lobby l on l.id = cl.lobby_id
          join campeonato_lobby c0 on c0.campeonato_id = cl.campeonato_id and c0.etapa = cl.etapa and c0.numero = 1
          join lobby l0 on l0.id = c0.lobby_id
          where cl.campeonato_id = camp and cl.etapa = 1) = array[0, 3600, 7200, 10800], 'cada lobby no seu horário';
  for i in 3..12 loop   -- 10 inscritos, u3 o maior PI
    perform pg_temp.como(u[i]);
    perform inscrever_campeonato(camp);
  end loop;
  perform pg_temp.como(u[1]);
  perform fechar_inscricoes_campeonato(camp);
  assert (select array_agg(n order by numero) from (select numero, count(*) as n from campeonato_inscricao
          where campeonato_id = camp group by numero) x) = array[3, 3, 2, 2]::bigint[], 'divididos por igual: 3, 3, 2 e 2';
  assert (select array_agg(piloto_id order by pi_na_divisao desc) from campeonato_inscricao where campeonato_id = camp and numero = 1)
         = array[u[3], u[4], u[5]], 'Ouro: os 3 de maior PI';
  assert (select bool_and(numero = 4) from campeonato_inscricao where campeonato_id = camp and piloto_id in (u[11], u[12])), 'Cobre: os de menor PI';
  assert (select count(*) from campeonato_lobby cl join inscricao i on i.lobby_id = cl.lobby_id and i.situacao = 'grid'
          where cl.campeonato_id = camp and cl.etapa = 1 and cl.numero = 3) = 2, 'cada um no grid do lobby dele';
  assert exists (select 1 from notificacao where usuario_id = u[11] and texto like '%lobby Cobre%'), 'aviso diz o lobby';

  raise exception 'OK: campeonato passou (dados de teste desfeitos)';
end $$;
