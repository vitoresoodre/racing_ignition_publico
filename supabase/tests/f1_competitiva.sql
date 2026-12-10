-- Teste da competitiva de F1 (especificação, seção 62.11).
--
-- Uso: npx supabase db query --linked -f supabase/tests/f1_competitiva.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: F1 competitiva passou".

create function pg_temp.como(p uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true);
end $$;

create function pg_temp.deve_falhar(p_sql text, p_trecho text) returns void language plpgsql as $$
begin
  execute p_sql;
  raise exception 'Deveria ter falhado: %', p_sql using errcode = 'P0099';
exception
  when sqlstate 'P0099' then raise;
  when others then
    if position(p_trecho in sqlerrm) = 0 then
      raise exception 'Erro inesperado em "%": %', p_sql, sqlerrm;
    end if;
end $$;

create function pg_temp.f1(p_nome text, p_categoria text default 'F1', p_bop boolean default true,
                           p_cfg jsonb default '{}', p_tipo tipo_corrida default 'competitiva') returns uuid language plpgsql as $$
begin
  return criar_lobby(p_nome, 'Monza', p_tipo, 20, now() + interval '2 hours', p_categoria, null, p_bop,
    p_configuracoes => '{"f1_qualificacao":"Curta","qualificacao_min":18,"f1_distancia":"25%"}'::jsonb || p_cfg, p_jogo => 'f1');
end $$;

-- Regras com teste próprio ficam de fora: trava de horário (59); cobrança aberta (24/10).
update parametros set valor = 0 where chave = 'modulo_agenda';
update parametros set valor = 0 where chave in ('modulo_teste_plus', 'modulo_planos', 'modulo_avaliacao');

do $$
declare
  u      uuid[] := array[]::uuid[];
  lob    uuid;
  ami    uuid;
  curta  uuid;
  corr   uuid;
  prox   jsonb;
  linhas jsonb := '[]';
begin
  update parametros set valor = 1 where chave = 'modulo_pi';
  update parametros set valor = 1 where chave = 'modulo_f1';
  update parametros set valor = 0 where chave = 'modulo_f1_competitiva';
  update parametros set valor = 6 where chave = 'minimo_pilotos_competitiva';

  -- u1 host; u2..u7 grid; u8 comissário; u9 administrador
  for n in 1..9 loop
    u := u || gen_random_uuid();
    insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (u[n], format('f1comp%s@racing-ignition.test', n),
            jsonb_build_object('aceite_termos', true, 'psn_id', format('F1Comp_%s', n), 'nome_gt7', format('F1Comp %s', n)),
            'authenticated', 'authenticated');
  end loop;
  update piloto set ea_id = 'EA_' || psn_id where id = any (u);
  update piloto set papel = 'supervisor' where id = u[8];
  update piloto set papel = 'administrador' where id = u[9];

  -- Módulo em 0: só o administrador cria; a amistosa de F1 segue livre
  perform pg_temp.como(u[1]);
  perform pg_temp.deve_falhar($q$select pg_temp.f1('Comp')$q$, 'A competitiva de F1 ainda não está liberada');
  ami := pg_temp.f1('Amistosa', p_tipo => 'amistosa', p_cfg => '{"f1_corridas":[{"pista":"Spa"}]}');
  -- O administrador cria até com carro livre (F1 World, performance realista)
  perform pg_temp.como(u[9]);
  perform pg_temp.f1('Comp do admin', 'F1 World', false);
  update parametros set valor = 1 where chave = 'modulo_f1_competitiva';

  -- Regras da competitiva de F1
  perform pg_temp.como(u[1]);
  perform pg_temp.deve_falhar($q$select pg_temp.f1('World', 'F1 World')$q$, 'categoria F1 ou F2 e a performance igual');
  perform pg_temp.deve_falhar($q$select pg_temp.f1('Realista', 'F1', false)$q$, 'categoria F1 ou F2 e a performance igual');
  perform pg_temp.deve_falhar($q$select pg_temp.f1('Duas', p_cfg => '{"f1_corridas":[{"pista":"Spa"}]}')$q$, 'uma corrida só');
  update parametros set valor = 1 where chave = 'modulo_agenda';
  perform pg_temp.deve_falhar(
    $q$select criar_lobby('Sem quali', 'Monza', 'competitiva', 20, now() + interval '30 days', 'F1', p_configuracoes => '{"f1_qualificacao":"Sem qualificação"}', p_jogo => 'f1')$q$,
    'tempo de qualificação');
  update parametros set valor = 0 where chave = 'modulo_agenda';
  perform pg_temp.f1('Corrida de F2', 'F2');

  -- O comissário muda a amistosa de várias corridas para competitiva: recusado
  perform pg_temp.como(u[8]);
  perform pg_temp.deve_falhar(format('update lobby set tipo = %L where id = %L', 'competitiva', ami), 'uma corrida só');

  -- ----- Competitiva de F1 com 7: vale PI como no GT7 -----
  perform pg_temp.como(u[1]);
  lob := pg_temp.f1('GP de F1');
  assert (select tipo = 'competitiva' and jogo = 'f1' and categoria = 'F1' and bop from lobby where id = lob), 'competitiva de F1 criada';
  -- Editar: a performance continua igual mesmo se vier "realista"; categoria F1 World recusada
  perform editar_lobby(lob, 'GP de F1', 'Monza', 20, 'F1', null, false, null, '{"f1_qualificacao":"Curta","qualificacao_min":18}');
  assert (select bop from lobby where id = lob), 'editar mantém a performance igual';
  perform pg_temp.deve_falhar(
    format($q$select editar_lobby(%L, 'GP de F1', 'Monza', 20, 'F1 World', null, true, null, '{"f1_qualificacao":"Curta","qualificacao_min":18}')$q$, lob),
    'categoria F1 ou F2');
  for n in 2..7 loop
    perform pg_temp.como(u[n]);
    perform entrar_lobby(lob);
  end loop;
  update lobby set horario_largada = now() + interval '20 minutes', horario_original = now() + interval '20 minutes' where id = lob;
  for n in 2..7 loop
    perform pg_temp.como(u[n]);
    perform confirmar_presenca(lob);
  end loop;
  update lobby set horario_largada = now() - interval '1 minute', horario_original = now() - interval '1 minute' where id = lob;
  perform tick();
  assert (select tipo = 'competitiva' and estado <> 'cancelado' and sem_codigo_em is null from lobby where id = lob),
    'com 7 continua competitiva e não cai por falta de código';
  assert (select status from lobby_status where id = lob) in ('na_pista', 'aguardando_resultado'), 'competitiva espera o resultado';

  -- O comissário publica; vale PI, cada piloto pela própria posição
  for n in 1..7 loop
    linhas := linhas || jsonb_build_array(jsonb_build_object('piloto_id', u[n], 'nome', format('F1Comp_%s', n), 'posicao', n));
  end loop;
  perform pg_temp.como(u[8]);
  corr := publicar_resultado(lob, linhas);
  assert (select tipo_final from corrida where id = corr) = 'competitiva', 'resultado competitivo';
  prox := pi_proxima_corrida();
  assert (prox ->> 'corrida_id')::uuid = corr and prox ->> 'modo' = 'completo', 'competitiva de F1 vale PI';
  assert jsonb_array_length(prox -> 'participantes') = 7, 'os 7 na fila do PI';

  -- ----- Larga com menos de 6: vira amistosa -----
  perform pg_temp.como(u[1]);
  curta := pg_temp.f1('Curta');
  for n in 2..4 loop
    perform pg_temp.como(u[n]);
    perform entrar_lobby(curta);
  end loop;
  update lobby set horario_largada = now() - interval '1 minute', horario_original = now() - interval '1 minute' where id = curta;
  perform tick();
  assert (select tipo from lobby where id = curta) = 'amistosa', 'curta vira amistosa';

  raise exception 'OK: F1 competitiva passou';
end $$;
