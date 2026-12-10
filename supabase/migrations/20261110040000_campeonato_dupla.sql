-- Campeonato em dupla, etapa 1 (especificação, seção 38.17; pedido do Vitor em 10/11).
--
-- O campeonato pode ser em dupla, com três modos de formar as duplas: escolha do líder ('lider'),
-- pela classificação do app ('pi', equilibrada: maior PI com o menor) e escolha dos inscritos
-- ('inscritos', por convite). A dupla vale para o campeonato inteiro e corre sempre no mesmo lobby.
-- Número ímpar de titulares no fechamento: o último titular sem par (pela ordem de inscrição) vai
-- para a reserva. Pontos: cada piloto pela tabela do campeonato; a dupla soma os dois. Duas
-- classificações: duplas e pilotos.
--
-- Esta etapa: as colunas, a escolha do formato no rascunho (definir_dupla_campeonato), a formação
-- no fechamento das inscrições (campeonato_duplas_formar) e a classificação das duplas. Os convites
-- entre os inscritos e a tela do líder montando as duplas ficam para a etapa 2.

alter table campeonato add column dupla text check (dupla in ('lider', 'pi', 'inscritos'));
alter table campeonato_inscricao add column dupla smallint;

comment on column campeonato.dupla is
  'Campeonato em dupla (seção 38.17): lider, pi (equilibrada) ou inscritos; null = individual.';
comment on column campeonato_inscricao.dupla is
  'Número da dupla dentro do campeonato (os dois da dupla têm o mesmo); null = sem dupla.';

-- ---------------------------------------------------------------------------
-- Formato: só no rascunho (não muda depois de publicado). O site cria o rascunho, define o
-- formato e publica.
-- ---------------------------------------------------------------------------

create function definir_dupla_campeonato(p_campeonato uuid, p_modo text) returns void
language plpgsql security definer set search_path = public as $$
declare
  c      campeonato;
  v_modo text := nullif(btrim(coalesce(p_modo, '')), '');
begin
  select * into c from campeonato where id = p_campeonato for update;
  if not found then
    raise exception 'Campeonato não encontrado.';
  end if;
  if not eh_administrador()
     and not exists (select 1 from paddock where id = c.paddock_id and lider_id = usuario_atual()) then
    raise exception 'Só o líder do paddock define o formato do campeonato.';
  end if;
  if c.publicado_em is not null then
    raise exception 'O formato não muda depois de publicado.';
  end if;
  if v_modo is not null and v_modo not in ('lider', 'pi', 'inscritos') then
    raise exception 'Escolha como formar as duplas: escolha do líder, pela classificação do app ou escolha dos inscritos.';
  end if;
  update campeonato set dupla = v_modo where id = c.id;
end
$$;

-- ---------------------------------------------------------------------------
-- Vagas: em dupla com mais de um lobby, 14 por lobby (7 duplas; a dupla não se separa e o host
-- ocupa uma das 16 vagas, seção 38.16). Em dupla com um lobby, número par.
-- ---------------------------------------------------------------------------

create function campeonato_vagas_do(p_campeonato uuid) returns integer
language sql stable security definer set search_path = public as $$
  select case
           when c.dupla is null then campeonato_vagas(c.pilotos, c.separacao)
           when c.separacao is null then c.pilotos - c.pilotos % 2
           else ceil(c.pilotos / 16.0)::integer * 14
         end
  from campeonato c where c.id = p_campeonato
$$;

-- ---------------------------------------------------------------------------
-- Formação das duplas e divisão entre os lobbies, no fechamento (chamada por
-- campeonato_fechar_inscricoes, depois de marcar titulares e reservas).
-- ---------------------------------------------------------------------------

create function campeonato_duplas_formar(p_campeonato uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  c        campeonato;
  v_n      integer;
  v_g      integer;
  v_impar  uuid;
begin
  select * into c from campeonato where id = p_campeonato;
  if not found or c.dupla is null then
    return;
  end if;

  -- Reserva não tem dupla; a dupla em que um dos dois ficou na reserva se desfaz.
  update campeonato_inscricao ci set dupla = null
  where ci.campeonato_id = c.id and ci.dupla is not null
    and (ci.reserva or exists (select 1 from campeonato_inscricao o
                               where o.campeonato_id = c.id and o.dupla = ci.dupla
                                 and o.piloto_id <> ci.piloto_id and o.reserva));
  -- No modo pelo app, as duplas saem todas aqui.
  if c.dupla = 'pi' then
    update campeonato_inscricao set dupla = null where campeonato_id = c.id;
  end if;

  -- Ímpar: o último titular sem par, pela ordem de inscrição, vai para a reserva.
  select count(*) into v_n from campeonato_inscricao where campeonato_id = c.id and not reserva;
  if v_n % 2 = 1 then
    select piloto_id into v_impar from campeonato_inscricao
    where campeonato_id = c.id and not reserva and dupla is null
    order by inscrito_em desc, piloto_id desc limit 1;
    update campeonato_inscricao set reserva = true, numero = null
    where campeonato_id = c.id and piloto_id = v_impar;
    v_n := v_n - 1;
  end if;
  update campeonato_inscricao set numero = null, dupla = null where campeonato_id = c.id and reserva;
  if v_n = 0 then
    return;
  end if;

  -- Quantos lobbies: todos os criados por PI; por inscrição, só os necessários (14 em cada).
  v_g := case when c.separacao is null then 1 else ceil(c.pilotos / 16.0)::integer end;
  if c.separacao = 'inscricao' then
    v_g := greatest(1, least(v_g, ceil(v_n / 14.0)::integer));
  end if;

  if c.dupla = 'pi' then
    -- Primeiro os lobbies, de duas em duas vagas (os grupos ficam pares, os maiores primeiro):
    -- por PI (maior primeiro; quem nunca correu competitiva no fim) ou por inscrição.
    update campeonato_inscricao ci set numero = o.grupo
    from (select ci2.piloto_id,
                 least(v_g, floor((ceil(row_number() over (order by
                   case when c.separacao = 'pi' then (p.corridas_competitivas > 0) end desc,
                   case when c.separacao = 'pi' then p.pi end desc,
                   ci2.inscrito_em, ci2.piloto_id) / 2.0) - 1) * v_g / (v_n / 2))::integer + 1) as grupo
          from campeonato_inscricao ci2 join piloto p on p.id = ci2.piloto_id
          where ci2.campeonato_id = c.id and not ci2.reserva) o
    where ci.campeonato_id = c.id and ci.piloto_id = o.piloto_id;

    -- Depois as duplas, dentro de cada lobby, equilibradas: o maior PI com o menor, o 2º com o
    -- penúltimo... (quem nunca correu competitiva conta como o menor PI).
    update campeonato_inscricao ci set dupla = o.dupla
    from (select piloto_id, (numero - 1) * 32 + least(i, m + 1 - i) as dupla
          from (select ci2.piloto_id, ci2.numero,
                       row_number() over (partition by ci2.numero
                                          order by (p.corridas_competitivas > 0) desc, p.pi desc,
                                                   ci2.inscrito_em, ci2.piloto_id) as i,
                       count(*) over (partition by ci2.numero) as m
                from campeonato_inscricao ci2 join piloto p on p.id = ci2.piloto_id
                where ci2.campeonato_id = c.id and not ci2.reserva) x) o
    where ci.campeonato_id = c.id and ci.piloto_id = o.piloto_id;
  else
    -- Escolha do líder ou dos inscritos: a dupla já formada fica junta; quem está sem par vai
    -- sozinho (o líder monta, ou os sem par se convidam, até a 1ª etapa). Por PI, pela média da
    -- dupla; por inscrição, pela inscrição mais antiga da dupla. Cada unidade vai para o lobby do
    -- meio dela na fila (a dupla não se separa: a diferença entre os lobbies pode chegar a 2).
    update campeonato_inscricao ci set numero = o.grupo
    from (select u.unidade,
                 least(v_g, floor((coalesce(sum(u.tam) over (order by u.forte desc, u.media desc, u.inscrito, u.unidade
                                                             rows between unbounded preceding and 1 preceding), 0)
                                  + u.tam / 2.0) * v_g / v_n)::integer + 1) as grupo
          from (select coalesce(ci2.dupla::text, ci2.piloto_id::text) as unidade, count(*) as tam,
                       case when c.separacao = 'pi' then bool_and(p.corridas_competitivas > 0) end as forte,
                       case when c.separacao = 'pi' then avg(p.pi) end as media,
                       min(ci2.inscrito_em) as inscrito
                from campeonato_inscricao ci2 join piloto p on p.id = ci2.piloto_id
                where ci2.campeonato_id = c.id and not ci2.reserva
                group by 1) u) o
    where ci.campeonato_id = c.id and not ci.reserva
      and coalesce(ci.dupla::text, ci.piloto_id::text) = o.unidade;
  end if;
end
$$;

-- ---------------------------------------------------------------------------
-- Fechamento: o de 20261109120000 com as vagas do campeonato em dupla, a formação das duplas e a
-- dupla no aviso.
-- ---------------------------------------------------------------------------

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

  -- Mais de um lobby: 15 por lobby + o host (seção 38.16); em dupla, 14 (seção 38.17).
  v_vagas := campeonato_vagas_do(c.id);

  -- Titulares: os primeiros a se inscrever, até as vagas; o resto é reserva.
  update campeonato_inscricao ci set reserva = o.ordem > v_vagas
  from (select piloto_id, row_number() over (order by inscrito_em, piloto_id) as ordem
        from campeonato_inscricao where campeonato_id = c.id) o
  where ci.campeonato_id = c.id and ci.piloto_id = o.piloto_id;

  update campeonato_inscricao ci set pi_na_divisao = p.pi
  from piloto p
  where ci.campeonato_id = c.id and p.id = ci.piloto_id;

  if c.dupla is not null then
    perform campeonato_duplas_formar(c.id);
  elsif c.separacao is null then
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
         case when ci.reserva and c.dupla is not null
              then format('🏆 "%s": as inscrições fecharam e você ficou na reserva (as vagas já estavam ocupadas ou faltou par para fechar as duplas).', c.nome)
              when ci.reserva
              then format('🏆 "%s": as inscrições fecharam e você ficou na reserva (as %s vagas já estavam ocupadas).', c.nome, v_vagas)
              else format('🏆 "%s": inscrições fechadas. %s%sConfirme presença no dia de cada etapa.', c.nome,
                          case when c.dupla is null then ''
                               else coalesce('Sua dupla: ' || (select p.psn_id from campeonato_inscricao o
                                                               join piloto p on p.id = o.piloto_id
                                                               where o.campeonato_id = c.id and o.dupla = ci.dupla
                                                                 and o.piloto_id <> ci.piloto_id limit 1) || '. ',
                                             'Sua dupla ainda vai ser definida, até a 1ª etapa. ')
                          end,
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

-- ---------------------------------------------------------------------------
-- Classificação das duplas: a soma dos pontos dos dois, com os mesmos pontos da classificação
-- dos pilotos (e a mesma visibilidade: lê campeonato_classificacao). Desempate: mais vitórias,
-- melhor resultado, a inscrição mais antiga da dupla.
-- ---------------------------------------------------------------------------

create function campeonato_classificacao_duplas(p_campeonato uuid)
returns table (
  grupo integer, posicao integer, dupla integer, pilotos jsonb,
  pontos integer, vitorias integer, etapas jsonb
)
language sql stable security definer set search_path = public as $$
  with k as (
    select k.*, ci.dupla, ci.inscrito_em
    from campeonato_classificacao(p_campeonato) k
    join campeonato_inscricao ci on ci.campeonato_id = p_campeonato and ci.piloto_id = k.piloto_id
    where ci.dupla is not null
  ),
  por_etapa as (
    select k.dupla, e.key as etapa, sum(coalesce((e.value ->> 'pts')::integer, 0))::integer as pts,
           min((e.value ->> 'pos')::integer) filter (where e.value ->> 'status' = 'FIN') as melhor
    from k, jsonb_each(k.etapas) e
    group by k.dupla, e.key
  ),
  d as (
    select k.dupla::integer as dupla, min(k.grupo)::integer as grupo,
           sum(k.pontos)::integer as pontos, sum(k.vitorias)::integer as vitorias,
           min(k.inscrito_em) as inscrito,
           jsonb_agg(jsonb_build_object('piloto_id', k.piloto_id, 'psn_id', k.psn_id,
                                        'avatar_caminho', k.avatar_caminho, 'pontos', k.pontos)
                     order by k.pontos desc, k.posicao) as pilotos
    from k
    group by k.dupla
  )
  select d.grupo,
         row_number() over (partition by d.grupo
                            order by d.pontos desc, d.vitorias desc,
                                     (select min(pe.melhor) from por_etapa pe where pe.dupla = d.dupla) nulls last,
                                     d.inscrito)::integer,
         d.dupla, d.pilotos, d.pontos, d.vitorias,
         coalesce((select jsonb_object_agg(pe.etapa, jsonb_build_object('pts', pe.pts))
                   from por_etapa pe where pe.dupla = d.dupla), '{}')
  from d
  order by 1, 2
$$;

revoke execute on function definir_dupla_campeonato(uuid, text) from public, anon;
grant  execute on function definir_dupla_campeonato(uuid, text) to authenticated;
revoke execute on function campeonato_vagas_do(uuid) from public, anon;
grant  execute on function campeonato_vagas_do(uuid) to authenticated;
revoke execute on function campeonato_duplas_formar(uuid) from public, anon, authenticated;
revoke execute on function campeonato_fechar_inscricoes(uuid) from public, anon, authenticated;
revoke execute on function campeonato_classificacao_duplas(uuid) from public, anon;
grant  execute on function campeonato_classificacao_duplas(uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- Abrir novo horário: o de 20261109120000, com as vagas do campeonato em dupla (14 por lobby)
-- na volta da reserva.
-- ---------------------------------------------------------------------------

create or replace function abrir_horario_campeonato(p_campeonato uuid, p_horarios jsonb,
                                         p_separacao text default 'pi', p_avisar boolean default true)
returns integer
language plpgsql security definer set search_path = public as $$
declare
  v_usuario uuid := usuario_atual();
  c         campeonato;
  p         paddock;
  v_novo    integer;
  v_sep     text;
  r         record;
  v_h       timestamptz;
  v_lobby   uuid;
begin
  select * into c from campeonato where id = p_campeonato for update;
  if not found then
    raise exception 'Campeonato não encontrado.';
  end if;
  select * into p from paddock where id = c.paddock_id;
  if not eh_administrador() then
    if p.lider_id is distinct from v_usuario then
      raise exception 'Só o líder do paddock abre um novo horário.';
    end if;
    if coalesce(param('modulo_campeonato_novo_horario'), 0) < 1 then
      raise exception 'Abrir novo horário ainda não está liberado.';
    end if;
  end if;
  if c.publicado_em is null or c.inscricoes_fechadas_em is not null or c.encerrado_em is not null then
    raise exception 'Só dá para abrir um novo horário com as inscrições abertas.';
  end if;

  select coalesce(max(numero), 1) + 1 into v_novo from campeonato_lobby where campeonato_id = c.id;
  if v_novo > 4 then
    raise exception 'O campeonato já tem 4 horários por etapa, o máximo.';
  end if;
  if v_novo * 16 > campeonato_pilotos_teto(c.paddock_id) then
    raise exception 'Com mais um horário o campeonato passaria de % pilotos, o teto deste paddock.', campeonato_pilotos_teto(c.paddock_id);
  end if;
  v_sep := coalesce(c.separacao, p_separacao);
  if v_sep is null or v_sep not in ('pi', 'inscricao') then
    raise exception 'Escolha como dividir os horários: por PI ou por ordem de inscrição.';
  end if;
  if jsonb_typeof(p_horarios) is distinct from 'array' or jsonb_array_length(p_horarios) <> c.etapas then
    raise exception 'Informe um horário para cada uma das % etapas.', c.etapas;
  end if;

  -- Um lobby novo em cada etapa, copiado do lobby 1.
  for r in
    select cl.etapa, cl.a_completar, l.*
    from campeonato_lobby cl join lobby l on l.id = cl.lobby_id
    where cl.campeonato_id = c.id and cl.numero = 1
    order by cl.etapa
  loop
    if r.estado = 'cancelado' then
      continue;
    end if;
    if r.estado <> 'agendado' or r.horario_largada <= now() then
      raise exception 'A etapa % já começou: não dá para abrir um novo horário.', r.etapa;
    end if;
    begin
      v_h := (p_horarios ->> (r.etapa - 1))::timestamptz;
    exception when others then
      v_h := null;
    end;
    if v_h is null then
      raise exception 'Falta o horário da etapa %.', r.etapa;
    end if;
    if v_h <= now() then
      raise exception 'O novo horário da etapa % já passou.', r.etapa;
    end if;
    if (v_h at time zone 'America/Sao_Paulo')::date <> (r.horario_largada at time zone 'America/Sao_Paulo')::date then
      raise exception 'O novo horário da etapa % precisa ser no mesmo dia (%).', r.etapa,
        to_char(r.horario_largada at time zone 'America/Sao_Paulo', 'DD/MM');
    end if;
    if exists (select 1 from campeonato_lobby cl2 join lobby l2 on l2.id = cl2.lobby_id
               where cl2.campeonato_id = c.id and cl2.etapa = r.etapa and l2.estado <> 'cancelado'
                 and l2.horario_largada = v_h) then
      raise exception 'A etapa % já tem um lobby nesse horário.', r.etapa;
    end if;

    insert into lobby (host_id, nome, pista, regiao, tipo, categoria, carro, bop, vagas,
                       configuracoes, horario_largada, horario_original, paddock_id)
    values (c.criado_por, r.nome, r.pista, r.regiao, r.tipo, r.categoria, r.carro, r.bop, 16,
            r.configuracoes, v_h, v_h, r.paddock_id)
    returning id into v_lobby;
    insert into campeonato_lobby (lobby_id, campeonato_id, etapa, numero, a_completar)
    values (v_lobby, c.id, r.etapa, v_novo, r.a_completar);
  end loop;

  update campeonato set pilotos = v_novo * 16, separacao = v_sep where id = c.id;

  -- Nomes com a divisão (Ouro, Prata...) ou o número do lobby, e 16 vagas em cada.
  update lobby l set nome = c.nome || ' · Etapa ' || cl.etapa || ' · ' || campeonato_nome_lobby(v_sep, cl.numero),
                     vagas = 16
  from campeonato_lobby cl
  where cl.campeonato_id = c.id and l.id = cl.lobby_id and l.estado = 'agendado';

  -- Com mais vagas, a reserva (pela ordem de inscrição) volta a ser titular; o lobby sai no fechamento.
  for r in
    select o.piloto_id from (
      select piloto_id, reserva, row_number() over (order by inscrito_em, piloto_id) as ordem
      from campeonato_inscricao where campeonato_id = c.id) o
    where o.reserva and o.ordem <= campeonato_vagas_do(c.id)
  loop
    update campeonato_inscricao set reserva = false, numero = null
    where campeonato_id = c.id and piloto_id = r.piloto_id;
    insert into notificacao (usuario_id, tipo, paddock_id, texto)
    values (r.piloto_id, 'campeonato', c.paddock_id,
            format('🏆 "%s" abriu um novo horário e você saiu da reserva. O seu lobby sai quando as inscrições fecharem.', c.nome));
  end loop;

  if coalesce(p_avisar, true) then
    perform notificar_membros(c.paddock_id, 'campeonato',
      format('🏆 %s: pela procura, "%s" abriu um novo horário, com mais vagas. Inscrições até %s.',
             p.sigla, c.nome, campeonato_data(c.inscricoes_ate)),
      v_usuario, true);
  end if;
  return v_novo;
end
$$;

revoke execute on function abrir_horario_campeonato(uuid, jsonb, text, boolean) from public, anon;
grant  execute on function abrir_horario_campeonato(uuid, jsonb, text, boolean) to authenticated;
