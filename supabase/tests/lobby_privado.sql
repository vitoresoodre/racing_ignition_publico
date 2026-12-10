-- Teste do lobby privado: qualquer membro cria no paddock, pelas cotas do próprio plano
-- (especificação, seção 60.6, parte 1).
--
-- Uso: npx supabase db query --linked -f supabase/tests/lobby_privado.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: lobby privado passou".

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

-- Lobby no paddock (ou público, com p_paddock nulo).
create function pg_temp.lobby(p_tipo text, p_paddock uuid) returns uuid language plpgsql as $$
begin
  if p_tipo = 'competitiva' then
    return criar_lobby('Teste Privado', 'Spa', 'competitiva', 8, now() + interval '2 hours', 'Gr.3',
      p_configuracoes => '{"pneus_permitidos":["Corrida|Médio"],"paradas":0,"qualificacao_min":10}', p_paddock => p_paddock);
  end if;
  return criar_lobby('Teste Privado', 'Spa', 'amistosa', 4, now() + interval '2 hours', null, null, false, p_paddock => p_paddock);
end $$;

-- A trava de horário (seção 59) fica de fora: os lobbies daqui são colados.
update parametros set valor = 0 where chave = 'modulo_agenda';

-- Desde 24/10 a cobrança está aberta (conta nova nasce no Plus e as cotas valem): o teste começa com
-- as duas desligadas e liga o que precisar.
update parametros set valor = 0 where chave in ('modulo_teste_plus', 'modulo_planos', 'modulo_avaliacao');

-- Desde 29/11 a competitiva é sem limite; o teste põe de volta os limites antigos, só aqui.
insert into parametros (chave, valor, descricao) values
  ('lobby_competitiva_dia_piloto', 0, 'só no teste'), ('lobby_competitiva_semana_plus', 2, 'só no teste')
on conflict (chave) do update set valor = excluded.valor;

do $$
declare
  u   uuid[] := array[]::uuid[];
  pad uuid;
  l   uuid;
  j   jsonb;
begin
  -- u1 líder, u2 moderador sem permissões, u3 membro, u4 de fora, u5 administrador
  for n in 1..5 loop
    u := u || gen_random_uuid();
    insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (u[n], format('privado%s@racing-ignition.test', n),
            jsonb_build_object('aceite_termos', true, 'psn_id', format('PrivadoTeste_%s', n), 'nome_gt7', format('Privado %s', n)),
            'authenticated', 'authenticated');
  end loop;
  update parametros set valor = 1 where chave = 'modulo_pi';
  update parametros set valor = 2 where chave = 'modulo_paddock';
  update parametros set valor = 0 where chave = 'modulo_planos';
  update piloto set papel = 'administrador' where id = u[5];
  perform pg_temp.como(u[5]);
  perform definir_plano(u[1], 'lider');

  insert into paddock (nome, sigla, lider_id) values ('Paddock Privado', 'PRV', u[1]) returning id into pad;
  insert into paddock_membro (paddock_id, piloto_id, papel) values (pad, u[1], 'lider');
  insert into paddock_membro (paddock_id, piloto_id, papel, permissoes) values (pad, u[2], 'moderador', '{}');
  insert into paddock_membro (paddock_id, piloto_id) values (pad, u[3]);

  -- 1. Cotas desligadas: membro e moderador sem permissão criam; quem é de fora, não
  perform pg_temp.como(u[3]);
  assert 'criar_lobby' = any (permissoes_no_paddock(pad)), 'membro pode criar (tela)';
  assert pode_no_paddock(pad, 'criar_lobby'), 'membro pode criar (banco)';
  assert not pode_no_paddock(pad, 'gerenciar_lobby'), 'membro não ganha as outras permissões';
  l := pg_temp.lobby('amistosa', pad);
  assert (select paddock_id = pad and host_id = u[3] from lobby where id = l), 'membro criou lobby privado';
  perform pg_temp.lobby('competitiva', pad);
  perform pg_temp.como(u[2]);
  perform pg_temp.lobby('amistosa', pad);
  assert (select array_length(permissoes_no_paddock(pad), 1)) = 1, 'moderador sem permissões: só criar';
  perform pg_temp.como(u[4]);
  assert not pode_no_paddock(pad, 'criar_lobby'), 'de fora não cria';
  assert permissoes_no_paddock(pad) = '{}', 'de fora: nenhuma permissão';
  perform pg_temp.espera_erro(format($q$select pg_temp.lobby('amistosa', %L)$q$, pad), 'criam lobbies do paddock');

  -- 2. Cotas ligadas: o Piloto não cria no paddock
  update parametros set valor = 1 where chave = 'modulo_planos';
  perform pg_temp.como(u[3]);
  perform pg_temp.espera_erro(format($q$select pg_temp.lobby('amistosa', %L)$q$, pad), 'Criar lobby no paddock é do plano Piloto Plus');
  j := minhas_cotas();
  assert (j->'paddock'->>'cota')::int = 0, 'saldo: Piloto não cria no paddock';
  -- no público, desde 23/10 o Piloto não cria competitiva (lobby_competitiva_dia_piloto = 0)
  perform pg_temp.espera_erro($q$select pg_temp.lobby('competitiva', null)$q$, 'Criar competitiva é do plano Piloto Plus');

  -- 3. Plus: amistosa privada sem limite; 2 competitivas por semana, públicas e privadas somadas
  perform pg_temp.como(u[5]);
  perform definir_plano(u[2], 'plus');
  perform pg_temp.como(u[2]);
  perform pg_temp.lobby('amistosa', pad); perform pg_temp.lobby('amistosa', pad); perform pg_temp.lobby('amistosa', pad);
  perform pg_temp.lobby('competitiva', pad);
  perform pg_temp.lobby('competitiva', null);
  perform pg_temp.espera_erro(format($q$select pg_temp.lobby('competitiva', %L)$q$, pad), 'Seu plano Piloto Plus cria 2 competitivas por semana');
  perform pg_temp.espera_erro($q$select pg_temp.lobby('competitiva', null)$q$, 'Seu plano Piloto Plus cria 2 competitivas por semana');
  j := minhas_cotas();
  assert (j->'competitiva_semana'->>'cota')::int = 2 and (j->'competitiva_semana'->>'usadas')::int = 2, 'saldo da semana do Plus';
  assert (j->'paddock'->'cota') = 'null'::jsonb, 'Plus cria no paddock';

  -- 4. Líder e Elite sem limite; administrador fora das cotas
  perform pg_temp.como(u[1]);
  perform pg_temp.lobby('competitiva', pad); perform pg_temp.lobby('competitiva', pad); perform pg_temp.lobby('competitiva', pad);
  perform pg_temp.como(u[5]);
  perform definir_plano(u[3], 'elite');
  perform pg_temp.como(u[3]);
  perform pg_temp.lobby('competitiva', pad); perform pg_temp.lobby('competitiva', pad);
  perform pg_temp.como(u[5]);
  perform pg_temp.lobby('competitiva', pad); perform pg_temp.lobby('competitiva', pad);

  -- 5. Cancelamento por outra pessoa: o host fica sabendo quem cancelou
  update parametros set valor = 0 where chave = 'modulo_planos';
  perform pg_temp.como(u[3]);
  l := pg_temp.lobby('amistosa', pad);
  perform pg_temp.como(u[1]);
  perform entrar_lobby(l);
  perform pg_temp.como(u[2]);
  perform pg_temp.espera_erro(format('select cancelar_lobby(%L)', l), 'Só o host');
  update paddock_membro set permissoes = '{gerenciar_lobby}' where paddock_id = pad and piloto_id = u[2];
  perform cancelar_lobby(l);
  assert (select count(*) from notificacao where lobby_id = l and usuario_id = u[3] and tipo = 'lobby_cancelado') = 1,
    'host recebe um aviso só';
  assert (select texto from notificacao where lobby_id = l and usuario_id = u[3] and tipo = 'lobby_cancelado')
    = 'Seu lobby "Teste Privado" foi cancelado por PrivadoTeste_2, moderador do paddock.', 'host sabe quem cancelou';
  assert (select texto from notificacao where lobby_id = l and usuario_id = u[1] and tipo = 'lobby_cancelado')
    = '"Teste Privado" foi cancelado pela organização do paddock.', 'grid recebe o aviso de sempre';
  assert not exists (select 1 from notificacao where lobby_id = l and usuario_id = u[2] and tipo = 'lobby_cancelado'),
    'quem cancelou não é avisado';
  -- o líder e o administrador também aparecem com o papel
  perform pg_temp.como(u[3]);
  l := pg_temp.lobby('amistosa', pad);
  perform pg_temp.como(u[1]);
  perform cancelar_lobby(l);
  assert (select texto from notificacao where lobby_id = l and usuario_id = u[3])
    = 'Seu lobby "Teste Privado" foi cancelado por PrivadoTeste_1, líder do paddock.', 'líder cancelou';
  perform pg_temp.como(u[3]);
  l := pg_temp.lobby('amistosa', pad);
  perform pg_temp.como(u[5]);
  perform cancelar_lobby(l);
  assert (select texto from notificacao where lobby_id = l and usuario_id = u[3])
    = 'Seu lobby "Teste Privado" foi cancelado por PrivadoTeste_5, da administração.', 'administrador cancelou';
  -- o host que cancela o próprio: o aviso de sempre ao grid, nada para ele
  perform pg_temp.como(u[3]);
  l := pg_temp.lobby('amistosa', pad);
  perform cancelar_lobby(l);
  assert not exists (select 1 from notificacao where lobby_id = l and usuario_id = u[3] and tipo = 'lobby_cancelado'),
    'host que cancela não é avisado';

  raise exception 'OK: lobby privado passou';
end $$;
