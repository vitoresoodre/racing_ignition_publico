-- Cálculo do PI 5.1 (05/11): a 5.0 mais a compressão extra do começo do Turno 2
-- (20261105110000_compressao_pi.sql, seção 30.14). A conta das corridas não muda.
-- As linhas do historico_pi da compressão foram gravadas como 5.0; passam a 5.1.

update parametros set valor = 5.1 where chave = 'versao_calculo_pi';

update historico_pi h set versao_calculo = 5.1
from pi_evento e
where e.id = h.evento_id and e.tipo = 'compressao';
