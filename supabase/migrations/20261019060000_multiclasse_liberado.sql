-- Lobby multiclasse liberado (seção 55, 19/10, pedido do Vitor junto com o aviso de novidade).
-- Com as cotas desligadas, todos criam; quando valerem, só Elite e Líder (multiclasse_<plano>).
update parametros set valor = 1 where chave = 'modulo_multiclasse';
