-- Teste do paddock aberto: o piloto toca em Entrar e já é membro (especificação, seção 60.6, item 3).
--
-- Uso: npx supabase db query --linked -f supabase/tests/paddock_aberto.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: paddock aberto passou".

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

update parametros set valor = 0 where chave = 'modulo_agenda';

-- A fase de avaliação do novato (seção 68.4) fica de fora deste teste.
update parametros set valor = 0 where chave = 'modulo_avaliacao';

do $$
declare
  u   uuid[] := array[]::uuid[];
  pad uuid;
  l   uuid;
begin
  -- u1 líder, u2 piloto que entra, u3 removido, u4 com pedido pendente, u5 de quando o paddock fecha
  for n in 1..5 loop
    u := u || gen_random_uuid();
    insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (u[n], format('aberto%s@racing-ignition.test', n),
            jsonb_build_object('aceite_termos', true, 'psn_id', format('AbertoTeste_%s', n), 'nome_gt7', format('Aberto %s', n)),
            'authenticated', 'authenticated');
  end loop;
  update parametros set valor = 2 where chave = 'modulo_paddock';
  update parametros set valor = 0 where chave = 'modulo_planos';

  insert into paddock (nome, sigla, lider_id, modo_entrada) values ('Paddock Aberto', 'ABT', u[1], 'pedidos') returning id into pad;
  insert into paddock_membro (paddock_id, piloto_id, papel) values (pad, u[1], 'lider');
  insert into paddock_removido (paddock_id, piloto_id, removido_por) values (pad, u[3], u[1]);

  -- 1. Antes de abrir: Entrar não vale; o pedido funciona
  perform pg_temp.como(u[2]);
  perform pg_temp.espera_erro(format('select entrar_paddock_aberto(%L)', pad), 'não está aberto');
  perform pg_temp.como(u[4]);
  perform pedir_entrada_paddock(pad, 'Oi');

  -- 2. O líder abre o paddock
  update paddock set modo_entrada = 'aberto' where id = pad;
  perform pg_temp.como(u[2]);
  perform pg_temp.espera_erro(format('select pedir_entrada_paddock(%L)', pad), 'é aberto');
  perform entrar_paddock_aberto(pad);
  assert exists (select 1 from paddock_membro where paddock_id = pad and piloto_id = u[2] and papel = 'membro'), 'entrou na hora';
  assert eh_membro_ativo(pad), 'já é membro ativo';
  assert (select texto from notificacao where usuario_id = u[1] and tipo = 'paddock_entrou' and paddock_id = pad)
    = 'AbertoTeste_2 entrou no paddock Paddock Aberto.', 'líder avisado de quem entrou';
  perform entrar_paddock_aberto(pad);  -- de novo: nada muda
  assert (select count(*) from paddock_membro where paddock_id = pad and piloto_id = u[2]) = 1, 'sem duplicar';
  assert (select count(*) from notificacao where usuario_id = u[1] and tipo = 'paddock_entrou' and paddock_id = pad) = 1,
    'sem aviso repetido';

  -- 3. Já entra no grid do lobby privado
  perform pg_temp.como(u[1]);
  l := criar_lobby('Lobby Aberto', 'Spa', 'amistosa', 4, now() + interval '2 hours', p_paddock => pad);
  perform pg_temp.como(u[2]);
  perform entrar_lobby(l);
  assert exists (select 1 from inscricao where lobby_id = l and piloto_id = u[2] and situacao = 'grid'), 'novo membro no grid';

  -- 4. Removido só volta por convite
  perform pg_temp.como(u[3]);
  perform pg_temp.espera_erro(format('select entrar_paddock_aberto(%L)', pad), 'só volta a este paddock por convite');

  -- 5. Pedido pendente de antes: entrar aprova o pedido
  perform pg_temp.como(u[4]);
  perform entrar_paddock_aberto(pad);
  assert (select estado from paddock_pedido where paddock_id = pad and piloto_id = u[4]) = 'aprovado', 'pedido aprovado ao entrar';

  -- 6. Suspenso não aceita (o limite de membros saiu na parte 3)
  perform pg_temp.como(u[5]);
  update paddock set estado = 'suspenso', suspenso_em = now() where id = pad;
  perform pg_temp.espera_erro(format('select entrar_paddock_aberto(%L)', pad), '');
  assert not exists (select 1 from paddock_membro where paddock_id = pad and piloto_id = u[5]), 'suspenso não aceita';

  raise exception 'OK: paddock aberto passou';
end $$;
