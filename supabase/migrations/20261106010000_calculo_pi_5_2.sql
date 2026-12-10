-- Cálculo do PI 5.2 (06/11): bônus de superação pela metade (seção 68.3).
-- Faísca +2, Chama +1,5, Combustão +1 por degrau, teto +6 por corrida (era +4/+3/+2 e +12).
-- Só daqui para frente: as corridas já publicadas não são recalculadas.
-- A Edge Function processar-pi lê os valores da tabela parametros; não precisa de novo deploy.

update parametros set valor = 2   where chave = 'bonus_superacao_faisca';
update parametros set valor = 1.5 where chave = 'bonus_superacao_chama';
update parametros set valor = 1   where chave = 'bonus_superacao_combustao';
update parametros set valor = 6   where chave = 'bonus_superacao_teto';
update parametros set valor = 5.2 where chave = 'versao_calculo_pi';
