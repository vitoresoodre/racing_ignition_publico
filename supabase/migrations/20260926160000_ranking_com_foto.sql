-- Racing Ignition — ranking traz a foto do piloto (coluna nova no fim; os grants da visão continuam valendo)

create or replace view ranking with (security_invoker = true) as
select
  rank() over (order by p.pi desc) as posicao,
  p.id, p.psn_id, p.pi, p.divisao, p.ultima_competitiva_em,
  p.pi_atualizado_em,
  p.avatar_caminho
from piloto p
where p.status_pi = 'estabelecido'
  and p.ultima_competitiva_em >= now() - param('janela_ranking_dias') * interval '1 day';
