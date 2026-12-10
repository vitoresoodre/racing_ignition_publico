-- Racing Ignition — paddock aberto, passo 2 de 2 (22/10; seção 60.6, item 3; parte 2 da seção 60)
--
-- No paddock aberto ninguém autoriza: o piloto toca em "Entrar no paddock" e já é membro (e já pode
-- entrar no grid dos lobbies privados). Quem foi removido só volta por convite, como antes; a espera
-- depois de um pedido recusado não vale aqui. O líder recebe um aviso de quem entrou.
-- Pedidos que estavam pendentes quando o paddock virou aberto são aprovados se o piloto entrar.

create function entrar_paddock_aberto(p_paddock uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_usuario uuid := usuario_atual();
  p         paddock := travar_paddock_ativo(p_paddock);
  v_psn     text;
begin
  perform exigir_modulo_paddock();
  if p.modo_entrada::text <> 'aberto' then
    raise exception 'Este paddock não está aberto: peça para entrar ou espere um convite.';
  end if;
  if exists (select 1 from paddock_membro where paddock_id = p_paddock and piloto_id = v_usuario) then
    return;
  end if;
  if exists (select 1 from paddock_removido where paddock_id = p_paddock and piloto_id = v_usuario) then
    raise exception 'Você só volta a este paddock por convite.';
  end if;
  perform exigir_vaga_paddock(p_paddock);
  perform paddock_incluir_membro(p_paddock, v_usuario);

  select psn_id into v_psn from piloto where id = v_usuario;
  perform notificar_paddock(p.lider_id, 'paddock_entrou', p_paddock,
    format('%s entrou no paddock %s.', v_psn, p.nome));
end
$$;

-- Igual à de antes; no paddock aberto, a mensagem manda tocar em Entrar.
create or replace function pedir_entrada_paddock(p_paddock uuid, p_mensagem text default null) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_usuario  uuid := usuario_atual();
  p          paddock := travar_paddock_ativo(p_paddock);
  v_mensagem text := normalizar_texto(p_mensagem);
  v_recusa   timestamptz;
  v_psn      text;
begin
  perform exigir_modulo_paddock();
  if p.modo_entrada::text = 'aberto' then
    raise exception 'Este paddock é aberto: toque em "Entrar no paddock".';
  end if;
  if p.modo_entrada <> 'pedidos' then
    raise exception 'Este paddock só aceita convites.';
  end if;
  if exists (select 1 from paddock_membro where paddock_id = p_paddock and piloto_id = v_usuario) then
    raise exception 'Você já é membro deste paddock.';
  end if;
  if exists (select 1 from paddock_removido where paddock_id = p_paddock and piloto_id = v_usuario) then
    raise exception 'Você não pode pedir para entrar neste paddock.';
  end if;
  if exists (select 1 from paddock_pedido where paddock_id = p_paddock and piloto_id = v_usuario and estado = 'pendente') then
    raise exception 'Você já tem um pedido pendente.';
  end if;
  if char_length(v_mensagem) > param('paddock_pedido_msg_max') then
    raise exception 'A mensagem pode ter no máximo % caracteres.', param('paddock_pedido_msg_max');
  end if;
  select max(respondido_em) into v_recusa from paddock_pedido
  where paddock_id = p_paddock and piloto_id = v_usuario and estado = 'recusado';
  if v_recusa > now() - param('paddock_pedido_espera_dias') * interval '1 day' then
    raise exception 'Você poderá pedir de novo a partir de %.',
      to_char((v_recusa + param('paddock_pedido_espera_dias') * interval '1 day') at time zone 'America/Sao_Paulo', 'DD/MM');
  end if;

  insert into paddock_pedido (paddock_id, piloto_id, mensagem) values (p_paddock, v_usuario, v_mensagem);

  select psn_id into v_psn from piloto where id = v_usuario;
  perform notificar_gestores(p_paddock, 'paddock_pedido', format('%s pediu para entrar no paddock %s.', v_psn, p.nome));
end
$$;

revoke execute on function entrar_paddock_aberto(uuid) from public, anon;
grant  execute on function entrar_paddock_aberto(uuid) to authenticated;
-- pedir_entrada_paddock já existia: `create or replace` mantém as permissões.
