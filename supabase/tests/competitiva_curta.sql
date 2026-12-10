-- Teste da competitiva que larga com menos pilotos que o mínimo e vira amistosa (especificação, seção 5.10).
--
-- Uso: npx supabase db query --linked -f supabase/tests/competitiva_curta.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: competitiva curta passou".
-- O relógio é simulado mudando horario_largada e chamando tick() à mão.

create function pg_temp.como(p uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true);
end $$;

-- Estes lobbies chegam ao início sem código da sala: a regra da seção 5.11 tem teste próprio (host_sem_codigo.sql).
update parametros set valor = 0 where chave = 'modulo_host_sem_codigo';

-- A trava de horário (seção 59) fica de fora deste teste: os lobbies dele são colados.
update parametros set valor = 0 where chave = 'modulo_agenda';

-- A fase de avaliação do novato (seção 68.4) fica de fora deste teste.
update parametros set valor = 0 where chave = 'modulo_avaliacao';

do $$
declare
  u     uuid[] := array[]::uuid[];
  curta uuid;   -- host + 3: vira amistosa
  cheia uuid;   -- host + 6: continua competitiva
  hnp   uuid;   -- host que não pontua + 5: 5 pontuam, vira amistosa
  corr  uuid;
  conf  jsonb := '{"pneus_permitidos":["Corrida|Médio"],"paradas":1,"pp_maximo":600}';
begin
  update parametros set valor = 1 where chave in ('modulo_pi', 'modulo_host_nao_pontua');
  update parametros set valor = 0 where chave in ('modulo_planos', 'amistosa_exige_resultado');
  update parametros set valor = 6 where chave = 'minimo_pilotos_competitiva';

  for n in 1..7 loop
    u := u || gen_random_uuid();
    insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (u[n], format('ccurta%s@racing-ignition.test', n),
            jsonb_build_object('aceite_termos', true, 'psn_id', format('CcurtaTeste_%s', n), 'nome_gt7', format('Ccurta %s', n)),
            'authenticated', 'authenticated');
  end loop;

  perform pg_temp.como(u[1]);
  curta := criar_lobby('Ccurta Poucos', 'Spa', 'competitiva', 10, now() + interval '2 hours', 'Gr.3', p_configuracoes => conf);
  cheia := criar_lobby('Ccurta Cheia', 'Fuji', 'competitiva', 10, now() + interval '2 hours', 'Gr.3', p_configuracoes => conf);
  hnp   := criar_lobby('Ccurta Organiza', 'Monza', 'competitiva', 10, now() + interval '2 hours', 'Gr.3', p_configuracoes => conf);
  perform definir_host_nao_pontua(hnp, true);
  for n in 2..7 loop
    perform pg_temp.como(u[n]);
    if n <= 4 then perform entrar_lobby(curta); end if;
    perform entrar_lobby(cheia);
    if n <= 6 then perform entrar_lobby(hnp); end if;
  end loop;

  -- 1. Antes da largada nada muda
  perform tick();
  assert (select tipo = 'competitiva' from lobby where id = curta), 'antes da largada continua competitiva';

  -- 2. Largada: grid de 4 vira amistosa; grid de 7 continua; host que não pontua não conta
  update lobby set horario_largada = now() - interval '1 minute', horario_original = now() - interval '1 minute'
  where id in (curta, cheia, hnp);
  perform tick();
  assert (select tipo = 'amistosa' and virou_amistosa_em is not null and fechado_em is not null from lobby where id = curta),
    '4 no grid: virou amistosa na largada';
  assert (select tipo = 'competitiva' and virou_amistosa_em is null from lobby where id = cheia), '7 no grid: continua competitiva';
  assert (select tipo = 'amistosa' from lobby where id = hnp), 'host que não pontua + 5: só 5 pontuam, virou amistosa';
  assert (select count(*) from notificacao where lobby_id = curta and tipo = 'virou_amistosa') = 4, 'grid e host avisados';
  assert exists (select 1 from lobby_registro where lobby_id = curta and evento = 'virou_amistosa'), 'anotado no registro';
  assert (select virou_amistosa_em is not null from lobby_status where id = curta), 'a tela enxerga a marca';

  -- 3. Resultado opcional, sem print, sem DNS e sem PI (u4 não correu)
  perform pg_temp.como(u[1]);
  corr := publicar_resultado(curta, jsonb_build_array(
    jsonb_build_object('piloto_id', u[1], 'nome', 'CcurtaTeste_1', 'posicao', 1),
    jsonb_build_object('piloto_id', u[2], 'nome', 'CcurtaTeste_2', 'posicao', 2),
    jsonb_build_object('piloto_id', u[3], 'nome', 'CcurtaTeste_3', 'posicao', 3)));
  assert (select tipo_final = 'amistosa' and modo_pi = 'nenhum' from corrida where id = corr), 'amistosa sem PI';
  assert not exists (select 1 from resultado_corrida where corrida_id = corr and status = 'DNS'), 'ninguém leva DNS';

  -- 4. Sem resultado, encerra sozinha 2 h depois, como amistosa (não vai para o comissário)
  update lobby set horario_largada = now() - interval '3 hours', horario_original = now() - interval '3 hours' where id = hnp;
  perform tick();
  assert (select encerrado_em is not null and enviado_supervisor_em is null from lobby where id = hnp), 'encerrou sozinha';
  assert (select status = 'encerrado' from lobby_status where id = hnp), 'status encerrado';

  -- 5. A competitiva cheia segue o caminho de sempre (48 h → comissário)
  update lobby set horario_largada = now() - interval '49 hours', horario_original = now() - interval '49 hours' where id = cheia;
  perform tick();
  assert (select tipo = 'competitiva' and enviado_supervisor_em is not null from lobby where id = cheia), 'cheia vai para o comissário';

  raise exception 'OK: competitiva curta passou';
end $$;
