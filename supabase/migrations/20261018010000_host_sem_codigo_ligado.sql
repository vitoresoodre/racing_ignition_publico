-- Liga a regra do host sem código da sala (seção 5.11) depois do aviso de novidade a todos os
-- pilotos, a pedido do Vitor em 18/10 (19:4x). Já foi ligada direto no banco; esta migration só
-- deixa o histórico igual.
update parametros set valor = 1 where chave = 'modulo_host_sem_codigo';
