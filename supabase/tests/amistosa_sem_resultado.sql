-- Teste da amistosa sem resultado obrigatório (especificação, seção 5.8).
--
-- Uso: npx supabase db query --linked -f supabase/tests/amistosa_sem_resultado.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: amistosa passou".

create function pg_temp.como(p uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true);
end $$;

create function pg_temp.status(p uuid) returns text language sql as $$
  select status from lobby_status where id = p
$$;

create function pg_temp.largou_ha(p uuid, i interval) returns void language sql as $$
  update lobby set horario_largada = now() - i, horario_original = now() - i where id = p
$$;

-- Estes lobbies chegam ao início sem código da sala: a regra da seção 5.11 tem teste próprio (host_sem_codigo.sql).
update parametros set valor = 0 where chave = 'modulo_host_sem_codigo';

-- A trava de horário (seção 59) fica de fora deste teste: os lobbies dele são colados.
update parametros set valor = 0 where chave = 'modulo_agenda';

-- A fase de avaliação do novato (seção 68.4) fica de fora deste teste.
update parametros set valor = 0 where chave = 'modulo_avaliacao';

do $$
declare
  u      uuid[] := array[]::uuid[];
  na_pista uuid; velha uuid; antiga uuid; publica uuid; comp uuid; obrig uuid;
  conf   jsonb := '{"pneus_permitidos":["Corrida|Médio","Corrida|Macio"],"paradas":1,"pp_maximo":600}';
  linha  jsonb;
  erro   text;
begin
  update parametros set valor = 1 where chave = 'modulo_pi';
  update parametros set valor = 0 where chave = 'amistosa_exige_resultado';
  -- Mínimo 1: a competitiva daqui tem só o host, e com menos que o mínimo viraria amistosa na
  -- largada (seção 5.10, testada em competitiva_curta.sql).
  update parametros set valor = 1 where chave = 'minimo_pilotos_competitiva';

  -- u1 host; u2 piloto; u3 comissário
  for n in 1..3 loop
    u := u || gen_random_uuid();
    insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (u[n], format('amistosa%s@racing-ignition.test', n),
            jsonb_build_object('aceite_termos', true, 'psn_id', format('AmistosaTeste_%s', n), 'nome_gt7', format('Amistosa %s', n)),
            'authenticated', 'authenticated');
  end loop;
  update piloto set papel = 'supervisor' where id = u[3];
  linha := jsonb_build_array(jsonb_build_object('piloto_id', u[1], 'nome', 'AmistosaTeste_1', 'posicao', 1));

  perform pg_temp.como(u[1]);
  na_pista := criar_lobby('Amistosa na pista', 'Fuji', 'amistosa', 8, now() + interval '2 hours', null, null, false);
  velha    := criar_lobby('Amistosa 3 h',      'Fuji', 'amistosa', 8, now() + interval '2 hours', null, null, false);
  antiga   := criar_lobby('Amistosa 50 h',     'Fuji', 'amistosa', 8, now() + interval '2 hours', null, null, false);
  publica  := criar_lobby('Amistosa publica',  'Fuji', 'amistosa', 8, now() + interval '2 hours', null, null, false);
  comp     := criar_lobby('Competitiva 50 h',  'Spa', 'competitiva', 8, now() + interval '2 hours', 'Gr.3', p_configuracoes => conf);
  perform pg_temp.como(u[2]);
  perform entrar_lobby(na_pista);

  perform pg_temp.largou_ha(na_pista, interval '30 minutes');
  perform pg_temp.largou_ha(velha,    interval '3 hours');
  perform pg_temp.largou_ha(antiga,   interval '50 hours');
  perform pg_temp.largou_ha(publica,  interval '90 minutes');
  perform pg_temp.largou_ha(comp,     interval '50 hours');

  -- Status: amistosa fica na pista até encerrar (sem "aguardando resultado" nem comissários)
  assert pg_temp.status(na_pista) = 'na_pista', 'amistosa recém-iniciada: na pista';
  assert pg_temp.status(publica) = 'na_pista', 'amistosa com 90 min: ainda na pista (não aguardando resultado)';
  assert pg_temp.status(velha) = 'encerrado', 'amistosa com 3 h: encerrada';
  assert pg_temp.status(antiga) = 'encerrado', 'amistosa com 50 h: encerrada, não com os comissários';
  assert pg_temp.status(comp) = 'com_supervisor', 'competitiva com 50 h: com os comissários';

  -- Relógio: encerra as amistosas vencidas e não manda nenhuma aos comissários
  perform tick();
  assert (select encerrado_em is not null and enviado_supervisor_em is null from lobby where id = antiga), 'tick encerra a amistosa antiga';
  assert (select encerrado_em is not null from lobby where id = velha), 'tick encerra a amistosa de 3 h';
  assert (select encerrado_em is null from lobby where id = na_pista), 'tick não encerra a amistosa na pista';
  assert (select enviado_supervisor_em is not null and encerrado_em is null from lobby where id = comp), 'competitiva vai aos comissários';

  -- Host encerra a amistosa na pista; competitiva não se encerra
  perform pg_temp.como(u[2]);
  begin
    perform encerrar_lobby(na_pista);
    erro := null;
  exception when others then erro := sqlerrm;
  end;
  assert erro is not null, 'piloto não encerra o lobby';
  perform pg_temp.como(u[1]);
  perform encerrar_lobby(na_pista);
  assert pg_temp.status(na_pista) = 'encerrado', 'host encerrou a amistosa';
  begin
    perform encerrar_lobby(comp);
    erro := null;
  exception when others then erro := sqlerrm;
  end;
  assert erro like '%publicação do resultado%', 'competitiva não se encerra: ' || coalesce(erro, 'passou');

  -- Resultado opcional: host publica antes de encerrar; depois, só o comissário
  perform publicar_resultado(publica, linha);
  assert pg_temp.status(publica) = 'publicado', 'host publicou a amistosa antes de encerrar';
  begin
    perform publicar_resultado(velha, linha);
    erro := null;
  exception when others then erro := sqlerrm;
  end;
  assert erro like '%já foi encerrado%', 'host não publica depois de encerrar: ' || coalesce(erro, 'passou');
  perform pg_temp.como(u[3]);
  perform publicar_resultado(velha, linha);
  assert pg_temp.status(velha) = 'publicado', 'comissário publica a amistosa encerrada';

  -- Parâmetro em 1: amistosa volta a precisar de resultado
  update parametros set valor = 1 where chave = 'amistosa_exige_resultado';
  perform pg_temp.como(u[1]);
  obrig := criar_lobby('Amistosa obrigatória', 'Fuji', 'amistosa', 8, now() + interval '2 hours', null, null, false);
  perform pg_temp.largou_ha(obrig, interval '50 hours');
  assert pg_temp.status(obrig) = 'com_supervisor', 'parâmetro 1: amistosa vai aos comissários';
  begin
    perform encerrar_lobby(obrig);
    erro := null;
  exception when others then erro := sqlerrm;
  end;
  assert erro is not null, 'parâmetro 1: amistosa não se encerra';

  raise exception 'OK: amistosa passou (dados de teste desfeitos)';
end $$;
