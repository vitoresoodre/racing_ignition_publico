-- Teste do lobby exclusivo e do link de apoio (especificação, seção 60, parte 4).
--
-- Uso: npx supabase db query --linked -f supabase/tests/lobby_exclusivo.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: lobby exclusivo passou".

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

-- Lobby no paddock; exclusivo pelas configurações.
create function pg_temp.lobby(p_paddock uuid, p_exclusivo boolean, p_vagas int default 4) returns uuid language plpgsql as $$
begin
  return criar_lobby('Teste Exclusivo', 'Spa', 'amistosa', p_vagas, now() + interval '2 hours', null, null, false,
    p_configuracoes => case when p_exclusivo then '{"exclusivo": true}'::jsonb else '{}'::jsonb end, p_paddock => p_paddock);
end $$;

update parametros set valor = 0 where chave = 'modulo_agenda';

-- A fase de avaliação do novato (seção 68.4) fica de fora deste teste.
update parametros set valor = 0 where chave = 'modulo_avaliacao';

do $$
declare
  u    uuid[] := array[]::uuid[];
  pad  uuid;
  l    uuid;
  l2   uuid;
  lc   uuid;
  e    text;
begin
  -- u1 líder, u2 moderador, u3 apoiador, u4 membro comum, u5 de fora, u6 administrador, u7 apoiador
  for n in 1..7 loop
    u := u || gen_random_uuid();
    insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (u[n], format('exclusivo%s@racing-ignition.test', n),
            jsonb_build_object('aceite_termos', true, 'psn_id', format('ExclTeste_%s', n), 'nome_gt7', format('Excl %s', n)),
            'authenticated', 'authenticated');
  end loop;
  update parametros set valor = 2 where chave = 'modulo_paddock';
  update parametros set valor = 0 where chave = 'modulo_planos';
  update piloto set papel = 'administrador' where id = u[6];
  perform pg_temp.como(u[6]);
  perform definir_plano(u[1], 'lider');

  insert into paddock (nome, sigla, lider_id) values ('Paddock Exclusivo', 'EXC', u[1]) returning id into pad;
  insert into paddock_membro (paddock_id, piloto_id, papel) values (pad, u[1], 'lider');
  insert into paddock_membro (paddock_id, piloto_id, papel, permissoes) values (pad, u[2], 'moderador', '{gerenciar_lobby}');
  insert into paddock_membro (paddock_id, piloto_id, apoiador_em) values (pad, u[3], now()), (pad, u[7], now());
  insert into paddock_membro (paddock_id, piloto_id) values (pad, u[4]);

  -- 1. Só o líder (e o administrador) cria; só dentro do paddock
  perform pg_temp.como(u[2]);
  perform pg_temp.espera_erro(format('select pg_temp.lobby(%L, true)', pad), 'Só o líder do paddock cria lobby exclusivo');
  perform pg_temp.como(u[3]);
  perform pg_temp.espera_erro(format('select pg_temp.lobby(%L, true)', pad), 'Só o líder do paddock cria lobby exclusivo');
  perform pg_temp.espera_erro($q$select criar_lobby('X', 'Spa', 'amistosa', 4, now() + interval '2 hours', null, null, false,
    p_configuracoes => '{"exclusivo": true}')$q$, 'só existe dentro de um paddock');
  perform pg_temp.espera_erro(format($q$select criar_lobby('X', 'Spa', 'amistosa', 4, now() + interval '2 hours', null, null, false,
    p_configuracoes => '{"exclusivo": "sim"}', p_paddock => %L)$q$, pad), 'inválida');
  perform pg_temp.como(u[1]);
  l := pg_temp.lobby(pad, true);
  assert (select lobby_eh_exclusivo(configuracoes) from lobby where id = l), 'líder criou exclusivo';
  perform pg_temp.como(u[6]);
  perform pg_temp.lobby(pad, true);
  -- "exclusivo: false" sai das configurações
  perform pg_temp.como(u[4]);
  l2 := criar_lobby('Normal', 'Spa', 'amistosa', 4, now() + interval '2 hours', null, null, false,
    p_configuracoes => '{"exclusivo": false}', p_paddock => pad);
  assert not (select configuracoes ? 'exclusivo' from lobby where id = l2), 'exclusivo falso não fica';

  -- 2. Quem entra: apoiador, moderador e administrador; membro comum e de fora, não
  perform pg_temp.como(u[4]);
  perform pg_temp.espera_erro(format('select entrar_lobby(%L)', l), 'exclusivo para os pilotos apoiadores do paddock EXC');
  perform pg_temp.como(u[5]);
  perform pg_temp.espera_erro(format('select entrar_lobby(%L)', l), 'Só membros do paddock EXC');
  perform pg_temp.como(u[3]); perform entrar_lobby(l);
  perform pg_temp.como(u[2]); perform entrar_lobby(l);
  perform pg_temp.como(u[6]); perform entrar_lobby(l);
  assert (select count(*) from inscricao where lobby_id = l and situacao = 'grid') = 4, 'líder, apoiador, moderador e admin no grid';
  perform pg_temp.como(u[7]); perform entrar_lobby(l);
  assert (select situacao from inscricao where lobby_id = l and piloto_id = u[7]) = 'fila', 'segundo apoiador na fila';
  -- o lobby comum do paddock continua para todos os membros (u4, membro comum, criou e está no grid)
  assert (select situacao from inscricao where lobby_id = l2 and piloto_id = u[4]) = 'grid', 'membro comum no lobby comum';

  -- 3. Não muda depois de criado
  perform pg_temp.como(u[1]);
  update lobby set configuracoes = configuracoes - 'exclusivo' where id = l;
  assert (select lobby_eh_exclusivo(configuracoes) from lobby where id = l), 'exclusivo não sai';
  update lobby set configuracoes = configuracoes || '{"exclusivo": true}' where id = l2;
  assert not (select lobby_eh_exclusivo(configuracoes) from lobby where id = l2), 'não vira exclusivo';

  -- 4. Deixar de ser apoiador: sai do grid do exclusivo, a fila sobe, e é avisado; o lobby comum não muda
  perform pg_temp.como(u[3]); perform entrar_lobby(l2);
  perform pg_temp.como(u[1]);
  perform definir_apoiador(pad, u[3], false);
  assert (select situacao from inscricao where lobby_id = l and piloto_id = u[3]) = 'removido', 'saiu do exclusivo';
  assert (select situacao from inscricao where lobby_id = l and piloto_id = u[7]) = 'grid', 'fila subiu';
  assert (select situacao from inscricao where lobby_id = l2 and piloto_id = u[3]) = 'grid', 'continua no lobby comum';
  assert exists (select 1 from notificacao where usuario_id = u[3] and lobby_id = l and tipo = 'lobby_removido'), 'avisado';
  -- não volta enquanto não for apoiador
  perform pg_temp.como(u[3]);
  perform pg_temp.espera_erro(format('select entrar_lobby(%L)', l), 'exclusivo para os pilotos apoiadores');

  -- 5. Lobby secundário de um exclusivo: exclusivo também (quem cria é apoiador da fila)
  perform pg_temp.como(u[1]);
  lc := pg_temp.lobby(pad, true, 2);
  assert (select lobby_eh_exclusivo(configuracoes) from lobby where id = lc), 'outro exclusivo';

  -- 6. Link de apoio: só o líder; só https://
  perform pg_temp.como(u[2]);
  perform pg_temp.espera_erro(format('select definir_link_apoio(%L, %L)', pad, 'https://youtube.com/x/join'), '');
  perform pg_temp.como(u[1]);
  perform pg_temp.espera_erro(format('select definir_link_apoio(%L, %L)', pad, 'http://youtube.com/x/join'), 'https://');
  perform pg_temp.espera_erro(format('select definir_link_apoio(%L, %L)', pad, 'https://youtube.com/x join'), 'https://');
  perform definir_link_apoio(pad, '  https://youtube.com/@canal/join ');
  assert (select link_apoio from paddock where id = pad) = 'https://youtube.com/@canal/join', 'link gravado';
  perform definir_link_apoio(pad, '');
  assert (select link_apoio from paddock where id = pad) is null, 'link apagado';

  -- 7. Apoiadores iniciais: a lista de 22/10 continua guardada. Depois disso o líder tira apoiador à mão
  --    (em 23/10, 5 do VITU já não eram), então não dá mais para exigir que todos sigam marcados.
  assert exists (select 1 from paddock_apoiador_inicial), 'lista inicial guardada';

  raise exception 'OK: lobby exclusivo passou';
end $$;
