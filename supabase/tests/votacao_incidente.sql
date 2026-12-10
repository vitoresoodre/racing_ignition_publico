-- Teste da votação dos comissários no incidente de corrida (especificação, seção 26.13).
--
-- Uso: npx supabase db query --linked -f supabase/tests/votacao_incidente.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: votação passou".
-- Os comissários e administradores reais viram pilotos durante o teste (a conta dos aptos
-- é de todos os comissários do site).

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

-- Abre um incidente como p (arquivo gravado direto no Storage).
create function pg_temp.abre(p uuid, p_lobby uuid, p_apontado uuid) returns uuid language plpgsql as $$
declare
  v_nome text := format('%s/%s/%s.mp4', p_lobby, p, gen_random_uuid());
begin
  perform pg_temp.como(p);
  insert into storage.objects (bucket_id, name, owner_id) values ('incidentes', v_nome, p::text);
  return abrir_incidente(p_lobby, p_apontado, 'batida_intencional', 'Lance de teste', v_nome);
end $$;

-- Vota como p.
create function pg_temp.vota(p uuid, k uuid, d estado_incidente, pos integer default null, pts numeric default null) returns text
language plpgsql as $$
begin
  perform pg_temp.como(p);
  return votar_incidente(k, d, 'Motivo do voto de teste.', pos, pts);
end $$;

update parametros set valor = 0 where chave in ('modulo_agenda', 'modulo_teste_plus', 'modulo_planos');
-- A tabela padrão de punições (seção 26.14) tem o teste dela; aqui a decisão é a livre.
update parametros set valor = 0 where chave = 'modulo_tabela_punicoes';
update parametros set valor = 1 where chave in ('modulo_pi', 'modulo_incidente', 'modulo_votacao_incidente');
update parametros set valor = 48 where chave = 'incidente_votacao_horas';
update piloto set papel = 'piloto' where papel in ('supervisor', 'administrador');

-- A fase de avaliação do novato (seção 68.4) fica de fora deste teste.
update parametros set valor = 0 where chave = 'modulo_avaliacao';

do $$
declare
  u    uuid[] := array[]::uuid[];
  lob  uuid;
  corr uuid;
  k1   uuid;
  k2   uuid;
  k3   uuid;
  k4   uuid;
  k5   uuid;
  k6   uuid;
  j    jsonb;
  conf jsonb := '{"pneus_permitidos":["Corrida|Médio"],"paradas":1}';
begin
  -- u1 host; u2..u6 grid (u6 comissário, vota quando não está no lance); u7..u9 comissários de fora;
  -- u10 piloto comum; u11 administrador
  for n in 1..11 loop
    u := u || gen_random_uuid();
    insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (u[n], format('voto%s@racing-ignition.test', n),
            jsonb_build_object('aceite_termos', true, 'psn_id', format('VotoTeste_%s', n), 'nome_gt7', format('Voto %s', n)),
            'authenticated', 'authenticated');
  end loop;
  update piloto set papel = 'supervisor' where id in (u[6], u[7], u[8], u[9]);
  update piloto set papel = 'administrador' where id = u[11];

  perform pg_temp.como(u[1]);
  lob := criar_lobby('Voto Teste', 'Spa', 'competitiva', 10, now() + interval '2 hours', 'Gr.3', p_configuracoes => conf);
  for n in 2..6 loop
    perform pg_temp.como(u[n]);
    perform entrar_lobby(lob);
  end loop;
  update lobby set horario_largada = now() - interval '2 hours', horario_original = now() - interval '2 hours' where id = lob;

  k1 := pg_temp.abre(u[2], lob, u[4]);
  assert incidente_aptos(k1) @> array[u[6], u[7], u[8], u[9], u[11]] and cardinality(incidente_aptos(k1)) = 5,
    '5 aptos: o comissário do grid vota quando não está no lance';

  -- 1. Quem vota e como
  -- Comissário no lance (apontado) não vota; o administrador no lance também não.
  k2 := pg_temp.abre(u[5], lob, u[6]);
  assert not (u[6] = any (incidente_aptos(k2))) and cardinality(incidente_aptos(k2)) = 4, 'o apontado fica de fora';
  perform pg_temp.como(u[6]);
  perform pg_temp.espera_erro(format($q$select votar_incidente(%L, 'advertencia', 'x')$q$, k2), 'não vota neste');
  delete from incidente where id = k2;
  perform pg_temp.como(u[7]);
  perform pg_temp.espera_erro(format($q$select decidir_incidente(%L, 'advertencia', 'x')$q$, k1), 'votação dos comissários');
  perform pg_temp.espera_erro(format($q$select votar_incidente(%L, 'advertencia', '  ')$q$, k1), 'Escreva por que');
  perform pg_temp.espera_erro(format($q$select votar_incidente(%L, 'penalidade', 'x')$q$, k1), 'informe as posições ou os pontos');
  perform pg_temp.como(u[2]);
  perform pg_temp.espera_erro(format($q$select votar_incidente(%L, 'advertencia', 'x')$q$, k1), 'Só os comissários');

  assert pg_temp.vota(u[7], k1, 'advertencia') is null, 'um voto não decide';
  perform pg_temp.espera_erro(format($q$select votar_incidente(%L, 'advertencia', 'x')$q$, k1), 'já votou');
  j := incidente_votacao(k1);
  assert (j ->> 'votos')::int = 1 and (j ->> 'eu_votei')::boolean and jsonb_array_length(j -> 'lista') = 1
         and j -> 'lista' -> 0 ->> 'votante' = 'VotoTeste_7', 'quem votou vê os votos com o nome';
  perform pg_temp.como(u[8]);
  j := incidente_votacao(k1);
  assert (j ->> 'votos')::int = 1 and (j ->> 'posso_votar')::boolean and jsonb_array_length(j -> 'lista') = 0
         and (j ->> 'maioria')::int = 3, 'quem não votou vê só o placar';
  perform pg_temp.como(u[11]);
  assert jsonb_array_length(incidente_votacao(k1) -> 'lista') = 1, 'o administrador vê tudo';
  perform pg_temp.como(u[2]);
  perform pg_temp.espera_erro(format('select incidente_votacao(%L)', k1), 'Sem acesso');

  assert pg_temp.vota(u[8], k1, 'incidente_corrida') is null, '1 a 1';
  assert pg_temp.vota(u[9], k1, 'advertencia') is null, '2 a 1 não decide';
  assert pg_temp.vota(u[6], k1, 'advertencia') = 'advertencia', '3 votos decidem (o comissário do grid vota)';
  assert (select estado = 'advertencia' and decisao_origem = 'votacao' and decidido_por is null
                 and resposta like '%procedente por 3 a 1%' from incidente where id = k1), 'decidido pela votação';
  assert exists (select 1 from notificacao where usuario_id = u[4] and tipo = 'incidente_decidido' and texto like '%procedente por 3 a 1%'),
    'o apontado recebe o placar';
  perform pg_temp.como(u[2]);
  j := incidente_votacao(k1);
  assert jsonb_array_length(j -> 'lista') = 4 and (j -> 'lista' -> 0 ->> 'votante') is null
         and j -> 'lista' -> 0 ->> 'justificativa' = 'Motivo do voto de teste.', 'quem abriu vê os votos sem o nome';
  perform pg_temp.como(u[3]);
  perform pg_temp.espera_erro(format('select incidente_votacao(%L)', k1), 'Sem acesso');
  perform pg_temp.espera_erro(format($q$select votar_incidente(%L, 'advertencia', 'x')$q$, k1), 'Só os comissários');

  -- 2. Maioria que não dá para aplicar (DSQ antes do resultado): fica aberta e tenta de novo
  k2 := pg_temp.abre(u[2], lob, u[5]);
  perform pg_temp.vota(u[7], k2, 'dsq');
  perform pg_temp.vota(u[8], k2, 'dsq');
  assert pg_temp.vota(u[9], k2, 'dsq') is null, 'maioria sem resultado publicado não aplica';
  assert (select estado = 'aberto' and votacao_erro like '%Aguarde o resultado%' from incidente where id = k2), 'motivo guardado';

  perform pg_temp.como(u[7]);
  corr := publicar_resultado(lob, (
    select jsonb_agg(jsonb_build_object('piloto_id', u[x.p], 'nome', format('VotoTeste_%s', x.p), 'posicao', x.pos) order by x.pos)
    from unnest(array[1, 5, 2, 3, 4, 6]) with ordinality as x(p, pos)));
  perform incidente_votacao_tick();
  assert (select estado = 'dsq' and votacao_erro is null from incidente where id = k2), 'aplicado depois do resultado';
  assert (select status from resultado_corrida where corrida_id = corr and piloto_id = u[5]) = 'DSQ', 'u5 DSQ';
  assert (select usuario_id from log_edicao_resultado where corrida_id = corr and acao = 'correcao' order by id desc limit 1) = u[9],
    'correção registrada com quem deu o último voto';

  -- 3. Punição: a mais votada; no empate, a mais leve
  k3 := pg_temp.abre(u[3], lob, u[4]);
  perform pg_temp.vota(u[7], k3, 'penalidade', null, 5);
  perform pg_temp.vota(u[8], k3, 'penalidade', 2);
  assert pg_temp.vota(u[9], k3, 'advertencia') = 'advertencia', 'empate: vale a mais leve';
  k4 := pg_temp.abre(u[3], lob, u[2]);
  perform pg_temp.vota(u[7], k4, 'penalidade', null, 5);
  perform pg_temp.vota(u[8], k4, 'dsq');
  assert pg_temp.vota(u[11], k4, 'penalidade', null, 5) = 'penalidade', 'vale a mais votada';
  assert (select pontos_pi = 5 and posicoes is null from incidente where id = k4), 'perde 5 PI';
  assert exists (select 1 from pi_evento where incidente_id = k4 and tipo = 'conduta' and valor = -5), 'evento do PI';

  -- 4. Prazo: empate fica para o administrador (com aviso); um voto só decide
  k5 := pg_temp.abre(u[4], lob, u[2]);
  perform pg_temp.vota(u[7], k5, 'advertencia');
  perform pg_temp.vota(u[8], k5, 'incidente_corrida');
  update incidente set criada_em = now() - interval '49 hours' where id = k5;
  perform incidente_votacao_tick();
  assert (select estado = 'aberto' and votacao_impasse_em is not null from incidente where id = k5), 'empate no prazo fica aberto';
  assert (select count(*) from notificacao where usuario_id = u[11] and tipo = 'incidente_impasse') = 1, 'administrador avisado';
  perform incidente_votacao_tick();
  assert (select count(*) from notificacao where usuario_id = u[11] and tipo = 'incidente_impasse') = 1, 'aviso uma vez só';
  perform pg_temp.como(u[11]);
  perform decidir_incidente(k5, 'advertencia', 'Desempate do administrador.');
  assert (select estado = 'advertencia' and decisao_origem = 'administrador' and decidido_por = u[11] from incidente where id = k5),
    'administrador decide';

  k6 := pg_temp.abre(u[4], lob, u[3]);
  perform pg_temp.vota(u[7], k6, 'incidente_corrida');
  perform incidente_votacao_tick();
  assert (select estado from incidente where id = k6) = 'aberto', 'dentro do prazo, 1 voto não decide';
  update incidente set criada_em = now() - interval '49 hours' where id = k6;
  perform incidente_votacao_tick();
  assert (select estado = 'incidente_corrida' and resposta like '%improcedente por 1 a 0%' from incidente where id = k6),
    'no prazo, decide a maioria de quem votou';

  -- 5. Sem a votação: o comissário decide como antes
  update parametros set valor = 0 where chave = 'modulo_votacao_incidente';
  k6 := pg_temp.abre(u[5], lob, u[3]);
  perform pg_temp.como(u[7]);
  perform pg_temp.espera_erro(format($q$select votar_incidente(%L, 'advertencia', 'x')$q$, k6), 'não está ligada');
  perform decidir_incidente(k6, 'advertencia', 'Decisão de um comissário.');
  assert (select decisao_origem from incidente where id = k6) = 'comissario', 'comissário decide sem a votação';

  raise exception 'OK: votação passou (dados de teste desfeitos)';
end $$;
