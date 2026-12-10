-- Competitiva de F1 liberada para todos (seção 62.11, 28/10, pedido do Vitor) e a tela da novidade:
-- aparece uma vez por cima do app, com a raposa no carro de Fórmula (como a da seção 62.9).
-- Quem ainda não viu a novidade da F1 vê só ela (o texto já fala da competitiva): fechar marca as duas.

update parametros set valor = 1 where chave = 'modulo_f1_competitiva';

alter table piloto add column novidade_f1_competitiva_vista_em timestamptz;

create function marcar_novidade_f1_competitiva_vista() returns void
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then
    raise exception 'Entre na sua conta.';
  end if;
  update piloto set novidade_f1_competitiva_vista_em = coalesce(novidade_f1_competitiva_vista_em, now()) where id = auth.uid();
end $$;

revoke execute on function marcar_novidade_f1_competitiva_vista() from public, anon;
grant  execute on function marcar_novidade_f1_competitiva_vista() to authenticated;

CREATE OR REPLACE FUNCTION public.marcar_novidade_f1_vista()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if auth.uid() is null then
    raise exception 'Entre na sua conta.';
  end if;
  update piloto set novidade_f1_vista_em = coalesce(novidade_f1_vista_em, now()),
                    novidade_f1_competitiva_vista_em = coalesce(novidade_f1_competitiva_vista_em, now())
  where id = auth.uid();
end
$function$;
