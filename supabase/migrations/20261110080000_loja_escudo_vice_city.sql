-- Racing Ignition — Loja da carta: o Escudo Vice City (pedido do Vitor em 10/11; seção 73.11)
--
-- Prêmio do evento VICE CITY BABY (seção 42.8): fora da venda (desligado), o administrador dá o
-- item (ou a entrega do evento, numa migration à parte). O visual está no código
-- (`src/lib/cartaEscudo.ts`, `src/lib/carta3d.ts`) e nas imagens `public/loja/vice_city/`.

insert into loja_item (id, tipo, nome, descricao, preco, ativo, ordem) values
  ('escudo_vice_city', 'layout', 'Escudo Vice City',
   'Carta em escudo, em 3D: pôr do sol de Miami com as palmeiras, que se mexem por trás quando você gira, e o brilho holográfico de tazo antigo. Prêmio do evento VICE CITY BABY.',
   14.90, false, 13)
on conflict (id) do nothing;
