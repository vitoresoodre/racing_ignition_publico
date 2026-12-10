-- Tela da novidade do plano pelo apoio (seção 29.9a; 29/10, pedido do Vitor): uma vez, por cima do app,
-- para os apoiadores do paddock que dá plano e para o líder dele.
--
-- - `piloto.novidade_apoio_paddock`: paddock da novidade a mostrar (null = nada a mostrar).
--   Fechar a tela (`marcar_novidade_apoio_vista`) limpa e grava `novidade_apoio_vista_em`.
-- - Quem vira apoiador depois, num paddock que dá plano, também recebe a tela (gatilho de sempre).
-- - Agora: os apoiadores do Paddock Exemplo e o líder dele.

alter table piloto add column novidade_apoio_paddock uuid references paddock (id) on delete set null,
                   add column novidade_apoio_vista_em timestamptz;

create function marcar_novidade_apoio_vista() returns void
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then
    raise exception 'Entre na sua conta.';
  end if;
  update piloto set novidade_apoio_paddock = null, novidade_apoio_vista_em = now() where id = auth.uid();
end $$;

revoke execute on function marcar_novidade_apoio_vista() from public, anon;
grant  execute on function marcar_novidade_apoio_vista() to authenticated;

CREATE OR REPLACE FUNCTION public.paddock_membro_plano_apoio()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if tg_op = 'DELETE' then
    perform plano_recalcular(old.piloto_id);
    return old;
  end if;
  if tg_op = 'INSERT' or new.apoiador_em is distinct from old.apoiador_em then
    perform plano_recalcular(new.piloto_id);
    -- Virou apoiador de um paddock que dá plano: a tela da novidade (seção 29.9a).
    if new.apoiador_em is not null and (tg_op = 'INSERT' or old.apoiador_em is null)
       and exists (select 1 from paddock where id = new.paddock_id and plano_apoiador is not null and estado = 'ativo') then
      update piloto set novidade_apoio_paddock = new.paddock_id where id = new.piloto_id;
    end if;
  end if;
  return new;
end
$function$;

-- Paddock Exemplo: apoiadores e líder.
update piloto set novidade_apoio_paddock = '00000000-0000-0000-0000-000000000000'
where id in (select piloto_id from paddock_membro
             where paddock_id = '00000000-0000-0000-0000-000000000000' and (apoiador_em is not null or papel = 'lider'));
