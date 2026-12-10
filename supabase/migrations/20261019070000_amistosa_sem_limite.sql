-- Amistosa pública sem limite em todos os planos (revisão do Vitor na planilha, 19/10).
-- Sem o parâmetro, a cota é "sem limite" (cota_plano devolve null), como no Elite e no Líder.
-- A competitiva continua 1 por dia no Piloto e 2 no Plus. Só vale com modulo_planos = 1.
delete from parametros where chave in ('lobby_amistosa_dia_piloto', 'lobby_amistosa_dia_plus');
