-- Teste do lobby de F1 com mais de uma corrida (especificação, seção 62.10).
--
-- Uso: npx supabase db query --linked -f supabase/tests/f1_varias_corridas.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: F1 várias corridas passou".

create function pg_temp.como(p uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true);
end $$;

-- A trava de horário (seção 59) fica de fora deste teste: os lobbies dele são colados.
update parametros set valor = 0 where chave = 'modulo_agenda';
-- Cobrança aberta (24/10): pilotos de teste sem teste grátis e sem cotas.
update parametros set valor = 0 where chave in ('modulo_teste_plus', 'modulo_planos', 'modulo_avaliacao');
update parametros set valor = 1 where chave = 'modulo_f1';

do $$
declare
  u1    uuid := gen_random_uuid();
  u2    uuid := gen_random_uuid();
  lob   uuid;
  uma   uuid;
  duas  uuid;
  gt7   uuid;
  c2    uuid;
  l     lobby;
  base  jsonb := '{"f1_qualificacao":"Curta","qualificacao_min":18,"f1_distancia":"50%"}';
  conf  jsonb;
  erro  text;
  esperado numeric;
begin
  insert into auth.users (id, email, raw_user_meta_data, aud, role) values
    (u1, 'f1vc1@racing-ignition.test', '{"aceite_termos":true,"psn_id":"F1VC_1","nome_gt7":"VC Um"}', 'authenticated', 'authenticated'),
    (u2, 'f1vc2@racing-ignition.test', '{"aceite_termos":true,"psn_id":"F1VC_2","nome_gt7":"VC Dois"}', 'authenticated', 'authenticated');
  perform pg_temp.como(u2);
  perform definir_ea_id('VC_Dois');
  perform pg_temp.como(u1);
  perform definir_ea_id('VC_Um');

  conf := base || '{"f1_corridas":[{"pista":"  Circuit de Spa-Francorchamps (Bélgica) ","distancia":"25%"},{"pista":"Monza"}]}';

  -- Mais de 3 corridas é recusado
  erro := null;
  begin
    perform criar_lobby('F1 VC', 'Interlagos', 'amistosa', 20, now() + interval '2 hours', 'F1',
      p_configuracoes => base || '{"f1_corridas":[{"pista":"Spa"},{"pista":"Monza"},{"pista":"Suzuka"}]}', p_jogo => 'f1');
  exception when others then erro := sqlerrm;
  end;
  assert erro like '%No máximo 3 corridas%', '4 corridas: ' || coalesce(erro, 'passou');

  -- Corrida sem circuito e distância inválida
  erro := null;
  begin
    perform criar_lobby('F1 VC', 'Interlagos', 'amistosa', 20, now() + interval '2 hours', 'F1',
      p_configuracoes => base || '{"f1_corridas":[{"pista":" "}]}', p_jogo => 'f1');
  exception when others then erro := sqlerrm;
  end;
  assert erro like '%circuito de cada corrida%', 'corrida sem circuito: ' || coalesce(erro, 'passou');
  erro := null;
  begin
    perform criar_lobby('F1 VC', 'Interlagos', 'amistosa', 20, now() + interval '2 hours', 'F1',
      p_configuracoes => base || '{"f1_corridas":[{"pista":"Spa","distancia":"75%"}]}', p_jogo => 'f1');
  exception when others then erro := sqlerrm;
  end;
  assert erro like '%Distância%', 'distância inválida: ' || coalesce(erro, 'passou');

  -- O lobby com 3 corridas: lista limpa (circuito sem espaços, chaves desconhecidas fora)
  lob := criar_lobby('F1 VC', 'Interlagos', 'amistosa', 20, now() + interval '2 hours', 'F1',
    p_configuracoes => conf, p_jogo => 'f1');
  select * into l from lobby where id = lob;
  assert l.configuracoes -> 'f1_corridas'
         = '[{"pista":"Circuit de Spa-Francorchamps (Bélgica)","distancia":"25%"},{"pista":"Monza"}]', 'lista gravada';
  assert lobby_f1_corridas(l) = 3, '3 corridas';
  -- Agenda: corrida 1 (18 + 47,5) + corrida 2 (5 + 18 + 23,75) + corrida 3 (5 + 18 + padrão) + margem
  esperado := 18 + 47.5 + (param('agenda_f1_entre_corridas_min') + 18 + 23.75)
              + (param('agenda_f1_entre_corridas_min') + 18 + param('agenda_corrida_padrao_min')) + param('agenda_margem_min');
  assert lobby_duracao_min(l.pista, l.configuracoes) = esperado, 'duração soma as corridas: ' || lobby_duracao_min(l.pista, l.configuracoes);
  -- Lista vazia = uma corrida (a chave sai)
  uma := criar_lobby('F1 uma', 'Monza', 'amistosa', 20, now() + interval '5 hours', 'F1',
    p_configuracoes => base || '{"f1_corridas":[]}', p_jogo => 'f1');
  assert (select not configuracoes ? 'f1_corridas' from lobby where id = uma), 'lista vazia sai';
  duas := criar_lobby('F1 duas', 'Monza', 'amistosa', 20, now() + interval '8 hours', 'F1',
    p_configuracoes => base || '{"f1_corridas":[{"pista":"Spa"}]}', p_jogo => 'f1');

  -- GT7 não guarda a lista
  gt7 := criar_lobby('GT7 VC', 'Spa', 'amistosa', 16, now() + interval '11 hours',
    p_configuracoes => '{"f1_corridas":[{"pista":"Monza"}]}');
  assert (select not configuracoes ? 'f1_corridas' from lobby where id = gt7), 'GT7 sem a lista';

  -- Tipos de print das corridas
  select * into l from lobby where id = lob;
  assert print_tipo_valido(l, 'corrida2') and print_tipo_valido(l, 'corrida3'), 'prints das corridas 2 e 3';
  assert not print_tipo_valido((select x from lobby x where id = duas), 'corrida3'), 'lobby de 2 corridas sem corrida 3';
  assert not print_tipo_valido((select x from lobby x where id = gt7), 'corrida2'), 'GT7 sem corrida 2';
  assert not print_tipo_valido(l, 'outro') and not print_tipo_valido(l, null), 'tipo desconhecido';

  -- Editar: o aviso cita as corridas
  perform pg_temp.como(u2);
  perform entrar_lobby(lob);
  perform pg_temp.como(u1);
  perform editar_lobby(lob, 'F1 VC', 'Interlagos', 20, 'F1', null, true, null,
    base || '{"f1_corridas":[{"pista":"Suzuka"}]}');
  assert exists (select 1 from notificacao where usuario_id = u2 and lobby_id = lob and tipo = 'lobby_alterado'
                 and texto like '%corridas%'), 'aviso cita as corridas';
  perform editar_lobby(lob, 'F1 VC', 'Interlagos', 20, 'F1', null, true, null, conf);

  -- Encerramento: com 3 corridas, depois do fim estimado + 60 min; com 1, as 2 h de sempre
  update lobby set horario_largada = now() - interval '150 minutes', horario_original = now() - interval '150 minutes'
  where id in (lob, uma);
  select * into l from lobby where id = lob;
  assert lobby_encerra_em(l) = lobby_fim_estimado(l.horario_largada, l.pista, l.configuracoes)
                               + param('f1_encerrar_depois_min') * interval '1 minute', 'encerra depois da última corrida';
  assert (select status <> 'encerrado' and encerra_em = lobby_encerra_em(l) from lobby_status where id = lob), 'visão: 3 corridas ainda abertas';
  assert (select status = 'encerrado' from lobby_status where id = uma), 'visão: 1 corrida encerra em 2 h';

  -- Resultado da corrida 2: só o host (ou comissário), só corridas que existem
  perform pg_temp.como(u2);
  erro := null;
  begin
    perform publicar_resultado_corrida(lob, 2, jsonb_build_array(jsonb_build_object('piloto_id', u2, 'nome', 'F1VC_2', 'posicao', 1, 'status', 'FIN')));
  exception when others then erro := sqlerrm;
  end;
  assert erro like '%Só o host%', 'piloto publicando: ' || coalesce(erro, 'passou');
  perform pg_temp.como(u1);
  erro := null;
  begin
    perform publicar_resultado_corrida(lob, 4, jsonb_build_array(jsonb_build_object('piloto_id', u2, 'nome', 'F1VC_2', 'posicao', 1, 'status', 'FIN')));
  exception when others then erro := sqlerrm;
  end;
  assert erro like '%não tem a corrida 4%', 'corrida 4: ' || coalesce(erro, 'passou');
  erro := null;
  begin
    perform publicar_resultado_corrida(lob, 2, jsonb_build_array(
      jsonb_build_object('piloto_id', u2, 'nome', 'F1VC_2', 'posicao', 1, 'status', 'FIN'),
      jsonb_build_object('piloto_id', u1, 'nome', 'F1VC_1', 'posicao', 1, 'status', 'FIN')));
  exception when others then erro := sqlerrm;
  end;
  assert erro like '%posição repetida%', 'posição repetida: ' || coalesce(erro, 'passou');

  c2 := publicar_resultado_corrida(lob, 2, jsonb_build_array(
    jsonb_build_object('piloto_id', u2, 'nome', 'F1VC_2', 'posicao', 1, 'status', 'FIN', 'melhor_volta_ms', 81234),
    jsonb_build_object('piloto_id', u1, 'nome', 'F1VC_1', 'posicao', 2, 'status', 'FIN'),
    jsonb_build_object('nome', ' Convidado ', 'status', 'DNF'),
    jsonb_build_object('nome', 'Fora', 'status', 'DNS')));
  assert (select count(*) from resultado_corrida_extra where corrida_extra_id = c2) = 3, 'DNS fica de fora';
  assert (select nome_informado from resultado_corrida_extra where corrida_extra_id = c2 and piloto_id is null) = 'Convidado', 'sem conta';
  assert not exists (select 1 from corrida where lobby_id = lob), 'corrida 1 continua sem resultado';

  -- Correção: troca a ordem, mesma publicação
  assert publicar_resultado_corrida(lob, 2, jsonb_build_array(
    jsonb_build_object('piloto_id', u1, 'nome', 'F1VC_1', 'posicao', 1, 'status', 'FIN'),
    jsonb_build_object('piloto_id', u2, 'nome', 'F1VC_2', 'posicao', 2, 'status', 'FIN'))) = c2, 'correção usa a mesma corrida';
  assert (select piloto_id from resultado_corrida_extra where corrida_extra_id = c2 and posicao = 1) = u1, 'ordem corrigida';
  assert (select count(*) from resultado_corrida_extra where corrida_extra_id = c2) = 2, 'linhas antigas saem';

  -- Corrida 3 e a 1 são independentes
  perform publicar_resultado_corrida(lob, 3, jsonb_build_array(jsonb_build_object('piloto_id', u2, 'nome', 'F1VC_2', 'posicao', 1, 'status', 'FIN')));
  perform publicar_resultado(lob, jsonb_build_array(jsonb_build_object('piloto_id', u1, 'nome', 'F1VC_1', 'posicao', 1, 'status', 'FIN')));
  assert (select count(*) from corrida_extra where lobby_id = lob) = 2 and exists (select 1 from corrida where lobby_id = lob), 'três resultados';

  -- Lobby encerrado: o host não publica mais
  update lobby set encerrado_em = now() where id = lob;
  erro := null;
  begin
    perform publicar_resultado_corrida(lob, 3, jsonb_build_array(jsonb_build_object('piloto_id', u2, 'nome', 'F1VC_2', 'posicao', 1, 'status', 'FIN')));
  exception when others then erro := sqlerrm;
  end;
  assert erro like '%já foi encerrado%', 'encerrado: ' || coalesce(erro, 'passou');

  raise exception 'OK: F1 várias corridas passou (dados de teste desfeitos)';
end $$;
