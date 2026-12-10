-- Teste da ficha de conduta (especificação, seções 26.3 e 26.10).
--
-- Uso: npx supabase db query --linked -f supabase/tests/ficha_conduta.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: conduta passou".

create function pg_temp.como(p uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true);
end $$;

-- Corrida competitiva publicada (direto nas tabelas) com o piloto p no status dado, há d dias.
create function pg_temp.corrida(p uuid, p_host uuid, p_status text, d integer, p_tipo text default 'competitiva') returns uuid
language plpgsql as $$
declare
  l uuid;
begin
  perform pg_temp.como(p_host);
  l := criar_lobby('Conduta Teste', 'Spa', 'amistosa', 8, now() + interval '2 hours', null, null, false);
  update lobby set horario_largada = now() - d * interval '1 day', horario_original = now() - d * interval '1 day',
                   tipo = p_tipo::tipo_corrida
  where id = l;
  insert into corrida (lobby_id, tipo_final, publicado_por, pi_processado_em, modo_pi)
  values (l, p_tipo::tipo_corrida, p_host, now(), case when p_tipo = 'competitiva' then 'completo' else 'nenhum' end);
  insert into resultado_corrida (corrida_id, piloto_id, nome_informado, posicao, status)
  select c.id, p, 'x', case when p_status = 'DNS' then null else 1 end, p_status::status_resultado from corrida c where c.lobby_id = l;
  return l;
end $$;

-- Incidente decidido contra p no lobby l.
create function pg_temp.culpa(l uuid, autor uuid, p uuid, p_estado text) returns void language sql as $$
  insert into incidente (lobby_id, autor_id, apontado_id, tipo, descricao, prova_caminho, estado, decidido_em, resposta, posicoes)
  values (l, autor, p, 'corte', 'x', format('%s/%s/%s.mp4', l, autor, gen_random_uuid()), p_estado::estado_incidente,
          case when p_estado <> 'aberto' then now() end, 'x', case when p_estado = 'penalidade' then 1 end)
$$;

-- A fase de avaliação do novato (seção 68.4) fica de fora deste teste.
update parametros set valor = 0 where chave = 'modulo_avaliacao';

do $$
declare
  u   uuid[] := array[]::uuid[];
  l   uuid[] := array[]::uuid[];
  f   jsonb;
begin
  update parametros set valor = 0 where chave in ('modulo_incidente', 'modulo_planos');
  -- u1 piloto avaliado; u2 host; u3 outro piloto; u4 comissário; u5 administrador
  for n in 1..5 loop
    u := u || gen_random_uuid();
    insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (u[n], format('conduta%s@racing-ignition.test', n),
            jsonb_build_object('aceite_termos', true, 'psn_id', format('CondutaTeste_%s', n), 'nome_gt7', format('Conduta %s', n)),
            'authenticated', 'authenticated');
  end loop;
  update piloto set papel = 'supervisor' where id = u[4];
  update piloto set papel = 'administrador' where id = u[5];

  -- 1. Fechado: só o administrador
  perform pg_temp.como(u[1]);
  assert ficha_conduta(u[1]) is null, 'fechado para o piloto';
  perform pg_temp.como(u[5]);
  assert ficha_conduta(u[1]) ->> 'faixa' = 'poucas', 'administrador vê; sem corridas = poucas';
  update parametros set valor = 1 where chave = 'modulo_incidente';

  -- 2. Quatro corridas: poucas (o mínimo é 5); DNS e amistosa não contam; fora da janela não conta
  for n in 1..4 loop
    l := l || pg_temp.corrida(u[1], u[2], 'FIN', n);
  end loop;
  perform pg_temp.corrida(u[1], u[2], 'DNS', 1);
  perform pg_temp.corrida(u[1], u[2], 'FIN', 1, 'amistosa');
  perform pg_temp.corrida(u[1], u[2], 'FIN', 70);
  perform pg_temp.como(u[1]);
  f := ficha_conduta(u[1]);
  assert (f ->> 'corridas')::int = 4 and f ->> 'faixa' = 'poucas' and not (f ->> 'piloto_limpo')::boolean, 'poucas corridas: ' || f::text;

  -- 3. Cinco corridas (uma com DNF), nenhum procedente: Limpo, e os outros veem o selo
  l := l || pg_temp.corrida(u[1], u[2], 'DNF', 2);
  perform pg_temp.culpa(l[1], u[3], u[1], 'incidente_corrida');   -- improcedente não conta
  perform pg_temp.culpa(l[2], u[3], u[1], 'aberto');              -- só apontado não conta
  perform pg_temp.como(u[1]);
  f := ficha_conduta(u[1]);
  assert f ->> 'faixa' = 'limpo' and (f ->> 'com_culpa')::int = 0 and (f ->> 'corridas')::int = 5, 'limpo: ' || f::text;
  perform pg_temp.como(u[3]);
  f := ficha_conduta(u[1]);
  assert not (f ->> 'completo')::boolean and (f ->> 'piloto_limpo')::boolean and f -> 'faixa' is null, 'outro piloto só vê o selo';

  -- 4. Um procedente em 5 corridas: 20% = Risco; com 20 corridas, 5% = Bom; 2 em 20 = 10% = Atenção
  perform pg_temp.culpa(l[3], u[3], u[1], 'advertencia');
  perform pg_temp.como(u[4]);
  f := ficha_conduta(u[1]);
  assert (f ->> 'completo')::boolean and f ->> 'faixa' = 'risco' and (f ->> 'indice')::numeric = 20, 'risco: ' || f::text;
  for n in 1..15 loop
    perform pg_temp.corrida(u[1], u[2], 'FIN', 3);
  end loop;
  perform pg_temp.como(u[4]);
  f := ficha_conduta(u[1]);
  assert f ->> 'faixa' = 'bom' and (f ->> 'indice')::numeric = 5, 'bom: ' || f::text;
  perform pg_temp.culpa(l[4], u[3], u[1], 'penalidade');
  perform pg_temp.como(u[4]);
  assert ficha_conduta(u[1]) ->> 'faixa' = 'atencao', 'atenção';
  perform pg_temp.como(u[3]);
  assert not (ficha_conduta(u[1]) ->> 'piloto_limpo')::boolean, 'sem selo de limpo';

  raise exception 'OK: conduta passou';
end $$;
