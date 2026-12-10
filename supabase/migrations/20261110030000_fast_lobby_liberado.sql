-- Fast lobby liberado para todos (10/11, decisão do Vitor; seção 74). Com as cotas ligadas,
-- do Piloto Plus para cima (fast_lobby_<plano>).
update parametros set valor = 1 where chave = 'modulo_fast_lobby';
