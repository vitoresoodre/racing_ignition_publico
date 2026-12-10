-- Racing Ignition — Carta do Piloto, etapa 4: tirar o fundo da foto (14/10; seção 48.1a)
--
-- O piloto Elite ou Líder pode tirar o fundo da foto da carta. O recorte é feito no próprio
-- aparelho (MediaPipe, src/lib/tirarFundo.ts) e a recortada vai para o espaço "avatares", na
-- pasta do piloto, ao lado da original. O app guarda as duas: se o plano cair abaixo do Elite,
-- a carta volta sozinha para a original; se voltar ao Elite, a recortada volta. O círculo dos
-- outros lugares continua com a original. Enquanto as cotas por plano não valem
-- (modulo_planos = 0), o recurso fica aberto para todos (regra de 12/10).
--
-- 1. piloto.avatar_sem_fundo_caminho e piloto.carta_sem_fundo (a opção ligada).
-- 2. pode_tirar_fundo(p_piloto): a regra do plano (o administrador sempre pode).
-- 3. definir_foto_sem_fundo e definir_carta_sem_fundo (o próprio piloto e o administrador).
-- 4. carta_piloto: igual a 20261014020000_carta_faixa.sql, mais 'foto_sem_fundo' e 'pode_tirar_fundo'.

alter table piloto
  add column avatar_sem_fundo_caminho text,
  add column carta_sem_fundo boolean not null default false;

create function pode_tirar_fundo(p_piloto uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce(param('modulo_planos'), 0) < 1
      or plano_vigente(p_piloto) in ('elite', 'lider')
      or exists (select 1 from piloto where id = p_piloto and papel = 'administrador')
$$;

revoke execute on function pode_tirar_fundo(uuid) from public, anon;
grant  execute on function pode_tirar_fundo(uuid) to authenticated;

-- A recortada fica na pasta do piloto; null tira (o site apaga o arquivo).
create function definir_foto_sem_fundo(p_piloto uuid, p_caminho text) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_alvo uuid := alvo_do_perfil(p_piloto);
begin
  if p_caminho is not null and (p_caminho not like v_alvo::text || '/%' or char_length(p_caminho) > 200) then
    raise exception 'A foto precisa estar na pasta do piloto.';
  end if;
  update piloto set avatar_sem_fundo_caminho = p_caminho where id = v_alvo;
end
$$;

revoke execute on function definir_foto_sem_fundo(uuid, text) from public, anon;
grant  execute on function definir_foto_sem_fundo(uuid, text) to authenticated;

-- Liga ou desliga a foto sem fundo na carta. Desligar sempre pode; ligar segue o plano.
create function definir_carta_sem_fundo(p_piloto uuid, p_ligado boolean) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_alvo uuid := alvo_do_perfil(p_piloto);
begin
  if coalesce(p_ligado, false) and not (pode_tirar_fundo(v_alvo) or eh_administrador()) then
    raise exception 'Tirar o fundo da foto é do Piloto Elite e do Líder do Paddock.';
  end if;
  update piloto set carta_sem_fundo = coalesce(p_ligado, false) where id = v_alvo;
end
$$;

revoke execute on function definir_carta_sem_fundo(uuid, boolean) from public, anon;
grant  execute on function definir_carta_sem_fundo(uuid, boolean) to authenticated;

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
