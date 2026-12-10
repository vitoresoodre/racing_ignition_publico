-- Estatísticas do turno por piloto (04/11): números do turno para a planilha do fechamento.
--
-- estatisticas_turno(p_turno) devolve uma linha por piloto que esteve num resultado
-- publicado de lobby com largada dentro do turno (competitiva e amistosa, GT7 e F1;
-- as corridas 2 e 3 do lobby de F1 contam como corridas).
--
--   corridas            largadas (FIN, DNF ou DSQ); o DNS fica à parte
--   voltas              soma das voltas do lobby nas corridas terminadas (FIN) por voltas;
--                       corrida por tempo e F1 (distância em %) não têm voltas e ficam em
--                       corridas_sem_voltas
--   voltas_mais_rapidas vezes em que a melhor volta do piloto foi a mais rápida da corrida
--                       (no multiclasse, da classe)
--   melhor_posicao      melhor chegada (FIN); no multiclasse, a posição dentro da classe
--   pi_turno            soma do PI das competitivas do turno (posição, bônus, DNF/DSQ/DNS);
--                       não entra a conduta nem o reinício suave
--
-- Nada é guardado: calculado na leitura. Pelo site, só o administrador; direto no banco
-- (sem login), o dono do projeto.

create function estatisticas_turno_base(p_turno integer)
returns table (
  piloto_id            uuid,
  psn_id               text,
  divisao              divisao,
  pi_atual             numeric,
  corridas             integer,
  competitivas         integer,
  amistosas            integer,
  vitorias             integer,
  podios               integer,
  melhor_posicao       integer,
  media_posicao        numeric,
  dnf                  integer,
  dsq                  integer,
  dns                  integer,
  voltas               integer,
  corridas_sem_voltas  integer,
  voltas_mais_rapidas  integer,
  poles                integer,
  pi_turno             numeric
)
language plpgsql stable security definer set search_path = public as $$
declare
  v_inicio timestamptz;
  v_fim    timestamptz;
begin
  select t.inicio, t.fim into v_inicio, v_fim from turno t where t.numero = p_turno;
  if v_inicio is null then
    raise exception 'Turno % não existe.', p_turno;
  end if;

  return query
  with lobbies as (
    select l.id, l.jogo, c.id as corrida_id, c.tipo_final,
           case when l.jogo = 'gt7' and (l.configuracoes ->> 'voltas') ~ '^\d+$'
                then (l.configuracoes ->> 'voltas')::integer end as voltas_lobby
    from lobby l
    join corrida c on c.lobby_id = l.id
    where l.estado <> 'cancelado'
      and l.horario_largada >= v_inicio and l.horario_largada < v_fim
  ),
  largadas as (
    -- corrida principal
    select lb.corrida_id::text as chave, lb.tipo_final, r.piloto_id, r.posicao::integer as posicao,
           r.status, r.melhor_volta_ms, coalesce(r.classe, '') as classe,
           r.posicao_largada, lb.voltas_lobby
    from lobbies lb
    join resultado_corrida r on r.corrida_id = lb.corrida_id
    union all
    -- corridas 2 e 3 do lobby de F1 (sem voltas, sem grid de largada)
    select ce.id::text, lb.tipo_final, re.piloto_id, re.posicao::integer,
           re.status, re.melhor_volta_ms, '', null::integer, null::integer
    from lobbies lb
    join corrida_extra ce on ce.lobby_id = lb.id
    join resultado_corrida_extra re on re.corrida_extra_id = ce.id
  ),
  marcadas as (
    select g.*,
           g.melhor_volta_ms is not null
             and g.melhor_volta_ms = min(g.melhor_volta_ms) over (partition by g.chave, g.classe) as mais_rapida
    from largadas g
  ),
  por_piloto as (
    select m.piloto_id,
      count(*) filter (where m.status <> 'DNS')                                        as corridas,
      count(*) filter (where m.status <> 'DNS' and m.tipo_final = 'competitiva')       as competitivas,
      count(*) filter (where m.status <> 'DNS' and m.tipo_final = 'amistosa')          as amistosas,
      count(*) filter (where m.status = 'FIN' and m.posicao = 1)                       as vitorias,
      count(*) filter (where m.status = 'FIN' and m.posicao <= 3)                      as podios,
      min(m.posicao) filter (where m.status = 'FIN')                                   as melhor_posicao,
      round(avg(m.posicao) filter (where m.status = 'FIN'), 2)                         as media_posicao,
      count(*) filter (where m.status = 'DNF')                                         as dnf,
      count(*) filter (where m.status = 'DSQ')                                         as dsq,
      count(*) filter (where m.status = 'DNS')                                         as dns,
      coalesce(sum(m.voltas_lobby) filter (where m.status = 'FIN'), 0)                 as voltas,
      count(*) filter (where m.status = 'FIN' and m.voltas_lobby is null)              as corridas_sem_voltas,
      count(*) filter (where m.mais_rapida)                                            as voltas_mais_rapidas,
      count(*) filter (where m.posicao_largada = 1 and m.status <> 'DNS')              as poles
    from marcadas m
    where m.piloto_id is not null
    group by m.piloto_id
  ),
  pi as (
    select h.piloto_id, sum(h.delta_total) as pi_turno
    from historico_pi h
    join lobbies lb on lb.corrida_id = h.corrida_id
    group by h.piloto_id
  )
  select p.id, p.psn_id, p.divisao, p.pi,
         pp.corridas::integer, pp.competitivas::integer, pp.amistosas::integer,
         pp.vitorias::integer, pp.podios::integer, pp.melhor_posicao, pp.media_posicao,
         pp.dnf::integer, pp.dsq::integer, pp.dns::integer,
         pp.voltas::integer, pp.corridas_sem_voltas::integer, pp.voltas_mais_rapidas::integer,
         pp.poles::integer, coalesce(pi.pi_turno, 0)
  from por_piloto pp
  join piloto p on p.id = pp.piloto_id
  left join pi on pi.piloto_id = pp.piloto_id
  order by pp.corridas desc, pp.vitorias desc, p.psn_id;
end
$$;

-- A base não confere quem chama: é interna (a retrospectiva, seção 69, usa a de todos para os percentis).
revoke execute on function estatisticas_turno_base(integer) from public, anon, authenticated;

-- Para a planilha: só o administrador (pelo site); direto no banco, o dono do projeto.
create function estatisticas_turno(p_turno integer)
returns table (
  piloto_id            uuid,
  psn_id               text,
  divisao              divisao,
  pi_atual             numeric,
  corridas             integer,
  competitivas         integer,
  amistosas            integer,
  vitorias             integer,
  podios               integer,
  melhor_posicao       integer,
  media_posicao        numeric,
  dnf                  integer,
  dsq                  integer,
  dns                  integer,
  voltas               integer,
  corridas_sem_voltas  integer,
  voltas_mais_rapidas  integer,
  poles                integer,
  pi_turno             numeric
)
language plpgsql stable security definer set search_path = public as $$
begin
  if auth.uid() is not null and not eh_administrador() then
    raise exception 'Só o administrador vê as estatísticas do turno.';
  end if;
  return query select * from estatisticas_turno_base(p_turno);
end
$$;

revoke execute on function estatisticas_turno(integer) from public, anon;
grant  execute on function estatisticas_turno(integer) to authenticated;
