-- Versão do cálculo do PI (docs/versoes-pi.md; pedido do Vitor em 06/10).
--
-- O parâmetro `versao_calculo_pi` diz qual regra está valendo. Cada linha do histórico
-- do PI e de cada classificação de turno guarda a versão que a calculou (o padrão da
-- coluna lê o parâmetro na hora da gravação, sem mudar as funções).
--
-- Versões: 1.0 Elo e faixas (26/09) · 1.1 fundadores estabelecidos (02/10) · 2.0 turnos,
-- decis, reinício suave, ranking com 1 corrida, PI inicial 1300 (05/10) · 3.0 pontos de
-- 25 a 0 (06/10) · 3.1 classificação inicial por decil (06/10).

insert into parametros (chave, valor, descricao) values
  ('versao_calculo_pi', 3.1, 'Versão do cálculo do PI em vigor (docs/versoes-pi.md); subir a cada mudança de regra do PI');

alter table historico_pi
  add column versao_calculo numeric(4,1) not null default 3.0;
alter table historico_pi
  alter column versao_calculo set default param('versao_calculo_pi');

alter table turno_classificacao
  add column versao_calculo numeric(4,1) not null default 3.1;
alter table turno_classificacao
  alter column versao_calculo set default param('versao_calculo_pi');
