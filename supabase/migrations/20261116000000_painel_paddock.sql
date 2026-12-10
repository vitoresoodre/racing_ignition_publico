-- Racing Ignition — Painel do paddock, etapa 1 (16/11; seção 78, pedido do Vitor; esboço docs/prototipo/paddock-painel.html)
--
-- Aba Painel na página do paddock: o líder (e o moderador com a permissão nova "painel") vê a frequência,
-- a presença e o desempenho dos membros. Tudo calculado na leitura; nada muda em corrida, PI ou paddock.
--
-- O que conta (78.2): só quem é membro hoje, a partir da entrada no paddock; duas origens:
--   priv = lobbies do paddock (lobby.paddock_id; inclui as etapas de campeonato e o privado do líder);
--   lid  = lobbies públicos criados pelo líder (paddock_id nulo e coalesce(criado_por, host_id) = líder).
-- Lobby que conta: não cancelado e com a largada já passada (a visão lobby_status é cara e não é usada).
-- Para cada membro e lobby: entrou no grid (entrou_grid_em, ou está no grid, ou tem resultado), largou
-- (FIN/DNF/DSQ, ou ficou no grid sem resultado, a amistosa sem resultado), DNS (resultado DNS) e saiu antes
-- (saiu ou foi removido depois de entrar no grid, sem DNS).

-- ---------------------------------------------------------------------------
-- 1. Permissão nova do moderador: "painel" (quem vira moderador começa com todas; os de hoje, o líder marca)
-- ---------------------------------------------------------------------------

create or replace function permissoes_paddock_todas() returns text[]
language sql immutable set search_path = public as $$
  select array['criar_lobby', 'gerenciar_lobby', 'sala', 'convidar', 'pedidos', 'remover', 'recado', 'apoiador', 'painel']
$$;

alter table paddock_membro drop constraint paddock_membro_permissoes_validas;
alter table paddock_membro add constraint paddock_membro_permissoes_validas
  check (permissoes <@ array['criar_lobby', 'gerenciar_lobby', 'sala', 'convidar', 'pedidos', 'remover', 'recado', 'apoiador', 'painel']);

-- ---------------------------------------------------------------------------
-- 2. Início do período (interna): '30d', 'turno' (o turno aberto) ou 'tudo' (desde a criação do paddock)
-- ---------------------------------------------------------------------------

create function painel_paddock_inicio(p_paddock uuid, p_periodo text) returns timestamptz
language plpgsql stable security definer set search_path = public as $$
declare
  v timestamptz;
begin
  v := case p_periodo
    when '30d'   then now() - interval '30 days'
    when 'turno' then (select inicio from turno where inicio <= now() order by numero desc limit 1)
    when 'tudo'  then (select criado_em from paddock where id = p_paddock)
  end;
  if v is null then
    raise exception 'Período desconhecido.';
  end if;
  return v;
end
$$;

-- ---------------------------------------------------------------------------
-- 3. Participação dos membros nos lobbies que contam (interna; base do painel e da ficha)
-- ---------------------------------------------------------------------------

create function painel_paddock_base(p_paddock uuid, p_desde timestamptz)
returns table (piloto_id uuid, lobby_id uuid, origem text, largada timestamptz, nome text, pista text,
               categoria text, tipo text, host_id uuid, entrou_grid boolean, largou boolean, dns boolean,
               saiu boolean, posicao smallint, status text, melhor_volta_ms integer, confirmou_min numeric)
language sql stable security definer set search_path = public as $$
  with lider as (
    select lider_id from paddock where id = p_paddock
  ), lob as (
    select l.id, l.horario_largada, l.nome, l.pista, l.categoria, l.tipo::text as tipo,
           coalesce(l.criado_por, l.host_id) as criador,
           case when l.paddock_id = p_paddock then 'priv' else 'lid' end as origem
    from lobby l, lider
    where l.estado <> 'cancelado' and l.horario_largada <= now() and l.horario_largada >= p_desde
      and (l.paddock_id = p_paddock
           or (l.paddock_id is null and coalesce(l.criado_por, l.host_id) = lider.lider_id))
  )
  select i.piloto_id, lob.id, lob.origem, lob.horario_largada, lob.nome, lob.pista, lob.categoria, lob.tipo, lob.criador,
         true,
         coalesce(r.status::text in ('FIN', 'DNF', 'DSQ'), i.situacao = 'grid'),
         coalesce(r.status::text = 'DNS', false),
         i.situacao in ('saiu', 'removido') and r.id is null,
         case when r.status::text = 'FIN' then r.posicao end,
         r.status::text,
         r.melhor_volta_ms,
         case when i.confirmado_por = 'piloto' and i.presenca_confirmada_em is not null
              then round(extract(epoch from (lob.horario_largada - i.presenca_confirmada_em)) / 60, 1) end
  from lob
  join inscricao i on i.lobby_id = lob.id
  join paddock_membro m on m.paddock_id = p_paddock and m.piloto_id = i.piloto_id and lob.horario_largada >= m.entrou_em
  left join corrida c on c.lobby_id = lob.id
  left join resultado_corrida r on r.corrida_id = c.id and r.piloto_id = i.piloto_id
  where i.entrou_grid_em is not null or i.situacao = 'grid' or r.id is not null
$$;

-- ---------------------------------------------------------------------------
-- 4. O painel (78.3): números do paddock, semanas e uma linha por membro, separada por origem
-- ---------------------------------------------------------------------------

create function painel_paddock(p_paddock uuid, p_periodo text default '30d') returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_inicio   timestamptz;
  v_anterior timestamptz;
  v_semana   timestamptz := date_trunc('week', now()) - interval '7 weeks';
  v_lider    uuid;
  v_out      jsonb;
begin
  perform exigir_modulo_paddock();
  if not pode_no_paddock(p_paddock, 'painel') then
    raise exception 'Só o líder e os moderadores com permissão veem o painel.';
  end if;
  v_inicio := painel_paddock_inicio(p_paddock, p_periodo);
  -- Período anterior de mesmo tamanho, para a variação (no "tudo" não há).
  v_anterior := case when p_periodo = 'tudo' then null else v_inicio - (now() - v_inicio) end;
  select lider_id into v_lider from paddock where id = p_paddock;

  with base as (
    select * from painel_paddock_base(p_paddock, least(v_inicio, coalesce(v_anterior, v_inicio), v_semana))
  ), periodo as (
    select * from base where largada >= v_inicio
  ), lobbies as (
    select distinct lobby_id, origem, largada from base
  ), por_membro as (
    select b.piloto_id, b.origem,
           count(*) filter (where b.largou)                          as corridas,
           count(*)                                                  as grid,
           count(*) filter (where b.dns)                             as dns,
           count(*) filter (where b.saiu)                            as saiu,
           count(*) filter (where b.status in ('DNF', 'DSQ'))        as dnf,
           coalesce(sum(b.posicao), 0)                               as pos_soma,
           count(b.posicao)                                          as pos_n,
           count(*) filter (where b.posicao = 1)                     as vitorias,
           count(*) filter (where b.posicao <= 3)                    as podios
    from periodo b group by b.piloto_id, b.origem
  ), host as (
    select host_id as piloto_id, origem, count(distinct lobby_id) as n
    from periodo where host_id is not null group by host_id, origem
  ), ultima as (
    -- Última corrida em qualquer época (para "sumidos"), nas duas origens.
    select piloto_id, max(largada) as em from painel_paddock_base(p_paddock, '-infinity') where largou group by piloto_id
  ), conduta as (
    select k.apontado_id as piloto_id, count(*) as n
    from incidente k
    where k.estado in ('advertencia', 'penalidade', 'dsq') and k.lobby_id in (select lobby_id from periodo)
    group by k.apontado_id
  ), confirma as (
    select piloto_id, round(avg(confirmou_min)) as min from periodo where largou and confirmou_min is not null group by piloto_id
  )
  select jsonb_build_object(
    'inicio', v_inicio,
    'lider_id', v_lider,
    'lobbies', jsonb_build_object(
      'priv', (select count(*) from lobbies where origem = 'priv' and largada >= v_inicio),
      'lid',  (select count(*) from lobbies where origem = 'lid'  and largada >= v_inicio)),
    'lobbies_anterior', case when v_anterior is null then null else jsonb_build_object(
      'priv', (select count(*) from lobbies where origem = 'priv' and largada >= v_anterior and largada < v_inicio),
      'lid',  (select count(*) from lobbies where origem = 'lid'  and largada >= v_anterior and largada < v_inicio)) end,
    'semanas', (
      select jsonb_agg(jsonb_build_object('inicio', s,
               'priv', (select count(*) from lobbies where origem = 'priv' and largada >= s and largada < s + interval '1 week'),
               'lid',  (select count(*) from lobbies where origem = 'lid'  and largada >= s and largada < s + interval '1 week'))
             order by s)
      from generate_series(v_semana, date_trunc('week', now()), interval '1 week') s),
    'membros', coalesce((
      select jsonb_agg(jsonb_build_object(
        'piloto_id', m.piloto_id, 'psn_id', pi.psn_id, 'avatar_caminho', pi.avatar_caminho,
        'papel', m.papel, 'apoiador', m.apoiador_em is not null, 'entrou_em', m.entrou_em,
        'divisao', pi.divisao,
        -- Em avaliação (seção 68), o PI fica escondido como no resto do site.
        'pi', case when pi.em_avaliacao then null else pi.pi end,
        'equipamento', pi.equipamento,
        'ultima_em', u.em,
        'procedentes', coalesce(cd.n, 0),
        'confirma_min', cf.min,
        'origens', jsonb_build_object(
          'priv', (select to_jsonb(x) - 'piloto_id' - 'origem' from por_membro x where x.piloto_id = m.piloto_id and x.origem = 'priv'),
          'lid',  (select to_jsonb(x) - 'piloto_id' - 'origem' from por_membro x where x.piloto_id = m.piloto_id and x.origem = 'lid')),
        'host', jsonb_build_object(
          'priv', coalesce((select n from host h where h.piloto_id = m.piloto_id and h.origem = 'priv'), 0),
          'lid',  coalesce((select n from host h where h.piloto_id = m.piloto_id and h.origem = 'lid'), 0))
      ))
      from paddock_membro m
      join piloto pi on pi.id = m.piloto_id
      left join ultima u on u.piloto_id = m.piloto_id
      left join conduta cd on cd.piloto_id = m.piloto_id
      left join confirma cf on cf.piloto_id = m.piloto_id
      where m.paddock_id = p_paddock), '[]'::jsonb)
  ) into v_out;
  return v_out;
end
$$;

-- ---------------------------------------------------------------------------
-- 5. Ficha do membro (78.4): 12 semanas, últimas corridas e ritmo na pista mais corrida
-- ---------------------------------------------------------------------------

create function painel_paddock_membro(p_paddock uuid, p_piloto uuid, p_periodo text default '30d') returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_inicio timestamptz;
  v_semana timestamptz := date_trunc('week', now()) - interval '11 weeks';
  v_out    jsonb;
begin
  perform exigir_modulo_paddock();
  if not pode_no_paddock(p_paddock, 'painel') then
    raise exception 'Só o líder e os moderadores com permissão veem o painel.';
  end if;
  if not exists (select 1 from paddock_membro where paddock_id = p_paddock and piloto_id = p_piloto) then
    raise exception 'Este piloto não é membro do paddock.';
  end if;
  v_inicio := painel_paddock_inicio(p_paddock, p_periodo);

  with base as (
    select * from painel_paddock_base(p_paddock, least(v_inicio, v_semana)) where piloto_id = p_piloto
  ), periodo as (
    select * from base where largada >= v_inicio
  ), rit as (
    -- Pista e categoria mais corridas com tempo no período; média das melhores voltas.
    select pista, categoria, count(*) as n, round(avg(melhor_volta_ms)) as media_ms
    from periodo where melhor_volta_ms is not null
    group by pista, categoria order by count(*) desc, pista limit 1
  )
  select jsonb_build_object(
    'semanas', (
      select jsonb_agg((select count(*) from base where largou and largada >= s and largada < s + interval '1 week') order by s)
      from generate_series(v_semana, date_trunc('week', now()), interval '1 week') s),
    'ultimas', coalesce((
      select jsonb_agg(jsonb_build_object('lobby_id', lobby_id, 'nome', nome, 'largada', largada, 'origem', origem,
                                          'tipo', tipo, 'posicao', posicao, 'status', status) order by largada desc)
      from (select * from periodo where largou or dns order by largada desc limit 8) x), '[]'::jsonb),
    'ritmo', (select to_jsonb(rit) from rit)
  ) into v_out;
  return v_out;
end
$$;

-- ---------------------------------------------------------------------------
-- Permissões
-- ---------------------------------------------------------------------------

revoke execute on function painel_paddock_inicio(uuid, text)           from public, anon, authenticated;
revoke execute on function painel_paddock_base(uuid, timestamptz)      from public, anon, authenticated;
revoke execute on function painel_paddock(uuid, text)                  from public, anon;
revoke execute on function painel_paddock_membro(uuid, uuid, text)     from public, anon;
grant execute on function painel_paddock(uuid, text)                   to authenticated;
grant execute on function painel_paddock_membro(uuid, uuid, text)      to authenticated;
