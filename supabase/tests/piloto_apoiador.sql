-- Teste do piloto apoiador e dos membros sem limite (especificação, seção 60, parte 3).
--
-- Uso: npx supabase db query --linked -f supabase/tests/piloto_apoiador.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: apoiador passou".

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
  u   uuid[] := array[]::uuid[];
  pad uuid;
  j   jsonb;
begin
  -- u1 líder, u2 moderador com "apoiador", u3 moderador sem, u4..u7 membros, u8 de fora, u9 administrador
  for n in 1..9 loop
    u := u || gen_random_uuid();
    insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (u[n], format('apoiador%s@racing-ignition.test', n),
            jsonb_build_object('aceite_termos', true, 'psn_id', format('ApoiaTeste_%s', n), 'nome_gt7', format('Apoia %s', n)),
            'authenticated', 'authenticated');
  end loop;
  update parametros set valor = 2 where chave = 'modulo_paddock';
  update parametros set valor = 2 where chave = 'paddock_apoiadores_max';
  update parametros set valor = 3 where chave = 'paddock_apoiadores_max_lider_plus';
  update piloto set papel = 'administrador' where id = u[9];
  perform pg_temp.como(u[9]);
  perform definir_plano(u[1], 'lider');

  insert into paddock (nome, sigla, lider_id, modo_entrada) values ('Paddock Apoio', 'APO', u[1], 'aberto') returning id into pad;
  insert into paddock_membro (paddock_id, piloto_id, papel) values (pad, u[1], 'lider');
  insert into paddock_membro (paddock_id, piloto_id, papel, permissoes) values (pad, u[2], 'moderador', '{apoiador}');
  insert into paddock_membro (paddock_id, piloto_id, papel, permissoes) values (pad, u[3], 'moderador', '{gerenciar_lobby}');
  insert into paddock_membro (paddock_id, piloto_id) values (pad, u[4]), (pad, u[5]), (pad, u[6]);

  -- 1. Membros sem limite: entra mesmo com muitos membros (não há mais parâmetro de membros)
  assert not exists (select 1 from parametros where chave in ('paddock_membros_max', 'paddock_membros_max_lider_plus')),
    'parâmetros de membros saíram';
  perform pg_temp.como(u[7]);
  perform entrar_paddock_aberto(pad);
  assert eh_membro_ativo(pad), 'entra sem limite de membros';

  -- 2. Quem marca: líder e moderador com a permissão; moderador sem e membro, não
  perform pg_temp.como(u[3]);
  perform pg_temp.espera_erro(format('select definir_apoiador(%L, %L, true)', pad, u[4]), 'com permissão marcam');
  perform pg_temp.como(u[4]);
  perform pg_temp.espera_erro(format('select definir_apoiador(%L, %L, true)', pad, u[4]), 'com permissão marcam');
  perform pg_temp.como(u[8]);
  perform pg_temp.espera_erro(format('select definir_apoiador(%L, %L, true)', pad, u[4]), 'com permissão marcam');
  assert apoiadores_do_paddock(pad) is null, 'de fora não vê a contagem';

  perform pg_temp.como(u[2]);
  perform definir_apoiador(pad, u[4], true);
  assert (select apoiador_em is not null and apoiador_por = u[2] from paddock_membro where paddock_id = pad and piloto_id = u[4]),
    'moderador marcou';
  assert (select texto from notificacao where usuario_id = u[4] and tipo = 'paddock_apoiador')
    = 'Você agora é piloto apoiador do paddock Paddock Apoio.', 'piloto avisado';
  perform definir_apoiador(pad, u[4], true);  -- de novo: nada muda
  assert (select count(*) from notificacao where usuario_id = u[4] and tipo = 'paddock_apoiador') = 1, 'sem aviso repetido';

  -- 3. Só membro comum; quem não é membro, não
  perform pg_temp.como(u[1]);
  perform pg_temp.espera_erro(format('select definir_apoiador(%L, %L, true)', pad, u[2]), 'Só membros comuns');
  perform pg_temp.espera_erro(format('select definir_apoiador(%L, %L, true)', pad, u[1]), 'Só membros comuns');
  perform pg_temp.espera_erro(format('select definir_apoiador(%L, %L, true)', pad, u[8]), 'não é membro');

  -- 4. Limite pelo plano do líder (2 no Líder, 3 no Líder Plus nos parâmetros do teste)
  perform definir_apoiador(pad, u[5], true);
  j := apoiadores_do_paddock(pad);
  assert (j->>'apoiadores')::int = 2 and (j->>'teto')::int = 2, 'contagem e teto';
  perform pg_temp.espera_erro(format('select definir_apoiador(%L, %L, true)', pad, u[6]), 'já tem 2 apoiadores');
  perform pg_temp.como(u[9]);
  perform definir_plano(u[1], 'lider_plus');
  perform pg_temp.como(u[1]);
  perform definir_apoiador(pad, u[6], true);
  assert (apoiadores_do_paddock(pad)->>'teto')::int = 3, 'Líder Plus: teto maior';
  -- voltar ao Líder não tira ninguém, só trava novos
  perform pg_temp.como(u[9]);
  perform definir_plano(u[1], 'lider');
  assert (select count(*) from paddock_membro where paddock_id = pad and apoiador_em is not null) = 3, 'ninguém perde a marca';
  perform pg_temp.como(u[1]);
  perform pg_temp.espera_erro(format('select definir_apoiador(%L, %L, true)', pad, u[7]), 'já tem 2 apoiadores');
  -- o administrador não entra no limite
  perform pg_temp.como(u[9]);
  perform definir_apoiador(pad, u[7], true);

  -- 5. Tirar a marca
  perform pg_temp.como(u[1]);
  perform definir_apoiador(pad, u[4], false);
  assert (select apoiador_em is null and apoiador_por is null from paddock_membro where paddock_id = pad and piloto_id = u[4]),
    'marca tirada';
  assert (select texto from notificacao where usuario_id = u[4] and tipo = 'paddock_apoiador' order by id desc limit 1)
    = 'Você deixou de ser piloto apoiador do paddock Paddock Apoio.', 'avisado ao sair';

  -- 6. Sair do paddock leva a marca junto; voltando, não é apoiador
  perform pg_temp.como(u[5]);
  perform sair_paddock(pad);
  perform entrar_paddock_aberto(pad);
  assert (select apoiador_em is null from paddock_membro where paddock_id = pad and piloto_id = u[5]), 'voltou sem a marca';

  -- 7. A permissão nova vale para moderador e o líder tem todas
  perform pg_temp.como(u[1]);
  assert 'apoiador' = any (permissoes_no_paddock(pad)), 'líder tem a permissão de apoiador';
  perform definir_permissoes_moderador(pad, u[3], '{apoiador, recado}');
  assert (select permissoes from paddock_membro where paddock_id = pad and piloto_id = u[3]) = '{recado, apoiador}',
    'permissão gravada na ordem da lista';

  raise exception 'OK: apoiador passou';
end $$;
