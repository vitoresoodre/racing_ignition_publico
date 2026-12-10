-- Teste dos líderes do turno (especificação, seção 40.8).
--
-- Uso: npx supabase db query --linked -f supabase/tests/lideres_turno.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: líderes passou".
-- Usa turnos de número alto (9000 a 9002), já fechados, para não tocar no turno de verdade.

create function pg_temp.como(p uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true);
end $$;

create function pg_temp.classificar(p_turno integer, p_piloto uuid, p_posicao integer, p_divisao divisao) returns void
language sql as $$
  insert into turno_classificacao (turno_numero, piloto_id, posicao, total, pi_fechamento, decil, percentual, divisao_nova, corridas_turno)
  values (p_turno, p_piloto, p_posicao, 8, 1600 - p_posicao * 10, p_posicao, p_posicao * 10, p_divisao, 4)
$$;

-- A fase de avaliação do novato (seção 68.4) fica de fora deste teste.
update parametros set valor = 0 where chave = 'modulo_avaliacao';

do $$
declare
  u uuid[] := array[]::uuid[];
  t jsonb;
begin
  -- u1..u9 pilotos; u10 administrador
  for n in 1..10 loop
    u := u || gen_random_uuid();
    insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (u[n], format('lideres%s@racing-ignition.test', n),
            jsonb_build_object('aceite_termos', true, 'psn_id', format('LideresTeste_%s', n), 'nome_gt7', format('Lideres %s', n)),
            'authenticated', 'authenticated');
  end loop;
  update piloto set papel = 'administrador' where id = u[10];

  insert into turno (numero, inicio, fim, fechado_em, ordem_inicio, ordem_fim, ranking_total, lideres_em) values
    (9000, now() - interval '90 days', now() - interval '60 days', now() - interval '60 days', 0, 0, 8, now()),
    (9001, now() - interval '60 days', now() - interval '30 days', now() - interval '30 days', 0, 0, 8, null),
    (9002, now() - interval '30 days', now() - interval '1 hour',  now() - interval '1 hour',  0, 0, 8, null);

  -- Fechamento anterior: u1..u8 em ordem
  for n in 1..8 loop
    perform pg_temp.classificar(9000, u[n], n, 'chama');
  end loop;
  -- Turno 9001: u7 sobe de 7º para 2º e u8 de 8º para 3º (os dois +5); u6 saiu do ranking; u9 chegou
  perform pg_temp.classificar(9001, u[1], 1, 'ignicao');
  perform pg_temp.classificar(9001, u[7], 2, 'combustao');
  perform pg_temp.classificar(9001, u[8], 3, 'combustao');
  perform pg_temp.classificar(9001, u[2], 4, 'chama');
  perform pg_temp.classificar(9001, u[3], 5, 'chama');
  perform pg_temp.classificar(9001, u[4], 6, 'faisca');
  perform pg_temp.classificar(9001, u[5], 7, 'faisca');
  perform pg_temp.classificar(9001, u[9], 8, 'faisca');
  -- Turno 9002: ninguém ganhou posição (u9 cai fora, o resto igual)
  perform pg_temp.classificar(9002, u[1], 1, 'ignicao');
  perform pg_temp.classificar(9002, u[7], 2, 'combustao');
  perform pg_temp.classificar(9002, u[8], 3, 'combustao');
  perform pg_temp.classificar(9002, u[2], 4, 'chama');
  perform pg_temp.classificar(9002, u[3], 5, 'chama');
  perform pg_temp.classificar(9002, u[4], 6, 'faisca');
  perform pg_temp.classificar(9002, u[5], 7, 'faisca');

  -- Módulo fechado: grava os líderes, mas não avisa
  update parametros set valor = 0 where chave = 'modulo_selos';
  perform turno_premiar(9001);
  assert (select count(*) from turno_lider where turno_numero = 9001) = 5, '4 Top 1 e 1 progressão';
  assert (select piloto_id from turno_lider where turno_numero = 9001 and divisao = 'ignicao') = u[1], 'Top 1 da Ignição';
  assert (select piloto_id from turno_lider where turno_numero = 9001 and divisao = 'combustao') = u[7], 'Top 1 da Combustão: a melhor posição da divisão';
  assert (select piloto_id from turno_lider where turno_numero = 9001 and divisao = 'chama') = u[2], 'Top 1 da Chama';
  assert (select piloto_id from turno_lider where turno_numero = 9001 and divisao = 'faisca') = u[4], 'Top 1 da Faísca';
  assert (select (piloto_id, posicoes, posicao_inicio, posicao_fim) = (u[7], 5, 7, 2) from turno_lider
          where turno_numero = 9001 and tipo = 'progressao'), 'progressão: empate em +5 vai para a melhor posição final';
  assert (select lideres_em is not null from turno where numero = 9001), 'turno marcado como premiado';
  assert not exists (select 1 from notificacao where tipo = 'turno_lider' and usuario_id = any (u)), 'módulo fechado: ninguém avisado';

  -- Módulo aberto: refazer avisa quem entra na lista; quem já estava não recebe de novo
  update parametros set valor = 1 where chave = 'modulo_selos';
  delete from turno_lider where turno_numero = 9001 and piloto_id = u[1];
  perform turno_premiar(9001);
  assert (select count(*) from turno_lider where turno_numero = 9001) = 5, 'refazer mantém os 5';
  assert (select count(*) from notificacao where tipo = 'turno_lider' and usuario_id = u[1]) = 1, 'quem entrou na lista é avisado';
  assert not exists (select 1 from notificacao where tipo = 'turno_lider' and usuario_id = u[7]), 'quem já estava não é avisado de novo';
  assert (select texto from notificacao where tipo = 'turno_lider' and usuario_id = u[1]) like '%Turno 9001 como Top 1 da Ignição%', 'texto do Top 1';

  -- Pelo relógio: premia o que falta; turno sem ninguém subindo não tem progressão
  perform turno_premiar_pendentes();
  assert (select count(*) from turno_lider where turno_numero = 9002 and tipo = 'top1') = 4, 'turno 9002: 4 Top 1';
  assert not exists (select 1 from turno_lider where turno_numero = 9002 and tipo = 'progressao'), 'ninguém subiu: sem progressão';
  assert (select count(*) from notificacao where tipo = 'turno_lider' and usuario_id = u[7]) = 1, 'u7 avisado do Top 1 no 9002';
  assert not exists (select 1 from turno where numero >= 9001 and lideres_em is null), 'nada pendente';

  -- O turno 0 (classificação inicial) e um turno aberto não geram líderes
  perform turno_premiar(0);
  assert not exists (select 1 from turno_lider where turno_numero = 0), 'turno 0 sem líderes';
  perform turno_premiar((select numero from turno where fechado_em is null));
  assert not exists (select 1 from turno_lider tl join turno tu on tu.numero = tl.turno_numero where tu.fechado_em is null), 'turno aberto sem líderes';

  -- Títulos no perfil: contador por divisão e progressão
  perform pg_temp.como(u[2]);
  t := perfil_indicadores(u[7]) -> 'titulos';
  assert t -> 'top1' = '[{"divisao": "combustao", "turnos": [9002, 9001]}]'::jsonb, 'Top 1 da Combustão ×2';
  assert t -> 'progressao' = '[{"de": 7, "para": 2, "turno": 9001, "posicoes": 5}]'::jsonb, 'Maior progressão no perfil';
  t := perfil_indicadores(u[9]) -> 'titulos';
  assert t -> 'top1' = '[]'::jsonb and t -> 'progressao' = '[]'::jsonb, 'quem não liderou';
  assert (perfil_indicadores(u[7]) -> 'marcos' ->> 'largada')::integer = 0, 'os marcos continuam vindo';

  raise exception 'OK: líderes passou (dados de teste desfeitos)';
end $$;
