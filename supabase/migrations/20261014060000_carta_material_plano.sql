-- Racing Ignition — material fixado da carta só até o nível do plano (14/10, regra do Vitor; seção 48.3a)
--
-- "A escolha da carta só é válida para os usuários que tenham o perfil que libera ela: um piloto
-- com o plano Piloto não pode usar o material do Elite." Ordem: Piloto < Plus < Elite < Líder;
-- o material fixado vale se não passar do plano atual (plano_vigente). Se o plano cair, a carta
-- volta sozinha à regra do plano (o material fixado fica guardado e volta se o plano subir).
--
-- 1. nivel_plano(plano) e carta_material_permitido(p_piloto, p_material).
-- 2. definir_carta_material: recusa material acima do plano (vale também para o administrador).
-- 3. carta_piloto: igual a 20261014050000_carta_material_admin.sql, só confere o material fixado.

create function nivel_plano(p_plano plano_piloto) returns integer
language sql immutable set search_path = public as $$
  select case p_plano when 'piloto' then 0 when 'plus' then 1 when 'elite' then 2 when 'lider' then 3 end
$$;

revoke execute on function nivel_plano(plano_piloto) from public, anon;
grant  execute on function nivel_plano(plano_piloto) to authenticated;

create function carta_material_permitido(p_piloto uuid, p_material plano_piloto) returns boolean
language sql stable security definer set search_path = public as $$
  select nivel_plano(p_material) <= nivel_plano(plano_vigente(p_piloto))
$$;

revoke execute on function carta_material_permitido(uuid, plano_piloto) from public, anon;
grant  execute on function carta_material_permitido(uuid, plano_piloto) to authenticated;

create or replace function definir_carta_material(p_piloto uuid, p_material plano_piloto) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not eh_administrador() then
    raise exception 'Só o administrador escolhe o material da carta.';
  end if;
  if not exists (select 1 from piloto where id = p_piloto) then
    raise exception 'Piloto não encontrado.';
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
    -- Material fixado pelo administrador vale para todos; senão, o do plano (seção 48.3).
    'material', case when p.carta_material is not null and carta_material_permitido(p_piloto, p.carta_material)
                     then p.carta_material::text
                     when coalesce(param('modulo_planos'), 0) >= 1 or eh_administrador()
                     then plano_vigente(p_piloto)::text else 'piloto' end,
    'numeros', v,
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
