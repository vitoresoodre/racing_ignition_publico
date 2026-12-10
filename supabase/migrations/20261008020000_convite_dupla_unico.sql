-- Racing Ignition — corrida em time: o mesmo piloto não recebe dois convites (08/10, pedido do Vitor; seção 35.2)
--
-- Quem já tem um convite de dupla pendente sai da lista dos outros e não pode ser
-- convidado de novo até responder (ou até quem convidou cancelar). Para o site saber
-- quem já foi convidado, os convites passam a ser lidos por quem vê o lobby (antes,
-- só por quem enviou ou recebeu). convidar_parceiro igual à de 20261008000000, mais a trava.

drop policy leitura on dupla_convite;
create policy leitura on dupla_convite for select to authenticated
  using (pode_ver_lobby(lobby_id));

create or replace function convidar_parceiro(p_lobby uuid, p_piloto uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_usuario uuid := usuario_atual();
  l         lobby;
  eu        inscricao;
  ele       inscricao;
  v_nome    text;
begin
  l := travar_lobby_escolha(p_lobby);
  eu := inscricao_ativa(p_lobby, v_usuario);
  if eu.id is null then
    raise exception 'Entre no grid ou na fila para combinar uma dupla.';
  end if;
  if eu.parceiro_id is not null then
    raise exception 'Você já tem dupla neste lobby. Desfaça antes de convidar outro piloto.';
  end if;
  if p_piloto = v_usuario then
    raise exception 'Escolha outro piloto.';
  end if;
  ele := inscricao_ativa(p_lobby, p_piloto);
  if ele.id is null then
    raise exception 'Esse piloto não está no grid nem na fila deste lobby.';
  end if;
  if ele.parceiro_id is not null then
    raise exception 'Esse piloto já tem dupla.';
  end if;
  -- Um convite pendente por piloto convidado: o segundo espera a resposta do primeiro.
  if exists (select 1 from dupla_convite
             where lobby_id = p_lobby and para_piloto = p_piloto and de_piloto <> v_usuario) then
    raise exception 'Esse piloto já foi convidado por outro piloto. Aguarde a resposta ou escolha outro.';
  end if;

  select psn_id into v_nome from piloto where id = v_usuario;

  -- Os dois se convidaram: a dupla se forma na hora.
  if exists (select 1 from dupla_convite
             where lobby_id = p_lobby and de_piloto = p_piloto and para_piloto = v_usuario) then
    perform formar_dupla(p_lobby, v_usuario, p_piloto);
    perform notificar(p_piloto, 'dupla_formada', p_lobby,
      format('%s aceitou fazer dupla com você em "%s".', v_nome, l.nome));
    return;
  end if;

  insert into dupla_convite (lobby_id, de_piloto, para_piloto)
  values (p_lobby, v_usuario, p_piloto)
  on conflict (lobby_id, de_piloto)
    do update set para_piloto = excluded.para_piloto, criado_em = now();

  perform notificar(p_piloto, 'convite_dupla', p_lobby,
    format('%s convidou você para fazer dupla em "%s".', v_nome, l.nome));
end
$$;
