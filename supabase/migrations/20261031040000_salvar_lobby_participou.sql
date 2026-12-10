-- Lobby salvo de qualquer lobby em que o piloto correu (seção 37.2, 31/10).
--
-- Antes só o host (ou quem gerencia o lobby no paddock) e o administrador copiavam um lobby.
-- Agora quem está ou esteve no grid também copia (inscrição com situação 'grid': quem saiu
-- ou foi removido antes da largada e quem só ficou na fila não contam). O molde é de quem
-- salva e conta no limite do plano dele (seção 37.4), como qualquer outro.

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
  if not eh_administrador()
     and l.host_id is distinct from v_usuario
     and not (l.paddock_id is not null and pode_no_paddock(l.paddock_id, 'gerenciar_lobby'))
     and not exists (select 1 from inscricao i
                     where i.lobby_id = l.id and i.piloto_id = v_usuario and i.situacao = 'grid') then
    raise exception 'Só quem correu neste lobby pode salvá-lo como modelo.';
  end if;
  return lobby_salvo_gravar(v_usuario, p_nome_modelo, l.tipo, l.nome, l.pista, l.vagas, l.categoria,
                            l.carro, l.bop, l.regiao, l.configuracoes, l.paddock_id, l.formato_time);
end
$$;

revoke execute on function salvar_lobby_de(uuid, text) from public, anon;
grant  execute on function salvar_lobby_de(uuid, text) to authenticated;
