-- Racing Ignition — saldo das cotas na tela (15/10; item 3 da fila dos planos, seção 29.2b da especificação)
--
-- `minhas_cotas()` diz ao site quanto o piloto já usou e qual é a cota do plano dele, para avisar
-- antes de ele tentar criar um lobby público ou contestar um resultado. Não muda regra nenhuma:
-- quem barra continua sendo `exigir_cota_lobby` e `exigir_cota_contestacao`.
--
-- - `valendo`: as cotas valem para este piloto (`modulo_planos` = 1 e não é administrador).
-- - `cota`: a cota do plano vigente (null = sem limite), mesmo com as cotas desligadas, para o
--   administrador conferir o aviso antes da cobrança.
-- - Contagem igual à dos gatilhos: lobbies públicos criados hoje (por quem criou, cancelado conta)
--   e contestações da semana (segunda a domingo, a "corrigida" não conta).

create function minhas_cotas() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_eu     uuid := auth.uid();
  v_plano  plano_piloto;
  v_hoje   timestamptz := date_trunc('day', now() at time zone 'America/Sao_Paulo') at time zone 'America/Sao_Paulo';
  v_semana timestamptz := date_trunc('week', now() at time zone 'America/Sao_Paulo') at time zone 'America/Sao_Paulo';
begin
  if v_eu is null then
    raise exception 'Entre na sua conta.';
  end if;
  v_plano := plano_vigente(v_eu);
  return jsonb_build_object(
    'valendo', coalesce(param('modulo_planos'), 0) >= 1
               and not exists (select 1 from piloto where id = v_eu and papel = 'administrador'),
    'plano', v_plano,
    'amistosa', jsonb_build_object(
      'cota', param('lobby_amistosa_dia_' || v_plano::text),
      'usadas', (select count(*) from lobby
                 where coalesce(criado_por, host_id) = v_eu and tipo = 'amistosa' and paddock_id is null and criado_em >= v_hoje)),
    'competitiva', jsonb_build_object(
      'cota', param('lobby_competitiva_dia_' || v_plano::text),
      'usadas', (select count(*) from lobby
                 where coalesce(criado_por, host_id) = v_eu and tipo = 'competitiva' and paddock_id is null and criado_em >= v_hoje)),
    'contestacao', jsonb_build_object(
      'cota', param('contestacao_cota_semana_' || v_plano::text),
      'usadas', (select count(*) from contestacao
                 where piloto_id = v_eu and criada_em >= v_semana and estado <> 'corrigida'))
  );
end $$;

revoke execute on function minhas_cotas() from public, anon;
grant  execute on function minhas_cotas() to authenticated;
