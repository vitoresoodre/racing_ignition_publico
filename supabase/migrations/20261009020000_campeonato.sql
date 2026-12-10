-- Racing Ignition — campeonato do paddock (09/10, seções 27 e 38 da especificação)
--
-- O líder do paddock cria um campeonato (um por vez em cada paddock): categoria, etapas,
-- pilotos, pontuação, regras, calendário e prazo das inscrições. Cada etapa é um lobby do
-- paddock (amistosa com categoria e BoP, não mexe no PI), já agendado na criação; com mais
-- de 16 pilotos, cada etapa tem 2 lobbies (Ouro/Prata por PI, ou lobby 1/2 por inscrição).
-- O piloto se inscreve uma vez; ao fechar as inscrições o sistema põe cada um no grid dos
-- lobbies dele. A classificação sai dos resultados publicados (calculada na leitura).
--
-- - Liberação: modulo_campeonato (0 só administrador, 1 todos).
-- - Etapa "A completar" (criada sem lobby salvo): lembrete ao host 24 h antes; a confirmação
--   de presença fica travada até a pista ser definida no Editar lobby.
-- - Lobby de etapa: resultado obrigatório (prazos da competitiva: 48 h e 7 dias), print
--   liberado, só os inscritos daquele lobby entram.
-- - Etapa só pontua com pelo menos campeonato_minimo_pilotos no resultado do lobby.

insert into parametros (chave, valor, descricao) values
  ('modulo_campeonato',               0,   'Campeonato do paddock (seção 38): 0 só o administrador, 1 todos'),
  ('campeonato_etapas_max',           12,  'Máximo de etapas de um campeonato'),
  ('campeonato_pilotos_max',          32,  'Máximo de pilotos de um campeonato (cada lobby leva 16)'),
  ('campeonato_regras_max',           10,  'Máximo de regras específicas do campeonato'),
  ('campeonato_regras_max_caracteres', 200, 'Tamanho máximo de cada regra do campeonato'),
  ('campeonato_minimo_pilotos',       2,   'Pilotos no resultado para o lobby da etapa pontuar'),
  ('campeonato_lembrete_horas',       24,  'Horas antes da etapa em que o host é lembrado de completar o lobby'),
  ('campeonato_inscricao_min_antes',  60,  'As inscrições fecham pelo menos N min antes da 1ª etapa');

-- ---------------------------------------------------------------------------
-- 1. Tabelas
-- ---------------------------------------------------------------------------

create table campeonato (
  id                     uuid primary key default gen_random_uuid(),
  paddock_id             uuid not null references paddock (id) on delete cascade,
  criado_por             uuid not null references piloto (id),
  nome                   text not null check (char_length(nome) between 3 and 40),
  categoria              text not null,
  etapas                 smallint not null check (etapas between 2 and 12),
  pilotos                smallint not null check (pilotos between 6 and 32),
  -- Com mais de 16 pilotos: 'pi' (Ouro/Prata, classificação por divisão) ou 'inscricao'
  -- (lobby 1/2, classificação única). Até 16: null.
  separacao              text check (separacao in ('pi', 'inscricao')),
  pontuacao              text not null check (pontuacao in ('padrao', 'posicao')),
  pontos                 integer[] not null,   -- pontos do 1º, 2º, 3º...
  regras                 text[] not null default '{}',
  inscricoes_ate         timestamptz not null,
  inscricoes_fechadas_em timestamptz,
  encerrado_em           timestamptz,
  criado_em              timestamptz not null default now(),
  check ((pilotos > 16) = (separacao is not null))
);

-- Um campeonato por vez em cada paddock.
create unique index campeonato_um_por_paddock on campeonato (paddock_id) where encerrado_em is null;
create index campeonato_paddock on campeonato (paddock_id, criado_em desc);

-- Lobby de cada etapa. numero: 1 (único, Ouro ou lobby 1) ou 2 (Prata ou lobby 2).
create table campeonato_lobby (
  lobby_id       uuid primary key references lobby (id) on delete cascade,
  campeonato_id  uuid not null references campeonato (id) on delete cascade,
  etapa          smallint not null check (etapa > 0),
  numero         smallint not null check (numero in (1, 2)),
  a_completar    boolean not null default false,
  lembrete_em    timestamptz,   -- lembrete das 24 h enviado
  aviso_pista_em timestamptz,   -- aviso de pista faltando na abertura da confirmação
  unique (campeonato_id, etapa, numero)
);

-- Inscrição no campeonato. numero e reserva são definidos ao fechar as inscrições.
create table campeonato_inscricao (
  campeonato_id uuid not null references campeonato (id) on delete cascade,
  piloto_id     uuid not null references piloto (id) on delete cascade,
  inscrito_em   timestamptz not null default clock_timestamp(),
  numero        smallint check (numero in (1, 2)),
  reserva       boolean not null default false,
  pi_na_divisao numeric(7,2),   -- PI na hora da divisão (para mostrar)
  primary key (campeonato_id, piloto_id)
);

create index campeonato_inscricao_piloto on campeonato_inscricao (piloto_id);

alter table campeonato           enable row level security;
alter table campeonato_lobby     enable row level security;
alter table campeonato_inscricao enable row level security;

-- A página do campeonato é do paddock: membros e administrador.
create policy leitura on campeonato for select to authenticated
  using (eh_membro_ativo(paddock_id));
-- Qual lobby é de qual etapa não é segredo (a página do lobby mostra a todos).
create policy leitura on campeonato_lobby for select to authenticated using (true);
create policy leitura on campeonato_inscricao for select to authenticated
  using (exists (select 1 from campeonato c where c.id = campeonato_inscricao.campeonato_id
                 and eh_membro_ativo(c.paddock_id)));

grant select on campeonato, campeonato_lobby, campeonato_inscricao to authenticated;

-- ---------------------------------------------------------------------------
-- 2. Apoio
-- ---------------------------------------------------------------------------

-- Gerenciam o campeonato: líder, moderador com "gerenciar_lobby" e administrador.
create function pode_gerir_campeonato(p_paddock uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select pode_no_paddock(p_paddock, 'gerenciar_lobby')
$$;

-- Nome do lobby 1 ou 2 conforme a separação.
create function campeonato_nome_lobby(p_separacao text, p_numero integer) returns text
language sql immutable set search_path = public as $$
  select case when p_separacao = 'pi' then (case when p_numero = 1 then 'Ouro' else 'Prata' end)
              when p_separacao = 'inscricao' then 'Lobby ' || p_numero
              else null end
$$;

create function campeonato_data(p timestamptz) returns text
language sql stable set search_path = public as $$
  select to_char(p at time zone 'America/Sao_Paulo', 'DD/MM "às" HH24:MI')
$$;

-- ---------------------------------------------------------------------------
-- 3. Criar
-- ---------------------------------------------------------------------------

-- p_calendario: lista com uma entrada por etapa, na ordem:
--   {"inicio": timestamptz, "inicio2": timestamptz (só com 2 lobbies),
--    "lobby_salvo": uuid (opcional), "pista": text (opcional; troca a pista do lobby salvo)}
create function criar_campeonato(
  p_paddock        uuid,
  p_nome           text,
  p_categoria      text,
  p_etapas         integer,
  p_pilotos        integer,
  p_separacao      text        default null,
  p_pontos         integer[]   default null,
  p_regras         text[]      default '{}',
  p_calendario     jsonb       default '[]',
  p_inscricoes_ate timestamptz default null,
  p_avisar         boolean     default true
) returns uuid
language plpgsql security definer set search_path = public as $$
declare
  v_usuario  uuid := usuario_atual();
  p          paddock;
  v_nome     text := btrim(coalesce(p_nome, ''));
  v_sep      text := nullif(btrim(coalesce(p_separacao, '')), '');
  v_pontos   integer[];
  v_regras   text[];
  v_dois     boolean;
  v_id       uuid;
  v_lobby    uuid;
  v_primeira timestamptz;
  v_anterior timestamptz;
  v_limite   timestamptz;
  v_ate      timestamptz;
  e          jsonb;
  m          lobby_salvo;
  v_inicio   timestamptz;
  v_pista    text;
  v_cfg      jsonb;
  v_n        integer;
  v_num      integer;
  v_i        integer;
begin
  if coalesce(param('modulo_campeonato'), 0) < 1 and not eh_administrador() then
    raise exception 'O campeonato do paddock ainda não está liberado.';
  end if;
  perform exigir_modulo_paddock();
  p := travar_paddock_ativo(p_paddock);
  if p.lider_id <> v_usuario and not eh_administrador() then
    raise exception 'Só o líder do paddock cria campeonato.';
  end if;
  if exists (select 1 from campeonato where paddock_id = p_paddock and encerrado_em is null) then
    raise exception 'Este paddock já tem um campeonato em andamento. Termine ou encerre o atual antes de criar outro.';
  end if;

  if char_length(v_nome) not between 3 and 40 then
    raise exception 'O nome do campeonato precisa ter de 3 a 40 caracteres.';
  end if;
  if p_categoria is null or p_categoria not in ('Gr.1', 'Gr.2', 'Gr.3', 'Gr.4', 'Gr.B') then
    raise exception 'Escolha a categoria do campeonato.';
  end if;
  if p_etapas is null or p_etapas not between 2 and param('campeonato_etapas_max') then
    raise exception 'Etapas: de 2 a %.', param('campeonato_etapas_max');
  end if;
  if p_pilotos is null or p_pilotos not between 6 and param('campeonato_pilotos_max') then
    raise exception 'Pilotos no campeonato: de 6 a %.', param('campeonato_pilotos_max');
  end if;
  v_dois := p_pilotos > 16;
  if v_dois and (v_sep is null or v_sep not in ('pi', 'inscricao')) then
    raise exception 'Com mais de 16 pilotos, escolha como separar os 2 lobbies.';
  end if;
  if not v_dois then
    v_sep := null;
  end if;

  -- Pontuação: padrão, ou a tabela por posição (inteiros de 0 a 100, sem subir).
  if p_pontos is null then
    v_pontos := array[25, 18, 15, 12, 10, 8, 6, 4, 2, 1];
  else
    v_pontos := p_pontos;
    if coalesce(cardinality(v_pontos), 0) not between 1 and 16 then
      raise exception 'A tabela de pontos vai do 1º ao 16º.';
    end if;
    for v_i in 1 .. cardinality(v_pontos) loop
      if v_pontos[v_i] is null or v_pontos[v_i] not between 0 and 100 then
        raise exception 'Os pontos de cada posição vão de 0 a 100.';
      end if;
      if v_i > 1 and v_pontos[v_i] > v_pontos[v_i - 1] then
        raise exception 'Cada posição precisa valer igual ou menos que a de cima (%º).', v_i;
      end if;
    end loop;
  end if;

  select coalesce(array_agg(r order by n), '{}') into v_regras
  from (select btrim(regexp_replace(x, '\s+', ' ', 'g')) as r, n
        from unnest(coalesce(p_regras, '{}')) with ordinality as t(x, n)) s
  where r <> '';
  if cardinality(v_regras) > param('campeonato_regras_max') then
    raise exception 'No máximo % regras específicas.', param('campeonato_regras_max');
  end if;
  if exists (select 1 from unnest(v_regras) r where char_length(r) > param('campeonato_regras_max_caracteres')) then
    raise exception 'Cada regra pode ter no máximo % caracteres.', param('campeonato_regras_max_caracteres');
  end if;

  -- Calendário: uma entrada por etapa, no futuro e em ordem.
  if jsonb_typeof(p_calendario) is distinct from 'array' or jsonb_array_length(p_calendario) <> p_etapas then
    raise exception 'Informe a data e a hora de cada etapa.';
  end if;
  for v_n in 1 .. p_etapas loop
    e := p_calendario -> (v_n - 1);
    if nullif(e ->> 'inicio', '') is null or (v_dois and nullif(e ->> 'inicio2', '') is null) then
      raise exception 'Falta a data ou a hora da etapa %.', v_n;
    end if;
    v_inicio := least((e ->> 'inicio')::timestamptz,
                      case when v_dois then (e ->> 'inicio2')::timestamptz end);
    if v_inicio <= now() then
      raise exception 'A etapa % precisa ser no futuro.', v_n;
    end if;
    if v_anterior is not null and v_inicio <= v_anterior then
      raise exception 'As etapas precisam estar em ordem de data (etapa %).', v_n;
    end if;
    v_anterior := v_inicio;
    v_primeira := coalesce(v_primeira, v_inicio);
  end loop;

  -- Inscrições: em branco = até o limite (N min antes da 1ª etapa).
  v_limite := v_primeira - param('campeonato_inscricao_min_antes') * interval '1 minute';
  v_ate := coalesce(p_inscricoes_ate, v_limite);
  if v_limite <= now() then
    raise exception 'A 1ª etapa precisa começar daqui a mais de % min, para dar tempo de inscrever.',
      param('campeonato_inscricao_min_antes');
  end if;
  if v_ate <= now() or v_ate > v_limite then
    raise exception 'As inscrições precisam fechar no futuro e pelo menos % min antes da 1ª etapa.',
      param('campeonato_inscricao_min_antes');
  end if;

  insert into campeonato (paddock_id, criado_por, nome, categoria, etapas, pilotos, separacao,
                          pontuacao, pontos, regras, inscricoes_ate)
  values (p_paddock, v_usuario, v_nome, p_categoria, p_etapas, p_pilotos, v_sep,
          case when p_pontos is null then 'padrao' else 'posicao' end, v_pontos, v_regras, v_ate)
  returning id into v_id;

  -- O lobby de cada etapa já fica agendado no paddock.
  for v_n in 1 .. p_etapas loop
    e := p_calendario -> (v_n - 1);
    m := null;
    if nullif(e ->> 'lobby_salvo', '') is not null then
      select * into m from lobby_salvo
      where id = (e ->> 'lobby_salvo')::uuid and (piloto_id = v_usuario or eh_administrador());
      if not found then
        raise exception 'Lobby salvo da etapa % não encontrado.', v_n;
      end if;
    end if;
    -- A pista da etapa troca a do molde; sem nenhuma, fica "A completar".
    v_pista := coalesce(nullif(btrim(coalesce(e ->> 'pista', '')), ''), m.pista);
    -- Do molde: as configurações (as regras do host somam com as do campeonato). Vale a
    -- categoria do campeonato: a lista de carros do molde só serve se for da mesma categoria.
    v_cfg := '{}';
    if m.id is not null then
      v_cfg := m.configuracoes - 'so_carros_rua';
      if m.categoria is distinct from p_categoria then
        v_cfg := v_cfg - 'carros_permitidos';
      end if;
      v_cfg := validar_configuracoes('amistosa', v_cfg);
    end if;

    for v_num in 1 .. (case when v_dois then 2 else 1 end) loop
      insert into lobby (host_id, nome, pista, regiao, tipo, categoria, carro, bop, vagas,
                         configuracoes, horario_largada, horario_original, paddock_id)
      values (v_usuario,
              v_nome || ' · Etapa ' || v_n || coalesce(' · ' || campeonato_nome_lobby(v_sep, v_num), ''),
              coalesce(v_pista, 'A definir'), m.regiao, 'amistosa', p_categoria, null, true,
              case when v_dois then 16 else p_pilotos end, v_cfg,
              (e ->> (case when v_num = 1 then 'inicio' else 'inicio2' end))::timestamptz,
              (e ->> (case when v_num = 1 then 'inicio' else 'inicio2' end))::timestamptz,
              p_paddock)
      returning id into v_lobby;
      insert into campeonato_lobby (lobby_id, campeonato_id, etapa, numero, a_completar)
      values (v_lobby, v_id, v_n, v_num, v_pista is null);
    end loop;
  end loop;

  if coalesce(p_avisar, true) then
    perform notificar_membros(p_paddock, 'campeonato',
      format('🏆 %s: campeonato novo, "%s". Inscrições até %s.', p.sigla, v_nome, campeonato_data(v_ate)),
      v_usuario, true);
  end if;
  return v_id;
end
$$;

-- ---------------------------------------------------------------------------
-- 4. Inscrição
-- ---------------------------------------------------------------------------

create function inscrever_campeonato(p_campeonato uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_usuario uuid := usuario_atual();
  c         campeonato;
begin
  select * into c from campeonato where id = p_campeonato for update;
  if not found then
    raise exception 'Campeonato não encontrado.';
  end if;
  if not exists (select 1 from paddock_membro m join paddock p on p.id = m.paddock_id
                 where m.paddock_id = c.paddock_id and m.piloto_id = v_usuario and p.estado = 'ativo') then
    raise exception 'Só membros do paddock se inscrevem no campeonato.';
  end if;
  if c.encerrado_em is not null or c.inscricoes_fechadas_em is not null or now() >= c.inscricoes_ate then
    raise exception 'As inscrições deste campeonato estão fechadas.';
  end if;
  begin
    insert into campeonato_inscricao (campeonato_id, piloto_id) values (p_campeonato, v_usuario);
  exception when unique_violation then
    raise exception 'Você já está inscrito neste campeonato.';
  end;
end
$$;

create function cancelar_inscricao_campeonato(p_campeonato uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_usuario uuid := usuario_atual();
  c         campeonato;
begin
  select * into c from campeonato where id = p_campeonato for update;
  if not found then
    raise exception 'Campeonato não encontrado.';
  end if;
  if c.inscricoes_fechadas_em is not null or c.encerrado_em is not null then
    raise exception 'As inscrições já fecharam: não dá mais para sair do campeonato. Se não for correr, é só não confirmar presença.';
  end if;
  delete from campeonato_inscricao where campeonato_id = p_campeonato and piloto_id = v_usuario;
  if not found then
    raise exception 'Você não está inscrito neste campeonato.';
  end if;
end
$$;

-- Fecha as inscrições: define titulares e reservas, separa os lobbies e põe cada piloto
-- no grid de todas as etapas do lobby dele.
create function campeonato_fechar_inscricoes(p_campeonato uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  c        campeonato;
  r        record;
  v_n      integer;
  v_com_pi integer;
  v_ouro   integer;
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
  elsif c.separacao = 'inscricao' then
    update campeonato_inscricao ci set numero = case when o.ordem <= 16 then 1 else 2 end
    from (select piloto_id, row_number() over (order by inscrito_em, piloto_id) as ordem
          from campeonato_inscricao where campeonato_id = c.id and not reserva) o
    where ci.campeonato_id = c.id and ci.piloto_id = o.piloto_id;
  else
    -- Por PI: a metade de maior PI no Ouro; quem nunca correu competitiva vai para o Prata
    -- (enquanto couber: cada lobby leva 16).
    select count(*), count(*) filter (where p.corridas_competitivas > 0) into v_n, v_com_pi
    from campeonato_inscricao ci join piloto p on p.id = ci.piloto_id
    where ci.campeonato_id = c.id and not ci.reserva;
    v_ouro := greatest(least(ceil(v_n / 2.0)::integer, v_com_pi), v_n - 16);
    update campeonato_inscricao ci set numero = case when o.ordem <= v_ouro then 1 else 2 end
    from (select ci2.piloto_id,
                 row_number() over (order by (p.corridas_competitivas > 0) desc, p.pi desc, ci2.inscrito_em) as ordem
          from campeonato_inscricao ci2 join piloto p on p.id = ci2.piloto_id
          where ci2.campeonato_id = c.id and not ci2.reserva) o
    where ci.campeonato_id = c.id and ci.piloto_id = o.piloto_id;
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
      on conflict (lobby_id, piloto_id) do nothing;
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
                                   || campeonato_nome_lobby(c.separacao, ci.numero) || '. ', ''))
         end
  from campeonato_inscricao ci
  where ci.campeonato_id = c.id;
end
$$;

-- "Fechar inscrições agora" (quem gerencia o campeonato).
create function fechar_inscricoes_campeonato(p_campeonato uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  c campeonato;
begin
  perform usuario_atual();
  select * into c from campeonato where id = p_campeonato;
  if not found then
    raise exception 'Campeonato não encontrado.';
  end if;
  if not pode_gerir_campeonato(c.paddock_id) then
    raise exception 'Só o líder e os moderadores com permissão gerenciam o campeonato.';
  end if;
  if c.inscricoes_fechadas_em is not null or c.encerrado_em is not null then
    raise exception 'As inscrições já estão fechadas.';
  end if;
  perform campeonato_fechar_inscricoes(p_campeonato);
end
$$;

-- ---------------------------------------------------------------------------
-- 5. Encerrar
-- ---------------------------------------------------------------------------

-- Marca o fim e avisa os membros. As etapas que ainda não começaram são canceladas.
create function campeonato_encerrar(p_campeonato uuid, p_antes boolean) returns void
language plpgsql security definer set search_path = public as $$
declare
  c campeonato;
  v_sigla text;
begin
  select * into c from campeonato where id = p_campeonato for update;
  if not found or c.encerrado_em is not null then
    return;
  end if;
  update campeonato set encerrado_em = now() where id = c.id;
  update lobby l set estado = 'cancelado', cancelado_por = 'sistema', cancelado_em = now()
  from campeonato_lobby cl
  where cl.campeonato_id = c.id and l.id = cl.lobby_id
    and l.estado = 'agendado' and l.horario_largada > now();
  select sigla into v_sigla from paddock where id = c.paddock_id;
  perform notificar_membros(c.paddock_id, 'campeonato',
    format(case when p_antes then '🏆 %s: o campeonato "%s" foi encerrado pela organização.'
                else '🏆 %s: o campeonato "%s" terminou. Veja a classificação final.' end, v_sigla, c.nome),
    null, true);
end
$$;

-- "Encerrar campeonato" antes do fim: só o líder (e o administrador).
create function encerrar_campeonato(p_campeonato uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_usuario uuid := usuario_atual();
  c         campeonato;
begin
  select * into c from campeonato where id = p_campeonato;
  if not found then
    raise exception 'Campeonato não encontrado.';
  end if;
  if not eh_administrador()
     and not exists (select 1 from paddock where id = c.paddock_id and lider_id = v_usuario) then
    raise exception 'Só o líder do paddock encerra o campeonato.';
  end if;
  if c.encerrado_em is not null then
    raise exception 'Este campeonato já terminou.';
  end if;
  perform campeonato_encerrar(p_campeonato, true);
end
$$;

-- ---------------------------------------------------------------------------
-- 6. Gatilhos nos lobbies das etapas
-- ---------------------------------------------------------------------------

-- Só os inscritos daquele lobby entram no grid; etapa sem pista não confirma presença.
create function campeonato_conferir_inscricao() returns trigger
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
     and not exists (select 1 from piloto where id = new.piloto_id and papel = 'administrador') then
    raise exception 'Este lobby é de uma etapa do campeonato: só os pilotos inscritos neste lobby entram.';
  end if;

  if cl.a_completar and new.presenca_confirmada_em is not null
     and (tg_op = 'INSERT' or old.presenca_confirmada_em is null) then
    raise exception 'Esta etapa ainda não tem a pista definida. A confirmação abre quando a organização do paddock completar o lobby.';
  end if;
  return new;
end
$$;

create trigger campeonato_conferir_inscricao
  before insert or update on inscricao
  for each row execute function campeonato_conferir_inscricao();

-- Lobby de etapa: a categoria é a do campeonato; definir a pista tira o "A completar";
-- com a última etapa publicada (ou cancelada), o campeonato termina.
create function campeonato_ao_mudar_lobby() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  cl campeonato_lobby;
  c  campeonato;
begin
  select * into cl from campeonato_lobby where lobby_id = new.id;
  if not found then
    return new;
  end if;
  select * into c from campeonato where id = cl.campeonato_id;

  if new.categoria is distinct from c.categoria or new.tipo <> 'amistosa' then
    raise exception 'A categoria da etapa é a do campeonato (%).', c.categoria;
  end if;
  if cl.a_completar and btrim(new.pista) not in ('', 'A definir') then
    update campeonato_lobby set a_completar = false where lobby_id = new.id;
  end if;
  return new;
end
$$;

create trigger campeonato_ao_mudar_lobby
  before update on lobby
  for each row execute function campeonato_ao_mudar_lobby();

create function campeonato_ao_terminar_lobby() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  v_campeonato uuid;
begin
  if new.estado = old.estado or new.estado = 'agendado' then
    return null;
  end if;
  select campeonato_id into v_campeonato from campeonato_lobby where lobby_id = new.id;
  if v_campeonato is null then
    return null;
  end if;
  -- Terminou: nenhuma etapa agendada e pelo menos uma publicada.
  if not exists (select 1 from campeonato_lobby cl join lobby l on l.id = cl.lobby_id
                 where cl.campeonato_id = v_campeonato and l.estado = 'agendado')
     and exists (select 1 from campeonato_lobby cl join lobby l on l.id = cl.lobby_id
                 where cl.campeonato_id = v_campeonato and l.estado = 'publicado') then
    perform campeonato_encerrar(v_campeonato, false);
  end if;
  return null;
end
$$;

create trigger campeonato_ao_terminar_lobby
  after update of estado on lobby
  for each row execute function campeonato_ao_terminar_lobby();

-- ---------------------------------------------------------------------------
-- 7. Classificação (calculada na leitura, a partir dos resultados publicados)
-- ---------------------------------------------------------------------------

-- grupo: 1 = classificação única (ou Ouro); 2 = Prata (só na separação por PI).
-- etapas: {"1": {"pos": 3, "status": "FIN", "pts": 15}, ...} só das etapas com resultado.
create function campeonato_classificacao(p_campeonato uuid)
returns table (
  grupo integer, posicao integer, piloto_id uuid, psn_id text, avatar_caminho text,
  pontos integer, vitorias integer, etapas jsonb
)
language sql stable security definer set search_path = public as $$
  with c as (
    select * from campeonato where id = p_campeonato and eh_membro_ativo(paddock_id)
  ),
  res as (
    select cl.etapa, r.piloto_id, r.status, r.posicao,
           count(*) over (partition by co.id) as no_resultado
    from c
    join campeonato_lobby cl on cl.campeonato_id = c.id
    join lobby l on l.id = cl.lobby_id and l.estado = 'publicado'
    join corrida co on co.lobby_id = l.id
    join resultado_corrida r on r.corrida_id = co.id
    where r.status <> 'DNS' and r.piloto_id is not null
  ),
  pts as (
    select res.etapa, res.piloto_id, res.status, res.posicao,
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
    left join pts on pts.piloto_id = ci.piloto_id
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

-- ---------------------------------------------------------------------------
-- 8. Lobby de etapa: resultado obrigatório e print liberado
-- ---------------------------------------------------------------------------

create or replace function lobby_sem_resultado_obrigatorio(l lobby) returns boolean
language sql stable security definer set search_path = public as $$
  select param('modulo_pi') = 0
      or (l.tipo = 'amistosa' and param('amistosa_exige_resultado') = 0
          and not exists (select 1 from campeonato_lobby cl where cl.lobby_id = l.id))
$$;

create or replace function print_permitido(l lobby) returns boolean
language sql stable security definer set search_path = public as $$
  select l.tipo = 'competitiva' or l.formato_time is not null or param('print_amistosa') >= 1
      or exists (select 1 from campeonato_lobby cl where cl.lobby_id = l.id)
$$;

-- ---------------------------------------------------------------------------
-- 9. Relógio do campeonato
-- ---------------------------------------------------------------------------

create function campeonato_tick() returns void
language plpgsql security definer set search_path = public as $$
declare
  v_id uuid;
  r    record;
begin
  -- Prazo das inscrições
  for v_id in
    select id from campeonato
    where inscricoes_fechadas_em is null and encerrado_em is null and now() >= inscricoes_ate
  loop
    perform campeonato_fechar_inscricoes(v_id);
  end loop;

  -- Etapa "A completar": lembrete ao host N horas antes
  for r in
    select cl.lobby_id, l.host_id, l.nome
    from campeonato_lobby cl join lobby l on l.id = cl.lobby_id
    where cl.a_completar and cl.lembrete_em is null and l.estado = 'agendado'
      and now() >= l.horario_largada - param('campeonato_lembrete_horas') * interval '1 hour'
      and now() < l.horario_largada
  loop
    perform notificar(r.host_id, 'campeonato_completar', r.lobby_id,
      format('Falta completar "%s": defina a pista em Editar lobby. Sem ela, a confirmação de presença não abre.', r.nome));
    update campeonato_lobby set lembrete_em = now() where lobby_id = r.lobby_id;
  end loop;

  -- Confirmação aberta e a pista ainda falta: avisa o host para completar ou adiar
  for r in
    select cl.lobby_id, l.host_id, l.nome
    from campeonato_lobby cl join lobby l on l.id = cl.lobby_id
    where cl.a_completar and cl.aviso_pista_em is null and l.estado = 'agendado'
      and now() >= l.horario_largada - param('confirmacao_min_antes') * interval '1 minute'
      and now() < l.horario_largada
  loop
    perform notificar(r.host_id, 'campeonato_completar', r.lobby_id,
      format('"%s" começa em breve e ainda está sem pista: ninguém consegue confirmar presença. Complete o lobby agora ou adie.', r.nome));
    update campeonato_lobby set aviso_pista_em = now() where lobby_id = r.lobby_id;
  end loop;
end
$$;

select cron.schedule('racing-ignition-campeonato', '* * * * *', 'select public.campeonato_tick()');

-- ---------------------------------------------------------------------------
-- 10. Relógio dos lobbies: etapa de campeonato segue os prazos de resultado
-- ---------------------------------------------------------------------------

-- Igual ao de 20261008000000_corrida_em_time.sql; muda só o que cita campeonato_lobby:
-- a etapa não encerra sozinha em 2 h, vai para os comissários em 48 h e é cancelada em 7 dias.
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

  -- Largada: fecha inscrições e encerra a fila (sem penalidade); corrida em time forma os times
  for l in
    select * from lobby
    where estado = 'agendado' and fechado_em is null and now() >= horario_largada
    for update skip locked
  loop
    perform notificar_lobby(l.id, array['fila']::situacao_inscricao[], 'fila_encerrada',
      format('O lobby "%s" começou e a fila foi encerrada.', l.nome));
    update inscricao set situacao = 'fila_encerrada' where lobby_id = l.id and situacao = 'fila';
    update lobby set fechado_em = now() where id = l.id;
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

-- ---------------------------------------------------------------------------
-- 11. Permissões (uma a uma)
-- ---------------------------------------------------------------------------

revoke execute on function pode_gerir_campeonato(uuid)             from public, anon;
grant  execute on function pode_gerir_campeonato(uuid)             to authenticated;
revoke execute on function campeonato_nome_lobby(text, integer)    from public, anon, authenticated;
revoke execute on function campeonato_data(timestamptz)            from public, anon, authenticated;
revoke execute on function criar_campeonato(uuid, text, text, integer, integer, text, integer[], text[], jsonb, timestamptz, boolean)
  from public, anon;
grant  execute on function criar_campeonato(uuid, text, text, integer, integer, text, integer[], text[], jsonb, timestamptz, boolean)
  to authenticated;
revoke execute on function inscrever_campeonato(uuid)              from public, anon;
grant  execute on function inscrever_campeonato(uuid)              to authenticated;
revoke execute on function cancelar_inscricao_campeonato(uuid)     from public, anon;
grant  execute on function cancelar_inscricao_campeonato(uuid)     to authenticated;
revoke execute on function campeonato_fechar_inscricoes(uuid)      from public, anon, authenticated;
revoke execute on function fechar_inscricoes_campeonato(uuid)      from public, anon;
grant  execute on function fechar_inscricoes_campeonato(uuid)      to authenticated;
revoke execute on function campeonato_encerrar(uuid, boolean)      from public, anon, authenticated;
revoke execute on function encerrar_campeonato(uuid)               from public, anon;
grant  execute on function encerrar_campeonato(uuid)               to authenticated;
revoke execute on function campeonato_conferir_inscricao()         from public, anon, authenticated;
revoke execute on function campeonato_ao_mudar_lobby()             from public, anon, authenticated;
revoke execute on function campeonato_ao_terminar_lobby()          from public, anon, authenticated;
revoke execute on function campeonato_classificacao(uuid)          from public, anon;
grant  execute on function campeonato_classificacao(uuid)          to authenticated;
revoke execute on function campeonato_tick()                       from public, anon, authenticated;
