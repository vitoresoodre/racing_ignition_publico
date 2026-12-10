-- Teste do aceite obrigatório dos termos (seção 28 da especificação).
--
-- Uso: npx supabase db query --linked -f supabase/tests/aceite_termos.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: aceite passou".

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
  u1 uuid := gen_random_uuid();  -- cadastro normal, com aceite (host)
  u2 uuid := gen_random_uuid();  -- conta criada pelo administrador, sem aceite
  u3 uuid := gen_random_uuid();  -- administrador sem aceite
  l1 uuid;
begin
  update parametros set valor = 1.0 where chave in ('termos_versao', 'privacidade_versao');

  -- Cadastro sem aceite é recusado pelo banco
  perform pg_temp.espera_erro($q$insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (gen_random_uuid(), 'semaceite@racing-ignition.test', '{"psn_id":"AceTeste_X","nome_gt7":"Ace X"}',
            'authenticated', 'authenticated')$q$, 'aceite os Termos de uso');
  perform pg_temp.espera_erro($q$insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (gen_random_uuid(), 'falso@racing-ignition.test', '{"aceite_termos":false,"psn_id":"AceTeste_Y","nome_gt7":"Ace Y"}',
            'authenticated', 'authenticated')$q$, 'aceite os Termos de uso');

  insert into auth.users (id, email, raw_user_meta_data, aud, role) values
    (u1, 'ace1@racing-ignition.test', '{"aceite_termos":true,"psn_id":"AceTeste_1","nome_gt7":"Ace 1"}', 'authenticated', 'authenticated'),
    (u2, 'ace2@racing-ignition.test', '{"criado_pelo_admin":true,"psn_id":"AceTeste_2","nome_gt7":"Ace 2"}', 'authenticated', 'authenticated'),
    (u3, 'ace3@racing-ignition.test', '{"criado_pelo_admin":true,"psn_id":"AceTeste_3","nome_gt7":"Ace 3"}', 'authenticated', 'authenticated');
  update piloto set papel = 'administrador' where id = u3;

  assert (select count(*) from aceite_termos where piloto_id = u1 and origem = 'cadastro'
          and termos_versao = 1.0 and privacidade_versao = 1.0) = 1, 'cadastro registra o aceite com as versões';
  assert not exists (select 1 from aceite_termos where piloto_id = u2), 'conta do administrador nasce sem aceite';

  perform pg_temp.como(u1);
  assert not precisa_aceitar_termos(), 'quem aceitou no cadastro não precisa aceitar';
  l1 := criar_lobby('Teste Aceite', 'Spa', 'amistosa', 4, now() + interval '2 hours', null, null, false);

  -- Sem aceite: não entra em lobby nem cria lobby
  perform pg_temp.como(u2);
  assert precisa_aceitar_termos(), 'conta sem aceite precisa aceitar';
  perform pg_temp.espera_erro(format('select entrar_lobby(%L)', l1), 'Aceite os Termos de uso');
  perform pg_temp.espera_erro($q$select criar_lobby('Sem aceite', 'Spa', 'amistosa', 4, now() + interval '3 hours', null, null, false)$q$,
    'Aceite os Termos de uso');

  -- Aceita e entra; clique repetido não duplica
  perform aceitar_termos();
  perform aceitar_termos();
  assert (select count(*) from aceite_termos where piloto_id = u2 and origem = 'atualizacao') = 1, 'aceite registrado uma vez';
  assert not precisa_aceitar_termos(), 'depois do aceite, libera';
  perform entrar_lobby(l1);
  assert (select situacao from inscricao where lobby_id = l1 and piloto_id = u2) = 'grid', 'entra no grid depois do aceite';

  -- Administrador fica de fora
  perform pg_temp.como(u3);
  assert not precisa_aceitar_termos(), 'administrador não precisa aceitar';
  perform entrar_lobby(l1);

  -- Só vê os próprios aceites; o administrador vê todos
  perform pg_temp.como(u1);
  set local role authenticated;
  assert (select count(*) from aceite_termos where piloto_id = u2) = 0, 'piloto não vê aceite dos outros';
  assert (select count(*) from aceite_termos where piloto_id = u1) = 1, 'piloto vê o próprio aceite';
  reset role;
  perform pg_temp.como(u3);
  set local role authenticated;
  assert (select count(*) from aceite_termos where piloto_id in (u1, u2)) = 2, 'administrador vê todos';
  reset role;

  -- Versão nova relevante: todos aceitam de novo; o histórico fica
  update parametros set valor = 1.1 where chave = 'termos_versao';
  perform pg_temp.como(u1);
  assert precisa_aceitar_termos(), 'versão nova pede aceite de novo';
  perform aceitar_termos();
  assert (select count(*) from aceite_termos where piloto_id = u1) = 2, 'histórico guarda os dois aceites';
  assert (select termos_versao from aceite_termos where piloto_id = u1 order by aceito_em desc, id desc limit 1) = 1.1,
    'novo aceite com a versão nova';

  raise exception 'OK: aceite passou';
end $$;
