-- Teste do convite de apoiador: quem aceita o convite (ou entra pelo link) vira piloto apoiador
-- (especificação, seção 60.7).
--
-- Uso: npx supabase db query --linked -f supabase/tests/convite_apoiador.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: convite apoiador passou".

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

-- A fase de avaliação do novato (seção 68.4) fica de fora deste teste.
update parametros set valor = 0 where chave = 'modulo_avaliacao';

do $$
declare
  u     uuid[] := array[]::uuid[];
  pad   uuid;
  c     uuid;
  tok   text;
begin
  -- u1 líder, u2 moderador, u3 de fora (convite), u4 membro comum (convite), u5 de fora (link),
  -- u6 apoiador, u7 de fora (limite cheio), u8 membro comum (link)
  for n in 1..8 loop
    u := u || gen_random_uuid();
    insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (u[n], format('convapo%s@racing-ignition.test', n),
            jsonb_build_object('aceite_termos', true, 'psn_id', format('ConvApo_%s', n), 'nome_gt7', format('Conv Apo %s', n)),
            'authenticated', 'authenticated');
  end loop;
  update parametros set valor = 2 where chave = 'modulo_paddock';
  update parametros set valor = 4 where chave = 'paddock_apoiadores_max';
  update piloto set plano = 'lider' where id = u[1];

  insert into paddock (nome, sigla, lider_id) values ('Paddock Convite', 'CVA', u[1]) returning id into pad;
  insert into paddock_membro (paddock_id, piloto_id, papel) values (pad, u[1], 'lider');
  insert into paddock_membro (paddock_id, piloto_id, papel, permissoes) values (pad, u[2], 'moderador', '{convidar}');
  insert into paddock_membro (paddock_id, piloto_id) values (pad, u[4]), (pad, u[8]);
  insert into paddock_membro (paddock_id, piloto_id, apoiador_em) values (pad, u[6], now());

  -- 1. Convite pelo ID da PSN: quem é de fora entra já como apoiador
  perform pg_temp.como(u[2]);
  perform convidar_paddock(pad, 'ConvApo_3');
  assert (select texto from notificacao where usuario_id = u[3] and tipo = 'paddock_convite')
    = 'ConvApo_2 convidou você para ser piloto apoiador do paddock Paddock Convite (CVA).', 'aviso fala de apoiador';
  perform pg_temp.como(u[3]);
  select id into c from paddock_convite where paddock_id = pad and piloto_id = u[3] and estado = 'pendente';
  perform responder_convite_paddock(c, true);
  assert (select apoiador_em is not null and apoiador_por = u[2] and papel = 'membro'
          from paddock_membro where paddock_id = pad and piloto_id = u[3]), 'entrou como apoiador';
  assert (select estado from paddock_convite where id = c) = 'aceito', 'convite aceito';

  -- 2. Membro comum também pode ser convidado e vira apoiador
  perform pg_temp.como(u[1]);
  perform convidar_paddock(pad, 'ConvApo_4');
  perform pg_temp.como(u[4]);
  select id into c from paddock_convite where paddock_id = pad and piloto_id = u[4] and estado = 'pendente';
  perform responder_convite_paddock(c, true);
  assert (select apoiador_em is not null from paddock_membro where paddock_id = pad and piloto_id = u[4]), 'membro virou apoiador';
  assert (select estado from paddock_convite where id = c) = 'aceito', 'convite do membro aceito';

  -- 3. Não convida quem já é apoiador, moderador ou líder
  perform pg_temp.como(u[1]);
  perform pg_temp.espera_erro(format('select convidar_paddock(%L, %L)', pad, 'ConvApo_6'), 'já é piloto apoiador');
  perform pg_temp.espera_erro(format('select convidar_paddock(%L, %L)', pad, 'ConvApo_2'), 'participa de tudo');

  -- 4. Link: quem é de fora entra como apoiador; membro comum que abre o link vira apoiador (agora são 4 = limite)
  tok := gerar_link_convite_paddock(pad);
  perform pg_temp.como(u[5]);
  perform entrar_por_link_paddock(tok);
  assert (select apoiador_em is not null and apoiador_por is null from paddock_membro where paddock_id = pad and piloto_id = u[5]),
    'link: entrou como apoiador';

  -- 5. Limite cheio (4): nem convite nem link marcam; o convite fica pendente
  perform pg_temp.como(u[8]);
  perform pg_temp.espera_erro(format('select entrar_por_link_paddock(%L)', tok), 'todos os lugares de piloto apoiador ocupados');
  assert (select apoiador_em is null from paddock_membro where paddock_id = pad and piloto_id = u[8]), 'membro continua comum';
  perform pg_temp.como(u[1]);
  perform convidar_paddock(pad, 'ConvApo_7');
  perform pg_temp.como(u[7]);
  select id into c from paddock_convite where paddock_id = pad and piloto_id = u[7] and estado = 'pendente';
  perform pg_temp.espera_erro(format('select responder_convite_paddock(%L, true)', c), 'todos os lugares de piloto apoiador ocupados');
  assert not exists (select 1 from paddock_membro where paddock_id = pad and piloto_id = u[7]), 'não entrou';
  assert (select estado from paddock_convite where id = c) = 'pendente', 'convite continua pendente';
  -- abrindo vaga, aceita
  update paddock_membro set apoiador_em = null where paddock_id = pad and piloto_id = u[6];
  perform responder_convite_paddock(c, true);
  assert (select apoiador_em is not null from paddock_membro where paddock_id = pad and piloto_id = u[7]), 'aceitou com vaga';

  -- 6. Moderador que abre o link: nada muda
  perform pg_temp.como(u[2]);
  perform entrar_por_link_paddock(tok);
  assert (select papel = 'moderador' and apoiador_em is null from paddock_membro where paddock_id = pad and piloto_id = u[2]),
    'moderador continua moderador';

  raise exception 'OK: convite apoiador passou';
end $$;
