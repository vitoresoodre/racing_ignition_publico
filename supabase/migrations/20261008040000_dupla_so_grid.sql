-- Racing Ignition — corrida em time: só quem está no grid combina dupla (08/10, pedido do Vitor; seção 35.2)
--
-- Antes, quem estava na fila (suplente) também convidava e aceitava. Agora os dois
-- precisam estar no grid; quem sobe da fila passa a poder combinar. Vale daqui para frente:
-- as duplas já combinadas com alguém da fila continuam (decisão do Vitor; na formação,
-- quem não estiver no grid confirmado não corre e o parceiro vai para o sorteio).
-- convidar_parceiro igual à de 20261008020000 e responder_convite_dupla igual à de
-- 20261008000000, mais a trava do grid.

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
    raise exception 'Entre no grid para combinar uma dupla.';
  end if;
  if eu.situacao <> 'grid' then
    raise exception 'Na fila você ainda não combina dupla. Quando subir para o grid, pode convidar.';
  end if;
  if eu.parceiro_id is not null then
    raise exception 'Você já tem dupla neste lobby. Desfaça antes de convidar outro piloto.';
  end if;
  if p_piloto = v_usuario then
    raise exception 'Escolha outro piloto.';
  end if;
  ele := inscricao_ativa(p_lobby, p_piloto);
  if ele.id is null or ele.situacao <> 'grid' then
    raise exception 'Esse piloto não está no grid deste lobby.';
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

create or replace function responder_convite_dupla(p_lobby uuid, p_de uuid, p_aceitar boolean) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_usuario uuid := usuario_atual();
  l         lobby;
  eu        inscricao;
  ele       inscricao;
  v_nome    text;
begin
  l := travar_lobby_escolha(p_lobby);
  if not exists (select 1 from dupla_convite
                 where lobby_id = p_lobby and de_piloto = p_de and para_piloto = v_usuario) then
    raise exception 'Este convite não existe mais.';
  end if;

  if not p_aceitar then
    delete from dupla_convite where lobby_id = p_lobby and de_piloto = p_de and para_piloto = v_usuario;
    return;
  end if;

  eu := inscricao_ativa(p_lobby, v_usuario);
  ele := inscricao_ativa(p_lobby, p_de);
  if eu.id is null or eu.situacao <> 'grid' then
    raise exception 'Só quem está no grid combina dupla. Quando subir para o grid, pode aceitar.';
  end if;
  if eu.parceiro_id is not null then
    raise exception 'Você já tem dupla neste lobby.';
  end if;
  if ele.id is null or ele.situacao <> 'grid' or ele.parceiro_id is not null then
    delete from dupla_convite where lobby_id = p_lobby and de_piloto = p_de;
    raise exception 'Esse piloto não está mais disponível para a dupla.';
  end if;

  perform formar_dupla(p_lobby, v_usuario, p_de);
  select psn_id into v_nome from piloto where id = v_usuario;
  perform notificar(p_de, 'dupla_formada', p_lobby,
    format('%s aceitou fazer dupla com você em "%s".', v_nome, l.nome));
end
$$;

revoke execute on function convidar_parceiro(uuid, uuid)                from public, anon;
revoke execute on function responder_convite_dupla(uuid, uuid, boolean) from public, anon;
grant  execute on function convidar_parceiro(uuid, uuid)                to authenticated;
grant  execute on function responder_convite_dupla(uuid, uuid, boolean) to authenticated;
