-- Piloto Elite passa a R$ 19,99 por mês (23/10, pedido do Vitor; antes R$ 14,90). O anual segue a
-- regra dos outros planos (11 meses, 1 mês grátis): R$ 219,89 (antes R$ 163,90). Nenhuma assinatura
-- Elite existia; o plano do Mercado Pago com o valor novo é criado na primeira compra (mp_plano é por valor).

update plano_preco set valor = 19.99  where plano = 'elite' and periodo = 'mensal';
update plano_preco set valor = 219.89 where plano = 'elite' and periodo = 'anual';
