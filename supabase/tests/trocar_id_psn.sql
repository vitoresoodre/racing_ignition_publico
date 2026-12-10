-- Teste da troca do ID da PSN / Gamertag (especificação, seção 72).
--
-- Uso: npx supabase db query --linked -f supabase/tests/trocar_id_psn.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: trocar ID passou".

create function pg_temp.como(p uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true);
end $$;

create function pg_temp.erro_de(p_sql text) returns text language plpgsql as $$
begin
  execute p_sql;
  return '';
exception when others then
  return sqlerrm;
end $$;

update parametros set valor = 0 where chave in ('modulo_avaliacao', 'modulo_teste_plus', 'modulo_planos');
update parametros set valor = 30 where chave = 'troca_id_psn_dias';

do $$
declare
  u1  uuid := gen_random_uuid();
  u2  uuid := gen_random_uuid();
  nc  uuid := gen_random_uuid();
  adm uuid := gen_random_uuid();
  e   text;
begin
  insert into auth.users (id, email, email_confirmed_at, raw_user_meta_data, aud, role) values
    (u1,  'tid1@racing-ignition.test', now(), '{"aceite_termos":true,"psn_id":"TrocaId_Erra","nome_gt7":"T 1"}', 'authenticated', 'authenticated'),
    (u2,  'tid2@racing-ignition.test', now(), '{"aceite_termos":true,"psn_id":"TrocaId_Outro","nome_gt7":"T 2"}', 'authenticated', 'authenticated'),
    (nc,  'tid3@racing-ignition.test', null,  '{"aceite_termos":true,"psn_id":"TrocaId_Preso","nome_gt7":"T 3"}', 'authenticated', 'authenticated'),
    (adm, 'tid4@racing-ignition.test', now(), '{"aceite_termos":true,"psn_id":"TrocaId_Adm","nome_gt7":"T 4"}', 'authenticated', 'authenticated');
  update piloto set papel = 'administrador' where id = adm;

  perform pg_temp.como(u1);
  -- Formato inválido.
  e := pg_temp.erro_de('select trocar_id_psn(''1abc'')');
  if e not like 'ID da PSN inválido%' then raise exception 'aceitou formato inválido: %', e; end if;
  -- Em uso por outro (sem diferença de maiúscula).
  e := pg_temp.erro_de('select trocar_id_psn(''trocaid_outro'')');
  if e not like 'Esse ID já está em uso%' then raise exception 'aceitou ID em uso: %', e; end if;
  if id_psn_livre_para('TROCAID_OUTRO') then raise exception 'livre_para errado'; end if;
  if not id_psn_livre_para('trocaid_erra') then raise exception 'o próprio ID deveria contar como livre'; end if;
  -- Outro piloto não troca.
  e := pg_temp.erro_de(format('select trocar_id_psn(%L, %L)', 'TrocaId_X', u2));
  if e not like 'Só o próprio piloto%' then raise exception 'trocou o de outro: %', e; end if;

  -- O ID preso numa conta não confirmada fica livre: a conta velha sai.
  if trocar_id_psn('TrocaId_Preso') <> 'TrocaId_Preso' then raise exception 'não devolveu o novo'; end if;
  if (select psn_id from piloto where id = u1) <> 'TrocaId_Preso' then raise exception 'não trocou'; end if;
  if exists (select 1 from auth.users where id = nc) then raise exception 'a conta não confirmada ficou'; end if;
  if (select raw_user_meta_data ->> 'psn_id' from auth.users where id = u1) <> 'TrocaId_Preso' then
    raise exception 'metadata não acompanhou';
  end if;
  if (select count(*) from piloto_troca_id where piloto_id = u1 and antes = 'TrocaId_Erra' and depois = 'TrocaId_Preso') <> 1 then
    raise exception 'troca não registrada';
  end if;
  if (troca_id_psn_situacao() ->> 'libera_em') is null then raise exception 'situação sem libera_em'; end if;

  -- O mesmo ID de novo não conta como troca; outra troca antes do prazo não passa.
  perform trocar_id_psn('TrocaId_Preso');
  e := pg_temp.erro_de('select trocar_id_psn(''TrocaId_Nova'')');
  if e not like 'Você já trocou o ID%' then raise exception 'trocou antes do prazo: %', e; end if;

  -- O administrador troca o de qualquer um, sem prazo.
  perform pg_temp.como(adm);
  perform trocar_id_psn('TrocaId_Nova', u1);
  if (select psn_id from piloto where id = u1) <> 'TrocaId_Nova' then raise exception 'admin não trocou'; end if;
  if (select count(*) from piloto_troca_id where piloto_id = u1) <> 2 then raise exception 'troca do admin não registrada'; end if;

  -- O antigo ID volta a ficar livre para o cadastro.
  if not psn_disponivel('TrocaId_Erra') then raise exception 'o ID antigo não ficou livre'; end if;

  raise exception 'OK: trocar ID passou';
end $$;
