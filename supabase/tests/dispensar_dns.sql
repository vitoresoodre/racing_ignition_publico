-- Teste do comissário tirando o DNS de um piloto (especificação, seção 20.4a).
--
-- Uso: npx supabase db query --linked -f supabase/tests/dispensar_dns.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: dispensar passou".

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
  u      uuid[] := array[]::uuid[];
  lob    uuid;
  conf   jsonb := '{"pneus_permitidos":["Corrida|Médio","Corrida|Macio"],"paradas":1,"pp_maximo":600}';
  corr   uuid;
  linhas jsonb := '[]';
  v_erro text;
begin
  update parametros set valor = 1 where chave = 'modulo_pi';
  update parametros set valor = 0 where chave = 'modulo_planos';

  -- u1 host; u2..u8 grid; u9 comissário (publica sem print)
  for n in 1..9 loop
    u := u || gen_random_uuid();
    insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (u[n], format('dispensar%s@racing-ignition.test', n),
            jsonb_build_object('aceite_termos', true, 'psn_id', format('DispTeste_%s', n), 'nome_gt7', format('Disp %s', n)),
            'authenticated', 'authenticated');
  end loop;
  update piloto set papel = 'supervisor' where id = u[9];

  perform pg_temp.como(u[1]);
  lob := criar_lobby('Dispensar DNS', 'Spa', 'competitiva', 8, now() + interval '2 hours', 'Gr.3', p_configuracoes => conf);
  for n in 2..8 loop
    perform pg_temp.como(u[n]);
    perform entrar_lobby(lob);
  end loop;

  -- 10 min antes, sem fila: u8 sai (gera DNS). u7 fica no grid e não larga.
  update lobby set horario_largada = now() + interval '10 minutes', horario_original = now() + interval '10 minutes' where id = lob;
  perform pg_temp.como(u[8]);
  perform sair_lobby(lob);
  assert (select gera_dns from inscricao where lobby_id = lob and piloto_id = u[8]), 'u8 saiu com DNS';
  update lobby set horario_largada = now() - interval '2 hours', horario_original = now() - interval '2 hours' where id = lob;

  -- Publicação com u1..u6: u7 e u8 viram DNS
  for n in 1..6 loop
    linhas := linhas || jsonb_build_array(jsonb_build_object('piloto_id', u[n], 'nome', format('DispTeste_%s', n), 'posicao', n));
  end loop;
  perform pg_temp.como(u[9]);
  corr := publicar_resultado(lob, linhas);
  assert (select count(*) from resultado_corrida where corrida_id = corr and status = 'DNS') = 2, 'u7 e u8 DNS';

  -- Só comissário tira o DNS
  perform pg_temp.como(u[1]);
  begin
    perform dispensar_dns(lob, array[u[7]]);
    raise exception 'o host não podia tirar o DNS';
  exception when others then
    v_erro := sqlerrm;
    assert v_erro like 'Só um comissário%', v_erro;
  end;

  -- Só quem estava na lista do lobby
  perform pg_temp.como(u[9]);
  begin
    perform dispensar_dns(lob, array[u[9]]);
    raise exception 'quem não estava no lobby não podia ser dispensado';
  exception when others then
    v_erro := sqlerrm;
    assert v_erro like 'Só dá para tirar o DNS de quem estava na lista%', v_erro;
  end;

  -- Comissário tira o DNS do u7 (grid) e do u8 (saiu): correção sem eles
  perform dispensar_dns(lob, array[u[7], u[8]]);
  perform publicar_resultado(lob, linhas);
  assert not exists (select 1 from resultado_corrida where corrida_id = corr and piloto_id in (u[7], u[8])), 'u7 e u8 fora do resultado';
  assert (select modo_pi from corrida where id = corr) = 'completo', 'continua valendo PI';
  assert (select string_agg(evento || ':' || piloto_psn, ' ' order by piloto_psn) from lobby_registro
          where lobby_id = lob and evento like 'dns_%') = 'dns_retirado:DispTeste_7 dns_retirado:DispTeste_8', 'registro anotou';

  -- Marcado DNS na correção, continua fora
  perform publicar_resultado(lob, linhas || jsonb_build_array(jsonb_build_object('piloto_id', u[7], 'nome', 'DispTeste_7', 'status', 'DNS')));
  assert not exists (select 1 from resultado_corrida where corrida_id = corr and piloto_id = u[7]), 'u7 marcado DNS: fora do resultado';

  -- Desfaz só o u8: volta a ser DNS; o u7 continua fora
  perform dispensar_dns(lob, array[u[7]]);
  perform publicar_resultado(lob, linhas);
  assert (select status from resultado_corrida where corrida_id = corr and piloto_id = u[8]) = 'DNS', 'u8 voltou a ser DNS';
  assert not exists (select 1 from resultado_corrida where corrida_id = corr and piloto_id = u[7]), 'u7 continua fora';
  assert exists (select 1 from lobby_registro where lobby_id = lob and evento = 'dns_devolvido' and piloto_psn = 'DispTeste_8'), 'registro do desfazer';

  -- Dispensado que correu entra normalmente
  perform publicar_resultado(lob, linhas || jsonb_build_array(jsonb_build_object('piloto_id', u[7], 'nome', 'DispTeste_7', 'posicao', 7)));
  assert (select status from resultado_corrida where corrida_id = corr and piloto_id = u[7]) = 'FIN', 'u7 correu: FIN';

  raise exception 'OK: dispensar passou (dados de teste desfeitos)';
end $$;
