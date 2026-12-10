-- Racing Ignition — adiar o lobby não zera mais as confirmações de presença (12/10, pedido do Vitor;
-- seção 5.2 da especificação)
--
-- Quem já tinha confirmado a presença continua confirmado no novo horário e não perde a vaga.
-- Para quem ainda não confirmou, o ciclo recomeça pelo novo horário (aviso aos 30 min, vaga
-- para a fila aos 5 min). Sair sem penalidade depois do adiamento continua valendo para todos.
--
-- Igual a 20260930000000_paddock_personalizar.sql, sem zerar presenca_confirmada_em e com o aviso dizendo isso.
create or replace function adiar_lobby(p_lobby uuid, p_novo_horario timestamptz) returns void
language plpgsql security definer set search_path = public as $$
declare
  l lobby := travar_lobby_aberto(p_lobby);
begin
  perform exigir_host(l, 'gerenciar_lobby');
  if p_novo_horario <= l.horario_largada then
    raise exception 'O novo horário precisa ser depois do atual.';
  end if;

  update lobby set
    horario_largada      = p_novo_horario,
    aviso_confirmacao_em = null,
    remocao_feita_em     = null
  where id = p_lobby;

  perform notificar_lobby(p_lobby, array['grid', 'fila']::situacao_inscricao[], 'lobby_adiado',
    format('"%s" foi adiado. Confira o novo horário. Quem já confirmou a presença continua confirmado.', l.nome), usuario_atual());
end
$$;
