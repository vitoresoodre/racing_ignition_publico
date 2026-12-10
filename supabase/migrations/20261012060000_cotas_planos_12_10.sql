-- Racing Ignition — cotas dos planos revistas pelo Vitor (12/10, planilha docs/tipos-de-usuario.xlsx;
-- seção 29.2 da especificação)
--
-- - Plano Piloto (grátis) passa a criar 1 competitiva pública por dia (antes não criava).
-- - Plano Plus: 2 amistosas e 2 competitivas públicas por dia (antes 3 e 1).
-- As cotas continuam desligadas (modulo_planos = 0) até a cobrança começar.

update parametros set valor = 2 where chave = 'lobby_amistosa_dia_plus';
update parametros set valor = 1 where chave = 'lobby_competitiva_dia_piloto';
update parametros set valor = 2 where chave = 'lobby_competitiva_dia_plus';
