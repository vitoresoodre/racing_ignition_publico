-- Convite do Discord no perfil do piloto (seção 57.1, pedido do Vitor em 17/11).
-- O piloto guarda o convite do Discord dele no Editar perfil; o Criar lobby (GT7, F1 e ACC) já abre com
-- esse link no campo "Link do Discord", e o host pode trocar ou apagar naquele lobby. Coluna privada
-- (só o dono lê, pela `meu_piloto_privado()`): sem grant de leitura para os outros.
-- Mesmas regras do convite do lobby (`validar_link_discord`): só discord.gg/… ou discord.com/invite/….

alter table piloto add column discord_convite text
  check (discord_convite ~ '^https://(discord\.gg|discord\.com/invite)/[A-Za-z0-9-]{2,64}$');

-- O próprio piloto (ou o administrador) grava o convite; vazio apaga.
create function public.definir_discord_convite(p_valor text, p_piloto uuid default null) returns text
language plpgsql security definer set search_path = public as $$
declare
  v_alvo uuid := coalesce(p_piloto, auth.uid());
  v      text := btrim(coalesce(p_valor, ''));
begin
  if auth.uid() is null then
    raise exception 'Entre na sua conta.';
  end if;
  if v_alvo <> auth.uid() and not eh_administrador() then
    raise exception 'Só o próprio piloto muda o convite do Discord.';
  end if;
  if v = '' then
    update piloto set discord_convite = null where id = v_alvo;
    return null;
  end if;
  v := regexp_replace(v, '^(https?://)?(www\.)?', '', 'i');
  v := regexp_replace(v, '[?#].*$', '');
  v := regexp_replace(v, '/+$', '');
  if v ~* '^discord\.gg/[a-z0-9-]{2,64}$' then
    v := 'https://discord.gg/' || substr(v, 12);
  elsif v ~* '^(discord|discordapp)\.com/invite/[a-z0-9-]{2,64}$' then
    v := 'https://discord.com/invite/' || regexp_replace(v, '^[^/]+/invite/', '');
  else
    raise exception 'Link do Discord inválido: use um convite (discord.gg/…).';
  end if;
  update piloto set discord_convite = v where id = v_alvo;
  return v;
end $$;

revoke execute on function public.definir_discord_convite(text, uuid) from public, anon;
grant  execute on function public.definir_discord_convite(text, uuid) to authenticated;

-- O dono lê o convite junto das outras colunas privadas (definição de 02/11 + discord_convite).
create or replace function public.meu_piloto_privado()
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select jsonb_build_object(
    'teste_plus_ate', p.teste_plus_ate,
    'teste_plus_visto_em', p.teste_plus_visto_em,
    'teste_plus_lembrete_em', p.teste_plus_lembrete_em,
    'exclusao_pedida_em', p.exclusao_pedida_em,
    'equipamento_em', p.equipamento_em,
    'novidade_f1_vista_em', p.novidade_f1_vista_em,
    'novidade_f1_competitiva_vista_em', p.novidade_f1_competitiva_vista_em,
    'plano_apoio_paddock', p.plano_apoio_paddock,
    'novidade_apoio_paddock', p.novidade_apoio_paddock,
    'novidade_apoio_vista_em', p.novidade_apoio_vista_em,
    'novidades_vistas', p.novidades_vistas,
    'discord_convite', p.discord_convite
  )
  from piloto p
  where p.id = auth.uid();
$$;
revoke execute on function public.meu_piloto_privado() from public;
revoke execute on function public.meu_piloto_privado() from anon;
grant execute on function public.meu_piloto_privado() to authenticated;
