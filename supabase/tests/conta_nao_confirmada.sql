-- Teste da conta que nunca confirmou o e-mail (especificação, seção 47.2a): ela não segura o ID.
--
-- Uso: npx supabase db query --linked -f supabase/tests/conta_nao_confirmada.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: conta não confirmada passou".

do $$
declare
  velha    uuid := gen_random_uuid();  -- cadastro com o e-mail errado, nunca confirmado
  nova     uuid := gen_random_uuid();  -- o mesmo piloto de novo, com o e-mail certo
  conf     uuid := gen_random_uuid();  -- conta confirmada: o ID dela continua preso
  antiga   uuid := gen_random_uuid();  -- não confirmada há 5 dias: a limpeza apaga
  recente  uuid := gen_random_uuid();  -- não confirmada há 1 dia: a limpeza ainda não apaga
  xvelha   uuid := gen_random_uuid();  -- Gamertag presa numa conta não confirmada
  xnova    uuid := gen_random_uuid();
  r        jsonb;
  passou   boolean;
begin
  update parametros set valor = 0 where chave in ('modulo_teste_plus', 'modulo_planos', 'modulo_avaliacao');
  update parametros set valor = 1 where chave = 'modulo_f1';
  update parametros set valor = 3 where chave = 'limpeza_contas_nao_confirmadas_dias';

  -- 1. Cadastro com o e-mail errado: o ID não fica preso
  insert into auth.users (id, email, raw_user_meta_data, aud, role) values
    (velha, 'errado@racing-ignition.test', '{"aceite_termos":true,"psn_id":"NaoConf_1","nome_gt7":"Nao Conf"}', 'authenticated', 'authenticated');
  assert exists (select 1 from piloto where id = velha), 'a conta nasce com o ID';
  assert psn_disponivel('naoconf_1'), 'ID de conta não confirmada aparece como livre';

  -- 2. O mesmo ID de novo, com o e-mail certo: a conta velha sai e a nova fica com o ID
  insert into auth.users (id, email, raw_user_meta_data, aud, role) values
    (nova, 'certo@racing-ignition.test', '{"aceite_termos":true,"psn_id":"NaoConf_1","nome_gt7":"Nao Conf"}', 'authenticated', 'authenticated');
  assert not exists (select 1 from auth.users where id = velha), 'a conta velha não confirmada foi apagada';
  assert not exists (select 1 from piloto where id = velha), 'o piloto velho saiu junto';
  assert not exists (select 1 from aceite_termos where piloto_id = velha), 'o aceite velho saiu junto';
  assert (select psn_id from piloto where id = nova) = 'NaoConf_1', 'a conta nova ficou com o ID';

  -- 3. Conta confirmada continua segurando o ID
  insert into auth.users (id, email, email_confirmed_at, raw_user_meta_data, aud, role) values
    (conf, 'conf@racing-ignition.test', now(), '{"aceite_termos":true,"psn_id":"NaoConf_2","nome_gt7":"Conf"}', 'authenticated', 'authenticated');
  assert not psn_disponivel('NAOCONF_2'), 'ID de conta confirmada não fica livre';
  passou := false;
  begin
    insert into auth.users (id, email, raw_user_meta_data, aud, role) values
      (gen_random_uuid(), 'outro@racing-ignition.test', '{"aceite_termos":true,"psn_id":"NaoConf_2","nome_gt7":"Outro"}', 'authenticated', 'authenticated');
    passou := true;
  exception when unique_violation then null;
  end;
  assert not passou, 'não dá para criar conta com o ID de uma conta confirmada';
  assert exists (select 1 from piloto where id = conf), 'a conta confirmada continua';

  -- 4. Xbox: a Gamertag presa numa conta não confirmada também fica livre
  insert into auth.users (id, email, raw_user_meta_data, aud, role) values
    (xvelha, 'xerrado@racing-ignition.test', '{"aceite_termos":true,"plataforma":"xbox","psn_id":"Nao Conf X","ea_id":"NaoConfEA"}', 'authenticated', 'authenticated');
  insert into auth.users (id, email, raw_user_meta_data, aud, role) values
    (xnova, 'xcerto@racing-ignition.test', '{"aceite_termos":true,"plataforma":"xbox","psn_id":"nao conf x","ea_id":"NaoConfEA"}', 'authenticated', 'authenticated');
  assert not exists (select 1 from piloto where id = xvelha), 'a conta Xbox velha saiu';
  assert exists (select 1 from piloto where id = xnova and plataforma = 'xbox'), 'a conta Xbox nova ficou';

  -- 5. Limpeza diária: só a não confirmada com mais de 3 dias sai
  insert into auth.users (id, email, created_at, raw_user_meta_data, aud, role) values
    (antiga, 'antiga@racing-ignition.test', now() - interval '5 days', '{"aceite_termos":true,"psn_id":"NaoConf_3","nome_gt7":"Antiga"}', 'authenticated', 'authenticated'),
    (recente, 'recente@racing-ignition.test', now() - interval '1 day', '{"aceite_termos":true,"psn_id":"NaoConf_4","nome_gt7":"Recente"}', 'authenticated', 'authenticated');
  update auth.users set created_at = now() - interval '10 days' where id = conf;
  r := limpeza_diaria();
  assert (r ->> 'contas_nao_confirmadas')::int >= 1, 'a limpeza conta as contas apagadas';
  assert not exists (select 1 from auth.users where id = antiga), 'não confirmada há 5 dias foi apagada';
  assert exists (select 1 from auth.users where id = recente), 'não confirmada há 1 dia continua';
  assert exists (select 1 from auth.users where id = conf), 'confirmada antiga continua';
  assert exists (select 1 from auth.users where id = nova), 'a conta de hoje continua';

  -- 6. Desligado (0), a limpeza não apaga conta
  update parametros set valor = 0 where chave = 'limpeza_contas_nao_confirmadas_dias';
  update auth.users set created_at = now() - interval '10 days' where id = recente;
  r := limpeza_diaria();
  assert (r ->> 'contas_nao_confirmadas')::int = 0, 'com 0, nenhuma conta sai';
  assert exists (select 1 from auth.users where id = recente), 'com 0, a não confirmada continua';

  raise exception 'OK: conta não confirmada passou';
end $$;
