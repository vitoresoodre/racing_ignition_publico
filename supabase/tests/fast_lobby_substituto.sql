-- Teste do fast lobby e do substituto pelo print (especificação, seções 74 e 20.4e).
--
-- Uso: npx supabase db query --remote --yes -f supabase/tests/fast_lobby_substituto.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: fast lobby e substituto passou".

create function pg_temp.como(p uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true);
end $$;

-- A fase de avaliação (68.4), o teste grátis e a agenda ficam de fora deste teste.
update parametros set valor = 0 where chave in ('modulo_avaliacao', 'modulo_teste_plus', 'modulo_agenda');

do $$
declare
  u    uuid[] := array[]::uuid[];
  l    uuid;
  l2   uuid;
  v    uuid;
  v_ok boolean;
begin
  update parametros set valor = 0 where chave in ('modulo_planos', 'amistosa_exige_resultado', 'modulo_fast_lobby');

  for n in 1..5 loop
    u := u || gen_random_uuid();
    insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (u[n], format('fastlobby%s@racing-ignition.test', n),
            jsonb_build_object('aceite_termos', true, 'psn_id', format('FastLobby_%s', n), 'nome_gt7', format('Fast Lobby %s', n)),
            'authenticated', 'authenticated');
  end loop;

  -- 1. Fast lobby desligado: só o administrador
  perform pg_temp.como(u[1]);
  begin
    perform criar_lobby('Fast', 'Spa', 'amistosa', 8, now() + interval '3 hours', null, null, false, null,
                        '{"fast_lobby": true}'::jsonb, null, null, null, 'gt7');
    v_ok := true;
  exception when others then
    v_ok := false;
  end;
  assert not v_ok, 'fast lobby desligado: piloto não cria';

  -- 2. Liberado: quem entra no grid já fica confirmado
  update parametros set valor = 1 where chave = 'modulo_fast_lobby';
  l := criar_lobby('Fast', 'Spa', 'amistosa', 8, now() + interval '3 hours', null, null, false, null,
                   '{"fast_lobby": true}'::jsonb, null, null, null, 'gt7');
  perform pg_temp.como(u[2]);
  perform entrar_lobby(l);
  assert (select presenca_confirmada_em is not null from inscricao where lobby_id = l and piloto_id = u[2]),
    'fast lobby: entrou confirmado';

  -- 3. Lobby normal: entra sem confirmar; ligou o fast na edição, o grid fica confirmado
  perform pg_temp.como(u[1]);
  l2 := criar_lobby('Normal', 'Spa', 'amistosa', 8, now() + interval '5 hours', null, null, false, null,
                    '{}'::jsonb, null, null, null, 'gt7');
  perform pg_temp.como(u[3]);
  perform entrar_lobby(l2);
  assert (select presenca_confirmada_em is null from inscricao where lobby_id = l2 and piloto_id = u[3]),
    'lobby normal: entrou sem confirmar';
  perform pg_temp.como(u[1]);
  update lobby set configuracoes = configuracoes || '{"fast_lobby": true}' where id = l2;
  assert (select presenca_confirmada_em is not null from inscricao where lobby_id = l2 and piloto_id = u[3]),
    'ligou o fast: grid confirmado';

  -- 4. Cotas ligadas: o plano Piloto não liga o fast lobby
  update parametros set valor = 1 where chave = 'modulo_planos';
  update lobby set configuracoes = configuracoes - 'fast_lobby' where id = l2;
  begin
    update lobby set configuracoes = configuracoes || '{"fast_lobby": true}' where id = l2;
    v_ok := true;
  exception when others then
    v_ok := false;
  end;
  assert not v_ok, 'plano Piloto: não liga o fast lobby';
  update piloto set plano = 'plus', plano_ate = null where id = u[1];
  update lobby set configuracoes = configuracoes || '{"fast_lobby": true}' where id = l2;
  update parametros set valor = 0 where chave = 'modulo_planos';

  -- 5. Substituto pelo print: lobby já começou, a IA leu FastLobby_4 (com conta) e "Sem Conta X"
  update lobby set horario_largada = now() - interval '30 minutes', horario_original = now() - interval '30 minutes'
  where id = l;
  insert into leitura_print (lobby_id, pedido_por, imagens, ok, tipo, resposta)
  values (l, u[1], 1, true, 'resultado', jsonb_build_object('bruto',
    '```json' || chr(10) || '{"linhas":[{"posicao":1,"piloto":"FAST LOBBY 4","status":"FIN"},'
    || '{"posicao":2,"piloto":"Fast Lobby 2","status":"FIN"},{"posicao":3,"piloto":"Sem Conta X","status":"FIN"}]}'
    || chr(10) || '```'));

  -- 5a. Quem não é host nem comissário não inclui
  perform pg_temp.como(u[2]);
  begin
    perform incluir_substituto_print(l, 'FAST LOBBY 4');
    v_ok := true;
  exception when others then
    v_ok := false;
  end;
  assert not v_ok, 'piloto do grid não inclui substituto';

  -- 5b. REGRA SUPREMA: quem não está no print não entra, mesmo com conta
  perform pg_temp.como(u[1]);
  begin
    perform incluir_substituto_print(l, 'FastLobby_5');
    v_ok := true;
  exception when others then
    v_ok := false;
  end;
  assert not v_ok, 'fora do print: não entra';
  assert not exists (select 1 from inscricao where lobby_id = l and piloto_id = u[5]), 'nada gravado para quem não está no print';

  -- 5c. No print, mas sem conta: não entra
  begin
    perform incluir_substituto_print(l, 'Sem Conta X');
    v_ok := true;
  exception when others then
    v_ok := false;
  end;
  assert not v_ok, 'sem conta: não entra';

  -- 5d. No print e com conta (nome no GT7, sem diferença de maiúsculas): entra no resultado
  v := incluir_substituto_print(l, 'FAST LOBBY 4');
  assert v = u[4], 'substituto reconhecido pelo nome no GT7';
  assert (select substituto_print and liberado_resultado_em is not null and situacao = 'saiu'
          from inscricao where lobby_id = l and piloto_id = u[4]), 'substituto marcado, fora do grid';
  assert exists (select 1 from lobby_registro where lobby_id = l and piloto_id = u[4] and evento = 'substituto_print'),
    'registro do lobby anota o substituto';
  assert not exists (select 1 from lobby_registro where lobby_id = l and piloto_id = u[4] and evento = 'saiu'),
    'registro sem o "saiu" falso';

  -- 5e. Desfaz e inclui de novo
  perform incluir_substituto_print(l, 'FAST LOBBY 4', false);
  assert not exists (select 1 from inscricao where lobby_id = l and piloto_id = u[4]), 'desfeito: a linha sai';
  perform incluir_substituto_print(l, 'FAST LOBBY 4');

  -- 5f. O resultado aceita o substituto, com posição
  perform publicar_resultado(l, jsonb_build_array(
    jsonb_build_object('piloto_id', u[4], 'nome', 'FastLobby_4', 'posicao', 1, 'status', 'FIN'),
    jsonb_build_object('piloto_id', u[2], 'nome', 'FastLobby_2', 'posicao', 2, 'status', 'FIN'),
    jsonb_build_object('piloto_id', u[1], 'nome', 'FastLobby_1', 'posicao', 3, 'status', 'FIN')));
  assert (select r.posicao from resultado_corrida r join corrida c on c.id = r.corrida_id
          where c.lobby_id = l and r.piloto_id = u[4]) = 1, 'substituto em 1º no resultado';

  -- 5g. Já no resultado publicado: não desfaz
  begin
    perform incluir_substituto_print(l, 'FAST LOBBY 4', false);
    v_ok := true;
  exception when others then
    v_ok := false;
  end;
  assert not v_ok, 'no resultado: não desfaz';

  raise exception 'OK: fast lobby e substituto passou';
end $$;
