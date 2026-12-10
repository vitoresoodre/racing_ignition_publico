-- Racing Ignition — data da última atualização do PI de cada piloto
--
-- O ranking mostra quando o PI de cada piloto mudou pela última vez e, no
-- topo, a atualização mais recente da lista. A coluna é mantida por um
-- gatilho: qualquer mudança de PI (processamento, reprocessamento ou anulação)
-- grava o horário.

alter table piloto add column pi_atualizado_em timestamptz;

-- Preenche com o processamento da última corrida de cada piloto.
update piloto p set pi_atualizado_em = u.quando
from (
  select h.piloto_id, max(c.pi_processado_em) as quando
  from historico_pi h
  join corrida c on c.id = h.corrida_id
  group by h.piloto_id
) u
where u.piloto_id = p.id;

create function marcar_pi_atualizado() returns trigger
language plpgsql set search_path = public as $$
begin
  if new.pi is distinct from old.pi then
    new.pi_atualizado_em := now();
  end if;
  return new;
end
$$;

revoke execute on function marcar_pi_atualizado() from public, anon, authenticated;

create trigger piloto_pi_atualizado
  before update of pi on piloto
  for each row execute function marcar_pi_atualizado();

-- Ranking com a data (coluna nova no fim; os grants da visão continuam valendo).
create or replace view ranking with (security_invoker = true) as
select
  rank() over (order by p.pi desc) as posicao,
  p.id, p.psn_id, p.pi, p.divisao, p.ultima_competitiva_em,
  p.pi_atualizado_em
from piloto p
where p.status_pi = 'estabelecido'
  and p.ultima_competitiva_em >= now() - param('janela_ranking_dias') * interval '1 day';
