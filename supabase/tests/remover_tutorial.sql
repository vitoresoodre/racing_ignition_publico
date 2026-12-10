-- Remove os lobbies de tutorial e os pilotos de teste criados para gravá-los (27/09/2026).
-- Pilotos marcados: e-mail tutorial*@racing-ignition.test e ID da PSN começando com "Tut_".
-- Lobbies removidos: todos em que algum piloto de tutorial se inscreveu (inclusive o de host vitorsoodre).
-- Piloto real que correu com eles volta ao estado de antes (PI, corridas, divisão, faltas),
-- desde que não tenha corrida competitiva depois; senão o script para sem apagar nada.
--
-- Uso: npx supabase db query --linked -f supabase/tests/remover_tutorial.sql
-- (ou colar no SQL Editor do Supabase).

do $$
declare
  tut     uuid[] := array(select id from auth.users where email like 'tutorial%@racing-ignition.test');
  lobbies uuid[];
  corrs   uuid[];
  r       record;
begin
  lobbies := array(select distinct lobby_id from inscricao where piloto_id = any (tut)
                   union select id from lobby where host_id = any (tut));
  corrs := array(select id from corrida where lobby_id = any (lobbies));

  -- Pilotos reais: desfaz o PI das corridas de tutorial (usa o "antes" da primeira delas).
  for r in
    select distinct on (h.piloto_id) h.*
    from historico_pi h join corrida c on c.id = h.corrida_id
    where h.corrida_id = any (corrs) and h.piloto_id <> all (tut)
    order by h.piloto_id, c.ordem
  loop
    if exists (select 1 from historico_pi h join corrida c on c.id = h.corrida_id
               where h.piloto_id = r.piloto_id and c.id <> all (corrs)
                 and c.ordem > (select ordem from corrida where id = r.corrida_id)) then
      raise exception 'Piloto % tem corrida real depois do tutorial; é preciso reprocessar o PI.', r.piloto_id;
    end if;
    update piloto set pi = r.pi_antes, status_pi = r.status_pi_antes,
                      corridas_competitivas = r.corridas_competitivas_antes, divisao = r.divisao_antes,
                      faltas = r.faltas_antes, ultima_competitiva_em = r.ultima_competitiva_em_antes
    where id = r.piloto_id;
  end loop;

  delete from corrida where id = any (corrs);          -- resultado, histórico e log em cascata
  delete from lobby where id = any (lobbies);          -- inscrições, código e avisos em cascata
  delete from auth.users where id = any (tut);         -- piloto em cascata
  -- Quem ficou sem histórico perde a data de "PI atualizado" (o gatilho a marcou na restauração).
  update piloto p set pi_atualizado_em = null
  where pi_atualizado_em is not null and not exists (select 1 from historico_pi h where h.piloto_id = p.id);
  raise notice 'Removidos % lobbies e % pilotos de tutorial.',
    coalesce(array_length(lobbies, 1), 0), coalesce(array_length(tut, 1), 0);
end $$;
