-- Racing Ignition — Passar o host: uma vez só por lobby (11/10, pedido do Vitor; seção 44.1)
--
-- "Coloca também uma trava que isso só pode ser feito uma vez por lobby": o limite de
-- trocas (passar_host_max) vai de 2 para 1, e o erro do limite ganha o texto no singular.
-- passar_host é igual à de 20261011050000_passar_host.sql, só com o texto novo.

update parametros set valor = 1 where chave = 'passar_host_max';

create or replace function passar_host(p_lobby uuid, p_para uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_usuario uuid  := usuario_atual();
  l         lobby := travar_lobby_aberto(p_lobby);
  v_host    text;
begin
  if not pode_passar_host() then
    raise exception 'Passar o host ainda não está liberado.';
  end if;
  if l.host_id is distinct from v_usuario and not eh_administrador() then
    raise exception 'Só o host pode passar o host do lobby.';
  end if;
  if exists (select 1 from campeonato_lobby where lobby_id = p_lobby) then
    raise exception 'Este lobby é de uma etapa de campeonato: o host é a organização do paddock.';
  end if;
  if p_para = l.host_id then
    raise exception 'Esse piloto já é o host.';
  end if;
  if not exists (select 1 from inscricao where lobby_id = p_lobby and piloto_id = p_para and situacao = 'grid') then
    raise exception 'Só dá para passar o host para um piloto que está no grid deste lobby.';
  end if;
  if (select count(*) from lobby_host_convite where lobby_id = p_lobby and estado = 'aceito') >= param('passar_host_max') then
    raise exception '%', case when param('passar_host_max') <= 1
      then 'O host deste lobby já foi passado uma vez: não dá para passar de novo.'
      else format('O host deste lobby já foi trocado %s vezes: não dá mais para passar.', param('passar_host_max')::integer) end;
  end if;
  if exists (select 1 from lobby_host_convite where lobby_id = p_lobby and estado = 'pendente') then
    raise exception 'Já há um convite para passar o host aguardando resposta. Cancele-o antes de convidar outro piloto.';
  end if;

  insert into lobby_host_convite (lobby_id, de_id, host_id, para_id) values (p_lobby, v_usuario, l.host_id, p_para);
  select psn_id into v_host from piloto where id = l.host_id;
  perform notificar(p_para, 'host_convite', p_lobby,
    format('"%s": %s quer passar o host do lobby para você. Abra o lobby para aceitar ou recusar.', l.nome, v_host));
end
$$;
