-- Racing Ignition — paddock com até 32 membros (decidido em 08/10; seção 18 da especificação)
--
-- Para caber 2 lobbies de 16 pilotos por etapa no campeonato do paddock (seção 27).

update parametros set valor = 32 where chave = 'paddock_membros_max';
