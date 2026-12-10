-- Teste da limpeza diária (especificação, seção 47).
--
-- Uso: npx supabase db query --linked -f supabase/tests/limpeza.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste (nada é apagado de verdade). Sucesso = "OK: limpeza passou".

create function pg_temp.como(p uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true);
end $$;

-- A fase de avaliação do novato (seção 68.4) fica de fora deste teste.
update parametros set valor = 0 where chave = 'modulo_avaliacao';

do $$
declare
  u        uuid[] := array[]::uuid[];
  lob_old  uuid;
  lob_new  uuid;
  r        jsonb;
  n_res    bigint;
  n_hist   bigint;
  n_insc   bigint;
  n_lobby  bigint;
begin
  update parametros set valor = 0 where chave = 'modulo_planos';
  update parametros set valor = 3 where chave = 'limpeza_cron_dias';
  update parametros set valor = 30 where chave = 'limpeza_avisos_lidos_dias';
  update parametros set valor = 90 where chave = 'limpeza_avisos_dias';
  update parametros set valor = 30 where chave = 'limpeza_convites_dias';
  update parametros set valor = 60 where chave = 'limpeza_leituras_dias';

  for n in 1..2 loop
    u := u || gen_random_uuid();
    insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (u[n], format('limpeza%s@racing-ignition.test', n),
            jsonb_build_object('aceite_termos', true, 'psn_id', format('LimpTeste_%s', n), 'nome_gt7', format('Limp %s', n)),
            'authenticated', 'authenticated');
  end loop;

  -- Dois lobbies: um que largou há 40 dias, outro que ainda vai largar
  perform pg_temp.como(u[1]);
  lob_old := criar_lobby('Limpeza antigo', 'Spa', 'amistosa', 4, now() + interval '3 hours');
  lob_new := criar_lobby('Limpeza novo', 'Spa', 'amistosa', 4, now() + interval '5 hours');
  update lobby set horario_largada = now() - interval '40 days', horario_original = now() - interval '40 days' where id = lob_old;

  -- Avisos: lido antigo (sai), lido recente (fica), não lido de 40 dias (fica), não lido de 100 dias (sai)
  delete from notificacao where usuario_id = any (u);
  insert into notificacao (usuario_id, tipo, texto, criada_em, lida_em) values
    (u[1], 'teste', 'lido antigo', now() - interval '40 days', now() - interval '39 days'),
    (u[1], 'teste', 'lido recente', now() - interval '5 days', now() - interval '4 days'),
    (u[1], 'teste', 'não lido de 40 dias', now() - interval '40 days', null),
    (u[1], 'teste', 'não lido de 100 dias', now() - interval '100 days', null);

  -- Convites de passar o host e leituras de print, um em cada lobby
  insert into lobby_host_convite (lobby_id, de_id, host_id, para_id, estado, respondido_em) values
    (lob_old, u[1], u[1], u[2], 'recusado', now() - interval '40 days'),
    (lob_new, u[1], u[1], u[2], 'recusado', now());
  insert into leitura_print (lobby_id, pedido_por, em, imagens, ok) values
    (lob_old, u[1], now() - interval '70 days', 1, true),
    (lob_new, u[1], now(), 1, true);

  -- Registro das tarefas agendadas: uma linha antiga e uma de agora
  insert into cron.job_run_details (jobid, runid, status, start_time, end_time) values
    (999999, 999999001, 'succeeded', now() - interval '10 days', now() - interval '10 days'),
    (999999, 999999002, 'succeeded', now(), now());

  select count(*) into n_res from resultado_corrida;
  select count(*) into n_hist from historico_pi;
  select count(*) into n_insc from inscricao;
  select count(*) into n_lobby from lobby;

  r := limpeza_diaria();

  assert (select array_agg(texto order by texto) from notificacao where usuario_id = u[1])
         = array['lido recente', 'não lido de 40 dias'], 'avisos: saem o lido antigo e o de 100 dias';
  assert (select count(*) from lobby_host_convite where lobby_id = lob_old) = 0, 'convite de host do lobby antigo saiu';
  assert (select count(*) from lobby_host_convite where lobby_id = lob_new) = 1, 'convite de host do lobby novo fica';
  assert (select count(*) from leitura_print where lobby_id = lob_old) = 0, 'leitura antiga saiu';
  assert (select count(*) from leitura_print where lobby_id = lob_new) = 1, 'leitura recente fica';
  assert not exists (select 1 from cron.job_run_details where runid = 999999001), 'registro antigo das tarefas saiu';
  assert exists (select 1 from cron.job_run_details where runid = 999999002), 'registro de agora fica';
  assert not exists (select 1 from cron.job_run_details where end_time < now() - interval '3 days'), 'nada com mais de 3 dias';
  assert (r ->> 'avisos')::int >= 2 and (r ->> 'convites_host')::int >= 1 and (r ->> 'leituras_print')::int >= 1
     and (r ->> 'tarefas_agendadas')::int >= 1, 'a contagem volta';

  -- O que é história não muda
  assert (select count(*) from resultado_corrida) = n_res and (select count(*) from historico_pi) = n_hist
     and (select count(*) from inscricao) = n_insc and (select count(*) from lobby) = n_lobby, 'resultado, PI, inscrição e lobby intactos';

  -- Prazo 0 desliga o item
  update parametros set valor = 0 where chave in ('limpeza_avisos_lidos_dias', 'limpeza_avisos_dias');
  insert into notificacao (usuario_id, tipo, texto, criada_em, lida_em)
  values (u[1], 'teste', 'muito antigo', now() - interval '300 days', now() - interval '299 days');
  perform limpeza_diaria();
  assert exists (select 1 from notificacao where usuario_id = u[1] and texto = 'muito antigo'), 'prazo 0 não apaga';

  assert exists (select 1 from cron.job where jobname = 'racing-ignition-limpeza'), 'tarefa agendada';

  raise exception 'OK: limpeza passou (dados de teste desfeitos)';
end $$;
