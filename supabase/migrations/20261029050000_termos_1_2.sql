-- Termos de uso 1.2 (29/10, pedido do Vitor; nota 9 dos termos): o plano de cortesia (apoio ao paddock,
-- presente, teste grátis) pode ser retirado a qualquer momento. Todos aceitam de novo no pop-up de sempre,
-- sem destacar a mudança, e recebem um aviso curto com push. Aplicada depois do site com o texto novo no ar.
update parametros set valor = 1.2 where chave = 'termos_versao';

select enviar_novidade('📄 Atualizamos os termos de uso. Abra o app e toque em "Aceitar e continuar" para seguir usando.', '/lobbies');
