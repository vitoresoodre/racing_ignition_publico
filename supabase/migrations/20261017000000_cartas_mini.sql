-- Racing Ignition — micro carta no grid do lobby (17/10, pedido do Vitor; seção 52 da especificação)
--
-- A página do lobby mostra, em cada linha do grid, da fila e do resultado, a Carta do Piloto em
-- miniatura: moldura na cor da divisão, a foto da carta (ou a raposa/capacete) e a nota (seção 51.2).
-- carta_piloto calcula um piloto por vez (e a nota refaz o grupo do ranking a cada chamada); para o
-- grid inteiro, cartas_mini lê tudo numa consulta só, com o grupo do ranking e as voltas calculados
-- uma vez para todos.
--
-- Mesmas regras de quem vê de carta_piloto: sem a carta (pode_carta), nada; sem a nota
-- (pode_nota_carta), a linha vem com ve_nota = false e nota nula. A nota sai das mesmas contas de
-- nota_carta (20261016000000_nota_carta.sql); o teste micro_carta.sql confere que as duas batem.
-- Nada muda em carta_piloto, nota_carta nem no PI.

create function cartas_mini(p_pilotos uuid[])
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
         -- Material como em carta_piloto (seção 48.3 e 48.3a).
         case when a.carta_material is not null and carta_material_permitido(a.id, a.carta_material)
              then a.carta_material::text
              when coalesce(param('modulo_planos'), 0) >= 1 or eh_administrador()
              then plano_vigente(a.id)::text else 'piloto' end,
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
