-- Teste de ponta a ponta do Paddock (especificação, seção 18).
--
-- Uso: npx supabase db query --linked -f supabase/tests/paddock.sql
--
-- Como o fluxo_completo.sql: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: paddock passou".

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

-- Conta as linhas que o usuário p enxerga (RLS de verdade, como o site).
create function pg_temp.ve(p uuid, p_sql text) returns bigint language plpgsql as $$
declare
  n bigint;
begin
  perform pg_temp.como(p);
  execute 'set local role authenticated';
  execute format('select count(*) from (%s) x', p_sql) into n;
  execute 'reset role';
  return n;
end $$;

-- Avisos de um tipo recebidos por p.
create function pg_temp.avisos(p uuid, p_tipo text) returns bigint language sql as $$
  select count(*) from notificacao where usuario_id = p and tipo = p_tipo
$$;

-- Personalizar com os textos fixos do teste, variando só o visual.
create function pg_temp.personalizar(p_pad uuid, p_cor text, p_links jsonb)
returns void language sql as $$
  select personalizar_paddock(p_pad, 'Teste Paddock', 'TP', 'Grupo de teste', 'pedidos', 'Ser inscrito no canal',
                              'noite', 70, p_cor, p_links)
$$;

-- A trava de horário (seção 59) fica de fora deste teste: os lobbies dele são colados.
update parametros set valor = 0 where chave = 'modulo_agenda';

-- A fase de avaliação do novato (seção 68.4) fica de fora deste teste.
update parametros set valor = 0 where chave = 'modulo_avaliacao';

do $$
declare
  u    uuid[] := array[]::uuid[];
  pad  uuid; pad2 uuid;
  lob  uuid; lob2 uuid; lobA uuid; lobB uuid; lobC uuid; lobP uuid;
  conv uuid;
  ped  uuid;
  tok  text; tok2 text;
  corr uuid;
  r    record;
begin
  update parametros set valor = 0 where chave = 'modulo_pi';
  update parametros set valor = 0 where chave = 'modulo_paddock';

  -- u1 líder, u2 moderador, u3 membro, u4 e u6 de fora, u5 convidado, u7 administrador
  for i in 1..7 loop
    u := u || gen_random_uuid();
    insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (u[i], format('pdk%s@racing-ignition.test', i),
            jsonb_build_object('aceite_termos', true, 'psn_id', format('PdkTeste_%s', i), 'nome_gt7', format('Pdk %s', i)),
            'authenticated', 'authenticated');
  end loop;
  update piloto set papel = 'administrador' where id = u[7];

  -- ===== Papel de líder e liberação =====
  perform pg_temp.como(u[4]);
  perform pg_temp.espera_erro(format('select definir_lider_paddock(%L, true)', u[1]), 'Só o administrador');
  perform pg_temp.como(u[7]);
  perform definir_lider_paddock(u[1], true);

  perform pg_temp.como(u[1]);
  perform pg_temp.espera_erro($q$select criar_paddock('Teste Paddock', 'TP')$q$, 'não está liberado');
  update parametros set valor = 1 where chave = 'modulo_paddock';
  perform pg_temp.como(u[4]);
  perform pg_temp.espera_erro($q$select criar_paddock('Sem Papel', 'SP')$q$, 'não está liberado');

  -- ===== Criação =====
  perform pg_temp.como(u[1]);
  perform pg_temp.espera_erro($q$select criar_paddock('Te', 'TP')$q$, '3 a 30');
  perform pg_temp.espera_erro($q$select criar_paddock('Teste Paddock', 'T')$q$, '2 a 4');
  pad := criar_paddock('  Teste   Paddock ', 'tp', 'Grupo de teste', 'convite', null);
  assert (select nome = 'Teste Paddock' and sigla = 'TP' and lider_id = u[1] from paddock where id = pad),
    'nome normalizado e sigla em maiúsculas';
  assert (select papel from paddock_membro where paddock_id = pad and piloto_id = u[1]) = 'lider', 'líder é o primeiro membro';
  perform pg_temp.espera_erro($q$select criar_paddock('Outro Paddock', 'OP')$q$, 'número máximo');
  perform pg_temp.como(u[7]);
  perform pg_temp.espera_erro($q$select criar_paddock('teste paddock', 'XX')$q$, 'com esse nome');
  perform pg_temp.espera_erro($q$select criar_paddock('Outro Nome', 'tp')$q$, 'com essa sigla');

  -- ===== Convites =====
  perform pg_temp.como(u[1]);
  perform pg_temp.espera_erro(format('select convidar_paddock(%L, %L)', pad, 'Ninguem_Aqui'), 'não cadastrado');
  perform convidar_paddock(pad, 'pdkteste_2');
  perform convidar_paddock(pad, 'PdkTeste_3');
  perform pg_temp.espera_erro(format('select convidar_paddock(%L, %L)', pad, 'PdkTeste_2'), 'convite pendente');
  perform pg_temp.espera_erro(format('select convidar_paddock(%L, %L)', pad, 'PdkTeste_1'), 'participa de tudo');  -- desde 22/10 o convite é de apoiador (seção 60.7)
  assert pg_temp.avisos(u[2], 'paddock_convite') = 1, 'convidado recebe aviso';
  -- Teste fechado: quem tem convite pendente passa a ver o Paddock.
  assert pg_temp.ve(u[2], format('select * from paddock where id = %L', pad)) = 1, 'convidado vê o paddock (teste fechado)';
  assert pg_temp.ve(u[4], format('select * from paddock where id = %L', pad)) = 0, 'quem não tem nada com o paddock não vê (teste fechado)';

  perform pg_temp.como(u[2]);
  select id into conv from paddock_convite where piloto_id = u[2] and estado = 'pendente';
  perform responder_convite_paddock(conv, true);
  perform pg_temp.como(u[3]);
  select id into conv from paddock_convite where piloto_id = u[3] and estado = 'pendente';
  perform pg_temp.espera_erro(format('select responder_convite_paddock(%L, true)',
    (select id from paddock_convite where piloto_id = u[2] limit 1)), 'não encontrado');
  perform responder_convite_paddock(conv, true);
  assert (select count(*) from paddock_membro where paddock_id = pad) = 3, 'dois convites aceitos';

  -- Convite vencido
  perform pg_temp.como(u[1]);
  perform convidar_paddock(pad, 'PdkTeste_5');
  update paddock_convite set vence_em = now() - interval '1 minute' where piloto_id = u[5] and estado = 'pendente';
  perform pg_temp.como(u[5]);
  select id into conv from paddock_convite where piloto_id = u[5] and estado = 'pendente';
  perform pg_temp.espera_erro(format('select responder_convite_paddock(%L, true)', conv), 'venceu');
  perform pg_temp.como(u[1]);
  perform convidar_paddock(pad, 'PdkTeste_5');  -- pode convidar de novo
  select id into conv from paddock_convite where piloto_id = u[5] and estado = 'pendente';
  perform pg_temp.como(u[5]);
  perform responder_convite_paddock(conv, false);
  assert (select estado from paddock_convite where id = conv) = 'recusado', 'convite recusado';

  -- ===== Moderadores =====
  perform pg_temp.como(u[2]);
  perform pg_temp.espera_erro(format('select definir_moderador_paddock(%L, %L, true)', pad, u[3]), 'Só o líder');
  perform pg_temp.como(u[1]);
  perform definir_moderador_paddock(pad, u[2], true);
  assert pg_temp.avisos(u[2], 'paddock_moderador') = 1, 'moderador avisado';
  update parametros set valor = 1 where chave = 'paddock_moderadores_max';
  perform pg_temp.espera_erro(format('select definir_moderador_paddock(%L, %L, true)', pad, u[3]), 'máximo de');
  update parametros set valor = 3 where chave = 'paddock_moderadores_max';

  -- ===== Permissões por moderador (18.14) =====
  assert (select permissoes from paddock_membro where paddock_id = pad and piloto_id = u[2]) = permissoes_paddock_todas(),
    'moderador novo começa com todas as permissões';
  perform pg_temp.como(u[2]);
  perform pg_temp.espera_erro(format('select definir_permissoes_moderador(%L, %L, %L)', pad, u[2], '{}'), 'Só o líder');
  perform pg_temp.como(u[1]);
  perform pg_temp.espera_erro(format('select definir_permissoes_moderador(%L, %L, %L)', pad, u[2], '{voar}'), 'desconhecida');
  perform pg_temp.espera_erro(format('select definir_permissoes_moderador(%L, %L, %L)', pad, u[3], '{}'), 'não é moderador');
  perform definir_permissoes_moderador(pad, u[2], '{recado, criar_lobby}');
  assert (select permissoes from paddock_membro where paddock_id = pad and piloto_id = u[2]) = '{criar_lobby, recado}',
    'permissões gravadas na ordem da lista';
  perform definir_permissoes_moderador(pad, u[2], '{}');
  perform pg_temp.como(u[2]);
  -- Desde 22/10 (seção 60.6) criar lobby privado é de qualquer membro: a tela recebe só essa
  assert permissoes_no_paddock(pad) = '{criar_lobby}', 'moderador sem nenhuma permissão (além de criar)';
  assert pode_no_paddock(pad, 'criar_lobby'), 'moderador sem permissões cria lobby privado';
  perform pg_temp.espera_erro(format('select convidar_paddock(%L, %L)', pad, 'PdkTeste_4'), 'com essa permissão');
  perform pg_temp.espera_erro(format('select publicar_recado_paddock(%L, %L)', pad, 'Oi'), 'com essa permissão');
  perform pg_temp.espera_erro(format('select remover_membro_paddock(%L, %L)', pad, u[3]), 'com essa permissão');
  assert pg_temp.ve(u[2], format('select * from paddock_convite where paddock_id = %L and piloto_id <> %L', pad, u[2])) = 0,
    'sem "convidar", não vê os convites do paddock';
  perform pg_temp.como(u[1]);
  assert permissoes_no_paddock(pad) = permissoes_paddock_todas(), 'líder tem todas';
  perform definir_permissoes_moderador(pad, u[2], permissoes_paddock_todas());

  -- ===== Lobbies do paddock =====
  perform pg_temp.como(u[3]);
  assert pode_no_paddock(pad, 'criar_lobby'), 'membro cria lobby privado (seção 60.6)';
  perform pg_temp.como(u[4]);
  perform pg_temp.espera_erro(format('select criar_lobby(%L, %L, %L, 4, now() + interval %L, p_paddock => %L)',
    'De fora cria', 'Monza', 'amistosa', '2 hours', pad), 'não está liberado');

  perform pg_temp.como(u[2]);
  lob := criar_lobby('Lobby do Paddock', 'Monza', 'amistosa', 4, now() + interval '2 hours', p_paddock => pad);
  assert pg_temp.avisos(u[1], 'paddock_lobby') = 1 and pg_temp.avisos(u[3], 'paddock_lobby') = 1
     and pg_temp.avisos(u[2], 'paddock_lobby') = 0, 'membros avisados do lobby novo (menos quem criou)';

  assert pg_temp.ve(u[3], format('select * from lobby where id = %L', lob)) = 1, 'membro vê o lobby';
  assert pg_temp.ve(u[4], format('select * from lobby where id = %L', lob)) = 0, 'de fora não vê o lobby';
  assert pg_temp.ve(u[4], format('select * from lobby_status where id = %L', lob)) = 0, 'de fora não vê na lista';
  assert pg_temp.ve(u[4], format('select * from inscricao where lobby_id = %L', lob)) = 0, 'de fora não vê o grid';
  assert pg_temp.ve(u[7], format('select * from lobby where id = %L', lob)) = 1, 'administrador vê tudo';

  perform pg_temp.como(u[4]);
  perform pg_temp.espera_erro(format('select entrar_lobby(%L)', lob), 'Só membros do paddock TP');
  perform pg_temp.como(u[3]);
  assert entrar_lobby(lob) = 'grid', 'membro entra no grid';
  perform pg_temp.como(u[7]);
  assert entrar_lobby(lob) = 'grid', 'administrador entra em qualquer lobby';
  perform sair_lobby(lob);

  -- Silenciar: sem aviso de lobby novo nem de recado
  perform pg_temp.como(u[3]);
  perform silenciar_paddock(pad, true);
  perform pg_temp.como(u[1]);
  lob2 := criar_lobby('Lobby do Lider', 'Spa', 'amistosa', 4, now() + interval '3 hours', p_paddock => pad);
  assert pg_temp.avisos(u[3], 'paddock_lobby') = 1, 'silenciado não recebe lobby novo';
  assert pg_temp.avisos(u[2], 'paddock_lobby') = 1, 'moderador recebe lobby novo do líder';

  -- Moderador gerencia qualquer lobby do paddock; membro comum não
  perform pg_temp.como(u[3]);
  assert entrar_lobby(lob2) = 'grid', 'membro entra no lobby do líder';
  perform pg_temp.espera_erro(format('select adiar_lobby(%L, now() + interval %L)', lob2, '4 hours'), 'Só o host');
  perform pg_temp.como(u[2]);
  perform adiar_lobby(lob2, now() + interval '4 hours');
  assert pg_temp.avisos(u[1], 'lobby_adiado') = 1, 'host avisado quando o moderador adia';
  perform definir_codigo_sala(lob2, 'ABC123');
  assert pg_temp.ve(u[2], format('select * from lobby_codigo where lobby_id = %L', lob2)) = 1, 'moderador vê o código';
  perform editar_regras_host(lob2, '["Sem batidas"]');
  update lobby set horario_largada = now() + interval '20 minutes', horario_original = now() + interval '20 minutes'
  where id = lob2;
  perform confirmar_presenca(lob2, u[3]);
  assert (select confirmado_por from inscricao where lobby_id = lob2 and piloto_id = u[3]) = 'host',
    'moderador confirma presença no lugar do host';

  -- Sem as permissões de lobby, o moderador volta a ser só um membro no lobby
  perform pg_temp.como(u[1]);
  perform definir_permissoes_moderador(pad, u[2], '{criar_lobby}');
  perform pg_temp.como(u[2]);
  perform pg_temp.espera_erro(format('select adiar_lobby(%L, now() + interval %L)', lob2, '5 hours'), 'Só o host');
  perform pg_temp.espera_erro(format('select cancelar_lobby(%L)', lob2), 'Só o host');
  perform pg_temp.espera_erro(format('select editar_regras_host(%L, %L)', lob2, '["Outra"]'), 'Só o host');
  perform pg_temp.espera_erro(format('select definir_codigo_sala(%L, %L)', lob2, 'XYZ789'), 'Só o host');
  perform pg_temp.espera_erro(format('select confirmar_presenca(%L, %L)', lob2, u[1]), 'Só o host');
  assert pg_temp.ve(u[2], format('select * from lobby_codigo where lobby_id = %L', lob2)) = 0,
    'sem "sala", o moderador fora do grid não vê o código';
  perform pg_temp.como(u[1]);
  perform definir_permissoes_moderador(pad, u[2], permissoes_paddock_todas());

  -- Lobby público continua só com o host
  perform pg_temp.como(u[1]);
  lobP := criar_lobby('Lobby Publico', 'Spa', 'amistosa', 4, now() + interval '3 hours');
  perform pg_temp.como(u[2]);
  perform pg_temp.espera_erro(format('select cancelar_lobby(%L)', lobP), 'Só o host');
  assert pg_temp.ve(u[4], format('select * from lobby where id = %L', lobP)) = 1, 'lobby público: todos veem';

  -- ===== Host que deixa de ser membro =====
  -- lobA: host u2 (moderador), líder fora do grid → líder ocupa a vaga do antigo host.
  perform pg_temp.como(u[2]);
  lobA := criar_lobby('Lobby do Mod', 'Suzuka', 'amistosa', 3, now() + interval '5 hours', p_paddock => pad);
  perform pg_temp.como(u[3]);
  perform entrar_lobby(lobA);
  -- u3 moderador também, para testar "moderador não remove moderador"
  perform pg_temp.como(u[1]);
  perform definir_moderador_paddock(pad, u[3], true);
  perform pg_temp.como(u[3]);
  perform pg_temp.espera_erro(format('select remover_membro_paddock(%L, %L)', pad, u[2]), 'Só o líder remove moderadores');
  perform pg_temp.como(u[1]);
  perform remover_membro_paddock(pad, u[2]);
  assert (select host_id from lobby where id = lobA) = u[1], 'líder vira host do lobby do removido';
  assert (select situacao = 'grid' and presenca_confirmada_em is not null from inscricao
          where lobby_id = lobA and piloto_id = u[1]), 'líder no grid, presença confirmada';
  assert (select situacao from inscricao where lobby_id = lobA and piloto_id = u[2]) = 'saiu', 'antigo host sai do grid';
  assert (select count(*) from inscricao where lobby_id = lobA and situacao = 'grid') = 2, 'grid mantém o tamanho';
  assert pg_temp.avisos(u[3], 'lobby_host_trocado') = 2, 'grid avisado da troca de host (dois lobbies do removido)';
  assert pg_temp.avisos(u[2], 'paddock_removido') = 1, 'removido recebe aviso neutro';
  assert (select host_id from lobby where id = lob) = u[1], 'todos os lobbies futuros do removido passam ao líder';
  assert pg_temp.ve(u[2], format('select * from lobby where id = %L', lobA)) = 0, 'removido deixa de ver o lobby futuro';

  -- lobB: host u3, líder já no grid, fila com u5 → vaga do antigo host vai para a fila.
  perform pg_temp.como(u[1]);
  perform convidar_paddock(pad, 'PdkTeste_5');
  perform pg_temp.como(u[5]);
  perform responder_convite_paddock((select id from paddock_convite where piloto_id = u[5] and estado = 'pendente'), true);
  perform pg_temp.como(u[3]);
  lobB := criar_lobby('Lobby Cheio', 'Fuji', 'amistosa', 2, now() + interval '6 hours', p_paddock => pad);
  perform pg_temp.como(u[1]);
  assert entrar_lobby(lobB) = 'grid', 'líder no grid';
  perform pg_temp.como(u[5]);
  assert entrar_lobby(lobB) = 'fila', 'u5 na fila';
  perform pg_temp.como(u[3]);
  perform sair_paddock(pad);
  assert (select host_id from lobby where id = lobB) = u[1], 'líder vira host (já estava no grid)';
  assert (select situacao from inscricao where lobby_id = lobB and piloto_id = u[5]) = 'grid', 'fila sobe para a vaga';
  assert pg_temp.ve(u[3], format('select * from lobby where id = %L', lob2)) = 0, 'quem saiu não vê mais o lobby futuro';
  assert (select situacao from inscricao where lobby_id = lob2 and piloto_id = u[3]) = 'saiu', 'saída normal tira do grid';

  perform pg_temp.como(u[1]);
  perform pg_temp.espera_erro(format('select sair_paddock(%L)', pad), 'O líder não sai');
  perform pg_temp.espera_erro(format('select remover_membro_paddock(%L, %L)', pad, u[1]), 'não pode ser removido');

  -- ===== Pedidos de entrada =====
  perform pg_temp.como(u[6]);
  perform pg_temp.espera_erro(format('select pedir_entrada_paddock(%L)', pad), 'não está liberado');
  update parametros set valor = 2 where chave = 'modulo_paddock';
  perform pg_temp.espera_erro(format('select pedir_entrada_paddock(%L)', pad), 'só aceita convites');
  -- Liberado para todos: quem não é membro vê o lobby do paddock (lista, grid), mas não entra nem vê o código.
  assert pg_temp.ve(u[6], format('select * from lobby_status where id = %L', lob)) = 1, 'liberado: de fora vê na lista';
  assert pg_temp.ve(u[6], format('select * from inscricao where lobby_id = %L', lob)) >= 1, 'liberado: de fora vê o grid';
  assert pg_temp.ve(u[6], format('select * from lobby_codigo where lobby_id = %L', lob)) = 0, 'de fora não vê o código';
  perform pg_temp.espera_erro(format('select entrar_lobby(%L)', lob), 'Só membros do paddock TP');
  perform pg_temp.como(u[1]);
  perform editar_paddock(pad, 'Teste Paddock', 'TP', 'Grupo de teste', 'pedidos', 'Ser inscrito no canal');
  perform pg_temp.como(u[6]);
  perform pg_temp.espera_erro(format('select pedir_entrada_paddock(%L, %L)', pad, repeat('x', 141)), 'no máximo 140');
  perform pedir_entrada_paddock(pad, 'Quero correr com vocês');
  perform pg_temp.espera_erro(format('select pedir_entrada_paddock(%L)', pad), 'pedido pendente');
  assert pg_temp.avisos(u[1], 'paddock_pedido') = 1, 'líder avisado do pedido';
  select id into ped from paddock_pedido where piloto_id = u[6] and estado = 'pendente';
  perform pg_temp.como(u[5]);
  perform pg_temp.espera_erro(format('select responder_pedido_paddock(%L, true)', ped), 'Só o líder e os moderadores');
  perform pg_temp.como(u[1]);
  perform responder_pedido_paddock(ped, false);
  assert pg_temp.avisos(u[6], 'paddock_pedido_recusado') = 1, 'recusa avisada';
  perform pg_temp.como(u[6]);
  perform pg_temp.espera_erro(format('select pedir_entrada_paddock(%L)', pad), 'pedir de novo a partir de');
  update paddock_pedido set respondido_em = now() - interval '8 days' where id = ped;
  perform pedir_entrada_paddock(pad);
  select id into ped from paddock_pedido where piloto_id = u[6] and estado = 'pendente';

  -- Removido não pede de novo
  perform pg_temp.como(u[2]);
  perform pg_temp.espera_erro(format('select pedir_entrada_paddock(%L)', pad), 'não pode pedir');

  -- Desde 22/10 (seção 60.6) o paddock não tem limite de membros
  perform pg_temp.como(u[1]);
  perform responder_pedido_paddock(ped, true);
  assert exists (select 1 from paddock_membro where paddock_id = pad and piloto_id = u[6]), 'pedido aprovado vira membro';
  assert pg_temp.avisos(u[6], 'paddock_pedido_aprovado') = 1, 'aprovação avisada';

  -- ===== Link de convite =====
  perform pg_temp.como(u[1]);
  perform definir_moderador_paddock(pad, u[5], true);
  tok := gerar_link_convite_paddock(pad);
  perform pg_temp.como(u[5]);
  perform pg_temp.espera_erro(format('select gerar_link_convite_paddock(%L)', pad), 'Só o líder');
  assert pg_temp.ve(u[5], 'select * from paddock_link') = 1, 'moderador copia o link';
  assert pg_temp.ve(u[6], 'select * from paddock_link') = 0, 'membro comum não vê o link';
  -- Moderador só com "recado": não vê o link nem recebe aviso de pedido
  perform pg_temp.como(u[1]);
  perform definir_permissoes_moderador(pad, u[5], '{recado}');
  assert pg_temp.ve(u[5], 'select * from paddock_link') = 0, 'sem "convidar", o moderador não vê o link';
  perform pg_temp.como(u[3]);
  perform pedir_entrada_paddock(pad);
  assert pg_temp.avisos(u[5], 'paddock_pedido') = 0, 'sem "pedidos", o moderador não é avisado do pedido';
  assert pg_temp.avisos(u[1], 'paddock_pedido') = 3, 'líder avisado do pedido';
  assert pg_temp.ve(u[5], 'select * from paddock_pedido where estado = ''pendente''') = 0, 'sem "pedidos", não vê os pedidos';
  perform pg_temp.como(u[3]);
  perform cancelar_pedido_paddock(pad);
  perform pg_temp.como(u[1]);
  tok2 := gerar_link_convite_paddock(pad);
  perform pg_temp.como(u[4]);
  perform pg_temp.espera_erro(format('select entrar_por_link_paddock(%L)', tok), 'não vale mais');
  assert (select count(*) from paddock_do_link(tok2)) = 1, 'cartão do link';
  assert entrar_por_link_paddock(tok2) = pad, 'entra pelo link';
  -- Removido volta pelo link (é um convite do líder)
  perform pg_temp.como(u[2]);
  perform entrar_por_link_paddock(tok2);
  assert not exists (select 1 from paddock_removido where paddock_id = pad and piloto_id = u[2]), 'volta limpa a remoção';

  -- ===== Recado =====
  perform pg_temp.como(u[5]);
  perform publicar_recado_paddock(pad, 'Treino livre sexta às 21h');
  assert pg_temp.avisos(u[4], 'paddock_recado') = 1, 'membro recebe o recado';
  assert pg_temp.ve(u[4], 'select * from paddock_recado') = 1, 'membro lê o recado';
  assert pg_temp.ve(u[3], 'select * from paddock_recado') = 0, 'quem saiu não lê o recado';
  assert pg_temp.ve(u[3], format('select * from paddock_membro where paddock_id = %L', pad)) = 0,
    'de fora não vê a lista de membros';
  assert (select membros from explorar_paddocks() where id = pad) = 5, 'Explorar mostra o nº de membros';

  -- ===== Personalizar (18.14) =====
  perform pg_temp.como(u[5]);
  perform pg_temp.espera_erro(format('select pg_temp.personalizar(%L, %L, %L)', pad, 'auto', '[]'), 'Só o líder');
  perform pg_temp.como(u[1]);
  perform pg_temp.espera_erro(format('select pg_temp.personalizar(%L, %L, %L)', pad, 'auto',
    '[{"nome": "Canal", "url": "http://canal.com"}]'), 'https://');
  perform pg_temp.espera_erro(format('select pg_temp.personalizar(%L, %L, %L)', pad, 'auto',
    '[{"url": "https://sem-ponto"}]'), 'https://');
  perform pg_temp.espera_erro(format('select pg_temp.personalizar(%L, %L, %L)', pad, 'auto',
    '[{"url": "https://a.com"}, {"url": "https://b.com"}, {"url": "https://c.com"}, {"url": "https://d.com"}]'), 'no máximo 3 links');
  perform pg_temp.espera_erro(format('select pg_temp.personalizar(%L, %L, %L)', pad, 'auto',
    format('[{"nome": "%s", "url": "https://a.com"}]', repeat('x', 31))), 'no máximo 30');
  perform pg_temp.espera_erro(format('select pg_temp.personalizar(%L, %L, %L)', pad, 'rosa', '[]'), 'Cor desconhecida');
  perform pg_temp.personalizar(pad, 'azul',
    '[{"nome": "  Discord ", "url": " https://discord.gg/abc "}, {"nome": "", "url": "https://youtube.com/@tp"}]');
  assert (select banner_fundo = 'noite' and banner_escurecer = 70 and cor_destaque = 'azul'
            and links = '[{"nome": "Discord", "url": "https://discord.gg/abc"}, {"nome": null, "url": "https://youtube.com/@tp"}]'::jsonb
          from paddock where id = pad), 'personalização salva e links limpos';
  assert (select cor_destaque = 'azul' and banner_fundo = 'noite' and jsonb_array_length(links) = 2
          from paddock_do_link(tok2)), 'cartão do link traz o visual';
  perform pg_temp.espera_erro(format('select definir_banner_paddock(%L, %L)', pad, 'outra/1.jpg'), 'pasta do paddock');
  perform pg_temp.espera_erro(format('select definir_banner_paddock(%L, %L, %L)', pad, pad::text || '/1.jpg', 'azul'), 'inválida');
  perform definir_banner_paddock(pad, pad::text || '/1.jpg', '#3a7bd5');
  assert (select banner_caminho = pad::text || '/1.jpg' and banner_cor = '#3a7bd5' from paddock where id = pad), 'banner e cor gravados';
  perform definir_banner_paddock(pad, null);
  assert (select banner_caminho is null and banner_cor is null from paddock where id = pad), 'tirar o banner tira a cor dele';
  perform pg_temp.como(u[5]);
  perform pg_temp.espera_erro(format('select definir_banner_paddock(%L, null)', pad), 'Só o líder');

  -- Rebaixar tira as permissões
  perform pg_temp.como(u[1]);
  perform definir_moderador_paddock(pad, u[6], true);
  assert (select permissoes from paddock_membro where paddock_id = pad and piloto_id = u[6]) = permissoes_paddock_todas(),
    'promovido com todas as permissões';
  perform definir_moderador_paddock(pad, u[6], false);
  assert (select permissoes from paddock_membro where paddock_id = pad and piloto_id = u[6]) = '{}', 'rebaixado sem permissões';

  -- ===== Histórico e perfil mascarado =====
  perform pg_temp.como(u[1]);
  lobC := criar_lobby('Corrida Passada', 'Monza', 'amistosa', 4, now() + interval '1 hour', p_paddock => pad);
  perform pg_temp.como(u[4]);
  perform entrar_lobby(lobC);
  update lobby set horario_largada = now() - interval '3 hours', horario_original = now() - interval '3 hours',
                   fechado_em = now() where id = lobC;
  insert into corrida (lobby_id, tipo_final, publicado_por) values (lobC, 'amistosa', u[1]) returning id into corr;
  insert into resultado_corrida (corrida_id, piloto_id, nome_informado, posicao, status)
  values (corr, u[4], 'PdkTeste_4', 1, 'FIN');

  perform pg_temp.como(u[3]);
  select * into r from perfil_corridas(u[4]) limit 1;
  assert not r.privado and r.lobby_nome = 'Corrida Passada' and r.posicao = 1,
    'paddock ativo: quem não é membro vê a corrida sem máscara';
  update parametros set valor = 1 where chave = 'modulo_paddock';
  select * into r from perfil_corridas(u[4]) limit 1;
  assert r.privado and r.lobby_nome = '🔒 TP · lobby privado' and r.pista is null and r.posicao = 1,
    'teste fechado: quem não vê o Paddock recebe a corrida mascarada';
  update parametros set valor = 2 where chave = 'modulo_paddock';
  perform pg_temp.como(u[6]);
  select * into r from perfil_corridas(u[4]) limit 1;
  assert not r.privado and r.lobby_nome = 'Corrida Passada', 'membro vê a corrida normal';

  perform pg_temp.como(u[1]);
  perform remover_membro_paddock(pad, u[4]);
  assert pg_temp.ve(u[4], format('select * from lobby where id = %L', lobC)) = 1, 'histórico nunca some para quem esteve no grid';
  perform pg_temp.como(u[4]);
  select * into r from perfil_corridas(u[4]) limit 1;
  assert not r.privado, 'removido ainda vê a própria corrida';
  assert paddock_lobbies_realizados(pad) = 0, 'de fora não conta lobbies';
  perform pg_temp.como(u[1]);
  assert paddock_lobbies_realizados(pad) = 1, 'lobbies realizados: só os que largaram';

  -- ===== Suspensão =====
  perform pg_temp.como(u[1]);
  perform pg_temp.espera_erro(format('select suspender_paddock(%L, %L)', pad, 'x'), 'Só o administrador');
  perform pg_temp.como(u[7]);
  perform pg_temp.espera_erro(format('select suspender_paddock(%L, %L)', pad, ' '), 'motivo');
  perform suspender_paddock(pad, 'Mensagens ofensivas');
  assert (select estado from lobby where id = lobB) = 'cancelado', 'suspensão cancela os lobbies futuros';
  assert (select estado from lobby where id = lobC) = 'agendado', 'lobby que já largou segue';
  assert pg_temp.avisos(u[5], 'lobby_cancelado') >= 1, 'grid avisado do cancelamento';
  assert pg_temp.ve(u[6], format('select * from paddock where id = %L', pad)) = 0, 'membro não abre paddock suspenso';
  assert pg_temp.ve(u[1], format('select * from paddock where id = %L', pad)) = 1, 'líder vê o paddock suspenso';
  perform pg_temp.como(u[6]);
  assert (select estado = 'suspenso' and motivo_suspensao is null from meus_paddocks() where id = pad),
    'membro vê "indisponível" sem o motivo';
  perform pg_temp.como(u[1]);
  assert (select motivo_suspensao from meus_paddocks() where id = pad) = 'Mensagens ofensivas', 'líder vê o motivo';
  perform pg_temp.espera_erro(format('select convidar_paddock(%L, %L)', pad, 'PdkTeste_3'), 'indisponível');
  perform pg_temp.como(u[7]);
  perform reativar_paddock(pad);

  -- Tirar o papel de líder suspende; devolver não reativa
  perform definir_lider_paddock(u[1], false);
  assert (select estado from paddock where id = pad) = 'suspenso', 'sem papel de líder, paddock suspenso';
  perform definir_lider_paddock(u[1], true);
  assert (select estado from paddock where id = pad) = 'suspenso', 'devolver o papel não reativa';
  perform reativar_paddock(pad);

  -- ===== Arquivamento e restauração =====
  perform pg_temp.como(u[5]);
  perform pg_temp.espera_erro(format('select arquivar_paddock(%L, %L)', pad, 'Teste Paddock'), 'Só o líder');
  perform pg_temp.como(u[1]);
  perform pg_temp.espera_erro(format('select arquivar_paddock(%L, %L)', pad, 'outro nome'), 'Digite o nome');
  perform arquivar_paddock(pad, 'teste paddock');
  assert (select estado from paddock where id = pad) = 'arquivado', 'paddock arquivado';
  assert (select count(*) from meus_paddocks()) = 0, 'arquivado some de Meus paddocks';
  perform pg_temp.espera_erro($q$select criar_paddock('Novo Paddock', 'NP')$q$, 'número máximo');
  perform pg_temp.como(u[7]);
  perform pg_temp.espera_erro($q$select criar_paddock('Teste Paddock', 'ZZ')$q$, 'com esse nome');
  perform restaurar_paddock(pad);
  assert (select estado from paddock where id = pad) = 'ativo', 'administrador restaura';
  update paddock set estado = 'arquivado', arquivado_em = now() - interval '31 days' where id = pad;
  perform pg_temp.espera_erro(format('select restaurar_paddock(%L)', pad), 'Passou o prazo');
  pad2 := criar_paddock('Teste Paddock', 'TP');
  assert pad2 is not null, 'nome e sigla liberados depois de 30 dias';

  raise exception 'OK: paddock passou (dados de teste desfeitos)';
end $$;
