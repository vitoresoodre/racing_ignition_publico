-- Libera o lobby estruturado, 2 corridas em sequência (seção 61), para todos os pilotos, a pedido
-- do Vitor em 24/10, junto com o aviso de novidade.
update parametros set valor = 1 where chave = 'modulo_lobby_estruturado';
