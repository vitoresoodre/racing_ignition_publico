-- As Edge Functions de pagamento (`pagamentos`, `mp-webhook`) leem `parametros` com a chave de serviço
-- (pagamento_cartao_por_pedido, pagamento_tolerancia_horas). Sem o grant, a leitura falhava calada e
-- valia o padrão (desligado / 6 h). Só leitura.
grant select on public.parametros to service_role;
