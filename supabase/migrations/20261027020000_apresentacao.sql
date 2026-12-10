-- Página de apresentação antes do login (seção 64, 27/10, pedido do Vitor).
-- modulo_apresentacao: 0 = desligada ("/" sem login vai para entrar, como antes);
-- 1 = quem não está logado e abre "/" vê a apresentação. Começa em 0.
-- A página é lida sem login, por isso a função pública abaixo (sem acesso à tabela parametros).

insert into parametros (chave, valor, descricao) values
  ('modulo_apresentacao', 0, 'Página de apresentação antes do login: 0 = desligada (vai para entrar), 1 = quem não está logado vê a apresentação em "/"');

-- O que a apresentação precisa sem login: se está ligada e quantos dias de Piloto Plus a
-- conta nova ganha (0 com o teste grátis desligado, seção 29.7), para o texto do fechamento.
create function apresentacao_publica() returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'ligada', coalesce(param('modulo_apresentacao'), 0) >= 1,
    'teste_plus_dias', case when coalesce(param('modulo_teste_plus'), 0) >= 1 then coalesce(param('teste_plus_dias'), 0) else 0 end
  )
$$;
revoke execute on function apresentacao_publica() from public;
grant  execute on function apresentacao_publica() to anon;
grant  execute on function apresentacao_publica() to authenticated;
