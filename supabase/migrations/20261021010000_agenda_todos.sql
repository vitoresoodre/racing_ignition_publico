-- Trava de horário liberada para todos (seção 59, 21/10, pedido do Vitor).
update parametros set valor = 1 where chave = 'modulo_agenda';
