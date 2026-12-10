-- Tela de novidade do lobby de F1 (seção 62.9, 26/10, pedido do Vitor): aparece uma vez por
-- cima do app, com a raposa no carro de Fórmula. Quando o piloto fecha, fica marcado aqui
-- (vale em todos os aparelhos, como o teste_plus_visto_em).

alter table piloto add column novidade_f1_vista_em timestamptz;

create function marcar_novidade_f1_vista() returns void
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is null then
    raise exception 'Entre na sua conta.';
  end if;
  update piloto set novidade_f1_vista_em = coalesce(novidade_f1_vista_em, now()) where id = auth.uid();
end $$;

revoke execute on function marcar_novidade_f1_vista() from public, anon;
grant  execute on function marcar_novidade_f1_vista() to authenticated;
