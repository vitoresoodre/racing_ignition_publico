-- Racing Ignition — nota da carta (16/10, decidido com o Vitor; seção 51.2 da especificação)
--
-- A carta ganha uma nota de 40 a 99, média ponderada de 4 pilares (cada um de 40 a 99):
-- Posição (40%), Velocidade (30%), Segurança (20%) e Experiência (10%). Só competitivas que
-- valeram PI (tipo final competitiva e cálculo completo), como as insígnias (seção 40.1).
-- Calculada na leitura: nada guardado. O fator do grid no PI (seção 51.1) fica para depois do
-- Turno 1; aqui a Posição usa o PI de hoje e nada muda no cálculo do PI.
--
-- 1. Parâmetros (módulo, pesos, escala, regras de cada pilar) e pode_nota_carta().
-- 2. nota_carta(p_piloto): interna, só chamada por carta_piloto.
-- 3. carta_piloto: igual a 20261014060000_carta_material_plano.sql, mais a chave 'nota'
--    (null para quem não enxerga a nota ou para quem ainda não tem competitiva).
--
-- Percentil (decidido com o Vitor em 16/10): comparado com os pilotos do ranking
-- (piloto_no_ranking: competitiva nos últimos 30 dias). Quem está fora do ranking também tem
-- nota, contra o mesmo grupo. Percentil = (outros abaixo + metade dos empatados) ÷ outros.

insert into parametros (chave, valor, descricao) values
  ('modulo_nota_carta', 0, 'Nota da carta e os 4 pilares no lugar dos seis números (seção 51.2): 0 = só o administrador; 1 = todos'),
  ('nota_peso_posicao', 40, 'Nota da carta: peso do pilar Posição (%)'),
  ('nota_peso_velocidade', 30, 'Nota da carta: peso do pilar Velocidade (%)'),
  ('nota_peso_seguranca', 20, 'Nota da carta: peso do pilar Segurança (%)'),
  ('nota_peso_experiencia', 10, 'Nota da carta: peso do pilar Experiência (%)'),
  ('nota_minima', 40, 'Nota da carta: piso da nota e de cada pilar'),
  ('nota_maxima', 99, 'Nota da carta: teto da nota e de cada pilar'),
  ('nota_velocidade_voltas_min', 3, 'Velocidade: melhores voltas registradas para a corrida contar'),
  ('nota_velocidade_corridas_min', 3, 'Velocidade: corridas com volta para o piloto ter o pilar (abaixo, o neutro)'),
  ('nota_velocidade_teto_pct', 15, 'Velocidade: teto da distância até a melhor volta da corrida (%)'),
  ('nota_velocidade_neutra', 70, 'Velocidade: valor de quem tem poucas corridas com volta'),
  ('nota_seguranca_dnf', 15, 'Segurança: pontos perdidos por DNF ou DSQ a cada 10 corridas'),
  ('nota_seguranca_incidente', 25, 'Segurança: pontos perdidos por incidente procedente contra o piloto a cada 10 corridas'),
  ('nota_seguranca_corridas_min', 10, 'Segurança: divide por pelo menos este número de corridas (quem correu pouco não despenca)'),
  ('nota_exp_corridas', 50, 'Experiência: corridas para a parte das corridas chegar ao teto'),
  ('nota_exp_categorias', 5, 'Experiência: categorias para a parte das categorias chegar ao teto'),
  ('nota_exp_pistas', 15, 'Experiência: pistas para a parte das pistas chegar ao teto'),
  ('nota_exp_peso_corridas', 40, 'Experiência: peso das corridas (%)'),
  ('nota_exp_peso_categorias', 30, 'Experiência: peso das categorias (%)'),
  ('nota_exp_peso_pistas', 30, 'Experiência: peso das pistas (%)');

create function pode_nota_carta() returns boolean
language sql stable security definer set search_path = public as $$
  select eh_administrador() or coalesce(param('modulo_nota_carta'), 0) >= 1
$$;

revoke execute on function pode_nota_carta() from public, anon;
grant  execute on function pode_nota_carta() to authenticated;

-- A nota e os 4 pilares de um piloto; null sem nenhuma competitiva que valeu PI.
create function nota_carta(p_piloto uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_min      numeric := param('nota_minima');
  v_faixa    numeric := param('nota_maxima') - param('nota_minima');
  v_pi       numeric;
  v_corridas integer;
  v_ruins    integer;
  v_cats     integer;
  v_pistas   integer;
  v_incid    integer;
  v_nvolta   integer;
  v_gap      numeric;
  v_abaixo   numeric;
  v_outros   integer;
  v_posicao  numeric;
  v_veloc    numeric;
  v_segur    numeric;
  v_exper    numeric;
  v_pesos    numeric := param('nota_peso_posicao') + param('nota_peso_velocidade')
                        + param('nota_peso_seguranca') + param('nota_peso_experiencia');
begin
  select pi into v_pi from piloto where id = p_piloto;
  if not found then
    return null;
  end if;

  select count(*), count(*) filter (where r.status in ('DNF', 'DSQ')),
         count(distinct l.categoria), count(distinct l.pista)
    into v_corridas, v_ruins, v_cats, v_pistas
  from corrida c
  join resultado_corrida r on r.corrida_id = c.id
  join lobby l on l.id = c.lobby_id
  where c.tipo_final = 'competitiva' and c.modo_pi = 'completo'
    and r.piloto_id = p_piloto and r.status <> 'DNS';

  if v_corridas = 0 then
    return null;
  end if;

  -- Incidente procedente contra o piloto (o que ele abriu nunca conta), só em competitiva que valeu PI.
  select count(*) into v_incid
  from incidente k
  join corrida c on c.lobby_id = k.lobby_id
  where k.apontado_id = p_piloto and k.estado in ('advertencia', 'penalidade', 'dsq')
    and c.tipo_final = 'competitiva' and c.modo_pi = 'completo';

  -- Posição: o PI de hoje entre os pilotos do ranking.
  select count(*) filter (where q.pi < v_pi) + 0.5 * count(*) filter (where q.pi = v_pi), count(*)
    into v_abaixo, v_outros
  from piloto q
  where q.id <> p_piloto
    and piloto_no_ranking(q.removido_em, q.ultima_competitiva_em, q.corridas_competitivas, q.status_pi);
  v_posicao := v_min + v_faixa * case when v_outros > 0 then v_abaixo / v_outros else 0.5 end;

  -- Velocidade: distância média (%) até a melhor volta de cada corrida com voltas suficientes;
  -- menor distância é melhor ("abaixo" são os mais lentos do grupo).
  with comp as (
    select r.corrida_id, r.piloto_id, r.melhor_volta_ms
    from corrida c
    join resultado_corrida r on r.corrida_id = c.id
    where c.tipo_final = 'competitiva' and c.modo_pi = 'completo'
      and r.status <> 'DNS' and r.melhor_volta_ms is not null
  ), melhor as (
    select corrida_id, min(melhor_volta_ms) as ms
    from comp
    group by corrida_id
    having count(*) >= param('nota_velocidade_voltas_min')
  ), gap as (
    select c.piloto_id, count(*) as n,
           avg(least(param('nota_velocidade_teto_pct'), 100.0 * (c.melhor_volta_ms - m.ms) / m.ms)) as g
    from comp c
    join melhor m using (corrida_id)
    group by c.piloto_id
  ), meu as (
    select coalesce((select n from gap where piloto_id = p_piloto), 0) as n,
           (select g from gap where piloto_id = p_piloto) as g
  )
  select meu.n, meu.g,
         count(gp.piloto_id) filter (where gp.g > meu.g) + 0.5 * count(gp.piloto_id) filter (where gp.g = meu.g),
         count(gp.piloto_id)
    into v_nvolta, v_gap, v_abaixo, v_outros
  from meu
  left join (gap gp join piloto q on q.id = gp.piloto_id)
    on q.id <> p_piloto and gp.n >= param('nota_velocidade_corridas_min')
   and piloto_no_ranking(q.removido_em, q.ultima_competitiva_em, q.corridas_competitivas, q.status_pi)
  group by meu.n, meu.g;

  v_veloc := case
    when v_nvolta < param('nota_velocidade_corridas_min') then param('nota_velocidade_neutra')
    else v_min + v_faixa * case when v_outros > 0 then v_abaixo / v_outros else 0.5 end
  end;

  -- Segurança: escala fixa, a cada 10 corridas (dividindo por pelo menos nota_seguranca_corridas_min).
  v_segur := greatest(v_min, param('nota_maxima')
    - param('nota_seguranca_dnf') * 10.0 * v_ruins / greatest(v_corridas, param('nota_seguranca_corridas_min'))
    - param('nota_seguranca_incidente') * 10.0 * v_incid / greatest(v_corridas, param('nota_seguranca_corridas_min')));

  -- Experiência: corridas, categorias e pistas, cada parte com teto 1.
  v_exper := v_min + v_faixa * (
      param('nota_exp_peso_corridas') * least(1, v_corridas / param('nota_exp_corridas'))
    + param('nota_exp_peso_categorias') * least(1, v_cats / param('nota_exp_categorias'))
    + param('nota_exp_peso_pistas') * least(1, v_pistas / param('nota_exp_pistas'))
  ) / (param('nota_exp_peso_corridas') + param('nota_exp_peso_categorias') + param('nota_exp_peso_pistas'));

  return jsonb_build_object(
    'nota', round((param('nota_peso_posicao') * v_posicao + param('nota_peso_velocidade') * v_veloc
                   + param('nota_peso_seguranca') * v_segur + param('nota_peso_experiencia') * v_exper) / v_pesos),
    'posicao', round(v_posicao),
    'velocidade', round(v_veloc),
    'seguranca', round(v_segur),
    'experiencia', round(v_exper),
    'velocidade_neutra', v_nvolta < param('nota_velocidade_corridas_min'));
end
$$;

revoke execute on function nota_carta(uuid) from public, anon, authenticated;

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
    -- Material fixado pelo administrador vale para todos; senão, o do plano (seção 48.3).
    'material', case when p.carta_material is not null and carta_material_permitido(p_piloto, p.carta_material)
                     then p.carta_material::text
                     when coalesce(param('modulo_planos'), 0) >= 1 or eh_administrador()
                     then plano_vigente(p_piloto)::text else 'piloto' end,
    'numeros', v,
    -- Nota da carta (seção 51.2): só para quem enxerga; sem competitiva, a carta mostra "—".
    've_nota', pode_nota_carta(),
    'nota', case when pode_nota_carta() then nota_carta(p_piloto) end,
    'faixa', carta_faixa(p_piloto),
    -- Tirar o fundo (seção 48.1a): a recortada só vale com a opção ligada, com foto e no plano.
    'foto_sem_fundo', case when p.carta_sem_fundo and p.avatar_caminho is not null
                                and p.avatar_sem_fundo_caminho is not null and pode_tirar_fundo(p_piloto)
                           then p.avatar_sem_fundo_caminho end,
    'pode_tirar_fundo', pode_tirar_fundo(p_piloto),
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
