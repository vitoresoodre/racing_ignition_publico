-- Racing Ignition — Loja da carta: o Escudo Gojira (pedido do Vitor em 09/11; seção 73.10)
--
-- Layout novo, desligado até o administrador ligar em /admin/loja. Pensado como prêmio de
-- campeonato (o administrador dá o item ao vencedor em /admin/loja); o visual está no código
-- (`src/lib/cartaEscudo.ts`) e nas imagens `public/loja/gojira/`. Nada mais muda.

insert into loja_item (id, tipo, nome, descricao, preco, ordem) values
  ('escudo_gojira', 'layout', 'Escudo Gojira', 'Carta em escudo, em 3D: carbono e linhas verdes, com o carro na frente da sua foto (o fundo da foto sai sozinho). Gire para ver o verso.', 14.90, 12)
on conflict (id) do nothing;
