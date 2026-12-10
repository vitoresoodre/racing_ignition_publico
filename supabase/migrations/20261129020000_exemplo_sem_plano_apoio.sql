-- Fim do Piloto Plus pelo apoio ao Paddock Exemplo (29/11, decisão do Vitor, sem aviso; seção 29.9).
--
-- Com a competitiva sem limite para todos (20261129010000), o Paddock Exemplo deixa de dar o Piloto Plus aos
-- apoiadores. O gatilho `paddock_plano_apoio` refaz o plano de cada um (`plano_recalcular`): quem não
-- paga volta ao Piloto; quem paga fica com o plano pago. O desconto no Elite (`precoPara`) some junto,
-- porque `plano_de_apoio` deixa de achar o paddock. O mecanismo (`paddock.plano_apoiador`) fica, para
-- outro paddock ou para voltar.
--
-- A tela da novidade do apoio (29.9a) não aparece mais a quem ainda não a viu.

update paddock set plano_apoiador = null where id = '00000000-0000-0000-0000-000000000000';

update piloto set novidade_apoio_paddock = null
where novidade_apoio_paddock = '00000000-0000-0000-0000-000000000000' and novidade_apoio_vista_em is null;
