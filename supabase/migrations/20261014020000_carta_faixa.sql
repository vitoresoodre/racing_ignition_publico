-- Racing Ignition — Carta do Piloto, etapa 3: faixa de conquista (14/10; seção 48.5)
--
-- Faixa dourada sobre a carta, entre a foto e o nome, para qualquer plano (é ganha correndo).
-- Conquistas: Top 1 da divisão e Maior progressão (turno_lider, seção 40.8), campeão de evento
-- (evento_selo, seção 42) e campeão de campeonato (o título Campeão da seção 40.3).
-- Fica enquanto o cartão dos líderes estaria no ar (lideres_cartao_dias, contados de quando a
-- conquista foi ganha) ou até a próxima conquista: vale a mais recente dentro do prazo.
--
-- 1. carta_faixa(p_piloto): a conquista da faixa, ou null. Interna (só carta_piloto chama).
-- 2. carta_piloto: igual a 20261014010000_carta_materiais.sql, mais 'faixa'.

create function carta_faixa(p_piloto uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  with prazo as (
    select now() - make_interval(days => greatest(coalesce(param('lideres_cartao_dias'), 7), 0)::integer) as desde
  ),
  conquista as (
    select 'top1' as tipo, tl.divisao::text as divisao, tl.turno_numero as turno, null::text as nome, tl.criado_em as em
    from turno_lider tl
    where tl.piloto_id = p_piloto and tl.tipo = 'top1'
    union all
    select 'progressao', null, tl.turno_numero, null, tl.criado_em
    from turno_lider tl
    where tl.piloto_id = p_piloto and tl.tipo = 'progressao'
    union all
    select 'evento', null, null, e.nome, s.ganho_em
    from evento_selo s
    join evento e on e.id = s.evento_id
    where s.piloto_id = p_piloto
    union all
    -- Campeão como no título (perfil_indicadores): 1º do seu grupo, com pontos e 2 etapas com resultado.
    select 'campeonato', null, null, c.nome, c.encerrado_em
    from campeonato c
    cross join lateral campeonato_classificacao_interna(c.id) k
    where c.encerrado_em is not null and c.encerrado_em > (select desde from prazo)
      and k.piloto_id = p_piloto and k.posicao = 1 and k.pontos > 0
      and (select count(distinct cl.etapa) from campeonato_lobby cl join lobby l on l.id = cl.lobby_id
           where cl.campeonato_id = c.id and l.estado = 'publicado') >= 2
  )
  select jsonb_build_object('tipo', tipo, 'divisao', divisao, 'turno', turno, 'nome', nome, 'em', em)
  from conquista
  where em > (select desde from prazo)
  order by em desc
  limit 1
$$;

revoke execute on function carta_faixa(uuid) from public, anon, authenticated;

create or replace function carta_piloto(p_piloto uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  p piloto;
  v jsonb;
begin
  if not pode_carta() then
    return null;
  end if;
  select * into p from piloto where id = p_piloto;
  if not found then
    return null;
  end if;

  with comp as (
    select r.status, r.posicao, r.posicao_largada
    from corrida c
    join resultado_corrida r on r.corrida_id = c.id
    where c.tipo_final = 'competitiva' and c.modo_pi = 'completo' and r.piloto_id = p_piloto
      and r.status <> 'DNS'
  )
  select jsonb_build_object(
    'corridas',   (select count(*) from comp),
    'vitorias',   (select count(*) from comp where status = 'FIN' and posicao = 1),
    'podios',     (select count(*) from comp where status = 'FIN' and posicao <= 3),
    -- Pole como no bônus do PI (seção 46.2): largou em 1º; desclassificado não conta.
    'poles',      (select count(*) from comp where posicao_largada = 1 and status <> 'DSQ'),
    'terminadas', (select count(*) from comp where status = 'FIN'),
    -- Só as subidas de quem terminou (perder posição não desconta; decisão de 14/10).
    'posicoes',   (select coalesce(sum(posicao_largada - posicao), 0) from comp
                   where status = 'FIN' and posicao_largada is not null and posicao_largada > posicao)
  ) into v;

  return jsonb_build_object(
    'divisao', p.divisao,
    'sem_foto', p.carta_sem_foto,
    'material', case when coalesce(param('modulo_planos'), 0) >= 1 or eh_administrador()
                     then plano_vigente(p_piloto)::text else 'piloto' end,
    'numeros', v,
    'faixa', carta_faixa(p_piloto),
    'paddock', (select jsonb_build_object('id', pd.id, 'nome', pd.nome, 'sigla', pd.sigla,
                                          'escudo_caminho', pd.escudo_caminho)
                from paddock_membro m
                join paddock pd on pd.id = m.paddock_id
                where m.piloto_id = p_piloto and pd.estado = 'ativo' and ve_modulo_paddock()
                order by (m.papel = 'lider') desc, m.entrou_em
                limit 1));
end
$$;

revoke execute on function carta_piloto(uuid) from public, anon;
grant  execute on function carta_piloto(uuid) to authenticated;
