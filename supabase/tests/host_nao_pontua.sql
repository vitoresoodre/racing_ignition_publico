-- Teste do botão "host não pontua" (especificação, seção 5.9).
--
-- Uso: npx supabase db query --linked -f supabase/tests/host_nao_pontua.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: host não pontua passou".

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

-- A trava de horário (seção 59) fica de fora deste teste: os lobbies dele são colados.
update parametros set valor = 0 where chave = 'modulo_agenda';

-- A fase de avaliação do novato (seção 68.4) fica de fora deste teste.
update parametros set valor = 0 where chave = 'modulo_avaliacao';

do $$
declare
  u    uuid[] := array[]::uuid[];
  lob  uuid;
  lob2 uuid;
  conf jsonb := '{"pneus_permitidos":["Corrida|Médio"],"paradas":1}';
begin
  update parametros set valor = 1 where chave in ('modulo_pi', 'modulo_passar_host');
  update parametros set valor = 0 where chave in ('modulo_host_nao_pontua', 'modulo_planos');

  -- u1 host; u2..u7 grid; u8 administrador
  for n in 1..8 loop
    u := u || gen_random_uuid();
    insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (u[n], format('hnp%s@racing-ignition.test', n),
            jsonb_build_object('aceite_termos', true, 'psn_id', format('HnpTeste_%s', n), 'nome_gt7', format('Hnp %s', n)),
            'authenticated', 'authenticated');
  end loop;
  update piloto set papel = 'administrador' where id = u[8];

  perform pg_temp.como(u[1]);
  lob  := criar_lobby('Hnp Teste', 'Spa', 'competitiva', 10, now() + interval '2 hours', 'Gr.3', p_configuracoes => conf);
  lob2 := criar_lobby('Hnp Passar', 'Fuji', 'competitiva', 10, now() + interval '2 hours', 'Gr.3', p_configuracoes => conf);
  for n in 2..7 loop
    perform pg_temp.como(u[n]);
    perform entrar_lobby(lob);
    perform entrar_lobby(lob2);
  end loop;

  -- 1. Fechado: só o administrador; ninguém além do host
  perform pg_temp.como(u[1]);
  perform pg_temp.espera_erro(format('select definir_host_nao_pontua(%L, true)', lob), 'não está liberada');
  update parametros set valor = 1 where chave = 'modulo_host_nao_pontua';
  perform pg_temp.como(u[2]);
  perform pg_temp.espera_erro(format('select definir_host_nao_pontua(%L, true)', lob), 'Só o host');

  -- 2. Liga e desliga até o início
  perform pg_temp.como(u[1]);
  perform definir_host_nao_pontua(lob, true);
  assert (select nao_pontua and situacao = 'grid' from inscricao where lobby_id = lob and piloto_id = u[1]), 'ligado, continua no grid';
  perform definir_host_nao_pontua(lob, false);
  assert not (select nao_pontua from inscricao where lobby_id = lob and piloto_id = u[1]), 'desligado';
  perform definir_host_nao_pontua(lob, true);

  -- 3. Passar o host: o antigo volta a pontuar
  perform definir_host_nao_pontua(lob2, true);
  perform pg_temp.como(u[8]);
  update lobby set host_id = u[2] where id = lob2;
  assert not (select nao_pontua from inscricao where lobby_id = lob2 and piloto_id = u[1]), 'antigo host volta a pontuar';

  -- 4. Depois do início não muda; o resultado fica sem o host e sem DNS dele
  update lobby set horario_largada = now() - interval '1 hour', horario_original = now() - interval '1 hour' where id = lob;
  perform pg_temp.como(u[1]);
  perform pg_temp.espera_erro(format('select definir_host_nao_pontua(%L, false)', lob), 'só até o início');
  perform pg_temp.como(u[8]);
  perform publicar_resultado(lob, (
    select jsonb_agg(jsonb_build_object('piloto_id', u[x.p], 'nome', format('HnpTeste_%s', x.p), 'posicao', x.pos) order by x.pos)
    from unnest(array[1, 2, 3, 4, 5, 6, 7]) with ordinality as x(p, pos)));
  assert not exists (select 1 from resultado_corrida r join corrida c on c.id = r.corrida_id
                     where c.lobby_id = lob and r.piloto_id = u[1]), 'host fora do resultado';
  assert (select count(*) from resultado_corrida r join corrida c on c.id = r.corrida_id where c.lobby_id = lob) = 6, 'os 6 do grid';
  assert (select modo_pi from corrida where lobby_id = lob) = 'completo', 'com 6 que correram, vale PI';

  raise exception 'OK: host não pontua passou';
end $$;
