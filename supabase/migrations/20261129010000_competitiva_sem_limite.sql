-- Competitiva sem limite para todos os planos (29/11, pedido do Vitor; seção 29.2 da especificação).
--
-- Antes: o plano Piloto não criava competitiva pública (`lobby_competitiva_dia_piloto` = 0) e o Piloto
-- Plus criava 2 por semana, públicas e privadas somadas (`lobby_competitiva_semana_plus` = 2). Elite e
-- Líder já eram sem limite (sem parâmetro).
--
-- Sem parâmetro = sem limite (`cota_plano` devolve null), então basta apagar os dois: `exigir_cota_lobby`,
-- `minhas_cotas` e a tela Planos (que lê os parâmetros) passam a tratar a competitiva como livre.
-- O resto continua por plano: lobby privado no paddock (`lobby_paddock_piloto` = 0), corrida em dupla,
-- multiclasse, lobby estruturado, contestação, incidente, lobbies salvos, histórico etc.
-- Para voltar a ter limite, basta inserir o parâmetro de novo.

delete from parametros where chave in ('lobby_competitiva_dia_piloto', 'lobby_competitiva_semana_plus');

-- Aviso de novidade a todos os pilotos ativos (seção 6.1), com push e link para o Criar lobby.
select enviar_novidade('🏁 Novidade: agora todo piloto cria competitivas, sem limite, em qualquer plano. Monte a sua e chame a galera!', '/lobbies/novo?tipo=competitiva');
