-- Teste de ponta a ponta das regras no banco.
--
-- Uso: npx supabase db query --linked -f supabase/tests/fluxo_completo.sql
--
-- Tudo roda numa transação que termina com um erro proposital, para desfazer
-- os dados de teste. Sucesso = mensagem "OK: todos os testes passaram".
-- Qualquer outra mensagem indica a verificação que falhou.
--
-- O relógio é simulado mudando horario_largada e chamando tick() à mão.
-- O cálculo do PI (TypeScript) é substituído por variações escritas à mão,
-- com os valores do exemplo 11.2 da especificação usando K 64 (provisórios).

-- Age como o usuário p (o que o Supabase faz a partir do token de login).
create function pg_temp.como(p uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true);
end $$;

-- Executa p_sql e exige que falhe com uma mensagem contendo p_trecho.
-- Anexa um print de resultado (seção 20) como o usuário atual: arquivo no Storage + registro.
create function pg_temp.anexa_print(p_lobby uuid) returns void language plpgsql as $$
declare
  v_nome text := format('%s/%s.jpg', p_lobby, gen_random_uuid());
begin
  insert into storage.objects (bucket_id, name, owner_id) values ('prints-resultado', v_nome, auth.uid()::text);
  perform anexar_print(p_lobby, v_nome);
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

-- Variação de PI de um piloto sem corridas anteriores (provisório, 0 faltas).
create function pg_temp.v(p uuid, st text, antes numeric, k numeric, media numeric,
                          dc numeric, pen numeric, correu boolean)
returns jsonb language sql as $$
  select jsonb_build_object(
    'piloto_id', p, 'status', st, 'pi_antes', antes, 'corridas_antes', 0,
    'k_usado', k, 'media_confrontos', media, 'delta_confrontos', dc, 'penalidade', pen,
    'delta_total', dc + pen, 'pi_depois', antes + dc + pen,
    'corridas_depois', case when correu then 1 else 0 end,
    'status_pi_depois', 'provisorio', 'divisao_depois', null,
    'faltas_depois', case when correu then 0 else 1 end)
$$;

-- Estes lobbies chegam ao início sem código da sala: a regra da seção 5.11 tem teste próprio (host_sem_codigo.sql).
update parametros set valor = 0 where chave = 'modulo_host_sem_codigo';

-- A trava de horário (seção 59) fica de fora deste teste: os lobbies dele são colados.
-- A competitiva com carro livre (seção 75) fica como só do administrador.
update parametros set valor = 0 where chave in ('modulo_agenda', 'modulo_carro_livre');

-- Desde 24/10 a cobrança está aberta (conta nova nasce no Plus e as cotas valem): o teste começa com
-- as duas desligadas e liga o que precisar.
update parametros set valor = 0 where chave in ('modulo_teste_plus', 'modulo_planos', 'modulo_avaliacao');

do $$
declare
  u     uuid[] := array[]::uuid[];
  lob   uuid; lob2 uuid; lob3 uuid; lob4 uuid; lob5 uuid;
  corr  uuid; corr2 uuid; corr3 uuid; corr4 uuid;
  prox  jsonb;
  v     jsonb;
  linhas jsonb;
  psn1  text;
begin
  -- O fluxo com PI roda com o módulo ligado; o desligado é testado no fim.
  update parametros set valor = 1 where chave = 'modulo_pi';
  -- Os valores à mão abaixo partem de 1500 (PI inicial até 05/10; hoje 1300, seção 30).
  update parametros set valor = 1500 where chave = 'pi_inicial';
  update parametros set valor = 1500 where chave = 'pi_entrada';

  -- ===== Cadastro =====
  for i in 1..8 loop
    u := u || gen_random_uuid();
    insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (u[i], format('sql%s@racing-ignition.test', i),
            jsonb_build_object('aceite_termos', true, 'psn_id', format('Teste_%s', i), 'nome_gt7', format('  Piloto   GT %s ', i)),
            'authenticated', 'authenticated');
  end loop;
  assert (select nome_gt7 from piloto where id = u[1]) = 'Piloto GT 1', 'nome do GT7 vem do cadastro, normalizado';
  assert (select count(*) from piloto where id = any (u) and pi = 1500 and status_pi = 'provisorio') = 8,
    'cadastro cria 8 pilotos com 1500 PI';
  -- ID repetido só barra quando a conta que o tem já confirmou o e-mail (seção 47.2a)
  update auth.users set email_confirmed_at = now() where id = u[1];
  perform pg_temp.espera_erro($q$insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (gen_random_uuid(), 'dup@racing-ignition.test', '{"aceite_termos":true,"psn_id":"TESTE_1"}', 'authenticated', 'authenticated')$q$,
    'piloto_psn_id_unico');
  perform pg_temp.espera_erro($q$insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (gen_random_uuid(), 'fmt@racing-ignition.test', '{"aceite_termos":true,"psn_id":"Pedro.GT"}', 'authenticated', 'authenticated')$q$,
    'piloto_psn_id_check');

  -- ===== Lobby, grid e fila =====
  perform pg_temp.como(u[1]);
  lob := criar_lobby('Teste Gr.3', 'Suzuka', 'competitiva', 6, now() + interval '2 hours', 'Gr.3', p_configuracoes => '{"pneus_permitidos":["Corrida|Médio","Corrida|Macio"],"paradas":1,"pp_maximo":600}');
  assert (select count(*) from inscricao where lobby_id = lob and situacao = 'grid') = 1, 'host entra no grid';

  -- Nome do GT7: conta sem ele (antiga) não entra em lobby até preencher; pode repetir entre contas.
  insert into auth.users (id, email, raw_user_meta_data, aud, role)
  values ('00000000-0000-0000-0000-00000000c0de', 'semgt7@racing-ignition.test', '{"aceite_termos":true,"psn_id":"Teste_SemGT7"}',
          'authenticated', 'authenticated');
  perform pg_temp.como('00000000-0000-0000-0000-00000000c0de');
  perform pg_temp.espera_erro(format('select entrar_lobby(%L)', lob), 'nome no GT7');
  perform pg_temp.espera_erro($q$select definir_nome_gt7('   ')$q$, 'Informe o seu nome no GT7');
  perform pg_temp.espera_erro($q$select definir_nome_gt7('a;b')$q$, 'ponto e vírgula');
  perform definir_nome_gt7('Piloto GT 1');
  assert (select nome_gt7 from piloto where psn_id = 'Teste_SemGT7') = 'Piloto GT 1', 'nome do GT7 pode repetir';
  delete from auth.users where id = '00000000-0000-0000-0000-00000000c0de';
  perform pg_temp.como(u[1]);
  assert (select presenca_confirmada_em is not null from inscricao where lobby_id = lob and piloto_id = u[1]),
    'host já entra confirmado';
  perform pg_temp.espera_erro(format('select sair_lobby(%L)', lob), 'O host não pode sair');
  perform pg_temp.espera_erro(
    format('select criar_lobby(%L, %L, %L, 6, now() + interval %L)', 'Sem Cat', 'Monza', 'competitiva', '1 hour'),
    'categoria Gr.');

  -- Pneus e paradas: obrigatórios na competitiva, só pneus de Corrida.
  perform pg_temp.espera_erro(format('select criar_lobby(%L, %L, %L, 6, now() + interval %L, %L)',
    'Sem Pneus', 'Monza', 'competitiva', '1 hour', 'Gr.3'), 'pneus permitidos');
  perform pg_temp.espera_erro(format('select criar_lobby(%L, %L, %L, 6, now() + interval %L, %L, p_configuracoes => %L)',
    'Conforto', 'Monza', 'competitiva', '1 hour', 'Gr.3', '{"pneus_permitidos":["Conforto|Macio"],"paradas":0,"pp_maximo":600}'), 'só permite pneus de Corrida');
  perform pg_temp.espera_erro(format('select criar_lobby(%L, %L, %L, 6, now() + interval %L, %L, p_configuracoes => %L)',
    'Sem Parada', 'Monza', 'competitiva', '1 hour', 'Gr.3', '{"pneus_permitidos":["Corrida|Macio"]}'), 'parada obrigatória');
  perform pg_temp.espera_erro(format('select criar_lobby(%L, %L, %L, 6, now() + interval %L, %L, p_configuracoes => %L)',
    'Muitas', 'Monza', 'competitiva', '1 hour', 'Gr.3', '{"pneus_permitidos":["Corrida|Macio"],"paradas":9,"pp_maximo":600}'), 'Paradas obrigatórias');
  perform pg_temp.espera_erro(format('select criar_lobby(%L, %L, %L, 6, now() + interval %L, %L, p_configuracoes => %L)',
    'Obrig', 'Monza', 'competitiva', '1 hour', 'Gr.3',
    '{"pneus_permitidos":["Corrida|Macio"],"pneus_obrigatorios":["Corrida|Duro"],"paradas":1,"pp_maximo":600}'), 'entre os permitidos');
  perform pg_temp.espera_erro(format('select criar_lobby(%L, %L, %L, 6, now() + interval %L, %L, p_configuracoes => %L)',
    'Chuva', 'Monza', 'competitiva', '1 hour', 'Gr.3', '{"pneus_permitidos":["Corrida|Intermediário"],"paradas":0,"pp_maximo":600}'), 'Pneu desconhecido');
  assert (select configuracoes -> 'pneus_permitidos' = '["Corrida|Macio", "Corrida|Médio"]' and (configuracoes ->> 'paradas')::int = 1
          from lobby where id = lob), 'lobby guarda pneus e paradas';

  -- Regras do host e início da corrida (informativo).
  perform pg_temp.espera_erro(format('select criar_lobby(%L, %L, %L, 6, now() + interval %L, %L, p_configuracoes => %L)',
    'Regras', 'Monza', 'competitiva', '1 hour', 'Gr.3',
    '{"pneus_permitidos":["Corrida|Macio"],"paradas":0,"pp_maximo":600,"regras_host":["a","b","c","d","e","f"]}'), 'No máximo');
  perform pg_temp.espera_erro(format('select criar_lobby(%L, %L, %L, 6, now() + interval %L, %L, p_configuracoes => %L)',
    'Regra longa', 'Monza', 'competitiva', '1 hour', 'Gr.3',
    jsonb_build_object('pneus_permitidos', array['Corrida|Macio'], 'paradas', 0, 'regras_host', array[repeat('x', 121)])),
    'caracteres');
  perform pg_temp.espera_erro(format('select criar_lobby(%L, %L, %L, 6, now() + interval %L, %L, p_configuracoes => %L)',
    'Corrida', 'Monza', 'competitiva', '1 hour', 'Gr.3', '{"pneus_permitidos":["Corrida|Macio"],"paradas":0,"pp_maximo":600,"corrida_apos_min":2000}'),
    'início da corrida');
  perform editar_regras_host(lob, '["  Proibido   o Porsche 911 RSR ", "", "Sem cortar chicane"]');
  assert (select configuracoes -> 'regras_host' = '["Proibido o Porsche 911 RSR", "Sem cortar chicane"]'
          from lobby where id = lob), 'regras do host normalizadas';
  perform pg_temp.como(u[2]);
  perform pg_temp.espera_erro(format('select editar_regras_host(%L, %L)', lob, '["x"]'), 'Só o host');
  perform pg_temp.como(u[1]);

  for i in 2..6 loop
    perform pg_temp.como(u[i]);
    assert entrar_lobby(lob) = 'grid', format('piloto %s entra no grid', i);
  end loop;
  perform pg_temp.como(u[7]);
  assert entrar_lobby(lob) = 'fila', 'u7 vai para a fila';
  perform pg_temp.como(u[8]);
  assert entrar_lobby(lob) = 'fila', 'u8 vai para a fila';
  perform pg_temp.espera_erro(format('select entrar_lobby(%L)', lob), 'já está');
  assert (select status from lobby_status where id = lob) = 'lotado', 'status lotado';
  update inscricao set entrou_fila_em = now() - interval '1 minute' where lobby_id = lob and piloto_id = u[7];

  -- Saída longe da largada: sem DNS; 1º da fila entra
  perform pg_temp.como(u[2]);
  perform sair_lobby(lob);
  assert (select not gera_dns from inscricao where lobby_id = lob and piloto_id = u[2]), 'saída cedo sem DNS';
  assert (select situacao = 'grid' and not isento_dns from inscricao where lobby_id = lob and piloto_id = u[7]),
    'u7 promovido (sem isenção, longe da largada)';
  assert exists (select 1 from notificacao where usuario_id = u[7] and tipo = 'entrou_no_grid'), 'aviso de vaga';

  perform pg_temp.como(u[4]);
  perform pg_temp.espera_erro(format('select confirmar_presenca(%L)', lob), 'A confirmação abre');

  -- Código da sala
  perform pg_temp.espera_erro(format('select definir_codigo_sala(%L, %L)', lob, 'X'), 'Só o host');
  perform pg_temp.como(u[1]);
  perform pg_temp.espera_erro(format('select definir_codigo_sala(%L, %L)', lob, 'SALA123'), 'no máximo 6 caracteres');
  perform definir_codigo_sala(lob, 'SALA12');
  assert (select count(*) from notificacao where lobby_id = lob and tipo = 'codigo_sala') = 5,
    'grid (menos o host) avisado do código';

  -- ===== 30 min antes =====
  update lobby set horario_largada = now() + interval '10 minutes', horario_original = now() + interval '10 minutes'
  where id = lob;
  -- Sair nos últimos 15 min sem ninguém na fila dá DNS (seção 5.1b); o u8 sai da fila só neste passo
  -- (com fila, a saída é livre: teste em saida_com_fila.sql).
  update inscricao set situacao = 'saiu' where lobby_id = lob and piloto_id = u[8];
  perform pg_temp.como(u[3]);
  perform sair_lobby(lob);
  assert (select gera_dns from inscricao where lobby_id = lob and piloto_id = u[3]), 'saída a menos de 15 min, sem fila, gera DNS';
  update inscricao set situacao = 'fila' where lobby_id = lob and piloto_id = u[8];
  perform promover_fila(lob);
  assert (select situacao = 'grid' and isento_dns from inscricao where lobby_id = lob and piloto_id = u[8]),
    'u8 sai da fila perto da largada e fica isento';

  perform tick();
  assert (select aviso_confirmacao_em is not null from lobby where id = lob), 'tick marcou o aviso de 30 min';
  -- Quem subiu da fila (u7, u8) já entra confirmado (seção 5.1, 20/10) e não recebe o aviso.
  assert (select bool_and(presenca_confirmada_em is not null and confirmado_por = 'piloto') from inscricao
          where lobby_id = lob and piloto_id in (u[7], u[8])), 'quem sobe da fila entra confirmado';
  assert (select count(*) from notificacao where lobby_id = lob and tipo = 'confirmacao_aberta') = 3,
    'grid avisado da confirmação (menos o host e quem subiu da fila, que já entram confirmados)';

  perform pg_temp.como(u[4]);
  perform confirmar_presenca(lob);
  perform pg_temp.como(u[5]);
  perform pg_temp.espera_erro(format('select confirmar_presenca(%L, %L)', lob, u[6]), 'Só o host');
  perform pg_temp.como(u[1]);
  perform confirmar_presenca(lob, u[5]);
  assert (select confirmado_por from inscricao where lobby_id = lob and piloto_id = u[5]) = 'host',
    'host confirma por outro piloto';

  -- ===== 5 min antes =====
  -- u2 volta para a fila. Não confirmados: u6, u7, u8 (u8 entrou no grid por último).
  -- u7 e u8 subiram da fila já confirmados; aqui voltam a "não confirmado" só para testar a remoção.
  update inscricao set presenca_confirmada_em = null, confirmado_por = null
  where lobby_id = lob and piloto_id in (u[7], u[8]);
  perform pg_temp.como(u[2]);
  assert entrar_lobby(lob) = 'fila', 'u2 volta para a fila';
  update inscricao set entrou_grid_em = now() - interval '60 minutes' where lobby_id = lob and piloto_id = u[6];
  update inscricao set entrou_grid_em = now() - interval '50 minutes' where lobby_id = lob and piloto_id = u[7];
  update inscricao set entrou_grid_em = now() - interval '10 minutes', isento_dns = false
  where lobby_id = lob and piloto_id = u[8];
  update lobby set horario_largada = now() + interval '3 minutes', horario_original = now() + interval '3 minutes'
  where id = lob;
  perform tick();
  assert (select situacao = 'removido' and gera_dns from inscricao where lobby_id = lob and piloto_id = u[8]),
    'u8 (último a entrar) perde a vaga com DNS';
  assert (select situacao from inscricao where lobby_id = lob and piloto_id = u[6]) = 'grid', 'u6 fica: sem substituto';
  assert (select situacao from inscricao where lobby_id = lob and piloto_id = u[7]) = 'grid', 'u7 fica: sem substituto';
  assert (select situacao = 'grid' and isento_dns and presenca_confirmada_em is not null from inscricao where lobby_id = lob and piloto_id = u[2]),
    'u2 promovido da fila, já confirmado';
  assert exists (select 1 from notificacao where usuario_id = u[8] and tipo = 'perdeu_vaga'), 'aviso de vaga perdida';

  -- ===== Acesso (RLS) =====
  set local role authenticated;
  perform set_config('request.jwt.claims', json_build_object('sub', u[4], 'role', 'authenticated')::text, true);
  assert (select count(*) from lobby_codigo where lobby_id = lob) = 1, 'grid vê o código';
  perform set_config('request.jwt.claims', json_build_object('sub', u[8], 'role', 'authenticated')::text, true);
  assert (select count(*) from lobby_codigo where lobby_id = lob) = 0, 'removido não vê o código';
  assert (select codigo_informado from lobby_status where id = lob), 'todos sabem que o código foi informado';
  assert (select count(*) from notificacao) = (select count(*) from notificacao where usuario_id = u[8]),
    'só vê as próprias notificações';
  reset role;

  -- Sem login não se lê nada; só dá para saber se um ID da PSN está livre.
  psn1 := (select psn_id from piloto where id = u[1]);
  set local role anon;
  begin
    perform count(*) from ranking;
    raise exception 'anon não deveria ler o ranking';
  exception when insufficient_privilege then null;
  end;
  begin
    perform count(*) from perfil_corridas(u[1]);
    raise exception 'anon não deveria ler perfis';
  exception when insufficient_privilege then null;
  end;
  begin
    perform count(*) from piloto;
    raise exception 'anon não deveria ler pilotos';
  exception when insufficient_privilege then null;
  end;
  begin
    perform count(*) from lobby;
    raise exception 'anon não deveria ler lobbies';
  exception when insufficient_privilege then null;
  end;
  assert psn_disponivel('ID_Que_Ninguem_Tem'), 'ID livre aparece como disponível';
  assert not psn_disponivel(upper(psn1)), 'ID em uso (sem diferenciar maiúsculas) aparece como indisponível';
  reset role;

  set local role authenticated;
  perform pg_temp.como(u[1]);
  perform count(*) from ranking;
  perform count(*) from perfil_corridas(u[1]);
  reset role;

  -- ===== Largada =====
  update lobby set horario_largada = now() - interval '1 minute', horario_original = now() - interval '1 minute'
  where id = lob;
  perform tick();
  assert (select fechado_em is not null from lobby where id = lob), 'tick fechou na largada';
  assert (select status from lobby_status where id = lob) = 'na_pista', 'status na pista';
  perform pg_temp.como(u[3]);
  perform pg_temp.espera_erro(format('select entrar_lobby(%L)', lob), 'fechado');

  -- ===== Publicação =====
  perform pg_temp.como(u[4]);
  perform pg_temp.espera_erro(format('select publicar_resultado(%L, %L)', lob, '[]'), 'Só o host');
  perform pg_temp.como(u[1]);
  perform pg_temp.espera_erro(format('select publicar_resultado(%L, %L)', lob,
    jsonb_build_array(jsonb_build_object('piloto_id', u[1], 'nome', 'Teste_1', 'posicao', 1))), 'Anexe o print');
  perform pg_temp.anexa_print(lob);
  perform pg_temp.espera_erro(format('select publicar_resultado(%L, %L)', lob,
    jsonb_build_array(jsonb_build_object('piloto_id', u[3], 'nome', 'Teste_3', 'posicao', 1))),
    'só pode constar como DNS');
  perform pg_temp.espera_erro(format('select publicar_resultado(%L, %L)', lob,
    jsonb_build_array(jsonb_build_object('piloto_id', u[1], 'nome', 'Teste_1', 'posicao', 1),
                      jsonb_build_object('piloto_id', u[4], 'nome', 'Teste_4', 'posicao', 1))),
    'posição repetida');

  linhas := jsonb_build_array(
    jsonb_build_object('piloto_id', u[1], 'nome', 'Teste_1', 'posicao', 1),
    jsonb_build_object('piloto_id', u[4], 'nome', 'Teste_4', 'posicao', 2),
    jsonb_build_object('piloto_id', u[5], 'nome', 'Teste_5', 'posicao', 3, 'melhor_volta_ms', 137904),
    jsonb_build_object('piloto_id', u[6], 'nome', 'Teste_6', 'posicao', 4),
    jsonb_build_object('piloto_id', u[7], 'nome', 'Teste_7', 'posicao', 5, 'status', 'DNF', 'motivo_dsq', 'não vale no DNF'),
    jsonb_build_object('piloto_id', u[2], 'nome', 'Teste_2', 'posicao', 6, 'status', 'DSQ', 'motivo_dsq', '  Regra do host '));
  corr := publicar_resultado(lob, linhas);
  -- Motivo do DSQ (seção 75.1): só no DSQ, sem espaços sobrando.
  assert (select motivo_dsq = 'Regra do host' from resultado_corrida where corrida_id = corr and piloto_id = u[2]), 'motivo do DSQ gravado';
  assert (select motivo_dsq is null from resultado_corrida where corrida_id = corr and piloto_id = u[7]), 'motivo só no DSQ';

  assert (select tipo_final = 'competitiva' and modo_pi = 'completo' and pi_processado_em is null
          from corrida where id = corr), 'competitiva entra na fila do PI';
  assert (select count(*) from resultado_corrida where corrida_id = corr) = 8, '6 que correram + 2 DNS automáticos';
  assert (select count(*) from resultado_corrida where corrida_id = corr and status = 'DNS'
          and piloto_id in (u[3], u[8])) = 2, 'DNS de u3 (saiu) e u8 (removido)';
  assert (select estado from lobby where id = lob) = 'publicado', 'lobby publicado';

  prox := pi_proxima_corrida();
  assert (prox ->> 'corrida_id')::uuid = corr and prox ->> 'modo' = 'completo'
     and jsonb_array_length(prox -> 'participantes') = 8, 'snapshot da fila';

  v := jsonb_build_array(
    pg_temp.v(u[1], 'FIN', 1500, 64,  0.5,  32.0,   0, true),
    pg_temp.v(u[4], 'FIN', 1500, 64,  0.3,  19.2,   0, true),
    pg_temp.v(u[5], 'FIN', 1500, 64,  0.1,   6.4,   0, true),
    pg_temp.v(u[6], 'FIN', 1500, 64, -0.1,  -6.4,   0, true),
    pg_temp.v(u[7], 'DNF', 1500, 64, -0.3, -19.2,  -3, true),
    pg_temp.v(u[2], 'DSQ', 1500, 64, -0.5, -32.0, -10, true),
    pg_temp.v(u[3], 'DNS', 1500, null, null, 0,    -2, false),
    pg_temp.v(u[8], 'DNS', 1500, null, null, 0,    -2, false));
  perform pg_temp.espera_erro(format('select pi_aplicar(%L, %L)', corr, v - 0), 'Variações não batem');
  perform pi_aplicar(corr, v);

  assert (select pi = 1532 and corridas_competitivas = 1 and ultima_competitiva_em is not null
          from piloto where id = u[1]), 'vencedor +32';
  assert (select pi = 1477.8 from piloto where id = u[7]), 'DNF −19,2 −3';
  assert (select pi = 1458 from piloto where id = u[2]), 'DSQ −32 −10';
  assert (select pi = 1498 and faltas = 1 and corridas_competitivas = 0 and ultima_competitiva_em is null
          from piloto where id = u[3]), 'DNS: −2, falta, não conta corrida nem atividade';
  assert (select count(*) from historico_pi where corrida_id = corr) = 8, 'histórico de todos';

  -- Ranking (seção 21): variação da última corrida, posição na divisão e banner.
  -- u1 e u7 viram estabelecidos só para aparecer; voltam a provisórios em seguida.
  update piloto set status_pi = 'estabelecido', divisao = 'chama' where id in (u[1], u[7]);
  set local role authenticated;
  perform pg_temp.como(u[2]);
  assert (select variacao = 32 and banner_fundo is not null from ranking where id = u[1]), 'ranking: vencedor com +32';
  assert (select variacao = -22.2 from ranking where id = u[7]), 'ranking: DNF com −22,2';
  assert (select a.posicao_divisao < b.posicao_divisao and a.posicao_divisao <= a.posicao
          from ranking a, ranking b where a.id = u[1] and b.id = u[7]), 'ranking: posição na divisão';
  reset role;
  perform pg_temp.como(u[1]);
  update piloto set status_pi = 'provisorio', divisao = null where id in (u[1], u[7]);
  assert (select count(*) = 1 and min(delta_total) = 32 and min(posicao) = 1 from perfil_corridas(u[1])),
    'perfil mostra a corrida com a variação';
  assert (select count(*) from notificacao where tipo = 'resultado_publicado' and lobby_id = lob) = 8,
    'resultado avisado a todos';
  assert (select texto from notificacao where usuario_id = u[1] and tipo = 'resultado_publicado' and lobby_id = lob)
    like '%+32 PI%', 'aviso com a variação';
  perform pg_temp.espera_erro(format('select pi_aplicar(%L, %L)', corr, v), 'fila do PI mudou');
  assert pi_proxima_corrida() is null, 'fila vazia';

  -- ===== Correção: u4 passa a vencer =====
  linhas := jsonb_set(jsonb_set(linhas, '{0,posicao}', '2'), '{1,posicao}', '1');
  corr2 := publicar_resultado(lob, linhas);
  assert corr2 = corr, 'correção usa a mesma corrida';
  assert (select pi = 1500 and faltas = 0 from piloto where id = u[3]), 'correção desfaz o PI';
  assert (select count(*) from pi_reprocessamento) = 8, 'afetados guardados para aviso';
  assert (select count(*) from log_edicao_resultado where corrida_id = corr and acao = 'correcao') = 1, 'log da correção';

  v := jsonb_set(jsonb_set(v, '{0}', pg_temp.v(u[1], 'FIN', 1500, 64, 0.3, 19.2, 0, true)),
                 '{1}', pg_temp.v(u[4], 'FIN', 1500, 64, 0.5, 32.0, 0, true));
  perform pi_aplicar(corr, v);
  assert (select count(*) from notificacao where tipo = 'resultado_publicado' and lobby_id = lob) = 8,
    'reprocessamento não repete o aviso de resultado';
  assert pi_proxima_corrida() is null, 'fila vazia após correção';
  assert (select count(*) from notificacao where tipo = 'pi_recalculado' and usuario_id = any (u)) = 2,
    'avisa só quem teve o PI alterado (u1 e u4)';
  assert (select count(*) from pi_reprocessamento) = 0, 'reprocessamento finalizado';

  -- ===== Supervisor muda para amistosa =====
  perform pg_temp.como(u[6]);
  perform pg_temp.espera_erro(format('select mudar_para_amistosa(%L)', corr), 'Só comissários');
  update piloto set papel = 'supervisor' where id = u[6];
  perform mudar_para_amistosa(corr);
  assert (select bool_and(pi = 1500 and faltas = 0 and corridas_competitivas = 0) from piloto where id = any (u)),
    'mudança de tipo anula tudo, inclusive DNS';
  assert (select tipo_final = 'amistosa' and modo_pi = 'nenhum' and pi_processado_em is not null
          from corrida where id = corr), 'corrida vira amistosa';
  assert pi_proxima_corrida() is null, 'fila vazia após mudança de tipo';
  assert (select count(*) from notificacao where tipo = 'pi_recalculado' and usuario_id = any (u)) = 10,
    'todos os 8 avisados da anulação';

  -- ===== Adiamento e cancelamento =====
  perform pg_temp.como(u[1]);
  lob2 := criar_lobby('Teste Adiado', 'Monza', 'competitiva', 4, now() + interval '20 minutes', 'Gr.4', p_configuracoes => '{"pneus_permitidos":["Corrida|Médio","Corrida|Macio"],"paradas":1,"pp_maximo":600}');
  perform pg_temp.como(u[2]);
  perform entrar_lobby(lob2);
  perform confirmar_presenca(lob2);
  perform pg_temp.como(u[3]);
  perform pg_temp.espera_erro(format('select adiar_lobby(%L, now() + interval %L)', lob2, '1 hour'), 'Só o host');
  perform pg_temp.como(u[1]);
  perform pg_temp.espera_erro(format('select adiar_lobby(%L, now() + interval %L)', lob2, '10 minutes'), 'depois do atual');
  perform adiar_lobby(lob2, now() + interval '25 minutes');
  assert (select presenca_confirmada_em is not null from inscricao where lobby_id = lob2 and piloto_id = u[2]),
    'adiamento mantém a presença de quem já confirmou';
  assert (select aviso_confirmacao_em is null and remocao_feita_em is null from lobby where id = lob2),
    'adiamento recomeça o ciclo de confirmação para quem falta';
  assert (select presenca_confirmada_em is not null from inscricao where lobby_id = lob2 and piloto_id = u[1]),
    'host continua confirmado depois do adiamento';
  assert (select adiado from lobby_status where id = lob2), 'selo de adiado';
  assert exists (select 1 from notificacao where usuario_id = u[2] and tipo = 'lobby_adiado'), 'aviso de adiamento';
  -- O aviso dos 30 min, refeito pelo novo horário, não vai para quem já confirmou
  delete from notificacao where lobby_id = lob2 and tipo = 'confirmacao_aberta';
  perform tick();
  assert (select aviso_confirmacao_em is not null from lobby where id = lob2), 'ciclo refeito depois do adiamento';
  assert not exists (select 1 from notificacao where lobby_id = lob2 and tipo = 'confirmacao_aberta'),
    'quem já confirmou não recebe "confirmação aberta" de novo';
  perform pg_temp.como(u[2]);
  perform sair_lobby(lob2);
  assert (select not gera_dns from inscricao where lobby_id = lob2 and piloto_id = u[2]),
    'após adiamento, sai sem DNS mesmo perto da largada';
  perform pg_temp.como(u[1]);
  perform cancelar_lobby(lob2);
  assert (select estado = 'cancelado' and cancelado_por = 'host' from lobby where id = lob2), 'cancelado pelo host';
  perform pg_temp.espera_erro(format('select cancelar_lobby(%L)', lob2), 'fechado');

  -- ===== Amistosa com piloto sem conta =====
  lob3 := criar_lobby('Teste Amistosa', 'Spa', 'amistosa', 8, now() + interval '1 hour', null, 'Livre', false);
  update lobby set horario_largada = now() - interval '5 minutes', horario_original = now() - interval '5 minutes'
  where id = lob3;
  corr3 := publicar_resultado(lob3, jsonb_build_array(
    jsonb_build_object('piloto_id', u[1], 'nome', 'Teste_1', 'posicao', 1),
    jsonb_build_object('nome', 'Convidado_Sem_Conta', 'posicao', 2)));
  assert (select tipo_final = 'amistosa' and modo_pi = 'nenhum' and pi_processado_em is not null
          from corrida where id = corr3), 'amistosa não entra na fila do PI';

  -- ===== Competitiva com menos de 6: só os DNS valem =====
  lob4 := criar_lobby('Teste Poucos', 'Fuji', 'competitiva', 6, now() + interval '2 hours', 'Gr.3', p_configuracoes => '{"pneus_permitidos":["Corrida|Médio","Corrida|Macio"],"paradas":1,"pp_maximo":600}');
  perform pg_temp.como(u[2]);
  perform entrar_lobby(lob4);
  perform pg_temp.como(u[3]);
  perform entrar_lobby(lob4);
  update lobby set horario_largada = now() - interval '5 minutes', horario_original = now() - interval '5 minutes'
  where id = lob4;
  perform pg_temp.como(u[1]);
  perform pg_temp.anexa_print(lob4);
  perform pg_temp.espera_erro(format('select publicar_resultado(%L, %L)', lob4,
    jsonb_build_array(jsonb_build_object('nome', 'Sem_Conta', 'posicao', 1))), 'não tem conta vinculada');
  corr4 := publicar_resultado(lob4, jsonb_build_array(
    jsonb_build_object('piloto_id', u[1], 'nome', 'Teste_1', 'posicao', 1),
    jsonb_build_object('piloto_id', u[2], 'nome', 'Teste_2', 'posicao', 2)));
  assert (select tipo_final = 'amistosa' and modo_pi = 'so_dns' and pi_processado_em is null
          from corrida where id = corr4), 'menos de 6: amistosa, só DNS';
  prox := pi_proxima_corrida();
  assert (prox ->> 'corrida_id')::uuid = corr4, 'só DNS entra na fila';
  perform pi_aplicar(corr4, jsonb_build_array(pg_temp.v(u[3], 'DNS', 1500, null, null, 0, -2, false)));
  assert (select pi = 1498 and faltas = 1 from piloto where id = u[3]), 'DNS vale mesmo virando amistosa';
  assert (select pi = 1500 and corridas_competitivas = 0 from piloto where id = u[1]), 'quem correu não muda';

  -- ===== Prazos: 48 h e 7 dias (só competitiva: a amistosa encerra sozinha, ver amistosa_sem_resultado.sql) =====
  -- Mínimo 1 neste trecho: só o host no grid, e a competitiva com menos que o mínimo viraria amistosa
  -- na largada (seção 5.10, testada em competitiva_curta.sql).
  update parametros set valor = 1 where chave = 'minimo_pilotos_competitiva';
  lob5 := criar_lobby('Teste Prazo', 'Interlagos', 'competitiva', 4, now() + interval '1 hour', 'Gr.3', p_configuracoes => '{"pneus_permitidos":["Corrida|Médio","Corrida|Macio"],"paradas":1,"pp_maximo":600}');
  update lobby set horario_largada = now() - interval '49 hours', horario_original = now() - interval '49 hours'
  where id = lob5;
  perform tick();
  assert (select enviado_supervisor_em is not null from lobby where id = lob5), '48 h: vai para o supervisor';
  assert (select status from lobby_status where id = lob5) = 'com_supervisor', 'status com supervisor';
  assert exists (select 1 from notificacao where usuario_id = u[1] and tipo = 'prazo_resultado' and lobby_id = lob5),
    'host avisado do prazo';
  update lobby set horario_largada = now() - interval '8 days', horario_original = now() - interval '8 days'
  where id = lob5;
  perform tick();
  assert (select estado = 'cancelado' and cancelado_por = 'sistema' from lobby where id = lob5),
    '7 dias: cancelado pelo sistema';

  -- ===== Sininho e supervisores =====
  perform pg_temp.como(u[8]);
  perform marcar_notificacoes_lidas();
  assert not exists (select 1 from notificacao where usuario_id = u[8] and lida_em is null), 'notificações lidas';
  assert exists (select 1 from notificacao where usuario_id = u[7] and lida_em is null), 'só as próprias';
  perform pg_temp.espera_erro(format('select definir_supervisor(%L, true)', u[7]), 'Só administradores');
  update piloto set papel = 'administrador' where id = u[8];
  perform definir_supervisor(u[7], true);
  assert (select papel from piloto where id = u[7]) = 'supervisor', 'admin escolhe supervisor';
  perform definir_supervisor(u[7], false);
  assert (select papel from piloto where id = u[7]) = 'piloto', 'admin remove supervisor';

  -- ===== Módulo PI desligado: sem resultado, lobby encerra =====
  update parametros set valor = 0 where chave = 'modulo_pi';
  perform pg_temp.como(u[1]);
  perform pg_temp.espera_erro(format('select criar_lobby(%L, %L, %L, 6, now() + interval %L, %L, p_configuracoes => %L)',
    'Sem PI Comp', 'Monza', 'competitiva', '1 hour', 'Gr.3', '{"pneus_permitidos":["Corrida|Médio"],"paradas":1,"pp_maximo":600}'),
    'só há lobbies amistosos');
  lob := criar_lobby('Teste Sem PI', 'Monza', 'amistosa', 4, now() + interval '1 hour', null, null, false);
  perform pg_temp.espera_erro(format('select encerrar_lobby(%L)', lob), 'depois do início');
  update lobby set horario_largada = now() - interval '30 minutes', horario_original = now() - interval '30 minutes'
  where id = lob;
  assert (select status from lobby_status where id = lob) = 'na_pista', 'sem PI: na pista depois do início';
  perform pg_temp.como(u[2]);
  perform pg_temp.espera_erro(format('select encerrar_lobby(%L)', lob), 'Só o host');
  perform pg_temp.como(u[1]);
  perform encerrar_lobby(lob);
  assert (select status from lobby_status where id = lob) = 'encerrado', 'host encerra o lobby';
  perform pg_temp.espera_erro(format('select encerrar_lobby(%L)', lob), 'já foi encerrado');

  lob2 := criar_lobby('Teste Sem PI 2', 'Spa', 'amistosa', 4, now() + interval '1 hour', null, null, false);
  update lobby set horario_largada = now() - interval '90 minutes', horario_original = now() - interval '90 minutes'
  where id = lob2;
  assert (select status from lobby_status where id = lob2) = 'na_pista', 'sem PI: na pista até 2 h';
  update lobby set horario_largada = now() - interval '50 hours', horario_original = now() - interval '50 hours'
  where id = lob2;
  assert (select status from lobby_status where id = lob2) = 'encerrado', 'sem PI: encerrado depois de 2 h, mesmo sem tick';
  perform tick();
  assert (select encerrado_em is not null and enviado_supervisor_em is null and estado = 'agendado'
          from lobby where id = lob2), 'sem PI: tick encerra, sem comissário nem cancelamento';
  perform pg_temp.espera_erro(format('select encerrar_lobby(%L)', lob2), 'já foi encerrado');

  raise exception 'OK: todos os testes passaram (dados de teste desfeitos)';
end $$;
