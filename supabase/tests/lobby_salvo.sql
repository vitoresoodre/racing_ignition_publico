-- Teste do lobby salvo (modelo de lobby; especificação, seção 37).
--
-- Uso: npx supabase db query --linked -f supabase/tests/lobby_salvo.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: lobby salvo passou".

create function pg_temp.como(p uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true);
end $$;

-- Roda o comando e devolve a mensagem de erro ('' se passou).
create function pg_temp.erro_de(p_sql text) returns text language plpgsql as $$
begin
  execute p_sql;
  return '';
exception when others then
  return sqlerrm;
end $$;

-- Desde 24/10 a cobrança está aberta (conta nova nasce no Plus e as cotas valem): o teste começa com
-- as duas desligadas e liga o que precisar.
update parametros set valor = 0 where chave in ('modulo_teste_plus', 'modulo_planos', 'modulo_avaliacao', 'modulo_carro_livre');

do $$
declare
  u1   uuid := gen_random_uuid();
  u2   uuid := gen_random_uuid();
  adm  uuid := gen_random_uuid();
  lob  uuid;
  m1   uuid;
  m2   uuid;
  m3   uuid;
  conf jsonb := '{"pneus_permitidos":["Corrida|Médio"],"paradas":1,"pp_maximo":600,"voltas":12,"regras_host":["Sem cortar a chicane"]}';
  e    text;
begin
  insert into auth.users (id, email, raw_user_meta_data, aud, role) values
    (u1,  'salvo1@racing-ignition.test', '{"aceite_termos":true,"psn_id":"SalvoTeste_1","nome_gt7":"Salvo 1"}', 'authenticated', 'authenticated'),
    (u2,  'salvo2@racing-ignition.test', '{"aceite_termos":true,"psn_id":"SalvoTeste_2","nome_gt7":"Salvo 2"}', 'authenticated', 'authenticated'),
    (adm, 'salvo3@racing-ignition.test', '{"aceite_termos":true,"psn_id":"SalvoTeste_3","nome_gt7":"Salvo 3"}', 'authenticated', 'authenticated');
  update piloto set papel = 'administrador' where id = adm;
  update parametros set valor = 0 where chave in ('modulo_lobby_salvo', 'modulo_planos');
  update parametros set valor = 3 where chave = 'lobby_salvo_teto';
  update parametros set valor = 1 where chave = 'modulo_corrida_time';

  -- 1. Liberação: com 0, só o administrador
  perform pg_temp.como(u1);
  e := pg_temp.erro_de($q$select salvar_lobby('Meu Gr.3', 'Gr.3 de quinta', 'Spa', 'amistosa', 12)$q$);
  assert e like '%não está liberado%', 'fechado para o piloto: ' || e;
  assert meu_limite_lobby_salvo() = 3, 'limite do piloto = teto';
  perform pg_temp.como(adm);
  m1 := salvar_lobby('Do admin', 'Teste admin', 'Spa', 'amistosa', 12);
  assert meu_limite_lobby_salvo() is null, 'administrador sem limite';
  assert (select pode_usar from meus_lobbies_salvos() where id = m1), 'administrador usa';

  update parametros set valor = 1 where chave = 'modulo_lobby_salvo';

  -- 2. Salvar pelo formulário: guarda tudo, menos horário e código
  perform pg_temp.como(u1);
  m1 := salvar_lobby('Meu Gr.3', '  Gr.3 de quinta ', 'Spa', 'competitiva', 12, 'Gr.3', p_regiao => 'Brasil', p_configuracoes => conf);
  assert (select nome_lobby = 'Gr.3 de quinta' and pista = 'Spa' and tipo = 'competitiva' and categoria = 'Gr.3'
                 and bop and vagas = 12 and regiao = 'Brasil' and configuracoes -> 'voltas' = '12'
                 and configuracoes -> 'regras_host' = '["Sem cortar a chicane"]'
          from lobby_salvo where id = m1), 'molde gravado';
  assert (select count(*) from meus_lobbies_salvos()) = 1, 'aparece na minha lista';
  assert (select pode_usar from meus_lobbies_salvos() where id = m1), 'pode usar';

  -- 3. Validação: as regras do criar_lobby
  e := pg_temp.erro_de($q$select salvar_lobby('Sem pneus', 'Gr.3 ruim', 'Spa', 'competitiva', 12, 'Gr.3')$q$);
  assert e like '%pneus permitidos%', 'competitiva sem pneus: ' || e;
  e := pg_temp.erro_de($q$select salvar_lobby('Sem categoria', 'Gr.3 ruim', 'Spa', 'competitiva', 12)$q$);
  assert e like '%categoria Gr.%', 'competitiva sem categoria: ' || e;
  e := pg_temp.erro_de($q$select salvar_lobby('ab', 'Lobby ok', 'Spa', 'amistosa', 12)$q$);
  assert e like '%nome do modelo%', 'nome do modelo curto: ' || e;
  e := pg_temp.erro_de($q$select salvar_lobby('Sem pista', 'Lobby ok', ' ', 'amistosa', 12)$q$);
  assert e like '%Informe a pista%', 'sem pista: ' || e;
  e := pg_temp.erro_de($q$select salvar_lobby('Vagas demais', 'Lobby ok', 'Spa', 'amistosa', 20)$q$);
  assert e like '%Vagas%', 'vagas: ' || e;
  -- Desde 24/10 a competitiva em dupla é salva (seção 35.9, teste em competitiva_dupla.sql); formato inválido não.
  e := pg_temp.erro_de($q$select salvar_lobby('Dupla comp', 'Lobby ok', 'Spa', 'competitiva', 12, 'Gr.3',
        p_configuracoes => '{"pneus_permitidos":["Corrida|Médio"],"paradas":1}', p_formato_time => 'trio')$q$);
  assert e like '%Formato de corrida em time inválido%', 'formato inválido: ' || e;
  e := pg_temp.erro_de($q$select salvar_lobby('meu gr.3', 'Outro', 'Spa', 'amistosa', 12)$q$);
  assert e like '%com esse nome%', 'nome repetido: ' || e;

  -- 4. Salvar a partir de um lobby: qualquer piloto, mesmo sem ter corrido (06/11); o molde é de quem salva
  lob := criar_lobby('Dupla de sexta', 'Monza', 'amistosa', 10, now() + interval '2 hours', 'Gr.3',
                     p_configuracoes => '{"fantasma":true}', p_codigo_sala => '123456', p_formato_time => 'aleatorio');
  perform pg_temp.como(u2);
  m3 := salvar_lobby_de(lob, 'Copiado sem correr');
  assert (select piloto_id = u2 and pista = 'Monza' and formato_time = 'aleatorio' from lobby_salvo where id = m3),
    'quem não correu copia, e o molde é dele';
  perform excluir_lobby_salvo(m3);
  perform pg_temp.como(u1);
  m2 := salvar_lobby_de(lob, 'Dupla Monza');
  assert (select nome_lobby = 'Dupla de sexta' and pista = 'Monza' and vagas = 10 and categoria = 'Gr.3'
                 and formato_time = 'aleatorio' and configuracoes -> 'fantasma' = 'true'
          from lobby_salvo where id = m2), 'copiou o lobby';
  perform pg_temp.como(adm);
  perform salvar_lobby_de(lob, 'Cópia do admin');
  assert (select count(*) from lobby_salvo where piloto_id = adm) = 2, 'administrador copia qualquer lobby';
  -- Corrida que já foi feita (começou e encerrou) também vira modelo
  update lobby set horario_largada = now() - interval '3 hours', horario_original = now() - interval '3 hours',
                   fechado_em = now() - interval '3 hours', encerrado_em = now() - interval '1 hour' where id = lob;
  perform pg_temp.como(u1);
  e := salvar_lobby_de(lob, 'Dupla já corrida')::text;
  assert (select pista = 'Monza' and vagas = 10 and formato_time = 'aleatorio' from lobby_salvo where id = e::uuid), 'copiou o lobby encerrado';
  perform excluir_lobby_salvo(e::uuid);

  -- 5. Teto (cotas desligadas): 3 por piloto
  perform pg_temp.como(u1);
  m3 := salvar_lobby('Terceiro', 'Livre de domingo', 'Suzuka', 'amistosa', 16);
  e := pg_temp.erro_de($q$select salvar_lobby('Quarto', 'Mais um', 'Suzuka', 'amistosa', 16)$q$);
  assert e like '%3 lobbies salvos, o máximo%', 'teto: ' || e;

  -- 6. Renomear e excluir: só o dono
  perform pg_temp.como(u2);
  assert (select count(*) from meus_lobbies_salvos()) = 0, 'não vejo os dos outros';
  e := pg_temp.erro_de(format('select renomear_lobby_salvo(%L, %L)', m3, 'Invadido'));
  assert e like '%não encontrado%', 'não renomeia o dos outros: ' || e;
  e := pg_temp.erro_de(format('select excluir_lobby_salvo(%L)', m3));
  assert e like '%não encontrado%', 'não exclui o dos outros: ' || e;
  perform pg_temp.como(u1);
  e := pg_temp.erro_de(format('select renomear_lobby_salvo(%L, %L)', m3, 'Dupla Monza'));
  assert e like '%com esse nome%', 'renomear para nome repetido: ' || e;
  perform renomear_lobby_salvo(m3, 'Domingo livre');
  assert (select nome from lobby_salvo where id = m3) = 'Domingo livre', 'renomeado';

  -- 7. Cotas por plano (modulo_planos = 1)
  update parametros set valor = 1 where chave = 'modulo_planos';
  update parametros set valor = 10 where chave = 'lobby_salvo_teto';
  perform pg_temp.como(u2);
  assert meu_limite_lobby_salvo() = 0, 'Piloto: 0';
  e := pg_temp.erro_de($q$select salvar_lobby('Grátis', 'Lobby ok', 'Spa', 'amistosa', 12)$q$);
  assert e like '%Piloto Plus em diante%', 'plano grátis não salva: ' || e;

  update piloto set plano = 'elite' where id = u1;
  perform pg_temp.como(u1);
  assert meu_limite_lobby_salvo() = 5, 'Elite: 5';
  assert (select count(*) from meus_lobbies_salvos() where pode_usar) = 3, 'Elite usa os 3';

  -- Plano mais baixo com moldes a mais: ficam guardados, só o mais antigo pode ser usado
  update piloto set plano = 'plus' where id = u1;
  assert (select count(*) from meus_lobbies_salvos()) = 3, 'os 3 continuam guardados';
  assert (select array_agg(id) from meus_lobbies_salvos() where pode_usar) = array[m1], 'só o mais antigo';
  e := pg_temp.erro_de($q$select salvar_lobby('Quinto', 'Mais um', 'Suzuka', 'amistosa', 16)$q$);
  assert e like '%Piloto Plus guarda 1 lobby salvo%', 'cota do Plus: ' || e;

  -- Excluir o mais antigo libera o seguinte
  perform excluir_lobby_salvo(m1);
  assert (select array_agg(id) from meus_lobbies_salvos() where pode_usar) = array[m2], 'o seguinte passa a valer';

  -- Teto vale também acima da cota do plano
  update parametros set valor = 2 where chave = 'lobby_salvo_teto';
  update piloto set plano = 'elite' where id = u1;
  assert meu_limite_lobby_salvo() = 2, 'teto abaixo da cota';

  -- 8. Módulo fechado de novo: guardados, mas sem uso
  update parametros set valor = 0 where chave = 'modulo_lobby_salvo';
  assert (select count(*) from meus_lobbies_salvos() where pode_usar) = 0, 'fechado: ninguém usa';

  raise exception 'OK: lobby salvo passou (dados de teste desfeitos)';
end $$;
