-- Racing Ignition — limpeza diária do que é descartável (12/10, pedido do Vitor; seção 47 da especificação)
--
-- Uma rotina por dia apaga o que não serve mais, para o banco não crescer à toa:
-- - o registro de execução das tarefas agendadas (cron.job_run_details): é o que mais cresce,
--   porque o relógio roda todo minuto;
-- - avisos antigos (lidos há mais tempo; qualquer um, depois de um prazo maior);
-- - convites e pedidos já resolvidos: de paddock, de passar o host e de dupla;
-- - o registro das leituras de print antigas.
-- Nada de resultado, PI, histórico, lobby, inscrição, contestação, pagamento ou conta é apagado.
-- Os prints já têm a rotina deles (seção 20.1) e o registro dos lobbies sai com `npm run registro`.
--
-- 1. Parâmetros com os prazos (0 = não apaga aquele item).
-- 2. limpeza_diaria(): apaga e devolve quantas linhas saíram de cada lugar.
-- 3. Tarefa agendada, uma vez por dia (3h43 de Brasília).

insert into parametros (chave, valor, descricao) values
  ('limpeza_cron_dias', 3, 'Limpeza diária: dias guardados do registro das tarefas agendadas (0 = não apaga)'),
  ('limpeza_avisos_lidos_dias', 30, 'Limpeza diária: aviso já lido é apagado depois de tantos dias (0 = não apaga)'),
  ('limpeza_avisos_dias', 90, 'Limpeza diária: aviso, lido ou não, é apagado depois de tantos dias (0 = não apaga)'),
  ('limpeza_convites_dias', 30, 'Limpeza diária: convites e pedidos já resolvidos são apagados depois de tantos dias (0 = não apaga)'),
  ('limpeza_leituras_dias', 60, 'Limpeza diária: registro das leituras de print é apagado depois de tantos dias (0 = não apaga)');

create function limpeza_diaria() returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_cron     integer := coalesce(param('limpeza_cron_dias'), 0);
  v_lidos    integer := coalesce(param('limpeza_avisos_lidos_dias'), 0);
  v_avisos   integer := coalesce(param('limpeza_avisos_dias'), 0);
  v_convites integer := coalesce(param('limpeza_convites_dias'), 0);
  v_leituras integer := coalesce(param('limpeza_leituras_dias'), 0);
  n_cron     integer := 0;
  n_avisos   integer := 0;
  n_paddock  integer := 0;
  n_host     integer := 0;
  n_dupla    integer := 0;
  n_leituras integer := 0;
  n          integer;
begin
  if v_cron > 0 then
    delete from cron.job_run_details where end_time < now() - v_cron * interval '1 day';
    get diagnostics n_cron = row_count;
  end if;

  if v_lidos > 0 then
    delete from notificacao where lida_em is not null and criada_em < now() - v_lidos * interval '1 day';
    get diagnostics n_avisos = row_count;
  end if;
  if v_avisos > 0 then
    delete from notificacao where criada_em < now() - v_avisos * interval '1 day';
    get diagnostics n = row_count;
    n_avisos := n_avisos + n;
  end if;

  if v_convites > 0 then
    -- Paddock: convite respondido ou vencido e pedido respondido. Pendentes ficam.
    delete from paddock_convite
    where estado <> 'pendente' and coalesce(respondido_em, vence_em) < now() - v_convites * interval '1 day';
    get diagnostics n_paddock = row_count;
    delete from paddock_pedido
    where estado <> 'pendente' and coalesce(respondido_em, criado_em) < now() - v_convites * interval '1 day';
    get diagnostics n = row_count;
    n_paddock := n_paddock + n;

    -- Passar o host e dupla: só de lobby que já largou há mais que o prazo (antes da largada
    -- o convite aceito ainda conta para o limite de trocas de host).
    delete from lobby_host_convite c using lobby l
    where l.id = c.lobby_id and l.horario_largada < now() - v_convites * interval '1 day';
    get diagnostics n_host = row_count;
    delete from dupla_convite c using lobby l
    where l.id = c.lobby_id and l.horario_largada < now() - v_convites * interval '1 day';
    get diagnostics n_dupla = row_count;
  end if;

  if v_leituras > 0 then
    delete from leitura_print where em < now() - v_leituras * interval '1 day';
    get diagnostics n_leituras = row_count;
  end if;

  return jsonb_build_object('tarefas_agendadas', n_cron, 'avisos', n_avisos, 'convites_paddock', n_paddock,
                            'convites_host', n_host, 'convites_dupla', n_dupla, 'leituras_print', n_leituras);
end
$$;

revoke execute on function limpeza_diaria() from public, anon, authenticated;

select cron.schedule('racing-ignition-limpeza', '43 6 * * *', 'select public.limpeza_diaria()');
