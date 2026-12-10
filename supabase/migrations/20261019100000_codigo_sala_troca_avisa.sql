-- Racing Ignition — toda troca do código da sala avisa o grid (19/10, pedido do Vitor)
--
-- Volta o aviso depois da largada (tirado em 20261019090000). Primeiro código: "está disponível";
-- troca, antes ou depois da largada: "mudou", com o código novo.

create or replace function definir_codigo_sala(p_lobby uuid, p_codigo text) returns void
language plpgsql security definer set search_path = public as $$
declare
  l        lobby;
  v_codigo text := nullif(trim(p_codigo), '');
  v_antigo text;
begin
  select * into l from lobby where id = p_lobby for update;
  if not found then
    raise exception 'Lobby não encontrado.';
  end if;
  if l.estado <> 'agendado' or l.encerrado_em is not null then
    raise exception 'Este lobby já está fechado.';
  end if;

  perform exigir_host(l, 'sala');
  if v_codigo is null then
    raise exception 'Informe o código da sala.';
  end if;

  select codigo into v_antigo from lobby_codigo where lobby_id = p_lobby;

  insert into lobby_codigo (lobby_id, codigo) values (p_lobby, v_codigo)
  on conflict (lobby_id) do update set codigo = excluded.codigo, atualizado_em = now();

  if v_antigo is distinct from v_codigo then
    perform notificar_lobby(p_lobby, array['grid']::situacao_inscricao[], 'codigo_sala',
      case when v_antigo is null
        then format('O código da sala de "%s" está disponível.', l.nome)
        else format('O código da sala de "%s" mudou: %s.', l.nome, v_codigo) end,
      l.host_id);
  end if;
end
$$;

revoke execute on function definir_codigo_sala(uuid, text) from public, anon;
grant execute on function definir_codigo_sala(uuid, text) to authenticated;
