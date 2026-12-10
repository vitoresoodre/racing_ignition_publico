-- Racing Ignition — Painel do paddock, etapa 2 (16/11; seção 78.6): Ritmo por pista
--
-- Média das melhores voltas (resultado_corrida.melhor_volta_ms) de cada membro, por pista e categoria, no
-- período, nos lobbies que contam no painel (do paddock e do líder; painel_paddock_base, da etapa 1).
-- A visão Campeonatos (78.5) usa o que já existe (campeonato_classificacao, campeonato_lobby e
-- campeonato_inscricao) e não precisa de função nova.

create function painel_paddock_ritmo(p_paddock uuid, p_periodo text default '30d') returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_inicio timestamptz;
begin
  perform exigir_modulo_paddock();
  if not pode_no_paddock(p_paddock, 'painel') then
    raise exception 'Só o líder e os moderadores com permissão veem o painel.';
  end if;
  v_inicio := painel_paddock_inicio(p_paddock, p_periodo);
  return coalesce((
    select jsonb_agg(jsonb_build_object('pista', t.pista, 'categoria', t.categoria, 'piloto_id', t.piloto_id,
                                        'psn_id', pi.psn_id, 'avatar_caminho', pi.avatar_caminho,
                                        'n', t.n, 'media_ms', t.media_ms, 'melhor_ms', t.melhor_ms)
                     order by t.pista, t.categoria, t.media_ms)
    from (
      select b.pista, b.categoria, b.piloto_id, count(*) as n,
             round(avg(b.melhor_volta_ms))::integer as media_ms, min(b.melhor_volta_ms) as melhor_ms
      from painel_paddock_base(p_paddock, v_inicio) b
      where b.melhor_volta_ms is not null
      group by b.pista, b.categoria, b.piloto_id
    ) t
    join piloto pi on pi.id = t.piloto_id), '[]'::jsonb);
end
$$;

revoke execute on function painel_paddock_ritmo(uuid, text) from public, anon;
grant execute on function painel_paddock_ritmo(uuid, text)  to authenticated;
