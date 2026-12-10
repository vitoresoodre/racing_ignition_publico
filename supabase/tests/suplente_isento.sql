-- Teste do suplente isento de DNS (especificação, seção 5.1).
--
-- Uso: npx supabase db query --linked -f supabase/tests/suplente_isento.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: suplente passou".

create function pg_temp.como(p uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true);
end $$;

-- A trava de horário (seção 59) fica de fora deste teste: os lobbies dele são colados.
update parametros set valor = 0 where chave = 'modulo_agenda';

-- A fase de avaliação do novato (seção 68.4) fica de fora deste teste.
update parametros set valor = 0 where chave = 'modulo_avaliacao';

do $$
declare
  u     uuid[] := array[]::uuid[];
  lob   uuid;
  conf  jsonb := '{"pneus_permitidos":["Corrida|Médio","Corrida|Macio"],"paradas":1,"pp_maximo":600}';
  corr  uuid;
  linhas jsonb := '[]';
begin
  update parametros set valor = 1 where chave = 'modulo_pi';

  -- u1 host; u2..u7 grid; u8 fila; u9 comissário (publica sem print)
  for n in 1..9 loop
    u := u || gen_random_uuid();
    insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (u[n], format('suplente%s@racing-ignition.test', n),
            jsonb_build_object('aceite_termos', true, 'psn_id', format('SuplenteTeste_%s', n), 'nome_gt7', format('Suplente %s', n)),
            'authenticated', 'authenticated');
  end loop;
  update piloto set papel = 'supervisor' where id = u[9];

  perform pg_temp.como(u[1]);
  lob := criar_lobby('Suplente isento', 'Spa', 'competitiva', 7, now() + interval '2 hours', 'Gr.3', p_configuracoes => conf);
  for n in 2..8 loop
    perform pg_temp.como(u[n]);
    perform entrar_lobby(lob);
  end loop;
  assert (select situacao from inscricao where lobby_id = lob and piloto_id = u[8]) = 'fila', 'u8 na fila';

  -- 10 min antes: u7 sai com o u8 na fila (sem DNS, seção 5.1b) e u8 sobe da fila isento de DNS
  update lobby set horario_largada = now() + interval '10 minutes', horario_original = now() + interval '10 minutes' where id = lob;
  perform pg_temp.como(u[7]);
  perform sair_lobby(lob);
  assert (select situacao = 'grid' and isento_dns from inscricao where lobby_id = lob and piloto_id = u[8]), 'u8 subiu isento';
  assert (select not gera_dns from inscricao where lobby_id = lob and piloto_id = u[7]), 'u7 saiu sem DNS: tinha fila';

  update lobby set horario_largada = now() - interval '2 hours', horario_original = now() - interval '2 hours' where id = lob;

  -- Publicação sem o u8: ele não vira DNS; o u7 também fica fora
  for n in 1..6 loop
    linhas := linhas || jsonb_build_array(jsonb_build_object('piloto_id', u[n], 'nome', format('SuplenteTeste_%s', n), 'posicao', n));
  end loop;
  perform pg_temp.como(u[9]);
  corr := publicar_resultado(lob, linhas);
  assert not exists (select 1 from resultado_corrida where corrida_id = corr and piloto_id = u[8]), 'u8 ausente: sem DNS';
  assert not exists (select 1 from resultado_corrida where corrida_id = corr and piloto_id = u[7]), 'u7 fora: saiu sem DNS';
  assert (select modo_pi from corrida where id = corr) = 'completo', 'vale PI com 6 que correram';

  -- Correção com o u8 marcado DNS pelo host: fica fora do resultado
  perform publicar_resultado(lob, linhas || jsonb_build_array(jsonb_build_object('piloto_id', u[8], 'nome', 'SuplenteTeste_8', 'status', 'DNS')));
  assert not exists (select 1 from resultado_corrida where corrida_id = corr and piloto_id = u[8]), 'u8 marcado DNS: fora do resultado';

  -- Correção com o u8 correndo: entra normalmente
  perform publicar_resultado(lob, linhas || jsonb_build_array(jsonb_build_object('piloto_id', u[8], 'nome', 'SuplenteTeste_8', 'posicao', 7)));
  assert (select status from resultado_corrida where corrida_id = corr and piloto_id = u[8]) = 'FIN', 'u8 correu: FIN';

  raise exception 'OK: suplente passou (dados de teste desfeitos)';
end $$;
