-- Racing Ignition — Passar o host do lobby (11/10, pedido do Vitor; seção 44 da especificação)
--
-- O host convida um piloto do grid para assumir o lobby; o convidado aceita ou recusa.
-- Aceitando, vira o host (tudo no banco lê o host de lobby.host_id na hora: código da
-- sala, editar, adiar, cancelar, resultado), e o antigo host fica no grid como piloto.
--
-- Regras:
--   - só o host convida (o administrador, em qualquer lobby); só para quem está no grid;
--   - só até a largada; um convite por vez; no máximo passar_host_max trocas por lobby;
--   - etapa de campeonato fica de fora (o host é a organização do paddock);
--   - o código da sala antigo é apagado na troca (no GT7 a sala é de quem a abre): se o
--     lobby já tinha código, ou a confirmação já abriu, o novo host informa o dele ao aceitar;
--   - grid e fila são avisados; cada convite fica guardado (quem, para quem, quando).
--
-- 1. Parâmetros modulo_passar_host (0 = só o administrador; 1 = todos) e passar_host_max.
-- 2. lobby.criado_por: quem criou, quando o host já foi trocado. A cota de lobbies por dia
--    do plano passa a contar por quem criou (senão, passar o host liberava a cota).
-- 3. Tabela lobby_host_convite e as funções passar_host, responder_passar_host e
--    cancelar_passar_host.

insert into parametros (chave, valor, descricao) values
  ('modulo_passar_host', 0, 'Passar o host do lobby (seção 44): 0 = só o administrador; 1 = todos'),
  ('passar_host_max', 2, 'Quantas vezes o host de um mesmo lobby pode ser trocado');

-- ---------------------------------------------------------------------------
-- 2. Quem criou o lobby
-- ---------------------------------------------------------------------------

-- Null enquanto o host é quem criou; preenchida na primeira troca de host.
alter table lobby add column criado_por uuid references piloto (id) on delete set null;

-- Igual à que estava no banco (cotas por plano, seção 29.2), contando por quem criou.
create or replace function exigir_cota_lobby() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  v_cota  numeric;
  v_feitos integer;
  v_hoje  timestamptz := date_trunc('day', now() at time zone 'America/Sao_Paulo') at time zone 'America/Sao_Paulo';
begin
  if new.paddock_id is not null then
    return new;
  end if;
  v_cota := cota_plano(new.host_id, 'lobby_' || new.tipo::text || '_dia');
  if v_cota is null then
    return new;
  end if;
  if v_cota <= 0 then
    raise exception 'Criar % é do plano Piloto Plus em diante.',
      case when new.tipo = 'competitiva' then 'competitiva' else 'amistosa' end;
  end if;
  select count(*) into v_feitos from lobby
  where coalesce(criado_por, host_id) = new.host_id and tipo = new.tipo and paddock_id is null and criado_em >= v_hoje;
  if v_feitos >= v_cota then
    raise exception 'Seu plano % cria % % por dia. Amanhã libera de novo.',
      nome_plano(plano_vigente(new.host_id)), v_cota::integer,
      case when new.tipo = 'competitiva' then (case when v_cota = 1 then 'competitiva' else 'competitivas' end)
           else (case when v_cota = 1 then 'amistosa' else 'amistosas' end) end;
  end if;
  return new;
end
$$;

-- ---------------------------------------------------------------------------
-- 3. Convite para ser o host
-- ---------------------------------------------------------------------------

create table lobby_host_convite (
  id            uuid primary key default gen_random_uuid(),
  lobby_id      uuid not null references lobby (id) on delete cascade,
  -- Quem convidou (o host, ou o administrador) e quem era o host na hora.
  de_id         uuid references piloto (id) on delete set null,
  host_id       uuid references piloto (id) on delete set null,
  para_id       uuid not null references piloto (id) on delete cascade,
  estado        text not null default 'pendente' check (estado in ('pendente', 'aceito', 'recusado', 'cancelado')),
  criado_em     timestamptz not null default now(),
  respondido_em timestamptz
);
create unique index lobby_host_convite_pendente on lobby_host_convite (lobby_id) where estado = 'pendente';
create index lobby_host_convite_para on lobby_host_convite (para_id);

alter table lobby_host_convite enable row level security;
-- Quem convidou, o convidado, o host do lobby e os comissários (histórico da troca).
create policy leitura on lobby_host_convite for select to authenticated using (
  de_id = (select auth.uid()) or para_id = (select auth.uid()) or (select eh_supervisor())
  or exists (select 1 from lobby l where l.id = lobby_host_convite.lobby_id and l.host_id = (select auth.uid())));
grant select on lobby_host_convite to authenticated, service_role;

-- O usuário pode passar o host: o administrador sempre; os outros com modulo_passar_host = 1.
create function pode_passar_host() returns boolean
language sql stable security definer set search_path = public as $$
  select eh_administrador() or coalesce(param('modulo_passar_host'), 0) >= 1
$$;

-- Convida um piloto do grid para ser o host.
create function passar_host(p_lobby uuid, p_para uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_usuario uuid  := usuario_atual();
  l         lobby := travar_lobby_aberto(p_lobby);
  v_host    text;
begin
  if not pode_passar_host() then
    raise exception 'Passar o host ainda não está liberado.';
  end if;
  if l.host_id is distinct from v_usuario and not eh_administrador() then
    raise exception 'Só o host pode passar o host do lobby.';
  end if;
  if exists (select 1 from campeonato_lobby where lobby_id = p_lobby) then
    raise exception 'Este lobby é de uma etapa de campeonato: o host é a organização do paddock.';
  end if;
  if p_para = l.host_id then
    raise exception 'Esse piloto já é o host.';
  end if;
  if not exists (select 1 from inscricao where lobby_id = p_lobby and piloto_id = p_para and situacao = 'grid') then
    raise exception 'Só dá para passar o host para um piloto que está no grid deste lobby.';
  end if;
  if (select count(*) from lobby_host_convite where lobby_id = p_lobby and estado = 'aceito') >= param('passar_host_max') then
    raise exception 'O host deste lobby já foi trocado % vezes: não dá mais para passar.', param('passar_host_max')::integer;
  end if;
  if exists (select 1 from lobby_host_convite where lobby_id = p_lobby and estado = 'pendente') then
    raise exception 'Já há um convite para passar o host aguardando resposta. Cancele-o antes de convidar outro piloto.';
  end if;

  insert into lobby_host_convite (lobby_id, de_id, host_id, para_id) values (p_lobby, v_usuario, l.host_id, p_para);
  select psn_id into v_host from piloto where id = l.host_id;
  perform notificar(p_para, 'host_convite', p_lobby,
    format('"%s": %s quer passar o host do lobby para você. Abra o lobby para aceitar ou recusar.', l.nome, v_host));
end
$$;

-- O host (ou o administrador) desiste do convite que ainda não foi respondido.
create function cancelar_passar_host(p_lobby uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_usuario uuid := usuario_atual();
  l         lobby;
  c         lobby_host_convite;
begin
  select * into l from lobby where id = p_lobby for update;
  if not found then
    raise exception 'Lobby não encontrado.';
  end if;
  if l.host_id is distinct from v_usuario and not eh_administrador() then
    raise exception 'Só o host pode cancelar o convite.';
  end if;
  select * into c from lobby_host_convite where lobby_id = p_lobby and estado = 'pendente' for update;
  if not found then
    raise exception 'Não há convite aguardando resposta.';
  end if;
  update lobby_host_convite set estado = 'cancelado', respondido_em = now() where id = c.id;
  perform notificar(c.para_id, 'host_convite', p_lobby,
    format('"%s": o convite para você ser o host foi cancelado.', l.nome));
end
$$;

-- O convidado aceita ou recusa. Aceitando, vira o host; p_codigo é o código da sala dele
-- (obrigatório se o lobby já tinha código ou se a confirmação de presença já abriu).
create function responder_passar_host(p_lobby uuid, p_aceita boolean, p_codigo text default null) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_usuario uuid := usuario_atual();
  v_codigo  text := nullif(trim(p_codigo), '');
  l         lobby;
  c         lobby_host_convite;
  v_tinha   boolean;
  v_psn     text;
begin
  select * into l from lobby where id = p_lobby for update;
  if not found then
    raise exception 'Lobby não encontrado.';
  end if;
  select * into c from lobby_host_convite where lobby_id = p_lobby and estado = 'pendente' for update;
  if not found or c.para_id <> v_usuario then
    raise exception 'Não há convite para você ser o host deste lobby.';
  end if;
  if l.estado <> 'agendado' or now() >= l.horario_largada then
    raise exception 'O lobby já começou: o convite para ser o host venceu.';
  end if;
  select psn_id into v_psn from piloto where id = v_usuario;

  if not coalesce(p_aceita, false) then
    update lobby_host_convite set estado = 'recusado', respondido_em = now() where id = c.id;
    if l.host_id is not null then
      perform notificar(l.host_id, 'host_convite', p_lobby,
        format('"%s": %s recusou ser o host. Você continua como host.', l.nome, v_psn));
    end if;
    return;
  end if;

  if not exists (select 1 from inscricao where lobby_id = p_lobby and piloto_id = v_usuario and situacao = 'grid') then
    raise exception 'Você precisa estar no grid deste lobby para ser o host.';
  end if;
  v_tinha := exists (select 1 from lobby_codigo where lobby_id = p_lobby);
  if v_codigo is null
     and (v_tinha or now() >= l.horario_largada - param('confirmacao_min_antes') * interval '1 minute') then
    raise exception 'Informe o código da sua sala para assumir o host.';
  end if;

  update lobby set host_id = v_usuario, criado_por = coalesce(criado_por, l.host_id) where id = p_lobby;
  delete from lobby_codigo where lobby_id = p_lobby;
  -- O host está sempre confirmado (como em confirmar_host_automaticamente).
  update inscricao set presenca_confirmada_em = coalesce(presenca_confirmada_em, now()),
                       confirmado_por = coalesce(confirmado_por, 'piloto')
  where lobby_id = p_lobby and piloto_id = v_usuario and situacao = 'grid';
  update lobby_host_convite set estado = 'aceito', respondido_em = now() where id = c.id;

  perform notificar_lobby(p_lobby, array['grid', 'fila']::situacao_inscricao[], 'lobby_host_trocado',
    format('"%s": o host agora é %s.%s', l.nome, v_psn,
           case when v_tinha then ' A sala mudou: use o código novo.' else '' end), v_usuario);
  if v_codigo is not null then
    perform definir_codigo_sala(p_lobby, v_codigo);
  end if;
end
$$;

revoke execute on function pode_passar_host()                          from public, anon;
grant  execute on function pode_passar_host()                          to authenticated;
revoke execute on function passar_host(uuid, uuid)                     from public, anon;
grant  execute on function passar_host(uuid, uuid)                     to authenticated;
revoke execute on function cancelar_passar_host(uuid)                  from public, anon;
grant  execute on function cancelar_passar_host(uuid)                  to authenticated;
revoke execute on function responder_passar_host(uuid, boolean, text)  from public, anon;
grant  execute on function responder_passar_host(uuid, boolean, text)  to authenticated;
