-- Racing Ignition — um pedido de pagamento em aberto por piloto (15/10, pedido do Vitor; seção 33.6 da especificação)
--
-- No teste real de 15/10, abrir o pagamento várias vezes deixou vários pedidos "pendente" e o aviso
-- do Mercado Pago não soube a qual ligar a assinatura. Agora o site retoma o pedido em aberto ou
-- pede para cancelar antes de começar outro (Edge Function `pagamentos`); o banco garante.

-- Pedidos pendentes de antes: fica só o mais recente de cada piloto, se tiver menos de 24 h.
update assinatura a set status = 'expirada', atualizada_em = now()
where a.status = 'pendente'
  and (a.criada_em < now() - interval '24 hours'
       or exists (select 1 from assinatura b
                  where b.piloto_id = a.piloto_id and b.status = 'pendente' and b.criada_em > a.criada_em));

create unique index assinatura_um_pedido on assinatura (piloto_id) where status = 'pendente';
