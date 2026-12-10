-- Racing Ignition — LIGA o cálculo do PI 5.0 (seção 68; variação V8, decidida em 04/11)
--
-- Ligado em 05/11/2026, no começo do Turno 2 (decisão do Vitor), antes da primeira competitiva do
-- turno: backup antes, Edge Function processar-pi publicada com o pi.ts novo, site publicado.
--
-- * Fator do grid: 5% por 100 de PI, piso 0,85 (o novato conta como pelo menos 1300 até 5 corridas).
-- * Bônus de superação: Faísca +4, Chama +3, Combustão +2 por degrau, teto +12 por corrida.
-- * Fase de avaliação: ligada; entram nela as contas novas e quem ainda não fez nenhuma competitiva
--   (os que já estão no ranking com menos de 5 corridas ficam como estão).
-- * versao_calculo_pi = 5.0.

update parametros set valor = 5    where chave = 'fator_grid_por_100';
update parametros set valor = 0.85 where chave = 'fator_grid_piso';
update parametros set valor = 4    where chave = 'bonus_superacao_faisca';
update parametros set valor = 3    where chave = 'bonus_superacao_chama';
update parametros set valor = 2    where chave = 'bonus_superacao_combustao';
update parametros set valor = 12   where chave = 'bonus_superacao_teto';
update parametros set valor = 1    where chave = 'modulo_avaliacao';
update parametros set valor = 5.0  where chave = 'versao_calculo_pi';

-- Quem nunca correu (nem largou: só DNS conta como zero corridas) entra em avaliação.
update piloto set em_avaliacao = true
where removido_em is null and corridas_competitivas = 0 and not em_avaliacao;
