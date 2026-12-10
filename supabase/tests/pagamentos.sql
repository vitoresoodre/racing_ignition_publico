-- Teste do pagamento dos planos (seção 33 da especificação): o que as Edge Functions
-- gravam no banco depois de falar com o Mercado Pago.
--
-- Uso: npx supabase db query --linked -f supabase/tests/pagamentos.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: pagamentos passou".

create function pg_temp.como(p uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true);
end $$;

create function pg_temp.assinatura(p_piloto uuid, p_plano text, p_meio text, p_periodo text default 'mensal') returns uuid
language sql as $$
  -- Nasce fora de "pendente": desde 15/10, cada piloto tem no máximo um pedido em aberto
  -- (índice assinatura_um_pedido); o teste dá o status com assinatura_atualizar.
  insert into assinatura (piloto_id, plano, periodo, meio, ambiente, valor, mp_id, status)
  values (p_piloto, p_plano::plano_piloto, p_periodo, p_meio, 'teste', 9.90, gen_random_uuid()::text, 'expirada')
  returning id;
$$;

-- Desde 24/10 a cobrança está aberta (conta nova nasce no Plus e as cotas valem): o teste começa com
-- as duas desligadas e liga o que precisar.
update parametros set valor = 0 where chave in ('modulo_teste_plus', 'modulo_planos', 'modulo_avaliacao');

do $$
declare
  u   uuid[] := array[]::uuid[];
  a   uuid;
  b   uuid;
  pad uuid;
  n_avisos integer;
begin
  -- u1 Piloto, u2 Piloto, u3 Líder dado pelo administrador, u4 administrador
  for n in 1..4 loop
    u := u || gen_random_uuid();
    insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (u[n], format('pagto%s@racing-ignition.test', n),
            jsonb_build_object('aceite_termos', true, 'psn_id', format('PagtoTeste_%s', n), 'nome_gt7', format('Pagto %s', n)),
            'authenticated', 'authenticated');
  end loop;
  update piloto set papel = 'administrador' where id = u[4];
  update parametros set valor = 0 where chave = 'modulo_pagamento';

  -- Liberação: só o administrador enquanto modulo_pagamento = 0
  perform pg_temp.como(u[1]);
  assert not pode_pagar(), 'piloto não paga com o módulo fechado';
  perform pg_temp.como(u[4]);
  assert pode_pagar(), 'administrador sempre paga';
  update parametros set valor = 1 where chave = 'modulo_pagamento';
  perform pg_temp.como(u[1]);
  assert pode_pagar(), 'com o módulo aberto, todos pagam';

  -- Preços legíveis pelo site; assinatura de outro piloto, não
  assert (select valor from plano_preco where plano = 'plus' and periodo = 'mensal') = 9.90, 'preço do Plus mensal';
  a := pg_temp.assinatura(u[2], 'plus', 'cartao');
  set local role authenticated;
  assert (select count(*) from assinatura where id = a) = 0, 'piloto não vê a assinatura de outro';
  assert (select count(*) from plano_preco) = 8, 'site lê os 8 preços (com o Líder Plus, seção 29.8)';
  reset role;

  -- Cartão autorizado: plano Plus até a próxima cobrança
  perform assinatura_atualizar(a, 'ativa', now() + interval '30 days', now() + interval '30 days');
  assert (select plano from piloto where id = u[2]) = 'plus', 'cartão ativo dá o plano';
  assert (select plano_ate from piloto where id = u[2]) > now() + interval '29 days', 'plano vale até a próxima cobrança';
  assert exists (select 1 from notificacao where usuario_id = u[2] and tipo = 'plano' and texto like 'Plano Piloto Plus ativado%'), 'aviso de plano ativado';

  -- Renovação cancelada: continua até o fim do período, com aviso
  perform assinatura_atualizar(a, 'cancelada', null, null);
  assert (select plano from piloto where id = u[2]) = 'plus', 'cancelar não tira o plano na hora';
  assert exists (select 1 from notificacao where usuario_id = u[2] and texto like 'Renovação do plano Piloto Plus cancelada%'), 'aviso de renovação cancelada';

  -- Venceu: o relógio volta para Piloto
  update assinatura set valido_ate = now() - interval '1 minute' where id = a;
  update piloto set plano_ate = now() - interval '1 minute' where id = u[2];
  perform vigiar_planos();
  assert (select plano from piloto where id = u[2]) = 'piloto', 'plano vencido volta para Piloto';
  assert (select plano_ate from piloto where id = u[2]) is null, 'sem vencimento no plano Piloto';
  assert exists (select 1 from notificacao where usuario_id = u[2] and texto like 'Seu plano Piloto Plus venceu%'), 'aviso de vencimento';

  -- Pix anual pago: Elite por 12 meses; aviso perto do fim; estorno tira na hora
  b := pg_temp.assinatura(u[1], 'elite', 'pix', 'anual');
  perform assinatura_atualizar(b, 'paga', now() + interval '1 year', null);
  assert (select plano from piloto where id = u[1]) = 'elite', 'Pix pago dá o plano';
  update assinatura set valido_ate = now() + interval '3 days' where id = b;
  perform vigiar_planos();
  assert exists (select 1 from notificacao where usuario_id = u[1] and texto like 'Seu plano Piloto Elite vence em%'), 'lembrete do Pix anual';
  select count(*) into n_avisos from notificacao where usuario_id = u[1] and texto like 'Seu plano Piloto Elite vence em%';
  perform vigiar_planos();
  assert (select count(*) from notificacao where usuario_id = u[1] and texto like 'Seu plano Piloto Elite vence em%') = n_avisos, 'lembrete só uma vez';
  perform assinatura_atualizar(b, 'expirada', now(), null);
  assert (select plano from piloto where id = u[1]) = 'piloto', 'estorno do Pix tira o plano';

  -- Dois pagamentos: vale o maior plano
  a := pg_temp.assinatura(u[1], 'plus', 'cartao');
  b := pg_temp.assinatura(u[1], 'lider', 'pix', 'anual');
  perform assinatura_atualizar(a, 'ativa', now() + interval '30 days', now() + interval '30 days');
  perform assinatura_atualizar(b, 'paga', now() + interval '1 year', null);
  assert (select plano from piloto where id = u[1]) = 'lider', 'vale o maior plano pago';
  assert (select lider_paddock from piloto where id = u[1]), 'Líder pago dá o papel de líder';

  -- Líder pago que vence: suspende o paddock, cai para o Plus que ainda vale
  insert into paddock (nome, sigla, lider_id) values ('Paddock PagtoTeste', 'PGT', u[1]) returning id into pad;
  update assinatura set valido_ate = now() - interval '1 minute' where id = b;
  update piloto set plano_ate = now() - interval '1 minute' where id = u[1];
  perform vigiar_planos();
  assert (select plano from piloto where id = u[1]) = 'plus', 'Líder vencido cai para o Plus em vigor';
  assert not (select lider_paddock from piloto where id = u[1]), 'sem Líder, sem papel de líder';
  assert (select estado from paddock where id = pad) = 'suspenso', 'paddock suspenso ao vencer o Líder';

  -- Plano do administrador sem vencimento: pagamento menor não mexe; vencer não tira
  perform pg_temp.como(u[4]);
  perform definir_plano(u[3], 'lider');
  a := pg_temp.assinatura(u[3], 'plus', 'cartao');
  perform assinatura_atualizar(a, 'ativa', now() + interval '30 days', now() + interval '30 days');
  assert (select plano from piloto where id = u[3]) = 'lider', 'pagamento menor não troca o plano do administrador';
  assert (select plano_ate from piloto where id = u[3]) is null, 'plano do administrador segue sem vencimento';
  perform vigiar_planos();
  assert (select plano from piloto where id = u[3]) = 'lider', 'relógio não mexe no plano do administrador';

  -- Lembrete (20261007010000): Pix mensal só 3 dias antes; cartão cancelado também;
  -- renovado por outro pagamento, não avisa
  a := pg_temp.assinatura(u[2], 'plus', 'pix', 'mensal');
  perform assinatura_atualizar(a, 'paga', now() + interval '5 days', null);
  perform vigiar_planos();
  assert (select lembrete_em from assinatura where id = a) is null, 'Pix mensal a 5 dias ainda não avisa';
  update assinatura set valido_ate = now() + interval '2 days' where id = a;
  perform vigiar_planos();
  assert (select lembrete_em from assinatura where id = a) is not null, 'Pix mensal a 2 dias avisa';
  assert exists (select 1 from notificacao where usuario_id = u[2] and texto like '%vence em%O Pix não renova sozinho%'), 'texto do lembrete do Pix';

  b := pg_temp.assinatura(u[2], 'plus', 'cartao', 'mensal');
  perform assinatura_atualizar(b, 'cancelada', now() + interval '2 days', null);
  update assinatura set valido_ate = now() + interval '2 days' where id = b;
  perform vigiar_planos();
  assert exists (select 1 from notificacao where usuario_id = u[2] and texto like '%A renovação no cartão está cancelada%'), 'cartão cancelado avisa';

  a := pg_temp.assinatura(u[1], 'plus', 'pix', 'mensal');
  b := pg_temp.assinatura(u[1], 'plus', 'pix', 'mensal');
  perform assinatura_atualizar(a, 'paga', now() + interval '2 days', null);
  perform assinatura_atualizar(b, 'paga', now() + interval '32 days', null);
  perform vigiar_planos();
  assert (select lembrete_em from assinatura where id = a) is null, 'já renovado: sem lembrete';

  -- Pedido pendente velho expira
  a := pg_temp.assinatura(u[2], 'elite', 'cartao');
  update assinatura set criada_em = now() - interval '3 days', status = 'pendente' where id = a;
  perform vigiar_planos();
  assert (select status from assinatura where id = a) = 'expirada', 'pedido pendente velho expira';

  -- Um pedido em aberto por piloto (15/10)
  a := pg_temp.assinatura(u[2], 'plus', 'pix');
  update assinatura set status = 'pendente' where id = a;
  b := pg_temp.assinatura(u[2], 'elite', 'cartao');
  begin
    update assinatura set status = 'pendente' where id = b;
    raise exception 'deveria barrar o segundo pedido';
  exception when unique_violation then null;
  end;

  raise exception 'OK: pagamentos passou';
end
$$;
