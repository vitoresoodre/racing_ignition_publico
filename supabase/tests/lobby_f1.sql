-- Teste do lobby de F1 (especificação, seção 62).
--
-- Uso: npx supabase db query --linked -f supabase/tests/lobby_f1.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: lobby F1 passou".

create function pg_temp.como(p uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true);
end $$;

-- A trava de horário (seção 59) fica de fora deste teste: os lobbies dele são colados.
update parametros set valor = 0 where chave = 'modulo_agenda';
-- Cobrança aberta (24/10): pilotos de teste sem teste grátis e sem cotas.
update parametros set valor = 0 where chave in ('modulo_teste_plus', 'modulo_planos', 'modulo_avaliacao');
update parametros set valor = 0 where chave = 'modulo_f1';
-- A competitiva de F1 (seção 62.11) tem teste próprio: aqui fica fechada.
update parametros set valor = 0 where chave = 'modulo_f1_competitiva';

do $$
declare
  u1   uuid := gen_random_uuid();
  u2   uuid := gen_random_uuid();
  ux   uuid := gen_random_uuid();
  lob  uuid;
  gt7  uuid;
  sec  uuid;
  l    lobby;
  conf jsonb := '{"f1_qualificacao":"Curta","qualificacao_min":18,"f1_distancia":"50%","clima":"Dinâmico","dano":"Padrão",'
                '"f1_safety_car":"Padrão","f1_colisoes":"Ligadas","crossplay":true,"f1_parc_ferme":true,'
                '"pneus_permitidos":["Corrida|Médio"],"paradas":1,"voltas":12,"regras_host":["  Sem  cortar a chicane "]}';
  erro text;
begin
  insert into auth.users (id, email, raw_user_meta_data, aud, role) values
    (u1, 'f1teste1@racing-ignition.test', '{"aceite_termos":true,"psn_id":"F1Teste_1","nome_gt7":"F1 Um"}', 'authenticated', 'authenticated'),
    (u2, 'f1teste2@racing-ignition.test', '{"aceite_termos":true,"psn_id":"F1Teste_2","nome_gt7":"F1 Dois"}', 'authenticated', 'authenticated');

  perform pg_temp.como(u1);

  -- Módulo desligado: só o administrador cria
  begin
    perform criar_lobby('F1 de teste', 'Silverstone Circuit', 'amistosa', 20, now() + interval '2 hours', 'F1', p_jogo => 'f1');
  exception when others then erro := sqlerrm;
  end;
  assert erro like '%F1 ainda não está liberado%', 'módulo desligado: ' || coalesce(erro, 'passou');
  update parametros set valor = 1 where chave = 'modulo_f1';

  -- Sem EA ID o host não entra no próprio lobby
  erro := null;
  begin
    perform criar_lobby('F1 de teste', 'Silverstone Circuit', 'amistosa', 20, now() + interval '2 hours', 'F1', p_jogo => 'f1');
  exception when others then erro := sqlerrm;
  end;
  assert erro like '%EA ID%', 'host sem EA ID: ' || coalesce(erro, 'passou');

  -- EA ID: limpa os espaços; vírgula é recusada
  perform definir_ea_id('  Piloto  F1_um ');
  assert (select ea_id from piloto where id = u1) = 'Piloto F1_um', 'EA ID gravado';
  erro := null;
  begin
    perform definir_ea_id('a,b');
  exception when others then erro := sqlerrm;
  end;
  assert erro like '%EA ID%', 'EA ID com vírgula';

  -- Competitiva na F1 é recusada com o módulo dela fechado
  erro := null;
  begin
    perform criar_lobby('F1 comp', 'Monza', 'competitiva', 20, now() + interval '2 hours', 'F1', p_jogo => 'f1');
  exception when others then erro := sqlerrm;
  end;
  assert erro like '%competitiva de F1 ainda não está liberada%', 'competitiva recusada: ' || coalesce(erro, 'passou');

  -- Opção inválida da F1
  erro := null;
  begin
    perform criar_lobby('F1 ruim', 'Monza', 'amistosa', 20, now() + interval '2 hours', 'F1',
      p_configuracoes => '{"f1_safety_car":"Sempre"}', p_jogo => 'f1');
  exception when others then erro := sqlerrm;
  end;
  assert erro like '%Safety car%', 'opção inválida: ' || coalesce(erro, 'passou');

  -- O lobby de F1: 20 vagas, chaves do GT7 fora, as da F1 ficam, sem código da sala
  lob := criar_lobby('F1 de teste', 'Silverstone Circuit', 'amistosa', 20, now() + interval '2 hours', 'F1',
    'carro ignorado', true, p_configuracoes => conf, p_codigo_sala => 'ABC123', p_jogo => 'f1');
  select * into l from lobby where id = lob;
  assert l.jogo = 'f1' and l.vagas = 20 and l.carro is null and l.categoria = 'F1', 'colunas do lobby F1';
  assert not l.configuracoes ?| array['pneus_permitidos', 'paradas', 'voltas'], 'chaves do GT7 saem';
  assert l.configuracoes ->> 'f1_distancia' = '50%' and (l.configuracoes -> 'crossplay')::boolean, 'chaves da F1 ficam';
  assert l.configuracoes -> 'regras_host' = '["Sem cortar a chicane"]', 'regras do host passam pela validação comum';
  assert not exists (select 1 from lobby_codigo where lobby_id = lob), 'F1 não guarda código';
  assert (select codigo_informado and jogo = 'f1' from lobby_status where id = lob), 'visão: código conta como informado';
  assert print_permitido(l), 'print liberado na F1';
  assert not lobby_sem_codigo_cancelar(lob), 'não cancela por falta de código';
  -- Agenda: 18 de qualificação + 50% de 95 + margem
  assert lobby_duracao_min(l.pista, l.configuracoes) = 18 + 47.5 + param('agenda_margem_min'), 'duração estimada da F1';
  assert lobby_duracao_min('x', '{"f1_distancia":"5 voltas","qualificacao_min":10}')
         = 10 + 5 * param('agenda_f1_volta_min') + param('agenda_margem_min'), 'duração em voltas';

  -- GT7 continua com 16 vagas e sem as chaves da F1
  erro := null;
  begin
    perform criar_lobby('GT7 cheio', 'Spa', 'amistosa', 20, now() + interval '2 hours');
  exception when others then erro := sqlerrm;
  end;
  assert erro like '%lobby_vagas_check%', 'GT7 com 20 vagas: ' || coalesce(erro, 'passou');
  gt7 := criar_lobby('GT7 normal', 'Spa', 'amistosa', 16, now() + interval '2 hours', p_configuracoes => '{"f1_distancia":"50%","crossplay":true}');
  assert (select jogo = 'gt7' and not configuracoes ?| array['f1_distancia', 'crossplay'] from lobby where id = gt7), 'GT7 sem chaves da F1';

  -- Piloto sem EA ID não entra; com, entra
  perform pg_temp.como(u2);
  erro := null;
  begin
    perform entrar_lobby(lob);
  exception when others then erro := sqlerrm;
  end;
  assert erro like '%EA ID%', 'piloto sem EA ID: ' || coalesce(erro, 'passou');
  perform definir_ea_id('Dois_F1');
  perform entrar_lobby(lob);
  assert exists (select 1 from inscricao where lobby_id = lob and piloto_id = u2 and situacao = 'grid'), 'entrou com EA ID';
  -- No GT7, o EA ID não é pedido
  perform definir_ea_id(null);
  perform entrar_lobby(gt7);

  -- Editar: o aviso cita a distância; 21 vagas é recusado
  perform pg_temp.como(u1);
  perform editar_lobby(lob, 'F1 de teste', 'Silverstone Circuit', 20, 'F1', null, true, null,
    conf || '{"f1_distancia":"100%"}');
  assert exists (select 1 from notificacao where usuario_id = u2 and lobby_id = lob and tipo = 'lobby_alterado'
                 and texto like '%(distância)%'), 'aviso cita a distância';
  erro := null;
  begin
    perform editar_lobby(lob, 'F1 de teste', 'Silverstone Circuit', 21, 'F1', null, true, null, conf);
  exception when others then erro := sqlerrm;
  end;
  assert erro like '%de 2 a 20%', '21 vagas: ' || coalesce(erro, 'passou');

  -- O jogo não muda e a F1 não vira competitiva com o módulo dela fechado
  erro := null;
  begin
    update lobby set jogo = 'gt7' where id = lob;
  exception when others then erro := sqlerrm;
  end;
  assert erro like '%jogo do lobby não muda%', 'jogo travado: ' || coalesce(erro, 'passou');
  erro := null;
  begin
    update lobby set tipo = 'competitiva' where id = lob;
  exception when others then erro := sqlerrm;
  end;
  assert erro like '%competitiva de F1 ainda não está liberada%', 'tipo travado: ' || coalesce(erro, 'passou');

  -- O lobby secundário herda o jogo do original
  insert into lobby (host_id, nome, pista, tipo, categoria, bop, vagas, configuracoes, horario_largada, horario_original, secundario_de)
  values (u1, 'F1 de teste · 2', l.pista, 'amistosa', 'F1', true, 20, l.configuracoes, l.horario_largada, l.horario_largada, lob)
  returning id into sec;
  assert (select jogo from lobby where id = sec) = 'f1', 'secundário herda a F1';

  -- Cadastro pelo Xbox (seção 62.8): Gamertag no lugar do ID da PSN, EA ID obrigatório, sem nome no GT7
  update parametros set valor = 0 where chave = 'modulo_f1';
  assert not cadastro_xbox_liberado(), 'Xbox fechado sem a F1';
  erro := null;
  begin
    insert into auth.users (id, email, raw_user_meta_data, aud, role) values
      (gen_random_uuid(), 'f1xbox0@racing-ignition.test', '{"aceite_termos":true,"plataforma":"xbox","psn_id":"Xbox Fechado","ea_id":"Fechado_EA"}', 'authenticated', 'authenticated');
  exception when others then erro := sqlerrm;
  end;
  assert erro like '%Xbox ainda não está liberado%', 'Xbox fechado: ' || coalesce(erro, 'passou');
  update parametros set valor = 1 where chave = 'modulo_f1';
  assert cadastro_xbox_liberado(), 'Xbox aberto com a F1';
  erro := null;
  begin
    insert into auth.users (id, email, raw_user_meta_data, aud, role) values
      (gen_random_uuid(), 'f1xbox1@racing-ignition.test', '{"aceite_termos":true,"plataforma":"xbox","psn_id":"Sem EA"}', 'authenticated', 'authenticated');
  exception when others then erro := sqlerrm;
  end;
  assert erro like '%EA ID%', 'Xbox sem EA ID: ' || coalesce(erro, 'passou');
  erro := null;
  begin
    insert into auth.users (id, email, raw_user_meta_data, aud, role) values
      (gen_random_uuid(), 'f1xbox2@racing-ignition.test', '{"aceite_termos":true,"plataforma":"xbox","psn_id":"Com,Virgula","ea_id":"Virgula_EA"}', 'authenticated', 'authenticated');
  exception when others then erro := sqlerrm;
  end;
  assert erro like '%piloto_psn_id_check%', 'Gamertag com vírgula: ' || coalesce(erro, 'passou');
  insert into auth.users (id, email, email_confirmed_at, raw_user_meta_data, aud, role) values
    (ux, 'f1xbox3@racing-ignition.test', now(), '{"aceite_termos":true,"plataforma":"xbox","psn_id":"  Xbox  Teste#881 ","ea_id":"Xbox_EA"}', 'authenticated', 'authenticated');
  assert (select psn_id = 'Xbox Teste#881' and plataforma = 'xbox' and nome_gt7 is null and ea_id = 'Xbox_EA'
          from piloto where id = ux), 'piloto do Xbox criado';
  assert not psn_disponivel('xbox teste#881'), 'Gamertag não repete';
  -- Uma Gamertag no formato da PSN, mas com plataforma psn, continua barrada pelo formato da PSN
  erro := null;
  begin
    update piloto set plataforma = 'psn' where id = ux;
  exception when others then erro := sqlerrm;
  end;
  assert erro like '%piloto_psn_id_check%', 'Gamertag não vale como PSN: ' || coalesce(erro, 'passou');

  perform pg_temp.como(ux);
  erro := null;
  begin
    perform entrar_lobby(gt7);
  exception when others then erro := sqlerrm;
  end;
  assert erro like '%Xbox corre só lobby de F1%', 'Xbox no GT7: ' || coalesce(erro, 'passou');
  perform entrar_lobby(lob);
  assert exists (select 1 from inscricao where lobby_id = lob and piloto_id = ux and situacao = 'grid'), 'Xbox no lobby de F1';
  -- Editar perfil sem nome no GT7
  perform personalizar_perfil(ux, null, 'Do Xbox', 'asfalto', 40);
  assert (select frase from piloto where id = ux) = 'Do Xbox', 'perfil do Xbox salvo sem nome no GT7';

  raise exception 'OK: lobby F1 passou (dados de teste desfeitos)';
end $$;
