-- Teste do Comparar (especificação, seção 40.6).
--
-- Uso: npx supabase db query --linked -f supabase/tests/comparar.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: comparar passou".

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

-- A fase de avaliação do novato (seção 68.4) fica de fora deste teste.
update parametros set valor = 0 where chave = 'modulo_avaliacao';

do $$
declare
  u uuid[] := array[]::uuid[];
  c jsonb;
begin
  -- u1 piloto (grátis); u2 plus; u3 elite; u4 líder; u5 administrador; u6 elite vencido
  for n in 1..6 loop
    u := u || gen_random_uuid();
    insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (u[n], format('comparar%s@racing-ignition.test', n),
            jsonb_build_object('aceite_termos', true, 'psn_id', format('CompararTeste_%s', n), 'nome_gt7', format('Comparar %s', n)),
            'authenticated', 'authenticated');
  end loop;
  update piloto set plano = 'plus' where id = u[2];
  update piloto set plano = 'elite' where id = u[3];
  update piloto set plano = 'lider' where id = u[4];
  update piloto set papel = 'administrador' where id = u[5];
  update piloto set plano = 'elite', plano_ate = now() - interval '1 day' where id = u[6];

  -- Módulo dos selos fechado: só o administrador
  update parametros set valor = 0 where chave = 'modulo_selos';
  update parametros set valor = 0 where chave = 'modulo_planos';
  perform pg_temp.como(u[3]);
  assert not pode_comparar(), 'selos fechados: nem o Elite compara';
  perform pg_temp.deve_falhar(format('select comparar_pilotos(%L)', u[1]), 'Piloto Elite');
  perform pg_temp.como(u[5]);
  assert pode_comparar(), 'selos fechados: o administrador compara';

  -- Selos abertos, sem cotas por plano: todos comparam
  update parametros set valor = 1 where chave = 'modulo_selos';
  perform pg_temp.como(u[1]);
  assert pode_comparar(), 'sem cotas por plano: o plano grátis compara';
  c := comparar_pilotos(u[3]);
  assert c -> 'eu' ->> 'id' = u[1]::text and c -> 'ele' ->> 'id' = u[3]::text, 'os dois lados';
  assert c -> 'ele' ->> 'psn_id' = 'CompararTeste_3', 'nome do outro piloto';
  assert (c -> 'eu' -> 'indicadores' -> 'marcos' ->> 'largada')::integer = 0, 'indicadores de quem pede';
  assert c -> 'ele' -> 'indicadores' -> 'titulos' ? 'top1', 'títulos do outro piloto';
  assert (c -> 'eu' ->> 'eventos')::integer = 0 and c -> 'eu' ->> 'pi' is not null, 'PI e eventos';
  perform pg_temp.deve_falhar(format('select comparar_pilotos(%L)', u[1]), 'outro piloto');
  perform pg_temp.deve_falhar(format('select comparar_pilotos(%L)', gen_random_uuid()), 'não encontrado');

  -- Com as cotas por plano: só Elite, Líder e o administrador
  update parametros set valor = 1 where chave = 'modulo_planos';
  perform pg_temp.como(u[1]);
  assert not pode_comparar(), 'plano grátis não compara';
  perform pg_temp.deve_falhar(format('select comparar_pilotos(%L)', u[3]), 'Piloto Elite');
  assert perfil_indicadores(u[3]) is not null, 'ver os indicadores de qualquer piloto continua grátis';
  perform pg_temp.como(u[2]);
  assert not pode_comparar(), 'Plus não compara';
  perform pg_temp.como(u[6]);
  assert not pode_comparar(), 'Elite vencido não compara';
  perform pg_temp.como(u[3]);
  assert pode_comparar() and comparar_pilotos(u[1]) is not null, 'Elite compara';
  perform pg_temp.como(u[4]);
  assert pode_comparar(), 'Líder do Paddock compara';
  perform pg_temp.como(u[5]);
  assert pode_comparar() and comparar_pilotos(u[1]) is not null, 'administrador compara';

  raise exception 'OK: comparar passou (dados de teste desfeitos)';
end $$;
