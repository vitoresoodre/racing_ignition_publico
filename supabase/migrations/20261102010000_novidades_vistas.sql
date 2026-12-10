-- Seção 6.2 (02/11): tela de novidade genérica. Cada novidade tem uma chave (no site, em
-- src/lib/novidades.ts); o piloto que fecha a tela fica marcado em `piloto.novidades_vistas`
-- ({"chave": "quando"}), sem precisar de coluna nova a cada novidade. A primeira é a dos traçados
-- (seção 66). A coluna é privada: o piloto lê pela `meu_piloto_privado()`.

alter table piloto add column novidades_vistas jsonb not null default '{}'::jsonb;

create function public.marcar_novidade_vista(p_chave text) returns void
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then
    raise exception 'Faça login.';
  end if;
  if p_chave is null or p_chave !~ '^[a-z0-9_]{1,40}$' then
    raise exception 'Novidade inválida.';
  end if;
  update piloto
     set novidades_vistas = novidades_vistas || jsonb_build_object(p_chave, coalesce(novidades_vistas -> p_chave, to_jsonb(now())))
   where id = auth.uid();
end $$;

revoke execute on function public.marcar_novidade_vista(text) from public, anon;
grant  execute on function public.marcar_novidade_vista(text) to authenticated;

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
    'novidades_vistas', p.novidades_vistas
  )
  from piloto p
  where p.id = auth.uid();
$$;
revoke execute on function public.meu_piloto_privado() from public;
revoke execute on function public.meu_piloto_privado() from anon;
grant execute on function public.meu_piloto_privado() to authenticated;
