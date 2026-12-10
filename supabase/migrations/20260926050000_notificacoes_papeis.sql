-- Racing Ignition — sininho (marcar como lida) e escolha de supervisores

-- Marca como lidas as notificações do usuário (todas, ou só as informadas).
create function marcar_notificacoes_lidas(p_ids bigint[] default null) returns void
language sql security definer set search_path = public as $$
  update notificacao set lida_em = now()
  where usuario_id = usuario_atual()
    and lida_em is null
    and (p_ids is null or id = any (p_ids))
$$;

-- Administrador escolhe supervisores, um a um (especificação, seção 3).
-- Não cria nem remove administradores: isso é feito direto no banco.
create function definir_supervisor(p_piloto uuid, p_supervisor boolean) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_papel papel_usuario;
begin
  if not exists (select 1 from piloto where id = usuario_atual() and papel = 'administrador') then
    raise exception 'Só administradores podem escolher supervisores.';
  end if;

  select papel into v_papel from piloto where id = p_piloto for update;
  if not found then
    raise exception 'Piloto não encontrado.';
  end if;
  if v_papel = 'administrador' then
    raise exception 'Administradores já têm todas as permissões de supervisor.';
  end if;

  update piloto
  set papel = (case when p_supervisor then 'supervisor' else 'piloto' end)::papel_usuario
  where id = p_piloto;
end
$$;

revoke execute on function marcar_notificacoes_lidas(bigint[]) from public, anon, authenticated;
revoke execute on function definir_supervisor(uuid, boolean)   from public, anon, authenticated;
grant  execute on function marcar_notificacoes_lidas(bigint[]) to authenticated;
grant  execute on function definir_supervisor(uuid, boolean)   to authenticated;
