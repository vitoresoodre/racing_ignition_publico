-- Racing Ignition — Evento (10/10, pedido do Vitor; seção 42 da especificação; cálculo do PI 4.1)
--
-- O administrador cria um evento: um nome, um multiplicador e uma série de lobbies
-- competitivos já agendados. Nas corridas do evento, os pontos da posição valem mais
-- (ex.: 2× = o 1º leva 50 em vez de 25); DNF, DSQ e DNS continuam iguais.
-- Quando o administrador encerra o evento, quem somou mais pontos nas corridas dele
-- ganha um selo definitivo no perfil, com o nome do evento.
--
-- 1. Tabelas evento, evento_lobby e evento_selo (leitura para todos os logados).
-- 2. salvar_evento, excluir_evento, encerrar_evento (só o administrador) e
--    evento_classificacao (pontos de cada piloto no evento).
-- 3. Fila do PI: pi_proxima_corrida entrega pontos_maximo já multiplicado para a
--    corrida de evento (copiada de 20261005080000_pi_pontos_25_a_0.sql; a Edge
--    Function processar-pi não muda).

insert into parametros (chave, valor, descricao) values
  ('evento_multiplicador_max', 3, 'Maior multiplicador de pontos que um evento pode ter (o menor é acima de 1)');

update parametros set valor = 4.1 where chave = 'versao_calculo_pi';

-- ---------------------------------------------------------------------------
-- 1. Tabelas
-- ---------------------------------------------------------------------------

create table evento (
  id            uuid primary key default gen_random_uuid(),
  nome          text not null check (char_length(nome) between 3 and 60),
  multiplicador numeric(4,2) not null check (multiplicador > 1),
  criado_por    uuid references piloto (id) on delete set null,
  criado_em     timestamptz not null default now(),
  -- Encerrado = selo entregue; o evento não muda mais (só o nome).
  encerrado_em  timestamptz
);

-- Um lobby fica em, no máximo, um evento.
create table evento_lobby (
  lobby_id    uuid primary key references lobby (id) on delete cascade,
  evento_id   uuid not null references evento (id) on delete cascade,
  incluido_em timestamptz not null default now()
);
create index evento_lobby_evento on evento_lobby (evento_id);

-- Quem venceu o evento (mais de um só em caso de empate). O selo é definitivo.
create table evento_selo (
  evento_id uuid not null references evento (id) on delete cascade,
  piloto_id uuid not null references piloto (id) on delete cascade,
  pontos    numeric(8,2) not null,
  ganho_em  timestamptz not null default now(),
  primary key (evento_id, piloto_id)
);
create index evento_selo_piloto on evento_selo (piloto_id);

alter table evento       enable row level security;
alter table evento_lobby enable row level security;
alter table evento_selo  enable row level security;

create policy leitura on evento       for select to authenticated using (true);
create policy leitura on evento_lobby for select to authenticated using (true);
create policy leitura on evento_selo  for select to authenticated using (true);

grant select on evento, evento_lobby, evento_selo to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 2. Funções
-- ---------------------------------------------------------------------------

-- Multiplicador dos pontos da posição na corrida deste lobby (1 = fora de evento).
create function evento_multiplicador(p_lobby uuid) returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce((select e.multiplicador from evento_lobby el join evento e on e.id = el.evento_id
                   where el.lobby_id = p_lobby), 1)
$$;

-- Lobby que já começou (e não foi cancelado): não entra nem sai mais de evento.
create function evento_lobby_travado(l lobby) returns boolean
language sql stable set search_path = public as $$
  select l.estado <> 'cancelado' and (l.estado <> 'agendado' or now() >= l.horario_largada)
$$;

-- Cria (p_evento null) ou altera o evento. p_lobbies é a lista completa dos lobbies
-- que ainda não começaram; os que já começaram ficam sempre no evento.
create function salvar_evento(p_evento uuid, p_nome text, p_multiplicador numeric, p_lobbies uuid[])
returns uuid
language plpgsql security definer set search_path = public as $$
declare
  v_nome   text := btrim(regexp_replace(coalesce(p_nome, ''), '\s+', ' ', 'g'));
  v_mult   numeric := round(p_multiplicador, 2);
  v_lista  uuid[] := coalesce(p_lobbies, '{}');
  v_evento uuid := p_evento;
  e        evento;
  l        lobby;
  v_id     uuid;
  v_texto  text;
begin
  if not eh_administrador() then
    raise exception 'Só o administrador cria e altera eventos.';
  end if;
  if char_length(v_nome) not between 3 and 60 then
    raise exception 'O nome do evento precisa ter de 3 a 60 caracteres.';
  end if;
  if v_mult is null or v_mult <= 1 or v_mult > param('evento_multiplicador_max') then
    raise exception 'Multiplicador: acima de 1 e até %.', param('evento_multiplicador_max');
  end if;

  if v_evento is null then
    insert into evento (nome, multiplicador, criado_por) values (v_nome, v_mult, usuario_atual())
    returning id into v_evento;
  else
    select * into e from evento where id = v_evento for update;
    if not found then
      raise exception 'Evento não encontrado.';
    end if;
    if e.encerrado_em is not null and (v_mult <> e.multiplicador or exists (
         select 1 from unnest(v_lista) x where not exists (select 1 from evento_lobby where evento_id = v_evento and lobby_id = x))) then
      raise exception 'O evento já foi encerrado: só o nome pode mudar.';
    end if;
    if v_mult <> e.multiplicador and exists (
         select 1 from evento_lobby el join lobby lo on lo.id = el.lobby_id
         where el.evento_id = v_evento and evento_lobby_travado(lo)) then
      raise exception 'O multiplicador não muda depois que uma corrida do evento começou.';
    end if;
    update evento set nome = v_nome, multiplicador = v_mult where id = v_evento;
  end if;

  v_texto := replace(trim(trailing '.' from trim(trailing '0' from v_mult::text)), '.', ',') || '×';

  -- Saem os que não estão mais na lista e ainda não começaram.
  if e.encerrado_em is null then
    for l in
      select lo.* from evento_lobby el join lobby lo on lo.id = el.lobby_id
      where el.evento_id = v_evento and not lo.id = any (v_lista) and not evento_lobby_travado(lo)
      for update of lo
    loop
      delete from evento_lobby where lobby_id = l.id;
      if l.estado = 'agendado' then
        perform notificar_lobby(l.id, array['grid', 'fila']::situacao_inscricao[], 'lobby_alterado',
          format('"%s" saiu do evento "%s": os pontos voltam ao normal.', l.nome, v_nome));
      end if;
    end loop;
  end if;

  -- Entram os novos: competitiva que ainda não começou e que não está em outro evento.
  foreach v_id in array v_lista loop
    continue when exists (select 1 from evento_lobby where lobby_id = v_id and evento_id = v_evento);
    select * into l from lobby where id = v_id for update;
    if not found then
      raise exception 'Lobby não encontrado.';
    end if;
    if l.tipo <> 'competitiva' then
      raise exception '"%" não é competitiva: só competitiva entra em evento.', l.nome;
    end if;
    if l.estado <> 'agendado' or now() >= l.horario_largada then
      raise exception '"%" já começou ou foi cancelado: não entra mais em evento.', l.nome;
    end if;
    if exists (select 1 from evento_lobby where lobby_id = v_id) then
      raise exception '"%" já está em outro evento.', l.nome;
    end if;
    insert into evento_lobby (lobby_id, evento_id) values (v_id, v_evento);
    perform notificar_lobby(v_id, array['grid', 'fila']::situacao_inscricao[], 'lobby_alterado',
      format('"%s" agora faz parte do evento "%s": os pontos da posição valem %s.', l.nome, v_nome, v_texto));
  end loop;

  return v_evento;
end
$$;

-- Exclui o evento enquanto nenhuma corrida dele começou.
create function excluir_evento(p_evento uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  e evento;
  l lobby;
begin
  if not eh_administrador() then
    raise exception 'Só o administrador exclui eventos.';
  end if;
  select * into e from evento where id = p_evento for update;
  if not found then
    raise exception 'Evento não encontrado.';
  end if;
  if exists (select 1 from evento_lobby el join lobby lo on lo.id = el.lobby_id
             where el.evento_id = p_evento and evento_lobby_travado(lo)) then
    raise exception 'O evento já teve corrida: não dá mais para excluir.';
  end if;
  for l in select lo.* from evento_lobby el join lobby lo on lo.id = el.lobby_id
           where el.evento_id = p_evento and lo.estado = 'agendado' loop
    perform notificar_lobby(l.id, array['grid', 'fila']::situacao_inscricao[], 'lobby_alterado',
      format('O evento "%s" foi cancelado: em "%s" os pontos voltam ao normal.', e.nome, l.nome));
  end loop;
  delete from evento where id = p_evento;
end
$$;

-- Pontos de cada piloto no evento: a soma do que ganhou ou perdeu de PI nas corridas dele.
create function evento_classificacao(p_evento uuid)
returns table (piloto_id uuid, psn_id text, avatar_caminho text, pontos numeric, corridas integer)
language sql stable security definer set search_path = public as $$
  select h.piloto_id, p.psn_id, p.avatar_caminho, sum(h.delta_total) as pontos,
         count(*) filter (where h.status <> 'DNS')::integer as corridas
  from evento_lobby el
  join corrida c on c.lobby_id = el.lobby_id
  join historico_pi h on h.corrida_id = c.id
  join piloto p on p.id = h.piloto_id
  where el.evento_id = p_evento
  group by h.piloto_id, p.psn_id, p.avatar_caminho
  order by pontos desc, corridas desc, p.psn_id
$$;

-- Encerra o evento e entrega o selo a quem somou mais pontos (empate: todos os empatados).
-- Pode ser chamada de novo depois de uma correção de resultado: refaz a conta.
create function encerrar_evento(p_evento uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  e      evento;
  v_max  numeric;
  v      record;
begin
  if not eh_administrador() then
    raise exception 'Só o administrador encerra eventos.';
  end if;
  select * into e from evento where id = p_evento for update;
  if not found then
    raise exception 'Evento não encontrado.';
  end if;
  if exists (select 1 from evento_lobby el join lobby lo on lo.id = el.lobby_id
             left join corrida c on c.lobby_id = lo.id
             where el.evento_id = p_evento and lo.estado <> 'cancelado'
               and (c.id is null or c.pi_processado_em is null)) then
    raise exception 'Ainda há corrida do evento sem resultado publicado (ou com o PI na fila).';
  end if;
  select max(pontos) into v_max from evento_classificacao(p_evento);
  if v_max is null or v_max <= 0 then
    raise exception 'Nenhum piloto pontuou no evento: não há a quem dar o selo.';
  end if;

  -- Quem deixou de ser o primeiro (correção) perde o selo; quem passou a ser ganha e é avisado.
  delete from evento_selo s
  where s.evento_id = p_evento
    and s.piloto_id not in (select k.piloto_id from evento_classificacao(p_evento) k where k.pontos = v_max);
  for v in select k.piloto_id from evento_classificacao(p_evento) k where k.pontos = v_max loop
    if exists (select 1 from evento_selo where evento_id = p_evento and piloto_id = v.piloto_id) then
      update evento_selo set pontos = v_max where evento_id = p_evento and piloto_id = v.piloto_id;
    else
      insert into evento_selo (evento_id, piloto_id, pontos) values (p_evento, v.piloto_id, v_max);
      perform notificar(v.piloto_id, 'evento_selo', null,
        format('🏆 Você venceu o evento "%s" e ganhou o selo no seu perfil.', e.nome));
    end if;
  end loop;
  update evento set encerrado_em = coalesce(encerrado_em, now()) where id = p_evento;
end
$$;

revoke execute on function evento_multiplicador(uuid)                 from public, anon, authenticated;
revoke execute on function evento_lobby_travado(lobby)                from public, anon, authenticated;
revoke execute on function salvar_evento(uuid, text, numeric, uuid[]) from public, anon;
grant  execute on function salvar_evento(uuid, text, numeric, uuid[]) to authenticated;
revoke execute on function excluir_evento(uuid)                       from public, anon;
grant  execute on function excluir_evento(uuid)                       to authenticated;
revoke execute on function evento_classificacao(uuid)                 from public, anon;
grant  execute on function evento_classificacao(uuid)                 to authenticated;
revoke execute on function encerrar_evento(uuid)                      from public, anon;
grant  execute on function encerrar_evento(uuid)                      to authenticated;

-- ---------------------------------------------------------------------------
-- 3. Fila do PI: pontos da posição multiplicados na corrida de evento
-- ---------------------------------------------------------------------------

create or replace function pi_proxima_corrida() returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  c corrida;
begin
  select * into c from corrida where pi_processado_em is null order by ordem limit 1;
  perform pi_aplicar_eventos_pendentes(c.ordem);  -- null (fila vazia) = todos
  if c.id is null then
    perform pi_finalizar_reprocessamento();
    return null;
  end if;

  return jsonb_build_object(
    'corrida_id', c.id,
    'modo', c.modo_pi,
    'participantes', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'piloto_id', r.piloto_id,
        'status', r.status,
        'posicao', r.posicao,
        'pi', p.pi,
        'corridas_competitivas', p.corridas_competitivas,
        'status_pi', p.status_pi,
        'divisao', p.divisao,
        'faltas', p.faltas,
        'correu_fora_da_lista', r.status = 'DNS' and exists (
          select 1 from unnest(c.fora_do_lobby) n
          where lower(trim(n)) in (lower(p.psn_id), lower(coalesce(p.nome_gt7, '')))))), '[]'::jsonb)
      from resultado_corrida r
      join piloto p on p.id = r.piloto_id
      where r.corrida_id = c.id),
    -- Corrida de evento (seção 42): o 1º leva pontos_maximo × multiplicador; o resto da conta é igual.
    'parametros', (select jsonb_object_agg(chave, valor) from parametros)
                  || jsonb_build_object('pontos_maximo', param('pontos_maximo') * evento_multiplicador(c.lobby_id))
  );
end
$$;
