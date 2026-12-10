-- Eventos automáticos fora durante o teste (ex.: VICE CITY BABY pega Daytona); desfeito no fim.
update evento set encerrado_em = now() where inclui_ate is not null and encerrado_em is null;

-- Teste do registro dos lobbies (especificação, seção 45).
--
-- Uso: npx supabase db query --linked -f supabase/tests/registro_lobby.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: registro passou".

create function pg_temp.como(p uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true);
end $$;

-- Eventos do lobby, na ordem, como "evento:piloto".
create function pg_temp.eventos(p_lobby uuid) returns text language sql as $$
  select coalesce(string_agg(evento || ':' || coalesce(piloto_psn, '-'), ' ' order by id), '')
  from public.lobby_registro where lobby_id = p_lobby
$$;

-- A fase de avaliação do novato (seção 68.4) fica de fora deste teste.
update parametros set valor = 0 where chave = 'modulo_avaliacao';

do $$
declare
  u    uuid[] := array[]::uuid[];
  lob  uuid;
  r    lobby_registro;
begin
  update parametros set valor = 0 where chave = 'modulo_planos';
  update parametros set valor = 1 where chave = 'modulo_passar_host';

  -- u1 host; u2..u4 pilotos; u5 comissário
  for n in 1..5 loop
    u := u || gen_random_uuid();
    insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (u[n], format('registro%s@racing-ignition.test', n),
            jsonb_build_object('aceite_termos', true, 'psn_id', format('RegTeste_%s', n), 'nome_gt7', format('Reg %s', n)),
            'authenticated', 'authenticated');
  end loop;
  update piloto set papel = 'supervisor' where id = u[5];

  -- Criação: o lobby e o host no grid
  perform pg_temp.como(u[1]);
  lob := criar_lobby('Registro teste', 'Daytona', 'amistosa', 2, now() + interval '3 hours');
  assert pg_temp.eventos(lob) = 'lobby_criado:RegTeste_1 entrou_grid:RegTeste_1', 'criação: ' || pg_temp.eventos(lob);
  select * into r from lobby_registro where lobby_id = lob and evento = 'lobby_criado';
  assert r.lobby_nome = 'Registro teste' and r.autor_psn = 'RegTeste_1' and r.detalhe like 'amistosa; Daytona; largada %; 2 vagas',
    'detalhe da criação: ' || r.detalhe;
  delete from lobby_registro where lobby_id = lob;

  -- Grid (2 vagas) e fila
  perform pg_temp.como(u[2]);
  perform entrar_lobby(lob);
  perform pg_temp.como(u[3]);
  perform entrar_lobby(lob);
  assert pg_temp.eventos(lob) = 'entrou_grid:RegTeste_2 entrou_fila:RegTeste_3', 'entradas: ' || pg_temp.eventos(lob);
  delete from lobby_registro where lobby_id = lob;

  -- Saída do grid: quem está na fila sobe
  perform pg_temp.como(u[2]);
  perform sair_lobby(lob);
  assert pg_temp.eventos(lob) = 'saiu:RegTeste_2 subiu_da_fila:RegTeste_3', 'saída e fila: ' || pg_temp.eventos(lob);
  assert (select detalhe from lobby_registro where lobby_id = lob and evento = 'saiu') = 'do grid', 'saiu do grid';
  delete from lobby_registro where lobby_id = lob;

  -- Sair e voltar: as duas passagens ficam (antes a linha era sobrescrita)
  perform pg_temp.como(u[2]);
  perform entrar_lobby(lob);
  perform sair_lobby(lob);
  perform entrar_lobby(lob);
  assert pg_temp.eventos(lob) = 'entrou_fila:RegTeste_2 saiu:RegTeste_2 entrou_fila:RegTeste_2', 'vai e volta: ' || pg_temp.eventos(lob);
  assert (select detalhe from lobby_registro where lobby_id = lob and evento = 'saiu') = 'da fila', 'saiu da fila';
  delete from lobby_registro where lobby_id = lob;

  -- Presença confirmada pelo host (a confirmação abre 30 min antes); remoção pelo host
  update lobby set horario_largada = now() + interval '20 minutes', horario_original = now() + interval '20 minutes' where id = lob;
  -- u3 subiu da fila e já entrou confirmado (seção 5.1, v1.88.0): tira a presença para o host confirmar.
  update inscricao set presenca_confirmada_em = null, confirmado_por = null where lobby_id = lob and piloto_id = u[3];
  delete from lobby_registro where lobby_id = lob;
  perform pg_temp.como(u[1]);
  perform confirmar_presenca(lob, u[3]);
  select * into r from lobby_registro where lobby_id = lob and evento = 'confirmou_presenca';
  assert r.piloto_psn = 'RegTeste_3' and r.detalhe = 'pelo host' and r.autor_psn = 'RegTeste_1', 'presença pelo host';
  delete from lobby_registro where lobby_id = lob;
  perform remover_piloto_lobby(lob, u[3]);
  assert pg_temp.eventos(lob) = 'removido_host:RegTeste_3 subiu_da_fila:RegTeste_2', 'remoção: ' || pg_temp.eventos(lob);
  select * into r from lobby_registro where lobby_id = lob and evento = 'removido_host';
  assert r.autor_psn = 'RegTeste_1' and r.detalhe = 'do grid; presença estava confirmada', 'detalhe da remoção: ' || r.detalhe;
  delete from lobby_registro where lobby_id = lob;

  -- Adiar e cancelar
  perform adiar_lobby(lob, now() + interval '4 hours');
  assert pg_temp.eventos(lob) = 'adiado:-', 'adiado: ' || pg_temp.eventos(lob);
  assert (select detalhe from lobby_registro where lobby_id = lob) like 'largada de % para %', 'detalhe do adiamento';
  perform cancelar_lobby(lob);
  assert pg_temp.eventos(lob) like 'adiado:- cancelado:-%', 'cancelado: ' || pg_temp.eventos(lob);
  assert (select detalhe from lobby_registro where lobby_id = lob and evento = 'cancelado') = 'pelo host', 'cancelado pelo host';

  -- Quem lê: só os comissários (e o administrador)
  set local role authenticated;
  perform pg_temp.como(u[2]);
  assert (select count(*) from lobby_registro where lobby_id = lob) = 0, 'piloto não lê o registro';
  perform pg_temp.como(u[5]);
  assert (select count(*) from lobby_registro where lobby_id = lob) > 0, 'comissário lê o registro';
  reset role;

  raise exception 'OK: registro passou (dados de teste desfeitos)';
end $$;
