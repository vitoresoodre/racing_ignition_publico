-- Racing Ignition — paddock aberto, passo 1 de 2 (22/10; seção 60.6, item 3)
--
-- Terceiro modo de entrada do paddock: "aberto" (o piloto toca em Entrar e já é membro).
-- Fica numa migration só dele porque o valor novo de um enum não pode ser usado na mesma
-- transação em que é criado; as funções vêm em 20261022010001_paddock_aberto.sql.

alter type modo_entrada add value if not exists 'aberto';
