-- Lobby de paddock visível para todos (seção 18.7 da especificação, 06/10).
--
-- Antes: só membros (e host, quem esteve no grid e o administrador) viam o lobby de
-- paddock. Agora todos que enxergam o módulo Paddock veem os lobbies de paddock ativo
-- (lista, grid, resultado e perfil sem máscara), mas só os membros entram no grid ou
-- na fila. O código da sala continua só para host, grid e gestores do paddock.
-- Paddock suspenso ou arquivado: volta à regra antiga (membros, host e grid).

create or replace function pode_ver_lobby_paddock(p_lobby uuid, p_paddock uuid, p_host uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select p_host = auth.uid()
      or eh_membro_ativo(p_paddock)
      or (ve_modulo_paddock() and exists (select 1 from paddock where id = p_paddock and estado = 'ativo'))
      or exists (select 1 from inscricao
                 where lobby_id = p_lobby and piloto_id = auth.uid() and situacao = 'grid')
$$;

-- Quem vê o lobby mas não é membro recebe um aviso claro ao tentar entrar.
create or replace function exigir_membro_paddock() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  v_paddock uuid;
  v_sigla   text;
begin
  if new.situacao in ('grid', 'fila') and (tg_op = 'INSERT' or old.situacao not in ('grid', 'fila')) then
    select paddock_id into v_paddock from lobby where id = new.lobby_id;
    if v_paddock is not null
       and not exists (select 1 from paddock_membro m join paddock p on p.id = m.paddock_id
                       where m.paddock_id = v_paddock and m.piloto_id = new.piloto_id and p.estado = 'ativo')
       and not exists (select 1 from piloto where id = new.piloto_id and papel = 'administrador') then
      select sigla into v_sigla from paddock where id = v_paddock;
      raise exception 'Só membros do paddock % entram neste lobby.', v_sigla;
    end if;
  end if;
  return new;
end
$$;

-- As duas funções já existem: os revoke/grant de 20260929000000_paddock.sql continuam valendo.
revoke execute on function pode_ver_lobby_paddock(uuid, uuid, uuid) from public, anon;
grant  execute on function pode_ver_lobby_paddock(uuid, uuid, uuid) to authenticated;
revoke execute on function exigir_membro_paddock() from public, anon, authenticated;
