-- Plano Piloto (grátis) sem competitiva pública e sem corrida em dupla (23/10, revisão do Vitor na
-- planilha dos tipos de usuário, aba 2; seções 29.2 e 35 da especificação). Como as outras cotas, só
-- vale com modulo_planos = 1: até a cobrança começar, nada muda para ninguém.
--
-- 1. `lobby_competitiva_dia_piloto` de 1 para 0: o Piloto não cria competitiva pública
--    (exigir_cota_lobby já responde "Criar competitiva é do plano Piloto Plus em diante.").
-- 2. Corrida em dupla por plano, como o multiclasse: `corrida_time_<plano>` (1 cria, 0 não cria; sem
--    parâmetro, cria). O gatilho `lobby_time_conferir` barra na criação; o administrador fica de fora.

update parametros set valor = 0 where chave = 'lobby_competitiva_dia_piloto';

insert into parametros (chave, valor, descricao) values
  ('corrida_time_piloto',     0, 'Plano Piloto cria corrida em dupla (só com modulo_planos = 1)'),
  ('corrida_time_plus',       1, 'Plano Piloto Plus cria corrida em dupla (só com modulo_planos = 1)'),
  ('corrida_time_elite',      1, 'Plano Piloto Elite cria corrida em dupla (só com modulo_planos = 1)'),
  ('corrida_time_lider',      1, 'Plano Líder do Paddock cria corrida em dupla (só com modulo_planos = 1)'),
  ('corrida_time_lider_plus', 1, 'Plano Líder do Paddock Plus cria corrida em dupla (só com modulo_planos = 1)');

create function lobby_time_conferir() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  v_cota numeric;
begin
  if new.formato_time is null then
    return new;
  end if;
  v_cota := cota_plano(coalesce(new.criado_por, new.host_id), 'corrida_time');
  if v_cota is not null and v_cota < 1 then
    raise exception 'A corrida em dupla é do plano Piloto Plus em diante.';
  end if;
  return new;
end
$$;

create trigger lobby_time_conferir before insert on lobby
  for each row execute function lobby_time_conferir();

revoke execute on function lobby_time_conferir() from public, anon, authenticated;
