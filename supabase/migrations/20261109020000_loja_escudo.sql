-- Racing Ignition — Loja da carta: a carta em escudo, em 3D (pedido do Vitor em 09/11; seção 73.8)
--
-- Dois layouts novos, desligados até o administrador ligar: o visual está no código
-- (`src/lib/cartaEscudo.ts` e `src/lib/carta3d.ts`). Nada mais muda.

insert into loja_item (id, tipo, nome, descricao, preco, ordem) values
  ('escudo_ouro', 'layout', 'Escudo de Ouro', 'Carta em escudo, em 3D: ouro escovado em leque, com faixas de luz. Gire para ver o verso.', 9.90, 10),
  ('escudo_lava', 'layout', 'Escudo de Lava', 'Carta em escudo, em 3D: rocha com rachaduras de lava e brasas. Gire para ver o verso.', 9.90, 11)
on conflict (id) do nothing;
