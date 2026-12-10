-- Teste da opção "Fantasma" do lobby (especificação, seção 7).
--
-- Uso: npx supabase db query --linked -f supabase/tests/fantasma.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: fantasma passou".

create function pg_temp.como(p uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true);
end $$;

-- A trava de horário (seção 59) fica de fora deste teste: os lobbies dele são colados.
update parametros set valor = 0 where chave = 'modulo_agenda';

-- A fase de avaliação do novato (seção 68.4) fica de fora deste teste.
update parametros set valor = 0 where chave = 'modulo_avaliacao';

do $$
declare
  u1   uuid := gen_random_uuid();
  u2   uuid := gen_random_uuid();
  lob  uuid;
  comp uuid;
  conf jsonb := '{"pneus_permitidos":["Corrida|Médio"],"paradas":1,"pp_maximo":600,"fantasma":true}';
  ok   boolean := false;
begin
  insert into auth.users (id, email, raw_user_meta_data, aud, role) values
    (u1, 'fantasma1@racing-ignition.test', '{"aceite_termos":true,"psn_id":"FantasmaTeste_1","nome_gt7":"Fantasma 1"}', 'authenticated', 'authenticated'),
    (u2, 'fantasma2@racing-ignition.test', '{"aceite_termos":true,"psn_id":"FantasmaTeste_2","nome_gt7":"Fantasma 2"}', 'authenticated', 'authenticated');

  perform pg_temp.como(u1);
  -- Competitiva com fantasma; amistosa sem fantasma; amistosa sem informar
  comp := criar_lobby('Fantasma comp', 'Spa', 'competitiva', 8, now() + interval '2 hours', 'Gr.3', p_configuracoes => conf);
  assert (select configuracoes -> 'fantasma' from lobby where id = comp) = 'true', 'competitiva com fantasma';
  lob := criar_lobby('Fantasma amist', 'Spa', 'amistosa', 8, now() + interval '2 hours', p_configuracoes => '{"fantasma":false}');
  assert (select configuracoes -> 'fantasma' from lobby where id = lob) = 'false', 'amistosa sem fantasma';
  comp := criar_lobby('Fantasma nada', 'Spa', 'amistosa', 8, now() + interval '2 hours');
  assert not (select configuracoes ? 'fantasma' from lobby where id = comp), 'não informado';

  -- Valor que não é sim/não é recusado
  begin
    perform criar_lobby('Fantasma ruim', 'Spa', 'amistosa', 8, now() + interval '2 hours', p_configuracoes => '{"fantasma":"talvez"}');
  exception when others then
    ok := sqlerrm like '%Fantasma%';
  end;
  assert ok, 'valor inválido recusado';

  -- Editar: o aviso cita "fantasma"
  perform pg_temp.como(u2);
  perform entrar_lobby(lob);
  perform pg_temp.como(u1);
  perform editar_lobby(lob, 'Fantasma amist', 'Spa', 8, p_configuracoes => '{"fantasma":true}');
  assert exists (select 1 from notificacao where usuario_id = u2 and lobby_id = lob and tipo = 'lobby_alterado'
                 and texto like '%(fantasma)%'), 'aviso cita fantasma';

  raise exception 'OK: fantasma passou (dados de teste desfeitos)';
end $$;
