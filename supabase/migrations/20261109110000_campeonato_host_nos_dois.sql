-- Campeonato com mais de um horário: o host inscrito fica no grid de todos os lobbies que abre
-- (seção 38.16, 09/11; pedido do Vitor).
--
-- No GT7 quem cria a sala precisa estar nela e ocupa uma das 16 vagas. Então, no fechamento, o host
-- (dono do campeonato) inscrito entra no grid do lobby dele, onde pontua, e no grid dos outros como
-- "não pontua, só host" (inscricao.nao_pontua, seção 5.9). Cada lobby leva 15 pilotos + o host, e as
-- vagas do campeonato contam assim (2 horários = 30 titulares). Desfaz a regra de
-- 20261109100000_campeonato_host_sem_grid.sql (host fora do grid do outro lobby).
-- A classificação passa a contar só o resultado do lobby de cada piloto, e o host do lobby sempre
-- entra no grid de uma etapa (campeonato_conferir_inscricao).

create or replace function campeonato_conferir_inscricao() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  cl campeonato_lobby;
begin
  select * into cl from campeonato_lobby where lobby_id = new.lobby_id;
  if not found then
    return new;
  end if;

  if new.situacao in ('grid', 'fila') and (tg_op = 'INSERT' or old.situacao not in ('grid', 'fila'))
     and not exists (select 1 from campeonato_inscricao ci
                     where ci.campeonato_id = cl.campeonato_id and ci.piloto_id = new.piloto_id
                       and ci.numero = cl.numero and not ci.reserva)
     and not exists (select 1 from piloto where id = new.piloto_id and papel = 'administrador')
     and not exists (select 1 from lobby where id = new.lobby_id and host_id = new.piloto_id) then
    raise exception 'Este lobby é de uma etapa do campeonato: só os pilotos inscritos neste lobby entram.';
  end if;

  if cl.a_completar and new.presenca_confirmada_em is not null
     and (tg_op = 'INSERT' or old.presenca_confirmada_em is null) then
    raise exception 'Esta etapa ainda não tem a pista definida. A confirmação abre quando a organização do paddock completar o lobby.';
  end if;
  return new;
end
$$;

create or replace function campeonato_classificacao_interna(p_campeonato uuid)
returns table (
  grupo integer, posicao integer, piloto_id uuid, psn_id text, avatar_caminho text,
  pontos integer, vitorias integer, etapas jsonb
)
language sql stable security definer set search_path = public as $$
  with c as (
    select * from campeonato where id = p_campeonato
  ),
  res as (
    select cl.etapa, cl.numero, r.piloto_id, r.status, r.posicao,
           count(*) over (partition by co.id) as no_resultado
    from c
    join campeonato_lobby cl on cl.campeonato_id = c.id
    join lobby l on l.id = cl.lobby_id and l.estado = 'publicado'
    join corrida co on co.lobby_id = l.id
    join resultado_corrida r on r.corrida_id = co.id
    where r.status <> 'DNS' and r.piloto_id is not null
  ),
  pts as (
    select res.etapa, res.numero, res.piloto_id, res.status, res.posicao,
           -- valida: terminou, num lobby com o mínimo de pilotos no resultado
           res.status = 'FIN' and res.no_resultado >= param('campeonato_minimo_pilotos') as valida,
           case when res.status = 'FIN' and res.no_resultado >= param('campeonato_minimo_pilotos')
                then coalesce(c.pontos[res.posicao], 0) else 0 end as pts
    from res, c
  ),
  soma as (
    select ci.piloto_id, ci.inscrito_em,
           case when c.separacao = 'pi' then ci.numero else 1 end::integer as grupo,
           coalesce(sum(pts.pts), 0)::integer as pontos,
           count(*) filter (where pts.valida and pts.posicao = 1)::integer as vitorias,
           min(pts.posicao) filter (where pts.valida) as melhor,
           coalesce(jsonb_object_agg(pts.etapa::text,
                      jsonb_build_object('pos', pts.posicao, 'status', pts.status, 'pts', pts.pts))
                    filter (where pts.etapa is not null), '{}') as etapas
    from c
    join campeonato_inscricao ci on ci.campeonato_id = c.id and not ci.reserva and ci.numero is not null
    left join pts on pts.piloto_id = ci.piloto_id and (c.separacao is null or pts.numero = ci.numero)
    group by ci.piloto_id, ci.inscrito_em, c.separacao, ci.numero
  )
  select s.grupo,
         row_number() over (partition by s.grupo
                            order by s.pontos desc, s.vitorias desc, s.melhor nulls last, s.inscrito_em)::integer,
         s.piloto_id, p.psn_id, p.avatar_caminho, s.pontos, s.vitorias, s.etapas
  from soma s
  join piloto p on p.id = s.piloto_id
  order by 1, 2
$$;

create or replace function campeonato_fechar_inscricoes(p_campeonato uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  c        campeonato;
  r        record;
  v_n      integer;
  v_grupos integer;
  v_lobby  uuid;
  v_vagas  integer;
begin
  select * into c from campeonato where id = p_campeonato for update;
  if not found or c.inscricoes_fechadas_em is not null or c.encerrado_em is not null then
    return;
  end if;

  -- Mais de um lobby com o host inscrito: ele ocupa uma vaga também nos lobbies em que não corre
  -- (no GT7 quem cria a sala precisa estar nela), então cada lobby leva 15 pilotos + o host.
  v_vagas := c.pilotos;
  if c.separacao is not null and exists (select 1 from campeonato_inscricao
                                         where campeonato_id = c.id and piloto_id = c.criado_por) then
    v_vagas := ceil(c.pilotos / 16.0)::integer * 15;
  end if;

  -- Titulares: os primeiros a se inscrever, até as vagas; o resto é reserva.
  update campeonato_inscricao ci set reserva = o.ordem > v_vagas
  from (select piloto_id, row_number() over (order by inscrito_em, piloto_id) as ordem
        from campeonato_inscricao where campeonato_id = c.id) o
  where ci.campeonato_id = c.id and ci.piloto_id = o.piloto_id;

  update campeonato_inscricao ci set pi_na_divisao = p.pi
  from piloto p
  where ci.campeonato_id = c.id and p.id = ci.piloto_id;

  if c.separacao is null then
    update campeonato_inscricao set numero = 1 where campeonato_id = c.id and not reserva;
  else
    -- Seção 38.12: os titulares divididos por igual entre os lobbies (diferença de no máximo 1, os
    -- maiores primeiro), por PI (maior primeiro; quem nunca correu competitiva no fim) ou por
    -- inscrição (só os lobbies necessários, um a cada 16; os que sobram são cancelados abaixo).
    select count(*) into v_n from campeonato_inscricao where campeonato_id = c.id and not reserva;
    v_grupos := ceil(c.pilotos / 16.0)::integer;
    if c.separacao = 'inscricao' then
      v_grupos := greatest(1, least(v_grupos, ceil(v_n / 16.0)::integer));
    end if;
    update campeonato_inscricao ci set numero = o.grupo
    from (select ci2.piloto_id,
                 ntile(v_grupos) over (order by
                   case when c.separacao = 'pi' then (p.corridas_competitivas > 0) end desc,
                   case when c.separacao = 'pi' then p.pi end desc,
                   ci2.inscrito_em, ci2.piloto_id) as grupo
          from campeonato_inscricao ci2 join piloto p on p.id = ci2.piloto_id
          where ci2.campeonato_id = c.id and not ci2.reserva) o
    where ci.campeonato_id = c.id and ci.piloto_id = o.piloto_id;
    update campeonato_inscricao set numero = null where campeonato_id = c.id and reserva;
  end if;

  update campeonato set inscricoes_fechadas_em = now() where id = c.id;

  -- Lobby sem nenhum piloto (ex.: 2 lobbies por inscrição e só 12 inscritos): cancelado.
  for v_lobby in
    select cl.lobby_id from campeonato_lobby cl join lobby l on l.id = cl.lobby_id
    where cl.campeonato_id = c.id and l.estado = 'agendado'
      and not exists (select 1 from campeonato_inscricao ci
                      where ci.campeonato_id = c.id and ci.numero = cl.numero and not ci.reserva)
  loop
    update lobby set estado = 'cancelado', cancelado_por = 'sistema', cancelado_em = now() where id = v_lobby;
  end loop;

  -- Quem está no grid (ou na fila) de um lobby que não é o dele sai (o host fica: ver abaixo).
  update inscricao i set situacao = 'saiu', saiu_em = now(), gera_dns = false,
         presenca_confirmada_em = null, confirmado_por = null
  from campeonato_lobby cl
  join lobby l on l.id = cl.lobby_id
  join campeonato_inscricao ci on ci.campeonato_id = cl.campeonato_id
  where cl.campeonato_id = c.id and i.lobby_id = cl.lobby_id and ci.piloto_id = i.piloto_id
    and i.situacao in ('grid', 'fila') and l.estado = 'agendado' and l.horario_largada > now()
    and l.host_id <> i.piloto_id
    and (ci.reserva or ci.numero is distinct from cl.numero);

  -- Cada titular no grid das etapas do lobby dele que ainda não começaram.
  for r in
    select ci.piloto_id, cl.lobby_id
    from campeonato_inscricao ci
    join campeonato_lobby cl on cl.campeonato_id = ci.campeonato_id and cl.numero = ci.numero
    join lobby l on l.id = cl.lobby_id
    where ci.campeonato_id = c.id and not ci.reserva
      and l.estado = 'agendado' and l.horario_largada > now()
    order by cl.etapa, ci.inscrito_em
  loop
    begin
      insert into inscricao (lobby_id, piloto_id, situacao, entrou_grid_em)
      values (r.lobby_id, r.piloto_id, 'grid', now())
      on conflict (lobby_id, piloto_id) do update
        set situacao = 'grid', entrou_grid_em = now(), entrou_fila_em = null, saiu_em = null
        where inscricao.situacao not in ('grid', 'fila');
    exception when others then
      null;  -- ex.: saiu do paddock depois de se inscrever; pode entrar pelo lobby depois
    end;
  end loop;

  -- O host inscrito fica no grid de todos os lobbies que abre: no dele, pontua; nos outros,
  -- "não pontua, só host" (seção 5.9; a classificação só conta o lobby de cada piloto).
  if c.separacao is not null and exists (select 1 from campeonato_inscricao
                                         where campeonato_id = c.id and piloto_id = c.criado_por) then
    for r in
      select cl.lobby_id, l.host_id,
             not exists (select 1 from campeonato_inscricao ci
                         where ci.campeonato_id = c.id and ci.piloto_id = l.host_id
                           and not ci.reserva and ci.numero = cl.numero) as so_host
      from campeonato_lobby cl join lobby l on l.id = cl.lobby_id
      where cl.campeonato_id = c.id and l.estado = 'agendado' and l.horario_largada > now()
    loop
      begin
        insert into inscricao (lobby_id, piloto_id, situacao, entrou_grid_em, nao_pontua)
        values (r.lobby_id, r.host_id, 'grid', now(), r.so_host)
        on conflict (lobby_id, piloto_id) do update
          set situacao = 'grid', entrou_grid_em = case when inscricao.situacao = 'grid' then inscricao.entrou_grid_em else now() end,
              entrou_fila_em = null, saiu_em = null, nao_pontua = r.so_host;
      exception when others then
        null;
      end;
    end loop;
  end if;

  insert into notificacao (usuario_id, tipo, paddock_id, texto)
  select ci.piloto_id, 'campeonato', c.paddock_id,
         case when ci.reserva
              then format('🏆 "%s": as inscrições fecharam e você ficou na reserva (as %s vagas já estavam ocupadas).', c.nome, v_vagas)
              else format('🏆 "%s": inscrições fechadas. %sConfirme presença no dia de cada etapa.', c.nome,
                          coalesce('Você corre no ' || (case when c.separacao = 'pi' then 'lobby ' else '' end)
                                   || campeonato_nome_lobby(c.separacao, ci.numero)
                                   || coalesce(' (1ª etapa ' || (select campeonato_data(l.horario_largada)
                                                                 from campeonato_lobby cl join lobby l on l.id = cl.lobby_id
                                                                 where cl.campeonato_id = c.id and cl.numero = ci.numero
                                                                   and l.estado <> 'cancelado'
                                                                 order by cl.etapa limit 1) || ')', '')
                                   || '. ', ''))
         end
  from campeonato_inscricao ci
  where ci.campeonato_id = c.id;
end
$$;

revoke execute on function campeonato_conferir_inscricao() from public, anon, authenticated;
revoke execute on function campeonato_fechar_inscricoes(uuid) from public, anon, authenticated;
revoke execute on function campeonato_classificacao_interna(uuid) from public, anon, authenticated;
