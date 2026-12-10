-- Teste da página de apresentação antes do login (especificação, seção 64): o parâmetro lido sem login.
--
-- Uso: npx supabase db query --linked -f supabase/tests/apresentacao.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer as mudanças. Sucesso = "OK: apresentação passou".

do $$
declare
  r jsonb;
begin
  -- Começa desligada
  assert (select valor from parametros where chave = 'modulo_apresentacao') = 0, 'modulo_apresentacao começa em 0';

  update parametros set valor = 0 where chave = 'modulo_apresentacao';
  update parametros set valor = 1 where chave = 'modulo_teste_plus';
  update parametros set valor = 30 where chave = 'teste_plus_dias';
  r := apresentacao_publica();
  assert (r ->> 'ligada')::boolean = false, 'com 0, desligada';
  assert (r ->> 'teste_plus_dias')::int = 30, 'dias do teste grátis';

  update parametros set valor = 1 where chave = 'modulo_apresentacao';
  update parametros set valor = 0 where chave = 'modulo_teste_plus';
  r := apresentacao_publica();
  assert (r ->> 'ligada')::boolean, 'com 1, ligada';
  assert (r ->> 'teste_plus_dias')::int = 0, 'sem o teste grátis, 0 dias';

  -- Sem login (anon) a função responde; a tabela de parâmetros continua fechada
  assert has_function_privilege('anon', 'apresentacao_publica()', 'execute'), 'anon executa a função';
  assert has_function_privilege('authenticated', 'apresentacao_publica()', 'execute'), 'logado executa a função';
  assert not has_table_privilege('anon', 'parametros', 'select'), 'anon continua sem ler a tabela parametros';

  raise exception 'OK: apresentação passou';
end $$;
