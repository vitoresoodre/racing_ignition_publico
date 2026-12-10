-- Classificação inicial por decil (pedido do Vitor em 06/10; seção 30.4 da especificação).
--
-- Em vez de esperar o primeiro fechamento (05/11), o ranking de hoje já é dividido nas
-- 4 divisões por decil, com o PI atual (pontos de 25 a 0, seção 31). Fica gravada como o
-- "turno 0" (de 02/10, volta do PI, até o início do turno 1), sem reinício do PI. O turno
-- 1 continua até 05/11 e fecha normalmente.
--
-- A conta da classificação sai de turno_fechar para turno_classificar, usada pelos dois.

-- Classifica por decil quem está no ranking agora (posição, decil, Top X%, desempates) e
-- grava as divisões: quem foi classificado recebe a sua; quem está fora fica sem. Guarda em
-- turno_sem_divisao (temporária) quem perdeu a divisão, para o aviso. Retorna o total.
create function turno_classificar(p_numero integer, p_ordem_inicio bigint) returns integer
language plpgsql security definer set search_path = public as $$
declare
  v_total integer;
begin
  insert into turno_classificacao (
    turno_numero, piloto_id, posicao, total, pi_fechamento, decil, percentual,
    divisao_anterior, divisao_nova, corridas_turno, resultado_medio)
  select p_numero, x.id, x.posicao, x.total, x.pi,
         ceil(x.posicao * 10.0 / x.total), ceil(x.posicao * 100.0 / x.total),
         x.divisao, divisao_por_decil(x.posicao::integer, x.total::integer),
         x.corridas_turno, x.resultado_medio
  from (
    select p.id, p.pi, p.divisao, s.corridas_turno, s.resultado_medio,
           row_number() over (order by p.pi desc, s.corridas_turno desc, s.resultado_medio asc nulls last,
                                       p.pi_atualizado_em asc nulls first, p.id) as posicao,
           count(*) over () as total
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
  ) x;
  get diagnostics v_total = row_count;

  create temp table if not exists turno_sem_divisao (piloto_id uuid primary key, divisao_anterior divisao) on commit drop;
  delete from turno_sem_divisao where true;
  insert into turno_sem_divisao
  select p.id, p.divisao from piloto p
  where p.divisao is not null and p.removido_em is null
    and not exists (select 1 from turno_classificacao tc where tc.turno_numero = p_numero and tc.piloto_id = p.id);

  update piloto p set divisao = tc.divisao_nova
  from turno_classificacao tc
  where tc.turno_numero = p_numero and tc.piloto_id = p.id and p.divisao is distinct from tc.divisao_nova;

  update piloto set divisao = null
  where divisao is not null
    and not exists (select 1 from turno_classificacao tc where tc.turno_numero = p_numero and tc.piloto_id = piloto.id);

  return v_total;
end
$$;

-- Igual a 20261005070000, com a classificação em turno_classificar.
create or replace function turno_fechar() returns void
language plpgsql security definer set search_path = public as $$
declare
  t         turno;
  v_ordem   bigint;
  v_total   integer;
  v_evento  bigint;
  v_inicio  timestamptz;
  v_dias    interval := param('turno_dias') * interval '1 day';
  lin       record;
  v_texto   text;
begin
  if param('modo_divisao') <> 1 then
    return;
  end if;
  select * into t from turno where fechado_em is null;
  if not found or now() < t.fim then
    return;
  end if;

  perform travar_fila_pi();
  select * into t from turno where numero = t.numero and fechado_em is null for update;
  if not found then
    return;
  end if;
  if exists (select 1 from corrida where pi_processado_em is null) then
    return;
  end if;
  perform pi_aplicar_eventos_pendentes(null);

  select coalesce(max(ordem), 0) into v_ordem from corrida;
  v_total := turno_classificar(t.numero, t.ordem_inicio);

  -- Fecha e abre o próximo (sem atraso acumulado; se o relógio parou mais de um turno, recomeça agora).
  update turno set fechado_em = now(), ordem_fim = v_ordem, ranking_total = v_total where numero = t.numero;
  v_inicio := case when t.fim + v_dias > now() then t.fim else now() end;
  insert into turno (numero, inicio, fim, ordem_inicio)
  values (t.numero + 1, v_inicio, v_inicio + v_dias, v_ordem);

  -- Reinício suave de todos que já correram (inclusive inativos).
  insert into pi_evento (tipo, turno_numero, apos_ordem, pi_inicial, compressao)
  values ('reinicio', t.numero + 1, v_ordem, param('pi_inicial'), param('turno_compressao'))
  returning id into v_evento;
  perform pi_aplicar_evento(v_evento);

  update turno_classificacao tc set pi_reinicio = p.pi
  from piloto p
  where tc.turno_numero = t.numero and p.id = tc.piloto_id;

  -- Avisos: classificados (divisão + reinício)…
  for lin in
    select tc.* from turno_classificacao tc where tc.turno_numero = t.numero
  loop
    v_texto := format('Turno %s fechado: você %s (Top %s%%).', t.numero,
                      frase_divisao(lin.divisao_anterior, lin.divisao_nova), lin.percentual);
    if lin.pi_reinicio <> lin.pi_fechamento then
      v_texto := v_texto || format(' Turno %s começou: seu PI foi de %s para %s (todos se aproximam do meio, a ordem se mantém).',
                                   t.numero + 1, pi_inteiro(lin.pi_fechamento), pi_inteiro(lin.pi_reinicio));
    else
      v_texto := v_texto || format(' Turno %s começou.', t.numero + 1);
    end if;
    perform notificar(lin.piloto_id, 'turno_fechado', null, v_texto);
  end loop;

  -- …e quem ficou fora do ranking, se perdeu a divisão ou teve o PI ajustado.
  for lin in
    select p.id, sd.divisao_anterior, h.pi_antes, h.pi_depois
    from piloto p
    left join turno_sem_divisao sd on sd.piloto_id = p.id
    left join historico_pi h on h.evento_id = v_evento and h.piloto_id = p.id
    where p.removido_em is null
      and (sd.piloto_id is not null or h.piloto_id is not null)
      and not exists (select 1 from turno_classificacao tc where tc.turno_numero = t.numero and tc.piloto_id = p.id)
  loop
    v_texto := format('Turno %s fechado: você ficou fora do ranking (sem competitiva nos últimos %s dias)',
                      t.numero, param('janela_ranking_dias'));
    v_texto := v_texto || case when lin.divisao_anterior is not null
      then ' e saiu da ' || nome_divisao(lin.divisao_anterior) || '. Corra uma competitiva para voltar ao ranking e ganhar divisão no próximo fechamento.'
      else '. Corra uma competitiva para voltar.' end;
    if lin.pi_antes is not null then
      v_texto := v_texto || format(' Turno %s começou: seu PI foi de %s para %s (todos se aproximam do meio, a ordem se mantém).',
                                   t.numero + 1, pi_inteiro(lin.pi_antes), pi_inteiro(lin.pi_depois));
    end if;
    perform notificar(lin.id, 'turno_fechado', null, v_texto);
  end loop;
end
$$;

revoke execute on function turno_classificar(integer, bigint) from public, anon, authenticated;

-- Classificação inicial (turno 0), sem reinício do PI.
do $$
declare
  t1      turno;
  v_ordem bigint;
  v_total integer;
  lin     record;
begin
  if exists (select 1 from turno where numero = 0) then
    return;
  end if;
  if exists (select 1 from corrida where pi_processado_em is null) then
    raise exception 'A fila do PI não está vazia: espere o processamento e rode de novo.';
  end if;
  select * into t1 from turno where numero = 1;
  select coalesce(max(ordem), 0) into v_ordem from corrida;

  insert into turno (numero, inicio, fim, ordem_inicio, fechado_em, ordem_fim)
  values (0, timestamptz '2026-10-02 00:00:00-03', t1.inicio, 0, now(), v_ordem);
  v_total := turno_classificar(0, 0);
  update turno set ranking_total = v_total where numero = 0;

  -- Aviso para quem foi classificado (quem ficou fora já recebeu o aviso do PI inicial 1300).
  for lin in select * from turno_classificacao where turno_numero = 0 loop
    perform notificar(lin.piloto_id, 'turno_fechado', null,
      format('Divisões por decil: você %s (Top %s%%). Ela vale até o fechamento do turno 1, em %s.',
             frase_divisao(lin.divisao_anterior, lin.divisao_nova), lin.percentual,
             to_char(t1.fim at time zone 'America/Sao_Paulo', 'DD/MM')));
  end loop;
end
$$;
