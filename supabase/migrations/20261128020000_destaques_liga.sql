-- Destaques da corrida na Liga para todos (seção 80.5 e 80.7; pedido do Vitor em 28/11).
--
-- O parâmetro ganha três níveis: 0 só o administrador, 1 a corrida de Liga (etapa de campeonato)
-- para todos, 2 também a competitiva que valeu PI. Na Liga, o Piloto do dia tem a revelação com
-- a Carta do Piloto (RevelacaoPilotoDoDia.tsx). A competitiva continua só para o administrador.
-- Subir o site antes desta migration.

update parametros
   set valor = 1,
       descricao = 'Destaques da corrida e Piloto do dia (seção 80): 0 só administrador, 1 Liga para todos, 2 também a competitiva'
 where chave = 'modulo_destaques';
