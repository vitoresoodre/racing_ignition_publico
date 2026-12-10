-- Prazo do host para o resultado cai de 48 h para 24 h após a largada (pedido do Vitor em 17/11; seção 5.8).
-- Vale também para os lobbies já em aberto: o tick() lê o parâmetro a cada minuto, e quem já passou
-- de 24 h vai para os comissários na próxima volta (com o aviso ao host e aos comissários).
update parametros set valor = 24 where chave = 'prazo_resultado_horas';
