-- Teste do filtro por plano no campeonato do paddock (especificação, seção 38.13).
--
-- Uso: npx supabase db query --linked -f supabase/tests/campeonato_plano.sql
-- Sucesso = "OK: campeonato plano passou" (o erro final desfaz os dados de teste).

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

create function pg_temp.calendario(n integer, p_dias integer default 2) returns jsonb language sql as $$
  select jsonb_agg(jsonb_build_object('inicio', now() + (p_dias + 7 * (i - 1)) * interval '1 day') order by i)
  from generate_series(1, n) i
$$;

update parametros set valor = 0 where chave in ('modulo_host_sem_codigo', 'modulo_avaliacao', 'modulo_teste_plus',
                                                'modulo_planos', 'modulo_agenda');

do $$
declare
  -- u1 líder do paddock; de fora: u2 Piloto, u3 Plus, u4 Elite, u5 Líder Plus, u6 Plus vencido
  u    uuid[] := array[]::uuid[];
  pad  uuid;
  camp uuid;
  e    text;
begin
  update parametros set valor = 1 where chave in ('modulo_pi', 'modulo_lobby_salvo', 'modulo_campeonato');
  update parametros set valor = 2 where chave = 'modulo_paddock';

  for i in 1..6 loop
    u := u || gen_random_uuid();
    insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (u[i], format('campplano%s@racing-ignition.test', i),
            jsonb_build_object('aceite_termos', true, 'psn_id', format('CampPlano_%s', i), 'nome_gt7', format('Plano %s', i)),
            'authenticated', 'authenticated');
  end loop;
  update piloto set plano = 'lider' where id = u[1];
  update piloto set plano = 'piloto' where id = u[2];
  update piloto set plano = 'plus' where id = u[3];
  update piloto set plano = 'elite' where id = u[4];
  update piloto set plano = 'lider_plus' where id = u[5];
  update piloto set plano = 'plus', plano_ate = now() - interval '1 day' where id = u[6];
  insert into paddock (nome, sigla, lider_id) values ('Plano Paddock', 'PLN', u[1]) returning id into pad;
  insert into paddock_membro (paddock_id, piloto_id, papel) values (pad, u[1], 'lider');

  -- ===== 1. Conferências do filtro =====
  perform pg_temp.como(u[1]);
  e := pg_temp.erro_de(format('select criar_campeonato(%L, %L, %L, 2, 8, p_calendario => %L, p_rascunho => true, p_planos => %L)',
        pad, 'Copa Plano', 'Gr.3', pg_temp.calendario(2), '{ouro}'));
  assert e like '%Plano inválido%', 'plano inválido: ' || e;

  camp := criar_campeonato(pad, 'Copa Plano', 'Gr.3', 2, 8, p_calendario => pg_temp.calendario(2), p_rascunho => true,
            p_acesso => 'aberto', p_planos => array['piloto', 'plus', 'elite', 'lider']);
  assert (select planos is null from campeonato where id = camp), 'todos marcados = sem filtro';
  perform criar_campeonato(pad, 'Copa Plano', 'Gr.3', 2, 8, p_calendario => pg_temp.calendario(2), p_rascunho => true,
            p_acesso => 'aberto', p_planos => '{}', p_campeonato => camp);
  assert (select planos is null from campeonato where id = camp), 'nenhum marcado = sem filtro';

  -- Publicado: só Plus e Líder (em ordem, sem repetir)
  perform criar_campeonato(pad, 'Copa Plano', 'Gr.3', 2, 8, p_calendario => pg_temp.calendario(2),
            p_acesso => 'aberto', p_planos => array['lider', 'plus', 'plus'], p_campeonato => camp);
  assert (select planos = array['plus', 'lider'] and publicado_em is not null from campeonato where id = camp),
    'publicado com os planos em ordem';

  -- ===== 2. Inscrição =====
  perform pg_temp.como(u[3]);
  perform inscrever_campeonato(camp);                                -- Plus
  perform pg_temp.como(u[5]);
  perform inscrever_campeonato(camp);                                -- Líder Plus conta como Líder
  perform pg_temp.como(u[2]);
  e := pg_temp.erro_de(format('select inscrever_campeonato(%L)', camp));
  assert e like '%só para o plano Piloto Plus e Líder do Paddock%', 'Piloto fora do filtro: ' || e;
  perform pg_temp.como(u[4]);
  e := pg_temp.erro_de(format('select inscrever_campeonato(%L)', camp));
  assert e like '%O seu plano hoje não entra%', 'Elite fora do filtro: ' || e;
  perform pg_temp.como(u[6]);
  e := pg_temp.erro_de(format('select inscrever_campeonato(%L)', camp));
  assert e like '%O seu plano hoje não entra%', 'Plus vencido conta como Piloto: ' || e;
  assert (select count(*) from campeonato_inscricao where campeonato_id = camp) = 2, 'dois inscritos';

  -- Mudar de plano depois não tira a inscrição
  update piloto set plano = 'piloto' where id = u[3];
  assert exists (select 1 from campeonato_inscricao where campeonato_id = camp and piloto_id = u[3]), 'continua inscrito';

  raise exception 'OK: campeonato plano passou (dados de teste desfeitos)';
end $$;
