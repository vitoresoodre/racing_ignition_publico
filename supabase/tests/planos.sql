-- Teste dos tipos de usuário por plano (seção 29 da especificação).
--
-- Uso: npx supabase db query --linked -f supabase/tests/planos.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: planos passou".

create function pg_temp.como(p uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true);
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

create function pg_temp.lobby(p_tipo text) returns uuid language plpgsql as $$
begin
  if p_tipo = 'competitiva' then
    return criar_lobby('Teste Plano', 'Spa', 'competitiva', 8, now() + interval '2 hours', 'Gr.3',
      p_configuracoes => '{"pneus_permitidos":["Corrida|Médio"],"paradas":0,"pp_maximo":600}');
  end if;
  return criar_lobby('Teste Plano', 'Spa', 'amistosa', 4, now() + interval '2 hours', null, null, false);
end $$;

-- Corrida em dupla (seção 35), amistosa.
create function pg_temp.dupla() returns uuid language plpgsql as $$
begin
  return criar_lobby('Teste Dupla', 'Spa', 'amistosa', 4, now() + interval '2 hours', null, null, false, p_formato_time => 'escolha');
end $$;

-- A trava de horário (seção 59) fica de fora deste teste: os lobbies dele são colados.
update parametros set valor = 0 where chave = 'modulo_agenda';

-- Desde 24/10 a cobrança está aberta (conta nova nasce no Plus e as cotas valem): o teste começa com
-- as duas desligadas e liga o que precisar.
update parametros set valor = 0 where chave in ('modulo_teste_plus', 'modulo_planos', 'modulo_avaliacao');

-- Desde 29/11 a competitiva é sem limite em todos os planos (os dois parâmetros saíram). O teste põe de
-- volta os limites antigos, só aqui, para continuar conferindo a cota por dia e por semana.
do $$ begin
  assert not exists (select 1 from parametros where chave in ('lobby_competitiva_dia_piloto', 'lobby_competitiva_semana_plus')),
    'competitiva sem limite: os parâmetros saíram';
end $$;
insert into parametros (chave, valor, descricao) values
  ('lobby_competitiva_dia_piloto', 0, 'só no teste'), ('lobby_competitiva_semana_plus', 2, 'só no teste')
on conflict (chave) do update set valor = excluded.valor;

do $$
declare
  u    uuid[] := array[]::uuid[];
  pad  uuid;
  l    uuid;
  c    uuid;
  c1   uuid;
  j    jsonb;
begin
  -- u1 Piloto, u2 Plus, u3 Elite, u4 Líder, u5 administrador, u6 Piloto
  for n in 1..6 loop
    u := u || gen_random_uuid();
    insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (u[n], format('plano%s@racing-ignition.test', n),
            jsonb_build_object('aceite_termos', true, 'psn_id', format('PlanoTeste_%s', n), 'nome_gt7', format('Plano %s', n)),
            'authenticated', 'authenticated');
  end loop;
  update parametros set valor = 1 where chave = 'modulo_pi';
  update parametros set valor = 0 where chave = 'modulo_planos';
  update piloto set papel = 'administrador' where id = u[5];
  assert (select plano from piloto where id = u[1]) = 'piloto', 'conta nova nasce no plano Piloto';

  -- Só o administrador muda o plano
  perform pg_temp.como(u[1]);
  perform pg_temp.espera_erro(format('select definir_plano(%L, %L)', u[1], 'elite'), 'Só o administrador');
  perform pg_temp.como(u[5]);
  perform definir_plano(u[2], 'plus');
  perform definir_plano(u[3], 'elite');
  perform definir_plano(u[4], 'lider');
  assert (select lider_paddock from piloto where id = u[4]), 'plano Líder dá o papel de líder';
  assert not (select lider_paddock from piloto where id = u[3]), 'Elite não é líder';

  -- Cotas desligadas: Piloto cria à vontade
  perform pg_temp.como(u[1]);
  perform pg_temp.lobby('amistosa');
  perform pg_temp.lobby('amistosa');
  perform pg_temp.lobby('competitiva');
  update parametros set valor = 1 where chave = 'modulo_corrida_time';
  perform pg_temp.dupla();
  perform pg_temp.como(u[6]);
  l := pg_temp.lobby('competitiva');

  -- Cotas ligadas
  update parametros set valor = 1 where chave = 'modulo_planos';
  perform pg_temp.como(u[6]);
  -- Desde 19/10 a amistosa não tem limite em nenhum plano
  perform pg_temp.lobby('amistosa');
  perform pg_temp.lobby('amistosa');
  -- Desde 23/10 o plano Piloto não cria competitiva pública nem corrida em dupla
  perform pg_temp.espera_erro($q$select pg_temp.lobby('competitiva')$q$, 'Criar competitiva é do plano Piloto Plus');
  perform pg_temp.espera_erro($q$select pg_temp.dupla()$q$, 'A corrida em dupla é do plano Piloto Plus');

  -- Lobby privado (seção 60.6): o plano Piloto não cria no paddock (inserido direto, como o paddock faria)
  insert into paddock (nome, sigla, lider_id) values ('Paddock PlanoTeste', 'PLT', u[4]) returning id into pad;
  perform pg_temp.espera_erro(format($q$insert into lobby
    select * from jsonb_populate_record(null::lobby,
      (select to_jsonb(x) from lobby x where x.id = %L) || jsonb_build_object('id', gen_random_uuid(), 'paddock_id', %L))$q$, l, pad),
    'Criar lobby no paddock é do plano Piloto Plus');

  -- Saldo das cotas na tela (seção 29.2b): mesma contagem dos gatilhos
  perform pg_temp.como(u[6]);
  j := minhas_cotas();
  assert (j->>'valendo')::boolean, 'cotas valendo para o piloto';
  assert j->>'plano' = 'piloto', 'plano no saldo';
  assert (j->'amistosa'->'cota') = 'null'::jsonb and (j->'amistosa'->>'usadas')::int = 2, 'amistosa sem limite';
  assert (j->'competitiva'->>'cota')::int = 0 and (j->'competitiva'->>'usadas')::int = 1, 'competitiva: Piloto com cota 0; paddock não conta';
  assert (j->'contestacao'->>'cota')::int = 0, 'Piloto não contesta';

  perform pg_temp.como(u[2]);
  perform pg_temp.lobby('competitiva'); perform pg_temp.lobby('competitiva');
  perform pg_temp.espera_erro($q$select pg_temp.lobby('competitiva')$q$, 'Seu plano Piloto Plus cria 2 competitivas por semana');
  perform pg_temp.dupla();  -- Plus cria corrida em dupla
  -- A semana soma público e privado; amistosa privada sem limite
  perform pg_temp.espera_erro(format($q$insert into lobby
    select * from jsonb_populate_record(null::lobby,
      (select to_jsonb(x) from lobby x where x.id = %L)
      || jsonb_build_object('id', gen_random_uuid(), 'paddock_id', %L, 'host_id', %L, 'criado_por', %L))$q$, l, pad, u[2], u[2]),
    'Seu plano Piloto Plus cria 2 competitivas por semana');
  insert into lobby
  select * from jsonb_populate_record(null::lobby,
    (select to_jsonb(x) from lobby x where x.id = l)
    || jsonb_build_object('id', gen_random_uuid(), 'paddock_id', pad, 'host_id', u[2], 'criado_por', u[2], 'tipo', 'amistosa'));
  j := minhas_cotas();
  assert (j->'competitiva_semana'->>'cota')::int = 2 and (j->'competitiva_semana'->>'usadas')::int = 2, 'Plus: 2 competitivas na semana';
  assert (j->'competitiva'->'cota') = 'null'::jsonb, 'Plus: sem cota por dia';
  assert (j->'paddock'->'cota') = 'null'::jsonb, 'Plus cria no paddock';
  perform pg_temp.lobby('amistosa'); perform pg_temp.lobby('amistosa'); perform pg_temp.lobby('amistosa');

  perform pg_temp.como(u[3]);
  perform pg_temp.lobby('competitiva'); perform pg_temp.lobby('competitiva'); perform pg_temp.lobby('competitiva');
  -- O multiclasse conta no total de competitivas (como a dupla nas amistosas, mais abaixo): com uma cota
  -- de 4 por semana só para o teste, a 4ª é o multiclasse e a 5ª, comum, é barrada.
  update parametros set valor = 1 where chave = 'modulo_multiclasse';
  insert into parametros (chave, valor, descricao) values ('lobby_competitiva_semana_elite', 4, 'só no teste');
  perform criar_lobby('Teste Multi', 'Spa', 'competitiva', 8, now() + interval '2 hours', 'Gr.3', p_bop => true,
    p_configuracoes => '{"pneus_permitidos":["Corrida|Médio"],"paradas":1,"multiclasse":true}');
  perform pg_temp.espera_erro($q$select pg_temp.lobby('competitiva')$q$, 'Seu plano Piloto Elite cria 4 competitivas por semana');
  assert (minhas_cotas()->'competitiva_semana'->>'usadas')::int = 4, 'Elite: o multiclasse está no saldo da semana';
  delete from parametros where chave = 'lobby_competitiva_semana_elite';

  perform pg_temp.como(u[5]);  -- administrador no plano Piloto: sem limite
  perform pg_temp.lobby('competitiva'); perform pg_temp.lobby('competitiva');
  perform pg_temp.dupla();
  j := minhas_cotas();
  assert not (j->>'valendo')::boolean, 'administrador fora das cotas';
  assert (j->'competitiva'->>'cota')::int = 0 and (j->'competitiva'->>'usadas')::int = 2, 'administrador vê a cota do plano para conferir';

  -- Plano vencido volta a Piloto
  update piloto set plano_ate = now() - interval '1 minute' where id = u[3];
  perform pg_temp.como(u[3]);
  perform pg_temp.espera_erro($q$select pg_temp.lobby('competitiva')$q$, 'Criar competitiva é do plano Piloto Plus');
  update piloto set plano_ate = null where id = u[3];

  -- Contestação: cota semanal; a "corrigida" não gasta
  insert into corrida (lobby_id, tipo_final, publicado_por) values (l, 'competitiva', u[5]) returning id into c;
  perform pg_temp.espera_erro(format($q$insert into contestacao (corrida_id, piloto_id, tipo, motivo) values (%L, %L, 'ordem', 'x')$q$, c, u[1]),
    'Contestar resultado é do plano Piloto Plus');
  insert into contestacao (corrida_id, piloto_id, tipo, motivo) values (c, u[2], 'ordem', 'x') returning id into c1;
  update contestacao set estado = 'mantida' where id = c1;
  perform pg_temp.espera_erro(format($q$insert into contestacao (corrida_id, piloto_id, tipo, motivo) values (%L, %L, 'ordem', 'y')$q$, c, u[2]),
    'contesta 1 resultado por semana');
  perform pg_temp.como(u[2]);
  j := minhas_cotas();
  assert (j->'contestacao'->>'cota')::int = 1 and (j->'contestacao'->>'usadas')::int = 1, 'contestação mantida gasta';
  assert (j->'amistosa'->'cota') = 'null'::jsonb and (j->'amistosa'->>'usadas')::int = 4, 'Plus: amistosa sem limite (com a dupla)';
  perform pg_temp.como(u[3]);
  assert (minhas_cotas()->'competitiva'->'cota') = 'null'::jsonb, 'Elite sem limite de competitiva';
  update contestacao set estado = 'corrigida' where id = c1;
  perform pg_temp.como(u[2]);
  assert (minhas_cotas()->'contestacao'->>'usadas')::int = 0, 'corrigida não gasta';
  insert into contestacao (corrida_id, piloto_id, tipo, motivo) values (c, u[2], 'ordem', 'y');

  -- Líder do Paddock Plus (seção 29.8): papel de líder e o dobro de apoiadores no paddock (seção 60.6;
  -- antes, o dobro de membros)
  perform pg_temp.como(u[5]);
  update parametros set valor = 2 where chave = 'paddock_apoiadores_max';
  update parametros set valor = 4 where chave = 'paddock_apoiadores_max_lider_plus';
  insert into paddock_membro (paddock_id, piloto_id, papel) values (pad, u[4], 'lider'), (pad, u[1], 'membro');
  perform definir_plano(u[4], 'lider_plus');
  assert (select lider_paddock from piloto where id = u[4]), 'Líder Plus é líder do paddock';
  assert nome_plano('lider_plus') = 'Líder do Paddock Plus', 'nome do plano';
  assert paddock_apoiadores_teto(pad) = 4, 'Líder Plus: teto de apoiadores dobrado';
  assert cota_plano(u[4], 'contestacao_cota_semana') = 9, 'Líder Plus contesta como o Líder';
  perform definir_lider_paddock(u[4], true);
  assert (select plano from piloto where id = u[4]) = 'lider_plus', 'Tornar Líder mantém o Líder Plus';
  perform definir_plano(u[4], 'lider');
  assert (select estado from paddock where id = pad) = 'ativo', 'Líder Plus para Líder não suspende o paddock';
  assert paddock_apoiadores_teto(pad) = 2, 'Líder volta ao teto normal';
  perform definir_plano(u[4], 'lider_plus', now() - interval '1 minute');
  assert paddock_apoiadores_teto(pad) = 2, 'Líder Plus vencido não dobra';

  -- Sair do plano Líder suspende o paddock; o botão antigo de líder segue funcionando
  perform definir_plano(u[4], 'plus');
  assert not (select lider_paddock from piloto where id = u[4]), 'sem plano Líder, sem papel de líder';
  assert (select estado from paddock where id = pad) = 'suspenso', 'paddock suspenso ao sair do plano Líder';
  perform definir_lider_paddock(u[4], true);
  assert (select plano from piloto where id = u[4]) = 'lider', 'Tornar Líder dá o plano Líder';
  perform definir_lider_paddock(u[4], false);
  assert (select plano from piloto where id = u[4]) = 'piloto', 'Tirar Líder volta para Piloto';
  update piloto set lider_paddock = true where id = u[4];
  assert (select plano from piloto where id = u[4]) = 'lider', 'papel e plano andam juntos';

  update parametros set valor = 0 where chave = 'modulo_planos';
  raise exception 'OK: planos passou';
end $$;
