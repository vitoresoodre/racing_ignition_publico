-- Lobby estruturado: 2 corridas em sequência, etapa 1 (banco). Pedido do Vitor em 24/10;
-- seção 61 da especificação.
--
-- O bloco é feito de lobbies de verdade ligados por lobby.estrutura_id (Corrida 1 = ordem 1,
-- Corrida 2 = ordem 2). Cada corrida tem resultado, PI, print, contestação, incidente e DNS
-- próprios; o bloco amarra inscrição, fila, confirmação, código da sala e horário:
--
-- * criar_lobby_estruturado: cria a Corrida 1 (por criar_lobby) e a Corrida 2 (início = fim
--   estimado da 1 + intervalo); a cota do plano conta as duas (61.9);
-- * espelho da inscrição: até a largada da Corrida 1, toda mudança no grid/fila dela vale também
--   na Corrida 2 (inscricao_estrutura_espelho); a Corrida 2 não aceita entrada própria
--   (inscricao_estrutura_barrar); depois da largada da 1, quem sai da 2 leva DNS (saida_gera_dns);
-- * propagação no lobby (lobby_estrutura_propagar): adiar a 1 empurra a 2, cancelar a 1 antes da
--   largada cancela a 2 (inclusive sem código, com uma punição só), host, vagas e regras andam
--   juntos, e a 1 que vira amistosa (seção 5.10) leva a 2;
-- * código da sala espelhado (lobby_codigo_estrutura);
-- * trava de horário (seção 59): as corridas do bloco não conflitam entre si e, para os outros,
--   o bloco é uma janela só (lobby_janela_inicio/fim);
-- * tick e lembrete: confirmação, lembrete e remoção só na Corrida 1;
-- * a Corrida 2 só é publicada depois da 1 (corrida_estrutura_ordem);
-- * fora da primeira versão: dupla, multiclasse, lobby secundário (lobby_estrutura_conferir).
-- Funções existentes partem das definições do banco em 24/10.

insert into parametros (chave, valor, descricao) values
  ('modulo_lobby_estruturado', 0, 'Lobby estruturado (seção 61): 0 só o administrador, 1 todos'),
  ('estruturado_intervalo_min', 10, 'Lobby estruturado: intervalo padrão entre as corridas, em minutos (0 a 60)');

create table lobby_estrutura (
  id                uuid primary key default gen_random_uuid(),
  criado_por        uuid references piloto (id) on delete set null,
  intervalo_min     integer not null check (intervalo_min between 0 and 60),
  grid_invertido_c2 boolean not null default false,
  criado_em         timestamptz not null default now()
);
alter table lobby_estrutura enable row level security;
create policy lobby_estrutura_ler on lobby_estrutura for select to authenticated using (true);
grant select on lobby_estrutura to authenticated;
grant select on lobby_estrutura to service_role;

alter table lobby
  add column estrutura_id    uuid references lobby_estrutura (id),
  add column estrutura_ordem smallint;
alter table lobby add constraint lobby_estrutura_par
  check ((estrutura_id is null) = (estrutura_ordem is null) and (estrutura_ordem is null or estrutura_ordem >= 1));
create unique index lobby_estrutura_ordem_unica on lobby (estrutura_id, estrutura_ordem) where estrutura_id is not null;

-- ---------------------------------------------------------------------------
-- Janela do bloco (seção 61.7)
-- ---------------------------------------------------------------------------

create function lobby_janela_inicio(p_lobby uuid) returns timestamptz
language sql stable security definer set search_path = public as $$
  select coalesce(
    (select min(o.horario_largada) from lobby l join lobby o on o.estrutura_id = l.estrutura_id
     where l.id = p_lobby and o.estado = 'agendado'),
    (select horario_largada from lobby where id = p_lobby))
$$;

create function lobby_janela_fim(p_lobby uuid) returns timestamptz
language sql stable security definer set search_path = public as $$
  select coalesce(
    (select max(lobby_fim_estimado(o.horario_largada, o.pista, o.configuracoes))
     from lobby l join lobby o on o.estrutura_id = l.estrutura_id
     where l.id = p_lobby and o.estado = 'agendado'),
    (select lobby_fim_estimado(horario_largada, pista, configuracoes) from lobby where id = p_lobby))
$$;

-- Corrida 1 do bloco (null fora de bloco).
create function estrutura_corrida1(p_lobby uuid) returns lobby
language sql stable security definer set search_path = public as $$
  select c.* from lobby l join lobby c on c.estrutura_id = l.estrutura_id and c.estrutura_ordem = 1
  where l.id = p_lobby
$$;

-- ---------------------------------------------------------------------------
-- Criação
-- ---------------------------------------------------------------------------

create function criar_lobby_estruturado(
  p_nome            text,
  p_tipo            tipo_corrida,
  p_vagas           integer,
  p_horario_largada timestamptz,
  p_pista1          text,
  p_cfg1            jsonb,
  p_pista2          text,
  p_cfg2            jsonb,
  p_categoria       text    default null,
  p_carro           text    default null,
  p_bop             boolean default true,
  p_regiao          text    default null,
  p_configuracoes   jsonb   default '{}',
  p_codigo_sala     text    default null,
  p_paddock         uuid    default null,
  p_intervalo_min   integer default null,
  p_grid_invertido  boolean default false
) returns uuid
language plpgsql security definer set search_path = public as $$
declare
  v_usuario   uuid := usuario_atual();
  v_nome      text := trim(coalesce(p_nome, ''));
  v_intervalo integer := coalesce(p_intervalo_min, param('estruturado_intervalo_min')::integer);
  v_comum     jsonb := coalesce(p_configuracoes, '{}');
  v_cfg1      jsonb;
  v_cfg2      jsonb;
  v_est       uuid;
  c1          lobby;
  v_c1        uuid;
  v_c2        uuid;
  v_inicio2   timestamptz;
  v_codigo    text;
begin
  if coalesce(param('modulo_lobby_estruturado'), 0) < 1 and not eh_administrador() then
    raise exception 'O lobby estruturado ainda não está liberado.';
  end if;
  if v_nome = '' then
    raise exception 'Informe o nome do lobby.';
  end if;
  if v_intervalo is null or v_intervalo not between 0 and 60 then
    raise exception 'Intervalo entre as corridas: de 0 a 60 minutos.';
  end if;
  v_cfg1 := v_comum || coalesce(p_cfg1, '{}');
  v_cfg2 := v_comum || coalesce(p_cfg2, '{}') || jsonb_build_object('grid_invertido', coalesce(p_grid_invertido, false));
  if lobby_eh_multiclasse(v_cfg1) or lobby_eh_multiclasse(v_cfg2) then
    raise exception 'O lobby estruturado ainda não aceita multiclasse.';
  end if;
  if nullif(trim(p_pista2), '') is null then
    raise exception 'Informe a pista da Corrida 2.';
  end if;

  insert into lobby_estrutura (criado_por, intervalo_min, grid_invertido_c2)
  values (v_usuario, v_intervalo, coalesce(p_grid_invertido, false))
  returning id into v_est;

  -- Corrida 1: o caminho de sempre (validações, cota, host no grid, código, aviso ao paddock).
  v_c1 := criar_lobby(
    v_nome || ' · Corrida 1', p_pista1, p_tipo, p_vagas, p_horario_largada, p_categoria, p_carro, p_bop,
    p_regiao, v_cfg1, p_codigo_sala, p_paddock);
  update lobby set estrutura_id = v_est, estrutura_ordem = 1 where id = v_c1;
  select * into c1 from lobby where id = v_c1;

  -- Corrida 2: começa no fim estimado da 1 + intervalo; a cota do plano a conta como mais um lobby.
  v_inicio2 := lobby_fim_estimado(c1.horario_largada, c1.pista, c1.configuracoes) + v_intervalo * interval '1 minute';
  v_cfg2 := validar_configuracoes(p_tipo, v_cfg2);
  if p_tipo = 'competitiva' then
    v_cfg2 := v_cfg2 - 'pp_maximo';
  end if;
  begin
    insert into lobby (host_id, nome, pista, regiao, tipo, categoria, carro, bop, vagas, configuracoes,
                       horario_largada, horario_original, paddock_id, estrutura_id, estrutura_ordem)
    values (c1.host_id, v_nome || ' · Corrida 2', trim(p_pista2), c1.regiao, c1.tipo, c1.categoria, c1.carro,
            c1.bop, c1.vagas, v_cfg2, v_inicio2, v_inicio2, c1.paddock_id, v_est, 2)
    returning id into v_c2;
  exception when others then
    if sqlerrm like 'Seu plano%' or sqlerrm like 'Criar %plano%' then
      raise exception 'O lobby estruturado conta como 2 lobbies na cota do plano. %', sqlerrm;
    end if;
    raise;
  end;

  select codigo into v_codigo from lobby_codigo where lobby_id = c1.id;
  if v_codigo is not null then
    insert into lobby_codigo (lobby_id, codigo) values (v_c2, v_codigo);
  end if;

  -- O host no grid da Corrida 2 (pelo espelho, como todo o resto da inscrição).
  perform set_config('ri.espelho_estrutura', '1', true);
  insert into inscricao (lobby_id, piloto_id, situacao, entrou_grid_em)
  select v_c2, i.piloto_id, i.situacao, i.entrou_grid_em
  from inscricao i where i.lobby_id = c1.id;
  perform set_config('ri.espelho_estrutura', '', true);

  return c1.id;
end
$$;

-- ---------------------------------------------------------------------------
-- Inscrição: espelho da Corrida 1 na 2 e trava da 2
-- ---------------------------------------------------------------------------

create function inscricao_estrutura_espelho() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  l lobby;
begin
  if current_setting('ri.espelho_estrutura', true) = '1' then
    return null;
  end if;
  select * into l from lobby where id = new.lobby_id;
  if l.estrutura_ordem is distinct from 1 or l.fechado_em is not null then
    return null;
  end if;

  perform set_config('ri.espelho_estrutura', '1', true);
  insert into inscricao (lobby_id, piloto_id, situacao, entrou_fila_em, entrou_grid_em, isento_dns,
                         presenca_confirmada_em, confirmado_por, saiu_em, gera_dns)
  select o.id, new.piloto_id, new.situacao, new.entrou_fila_em, new.entrou_grid_em, new.isento_dns,
         new.presenca_confirmada_em, new.confirmado_por, new.saiu_em, new.gera_dns
  from lobby o
  where o.estrutura_id = l.estrutura_id and o.estrutura_ordem > 1 and o.estado = 'agendado' and o.fechado_em is null
  on conflict (lobby_id, piloto_id) do update set
    situacao               = excluded.situacao,
    entrou_fila_em         = excluded.entrou_fila_em,
    entrou_grid_em         = excluded.entrou_grid_em,
    isento_dns             = excluded.isento_dns,
    presenca_confirmada_em = excluded.presenca_confirmada_em,
    confirmado_por         = excluded.confirmado_por,
    saiu_em                = excluded.saiu_em,
    gera_dns               = excluded.gera_dns;
  perform set_config('ri.espelho_estrutura', '', true);
  return null;
end
$$;

create trigger inscricao_estrutura_espelho after insert or update on inscricao
  for each row execute function inscricao_estrutura_espelho();

create function inscricao_estrutura_barrar() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  l  lobby;
  c1 lobby;
begin
  if current_setting('ri.espelho_estrutura', true) = '1' then
    return new;
  end if;
  select * into l from lobby where id = new.lobby_id;
  if l.estrutura_ordem is null or l.estrutura_ordem = 1 then
    return new;
  end if;
  c1 := estrutura_corrida1(new.lobby_id);
  if tg_op = 'INSERT' or (new.situacao in ('grid', 'fila') and old.situacao not in ('grid', 'fila')) then
    raise exception 'Para entrar no lobby estruturado, entre pela Corrida 1: a inscrição vale para as duas corridas.';
  end if;
  if c1.fechado_em is null and c1.estado = 'agendado' and new.situacao is distinct from old.situacao then
    raise exception 'Até a largada da Corrida 1, faça isso pela Corrida 1: vale para as duas corridas.';
  end if;
  return new;
end
$$;

create trigger inscricao_estrutura_barrar before insert or update on inscricao
  for each row execute function inscricao_estrutura_barrar();

-- ---------------------------------------------------------------------------
-- Lobby: o que a Corrida 1 leva para a 2
-- ---------------------------------------------------------------------------

create function lobby_estrutura_propagar() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.estrutura_ordem is distinct from 1 then
    return null;
  end if;
  perform set_config('ri.propaga_estrutura', '1', true);

  -- Largou com menos que o mínimo e virou amistosa (seção 5.10; acontece logo depois de a sala
  -- fechar, na largada): a 2 vai junto.
  if new.tipo = 'amistosa' and old.tipo = 'competitiva' then
    update lobby set tipo = 'amistosa', virou_amistosa_em = new.virou_amistosa_em
    where estrutura_id = new.estrutura_id and estrutura_ordem > 1 and estado = 'agendado' and tipo = 'competitiva';
  end if;

  -- O resto só vale até a largada da Corrida 1.
  if old.fechado_em is not null then
    perform set_config('ri.propaga_estrutura', '', true);
    return null;
  end if;

  -- Adiar a Corrida 1 empurra a 2, mantendo a distância.
  if new.horario_largada <> old.horario_largada then
    -- (o adiamento só anda para frente; se o horário voltar, pelo banco, o original volta junto)
    update lobby set horario_largada = horario_largada + (new.horario_largada - old.horario_largada),
                     horario_original = least(horario_original, horario_largada + (new.horario_largada - old.horario_largada)),
                     aviso_confirmacao_em = null, remocao_feita_em = null
    where estrutura_id = new.estrutura_id and estrutura_ordem > 1 and estado = 'agendado' and fechado_em is null;
  end if;

  -- Cancelar antes da largada (host, organização ou sem código da sala): cancela o bloco.
  if new.estado = 'cancelado' and old.estado = 'agendado' then
    update lobby set estado = 'cancelado', cancelado_por = new.cancelado_por, cancelado_em = new.cancelado_em,
                     sem_codigo_em = new.sem_codigo_em, fechado_em = coalesce(new.fechado_em, fechado_em)
    where estrutura_id = new.estrutura_id and estrutura_ordem > 1 and estado = 'agendado';
  end if;

  -- Host, vagas e o que é comum às duas corridas.
  if new.host_id <> old.host_id or new.vagas <> old.vagas or new.regiao is distinct from old.regiao
     or new.configuracoes -> 'regras_host' is distinct from old.configuracoes -> 'regras_host'
     or new.configuracoes -> 'discord' is distinct from old.configuracoes -> 'discord' then
    update lobby set host_id = new.host_id, vagas = new.vagas, regiao = new.regiao,
      configuracoes = (configuracoes - 'regras_host' - 'discord')
                      || jsonb_strip_nulls(jsonb_build_object('regras_host', new.configuracoes -> 'regras_host',
                                                              'discord', new.configuracoes -> 'discord'))
    where estrutura_id = new.estrutura_id and estrutura_ordem > 1 and estado = 'agendado' and fechado_em is null;
  end if;
  perform set_config('ri.propaga_estrutura', '', true);
  return null;
end
$$;

create trigger lobby_estrutura_propagar after update on lobby
  for each row execute function lobby_estrutura_propagar();

-- Até a largada da Corrida 1, horário e estado da 2 só mudam pelo bloco (61.8).
create function lobby_estrutura_barrar() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  c1 lobby;
begin
  if new.estrutura_ordem is null or new.estrutura_ordem = 1
     or current_setting('ri.propaga_estrutura', true) = '1' then
    return new;
  end if;
  if new.horario_largada is not distinct from old.horario_largada and new.estado is not distinct from old.estado then
    return new;
  end if;
  c1 := estrutura_corrida1(new.id);
  if c1.estado = 'agendado' and c1.fechado_em is null then
    raise exception 'Até a largada da Corrida 1, adie ou cancele pela Corrida 1: vale para as duas corridas.';
  end if;
  return new;
end
$$;

create trigger lobby_estrutura_barrar before update of horario_largada, estado on lobby
  for each row execute function lobby_estrutura_barrar();

-- Lobby secundário, dupla e multiclasse ficam fora do bloco (61.10).
create function lobby_estrutura_conferir() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.secundario_de is not null
     and exists (select 1 from lobby where id = new.secundario_de and estrutura_id is not null) then
    raise exception 'O lobby estruturado não tem lobby secundário.';
  end if;
  if new.estrutura_id is not null and (new.formato_time is not null or lobby_eh_multiclasse(new.configuracoes)) then
    raise exception 'O lobby estruturado ainda não aceita corrida em dupla nem multiclasse.';
  end if;
  return new;
end
$$;

create trigger lobby_estrutura_conferir before insert or update of estrutura_id, formato_time, secundario_de on lobby
  for each row execute function lobby_estrutura_conferir();

-- Código da sala: um só para as duas corridas.
create function lobby_codigo_estrutura() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into lobby_codigo (lobby_id, codigo)
  select o.id, new.codigo
  from lobby l join lobby o on o.estrutura_id = l.estrutura_id and o.estrutura_ordem > 1
  where l.id = new.lobby_id and l.estrutura_ordem = 1 and o.estado = 'agendado'
  on conflict (lobby_id) do update set codigo = excluded.codigo, atualizado_em = now();
  return null;
end
$$;

create trigger lobby_codigo_estrutura after insert or update of codigo on lobby_codigo
  for each row execute function lobby_codigo_estrutura();

-- A Corrida 2 só é publicada depois da 1 (61.6).
create function corrida_estrutura_ordem() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  l lobby;
begin
  select * into l from lobby where id = new.lobby_id;
  if l.estrutura_ordem > 1 and exists (
       select 1 from lobby a
       where a.estrutura_id = l.estrutura_id and a.estrutura_ordem < l.estrutura_ordem
         and a.tipo = 'competitiva' and a.estado <> 'cancelado'
         and not exists (select 1 from corrida c where c.lobby_id = a.id)) then
    raise exception 'Publique antes o resultado da corrida anterior do lobby estruturado.';
  end if;
  return new;
end
$$;

create trigger corrida_estrutura_ordem before insert on corrida
  for each row execute function corrida_estrutura_ordem();

-- Funções existentes (definições do banco em 24/10)

CREATE OR REPLACE FUNCTION public.agenda_conflito_janela(p_piloto uuid, p_inicio timestamp with time zone, p_fim timestamp with time zone, p_exceto uuid)
 RETURNS uuid
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select o.id
  from inscricao i
  join lobby o on o.id = i.lobby_id
  where i.piloto_id = p_piloto and i.situacao = 'grid'
    and o.id <> p_exceto and o.estado = 'agendado' and o.encerrado_em is null
    -- Lobby estruturado (seção 61.7): as corridas do mesmo bloco não conflitam entre si,
    -- e um bloco ocupa da largada da Corrida 1 ao fim estimado da última.
    and (o.estrutura_id is null
         or o.estrutura_id is distinct from (select x.estrutura_id from lobby x where x.id = p_exceto))
    and lobby_janela_inicio(o.id) < p_fim
    and p_inicio < lobby_janela_fim(o.id)
  order by o.horario_largada
  limit 1
$function$;

CREATE OR REPLACE FUNCTION public.agenda_conflito(p_piloto uuid, p_lobby uuid)
 RETURNS uuid
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  -- Lobby estruturado (seção 61.7): a janela do bloco inteiro.
  select agenda_conflito_janela(p_piloto, lobby_janela_inicio(p_lobby), lobby_janela_fim(p_lobby), p_lobby)
$function$;

CREATE OR REPLACE FUNCTION public.agenda_texto(p_lobby uuid)
 RETURNS text
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select format('"%s", das %s às ~%s', l.nome,
    to_char(lobby_janela_inicio(l.id) at time zone 'America/Sao_Paulo', 'HH24:MI'),
    to_char(lobby_janela_fim(l.id) at time zone 'America/Sao_Paulo', 'HH24:MI'))
  from lobby l where l.id = p_lobby
$function$;

CREATE OR REPLACE FUNCTION public.agenda_sair_filas()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  l       lobby;
  f       record;
  v_outro uuid;
begin
  -- Entrou na fila de um lobby que cruza com outro em que está no grid (24/10): avisa na hora
  -- que não vai subir enquanto estiver lá (antes, só a tela dizia).
  if new.situacao = 'fila'
     and (tg_op = 'INSERT' or old.situacao is distinct from 'fila')
     -- Lobby estruturado: o aviso sai uma vez, pela Corrida 1 (a 2 é espelho).
     and coalesce((select estrutura_ordem from lobby where id = new.lobby_id), 1) = 1
     and not fila_pode_subir(new.lobby_id, new.piloto_id) then
    v_outro := agenda_conflito(new.piloto_id, new.lobby_id);
    perform notificar(new.piloto_id, 'agenda_fila_conflito', new.lobby_id,
      format('Você entrou na fila de "%s", mas já está no grid de %s. Enquanto estiver lá, você não sobe para este grid. Saia de lá se quiser a vaga daqui.',
             (select nome from lobby where id = new.lobby_id), agenda_texto(v_outro)));
    return null;
  end if;

  if new.situacao = 'grid'
     and (tg_op = 'INSERT' or old.situacao is distinct from 'grid')
     and agenda_vale(new.piloto_id) then
    select * into l from lobby where id = new.lobby_id;
    for f in
      select i.id, o.id as lobby_id, o.nome
      from inscricao i
      join lobby o on o.id = i.lobby_id
      where i.piloto_id = new.piloto_id and i.situacao = 'fila'
        and o.id <> l.id and o.estado = 'agendado'
        and (o.estrutura_id is null or o.estrutura_id is distinct from l.estrutura_id)
        and lobby_janela_inicio(o.id) < lobby_janela_fim(l.id)
        and lobby_janela_inicio(l.id) < lobby_janela_fim(o.id)
    loop
      update inscricao set situacao = 'saiu', saiu_em = now() where id = f.id;
      perform notificar(new.piloto_id, 'agenda_saiu_fila', f.lobby_id,
        format('Você saiu da fila de "%s": entrou no grid de "%s", que tem horário perto.', f.nome, l.nome));
    end loop;
  end if;
  return null;
end $function$;

CREATE OR REPLACE FUNCTION public.agenda_avisar_mudanca()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_fim_antes  timestamptz := lobby_fim_estimado(old.horario_largada, old.pista, old.configuracoes);
  v_fim_agora  timestamptz := lobby_fim_estimado(new.horario_largada, new.pista, new.configuracoes);
  r            record;
begin
  if new.estado <> 'agendado' or (new.horario_largada = old.horario_largada and v_fim_agora = v_fim_antes) then
    return null;
  end if;
  -- Lobby estruturado (seção 61.7): a Corrida 2 anda com a 1 e não avisa de novo; a 1 avisa pela
  -- janela do bloco (este gatilho roda antes de lobby_estrutura_propagar empurrar a 2).
  if new.estrutura_ordem > 1 then
    return null;
  end if;
  if new.estrutura_ordem = 1 then
    select greatest(v_fim_antes, max(lobby_fim_estimado(o.horario_largada, o.pista, o.configuracoes))),
           greatest(v_fim_agora, max(lobby_fim_estimado(o.horario_largada + (new.horario_largada - old.horario_largada),
                                                        o.pista, o.configuracoes)))
    into v_fim_antes, v_fim_agora
    from lobby o
    where o.estrutura_id = new.estrutura_id and o.estrutura_ordem > 1 and o.estado = 'agendado';
  end if;
  for r in
    select i.piloto_id, agenda_conflito_janela(i.piloto_id, new.horario_largada, v_fim_agora, new.id) as outro
    from inscricao i
    where i.lobby_id = new.id and i.situacao = 'grid' and agenda_vale(i.piloto_id)
  loop
    if r.outro is not null
       and agenda_conflito_janela(r.piloto_id, old.horario_largada, v_fim_antes, new.id) is distinct from r.outro then
      perform notificar(r.piloto_id, 'agenda_conflito', new.id,
        format('"%s" mudou de horário e agora cruza com %s. Veja se dá para correr os dois.', new.nome, agenda_texto(r.outro)));
    end if;
  end loop;
  return null;
end $function$;

CREATE OR REPLACE FUNCTION public.saida_gera_dns(l lobby, i inscricao)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select l.tipo = 'competitiva'
     and not i.isento_dns
     and l.horario_largada = l.horario_original  -- após adiamento, saída livre
     and (now() >= l.horario_largada - param('saida_sem_penalidade_min_antes') * interval '1 minute'
          -- Lobby estruturado (seção 61.3): depois da largada da Corrida 1, sair da 2 gera DNS.
          or exists (select 1 from lobby c
                     where l.estrutura_ordem > 1 and c.estrutura_id = l.estrutura_id
                       and c.estrutura_ordem = 1 and c.fechado_em is not null))
$function$;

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
  v_sem_codigo  boolean := param('modulo_host_sem_codigo') <> 0;
begin

  -- 30 min antes: abre a confirmação; avisa se falta o código da sala
  for l in
    select * from lobby
    where estado = 'agendado' and aviso_confirmacao_em is null
      and now() >= horario_largada - v_conf and now() < horario_largada
      and coalesce(estrutura_ordem, 1) = 1  -- lobby estruturado: só pela Corrida 1 (seção 61.4)
    for update skip locked
  loop
    -- Só para quem ainda não confirmou (depois de um adiamento, quem já confirmou continua confirmado).
    insert into notificacao (usuario_id, tipo, lobby_id, texto)
    select g.piloto_id, 'confirmacao_aberta', l.id, format('A confirmação de presença de "%s" está aberta.', l.nome)
    from inscricao g
    where g.lobby_id = l.id and g.situacao = 'grid' and g.presenca_confirmada_em is null;

    if not lobby_tem_codigo(l.id) then
      perform notificar_lobby(l.id, array['grid']::situacao_inscricao[], 'codigo_pendente',
        format('"%s": o host ainda não informou o código da sala.', l.nome), l.host_id);
      perform notificar(l.host_id, 'codigo_pendente', l.id,
        format('Informe o código da sala de "%s".', l.nome) || case when v_sem_codigo then sem_codigo_consequencia(l.tipo) else '' end);
    end if;

    update lobby set aviso_confirmacao_em = now() where id = l.id;
  end loop;

  -- 5 min antes: não confirmados dão lugar à fila; sai primeiro quem entrou no grid por último
  for l in
    select * from lobby
    where estado = 'agendado' and remocao_feita_em is null
      and now() >= horario_largada - v_remocao and now() < horario_largada
      and coalesce(estrutura_ordem, 1) = 1  -- lobby estruturado: só pela Corrida 1 (seção 61.4)
    for update skip locked
  loop
    -- Multiclasse (seção 55): cada classe dá lugar só à sua fila (sem multiclasse, classe é null).
    for i in
      select x.* from inscricao x
      where x.id in (
        select s.id from (
          select g.id,
                 row_number() over (partition by g.classe order by g.entrou_grid_em desc) as n,
                 (select count(*) from inscricao f
                  where f.lobby_id = l.id and f.situacao = 'fila' and f.classe is not distinct from g.classe
                    and fila_pode_subir(l.id, f.piloto_id)) as na_fila
          from inscricao g
          where g.lobby_id = l.id and g.situacao = 'grid'
            and g.presenca_confirmada_em is null
            and g.piloto_id <> l.host_id
        ) s
        where s.n <= s.na_fila)
    loop
      update inscricao set situacao = 'removido', saiu_em = now(),
        gera_dns = i.gera_dns or saida_gera_dns(l, i)
      where id = i.id;
      perform notificar(i.piloto_id, 'perdeu_vaga', l.id,
        format('Você perdeu a vaga em "%s" por não confirmar presença.', l.nome));
    end loop;

    perform promover_fila(l.id);

    -- Último aviso ao host que ainda não informou o código (seção 5.11).
    if v_sem_codigo and not lobby_tem_codigo(l.id) then
      perform notificar(l.host_id, 'codigo_pendente', l.id,
        format('"%s" começa em poucos minutos e a sala está sem código.', l.nome) || sem_codigo_consequencia(l.tipo));
    end if;

    update lobby set remocao_feita_em = now() where id = l.id;
  end loop;

  -- Largada: fecha inscrições e encerra a fila (sem penalidade); corrida em time forma os times
  for l in
    select * from lobby
    where estado = 'agendado' and fechado_em is null and now() >= horario_largada
    for update skip locked
  loop
    -- Sem código da sala no início: cancela e pune só o host (seção 5.11).
    if v_sem_codigo and not lobby_tem_codigo(l.id) then
      perform lobby_sem_codigo_cancelar(l.id);
      continue;
    end if;
    perform notificar_lobby(l.id, array['fila']::situacao_inscricao[], 'fila_encerrada',
      format('O lobby "%s" começou e a fila foi encerrada.', l.nome));
    update inscricao set situacao = 'fila_encerrada' where lobby_id = l.id and situacao = 'fila';
    update lobby set fechado_em = now() where id = l.id;
    -- Competitiva que larga com menos pilotos que o mínimo vira amistosa (seção 5.10): os 6 não
    -- vêm mais, então não vale PI, ninguém leva DNS e o lobby encerra sozinho como amistosa.
    if l.tipo = 'competitiva' then
      perform competitiva_curta_vira_amistosa(l.id);
    end if;
    if l.formato_time is not null then
      perform formar_times(l.id);
    end if;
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
    and not v_amist_obrig and now() >= horario_largada + v_encerrar
    and not exists (select 1 from campeonato_lobby cl where cl.lobby_id = lobby.id);  -- etapa de campeonato: resultado obrigatório

  -- 48 h após a largada sem resultado: vai para os supervisores
  for l in
    select * from lobby
    where estado = 'agendado' and encerrado_em is null and enviado_supervisor_em is null
      and (tipo = 'competitiva' or v_amist_obrig or exists (select 1 from campeonato_lobby cl where cl.lobby_id = lobby.id))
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
      and (tipo = 'competitiva' or v_amist_obrig or exists (select 1 from campeonato_lobby cl where cl.lobby_id = lobby.id))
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

CREATE OR REPLACE FUNCTION public.lembrete_confirmacao()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  l         lobby;
  v_min     numeric  := param('lembrete_confirmacao_min_antes');
  v_remocao interval := param('remocao_min_antes') * interval '1 minute';
  v_fila    integer;
  v_prazo   text;
begin
  if v_min <= 0 then
    return;
  end if;

  for l in
    select * from lobby
    where estado = 'agendado'
      and lembrete_confirmacao_para is distinct from horario_largada
      and now() >= horario_largada - v_min * interval '1 minute'
      and now() <  horario_largada - v_remocao
      and coalesce(estrutura_ordem, 1) = 1  -- lobby estruturado: só pela Corrida 1 (seção 61.4)
      -- etapa de campeonato sem pista: ninguém confirma ainda (seção 38)
      and not exists (select 1 from campeonato_lobby c where c.lobby_id = lobby.id and c.a_completar)
    for update skip locked
  loop
    select count(*) into v_fila from inscricao where lobby_id = l.id and situacao = 'fila';
    v_prazo := to_char((l.horario_largada - v_remocao) at time zone 'America/Sao_Paulo', 'HH24:MI');

    insert into notificacao (usuario_id, tipo, lobby_id, texto)
    select g.piloto_id, 'confirmacao_acabando', l.id,
      case when v_fila > 0
        then format('A confirmação de presença de "%s" acaba às %s. Confirme agora ou a vaga vai para a fila.', l.nome, v_prazo)
        else format('Você ainda não confirmou a presença em "%s". Confirme até %s.', l.nome, v_prazo)
      end
    from inscricao g
    where g.lobby_id = l.id and g.situacao = 'grid'
      and g.presenca_confirmada_em is null
      and g.piloto_id <> l.host_id;

    update lobby set lembrete_confirmacao_para = l.horario_largada where id = l.id;
  end loop;
end;
$function$;

revoke execute on function lobby_janela_inicio(uuid) from public, anon, authenticated;
revoke execute on function lobby_janela_fim(uuid) from public, anon, authenticated;
revoke execute on function estrutura_corrida1(uuid) from public, anon, authenticated;
revoke execute on function inscricao_estrutura_espelho() from public, anon, authenticated;
revoke execute on function inscricao_estrutura_barrar() from public, anon, authenticated;
revoke execute on function lobby_estrutura_propagar() from public, anon, authenticated;
revoke execute on function lobby_estrutura_barrar() from public, anon, authenticated;
revoke execute on function lobby_estrutura_conferir() from public, anon, authenticated;
revoke execute on function lobby_codigo_estrutura() from public, anon, authenticated;
revoke execute on function corrida_estrutura_ordem() from public, anon, authenticated;
revoke execute on function criar_lobby_estruturado(text, tipo_corrida, integer, timestamptz, text, jsonb, text, jsonb, text, text, boolean, text, jsonb, text, uuid, integer, boolean) from public, anon;
grant  execute on function criar_lobby_estruturado(text, tipo_corrida, integer, timestamptz, text, jsonb, text, jsonb, text, text, boolean, text, jsonb, text, uuid, integer, boolean) to authenticated;
