-- Teste da classificação na competitiva: pole e posições ganhas (especificação, seção 46).
--
-- Uso: npx supabase db query --linked -f supabase/tests/classificacao.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: classificação passou".
-- A conta dos bônus é de supabase/functions/_shared/pi.ts (tests/pi.test.ts); aqui se confere
-- o que o banco guarda, confere e entrega para a fila do PI.

create function pg_temp.como(p uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true);
end $$;

create function pg_temp.espera_erro(p_sql text, p_trecho text) returns void language plpgsql as $$
declare
  v_passou boolean := false;
begin
  begin
    execute p_sql;
    v_passou := true;
  exception when others then
    if position(p_trecho in sqlerrm) = 0 then
      raise exception 'Erro inesperado em [%]: %', p_sql, sqlerrm;
    end if;
  end;
  if v_passou then
    raise exception 'Deveria ter falhado: %', p_sql;
  end if;
end $$;

-- Linhas do resultado: chegada na ordem de p_chegada; largada[n] é a posição de largada do n-ésimo (0 = sem).
create function pg_temp.linhas(u uuid[], p_chegada int[], p_largada int[]) returns jsonb language sql as $$
  select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
    'piloto_id', u[c.piloto], 'nome', format('ClassTeste_%s', c.piloto), 'posicao', c.pos,
    'posicao_largada', nullif(p_largada[c.pos], 0),
    'tempo_classificacao_ms', case when p_largada[c.pos] = 1 then 95123 end)) order by c.pos)
  from unnest(p_chegada) with ordinality as c(piloto, pos)
$$;

-- A trava de horário (seção 59) fica de fora deste teste: os lobbies dele são colados.
update parametros set valor = 0 where chave = 'modulo_agenda';

-- A fase de avaliação do novato (seção 68.4) fica de fora deste teste.
update parametros set valor = 0 where chave = 'modulo_avaliacao';

do $$
declare
  u      uuid[] := array[]::uuid[];
  lob    uuid;
  conf   jsonb := '{"pneus_permitidos":["Corrida|Médio","Corrida|Macio"],"paradas":1,"pp_maximo":600}';
  corr   uuid;
  prox   jsonb;
  v      jsonb;
  -- chegada: u4, u1, u6, u2, u3, u5; largada de cada um, na ordem de chegada
  chegada int[] := array[4, 1, 6, 2, 3, 5];
  largada int[] := array[4, 1, 6, 2, 3, 5];
begin
  update parametros set valor = 1 where chave = 'modulo_pi';
  update parametros set valor = 0 where chave = 'modulo_planos';
  update parametros set valor = 0 where chave = 'modulo_classificacao';
  assert (select valor from parametros where chave = 'versao_calculo_pi') >= 4.3, 'cálculo 4.3 em diante';

  -- u1 host; u2..u6 grid; u7 comissário (publica sem print)
  for n in 1..7 loop
    u := u || gen_random_uuid();
    insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (u[n], format('class%s@racing-ignition.test', n),
            jsonb_build_object('aceite_termos', true, 'psn_id', format('ClassTeste_%s', n), 'nome_gt7', format('Class %s', n)),
            'authenticated', 'authenticated');
  end loop;
  update piloto set papel = 'supervisor' where id = u[7];

  perform pg_temp.como(u[1]);
  lob := criar_lobby('Classificação teste', 'Spa', 'competitiva', 8, now() + interval '2 hours', 'Gr.3', p_configuracoes => conf);
  for n in 2..6 loop
    perform pg_temp.como(u[n]);
    perform entrar_lobby(lob);
  end loop;
  update lobby set horario_largada = now() - interval '2 hours', horario_original = now() - interval '2 hours' where id = lob;

  -- Print da classificação (seção 46.1a): só com a classificação liberada; não vale como print do resultado
  perform pg_temp.como(u[1]);
  insert into storage.objects (bucket_id, name, owner_id) values
    ('prints-resultado', lob || '/grid.jpg', u[1]::text), ('prints-resultado', lob || '/fim.jpg', u[1]::text);
  perform pg_temp.espera_erro(format('select anexar_print(%L, %L, %L)', lob, lob || '/grid.jpg', 'classificacao'), 'ainda não está liberada');
  perform pg_temp.espera_erro(format('select anexar_print(%L, %L, %L)', lob, lob || '/grid.jpg', 'outro'), 'Tipo de print inválido');
  update parametros set valor = 1 where chave = 'modulo_classificacao';
  update parametros set valor = 2 where chave = 'modulo_leitura_print';
  perform anexar_print(lob, lob || '/grid.jpg', 'classificacao');
  assert (select tipo from print_resultado where lobby_id = lob) = 'classificacao', 'print guardado como classificação';
  perform pg_temp.espera_erro(format('select publicar_resultado(%L, %L)', lob, pg_temp.linhas(u, chegada, array[0, 0, 0, 0, 0, 0])),
    'Anexe o print da tela de resultado');
  perform pg_temp.espera_erro(format('select reservar_leitura_print(%L)', lob), 'Anexe o print antes');
  v := reservar_leitura_print(lob, 'classificacao');
  assert v -> 'prints' = to_jsonb(array[lob || '/grid.jpg']), 'a leitura da classificação recebe só o print do grid';
  assert (select tipo from leitura_print where id = (v ->> 'leitura')::uuid) = 'classificacao', 'leitura marcada como classificação';
  perform anexar_print(lob, lob || '/fim.jpg');
  v := reservar_leitura_print(lob);
  assert v -> 'prints' = to_jsonb(array[lob || '/fim.jpg']), 'a leitura do resultado não recebe o print do grid';
  -- Limite por tipo: as leituras do grid não gastam as do resultado
  perform reservar_leitura_print(lob, 'classificacao');
  perform reservar_leitura_print(lob, 'classificacao');
  perform pg_temp.espera_erro(format('select reservar_leitura_print(%L, %L)', lob, 'classificacao'), 'Limite de 3 leituras');
  perform reservar_leitura_print(lob);
  update parametros set valor = 0 where chave = 'modulo_classificacao';

  perform pg_temp.como(u[7]);

  -- Módulo fechado: só o administrador manda a classificação
  perform pg_temp.espera_erro(format('select publicar_resultado(%L, %L)', lob, pg_temp.linhas(u, chegada, largada)),
    'ainda não está liberada');
  update parametros set valor = 1 where chave = 'modulo_classificacao';

  -- Ou todos que largaram, ou ninguém
  perform pg_temp.espera_erro(format('select publicar_resultado(%L, %L)', lob, pg_temp.linhas(u, chegada, array[4, 1, 6, 2, 3, 0])),
    'todos que largaram');
  perform pg_temp.espera_erro(format('select publicar_resultado(%L, %L)', lob, pg_temp.linhas(u, chegada, array[4, 1, 6, 2, 3, 3])),
    'largada repetida');
  perform pg_temp.espera_erro(format('select publicar_resultado(%L, %L)', lob, pg_temp.linhas(u, chegada, array[4, 7, 6, 2, 3, 5])),
    'quem largou em 1º');

  -- Publicação com a classificação
  corr := publicar_resultado(lob, pg_temp.linhas(u, chegada, largada));
  assert (select posicao_largada = 4 and tempo_classificacao_ms is null from resultado_corrida where corrida_id = corr and piloto_id = u[4]),
    'u4 largou em 4º';
  assert (select posicao_largada = 1 and tempo_classificacao_ms = 95123 from resultado_corrida where corrida_id = corr and piloto_id = u[1]),
    'u1 fez a pole, com o tempo';

  -- A fila do PI entrega a largada e os parâmetros dos bônus
  prox := pi_proxima_corrida();
  assert (prox ->> 'corrida_id')::uuid = corr and prox ->> 'modo' = 'completo', 'corrida na fila';
  assert (select (x ->> 'posicao_largada')::int from jsonb_array_elements(prox -> 'participantes') x
          where (x ->> 'piloto_id')::uuid = u[6]) = 6, 'largada na fila';
  assert (prox -> 'parametros' ->> 'pontos_pole')::numeric = 2
     and (prox -> 'parametros' ->> 'pontos_posicao_ganha')::numeric = 0.5
     and (prox -> 'parametros' ->> 'pontos_posicoes_teto')::numeric = 3, 'parâmetros dos bônus';

  -- pi_aplicar grava os bônus (os valores vêm da Edge Function; aqui, os do exemplo 46.3 com 6 que terminaram)
  select jsonb_agg(jsonb_build_object(
    'piloto_id', x ->> 'piloto_id', 'status', 'FIN',
    'pi_antes', (x ->> 'pi')::numeric, 'corridas_antes', (x ->> 'corridas_competitivas')::int,
    'k_usado', null, 'media_confrontos', null,
    'delta_confrontos', 10, 'penalidade', 0,
    'bonus_pole', case when (x ->> 'posicao_largada')::int = 1 then 2 else 0 end,
    'bonus_posicoes', case when (x ->> 'piloto_id')::uuid = u[4] then 1.5 else 0 end,
    'delta_total', 10 + case when (x ->> 'posicao_largada')::int = 1 then 2 else 0 end
                      + case when (x ->> 'piloto_id')::uuid = u[4] then 1.5 else 0 end,
    'pi_depois', (x ->> 'pi')::numeric + 10 + case when (x ->> 'posicao_largada')::int = 1 then 2 else 0 end
                      + case when (x ->> 'piloto_id')::uuid = u[4] then 1.5 else 0 end,
    'corridas_depois', (x ->> 'corridas_competitivas')::int + 1,
    'status_pi_depois', x ->> 'status_pi', 'divisao_depois', x -> 'divisao', 'faltas_depois', (x ->> 'faltas')::int))
  into v from jsonb_array_elements(prox -> 'participantes') x;
  perform pi_aplicar(corr, v);
  assert (select bonus_pole = 2 and bonus_posicoes = 0 and delta_total = 12 from historico_pi where corrida_id = corr and piloto_id = u[1]),
    'histórico da pole';
  assert (select bonus_pole = 0 and bonus_posicoes = 1.5 and delta_total = 11.5 from historico_pi where corrida_id = corr and piloto_id = u[4]),
    'histórico das posições ganhas';
  assert (select versao_calculo from historico_pi where corrida_id = corr limit 1) = (select valor from parametros where chave = 'versao_calculo_pi'),
    'versão do cálculo na linha';

  -- Correção sem a classificação: some
  perform publicar_resultado(lob, pg_temp.linhas(u, chegada, array[0, 0, 0, 0, 0, 0]));
  assert not exists (select 1 from resultado_corrida where corrida_id = corr and posicao_largada is not null), 'classificação retirada';
  assert not exists (select 1 from historico_pi where corrida_id = corr), 'PI desfeito para refazer';

  raise exception 'OK: classificação passou (dados de teste desfeitos)';
end $$;
