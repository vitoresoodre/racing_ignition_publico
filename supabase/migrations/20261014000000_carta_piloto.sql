-- Racing Ignition — Carta do Piloto, etapa 1: carta base no perfil (14/10, pedido do Vitor;
-- seção 48 da especificação)
--
-- A carta fica no topo do perfil, no lugar da foto redonda. Mostra a foto (recortada em pé,
-- 3 × 4), o nome, a divisão do ranking, seis números, as insígnias em destaque e o escudo
-- do paddock. Nesta etapa todos têm o material do Piloto (os materiais por plano são a etapa 2).
--
-- 1. Parâmetro modulo_carta (0 = só o administrador; 1 = todos) e pode_carta().
-- 2. piloto.carta_sem_foto: raposa ou capacete, o que a carta mostra sem foto (padrão raposa),
--    e definir_carta_sem_foto (o próprio piloto e o administrador, como as outras do perfil).
-- 3. carta_piloto(p_piloto): o que vai na carta. Só competitivas que valeram PI, como as
--    insígnias (seção 40.1): corridas, vitórias, pódios, poles, % terminadas e posições ganhas.
--    Poles e posições ganhas vêm da classificação (seção 46): só corridas que a tiveram.

insert into parametros (chave, valor, descricao) values
  ('modulo_carta', 0, 'Carta do Piloto no perfil (seção 48): 0 = só o administrador; 1 = todos');

create function pode_carta() returns boolean
language sql stable security definer set search_path = public as $$
  select eh_administrador() or coalesce(param('modulo_carta'), 0) >= 1
$$;

revoke execute on function pode_carta() from public, anon;
grant  execute on function pode_carta() to authenticated;

alter table piloto
  add column carta_sem_foto text not null default 'raposa'
    check (carta_sem_foto in ('raposa', 'capacete'));

create function definir_carta_sem_foto(p_piloto uuid, p_valor text) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_alvo uuid := alvo_do_perfil(p_piloto);
begin
  if p_valor is null or p_valor not in ('raposa', 'capacete') then
    raise exception 'Escolha a raposa ou o capacete.';
  end if;
  update piloto set carta_sem_foto = p_valor where id = v_alvo;
end
$$;

revoke execute on function definir_carta_sem_foto(uuid, text) from public, anon;
grant  execute on function definir_carta_sem_foto(uuid, text) to authenticated;

-- O que vai na carta de um piloto; null para quem ainda não enxerga a carta.
-- Escudo: o paddock em que o piloto é líder; senão, o primeiro em que entrou.
create function carta_piloto(p_piloto uuid) returns jsonb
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
    'material', 'piloto',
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
