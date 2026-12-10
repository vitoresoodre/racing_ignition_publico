-- Racing Ignition — trocar o código da sala depois que a corrida começou (19/10, pedido do Vitor)
--
-- Antes só até a largada (travar_lobby_aberto). Se a sala cai no GT7 e o host abre outra, ele
-- (ou, em lobby do paddock, quem tem a permissão "sala") troca o código enquanto o lobby não
-- terminou: sem resultado publicado, sem estar encerrado e sem estar cancelado. O grid recebe o aviso.
-- Antes da largada continua igual à versão de 20260930000000.

create or replace function definir_codigo_sala(p_lobby uuid, p_codigo text) returns void
language plpgsql security definer set search_path = public as $$
declare
  l        lobby;
  v_codigo text := nullif(trim(p_codigo), '');
  v_antigo text;
  v_correndo boolean;
begin
  select * into l from lobby where id = p_lobby for update;
  if not found then
    raise exception 'Lobby não encontrado.';
  end if;
  if l.estado <> 'agendado' or l.encerrado_em is not null then
    raise exception 'Este lobby já está fechado.';
  end if;
  v_correndo := now() >= l.horario_largada;

  perform exigir_host(l, 'sala');
  if v_codigo is null then
    raise exception 'Informe o código da sala.';
  end if;

  select codigo into v_antigo from lobby_codigo where lobby_id = p_lobby;

  insert into lobby_codigo (lobby_id, codigo) values (p_lobby, v_codigo)
  on conflict (lobby_id) do update set codigo = excluded.codigo, atualizado_em = now();

  if v_antigo is distinct from v_codigo then
    perform notificar_lobby(p_lobby, array['grid']::situacao_inscricao[], 'codigo_sala',
      case when v_correndo
        then format('O código da sala de "%s" mudou: %s.', l.nome, v_codigo)
        else format('O código da sala de "%s" está disponível.', l.nome) end,
      l.host_id);
  end if;
end
$$;

revoke execute on function definir_codigo_sala(uuid, text) from public, anon;
grant execute on function definir_codigo_sala(uuid, text) to authenticated;
