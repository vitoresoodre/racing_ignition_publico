-- Lobby de ACC liberado para todos (seção 71.6), a pedido do Vitor em 05/11, depois do teste dele
-- na v2.44.0. O aviso de novidade vai à parte (enviar_novidade), não por aqui.
update parametros set valor = 1 where chave = 'modulo_acc';
