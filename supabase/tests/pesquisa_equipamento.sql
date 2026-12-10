-- Teste da pesquisa controle ou volante (especificação, seção 58).
--
-- Uso: npx supabase db query --linked -f supabase/tests/pesquisa_equipamento.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: pesquisa passou".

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

-- A fase de avaliação do novato (seção 68.4) fica de fora deste teste.
update parametros set valor = 0 where chave = 'modulo_avaliacao';

do $$
declare
  u1  uuid := gen_random_uuid();
  u2  uuid := gen_random_uuid();
  adm uuid := gen_random_uuid();
  e   text;
begin
  insert into auth.users (id, email, raw_user_meta_data, aud, role) values
    (u1,  'pesq1@racing-ignition.test', '{"aceite_termos":true,"psn_id":"PesqTeste_1","nome_gt7":"Pesq 1"}', 'authenticated', 'authenticated'),
    (u2,  'pesq2@racing-ignition.test', '{"aceite_termos":true,"psn_id":"PesqTeste_2","nome_gt7":"Pesq 2"}', 'authenticated', 'authenticated'),
    (adm, 'pesq3@racing-ignition.test', '{"aceite_termos":true,"psn_id":"PesqTeste_3","nome_gt7":"Pesq 3"}', 'authenticated', 'authenticated');
  update piloto set papel = 'administrador' where id = adm;

  perform pg_temp.como(u1);
  perform definir_equipamento('volante');
  if (select equipamento from piloto where id = u1) <> 'volante' or (select equipamento_em from piloto where id = u1) is null then
    raise exception 'não gravou';
  end if;
  perform definir_equipamento('controle');
  if (select equipamento from piloto where id = u1) <> 'controle' then raise exception 'não trocou'; end if;

  e := pg_temp.erro_de('select definir_equipamento(''teclado'')');
  if e not like 'Resposta inválida%' then raise exception 'aceitou outra resposta: %', e; end if;
  e := pg_temp.erro_de(format('select definir_equipamento(%L, %L)', 'volante', u2));
  if e not like 'Só o próprio piloto%' then raise exception 'gravou por outro: %', e; end if;

  perform pg_temp.como(adm);
  perform definir_equipamento('volante', u2);
  if (select equipamento from piloto where id = u2) <> 'volante' then raise exception 'admin não gravou por outro'; end if;

  raise exception 'OK: pesquisa passou';
end $$;
