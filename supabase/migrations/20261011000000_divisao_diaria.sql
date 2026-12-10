-- Divisões atualizadas todo dia (pedido do Vitor em 11/10; seção 30.13 da especificação;
-- cálculo do PI 4.2).
--
-- Até aqui a divisão só mudava no fechamento do turno (30 dias): o PI andava a cada
-- corrida e a divisão ficava parada. Agora o relógio (tick) refaz a classificação por
-- decil uma vez por dia, na hora do parâmetro `divisao_diaria_hora` (Brasília), com o PI
-- do momento e a mesma conta do fechamento (fatias, desempates, Top X%). Quem mudou de
-- divisão é avisado; quem saiu do ranking fica sem divisão.
--
-- O turno não muda: no fechamento continua a classificação gravada em
-- `turno_classificacao` (o selo do perfil) e o reinício suave do PI.
-- `divisao_diaria` = 0 volta ao modelo anterior (divisão só no fechamento).

insert into parametros (chave, valor, descricao) values
  ('divisao_diaria',      1, 'Divisões: 1 = atualizadas todo dia por decil, com o PI do momento (desde 11/10); 0 = só no fechamento do turno'),
  ('divisao_diaria_hora', 4, 'Hora do dia (Brasília, 0 a 23) da atualização diária das divisões');

update parametros set valor = 4.2 where chave = 'versao_calculo_pi';

-- Última atualização diária das divisões no turno aberto.
alter table turno add column divisoes_em timestamptz;

-- "Top X%" do piloto na última classificação (diária ou do fechamento).
alter table piloto add column divisao_percentual smallint check (divisao_percentual between 1 and 100);

update piloto p set divisao_percentual = tc.percentual
from turno_classificacao tc
where tc.piloto_id = p.id and p.divisao is not null
  and tc.turno_numero = (select max(numero) from turno where fechado_em is not null);

-- Quem está no ranking agora, na ordem da classificação: PI e os desempates da seção 30.5
-- (corridas no turno, resultado médio, quem chegou antes ao PI). p_ordem_inicio é a última
-- corrida antes do turno.
create function ranking_ordem(p_ordem_inicio bigint)
returns table (piloto_id uuid, posicao integer, total integer, pi numeric, divisao divisao,
               corridas_turno integer, resultado_medio numeric)
language sql stable set search_path = public as $$
  select p.id, row_number() over (order by p.pi desc, s.corridas_turno desc, s.resultado_medio asc nulls last,
                                           p.pi_atualizado_em asc nulls first, p.id)::integer,
         (count(*) over ())::integer, p.pi, p.divisao, s.corridas_turno, s.resultado_medio
  from piloto p
  cross join lateral (
    select count(*)::integer as corridas_turno,
           round(avg(case when r.status = 'FIN' then least(r.posicao, n.participantes) else n.participantes end
                     ::numeric / n.participantes), 4) as resultado_medio
    from resultado_corrida r
    join corrida c on c.id = r.corrida_id
    cross join lateral (
      select count(*) as participantes from resultado_corrida rr
      where rr.corrida_id = c.id and rr.status <> 'DNS'
    ) n
    where r.piloto_id = p.id and r.status <> 'DNS'
      and c.modo_pi = 'completo' and c.ordem > p_ordem_inicio
  ) s
  where piloto_no_ranking(p.removido_em, p.ultima_competitiva_em, p.corridas_competitivas, p.status_pi)
$$;

-- Igual a 20261006010000, com a ordem em ranking_ordem e o Top X% gravado no piloto.
create or replace function turno_classificar(p_numero integer, p_ordem_inicio bigint) returns integer
language plpgsql security definer set search_path = public as $$
declare
  v_total integer;
begin
  insert into turno_classificacao (
    turno_numero, piloto_id, posicao, total, pi_fechamento, decil, percentual,
    divisao_anterior, divisao_nova, corridas_turno, resultado_medio)
  select p_numero, x.piloto_id, x.posicao, x.total, x.pi,
         ceil(x.posicao * 10.0 / x.total), ceil(x.posicao * 100.0 / x.total),
         x.divisao, divisao_por_decil(x.posicao, x.total),
         x.corridas_turno, x.resultado_medio
  from ranking_ordem(p_ordem_inicio) x;
  get diagnostics v_total = row_count;

  create temp table if not exists turno_sem_divisao (piloto_id uuid primary key, divisao_anterior divisao) on commit drop;
  delete from turno_sem_divisao where true;
  insert into turno_sem_divisao
  select p.id, p.divisao from piloto p
  where p.divisao is not null and p.removido_em is null
    and not exists (select 1 from turno_classificacao tc where tc.turno_numero = p_numero and tc.piloto_id = p.id);

  update piloto p set divisao = tc.divisao_nova, divisao_percentual = tc.percentual
  from turno_classificacao tc
  where tc.turno_numero = p_numero and tc.piloto_id = p.id
    and (p.divisao is distinct from tc.divisao_nova or p.divisao_percentual is distinct from tc.percentual);

  update piloto set divisao = null, divisao_percentual = null
  where (divisao is not null or divisao_percentual is not null)
    and not exists (select 1 from turno_classificacao tc where tc.turno_numero = p_numero and tc.piloto_id = piloto.id);

  return v_total;
end
$$;

-- Atualização diária das divisões (seção 30.13): uma vez por dia, depois da hora marcada,
-- com a fila do PI vazia. O fechamento do turno conta como a atualização daquele dia.
create function divisao_atualizar() returns void
language plpgsql security definer set search_path = public as $$
declare
  t        turno;
  v_hora   interval := param('divisao_diaria_hora') * interval '1 hour';
  v_devida timestamptz;
  lin      record;
begin
  if param('modo_divisao') <> 1 or param('divisao_diaria') <> 1 then
    return;
  end if;
  select * into t from turno where fechado_em is null;
  if not found then
    return;
  end if;
  -- A última virada da hora marcada, no horário de Brasília.
  v_devida := (date_trunc('day', (now() at time zone 'America/Sao_Paulo') - v_hora) + v_hora)
              at time zone 'America/Sao_Paulo';
  if greatest(t.divisoes_em, (select max(fechado_em) from turno)) >= v_devida then
    return;
  end if;

  perform travar_fila_pi();
  select * into t from turno where numero = t.numero and fechado_em is null for update;
  if not found or t.divisoes_em >= v_devida then
    return;
  end if;
  if exists (select 1 from corrida where pi_processado_em is null)
     or exists (select 1 from pi_evento where aplicado_em is null) then
    return;
  end if;

  -- Quem está no ranking: divisão e Top X% da posição de agora; aviso só para quem mudou.
  for lin in
    with o as materialized (
      select r.piloto_id, r.divisao as anterior, divisao_por_decil(r.posicao, r.total) as nova,
             ceil(r.posicao * 100.0 / r.total)::smallint as percentual
      from ranking_ordem(t.ordem_inicio) r
    ),
    gravado as (
      update piloto p set divisao = o.nova, divisao_percentual = o.percentual
      from o
      where p.id = o.piloto_id
        and (p.divisao is distinct from o.nova or p.divisao_percentual is distinct from o.percentual)
    )
    select * from o where o.anterior is distinct from o.nova
  loop
    perform notificar(lin.piloto_id, 'turno_fechado', null,
      format('Divisões atualizadas: você %s (Top %s%%).', frase_divisao(lin.anterior, lin.nova), lin.percentual));
  end loop;

  -- Quem está fora do ranking fica sem divisão.
  for lin in
    update piloto p set divisao = null, divisao_percentual = null
    from (select a.id, a.divisao as anterior from piloto a
          where (a.divisao is not null or a.divisao_percentual is not null)
            and piloto_no_ranking(a.removido_em, a.ultima_competitiva_em, a.corridas_competitivas, a.status_pi) is not true) x
    where p.id = x.id
    returning p.id, p.removido_em, x.anterior
  loop
    if lin.anterior is not null and lin.removido_em is null then
      perform notificar(lin.id, 'turno_fechado', null,
        format('Divisões atualizadas: você ficou fora do ranking (sem competitiva nos últimos %s dias) e saiu da %s. Corra uma competitiva para voltar ao ranking e ganhar divisão.',
               param('janela_ranking_dias'), nome_divisao(lin.anterior)));
    end if;
  end loop;

  update turno set divisoes_em = now() where numero = t.numero;
end
$$;

-- Do tick: igual a 20261005070000, mais a atualização diária das divisões.
create or replace function turno_tick() returns void
language plpgsql security definer set search_path = public as $$
begin
  if exists (select 1 from pi_evento where aplicado_em is null)
     and not exists (select 1 from corrida where pi_processado_em is null) then
    perform pi_aplicar_eventos_pendentes(null);
    perform pi_finalizar_reprocessamento();
  end if;
  perform turno_fechar();
  perform divisao_atualizar();
end
$$;

-- Ranking: o Top X% vem do piloto (última classificação, diária ou do fechamento).
create or replace view ranking with (security_invoker = true) as
select
  rank() over (order by p.pi desc) as posicao,
  p.id, p.psn_id, p.pi, p.divisao, p.ultima_competitiva_em,
  p.pi_atualizado_em,
  p.avatar_caminho,
  p.banner_caminho, p.banner_fundo, p.banner_escurecer,
  rank() over (partition by p.divisao order by p.pi desc) as posicao_divisao,
  ultima_variacao_pi(p.id) as variacao,
  p.status_pi,
  p.corridas_competitivas,
  p.divisao_percentual as percentual,
  tc.turno_numero
from piloto p
left join turno_classificacao tc
  on tc.piloto_id = p.id
 and tc.turno_numero = (select max(numero) from turno where fechado_em is not null)
where piloto_no_ranking(p.removido_em, p.ultima_competitiva_em, p.corridas_competitivas, p.status_pi);

revoke execute on function ranking_ordem(bigint) from public, anon, authenticated;
revoke execute on function divisao_atualizar()   from public, anon, authenticated;
