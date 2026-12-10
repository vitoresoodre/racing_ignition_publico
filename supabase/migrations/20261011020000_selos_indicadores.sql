-- Racing Ignition — Selos e indicadores do perfil, etapa 1 (11/10; seção 40 da especificação)
--
-- Todo selo é um indicador: tem um número por trás (corridas, vitórias, pódios...) e
-- quatro níveis (Bronze, Prata, Ouro e Lenda). Os números são calculados na leitura, a
-- partir dos resultados publicados: uma correção de resultado já refaz a conta.
--
-- 1. Parâmetros: modulo_selos (0 = só o administrador vê; 1 = todos) e os 36 marcos.
-- 2. corrida_time_vencedor: o time que venceu a corrida em time (mesma conta de
--    src/lib/times.ts, seção 35.5).
-- 3. campeonato_classificacao_interna: a classificação sem a conferência de membro,
--    para o título de Campeão aparecer no perfil; campeonato_classificacao continua
--    igual para o site (só membros do paddock).
-- 4. ve_selos e perfil_indicadores.
--
-- Não muda o cálculo do PI, das divisões nem do ranking.

insert into parametros (chave, valor, descricao) values
  ('modulo_selos', 0, 'Selos e indicadores do perfil (seção 40): 0 = só o administrador vê; 1 = todos'),
  ('selo_largada_bronze',     5, 'Selo Largada (competitivas disputadas): Bronze'),
  ('selo_largada_prata',     25, 'Selo Largada: Prata'),
  ('selo_largada_ouro',      75, 'Selo Largada: Ouro'),
  ('selo_largada_lenda',    200, 'Selo Largada: Lenda'),
  ('selo_vencedor_bronze',    1, 'Selo Vencedor (vitórias em competitiva): Bronze'),
  ('selo_vencedor_prata',     5, 'Selo Vencedor: Prata'),
  ('selo_vencedor_ouro',     15, 'Selo Vencedor: Ouro'),
  ('selo_vencedor_lenda',    40, 'Selo Vencedor: Lenda'),
  ('selo_podio_bronze',       3, 'Selo Pódio (chegadas entre os 3 primeiros em competitiva): Bronze'),
  ('selo_podio_prata',       15, 'Selo Pódio: Prata'),
  ('selo_podio_ouro',        40, 'Selo Pódio: Ouro'),
  ('selo_podio_lenda',      100, 'Selo Pódio: Lenda'),
  ('selo_sequencia_bronze',   5, 'Selo Sequência limpa (maior sequência de competitivas sem DNF, DSQ nem DNS): Bronze'),
  ('selo_sequencia_prata',   15, 'Selo Sequência limpa: Prata'),
  ('selo_sequencia_ouro',    30, 'Selo Sequência limpa: Ouro'),
  ('selo_sequencia_lenda',   60, 'Selo Sequência limpa: Lenda'),
  ('selo_volta_bronze',       1, 'Selo Volta roxa (melhor volta da competitiva): Bronze'),
  ('selo_volta_prata',        5, 'Selo Volta roxa: Prata'),
  ('selo_volta_ouro',        15, 'Selo Volta roxa: Ouro'),
  ('selo_volta_lenda',       40, 'Selo Volta roxa: Lenda'),
  ('selo_viajante_bronze',    5, 'Selo Viajante (pistas diferentes em competitiva): Bronze'),
  ('selo_viajante_prata',    10, 'Selo Viajante: Prata'),
  ('selo_viajante_ouro',     15, 'Selo Viajante: Ouro'),
  ('selo_viajante_lenda',    20, 'Selo Viajante: Lenda'),
  ('selo_anfitriao_bronze',   3, 'Selo Anfitrião (competitivas criadas como host, com resultado publicado): Bronze'),
  ('selo_anfitriao_prata',   15, 'Selo Anfitrião: Prata'),
  ('selo_anfitriao_ouro',    40, 'Selo Anfitrião: Ouro'),
  ('selo_anfitriao_lenda',  100, 'Selo Anfitrião: Lenda'),
  ('selo_presenca_bronze',   10, 'Selo Presença (lobbies de qualquer tipo em que confirmou e largou): Bronze'),
  ('selo_presenca_prata',    50, 'Selo Presença: Prata'),
  ('selo_presenca_ouro',    150, 'Selo Presença: Ouro'),
  ('selo_presenca_lenda',   400, 'Selo Presença: Lenda'),
  ('selo_dupla_bronze',       1, 'Selo Dupla (vitórias em corrida em time): Bronze'),
  ('selo_dupla_prata',        5, 'Selo Dupla: Prata'),
  ('selo_dupla_ouro',        15, 'Selo Dupla: Ouro'),
  ('selo_dupla_lenda',       40, 'Selo Dupla: Lenda');

-- ---------------------------------------------------------------------------
-- 2. Corrida em time: o time vencedor
-- ---------------------------------------------------------------------------

-- Mesma conta de pontuarTimes (src/lib/times.ts): cada piloto que terminou leva
-- 25 × (N − posição) ÷ (N − 1) entre os N que terminaram; dupla soma, trio é a média × 2.
-- Desempate: o melhor piloto; persistindo, o número do time. Sem ninguém do time
-- terminando, o time não vence. Null se o lobby não tem resultado.
create function corrida_time_vencedor(p_lobby uuid) returns smallint
language sql stable security definer set search_path = public as $$
  with fin as (
    select r.piloto_id,
           row_number() over (order by r.posicao) as pos,
           count(*) over () as n
    from corrida c
    join resultado_corrida r on r.corrida_id = c.id
    where c.lobby_id = p_lobby and r.status = 'FIN' and r.posicao is not null
  ),
  pts as (
    select i.time_numero, f.pos,
           case when f.pos is null then 0
                when f.n <= 1 then 25
                else 25.0 * (f.n - f.pos) / (f.n - 1) end as pontos
    from inscricao i
    left join fin f on f.piloto_id = i.piloto_id
    where i.lobby_id = p_lobby and i.time_numero is not null
  ),
  tim as (
    select time_numero,
           case when count(*) > 2 then avg(pontos) * 2 else sum(pontos) end as pontos,
           min(pos) as melhor
    from pts
    group by time_numero
  )
  select time_numero from tim
  where melhor is not null
  order by pontos desc, melhor, time_numero
  limit 1
$$;

revoke execute on function corrida_time_vencedor(uuid) from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 3. Campeonato: classificação sem a conferência de membro (uso interno)
-- ---------------------------------------------------------------------------

-- Copiada de 20261009020000_campeonato.sql, sem o "eh_membro_ativo".
create function campeonato_classificacao_interna(p_campeonato uuid)
returns table (
  grupo integer, posicao integer, piloto_id uuid, psn_id text, avatar_caminho text,
  pontos integer, vitorias integer, etapas jsonb
)
language sql stable security definer set search_path = public as $$
  with c as (
    select * from campeonato where id = p_campeonato
  ),
  res as (
    select cl.etapa, r.piloto_id, r.status, r.posicao,
           count(*) over (partition by co.id) as no_resultado
    from c
    join campeonato_lobby cl on cl.campeonato_id = c.id
    join lobby l on l.id = cl.lobby_id and l.estado = 'publicado'
    join corrida co on co.lobby_id = l.id
    join resultado_corrida r on r.corrida_id = co.id
    where r.status <> 'DNS' and r.piloto_id is not null
  ),
  pts as (
    select res.etapa, res.piloto_id, res.status, res.posicao,
           -- valida: terminou, num lobby com o mínimo de pilotos no resultado
           res.status = 'FIN' and res.no_resultado >= param('campeonato_minimo_pilotos') as valida,
           case when res.status = 'FIN' and res.no_resultado >= param('campeonato_minimo_pilotos')
                then coalesce(c.pontos[res.posicao], 0) else 0 end as pts
    from res, c
  ),
  soma as (
    select ci.piloto_id, ci.inscrito_em,
           case when c.separacao = 'pi' then ci.numero else 1 end::integer as grupo,
           coalesce(sum(pts.pts), 0)::integer as pontos,
           count(*) filter (where pts.valida and pts.posicao = 1)::integer as vitorias,
           min(pts.posicao) filter (where pts.valida) as melhor,
           coalesce(jsonb_object_agg(pts.etapa::text,
                      jsonb_build_object('pos', pts.posicao, 'status', pts.status, 'pts', pts.pts))
                    filter (where pts.etapa is not null), '{}') as etapas
    from c
    join campeonato_inscricao ci on ci.campeonato_id = c.id and not ci.reserva and ci.numero is not null
    left join pts on pts.piloto_id = ci.piloto_id
    group by ci.piloto_id, ci.inscrito_em, c.separacao, ci.numero
  )
  select s.grupo,
         row_number() over (partition by s.grupo
                            order by s.pontos desc, s.vitorias desc, s.melhor nulls last, s.inscrito_em)::integer,
         s.piloto_id, p.psn_id, p.avatar_caminho, s.pontos, s.vitorias, s.etapas
  from soma s
  join piloto p on p.id = s.piloto_id
  order by 1, 2
$$;

revoke execute on function campeonato_classificacao_interna(uuid) from public, anon, authenticated;

-- A do site continua só para os membros do paddock.
create or replace function campeonato_classificacao(p_campeonato uuid)
returns table (
  grupo integer, posicao integer, piloto_id uuid, psn_id text, avatar_caminho text,
  pontos integer, vitorias integer, etapas jsonb
)
language sql stable security definer set search_path = public as $$
  select k.* from campeonato_classificacao_interna(p_campeonato) k
  where exists (select 1 from campeonato c where c.id = p_campeonato and eh_membro_ativo(c.paddock_id))
$$;

-- ---------------------------------------------------------------------------
-- 4. Indicadores do perfil
-- ---------------------------------------------------------------------------

-- O usuário enxerga os selos: o administrador sempre; os outros com modulo_selos = 1.
create function ve_selos() returns boolean
language sql stable security definer set search_path = public as $$
  select eh_administrador() or coalesce(param('modulo_selos'), 0) >= 1
$$;

revoke execute on function ve_selos() from public, anon;
grant  execute on function ve_selos() to authenticated;

-- Os números por trás dos selos de um piloto (seção 40.2) e os títulos (40.3).
-- Competitiva = corrida que valeu PI (tipo final competitiva, cálculo completo): a que
-- virou amistosa por falta de pilotos e a etapa de campeonato ficam de fora.
-- Null para quem não enxerga os selos.
create function perfil_indicadores(p_piloto uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v jsonb;
begin
  if not ve_selos() or not exists (select 1 from piloto where id = p_piloto) then
    return null;
  end if;

  with comp as (
    select c.id, c.ordem, c.lobby_id, r.status, r.posicao, r.melhor_volta_ms
    from corrida c
    join resultado_corrida r on r.corrida_id = c.id
    where c.tipo_final = 'competitiva' and c.modo_pi = 'completo' and r.piloto_id = p_piloto
  ),
  -- Sequência limpa: a falta (DNS) também quebra, inclusive na competitiva que virou amistosa.
  seq as (
    select r.status,
           row_number() over (order by c.ordem)
             - row_number() over (partition by r.status = 'FIN' order by c.ordem) as ilha
    from corrida c
    join resultado_corrida r on r.corrida_id = c.id
    where r.piloto_id = p_piloto and c.modo_pi in ('completo', 'so_dns')
      and (c.tipo_final = 'competitiva' or r.status = 'DNS')
  )
  select jsonb_build_object(
    'marcos', jsonb_build_object(
      'largada',   (select count(*) from comp where status <> 'DNS'),
      'vencedor',  (select count(*) from comp where status = 'FIN' and posicao = 1),
      'podio',     (select count(*) from comp where status = 'FIN' and posicao <= 3),
      'sequencia', coalesce((select max(n) from (select count(*) as n from seq where status = 'FIN' group by ilha) t), 0),
      -- Volta roxa: a menor volta gravada entre quem terminou ou abandonou; empate vale para os dois.
      'volta',     (select count(*) from comp k
                    where k.status in ('FIN', 'DNF') and k.melhor_volta_ms is not null
                      and k.melhor_volta_ms = (select min(r2.melhor_volta_ms) from resultado_corrida r2
                                               where r2.corrida_id = k.id and r2.status in ('FIN', 'DNF'))),
      'viajante',  (select count(distinct lower(btrim(l.pista))) from comp k join lobby l on l.id = k.lobby_id
                    where k.status <> 'DNS'),
      'anfitriao', (select count(*) from corrida c join lobby l on l.id = c.lobby_id
                    where l.host_id = p_piloto and c.tipo_final = 'competitiva' and c.modo_pi = 'completo'
                      and c.publicado_em is not null),
      -- Presença: lobby de qualquer tipo que já começou, com o piloto no grid e confirmado; falta não conta.
      'presenca',  (select count(*) from inscricao i join lobby l on l.id = i.lobby_id
                    where i.piloto_id = p_piloto and i.situacao = 'grid' and i.presenca_confirmada_em is not null
                      and l.estado <> 'cancelado' and l.horario_largada <= now()
                      and not exists (select 1 from corrida c join resultado_corrida r on r.corrida_id = c.id
                                      where c.lobby_id = l.id and r.piloto_id = p_piloto and r.status = 'DNS')),
      'dupla',     (select count(*) from inscricao i join lobby l on l.id = i.lobby_id
                    where i.piloto_id = p_piloto and i.time_numero is not null
                      and l.formato_time is not null and l.estado <> 'cancelado'
                      and corrida_time_vencedor(l.id) = i.time_numero)),
    'titulos', jsonb_build_object(
      -- Campeão: 1º do seu grupo num campeonato terminado, com pontos e pelo menos 2 etapas com resultado.
      'campeao',   coalesce((
                     select jsonb_agg(jsonb_build_object(
                              'campeonato_id', c.id, 'nome', c.nome, 'paddock_id', c.paddock_id, 'sigla', pd.sigla,
                              'separacao', c.separacao, 'grupo', k.grupo, 'encerrado_em', c.encerrado_em)
                            order by c.encerrado_em desc)
                     from campeonato c
                     join paddock pd on pd.id = c.paddock_id
                     cross join lateral campeonato_classificacao_interna(c.id) k
                     where c.encerrado_em is not null and k.piloto_id = p_piloto and k.posicao = 1 and k.pontos > 0
                       and (select count(distinct cl.etapa) from campeonato_lobby cl join lobby l on l.id = cl.lobby_id
                            where cl.campeonato_id = c.id and l.estado = 'publicado') >= 2), '[]'::jsonb),
      -- Ignição: turnos fechados no top 10% (a classificação inicial, turno 0, não conta).
      'ignicao',   coalesce((select jsonb_agg(t.turno_numero order by t.turno_numero desc) from turno_classificacao t
                             where t.piloto_id = p_piloto and t.divisao_nova = 'ignicao' and t.turno_numero >= 1), '[]'::jsonb),
      -- Zebra: venceu a competitiva com PI menor que o dos outros dois do pódio (PI de antes da corrida).
      'zebra',     (select count(*) from comp k
                    join historico_pi h on h.corrida_id = k.id and h.piloto_id = p_piloto
                    where k.status = 'FIN' and k.posicao = 1
                      and h.pi_antes < (select min(h2.pi_antes) from resultado_corrida r2
                                        join historico_pi h2 on h2.corrida_id = r2.corrida_id and h2.piloto_id = r2.piloto_id
                                        where r2.corrida_id = k.id and r2.status = 'FIN' and r2.posicao in (2, 3))))
  ) into v;
  return v;
end
$$;

revoke execute on function perfil_indicadores(uuid) from public, anon;
grant  execute on function perfil_indicadores(uuid) to authenticated;
