-- Teste do registro permanente dos pagamentos (especificação, seção 33.7).
--
-- Uso: npx supabase db query --linked -f supabase/tests/pagamento_registro.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: registro de pagamentos passou".

create function pg_temp.como(p uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true);
end $$;

-- A fase de avaliação do novato (seção 68.4) fica de fora deste teste.
update parametros set valor = 0 where chave = 'modulo_avaliacao';

do $$
declare
  u   uuid[] := array[]::uuid[];
  a   uuid;
  n   integer;
  ok  boolean;
begin
  for i in 1..3 loop
    u := u || gen_random_uuid();
    insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (u[i], format('pagreg%s@racing-ignition.test', i),
            jsonb_build_object('aceite_termos', true, 'psn_id', format('PagRegTeste_%s', i), 'nome_gt7', format('PagReg %s', i)),
            'authenticated', 'authenticated');
  end loop;
  update piloto set papel = 'administrador' where id = u[3];

  -- 1. Pedido novo e cada mudança da assinatura ficam registrados (com o ID da PSN e o e-mail da hora)
  insert into assinatura (piloto_id, plano, periodo, meio, ambiente, valor)
  values (u[1], 'plus', 'mensal', 'pix', 'teste', 9.90) returning id into a;
  assert (select count(*) from pagamento_registro where assinatura_id = a and evento = 'assinatura') = 1, 'pedido registrado';
  assert (select psn_id = 'PagRegTeste_1' and email_conta = 'pagreg1@racing-ignition.test'
          from pagamento_registro where assinatura_id = a), 'ID da PSN e e-mail da hora';
  update assinatura set mp_id = 'pix-teste-' || a where id = a;
  perform assinatura_atualizar(a, 'paga', now() + interval '30 days', null);
  assert (select count(*) from pagamento_registro where assinatura_id = a and evento = 'assinatura') = 3, 'mp_id e pagamento registrados';
  assert (select dados -> 'antes' ->> 'status' = 'pendente' and status = 'paga'
          from pagamento_registro where assinatura_id = a and evento = 'assinatura' order by id desc limit 1), 'guarda o antes e o depois';
  update assinatura set atualizada_em = now() where id = a;
  assert (select count(*) from pagamento_registro where assinatura_id = a and evento = 'assinatura') = 3, 'sem mudança, sem linha';

  -- 2. A mudança do plano do piloto fica registrada (prova de que o plano foi entregue)
  assert exists (select 1 from pagamento_registro where piloto_id = u[1] and evento = 'plano' and status = 'plus'
                 and dados -> 'antes' ->> 'plano' = 'piloto'), 'plano entregue registrado';

  -- 3. Estado lido do Mercado Pago: só grava quando muda
  perform pagamento_registrar('estado_mp', 'site', null, a, 'payment', 'pix-teste-' || a, 'pending', 9.90,
                              p_dados => '{"status_detail":"pending_waiting_transfer"}');
  perform pagamento_registrar('estado_mp', 'site', null, a, 'payment', 'pix-teste-' || a, 'pending', 9.90,
                              p_dados => '{"status_detail":"pending_waiting_transfer"}');
  assert (select count(*) from pagamento_registro where evento = 'estado_mp' and mp_id = 'pix-teste-' || a) = 1, 'repetido não grava';
  perform pagamento_registrar('estado_mp', 'webhook', null, a, 'payment', 'pix-teste-' || a, 'approved', 9.90,
                              p_dados => '{"status_detail":"accredited"}');
  assert (select count(*) from pagamento_registro where evento = 'estado_mp' and mp_id = 'pix-teste-' || a) = 2, 'mudou, grava';
  assert (select piloto_id = u[1] from pagamento_registro where evento = 'estado_mp' order by id desc limit 1), 'acha o piloto pela assinatura';

  -- 4. Ninguém altera nem apaga o registro
  begin
    update pagamento_registro set status = 'x' where assinatura_id = a;
    ok := false;
  exception when others then ok := sqlerrm like '%não pode ser alterado%';
  end;
  assert ok, 'registro não se altera';
  begin
    delete from pagamento_registro where assinatura_id = a;
    ok := false;
  exception when others then ok := sqlerrm like '%não pode ser alterado%';
  end;
  assert ok, 'registro não se apaga';

  -- 5. Só o administrador lê; o site não grava
  perform pg_temp.como(u[1]);
  set local role authenticated;
  assert (select count(*) from pagamento_registro) = 0, 'piloto não lê o registro';
  begin
    perform pagamento_registrar('pedido', 'site', u[1]);
    ok := false;
  exception when insufficient_privilege then ok := true;
  end;
  assert ok, 'o site não grava direto';
  reset role;
  perform pg_temp.como(u[3]);
  set local role authenticated;
  assert (select count(*) from pagamento_registro where piloto_id = u[1]) > 0, 'administrador lê';
  reset role;

  -- 6. Quem tem pedido de pagamento não é apagado de vez: a exclusão anonimiza
  assert motivo_para_nao_excluir(u[1]) like '%pedidos de pagamento%', 'pedido impede apagar de vez';
  assert motivo_para_nao_excluir(u[2]) is null, 'sem pedido nem histórico, apaga';
  assert excluir_conta_piloto(u[1]) = 'anonimizado', 'conta com pagamento é anonimizada';
  assert (select count(*) from assinatura where piloto_id = u[1]) = 1, 'a assinatura continua';
  begin
    delete from piloto where id = u[1];
    ok := false;
  exception when foreign_key_violation then ok := true;
  end;
  assert ok, 'o banco recusa apagar o piloto com assinatura';
  assert (select psn_id from pagamento_registro where assinatura_id = a order by id limit 1) = 'PagRegTeste_1',
    'o registro guarda o ID da PSN de antes da exclusão';

  raise exception 'OK: registro de pagamentos passou';
end $$;
