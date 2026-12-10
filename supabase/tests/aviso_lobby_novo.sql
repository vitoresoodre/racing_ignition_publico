-- Teste do aviso de lobby novo para todos (especificação, seção 6.3).
--
-- Uso: npx supabase db query --linked -f supabase/tests/aviso_lobby_novo.sql
--
-- Tudo roda numa transação que termina com um erro proposital, para desfazer os dados.
-- Sucesso = "OK: aviso lobby novo passou".
-- O gatilho é adiado para o fim da transação; aqui o "set constraints ... immediate" dispara na hora.

create function pg_temp.como(p uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true);
end $$;

update parametros set valor = 0 where chave in ('modulo_avaliacao', 'modulo_teste_plus', 'modulo_planos', 'modulo_agenda');
update parametros set valor = 1 where chave = 'modulo_aviso_lobby_novo';

do $$
declare
  u1 uuid := gen_random_uuid();
  u2 uuid := gen_random_uuid();
  u3 uuid := gen_random_uuid();
  lob uuid;
  sec uuid;
  v   text;
begin
  insert into auth.users (id, email, raw_user_meta_data, aud, role) values
    (u1, 'avisolob1@racing-ignition.test', '{"aceite_termos":true,"psn_id":"AvisoLob_1","nome_gt7":"Aviso 1"}', 'authenticated', 'authenticated'),
    (u2, 'avisolob2@racing-ignition.test', '{"aceite_termos":true,"psn_id":"AvisoLob_2","nome_gt7":"Aviso 2"}', 'authenticated', 'authenticated'),
    (u3, 'avisolob3@racing-ignition.test', '{"aceite_termos":true,"psn_id":"AvisoLob_3","nome_gt7":"Aviso 3"}', 'authenticated', 'authenticated');

  -- Começa ligado; o u3 desliga.
  perform pg_temp.como(u3);
  if (meu_piloto_privado() ->> 'aviso_lobby_novo')::boolean is not true then raise exception 'não nasceu ligado'; end if;
  perform definir_aviso_lobby_novo(false);
  if (meu_piloto_privado() ->> 'aviso_lobby_novo')::boolean is not false then raise exception 'não desligou'; end if;

  -- Lobby público: avisa o u2, não o host (u1) nem o u3.
  insert into lobby (host_id, nome, pista, tipo, bop, vagas, horario_largada, horario_original, configuracoes)
  values (u1, 'Aviso teste', 'Interlagos', 'amistosa', true, 16, now() + interval '2 days', now() + interval '2 days', '{}')
  returning id into lob;
  set constraints lobby_aviso_novo immediate;
  set constraints lobby_aviso_novo deferred;

  select texto into v from notificacao where usuario_id = u2 and lobby_id = lob and tipo = 'lobby_novo';
  if v is null then raise exception 'u2 não recebeu'; end if;
  if v not like '🏁 Lobby novo · Amistosa GT7: "Aviso teste", %' then raise exception 'texto: %', v; end if;
  if exists (select 1 from notificacao where usuario_id = u1 and lobby_id = lob) then raise exception 'host recebeu'; end if;
  if exists (select 1 from notificacao where usuario_id = u3 and lobby_id = lob) then raise exception 'desligado recebeu'; end if;

  -- Secundário não avisa.
  insert into lobby (host_id, nome, pista, tipo, bop, vagas, horario_largada, horario_original, configuracoes, secundario_de)
  values (u2, 'Aviso teste · 2', 'Interlagos', 'amistosa', true, 16, now() + interval '2 days', now() + interval '2 days', '{}', lob)
  returning id into sec;
  set constraints lobby_aviso_novo immediate;
  set constraints lobby_aviso_novo deferred;
  if exists (select 1 from notificacao where lobby_id = sec and tipo = 'lobby_novo') then raise exception 'secundário avisou'; end if;

  -- Módulo desligado: ninguém recebe.
  update parametros set valor = 0 where chave = 'modulo_aviso_lobby_novo';
  insert into lobby (host_id, nome, pista, tipo, bop, vagas, horario_largada, horario_original, configuracoes)
  values (u1, 'Aviso off', 'Interlagos', 'amistosa', true, 16, now() + interval '3 days', now() + interval '3 days', '{}')
  returning id into lob;
  set constraints lobby_aviso_novo immediate;
  if exists (select 1 from notificacao where lobby_id = lob and tipo = 'lobby_novo') then raise exception 'módulo desligado avisou'; end if;

  raise exception 'OK: aviso lobby novo passou';
end $$;
