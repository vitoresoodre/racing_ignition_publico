-- Pilotos que aparecem no print mas não estavam no lobby (seção 20.2, 04/10).
--
-- O host tira esses nomes do resultado (não valem PI nem mudam o PI de ninguém),
-- mas eles ficam registrados na corrida, para todos verem no resultado que
-- correram de fora do lobby. Gravado logo depois de publicar_resultado.

alter table corrida add column fora_do_lobby text[] not null default '{}';

-- Substitui a lista da corrida (lista vazia apaga). Nomes como a IA leu.
create function registrar_fora_do_lobby(p_lobby uuid, p_nomes text[]) returns void
language plpgsql security definer set search_path = public as $$
declare
  l       lobby;
  v_nomes text[];
begin
  select * into l from lobby where id = p_lobby;
  if not found then
    raise exception 'Lobby não encontrado.';
  end if;
  if l.host_id <> usuario_atual() and not eh_supervisor() then
    raise exception 'Só o host ou um comissário pode mexer no resultado.';
  end if;
  if not exists (select 1 from corrida where lobby_id = p_lobby) then
    raise exception 'Publique o resultado antes.';
  end if;

  select coalesce(array_agg(distinct n order by n), '{}') into v_nomes
  from (select regexp_replace(trim(x), '\s+', ' ', 'g') as n from unnest(coalesce(p_nomes, '{}')) as x) t
  where n <> '';
  if cardinality(v_nomes) > 16 then
    raise exception 'No máximo 16 nomes de fora do lobby.';
  end if;
  if exists (select 1 from unnest(v_nomes) as n where char_length(n) > 40) then
    raise exception 'Nome de fora do lobby com mais de 40 caracteres.';
  end if;

  update corrida set fora_do_lobby = v_nomes where lobby_id = p_lobby;
end $$;

revoke execute on function registrar_fora_do_lobby(uuid, text[]) from public, anon;
grant  execute on function registrar_fora_do_lobby(uuid, text[]) to authenticated;
