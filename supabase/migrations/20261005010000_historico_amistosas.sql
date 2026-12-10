-- Minhas corridas: amistosas encerradas sem resultado no histórico (05/10, seção 23.9).
--
-- Desde a seção 5.8 a amistosa encerra sem resultado. Com o PI ligado, a lista
-- Resultados (aba Participei) vinha só de perfil_corridas e a amistosa sumia.
-- 1. minhas_corridas_lista(): corridas publicadas do usuário logado + lobbies encerrados
--    sem resultado em que ele esteve no grid, numa lista só (filtro e partes pelo site).
-- 2. minhas_corridas_resumo(): "Corridas" (Participei) e Pilotos/Média (Criados) contam
--    também os lobbies encerrados sem resultado.

create function minhas_corridas_lista()
returns table (
  corrida_id        uuid,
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
  paddock_sigla     text,
  privado           boolean,
  volta_mais_rapida boolean,
  encerrado         boolean,
  inscritos         bigint
)
language sql stable security definer set search_path = public as $$
  select pc.corrida_id, pc.tipo_final, pc.categoria, pc.lobby_id, pc.lobby_nome, pc.pista,
         pc.horario_largada, pc.posicao, pc.status, pc.melhor_volta_ms, pc.delta_total,
         pc.paddock_sigla, pc.privado, pc.volta_mais_rapida, false, null::bigint
  from perfil_corridas(usuario_atual()) pc
  union all
  select null, s.tipo, s.categoria,
         case when v.ve then s.id end,
         case when v.ve then s.nome else format('🔒 %s · lobby privado', p.sigla) end,
         case when v.ve then s.pista end,
         s.horario_largada, null, null, null, null,
         p.sigla, not v.ve, false, true, s.inscritos
  from lobby_status s
  left join paddock p on p.id = s.paddock_id
  cross join lateral (select s.paddock_id is null or pode_ver_lobby_paddock(s.id, s.paddock_id, s.host_id) as ve) v
  where s.status = 'encerrado'
    and exists (select 1 from inscricao i where i.lobby_id = s.id and i.piloto_id = usuario_atual() and i.situacao = 'grid')
  order by horario_largada desc
$$;

revoke execute on function minhas_corridas_lista() from public, anon;
grant  execute on function minhas_corridas_lista() to authenticated;

-- Resumo: igual a 20261004020000, contando os lobbies encerrados sem resultado.
create or replace function minhas_corridas_resumo() returns jsonb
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

    -- Amistosas encerradas sem resultado em que esteve no grid também contam como corrida.
    v_part := jsonb_set(v_part, '{corridas}', to_jsonb((v_part ->> 'corridas')::int + (
      select count(*) from lobby_status s
      where s.status = 'encerrado' and s.horario_largada >= v_desde_p
        and exists (select 1 from inscricao i where i.lobby_id = s.id and i.piloto_id = v_eu and i.situacao = 'grid'))));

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

    -- Lobbies encerrados sem resultado: conta o grid.
    select v_correram + count(*), v_pilotos + coalesce(sum(s.inscritos), 0)
    into v_correram, v_pilotos
    from lobby_status s
    where s.host_id = v_eu and s.status = 'encerrado' and s.horario_largada >= v_desde_c;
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
