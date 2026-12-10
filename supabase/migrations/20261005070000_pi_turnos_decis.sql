-- PI: turnos de 30 dias, divisões por decil, reinício suave e ranking com 1 corrida
-- (seção 30 da especificação; decidido com o Vitor em 05/10).
--
-- O que muda:
-- - PI inicial 1300 (antes 1500): vale para contas novas e para quem nunca correu
--   uma competitiva (DNS não conta como corrida).
-- - Ranking: quem tem ao menos 1 competitiva e correu nos últimos 30 dias.
-- - Turno de 30 dias (tabela `turno`). Durante o turno a divisão não muda; no
--   fechamento (tick), quem está no ranking é classificado por decil
--   (`turno_classificacao`), avisado, e o PI de todos que já correram se aproxima
--   do PI inicial (reinício suave), mantendo a ordem.
-- - Modelo antigo guardado: `modo_divisao` = 0 volta a divisão por faixa com
--   margem, recalculada a cada corrida (marca do git `pi-faixa-v1`).
--
-- Ajustes de PI fora de corrida (reinício do turno, PI inicial 1300) são "eventos"
-- (`pi_evento`), gravados no historico_pi como as corridas. Cada evento fica depois
-- da corrida `apos_ordem` na fila do PI: na correção de um resultado, os eventos
-- seguintes são desfeitos e reaplicados na mesma posição (seção 10.7). A
-- classificação de um turno já fechado não é refeita.

-- ---------------------------------------------------------------------------
-- 1. Parâmetros
-- ---------------------------------------------------------------------------

update parametros set valor = 1300, descricao = 'PI inicial (1500 até 05/10)' where chave = 'pi_inicial';
update parametros set valor = 30, descricao = 'Dias sem competitiva até sair do ranking (60 até 05/10)'
where chave = 'janela_ranking_dias';
update parametros set descricao = descricao || ' (só com modo_divisao = 0)'
where chave in ('limite_chama', 'limite_combustao', 'limite_ignicao', 'margem_descida');

insert into parametros (chave, valor, descricao) values
  ('modo_divisao',             1, 'Divisão: 0 = faixa de PI com margem, a cada corrida (até 05/10); 1 = decil no fechamento do turno'),
  ('ranking_minimo_corridas',  1, 'Competitivas para entrar no ranking (modo_divisao = 1; no 0, só estabelecidos)'),
  ('turno_dias',              30, 'Duração do turno (dias)'),
  ('turno_compressao',       0.5, 'Reinício do turno: PI novo = inicial + compressão × (PI − inicial); 1 desliga, 0 zera'),
  ('turno_fatia_ignicao',     10, 'Fechamento do turno: % do ranking na Ignição (os de cima)'),
  ('turno_fatia_combustao',   20, 'Fechamento do turno: % do ranking na Combustão'),
  ('turno_fatia_chama',       30, 'Fechamento do turno: % do ranking na Chama'),
  ('turno_fatia_faisca',      40, 'Fechamento do turno: % do ranking na Faísca (os de baixo)');

-- ---------------------------------------------------------------------------
-- 2. Divisão deixa de depender do status: no modelo por turno, provisório pode ter
--    divisão (ganha no fechamento) e estabelecido pode ficar sem (fora do ranking).
-- ---------------------------------------------------------------------------

alter table piloto drop constraint piloto_check;

-- ---------------------------------------------------------------------------
-- 3. Turnos, classificação e eventos de PI
-- ---------------------------------------------------------------------------

create table turno (
  numero        integer primary key,
  inicio        timestamptz not null,
  fim           timestamptz not null,
  fechado_em    timestamptz,
  ordem_inicio  bigint not null,  -- última corrida (corrida.ordem) antes do turno
  ordem_fim     bigint,           -- última corrida do turno (no fechamento)
  ranking_total integer,          -- pilotos classificados no fechamento
  check (fim > inicio)
);

create unique index turno_um_aberto on turno ((true)) where fechado_em is null;

create table turno_classificacao (
  turno_numero     integer not null references turno (numero),
  piloto_id        uuid not null references piloto (id) on delete cascade,
  posicao          integer not null check (posicao > 0),
  total            integer not null check (total >= posicao),
  pi_fechamento    numeric(7,2) not null,
  pi_reinicio      numeric(7,2),          -- PI depois do reinício suave do turno seguinte
  decil            smallint not null check (decil between 1 and 10),
  percentual       smallint not null check (percentual between 1 and 100),  -- "Top X%"
  divisao_anterior divisao,
  divisao_nova     divisao not null,
  corridas_turno   integer not null,      -- desempate a
  resultado_medio  numeric(6,4),          -- desempate b (posição / participantes; menor é melhor)
  primary key (turno_numero, piloto_id)
);

create index turno_classificacao_piloto on turno_classificacao (piloto_id, turno_numero desc);

create table pi_evento (
  id           bigint generated always as identity primary key,
  tipo         text not null check (tipo in ('reinicio', 'pi_inicial')),
  turno_numero integer references turno (numero),  -- reinício: o turno que começou
  apos_ordem   bigint not null,                    -- vem depois desta corrida na fila do PI
  pi_inicial   numeric(7,2) not null,
  compressao   numeric(4,3),                       -- só no reinício
  criado_em    timestamptz not null default now(),
  aplicado_em  timestamptz,                        -- null = a aplicar (correção em andamento)
  check ((tipo = 'reinicio') = (turno_numero is not null and compressao is not null))
);

-- historico_pi passa a guardar também os eventos (corrida_id null, evento_id preenchido).
alter table historico_pi drop constraint historico_pi_pkey;
alter table historico_pi add column id bigint generated always as identity primary key;
alter table historico_pi
  alter column corrida_id drop not null,
  alter column status drop not null,
  add column evento_id bigint references pi_evento (id) on delete cascade;
create unique index historico_pi_corrida_piloto on historico_pi (corrida_id, piloto_id) where corrida_id is not null;
create unique index historico_pi_evento_piloto on historico_pi (evento_id, piloto_id) where evento_id is not null;
alter table historico_pi add constraint historico_pi_origem
  check ((corrida_id is null) <> (evento_id is null) and (corrida_id is null) = (status is null));

alter table turno               enable row level security;
alter table turno_classificacao enable row level security;
alter table pi_evento           enable row level security;

-- Públicos, como o ranking e o perfil.
create policy leitura on turno               for select to anon, authenticated using (true);
create policy leitura on turno_classificacao for select to anon, authenticated using (true);
create policy leitura on pi_evento           for select to anon, authenticated using (true);

grant select on turno, turno_classificacao, pi_evento to anon, authenticated;

-- ---------------------------------------------------------------------------
-- 4. Regras (as mesmas de functions/_shared/pi.ts)
-- ---------------------------------------------------------------------------

-- Quem está no ranking. modo_divisao = 1: ao menos `ranking_minimo_corridas`
-- competitivas e uma nos últimos `janela_ranking_dias`; 0: só estabelecidos.
create function piloto_no_ranking(p_removido timestamptz, p_ultima timestamptz,
                                  p_corridas integer, p_status status_pi) returns boolean
language sql stable set search_path = public as $$
  select p_removido is null
     and p_ultima >= now() - param('janela_ranking_dias') * interval '1 day'
     and case when param('modo_divisao') = 1 then p_corridas >= param('ranking_minimo_corridas')
              else p_status = 'estabelecido' end
$$;

-- Divisão de quem ficou na posição p_posicao (1 = maior PI) entre p_total
-- (cortesDecil/divisaoPorPosicao em pi.ts): arredonda para o mais próximo e, com 4
-- ou mais pilotos, garante ao menos 1 em cada divisão.
create function divisao_por_decil(p_posicao integer, p_total integer) returns divisao
language plpgsql stable set search_path = public as $$
declare
  v_fatias numeric[] := array[param('turno_fatia_ignicao'), param('turno_fatia_combustao'),
                              param('turno_fatia_chama'), param('turno_fatia_faisca')];
  v_soma   numeric;
  v_acum   numeric := 0;
  v_corte  integer;
  v_cortes integer[] := array[]::integer[];
begin
  v_soma := v_fatias[1] + v_fatias[2] + v_fatias[3] + v_fatias[4];
  for i in 1..3 loop
    v_acum := v_acum + v_fatias[i];
    v_corte := floor((p_total * v_acum * 2 + v_soma) / (2 * v_soma));
    if p_total >= 4 then
      v_corte := greatest(v_corte, i, case when i > 1 then v_cortes[i - 1] + 1 else 0 end);
      v_corte := least(v_corte, p_total - (3 - i));
    end if;
    v_cortes := v_cortes || least(greatest(v_corte, 0), p_total);
  end loop;
  return case
    when p_posicao <= v_cortes[1] then 'ignicao'
    when p_posicao <= v_cortes[2] then 'combustao'
    when p_posicao <= v_cortes[3] then 'chama'
    else 'faisca'
  end::divisao;
end
$$;

create function pi_inteiro(p_valor numeric) returns text
language sql immutable as $$
  select to_char(round(p_valor), 'FM99990')
$$;

create function nome_divisao(p divisao) returns text
language sql immutable as $$
  select case p when 'ignicao' then 'Ignição' when 'combustao' then 'Combustão'
                when 'chama' then 'Chama' else 'Faísca' end
$$;

-- "subiu para a Combustão" / "ficou na Chama" / "desceu para a Faísca" / "entrou na Ignição"
create function frase_divisao(p_anterior divisao, p_nova divisao) returns text
language sql immutable as $$
  select case
    when p_anterior is null then 'entrou na ' || nome_divisao(p_nova)
    when p_nova > p_anterior then 'subiu para a ' || nome_divisao(p_nova)
    when p_nova < p_anterior then 'desceu para a ' || nome_divisao(p_nova)
    else 'ficou na ' || nome_divisao(p_nova)
  end
$$;

-- ---------------------------------------------------------------------------
-- 5. Eventos de PI fora de corrida
-- ---------------------------------------------------------------------------

-- Aplica um evento:
-- - reinicio: quem já correu uma competitiva → inicial + compressão × (PI − inicial)
--   (reinicioSuave em pi.ts);
-- - pi_inicial: quem nunca correu → PI inicial.
-- Só conta quem já tinha conta quando o evento foi criado (na reaplicação, contas
-- novas não entram). Grava no historico_pi quem mudou; no pi_inicial, só quem já
-- tinha histórico (DNS), para quem nunca participou continuar "sem histórico" na
-- exclusão de conta (reaplicar nele dá o mesmo resultado).
create function pi_aplicar_evento(p_evento bigint) returns void
language plpgsql security definer set search_path = public as $$
declare
  e pi_evento;
begin
  perform travar_fila_pi();
  select * into e from pi_evento where id = p_evento for update;
  if not found or e.aplicado_em is not null then
    return;
  end if;

  create temp table if not exists pi_evento_alvo (piloto_id uuid primary key, pi_novo numeric(7,2)) on commit drop;
  delete from pi_evento_alvo where true;

  insert into pi_evento_alvo (piloto_id, pi_novo)
  select p.id, x.pi_novo
  from piloto p
  cross join lateral (
    select case when e.tipo = 'reinicio' then round(e.pi_inicial + e.compressao * (p.pi - e.pi_inicial), 2)
                else e.pi_inicial end as pi_novo
  ) x
  where p.criado_em <= e.criado_em
    and case when e.tipo = 'reinicio' then p.corridas_competitivas >= 1 else p.corridas_competitivas = 0 end
    and x.pi_novo <> p.pi;

  insert into historico_pi (
    evento_id, piloto_id, status,
    pi_antes, status_pi_antes, corridas_competitivas_antes, divisao_antes,
    faltas_antes, ultima_competitiva_em_antes, delta_total, pi_depois)
  select e.id, p.id, null,
         p.pi, p.status_pi, p.corridas_competitivas, p.divisao,
         p.faltas, p.ultima_competitiva_em, a.pi_novo - p.pi, a.pi_novo
  from pi_evento_alvo a
  join piloto p on p.id = a.piloto_id
  where e.tipo = 'reinicio' or exists (select 1 from historico_pi h where h.piloto_id = p.id);

  update piloto p set pi = a.pi_novo
  from pi_evento_alvo a
  where p.id = a.piloto_id;

  update pi_evento set aplicado_em = now() where id = e.id;
end
$$;

-- Aplica, em ordem, os eventos pendentes que vêm antes da corrida p_antes_de
-- (null = todos). Só há pendentes durante uma correção.
create function pi_aplicar_eventos_pendentes(p_antes_de bigint) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_id bigint;
begin
  for v_id in
    select id from pi_evento
    where aplicado_em is null and (p_antes_de is null or apos_ordem < p_antes_de)
    order by apos_ordem, id
  loop
    perform pi_aplicar_evento(v_id);
  end loop;
end
$$;

-- ---------------------------------------------------------------------------
-- 6. Fila do PI com os eventos (substitui as versões de 20260926020000)
-- ---------------------------------------------------------------------------

-- Correção: volta cada piloto ao estado de antes do primeiro item afetado (corrida
-- com ordem >= p_ordem ou evento depois dela). No modo_divisao = 1 a divisão fica
-- como está: ela é do fechamento do turno, não das corridas.
create or replace function pi_desfazer_desde(p_ordem bigint) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_por_turno boolean := param('modo_divisao') = 1;
begin
  perform travar_fila_pi();

  insert into pi_reprocessamento (piloto_id, pi_anterior)
  select distinct h.piloto_id, p.pi
  from historico_pi h
  left join corrida c on c.id = h.corrida_id
  left join pi_evento e on e.id = h.evento_id
  join piloto p on p.id = h.piloto_id
  where coalesce(c.ordem, e.apos_ordem) >= p_ordem
  on conflict (piloto_id) do nothing;

  update piloto p set
    pi                    = h.pi_antes,
    corridas_competitivas = h.corridas_competitivas_antes,
    status_pi             = h.status_pi_antes,
    divisao               = case when v_por_turno then p.divisao else h.divisao_antes end,
    faltas                = h.faltas_antes,
    ultima_competitiva_em = h.ultima_competitiva_em_antes
  from (
    select distinct on (h.piloto_id) h.*
    from historico_pi h
    left join corrida c on c.id = h.corrida_id
    left join pi_evento e on e.id = h.evento_id
    where coalesce(c.ordem, e.apos_ordem) >= p_ordem
    -- na mesma posição, a corrida vem antes do evento que a segue
    order by h.piloto_id, coalesce(c.ordem, e.apos_ordem), h.evento_id is not null, h.evento_id
  ) h
  where p.id = h.piloto_id;

  delete from historico_pi h
  using corrida c
  where c.id = h.corrida_id and c.ordem >= p_ordem;

  delete from historico_pi h
  using pi_evento e
  where e.id = h.evento_id and e.apos_ordem >= p_ordem;

  update pi_evento set aplicado_em = null where apos_ordem >= p_ordem;

  update corrida set pi_processado_em = null
  where ordem >= p_ordem and modo_pi <> 'nenhum';
end
$$;

-- Fim do reprocessamento: avisa quem teve o PI alterado (espera também os eventos).
create or replace function pi_finalizar_reprocessamento() returns void
language plpgsql security definer set search_path = public as $$
begin
  perform travar_fila_pi();
  if exists (select 1 from corrida where pi_processado_em is null)
     or exists (select 1 from pi_evento where aplicado_em is null) then
    return;
  end if;

  insert into notificacao (usuario_id, tipo, texto)
  select p.id, 'pi_recalculado',
         format('Seu PI foi recalculado após a correção de um resultado: %s → %s.',
                formatar_pi(r.pi_anterior), formatar_pi(p.pi))
  from pi_reprocessamento r
  join piloto p on p.id = r.piloto_id
  where p.pi <> r.pi_anterior;

  delete from pi_reprocessamento where true;
end
$$;

-- Próxima corrida da fila; antes, aplica os eventos que vêm antes dela.
create or replace function pi_proxima_corrida() returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  c corrida;
begin
  select * into c from corrida where pi_processado_em is null order by ordem limit 1;
  perform pi_aplicar_eventos_pendentes(c.ordem);  -- null (fila vazia) = todos
  if c.id is null then
    perform pi_finalizar_reprocessamento();
    return null;
  end if;

  return jsonb_build_object(
    'corrida_id', c.id,
    'modo', c.modo_pi,
    'participantes', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'piloto_id', r.piloto_id,
        'status', r.status,
        'posicao', r.posicao,
        'pi', p.pi,
        'corridas_competitivas', p.corridas_competitivas,
        'status_pi', p.status_pi,
        'divisao', p.divisao,
        'faltas', p.faltas)), '[]'::jsonb)
      from resultado_corrida r
      join piloto p on p.id = r.piloto_id
      where r.corrida_id = c.id),
    'parametros', (select jsonb_object_agg(chave, valor) from parametros)
  );
end
$$;

-- Igual a 20260926020000, mas no modo_divisao = 1 a corrida não mexe na divisão
-- (mesmo que uma Edge Function antiga mande a divisão pela faixa).
create or replace function pi_aplicar(p_corrida uuid, p_variacoes jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare
  c            corrida;
  l            lobby;
  p            piloto;
  v            record;
  v_esperados  integer;
  v_por_turno  boolean := param('modo_divisao') = 1;
begin
  perform travar_fila_pi();

  select * into c from corrida where pi_processado_em is null order by ordem limit 1 for update;
  if c.id is distinct from p_corrida then
    raise exception using errcode = 'PI001', message = 'A fila do PI mudou; recalcule.';
  end if;

  select * into l from lobby where id = c.lobby_id;

  select count(*) into v_esperados
  from resultado_corrida
  where corrida_id = c.id and piloto_id is not null
    and (c.modo_pi = 'completo' or status = 'DNS');
  if v_esperados <> jsonb_array_length(p_variacoes) then
    raise exception 'Variações não batem com o resultado (% esperadas, % recebidas).',
      v_esperados, jsonb_array_length(p_variacoes);
  end if;

  for v in
    select * from jsonb_to_recordset(p_variacoes) as x(
      piloto_id uuid, status status_resultado,
      pi_antes numeric, corridas_antes integer,
      k_usado numeric, media_confrontos numeric,
      delta_confrontos numeric, penalidade numeric, delta_total numeric,
      pi_depois numeric, corridas_depois integer, status_pi_depois status_pi,
      divisao_depois divisao, faltas_depois integer)
  loop
    select * into p from piloto where id = v.piloto_id for update;
    if not found or p.pi <> v.pi_antes or p.corridas_competitivas <> v.corridas_antes then
      raise exception using errcode = 'PI001', message = 'O snapshot do PI mudou; recalcule.';
    end if;
    if not exists (select 1 from resultado_corrida
                   where corrida_id = c.id and piloto_id = v.piloto_id and status = v.status) then
      raise exception 'Piloto % fora do resultado da corrida.', v.piloto_id;
    end if;

    insert into historico_pi (
      corrida_id, piloto_id, status,
      pi_antes, status_pi_antes, corridas_competitivas_antes, divisao_antes,
      faltas_antes, ultima_competitiva_em_antes,
      k_usado, media_confrontos, delta_confrontos, penalidade, delta_total, pi_depois)
    values (
      c.id, p.id, v.status,
      p.pi, p.status_pi, p.corridas_competitivas, p.divisao,
      p.faltas, p.ultima_competitiva_em,
      v.k_usado, v.media_confrontos, v.delta_confrontos, v.penalidade, v.delta_total, v.pi_depois);

    update piloto set
      pi                    = v.pi_depois,
      corridas_competitivas = v.corridas_depois,
      status_pi             = v.status_pi_depois,
      divisao               = case when v_por_turno then divisao else v.divisao_depois end,
      faltas                = v.faltas_depois,
      -- DNS não conta como atividade para o ranking
      ultima_competitiva_em = case when v.status = 'DNS' then ultima_competitiva_em
                                   else greatest(ultima_competitiva_em, l.horario_largada) end
    where id = p.id;

    -- No reprocessamento, o aviso sai no fim (pi_finalizar_reprocessamento).
    if not exists (select 1 from pi_reprocessamento where piloto_id = p.id) then
      perform notificar(p.id, 'resultado_publicado', l.id,
        format('Resultado de "%s": %s PI.', l.nome, formatar_pi(v.delta_total, true)));
    end if;
  end loop;

  update corrida set pi_processado_em = now() where id = c.id;
end
$$;

-- ---------------------------------------------------------------------------
-- 7. Fechamento do turno (chamado pelo tick a cada minuto)
-- ---------------------------------------------------------------------------

-- Numa transação só: fecha o turno → classifica por decil → grava
-- turno_classificacao → reinício suave → abre o turno novo → avisa.
-- Espera (tenta no próximo minuto) enquanto houver corrida na fila do PI.
create function turno_fechar() returns void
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

  -- Classificação: quem está no ranking agora, pelo PI e pelos desempates
  -- (mais corridas no turno, melhor resultado médio no turno, quem chegou antes ao PI).
  insert into turno_classificacao (
    turno_numero, piloto_id, posicao, total, pi_fechamento, decil, percentual,
    divisao_anterior, divisao_nova, corridas_turno, resultado_medio)
  select t.numero, x.id, x.posicao, x.total, x.pi,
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
        and c.modo_pi = 'completo' and c.ordem > t.ordem_inicio
    ) s
    where piloto_no_ranking(p.removido_em, p.ultima_competitiva_em, p.corridas_competitivas, p.status_pi)
  ) x;
  get diagnostics v_total = row_count;

  -- Divisões do turno novo: quem foi classificado recebe a sua; quem ficou fora fica sem.
  create temp table if not exists turno_sem_divisao (piloto_id uuid primary key, divisao_anterior divisao) on commit drop;
  delete from turno_sem_divisao where true;
  insert into turno_sem_divisao
  select p.id, p.divisao from piloto p
  where p.divisao is not null and p.removido_em is null
    and not exists (select 1 from turno_classificacao tc where tc.turno_numero = t.numero and tc.piloto_id = p.id);

  update piloto p set divisao = tc.divisao_nova
  from turno_classificacao tc
  where tc.turno_numero = t.numero and tc.piloto_id = p.id and p.divisao is distinct from tc.divisao_nova;

  update piloto set divisao = null
  where divisao is not null
    and not exists (select 1 from turno_classificacao tc where tc.turno_numero = t.numero and tc.piloto_id = piloto.id);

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

-- Do tick: termina eventos pendentes de uma correção (quando a fila de corridas já
-- esvaziou) e fecha o turno quando passa do fim.
create function turno_tick() returns void
language plpgsql security definer set search_path = public as $$
begin
  if exists (select 1 from pi_evento where aplicado_em is null)
     and not exists (select 1 from corrida where pi_processado_em is null) then
    perform pi_aplicar_eventos_pendentes(null);
    perform pi_finalizar_reprocessamento();
  end if;
  perform turno_fechar();
end
$$;

-- Relógio: igual a 20261005000000, mais o turno (com o módulo PI ligado).
CREATE OR REPLACE FUNCTION public.tick()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  l          lobby;
  i          inscricao;
  v_fila     integer;
  v_pi       boolean  := param('modulo_pi') <> 0;
  v_conf     interval := param('confirmacao_min_antes') * interval '1 minute';
  v_remocao  interval := param('remocao_min_antes') * interval '1 minute';
  v_prazo    interval := param('prazo_resultado_horas') * interval '1 hour';
  v_cancelar interval := param('cancelamento_auto_dias') * interval '1 day';
  v_encerrar interval := param('encerramento_auto_horas') * interval '1 hour';
  v_amist_obrig boolean := param('amistosa_exige_resultado') <> 0;
begin
  -- 30 min antes: abre a confirmação; avisa se falta o código da sala
  for l in
    select * from lobby
    where estado = 'agendado' and aviso_confirmacao_em is null
      and now() >= horario_largada - v_conf and now() < horario_largada
    for update skip locked
  loop
    perform notificar_lobby(l.id, array['grid']::situacao_inscricao[], 'confirmacao_aberta',
      format('A confirmação de presença de "%s" está aberta.', l.nome));

    if not lobby_tem_codigo(l.id) then
      perform notificar_lobby(l.id, array['grid']::situacao_inscricao[], 'codigo_pendente',
        format('"%s": o host ainda não informou o código da sala.', l.nome), l.host_id);
      perform notificar(l.host_id, 'codigo_pendente', l.id,
        format('Informe o código da sala de "%s".', l.nome));
    end if;

    update lobby set aviso_confirmacao_em = now() where id = l.id;
  end loop;

  -- 5 min antes: não confirmados dão lugar à fila; sai primeiro quem entrou no grid por último
  for l in
    select * from lobby
    where estado = 'agendado' and remocao_feita_em is null
      and now() >= horario_largada - v_remocao and now() < horario_largada
    for update skip locked
  loop
    select count(*) into v_fila from inscricao where lobby_id = l.id and situacao = 'fila';

    for i in
      select * from inscricao
      where lobby_id = l.id and situacao = 'grid'
        and presenca_confirmada_em is null
        and piloto_id <> l.host_id
      order by entrou_grid_em desc
      limit v_fila
    loop
      update inscricao set situacao = 'removido', saiu_em = now(),
        gera_dns = i.gera_dns or saida_gera_dns(l, i)
      where id = i.id;
      perform notificar(i.piloto_id, 'perdeu_vaga', l.id,
        format('Você perdeu a vaga em "%s" por não confirmar presença.', l.nome));
    end loop;

    perform promover_fila(l.id);
    update lobby set remocao_feita_em = now() where id = l.id;
  end loop;

  -- Largada: fecha inscrições e encerra a fila (sem penalidade)
  for l in
    select * from lobby
    where estado = 'agendado' and fechado_em is null and now() >= horario_largada
    for update skip locked
  loop
    perform notificar_lobby(l.id, array['fila']::situacao_inscricao[], 'fila_encerrada',
      format('O lobby "%s" começou e a fila foi encerrada.', l.nome));
    update inscricao set situacao = 'fila_encerrada' where lobby_id = l.id and situacao = 'fila';
    update lobby set fechado_em = now() where id = l.id;
  end loop;

  -- Módulo PI desligado: o lobby encerra sozinho, sem resultado.
  if not v_pi then
    update lobby set encerrado_em = now()
    where estado = 'agendado' and encerrado_em is null
      and now() >= horario_largada + v_encerrar;
    return;
  end if;

  -- Turno do PI (seção 30): fechamento, divisões por decil e reinício suave.
  perform turno_tick();

  -- Amistosa sem resultado obrigatório: encerra sozinha, como no módulo desligado.
  update lobby set encerrado_em = now()
  where estado = 'agendado' and encerrado_em is null and tipo = 'amistosa'
    and not v_amist_obrig and now() >= horario_largada + v_encerrar;

  -- 48 h após a largada sem resultado: vai para os supervisores
  for l in
    select * from lobby
    where estado = 'agendado' and encerrado_em is null and enviado_supervisor_em is null
      and (tipo = 'competitiva' or v_amist_obrig)
      and now() >= horario_largada + v_prazo
    for update skip locked
  loop
    perform notificar(l.host_id, 'prazo_resultado', l.id,
      format('O prazo para publicar o resultado de "%s" acabou. A corrida foi para os comissários.', l.nome));
    update lobby set enviado_supervisor_em = now() where id = l.id;
  end loop;

  -- 7 dias após a largada sem resultado: cancela (ninguém tem o PI alterado)
  for l in
    select * from lobby
    where estado = 'agendado' and encerrado_em is null and now() >= horario_largada + v_cancelar
      and (tipo = 'competitiva' or v_amist_obrig)
    for update skip locked
  loop
    update lobby set estado = 'cancelado', cancelado_por = 'sistema', cancelado_em = now()
    where id = l.id;
    perform notificar_lobby(l.id, array['grid']::situacao_inscricao[], 'lobby_cancelado',
      format('"%s" foi cancelado automaticamente: ficou sem resultado.', l.nome), l.host_id);
    perform notificar(l.host_id, 'lobby_cancelado', l.id,
      format('"%s" foi cancelado automaticamente: ficou sem resultado.', l.nome));
  end loop;
end
$function$;

-- ---------------------------------------------------------------------------
-- 8. Ranking (colunas novas no fim; os grants da visão continuam valendo)
-- ---------------------------------------------------------------------------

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
  tc.percentual,
  tc.turno_numero
from piloto p
left join turno_classificacao tc
  on tc.piloto_id = p.id
 and tc.turno_numero = (select max(numero) from turno where fechado_em is not null)
where piloto_no_ranking(p.removido_em, p.ultima_competitiva_em, p.corridas_competitivas, p.status_pi);

-- ---------------------------------------------------------------------------
-- 9. Transição (05/10): primeiro turno e PI inicial 1300 para quem nunca correu
-- ---------------------------------------------------------------------------

do $$
declare
  v_ordem  bigint;
  v_evento bigint;
begin
  if exists (select 1 from corrida where pi_processado_em is null) then
    raise exception 'A fila do PI não está vazia: espere o processamento e rode de novo.';
  end if;
  select coalesce(max(ordem), 0) into v_ordem from corrida;

  -- Primeiro turno: começa agora, sem reinício. A divisão de hoje fica até o primeiro fechamento.
  insert into turno (numero, inicio, fim, ordem_inicio)
  values (1, now(), now() + param('turno_dias') * interval '1 day', v_ordem);

  insert into pi_evento (tipo, apos_ordem, pi_inicial)
  values ('pi_inicial', v_ordem, param('pi_inicial'))
  returning id into v_evento;

  -- Antes de aplicar: quem vai mudar, para o aviso.
  insert into notificacao (usuario_id, tipo, texto)
  select p.id, 'pi_inicial',
         format('O PI inicial agora é %s. Como você ainda não correu uma competitiva, seu PI foi de %s para %s. Sua primeira competitiva já te coloca no ranking.',
                pi_inteiro(param('pi_inicial')), pi_inteiro(p.pi), pi_inteiro(param('pi_inicial')))
  from piloto p
  where p.corridas_competitivas = 0 and p.removido_em is null and p.pi <> param('pi_inicial');

  perform pi_aplicar_evento(v_evento);
end
$$;

-- ---------------------------------------------------------------------------
-- Permissões das funções novas (uma a uma)
-- ---------------------------------------------------------------------------

revoke execute on function piloto_no_ranking(timestamptz, timestamptz, integer, status_pi) from public;
revoke execute on function divisao_por_decil(integer, integer)       from public, anon, authenticated;
revoke execute on function pi_inteiro(numeric)                       from public, anon, authenticated;
revoke execute on function nome_divisao(divisao)                     from public, anon, authenticated;
revoke execute on function frase_divisao(divisao, divisao)           from public, anon, authenticated;
revoke execute on function pi_aplicar_evento(bigint)                 from public, anon, authenticated;
revoke execute on function pi_aplicar_eventos_pendentes(bigint)      from public, anon, authenticated;
revoke execute on function turno_fechar()                            from public, anon, authenticated;
revoke execute on function turno_tick()                              from public, anon, authenticated;

-- O ranking (security_invoker) chama piloto_no_ranking com o papel de quem lê.
grant execute on function piloto_no_ranking(timestamptz, timestamptz, integer, status_pi) to anon, authenticated, service_role;
