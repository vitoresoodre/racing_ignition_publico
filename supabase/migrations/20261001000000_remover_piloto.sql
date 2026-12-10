-- Racing Ignition — host remove piloto do lobby (especificação, seção 5)
--
-- O host (e, em lobby de paddock, quem tem a permissão "gerenciar_lobby"; o
-- administrador sempre) tira um piloto do grid ou da fila até o início do lobby,
-- mesmo com a presença confirmada. Sem penalidade: não gera DNS. A vaga vai
-- para o 1º da fila, o piloto é avisado e não pode voltar sozinho a esse lobby.

alter table inscricao add column removido_pelo_host boolean not null default false;

create function remover_piloto_lobby(p_lobby uuid, p_piloto uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  l lobby := travar_lobby_aberto(p_lobby);
  i inscricao;
begin
  if not eh_administrador() then
    perform exigir_host(l, 'gerenciar_lobby');
  end if;
  if p_piloto = l.host_id then
    raise exception 'O host não pode ser removido do próprio lobby.';
  end if;

  select * into i from inscricao
  where lobby_id = p_lobby and piloto_id = p_piloto and situacao in ('grid', 'fila');
  if not found then
    raise exception 'Este piloto não está no lobby.';
  end if;

  update inscricao set
    situacao               = 'removido',
    saiu_em                = now(),
    removido_pelo_host     = true,
    presenca_confirmada_em = null,
    confirmado_por         = null
  where id = i.id;

  perform notificar(p_piloto, 'removido_do_lobby', p_lobby,
    case when usuario_atual() = l.host_id
      then format('Você foi removido de "%s" pelo host.', l.nome)
      else format('Você foi removido de "%s" pela organização.', l.nome) end);

  if i.situacao = 'grid' then
    perform promover_fila(p_lobby);
  end if;
end
$$;

-- Quem foi removido pelo host não volta sozinho (entrar_lobby).
create function barrar_removido_pelo_host() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if old.removido_pelo_host and new.situacao in ('grid', 'fila')
     and new.piloto_id = auth.uid() then
    raise exception 'O host removeu você deste lobby.';
  end if;
  return new;
end
$$;

create trigger barrar_removido_pelo_host
  before update of situacao on inscricao
  for each row execute function barrar_removido_pelo_host();

revoke execute on function remover_piloto_lobby(uuid, uuid) from public, anon;
grant  execute on function remover_piloto_lobby(uuid, uuid) to authenticated;
revoke execute on function barrar_removido_pelo_host()      from public, anon, authenticated;
