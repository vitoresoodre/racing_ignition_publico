-- Racing Ignition — incidente de corrida, etapa 3: ficha de conduta (15/10; seção 26.3 e 26.10 da especificação)
--
-- Índice = incidentes procedentes contra o piloto ÷ corridas disputadas (competitivas e etapas de
-- campeonato, FIN/DNF/DSQ), nos últimos `conduta_janela_dias` dias pelo início do lobby.
-- Faixas: Limpo (nenhum procedente), Bom (até 5%), Atenção (até 15%), Risco (acima);
-- com menos de `conduta_min_corridas` corridas na janela, "Poucas corridas".
-- Só contam os decididos pelo comissário como procedentes, nunca os só apontados.
-- Quem vê a faixa: o próprio piloto, os comissários e o administrador; os outros só sabem se ele
-- é "Piloto limpo" (faixa Limpo com o mínimo de corridas). Só com o incidente liberado.

insert into parametros (chave, valor, descricao) values
  ('conduta_janela_dias',   60, 'Dias da janela da ficha de conduta (e do acúmulo para a suspensão)'),
  ('conduta_min_corridas',   5, 'Corridas na janela para a ficha de conduta mostrar a faixa'),
  ('conduta_faixa_bom',      5, 'Ficha de conduta: até esta % de corridas com incidente procedente = Bom'),
  ('conduta_faixa_atencao', 15, 'Ficha de conduta: até esta % = Atenção; acima = Risco')
on conflict (chave) do nothing;

create function ficha_conduta(p_piloto uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_desde    timestamptz := now() - param('conduta_janela_dias') * interval '1 day';
  v_corridas integer;
  v_culpa    integer;
  v_indice   numeric;
  v_faixa    text;
begin
  if not incidente_liberado() then
    return null;
  end if;

  select count(distinct c.id) into v_corridas
  from resultado_corrida r
  join corrida c on c.id = r.corrida_id
  join lobby l on l.id = c.lobby_id
  where r.piloto_id = p_piloto and r.status in ('FIN', 'DNF', 'DSQ')
    and l.horario_largada >= v_desde
    and (c.tipo_final = 'competitiva' or exists (select 1 from campeonato_lobby cl where cl.lobby_id = l.id));

  select count(*) into v_culpa
  from incidente k
  join lobby l on l.id = k.lobby_id
  where k.apontado_id = p_piloto and k.estado in ('advertencia', 'penalidade', 'dsq')
    and l.horario_largada >= v_desde;

  v_indice := case when v_corridas > 0 then round(100.0 * v_culpa / v_corridas, 1) end;
  v_faixa := case
    when v_corridas < param('conduta_min_corridas') then 'poucas'
    when v_culpa = 0 then 'limpo'
    when v_indice <= param('conduta_faixa_bom') then 'bom'
    when v_indice <= param('conduta_faixa_atencao') then 'atencao'
    else 'risco'
  end;

  if auth.uid() = p_piloto or eh_supervisor() then
    return jsonb_build_object('completo', true, 'faixa', v_faixa, 'corridas', v_corridas, 'com_culpa', v_culpa,
                              'indice', v_indice, 'janela_dias', param('conduta_janela_dias'),
                              'min_corridas', param('conduta_min_corridas'), 'piloto_limpo', v_faixa = 'limpo');
  end if;
  return jsonb_build_object('completo', false, 'piloto_limpo', v_faixa = 'limpo');
end
$$;

revoke execute on function ficha_conduta(uuid) from public, anon;
grant  execute on function ficha_conduta(uuid) to authenticated;
