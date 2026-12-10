-- Incidente de corrida liberado para todos (seção 26, 20/10, pedido do Vitor, depois do teste dele como administrador).
-- Temporário quanto às cotas: com `modulo_planos` = 0 ninguém tem limite por mês; quando a cobrança abrir, as cotas
-- por plano (incidente_cota_mes_<plano>: Piloto 0, Plus 3, Elite 5, Líder 10) voltam a valer sozinhas.
update parametros set valor = 1 where chave = 'modulo_incidente';
