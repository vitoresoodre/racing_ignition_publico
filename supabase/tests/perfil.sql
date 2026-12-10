-- Teste do redesenho do perfil (especificação, seção 19): Editar perfil e banner.
--
-- Uso: npx supabase db query --linked -f supabase/tests/perfil.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: perfil passou".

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

-- Tenta gravar um arquivo no Storage como o usuário p (regras de acesso de verdade).
create function pg_temp.grava(p uuid, p_espaco text, p_nome text) returns boolean language plpgsql as $$
begin
  perform pg_temp.como(p);
  execute 'set local role authenticated';
  begin
    insert into storage.objects (bucket_id, name, owner_id) values (p_espaco, p_nome, p::text);
    execute 'reset role';
    return true;
  exception when others then
    execute 'reset role';
    return false;
  end;
end $$;

-- A fase de avaliação do novato (seção 68.4) fica de fora deste teste.
update parametros set valor = 0 where chave = 'modulo_avaliacao';

do $$
declare
  u uuid[] := array[]::uuid[];
  r piloto;
begin
  -- u1 e u2 pilotos, u3 administrador
  for i in 1..3 loop
    u := u || gen_random_uuid();
    insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (u[i], format('perfil%s@racing-ignition.test', i),
            jsonb_build_object('aceite_termos', true, 'psn_id', format('PerfTeste_%s', i), 'nome_gt7', format('Perf %s', i)),
            'authenticated', 'authenticated');
  end loop;
  update piloto set papel = 'administrador' where id = u[3];

  -- Padrão do banner
  select * into r from piloto where id = u[1];
  assert r.banner_caminho is null and r.banner_fundo = 'ignicao' and r.banner_escurecer = 55, 'banner começa no padrão';

  -- ===== Editar perfil: o próprio piloto =====
  perform pg_temp.como(u[1]);
  perform personalizar_perfil(null, '  Nome   Novo ', '  Caçando   o pódio ', 'noite', 70);
  select * into r from piloto where id = u[1];
  assert r.nome_gt7 = 'Nome Novo' and r.frase = 'Caçando o pódio' and r.banner_fundo = 'noite' and r.banner_escurecer = 70,
    'grava nome, frase e fundo normalizados';
  perform personalizar_perfil(u[1], 'Nome Novo', '   ', 'zebra', 0);
  assert (select frase is null from piloto where id = u[1]), 'frase vazia vira null';

  -- Limites no servidor
  perform pg_temp.espera_erro($q$select personalizar_perfil(null, '', null, 'noite', 50)$q$, 'Informe o seu nome');
  perform pg_temp.espera_erro(format('select personalizar_perfil(null, %L, null, %L, 50)', repeat('a', 31), 'noite'), 'no máximo 30');
  perform pg_temp.espera_erro($q$select personalizar_perfil(null, 'a;b', null, 'noite', 50)$q$, 'ponto e vírgula');
  perform pg_temp.espera_erro(format('select personalizar_perfil(null, %L, %L, %L, 50)', 'Ok', repeat('f', 81), 'noite'), 'no máximo 80');
  perform personalizar_perfil(null, 'Ok', repeat('f', 80), 'noite', 50);
  perform pg_temp.espera_erro($q$select personalizar_perfil(null, 'Ok', null, 'praia', 50)$q$, 'Fundo do banner');
  perform pg_temp.espera_erro($q$select personalizar_perfil(null, 'Ok', null, 'noite', 91)$q$, 'de 0 a 90');
  perform pg_temp.espera_erro($q$select personalizar_perfil(null, 'Ok', null, 'noite', -1)$q$, 'de 0 a 90');

  -- Outro piloto não mexe
  perform pg_temp.como(u[2]);
  perform pg_temp.espera_erro(format('select personalizar_perfil(%L, %L, null, %L, 50)', u[1], 'Invasor', 'noite'), 'Só o próprio piloto');
  perform pg_temp.espera_erro(format('select definir_banner_piloto(%L, %L)', u[1], u[1] || '/x.jpg'), 'Só o próprio piloto');
  perform pg_temp.espera_erro(format('select definir_foto_piloto(%L, %L)', u[1], u[1] || '/x.webp'), 'Só o próprio piloto');

  -- ===== Banner e foto: caminho na pasta do piloto =====
  perform pg_temp.como(u[1]);
  perform pg_temp.espera_erro(format('select definir_banner_piloto(null, %L)', u[2] || '/x.jpg'), 'pasta do piloto');
  perform definir_banner_piloto(null, u[1] || '/1.jpg');
  assert (select banner_caminho from piloto where id = u[1]) = u[1] || '/1.jpg', 'banner gravado';
  perform definir_banner_piloto(null, null);
  assert (select banner_caminho is null from piloto where id = u[1]), 'banner tirado';
  perform pg_temp.espera_erro(format('select definir_foto_piloto(null, %L)', u[2] || '/x.webp'), 'pasta do piloto');
  perform definir_foto_piloto(null, u[1] || '/1.webp');
  assert (select avatar_caminho from piloto where id = u[1]) = u[1] || '/1.webp', 'foto gravada';

  -- ===== Administrador pode tudo =====
  perform pg_temp.como(u[3]);
  perform personalizar_perfil(u[1], 'Pelo Admin', 'Frase do admin', 'asfalto', 30);
  perform definir_banner_piloto(u[1], u[1] || '/2.jpg');
  perform definir_foto_piloto(u[1], null);
  select * into r from piloto where id = u[1];
  assert r.nome_gt7 = 'Pelo Admin' and r.banner_caminho = u[1] || '/2.jpg' and r.avatar_caminho is null, 'administrador edita outro perfil';

  -- ===== Storage: só o dono (e o administrador) grava na pasta =====
  assert pg_temp.grava(u[1], 'banners-pilotos', u[1] || '/a.jpg'), 'dono grava banner na própria pasta';
  assert not pg_temp.grava(u[2], 'banners-pilotos', u[1] || '/b.jpg'), 'outro piloto não grava na pasta alheia';
  assert pg_temp.grava(u[3], 'banners-pilotos', u[1] || '/c.jpg'), 'administrador grava na pasta de qualquer um';
  assert not pg_temp.grava(u[2], 'avatares', u[1] || '/d.webp'), 'outro piloto não grava foto alheia';
  assert pg_temp.grava(u[3], 'avatares', u[1] || '/e.webp'), 'administrador grava foto de qualquer um';

  -- ===== Sem login =====
  perform set_config('request.jwt.claims', '{}', true);
  perform pg_temp.espera_erro($q$select personalizar_perfil(null, 'X', null, 'noite', 50)$q$, 'Faça login');

  raise exception 'OK: perfil passou (dados de teste desfeitos)';
end $$;
