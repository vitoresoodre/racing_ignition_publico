-- Teste dos carros permitidos e do carro da dupla (especificação, seção 36).
--
-- Uso: npx supabase db query --linked -f supabase/tests/carro_dupla.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: carro passou".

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

create function pg_temp.carro(p_lobby uuid, p uuid) returns text language sql as $$
  select carro_dupla from inscricao where lobby_id = p_lobby and piloto_id = p
$$;

-- Estes lobbies chegam ao início sem código da sala: a regra da seção 5.11 tem teste próprio (host_sem_codigo.sql).
update parametros set valor = 0 where chave = 'modulo_host_sem_codigo';

-- A trava de horário (seção 59) fica de fora deste teste: os lobbies dele são colados.
-- A competitiva com carro livre (seção 75) fica como só do administrador.
update parametros set valor = 0 where chave in ('modulo_agenda', 'modulo_carro_livre');

-- A fase de avaliação do novato (seção 68.4) fica de fora deste teste.
update parametros set valor = 0 where chave = 'modulo_avaliacao';

do $$
declare
  u   uuid[] := array[]::uuid[];
  lob uuid;
  lob2 uuid;
  k   integer;
  a   text := 'Porsche 911 RSR (991) ''17';
  b   text := 'Honda NSX Gr.3';
  cfg jsonb;
  lider uuid;
begin
  update parametros set valor = 1 where chave = 'modulo_corrida_time';
  cfg := jsonb_build_object('carros_permitidos', jsonb_build_array(a, b), 'corrida_apos_min', 15);

  -- u1 host; u2..u6 grid
  for n in 1..6 loop
    u := u || gen_random_uuid();
    insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (u[n], format('carro%s@racing-ignition.test', n),
            jsonb_build_object('aceite_termos', true, 'psn_id', format('CarroTeste_%s', n), 'nome_gt7', format('Carro %s', n)),
            'authenticated', 'authenticated');
  end loop;
  -- A dupla u2-u3 tem a menor média de PI: recebe quem sobrar.
  update piloto set pi = 1200 where id in (u[2], u[3]);
  update piloto set pi = 1400 where id in (u[1], u[4], u[6]);

  -- Lista vazia é recusada; amistosa com categoria Gr.3 e lista
  perform pg_temp.como(u[1]);
  perform pg_temp.deve_falhar(
    $q$select criar_lobby('Carro', 'Spa', 'amistosa', 8, now() + interval '2 hours', 'Gr.3', p_configuracoes => '{"carros_permitidos":[]}')$q$,
    'pelo menos um carro');
  lob := criar_lobby('Carro da dupla', 'Spa', 'amistosa', 8, now() + interval '2 hours', 'Gr.3',
                     p_configuracoes => cfg, p_formato_time => 'escolha');
  assert (select categoria from lobby where id = lob) = 'Gr.3', 'amistosa com categoria';
  assert (select jsonb_array_length(configuracoes -> 'carros_permitidos') from lobby where id = lob) = 2, 'lista gravada';
  -- Modelos digitados e PP máximo (seção 41): categoria sem lista no app; nomes limpos e sem repetir
  perform pg_temp.deve_falhar(
    $q$select criar_lobby('PP', 'Spa', 'amistosa', 8, now() + interval '2 hours', 'Gr.4', p_configuracoes => '{"pp_maximo":50}')$q$,
    'PP máximo');
  perform pg_temp.deve_falhar(
    $q$select criar_lobby('PP', 'Spa', 'amistosa', 8, now() + interval '2 hours', 'Gr.4', p_configuracoes => '{"pp_maximo":600.5}')$q$,
    'PP máximo');
  -- Competitiva não tem PP máximo (13/10): não é exigido e, se vier, é ignorado
  declare
    lob3 uuid;
  begin
    lob3 := criar_lobby('Sem PP', 'Spa', 'competitiva', 8, now() + interval '2 hours', 'Gr.4',
                        p_configuracoes => '{"pneus_permitidos":["Corrida|Médio"],"paradas":1,"pp_maximo":600}');
    assert not (select configuracoes ? 'pp_maximo' from lobby where id = lob3), 'competitiva ignora o PP máximo';
    perform editar_lobby(lob3, 'Sem PP', 'Spa', 8, 'Gr.4',
      p_configuracoes => '{"pneus_permitidos":["Corrida|Médio"],"paradas":1}');
    assert not (select configuracoes ? 'pp_maximo' from lobby where id = lob3), 'competitiva editada sem PP máximo';
  end;
  lob2 := criar_lobby('PP máximo', 'Spa', 'amistosa', 8, now() + interval '2 hours', 'Gr.4',
                      p_configuracoes => '{"pp_maximo":600,"carros_permitidos":["  McLaren  650S Gr.4 ","Porsche Cayman GT4","McLaren 650S Gr.4"]}');
  assert (select configuracoes -> 'carros_permitidos' from lobby where id = lob2) = '["McLaren 650S Gr.4","Porsche Cayman GT4"]'::jsonb,
    'modelos digitados limpos';
  assert (select (configuracoes ->> 'pp_maximo')::integer from lobby where id = lob2) = 600, 'PP máximo gravado';
  perform pg_temp.como(u[2]);
  perform entrar_lobby(lob2);
  perform pg_temp.como(u[1]);
  perform editar_lobby(lob2, 'PP máximo', 'Spa', 8, 'Gr.4',
    p_configuracoes => '{"pp_maximo":550,"carros_permitidos":["McLaren 650S Gr.4","Porsche Cayman GT4"]}');
  assert exists (select 1 from notificacao where usuario_id = u[2] and lobby_id = lob2 and tipo = 'lobby_alterado'
                 and texto like '%(PP máximo)%'), 'aviso do PP máximo';

  for n in 2..6 loop
    perform pg_temp.como(u[n]);
    perform entrar_lobby(lob);
  end loop;

  -- Sem dupla não escolhe
  perform pg_temp.como(u[4]);
  perform pg_temp.deve_falhar(format('select escolher_carro_dupla(%L, %L)', lob, a), 'ainda não tem dupla');

  -- Dupla u2-u3: carro fora da lista é recusado; o escolhido vale para os dois
  perform pg_temp.como(u[2]);
  perform convidar_parceiro(lob, u[3]);
  perform pg_temp.como(u[3]);
  perform responder_convite_dupla(lob, u[2], true);
  perform pg_temp.como(u[2]);
  perform pg_temp.deve_falhar(format('select escolher_carro_dupla(%L, %L)', lob, 'Toyota GR Supra Racing Concept ''18'), 'não está entre os permitidos');
  perform escolher_carro_dupla(lob, a);
  assert pg_temp.carro(lob, u[2]) = a and pg_temp.carro(lob, u[3]) = a, 'carro nos dois';
  assert exists (select 1 from notificacao where usuario_id = u[3] and tipo = 'carro_dupla' and lobby_id = lob), 'parceiro avisado';

  -- Outra dupla pode repetir o carro
  perform pg_temp.como(u[4]);
  perform convidar_parceiro(lob, u[5]);
  perform pg_temp.como(u[5]);
  perform responder_convite_dupla(lob, u[4], true);
  perform escolher_carro_dupla(lob, a);
  assert pg_temp.carro(lob, u[4]) = a, 'carro repetido entre duplas';

  -- Desfazer limpa o carro; dupla nova escolhe outro
  perform pg_temp.como(u[3]);
  perform desfazer_dupla(lob);
  assert pg_temp.carro(lob, u[2]) is null and pg_temp.carro(lob, u[3]) is null, 'desfeita sem carro';
  perform convidar_parceiro(lob, u[2]);
  perform pg_temp.como(u[2]);
  perform responder_convite_dupla(lob, u[3], true);
  perform escolher_carro_dupla(lob, b);

  -- Editar a lista avisa "carros permitidos"
  perform pg_temp.como(u[1]);
  perform editar_lobby(lob, 'Carro da dupla', 'Spa', 8, 'Gr.3',
    p_configuracoes => cfg || jsonb_build_object('carros_permitidos', jsonb_build_array(a, b, 'Subaru WRX Gr.3')));
  assert exists (select 1 from notificacao where usuario_id = u[2] and lobby_id = lob and tipo = 'lobby_alterado'
                 and texto like '%carros permitidos%'), 'aviso da lista';

  -- Confirmam u2, u3, u4, u6 (u5 não): u4 perde a dupla e o carro; u1, u4 e u6 são sorteados
  update lobby set horario_largada = now() + interval '20 minutes', horario_original = now() + interval '20 minutes' where id = lob;
  foreach k in array array[2, 3, 4, 6] loop
    perform pg_temp.como(u[k]);
    perform confirmar_presenca(lob);
  end loop;
  update lobby set horario_largada = now() - interval '1 minute', horario_original = now() - interval '1 minute' where id = lob;
  perform tick();

  assert pg_temp.carro(lob, u[2]) = b and pg_temp.carro(lob, u[3]) = b, 'dupla combinada mantém o carro';
  assert pg_temp.carro(lob, u[5]) is null, 'sem time, sem carro';
  -- Quem sobrou entrou no trio de u2-u3 (menor PI) e levou o carro; a dupla sorteada está sem carro
  select piloto_id into lider from inscricao
  where lobby_id = lob and piloto_id in (u[1], u[4], u[6])
    and time_numero = (select time_numero from inscricao where lobby_id = lob and piloto_id = u[2]);
  assert lider is not null, 'trio com u2-u3';
  assert pg_temp.carro(lob, lider) = b, 'trio leva o carro';
  assert (select count(*) from inscricao where lobby_id = lob and piloto_id in (u[1], u[4], u[6])
          and piloto_id <> lider and carro_dupla is null) = 2, 'dupla sorteada sem carro';

  -- Depois do sorteio, a dupla sorteada escolhe; vale para os dois
  perform pg_temp.como((select piloto_id from inscricao where lobby_id = lob and piloto_id in (u[1], u[4], u[6]) and piloto_id <> lider limit 1));
  perform escolher_carro_dupla(lob, a);
  assert (select count(*) from inscricao where lobby_id = lob and piloto_id in (u[1], u[4], u[6])
          and piloto_id <> lider and carro_dupla = a) = 2, 'dupla sorteada escolheu';

  -- Depois do início da corrida, não muda mais
  update lobby set horario_largada = now() - interval '20 minutes', horario_original = now() - interval '20 minutes' where id = lob;
  perform pg_temp.como(u[2]);
  perform pg_temp.deve_falhar(format('select escolher_carro_dupla(%L, %L)', lob, a), 'até o início da corrida');

  raise exception 'OK: carro passou (dados de teste desfeitos)';
end $$;
