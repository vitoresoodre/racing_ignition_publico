-- Abertura da cobrança (24/10, decisão do Vitor; seções 29 e 33 da especificação).
--
-- * modulo_planos = 1: as cotas por plano passam a valer para todos (o administrador fica de fora);
--   selo e carta do plano aparecem para todos;
-- * modulo_pagamento = 1: a tela /planos e o pagamento pelo Mercado Pago abertos a todos;
-- * modulo_teste_plus = 1: conta nova criada pelo site ganha 30 dias de Piloto Plus (seção 29.7);
-- * termos_versao e privacidade_versao = 1.1: todos aceitam de novo no próximo acesso (nota 7 dos
--   termos e da política de privacidade).
-- No mesmo dia, os 135 pilotos do plano Piloto ganharam o Piloto Plus até o fim do Turno 1.
update parametros set valor = 1   where chave in ('modulo_planos', 'modulo_pagamento', 'modulo_teste_plus');
update parametros set valor = 1.1 where chave in ('termos_versao', 'privacidade_versao');
