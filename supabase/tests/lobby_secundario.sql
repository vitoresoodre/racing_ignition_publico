-- Eventos automáticos fora durante o teste (ex.: VICE CITY BABY pega Daytona); desfeito no fim.
update evento set encerrado_em = now() where inclui_ate is not null and encerrado_em is null;

-- Teste do lobby secundário pela fila de espera (especificação, seção 53).
--
-- Uso: npx supabase db query --linked -f supabase/tests/lobby_secundario.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: lobby secundário passou".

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

-- A trava de horário (seção 59) fica de fora deste teste: os lobbies dele são colados.
update parametros set valor = 0 where chave = 'modulo_agenda';

-- A fase de avaliação do novato (seção 68.4) fica de fora deste teste.
update parametros set valor = 0 where chave = 'modulo_avaliacao';

do $$
declare
  u    uuid[] := array[]::uuid[];
  conf jsonb := '{"pneus_permitidos":["Corrida|Médio"],"paradas":1,"regras_host":["Sem toque"]}';
  lob  uuid;
  sec  uuid;
  l    lobby;
  s    lobby;
begin
  update parametros set valor = 0 where chave = 'modulo_planos';
  update parametros set valor = 6 where chave = 'lobby_secundario_fila_min';

  -- 3 vagas: u1 host, u2 e u3 no grid; u4..u9 na fila (6); u10 de fora
  for n in 1..10 loop
    u := u || gen_random_uuid();
    insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (u[n], format('secundario%s@racing-ignition.test', n),
            jsonb_build_object('aceite_termos', true, 'psn_id', format('SecTeste_%s', n), 'nome_gt7', format('Sec %s', n)),
            'authenticated', 'authenticated');
  end loop;

  perform pg_temp.como(u[1]);
  lob := criar_lobby('Fila cheia', 'Daytona', 'competitiva', 3, now() + interval '3 hours', 'Gr.3', p_configuracoes => conf);
  for n in 2..8 loop
    perform pg_temp.como(u[n]);
    perform entrar_lobby(lob);
  end loop;
  assert (select count(*) from inscricao where lobby_id = lob and situacao = 'fila') = 5, '5 na fila';

  -- Módulo fechado: só o administrador
  update parametros set valor = 0 where chave = 'modulo_lobby_secundario';
  perform pg_temp.como(u[4]);
  perform pg_temp.deve_falhar(format('select criar_lobby_secundario(%L)', lob), 'ainda não está liberado');
  update parametros set valor = 1 where chave = 'modulo_lobby_secundario';

  -- Fila curta (5 < 6); quem está no grid ou de fora não cria
  perform pg_temp.deve_falhar(format('select criar_lobby_secundario(%L)', lob), '6 ou mais pilotos na fila');
  perform pg_temp.como(u[9]);
  perform entrar_lobby(lob);
  perform pg_temp.como(u[2]);
  perform pg_temp.deve_falhar(format('select criar_lobby_secundario(%L)', lob), 'Só quem está na fila');
  perform pg_temp.como(u[10]);
  perform pg_temp.deve_falhar(format('select criar_lobby_secundario(%L)', lob), 'Só quem está na fila');

  -- u5 (da fila) cria: cópia igual, ele é o host, saiu da fila do original
  perform pg_temp.como(u[5]);
  sec := criar_lobby_secundario(lob);
  select * into l from lobby where id = lob;
  select * into s from lobby where id = sec;
  assert s.secundario_de = lob and s.host_id = u[5], 'secundário ligado ao original, com u5 de host';
  assert s.nome = 'Fila cheia · 2' and s.pista = l.pista and s.tipo = l.tipo and s.categoria = l.categoria
     and s.bop = l.bop and s.vagas = l.vagas and s.configuracoes = l.configuracoes
     and s.horario_largada = l.horario_largada, 'tudo copiado, inclusive o horário';
  assert not exists (select 1 from lobby_codigo where lobby_id = sec), 'código da sala não é copiado';
  assert (select situacao from inscricao where lobby_id = sec and piloto_id = u[5]) = 'grid', 'host no grid do secundário';
  assert (select situacao from inscricao where lobby_id = lob and piloto_id = u[5]) = 'saiu', 'host saiu da fila do original';
  assert (select gera_dns from inscricao where lobby_id = lob and piloto_id = u[5]) = false, 'sair da fila não gera DNS';

  -- Os outros 5 da fila recebem o convite; o grid não
  assert (select count(*) from notificacao where lobby_id = sec and tipo = 'lobby_secundario') = 5, '5 convites';
  assert not exists (select 1 from notificacao where lobby_id = sec and tipo = 'lobby_secundario' and usuario_id in (u[1], u[2], u[3], u[5])),
    'grid e quem criou não recebem convite';

  -- Uma vez só por lobby
  perform pg_temp.como(u[6]);
  perform pg_temp.deve_falhar(format('select criar_lobby_secundario(%L)', lob), 'já tem um lobby secundário');
  perform pg_temp.como(u[5]);
  perform pg_temp.deve_falhar(format('select criar_lobby_secundario(%L)', sec), 'Este já é um lobby secundário');

  -- Quem aceita é movido; quem não aceita fica na fila do original
  perform pg_temp.como(u[6]);
  assert ir_para_secundario(lob) = 'grid', 'u6 entra no grid do secundário';
  assert (select situacao from inscricao where lobby_id = lob and piloto_id = u[6]) = 'saiu', 'u6 saiu da fila do original';
  perform pg_temp.deve_falhar(format('select ir_para_secundario(%L)', lob), 'Só quem está na fila');
  perform pg_temp.como(u[7]);
  perform ir_para_secundario(lob);
  perform pg_temp.como(u[8]);
  assert ir_para_secundario(lob) = 'fila', 'secundário lotado (3 vagas): u8 vai para a fila dele';
  assert (select situacao from inscricao where lobby_id = lob and piloto_id = u[9]) = 'fila', 'u9 não aceitou: segue na fila do original';
  perform pg_temp.como(u[2]);
  perform pg_temp.deve_falhar(format('select ir_para_secundario(%L)', lob), 'Só quem está na fila');

  -- Vaga no original puxa a fila do original, não o secundário
  perform pg_temp.como(u[2]);
  perform sair_lobby(lob);
  assert (select situacao from inscricao where lobby_id = lob and piloto_id = u[4]) = 'grid', 'u4 (fila do original) sobe';
  assert (select situacao from inscricao where lobby_id = sec and piloto_id = u[8]) = 'fila', 'u8 fica no secundário';

  -- Registro do lobby
  assert exists (select 1 from lobby_registro where lobby_id = lob and evento = 'secundario_criado' and piloto_id = u[5]), 'registro: criado';
  assert exists (select 1 from lobby_registro where lobby_id = lob and evento = 'foi_para_secundario' and piloto_id = u[6]), 'registro: foi';

  -- Secundário cancelado: ninguém mais vai, e não nasce outro
  perform pg_temp.como(u[5]);
  perform cancelar_lobby(sec);
  perform pg_temp.como(u[9]);
  perform pg_temp.deve_falhar(format('select ir_para_secundario(%L)', lob), 'não está mais aberto');
  perform pg_temp.deve_falhar(format('select criar_lobby_secundario(%L)', lob), 'já tem um lobby secundário');

  raise exception 'OK: lobby secundário passou';
end $$;
