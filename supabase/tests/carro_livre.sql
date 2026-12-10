-- Teste da competitiva com carro livre e os quatro limites (especificação, seção 75).
--
-- Uso: npx supabase db query --remote --yes -f supabase/tests/carro_livre.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: carro livre passou".

create function pg_temp.como(p uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true);
end $$;

create function pg_temp.erro_de(p_sql text) returns text language plpgsql as $$
begin
  execute p_sql;
  return '';
exception when others then
  return sqlerrm;
end $$;

-- Fora deste teste: avaliação do novato, trava de horário, teste grátis e cotas do plano.
update parametros set valor = 0 where chave in ('modulo_avaliacao', 'modulo_agenda', 'modulo_teste_plus', 'modulo_planos');

do $$
declare
  u1   uuid := gen_random_uuid();
  adm  uuid := gen_random_uuid();
  base jsonb := '{"pneus_permitidos":["Corrida|Médio"],"paradas":1,"qualificacao_min":10}';
  lim  jsonb := '{"peso_min":1100,"pp_max":600,"potencia_max":400,"ano_de":1990,"ano_ate":2005}';
  lob  uuid;
  m1   uuid;
  v    jsonb;
  e    text;
begin
  insert into auth.users (id, email, raw_user_meta_data, aud, role) values
    (u1, 'livre1@racing-ignition.test', '{"aceite_termos":true,"psn_id":"LivreTeste_1","nome_gt7":"Livre 1"}', 'authenticated', 'authenticated'),
    (adm, 'livre2@racing-ignition.test', '{"aceite_termos":true,"psn_id":"LivreTeste_2","nome_gt7":"Livre 2"}', 'authenticated', 'authenticated');
  update piloto set papel = 'administrador' where id = adm;
  update parametros set valor = 1 where chave in ('modulo_pi', 'modulo_lobby_salvo');

  -- 1. Com o módulo em 0, o piloto não cria competitiva sem categoria.
  update parametros set valor = 0 where chave = 'modulo_carro_livre';
  perform pg_temp.como(u1);
  e := pg_temp.erro_de(format($q$select criar_lobby('Livre', 'Spa', 'competitiva', 8, now() + interval '3 hours', null, p_configuracoes => %L)$q$,
    base || jsonb_build_object('carro_livre', lim)));
  assert e like '%categoria Gr.%', 'módulo 0 deixou criar: ' || e;

  -- 2. Liberado: sem os limites, recusa; com BoP desligado, recusa.
  update parametros set valor = 1 where chave = 'modulo_carro_livre';
  e := pg_temp.erro_de(format($q$select criar_lobby('Livre', 'Spa', 'competitiva', 8, now() + interval '3 hours', null, p_configuracoes => %L)$q$, base));
  assert e like '%peso mínimo%', 'aceitou sem limites: ' || e;
  e := pg_temp.erro_de(format($q$select criar_lobby('Livre', 'Spa', 'competitiva', 8, now() + interval '3 hours', null, p_bop => false, p_configuracoes => %L)$q$,
    base || jsonb_build_object('carro_livre', lim)));
  assert e like '%BoP ligado%', 'aceitou BoP desligado: ' || e;

  -- 3. Limites incompletos, fora da faixa, quebrados ou com o período invertido.
  e := pg_temp.erro_de(format($q$select criar_lobby('Livre', 'Spa', 'competitiva', 8, now() + interval '3 hours', null, p_configuracoes => %L)$q$,
    base || jsonb_build_object('carro_livre', lim - 'potencia_max')));
  assert e like 'Potência máxima%', 'aceitou sem potência: ' || e;
  e := pg_temp.erro_de(format($q$select criar_lobby('Livre', 'Spa', 'competitiva', 8, now() + interval '3 hours', null, p_configuracoes => %L)$q$,
    base || jsonb_build_object('carro_livre', lim || '{"pp_max":50}')));
  assert e like 'PP máximo%', 'aceitou PP 50: ' || e;
  e := pg_temp.erro_de(format($q$select criar_lobby('Livre', 'Spa', 'competitiva', 8, now() + interval '3 hours', null, p_configuracoes => %L)$q$,
    base || jsonb_build_object('carro_livre', lim || '{"peso_min":1100.5}')));
  assert e like 'Peso mínimo%', 'aceitou peso quebrado: ' || e;
  e := pg_temp.erro_de(format($q$select criar_lobby('Livre', 'Spa', 'competitiva', 8, now() + interval '3 hours', null, p_configuracoes => %L)$q$,
    base || jsonb_build_object('carro_livre', lim || '{"ano_de":2010}')));
  assert e like '%ano inicial%', 'aceitou período invertido: ' || e;

  -- 4. Certo: grava só as cinco chaves, BoP ligado, sem categoria.
  lob := criar_lobby('Livre anos 90', 'Spa', 'competitiva', 8, now() + interval '3 hours', null,
    p_configuracoes => base || jsonb_build_object('carro_livre', lim || '{"extra":1}'));
  select configuracoes into v from lobby where id = lob;
  assert v -> 'carro_livre' = lim, 'limites gravados: ' || (v -> 'carro_livre')::text;
  assert (select categoria is null and bop and tipo = 'competitiva' from lobby where id = lob), 'competitiva livre com BoP';

  -- 4b. Sugestões do host (seção 75.1): até 3, sem repetição; uma quarta é recusada.
  perform editar_lobby(lob, 'Livre anos 90', 'Spa', 8, null, null, true, null,
    base || jsonb_build_object('carro_livre', lim || '{"sugestoes":[" Mazda  MX-5 ","Mazda MX-5","Honda NSX",""]}'));
  assert (select configuracoes -> 'carro_livre' -> 'sugestoes' = '["Mazda MX-5","Honda NSX"]' from lobby where id = lob), 'sugestões limpas';
  e := pg_temp.erro_de(format($q$select editar_lobby(%L, 'Livre anos 90', 'Spa', 8, null, null, true, null, %L)$q$, lob,
    base || jsonb_build_object('carro_livre', lim || '{"sugestoes":["A","B","C","D"]}')));
  assert e like '%3 carros sugeridos%', 'aceitou 4 sugestões: ' || e;

  -- 5. Editar: muda os limites (avisa "limites do carro"), não tira, e pôr categoria limpa a chave.
  perform editar_lobby(lob, 'Livre anos 90', 'Spa', 8, null, null, true, null,
    base || jsonb_build_object('carro_livre', lim || '{"pp_max":550}'));
  assert (select (configuracoes -> 'carro_livre' ->> 'pp_max')::int = 550 from lobby where id = lob), 'editou o PP';
  e := pg_temp.erro_de(format($q$select editar_lobby(%L, 'Livre anos 90', 'Spa', 8, null, null, true, null, %L)$q$, lob, base));
  assert e like '%peso mínimo%', 'editar tirou os limites: ' || e;
  perform editar_lobby(lob, 'Livre anos 90', 'Spa', 8, 'Gr.4', null, true, null,
    base || jsonb_build_object('carro_livre', lim));
  assert (select categoria = 'Gr.4' and not configuracoes ? 'carro_livre' from lobby where id = lob), 'categoria limpa os limites';

  -- 6. Amistosa e lobby com categoria não guardam os limites.
  lob := criar_lobby('Amistosa', 'Spa', 'amistosa', 8, now() + interval '5 hours',
    p_configuracoes => jsonb_build_object('carro_livre', lim));
  assert (select not configuracoes ? 'carro_livre' from lobby where id = lob), 'amistosa sem limites';

  -- 7. Lobby salvo: mesma regra.
  e := pg_temp.erro_de(format($q$select salvar_lobby('Sem limites', 'Livre', 'Spa', 'competitiva', 8, p_configuracoes => %L)$q$, base));
  assert e like '%peso mínimo%', 'salvo aceitou sem limites: ' || e;
  m1 := salvar_lobby('Anos 90', 'Livre anos 90', 'Spa', 'competitiva', 8, p_configuracoes => base || jsonb_build_object('carro_livre', lim));
  assert (select configuracoes -> 'carro_livre' = lim and bop from lobby_salvo where id = m1), 'salvo com os limites';

  -- 8. O administrador continua com a competitiva livre sem BoP e sem limites (seção 43).
  perform pg_temp.como(adm);
  lob := criar_lobby('Livre do admin', 'Spa', 'competitiva', 8, now() + interval '7 hours', null, p_bop => false, p_configuracoes => base);
  assert (select not bop and not configuracoes ? 'carro_livre' from lobby where id = lob), 'admin sem BoP e sem limites';

  raise exception 'OK: carro livre passou';
end $$;
