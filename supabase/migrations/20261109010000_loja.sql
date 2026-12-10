-- Racing Ignition — Loja da carta (etapa 1; pedido do Vitor em 09/11; seção 73 da especificação)
--
-- Itens para a Carta do Piloto: layouts (o visual da carta, no lugar do material do plano) e
-- animações (um efeito por cima da carta). Compra avulsa pelo Mercado Pago (Pix ou cartão,
-- pagamento único): o item fica do piloto para sempre, mesmo se mudar de plano. Todos veem o
-- layout e a animação na carta do perfil e na imagem de compartilhar.
--
-- - O visual de cada item está no código (`src/lib/loja.ts`, `src/estilo.css`); o banco guarda o
--   catálogo (nome, preço, ligado ou não). O administrador liga, desliga e muda o preço em
--   /admin/loja e pode dar ou tirar um item de um piloto.
-- - Liberação: `modulo_loja` (0 só o administrador, 1 todos). Com 0, a carta só mostra o item
--   comprado para o administrador.
-- - Estorno ou contestação da compra: o item sai da conta (e da carta).

insert into parametros (chave, valor, descricao) values
  ('modulo_loja', 0, 'Loja da carta (seção 73): 0 só o administrador, 1 todos')
on conflict (chave) do nothing;

-- ---------------------------------------------------------------------------
-- 1. Tabelas
-- ---------------------------------------------------------------------------

create table loja_item (
  id        text primary key check (id ~ '^[a-z0-9_]{3,40}$'),
  tipo      text not null check (tipo in ('layout', 'animacao')),
  nome      text not null check (char_length(nome) between 3 and 40),
  descricao text not null default '' check (char_length(descricao) <= 200),
  preco     numeric(8,2) not null check (preco >= 1),
  ativo     boolean not null default false,
  ordem     smallint not null default 0,
  criado_em timestamptz not null default now()
);

create table loja_compra (
  id            uuid primary key default gen_random_uuid(),
  piloto_id     uuid not null references piloto (id) on delete cascade,
  item_id       text not null references loja_item (id),
  meio          text not null check (meio in ('pix', 'cartao')),
  ambiente      text not null check (ambiente in ('teste', 'producao')),
  valor         numeric(8,2) not null,
  status        text not null default 'pendente'
                check (status in ('pendente', 'paga', 'expirada', 'recusada', 'estornada')),
  mp_id         text unique,
  criada_em     timestamptz not null default now(),
  paga_em       timestamptz,
  atualizada_em timestamptz not null default now()
);
-- Um pedido em aberto por piloto (como nos planos).
create unique index loja_compra_um_pedido on loja_compra (piloto_id) where status = 'pendente';
create index loja_compra_piloto on loja_compra (piloto_id, criada_em desc);

create table loja_posse (
  piloto_id uuid not null references piloto (id) on delete cascade,
  item_id   text not null references loja_item (id),
  origem    text not null check (origem in ('compra', 'presente')),
  compra_id uuid references loja_compra (id),
  dado_por  uuid references piloto (id) on delete set null,
  obtido_em timestamptz not null default now(),
  primary key (piloto_id, item_id)
);

-- O que o piloto usa na carta (null = nada; o layout cai no material do plano).
alter table piloto
  add column carta_layout   text references loja_item (id) on delete set null,
  add column carta_animacao text references loja_item (id) on delete set null;

alter table loja_item   enable row level security;
alter table loja_compra enable row level security;
alter table loja_posse  enable row level security;

create function ve_loja() returns boolean
language sql stable security definer set search_path = public as $$
  select eh_administrador() or coalesce(param('modulo_loja'), 0) >= 1
$$;

-- Catálogo: o que está ligado, para quem vê a loja; o administrador vê tudo.
create policy leitura on loja_item for select to authenticated
  using (eh_administrador() or (ativo and ve_loja()));
-- Compras e itens: só os do próprio piloto (o administrador vê todos).
create policy leitura on loja_compra for select to authenticated
  using (piloto_id = auth.uid() or eh_administrador());
create policy leitura on loja_posse for select to authenticated
  using (piloto_id = auth.uid() or eh_administrador());

grant select on loja_item, loja_compra, loja_posse to authenticated;
grant select, insert, update, delete on loja_item, loja_compra, loja_posse to service_role;

-- Os primeiros itens (desligados até o administrador ligar).
insert into loja_item (id, tipo, nome, descricao, preco, ordem) values
  ('neon_noturno',  'layout',   'Neon Noturno',      'Fundo azul da madrugada com moldura neon em ciano e magenta.', 4.90, 1),
  ('fibra_carbono', 'layout',   'Fibra de Carbono',  'Trama de carbono com detalhes vermelhos de corrida.',          4.90, 2),
  ('faiscas',       'animacao', 'Faíscas',           'Faíscas laranja subindo pela carta.',                          6.90, 3),
  ('pulso_ignicao', 'animacao', 'Pulso de Ignição',  'Um brilho que corre a moldura da carta, sem parar.',           6.90, 4);

-- ---------------------------------------------------------------------------
-- 2. Na carta
-- ---------------------------------------------------------------------------

-- Layout e animação que a carta do piloto mostra (só os que ele ainda tem; com a loja fechada,
-- só para o administrador ver).
create function carta_visual(p_piloto uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select case when ve_loja() then jsonb_build_object(
    'layout', (select p.carta_layout from loja_posse o
               where o.piloto_id = p.id and o.item_id = p.carta_layout),
    'animacao', (select p.carta_animacao from loja_posse o
                 where o.piloto_id = p.id and o.item_id = p.carta_animacao))
  else jsonb_build_object('layout', null, 'animacao', null) end
  from piloto p where p.id = p_piloto
$$;

-- Escolher o que usar: p_item null tira (p_tipo diz qual).
create function usar_item_carta(p_tipo text, p_item text) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_usuario uuid := usuario_atual();
begin
  if not ve_loja() then
    raise exception 'A loja ainda não está liberada.';
  end if;
  if p_tipo not in ('layout', 'animacao') then
    raise exception 'Tipo inválido.';
  end if;
  if p_item is not null and not exists (
       select 1 from loja_posse o join loja_item i on i.id = o.item_id
       where o.piloto_id = v_usuario and o.item_id = p_item and i.tipo = p_tipo) then
    raise exception 'Você não tem este item.';
  end if;
  if p_tipo = 'layout' then
    update piloto set carta_layout = p_item where id = v_usuario;
  else
    update piloto set carta_animacao = p_item where id = v_usuario;
  end if;
end
$$;

-- Tira o item da conta e da carta (estorno ou o administrador).
create function loja_tirar_posse(p_piloto uuid, p_item text) returns void
language plpgsql security definer set search_path = public as $$
begin
  delete from loja_posse where piloto_id = p_piloto and item_id = p_item;
  update piloto set carta_layout = null where id = p_piloto and carta_layout = p_item;
  update piloto set carta_animacao = null where id = p_piloto and carta_animacao = p_item;
end
$$;

-- ---------------------------------------------------------------------------
-- 3. Compra (chamadas pela Edge Function `loja` e pelo `mp-webhook`, com a chave de serviço)
-- ---------------------------------------------------------------------------

-- Novo estado da compra, vindo do Mercado Pago. Paga: o item entra na conta (uma vez só).
-- Estornada depois de paga: o item sai.
create function loja_compra_atualizar(p_compra uuid, p_status text) returns void
language plpgsql security definer set search_path = public as $$
declare
  c    loja_compra;
  v_nome text;
begin
  select * into c from loja_compra where id = p_compra for update;
  if not found or c.status = p_status then
    return;
  end if;
  if p_status not in ('pendente', 'paga', 'expirada', 'recusada', 'estornada') then
    raise exception 'Estado inválido.';
  end if;
  update loja_compra set status = p_status, atualizada_em = now(),
    paga_em = case when p_status = 'paga' then coalesce(paga_em, now()) else paga_em end
  where id = c.id;
  select nome into v_nome from loja_item where id = c.item_id;

  if p_status = 'paga' then
    insert into loja_posse (piloto_id, item_id, origem, compra_id)
    values (c.piloto_id, c.item_id, 'compra', c.id)
    on conflict (piloto_id, item_id) do nothing;
    insert into notificacao (usuario_id, tipo, texto, url)
    values (c.piloto_id, 'loja', format('🛒 Compra confirmada: "%s" já é seu. Escolha usar na sua carta.', v_nome), '/loja');
  elsif p_status = 'estornada' and c.status = 'paga' then
    if exists (select 1 from loja_posse where piloto_id = c.piloto_id and item_id = c.item_id and compra_id = c.id) then
      perform loja_tirar_posse(c.piloto_id, c.item_id);
    end if;
  end if;
end
$$;

-- ---------------------------------------------------------------------------
-- 4. Administrador
-- ---------------------------------------------------------------------------

create function loja_salvar_item(p_item text, p_nome text, p_descricao text, p_preco numeric, p_ativo boolean, p_ordem integer)
returns void
language plpgsql security definer set search_path = public as $$
begin
  if not eh_administrador() then
    raise exception 'Só o administrador muda a loja.';
  end if;
  if char_length(btrim(coalesce(p_nome, ''))) not between 3 and 40 then
    raise exception 'O nome precisa ter de 3 a 40 caracteres.';
  end if;
  if p_preco is null or p_preco < 1 or p_preco > 999 then
    raise exception 'Preço de R$ 1,00 a R$ 999,00.';
  end if;
  update loja_item set nome = btrim(p_nome), descricao = left(btrim(coalesce(p_descricao, '')), 200),
    preco = round(p_preco, 2), ativo = coalesce(p_ativo, false), ordem = coalesce(p_ordem, ordem)
  where id = p_item;
  if not found then
    raise exception 'Item não encontrado.';
  end if;
end
$$;

-- Dar um item de presente (ex.: prêmio, compensação). Avisa o piloto.
create function loja_dar_item(p_piloto uuid, p_item text) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_nome text;
begin
  if not eh_administrador() then
    raise exception 'Só o administrador dá itens.';
  end if;
  select nome into v_nome from loja_item where id = p_item;
  if v_nome is null then
    raise exception 'Item não encontrado.';
  end if;
  if not exists (select 1 from piloto where id = p_piloto) then
    raise exception 'Piloto não encontrado.';
  end if;
  insert into loja_posse (piloto_id, item_id, origem, dado_por)
  values (p_piloto, p_item, 'presente', usuario_atual());
  if ve_loja_de(p_piloto) then
    insert into notificacao (usuario_id, tipo, texto, url)
    values (p_piloto, 'loja', format('🎁 Você ganhou "%s" para a sua carta. Escolha usar na loja.', v_nome), '/loja');
  end if;
exception when unique_violation then
  raise exception 'Este piloto já tem este item.';
end
$$;

-- Quem vê a loja (o piloto do aviso, não quem está logado).
create function ve_loja_de(p_piloto uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce(param('modulo_loja'), 0) >= 1
      or exists (select 1 from piloto where id = p_piloto and papel = 'administrador')
$$;

create function loja_tirar_item(p_piloto uuid, p_item text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not eh_administrador() then
    raise exception 'Só o administrador tira itens.';
  end if;
  perform loja_tirar_posse(p_piloto, p_item);
end
$$;

-- ---------------------------------------------------------------------------
-- 5. Permissões (uma a uma)
-- ---------------------------------------------------------------------------

revoke execute on function ve_loja()                                   from public, anon;
grant  execute on function ve_loja()                                   to authenticated;
revoke execute on function ve_loja_de(uuid)                            from public, anon, authenticated;
revoke execute on function carta_visual(uuid)                          from public, anon;
grant  execute on function carta_visual(uuid)                          to authenticated;
revoke execute on function usar_item_carta(text, text)                 from public, anon;
grant  execute on function usar_item_carta(text, text)                 to authenticated;
revoke execute on function loja_tirar_posse(uuid, text)                from public, anon, authenticated;
revoke execute on function loja_compra_atualizar(uuid, text)           from public, anon, authenticated;
grant  execute on function loja_compra_atualizar(uuid, text)           to service_role;
revoke execute on function loja_salvar_item(text, text, text, numeric, boolean, integer) from public, anon;
grant  execute on function loja_salvar_item(text, text, text, numeric, boolean, integer) to authenticated;
revoke execute on function loja_dar_item(uuid, text)                   from public, anon;
grant  execute on function loja_dar_item(uuid, text)                   to authenticated;
revoke execute on function loja_tirar_item(uuid, text)                 from public, anon;
grant  execute on function loja_tirar_item(uuid, text)                 to authenticated;
