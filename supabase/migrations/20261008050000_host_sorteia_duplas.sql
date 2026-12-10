-- Racing Ignition — corrida em time: host sorteia as duplas de quem ficou sem par (08/10, pedido do Vitor; seção 35.2)
--
-- No modo escolha, o host (em lobby de paddock, também quem tem "gerenciar_lobby";
-- administrador sempre) sorteia duplas entre os pilotos do grid que ainda não têm par,
-- até o início do lobby. Com a confirmação de presença aberta, só entram os que
-- confirmaram (o host conta sempre). Número ímpar: quem sobra fica sem par e vai para
-- o sorteio do início do lobby (trio). As duplas sorteadas são duplas comuns: podem
-- ser desfeitas e só valem se os dois confirmarem.

create function sortear_duplas(p_lobby uuid) returns integer
language plpgsql security definer set search_path = public as $$
declare
  l        lobby;
  v_soltos uuid[];
  v_k      integer;
  v_a      text;
  v_b      text;
begin
  l := travar_lobby_escolha(p_lobby);
  if not eh_administrador() then
    perform exigir_host(l, 'gerenciar_lobby');
  end if;

  v_soltos := array(
    select piloto_id from inscricao
    where lobby_id = p_lobby and situacao = 'grid' and parceiro_id is null
      and (l.aviso_confirmacao_em is null or presenca_confirmada_em is not null)
    order by random());
  if cardinality(v_soltos) < 2 then
    raise exception 'Precisa de pelo menos 2 pilotos do grid sem dupla para sortear.';
  end if;

  for v_k in 1 .. cardinality(v_soltos) / 2 loop
    perform formar_dupla(p_lobby, v_soltos[2 * v_k - 1], v_soltos[2 * v_k]);
    select psn_id into v_a from piloto where id = v_soltos[2 * v_k - 1];
    select psn_id into v_b from piloto where id = v_soltos[2 * v_k];
    perform notificar(v_soltos[2 * v_k - 1], 'dupla_formada', p_lobby,
      format('O host sorteou sua dupla em "%s": %s.', l.nome, v_b));
    perform notificar(v_soltos[2 * v_k], 'dupla_formada', p_lobby,
      format('O host sorteou sua dupla em "%s": %s.', l.nome, v_a));
  end loop;

  return cardinality(v_soltos) / 2;
end
$$;

revoke execute on function sortear_duplas(uuid) from public, anon;
grant  execute on function sortear_duplas(uuid) to authenticated;
