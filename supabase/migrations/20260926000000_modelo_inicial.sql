-- Racing Ignition — modelo inicial do banco
-- Regras: docs/especificacao.md · Arquitetura: docs/arquitetura.md
--
-- O site só lê (RLS). Toda escrita passa por funções SQL/Edge Functions
-- (migrations seguintes), exceto as assinaturas de push do próprio usuário.

-- ---------------------------------------------------------------------------
-- Tipos
-- ---------------------------------------------------------------------------

create type papel_usuario       as enum ('piloto', 'supervisor', 'administrador');
create type status_pi           as enum ('provisorio', 'estabelecido');
create type divisao             as enum ('faisca', 'chama', 'combustao', 'ignicao');
create type tipo_corrida        as enum ('competitiva', 'amistosa');
create type estado_lobby        as enum ('agendado', 'publicado', 'cancelado');
create type origem_cancelamento as enum ('host', 'sistema');
create type situacao_inscricao  as enum ('grid', 'fila', 'saiu', 'removido', 'fila_encerrada');
create type origem_confirmacao  as enum ('piloto', 'host');
create type status_resultado    as enum ('FIN', 'DNF', 'DSQ', 'DNS');
create type acao_edicao         as enum ('publicacao', 'correcao', 'mudanca_tipo');

-- ---------------------------------------------------------------------------
-- Parâmetros configuráveis (especificação, seção 15)
-- ---------------------------------------------------------------------------

create table parametros (
  chave     text primary key,
  valor     numeric not null,
  descricao text not null
);

insert into parametros (chave, valor, descricao) values
  ('pi_inicial',                      1500, 'PI inicial'),
  ('k_provisorio',                      64, 'K do piloto provisório'),
  ('k_estabelecido',                    32, 'K do piloto estabelecido'),
  ('corridas_ate_estabelecido',          8, 'Competitivas até virar estabelecido'),
  ('peso_estabelecido_vs_provisorio',  0.5, 'Peso do confronto de um estabelecido contra um provisório'),
  ('penalidade_dnf',                    -3, 'Penalidade DNF (PI)'),
  ('penalidade_dsq',                   -10, 'Penalidade DSQ (PI)'),
  ('penalidade_dns',                    -2, 'Penalidade DNS (PI)'),
  ('minimo_pilotos_competitiva',         6, 'Mínimo de pilotos com conta, sem contar DNS'),
  ('limite_chama',                    1400, 'PI mínimo da Chama'),
  ('limite_combustao',                1600, 'PI mínimo da Combustão'),
  ('limite_ignicao',                  1800, 'PI mínimo da Ignição'),
  ('margem_descida',                    20, 'Margem para descer de divisão (PI)'),
  ('janela_ranking_dias',               60, 'Dias sem competitiva até sair do ranking'),
  ('tolerancia_csv_letras',              2, 'Letras de diferença aceitas no nome do CSV'),
  ('confirmacao_min_antes',             30, 'Abertura da confirmação / prazo do código da sala (min antes)'),
  ('remocao_min_antes',                  5, 'Remoção de não confirmados (min antes)'),
  ('saida_sem_penalidade_min_antes',    30, 'Saída sem DNS até (min antes)'),
  ('isencao_fila_min_antes',            30, 'Quem sai da fila a menos disso fica isento de DNS (min antes)'),
  ('duracao_na_pista_min',              60, 'Duração do status "Na pista" (min após a largada)'),
  ('prazo_resultado_horas',             48, 'Prazo do host para o resultado (h após a largada)'),
  ('cancelamento_auto_dias',             7, 'Cancelamento automático (dias após a largada)');

create function param(p_chave text) returns numeric
language sql stable security definer set search_path = public as $$
  select valor from parametros where chave = p_chave
$$;

-- ---------------------------------------------------------------------------
-- Piloto (perfil ligado ao usuário do Supabase Auth; e-mail e senha ficam no Auth)
-- ---------------------------------------------------------------------------

create table piloto (
  id                    uuid primary key references auth.users (id) on delete cascade,
  psn_id                text not null check (psn_id ~ '^[A-Za-z][A-Za-z0-9_-]{2,15}$'),
  papel                 papel_usuario not null default 'piloto',
  pi                    numeric(7,2) not null,
  corridas_competitivas integer not null default 0 check (corridas_competitivas >= 0),
  status_pi             status_pi not null default 'provisorio',
  divisao               divisao,
  faltas                integer not null default 0 check (faltas >= 0),
  ultima_competitiva_em timestamptz,  -- só FIN/DNF/DSQ; DNS não atualiza
  criado_em             timestamptz not null default now(),
  check ((status_pi = 'provisorio') = (divisao is null))
);

-- ID da PSN único sem diferenciar maiúsculas/minúsculas
create unique index piloto_psn_id_unico on piloto (lower(psn_id));

-- Cria o piloto junto com o usuário; o ID da PSN vem do cadastro (metadata).
-- Se faltar ou já existir, o cadastro inteiro falha.
create function criar_piloto() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into piloto (id, psn_id, pi)
  values (new.id, trim(new.raw_user_meta_data ->> 'psn_id'), param('pi_inicial'));
  return new;
end
$$;

create trigger ao_criar_usuario
  after insert on auth.users
  for each row execute function criar_piloto();

create function eh_supervisor() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce(
    (select papel in ('supervisor', 'administrador') from piloto where id = auth.uid()),
    false)
$$;

-- ---------------------------------------------------------------------------
-- Lobby
-- ---------------------------------------------------------------------------

create table lobby (
  id                    uuid primary key default gen_random_uuid(),
  host_id               uuid not null references piloto (id),
  nome                  text not null check (char_length(nome) between 3 and 60),
  pista                 text not null,
  regiao                text,
  tipo                  tipo_corrida not null,        -- travado na largada
  categoria             text,                         -- ex.: Gr.3 (obrigatória na competitiva)
  carro                 text,                         -- carro livre (amistosa)
  bop                   boolean not null,
  vagas                 smallint not null check (vagas between 2 and 16),
  configuracoes         jsonb not null default '{}',  -- voltas/tempo, pneu, combustível, clima, dano
  horario_largada       timestamptz not null,         -- atual (muda com adiamento)
  horario_original      timestamptz not null,
  estado                estado_lobby not null default 'agendado',
  cancelado_por         origem_cancelamento,
  cancelado_em          timestamptz,
  criado_em             timestamptz not null default now(),

  -- Marcas do relógio: o que já foi executado (idempotência). Adiamento zera as de antes da largada.
  aviso_confirmacao_em  timestamptz,
  remocao_feita_em      timestamptz,
  fechado_em            timestamptz,
  enviado_supervisor_em timestamptz,

  check (tipo = 'amistosa' or (bop and categoria is not null)),
  check (horario_largada >= horario_original),
  check ((estado = 'cancelado') = (cancelado_por is not null and cancelado_em is not null))
);

create index lobby_proximos on lobby (horario_largada) where estado = 'agendado';
create index lobby_host on lobby (host_id);

-- Código da sala do GT7 em tabela própria: só o host e o grid podem ler (RLS abaixo).
create table lobby_codigo (
  lobby_id      uuid primary key references lobby (id) on delete cascade,
  codigo        text not null check (char_length(codigo) between 1 and 40),
  atualizado_em timestamptz not null default now()
);

-- Para todos saberem se o código já foi informado, sem ver o código.
create function lobby_tem_codigo(p_lobby_id uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from lobby_codigo where lobby_id = p_lobby_id)
$$;

-- ---------------------------------------------------------------------------
-- Inscrição (piloto × lobby): grid e fila de espera
-- ---------------------------------------------------------------------------

create table inscricao (
  id                     uuid primary key default gen_random_uuid(),
  lobby_id               uuid not null references lobby (id) on delete cascade,
  piloto_id              uuid not null references piloto (id),
  situacao               situacao_inscricao not null,
  entrou_fila_em         timestamptz,          -- ordem da fila (substitui posicao_fila)
  entrou_grid_em         timestamptz,          -- na remoção, sai primeiro o mais recente
  isento_dns             boolean not null default false,  -- entrou pela fila perto da largada
  presenca_confirmada_em timestamptz,          -- zerado no adiamento
  confirmado_por         origem_confirmacao,
  saiu_em                timestamptz,
  gera_dns               boolean not null default false,  -- vira DNS na publicação se não estiver no grid na largada
  unique (lobby_id, piloto_id),
  check ((presenca_confirmada_em is null) = (confirmado_por is null))
);

create index inscricao_lobby on inscricao (lobby_id, situacao);
create index inscricao_piloto on inscricao (piloto_id);

-- ---------------------------------------------------------------------------
-- Corrida (existe a partir da primeira publicação do resultado)
-- ---------------------------------------------------------------------------

create table corrida (
  id                         uuid primary key default gen_random_uuid(),
  lobby_id                   uuid not null unique references lobby (id),
  ordem                      bigint generated always as identity unique,  -- fila do PI; não muda na correção
  tipo_final                 tipo_corrida not null,  -- após validar os requisitos
  tipo_mudado_por_supervisor boolean not null default false,  -- anula todo o PI, inclusive DNS
  categoria                  text,
  publicado_em               timestamptz not null default now(),
  publicado_por              uuid not null references piloto (id),
  pi_processado_em           timestamptz  -- null = aguardando na fila do PI
);

create index corrida_fila_pi on corrida (ordem) where pi_processado_em is null;

create table resultado_corrida (
  id              uuid primary key default gen_random_uuid(),
  corrida_id      uuid not null references corrida (id) on delete cascade,
  piloto_id       uuid references piloto (id),  -- null = piloto sem conta (só amistosa)
  nome_informado  text not null,                -- como veio no CSV / ordem manual
  posicao         smallint check (posicao > 0), -- null para DNS
  status          status_resultado not null,
  melhor_volta_ms integer check (melhor_volta_ms > 0),  -- só histórico
  unique (corrida_id, piloto_id)
);

create index resultado_piloto on resultado_corrida (piloto_id);

-- ---------------------------------------------------------------------------
-- Histórico do PI (piloto × corrida competitiva, inclusive DNS)
-- Guarda o estado "antes" completo para reprocessar (especificação 10.7).
-- ---------------------------------------------------------------------------

create table historico_pi (
  corrida_id                  uuid not null references corrida (id) on delete cascade,
  piloto_id                   uuid not null references piloto (id),
  status                      status_resultado not null,

  pi_antes                    numeric(7,2) not null,
  status_pi_antes             status_pi not null,
  corridas_competitivas_antes integer not null,
  divisao_antes               divisao,
  faltas_antes                integer not null,
  ultima_competitiva_em_antes timestamptz,

  k_usado                     numeric(5,2),   -- null para DNS
  media_confrontos            numeric(8,5),   -- null para DNS
  delta_confrontos            numeric(7,2) not null default 0,
  penalidade                  numeric(7,2) not null default 0,
  delta_total                 numeric(7,2) not null,
  pi_depois                   numeric(7,2) not null,

  primary key (corrida_id, piloto_id)
);

create index historico_pi_piloto on historico_pi (piloto_id);

-- ---------------------------------------------------------------------------
-- Registro de edições (visível só a supervisores na v1)
-- ---------------------------------------------------------------------------

create table log_edicao_resultado (
  id         bigint generated always as identity primary key,
  corrida_id uuid not null references corrida (id) on delete cascade,
  usuario_id uuid not null references piloto (id),
  feito_em   timestamptz not null default now(),
  acao       acao_edicao not null,
  antes      jsonb,
  depois     jsonb
);

create index log_edicao_corrida on log_edicao_resultado (corrida_id);

-- ---------------------------------------------------------------------------
-- Notificações (sininho) e assinaturas de Web Push
-- ---------------------------------------------------------------------------

create table notificacao (
  id              bigint generated always as identity primary key,
  usuario_id      uuid not null references piloto (id) on delete cascade,
  tipo            text not null,
  lobby_id        uuid references lobby (id) on delete cascade,
  texto           text not null,
  criada_em       timestamptz not null default now(),
  lida_em         timestamptz,
  push_enviado_em timestamptz
);

create index notificacao_usuario on notificacao (usuario_id, criada_em desc);
create index notificacao_push_pendente on notificacao (criada_em) where push_enviado_em is null;

create table assinatura_push (
  id         uuid primary key default gen_random_uuid(),
  usuario_id uuid not null references piloto (id) on delete cascade,
  endpoint   text not null unique,
  p256dh     text not null,
  auth       text not null,
  criada_em  timestamptz not null default now()
);

create index assinatura_push_usuario on assinatura_push (usuario_id);

-- ---------------------------------------------------------------------------
-- Visões
-- ---------------------------------------------------------------------------

-- Status exibido, calculado a partir dos horários (não depende do relógio).
create view lobby_status with (security_invoker = true) as
select
  l.*,
  c.inscritos,
  c.na_fila,
  l.horario_largada > l.horario_original as adiado,
  lobby_tem_codigo(l.id) as codigo_informado,
  case
    when l.estado = 'cancelado' then 'cancelado'
    when l.estado = 'publicado' then 'publicado'
    when now() >= l.horario_largada + param('prazo_resultado_horas') * interval '1 hour'
      then 'com_supervisor'
    when now() >= l.horario_largada + param('duracao_na_pista_min') * interval '1 minute'
      then 'aguardando_resultado'
    when now() >= l.horario_largada then 'na_pista'
    when c.inscritos >= l.vagas then 'lotado'
    else 'aberto'
  end as status
from lobby l
cross join lateral (
  select
    count(*) filter (where i.situacao = 'grid') as inscritos,
    count(*) filter (where i.situacao = 'fila') as na_fila
  from inscricao i
  where i.lobby_id = l.id
) c;

-- Ranking: estabelecidos com competitiva na janela (DNS não conta como atividade).
create view ranking with (security_invoker = true) as
select
  rank() over (order by p.pi desc) as posicao,
  p.id, p.psn_id, p.pi, p.divisao, p.ultima_competitiva_em
from piloto p
where p.status_pi = 'estabelecido'
  and p.ultima_competitiva_em >= now() - param('janela_ranking_dias') * interval '1 day';

-- Últimas corridas do perfil (público). Roda com os direitos do dono da visão
-- para mostrar só estes campos do lobby, sem o código da sala.
create view perfil_corridas as
select
  r.piloto_id,
  c.id as corrida_id,
  c.ordem,
  c.publicado_em,
  c.tipo_final,
  c.categoria,
  l.nome as lobby_nome,
  l.pista,
  l.horario_largada,
  r.posicao,
  r.status,
  r.melhor_volta_ms,
  h.delta_total,
  h.pi_depois
from resultado_corrida r
join corrida c on c.id = r.corrida_id
join lobby l on l.id = c.lobby_id
left join historico_pi h on h.corrida_id = r.corrida_id and h.piloto_id = r.piloto_id
where r.piloto_id is not null;

grant select on perfil_corridas to anon, authenticated;

-- ---------------------------------------------------------------------------
-- Acesso (RLS): leitura para usuários logados; escrita só por funções
-- ---------------------------------------------------------------------------

alter table parametros           enable row level security;
alter table piloto               enable row level security;
alter table lobby                enable row level security;
alter table lobby_codigo         enable row level security;
alter table inscricao            enable row level security;
alter table corrida              enable row level security;
alter table resultado_corrida    enable row level security;
alter table historico_pi         enable row level security;
alter table log_edicao_resultado enable row level security;
alter table notificacao          enable row level security;
alter table assinatura_push      enable row level security;

create policy leitura on parametros        for select to authenticated using (true);
-- Ranking e perfis são públicos (sem login)
create policy leitura on piloto            for select to anon, authenticated using (true);
create policy leitura on lobby             for select to authenticated using (true);
create policy leitura on inscricao         for select to authenticated using (true);
create policy leitura on corrida           for select to authenticated using (true);
create policy leitura on resultado_corrida for select to authenticated using (true);
create policy leitura on historico_pi      for select to anon, authenticated using (true);

-- Código da sala: só o host e quem está no grid (fila não vê)
create policy leitura_host_e_grid on lobby_codigo
  for select to authenticated using (
    exists (select 1 from lobby l
            where l.id = lobby_codigo.lobby_id and l.host_id = auth.uid())
    or exists (select 1 from inscricao i
               where i.lobby_id = lobby_codigo.lobby_id
                 and i.piloto_id = auth.uid()
                 and i.situacao = 'grid')
  );

create policy leitura_supervisor on log_edicao_resultado
  for select to authenticated using (eh_supervisor());

create policy leitura_propria on notificacao
  for select to authenticated using (usuario_id = auth.uid());

create policy leitura_propria on assinatura_push
  for select to authenticated using (usuario_id = auth.uid());
create policy inclusao_propria on assinatura_push
  for insert to authenticated with check (usuario_id = auth.uid());
create policy exclusao_propria on assinatura_push
  for delete to authenticated using (usuario_id = auth.uid());
