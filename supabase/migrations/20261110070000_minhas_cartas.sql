-- Minhas cartas (pedido do Vitor em 10/11; seção 73.12 da especificação).
--
-- O piloto escolhe, no Editar perfil, qual das cartas que ele tem vai usar. Até aqui, com a loja
-- fechada (modulo_loja = 0), ninguém além do administrador via ou usava um item. Agora:
-- * o que o piloto TEM aparece na carta para todos e pode ser escolhido, com a loja aberta ou não
--   (é como chegam os prêmios, como a carta Vice City do evento VICE CITY BABY);
-- * o catálogo mostra ao piloto os itens que ele tem, mesmo desligados;
-- * a loja fechada continua só impedindo de ver o resto e de comprar.

create or replace function carta_visual(p_piloto uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'layout', (select p.carta_layout from loja_posse o
               where o.piloto_id = p.id and o.item_id = p.carta_layout),
    'animacao', (select p.carta_animacao from loja_posse o
                 where o.piloto_id = p.id and o.item_id = p.carta_animacao))
  from piloto p where p.id = p_piloto
$$;

create or replace function usar_item_carta(p_tipo text, p_item text) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_usuario uuid := usuario_atual();
begin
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

revoke execute on function carta_visual(uuid) from public, anon;
grant  execute on function carta_visual(uuid) to authenticated;
revoke execute on function usar_item_carta(text, text) from public, anon;
grant  execute on function usar_item_carta(text, text) to authenticated;

drop policy leitura on loja_item;
create policy leitura on loja_item for select to authenticated
  using (eh_administrador() or (ativo and ve_loja())
         or exists (select 1 from loja_posse o where o.item_id = loja_item.id and o.piloto_id = auth.uid()));
