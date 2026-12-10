-- Teste do excluir minha conta (especificação, seção 28.1).
--
-- Uso: npx supabase db query --linked -f supabase/tests/excluir_minha_conta.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: excluir minha conta passou".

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
  u   uuid[] := array[gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), gen_random_uuid()];
  adm uuid := gen_random_uuid();
  lob uuid;
  ate timestamptz;
  e   text;
begin
  for k in 1..4 loop
    insert into auth.users (id, email, raw_user_meta_data, aud, role) values
      (u[k], format('excl%s@racing-ignition.test', k),
       json_build_object('aceite_termos', true, 'psn_id', 'ExclTeste_' || k, 'nome_gt7', 'Excl ' || k), 'authenticated', 'authenticated');
  end loop;
  insert into auth.users (id, email, raw_user_meta_data, aud, role) values
    (adm, 'excl-adm@racing-ignition.test', '{"aceite_termos":true,"psn_id":"ExclTeste_Adm","nome_gt7":"Excl Adm"}', 'authenticated', 'authenticated');
  update piloto set papel = 'administrador' where id = adm;

  -- u1 cria um lobby de 2 vagas; u2 no grid, u3 na fila.
  perform pg_temp.como(u[1]);
  lob := criar_lobby('Teste Excluir', 'Spa', 'amistosa', 2, now() + interval '3 hours');
  perform pg_temp.como(u[2]);
  perform entrar_lobby(lob);
  perform pg_temp.como(u[3]);
  perform entrar_lobby(lob);

  -- Host de lobby aberto não pede.
  perform pg_temp.como(u[1]);
  e := pg_temp.erro_de('select pedir_exclusao_conta()');
  if e not like 'Você é o host de "Teste Excluir"%' then raise exception 'host pediu: %', e; end if;

  -- Administrador não pede.
  perform pg_temp.como(adm);
  e := pg_temp.erro_de('select pedir_exclusao_conta()');
  if e not like 'A conta de administrador%' then raise exception 'admin pediu: %', e; end if;

  -- u2 pede: sai do grid sem DNS, u3 sobe da fila (já confirmado).
  perform pg_temp.como(u[2]);
  ate := pedir_exclusao_conta();
  if ate::date <> (now() + interval '15 days')::date then raise exception 'prazo errado: %', ate; end if;
  if (select situacao from inscricao where lobby_id = lob and piloto_id = u[2]) <> 'saiu'
     or (select gera_dns from inscricao where lobby_id = lob and piloto_id = u[2]) then
    raise exception 'u2 não saiu do grid sem DNS';
  end if;
  if (select situacao from inscricao where lobby_id = lob and piloto_id = u[3]) <> 'grid' then
    raise exception 'u3 não subiu da fila';
  end if;
  -- Pedir de novo devolve o mesmo prazo.
  if pedir_exclusao_conta() <> ate then raise exception 'segundo pedido mudou o prazo'; end if;

  -- Conta parada não entra em lobby.
  e := pg_temp.erro_de(format('select entrar_lobby(%L)', lob));
  if e not like 'Sua conta está com a exclusão pedida%' then raise exception 'conta parada entrou: %', e; end if;

  -- Ainda não vence; reativar volta ao normal.
  if exists (select 1 from contas_para_excluir() c where c = u[2]) then raise exception 'venceu cedo'; end if;
  perform reativar_conta();
  if (select exclusao_pedida_em from piloto where id = u[2]) is not null then raise exception 'não reativou'; end if;
  if entrar_lobby(lob) <> 'fila' then raise exception 'reativado não voltou a entrar'; end if;

  -- u4 pede e passa do prazo: entra na lista para excluir e não reativa mais.
  perform pg_temp.como(u[4]);
  perform pedir_exclusao_conta();
  update piloto set exclusao_pedida_em = now() - interval '16 days' where id = u[4];
  if not exists (select 1 from contas_para_excluir() c where c = u[4]) then raise exception 'vencida fora da lista'; end if;
  e := pg_temp.erro_de('select reativar_conta()');
  if e not like 'O prazo para reativar%' then raise exception 'reativou depois do prazo: %', e; end if;

  -- A exclusão de vez é a do administrador (sem histórico: apagar).
  if excluir_conta_piloto(u[4]) <> 'apagar' then raise exception 'u4 sem histórico deveria ser apagada'; end if;

  -- Quem não pediu não está na lista.
  if exists (select 1 from contas_para_excluir() c where c in (u[1], u[3])) then raise exception 'lista com quem não pediu'; end if;

  raise exception 'OK: excluir minha conta passou';
end $$;
