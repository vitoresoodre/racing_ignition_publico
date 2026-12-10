-- Teste do host editando o lobby até o início (especificação, seção 5.7).
--
-- Uso: npx supabase db query --linked -f supabase/tests/editar_lobby.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: editar passou".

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

-- A trava de horário (seção 59) fica de fora deste teste: os lobbies dele são colados.
-- A competitiva com carro livre (seção 75) fica como só do administrador.
update parametros set valor = 0 where chave in ('modulo_agenda', 'modulo_carro_livre');

-- A fase de avaliação do novato (seção 68.4) fica de fora deste teste.
update parametros set valor = 0 where chave = 'modulo_avaliacao';

do $$
declare
  u    uuid[] := array[]::uuid[];
  lob  uuid;
  comp uuid;
  l    lobby;
  v_cfg jsonb := '{"voltas": 10, "pneus_permitidos": ["Corrida|Macio"], "paradas": 1,"pp_maximo":600, "corrida_apos_min": 15, "pneus": "texto antigo"}';
begin
  -- u1 host, u2 e u3 no grid (3 vagas), u4 na fila, u5 administrador
  for n in 1..5 loop
    u := u || gen_random_uuid();
    insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (u[n], format('editar%s@racing-ignition.test', n),
            jsonb_build_object('aceite_termos', true, 'psn_id', format('EdtTeste_%s', n), 'nome_gt7', format('Edt %s', n)),
            'authenticated', 'authenticated');
  end loop;
  update piloto set papel = 'administrador' where id = u[5];

  perform pg_temp.como(u[1]);
  lob := criar_lobby('Teste Editar', 'Spa', 'amistosa', 3, now() + interval '20 minutes',
                     null, 'Livre', false, 'Brasil', v_cfg);
  for n in 2..4 loop
    perform pg_temp.como(u[n]);
    perform entrar_lobby(lob);
  end loop;
  assert (select situacao from inscricao where lobby_id = lob and piloto_id = u[4]) = 'fila', 'u4 na fila';
  perform pg_temp.como(u[2]);
  perform confirmar_presenca(lob);

  -- Só o host (ou o administrador) edita
  perform pg_temp.como(u[2]);
  perform pg_temp.espera_erro(format('select editar_lobby(%L, %L, %L, 3)', lob, 'Outro', 'Spa'), 'Só o host');

  -- Vagas só aumentam; nome curto é recusado
  perform pg_temp.como(u[1]);
  perform pg_temp.espera_erro(format('select editar_lobby(%L, %L, %L, 2, p_configuracoes => %L)', lob, 'Teste Editar', 'Spa', v_cfg),
    'só podem aumentar');
  perform pg_temp.espera_erro(format('select editar_lobby(%L, %L, %L, 3)', lob, 'ab', 'Spa'), '3 a 60');

  -- Sem mudança: sem aviso
  perform editar_lobby(lob, 'Teste Editar', 'Spa', 3, null, 'Livre', false, 'Brasil', v_cfg);
  assert not exists (select 1 from notificacao where lobby_id = lob and tipo = 'lobby_alterado'), 'sem mudança, sem aviso';

  -- Muda pista, vagas (puxa a fila), voltas e regras; o tipo e o horário ficam
  perform editar_lobby(lob, 'Teste Editar', 'Monza', 4, null, 'Livre', false, 'Brasil',
    v_cfg || '{"voltas": 15, "regras_host": [" Sem  batidas "]}');
  select * into l from lobby where id = lob;
  assert l.pista = 'Monza' and l.vagas = 4 and l.tipo = 'amistosa', 'pista e vagas mudaram';
  assert l.configuracoes -> 'voltas' = '15' and l.configuracoes -> 'regras_host' = '["Sem batidas"]', 'configurações normalizadas';
  assert l.configuracoes ->> 'pneus' = 'texto antigo', 'chave antiga mantida';
  assert (select situacao from inscricao where lobby_id = lob and piloto_id = u[4]) = 'grid', 'u4 subiu da fila';
  assert (select presenca_confirmada_em is not null from inscricao where lobby_id = lob and piloto_id = u[2]),
    'presença confirmada continua';
  assert exists (select 1 from notificacao where usuario_id = u[2] and tipo = 'lobby_alterado'
                 and texto like '%pista, vagas, duração, regras do host%'), 'grid avisado do que mudou';
  assert not exists (select 1 from notificacao where usuario_id = u[1] and tipo = 'lobby_alterado'), 'quem editou não é avisado';

  -- Administrador também edita (o host é avisado)
  perform pg_temp.como(u[5]);
  perform editar_lobby(lob, 'Teste Editado', 'Monza', 4, null, 'Livre', false, 'Brasil', v_cfg || '{"voltas": 15}');
  assert exists (select 1 from notificacao where usuario_id = u[1] and tipo = 'lobby_alterado'
                 and texto like '"Teste Editar" mudou (nome, regras do host)%'), 'host avisado da edição do admin';

  -- Competitiva: categoria obrigatória, BoP sempre ligado, regras de pneus valem
  perform pg_temp.como(u[1]);
  comp := criar_lobby('Teste Comp', 'Spa', 'competitiva', 8, now() + interval '2 hours', 'Gr.3',
                      p_configuracoes => '{"pneus_permitidos": ["Corrida|Macio"], "paradas": 0,"pp_maximo":600}');
  perform pg_temp.espera_erro(format('select editar_lobby(%L, %L, %L, 8, p_configuracoes => %L)', comp, 'Teste Comp', 'Spa',
    '{"pneus_permitidos": ["Corrida|Macio"], "paradas": 0,"pp_maximo":600}'), 'categoria Gr.');
  perform pg_temp.espera_erro(format('select editar_lobby(%L, %L, %L, 8, %L, p_configuracoes => %L)', comp, 'Teste Comp', 'Spa', 'Gr.4',
    '{"pneus_permitidos": ["Esportivo|Macio"], "paradas": 0,"pp_maximo":600}'), 'só permite pneus de Corrida');
  perform editar_lobby(comp, 'Teste Comp', 'Spa', 8, 'Gr.4', 'Ignorado', false, null,
    '{"pneus_permitidos": ["Corrida|Médio"], "paradas": 1,"pp_maximo":600}');
  select * into l from lobby where id = comp;
  assert l.categoria = 'Gr.4' and l.bop and l.carro is null and l.tipo = 'competitiva', 'competitiva editada sem perder BoP';

  -- Só carros de rua (amistosa): grava e avisa; só aceita sim/não; na competitiva sai
  perform pg_temp.como(u[1]);
  perform editar_lobby(lob, 'Teste Editado', 'Monza', 4, null, 'Livre', false, 'Brasil',
    (select configuracoes from lobby where id = lob) || '{"so_carros_rua": true}');
  assert (select configuracoes -> 'so_carros_rua' from lobby where id = lob) = 'true'::jsonb, 'só carros de rua gravado';
  assert exists (select 1 from notificacao where usuario_id = u[2] and tipo = 'lobby_alterado'
                 and texto like '%(só carros de rua)%'), 'grid avisado: só carros de rua';
  perform pg_temp.espera_erro(format('select editar_lobby(%L, %L, %L, 4, null, %L, false, %L, %L)', lob, 'Teste Editado', 'Monza',
    'Livre', 'Brasil', (select configuracoes from lobby where id = lob) || '{"so_carros_rua": "sim"}'), 'Só carros de rua');
  perform editar_lobby(comp, 'Teste Comp', 'Spa', 8, 'Gr.4', null, true, null,
    '{"pneus_permitidos": ["Corrida|Médio"], "paradas": 1,"pp_maximo":600, "so_carros_rua": true}');
  assert not (select configuracoes ? 'so_carros_rua' from lobby where id = comp), 'competitiva sem só carros de rua';

  -- Regras do host pelo caminho antigo: agora valem até o início (confirmação já aberta em lob)
  perform editar_regras_host(lob, '["Sem cortar chicane"]');

  -- Depois do início do lobby, ninguém edita
  update lobby set horario_largada = now() - interval '1 minute', horario_original = now() - interval '1 minute' where id = lob;
  perform pg_temp.espera_erro(format('select editar_lobby(%L, %L, %L, 4)', lob, 'Teste Editado', 'Monza'), 'já está fechado');

  raise exception 'OK: editar passou (dados de teste desfeitos)';
end $$;
