-- Redesenho da tela de ranking (seção 21 da especificação, 04/10).
--
-- A visão `ranking` ganha, no fim (os grants da visão continuam valendo):
-- - o banner do perfil (seção 19): banner_caminho, banner_fundo, banner_escurecer;
-- - posicao_divisao: a posição dentro da divisão do piloto;
-- - variacao: a mudança de PI na corrida mais recente do piloto (historico_pi).
--
-- A variação vem de uma função à parte porque a ordem das corridas está em
-- `corrida`, cuja leitura segue a RLS do lobby (corrida de paddock privado não
-- aparece para quem é de fora). A função devolve só o número, sem dizer qual corrida.

create function ultima_variacao_pi(p_piloto uuid) returns numeric
language sql stable security definer set search_path = public as $$
  select h.delta_total
  from historico_pi h
  join corrida c on c.id = h.corrida_id
  where h.piloto_id = p_piloto
  order by c.ordem desc
  limit 1
$$;

revoke execute on function ultima_variacao_pi(uuid) from public, anon;
grant  execute on function ultima_variacao_pi(uuid) to authenticated;

create or replace view ranking with (security_invoker = true) as
select
  rank() over (order by p.pi desc) as posicao,
  p.id, p.psn_id, p.pi, p.divisao, p.ultima_competitiva_em,
  p.pi_atualizado_em,
  p.avatar_caminho,
  p.banner_caminho, p.banner_fundo, p.banner_escurecer,
  rank() over (partition by p.divisao order by p.pi desc) as posicao_divisao,
  ultima_variacao_pi(p.id) as variacao
from piloto p
where p.status_pi = 'estabelecido'
  and p.ultima_competitiva_em >= now() - param('janela_ranking_dias') * interval '1 day';
