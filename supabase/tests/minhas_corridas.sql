-- Teste do resumo de Minhas corridas e da volta mais rápida no perfil (especificação, seção 23).
--
-- Uso: npx supabase db query --linked -f supabase/tests/minhas_corridas.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: minhas corridas passou".

create function pg_temp.como(p uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true);
end $$;

-- A trava de horário (seção 59) fica de fora deste teste: os lobbies dele são colados.
update parametros set valor = 0 where chave = 'modulo_agenda';

-- Desde 24/10 a cobrança está aberta (conta nova nasce no Plus e as cotas valem): o teste começa com
-- as duas desligadas e liga o que precisar.
update parametros set valor = 0 where chave in ('modulo_teste_plus', 'modulo_planos', 'modulo_avaliacao');

do $$
declare
  u      uuid[] := array[]::uuid[];
  lob    uuid;
  lob2   uuid;
  lob3   uuid;
  r      jsonb;
  conf   jsonb := '{"pneus_permitidos":["Corrida|Médio","Corrida|Macio"],"paradas":1,"pp_maximo":600}';
  falhou boolean := false;
begin
  update parametros set valor = 1 where chave = 'modulo_pi';

  -- u1 host; u2..u7 grid; u8 comissário
  for n in 1..8 loop
    u := u || gen_random_uuid();
    insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (u[n], format('minhas%s@racing-ignition.test', n),
            jsonb_build_object('aceite_termos', true, 'psn_id', format('MinhasTeste_%s', n), 'nome_gt7', format('Minhas %s', n)),
            'authenticated', 'authenticated');
  end loop;
  update piloto set papel = 'supervisor' where id = u[8];

  perform pg_temp.como(u[1]);
  lob  := criar_lobby('Minhas Teste', 'Spa', 'competitiva', 8, now() + interval '2 hours', 'Gr.3', p_configuracoes => conf);
  lob2 := criar_lobby('Minhas Amistosa', 'Fuji', 'amistosa', 8, now() + interval '2 hours', null, null, false);
  for n in 2..7 loop
    perform pg_temp.como(u[n]);
    perform entrar_lobby(lob);
  end loop;
  perform pg_temp.como(u[1]);
  perform cancelar_lobby(lob2);

  update lobby set horario_largada = now() - interval '2 hours', horario_original = now() - interval '2 hours' where id = lob;
  perform pg_temp.como(u[8]);
  perform publicar_resultado(lob, jsonb_build_array(
    jsonb_build_object('piloto_id', u[2], 'nome', 'MinhasTeste_2', 'posicao', 1, 'melhor_volta_ms', 100000),
    jsonb_build_object('piloto_id', u[3], 'nome', 'MinhasTeste_3', 'posicao', 2, 'melhor_volta_ms', 99000),
    jsonb_build_object('piloto_id', u[4], 'nome', 'MinhasTeste_4', 'posicao', 3, 'melhor_volta_ms', 101000),
    jsonb_build_object('piloto_id', u[5], 'nome', 'MinhasTeste_5', 'posicao', 4),
    jsonb_build_object('piloto_id', u[1], 'nome', 'MinhasTeste_1', 'posicao', 5),
    jsonb_build_object('piloto_id', u[6], 'nome', 'MinhasTeste_6', 'posicao', 6, 'status', 'DNF'),
    jsonb_build_object('piloto_id', u[7], 'nome', 'MinhasTeste_7', 'status', 'DNS')));

  -- Volta mais rápida no perfil
  perform pg_temp.como(u[2]);
  assert (select volta_mais_rapida from perfil_corridas(u[3])), 'u3 fez a volta mais rápida';
  assert not (select volta_mais_rapida from perfil_corridas(u[2])), 'u2 não';
  assert not (select volta_mais_rapida from perfil_corridas(u[5])), 'sem volta: falso';

  -- Participei (módulo PI ligado)
  perform pg_temp.como(u[3]);
  r := minhas_corridas_resumo();
  assert (r ->> 'dias_participei')::int = 30 and (r ->> 'dias_criados')::int = 60, 'períodos dos parâmetros';
  assert (r #>> '{participei,corridas}')::int = 1 and (r #>> '{participei,vitorias}')::int = 0
     and (r #>> '{participei,podios}')::int = 1, 'u3: 1 corrida, 0 vitória, 1 pódio';
  assert (r #>> '{participei,melhor_posicao}')::int = 2 and r #>> '{participei,melhor_pista}' = 'Spa', 'melhor resultado: 2º em Spa';
  perform pg_temp.como(u[2]);
  assert (minhas_corridas_resumo() #>> '{participei,vitorias}')::int = 1, 'u2 venceu';
  perform pg_temp.como(u[7]);
  r := minhas_corridas_resumo();
  assert (r #>> '{participei,corridas}')::int = 0 and r #>> '{participei,melhor_posicao}' is null, 'DNS não conta corrida';

  -- Criados
  perform pg_temp.como(u[1]);
  r := minhas_corridas_resumo();
  assert (r #>> '{criados,criados}')::int = 2 and (r #>> '{criados,cancelados}')::int = 1, 'u1: 2 criados, 1 cancelado';
  assert (r #>> '{criados,pilotos}')::int = 6 and (r #>> '{criados,media}')::numeric = 6, 'u1: 6 correram (sem DNS), média 6';
  perform pg_temp.como(u[2]);
  assert (minhas_corridas_resumo() #>> '{criados,criados}')::int = 0, 'u2 não criou nada';

  -- Módulo PI desligado: corridas = lobbies encerrados no grid; pilotos = grid
  update parametros set valor = 0 where chave = 'modulo_pi';
  perform pg_temp.como(u[2]);
  r := minhas_corridas_resumo();
  assert (r #>> '{participei,corridas}')::int = 1 and r #>> '{participei,vitorias}' is null, 'sem PI: só corridas';
  perform pg_temp.como(u[1]);
  r := minhas_corridas_resumo();
  assert (r #>> '{criados,pilotos}')::int = 7 and (r #>> '{criados,media}')::numeric = 7, 'sem PI: grid do lobby encerrado';
  update parametros set valor = 1 where chave = 'modulo_pi';

  -- Amistosa encerrada sem resultado (seção 23.9): entra na lista e no resumo
  update parametros set valor = 0 where chave = 'amistosa_exige_resultado';
  perform pg_temp.como(u[1]);
  lob3 := criar_lobby('Minhas Amistosa Encerrada', 'Fuji', 'amistosa', 8, now() + interval '2 hours', null, null, false);
  perform pg_temp.como(u[2]);
  perform entrar_lobby(lob3);
  update lobby set horario_largada = now() - interval '30 minutes', horario_original = now() - interval '30 minutes' where id = lob3;
  perform pg_temp.como(u[1]);
  perform encerrar_lobby(lob3);
  perform pg_temp.como(u[2]);
  assert (select count(*) from minhas_corridas_lista()) = 2, 'u2: corrida publicada + amistosa encerrada';
  assert (select encerrado and corrida_id is null and inscritos = 2 and tipo_final = 'amistosa'
          from minhas_corridas_lista() where lobby_id = lob3), 'linha da amistosa encerrada';
  assert (select lobby_id from minhas_corridas_lista() limit 1) = lob3, 'mais recente primeiro';
  assert (minhas_corridas_resumo() #>> '{participei,corridas}')::int = 2, 'u2: amistosa encerrada conta corrida';

  -- Histórico por plano (seção 29.2a): com as cotas ligadas, só as mais recentes do limite do plano
  update parametros set valor = 1 where chave = 'historico_corridas_piloto';
  assert (select count(*) from minhas_corridas_lista()) = 2, 'cotas desligadas: vê tudo';
  update parametros set valor = 1 where chave = 'modulo_planos';
  assert (select array_agg(lobby_id) from minhas_corridas_lista()) = array[lob3], 'plano Piloto com limite 1: só a mais recente';
  assert (minhas_corridas_resumo() #>> '{participei,corridas}')::int = 2, 'o resumo continua contando tudo';
  update piloto set plano = 'elite' where id = u[2];
  assert (select count(*) from minhas_corridas_lista()) = 2, 'Elite vê tudo';
  update piloto set plano = 'piloto', papel = 'administrador' where id = u[2];
  assert (select count(*) from minhas_corridas_lista()) = 2, 'administrador vê tudo';
  update piloto set papel = 'piloto' where id = u[2];
  update parametros set valor = 0 where chave = 'modulo_planos';
  perform pg_temp.como(u[3]);
  assert (select count(*) from minhas_corridas_lista() where encerrado) = 0, 'u3 não estava na amistosa';
  perform pg_temp.como(u[1]);
  r := minhas_corridas_resumo();
  assert (r #>> '{criados,pilotos}')::int = 8 and (r #>> '{criados,media}')::numeric = 4, 'u1: 6 + 2 do grid da amistosa, média 4';

  -- Sem login
  perform set_config('request.jwt.claims', '{"role":"anon"}', true);
  begin
    perform minhas_corridas_resumo();
  exception when others then
    falhou := position('Faça login' in sqlerrm) > 0;
  end;
  assert falhou, 'sem login não lê o resumo';

  raise exception 'OK: minhas corridas passou (dados de teste desfeitos)';
end $$;
