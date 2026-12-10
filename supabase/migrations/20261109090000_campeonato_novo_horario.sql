-- Campeonato: abrir um novo horário (seção 38.16, pedido do Vitor em 09/11).
--
-- Com as inscrições abertas, o líder (ou o administrador) acrescenta um lobby em cada etapa, igual
-- ao lobby 1 (pista, configurações, região, carro, regras), só com outro horário no mesmo dia.
-- O campeonato ganha 16 vagas e, se era de um lobby só, passa a ter separação (por PI, Ouro/Prata,
-- ou por inscrição). A divisão entre os horários sai no fechamento das inscrições, como em todo
-- campeonato de mais de um lobby: quem já estava no grid do lobby 1 fica lá até o fechamento, e o
-- fechamento agora tira o piloto do lobby que não é o dele. Até 4 lobbies, dentro do teto de pilotos.
-- Parâmetro modulo_campeonato_novo_horario: 0 só o administrador, 1 o líder do paddock.

insert into parametros (chave, valor, descricao) values
  ('modulo_campeonato_novo_horario', 0, 'Abrir novo horário no campeonato (seção 38.16): 0 só administrador, 1 o líder do paddock');

-- ---------------------------------------------------------------------------
-- 1. Entrar no grid: no lobby do número do piloto (1 enquanto não houver divisão)
-- ---------------------------------------------------------------------------

create or replace function campeonato_grid_entrar(p_campeonato uuid, p_piloto uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_lobby  uuid;
  v_numero integer;
begin
  select coalesce(numero, 1) into v_numero from campeonato_inscricao
  where campeonato_id = p_campeonato and piloto_id = p_piloto;
  for v_lobby in
    select cl.lobby_id from campeonato_lobby cl join lobby l on l.id = cl.lobby_id
    where cl.campeonato_id = p_campeonato and cl.numero = coalesce(v_numero, 1)
      and l.estado = 'agendado' and l.horario_largada > now()
    order by cl.etapa
  loop
    begin
      insert into inscricao (lobby_id, piloto_id, situacao, entrou_grid_em)
      values (v_lobby, p_piloto, 'grid', now())
      on conflict (lobby_id, piloto_id) do update
        set situacao = 'grid', entrou_grid_em = now(), entrou_fila_em = null, saiu_em = null
        where inscricao.situacao not in ('grid', 'fila');
    exception when others then
      null;  -- ex.: saiu do paddock; pode entrar pelo lobby depois (como no fechamento)
    end;
  end loop;
end
$$;

-- ---------------------------------------------------------------------------
-- 2. Cancelar a inscrição tira dos grids também com mais de um lobby (quem estava no lobby 1
--    antes de abrir o novo horário); a reserva só sobe na hora com um lobby só.
-- ---------------------------------------------------------------------------

create or replace function campeonato_inscricao_grid() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  c           campeonato;
  v_titulares integer;
  v_sobe      uuid;
begin
  select * into c from campeonato
  where id = case when tg_op = 'DELETE' then old.campeonato_id else new.campeonato_id end;
  if not found or c.publicado_em is null
     or c.inscricoes_fechadas_em is not null or c.encerrado_em is not null then
    return null;
  end if;

  if tg_op = 'INSERT' then
    if c.separacao is not null then
      return null;  -- mais de um lobby: os grids saem no fechamento
    end if;
    select count(*) into v_titulares from campeonato_inscricao
    where campeonato_id = c.id and not reserva and piloto_id <> new.piloto_id;
    if v_titulares >= c.pilotos then
      update campeonato_inscricao set reserva = true, numero = null
      where campeonato_id = c.id and piloto_id = new.piloto_id;
      insert into notificacao (usuario_id, tipo, paddock_id, texto)
      values (new.piloto_id, 'campeonato', c.paddock_id,
              format('🏆 "%s": as %s vagas já estão ocupadas e você ficou na reserva. Se alguém sair, você sobe e entra nos grids.', c.nome, c.pilotos));
    else
      update campeonato_inscricao set reserva = false, numero = 1
      where campeonato_id = c.id and piloto_id = new.piloto_id;
      perform campeonato_grid_entrar(c.id, new.piloto_id);
    end if;
    return null;
  end if;

  -- DELETE: cancelou a inscrição.
  perform campeonato_grid_sair(c.id, old.piloto_id);
  if c.separacao is null and not old.reserva then
    select piloto_id into v_sobe from campeonato_inscricao
    where campeonato_id = c.id and reserva
    order by inscrito_em, piloto_id limit 1;
    if v_sobe is not null then
      update campeonato_inscricao set reserva = false, numero = 1
      where campeonato_id = c.id and piloto_id = v_sobe;
      perform campeonato_grid_entrar(c.id, v_sobe);
      insert into notificacao (usuario_id, tipo, paddock_id, texto)
      values (v_sobe, 'campeonato', c.paddock_id,
              format('🏆 "%s": abriu uma vaga e você saiu da reserva. Você já está no grid das etapas; no dia, é só confirmar presença.', c.nome));
    end if;
  end if;
  return null;
end
$$;

-- ---------------------------------------------------------------------------
-- 3. Fechamento: igual ao de 20/10, mais tirar o piloto dos lobbies que não são o dele
--    (e a reserva de todos) e devolver ao grid quem tinha saído.
-- ---------------------------------------------------------------------------

create or replace function campeonato_fechar_inscricoes(p_campeonato uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  c        campeonato;
  r        record;
  v_n      integer;
  v_grupos integer;
  v_lobby  uuid;
begin
  select * into c from campeonato where id = p_campeonato for update;
  if not found or c.inscricoes_fechadas_em is not null or c.encerrado_em is not null then
    return;
  end if;

  -- Titulares: os primeiros a se inscrever, até as vagas; o resto é reserva.
  update campeonato_inscricao ci set reserva = o.ordem > c.pilotos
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

  -- Quem está no grid (ou na fila) de um lobby que não é o dele sai (o host fica).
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

  insert into notificacao (usuario_id, tipo, paddock_id, texto)
  select ci.piloto_id, 'campeonato', c.paddock_id,
         case when ci.reserva
              then format('🏆 "%s": as inscrições fecharam e você ficou na reserva (as %s vagas já estavam ocupadas).', c.nome, c.pilotos)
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

-- ---------------------------------------------------------------------------
-- 4. Abrir novo horário
-- ---------------------------------------------------------------------------

-- p_horarios: um horário por etapa, na ordem das etapas (etapa cancelada: ignorado).
-- p_separacao: só quando o campeonato ainda é de um lobby ('pi' ou 'inscricao').
create function abrir_horario_campeonato(p_campeonato uuid, p_horarios jsonb,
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
    values (r.host_id, r.nome, r.pista, r.regiao, r.tipo, r.categoria, r.carro, r.bop, 16,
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
    where o.reserva and o.ordem <= v_novo * 16
  loop
    update campeonato_inscricao set reserva = false, numero = null
    where campeonato_id = c.id and piloto_id = r.piloto_id;
    insert into notificacao (usuario_id, tipo, paddock_id, texto)
    values (r.piloto_id, 'campeonato', c.paddock_id,
            format('🏆 "%s" abriu um novo horário e você saiu da reserva. O seu lobby sai quando as inscrições fecharem.', c.nome));
  end loop;

  if coalesce(p_avisar, true) then
    perform notificar_membros(c.paddock_id, 'campeonato',
      format('🏆 %s: pela procura, "%s" abriu um novo horário, com mais 16 vagas. Inscrições até %s.',
             p.sigla, c.nome, campeonato_data(c.inscricoes_ate)),
      v_usuario, true);
  end if;
  return v_novo;
end
$$;

revoke execute on function campeonato_grid_entrar(uuid, uuid) from public, anon, authenticated;
revoke execute on function campeonato_inscricao_grid() from public, anon, authenticated;
revoke execute on function campeonato_fechar_inscricoes(uuid) from public, anon, authenticated;
revoke execute on function abrir_horario_campeonato(uuid, jsonb, text, boolean) from public, anon;
grant  execute on function abrir_horario_campeonato(uuid, jsonb, text, boolean) to authenticated;
