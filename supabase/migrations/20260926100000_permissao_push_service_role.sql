-- Racing Ignition — a Edge Function enviar-push (service_role) lê as
-- assinaturas dos pilotos e apaga as que o navegador recusou.
-- O projeto não expõe tabelas automaticamente, então o grant é explícito.

grant select, delete on assinatura_push to service_role;
