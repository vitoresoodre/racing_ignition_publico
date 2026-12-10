-- Racing Ignition — Carta do Piloto, etapa 2: material por plano (14/10; seção 48.3)
--
-- A carta tem o material do plano atual do piloto (plano_vigente: vencido volta para Piloto):
-- grafite (Piloto), laranja metálica (Plus), holográfica (Elite), preta e dourada (Líder).
-- Enquanto as cotas por plano não valem (modulo_planos = 0), todos veem a carta do Piloto,
-- e o administrador vê o material de verdade (decisão de 12/10: nada na tela fala de plano).
--
-- carta_piloto: igual a 20261014000000_carta_piloto.sql, só muda o 'material'.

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
