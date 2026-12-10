-- Racing Ignition — Líderes do turno (11/10; seção 40.8 da especificação; etapa 3 dos selos)
--
-- A cada fechamento de turno, o sistema guarda os destaques:
--   - Top 1 de cada divisão: o primeiro da classificação do fechamento dentro de cada
--     divisão (turno_classificacao, com o desempate do fechamento);
--   - Maior progressão: quem mais ganhou posições no ranking entre o fechamento anterior
--     e este (só quem estava no ranking nos dois; empate: a melhor posição final).
-- Vale a partir do Turno 1; a classificação inicial (turno 0) não gera líderes.
--
-- 1. Tabela turno_lider, a marca turno.lideres_em e o parâmetro lideres_cartao_dias.
-- 2. turno_premiar (grava os líderes de um turno fechado e avisa os premiados) e
--    turno_premiar_pendentes (chamada pelo relógio, depois do fechamento).
-- 3. turno_tick: igual a 20261011000000_divisao_diaria.sql, mais a premiação.
-- 4. perfil_indicadores: igual a 20261011020000_selos_indicadores.sql, mais os títulos
--    Top 1 da divisão e Maior progressão.
--
-- O fechamento do turno (turno_fechar), o cálculo do PI e as divisões não mudam. Um erro
-- na premiação nunca impede o fechamento: ela roda depois, e a falha só gera um aviso no log.

insert into parametros (chave, valor, descricao) values
  ('lideres_cartao_dias', 7, 'Dias em que o cartão dos líderes do turno fica no Início e no Ranking depois do fechamento');

-- ---------------------------------------------------------------------------
-- 1. Tabela
-- ---------------------------------------------------------------------------

alter table turno add column lideres_em timestamptz;

create table turno_lider (
  turno_numero   integer not null references turno (numero) on delete cascade,
  tipo           text not null check (tipo in ('top1', 'progressao')),
  -- Só no Top 1: a divisão liderada.
  divisao        divisao,
  piloto_id      uuid not null references piloto (id) on delete cascade,
  posicao_fim    integer not null,
  -- Só na progressão: a posição no fechamento anterior e quantas ganhou.
  posicao_inicio integer,
  posicoes       integer,
  pi_fechamento  numeric not null,
  corridas_turno integer not null default 0,
  criado_em      timestamptz not null default now(),
  check ((tipo = 'top1') = (divisao is not null)),
  check ((tipo = 'progressao') = (posicoes is not null and posicao_inicio is not null))
);
-- Um Top 1 por divisão e uma progressão por turno.
create unique index turno_lider_top1 on turno_lider (turno_numero, divisao) where tipo = 'top1';
create unique index turno_lider_progressao on turno_lider (turno_numero) where tipo = 'progressao';
create index turno_lider_piloto on turno_lider (piloto_id);

alter table turno_lider enable row level security;
create policy leitura on turno_lider for select to authenticated using (ve_selos());
grant select on turno_lider to authenticated, service_role;

-- ---------------------------------------------------------------------------
-- 2. Premiação
-- ---------------------------------------------------------------------------

-- Grava os líderes de um turno já fechado. Pode ser chamada de novo: refaz a lista e
-- não repete o aviso de quem já estava nela. Os premiados só são avisados com o módulo
-- dos selos aberto para todos (antes disso eles não veriam o selo).
create function turno_premiar(p_numero integer) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_avisa boolean := coalesce(param('modulo_selos'), 0) >= 1;
  lin     record;
begin
  if p_numero < 1 or not exists (select 1 from turno where numero = p_numero and fechado_em is not null) then
    return;
  end if;

  create temp table if not exists turno_lider_antes (tipo text, divisao divisao, piloto_id uuid) on commit drop;
  delete from turno_lider_antes where true;
  insert into turno_lider_antes select tipo, divisao, piloto_id from turno_lider where turno_numero = p_numero;
  delete from turno_lider where turno_numero = p_numero;

  insert into turno_lider (turno_numero, tipo, divisao, piloto_id, posicao_fim, pi_fechamento, corridas_turno)
  select distinct on (tc.divisao_nova)
         p_numero, 'top1', tc.divisao_nova, tc.piloto_id, tc.posicao, tc.pi_fechamento, tc.corridas_turno
  from turno_classificacao tc
  where tc.turno_numero = p_numero
  order by tc.divisao_nova, tc.posicao;

  insert into turno_lider (turno_numero, tipo, piloto_id, posicao_fim, posicao_inicio, posicoes, pi_fechamento, corridas_turno)
  select p_numero, 'progressao', a.piloto_id, a.posicao, b.posicao, b.posicao - a.posicao, a.pi_fechamento, a.corridas_turno
  from turno_classificacao a
  join turno_classificacao b on b.turno_numero = p_numero - 1 and b.piloto_id = a.piloto_id
  where a.turno_numero = p_numero and b.posicao > a.posicao
  order by b.posicao - a.posicao desc, a.posicao
  limit 1;

  if v_avisa then
    for lin in
      select tl.* from turno_lider tl
      where tl.turno_numero = p_numero
        and not exists (select 1 from turno_lider_antes x
                        where x.tipo = tl.tipo and x.piloto_id = tl.piloto_id and x.divisao is not distinct from tl.divisao)
    loop
      perform notificar(lin.piloto_id, 'turno_lider', null, case lin.tipo
        when 'top1' then format('🏆 Você fechou o Turno %s como Top 1 da %s! O selo já está no seu perfil.',
                                p_numero, nome_divisao(lin.divisao))
        else format('📈 Maior progressão do Turno %s: você subiu %s no ranking (%sº → %sº). O selo já está no seu perfil.',
                    p_numero, case when lin.posicoes = 1 then '1 posição' else lin.posicoes || ' posições' end,
                    lin.posicao_inicio, lin.posicao_fim) end);
    end loop;
  end if;

  update turno set lideres_em = now() where numero = p_numero;
end
$$;

-- Do relógio: premia os turnos fechados que ainda não têm líderes. A falha não sobe.
create function turno_premiar_pendentes() returns void
language plpgsql security definer set search_path = public as $$
declare
  lin record;
begin
  for lin in select numero from turno where fechado_em is not null and lideres_em is null and numero >= 1 order by numero loop
    begin
      perform turno_premiar(lin.numero);
    exception when others then
      raise warning 'turno_premiar(%): %', lin.numero, sqlerrm;
    end;
  end loop;
end
$$;

revoke execute on function turno_premiar(integer)       from public, anon, authenticated;
revoke execute on function turno_premiar_pendentes()    from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 3. Relógio
-- ---------------------------------------------------------------------------

create or replace function turno_tick() returns void
language plpgsql security definer set search_path = public as $$
begin
  if exists (select 1 from pi_evento where aplicado_em is null)
     and not exists (select 1 from corrida where pi_processado_em is null) then
    perform pi_aplicar_eventos_pendentes(null);
    perform pi_finalizar_reprocessamento();
  end if;
  perform turno_fechar();
  perform turno_premiar_pendentes();
  perform divisao_atualizar();
end
$$;

-- ---------------------------------------------------------------------------
-- 4. Indicadores do perfil, com os títulos do turno
-- ---------------------------------------------------------------------------

create or replace function perfil_indicadores(p_piloto uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v jsonb;
begin
  if not ve_selos() or not exists (select 1 from piloto where id = p_piloto) then
    return null;
  end if;

  with comp as (
    select c.id, c.ordem, c.lobby_id, r.status, r.posicao, r.melhor_volta_ms
    from corrida c
    join resultado_corrida r on r.corrida_id = c.id
    where c.tipo_final = 'competitiva' and c.modo_pi = 'completo' and r.piloto_id = p_piloto
  ),
  -- Sequência limpa: a falta (DNS) também quebra, inclusive na competitiva que virou amistosa.
  seq as (
    select r.status,
           row_number() over (order by c.ordem)
             - row_number() over (partition by r.status = 'FIN' order by c.ordem) as ilha
    from corrida c
    join resultado_corrida r on r.corrida_id = c.id
    where r.piloto_id = p_piloto and c.modo_pi in ('completo', 'so_dns')
      and (c.tipo_final = 'competitiva' or r.status = 'DNS')
  )
  select jsonb_build_object(
    'marcos', jsonb_build_object(
      'largada',   (select count(*) from comp where status <> 'DNS'),
      'vencedor',  (select count(*) from comp where status = 'FIN' and posicao = 1),
      'podio',     (select count(*) from comp where status = 'FIN' and posicao <= 3),
      'sequencia', coalesce((select max(n) from (select count(*) as n from seq where status = 'FIN' group by ilha) t), 0),
      -- Volta roxa: a menor volta gravada entre quem terminou ou abandonou; empate vale para os dois.
      'volta',     (select count(*) from comp k
                    where k.status in ('FIN', 'DNF') and k.melhor_volta_ms is not null
                      and k.melhor_volta_ms = (select min(r2.melhor_volta_ms) from resultado_corrida r2
                                               where r2.corrida_id = k.id and r2.status in ('FIN', 'DNF'))),
      'viajante',  (select count(distinct lower(btrim(l.pista))) from comp k join lobby l on l.id = k.lobby_id
                    where k.status <> 'DNS'),
      'anfitriao', (select count(*) from corrida c join lobby l on l.id = c.lobby_id
                    where l.host_id = p_piloto and c.tipo_final = 'competitiva' and c.modo_pi = 'completo'
                      and c.publicado_em is not null),
      -- Presença: lobby de qualquer tipo que já começou, com o piloto no grid e confirmado; falta não conta.
      'presenca',  (select count(*) from inscricao i join lobby l on l.id = i.lobby_id
                    where i.piloto_id = p_piloto and i.situacao = 'grid' and i.presenca_confirmada_em is not null
                      and l.estado <> 'cancelado' and l.horario_largada <= now()
                      and not exists (select 1 from corrida c join resultado_corrida r on r.corrida_id = c.id
                                      where c.lobby_id = l.id and r.piloto_id = p_piloto and r.status = 'DNS')),
      'dupla',     (select count(*) from inscricao i join lobby l on l.id = i.lobby_id
                    where i.piloto_id = p_piloto and i.time_numero is not null
                      and l.formato_time is not null and l.estado <> 'cancelado'
                      and corrida_time_vencedor(l.id) = i.time_numero)),
    'titulos', jsonb_build_object(
      -- Campeão: 1º do seu grupo num campeonato terminado, com pontos e pelo menos 2 etapas com resultado.
      'campeao',   coalesce((
                     select jsonb_agg(jsonb_build_object(
                              'campeonato_id', c.id, 'nome', c.nome, 'paddock_id', c.paddock_id, 'sigla', pd.sigla,
                              'separacao', c.separacao, 'grupo', k.grupo, 'encerrado_em', c.encerrado_em)
                            order by c.encerrado_em desc)
                     from campeonato c
                     join paddock pd on pd.id = c.paddock_id
                     cross join lateral campeonato_classificacao_interna(c.id) k
                     where c.encerrado_em is not null and k.piloto_id = p_piloto and k.posicao = 1 and k.pontos > 0
                       and (select count(distinct cl.etapa) from campeonato_lobby cl join lobby l on l.id = cl.lobby_id
                            where cl.campeonato_id = c.id and l.estado = 'publicado') >= 2), '[]'::jsonb),
      -- Ignição: turnos fechados no top 10% (a classificação inicial, turno 0, não conta).
      'ignicao',   coalesce((select jsonb_agg(t.turno_numero order by t.turno_numero desc) from turno_classificacao t
                             where t.piloto_id = p_piloto and t.divisao_nova = 'ignicao' and t.turno_numero >= 1), '[]'::jsonb),
      -- Zebra: venceu a competitiva com PI menor que o dos outros dois do pódio (PI de antes da corrida).
      'zebra',     (select count(*) from comp k
                    join historico_pi h on h.corrida_id = k.id and h.piloto_id = p_piloto
                    where k.status = 'FIN' and k.posicao = 1
                      and h.pi_antes < (select min(h2.pi_antes) from resultado_corrida r2
                                        join historico_pi h2 on h2.corrida_id = r2.corrida_id and h2.piloto_id = r2.piloto_id
                                        where r2.corrida_id = k.id and r2.status = 'FIN' and r2.posicao in (2, 3))),
      -- Top 1 da divisão (seção 40.8): um contador por divisão, com os turnos.
      'top1',      coalesce((select jsonb_agg(jsonb_build_object('divisao', x.divisao, 'turnos', x.turnos) order by x.divisao desc)
                             from (select tl.divisao, jsonb_agg(tl.turno_numero order by tl.turno_numero desc) as turnos
                                   from turno_lider tl
                                   where tl.piloto_id = p_piloto and tl.tipo = 'top1'
                                   group by tl.divisao) x), '[]'::jsonb),
      -- Maior progressão: os turnos em que foi quem mais ganhou posições.
      'progressao', coalesce((select jsonb_agg(jsonb_build_object('turno', tl.turno_numero, 'posicoes', tl.posicoes,
                                                                  'de', tl.posicao_inicio, 'para', tl.posicao_fim)
                                               order by tl.turno_numero desc)
                              from turno_lider tl
                              where tl.piloto_id = p_piloto and tl.tipo = 'progressao'), '[]'::jsonb))
  ) into v;
  return v;
end
$$;
