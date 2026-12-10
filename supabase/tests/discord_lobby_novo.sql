-- Teste do aviso de lobby novo no Discord (especificação, seção 6.3a).
--
-- Uso: npx supabase db query --linked -f supabase/tests/discord_lobby_novo.sql
--
-- Tudo roda numa transação que termina com um erro proposital, para desfazer os dados (o pg_net só
-- envia depois do commit, então nada chega ao Discord). Sucesso = "OK: discord lobby novo passou".

update parametros set valor = 0 where chave in ('modulo_avaliacao', 'modulo_teste_plus', 'modulo_planos', 'modulo_agenda');
update parametros set valor = 1 where chave = 'modulo_discord_lobby_novo';

do $$
declare
  u1  uuid := gen_random_uuid();
  lob uuid;
  sec uuid;
  n0  bigint;
  b   jsonb;
begin
  if not exists (select 1 from vault.secrets where name = 'discord_webhook_lobbies') then
    perform vault.create_secret('https://discord.test/api/webhooks/1/teste', 'discord_webhook_lobbies');
  end if;

  insert into auth.users (id, email, raw_user_meta_data, aud, role) values
    (u1, 'discordlob1@racing-ignition.test', '{"aceite_termos":true,"psn_id":"DiscordLob_1","nome_gt7":"Discord 1"}', 'authenticated', 'authenticated');

  select count(*) into n0 from net.http_request_queue;

  -- Lobby público: um envio, com o link do lobby.
  insert into lobby (host_id, nome, pista, tipo, bop, vagas, horario_largada, horario_original, configuracoes)
  values (u1, 'Discord teste', 'Interlagos', 'amistosa', true, 16, now() + interval '2 days', now() + interval '2 days', '{}')
  returning id into lob;
  set constraints lobby_discord_novo immediate;
  set constraints lobby_discord_novo deferred;

  if (select count(*) from net.http_request_queue) <> n0 + 1 then raise exception 'não enviou'; end if;
  select convert_from(body, 'utf8')::jsonb into b from net.http_request_queue order by id desc limit 1;
  if b #>> '{embeds,0,url}' <> 'https://racingignition.com.br/lobby/' || lob then raise exception 'link: %', b; end if;
  if b #>> '{embeds,0,title}' <> '🏁 Discord teste' then raise exception 'título: %', b; end if;
  if not (b -> 'embeds' -> 0 -> 'fields') @> '[{"name":"Host","value":"DiscordLob_1"}]' then raise exception 'host: %', b; end if;

  -- Secundário não envia.
  insert into lobby (host_id, nome, pista, tipo, bop, vagas, horario_largada, horario_original, configuracoes, secundario_de)
  values (u1, 'Discord teste · 2', 'Interlagos', 'amistosa', true, 16, now() + interval '2 days', now() + interval '2 days', '{}', lob)
  returning id into sec;
  set constraints lobby_discord_novo immediate;
  set constraints lobby_discord_novo deferred;
  if (select count(*) from net.http_request_queue) <> n0 + 1 then raise exception 'secundário enviou'; end if;

  -- Módulo desligado: nada sai.
  update parametros set valor = 0 where chave = 'modulo_discord_lobby_novo';
  insert into lobby (host_id, nome, pista, tipo, bop, vagas, horario_largada, horario_original, configuracoes)
  values (u1, 'Discord off', 'Interlagos', 'amistosa', true, 16, now() + interval '3 days', now() + interval '3 days', '{}');
  set constraints lobby_discord_novo immediate;
  if (select count(*) from net.http_request_queue) <> n0 + 1 then raise exception 'módulo desligado enviou'; end if;

  raise exception 'OK: discord lobby novo passou';
end $$;
