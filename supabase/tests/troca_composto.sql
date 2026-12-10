-- Teste da opção "Trocar de composto" do lobby (especificação, seção 7).
--
-- Uso: npx supabase db query --linked -f supabase/tests/troca_composto.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: troca de composto passou".

create function pg_temp.como(p uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true);
end $$;

-- A trava de horário (seção 59) fica de fora deste teste: os lobbies dele são colados.
update parametros set valor = 0 where chave = 'modulo_agenda';
-- Cobrança aberta (24/10): pilotos de teste sem teste grátis e sem cotas.
update parametros set valor = 0 where chave in ('modulo_teste_plus', 'modulo_planos', 'modulo_avaliacao');

do $$
declare
  u1   uuid := gen_random_uuid();
  u2   uuid := gen_random_uuid();
  lob  uuid;
  comp uuid;
  conf jsonb := '{"pneus_permitidos":["Corrida|Médio","Corrida|Macio"],"paradas":1,"qualificacao_min":15,"troca_composto":true}';
  ok   boolean := false;
begin
  insert into auth.users (id, email, raw_user_meta_data, aud, role) values
    (u1, 'composto1@racing-ignition.test', '{"aceite_termos":true,"psn_id":"CompostoTeste_1","nome_gt7":"Composto 1"}', 'authenticated', 'authenticated'),
    (u2, 'composto2@racing-ignition.test', '{"aceite_termos":true,"psn_id":"CompostoTeste_2","nome_gt7":"Composto 2"}', 'authenticated', 'authenticated');

  perform pg_temp.como(u1);
  -- Competitiva com troca; amistosa sem troca; amistosa sem informar
  comp := criar_lobby('Composto comp', 'Spa', 'competitiva', 8, now() + interval '2 hours', 'Gr.3', p_configuracoes => conf);
  assert (select configuracoes -> 'troca_composto' from lobby where id = comp) = 'true', 'competitiva com troca';
  lob := criar_lobby('Composto amist', 'Spa', 'amistosa', 8, now() + interval '2 hours', p_configuracoes => '{"troca_composto":false}');
  assert (select configuracoes -> 'troca_composto' from lobby where id = lob) = 'false', 'amistosa sem troca';
  comp := criar_lobby('Composto nada', 'Spa', 'amistosa', 8, now() + interval '2 hours');
  assert not (select configuracoes ? 'troca_composto' from lobby where id = comp), 'não informado';

  -- Valor que não é sim/não é recusado
  begin
    perform criar_lobby('Composto ruim', 'Spa', 'amistosa', 8, now() + interval '2 hours', p_configuracoes => '{"troca_composto":"talvez"}');
  exception when others then
    ok := sqlerrm like '%Trocar de composto%';
  end;
  assert ok, 'valor inválido recusado';

  -- Editar: o aviso cita "trocar de composto"
  perform pg_temp.como(u2);
  perform entrar_lobby(lob);
  perform pg_temp.como(u1);
  perform editar_lobby(lob, 'Composto amist', 'Spa', 8, p_configuracoes => '{"troca_composto":true}');
  assert exists (select 1 from notificacao where usuario_id = u2 and lobby_id = lob and tipo = 'lobby_alterado'
                 and texto like '%(trocar de composto)%'), 'aviso cita trocar de composto';

  raise exception 'OK: troca de composto passou (dados de teste desfeitos)';
end $$;
