-- Remove os 10 pilotos de teste criados em 01/10/2026 para testar o print e a contestação
-- (seção 20) no "lobby teste competitivo" do vitorsoodre.
-- Pilotos marcados: e-mail teste-ri-*@racing-ignition.test e ID da PSN Teste_RI_01 a Teste_RI_10
-- (nomes no GT7 iguais aos da foto do grupo: Reni_Live, Nogueira, Rob, ...).
-- Lobbies removidos: todos em que algum deles se inscreveu (inclusive o de host vitorsoodre),
-- com corrida, resultado, prints registrados, leituras, contestações e avisos.
-- O PI não é tocado: a competitiva de teste com o módulo PI desligado não gera PI.
-- Os arquivos dos prints ficam no Storage: o script lista as pastas para apagar em
-- Storage → prints-resultado (o banco não apaga arquivo).
--
-- Uso: npx supabase db query --linked -f supabase/tests/remover_pilotos_teste.sql
-- (ou colar no SQL Editor do Supabase).

do $$
declare
  teste   uuid[] := array(select id from auth.users where email like 'teste-ri-%@racing-ignition.test');
  lobbies uuid[];
  corrs   uuid[];
  pastas  text;
begin
  lobbies := array(select distinct lobby_id from inscricao where piloto_id = any (teste)
                   union select id from lobby where host_id = any (teste));
  corrs := array(select id from corrida where lobby_id = any (lobbies));

  if exists (select 1 from historico_pi where corrida_id = any (corrs)) then
    raise exception 'Alguma corrida desses lobbies gerou PI; é preciso desfazer o PI antes (veja remover_tutorial.sql).';
  end if;

  select string_agg(distinct format('prints-resultado/%s/', lobby_id), ', ') into pastas
  from print_resultado where lobby_id = any (lobbies) and apagado_em is null;

  delete from corrida where id = any (corrs);          -- resultado, contestações e log em cascata
  delete from lobby where id = any (lobbies);          -- inscrições, prints, leituras, código e avisos em cascata
  delete from auth.users where id = any (teste);       -- piloto em cascata
  raise notice 'Removidos % lobbies e % pilotos de teste. Apague no Storage: %',
    coalesce(array_length(lobbies, 1), 0), coalesce(array_length(teste, 1), 0), coalesce(pastas, 'nada');
end $$;
