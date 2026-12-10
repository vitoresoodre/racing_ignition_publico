-- Eventos automáticos fora durante o teste (ex.: VICE CITY BABY pega Daytona); desfeito no fim.
update evento set encerrado_em = now() where inclui_ate is not null and encerrado_em is null;

-- Teste do cálculo do PI 5.0 no banco (especificação, seção 68): colunas novas do histórico e a
-- fase de avaliação. A conta do fator e da superação é da Edge Function (tests/pi.test.ts); aqui
-- o pi_aplicar recebe as variações prontas, como a Edge Function manda.
--
-- Uso (antes de ligar, com o arquivo de ligar por cima):
--   cat supabase/pendentes/calculo_pi_5_ligar.sql supabase/tests/calculo_pi_5.sql > /tmp/t.sql
--   npx supabase db query --linked -f /tmp/t.sql
-- Depois de ligado, só o teste. Sucesso = "OK: cálculo 5 passou".

create function pg_temp.como(p uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true);
end $$;

-- Regras com teste próprio ficam de fora: trava de horário (59); cobrança aberta (24/10).
update parametros set valor = 0 where chave = 'modulo_agenda';
update parametros set valor = 0 where chave in ('modulo_teste_plus', 'modulo_planos');

do $$
declare
  u      uuid[] := array[]::uuid[];
  conf   jsonb := '{"pneus_permitidos":["Corrida|Médio","Corrida|Macio"],"paradas":1,"qualificacao_min":10}';
  lob    uuid;
  corr   uuid;
  linhas jsonb := '[]';
  vars   jsonb := '[]';
  p      piloto;
  r      jsonb;
begin
  update parametros set valor = 1 where chave in ('modulo_pi', 'modulo_avaliacao');
  assert not exists (select 1 from corrida where pi_processado_em is null), 'fila do PI vazia antes do teste';

  -- u1..u6 no grid (u1 host); u7 comissário
  for n in 1..7 loop
    u := u || gen_random_uuid();
    insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (u[n], format('calc5_%s@racing-ignition.test', n),
            jsonb_build_object('aceite_termos', true, 'psn_id', format('Calc5_%s', n), 'nome_gt7', format('Calc5 %s', n)),
            'authenticated', 'authenticated');
  end loop;
  update piloto set papel = 'supervisor' where id = u[7];

  -- Conta nova entra em avaliação
  assert (select em_avaliacao from piloto where id = u[2]), 'conta nova em avaliação';

  -- u1, u3..u6 veteranos; u2 novato na 5ª corrida (4 antes); u6 novato na 1ª
  update piloto set em_avaliacao = false, corridas_competitivas = 20, ultima_competitiva_em = now() - interval '1 day'
  where id in (u[1], u[3], u[4], u[5]);
  update piloto set corridas_competitivas = 4 where id = u[2];

  perform pg_temp.como(u[1]);
  lob := criar_lobby('Cálculo 5', 'Daytona', 'competitiva', 8, now() + interval '2 hours', 'Gr.3', p_configuracoes => conf);
  for n in 2..6 loop
    perform pg_temp.como(u[n]);
    perform entrar_lobby(lob);
  end loop;
  update lobby set horario_largada = now() - interval '2 hours', horario_original = now() - interval '2 hours' where id = lob;

  for n in 1..6 loop
    linhas := linhas || jsonb_build_array(jsonb_build_object('piloto_id', u[n], 'nome', format('Calc5_%s', n), 'posicao', n));
  end loop;
  perform pg_temp.como(u[7]);
  corr := publicar_resultado(lob, linhas);

  -- As variações como a Edge Function manda (u1 com fator 0,9; u2 com +12 de superação)
  for n in 1..6 loop
    select * into p from piloto where id = u[n];
    vars := vars || jsonb_build_array(jsonb_build_object(
      'piloto_id', p.id, 'status', 'FIN', 'pi_antes', p.pi, 'corridas_antes', p.corridas_competitivas,
      'delta_confrontos', 10, 'penalidade', 0, 'bonus_pole', 0, 'bonus_posicoes', 0,
      'fator_grid', case when n = 1 then 0.9 else 1 end, 'bonus_superacao', case when n = 2 then 12 else 0 end,
      'delta_total', case when n = 2 then 22 else 10 end, 'pi_depois', p.pi + case when n = 2 then 22 else 10 end,
      'corridas_depois', p.corridas_competitivas + 1, 'status_pi_depois', 'estabelecido',
      'divisao_depois', p.divisao, 'faltas_depois', p.faltas));
  end loop;
  perform pi_aplicar(corr, vars);

  -- Histórico guarda o fator e a superação
  assert (select fator_grid from historico_pi where corrida_id = corr and piloto_id = u[1]) = 0.9, 'fator guardado';
  assert (select bonus_superacao from historico_pi where corrida_id = corr and piloto_id = u[2]) = 12, 'superação guardada';

  -- Veterano: de sempre
  assert (select ultima_competitiva_em >= now() - interval '3 hours' from piloto where id = u[1]), 'veterano: atividade';
  assert exists (select 1 from notificacao where usuario_id = u[1] and texto like '%PI.%'), 'veterano: aviso com o PI';

  -- Novato na 1ª: segue em avaliação, fora do ranking, aviso sem o PI
  select * into p from piloto where id = u[6];
  assert p.em_avaliacao and p.ultima_competitiva_em is null, 'novato 1/5 segue em avaliação, sem atividade';
  assert piloto_no_ranking(p.removido_em, p.ultima_competitiva_em, p.corridas_competitivas, p.status_pi) is not true, 'fora do ranking';
  assert exists (select 1 from notificacao where usuario_id = u[6] and texto like '%corrida 1 de 5 da sua avaliação%'), 'aviso 1 de 5';
  assert not exists (select 1 from notificacao where usuario_id = u[6] and texto like '%PI.%'), 'sem PI no aviso';

  -- Novato na 5ª: conclui, entra no ranking
  select * into p from piloto where id = u[2];
  assert not p.em_avaliacao and p.avaliacao_concluida_em is not null, 'avaliação concluída';
  assert piloto_no_ranking(p.removido_em, p.ultima_competitiva_em, p.corridas_competitivas, p.status_pi), 'entra no ranking';
  assert exists (select 1 from notificacao where usuario_id = u[2] and texto like '%sua avaliação terminou%'), 'aviso do fim';

  -- Resultado da avaliação: só o dono (ou o administrador); durante, só o progresso
  perform pg_temp.como(u[2]);
  r := avaliacao_resultado(u[2]);
  assert (r ->> 'em_avaliacao')::boolean = false and jsonb_array_length(r -> 'corridas_lista') = 1, 'lista da avaliação';
  assert (r -> 'corridas_lista' -> 0 ->> 'superacao')::numeric = 12, 'superação na lista';
  assert avaliacao_resultado(u[6]) is null, 'de outro piloto: nada';
  perform pg_temp.como(u[6]);
  r := avaliacao_resultado(u[6]);
  assert r ->> 'pi' is null and (r ->> 'corridas')::integer = 1 and (r ->> 'meta')::integer = 5, 'durante: só o progresso';
  perform pg_temp.como(u[3]);
  assert avaliacao_resultado(u[3]) is null, 'veterano: sem avaliação';

  raise exception 'OK: cálculo 5 passou (dados de teste desfeitos)';
end $$;
