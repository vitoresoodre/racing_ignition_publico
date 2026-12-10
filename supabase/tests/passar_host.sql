-- Eventos automáticos fora durante o teste (ex.: VICE CITY BABY pega Daytona); desfeito no fim.
update evento set encerrado_em = now() where inclui_ate is not null and encerrado_em is null;

-- Teste do passar host (especificação, seção 44).
--
-- Uso: npx supabase db query --linked -f supabase/tests/passar_host.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: passar host passou".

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

-- A trava de horário (seção 59) fica de fora deste teste: os lobbies dele são colados.
update parametros set valor = 0 where chave = 'modulo_agenda';

-- Desde 24/10 a cobrança está aberta (conta nova nasce no Plus e as cotas valem): o teste começa com
-- as duas desligadas e liga o que precisar.
update parametros set valor = 0 where chave in ('modulo_teste_plus', 'modulo_planos', 'modulo_avaliacao');

do $$
declare
  u    uuid[] := array[]::uuid[];
  conf jsonb := '{"pneus_permitidos":["Corrida|Médio"],"paradas":1,"pp_maximo":600}';
  lob  uuid;
  lob2 uuid;
  perto uuid;
begin
  update parametros set valor = 0 where chave = 'modulo_planos';
  -- O roteiro abaixo troca o host duas vezes: roda com o limite em 2; o limite de 1 (o que vale) é conferido no fim.
  update parametros set valor = 2 where chave = 'passar_host_max';

  -- u1 host; u2..u4 grid; u5 de fora; u6 administrador
  for n in 1..6 loop
    u := u || gen_random_uuid();
    insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (u[n], format('passarhost%s@racing-ignition.test', n),
            jsonb_build_object('aceite_termos', true, 'psn_id', format('HostTeste_%s', n), 'nome_gt7', format('Host %s', n)),
            'authenticated', 'authenticated');
  end loop;
  update piloto set papel = 'administrador' where id = u[6];

  perform pg_temp.como(u[1]);
  lob := criar_lobby('Passar host', 'Daytona', 'competitiva', 8, now() + interval '3 hours', 'Gr.3', p_configuracoes => conf);
  for n in 2..4 loop
    perform pg_temp.como(u[n]);
    perform entrar_lobby(lob);
  end loop;

  -- Módulo fechado: só o administrador
  update parametros set valor = 0 where chave = 'modulo_passar_host';
  perform pg_temp.como(u[1]);
  assert not pode_passar_host(), 'módulo fechado: host não passa';
  perform pg_temp.deve_falhar(format('select passar_host(%L, %L)', lob, u[2]), 'ainda não está liberado');
  update parametros set valor = 1 where chave = 'modulo_passar_host';
  assert pode_passar_host(), 'módulo aberto';

  -- Quem pode convidar e quem pode ser convidado
  perform pg_temp.como(u[2]);
  perform pg_temp.deve_falhar(format('select passar_host(%L, %L)', lob, u[3]), 'Só o host');
  perform pg_temp.como(u[1]);
  perform pg_temp.deve_falhar(format('select passar_host(%L, %L)', lob, u[1]), 'já é o host');
  perform pg_temp.deve_falhar(format('select passar_host(%L, %L)', lob, u[5]), 'está no grid');

  -- Convite, um por vez; cancelar e recusar
  perform passar_host(lob, u[2]);
  assert exists (select 1 from notificacao where usuario_id = u[2] and tipo = 'host_convite' and lobby_id = lob
                 and texto like '%HostTeste_1 quer passar o host%'), 'convidado avisado';
  assert (select host_id from lobby where id = lob) = u[1], 'convite não troca o host';
  perform pg_temp.deve_falhar(format('select passar_host(%L, %L)', lob, u[3]), 'aguardando resposta');
  perform pg_temp.como(u[3]);
  perform pg_temp.deve_falhar(format('select responder_passar_host(%L, true)', lob), 'Não há convite para você');
  perform pg_temp.deve_falhar(format('select cancelar_passar_host(%L)', lob), 'Só o host');
  perform pg_temp.como(u[1]);
  perform cancelar_passar_host(lob);
  assert (select estado from lobby_host_convite where lobby_id = lob and para_id = u[2]) = 'cancelado', 'convite cancelado';
  perform pg_temp.como(u[2]);
  perform pg_temp.deve_falhar(format('select responder_passar_host(%L, true)', lob), 'Não há convite para você');

  perform pg_temp.como(u[1]);
  perform passar_host(lob, u[3]);
  perform pg_temp.como(u[3]);
  perform responder_passar_host(lob, false);
  assert (select host_id from lobby where id = lob) = u[1], 'recusa mantém o host';
  assert exists (select 1 from notificacao where usuario_id = u[1] and tipo = 'host_convite' and texto like '%HostTeste_3 recusou%'), 'host avisado da recusa';

  -- Aceite sem código de sala no lobby e longe da largada: troca direto
  perform pg_temp.como(u[1]);
  perform passar_host(lob, u[2]);
  perform pg_temp.como(u[2]);
  perform responder_passar_host(lob, true);
  assert (select host_id from lobby where id = lob) = u[2], 'u2 virou o host';
  assert (select criado_por from lobby where id = lob) = u[1], 'quem criou fica guardado';
  assert (select presenca_confirmada_em is not null from inscricao where lobby_id = lob and piloto_id = u[2]), 'novo host confirmado';
  assert (select situacao from inscricao where lobby_id = lob and piloto_id = u[1]) = 'grid', 'antigo host continua no grid';
  assert exists (select 1 from notificacao where usuario_id = u[3] and tipo = 'lobby_host_trocado' and texto like '%o host agora é HostTeste_2%'), 'grid avisado';
  assert not exists (select 1 from notificacao where usuario_id = u[2] and tipo = 'lobby_host_trocado'), 'o novo host não recebe o aviso';

  -- O novo host manda no lobby; o antigo não, e agora pode sair
  perform pg_temp.como(u[1]);
  perform pg_temp.deve_falhar(format('select definir_codigo_sala(%L, %L)', lob, '999999'), 'Só o host');
  perform pg_temp.deve_falhar(format('select passar_host(%L, %L)', lob, u[3]), 'Só o host');
  perform pg_temp.como(u[2]);
  perform definir_codigo_sala(lob, '123456');
  perform pg_temp.deve_falhar(format('select sair_lobby(%L)', lob), 'O host não pode sair');

  -- Lobby com código: o novo host precisa informar o dele; o antigo código some
  perform passar_host(lob, u[3]);
  perform pg_temp.como(u[3]);
  perform pg_temp.deve_falhar(format('select responder_passar_host(%L, true)', lob), 'Informe o código da sua sala');
  perform responder_passar_host(lob, true, '654321');
  assert (select host_id from lobby where id = lob) = u[3], 'u3 virou o host';
  assert (select criado_por from lobby where id = lob) = u[1], 'quem criou não muda na segunda troca';
  assert (select codigo from lobby_codigo where lobby_id = lob) = '654321', 'código da sala do novo host';
  assert exists (select 1 from notificacao where usuario_id = u[4] and tipo = 'lobby_host_trocado' and texto like '%A sala mudou%'), 'aviso de sala nova';
  perform pg_temp.como(u[1]);
  perform sair_lobby(lob);
  assert (select situacao from inscricao where lobby_id = lob and piloto_id = u[1]) = 'saiu', 'antigo host pode sair';

  -- Limite de trocas por lobby (2); o administrador também respeita
  perform pg_temp.como(u[3]);
  perform pg_temp.deve_falhar(format('select passar_host(%L, %L)', lob, u[4]), 'já foi trocado 2 vezes');
  perform pg_temp.como(u[6]);
  perform pg_temp.deve_falhar(format('select passar_host(%L, %L)', lob, u[4]), 'já foi trocado 2 vezes');
  assert (select count(*) from lobby_host_convite where lobby_id = lob) = 4, 'histórico: 4 convites';
  assert (select count(*) from lobby_host_convite where lobby_id = lob and estado = 'aceito') = 2, 'histórico: 2 aceitos';

  -- O administrador passa o host de qualquer lobby, mesmo com o módulo fechado
  update parametros set valor = 0 where chave = 'modulo_passar_host';
  perform pg_temp.como(u[1]);
  lob2 := criar_lobby('Passar host 2', 'Daytona', 'amistosa', 8, now() + interval '3 hours');
  perform pg_temp.como(u[4]);
  perform entrar_lobby(lob2);
  perform pg_temp.como(u[6]);
  perform passar_host(lob2, u[4]);
  perform pg_temp.como(u[4]);
  perform responder_passar_host(lob2, true);
  assert (select host_id from lobby where id = lob2) = u[4], 'administrador passou o host de outro';

  -- Uma vez só por lobby (o limite que vale): nem o novo host nem o administrador passam de novo
  update parametros set valor = 1 where chave = 'passar_host_max';
  update parametros set valor = 1 where chave = 'modulo_passar_host';
  perform pg_temp.como(u[4]);
  perform pg_temp.deve_falhar(format('select passar_host(%L, %L)', lob2, u[1]), 'já foi passado uma vez');
  perform pg_temp.como(u[6]);
  perform pg_temp.deve_falhar(format('select passar_host(%L, %L)', lob2, u[1]), 'já foi passado uma vez');
  update parametros set valor = 2 where chave = 'passar_host_max';
  update parametros set valor = 1 where chave = 'modulo_passar_host';

  -- Com a confirmação já aberta (30 min antes), o código é obrigatório mesmo sem código antigo
  perform pg_temp.como(u[1]);
  perto := criar_lobby('Passar host perto', 'Daytona', 'amistosa', 8, now() + interval '3 hours');
  perform pg_temp.como(u[2]);
  perform entrar_lobby(perto);
  perform pg_temp.como(u[1]);
  perform passar_host(perto, u[2]);
  update lobby set horario_largada = now() + interval '10 minutes', horario_original = now() + interval '10 minutes' where id = perto;
  perform pg_temp.como(u[2]);
  perform pg_temp.deve_falhar(format('select responder_passar_host(%L, true)', perto), 'Informe o código da sua sala');
  -- Depois da largada o convite vence
  update lobby set horario_largada = now() - interval '1 minute', horario_original = now() - interval '1 minute' where id = perto;
  perform pg_temp.deve_falhar(format('select responder_passar_host(%L, true, %L)', perto, '111222'), 'já começou');
  perform pg_temp.como(u[1]);
  perform pg_temp.deve_falhar(format('select passar_host(%L, %L)', perto, u[2]), 'já está fechado');

  -- Cota do plano: passar o host não libera a cota de quem criou
  update parametros set valor = 1 where chave = 'modulo_planos';
  -- u1 fica no plano Piloto. Desde 23/10 o Piloto não cria competitiva pública (cota 0); aqui a cota
  -- volta a 1 só no teste, para conferir que a passada adiante ainda conta para quem criou.
  insert into parametros (chave, valor, descricao) values ('lobby_competitiva_dia_piloto', 1, 'só no teste')
  on conflict (chave) do update set valor = 1;
  assert (select count(*) from lobby where coalesce(criado_por, host_id) = u[1] and tipo = 'competitiva' and paddock_id is null) = 1,
    'a competitiva passada adiante ainda conta para quem criou';
  perform pg_temp.como(u[1]);
  perform pg_temp.deve_falhar(
    format($q$select criar_lobby('Cota', 'Daytona', 'competitiva', 8, now() + interval '5 hours', 'Gr.3', p_configuracoes => %L)$q$, conf),
    'por dia');

  raise exception 'OK: passar host passou (dados de teste desfeitos)';
end $$;
