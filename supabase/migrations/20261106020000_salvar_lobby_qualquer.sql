-- Lobby salvo de qualquer lobby, mesmo sem ter corrido (seção 37.2, 06/11).
--
-- Antes (31/10) só o host, quem gerencia o lobby no paddock, quem está ou esteve no grid e o
-- administrador copiavam um lobby. Agora qualquer piloto que vê o lobby salva a configuração
-- dele como modelo. Os limites não mudam: o molde é de quem salva e conta na cota do plano
-- dele e no teto (seção 37.4), conferidos em lobby_salvo_gravar.

create or replace function salvar_lobby_de(p_lobby uuid, p_nome_modelo text) returns uuid
language plpgsql security definer set search_path = public as $$
declare
  v_usuario uuid := usuario_atual();
  l         lobby;
begin
  select * into l from lobby where id = p_lobby;
  if not found then
    raise exception 'Lobby não encontrado.';
  end if;
  return lobby_salvo_gravar(v_usuario, p_nome_modelo, l.tipo, l.nome, l.pista, l.vagas, l.categoria,
                            l.carro, l.bop, l.regiao, l.configuracoes, l.paddock_id, l.formato_time);
end
$$;

revoke execute on function salvar_lobby_de(uuid, text) from public, anon;
grant  execute on function salvar_lobby_de(uuid, text) to authenticated;
