-- Teste do print do resultado, da leitura por IA e da contestação (especificação, seção 20).
--
-- Uso: npx supabase db query --linked -f supabase/tests/print_contestacao.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: print passou".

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

-- Tenta gravar um print no Storage como o usuário p (regras de acesso de verdade).
create function pg_temp.grava(p uuid, p_nome text) returns boolean language plpgsql as $$
begin
  perform pg_temp.como(p);
  execute 'set local role authenticated';
  begin
    insert into storage.objects (bucket_id, name, owner_id) values ('prints-resultado', p_nome, p::text);
    execute 'reset role';
    return true;
  exception when others then
    execute 'reset role';
    return false;
  end;
end $$;

-- Arquivo gravado pelo usuário atual + registro do print. Devolve o id.
create function pg_temp.anexa(p_lobby uuid) returns uuid language plpgsql as $$
declare
  v_nome text := format('%s/%s.jpg', p_lobby, gen_random_uuid());
begin
  insert into storage.objects (bucket_id, name, owner_id) values ('prints-resultado', v_nome, auth.uid()::text);
  return anexar_print(p_lobby, v_nome);
end $$;

-- A trava de horário (seção 59) fica de fora deste teste: os lobbies dele são colados.
update parametros set valor = 0 where chave = 'modulo_agenda';

-- Desde 24/10 a cobrança está aberta (conta nova nasce no Plus e as cotas valem): o teste começa com
-- as duas desligadas e liga o que precisar.
update parametros set valor = 0 where chave in ('modulo_teste_plus', 'modulo_planos', 'modulo_avaliacao');

do $$
declare
  u      uuid[] := array[]::uuid[];
  lob    uuid;
  lobb   uuid;
  lobc   uuid;
  lobd   uuid;
  corr   uuid;
  p1     uuid;
  r      jsonb;
  k2     uuid;
  k3     uuid;
  linhas jsonb;
  conf   jsonb := '{"pneus_permitidos":["Corrida|Médio","Corrida|Macio"],"paradas":1,"pp_maximo":600}';
begin
  update parametros set valor = 1 where chave = 'modulo_pi';
  update parametros set valor = 1 where chave = 'modulo_leitura_print';

  -- u1 host; u2..u7 grid; u8 comissário; u9 administrador; u10 de fora
  for n in 1..10 loop
    u := u || gen_random_uuid();
    insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (u[n], format('print%s@racing-ignition.test', n),
            jsonb_build_object('aceite_termos', true, 'psn_id', format('PrintTeste_%s', n), 'nome_gt7', format('Print %s', n)),
            'authenticated', 'authenticated');
  end loop;
  update piloto set papel = 'supervisor' where id = u[8];
  update piloto set papel = 'administrador' where id = u[9];

  perform pg_temp.como(u[1]);
  lob  := criar_lobby('Print Teste', 'Spa', 'competitiva', 8, now() + interval '2 hours', 'Gr.3', p_configuracoes => conf);
  lobb := criar_lobby('Print Teste B', 'Monza', 'competitiva', 8, now() + interval '2 hours', 'Gr.3', p_configuracoes => conf);
  lobc := criar_lobby('Print Amistosa', 'Fuji', 'amistosa', 8, now() + interval '2 hours', null, null, false);
  for n in 2..7 loop
    perform pg_temp.como(u[n]);
    perform entrar_lobby(lob);
    perform entrar_lobby(lobb);
    perform entrar_lobby(lobc);
  end loop;

  -- ===== Envio do print =====
  assert not pg_temp.grava(u[1], format('%s/antes.jpg', lob)), 'antes do início, ninguém envia';
  perform pg_temp.como(u[1]);
  perform pg_temp.espera_erro(format('select anexar_print(%L, %L)', lob, lob || '/x.jpg'), 'depois do início');

  update lobby set horario_largada = now() - interval '2 hours', horario_original = now() - interval '2 hours'
  where id in (lob, lobb, lobc);

  assert not pg_temp.grava(u[2], format('%s/piloto.jpg', lob)), 'piloto do grid não envia';
  assert not pg_temp.grava(u[1], format('%s/x.jpg', gen_random_uuid())), 'host não envia em pasta de outro lobby';
  assert pg_temp.grava(u[1], format('%s/host.jpg', lob)), 'host envia depois do início';
  perform pg_temp.como(u[1]);
  perform pg_temp.espera_erro(format('select anexar_print(%L, %L)', lob, lobb || '/host.jpg'), 'Caminho do print inválido');
  perform pg_temp.espera_erro(format('select anexar_print(%L, %L)', lob, lob || '/nada.jpg'), 'não foi encontrado');
  perform pg_temp.como(u[2]);
  perform pg_temp.espera_erro(format('select anexar_print(%L, %L)', lob, lob || '/host.jpg'), 'Só o host');

  -- Amistosa não aceita print (seção 20.1), a não ser com print_amistosa = 1
  assert not pg_temp.grava(u[1], format('%s/amistosa.jpg', lobc)), 'amistosa: Storage recusa o print';
  perform pg_temp.como(u[1]);
  insert into storage.objects (bucket_id, name, owner_id) values ('prints-resultado', lobc || '/forcado.jpg', u[1]::text);
  perform pg_temp.espera_erro(format('select anexar_print(%L, %L)', lobc, lobc || '/forcado.jpg'), 'só para lobbies competitivos');
  perform pg_temp.espera_erro(format('select reservar_leitura_print(%L)', lobc), 'só para lobbies competitivos');
  update parametros set valor = 1 where chave = 'print_amistosa';
  assert pg_temp.grava(u[1], format('%s/amistosa.jpg', lobc)), 'print_amistosa = 1: amistosa aceita';
  update parametros set valor = 0 where chave = 'print_amistosa';

  perform pg_temp.como(u[1]);
  p1 := anexar_print(lob, lob || '/host.jpg');
  perform pg_temp.anexa(lob);
  perform pg_temp.anexa(lob);
  perform pg_temp.espera_erro(format('select pg_temp.anexa(%L)', lob), 'No máximo 3');
  assert pode_ver_prints(lob), 'host vê os prints';
  perform pg_temp.como(u[2]);
  assert not pode_ver_prints(lob), 'antes da publicação, piloto não vê';
  perform pg_temp.como(u[8]);
  assert pode_ver_prints(lob), 'comissário vê';

  perform pg_temp.como(u[1]);
  assert remover_print(p1) = lob || '/host.jpg', 'host remove antes de publicar';
  assert (select count(*) from print_resultado where lobby_id = lob) = 2, 'ficam 2 prints';

  -- ===== Leitura por IA =====
  perform pg_temp.espera_erro(format('select reservar_leitura_print(%L)', lob), 'ainda não está liberada');
  perform pg_temp.como(u[8]);
  assert leitura_print_liberada(), 'teste fechado: comissário pode';
  update parametros set valor = 2 where chave = 'modulo_leitura_print';
  perform pg_temp.como(u[2]);
  perform pg_temp.espera_erro(format('select reservar_leitura_print(%L)', lob), 'Só o host');
  perform pg_temp.como(u[1]);
  perform pg_temp.espera_erro(format('select reservar_leitura_print(%L)', lobb), 'Anexe o print antes');
  r := reservar_leitura_print(lob);
  assert jsonb_array_length(r -> 'prints') = 2, 'leitura devolve os 2 prints';
  assert (select imagens = 2 and ok is null from leitura_print where id = (r ->> 'leitura')::uuid), 'leitura registrada com 2 imagens';
  perform concluir_leitura_print((r ->> 'leitura')::uuid, true, '@cf/teste', null, '{"linhas":[]}');
  assert (select ok and resposta is not null from leitura_print where id = (r ->> 'leitura')::uuid), 'leitura concluída';
  perform reservar_leitura_print(lob);
  perform reservar_leitura_print(lob);
  perform pg_temp.espera_erro(format('select reservar_leitura_print(%L)', lob), 'Limite de 3 leituras');
  update parametros set valor = 10 where chave = 'leitura_print_por_lobby';
  update parametros set valor = (select sum(imagens) + 1 from leitura_print where em >= date_trunc('day', now(), 'UTC'))
  where chave = 'leitura_print_por_dia';
  perform pg_temp.espera_erro(format('select reservar_leitura_print(%L)', lob), 'limite de leituras de hoje');
  -- O administrador não entra nos limites (por corrida e do dia); para os outros continuam valendo.
  update parametros set valor = 3 where chave = 'leitura_print_por_lobby';
  update piloto set papel = 'administrador' where id = u[1];
  perform reservar_leitura_print(lob);
  assert (select count(*) from leitura_print where lobby_id = lob) = 4, 'administrador lê além dos limites, e a leitura fica registrada';
  update piloto set papel = 'piloto' where id = u[1];
  perform pg_temp.espera_erro(format('select reservar_leitura_print(%L)', lob), 'Limite de 3 leituras');
  update parametros set valor = 10 where chave = 'leitura_print_por_lobby';
  update parametros set valor = 100 where chave = 'leitura_print_por_dia';
  update parametros set valor = 0 where chave = 'modulo_pi';
  perform pg_temp.espera_erro(format('select reservar_leitura_print(%L)', lob), 'ainda não está liberada');
  update parametros set valor = 1 where chave = 'modulo_pi';

  -- ===== Publicação exige print (competitiva, host) =====
  linhas := jsonb_build_array(
    jsonb_build_object('piloto_id', u[1], 'nome', 'PrintTeste_1', 'posicao', 1),
    jsonb_build_object('piloto_id', u[2], 'nome', 'PrintTeste_2', 'posicao', 2),
    jsonb_build_object('piloto_id', u[3], 'nome', 'PrintTeste_3', 'posicao', 3),
    jsonb_build_object('piloto_id', u[4], 'nome', 'PrintTeste_4', 'posicao', 4),
    jsonb_build_object('piloto_id', u[5], 'nome', 'PrintTeste_5', 'posicao', 5),
    jsonb_build_object('piloto_id', u[6], 'nome', 'PrintTeste_6', 'posicao', 6, 'status', 'DNF'),
    jsonb_build_object('piloto_id', u[7], 'nome', 'PrintTeste_7', 'posicao', 7));
  perform pg_temp.espera_erro(format('select publicar_resultado(%L, %L)', lobb, linhas), 'Anexe o print');
  perform pg_temp.como(u[8]);
  perform publicar_resultado(lobb, linhas);
  assert exists (select 1 from corrida where lobby_id = lobb), 'comissário publica competitiva sem print';
  perform pg_temp.como(u[1]);
  perform publicar_resultado(lobc, linhas);
  assert exists (select 1 from corrida where lobby_id = lobc), 'amistosa publica sem print';
  corr := publicar_resultado(lob, linhas);

  -- Nomes do print que não estavam no lobby ficam registrados, fora do resultado
  perform registrar_fora_do_lobby(lob, array['  Intruso   GT ', 'Intruso GT', '', 'Outro']);
  assert (select fora_do_lobby = array['Intruso GT', 'Outro'] from corrida where id = corr), 'fora do lobby: limpo e sem repetição';
  assert not exists (select 1 from resultado_corrida where corrida_id = corr and nome_informado like 'Intruso%'), 'fora do resultado';
  perform pg_temp.espera_erro(format('select registrar_fora_do_lobby(%L, %L)', lobd, '{X}'), 'Lobby não encontrado');
  perform pg_temp.espera_erro(format('select registrar_fora_do_lobby(%L, %L)', lob, array[repeat('a', 41)]), 'mais de 40');
  perform pg_temp.como(u[2]);
  perform pg_temp.espera_erro(format('select registrar_fora_do_lobby(%L, %L)', lob, '{X}'), 'Só o host');
  perform pg_temp.como(u[8]);
  perform registrar_fora_do_lobby(lob, '{}');
  assert (select fora_do_lobby = '{}' from corrida where id = corr), 'comissário limpa a lista';
  perform pg_temp.como(u[1]);

  -- Depois da publicação o print é prova
  perform pg_temp.espera_erro(
    format('select remover_print(%L)', (select id from print_resultado where lobby_id = lob limit 1)), 'é a prova');
  perform pg_temp.como(u[2]);
  assert pode_ver_prints(lob), 'piloto do resultado vê';
  perform pg_temp.como(u[10]);
  assert not pode_ver_prints(lob), 'quem não correu não vê';

  -- ===== Contestação =====
  perform pg_temp.espera_erro(format('select contestar_resultado(%L, %L, %L)', lob, 'ordem', 'x'), 'Só quem está no resultado');
  perform pg_temp.como(u[1]);
  perform pg_temp.espera_erro(format('select contestar_resultado(%L, %L, %L)', lob, 'ordem', 'x'), 'O host não contesta');
  perform pg_temp.como(u[2]);
  perform pg_temp.espera_erro(format('select contestar_resultado(%L, %L, %L)', lobc, 'ordem', 'x'), 'Só corridas competitivas');
  perform pg_temp.espera_erro(format('select contestar_resultado(%L, %L, %L)', lob, 'ordem', '   '), 'Explique o motivo');
  perform pg_temp.espera_erro(format('select contestar_resultado(%L, %L, %L)', lob, 'ordem', repeat('a', 281)), 'no máximo 280');
  k2 := contestar_resultado(lob, 'ordem', '  Passei   o PrintTeste_1 na última volta ');
  assert (select motivo from contestacao where id = k2) = 'Passei o PrintTeste_1 na última volta', 'motivo normalizado';
  perform pg_temp.espera_erro(format('select contestar_resultado(%L, %L, %L)', lob, 'status', 'outra'), 'já tem uma contestação aberta');
  assert (select count(*) from notificacao where tipo = 'contestacao_nova' and lobby_id = lob and usuario_id in (u[8], u[9])) = 2,
    'comissário e administrador avisados';
  update corrida set publicado_em = now() - interval '49 hours' where lobby_id = lobb;
  perform pg_temp.espera_erro(format('select contestar_resultado(%L, %L, %L)', lobb, 'ordem', 'x'), 'prazo para contestar');

  -- Quem vê a contestação
  perform pg_temp.como(u[3]);
  execute 'set local role authenticated';
  assert (select count(*) from contestacao where id = k2) = 0, 'outro piloto não vê a contestação';
  execute 'reset role';
  perform pg_temp.como(u[1]);
  execute 'set local role authenticated';
  assert (select count(*) from contestacao where id = k2) = 1, 'host vê a contestação';
  execute 'reset role';

  -- ===== Decisão =====
  perform pg_temp.como(u[2]);
  perform pg_temp.espera_erro(format('select decidir_contestacao(%L, %L, %L)', k2, 'mantida', 'ok'), 'Só um comissário');
  update piloto set papel = 'supervisor' where id = u[7];
  perform pg_temp.como(u[7]);
  perform pg_temp.espera_erro(format('select decidir_contestacao(%L, %L, %L)', k2, 'mantida', 'ok'), 'Você correu');
  perform pg_temp.como(u[8]);
  perform pg_temp.espera_erro(format('select decidir_contestacao(%L, %L, %L)', k2, 'mantida', ' '), 'Escreva a resposta');
  perform decidir_contestacao(k2, 'mantida', 'O print mostra o PrintTeste_1 à frente.');
  assert (select estado = 'mantida' and decidida_por = u[8] from contestacao where id = k2), 'mantida';
  assert (select count(*) from notificacao where tipo = 'contestacao_decidida' and lobby_id = lob and usuario_id in (u[1], u[2])) = 2,
    'quem contestou e o host avisados';
  -- Seção 20.4f: os outros comissários ficam sabendo que o caso foi resolvido; quem decidiu, não.
  assert exists (select 1 from notificacao where tipo = 'contestacao_resolvida' and lobby_id = lob and usuario_id = u[7]
                 and texto like '%resultado mantido%' and url = '/comissario'), 'outro comissário avisado';
  assert not exists (select 1 from notificacao where tipo = 'contestacao_resolvida' and usuario_id = u[8]), 'quem decidiu não é avisado';
  perform pg_temp.espera_erro(format('select decidir_contestacao(%L, %L, %L)', k2, 'corrigida', 'x'), 'já foi decidida');

  -- Nova contestação depois da decisão, e outra de u3; corrigir fecha as duas
  perform pg_temp.como(u[2]);
  k2 := contestar_resultado(lob, 'status', 'Eu terminei, não foi DNF do PrintTeste_6');
  perform pg_temp.como(u[3]);
  k3 := contestar_resultado(lob, 'ordem', 'Ordem errada');
  perform pg_temp.como(u[8]);
  perform pg_temp.espera_erro(format('select decidir_contestacao(%L, %L, %L)', k2, 'corrigida', 'x'), 'Publique a correção');
  perform pg_temp.como(u[1]);
  perform publicar_resultado(lob, jsonb_set(linhas, '{5,status}', '"FIN"'));
  perform pg_temp.como(u[8]);
  perform decidir_contestacao(k2, 'corrigida', 'Corrigido: PrintTeste_6 terminou.');
  assert (select count(*) from contestacao where id in (k2, k3) and estado = 'corrigida') = 2, 'correção fecha todas as abertas';
  assert exists (select 1 from notificacao where tipo = 'contestacao_decidida' and usuario_id = u[3] and texto like '%resultado corrigido%'),
    'u3 avisado da correção';
  assert exists (select 1 from notificacao where tipo = 'contestacao_resolvida' and usuario_id = u[7]
                 and texto like '2 contestações do resultado%resultado corrigido%'), 'comissário avisado das duas corrigidas';

  -- ===== Guarda de 30 dias =====
  perform pg_temp.como(u[2]);
  k2 := contestar_resultado(lob, 'outro', 'Mais uma');
  update corrida set publicado_em = now() - interval '31 days' where id = corr;
  assert not exists (select 1 from prints_vencidos() v join print_resultado p on p.id = v.id where p.lobby_id = lob),
    'contestação aberta segura o print';
  update contestacao set estado = 'mantida', resposta = 'x', decidida_em = now() where id = k2;
  assert (select count(*) from prints_vencidos() v join print_resultado p on p.id = v.id where p.lobby_id = lob) = 2,
    'depois de 30 dias, os 2 prints vencem';
  perform prints_marcar_apagados(array(select v.id from prints_vencidos() v join print_resultado p on p.id = v.id where p.lobby_id = lob));
  assert (select count(*) from print_resultado where lobby_id = lob and apagado_em is null) = 0, 'prints marcados como apagados';
  assert not exists (select 1 from leitura_print where lobby_id = lob and resposta is not null), 'respostas da IA apagadas';
  perform pg_temp.como(u[1]);
  perform pg_temp.espera_erro(format('select publicar_resultado(%L, %L)', lob, linhas), 'Anexe o print');

  -- ===== Módulo PI desligado: competitiva de teste do administrador, sem PI =====
  update parametros set valor = 0 where chave = 'modulo_pi';
  perform pg_temp.como(u[1]);
  perform pg_temp.espera_erro(format('select criar_lobby(%L, %L, %L, 8, now() + interval %L, %L, p_configuracoes => %L)',
    'Sem PI', 'Spa', 'competitiva', '2 hours', 'Gr.3', conf), 'só há lobbies amistosos');
  perform pg_temp.como(u[9]);
  lobd := criar_lobby('Teste Admin', 'Spa', 'competitiva', 8, now() + interval '2 hours', 'Gr.3', p_configuracoes => conf);
  for n in 2..7 loop
    perform pg_temp.como(u[n]);
    perform entrar_lobby(lobd);
  end loop;
  update lobby set horario_largada = now() - interval '1 hour', horario_original = now() - interval '1 hour' where id = lobd;
  perform pg_temp.como(u[9]);
  perform publicar_resultado(lobd, jsonb_set(linhas, '{0,piloto_id}', to_jsonb(u[9])));
  assert (select modo_pi = 'nenhum' and pi_processado_em is not null from corrida where lobby_id = lobd),
    'sem o módulo, a competitiva do administrador não entra na fila do PI';
  assert (select count(*) from resultado_corrida r join corrida c on c.id = r.corrida_id where c.lobby_id = lobd) = 7,
    'resultado gravado';
  perform pg_temp.como(u[2]);
  perform contestar_resultado(lobd, 'ordem', 'Teste sem PI');
  assert exists (select 1 from contestacao k join corrida c on c.id = k.corrida_id where c.lobby_id = lobd),
    'contestação funciona na competitiva de teste';
  update parametros set valor = 1 where chave = 'modulo_pi';

  raise exception 'OK: print passou (dados de teste desfeitos)';
end $$;
