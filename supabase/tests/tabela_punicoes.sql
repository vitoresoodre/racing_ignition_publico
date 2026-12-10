-- Teste da tabela padrão de punições no incidente (especificação, seção 26.14, etapa 2).
--
-- Uso: npx supabase db query --linked -f supabase/tests/tabela_punicoes.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: tabela de punições passou".
-- Os comissários e administradores reais viram pilotos durante o teste.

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

create function pg_temp.abre(p uuid, p_lobby uuid, p_apontado uuid) returns uuid language plpgsql as $$
declare
  v_nome text := format('%s/%s/%s.mp4', p_lobby, p, gen_random_uuid());
begin
  perform pg_temp.como(p);
  insert into storage.objects (bucket_id, name, owner_id) values ('incidentes', v_nome, p::text);
  return abrir_incidente(p_lobby, p_apontado, 'empurrao', 'Lance de teste', v_nome);
end $$;

-- Decide como o comissário u8, pela tabela.
create function pg_temp.decide(c uuid, k uuid, nivel text, devolveu boolean default false, ajuste integer default 0,
                               motivo text default null) returns void language plpgsql as $$
begin
  perform pg_temp.como(c);
  perform decidir_incidente(k, null, 'Resposta de teste.', null, null, nivel, devolveu, ajuste, motivo);
end $$;

update parametros set valor = 0 where chave in ('modulo_agenda', 'modulo_teste_plus', 'modulo_planos', 'modulo_avaliacao',
                                                 'modulo_votacao_incidente');
update parametros set valor = 1 where chave in ('modulo_pi', 'modulo_incidente', 'modulo_tabela_punicoes');
update piloto set papel = 'piloto' where papel in ('supervisor', 'administrador');

do $$
declare
  u    uuid[] := array[]::uuid[];
  lob  uuid;
  corr uuid;
  k    uuid;
  ka   uuid;
  j    jsonb;
  conf jsonb := '{"pneus_permitidos":["Corrida|Médio"],"paradas":1}';
begin
  -- u1 host; u2..u7 grid; u8 e u10 comissários; u9 administrador
  for n in 1..10 loop
    u := u || gen_random_uuid();
    insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (u[n], format('tabela%s@racing-ignition.test', n),
            jsonb_build_object('aceite_termos', true, 'psn_id', format('TabelaTeste_%s', n), 'nome_gt7', format('Tabela %s', n)),
            'authenticated', 'authenticated');
  end loop;
  update piloto set papel = 'supervisor' where id in (u[8], u[10]);
  update piloto set papel = 'administrador' where id = u[9];

  perform pg_temp.como(u[1]);
  lob := criar_lobby('Tabela Teste', 'Spa', 'competitiva', 10, now() + interval '2 hours', 'Gr.3', p_configuracoes => conf);
  for n in 2..7 loop
    perform pg_temp.como(u[n]);
    perform entrar_lobby(lob);
  end loop;
  update lobby set horario_largada = now() - interval '2 hours', horario_original = now() - interval '2 hours' where id = lob;

  -- Antes do resultado: nível que mexe no resultado espera; a advertência não.
  k := pg_temp.abre(u[2], lob, u[3]);
  perform pg_temp.como(u[8]);
  perform pg_temp.espera_erro(format($q$select previa_punicao(%L, '3')$q$, k), 'Aguarde o resultado');
  assert previa_punicao(k, '1') ->> 'decisao' = 'advertencia', 'nível 1 sem resultado: advertência';

  perform pg_temp.como(u[8]);
  corr := publicar_resultado(lob, (
    select jsonb_agg(jsonb_build_object('piloto_id', u[p], 'nome', format('TabelaTeste_%s', p), 'posicao', p) order by p)
    from generate_series(1, 7) p));
  assert (select tipo_final = 'competitiva' and modo_pi = 'completo' from corrida where id = corr), 'competitiva com PI';

  -- Decisão livre: o comissário não pode; precisa do nível.
  perform pg_temp.espera_erro(format($q$select decidir_incidente(%L, 'advertencia', 'x')$q$, k), 'nível da tabela');
  perform pg_temp.espera_erro(format($q$select previa_punicao(%L, '7')$q$, k), 'nível da tabela');
  perform pg_temp.como(u[2]);
  perform pg_temp.espera_erro(format($q$select previa_punicao(%L, '3')$q$, k), 'Só os comissários');

  -- a) Nível 3 com PI: −5 PI
  perform pg_temp.decide(u[8], k, '3');
  assert (select estado = 'penalidade' and pontos_pi = 5 and nivel = '3' and nivel_final = 3
                 and explicacao like 'Nível 3 (médio) → nível 3: perde 5%' and resposta like '%Tabela padrão: Nível 3%'
          from incidente where id = k), 'nível 3: perde 5 PI';

  -- b) Reincidência: 2º procedente contra u3 sobe um nível (1 → 2: perde 2 posições)
  k := pg_temp.abre(u[4], lob, u[3]);
  perform pg_temp.decide(u[8], k, '1');
  assert (select estado = 'penalidade' and posicoes = 2 and nivel_final = 2 and explicacao like '%reincidência (2º lance%'
          from incidente where id = k), 'reincidência: +1';
  assert (select posicao from resultado_corrida where corrida_id = corr and piloto_id = u[3]) = 5, 'u3 desceu 2';

  -- c) 3º procedente: DSQ
  k := pg_temp.abre(u[5], lob, u[3]);
  perform pg_temp.decide(u[8], k, '1');
  assert (select estado = 'dsq' and explicacao like '%reincidência (3º lance%DSQ%' from incidente where id = k), '3º: DSQ';

  -- d) Devolveu a posição: desce um nível (4 → 3)
  k := pg_temp.abre(u[2], lob, u[5]);
  perform pg_temp.decide(u[8], k, '4', true);
  assert (select pontos_pi = 5 and devolveu and nivel_final = 3 and explicacao like '%devolveu a posição: −1%'
          from incidente where id = k), 'devolveu: −1';

  -- e) Ajuste: precisa do motivo; com ele, sobe um nível (2 → 3)
  k := pg_temp.abre(u[4], lob, u[6]);
  perform pg_temp.espera_erro(format($q$select pg_temp.decide(%L, %L, '2', false, 1)$q$, u[8], k), 'motivo do ajuste');
  perform pg_temp.espera_erro(format($q$select pg_temp.decide(%L, %L, '2', false, 2, 'x')$q$, u[8], k), 'um nível');
  perform pg_temp.decide(u[8], k, '2', false, 1, 'Lance perigoso na largada.');
  assert (select pontos_pi = 5 and ajuste = 1 and resposta like '%Ajuste de nível: Lance perigoso na largada.%'
          from incidente where id = k), 'ajuste +1 com motivo';

  -- f) Nível 0: improcedente, sem ajuste, não conta como reincidência
  k := pg_temp.abre(u[5], lob, u[6]);
  perform pg_temp.espera_erro(format($q$select pg_temp.decide(%L, %L, '0', false, 1, 'x')$q$, u[8], k), 'lances de pista');
  perform pg_temp.decide(u[8], k, '0');
  assert (select estado = 'incidente_corrida' and nivel = '0' from incidente where id = k), 'nível 0: improcedente';

  -- i) Perder posições sendo o último dos que terminaram: fica a advertência
  k := pg_temp.abre(u[6], lob, u[7]);
  perform pg_temp.decide(u[8], k, '2');
  assert (select estado = 'advertencia' and explicacao like '%último dos que terminaram%' from incidente where id = k),
    'último: advertência';

  -- g) Conduta grave: advertência e suspensão de 7 dias
  k := pg_temp.abre(u[6], lob, u[7]);
  perform pg_temp.decide(u[8], k, 'conduta_grave');
  assert (select estado = 'advertencia' and nivel = 'conduta_grave' from incidente where id = k), 'conduta grave: advertência';
  assert exists (select 1 from suspensao where piloto_id = u[7] and not automatica and fim > now() + interval '6 days'
                 and motivo like 'Conduta grave%'), 'conduta grave: suspensão de 7 dias';

  -- j) Corrida sem PI (como a etapa de campeonato): nível 3 vira 2 posições
  update corrida set modo_pi = 'so_dns' where id = corr;
  k := pg_temp.abre(u[7], lob, u[4]);
  perform pg_temp.decide(u[8], k, '3');
  assert (select posicoes = 2 and pontos_pi is null and explicacao like '%corrida sem PI%' from incidente where id = k),
    'sem PI: posições';
  update corrida set modo_pi = 'completo' where id = corr;

  -- k) Votação: cada voto com o nível; o voto sem nível é recusado
  update parametros set valor = 1 where chave = 'modulo_votacao_incidente';
  ka := pg_temp.abre(u[7], lob, u[2]);
  perform pg_temp.como(u[8]);
  perform pg_temp.espera_erro(format($q$select votar_incidente(%L, 'advertencia', 'x')$q$, ka), 'nível da tabela');
  assert votar_incidente(ka, null, 'Empurrou na T1.', p_nivel => '3') is null, 'um voto não decide';
  j := incidente_votacao(ka);
  assert j -> 'lista' -> 0 ->> 'nivel' = '3' and j -> 'lista' -> 0 ->> 'explicacao' like 'Nível 3%', 'o voto mostra o nível';
  perform pg_temp.como(u[10]);
  assert votar_incidente(ka, null, 'Concordo, médio.', p_nivel => '3') = 'penalidade', 'dois votos decidem';
  assert (select pontos_pi = 5 and nivel = '3' and decisao_origem = 'votacao' and resposta like '%Tabela padrão: Nível 3%'
          from incidente where id = ka), 'votação aplica a tabela';

  -- O administrador ainda decide livre.
  ka := pg_temp.abre(u[3], lob, u[2]);
  perform pg_temp.como(u[9]);
  perform decidir_incidente(ka, 'advertencia', 'Decisão livre do administrador.');
  assert (select estado = 'advertencia' and nivel is null from incidente where id = ka), 'administrador decide livre';

  raise exception 'OK: tabela de punições passou (dados de teste desfeitos)';
end $$;
