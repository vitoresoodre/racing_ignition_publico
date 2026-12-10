-- Redesenho da tela Minhas corridas (seção 23 da especificação, 04/10). Só leitura:
-- nenhuma regra muda.
--
-- 1. Períodos do resumo do topo como parâmetros.
-- 2. perfil_corridas ganha, no fim, `volta_mais_rapida` (a melhor volta do piloto
--    foi a mais rápida da corrida), para a volta em roxo com ⚡.
-- 3. minhas_corridas_resumo(): os 4 números do topo de cada aba, só do usuário logado.

insert into parametros (chave, valor, descricao) values
  ('resumo_participei_dias', 30, 'Minhas corridas: dias do resumo da aba Participei'),
  ('resumo_criados_dias',    60, 'Minhas corridas: dias do resumo da aba Criados')
on conflict (chave) do nothing;

-- ---------------------------------------------------------------------------
-- perfil_corridas com a volta mais rápida (mesmo corpo de 20260929000000_paddock.sql)
-- ---------------------------------------------------------------------------

drop function perfil_corridas(uuid);
create function perfil_corridas(p_piloto uuid)
returns table (
  corrida_id        uuid,
  ordem             bigint,
  publicado_em      timestamptz,
  tipo_final        tipo_corrida,
  categoria         text,
  lobby_id          uuid,
  lobby_nome        text,
  pista             text,
  horario_largada   timestamptz,
  posicao           smallint,
  status            status_resultado,
  melhor_volta_ms   integer,
  delta_total       numeric,
  pi_depois         numeric,
  paddock_sigla     text,
  privado           boolean,
  volta_mais_rapida boolean
)
language sql stable security definer set search_path = public as $$
  select c.id, c.ordem, c.publicado_em, c.tipo_final, c.categoria,
         case when v.ve then l.id end,
         case when v.ve then l.nome else format('🔒 %s · lobby privado', p.sigla) end,
         case when v.ve then l.pista end,
         l.horario_largada,
         r.posicao, r.status, r.melhor_volta_ms,
         h.delta_total, h.pi_depois,
         p.sigla, not v.ve,
         coalesce(r.melhor_volta_ms = (select min(r2.melhor_volta_ms) from resultado_corrida r2
                                       where r2.corrida_id = r.corrida_id), false)
  from resultado_corrida r
  join corrida c on c.id = r.corrida_id
  join lobby l on l.id = c.lobby_id
  left join paddock p on p.id = l.paddock_id
  left join historico_pi h on h.corrida_id = r.corrida_id and h.piloto_id = r.piloto_id
  cross join lateral (select l.paddock_id is null or pode_ver_lobby_paddock(l.id, l.paddock_id, l.host_id) as ve) v
  where r.piloto_id = p_piloto
  order by c.ordem desc
$$;

revoke execute on function perfil_corridas(uuid) from public, anon;
grant  execute on function perfil_corridas(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- Resumo do topo de Minhas corridas
-- ---------------------------------------------------------------------------

-- { dias_participei, dias_criados,
--   participei: { corridas, vitorias, podios, pi, melhor_posicao, melhor_pista },
--   criados:    { criados, pilotos, media, cancelados } }
-- Participei (módulo PI ligado): corridas = resultados sem DNS; pi = soma das variações
-- (inclui DNS). Desligado: corridas = lobbies encerrados em que esteve no grid, sem o resto.
-- Criados: pilotos = quem correu nos seus lobbies (resultado sem DNS; desligado, o grid
-- dos lobbies encerrados); média = pilotos / lobbies que correram.
create function minhas_corridas_resumo() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_eu        uuid    := usuario_atual();
  v_pi        boolean := param('modulo_pi') <> 0;
  v_dias_p    numeric := param('resumo_participei_dias');
  v_dias_c    numeric := param('resumo_criados_dias');
  v_desde_p   timestamptz;
  v_desde_c   timestamptz;
  v_part      jsonb;
  v_melhor    jsonb;
  v_cri       jsonb;
  v_correram  integer;
  v_pilotos   integer;
begin
  v_desde_p := now() - v_dias_p * interval '1 day';
  v_desde_c := now() - v_dias_c * interval '1 day';

  if v_pi then
    select jsonb_build_object(
             'corridas', count(*) filter (where r.status <> 'DNS'),
             'vitorias', count(*) filter (where r.status = 'FIN' and r.posicao = 1),
             'podios',   count(*) filter (where r.status = 'FIN' and r.posicao <= 3),
             'pi',       coalesce(sum(h.delta_total), 0))
    into v_part
    from resultado_corrida r
    join corrida c on c.id = r.corrida_id
    join lobby l on l.id = c.lobby_id
    left join historico_pi h on h.corrida_id = r.corrida_id and h.piloto_id = r.piloto_id
    where r.piloto_id = v_eu and l.horario_largada >= v_desde_p;

    -- Melhor resultado do período (pista escondida se o lobby de paddock não é visível).
    select jsonb_build_object(
             'melhor_posicao', r.posicao,
             'melhor_pista', case when l.paddock_id is null or pode_ver_lobby_paddock(l.id, l.paddock_id, l.host_id)
                                  then l.pista end)
    into v_melhor
    from resultado_corrida r
    join corrida c on c.id = r.corrida_id
    join lobby l on l.id = c.lobby_id
    where r.piloto_id = v_eu and r.status = 'FIN' and l.horario_largada >= v_desde_p
    order by r.posicao, l.horario_largada desc
    limit 1;
    v_part := v_part || coalesce(v_melhor, '{}');

    select count(*) filter (where c.id is not null),
           coalesce(sum((select count(*) from resultado_corrida r
                         where r.corrida_id = c.id and r.status <> 'DNS')), 0)
    into v_correram, v_pilotos
    from lobby l
    left join corrida c on c.lobby_id = l.id
    where l.host_id = v_eu and l.horario_largada >= v_desde_c;
  else
    select jsonb_build_object('corridas', count(*))
    into v_part
    from lobby_status s
    where s.status in ('publicado', 'encerrado') and s.horario_largada >= v_desde_p
      and exists (select 1 from inscricao i where i.lobby_id = s.id and i.piloto_id = v_eu and i.situacao = 'grid');

    select count(*), coalesce(sum(s.inscritos), 0)
    into v_correram, v_pilotos
    from lobby_status s
    where s.host_id = v_eu and s.status in ('publicado', 'encerrado') and s.horario_largada >= v_desde_c;
  end if;

  select jsonb_build_object(
           'criados',    count(*),
           'cancelados', count(*) filter (where l.estado = 'cancelado'),
           'pilotos',    v_pilotos,
           'media',      case when v_correram > 0 then round(v_pilotos::numeric / v_correram, 1) end)
  into v_cri
  from lobby l
  where l.host_id = v_eu and l.horario_largada >= v_desde_c;

  return jsonb_build_object('dias_participei', v_dias_p, 'dias_criados', v_dias_c,
                            'participei', v_part, 'criados', v_cri);
end $$;

revoke execute on function minhas_corridas_resumo() from public, anon;
grant  execute on function minhas_corridas_resumo() to authenticated;
