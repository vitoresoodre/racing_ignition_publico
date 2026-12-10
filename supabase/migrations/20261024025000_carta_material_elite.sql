-- Racing Ignition — o Piloto Elite escolhe o material da carta (24/10, pedido do Vitor; seção 48.3b)
--
-- "Coloca para todos os pilotos que são Elite a opção de alterar o material da carta, mas como
-- padrão todos eles vão para o material Elite." Com modulo_planos = 0 a carta de todos era a do
-- Piloto (seção 48.3); agora o Elite fica com a Elite por padrão, mesmo sem as cotas por plano, e
-- pode trocar por outro material até o nível do plano (Piloto, Plus ou Elite). O Líder e o Líder
-- Plus também ficam com a Elite enquanto modulo_planos = 0 (quem sobe do Elite não perde a carta);
-- com as cotas ligadas, cada um vê a do próprio plano. Só o Elite escolhe.
--
-- 1. material_da_carta(p_piloto): a regra do material num lugar só (carta_piloto e cartas_mini).
-- 2. definir_carta_material: o administrador (como antes) ou o próprio piloto, se for Elite.
-- 3. carta_piloto: igual a 20261016000000_nota_carta.sql, só o 'material' passa por material_da_carta.
-- 4. cartas_mini: igual a 20261017000000_cartas_mini.sql, idem.

create function material_da_carta(p_piloto uuid) returns text
language sql stable security definer set search_path = public as $$
  select case
    -- Material escolhido (pelo administrador ou pelo Elite) vale para todos, até o nível do plano.
    when p.carta_material is not null and carta_material_permitido(p.id, p.carta_material)
      then p.carta_material::text
    when coalesce(param('modulo_planos'), 0) >= 1 or eh_administrador()
      then plano_vigente(p.id)::text
    -- Sem as cotas por plano: Elite e acima (Líder, Líder Plus) ficam com a Elite; os outros, Piloto.
    when nivel_plano(plano_vigente(p.id)) >= nivel_plano('elite') then 'elite'
    else 'piloto' end
  from piloto p
  where p.id = p_piloto
$$;

revoke execute on function material_da_carta(uuid) from public, anon;
grant  execute on function material_da_carta(uuid) to authenticated;

create or replace function definir_carta_material(p_piloto uuid, p_material plano_piloto) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not exists (select 1 from piloto where id = p_piloto) then
    raise exception 'Piloto não encontrado.';
  end if;
  if not eh_administrador()
     and (p_piloto is distinct from usuario_atual() or plano_vigente(p_piloto) <> 'elite') then
    raise exception 'Só o administrador ou o próprio piloto Elite escolhe o material da carta.';
  end if;
  if p_material is not null and not carta_material_permitido(p_piloto, p_material) then
    raise exception 'Esse material é de um plano acima do plano do piloto.';
  end if;
  update piloto set carta_material = p_material where id = p_piloto;
end
$$;

revoke execute on function definir_carta_material(uuid, plano_piloto) from public, anon;
grant  execute on function definir_carta_material(uuid, plano_piloto) to authenticated;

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
    -- Seções 48.3, 48.3a e 48.3b.
    'material', material_da_carta(p_piloto),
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

create or replace function cartas_mini(p_pilotos uuid[])
returns table (piloto_id uuid, divisao divisao, sem_foto text, material text, avatar_caminho text,
               foto_sem_fundo text, ve_nota boolean, nota integer)
language sql stable security definer set search_path = public as $$
  with
  -- No máximo 100 pilotos por chamada (grid de 16, fila e resultado cabem com folga).
  alvo as (
    select q.* from piloto q
    where q.id = any (p_pilotos[1:100]) and pode_carta()
  ),
  ve as (select pode_nota_carta() as ve),
  -- Competitivas que valeram PI, sem DNS (as mesmas de nota_carta); só se alguém vai ver a nota.
  comp as (
    select r.corrida_id, r.piloto_id, r.status, r.melhor_volta_ms, l.categoria, l.pista
    from corrida c
    join resultado_corrida r on r.corrida_id = c.id
    join lobby l on l.id = c.lobby_id
    where c.tipo_final = 'competitiva' and c.modo_pi = 'completo' and r.status <> 'DNS'
      and (select ve from ve) and exists (select 1 from alvo)
  ),
  ranking as (
    select q.id, q.pi from piloto q
    where (select ve from ve) and exists (select 1 from alvo)
      and piloto_no_ranking(q.removido_em, q.ultima_competitiva_em, q.corridas_competitivas, q.status_pi)
  ),
  melhor as (
    select corrida_id, min(melhor_volta_ms) as ms
    from comp
    where melhor_volta_ms is not null
    group by corrida_id
    having count(*) >= param('nota_velocidade_voltas_min')
  ),
  gap as (
    select c.piloto_id, count(*) as n,
           avg(least(param('nota_velocidade_teto_pct'), 100.0 * (c.melhor_volta_ms - m.ms) / m.ms)) as g
    from comp c
    join melhor m using (corrida_id)
    where c.melhor_volta_ms is not null
    group by c.piloto_id
  ),
  -- O grupo da Velocidade: quem está no ranking e tem corridas com volta suficientes.
  gap_grupo as (
    select gp.piloto_id, gp.g
    from gap gp
    join ranking k on k.id = gp.piloto_id
    where gp.n >= param('nota_velocidade_corridas_min')
  ),
  base as (
    select a.id, a.pi, count(*) as corridas,
           count(*) filter (where c.status in ('DNF', 'DSQ')) as ruins,
           count(distinct c.categoria) as cats, count(distinct c.pista) as pistas
    from alvo a
    join comp c on c.piloto_id = a.id
    group by a.id, a.pi
  ),
  incid as (
    select k.apontado_id as id, count(*) as n
    from incidente k
    join corrida c on c.lobby_id = k.lobby_id
    where k.apontado_id in (select id from base) and k.estado in ('advertencia', 'penalidade', 'dsq')
      and c.tipo_final = 'competitiva' and c.modo_pi = 'completo'
    group by k.apontado_id
  ),
  pilares as (
    select b.id,
      -- Posição: o PI de hoje entre os outros do ranking.
      param('nota_minima') + (param('nota_maxima') - param('nota_minima')) * coalesce((
        select (count(*) filter (where k.pi < b.pi) + 0.5 * count(*) filter (where k.pi = b.pi)) / nullif(count(*), 0)
        from ranking k where k.id <> b.id), 0.5) as posicao,
      -- Velocidade: poucas corridas com volta, o neutro; senão, o percentil da distância (menor é melhor).
      case when coalesce(gm.n, 0) < param('nota_velocidade_corridas_min') then param('nota_velocidade_neutra')
           else param('nota_minima') + (param('nota_maxima') - param('nota_minima')) * coalesce((
             select (count(*) filter (where gg.g > gm.g) + 0.5 * count(*) filter (where gg.g = gm.g)) / nullif(count(*), 0)
             from gap_grupo gg where gg.piloto_id <> b.id), 0.5)
      end as velocidade,
      -- Segurança: escala fixa, a cada 10 corridas (com o piso de corridas no divisor).
      greatest(param('nota_minima'), param('nota_maxima')
        - param('nota_seguranca_dnf') * 10.0 * b.ruins / greatest(b.corridas, param('nota_seguranca_corridas_min'))
        - param('nota_seguranca_incidente') * 10.0 * coalesce(i.n, 0) / greatest(b.corridas, param('nota_seguranca_corridas_min'))
      ) as seguranca,
      -- Experiência: corridas, categorias e pistas, cada parte com teto 1.
      param('nota_minima') + (param('nota_maxima') - param('nota_minima')) * (
          param('nota_exp_peso_corridas') * least(1, b.corridas / param('nota_exp_corridas'))
        + param('nota_exp_peso_categorias') * least(1, b.cats / param('nota_exp_categorias'))
        + param('nota_exp_peso_pistas') * least(1, b.pistas / param('nota_exp_pistas'))
      ) / (param('nota_exp_peso_corridas') + param('nota_exp_peso_categorias') + param('nota_exp_peso_pistas')) as experiencia
    from base b
    left join gap gm on gm.piloto_id = b.id
    left join incid i on i.id = b.id
  )
  select a.id, a.divisao, a.carta_sem_foto,
         -- Material como em carta_piloto (seções 48.3, 48.3a e 48.3b).
         material_da_carta(a.id),
         a.avatar_caminho,
         -- A recortada só vale com a opção ligada, com foto e no plano (seção 48.1a).
         case when a.carta_sem_fundo and a.avatar_caminho is not null
                   and a.avatar_sem_fundo_caminho is not null and pode_tirar_fundo(a.id)
              then a.avatar_sem_fundo_caminho end,
         (select ve from ve),
         case when (select ve from ve) then
           round((param('nota_peso_posicao') * p.posicao + param('nota_peso_velocidade') * p.velocidade
                  + param('nota_peso_seguranca') * p.seguranca + param('nota_peso_experiencia') * p.experiencia)
                 / (param('nota_peso_posicao') + param('nota_peso_velocidade')
                    + param('nota_peso_seguranca') + param('nota_peso_experiencia')))::integer
         end
  from alvo a
  left join pilares p on p.id = a.id
$$;

revoke execute on function cartas_mini(uuid[]) from public, anon;
grant  execute on function cartas_mini(uuid[]) to authenticated;
