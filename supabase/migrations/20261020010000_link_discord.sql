-- Link do Discord no lobby (seção 57, 20/10, pedido do Vitor).
-- Campo opcional `configuracoes.discord` no Criar e no Editar lobby (e no lobby salvo); aparece como botão na
-- página do lobby para quem vê o lobby. Só convite do Discord (discord.gg/… ou discord.com/invite/…), para o
-- botão nunca levar a outro site. O gatilho tira espaços, completa o https:// e recusa qualquer outro endereço;
-- vazio sai das configurações.

create function validar_link_discord() returns trigger
language plpgsql set search_path = public as $$
declare
  v text;
begin
  if not (new.configuracoes ? 'discord') then
    return new;
  end if;
  if jsonb_typeof(new.configuracoes -> 'discord') <> 'string' then
    raise exception 'Link do Discord inválido: use um convite (discord.gg/…).';
  end if;
  v := btrim(new.configuracoes ->> 'discord');
  if v = '' then
    new.configuracoes := new.configuracoes - 'discord';
    return new;
  end if;
  v := regexp_replace(v, '^(https?://)?(www\.)?', '', 'i');
  v := regexp_replace(v, '[?#].*$', '');  -- tira ?parâmetros e #âncora
  v := regexp_replace(v, '/+$', '');
  if v ~* '^discord\.gg/[a-z0-9-]{2,64}$' then
    v := 'https://discord.gg/' || substr(v, 12);
  elsif v ~* '^(discord|discordapp)\.com/invite/[a-z0-9-]{2,64}$' then
    v := 'https://discord.com/invite/' || regexp_replace(v, '^[^/]+/invite/', '');
  else
    raise exception 'Link do Discord inválido: use um convite (discord.gg/…).';
  end if;
  new.configuracoes := jsonb_set(new.configuracoes, '{discord}', to_jsonb(v));
  return new;
end $$;

revoke execute on function validar_link_discord() from public, anon, authenticated;

create trigger lobby_link_discord before insert or update of configuracoes on lobby
  for each row execute function validar_link_discord();
create trigger lobby_salvo_link_discord before insert or update of configuracoes on lobby_salvo
  for each row execute function validar_link_discord();
