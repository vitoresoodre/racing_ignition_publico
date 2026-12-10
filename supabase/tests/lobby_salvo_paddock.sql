-- Teste dos lobbies salvos do líder divididos com os moderadores (especificação, seção 37.9).
--
-- Uso: npx supabase db query --linked -f supabase/tests/lobby_salvo_paddock.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: salvo do paddock passou".

create function pg_temp.como(p uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true);
end $$;

-- Roda o comando e devolve a mensagem de erro ('' se passou).
create function pg_temp.erro_de(p_sql text) returns text language plpgsql as $$
begin
  execute p_sql;
  return '';
exception when others then
  return sqlerrm;
end $$;

-- A fase de avaliação do novato (seção 68.4) fica de fora deste teste.
update parametros set valor = 0 where chave = 'modulo_avaliacao';

do $$
declare
  u    uuid[] := array[]::uuid[];
  pad  uuid;
  out  uuid;
  m_pub uuid;
  m_pad uuid;
  m_out uuid;
  m_mais uuid;
  e    text;
begin
  -- u1 líder, u2 moderador com "criar_lobby", u3 moderador sem, u4 membro, u5 líder de outro paddock
  for n in 1..5 loop
    u := u || gen_random_uuid();
    insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (u[n], format('salvopad%s@racing-ignition.test', n),
            jsonb_build_object('aceite_termos', true, 'psn_id', format('SalvoPad_%s', n), 'nome_gt7', format('Salvo Pad %s', n)),
            'authenticated', 'authenticated');
  end loop;
  update parametros set valor = 1 where chave = 'modulo_lobby_salvo';
  update parametros set valor = 0 where chave = 'modulo_planos';
  update parametros set valor = 3 where chave = 'lobby_salvo_teto';

  insert into paddock (nome, sigla, lider_id) values ('Paddock SalvoPad', 'SPD', u[1]) returning id into pad;
  insert into paddock_membro (paddock_id, piloto_id, papel) values (pad, u[1], 'lider');
  insert into paddock_membro (paddock_id, piloto_id, papel, permissoes) values (pad, u[2], 'moderador', array['criar_lobby', 'gerenciar_lobby']);
  insert into paddock_membro (paddock_id, piloto_id, papel, permissoes) values (pad, u[3], 'moderador', array['gerenciar_lobby']);
  insert into paddock_membro (paddock_id, piloto_id) values (pad, u[4]);
  insert into paddock (nome, sigla, lider_id) values ('Outro SalvoPad', 'OSP', u[5]) returning id into out;
  insert into paddock_membro (paddock_id, piloto_id, papel) values (out, u[5], 'lider');
  insert into paddock_membro (paddock_id, piloto_id, papel, permissoes) values (out, u[2], 'moderador', array['criar_lobby']);

  -- Moldes do líder: público, do paddock, de um paddock que não é dele
  perform pg_temp.como(u[1]);
  m_pub := salvar_lobby('Público do líder', 'Gr.3 aberto', 'Spa', 'amistosa', 12);
  m_pad := salvar_lobby('Do paddock', 'Gr.3 do SPD', 'Interlagos', 'amistosa', 14, 'Gr.3', p_paddock => pad);
  m_out := salvar_lobby('Paddock alheio', 'Gr.4 do OSP', 'Suzuka', 'amistosa', 10, p_paddock => out);

  -- 1. O moderador com a permissão vê só o molde do paddock, com o nome do líder
  perform pg_temp.como(u[2]);
  assert (select count(*) from lobbies_salvos_do_paddock()) = 1, 'moderador vê 1 molde do paddock';
  assert (select id = m_pad and pode_usar and lider_psn = 'SalvoPad_1' and paddock_sigla = 'SPD'
                 and nome_lobby = 'Gr.3 do SPD' and categoria = 'Gr.3' and vagas = 14
          from lobbies_salvos_do_paddock()), 'dados do molde dividido';
  assert not exists (select 1 from meus_lobbies_salvos() where id = m_pad), 'não vira molde do moderador';

  -- 2. Só usa: renomear e excluir continuam do dono
  e := pg_temp.erro_de(format('select renomear_lobby_salvo(%L, %L)', m_pad, 'Tomado'));
  e := pg_temp.erro_de(format('select excluir_lobby_salvo(%L)', m_pad));
  assert (select nome from lobby_salvo where id = m_pad) = 'Do paddock', 'moderador não renomeia nem exclui';

  -- 3. Desde 22/10 (seção 60.6) a permissão de criar saiu: todo moderador vê; membro comum e o líder, não
  perform pg_temp.como(u[3]);
  assert (select count(*) from lobbies_salvos_do_paddock()) = 1, 'moderador sem a antiga permissão vê';
  perform pg_temp.como(u[4]);
  assert not exists (select 1 from lobbies_salvos_do_paddock()), 'membro não vê';
  perform pg_temp.como(u[1]);
  assert not exists (select 1 from lobbies_salvos_do_paddock()), 'líder vê os dele em meus_lobbies_salvos';

  -- 4. O limite do líder vale: com teto 3 e um quarto molde, o mais novo fica guardado
  update parametros set valor = 4 where chave = 'lobby_salvo_teto';
  m_mais := salvar_lobby('Mais um do paddock', 'Gr.3 extra', 'Spa', 'amistosa', 12, p_paddock => pad);
  update parametros set valor = 3 where chave = 'lobby_salvo_teto';
  perform pg_temp.como(u[2]);
  assert (select pode_usar from lobbies_salvos_do_paddock() where id = m_pad), 'antigo dentro do limite';
  assert not (select pode_usar from lobbies_salvos_do_paddock() where id = m_mais), 'novo fora do limite do líder';

  -- 5. Módulo fechado: aparece, mas não usa
  update parametros set valor = 0 where chave = 'modulo_lobby_salvo';
  assert not (select pode_usar from lobbies_salvos_do_paddock() where id = m_pad), 'módulo fechado';
  update parametros set valor = 1 where chave = 'modulo_lobby_salvo';

  -- 6. Paddock suspenso não divide; quem deixa de ser moderador deixa de ver
  update paddock set estado = 'suspenso', suspenso_em = now() where id = pad;
  assert not exists (select 1 from lobbies_salvos_do_paddock()), 'paddock suspenso';
  update paddock set estado = 'ativo', suspenso_em = null where id = pad;
  update paddock_membro set papel = 'membro', permissoes = '{}' where paddock_id = pad and piloto_id = u[2];
  assert not exists (select 1 from lobbies_salvos_do_paddock()), 'ex-moderador';

  raise exception 'OK: salvo do paddock passou';
end $$;
