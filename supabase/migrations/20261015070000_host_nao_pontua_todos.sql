-- Racing Ignition — botão "host não pontua" liberado para todos (15/10, decisão do Vitor: "abre para todos";
-- seção 5.9 da especificação).

update parametros set valor = 1 where chave = 'modulo_host_nao_pontua';
