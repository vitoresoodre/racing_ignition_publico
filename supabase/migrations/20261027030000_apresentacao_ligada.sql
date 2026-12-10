-- Liga a página de apresentação antes do login (seção 64), a pedido do Vitor em 27/10:
-- quem não está logado e abre "/" passa a ver a apresentação no lugar de ir para entrar.
update parametros set valor = 1 where chave = 'modulo_apresentacao';
