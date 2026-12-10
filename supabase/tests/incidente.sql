-- Teste da abertura de incidente de corrida, etapa 1 (especificação, seção 26).
--
-- Uso: npx supabase db query --linked -f supabase/tests/incidente.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: incidente passou".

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

-- Tenta gravar um arquivo no espaço "incidentes" como o usuário p (regras de acesso de verdade).
create function pg_temp.grava(p uuid, p_nome text) returns boolean language plpgsql as $$
begin
  perform pg_temp.como(p);
  execute 'set local role authenticated';
  begin
    insert into storage.objects (bucket_id, name, owner_id) values ('incidentes', p_nome, p::text);
    execute 'reset role';
    return true;
  exception when others then
    execute 'reset role';
    return false;
  end;
end $$;

-- Quantos arquivos do espaço o usuário p enxerga com o nome dado.
create function pg_temp.ve(p uuid, p_nome text) returns boolean language plpgsql as $$
declare
  v boolean;
begin
  perform pg_temp.como(p);
  execute 'set local role authenticated';
  select exists (select 1 from storage.objects where bucket_id = 'incidentes' and name = p_nome) into v;
  execute 'reset role';
  return v;
end $$;

-- Incidentes que o usuário p enxerga (RLS de verdade).
create function pg_temp.conta(p uuid, p_id uuid) returns integer language plpgsql as $$
declare
  v integer;
begin
  perform pg_temp.como(p);
  execute 'set local role authenticated';
  select count(*) into v from incidente where id = p_id;
  execute 'reset role';
  return v;
end $$;

-- A trava de horário (seção 59) fica de fora deste teste: os lobbies dele são colados.
update parametros set valor = 0 where chave = 'modulo_agenda';
-- A tabela padrão de punições (seção 26.14) tem o teste dela; aqui a decisão é a livre.
update parametros set valor = 0 where chave = 'modulo_tabela_punicoes';

-- Desde 24/10 a cobrança está aberta (conta nova nasce no Plus e as cotas valem): o teste começa com
-- as duas desligadas e liga o que precisar.
update parametros set valor = 0 where chave in ('modulo_teste_plus', 'modulo_planos', 'modulo_avaliacao');
-- Desde 31/10 o incidente é decidido por votação (seção 26.13, teste em votacao_incidente.sql); aqui, um comissário decide.
update parametros set valor = 0 where chave = 'modulo_votacao_incidente';

do $$
declare
  u     uuid[] := array[]::uuid[];
  lob   uuid;
  amis  uuid;
  k1    uuid;
  k2    uuid;
  f1    text;
  f2    text;
  conf  jsonb := '{"pneus_permitidos":["Corrida|Médio"],"paradas":1}';
begin
  update parametros set valor = 1 where chave = 'modulo_pi';
  update parametros set valor = 0 where chave in ('modulo_incidente', 'modulo_planos');

  -- u1 host; u2..u6 grid; u7 comissário de fora; u8 administrador; u9 de fora; u10 comissário no grid
  for n in 1..10 loop
    u := u || gen_random_uuid();
    insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (u[n], format('incid%s@racing-ignition.test', n),
            jsonb_build_object('aceite_termos', true, 'psn_id', format('IncidTeste_%s', n), 'nome_gt7', format('Incid %s', n)),
            'authenticated', 'authenticated');
  end loop;
  update piloto set papel = 'supervisor' where id in (u[7], u[10]);
  update piloto set papel = 'administrador' where id = u[8];

  perform pg_temp.como(u[1]);
  lob  := criar_lobby('Incid Teste', 'Spa', 'competitiva', 10, now() + interval '2 hours', 'Gr.3', p_configuracoes => conf);
  amis := criar_lobby('Incid Amistosa', 'Fuji', 'amistosa', 10, now() + interval '2 hours', null, null, false);
  foreach k1 in array array[u[2], u[3], u[4], u[5], u[6], u[8], u[10]] loop
    perform pg_temp.como(k1);
    perform entrar_lobby(lob);
    perform entrar_lobby(amis);
  end loop;

  -- 1. Antes do início ninguém envia; módulo fechado: só o administrador
  assert not pg_temp.grava(u[2], format('%s/%s/antes.mp4', lob, u[2])), 'antes do início, não envia';
  update lobby set horario_largada = now() - interval '1 hour', horario_original = now() - interval '1 hour'
  where id in (lob, amis);
  assert not pg_temp.grava(u[2], format('%s/%s/fechado.mp4', lob, u[2])), 'módulo fechado: piloto não envia';
  assert pg_temp.grava(u[8], format('%s/%s/adm.mp4', lob, u[8])), 'módulo fechado: administrador envia';
  update parametros set valor = 1 where chave = 'modulo_incidente';

  -- 2. Envio no Storage: só na própria pasta, só quem estava no grid, só competitiva
  f1 := format('%s/%s/lance.mp4', lob, u[2]);
  assert pg_temp.grava(u[2], f1), 'piloto do grid envia na própria pasta';
  assert not pg_temp.grava(u[2], format('%s/%s/alheio.mp4', lob, u[3])), 'não envia na pasta de outro';
  assert not pg_temp.grava(u[9], format('%s/%s/fora.mp4', lob, u[9])), 'quem não estava no grid não envia';
  assert not pg_temp.grava(u[2], format('%s/%s/amis.mp4', amis, u[2])), 'amistosa não aceita';

  -- 3. Abrir: regras
  perform pg_temp.como(u[2]);
  perform pg_temp.espera_erro(format($q$select abrir_incidente(%L, %L, 'corte', 'x', %L)$q$, lob, u[2], f1), 'outro piloto');
  perform pg_temp.espera_erro(format($q$select abrir_incidente(%L, %L, 'corte', 'x', %L)$q$, lob, u[9], f1), 'não estava no grid');
  perform pg_temp.espera_erro(format($q$select abrir_incidente(%L, %L, 'corte', '  ', %L)$q$, lob, u[3], f1), 'Descreva');
  perform pg_temp.espera_erro(format($q$select abrir_incidente(%L, %L, 'corte', 'x', %L)$q$, lob, u[3], lob || '/' || u[2] || '/nada.mp4'), 'não foi encontrado');
  perform pg_temp.espera_erro(format($q$select abrir_incidente(%L, %L, 'corte', 'x', %L)$q$, amis, u[3], f1), 'só em competitiva');
  insert into storage.objects (bucket_id, name, owner_id) values ('incidentes', format('%s/%s/print.jpg', lob, u[2]), u[2]::text);
  perform pg_temp.espera_erro(format($q$select abrir_incidente(%L, %L, 'corte', 'x', %L)$q$, lob, u[3], format('%s/%s/print.jpg', lob, u[2])), 'Envie o vídeo');
  k1 := abrir_incidente(lob, u[3], 'batida_intencional', '  Me acertou   na T1 ', f1, 'Volta 3, T1');
  assert (select descricao = 'Me acertou na T1' and volta = 'Volta 3, T1' and estado = 'aberto' from incidente where id = k1), 'gravado';
  -- Conduta antidesportiva aceita print
  k2 := abrir_incidente(lob, u[4], 'antidesportiva', 'Ofensa no chat', format('%s/%s/print.jpg', lob, u[2]));
  insert into storage.objects (bucket_id, name, owner_id) values ('incidentes', format('%s/%s/terceiro.mp4', lob, u[2]), u[2]::text);
  perform pg_temp.espera_erro(format($q$select abrir_incidente(%L, %L, 'corte', 'x', %L)$q$, lob, u[5], format('%s/%s/terceiro.mp4', lob, u[2])), 'No máximo 2');

  -- Comissários avisados (menos quem abriu); o apontado não é avisado
  assert (select count(*) from notificacao where tipo = 'incidente_novo' and lobby_id = lob and url = '/comissario'
          and usuario_id in (u[7], u[8], u[10])) = 6, 'comissários e administrador avisados (2 incidentes × 3)';
  assert not exists (select 1 from notificacao where usuario_id = u[3] and tipo like 'incidente%'), 'apontado não avisado ao abrir';

  -- 4. Quem vê: autor e comissário; apontado só depois da decisão; de fora nunca
  assert pg_temp.conta(u[2], k1) = 1, 'autor vê';
  assert pg_temp.conta(u[7], k1) = 1, 'comissário vê';
  assert pg_temp.conta(u[3], k1) = 0, 'apontado não vê antes da decisão';
  assert pg_temp.conta(u[9], k1) = 0, 'de fora não vê';
  assert pg_temp.ve(u[2], f1) and pg_temp.ve(u[7], f1), 'autor e comissário veem o vídeo';
  assert not pg_temp.ve(u[3], f1) and not pg_temp.ve(u[9], f1), 'apontado e de fora não veem o vídeo';

  -- 5. Decidir
  perform pg_temp.como(u[2]);
  perform pg_temp.espera_erro(format($q$select decidir_incidente(%L, 'advertencia', 'x')$q$, k1), 'Só um comissário');
  perform pg_temp.como(u[10]);
  perform pg_temp.espera_erro(format($q$select decidir_incidente(%L, 'advertencia', 'x')$q$, k1), 'Você correu nesta corrida');
  perform pg_temp.como(u[7]);
  perform pg_temp.espera_erro(format($q$select decidir_incidente(%L, 'advertencia', ' ')$q$, k1), 'Escreva a resposta');
  perform pg_temp.espera_erro(format($q$select decidir_incidente(%L, 'dsq', 'x')$q$, k1), 'Aguarde o resultado');
  perform decidir_incidente(k1, 'advertencia', 'Toque evitável na T1.');
  perform pg_temp.espera_erro(format($q$select decidir_incidente(%L, 'incidente_corrida', 'x')$q$, k1), 'já foi decidido');
  assert (select estado = 'advertencia' and decidido_por = u[7] and resposta = 'Toque evitável na T1.' from incidente where id = k1), 'decidido';
  assert (select texto like '%advertência. Toque evitável na T1. Discorda? Peça recurso em até 7 dias%'
          from notificacao where usuario_id = u[3] and tipo = 'incidente_decidido'), 'apontado avisado com o recurso';
  assert (select texto like '%contra IncidTeste_3: procedente, com advertência.%' from notificacao where usuario_id = u[2] and tipo = 'incidente_decidido'), 'autor avisado';
  assert pg_temp.conta(u[3], k1) = 1 and pg_temp.ve(u[3], f1), 'apontado vê depois da decisão';
  perform pg_temp.como(u[8]);  -- administrador decide mesmo tendo corrido
  perform decidir_incidente(k2, 'incidente_corrida', 'Sem prova suficiente.');
  assert not exists (select 1 from notificacao where usuario_id = u[4] and texto like '%recurso%'), 'sem culpado, sem linha de recurso';

  -- 6. Cota do mês (com modulo_planos = 1): incidente com culpa não gasta
  update parametros set valor = 1 where chave = 'modulo_planos';
  perform pg_temp.como(u[2]);
  assert (minhas_cotas()->'incidente'->>'usadas')::int = 1, 'só o sem culpado gasta (k2)';
  perform pg_temp.espera_erro(format($q$select abrir_incidente(%L, %L, 'corte', 'x', %L)$q$, lob, u[5], format('%s/%s/terceiro.mp4', lob, u[2])), 'No máximo 2');
  perform pg_temp.como(u[3]);
  insert into storage.objects (bucket_id, name, owner_id) values ('incidentes', format('%s/%s/a.mp4', lob, u[3]), u[3]::text);
  insert into storage.objects (bucket_id, name, owner_id) values ('incidentes', format('%s/%s/b.mp4', lob, u[3]), u[3]::text);
  -- Plano Piloto (grátis) não abre incidente (15/10); o Plus abre 3 por mês
  perform pg_temp.espera_erro(format($q$select abrir_incidente(%L, %L, 'corte', 'x', %L)$q$, lob, u[2], format('%s/%s/a.mp4', lob, u[3])), 'Piloto Plus em diante');
  update piloto set plano = 'plus' where id = u[3];
  update parametros set valor = 1 where chave = 'incidente_cota_mes_plus';
  perform abrir_incidente(lob, u[2], 'corte', 'Cortou a chicane', format('%s/%s/a.mp4', lob, u[3]));
  perform pg_temp.espera_erro(format($q$select abrir_incidente(%L, %L, 'corte', 'y', %L)$q$, lob, u[4], format('%s/%s/b.mp4', lob, u[3])), 'Seu plano Piloto Plus abre 1 incidente por mês');
  update parametros set valor = 0 where chave = 'modulo_planos';

  -- 7. Prazo de 24 h
  update lobby set horario_largada = now() - interval '25 hours', horario_original = now() - interval '25 hours' where id = lob;
  perform pg_temp.espera_erro(format($q$select abrir_incidente(%L, %L, 'corte', 'y', %L)$q$, lob, u[4], format('%s/%s/b.mp4', lob, u[3])), 'prazo');
  assert not pg_temp.grava(u[4], format('%s/%s/tarde.mp4', lob, u[4])), 'depois do prazo, não envia';

  -- 8. Guarda: vence 30 dias após a decisão
  update incidente set decidido_em = now() - interval '31 days' where id = k1;
  assert exists (select 1 from incidentes_vencidos() where id = k1) and not exists (select 1 from incidentes_vencidos() where id = k2), 'só o vencido';
  perform incidentes_marcar_apagados(array[k1]);
  assert not exists (select 1 from incidentes_vencidos() where id = k1), 'marcado como apagado';

  raise exception 'OK: incidente passou';
end $$;
