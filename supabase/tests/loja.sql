-- Teste da Loja da carta (especificação, seção 73).
--
-- Uso: npx supabase db query --remote --yes -f supabase/tests/loja.sql
-- Sucesso = "OK: loja passou" (o erro final desfaz os dados de teste).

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

create function pg_temp.ve(p uuid, p_sql text) returns bigint language plpgsql as $$
declare
  n bigint;
begin
  perform pg_temp.como(p);
  execute 'set local role authenticated';
  execute format('select count(*) from (%s) x', p_sql) into n;
  execute 'reset role';
  return n;
end $$;

update parametros set valor = 0 where chave in ('modulo_teste_plus', 'modulo_planos', 'modulo_avaliacao');

do $$
declare
  u   uuid[] := array[]::uuid[];   -- u1 administrador, u2 e u3 pilotos
  c1  uuid;
  e   text;
  v   jsonb;
begin
  for i in 1..3 loop
    u := u || gen_random_uuid();
    insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (u[i], format('loja%s@racing-ignition.test', i),
            jsonb_build_object('aceite_termos', true, 'psn_id', format('LojaTeste_%s', i), 'nome_gt7', format('Loja %s', i)),
            'authenticated', 'authenticated');
  end loop;
  update piloto set papel = 'administrador' where id = u[1];
  update parametros set valor = 0 where chave = 'modulo_loja';
  -- Os itens começam desligados; o teste não depende do que a produção ligou.
  update loja_item set ativo = false where true;

  -- ===== 1. Loja fechada: só o administrador =====
  assert pg_temp.ve(u[2], 'select 1 from loja_item') = 0, 'piloto não vê o catálogo com a loja fechada';
  assert pg_temp.ve(u[1], 'select 1 from loja_item') >= 4, 'administrador vê o catálogo';
  perform pg_temp.como(u[2]);
  e := pg_temp.erro_de(format('select usar_item_carta(%L, %L)', 'layout', 'neon_noturno'));
  assert e like '%não tem este item%', 'loja fechada, sem o item: ' || e;

  -- ===== 2. Aberta: só os itens ligados =====
  update parametros set valor = 1 where chave = 'modulo_loja';
  assert pg_temp.ve(u[2], 'select 1 from loja_item') = 0, 'nada ligado, nada à venda';
  perform pg_temp.como(u[2]);
  e := pg_temp.erro_de(format('select loja_salvar_item(%L, %L, %L, 4.9, true, 1)', 'neon_noturno', 'Neon Noturno', ''));
  assert e like '%Só o administrador%', 'piloto não muda a loja: ' || e;
  perform pg_temp.como(u[1]);
  e := pg_temp.erro_de(format('select loja_salvar_item(%L, %L, %L, 0.5, true, 1)', 'neon_noturno', 'Neon Noturno', ''));
  assert e like '%R$ 1,00%', 'preço mínimo: ' || e;
  perform loja_salvar_item('neon_noturno', 'Neon Noturno', 'Azul e magenta', 5.9, true, 1);
  assert pg_temp.ve(u[2], 'select 1 from loja_item') = 1, 'item ligado aparece';
  assert (select preco from loja_item where id = 'neon_noturno') = 5.90, 'preço salvo';

  -- ===== 3. Compra paga: o item entra (uma vez só) =====
  insert into loja_compra (piloto_id, item_id, meio, ambiente, valor) values (u[2], 'neon_noturno', 'pix', 'teste', 5.9)
  returning id into c1;
  e := pg_temp.erro_de(format('insert into loja_compra (piloto_id, item_id, meio, ambiente, valor) values (%L, %L, %L, %L, 1)',
        u[2], 'faiscas', 'pix', 'teste'));
  assert e like '%loja_compra_um_pedido%', 'um pedido em aberto por piloto: ' || e;
  perform pg_temp.como(u[2]);
  execute 'set local role authenticated';
  e := pg_temp.erro_de(format('select loja_compra_atualizar(%L, %L)', c1, 'paga'));
  execute 'reset role';
  assert e like '%permission denied%', 'o site não marca a compra como paga: ' || e;
  perform loja_compra_atualizar(c1, 'paga');
  perform loja_compra_atualizar(c1, 'paga');
  assert (select count(*) from loja_posse where piloto_id = u[2] and item_id = 'neon_noturno' and compra_id = c1) = 1, 'item na conta';
  assert (select count(*) from notificacao where usuario_id = u[2] and tipo = 'loja') = 1, 'um aviso só';
  assert (select paga_em is not null from loja_compra where id = c1), 'paga_em gravado';

  -- ===== 4. Usar na carta: todos veem =====
  perform pg_temp.como(u[2]);
  e := pg_temp.erro_de(format('select usar_item_carta(%L, %L)', 'animacao', 'neon_noturno'));
  assert e like '%não tem este item%', 'layout não vira animação: ' || e;
  e := pg_temp.erro_de(format('select usar_item_carta(%L, %L)', 'animacao', 'faiscas'));
  assert e like '%não tem este item%', 'sem o item, não usa: ' || e;
  perform usar_item_carta('layout', 'neon_noturno');
  perform pg_temp.como(u[3]);
  v := carta_visual(u[2]);
  assert v ->> 'layout' = 'neon_noturno' and v ->> 'animacao' is null, 'outro piloto vê o layout: ' || v::text;
  assert pg_temp.ve(u[3], format('select 1 from loja_posse where piloto_id = %L', u[2])) = 0, 'não vê os itens dos outros';
  assert pg_temp.ve(u[3], format('select 1 from loja_compra where piloto_id = %L', u[2])) = 0, 'não vê as compras dos outros';
  assert pg_temp.ve(u[2], format('select 1 from loja_compra where piloto_id = %L', u[2])) = 1, 'vê as próprias compras';

  -- ===== 5. Estorno: o item sai da conta e da carta =====
  perform loja_compra_atualizar(c1, 'estornada');
  assert not exists (select 1 from loja_posse where piloto_id = u[2] and item_id = 'neon_noturno'), 'estorno tira o item';
  assert (select carta_layout is null from piloto where id = u[2]), 'estorno tira da carta';
  perform pg_temp.como(u[3]);
  assert carta_visual(u[2]) ->> 'layout' is null, 'carta volta ao material';

  -- ===== 6. Presente do administrador =====
  perform pg_temp.como(u[2]);
  e := pg_temp.erro_de(format('select loja_dar_item(%L, %L)', u[3], 'faiscas'));
  assert e like '%Só o administrador%', 'piloto não dá item: ' || e;
  perform pg_temp.como(u[1]);
  perform loja_dar_item(u[3], 'faiscas');
  e := pg_temp.erro_de(format('select loja_dar_item(%L, %L)', u[3], 'faiscas'));
  assert e like '%já tem%', 'presente repetido: ' || e;
  assert exists (select 1 from notificacao where usuario_id = u[3] and tipo = 'loja' and texto like '%ganhou%'), 'presente avisa';
  perform pg_temp.como(u[3]);
  perform usar_item_carta('animacao', 'faiscas');
  perform pg_temp.como(u[2]);
  assert carta_visual(u[3]) ->> 'animacao' = 'faiscas', 'animação na carta';

  -- Loja fechada de novo (seção 73.12): o que o piloto tem continua na carta e na escolha
  update parametros set valor = 0 where chave = 'modulo_loja';
  update loja_item set ativo = false where true;
  perform pg_temp.como(u[2]);
  assert carta_visual(u[3]) ->> 'animacao' = 'faiscas', 'loja fechada: todos veem o item que o piloto tem';
  assert pg_temp.ve(u[2], 'select 1 from loja_item') = 0, 'loja fechada: o catálogo some para quem não tem';
  assert pg_temp.ve(u[3], 'select 1 from loja_item') = 1, 'loja fechada: o piloto vê o item que tem';
  perform pg_temp.como(u[3]);
  perform usar_item_carta('animacao', null);
  assert carta_visual(u[3]) ->> 'animacao' is null, 'loja fechada: tira da carta';
  perform usar_item_carta('animacao', 'faiscas');
  assert carta_visual(u[3]) ->> 'animacao' = 'faiscas', 'loja fechada: escolhe de novo';
  perform pg_temp.como(u[1]);
  perform loja_tirar_item(u[3], 'faiscas');
  assert (select carta_animacao is null from piloto where id = u[3]), 'tirar também tira da carta';

  raise exception 'OK: loja passou (dados de teste desfeitos)';
end $$;
