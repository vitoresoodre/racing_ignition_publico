-- Teste do teste grátis do Piloto Plus para conta nova (especificação, seção 29.7).
--
-- Uso: npx supabase db query --linked -f supabase/tests/teste_plus.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: teste plus passou".

create function pg_temp.como(p uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true);
end $$;

create function pg_temp.conta(p_n int, p_admin boolean default false) returns uuid language plpgsql as $$
declare v uuid := gen_random_uuid();
begin
  insert into auth.users (id, email, raw_user_meta_data, aud, role)
  values (v, format('testeplus%s@racing-ignition.test', p_n),
          jsonb_build_object('aceite_termos', not p_admin, 'criado_pelo_admin', p_admin,
                             'psn_id', format('TestePlus_%s', p_n), 'nome_gt7', format('Plus %s', p_n)),
          'authenticated', 'authenticated');
  return v;
end $$;

-- A fase de avaliação do novato (seção 68.4) fica de fora deste teste.
update parametros set valor = 0 where chave = 'modulo_avaliacao';

do $$
declare
  u1 uuid; u2 uuid; u3 uuid;
  p  piloto;
begin
  update parametros set valor = 30 where chave = 'teste_plus_dias';
  update parametros set valor = 3 where chave = 'teste_plus_lembrete_dias';

  -- Módulo desligado: conta nova continua no Piloto
  update parametros set valor = 0 where chave = 'modulo_teste_plus';
  u1 := pg_temp.conta(1);
  select * into p from piloto where id = u1;
  assert p.plano = 'piloto' and p.plano_ate is null and p.teste_plus_ate is null, 'desligado: sem teste';

  -- Ligado: Plus por 30 dias, sem pedido nem assinatura
  update parametros set valor = 1 where chave = 'modulo_teste_plus';
  u2 := pg_temp.conta(2);
  select * into p from piloto where id = u2;
  assert p.plano = 'plus', 'ligado: ganhou o Plus';
  assert p.plano_ate = p.teste_plus_ate and p.plano_ate between now() + interval '29 days 23 hours' and now() + interval '30 days 1 hour',
    'vence em 30 dias';
  assert plano_vigente(u2) = 'plus', 'Plus vale agora';
  assert not exists (select 1 from assinatura where piloto_id = u2), 'sem assinatura';
  assert exists (select 1 from pagamento_registro where piloto_id = u2 and evento = 'plano'), 'mudança no registro dos pagamentos';

  -- Conta criada pelo administrador não ganha
  u3 := pg_temp.conta(3, true);
  assert (select plano from piloto where id = u3) = 'piloto', 'conta do administrador: sem teste';

  -- Tela de boas-vindas: marca uma vez
  perform pg_temp.como(u2);
  perform marcar_teste_plus_visto();
  assert (select teste_plus_visto_em from piloto where id = u2) is not null, 'visto';
  perform pg_temp.como(u1);
  perform marcar_teste_plus_visto();
  assert (select teste_plus_visto_em from piloto where id = u1) is null, 'quem não ganhou não marca';

  -- Perto do fim: um aviso só
  update piloto set plano_ate = now() + interval '2 days', teste_plus_ate = now() + interval '2 days' where id = u2;
  perform vigiar_planos();
  perform vigiar_planos();
  assert (select count(*) from notificacao where usuario_id = u2 and tipo = 'plano' and texto like 'Seu teste grátis do Piloto Plus acaba em%') = 1,
    'aviso perto do fim, uma vez';
  assert (select plano from piloto where id = u2) = 'plus', 'ainda no Plus';

  -- No fim: volta ao Piloto, com o aviso do teste
  update piloto set plano_ate = now() - interval '1 minute', teste_plus_ate = now() - interval '1 minute' where id = u2;
  perform vigiar_planos();
  select * into p from piloto where id = u2;
  assert p.plano = 'piloto' and p.plano_ate is null, 'voltou ao Piloto';
  assert p.teste_plus_ate is not null, 'continua marcado: não ganha de novo';
  assert exists (select 1 from notificacao where usuario_id = u2 and tipo = 'plano' and texto like 'Seu teste grátis do Piloto Plus acabou%'),
    'aviso do fim do teste';

  raise exception 'OK: teste plus passou';
end $$;
