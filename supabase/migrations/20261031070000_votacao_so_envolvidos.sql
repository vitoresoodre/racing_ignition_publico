-- Votação do incidente: só fica de fora quem está no lance (31/10, pedido do Vitor; seção 26.13).
--
-- Antes, o comissário que foi o host ou estava no grid daquela corrida não votava. Agora ele vota;
-- fica de fora só quem abriu o incidente ou foi apontado (inclusive o administrador).
-- A decisão sem a votação (modulo_votacao_incidente = 0, decidir_incidente) continua como antes.

create or replace function incidente_aptos(p_incidente uuid) returns uuid[]
language sql stable security definer set search_path = public as $$
  select coalesce(array_agg(p.id order by p.id), '{}')
  from incidente k
  join piloto p on p.papel in ('supervisor', 'administrador') and p.removido_em is null
  where k.id = p_incidente
    and p.id not in (k.autor_id, k.apontado_id)
$$;

revoke execute on function incidente_aptos(uuid) from public, anon, authenticated;

-- votar_incidente: o mesmo corpo de 20261031060000, com a mensagem de quem não vota.
create or replace function votar_incidente(p_incidente uuid, p_decisao estado_incidente, p_justificativa text,
                                p_posicoes integer default null, p_pontos numeric default null) returns text
language plpgsql security definer set search_path = public as $$
declare
  v_usuario uuid := usuario_atual();
  v_texto   text := nullif(regexp_replace(trim(coalesce(p_justificativa, '')), '\s+', ' ', 'g'), '');
  k         incidente;
begin
  if coalesce(param('modulo_votacao_incidente'), 0) < 1 then
    raise exception 'A votação do incidente não está ligada.';
  end if;
  if not eh_supervisor() then
    raise exception 'Só os comissários votam no incidente.';
  end if;
  select * into k from incidente where id = p_incidente for update;
  if not found then
    raise exception 'Incidente não encontrado.';
  end if;
  if k.estado <> 'aberto' then
    raise exception 'Este incidente já foi decidido.';
  end if;
  if not (v_usuario = any (incidente_aptos(k.id))) then
    raise exception 'Você está neste lance (abriu ou foi apontado): não vota neste.';
  end if;
  if exists (select 1 from incidente_voto where incidente_id = k.id and votante_id = v_usuario) then
    raise exception 'Você já votou neste incidente.';
  end if;
  if p_decisao is null or p_decisao = 'aberto' then
    raise exception 'Escolha o seu voto.';
  end if;
  if v_texto is null then
    raise exception 'Escreva por que você considera procedente ou não.';
  end if;
  if char_length(v_texto) > param('incidente_texto_max') then
    raise exception 'A justificativa pode ter no máximo % caracteres.', param('incidente_texto_max');
  end if;
  if p_decisao = 'penalidade' and (p_posicoes is null) = (p_pontos is null) then
    raise exception 'Na penalidade, informe as posições ou os pontos de PI que o piloto perde.';
  end if;
  if p_decisao <> 'penalidade' and (p_posicoes is not null or p_pontos is not null) then
    raise exception 'Posições e pontos só na penalidade.';
  end if;
  if p_posicoes is not null and p_posicoes not between 1 and 30 then
    raise exception 'Perder de 1 a 30 posições.';
  end if;
  if p_pontos is not null and (round(p_pontos, 2) <= 0 or p_pontos > param('incidente_pontos_max')) then
    raise exception 'Tirar de 0,01 a % pontos de PI.', param('incidente_pontos_max')::integer;
  end if;

  insert into incidente_voto (incidente_id, votante_id, decisao, posicoes, pontos_pi, justificativa)
  values (k.id, v_usuario, p_decisao, p_posicoes, round(p_pontos, 2), v_texto);
  return incidente_apurar(k.id);
end
$$;

revoke execute on function votar_incidente(uuid, estado_incidente, text, integer, numeric) from public, anon;
grant  execute on function votar_incidente(uuid, estado_incidente, text, integer, numeric) to authenticated;
