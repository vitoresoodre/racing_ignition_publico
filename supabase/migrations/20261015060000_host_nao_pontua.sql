-- Racing Ignition — botão "host não pontua" (15/10, pedido do Vitor; seção 5.9 da especificação)
--
-- O host que só quer organizar marca, até o início do lobby, que não vai pontuar: fica no grid
-- (ocupa a vaga dele na sala), mas fora do resultado e sem DNS, como o host suspenso (seção 26.11),
-- pela mesma marca `inscricao.nao_pontua`. Liga e desliga até o início. Suspenso de competitivas
-- não desliga numa competitiva. Ao passar o host (seção 44), o antigo volta a pontuar.
-- Liberado pelo parâmetro `modulo_host_nao_pontua` (0 só o administrador; 1 todos).

insert into parametros (chave, valor, descricao) values
  ('modulo_host_nao_pontua', 0, 'Botão "host não pontua" (seção 5.9): 0 só administrador, 1 todos')
on conflict (chave) do nothing;

create function definir_host_nao_pontua(p_lobby uuid, p_nao_pontua boolean) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_usuario uuid := usuario_atual();
  l         lobby;
begin
  select * into l from lobby where id = p_lobby for update;
  if not found then
    raise exception 'Lobby não encontrado.';
  end if;
  if l.host_id <> v_usuario and not eh_administrador() then
    raise exception 'Só o host escolhe se vai pontuar.';
  end if;
  if not eh_administrador() and coalesce(param('modulo_host_nao_pontua'), 0) < 1 then
    raise exception 'Esta opção ainda não está liberada.';
  end if;
  if l.estado <> 'agendado' or now() >= l.horario_largada then
    raise exception 'Dá para mudar só até o início do lobby.';
  end if;
  if not p_nao_pontua and l.tipo = 'competitiva' and suspenso_ate(l.host_id) is not null then
    raise exception 'Suspenso de competitivas até %: neste lobby você organiza, mas não pontua.', data_brasilia(suspenso_ate(l.host_id));
  end if;
  update inscricao set nao_pontua = p_nao_pontua
  where lobby_id = p_lobby and piloto_id = l.host_id and situacao = 'grid';
end
$$;

-- Passar o host: o antigo volta a pontuar como piloto do grid (menos se estiver suspenso, na competitiva).
create function host_trocado_volta_a_pontuar() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.host_id is distinct from old.host_id then
    update inscricao set nao_pontua = false
    where lobby_id = new.id and piloto_id = old.host_id and nao_pontua
      and not (new.tipo = 'competitiva' and suspenso_ate(old.host_id) is not null);
  end if;
  return new;
end
$$;

create trigger host_trocado_volta_a_pontuar
  after update of host_id on lobby
  for each row execute function host_trocado_volta_a_pontuar();

revoke execute on function definir_host_nao_pontua(uuid, boolean) from public, anon;
grant  execute on function definir_host_nao_pontua(uuid, boolean) to authenticated;
revoke execute on function host_trocado_volta_a_pontuar()         from public, anon, authenticated;
