-- Comissário invalida o lobby (seção 20.4b, 19/10).
--
-- Para a corrida que não aconteceu e ficou sem resultado: o comissário cancela o lobby
-- direto do painel, sem esperar os 7 dias do cancelamento automático. Ninguém é afetado:
-- sem resultado não há corrida, PI, DNS nem falta (tudo isso só nasce na publicação).
--
-- 1. origem_cancelamento ganha 'comissario'.
-- 2. invalidar_lobby(p_lobby, p_motivo): só comissário; só depois do início, com o lobby
--    ainda sem resultado (estado agendado, não encerrado). Avisa o grid e o host.
-- 3. O registro dos lobbies (seção 45) anota "pelo comissário" com o motivo.

alter type origem_cancelamento add value if not exists 'comissario';

-- ---------------------------------------------------------------------------
-- 2. A função
-- ---------------------------------------------------------------------------

create or replace function invalidar_lobby(p_lobby uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
declare
  l        lobby;
  v_motivo text := nullif(btrim(coalesce(p_motivo, '')), '');
begin
  if not eh_supervisor() then
    raise exception 'Só um comissário pode invalidar um lobby.';
  end if;
  if v_motivo is null then
    raise exception 'Escreva o motivo da invalidação.';
  end if;

  select * into l from lobby where id = p_lobby for update;
  if not found then
    raise exception 'Lobby não encontrado.';
  end if;
  if l.estado <> 'agendado' or l.encerrado_em is not null then
    raise exception 'Só dá para invalidar um lobby que ainda está sem resultado.';
  end if;
  if now() < l.horario_largada then
    raise exception 'Antes do início, quem cancela o lobby é o host.';
  end if;

  -- O motivo vai para o registro dos lobbies pelo gatilho (lido nesta transação).
  perform set_config('racing.motivo_invalidacao', v_motivo, true);
  update lobby set estado = 'cancelado', cancelado_por = 'comissario', cancelado_em = now()
  where id = p_lobby;

  perform notificar_lobby(p_lobby, array['grid']::situacao_inscricao[], 'lobby_cancelado',
    format('"%s" foi invalidado pelo comissário: %s. Ninguém perdeu PI.', l.nome, v_motivo), usuario_atual());
  if l.host_id <> usuario_atual() then
    perform notificar(l.host_id, 'lobby_cancelado', l.id,
      format('"%s" foi invalidado pelo comissário: %s. Ninguém perdeu PI.', l.nome, v_motivo));
  end if;
end
$$;

revoke execute on function invalidar_lobby(uuid, text) from public, anon;
grant  execute on function invalidar_lobby(uuid, text) to authenticated;

-- ---------------------------------------------------------------------------
-- 3. Registro dos lobbies: "pelo comissário (motivo)"
-- ---------------------------------------------------------------------------

create or replace function registrar_lobby_mudou() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' then
    perform registrar_lobby(new.id, new.nome, 'lobby_criado', new.host_id,
      format('%s; %s; largada %s; %s vagas', new.tipo, new.pista, registro_hora(new.horario_largada), new.vagas));
    return null;
  end if;

  if new.horario_largada is distinct from old.horario_largada then
    perform registrar_lobby(new.id, new.nome, 'adiado', null,
      format('largada de %s para %s', registro_hora(old.horario_largada), registro_hora(new.horario_largada)));
  end if;
  if new.host_id is distinct from old.host_id then
    perform registrar_lobby(new.id, new.nome, 'host_trocado', new.host_id,
      format('antes: %s', coalesce((select psn_id from piloto where id = old.host_id), '?')));
  end if;
  if new.estado = 'cancelado' and old.estado <> 'cancelado' then
    perform registrar_lobby(new.id, new.nome, 'cancelado', null,
      case new.cancelado_por::text
        when 'host' then 'pelo host'
        when 'comissario' then format('invalidado pelo comissário: %s',
          coalesce(nullif(current_setting('racing.motivo_invalidacao', true), ''), 'sem motivo'))
        else 'pelo sistema' end);
  end if;
  return null;
end
$$;

revoke execute on function registrar_lobby_mudou() from public, anon, authenticated;
