-- Teste da Carta do Piloto (especificação, seção 48).
--
-- Uso: npx supabase db query --linked -f supabase/tests/carta.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: carta passou".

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

-- Lobby que já largou, direto na tabela (o teste é da conta, não do ciclo do lobby).
create function pg_temp.lobby(p_host uuid) returns uuid language plpgsql as $$
declare v uuid;
begin
  insert into lobby (host_id, nome, pista, tipo, categoria, bop, vagas, horario_largada, horario_original, configuracoes)
  values (p_host, 'Carta teste', 'Interlagos', 'competitiva', 'Gr.3', true, 16, now() - interval '3 hours',
          now() - interval '3 hours', '{"pneus_permitidos":["Corrida|Médio"],"paradas":1}')
  returning id into v;
  return v;
end $$;

-- Corrida publicada, com o PI já "processado". Linhas: [piloto, status, posicao, largada].
create function pg_temp.corrida(p_lobby uuid, p_tipo tipo_corrida, p_modo text, p_linhas jsonb) returns uuid
language plpgsql as $$
declare v uuid;
begin
  insert into corrida (lobby_id, tipo_final, modo_pi, publicado_por, pi_processado_em)
  values (p_lobby, p_tipo, p_modo, (select host_id from lobby where id = p_lobby), now())
  returning id into v;
  insert into resultado_corrida (corrida_id, piloto_id, nome_informado, status, posicao, posicao_largada)
  select v, (x ->> 0)::uuid, 'teste', (x ->> 1)::status_resultado, (x ->> 2)::smallint, (x ->> 3)::integer
  from jsonb_array_elements(p_linhas) x;
  return v;
end $$;

-- Desde 24/10 a cobrança está aberta (conta nova nasce no Plus e as cotas valem): o teste começa com
-- as duas desligadas e liga o que precisar.
update parametros set valor = 0 where chave in ('modulo_teste_plus', 'modulo_planos', 'modulo_avaliacao');

do $$
declare
  u    uuid[] := array[]::uuid[];
  c    jsonb;
  n    jsonb;
  pa   uuid; pb uuid;
begin
  -- u1..u6 pilotos; u7 administrador
  for i in 1..7 loop
    u := u || gen_random_uuid();
    insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (u[i], format('carta%s@racing-ignition.test', i),
            jsonb_build_object('aceite_termos', true, 'psn_id', format('CartaTeste_%s', i), 'nome_gt7', format('Carta %s', i)),
            'authenticated', 'authenticated');
  end loop;
  update piloto set papel = 'administrador' where id = u[7];

  -- Módulo fechado: só o administrador
  update parametros set valor = 0 where chave = 'modulo_carta';
  perform pg_temp.como(u[1]);
  assert not pode_carta(), 'carta fechada: piloto não vê';
  assert carta_piloto(u[1]) is null, 'carta fechada: nada para o piloto';
  perform pg_temp.como(u[7]);
  assert pode_carta(), 'carta fechada: o administrador vê';
  c := carta_piloto(u[1]);
  assert c is not null, 'o administrador vê a carta de qualquer piloto';
  assert c ->> 'sem_foto' = 'raposa', 'sem foto: raposa por padrão';
  assert c ->> 'material' = 'piloto', 'etapa 1: material do Piloto';
  assert (c -> 'numeros' ->> 'corridas')::integer = 0 and (c -> 'numeros' ->> 'posicoes')::integer = 0, 'sem corridas: zeros';
  assert c -> 'paddock' = 'null'::jsonb or c ->> 'paddock' is null, 'sem paddock';
  assert carta_piloto(gen_random_uuid()) is null, 'piloto que não existe';

  update parametros set valor = 1 where chave = 'modulo_carta';

  -- Corridas de u1:
  --  1) competitiva com classificação: largou 4º, venceu (+3 posições)
  --  2) competitiva com classificação: pole e 2º
  --  3) competitiva com classificação: pole e DSQ (pole não conta)
  --  4) competitiva sem classificação: DNF
  --  5) competitiva: DNS (não conta)
  --  6) amistosa: venceu (não conta)
  --  7) competitiva que virou amistosa por falta de pilotos (modo so_dns): não conta
  --  8) competitiva com classificação: largou 2º, chegou 5º (perder não desconta)
  perform pg_temp.corrida(pg_temp.lobby(u[2]), 'competitiva', 'completo', jsonb_build_array(
    jsonb_build_array(u[1], 'FIN', 1, 4), jsonb_build_array(u[2], 'FIN', 2, 1), jsonb_build_array(u[3], 'FIN', 3, 2),
    jsonb_build_array(u[4], 'FIN', 4, 3), jsonb_build_array(u[5], 'FIN', 5, 5), jsonb_build_array(u[6], 'FIN', 6, 6)));
  perform pg_temp.corrida(pg_temp.lobby(u[2]), 'competitiva', 'completo', jsonb_build_array(
    jsonb_build_array(u[2], 'FIN', 1, 2), jsonb_build_array(u[1], 'FIN', 2, 1), jsonb_build_array(u[3], 'FIN', 3, 3),
    jsonb_build_array(u[4], 'FIN', 4, 4), jsonb_build_array(u[5], 'FIN', 5, 5), jsonb_build_array(u[6], 'FIN', 6, 6)));
  perform pg_temp.corrida(pg_temp.lobby(u[2]), 'competitiva', 'completo', jsonb_build_array(
    jsonb_build_array(u[2], 'FIN', 1, 2), jsonb_build_array(u[3], 'FIN', 2, 3), jsonb_build_array(u[4], 'FIN', 3, 4),
    jsonb_build_array(u[5], 'FIN', 4, 5), jsonb_build_array(u[6], 'FIN', 5, 6), jsonb_build_array(u[1], 'DSQ', null, 1)));
  perform pg_temp.corrida(pg_temp.lobby(u[2]), 'competitiva', 'completo', jsonb_build_array(
    jsonb_build_array(u[2], 'FIN', 1, null), jsonb_build_array(u[1], 'DNF', null, null)));
  perform pg_temp.corrida(pg_temp.lobby(u[2]), 'competitiva', 'completo', jsonb_build_array(
    jsonb_build_array(u[2], 'FIN', 1, null), jsonb_build_array(u[1], 'DNS', null, null)));
  perform pg_temp.corrida(pg_temp.lobby(u[2]), 'amistosa', 'nenhum', jsonb_build_array(
    jsonb_build_array(u[1], 'FIN', 1, 3), jsonb_build_array(u[2], 'FIN', 2, 1)));
  perform pg_temp.corrida(pg_temp.lobby(u[2]), 'amistosa', 'so_dns', jsonb_build_array(
    jsonb_build_array(u[1], 'FIN', 1, 1), jsonb_build_array(u[2], 'FIN', 2, 2)));
  perform pg_temp.corrida(pg_temp.lobby(u[2]), 'competitiva', 'completo', jsonb_build_array(
    jsonb_build_array(u[2], 'FIN', 1, 1), jsonb_build_array(u[3], 'FIN', 2, 3), jsonb_build_array(u[4], 'FIN', 3, 4),
    jsonb_build_array(u[5], 'FIN', 4, 5), jsonb_build_array(u[1], 'FIN', 5, 2), jsonb_build_array(u[6], 'FIN', 6, 6)));

  perform pg_temp.como(u[3]);
  assert pode_carta(), 'carta aberta: todos veem';
  c := carta_piloto(u[1]);
  n := c -> 'numeros';
  assert (n ->> 'corridas')::integer = 5,    format('corridas: 5 (DNS, amistosa e so_dns fora), veio %s', n ->> 'corridas');
  assert (n ->> 'vitorias')::integer = 1,    'vitórias: 1 (a amistosa não conta)';
  assert (n ->> 'podios')::integer = 2,      'pódios: 2';
  assert (n ->> 'poles')::integer = 1,       format('poles: 1 (a do DSQ não conta), veio %s', n ->> 'poles');
  assert (n ->> 'terminadas')::integer = 3,  'terminadas: 3 de 5';
  assert (n ->> 'posicoes')::integer = 3,    format('posições ganhas: só as subidas, veio %s', n ->> 'posicoes');

  -- Divisão: a do piloto
  update piloto set divisao = 'chama' where id = u[1];
  assert carta_piloto(u[1]) ->> 'divisao' = 'chama', 'divisão do piloto';
  update piloto set divisao = null where id = u[1];
  assert carta_piloto(u[1]) ->> 'divisao' is null, 'fora do ranking: sem divisão';

  -- Escudo: o paddock em que é líder; senão, o primeiro em que entrou
  insert into paddock (nome, sigla, lider_id) values ('Carta Paddock A', 'CPA', u[2]) returning id into pa;
  insert into paddock (nome, sigla, lider_id) values ('Carta Paddock B', 'CPB', u[1]) returning id into pb;
  insert into paddock_membro (paddock_id, piloto_id, papel, entrou_em) values
    (pa, u[2], 'lider', now() - interval '3 days'), (pa, u[1], 'membro', now() - interval '2 days');
  assert carta_piloto(u[1]) -> 'paddock' ->> 'sigla' = 'CPA', 'membro de um paddock: o escudo dele';
  insert into paddock_membro (paddock_id, piloto_id, papel, entrou_em) values (pb, u[1], 'lider', now() - interval '1 day');
  assert carta_piloto(u[1]) -> 'paddock' ->> 'sigla' = 'CPB', 'líder: o escudo do paddock que lidera';
  delete from paddock_membro where paddock_id = pb and piloto_id = u[1];
  insert into paddock_membro (paddock_id, piloto_id, papel, entrou_em) values (pb, u[1], 'membro', now() - interval '1 day');
  assert carta_piloto(u[1]) -> 'paddock' ->> 'sigla' = 'CPA', 'sem liderar: o primeiro em que entrou';

  -- Raposa ou capacete: o próprio piloto e o administrador; outro piloto não
  perform pg_temp.como(u[1]);
  perform definir_carta_sem_foto(u[1], 'capacete');
  assert (select carta_sem_foto from piloto where id = u[1]) = 'capacete', 'o piloto escolhe o capacete';
  perform pg_temp.deve_falhar(format('select definir_carta_sem_foto(%L, %L)', u[1], 'dragão'), 'raposa ou o capacete');
  perform pg_temp.como(u[3]);
  perform pg_temp.deve_falhar(format('select definir_carta_sem_foto(%L, %L)', u[1], 'raposa'), '');
  assert (select carta_sem_foto from piloto where id = u[1]) = 'capacete', 'outro piloto não muda';
  perform pg_temp.como(u[7]);
  perform definir_carta_sem_foto(u[1], 'raposa');
  assert (select carta_sem_foto from piloto where id = u[1]) = 'raposa', 'o administrador muda';

  -- Material por plano (seção 48.3): u2 Plus, u3 Elite, u4 Líder, u5 Elite vencido
  update piloto set plano = 'plus' where id = u[2];
  update piloto set plano = 'elite' where id = u[3];
  update piloto set plano = 'lider' where id = u[4];
  update piloto set plano = 'elite', plano_ate = now() - interval '1 day' where id = u[5];
  update parametros set valor = 0 where chave = 'modulo_planos';
  perform pg_temp.como(u[1]);
  assert carta_piloto(u[3]) ->> 'material' = 'elite', 'sem as cotas por plano: o Elite fica com a Elite (seção 48.3b)';
  assert carta_piloto(u[2]) ->> 'material' = 'piloto', 'sem as cotas por plano: o Plus vê a carta do Piloto';
  assert carta_piloto(u[4]) ->> 'material' = 'elite', 'sem as cotas por plano: o Líder fica com a Elite (seção 48.3b)';
  perform pg_temp.como(u[7]);
  assert carta_piloto(u[2]) ->> 'material' = 'plus', 'o administrador vê o material de verdade';
  assert carta_piloto(u[4]) ->> 'material' = 'lider', 'o administrador vê a carta do Líder';
  update parametros set valor = 1 where chave = 'modulo_planos';
  perform pg_temp.como(u[1]);
  assert carta_piloto(u[1]) ->> 'material' = 'piloto', 'plano grátis: grafite';
  assert carta_piloto(u[2]) ->> 'material' = 'plus', 'Plus';
  assert carta_piloto(u[3]) ->> 'material' = 'elite', 'Elite';
  assert carta_piloto(u[4]) ->> 'material' = 'lider', 'Líder';
  assert carta_piloto(u[5]) ->> 'material' = 'piloto', 'plano vencido: a carta cai junto';

  -- Faixa de conquista (seção 48.5): a mais recente dentro de lideres_cartao_dias
  update parametros set valor = 7 where chave = 'lideres_cartao_dias';
  perform pg_temp.como(u[3]);
  assert carta_piloto(u[1]) -> 'faixa' = 'null'::jsonb, 'sem conquista: sem faixa';
  insert into turno (numero, inicio, fim, fechado_em, ordem_inicio, ordem_fim, ranking_total, lideres_em) values
    (9100, now() - interval '60 days', now() - interval '30 days', now() - interval '30 days', 0, 0, 8, now() - interval '30 days'),
    (9101, now() - interval '30 days', now() - interval '2 days', now() - interval '2 days', 0, 0, 8, now() - interval '2 days');
  -- Top 1 antigo (fora do prazo): não aparece
  insert into turno_lider (turno_numero, tipo, divisao, piloto_id, posicao_fim, pi_fechamento, criado_em)
  values (9100, 'top1', 'chama', u[1], 3, 1350, now() - interval '30 days');
  assert carta_piloto(u[1]) -> 'faixa' = 'null'::jsonb, 'conquista fora do prazo: sem faixa';
  -- Maior progressão há 2 dias: aparece
  insert into turno_lider (turno_numero, tipo, piloto_id, posicao_fim, posicao_inicio, posicoes, pi_fechamento, criado_em)
  values (9101, 'progressao', u[1], 2, 9, 7, 1380, now() - interval '2 days');
  c := carta_piloto(u[1]) -> 'faixa';
  assert c ->> 'tipo' = 'progressao' and (c ->> 'turno')::integer = 9101, 'Maior progressão no prazo';
  -- Venceu um evento ontem: a mais recente vale
  insert into evento (nome, multiplicador, criado_por) values ('Carta Evento', 2, u[7]) returning id into pa;
  insert into evento_selo (evento_id, piloto_id, pontos, ganho_em) values (pa, u[1], 50, now() - interval '1 day');
  c := carta_piloto(u[1]) -> 'faixa';
  assert c ->> 'tipo' = 'evento' and c ->> 'nome' = 'Carta Evento', 'a conquista mais recente vale';
  -- Top 1 hoje
  insert into turno_lider (turno_numero, tipo, divisao, piloto_id, posicao_fim, pi_fechamento, criado_em)
  values (9101, 'top1', 'faisca', u[1], 6, 1290, now());
  c := carta_piloto(u[1]) -> 'faixa';
  assert c ->> 'tipo' = 'top1' and c ->> 'divisao' = 'faisca', 'Top 1 da divisão';
  -- Prazo menor: só cabe o de hoje; prazo 0: nenhuma
  update parametros set valor = 0 where chave = 'lideres_cartao_dias';
  assert carta_piloto(u[1]) -> 'faixa' = 'null'::jsonb, 'prazo 0: sem faixa';
  update parametros set valor = 7 where chave = 'lideres_cartao_dias';
  -- Vale para qualquer plano (u1 é grátis) e não aparece na carta de outro piloto
  assert carta_piloto(u[2]) -> 'faixa' = 'null'::jsonb, 'a faixa é do piloto que conquistou';

  -- Tirar o fundo (seção 48.1a): u2 Plus, u3 Elite, u5 Elite vencido; modulo_planos = 1
  update parametros set valor = 1 where chave = 'modulo_planos';
  update piloto set avatar_caminho = u[3] || '/foto.webp' where id = u[3];
  perform pg_temp.como(u[3]);
  assert carta_piloto(u[3]) ->> 'pode_tirar_fundo' = 'true', 'Elite pode tirar o fundo';
  perform pg_temp.deve_falhar(format('select definir_foto_sem_fundo(%L, %L)', u[3], u[1] || '/x.webp'), 'pasta do piloto');
  perform definir_foto_sem_fundo(u[3], u[3] || '/sem-fundo.webp');
  assert carta_piloto(u[3]) -> 'foto_sem_fundo' = 'null'::jsonb, 'guardada, mas com a opção desligada: a original';
  perform definir_carta_sem_fundo(u[3], true);
  assert carta_piloto(u[3]) ->> 'foto_sem_fundo' = u[3] || '/sem-fundo.webp', 'opção ligada: a recortada';
  -- O plano cai: volta a original, sem perder a recortada; o plano volta: a recortada volta
  update piloto set plano = 'plus' where id = u[3];
  assert carta_piloto(u[3]) -> 'foto_sem_fundo' = 'null'::jsonb, 'plano abaixo do Elite: a original';
  assert (select avatar_sem_fundo_caminho from piloto where id = u[3]) is not null, 'a recortada fica guardada';
  update piloto set plano = 'elite' where id = u[3];
  assert carta_piloto(u[3]) ->> 'foto_sem_fundo' is not null, 'de volta ao Elite: a recortada volta';
  -- Sem foto original, não há recortada
  update piloto set avatar_caminho = null where id = u[3];
  assert carta_piloto(u[3]) -> 'foto_sem_fundo' = 'null'::jsonb, 'sem foto: sem recortada';
  -- Plus e Elite vencido não ligam; desligar sempre pode
  perform pg_temp.como(u[2]);
  assert carta_piloto(u[2]) ->> 'pode_tirar_fundo' = 'false', 'Plus não tira o fundo';
  perform pg_temp.deve_falhar(format('select definir_carta_sem_fundo(%L, true)', u[2]), 'Piloto Elite');
  perform definir_carta_sem_fundo(u[2], false);
  perform pg_temp.como(u[5]);
  perform pg_temp.deve_falhar(format('select definir_carta_sem_fundo(%L, true)', u[5]), 'Piloto Elite');
  -- O administrador liga para qualquer um
  perform pg_temp.como(u[7]);
  perform definir_carta_sem_fundo(u[2], true);
  assert (select carta_sem_fundo from piloto where id = u[2]), 'o administrador liga';
  -- Sem as cotas por plano: aberto para todos
  update parametros set valor = 0 where chave = 'modulo_planos';
  perform pg_temp.como(u[1]);
  assert carta_piloto(u[1]) ->> 'pode_tirar_fundo' = 'true', 'sem as cotas por plano: todos tiram o fundo';
  perform definir_carta_sem_fundo(u[1], true);

  -- Material fixado pelo administrador (seção 48.3a): vale para todos, sem mudar o plano,
  -- mas só até o nível do plano (Piloto < Plus < Elite < Líder). u2 Plus, u3 Elite, u4 Líder.
  update parametros set valor = 0 where chave = 'modulo_planos';
  update piloto set plano = 'elite', plano_ate = null where id = u[3];
  perform pg_temp.como(u[1]);
  perform pg_temp.deve_falhar(format('select definir_carta_material(%L, %L)', u[2], 'plus'), 'Só o administrador');
  perform pg_temp.como(u[7]);
  perform pg_temp.deve_falhar(format('select definir_carta_material(%L, %L)', u[1], 'elite'), 'plano acima');
  perform pg_temp.deve_falhar(format('select definir_carta_material(%L, %L)', u[2], 'elite'), 'plano acima');
  perform definir_carta_material(u[4], 'elite');
  assert (select plano from piloto where id = u[4]) = 'lider', 'o plano não muda';
  perform definir_carta_material(u[2], 'plus');
  perform pg_temp.como(u[1]);
  assert carta_piloto(u[4]) ->> 'material' = 'elite', 'Líder com material Elite: todos veem, mesmo sem as cotas por plano';
  assert carta_piloto(u[2]) ->> 'material' = 'plus', 'Plus com o material do próprio plano';
  update parametros set valor = 1 where chave = 'modulo_planos';
  assert carta_piloto(u[4]) ->> 'material' = 'elite', 'material fixado vale por cima do plano';
  -- O plano cai: a carta volta à regra do plano; o material fica guardado e volta com o plano
  update piloto set plano = 'piloto' where id = u[4];
  assert carta_piloto(u[4]) ->> 'material' = 'piloto', 'plano abaixo do material: volta à regra do plano';
  assert (select carta_material from piloto where id = u[4]) = 'elite', 'o material fica guardado';
  update piloto set plano = 'lider' where id = u[4];
  assert carta_piloto(u[4]) ->> 'material' = 'elite', 'plano de volta: o material volta';
  perform pg_temp.como(u[7]);
  perform definir_carta_material(u[4], null);
  assert carta_piloto(u[4]) ->> 'material' = 'lider', 'sem material fixado: volta ao do plano';
  perform pg_temp.deve_falhar(format('select definir_carta_material(%L, %L)', gen_random_uuid(), 'elite'), 'não encontrado');
  assert carta_material_permitido(u[3], 'elite') and not carta_material_permitido(u[3], 'lider'), 'Elite usa até Elite';

  -- O próprio Elite escolhe o material (seção 48.3b): até Elite; padrão Elite, também sem as cotas.
  update parametros set valor = 0 where chave = 'modulo_planos';
  update piloto set plano = 'elite', plano_ate = null, carta_material = null where id = u[3];
  perform pg_temp.como(u[3]);
  assert carta_piloto(u[3]) ->> 'material' = 'elite', 'Elite sem escolha: a Elite';
  perform definir_carta_material(u[3], 'plus');
  perform pg_temp.deve_falhar(format('select definir_carta_material(%L, %L)', u[3], 'lider'), 'plano acima');
  perform pg_temp.deve_falhar(format('select definir_carta_material(%L, %L)', u[4], 'piloto'), 'Só o administrador');
  perform pg_temp.como(u[1]);
  assert carta_piloto(u[3]) ->> 'material' = 'plus', 'a escolha do Elite vale para todos';
  assert (select material from cartas_mini(array[u[3]])) = 'plus', 'e na micro carta';
  perform pg_temp.deve_falhar(format('select definir_carta_material(%L, %L)', u[1], 'piloto'), 'Só o administrador');
  perform pg_temp.como(u[3]);
  perform definir_carta_material(u[3], null);
  assert carta_piloto(u[3]) ->> 'material' = 'elite', 'sem escolha: volta à Elite';
  -- Sobe do Elite para Líder sem escolha: continua com a Elite (sem as cotas); com as cotas, a do Líder
  update piloto set plano = 'lider' where id = u[3];
  perform pg_temp.como(u[1]);
  assert carta_piloto(u[3]) ->> 'material' = 'elite', 'Elite que vira Líder não perde a carta';
  perform pg_temp.como(u[3]);
  perform pg_temp.deve_falhar(format('select definir_carta_material(%L, %L)', u[3], 'plus'), 'Só o administrador');
  update parametros set valor = 1 where chave = 'modulo_planos';
  perform pg_temp.como(u[1]);
  assert carta_piloto(u[3]) ->> 'material' = 'lider', 'com as cotas: a carta do Líder';
  update parametros set valor = 0 where chave = 'modulo_planos';
  update piloto set plano = 'elite' where id = u[3];
  -- Elite vencido não escolhe
  perform pg_temp.como(u[5]);
  perform pg_temp.deve_falhar(format('select definir_carta_material(%L, %L)', u[5], 'piloto'), 'Só o administrador');

  raise exception 'OK: carta passou (dados de teste desfeitos)';
end $$;
