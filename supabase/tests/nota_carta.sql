-- Teste da nota da carta (especificação, seção 51.2).
--
-- Uso: npx supabase db query --linked -f supabase/tests/nota_carta.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: nota da carta passou".
-- Os pilotos reais ficam fora do ranking durante o teste (o percentil compara só os de teste).

create function pg_temp.como(p uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true);
end $$;

-- Lobby que já largou, direto na tabela (o teste é da conta, não do ciclo do lobby).
create function pg_temp.lobby(p_host uuid, p_pista text, p_categoria text) returns uuid language plpgsql as $$
declare v uuid;
begin
  insert into lobby (host_id, nome, pista, tipo, categoria, bop, vagas, horario_largada, horario_original, configuracoes)
  values (p_host, 'Nota teste', p_pista, 'competitiva', p_categoria, true, 16, now() - interval '3 hours',
          now() - interval '3 hours', '{"pneus_permitidos":["Corrida|Médio"],"paradas":1}')
  returning id into v;
  return v;
end $$;

-- Corrida publicada, com o PI já "processado". Linhas: [piloto, status, posicao, melhor volta em ms].
create function pg_temp.corrida(p_lobby uuid, p_tipo tipo_corrida, p_modo text, p_linhas jsonb) returns uuid
language plpgsql as $$
declare v uuid;
begin
  insert into corrida (lobby_id, tipo_final, modo_pi, publicado_por, pi_processado_em)
  values (p_lobby, p_tipo, p_modo, (select host_id from lobby where id = p_lobby), now())
  returning id into v;
  insert into resultado_corrida (corrida_id, piloto_id, nome_informado, status, posicao, melhor_volta_ms)
  select v, (x ->> 0)::uuid, 'teste', (x ->> 1)::status_resultado, (x ->> 2)::smallint, (x ->> 3)::integer
  from jsonb_array_elements(p_linhas) x;
  return v;
end $$;

-- Incidente já decidido contra p no lobby l.
create function pg_temp.incidente(l uuid, autor uuid, p uuid, p_estado text) returns void language sql as $$
  insert into incidente (lobby_id, autor_id, apontado_id, tipo, descricao, prova_caminho, estado, decidido_em, resposta, posicoes)
  values (l, autor, p, 'corte', 'x', format('%s/%s/%s.mp4', l, autor, gen_random_uuid()), p_estado::estado_incidente,
          now(), 'x', case when p_estado = 'penalidade' then 1 end)
$$;

-- A trava de horário (seção 59) fica de fora deste teste: os lobbies dele são colados.
update parametros set valor = 0 where chave = 'modulo_agenda';

-- A fase de avaliação do novato (seção 68.4) fica de fora deste teste.
update parametros set valor = 0 where chave = 'modulo_avaliacao';

do $$
declare
  u  uuid[] := array[]::uuid[];
  la uuid; lb uuid; lc uuid; le uuid;
  c  jsonb;
  n  jsonb;
begin
  update parametros set valor = 1 where chave = 'modulo_carta';
  update parametros set valor = 0 where chave in ('modulo_nota_carta', 'modulo_planos', 'modulo_incidente');

  -- u1..u4 no ranking; u5 fora do ranking (sem competitiva há 90 dias); u6 sem corrida; u7 administrador
  for i in 1..7 loop
    u := u || gen_random_uuid();
    insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (u[i], format('nota%s@racing-ignition.test', i),
            jsonb_build_object('aceite_termos', true, 'psn_id', format('NotaTeste_%s', i), 'nome_gt7', format('Nota %s', i)),
            'authenticated', 'authenticated');
  end loop;
  update piloto set papel = 'administrador' where id = u[7];

  update piloto set ultima_competitiva_em = now() - interval '90 days'
  where ultima_competitiva_em is not null and not (id = any (u));
  update piloto p set pi = x.pi, corridas_competitivas = x.n, ultima_competitiva_em = now() - x.dias * interval '1 day'
  from (values (u[1], 1500, 3, 0), (u[2], 1400, 3, 0), (u[3], 1300, 3, 0), (u[4], 1200, 3, 0),
               (u[5], 1450, 1, 90)) as x(id, pi, n, dias)
  where p.id = x.id;

  -- Três competitivas que valeram PI: 2 categorias, 3 pistas. Voltas: u1 a melhor; u4 a 30% (teto 15%).
  la := pg_temp.lobby(u[1], 'Interlagos', 'Gr.3');
  lb := pg_temp.lobby(u[1], 'Spa-Francorchamps', 'Gr.3');
  lc := pg_temp.lobby(u[1], 'Suzuka', 'Gr.4');
  perform pg_temp.corrida(la, 'competitiva', 'completo', jsonb_build_array(
    jsonb_build_array(u[1], 'FIN', 1, 100000), jsonb_build_array(u[2], 'FIN', 2, 101000),
    jsonb_build_array(u[3], 'FIN', 3, 102000), jsonb_build_array(u[5], 'FIN', 4, 105000),
    jsonb_build_array(u[4], 'FIN', 5, 130000)));
  perform pg_temp.corrida(lb, 'competitiva', 'completo', jsonb_build_array(
    jsonb_build_array(u[1], 'FIN', 1, 100000), jsonb_build_array(u[2], 'FIN', 2, 101000),
    jsonb_build_array(u[3], 'FIN', 3, 102000), jsonb_build_array(u[4], 'FIN', 4, 130000),
    jsonb_build_array(u[6], 'DNS', null, null)));
  perform pg_temp.corrida(lc, 'competitiva', 'completo', jsonb_build_array(
    jsonb_build_array(u[1], 'FIN', 1, 100000), jsonb_build_array(u[2], 'FIN', 2, 101000),
    jsonb_build_array(u[3], 'FIN', 3, 102000), jsonb_build_array(u[4], 'DNF', null, 130000)));
  -- Amistosa não conta (u4 com a volta mais rápida de todas).
  le := pg_temp.lobby(u[1], 'Monza', 'Gr.1');
  perform pg_temp.corrida(le, 'amistosa', 'nenhum', jsonb_build_array(
    jsonb_build_array(u[4], 'FIN', 1, 90000), jsonb_build_array(u[1], 'DNF', null, 99000),
    jsonb_build_array(u[2], 'DSQ', null, 99500), jsonb_build_array(u[3], 'FIN', 2, 99800)));

  -- Incidente procedente contra u4 conta; o que u4 abriu e não foi procedente não conta para ninguém.
  perform pg_temp.incidente(la, u[1], u[4], 'advertencia');
  perform pg_temp.incidente(lb, u[4], u[1], 'incidente_corrida');

  -- Módulo fechado: o piloto vê a carta com os seis números, sem nota.
  perform pg_temp.como(u[1]);
  assert not pode_nota_carta(), 'nota fechada: piloto não vê';
  c := carta_piloto(u[1]);
  assert c is not null and (c ->> 've_nota')::boolean = false, 'nota fechada: carta sem a nota';
  assert c -> 'nota' = 'null'::jsonb, 'nota fechada: nota nula';
  assert (c -> 'numeros' ->> 'corridas')::integer = 3, 'os seis números continuam';

  -- O administrador vê.
  perform pg_temp.como(u[7]);
  assert pode_nota_carta(), 'nota fechada: o administrador vê';
  n := carta_piloto(u[1]) -> 'nota';
  -- u1: Posição e Velocidade no topo (99); Segurança 99; Experiência 40 + 59 × (0,4×3/50 + 0,3×2/5 + 0,3×3/15) = 52
  assert (n ->> 'posicao')::integer = 99, format('u1 posição: %s', n);
  assert (n ->> 'velocidade')::integer = 99, format('u1 velocidade: %s', n);
  assert (n ->> 'seguranca')::integer = 99, format('u1 segurança (incidente que não foi procedente não conta): %s', n);
  assert (n ->> 'experiencia')::integer = 52, format('u1 experiência: %s', n);
  assert (n ->> 'nota')::integer = 94, format('u1 nota: %s', n);
  assert (n ->> 'velocidade_neutra')::boolean = false, 'u1 tem 3 corridas com volta';

  -- u2: 2 dos 3 outros abaixo: 40 + 59 × 2/3 = 79 (Posição e Velocidade); nota 81
  n := carta_piloto(u[2]) -> 'nota';
  assert (n ->> 'posicao')::integer = 79 and (n ->> 'velocidade')::integer = 79, format('u2: %s', n);
  assert (n ->> 'nota')::integer = 81, format('u2 nota: %s', n);

  -- u4: último em tudo (40); Segurança 99 − 15 (1 DNF, piso de 10 corridas) − 25 (1 incidente) = 59; nota 45
  n := carta_piloto(u[4]) -> 'nota';
  assert (n ->> 'posicao')::integer = 40 and (n ->> 'velocidade')::integer = 40, format('u4: %s', n);
  assert (n ->> 'seguranca')::integer = 59, format('u4 segurança: %s', n);
  assert (n ->> 'nota')::integer = 45, format('u4 nota: %s', n);

  -- u5 fora do ranking: tem nota, contra o grupo do ranking; 1 corrida com volta → Velocidade neutra (70)
  n := carta_piloto(u[5]) -> 'nota';
  assert (n ->> 'posicao')::integer = 84, format('u5 posição (3 de 4 abaixo): %s', n);
  assert (n ->> 'velocidade')::integer = 70 and (n ->> 'velocidade_neutra')::boolean, format('u5 velocidade neutra: %s', n);
  assert (n ->> 'experiencia')::integer = 45, format('u5 experiência: %s', n);
  assert (n ->> 'nota')::integer = 79, format('u5 nota: %s', n);

  -- u6 só tem DNS: sem nota (a carta mostra "—").
  c := carta_piloto(u[6]);
  assert (c ->> 've_nota')::boolean and c -> 'nota' = 'null'::jsonb, 'só DNS: sem nota';

  -- Parâmetros mexem na conta: DNF valendo 30 → Segurança de u4 = 99 − 30 − 25 = 44.
  update parametros set valor = 30 where chave = 'nota_seguranca_dnf';
  assert (carta_piloto(u[4]) -> 'nota' ->> 'seguranca')::integer = 44, 'parâmetro da Segurança';
  update parametros set valor = 15 where chave = 'nota_seguranca_dnf';
  -- Sem o piso de 10 corridas, 1 DNF e 1 incidente em 3 corridas derrubam para o mínimo (40).
  update parametros set valor = 1 where chave = 'nota_seguranca_corridas_min';
  assert (carta_piloto(u[4]) -> 'nota' ->> 'seguranca')::integer = 40, 'Segurança tem mínimo de 40';
  update parametros set valor = 10 where chave = 'nota_seguranca_corridas_min';

  -- Módulo aberto: o piloto vê a própria nota e a dos outros.
  update parametros set valor = 1 where chave = 'modulo_nota_carta';
  perform pg_temp.como(u[3]);
  assert pode_nota_carta(), 'nota aberta: piloto vê';
  assert (carta_piloto(u[1]) -> 'nota' ->> 'nota')::integer = 94, 'nota aberta: piloto vê a nota de outro';

  -- nota_carta é interna (só via carta_piloto).
  assert not has_function_privilege('authenticated', 'nota_carta(uuid)', 'execute'), 'nota_carta fechada para o site';
  assert has_function_privilege('authenticated', 'pode_nota_carta()', 'execute'), 'pode_nota_carta aberta';

  raise exception 'OK: nota da carta passou';
end $$;
