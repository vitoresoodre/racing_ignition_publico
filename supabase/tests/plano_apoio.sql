-- Teste do plano pelo apoio ao paddock (especificação, seção 29.9).
--
-- Uso: npx supabase db query --linked -f supabase/tests/plano_apoio.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: plano apoio passou".

create function pg_temp.como(p uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true);
end $$;

update parametros set valor = 0 where chave in ('modulo_teste_plus', 'modulo_planos', 'modulo_avaliacao');

do $$
declare
  u   uuid[] := array[]::uuid[];
  pad uuid;
  p   piloto;
begin
  -- u1 líder, u2..u4 membros, u5 administrador
  for n in 1..5 loop
    u := u || gen_random_uuid();
    insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (u[n], format('planoapoio%s@racing-ignition.test', n),
            jsonb_build_object('aceite_termos', true, 'psn_id', format('PlanoApoio_%s', n), 'nome_gt7', format('Apoio %s', n)),
            'authenticated', 'authenticated');
  end loop;
  update parametros set valor = 2 where chave = 'modulo_paddock';
  update piloto set papel = 'administrador' where id = u[5];
  perform pg_temp.como(u[5]);
  perform definir_plano(u[1], 'lider');

  insert into paddock (nome, sigla, lider_id, modo_entrada) values ('Paddock Plano Apoio', 'PPA', u[1], 'aberto') returning id into pad;
  insert into paddock_membro (paddock_id, piloto_id, papel) values (pad, u[1], 'lider');
  insert into paddock_membro (paddock_id, piloto_id) values (pad, u[2]), (pad, u[3]), (pad, u[4]);
  perform pg_temp.como(u[1]);
  perform definir_apoiador(pad, u[2], true);
  assert (select plano from piloto where id = u[2]) = 'piloto', 'paddock sem plano de apoio não dá plano';

  -- 1. O paddock passa a dar o Plus: o apoiador já marcado ganha, sem vencimento
  update paddock set plano_apoiador = 'plus' where id = pad;
  select * into p from piloto where id = u[2];
  assert p.plano = 'plus' and p.plano_ate is null and p.plano_apoio_paddock = pad, 'apoiador ganhou o Plus';
  assert (select plano from piloto where id = u[3]) = 'piloto', 'membro comum não ganha';
  perform pg_temp.como(u[2]);
  assert (select plano from meu_plano_apoio()) = 'plus', 'meu_plano_apoio mostra o Plus';
  assert (select paddock_nome from meu_plano_apoio()) = 'Paddock Plano Apoio', 'e o nome do paddock';
  perform pg_temp.como(u[3]);
  assert not exists (select 1 from meu_plano_apoio()), 'membro comum não tem plano de apoio';

  -- 2. Marcado depois: ganha na hora; desmarcado: volta ao Piloto
  perform pg_temp.como(u[1]);
  perform definir_apoiador(pad, u[3], true);
  assert (select plano from piloto where id = u[3]) = 'plus', 'marcado ganha na hora';
  perform definir_apoiador(pad, u[3], false);
  select * into p from piloto where id = u[3];
  assert p.plano = 'piloto' and p.plano_apoio_paddock is null, 'desmarcado volta ao Piloto';

  -- 3. Plano maior pago (Elite) vale por cima; quando vence, volta ao Plus do apoio
  insert into assinatura (piloto_id, plano, periodo, meio, ambiente, valor, status, valido_ate)
  values (u[2], 'elite', 'mensal', 'pix', 'teste', 10.09, 'paga', now() + interval '30 days');
  perform plano_recalcular(u[2]);
  select * into p from piloto where id = u[2];
  assert p.plano = 'elite' and p.plano_ate is not null and p.plano_apoio_paddock is null, 'Elite pago vale por cima';
  update assinatura set valido_ate = now() - interval '1 minute' where piloto_id = u[2];
  perform plano_recalcular(u[2]);
  select * into p from piloto where id = u[2];
  assert p.plano = 'plus' and p.plano_ate is null and p.plano_apoio_paddock = pad, 'Elite venceu: volta ao Plus do apoio';

  -- 4. Plus pago (ou de presente) com vencimento + apoio: fica o do apoio, sem vencimento
  update piloto set plano = 'plus', plano_ate = now() + interval '5 days', plano_apoio_paddock = null where id = u[4];
  perform pg_temp.como(u[1]);
  perform definir_apoiador(pad, u[4], true);
  select * into p from piloto where id = u[4];
  assert p.plano = 'plus' and p.plano_ate is null and p.plano_apoio_paddock = pad, 'Plus com vencimento vira o do apoio';

  -- 5. Paddock suspenso tira o plano; reativado devolve
  update paddock set estado = 'suspenso', motivo_suspensao = 'teste', suspenso_em = now() where id = pad;
  assert (select plano from piloto where id = u[2]) = 'piloto', 'paddock suspenso tira o plano';
  update paddock set estado = 'ativo', motivo_suspensao = null, suspenso_em = null where id = pad;
  assert (select plano from piloto where id = u[2]) = 'plus', 'paddock reativado devolve o plano';

  -- 6. Sair do paddock tira o plano
  perform pg_temp.como(u[2]);
  perform sair_paddock(pad);
  select * into p from piloto where id = u[2];
  assert p.plano = 'piloto' and p.plano_apoio_paddock is null, 'saiu do paddock: volta ao Piloto';

  -- 7. Plano do administrador (sem vencimento) não é mexido pelo apoio
  perform pg_temp.como(u[5]);
  perform definir_plano(u[3], 'elite');
  perform pg_temp.como(u[1]);
  perform definir_apoiador(pad, u[3], true);
  perform definir_apoiador(pad, u[3], false);
  select * into p from piloto where id = u[3];
  assert p.plano = 'elite' and p.plano_ate is null and p.plano_apoio_paddock is null, 'plano do administrador fica';

  -- 8. Tela da novidade (seção 29.9a): quem vira apoiador de paddock que dá plano recebe; fechar limpa
  update piloto set novidade_apoio_paddock = null where id = u[4];
  perform definir_apoiador(pad, u[4], false);
  perform definir_apoiador(pad, u[4], true);
  assert (select novidade_apoio_paddock from piloto where id = u[4]) = pad, 'virou apoiador: recebe a novidade';
  perform pg_temp.como(u[4]);
  perform marcar_novidade_apoio_vista();
  assert (select novidade_apoio_paddock is null and novidade_apoio_vista_em is not null from piloto where id = u[4]), 'fechou: marcada como vista';

  raise exception 'OK: plano apoio passou';
end $$;
