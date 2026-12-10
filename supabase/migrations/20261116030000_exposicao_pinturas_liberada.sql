-- Exposição das pinturas do campeonato liberada para todos (seção 79; pedido do Vitor em 16/11).
-- Com 1, o cartão do Início, a página /pinturas/<campeonato> e a tela de aviso aparecem para todos.
update parametros set valor = 1 where chave = 'modulo_exposicao_pintura';
