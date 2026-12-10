-- Faixa da carta com o Top 2 e o Top 3 (seção 48.5, pedido do Vitor em 05/11): o 2º e o 3º de
-- cada divisão no fechamento do turno, pelos troféus de divisão (tabela `trofeu`, posições 2 e 3),
-- com o mesmo prazo das outras conquistas (`lideres_cartao_dias`). O Top 1 continua vindo de
-- `turno_lider`. Na tela, prateada (Top 2) e bronze (Top 3).
-- Igual a 20261104000000_evento_fixo.sql, mais o bloco dos troféus.

create or replace function carta_faixa(p_piloto uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  with prazo as (
    select now() - make_interval(days => greatest(coalesce(param('lideres_cartao_dias'), 7), 0)::integer) as desde
  ),
  conquista as (
    select 'top1' as tipo, tl.divisao::text as divisao, tl.turno_numero as turno, null::text as nome,
           tl.criado_em as em, false as ate_turno_seguinte
    from turno_lider tl
    where tl.piloto_id = p_piloto and tl.tipo = 'top1'
    union all
    select 'top' || t.posicao, t.categoria, t.turno_numero, null, t.criado_em, false
    from trofeu t
    where t.piloto_id = p_piloto and t.posicao in (2, 3)
      and t.categoria in ('ignicao', 'combustao', 'chama', 'faisca')
    union all
    select 'progressao', null, tl.turno_numero, null, tl.criado_em, false
    from turno_lider tl
    where tl.piloto_id = p_piloto and tl.tipo = 'progressao'
    union all
    select 'evento', null, null, e.nome, s.ganho_em,
           e.serie_id is not null and not exists (
             select 1 from turno t where t.numero = e.turno_numero + 1 and t.fechado_em is not null)
    from evento_selo s
    join evento e on e.id = s.evento_id
    where s.piloto_id = p_piloto
    union all
    -- Campeão como no título (perfil_indicadores): 1º do seu grupo, com pontos e 2 etapas com resultado.
    select 'campeonato', null, null, c.nome, c.encerrado_em, false
    from campeonato c
    cross join lateral campeonato_classificacao_interna(c.id) k
    where c.encerrado_em is not null and c.encerrado_em > (select desde from prazo)
      and k.piloto_id = p_piloto and k.posicao = 1 and k.pontos > 0
      and (select count(distinct cl.etapa) from campeonato_lobby cl join lobby l on l.id = cl.lobby_id
           where cl.campeonato_id = c.id and l.estado = 'publicado') >= 2
  )
  select jsonb_build_object('tipo', tipo, 'divisao', divisao, 'turno', turno, 'nome', nome, 'em', em)
  from conquista
  where em > (select desde from prazo) or ate_turno_seguinte
  order by em desc
  limit 1
$$;

revoke execute on function carta_faixa(uuid) from public, anon, authenticated;
