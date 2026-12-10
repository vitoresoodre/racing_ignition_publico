-- Quatro arquétipos novos (05/11, seção 70.1a; pedido do Vitor): Vencedor, Relâmpago,
-- Especialista e Piloto de fim de semana. As regras ficam em src/lib/retrospectiva.ts
-- (arquetipoDoPiloto); aqui só os números que elas usam.
--
-- * arquetipo_no_turno passa a devolver também: vitorias, voltas_mais_rapidas, pct.vitorias,
--   pct.vmr, pista (a mais corrida, sem o traçado: {pista, n}) e semana (corridas de seg a dom).
-- * retrospectiva ganha pct.vitorias e pct.vmr (o resto já tinha); o corpo continua igual.

create or replace function arquetipo_no_turno(p_piloto uuid, p_turno integer) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  t turno;
  b record;
  v_total integer;
begin
  select * into t from turno where numero = p_turno;
  select count(*) into v_total from estatisticas_turno_base(p_turno);
  select * into b from estatisticas_turno_base(p_turno) where piloto_id = p_piloto;
  if b.piloto_id is null then return jsonb_build_object('turno', p_turno, 'corridas', 0); end if;
  return (
    with larg as (select * from largadas_entre(t.inicio, t.fim)),
    ganhas as (select piloto_id, sum(largada - posicao) filter (where largada > posicao) as n
               from larg where status = 'FIN' and largada is not null group by piloto_id),
    base as (select * from estatisticas_turno_base(p_turno)),
    minhas as (select coalesce((select n from ganhas where piloto_id = p_piloto), 0) as n),
    eu as (select * from larg where piloto_id = p_piloto)
    select jsonb_build_object(
      'turno', p_turno, 'fechado', t.fechado_em is not null,
      'corridas', b.corridas, 'poles', b.poles, 'voltas', b.voltas, 'dnf', b.dnf, 'dsq', b.dsq,
      'vitorias', b.vitorias, 'voltas_mais_rapidas', b.voltas_mais_rapidas,
      'posicoes_ganhas', (select n from minhas),
      'pct', jsonb_build_object(
        'poles', (select round(100.0 * count(*) filter (where x.poles < b.poles) / greatest(v_total, 1)) from base x),
        'voltas', (select round(100.0 * count(*) filter (where x.voltas < b.voltas) / greatest(v_total, 1)) from base x),
        'vitorias', (select round(100.0 * count(*) filter (where x.vitorias < b.vitorias) / greatest(v_total, 1)) from base x),
        'vmr', (select round(100.0 * count(*) filter (where x.voltas_mais_rapidas < b.voltas_mais_rapidas) / greatest(v_total, 1)) from base x)),
      'pct_ganhas', (select round(100.0 * count(*) filter (where coalesce(g.n, 0) < (select n from minhas)) / greatest(v_total, 1))
                     from base x left join ganhas g on g.piloto_id = x.piloto_id),
      'host', jsonb_build_object('n', (select count(distinct lobby_id) from larg where host_id = p_piloto)),
      'coruja', (select count(*) from eu
                   where extract(hour from horario at time zone 'America/Sao_Paulo') >= 23
                      or extract(hour from horario at time zone 'America/Sao_Paulo') < 5),
      'pista', (select jsonb_build_object('pista', pista, 'n', count(*)) from eu
                group by pista order by count(*) desc, pista limit 1),
      'semana', (select coalesce(jsonb_agg(coalesce(x.n, 0) order by d), '[]') from generate_series(1, 7) d
                 left join (select extract(isodow from horario at time zone 'America/Sao_Paulo')::int as dd, count(*) as n
                            from eu group by 1) x on x.dd = d))
  );
end
$$;
revoke execute on function arquetipo_no_turno(uuid, integer) from public, anon, authenticated;

-- Retrospectiva: os dois percentuais novos no "pct" (mesmo jeito da correção de 20261105060000).
do $$
declare
  v_def  text := pg_get_functiondef('retrospectiva(integer, uuid)'::regprocedure);
  v_novo text;
  v_trecho text := 'round(100.0 * count(*) filter (where b.poles < v_base.poles) / greatest(v_total, 1)) as poles,';
begin
  v_novo := replace(v_def, v_trecho, v_trecho || '
      round(100.0 * count(*) filter (where b.vitorias < v_base.vitorias) / greatest(v_total, 1)) as vitorias,
      round(100.0 * count(*) filter (where b.voltas_mais_rapidas < v_base.voltas_mais_rapidas) / greatest(v_total, 1)) as vmr,');
  if v_novo = v_def then
    raise exception 'retrospectiva(): trecho do pct não encontrado';
  end if;
  execute v_novo;
end
$$;
revoke execute on function retrospectiva(integer, uuid) from public, anon;
grant  execute on function retrospectiva(integer, uuid) to authenticated;
