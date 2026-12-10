-- Teste da troca do código da sala depois da largada (especificação, seção 5.7).
--
-- Uso: npx supabase db query --linked -f supabase/tests/codigo_sala_corrida.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: código na corrida passou".

create function pg_temp.como(p uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true);
end $$;

-- A fase de avaliação do novato (seção 68.4) fica de fora deste teste.
update parametros set valor = 0 where chave = 'modulo_avaliacao';

do $$
declare
  u    uuid[] := array[]::uuid[];
  l    uuid;
  v_ok boolean;
begin
  update parametros set valor = 0 where chave in ('modulo_planos', 'amistosa_exige_resultado');

  for n in 1..2 loop
    u := u || gen_random_uuid();
    insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (u[n], format('codcorrida%s@racing-ignition.test', n),
            jsonb_build_object('aceite_termos', true, 'psn_id', format('CodCorrida_%s', n), 'nome_gt7', format('CodCorrida %s', n)),
            'authenticated', 'authenticated');
  end loop;

  perform pg_temp.como(u[1]);
  l := criar_lobby('CodCorrida', 'Spa', 'amistosa', 4, now() + interval '2 hours');
  perform definir_codigo_sala(l, 'SALA1');
  perform pg_temp.como(u[2]);
  perform entrar_lobby(l);

  -- 1. Corrida começou: o host troca o código e o grid é avisado com o código novo
  update lobby set horario_largada = now() - interval '10 minutes', horario_original = now() - interval '10 minutes'
  where id = l;
  perform pg_temp.como(u[1]);
  perform definir_codigo_sala(l, 'SALA2');
  assert (select codigo from lobby_codigo where lobby_id = l) = 'SALA2', 'código trocado na corrida';
  assert exists (select 1 from notificacao where usuario_id = u[2] and lobby_id = l and tipo = 'codigo_sala'
                 and texto like '%mudou: SALA2.'), 'grid avisado do código novo';

  -- 2. Quem não é o host continua sem poder trocar
  perform pg_temp.como(u[2]);
  begin
    perform definir_codigo_sala(l, 'SALA3');
    v_ok := true;
  exception when others then
    v_ok := false;
  end;
  assert not v_ok, 'piloto do grid não troca o código';

  -- 3. Lobby encerrado: não troca mais
  update lobby set encerrado_em = now() where id = l;
  perform pg_temp.como(u[1]);
  begin
    perform definir_codigo_sala(l, 'SALA4');
    v_ok := true;
  exception when others then
    v_ok := false;
  end;
  assert not v_ok, 'encerrado: não troca';

  raise exception 'OK: código na corrida passou';
end $$;
