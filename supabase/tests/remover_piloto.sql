-- Teste do host removendo piloto do lobby (especificação, seção 5).
--
-- Uso: npx supabase db query --linked -f supabase/tests/remover_piloto.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: remover passou".

create function pg_temp.como(p uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true);
end $$;

create function pg_temp.espera_erro(p_sql text, p_trecho text) returns void language plpgsql as $$
declare
  v_passou boolean := false;
begin
  begin
    execute p_sql;
    v_passou := true;
  exception when others then
    if position(p_trecho in sqlerrm) = 0 then
      raise exception 'Erro inesperado em [%]: %', p_sql, sqlerrm;
    end if;
  end;
  if v_passou then
    raise exception 'Deveria ter falhado: %', p_sql;
  end if;
end $$;

-- A fase de avaliação do novato (seção 68.4) fica de fora deste teste.
update parametros set valor = 0 where chave = 'modulo_avaliacao';

do $$
declare
  u   uuid[] := array[]::uuid[];
  lob uuid;
  i   inscricao;
begin
  -- u1 host, u2 e u3 no grid (2 vagas + host = 3), u4 na fila, u5 administrador
  for n in 1..5 loop
    u := u || gen_random_uuid();
    insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (u[n], format('remover%s@racing-ignition.test', n),
            jsonb_build_object('aceite_termos', true, 'psn_id', format('RemTeste_%s', n), 'nome_gt7', format('Rem %s', n)),
            'authenticated', 'authenticated');
  end loop;
  update piloto set papel = 'administrador' where id = u[5];

  perform pg_temp.como(u[1]);
  lob := criar_lobby('Teste Remover', 'Spa', 'amistosa', 3, now() + interval '20 minutes', null, null, false);
  for n in 2..4 loop
    perform pg_temp.como(u[n]);
    perform entrar_lobby(lob);
  end loop;
  assert (select situacao from inscricao where lobby_id = lob and piloto_id = u[4]) = 'fila', 'u4 na fila';

  -- u2 confirma a presença (confirmação aberta: faltam 20 min)
  perform pg_temp.como(u[2]);
  perform confirmar_presenca(lob);

  -- Só o host (ou quem pode) remove; o host não é removido
  perform pg_temp.como(u[3]);
  perform pg_temp.espera_erro(format('select remover_piloto_lobby(%L, %L)', lob, u[2]), 'Só o host');
  perform pg_temp.como(u[1]);
  perform pg_temp.espera_erro(format('select remover_piloto_lobby(%L, %L)', lob, u[1]), 'O host não pode ser removido');

  -- Host remove u2, mesmo confirmado: sem DNS, fila sobe, aviso
  perform remover_piloto_lobby(lob, u[2]);
  select * into i from inscricao where lobby_id = lob and piloto_id = u[2];
  assert i.situacao = 'removido' and i.removido_pelo_host and not i.gera_dns
     and i.presenca_confirmada_em is null, 'u2 removido, sem DNS e sem confirmação';
  assert (select situacao from inscricao where lobby_id = lob and piloto_id = u[4]) = 'grid', 'u4 subiu da fila';
  assert exists (select 1 from notificacao where usuario_id = u[2] and tipo = 'removido_do_lobby'
                 and texto like '%pelo host%'), 'u2 avisado';
  perform pg_temp.espera_erro(format('select remover_piloto_lobby(%L, %L)', lob, u[2]), 'não está no lobby');

  -- Removido não volta sozinho
  perform pg_temp.como(u[2]);
  perform pg_temp.espera_erro(format('select entrar_lobby(%L)', lob), 'O host removeu você');

  -- Administrador também remove (texto "pela organização")
  perform pg_temp.como(u[5]);
  perform remover_piloto_lobby(lob, u[3]);
  assert exists (select 1 from notificacao where usuario_id = u[3] and texto like '%pela organização%'), 'admin remove';

  -- Saída comum (u4 sai sozinho) não barra a volta
  perform pg_temp.como(u[4]);
  perform sair_lobby(lob);
  perform entrar_lobby(lob);
  assert (select situacao from inscricao where lobby_id = lob and piloto_id = u[4]) = 'grid', 'quem saiu sozinho volta';

  -- Depois do início do lobby, ninguém remove
  update lobby set horario_largada = now() - interval '1 minute', horario_original = now() - interval '1 minute' where id = lob;
  perform pg_temp.como(u[1]);
  perform pg_temp.espera_erro(format('select remover_piloto_lobby(%L, %L)', lob, u[4]), 'já está fechado');

  raise exception 'OK: remover passou (dados de teste desfeitos)';
end $$;
