-- Teste do convite do Discord no perfil do piloto (especificação, seção 57.1).
--
-- Uso: npx supabase db query --linked -f supabase/tests/discord_piloto.sql
--
-- Tudo roda numa transação que termina com um erro proposital, para desfazer os dados.
-- Sucesso = "OK: discord do piloto passou".

create function pg_temp.como(p uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true);
end $$;

create function pg_temp.erro_de(p_sql text) returns text language plpgsql as $$
begin
  execute p_sql;
  return '';
exception when others then
  return sqlerrm;
end $$;

update parametros set valor = 0 where chave in ('modulo_avaliacao', 'modulo_teste_plus', 'modulo_planos');

do $$
declare
  u1 uuid := gen_random_uuid();
  u2 uuid := gen_random_uuid();
  v  text;
  e  text;
begin
  insert into auth.users (id, email, raw_user_meta_data, aud, role) values
    (u1, 'discordp1@racing-ignition.test', '{"aceite_termos":true,"psn_id":"DiscordP_1","nome_gt7":"Discord P1"}', 'authenticated', 'authenticated'),
    (u2, 'discordp2@racing-ignition.test', '{"aceite_termos":true,"psn_id":"DiscordP_2","nome_gt7":"Discord P2"}', 'authenticated', 'authenticated');
  perform pg_temp.como(u1);

  -- Normaliza como o convite do lobby.
  v := definir_discord_convite('  www.discord.gg/Grupo-1/?x=1 ');
  if v is distinct from 'https://discord.gg/Grupo-1' then raise exception 'não normalizou: %', v; end if;
  if meu_piloto_privado() ->> 'discord_convite' is distinct from 'https://discord.gg/Grupo-1' then
    raise exception 'meu_piloto_privado sem o convite';
  end if;

  v := definir_discord_convite('discordapp.com/invite/abc');
  if v is distinct from 'https://discord.com/invite/abc' then raise exception 'invite não normalizou: %', v; end if;

  -- Outro site: recusa e não muda.
  e := pg_temp.erro_de($q$ select definir_discord_convite('https://golpe.com/x') $q$);
  if e not like 'Link do Discord inválido%' then raise exception 'aceitou outro site: %', e; end if;

  -- Outro piloto não muda o meu.
  perform pg_temp.como(u2);
  e := pg_temp.erro_de(format($q$ select definir_discord_convite('discord.gg/zz', %L) $q$, u1));
  if e not like 'Só o próprio piloto%' then raise exception 'outro piloto mudou: %', e; end if;
  if meu_piloto_privado() ->> 'discord_convite' is not null then raise exception 'vazou para o outro'; end if;

  -- Vazio apaga.
  perform pg_temp.como(u1);
  perform definir_discord_convite('');
  if (select discord_convite from piloto where id = u1) is not null then raise exception 'vazio não apagou'; end if;

  raise exception 'OK: discord do piloto passou';
end $$;
