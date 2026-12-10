-- Destaques da corrida e Piloto do dia (seção 80; decidido com o Vitor em 24/11).
--
-- Etapa 1: os destaques saem do resultado publicado, calculados no site (src/lib/destaques.ts),
-- sem nada guardado e sem mexer no PI. Piloto do dia: quem largou na pole e venceu; se ninguém,
-- quem mais ganhou posições (empate: quem terminou na frente). Só com o grid de largada
-- informado (seção 46), na competitiva que valeu PI e na corrida de Liga.
--
-- Aqui só os parâmetros: o módulo nasce em 0 (só o administrador vê).

insert into parametros (chave, valor, descricao) values
  ('modulo_destaques',    0, 'Destaques da corrida e Piloto do dia (seção 80): 0 só administrador, 1 todos'),
  ('destaque_rei_minimo', 3, 'Mínimo de posições ganhas para o Rei das ultrapassagens (seção 80)')
on conflict (chave) do nothing;
