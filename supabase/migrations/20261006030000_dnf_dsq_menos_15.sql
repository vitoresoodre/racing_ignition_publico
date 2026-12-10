-- Cálculo do PI 4.0 (seção 32 da especificação; pedido do Vitor em 06/10).
--
-- DNF e DSQ passam a perder 15 pontos cada (antes ficavam no fim da ordem e levavam os
-- pontos da posição, sem negativo). Os pontos de 25 (1º) a 0 (último) passam a ser
-- divididos só entre quem terminou. DNS continua −25; quem correu fora da lista, 0.
-- Vale para as corridas processadas a partir de agora (as já publicadas não são
-- recalculadas). A regra 3.x fica guardada em modo_pontos = 1.

update parametros
set valor = 2,
    descricao = 'Cálculo do PI: 0 = Elo em pares (até 05/10); 1 = pontos de 25 a 0 entre todos que correram, DNF/DSQ no fim (cálculo 3.x); 2 = 25 a 0 só entre quem terminou, DNF e DSQ com desconto fixo (cálculo 4.0)'
where chave = 'modo_pontos';

insert into parametros (chave, valor, descricao) values
  ('pontos_dnf', -15, 'Quem largou e não terminou (DNF), com modo_pontos = 2'),
  ('pontos_dsq', -15, 'Desclassificado (DSQ), com modo_pontos = 2');

update parametros set valor = 4.0 where chave = 'versao_calculo_pi';
