-- Racing Ignition — convite de apoiador (22/10; seção 60.7, pedido do Vitor)
--
-- O convite do paddock (pelo ID da PSN ou pelo link) passa a ser o convite para piloto apoiador: quem aceita
-- entra no paddock já marcado como apoiador (ou, se já era membro comum, vira apoiador). Vale o limite de
-- apoiadores pelo plano do líder (`paddock_apoiadores_teto`; o administrador fica de fora): com o limite
-- cheio, o convite não é aceito e o piloto é orientado a falar com o líder. Moderador e líder já participam
-- de tudo: aceitar não muda nada para eles. A permissão do moderador continua a "convidar".

-- Marca o apoiador ao entrar por convite ou link (interna). p_por: quem convidou (null no link).
create function paddock_marcar_apoiador_convite(p_paddock uuid, p_piloto uuid, p_por uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  m        paddock_membro;
  v_membro boolean;
  v_teto   integer := paddock_apoiadores_teto(p_paddock);
begin
  select * into m from paddock_membro where paddock_id = p_paddock and piloto_id = p_piloto for update;
  v_membro := found;
  if v_membro and (m.papel <> 'membro' or m.apoiador_em is not null) then
    return;
  end if;
  if v_teto is not null and not exists (select 1 from piloto where id = p_piloto and papel = 'administrador')
     and (select count(*) from paddock_membro
          where paddock_id = p_paddock and papel = 'membro' and apoiador_em is not null) >= v_teto then
    raise exception 'O paddock já está com todos os lugares de piloto apoiador ocupados. Fale com o líder.';
  end if;
  if not v_membro then
    perform paddock_incluir_membro(p_paddock, p_piloto);
  end if;
  update paddock_membro set apoiador_em = now(), apoiador_por = p_por
  where paddock_id = p_paddock and piloto_id = p_piloto;
end
$$;

-- Igual à de antes, mas convida também o membro comum (que vira apoiador ao aceitar).
create or replace function convidar_paddock(p_paddock uuid, p_psn text) returns void
language plpgsql security definer set search_path = public as $$
declare
  p        paddock := travar_paddock_ativo(p_paddock);
  v_piloto uuid;
  v_psn    text;
  v_de     text;
  m        paddock_membro;
begin
  perform exigir_permissao_paddock(p_paddock, 'convidar');
  select id, psn_id into v_piloto, v_psn from piloto where lower(psn_id) = lower(btrim(coalesce(p_psn, '')));
  if not found then
    raise exception 'Piloto não cadastrado: ele precisa criar a conta primeiro.';
  end if;
  select * into m from paddock_membro where paddock_id = p_paddock and piloto_id = v_piloto;
  if found and m.papel <> 'membro' then
    raise exception '% já é % do paddock e participa de tudo.', v_psn, case m.papel when 'lider' then 'líder' else 'moderador' end;
  end if;
  if found and m.apoiador_em is not null then
    raise exception '% já é piloto apoiador do paddock.', v_psn;
  end if;
  if not ve_modulo_paddock_de(v_piloto) and param('modulo_paddock') < 1 then
    raise exception 'O Paddock ainda está em teste: só o administrador vê.';
  end if;

  update paddock_convite set estado = 'vencido'
  where paddock_id = p_paddock and piloto_id = v_piloto and estado = 'pendente' and vence_em <= now();
  if exists (select 1 from paddock_convite where paddock_id = p_paddock and piloto_id = v_piloto and estado = 'pendente') then
    raise exception '% já tem um convite pendente.', v_psn;
  end if;

  insert into paddock_convite (paddock_id, piloto_id, convidado_por, vence_em)
  values (p_paddock, v_piloto, usuario_atual(), now() + param('paddock_convite_dias') * interval '1 day');

  select psn_id into v_de from piloto where id = usuario_atual();
  perform notificar_paddock(v_piloto, 'paddock_convite', p_paddock,
    format('%s convidou você para ser piloto apoiador do paddock %s (%s).', v_de, p.nome, p.sigla));
end
$$;

-- Igual à de antes; aceitar entra (ou continua) no paddock como apoiador.
create or replace function responder_convite_paddock(p_convite uuid, p_aceitar boolean) returns uuid
language plpgsql security definer set search_path = public as $$
declare
  c paddock_convite;
begin
  select * into c from paddock_convite where id = p_convite for update;
  if not found or c.piloto_id <> usuario_atual() or c.estado <> 'pendente' then
    raise exception 'Convite não encontrado.';
  end if;
  if c.vence_em <= now() then
    update paddock_convite set estado = 'vencido' where id = p_convite;
    raise exception 'Este convite venceu. Peça um novo ao paddock.';
  end if;

  if not p_aceitar then
    update paddock_convite set estado = 'recusado', respondido_em = now() where id = p_convite;
    return c.paddock_id;
  end if;

  perform travar_paddock_ativo(c.paddock_id);
  perform paddock_marcar_apoiador_convite(c.paddock_id, c.piloto_id, c.convidado_por);
  -- paddock_incluir_membro já marca o convite como aceito; para quem já era membro, marca aqui.
  update paddock_convite set estado = 'aceito', respondido_em = now() where id = p_convite and estado = 'pendente';
  return c.paddock_id;
end
$$;

-- Igual à de antes; quem entra pelo link (ou já é membro comum e abre o link) vira apoiador.
create or replace function entrar_por_link_paddock(p_token text) returns uuid
language plpgsql security definer set search_path = public as $$
declare
  v_usuario uuid := usuario_atual();
  v_paddock uuid;
begin
  select paddock_id into v_paddock from paddock_link where token = p_token;
  if not found then
    raise exception 'Este link de convite não vale mais. Peça um novo ao líder.';
  end if;
  perform travar_paddock_ativo(v_paddock);
  perform paddock_marcar_apoiador_convite(v_paddock, v_usuario, null);
  return v_paddock;
end
$$;

revoke execute on function paddock_marcar_apoiador_convite(uuid, uuid, uuid) from public, anon, authenticated;
-- convidar_paddock, responder_convite_paddock e entrar_por_link_paddock já existiam: `create or replace`
-- mantém as permissões.
