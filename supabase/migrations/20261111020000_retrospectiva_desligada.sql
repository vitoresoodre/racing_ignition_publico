-- Retrospectiva do turno (seção 69) fora do ar em 11/11, para poupar processamento:
-- `modulo_retrospectiva` = 0 (só o administrador vê). O código e a função ficam para voltar.
update parametros set valor = 0 where chave = 'modulo_retrospectiva';
