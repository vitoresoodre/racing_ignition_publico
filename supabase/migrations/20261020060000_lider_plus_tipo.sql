-- Racing Ignition — plano Líder do Paddock Plus (pedido do Vitor em 20/10; seção 29.8 da especificação)
--
-- Só o valor novo do tipo: o Postgres não deixa usar um valor de enum na mesma transação em que
-- ele foi criado, por isso o resto está em 20261020070000_lider_plus.sql. Entra no fim da ordem
-- do tipo (Piloto < Plus < Elite < Líder < Líder Plus), que é a que `plano_recalcular` usa para
-- escolher o maior plano em vigor.

alter type plano_piloto add value if not exists 'lider_plus';
