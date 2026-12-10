-- Teste do lobby de ACC (especificação, seção 71).
--
-- Uso: npx supabase db query --linked -f supabase/tests/lobby_acc.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: lobby ACC passou".

create function pg_temp.como(p uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true);
end $$;

-- A trava de horário (seção 59) fica de fora: os lobbies do teste são colados.
update parametros set valor = 0 where chave = 'modulo_agenda';
-- Cobrança aberta (24/10): pilotos de teste sem teste grátis e sem cotas.
update parametros set valor = 0 where chave in ('modulo_teste_plus', 'modulo_planos', 'modulo_avaliacao');
update parametros set valor = 0 where chave = 'modulo_acc';
-- O cadastro do Xbox abre com a F1.
update parametros set valor = 1 where chave = 'modulo_f1';

do $$
declare
  u1   uuid := gen_random_uuid();
  u2   uuid := gen_random_uuid();
  ux   uuid := gen_random_uuid();
  lob  uuid;
  gt7  uuid;
  l    lobby;
  conf jsonb := '{"acc_treino_min":10,"qualificacao_min":15,"minutos":30,"regras_host":["  Respeite  os limites "],'
                '"pneus_permitidos":["Corrida|Médio"],"paradas":1,"voltas":12,"f1_distancia":"50%","clima":"Seco",'
                '"multiclasse":true,"corrida_apos_min":25}';
  erro text;
begin
  insert into auth.users (id, email, raw_user_meta_data, aud, role) values
    (u1, 'accteste1@racing-ignition.test', '{"aceite_termos":true,"psn_id":"AccTeste_1","nome_gt7":"Acc Um"}', 'authenticated', 'authenticated'),
    (u2, 'accteste2@racing-ignition.test', '{"aceite_termos":true,"psn_id":"AccTeste_2"}', 'authenticated', 'authenticated');
  insert into auth.users (id, email, email_confirmed_at, raw_user_meta_data, aud, role) values
    (ux, 'accxbox@racing-ignition.test', now(), '{"aceite_termos":true,"plataforma":"xbox","psn_id":"Acc Xbox#12","ea_id":"AccXbox_EA"}', 'authenticated', 'authenticated');

  perform pg_temp.como(u1);

  -- Módulo desligado: só o administrador cria
  begin
    perform criar_lobby('ACC de teste', 'Spa-Francorchamps', 'amistosa', 30, now() + interval '2 hours', 'GT3',
                        p_configuracoes => conf, p_jogo => 'acc');
  exception when others then erro := sqlerrm;
  end;
  assert erro like '%ACC ainda não está liberado%', 'módulo desligado: ' || coalesce(erro, 'passou');
  update parametros set valor = 1 where chave = 'modulo_acc';

  -- Só amistosa
  erro := null;
  begin
    perform criar_lobby('ACC comp', 'Monza', 'competitiva', 20, now() + interval '2 hours', 'GT3',
                        p_configuracoes => conf, p_jogo => 'acc');
  exception when others then erro := sqlerrm;
  end;
  assert erro like '%só amistoso%', 'competitiva: ' || coalesce(erro, 'passou');

  -- Classe fora da lista
  erro := null;
  begin
    perform criar_lobby('ACC ruim', 'Monza', 'amistosa', 20, now() + interval '2 hours', 'Gr.3',
                        p_configuracoes => conf, p_jogo => 'acc');
  exception when others then erro := sqlerrm;
  end;
  assert erro like '%classe%', 'classe: ' || coalesce(erro, 'passou');

  -- Sem a duração da corrida
  erro := null;
  begin
    perform criar_lobby('ACC ruim', 'Monza', 'amistosa', 20, now() + interval '2 hours', 'GT3',
                        p_configuracoes => '{"qualificacao_min":10}', p_jogo => 'acc');
  exception when others then erro := sqlerrm;
  end;
  assert erro like '%duração da corrida%', 'sem corrida: ' || coalesce(erro, 'passou');

  -- Corrida em dupla fica de fora
  erro := null;
  begin
    perform criar_lobby('ACC dupla', 'Monza', 'amistosa', 20, now() + interval '2 hours', 'GT3',
                        p_configuracoes => conf, p_formato_time => 'escolha', p_jogo => 'acc');
  exception when others then erro := sqlerrm;
  end;
  assert erro like '%dupla%', 'dupla: ' || coalesce(erro, 'passou');

  -- Vagas acima do parâmetro
  update parametros set valor = 24 where chave = 'acc_vagas_max';
  erro := null;
  begin
    perform criar_lobby('ACC cheio', 'Monza', 'amistosa', 30, now() + interval '2 hours', 'GT3',
                        p_configuracoes => conf, p_jogo => 'acc');
  exception when others then erro := sqlerrm;
  end;
  assert erro like '%Vagas: de 2 a 24%', 'vagas acima do parâmetro: ' || coalesce(erro, 'passou');
  update parametros set valor = 30 where chave = 'acc_vagas_max';

  -- Cria com 30 vagas: só as chaves do ACC ficam; BoP ligado e carro nulo; código opcional
  lob := criar_lobby('ACC de teste', 'Spa-Francorchamps', 'amistosa', 30, now() + interval '2 hours', 'GT3',
                     'Ferrari 296', false, p_configuracoes => conf, p_jogo => 'acc');
  select * into l from lobby where id = lob;
  assert l.jogo = 'acc' and l.vagas = 30 and l.bop and l.carro is null and l.categoria = 'GT3', 'lobby criado';
  assert l.configuracoes = '{"acc_treino_min":10,"qualificacao_min":15,"minutos":30,"regras_host":["Respeite os limites"],"corrida_apos_min":25}'::jsonb,
    'configuração do ACC: ' || l.configuracoes::text;
  assert lobby_tem_codigo(lob), 'ACC conta como código informado';
  assert not exists (select 1 from lobby_codigo where lobby_id = lob), 'sem código gravado';
  -- Agenda: treino + qualificação + corrida (+ volta da pista e margem)
  assert lobby_duracao_min(l.pista, l.configuracoes) >= 55, 'duração com o treino';

  -- Com senha da sala informada, grava
  gt7 := criar_lobby('ACC com senha', 'Monza', 'amistosa', 20, now() + interval '5 hours', 'GT4',
                     p_configuracoes => '{"minutos":20}', p_codigo_sala => ' acc123 ', p_jogo => 'acc');
  assert (select codigo from lobby_codigo where lobby_id = gt7) = 'acc123', 'código opcional gravado';

  -- Piloto sem nome no GT7 entra no ACC (o nome é o ID da PSN), mas não no GT7
  gt7 := criar_lobby('GT7 de teste', 'Spa', 'amistosa', 16, now() + interval '8 hours');
  perform pg_temp.como(u2);
  perform entrar_lobby(lob);
  assert exists (select 1 from inscricao where lobby_id = lob and piloto_id = u2 and situacao = 'grid'), 'sem nome GT7 entra no ACC';
  erro := null;
  begin
    perform entrar_lobby(gt7);
  exception when others then erro := sqlerrm;
  end;
  assert erro like '%nome no GT7%', 'sem nome GT7 no GT7: ' || coalesce(erro, 'passou');

  -- Conta do Xbox entra no ACC (crossplay entre consoles), não no GT7
  perform pg_temp.como(ux);
  perform entrar_lobby(lob);
  assert exists (select 1 from inscricao where lobby_id = lob and piloto_id = ux and situacao = 'grid'), 'Xbox entra no ACC';
  erro := null;
  begin
    perform entrar_lobby(gt7);
  exception when others then erro := sqlerrm;
  end;
  assert erro like '%Xbox corre só%', 'Xbox no GT7: ' || coalesce(erro, 'passou');

  -- Editar: troca a classe e o treino; vagas acima de 30 não
  perform pg_temp.como(u1);
  perform editar_lobby(lob, 'ACC de teste', 'Spa-Francorchamps', 30, 'GT4', null, false, null,
                       '{"acc_treino_min":0,"qualificacao_min":15,"minutos":30}');
  select * into l from lobby where id = lob;
  assert l.categoria = 'GT4' and l.bop and not l.configuracoes ? 'acc_treino_min', 'editado';
  assert exists (select 1 from notificacao where usuario_id = u2 and lobby_id = lob and texto like '%classe%treino%'),
    'aviso da edição';
  erro := null;
  begin
    perform editar_lobby(lob, 'ACC de teste', 'Spa-Francorchamps', 31, 'GT4', null, true, null, '{"minutos":30}');
  exception when others then erro := sqlerrm;
  end;
  assert erro like '%Vagas: de 2 a 30%', 'editar acima de 30: ' || coalesce(erro, 'passou');
  erro := null;
  begin
    perform editar_lobby(lob, 'ACC de teste', 'Spa-Francorchamps', 30, 'Gr.3', null, true, null, '{"minutos":30}');
  exception when others then erro := sqlerrm;
  end;
  assert erro like '%classe%', 'editar classe fora da lista: ' || coalesce(erro, 'passou');

  -- O jogo não muda; não vira competitiva
  erro := null;
  begin
    update lobby set jogo = 'gt7' where id = lob;
  exception when others then erro := sqlerrm;
  end;
  assert erro like '%jogo do lobby não muda%', 'jogo travado: ' || coalesce(erro, 'passou');
  erro := null;
  begin
    update lobby set tipo = 'competitiva' where id = lob;
  exception when others then erro := sqlerrm;
  end;
  assert erro like '%só amistoso%', 'virar competitiva: ' || coalesce(erro, 'passou');

  -- Sem print nem leitura
  select * into l from lobby where id = lob;
  assert not print_permitido(l), 'ACC sem print';

  raise exception 'OK: lobby ACC passou (dados de teste desfeitos)';
end $$;
