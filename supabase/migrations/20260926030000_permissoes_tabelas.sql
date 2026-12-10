-- Racing Ignition — acesso do site às tabelas e visões
--
-- O projeto é criado com "expor tabelas novas automaticamente" desligado:
-- nada fica acessível pela API até ser liberado aqui. O RLS continua filtrando
-- as linhas; estes grants só dizem quais tabelas cada papel pode consultar.
-- Escritas passam pelas funções (security definer), exceto assinatura_push.

-- Públicos (ranking e perfis, sem login)
grant select on piloto, historico_pi               to anon, authenticated;
grant select on ranking, perfil_corridas           to anon, authenticated;

-- Só para usuários logados
grant select on parametros, lobby, lobby_codigo, inscricao,
                corrida, resultado_corrida, log_edicao_resultado,
                notificacao                         to authenticated;
grant select on lobby_status                        to authenticated;

-- Assinaturas de push: o próprio usuário cadastra e remove as suas (RLS confere)
grant select, insert, delete on assinatura_push     to authenticated;

-- pi_reprocessamento fica sem acesso: só as funções usam.
