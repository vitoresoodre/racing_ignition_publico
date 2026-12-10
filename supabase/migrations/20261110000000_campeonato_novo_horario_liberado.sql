-- Abrir novo horário no campeonato liberado para o líder do paddock (seção 38.16; pedido do Vitor em 10/11).
update parametros set valor = 1 where chave = 'modulo_campeonato_novo_horario';
