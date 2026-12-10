-- Lobby secundário pela fila de espera (seção 53, 19/10).
--
-- Quando a fila de um lobby passa de um tanto, um piloto da fila cria um lobby igual
-- (tudo copiado, inclusive o horário; o código da sala não) e vira o host dele. Uma vez
-- só por lobby. Os outros da fila recebem um aviso e, se aceitarem, são movidos: saem da
-- fila do original e entram no secundário (grid, ou a fila dele se já lotou). Quem foi
-- não volta. Todas as regras de host valem (cota por dia, suspensão, paddock, sem código).
--
-- 1. Parâmetros modulo_lobby_secundario (0 = só o administrador; 1 = todos) e
--    lobby_secundario_fila_min (a partir de quantos na fila).
-- 2. lobby.secundario_de: o lobby de origem; único (um secundário por lobby).
-- 3. criar_lobby_secundario(lobby) e ir_para_secundario(lobby).

insert into parametros (chave, valor, descricao) values
  ('modulo_lobby_secundario', 0, 'Lobby secundário pela fila de espera (seção 53): 0 = só o administrador; 1 = todos'),
  ('lobby_secundario_fila_min', 6, 'A partir de quantos pilotos na fila aparece a opção de criar o lobby secundário');

-- ---------------------------------------------------------------------------
-- 2. O vínculo
-- ---------------------------------------------------------------------------

alter table lobby add column secundario_de uuid references lobby (id) on delete set null;
create unique index lobby_secundario_unico on lobby (secundario_de) where secundario_de is not null;

-- ---------------------------------------------------------------------------
-- 3. As funções
-- ---------------------------------------------------------------------------

create function pode_lobby_secundario() returns boolean
language sql stable security definer set search_path = public as $$
  select eh_administrador() or coalesce(param('modulo_lobby_secundario'), 0) >= 1
$$;

-- Um piloto da fila cria o lobby secundário; devolve o id do novo lobby.
create function criar_lobby_secundario(p_lobby uuid) returns uuid
language plpgsql security definer set search_path = public as $$
declare
  v_usuario uuid  := usuario_atual();
  l         lobby := travar_lobby_aberto(p_lobby);
  v_novo    uuid;
  v_fila    integer;
begin
  if not pode_lobby_secundario() then
    raise exception 'O lobby secundário ainda não está liberado.';
  end if;
  if l.secundario_de is not null then
    raise exception 'Este já é um lobby secundário.';
  end if;
  if exists (select 1 from lobby where secundario_de = p_lobby) then
    raise exception 'Este lobby já tem um lobby secundário.';
  end if;
  if exists (select 1 from campeonato_lobby where lobby_id = p_lobby) then
    raise exception 'Etapa de campeonato não tem lobby secundário.';
  end if;
  if not exists (select 1 from inscricao where lobby_id = p_lobby and piloto_id = v_usuario and situacao = 'fila') then
    raise exception 'Só quem está na fila de espera cria o lobby secundário.';
  end if;
  select count(*) into v_fila from inscricao where lobby_id = p_lobby and situacao = 'fila';
  if v_fila < param('lobby_secundario_fila_min') then
    raise exception 'O lobby secundário só pode ser criado com % ou mais pilotos na fila.', param('lobby_secundario_fila_min');
  end if;
  -- Lobby de paddock: a regra de quem cria lobby do paddock continua valendo.
  if l.paddock_id is not null and not pode_no_paddock(l.paddock_id, 'criar_lobby') then
    raise exception 'Só o líder e os moderadores com permissão criam lobbies do paddock.';
  end if;

  -- Sai da fila do original (sem DNS: estava na fila).
  update inscricao set situacao = 'saiu', saiu_em = now()
  where lobby_id = p_lobby and piloto_id = v_usuario;

  -- A cópia. Os gatilhos de sempre conferem a cota por dia e a suspensão.
  insert into lobby (host_id, nome, pista, regiao, tipo, categoria, carro, bop, vagas,
                     configuracoes, horario_largada, horario_original, paddock_id, formato_time, secundario_de)
  values (v_usuario, left(l.nome, 56) || ' · 2', l.pista, l.regiao, l.tipo, l.categoria, l.carro, l.bop, l.vagas,
          l.configuracoes, l.horario_largada, l.horario_largada, l.paddock_id, l.formato_time, p_lobby)
  returning id into v_novo;

  insert into inscricao (lobby_id, piloto_id, situacao, entrou_grid_em)
  values (v_novo, v_usuario, 'grid', now());

  perform registrar_lobby(p_lobby, l.nome, 'secundario_criado', v_usuario,
    format('lobby secundário %s', left(v_novo::text, 8)));

  -- O convite: cada um da fila decide se vai.
  insert into notificacao (usuario_id, tipo, lobby_id, texto)
  select i.piloto_id, 'lobby_secundario', v_novo,
    format('A fila de "%s" ganhou um lobby igual, no mesmo horário, com %s de host. Quer ir? Toque para ser movido.',
      l.nome, (select psn_id from piloto where id = v_usuario))
  from inscricao i where i.lobby_id = p_lobby and i.situacao = 'fila';

  return v_novo;
end
$$;

-- Quem está na fila do original vai para o secundário (grid, ou a fila dele).
create function ir_para_secundario(p_lobby uuid) returns situacao_inscricao
language plpgsql security definer set search_path = public as $$
declare
  v_usuario uuid := usuario_atual();
  l         lobby := travar_lobby_aberto(p_lobby);
  v_sec     lobby;
begin
  select * into v_sec from lobby where secundario_de = p_lobby;
  if not found or v_sec.estado <> 'agendado' or now() >= v_sec.horario_largada then
    raise exception 'O lobby secundário não está mais aberto.';
  end if;
  if not exists (select 1 from inscricao where lobby_id = p_lobby and piloto_id = v_usuario and situacao = 'fila') then
    raise exception 'Só quem está na fila de espera vai para o lobby secundário.';
  end if;

  update inscricao set situacao = 'saiu', saiu_em = now()
  where lobby_id = p_lobby and piloto_id = v_usuario;
  perform registrar_lobby(p_lobby, l.nome, 'foi_para_secundario', v_usuario, null);

  return entrar_lobby(v_sec.id);
end
$$;

revoke execute on function pode_lobby_secundario()      from public, anon;
grant  execute on function pode_lobby_secundario()      to authenticated;
revoke execute on function criar_lobby_secundario(uuid) from public, anon;
grant  execute on function criar_lobby_secundario(uuid) to authenticated;
revoke execute on function ir_para_secundario(uuid)     from public, anon;
grant  execute on function ir_para_secundario(uuid)     to authenticated;
