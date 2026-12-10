-- Teste do evento com inclusão automática (especificação, seção 42.6).
--
-- Uso: npx supabase db query --linked -f supabase/tests/evento_automatico.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: evento automático passou".

create function pg_temp.como(p uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true);
end $$;

-- Regras com teste próprio ficam de fora: trava de horário (59); cobrança aberta (24/10).
update parametros set valor = 0 where chave = 'modulo_agenda';
update parametros set valor = 0 where chave in ('modulo_teste_plus', 'modulo_planos', 'modulo_avaliacao');

do $$
declare
  u    uuid := gen_random_uuid();
  ev   uuid;
  dent uuid;
  fora uuid;
  ami  uuid;
  gt7  uuid;
  evp  uuid;
  usa  uuid;
  f1m  uuid;
  cfg  jsonb := '{"f1_qualificacao":"Curta","qualificacao_min":18}';
begin
  update parametros set valor = 1 where chave in ('modulo_f1', 'modulo_f1_competitiva');
  -- Um evento automático de teste, só para este teste (o da F1 de verdade pode já ter passado)
  update evento set encerrado_em = now() where inclui_ate is not null and encerrado_em is null;
  insert into evento (nome, multiplicador, inclui_jogo, inclui_ate)
  values ('Teste automático', 2, 'f1', now() + interval '3 days') returning id into ev;

  insert into auth.users (id, email, raw_user_meta_data, aud, role) values
    (u, 'eventoauto@racing-ignition.test', '{"aceite_termos":true,"psn_id":"EventoAuto_1","nome_gt7":"Evento Auto"}', 'authenticated', 'authenticated');
  update piloto set ea_id = 'EA_EventoAuto' where id = u;
  perform pg_temp.como(u);

  -- Competitiva de F1 no prazo entra; fora do prazo, amistosa e GT7 não
  dent := criar_lobby('F1 no prazo', 'Monza', 'competitiva', 20, now() + interval '1 day', 'F1', p_configuracoes => cfg, p_jogo => 'f1');
  fora := criar_lobby('F1 depois', 'Monza', 'competitiva', 20, now() + interval '5 days', 'F1', p_configuracoes => cfg, p_jogo => 'f1');
  ami  := criar_lobby('F1 amistosa', 'Monza', 'amistosa', 20, now() + interval '2 days', 'F1', p_jogo => 'f1');
  gt7  := criar_lobby('GT7 comp', 'Spa', 'competitiva', 16, now() + interval '3 hours', 'Gr.3',
            p_configuracoes => '{"pneus_permitidos":["Corrida|Médio"],"paradas":1,"qualificacao_min":10}');
  assert exists (select 1 from evento_lobby where lobby_id = dent and evento_id = ev), 'no prazo entra';
  assert evento_multiplicador(dent) = 2, 'vale 2×';
  assert not exists (select 1 from evento_lobby where lobby_id in (fora, ami, gt7)), 'fora do prazo, amistosa e GT7 não entram';

  -- Adiado para depois do prazo: sai; trazido de volta: entra
  update lobby set horario_largada = now() + interval '6 days' where id = dent;
  assert not exists (select 1 from evento_lobby where lobby_id = dent), 'adiado para fora sai';
  update lobby set horario_largada = now() + interval '2 days', horario_original = now() + interval '2 days' where id = fora;
  assert exists (select 1 from evento_lobby where lobby_id = fora and evento_id = ev), 'trazido para o prazo entra';

  -- Começou: não sai mais (vira amistosa na largada, por exemplo)
  update lobby set horario_largada = now() - interval '1 minute', horario_original = now() - interval '1 minute' where id = fora;
  update lobby set tipo = 'amistosa' where id = fora;
  assert exists (select 1 from evento_lobby where lobby_id = fora), 'começou: não sai';

  -- Evento encerrado não pega mais nada
  update evento set encerrado_em = now() where id = ev;
  perform criar_lobby('F1 tarde', 'Monza', 'competitiva', 20, now() + interval '1 day', 'F1', p_configuracoes => cfg, p_jogo => 'f1');
  assert (select count(*) from evento_lobby where evento_id = ev) = 1, 'encerrado não pega';

  -- Regra por pista (seção 42.8): qualquer jogo, só as pistas da lista
  insert into evento (nome, multiplicador, inclui_ate, inclui_pistas)
  values ('Teste pistas', 3, now() + interval '3 days', array['%daytona%', '%miami%']) returning id into evp;
  usa := criar_lobby('GT7 Daytona', 'Daytona International Speedway · Road Course', 'competitiva', 16, now() + interval '4 hours', 'Gr.3',
           p_configuracoes => '{"pneus_permitidos":["Corrida|Médio"],"paradas":1,"qualificacao_min":10}');
  f1m := criar_lobby('F1 Miami', 'Miami International Autodrome', 'competitiva', 20, now() + interval '1 day', 'F1', p_configuracoes => cfg, p_jogo => 'f1');
  ami := criar_lobby('Amistosa Daytona', 'Daytona International Speedway', 'amistosa', 16, now() + interval '4 hours');
  assert exists (select 1 from evento_lobby where lobby_id = usa and evento_id = evp), 'pista da lista entra (GT7)';
  assert exists (select 1 from evento_lobby where lobby_id = f1m and evento_id = evp), 'pista da lista entra (F1)';
  assert evento_multiplicador(usa) = 3, 'vale 3×';
  assert not exists (select 1 from evento_lobby where lobby_id = ami), 'amistosa não entra';
  assert not exists (select 1 from evento_lobby where lobby_id = gt7), 'outra pista não entra';
  update lobby set pista = 'Suzuka Circuit · Completo' where id = usa;
  assert not exists (select 1 from evento_lobby where lobby_id = usa), 'trocou para outra pista: sai';
  update lobby set pista = 'Daytona International Speedway · Tri-Oval' where id = usa;
  assert exists (select 1 from evento_lobby where lobby_id = usa and evento_id = evp), 'voltou para a pista: entra';

  raise exception 'OK: evento automático passou';
end $$;
