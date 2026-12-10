-- Teste do link do Discord no lobby (especificação, seção 57).
--
-- Uso: npx supabase db query --linked -f supabase/tests/link_discord.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: discord passou".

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

-- A fase de avaliação do novato (seção 68.4) fica de fora deste teste.
update parametros set valor = 0 where chave = 'modulo_avaliacao';

do $$
declare
  u1  uuid := gen_random_uuid();
  lob uuid;
  v   jsonb;
  e   text;
begin
  insert into auth.users (id, email, raw_user_meta_data, aud, role) values
    (u1, 'discord1@racing-ignition.test', '{"aceite_termos":true,"psn_id":"DiscordTeste_1","nome_gt7":"Discord 1"}', 'authenticated', 'authenticated');
  perform pg_temp.como(u1);

  -- Sem https e com espaços: completa.
  lob := criar_lobby('Teste Discord', 'Spa', 'amistosa', 6, now() + interval '2 hours',
    p_configuracoes => '{"discord":"  discord.gg/AbC-123/ "}');
  select configuracoes into v from lobby where id = lob;
  if v ->> 'discord' is distinct from 'https://discord.gg/AbC-123' then
    raise exception 'discord.gg não normalizou: %', v ->> 'discord';
  end if;

  -- discord.com/invite com parâmetros.
  update lobby set configuracoes = '{"discord":"https://www.discord.com/invite/grupo?event=1"}' where id = lob;
  select configuracoes into v from lobby where id = lob;
  if v ->> 'discord' is distinct from 'https://discord.com/invite/grupo' then
    raise exception 'discord.com/invite não normalizou: %', v ->> 'discord';
  end if;

  -- Vazio sai.
  update lobby set configuracoes = '{"discord":"  ","voltas":5}' where id = lob;
  select configuracoes into v from lobby where id = lob;
  if v ? 'discord' or (v ->> 'voltas')::int <> 5 then
    raise exception 'vazio não saiu: %', v;
  end if;

  -- Outros sites são recusados.
  e := pg_temp.erro_de(format('update lobby set configuracoes = %L where id = %L', '{"discord":"https://discord.gg.golpe.com/x"}', lob));
  if e not like 'Link do Discord inválido%' then raise exception 'aceitou domínio falso: %', e; end if;
  e := pg_temp.erro_de(format('update lobby set configuracoes = %L where id = %L', '{"discord":"https://exemplo.com/discord.gg/x"}', lob));
  if e not like 'Link do Discord inválido%' then raise exception 'aceitou outro site: %', e; end if;
  e := pg_temp.erro_de(format('update lobby set configuracoes = %L where id = %L', '{"discord":"javascript:alert(1)"}', lob));
  if e not like 'Link do Discord inválido%' then raise exception 'aceitou javascript: %', e; end if;
  e := pg_temp.erro_de(format('update lobby set configuracoes = %L where id = %L', '{"discord":123}', lob));
  if e not like 'Link do Discord inválido%' then raise exception 'aceitou número: %', e; end if;

  -- Editar lobby também passa pelo gatilho.
  perform editar_lobby(lob, 'Teste Discord', 'Spa', 6, null, null, true, null,
    '{"discord":"discord.gg/novo"}'::jsonb);
  select configuracoes into v from lobby where id = lob;
  if v ->> 'discord' is distinct from 'https://discord.gg/novo' then
    raise exception 'editar não gravou: %', v;
  end if;

  -- Lobby salvo também.
  e := pg_temp.erro_de(format('insert into lobby_salvo (piloto_id, nome, nome_lobby, pista, tipo, bop, vagas, configuracoes) values (%L, %L, %L, %L, %L, true, 6, %L)',
    u1, 'Molde', 'Molde', 'Spa', 'amistosa', '{"discord":"https://golpe.com"}'));
  if e not like 'Link do Discord inválido%' then raise exception 'lobby salvo aceitou: %', e; end if;

  raise exception 'OK: discord passou';
end $$;
