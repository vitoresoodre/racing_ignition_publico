-- Teste do aviso de novidade com link (especificação, seção 6.1).
--
-- Uso: npx supabase db query --linked -f supabase/tests/novidade.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste (nenhum push sai). Sucesso = "OK: novidade passou".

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
  u     uuid[] := array[]::uuid[];
  n_at  integer;
  v_n   integer;
begin
  -- u1 administrador; u2 piloto
  for n in 1..2 loop
    u := u || gen_random_uuid();
    insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (u[n], format('novidade%s@racing-ignition.test', n),
            jsonb_build_object('aceite_termos', true, 'psn_id', format('NovTeste_%s', n), 'nome_gt7', format('Nov %s', n)),
            'authenticated', 'authenticated');
  end loop;
  update piloto set papel = 'administrador' where id = u[1];
  select count(*) into n_at from piloto where removido_em is null;

  -- Só o administrador
  perform pg_temp.como(u[2]);
  perform pg_temp.espera_erro(format('select enviar_novidade(%L, %L)', 'Novidade de teste', '/perfil'), 'Só o administrador');

  perform pg_temp.como(u[1]);
  perform pg_temp.espera_erro(format('select enviar_novidade(%L, %L)', 'Oi', '/perfil'), '5 a 240');
  perform pg_temp.espera_erro(format('select enviar_novidade(%L, %L)', 'Novidade de teste', 'https://exemplo.com'), 'caminho do site');
  perform pg_temp.espera_erro(format('select enviar_novidade(%L, %L)', 'Novidade de teste', '//exemplo.com'), 'caminho do site');

  -- Para um piloto só (teste antes de mandar para todos)
  v_n := enviar_novidade('  Novidade de teste  ', '/perfil', u[2]);
  assert v_n = 1, 'um aviso';
  assert (select count(*) from notificacao where tipo = 'novidade' and texto = 'Novidade de teste') = 1, 'só para o escolhido';
  assert (select url from notificacao where usuario_id = u[2] and tipo = 'novidade') = '/perfil', 'aviso com o link';

  -- Para todos; sem link também vale
  v_n := enviar_novidade('Novidade para todos', null);
  assert v_n = n_at, format('todos os pilotos ativos (%s de %s)', v_n, n_at);
  assert (select url is null from notificacao where usuario_id = u[1] and texto = 'Novidade para todos'), 'sem link';

  -- A fila do push entrega o link
  assert exists (select 1 from push_reservar(100000) r where r.usuario_id = u[2] and r.tipo = 'novidade' and r.url = '/perfil'), 'push com o link';

  raise exception 'OK: novidade passou (dados de teste desfeitos)';
end $$;
