-- Racing Ignition — aviso de novidade com link (12/10, pedido do Vitor; seção 6.1 da especificação)
--
-- O administrador manda um aviso (sininho e push) para todos os pilotos, ou para um só (para
-- testar antes), com um link para uma tela do site: ex. as insígnias do perfil.
--
-- 1. notificacao.url: para onde o aviso leva (caminho do site, começando com "/").
-- 2. push_reservar: entrega a url para a Edge Function enviar-push (única mudança em relação
--    a 20260929000000_paddock.sql).
-- 3. enviar_novidade(texto, url, piloto): só o administrador; sem piloto, vai para todos.

alter table notificacao add column url text check (url is null or url ~ '^/[^/]');

drop function push_reservar(integer);
create function push_reservar(p_limite integer default 200)
returns table (id bigint, usuario_id uuid, tipo text, lobby_id uuid, paddock_id uuid, texto text, url text)
language plpgsql security definer set search_path = public as $$
begin
  update notificacao n set push_enviado_em = now()
  where n.push_enviado_em is null and n.criada_em <= now() - interval '30 minutes';

  return query
  update notificacao n set push_enviado_em = now()
  where n.id in (
    select x.id from notificacao x
    where x.push_enviado_em is null
    order by x.criada_em
    limit p_limite
    for update skip locked)
  returning n.id, n.usuario_id, n.tipo, n.lobby_id, n.paddock_id, n.texto, n.url;
end
$$;

revoke execute on function push_reservar(integer) from public, anon, authenticated;
grant  execute on function push_reservar(integer) to service_role;

-- Devolve quantos pilotos receberam. Pelo site, só o administrador; direto no banco (sem
-- login), é o próprio dono do projeto.
create function enviar_novidade(p_texto text, p_url text default null, p_piloto uuid default null) returns integer
language plpgsql security definer set search_path = public as $$
declare
  v_texto text := trim(coalesce(p_texto, ''));
  v_url   text := nullif(trim(coalesce(p_url, '')), '');
  v_total integer;
begin
  if auth.uid() is not null and not eh_administrador() then
    raise exception 'Só o administrador envia avisos de novidade.';
  end if;
  if char_length(v_texto) < 5 or char_length(v_texto) > 240 then
    raise exception 'O aviso precisa ter de 5 a 240 caracteres.';
  end if;
  if v_url is not null and v_url !~ '^/[^/]' then
    raise exception 'O link precisa ser um caminho do site, como /perfil.';
  end if;
  if p_piloto is not null and not exists (select 1 from piloto where id = p_piloto and removido_em is null) then
    raise exception 'Piloto não encontrado.';
  end if;

  insert into notificacao (usuario_id, tipo, texto, url)
  select p.id, 'novidade', v_texto, v_url
  from piloto p
  where p.removido_em is null and (p_piloto is null or p.id = p_piloto);
  get diagnostics v_total = row_count;
  return v_total;
end
$$;

revoke execute on function enviar_novidade(text, text, uuid) from public, anon;
grant  execute on function enviar_novidade(text, text, uuid) to authenticated;
