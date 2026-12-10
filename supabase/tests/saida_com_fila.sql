-- Teste da saída do grid com a janela de 15 min e a saída livre com fila (especificação, seção 5.1b).
--
-- Uso: npx supabase db query --remote --yes -f supabase/tests/saida_com_fila.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: saída com fila passou".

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
  conf  jsonb := '{"pneus_permitidos":["Corrida|Médio","Corrida|Macio"],"paradas":1,"pp_maximo":600}';
  multi jsonb := '{"pneus_permitidos":["Corrida|Médio"],"paradas":1,"multiclasse":true}';
  lob   uuid;
begin
  update parametros set valor = 0 where chave = 'modulo_planos';
  update parametros set valor = 0 where chave = 'modulo_teste_plus';
  update parametros set valor = 1 where chave = 'modulo_multiclasse';
  assert param('saida_sem_penalidade_min_antes') = 15, 'janela do DNS em 15 min';
  assert param('isencao_fila_min_antes') = 30, 'isenção de quem sobe da fila continua em 30 min';

  -- u1 host; u2..u7 pilotos
  for n in 1..7 loop
    u := u || gen_random_uuid();
    insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (u[n], format('saidafila%s@racing-ignition.test', n),
            jsonb_build_object('aceite_termos', true, 'psn_id', format('SaidaFila_%s', n), 'nome_gt7', format('Saida %s', n)),
            'authenticated', 'authenticated');
  end loop;

  -- 4 vagas: host, u2, u3, u4 no grid; u5 na fila
  perform pg_temp.como(u[1]);
  lob := criar_lobby('Saída com fila', 'Spa', 'competitiva', 4, now() + interval '2 hours', 'Gr.3', p_configuracoes => conf);
  for n in 2..5 loop
    perform pg_temp.como(u[n]);
    perform entrar_lobby(lob);
  end loop;
  assert (select situacao from inscricao where lobby_id = lob and piloto_id = u[5]) = 'fila', 'u5 na fila';

  -- 20 min antes, sem fila (u5 sai da fila primeiro): fora da janela de 15 min, sem DNS
  update lobby set horario_largada = now() + interval '20 minutes', horario_original = now() + interval '20 minutes' where id = lob;
  perform pg_temp.como(u[5]);
  perform sair_lobby(lob);
  perform pg_temp.como(u[2]);
  perform sair_lobby(lob);
  assert (select not gera_dns from inscricao where lobby_id = lob and piloto_id = u[2]), 'u2 a 20 min: sem DNS';

  -- 10 min antes, com fila: u3 sai sem DNS e o u6 (fila) sobe
  perform pg_temp.como(u[6]);
  assert entrar_lobby(lob) = 'grid', 'u6 pega a vaga do u2';
  perform pg_temp.como(u[7]);
  assert entrar_lobby(lob) = 'fila', 'u7 na fila';
  update lobby set horario_largada = now() + interval '10 minutes', horario_original = now() + interval '10 minutes' where id = lob;
  perform pg_temp.como(u[3]);
  perform sair_lobby(lob);
  assert (select not gera_dns from inscricao where lobby_id = lob and piloto_id = u[3]), 'u3 com fila: sem DNS';
  assert (select situacao = 'grid' and isento_dns from inscricao where lobby_id = lob and piloto_id = u[7]), 'u7 subiu isento';

  -- 10 min antes, sem fila: u4 sai com DNS
  perform pg_temp.como(u[4]);
  perform sair_lobby(lob);
  assert (select gera_dns from inscricao where lobby_id = lob and piloto_id = u[4]), 'u4 sem fila: DNS';

  -- Multiclasse: a fila da outra classe não livra do DNS
  perform pg_temp.como(u[1]);
  lob := criar_lobby('Saída multi', 'Spa', 'competitiva', 4, now() + interval '2 hours', 'Gr.3', p_bop => true, p_configuracoes => multi);
  perform pg_temp.como(u[2]);
  assert entrar_lobby_classe(lob, 'Gr.3') = 'grid', 'u2 na Gr.3';
  perform pg_temp.como(u[3]);
  assert entrar_lobby_classe(lob, 'Gr.1') = 'grid', 'u3 na Gr.1';
  perform pg_temp.como(u[4]);
  assert entrar_lobby_classe(lob, 'Gr.1') = 'grid', 'u4 na Gr.1';
  perform pg_temp.como(u[5]);
  assert entrar_lobby_classe(lob, 'Gr.1') = 'fila', 'u5 na fila da Gr.1';
  update lobby set horario_largada = now() + interval '10 minutes', horario_original = now() + interval '10 minutes' where id = lob;
  perform pg_temp.como(u[2]);
  perform sair_lobby(lob);
  assert (select gera_dns from inscricao where lobby_id = lob and piloto_id = u[2]), 'Gr.3 sem fila: DNS';
  perform pg_temp.como(u[3]);
  perform sair_lobby(lob);
  assert (select not gera_dns from inscricao where lobby_id = lob and piloto_id = u[3]), 'Gr.1 com fila: sem DNS';
  assert (select situacao from inscricao where lobby_id = lob and piloto_id = u[5]) = 'grid', 'u5 subiu na Gr.1';

  raise exception 'OK: saída com fila passou (dados de teste desfeitos)';
end $$;
