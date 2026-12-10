-- Teste da exclusão de conta (LGPD; Política de Privacidade, item 7).
--
-- Uso: npx supabase db query --linked -f supabase/tests/excluir_conta.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: excluir passou".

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
update parametros set valor = 0 where chave = 'modulo_agenda';

-- A fase de avaliação do novato (seção 68.4) fica de fora deste teste.
update parametros set valor = 0 where chave = 'modulo_avaliacao';

do $$
declare
  u    uuid[] := array[]::uuid[];
  l1   uuid;
  l2   uuid;
  p    piloto;
begin
  -- u1 host de l1 (u2 e u3 no grid, u7 na fila); u3 host de l2 (u1 no grid);
  -- u4 sem histórico; u5 administrador; u6 líder de paddock
  for n in 1..7 loop
    u := u || gen_random_uuid();
    insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (u[n], format('excluir%s@racing-ignition.test', n),
            jsonb_build_object('aceite_termos', true, 'psn_id', format('ExcTeste_%s', n), 'nome_gt7', format('Exc %s', n)),
            'authenticated', 'authenticated');
  end loop;
  update piloto set papel = 'administrador' where id = u[5];
  insert into paddock (nome, sigla, lider_id) values ('Paddock ExcTeste', 'EXT', u[6]);

  perform pg_temp.como(u[1]);
  l1 := criar_lobby('Teste Excluir 1', 'Spa', 'amistosa', 3, now() + interval '2 hours', null, null, false);
  perform pg_temp.como(u[2]); perform entrar_lobby(l1);
  perform pg_temp.como(u[3]); perform entrar_lobby(l1);
  perform pg_temp.como(u[7]); perform entrar_lobby(l1);
  assert (select situacao from inscricao where lobby_id = l1 and piloto_id = u[7]) = 'fila', 'u7 na fila';

  perform pg_temp.como(u[3]);
  l2 := criar_lobby('Teste Excluir 2', 'Spa', 'amistosa', 3, now() + interval '3 hours', null, null, false);
  perform pg_temp.como(u[1]); perform entrar_lobby(l2);

  -- Recusas
  perform pg_temp.espera_erro(format('select excluir_conta_piloto(%L)', u[5]), 'Administradores');
  perform pg_temp.espera_erro(format('select excluir_conta_piloto(%L)', u[6]), 'líder do paddock');
  perform pg_temp.espera_erro(format('select excluir_conta_piloto(%L)', gen_random_uuid()), 'não encontrado');

  -- Sem histórico: apaga de vez (a Edge Function apaga o login)
  assert excluir_conta_piloto(u[4]) = 'apagar', 'u4 sem histórico';
  assert (select removido_em from piloto where id = u[4]) is null, 'u4 não foi anonimizado';

  -- u2 no ranking antes
  update piloto set status_pi = 'estabelecido', divisao = 'chama', ultima_competitiva_em = now(), corridas_competitivas = 1,
                    frase = 'minha frase', avatar_caminho = u[2] || '/1.jpg' where id = u[2];
  perform notificar(u[2], 'teste', l1, 'aviso de teste');
  assert exists (select 1 from ranking where id = u[2]), 'u2 no ranking';

  -- u2 com histórico: anonimizado, sai do grid sem DNS e a fila sobe
  assert excluir_conta_piloto(u[2]) = 'anonimizado', 'u2 anonimizado';
  select * into p from piloto where id = u[2];
  assert p.psn_id like 'Removido-%' and p.nome_gt7 = 'Piloto removido' and p.frase is null
     and p.avatar_caminho is null and p.removido_em is not null, 'dados pessoais de u2 apagados';
  assert (select situacao from inscricao where lobby_id = l1 and piloto_id = u[2]) = 'saiu', 'u2 saiu de l1';
  assert not (select gera_dns from inscricao where lobby_id = l1 and piloto_id = u[2]), 'u2 sem DNS';
  assert (select situacao from inscricao where lobby_id = l1 and piloto_id = u[7]) = 'grid', 'u7 subiu da fila';
  assert not exists (select 1 from notificacao where usuario_id = u[2]), 'avisos de u2 apagados';
  assert not exists (select 1 from ranking where id = u[2]), 'u2 fora do ranking';
  assert excluir_conta_piloto(u[2]) = 'anonimizado', 'repetir não dá erro';

  -- u3 é host de l2: l2 cancelado e u1 avisado
  assert excluir_conta_piloto(u[3]) = 'anonimizado', 'u3 anonimizado';
  assert (select estado from lobby where id = l2) = 'cancelado', 'l2 cancelado';
  assert exists (select 1 from notificacao where usuario_id = u[1] and lobby_id = l2
                 and texto like '%host saiu%'), 'u1 avisado do cancelamento';
  assert (select estado from lobby where id = l1) = 'agendado', 'l1 continua';

  raise exception 'OK: excluir passou (dados de teste desfeitos)';
end $$;
