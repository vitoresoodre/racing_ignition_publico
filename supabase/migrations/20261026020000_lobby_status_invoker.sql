-- Correção da 20261026000000_lobby_f1.sql: o "create or replace view lobby_status" sem o
-- "with (security_invoker = true)" tirou a opção, e a visão passou a rodar com as permissões
-- do dono (aviso security_definer_view). Volta como estava desde a 20261008000000.
alter view lobby_status set (security_invoker = true);
