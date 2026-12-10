-- Retrospectiva do turno (seção 69, 04/11): a história do turno de cada piloto, em cartões.
--
-- retrospectiva(p_turno, p_piloto) devolve um jsonb com os números do piloto no turno (corridas,
-- tempo na pista, pista do turno, horário, rival, melhor corrida, ultrapassagens, jornada do PI,
-- números, dono da sala, percentis) e os da comunidade. Calculada na leitura; nada é guardado.
--
-- Quem vê: o administrador sempre (p_piloto escolhe outro piloto, para conferir). Os outros só
-- com `modulo_retrospectiva` = 1 e o turno fechado, e só do Piloto Plus para cima (com
-- `modulo_planos` = 1); no plano Piloto volta só o convite (`bloqueado`, com o número de corridas).

insert into parametros (chave, valor, descricao) values
  ('modulo_retrospectiva', 0, 'Retrospectiva do turno (seção 69): 0 só o administrador; 1 todos do Plus para cima, depois do fechamento'),
  ('retrospectiva_turno', 1, 'Retrospectiva (seção 69): o turno que a tela mostra')
on conflict (chave) do nothing;

-- Minutos de corrida de uma largada: por tempo, os minutos; por voltas, voltas × a melhor volta do
-- piloto (+4%) ou a volta de referência da pista; sem os dois, 30 min.
create function retrospectiva_minutos(p_cfg jsonb, p_pista text, p_melhor_volta_ms integer) returns numeric
language sql stable security definer set search_path = public as $$
  select case
    when p_cfg ->> 'minutos' ~ '^\d+$' then (p_cfg ->> 'minutos')::numeric
    when p_cfg ->> 'voltas' ~ '^\d+$' then (p_cfg ->> 'voltas')::numeric
         * coalesce(p_melhor_volta_ms * 1.04 / 1000, pista_volta_s(p_pista)) / 60
    else 30
  end
$$;
revoke execute on function retrospectiva_minutos(jsonb, text, integer) from public, anon, authenticated;

create function retrospectiva(p_turno integer default null, p_piloto uuid default null) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_admin  boolean := eh_administrador();
  v_turno  integer := coalesce(p_turno, param('retrospectiva_turno')::integer);
  v_eu     uuid := case when p_piloto is not null and eh_administrador() then p_piloto else auth.uid() end;
  t        turno;
  v_psn    text;
  v_base   record;
  v_total  integer;
  v_out    jsonb;
begin
  if v_eu is null then raise exception 'Entre na sua conta.'; end if;
  select * into t from turno where numero = v_turno;
  if t.numero is null then raise exception 'Turno % não existe.', v_turno; end if;
  if not v_admin and (param('modulo_retrospectiva') < 1 or t.fechado_em is null) then
    raise exception 'A retrospectiva deste turno ainda não abriu.';
  end if;
  select psn_id into v_psn from piloto where id = v_eu;

  -- Base de todos (para os percentis) e a do piloto.
  create temp table if not exists rt_base on commit drop as select * from estatisticas_turno_base(v_turno) limit 0;
  delete from rt_base;
  insert into rt_base select * from estatisticas_turno_base(v_turno);
  select count(*) into v_total from rt_base;
  select * into v_base from rt_base where piloto_id = v_eu;

  if not v_admin and param('modulo_planos') >= 1 and plano_vigente(v_eu) = 'piloto' then
    return jsonb_build_object('bloqueado', true, 'turno', v_turno, 'psn', v_psn,
                              'corridas', coalesce(v_base.corridas, 0));
  end if;
  if v_base.piloto_id is null or v_base.corridas = 0 then
    return jsonb_build_object('bloqueado', false, 'turno', v_turno, 'psn', v_psn, 'corridas', 0);
  end if;

  -- Largadas do turno (corrida principal), com o lobby.
  create temp table if not exists rt_larg (
    corrida_id uuid, lobby_id uuid, nome text, pista text, horario timestamptz, tipo tipo_corrida,
    host_id uuid, cfg jsonb, piloto_id uuid, posicao integer, status status_resultado,
    largada integer, classe text, melhor_volta_ms integer
  ) on commit drop;
  delete from rt_larg;
  insert into rt_larg
  select c.id, l.id, l.nome, split_part(l.pista, ' · ', 1), l.horario_largada, c.tipo_final, l.host_id,
         l.configuracoes, r.piloto_id, r.posicao, r.status, r.posicao_largada, coalesce(r.classe, ''), r.melhor_volta_ms
  from lobby l
  join corrida c on c.lobby_id = l.id
  join resultado_corrida r on r.corrida_id = c.id
  where l.estado <> 'cancelado' and l.horario_largada >= t.inicio and l.horario_largada < t.fim;

  with
  eu as (select * from rt_larg where piloto_id = v_eu and status <> 'DNS'),
  pct as (
    select
      round(100.0 * count(*) filter (where b.corridas < v_base.corridas) / greatest(v_total, 1)) as corridas,
      round(100.0 * count(*) filter (where b.voltas < v_base.voltas) / greatest(v_total, 1)) as voltas,
      round(100.0 * count(*) filter (where b.poles < v_base.poles) / greatest(v_total, 1)) as poles,
      1 + count(*) filter (where b.corridas > v_base.corridas) as pos_corridas,
      1 + count(*) filter (where b.poles > v_base.poles) as pos_poles,
      1 + count(*) filter (where b.pi_turno > v_base.pi_turno) as pos_pi
    from rt_base b
  ),
  ganhas as (
    select piloto_id, sum(largada - posicao) filter (where largada > posicao) as n
    from rt_larg where status = 'FIN' and largada is not null and piloto_id is not null group by piloto_id
  ),
  pista_fav as (
    select e.pista, count(*) as n, min(e.posicao) filter (where e.status = 'FIN') as melhor,
           (select count(distinct x.lobby_id) from rt_larg x where x.pista = e.pista) as no_site
    from eu e group by e.pista order by count(*) desc, min(e.posicao) filter (where e.status = 'FIN') nulls last limit 1
  ),
  semana as (
    select coalesce(jsonb_agg(coalesce(n, 0) order by d), '[]') as v from generate_series(1, 7) d
    left join (select extract(isodow from horario at time zone 'America/Sao_Paulo')::int as dd, count(*) as n from eu group by 1) x on x.dd = d
  ),
  hora as (
    select coalesce(jsonb_agg(coalesce(n, 0) order by h), '[]') as v from generate_series(0, 23) h
    left join (select extract(hour from horario at time zone 'America/Sao_Paulo')::int as hh, count(*) as n from eu group by 1) x on x.hh = h
  ),
  duelos as (
    select o.piloto_id, count(*) as n,
           count(*) filter (where m.status = 'FIN' and (o.status <> 'FIN' or m.posicao < o.posicao)) as eu,
           count(*) filter (where o.status = 'FIN' and (m.status <> 'FIN' or o.posicao < m.posicao)) as ele
    from eu m join rt_larg o on o.corrida_id = m.corrida_id and o.piloto_id is not null and o.piloto_id <> v_eu
                             and o.status <> 'DNS' and o.classe = m.classe
    group by o.piloto_id
  ),
  -- Rival: entre os que mais dividiram o grid com o piloto (ao menos metade do máximo), o placar
  -- mais equilibrado. Freguês: o placar mais folgado sem nenhuma derrota (outro piloto).
  rival as (
    select d.*, p.psn_id from duelos d join piloto p on p.id = d.piloto_id
    where d.n >= greatest(3, (select max(n) from duelos) / 2.0)
    order by abs(d.eu - d.ele), d.n desc, d.eu desc limit 1
  ),
  fregues as (
    select d.*, p.psn_id from duelos d join piloto p on p.id = d.piloto_id
    where d.ele = 0 and d.eu >= 5 and d.piloto_id is distinct from (select piloto_id from rival)
    order by d.eu desc limit 1
  ),
  melhor as (
    select e.nome, e.pista, e.horario, e.posicao, e.largada, e.status, h.delta_total,
           (select count(*) from rt_larg x where x.corrida_id = e.corrida_id and x.status <> 'DNS') as grid
    from eu e join historico_pi h on h.corrida_id = e.corrida_id and h.piloto_id = v_eu
    order by h.delta_total desc limit 1
  ),
  escalada as (
    select pista, largada, posicao from eu where status = 'FIN' and largada > posicao
    order by largada - posicao desc, horario limit 1
  ),
  vitoria as (
    select pista, largada = 1 as da_pole from eu where status = 'FIN' and posicao = 1 order by horario limit 1
  ),
  curva as (
    select h.pi_antes, h.pi_depois, c.ordem
    from historico_pi h join corrida c on c.id = h.corrida_id
    where h.piloto_id = v_eu and c.id in (select corrida_id from rt_larg)
  ),
  hosts as (
    select host_id, count(distinct lobby_id) as n from rt_larg group by host_id
  ),
  com as (
    select count(distinct corrida_id) as corridas,
           count(distinct piloto_id) filter (where status <> 'DNS') as pilotos,
           round(sum(retrospectiva_minutos(cfg, pista, melhor_volta_ms)) filter (where status <> 'DNS' and piloto_id is not null)) as minutos
    from rt_larg
  )
  select jsonb_build_object(
    'bloqueado', false,
    'turno', v_turno, 'inicio', t.inicio, 'fim', t.fim, 'fechado', t.fechado_em is not null,
    'psn', v_psn,
    'corridas', v_base.corridas, 'competitivas', v_base.competitivas, 'amistosas', v_base.amistosas,
    'vitorias', v_base.vitorias, 'podios', v_base.podios, 'melhor_posicao', v_base.melhor_posicao,
    'media_posicao', v_base.media_posicao, 'dnf', v_base.dnf, 'dsq', v_base.dsq, 'dns', v_base.dns,
    'voltas', v_base.voltas, 'voltas_mais_rapidas', v_base.voltas_mais_rapidas, 'poles', v_base.poles,
    'pi_turno', v_base.pi_turno,
    'minutos', (select round(sum(retrospectiva_minutos(cfg, pista, melhor_volta_ms))) from eu),
    'coruja', (select count(*) from eu where extract(hour from horario at time zone 'America/Sao_Paulo') >= 23
                                         or extract(hour from horario at time zone 'America/Sao_Paulo') < 5),
    'total_pilotos', v_total,
    'pct', (select to_jsonb(x) from pct x),
    'pct_ganhas', (select round(100.0 * count(*) filter (where coalesce(g.n, 0) < coalesce((select n from ganhas where piloto_id = v_eu), 0))
                                / greatest(v_total, 1)) from rt_base b left join ganhas g on g.piloto_id = b.piloto_id),
    'posicoes_ganhas', coalesce((select n from ganhas where piloto_id = v_eu), 0),
    'pista', (select to_jsonb(pf) from pista_fav pf),
    'semana', (select v from semana), 'hora', (select v from hora),
    'rival', (select jsonb_build_object('psn', psn_id, 'n', n, 'eu', eu, 'ele', ele) from rival),
    'fregues', (select jsonb_build_object('psn', psn_id, 'n', n, 'eu', eu) from fregues),
    'melhor_corrida', (select to_jsonb(x) from melhor x),
    'escalada', (select to_jsonb(x) from escalada x),
    'vitoria', (select to_jsonb(x) from vitoria x),
    'pi', jsonb_build_object(
      'curva', (select coalesce(jsonb_agg(pi_depois order by ordem), '[]') from curva),
      'inicio', (select pi_antes from curva order by ordem limit 1),
      'fim', (select pi_depois from curva order by ordem desc limit 1),
      'max', (select max(pi_depois) from curva)),
    'divisao_inicio', coalesce(
      (select divisao_nova from turno_classificacao where turno_numero = v_turno - 1 and piloto_id = v_eu),
      (select h.divisao_antes from historico_pi h join corrida c on c.id = h.corrida_id
        where h.piloto_id = v_eu and c.id in (select corrida_id from rt_larg) order by c.ordem limit 1)),
    'divisao_fim', coalesce(
      (select divisao_nova from turno_classificacao where turno_numero = v_turno and piloto_id = v_eu),
      (select divisao from piloto where id = v_eu)),
    'fechamento', (select jsonb_build_object('posicao', posicao, 'total', total, 'percentual', percentual)
                   from turno_classificacao where turno_numero = v_turno and piloto_id = v_eu),
    'host', jsonb_build_object(
      'n', coalesce((select n from hosts where host_id = v_eu), 0),
      'pos', 1 + (select count(*) from hosts where n > coalesce((select n from hosts where host_id = v_eu), 0)),
      'top', (select coalesce(jsonb_agg(jsonb_build_object('psn', p.psn_id, 'n', h.n) order by h.n desc, p.psn_id), '[]')
              from (select * from hosts order by n desc limit 3) h join piloto p on p.id = h.host_id)),
    'comunidade', jsonb_build_object(
      'corridas', (select corridas from com), 'pilotos', (select pilotos from com),
      'minutos', (select minutos from com), 'voltas', (select sum(voltas) from rt_base),
      'pista', (select jsonb_build_object('nome', pista, 'n', count(distinct lobby_id)) from rt_larg
                group by pista order by count(distinct lobby_id) desc limit 1),
      'dia', (select extract(isodow from horario at time zone 'America/Sao_Paulo')::int from rt_larg
              group by 1 order by count(distinct lobby_id) desc limit 1),
      'hora', (select extract(hour from horario at time zone 'America/Sao_Paulo')::int from rt_larg
               group by 1 order by count(distinct lobby_id) desc limit 1),
      'mais_corridas', (select jsonb_build_object('psn', psn_id, 'n', corridas) from rt_base order by corridas desc, vitorias desc limit 1),
      'rei_vmr', (select jsonb_build_object('psn', psn_id, 'n', voltas_mais_rapidas) from rt_base
                  where voltas_mais_rapidas > 0 order by voltas_mais_rapidas desc, corridas limit 1),
      'escalada', (select jsonb_build_object('psn', p.psn_id, 'pista', x.pista, 'largada', x.largada, 'posicao', x.posicao)
                   from rt_larg x join piloto p on p.id = x.piloto_id
                   where x.status = 'FIN' and x.largada > x.posicao order by x.largada - x.posicao desc, x.horario limit 1),
      'duelo', (select jsonb_build_object('a', pa.psn_id, 'b', pb.psn_id, 'n', count(*))
                from rt_larg a join rt_larg b on a.corrida_id = b.corrida_id and a.piloto_id < b.piloto_id
                  and a.status <> 'DNS' and b.status <> 'DNS' and a.classe = b.classe
                join piloto pa on pa.id = a.piloto_id join piloto pb on pb.id = b.piloto_id
                group by pa.psn_id, pb.psn_id order by count(*) desc limit 1))
  ) into v_out;
  return v_out;
end
$$;

revoke execute on function retrospectiva(integer, uuid) from public, anon;
grant  execute on function retrospectiva(integer, uuid) to authenticated;
