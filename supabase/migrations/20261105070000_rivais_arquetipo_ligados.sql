-- Rivais e arquétipo liberados (seção 70, pedido do Vitor em 05/11, depois do fechamento do
-- Turno 1): o arquétipo no perfil para todos; a tela Rivais para todos do Piloto Plus para cima
-- (no plano Piloto, o convite).

update parametros set valor = 1 where chave in ('modulo_rivais', 'modulo_arquetipo');
