-- Racing Ignition — Paddock (especificação, seção 18)
--
-- Grupo fechado de pilotos com um líder, que marca lobbies privados: só os
-- membros veem e entram. Liberação pela chave `modulo_paddock`:
-- 0 = só administrador, 1 = teste fechado (admin, líderes e membros), 2 = todos.
--
-- O administrador da plataforma vê e pode tudo, sem os limites (regra universal).
-- Toda escrita passa pelas funções abaixo; o site só lê (RLS).

-- ---------------------------------------------------------------------------
-- Parâmetros (seção 18.10)
-- ---------------------------------------------------------------------------

insert into parametros (chave, valor, descricao) values
  ('modulo_paddock',              0, 'Paddock: 0 só administrador, 1 teste fechado (líderes e membros), 2 todos'),
  ('paddocks_por_lider',          1, 'Paddocks por líder (arquivado ainda restaurável conta)'),
  ('paddock_membros_max',        30, 'Membros por paddock'),
  ('paddock_moderadores_max',     3, 'Moderadores por paddock'),
  ('paddock_convite_dias',        7, 'Validade do convite do paddock (dias)'),
  ('paddock_pedido_espera_dias',  7, 'Espera para pedir de novo após recusa (dias)'),
  ('paddock_pedido_msg_max',    140, 'Mensagem do pedido de entrada (caracteres)'),
  ('paddock_texto_max',         280, 'Descrição e recado do paddock (caracteres)'),
  ('paddock_requisitos_max',    200, 'Requisitos para entrar no paddock (caracteres)'),
  ('paddock_restauracao_dias',   30, 'Dias para o administrador restaurar um paddock arquivado');

-- ---------------------------------------------------------------------------
-- Tabelas
-- ---------------------------------------------------------------------------

create type estado_paddock as enum ('ativo', 'suspenso', 'arquivado');
create type papel_paddock  as enum ('lider', 'moderador', 'membro');
create type modo_entrada   as enum ('convite', 'pedidos');
create type estado_convite as enum ('pendente', 'aceito', 'recusado', 'vencido', 'cancelado');
create type estado_pedido  as enum ('pendente', 'aprovado', 'recusado', 'cancelado');

-- Papel de Líder do paddock: só o administrador concede (tela Usuários).
alter table piloto add column lider_paddock boolean not null default false;

create table paddock (
  id               uuid primary key default gen_random_uuid(),
  nome             text not null check (char_length(nome) between 3 and 30),
  sigla            text not null check (sigla ~ '^[A-Z0-9]{2,4}$'),
  lider_id         uuid not null references piloto (id),
  escudo_caminho   text,
  descricao        text check (char_length(descricao) <= 500),
  modo_entrada     modo_entrada not null default 'convite',
  requisitos       text check (char_length(requisitos) <= 500),
  estado           estado_paddock not null default 'ativo',
  motivo_suspensao text,
  suspenso_em      timestamptz,
  arquivado_em     timestamptz,
  criado_em        timestamptz not null default now(),
  check ((estado = 'suspenso') = (suspenso_em is not null)),
  check ((estado = 'arquivado') = (arquivado_em is not null))
);

create index paddock_lider on paddock (lider_id);

create table paddock_membro (
  paddock_id uuid not null references paddock (id) on delete cascade,
  piloto_id  uuid not null references piloto (id) on delete cascade,
  papel      papel_paddock not null default 'membro',
  silenciado boolean not null default false,
  entrou_em  timestamptz not null default now(),
  primary key (paddock_id, piloto_id)
);

create index paddock_membro_piloto on paddock_membro (piloto_id);
create unique index paddock_um_lider on paddock_membro (paddock_id) where papel = 'lider';

create table paddock_convite (
  id            uuid primary key default gen_random_uuid(),
  paddock_id    uuid not null references paddock (id) on delete cascade,
  piloto_id     uuid not null references piloto (id) on delete cascade,
  convidado_por uuid not null references piloto (id),
  criado_em     timestamptz not null default now(),
  vence_em      timestamptz not null,
  estado        estado_convite not null default 'pendente',
  respondido_em timestamptz
);

create unique index paddock_convite_pendente on paddock_convite (paddock_id, piloto_id) where estado = 'pendente';
create index paddock_convite_piloto on paddock_convite (piloto_id) where estado = 'pendente';

create table paddock_pedido (
  id             uuid primary key default gen_random_uuid(),
  paddock_id     uuid not null references paddock (id) on delete cascade,
  piloto_id      uuid not null references piloto (id) on delete cascade,
  mensagem       text check (char_length(mensagem) <= 500),
  criado_em      timestamptz not null default now(),
  estado         estado_pedido not null default 'pendente',
  respondido_por uuid references piloto (id),
  respondido_em  timestamptz
);

create unique index paddock_pedido_pendente on paddock_pedido (paddock_id, piloto_id) where estado = 'pendente';
create index paddock_pedido_piloto on paddock_pedido (piloto_id);

-- Removidos não podem pedir para entrar de novo (só voltam por convite ou link).
create table paddock_removido (
  paddock_id   uuid not null references paddock (id) on delete cascade,
  piloto_id    uuid not null references piloto (id) on delete cascade,
  removido_por uuid not null references piloto (id),
  removido_em  timestamptz not null default now(),
  primary key (paddock_id, piloto_id)
);

-- Recado fixo (um por vez) e link de convite: em tabelas à parte porque só os
-- membros leem o recado e só líder e moderadores leem o link.
create table paddock_recado (
  paddock_id    uuid primary key references paddock (id) on delete cascade,
  texto         text not null check (char_length(texto) between 1 and 500),
  publicado_por uuid not null references piloto (id),
  publicado_em  timestamptz not null default now()
);

create table paddock_link (
  paddock_id uuid primary key references paddock (id) on delete cascade,
  token      text not null unique,
  criado_em  timestamptz not null default now()
);

-- Lobby do paddock (nulo = público) e aviso ligado a um paddock.
alter table lobby add column paddock_id uuid references paddock (id);
create index lobby_paddock on lobby (paddock_id, horario_largada) where paddock_id is not null;

alter table notificacao add column paddock_id uuid references paddock (id) on delete cascade;

-- Status exibido. Recriada (e não substituída) porque l.* ganhou a coluna paddock_id.
drop view lobby_status;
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
    when l.encerrado_em is not null then 'encerrado'
    when param('modulo_pi') = 0
     and now() >= l.horario_largada + param('encerramento_auto_horas') * interval '1 hour'
      then 'encerrado'
    when param('modulo_pi') <> 0
     and now() >= l.horario_largada + param('prazo_resultado_horas') * interval '1 hour'
      then 'com_supervisor'
    when param('modulo_pi') <> 0
     and now() >= l.horario_largada + param('duracao_na_pista_min') * interval '1 minute'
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

grant select on lobby_status to authenticated;

-- ---------------------------------------------------------------------------
-- Quem é quem
-- ---------------------------------------------------------------------------

-- Papel do usuário logado no paddock (null = não é membro).
create function papel_no_paddock(p_paddock uuid) returns papel_paddock
language sql stable security definer set search_path = public as $$
  select papel from paddock_membro where paddock_id = p_paddock and piloto_id = auth.uid()
$$;

-- Líder ou moderador do paddock, ou o administrador.
create function eh_gestor_paddock(p_paddock uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select eh_administrador() or coalesce(papel_no_paddock(p_paddock) in ('lider', 'moderador'), false)
$$;

-- Membro de um paddock ativo, ou o administrador.
create function eh_membro_ativo(p_paddock uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select eh_administrador() or exists (
    select 1 from paddock_membro m join paddock p on p.id = m.paddock_id
    where m.paddock_id = p_paddock and m.piloto_id = auth.uid() and p.estado = 'ativo')
$$;

-- Quem enxerga o Paddock, conforme a chave de liberação.
create function ve_modulo_paddock_de(p_piloto uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select case
    when exists (select 1 from piloto where id = p_piloto and papel = 'administrador') then true
    when param('modulo_paddock') >= 2 then true
    when param('modulo_paddock') >= 1 then
      exists (select 1 from piloto where id = p_piloto and lider_paddock)
      or exists (select 1 from paddock_membro where piloto_id = p_piloto)
      or exists (select 1 from paddock_convite where piloto_id = p_piloto and estado = 'pendente' and vence_em > now())
    else false
  end
$$;

create function ve_modulo_paddock() returns boolean
language sql stable security definer set search_path = public as $$
  select auth.uid() is not null and ve_modulo_paddock_de(auth.uid())
$$;

create function exigir_modulo_paddock() returns void
language plpgsql stable security definer set search_path = public as $$
begin
  if not ve_modulo_paddock() then
    raise exception 'O Paddock ainda não está liberado.';
  end if;
end
$$;

-- Trava o paddock e exige que esteja ativo.
create function travar_paddock_ativo(p_paddock uuid) returns paddock
language plpgsql security definer set search_path = public as $$
declare
  p paddock;
begin
  select * into p from paddock where id = p_paddock for update;
  if not found then
    raise exception 'Paddock não encontrado.';
  end if;
  if p.estado <> 'ativo' then
    raise exception 'Este paddock está indisponível no momento.';
  end if;
  return p;
end
$$;

create function exigir_gestor_paddock(p_paddock uuid) returns void
language plpgsql stable security definer set search_path = public as $$
begin
  if not eh_gestor_paddock(p_paddock) then
    raise exception 'Só o líder e os moderadores do paddock podem fazer isso.';
  end if;
end
$$;

create function exigir_lider_paddock(p paddock) returns void
language plpgsql stable security definer set search_path = public as $$
begin
  if p.lider_id is distinct from usuario_atual() and not eh_administrador() then
    raise exception 'Só o líder do paddock pode fazer isso.';
  end if;
end
$$;

-- Nome ou sigla ainda em uso: paddocks não arquivados e arquivados que ainda podem ser restaurados.
create function paddock_nome_em_uso(p_nome text, p_sigla text, p_exceto uuid) returns text
language sql stable security definer set search_path = public as $$
  select case
    when exists (select 1 from paddock where lower(nome) = lower(p_nome) and id is distinct from p_exceto
                   and (estado <> 'arquivado' or arquivado_em > now() - param('paddock_restauracao_dias') * interval '1 day'))
      then 'Já existe um paddock com esse nome.'
    when exists (select 1 from paddock where sigla = p_sigla and id is distinct from p_exceto
                   and (estado <> 'arquivado' or arquivado_em > now() - param('paddock_restauracao_dias') * interval '1 day'))
      then 'Já existe um paddock com essa sigla.'
  end
$$;

create function normalizar_texto(p_texto text) returns text
language sql immutable set search_path = public as $$
  select nullif(btrim(regexp_replace(coalesce(p_texto, ''), '[ \t]+', ' ', 'g')), '')
$$;

-- ---------------------------------------------------------------------------
-- Avisos
-- ---------------------------------------------------------------------------

create function notificar_paddock(p_usuario uuid, p_tipo text, p_paddock uuid, p_texto text, p_lobby uuid default null)
returns void
language sql security definer set search_path = public as $$
  insert into notificacao (usuario_id, tipo, lobby_id, paddock_id, texto)
  values (p_usuario, p_tipo, p_lobby, p_paddock, p_texto)
$$;

-- Todos os membros (menos quem silenciou, se p_respeitar_silencio, e menos p_exceto).
create function notificar_membros(p_paddock uuid, p_tipo text, p_texto text,
                                  p_exceto uuid default null, p_respeitar_silencio boolean default false,
                                  p_lobby uuid default null)
returns void
language sql security definer set search_path = public as $$
  insert into notificacao (usuario_id, tipo, lobby_id, paddock_id, texto)
  select m.piloto_id, p_tipo, p_lobby, p_paddock, p_texto
  from paddock_membro m
  where m.paddock_id = p_paddock
    and (p_exceto is null or m.piloto_id <> p_exceto)
    and not (p_respeitar_silencio and m.silenciado)
$$;

create function notificar_gestores(p_paddock uuid, p_tipo text, p_texto text) returns void
language sql security definer set search_path = public as $$
  insert into notificacao (usuario_id, tipo, paddock_id, texto)
  select m.piloto_id, p_tipo, p_paddock, p_texto
  from paddock_membro m
  where m.paddock_id = p_paddock and m.papel in ('lider', 'moderador')
$$;

-- Push abre o lobby ou, sem lobby, o paddock do aviso.
drop function push_reservar(integer);
create function push_reservar(p_limite integer default 200)
returns table (id bigint, usuario_id uuid, tipo text, lobby_id uuid, paddock_id uuid, texto text)
language plpgsql security definer set search_path = public as $$
begin
  update notificacao n set push_enviado_em = now()
  where n.push_enviado_em is null and n.criada_em <= now() - interval '30 minutes';

  return query
  update notificacao n set push_enviado_em = now()
  where n.id in (
    select x.id from notificacao x
    where x.push_enviado_em is null
    order by x.criada_em
    limit p_limite
    for update skip locked)
  returning n.id, n.usuario_id, n.tipo, n.lobby_id, n.paddock_id, n.texto;
end
$$;

-- ---------------------------------------------------------------------------
-- Quem vê cada lobby
-- ---------------------------------------------------------------------------

-- Lobby de paddock: membros de paddock ativo, o host, quem esteve no grid
-- (o histórico nunca some) e o administrador.
create function pode_ver_lobby_paddock(p_lobby uuid, p_paddock uuid, p_host uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select p_host = auth.uid()
      or eh_membro_ativo(p_paddock)
      or exists (select 1 from inscricao
                 where lobby_id = p_lobby and piloto_id = auth.uid() and situacao = 'grid')
$$;

create function pode_ver_lobby(p_lobby uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce(
    (select l.paddock_id is null or pode_ver_lobby_paddock(l.id, l.paddock_id, l.host_id)
     from lobby l where l.id = p_lobby),
    false)
$$;

drop policy leitura on lobby;
create policy leitura on lobby for select to authenticated
  using (paddock_id is null or pode_ver_lobby_paddock(id, paddock_id, host_id));

drop policy leitura on inscricao;
create policy leitura on inscricao for select to authenticated using (pode_ver_lobby(lobby_id));

drop policy leitura on corrida;
create policy leitura on corrida for select to authenticated using (pode_ver_lobby(lobby_id));

drop policy leitura on resultado_corrida;
create policy leitura on resultado_corrida for select to authenticated
  using (exists (select 1 from corrida c where c.id = resultado_corrida.corrida_id and pode_ver_lobby(c.lobby_id)));

-- Código da sala: host, grid e, em lobby de paddock, líder e moderadores.
drop policy leitura_host_e_grid on lobby_codigo;
create policy leitura_host_e_grid on lobby_codigo
  for select to authenticated using (
    exists (select 1 from lobby l
            where l.id = lobby_codigo.lobby_id
              and (l.host_id = (select auth.uid())
                   or (l.paddock_id is not null and eh_gestor_paddock(l.paddock_id))))
    or exists (select 1 from inscricao i
               where i.lobby_id = lobby_codigo.lobby_id
                 and i.piloto_id = (select auth.uid())
                 and i.situacao = 'grid')
  );

-- Só membros (e o administrador) entram no grid ou na fila de um lobby de paddock.
create function exigir_membro_paddock() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  v_paddock uuid;
begin
  if new.situacao in ('grid', 'fila') and (tg_op = 'INSERT' or old.situacao not in ('grid', 'fila')) then
    select paddock_id into v_paddock from lobby where id = new.lobby_id;
    if v_paddock is not null
       and not exists (select 1 from paddock_membro m join paddock p on p.id = m.paddock_id
                       where m.paddock_id = v_paddock and m.piloto_id = new.piloto_id and p.estado = 'ativo')
       and not exists (select 1 from piloto where id = new.piloto_id and papel = 'administrador') then
      raise exception 'Lobby não encontrado.';
    end if;
  end if;
  return new;
end
$$;

create trigger exigir_membro_paddock
  before insert or update of situacao on inscricao
  for each row execute function exigir_membro_paddock();

-- Últimas corridas do perfil: corrida de paddock aparece mascarada para quem não a vê.
drop function perfil_corridas(uuid);
create function perfil_corridas(p_piloto uuid)
returns table (
  corrida_id      uuid,
  ordem           bigint,
  publicado_em    timestamptz,
  tipo_final      tipo_corrida,
  categoria       text,
  lobby_id        uuid,
  lobby_nome      text,
  pista           text,
  horario_largada timestamptz,
  posicao         smallint,
  status          status_resultado,
  melhor_volta_ms integer,
  delta_total     numeric,
  pi_depois       numeric,
  paddock_sigla   text,
  privado         boolean
)
language sql stable security definer set search_path = public as $$
  select c.id, c.ordem, c.publicado_em, c.tipo_final, c.categoria,
         case when v.ve then l.id end,
         case when v.ve then l.nome else format('🔒 %s · lobby privado', p.sigla) end,
         case when v.ve then l.pista end,
         l.horario_largada,
         r.posicao, r.status, r.melhor_volta_ms,
         h.delta_total, h.pi_depois,
         p.sigla, not v.ve
  from resultado_corrida r
  join corrida c on c.id = r.corrida_id
  join lobby l on l.id = c.lobby_id
  left join paddock p on p.id = l.paddock_id
  left join historico_pi h on h.corrida_id = r.corrida_id and h.piloto_id = r.piloto_id
  cross join lateral (select l.paddock_id is null or pode_ver_lobby_paddock(l.id, l.paddock_id, l.host_id) as ve) v
  where r.piloto_id = p_piloto
  order by c.ordem desc
$$;

-- ---------------------------------------------------------------------------
-- Lobbies: líder e moderadores gerenciam os lobbies do paddock
-- ---------------------------------------------------------------------------

-- Host, ou líder/moderador (e administrador) num lobby do paddock.
create or replace function exigir_host(l lobby) returns void
language plpgsql stable set search_path = public as $$
begin
  if l.host_id is distinct from usuario_atual()
     and not (l.paddock_id is not null and eh_gestor_paddock(l.paddock_id)) then
    raise exception 'Só o host pode fazer isso.';
  end if;
end
$$;

create or replace function confirmar_presenca(p_lobby uuid, p_piloto uuid default null) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_usuario uuid  := usuario_atual();
  l         lobby := travar_lobby_aberto(p_lobby);
  v_piloto  uuid  := coalesce(p_piloto, v_usuario);
begin
  if v_piloto <> v_usuario and l.host_id <> v_usuario
     and not (l.paddock_id is not null and eh_gestor_paddock(l.paddock_id)) then
    raise exception 'Só o host pode confirmar a presença de outro piloto.';
  end if;
  if now() < l.horario_largada - param('confirmacao_min_antes') * interval '1 minute' then
    raise exception 'A confirmação abre % min antes do início do lobby.', param('confirmacao_min_antes');
  end if;

  update inscricao set
    presenca_confirmada_em = now(),
    confirmado_por = (case when v_piloto = v_usuario then 'piloto' else 'host' end)::origem_confirmacao
  where lobby_id = p_lobby and piloto_id = v_piloto and situacao = 'grid';

  if not found then
    raise exception 'Este piloto não está no grid.';
  end if;
end
$$;

-- Adiar, cancelar e mudar regras: o aviso vai para todos menos quem fez (o host
-- também fica sabendo quando um moderador mexe no lobby dele).
create or replace function adiar_lobby(p_lobby uuid, p_novo_horario timestamptz) returns void
language plpgsql security definer set search_path = public as $$
declare
  l lobby := travar_lobby_aberto(p_lobby);
begin
  perform exigir_host(l);
  if p_novo_horario <= l.horario_largada then
    raise exception 'O novo horário precisa ser depois do atual.';
  end if;

  update lobby set
    horario_largada      = p_novo_horario,
    aviso_confirmacao_em = null,
    remocao_feita_em     = null
  where id = p_lobby;

  update inscricao set presenca_confirmada_em = null, confirmado_por = null
  where lobby_id = p_lobby and situacao = 'grid';

  perform notificar_lobby(p_lobby, array['grid', 'fila']::situacao_inscricao[], 'lobby_adiado',
    format('"%s" foi adiado. Confira o novo horário.', l.nome), usuario_atual());
end
$$;

create or replace function cancelar_lobby(p_lobby uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  l lobby := travar_lobby_aberto(p_lobby);
begin
  perform exigir_host(l);

  update lobby set estado = 'cancelado', cancelado_por = 'host', cancelado_em = now()
  where id = p_lobby;

  perform notificar_lobby(p_lobby, array['grid', 'fila']::situacao_inscricao[], 'lobby_cancelado',
    case when l.host_id = usuario_atual()
      then format('"%s" foi cancelado pelo host.', l.nome)
      else format('"%s" foi cancelado pela organização do paddock.', l.nome) end,
    usuario_atual());
end
$$;

create or replace function editar_regras_host(p_lobby uuid, p_regras jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare
  l     lobby := travar_lobby_aberto(p_lobby);
  v_cfg jsonb;
begin
  perform exigir_host(l);
  if now() >= l.horario_largada - param('confirmacao_min_antes') * interval '1 minute' then
    raise exception 'As regras só podem ser alteradas até % min antes do início do lobby.', param('confirmacao_min_antes');
  end if;

  v_cfg := validar_configuracoes(l.tipo,
    (l.configuracoes - 'regras_host') || jsonb_build_object('regras_host', coalesce(p_regras, '[]'::jsonb)));
  if v_cfg -> 'regras_host' is not distinct from l.configuracoes -> 'regras_host' then
    return;  -- nada mudou: sem aviso
  end if;

  update lobby set configuracoes = v_cfg where id = p_lobby;

  perform notificar_lobby(p_lobby, array['grid', 'fila']::situacao_inscricao[], 'regras_alteradas',
    format('As regras de "%s" mudaram. Confira antes da corrida.', l.nome), usuario_atual());
end
$$;

-- Criar lobby: "Onde" é Público (p_paddock nulo) ou um paddock (líder e moderadores).
-- O "Onde" não muda depois de criado. Os membros recebem aviso do lobby novo.
drop function criar_lobby(text, text, tipo_corrida, integer, timestamptz, text, text, boolean, text, jsonb, text);
create function criar_lobby(
  p_nome            text,
  p_pista           text,
  p_tipo            tipo_corrida,
  p_vagas           integer,
  p_horario_largada timestamptz,
  p_categoria       text    default null,
  p_carro           text    default null,
  p_bop             boolean default true,
  p_regiao          text    default null,
  p_configuracoes   jsonb   default '{}',
  p_codigo_sala     text    default null,
  p_paddock         uuid    default null
) returns uuid
language plpgsql security definer set search_path = public as $$
declare
  v_usuario uuid := usuario_atual();
  v_lobby   uuid;
  v_cfg     jsonb;
  p         paddock;
begin
  if p_horario_largada <= now() then
    raise exception 'O início do lobby precisa ser no futuro.';
  end if;
  if p_tipo = 'competitiva' and (nullif(trim(p_categoria), '') is null or not p_bop) then
    raise exception 'Corrida competitiva exige uma categoria Gr. e BoP ligado.';
  end if;
  if p_paddock is not null then
    perform exigir_modulo_paddock();
    p := travar_paddock_ativo(p_paddock);
    if not eh_gestor_paddock(p_paddock) then
      raise exception 'Só o líder e os moderadores criam lobbies do paddock.';
    end if;
  end if;
  v_cfg := validar_configuracoes(p_tipo, p_configuracoes);

  insert into lobby (host_id, nome, pista, regiao, tipo, categoria, carro, bop, vagas,
                     configuracoes, horario_largada, horario_original, paddock_id)
  values (v_usuario, trim(p_nome), trim(p_pista), p_regiao, p_tipo,
          nullif(trim(p_categoria), ''),
          case when p_tipo = 'amistosa' then nullif(trim(p_carro), '') end,
          p_bop, p_vagas, v_cfg,
          p_horario_largada, p_horario_largada, p_paddock)
  returning id into v_lobby;

  if nullif(trim(p_codigo_sala), '') is not null then
    insert into lobby_codigo (lobby_id, codigo) values (v_lobby, trim(p_codigo_sala));
  end if;

  insert into inscricao (lobby_id, piloto_id, situacao, entrou_grid_em)
  values (v_lobby, v_usuario, 'grid', now());

  if p_paddock is not null then
    perform notificar_membros(p_paddock, 'paddock_lobby',
      format('🔒 %s: lobby novo, "%s".', p.sigla, trim(p_nome)), v_usuario, true, v_lobby);
  end if;

  return v_lobby;
end
$$;

-- ---------------------------------------------------------------------------
-- Saída de membros e lobbies do paddock
-- ---------------------------------------------------------------------------

-- Lobby do paddock ainda não largado cujo host deixou de ser membro: o líder
-- vira o host, com presença confirmada. Se o líder não estava no grid, ocupa a
-- vaga do antigo host; se estava, a vaga vai para o 1º da fila.
create function paddock_passar_host_ao_lider(p_lobby uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  l        lobby;
  v_lider  uuid;
  v_psn    text;
  v_antigo uuid;
  il       inscricao;
begin
  select * into l from lobby where id = p_lobby for update;
  select lider_id into v_lider from paddock where id = l.paddock_id;
  v_antigo := l.host_id;
  if v_lider = v_antigo then
    return;
  end if;
  if exists (select 1 from piloto where id = v_lider and nome_gt7 is null) then
    raise exception 'O líder precisa informar o nome no GT7 no perfil para assumir os lobbies do paddock.';
  end if;

  update lobby set host_id = v_lider where id = p_lobby;

  update inscricao set situacao = 'saiu', saiu_em = now(), presenca_confirmada_em = null, confirmado_por = null
  where lobby_id = p_lobby and piloto_id = v_antigo and situacao in ('grid', 'fila');

  select * into il from inscricao where lobby_id = p_lobby and piloto_id = v_lider;
  if found and il.situacao = 'grid' then
    update inscricao set presenca_confirmada_em = coalesce(presenca_confirmada_em, now()),
                         confirmado_por = coalesce(confirmado_por, 'piloto')
    where id = il.id;
    perform promover_fila(p_lobby);
  else
    insert into inscricao (lobby_id, piloto_id, situacao, entrou_grid_em)
    values (p_lobby, v_lider, 'grid', now())
    on conflict (lobby_id, piloto_id) do update set
      situacao = 'grid', entrou_grid_em = now(), entrou_fila_em = null, isento_dns = false,
      presenca_confirmada_em = null, confirmado_por = null, saiu_em = null;
  end if;

  select psn_id into v_psn from piloto where id = v_lider;
  perform notificar_lobby(p_lobby, array['grid', 'fila']::situacao_inscricao[], 'lobby_host_trocado',
    format('"%s": o host agora é %s, líder do paddock.', l.nome, v_psn));
end
$$;

-- Tira o piloto dos lobbies do paddock que ainda não largaram. p_saida_normal:
-- saída por vontade própria (regras normais, pode dar DNS); senão, remoção sem penalidade.
create function paddock_tirar_dos_lobbies(p_paddock uuid, p_piloto uuid, p_saida_normal boolean) returns void
language plpgsql security definer set search_path = public as $$
declare
  l lobby;
  i inscricao;
begin
  for l in
    select * from lobby
    where paddock_id = p_paddock and estado = 'agendado' and now() < horario_largada
    order by horario_largada
    for update
  loop
    if l.host_id = p_piloto then
      perform paddock_passar_host_ao_lider(l.id);
      continue;
    end if;

    select * into i from inscricao
    where lobby_id = l.id and piloto_id = p_piloto and situacao in ('grid', 'fila');
    if not found then
      continue;
    end if;

    update inscricao set
      situacao               = (case when p_saida_normal then 'saiu' else 'removido' end)::situacao_inscricao,
      saiu_em                = now(),
      gera_dns               = i.gera_dns or (p_saida_normal and i.situacao = 'grid' and saida_gera_dns(l, i)),
      presenca_confirmada_em = null,
      confirmado_por         = null
    where id = i.id;

    if i.situacao = 'grid' then
      perform promover_fila(l.id);
    end if;
  end loop;
end
$$;

-- Cancela os lobbies do paddock que ainda não largaram (suspensão ou arquivamento).
-- Os que já largaram seguem o fluxo normal.
create function paddock_cancelar_lobbies(p_paddock uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
declare
  l lobby;
begin
  for l in
    select * from lobby
    where paddock_id = p_paddock and estado = 'agendado' and now() < horario_largada
    for update
  loop
    update lobby set estado = 'cancelado', cancelado_por = 'sistema', cancelado_em = now() where id = l.id;
    perform notificar_lobby(l.id, array['grid', 'fila']::situacao_inscricao[], 'lobby_cancelado',
      format('"%s" foi cancelado: %s.', l.nome, p_motivo));
  end loop;
end
$$;

-- Vaga no paddock (o administrador não entra no limite).
create function exigir_vaga_paddock(p_paddock uuid) returns void
language plpgsql stable security definer set search_path = public as $$
begin
  if not eh_administrador()
     and (select count(*) from paddock_membro where paddock_id = p_paddock) >= param('paddock_membros_max') then
    raise exception 'Paddock cheio.';
  end if;
end
$$;

-- Entrada de um membro (convite, pedido ou link): limpa pendências e a marca de removido.
create function paddock_incluir_membro(p_paddock uuid, p_piloto uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  insert into paddock_membro (paddock_id, piloto_id) values (p_paddock, p_piloto)
  on conflict do nothing;
  delete from paddock_removido where paddock_id = p_paddock and piloto_id = p_piloto;
  update paddock_convite set estado = 'aceito', respondido_em = now()
  where paddock_id = p_paddock and piloto_id = p_piloto and estado = 'pendente';
  update paddock_pedido set estado = 'aprovado', respondido_em = now()
  where paddock_id = p_paddock and piloto_id = p_piloto and estado = 'pendente';
end
$$;

-- ---------------------------------------------------------------------------
-- Criação, edição e estados do paddock
-- ---------------------------------------------------------------------------

create function validar_textos_paddock(p_descricao text, p_requisitos text) returns void
language plpgsql stable security definer set search_path = public as $$
begin
  if char_length(p_descricao) > param('paddock_texto_max') then
    raise exception 'A descrição pode ter no máximo % caracteres.', param('paddock_texto_max');
  end if;
  if char_length(p_requisitos) > param('paddock_requisitos_max') then
    raise exception 'Os requisitos podem ter no máximo % caracteres.', param('paddock_requisitos_max');
  end if;
end
$$;

create function criar_paddock(p_nome text, p_sigla text, p_descricao text default null,
                              p_modo_entrada modo_entrada default 'convite', p_requisitos text default null)
returns uuid
language plpgsql security definer set search_path = public as $$
declare
  v_usuario   uuid := usuario_atual();
  v_nome      text := normalizar_texto(p_nome);
  v_sigla     text := upper(btrim(coalesce(p_sigla, '')));
  v_descricao text := normalizar_texto(p_descricao);
  v_requisitos text := normalizar_texto(p_requisitos);
  v_erro      text;
  v_id        uuid;
begin
  perform exigir_modulo_paddock();
  if not eh_administrador() and not exists (select 1 from piloto where id = v_usuario and lider_paddock) then
    raise exception 'Só quem tem o papel de Líder do paddock pode criar um paddock.';
  end if;
  if not eh_administrador() and (
       select count(*) from paddock
       where lider_id = v_usuario
         and (estado <> 'arquivado' or arquivado_em > now() - param('paddock_restauracao_dias') * interval '1 day')
     ) >= param('paddocks_por_lider') then
    raise exception 'Você já tem o número máximo de paddocks.';
  end if;
  if v_nome is null or char_length(v_nome) not between 3 and 30 then
    raise exception 'O nome precisa ter de 3 a 30 caracteres.';
  end if;
  if v_sigla !~ '^[A-Z0-9]{2,4}$' then
    raise exception 'A sigla precisa ter de 2 a 4 letras ou números.';
  end if;
  perform validar_textos_paddock(v_descricao, v_requisitos);

  perform pg_advisory_xact_lock(hashtext('paddock_nome'));
  v_erro := paddock_nome_em_uso(v_nome, v_sigla, null);
  if v_erro is not null then
    raise exception '%', v_erro;
  end if;

  insert into paddock (nome, sigla, lider_id, descricao, modo_entrada, requisitos)
  values (v_nome, v_sigla, v_usuario, v_descricao, coalesce(p_modo_entrada, 'convite'), v_requisitos)
  returning id into v_id;

  insert into paddock_membro (paddock_id, piloto_id, papel) values (v_id, v_usuario, 'lider');
  return v_id;
end
$$;

create function editar_paddock(p_paddock uuid, p_nome text, p_sigla text, p_descricao text,
                               p_modo_entrada modo_entrada, p_requisitos text) returns void
language plpgsql security definer set search_path = public as $$
declare
  p            paddock := travar_paddock_ativo(p_paddock);
  v_nome       text := normalizar_texto(p_nome);
  v_sigla      text := upper(btrim(coalesce(p_sigla, '')));
  v_descricao  text := normalizar_texto(p_descricao);
  v_requisitos text := normalizar_texto(p_requisitos);
  v_erro       text;
begin
  perform exigir_lider_paddock(p);
  if v_nome is null or char_length(v_nome) not between 3 and 30 then
    raise exception 'O nome precisa ter de 3 a 30 caracteres.';
  end if;
  if v_sigla !~ '^[A-Z0-9]{2,4}$' then
    raise exception 'A sigla precisa ter de 2 a 4 letras ou números.';
  end if;
  perform validar_textos_paddock(v_descricao, v_requisitos);

  perform pg_advisory_xact_lock(hashtext('paddock_nome'));
  v_erro := paddock_nome_em_uso(v_nome, v_sigla, p_paddock);
  if v_erro is not null then
    raise exception '%', v_erro;
  end if;

  update paddock set nome = v_nome, sigla = v_sigla, descricao = v_descricao,
                     modo_entrada = coalesce(p_modo_entrada, modo_entrada), requisitos = v_requisitos
  where id = p_paddock;
end
$$;

-- Escudo: arquivo no Storage (espaço "escudos"), na pasta do paddock. Null = sem escudo.
create function definir_escudo_paddock(p_paddock uuid, p_caminho text) returns void
language plpgsql security definer set search_path = public as $$
declare
  p paddock := travar_paddock_ativo(p_paddock);
begin
  perform exigir_lider_paddock(p);
  if p_caminho is not null and p_caminho not like p_paddock::text || '/%' then
    raise exception 'O escudo precisa estar na pasta do paddock.';
  end if;
  update paddock set escudo_caminho = p_caminho where id = p_paddock;
end
$$;

-- Excluir = arquivar (o administrador restaura em até 30 dias). Pede o nome digitado.
create function arquivar_paddock(p_paddock uuid, p_confirmacao text) returns void
language plpgsql security definer set search_path = public as $$
declare
  p paddock;
begin
  select * into p from paddock where id = p_paddock for update;
  if not found or p.estado = 'arquivado' then
    raise exception 'Paddock não encontrado.';
  end if;
  perform exigir_lider_paddock(p);
  if lower(btrim(coalesce(p_confirmacao, ''))) <> lower(p.nome) then
    raise exception 'Digite o nome do paddock para confirmar.';
  end if;

  perform paddock_cancelar_lobbies(p_paddock, 'o paddock foi encerrado');
  update paddock set estado = 'arquivado', arquivado_em = now(), suspenso_em = null where id = p_paddock;
  perform notificar_membros(p_paddock, 'paddock_arquivado',
    format('O paddock %s foi encerrado pelo líder.', p.nome), usuario_atual());
end
$$;

-- Administrador: suspender (com motivo), reativar e restaurar.
create function suspender_paddock(p_paddock uuid, p_motivo text) returns void
language plpgsql security definer set search_path = public as $$
declare
  p        paddock;
  v_motivo text := normalizar_texto(p_motivo);
begin
  if not eh_administrador() then
    raise exception 'Só o administrador pode suspender um paddock.';
  end if;
  if v_motivo is null then
    raise exception 'Informe o motivo da suspensão.';
  end if;
  select * into p from paddock where id = p_paddock for update;
  if not found or p.estado <> 'ativo' then
    raise exception 'Só um paddock ativo pode ser suspenso.';
  end if;

  perform paddock_cancelar_lobbies(p_paddock, 'o paddock foi suspenso');
  update paddock set estado = 'suspenso', suspenso_em = now(), motivo_suspensao = v_motivo where id = p_paddock;
  perform notificar_membros(p_paddock, 'paddock_suspenso',
    format('O paddock %s está indisponível no momento.', p.nome));
end
$$;

create function reativar_paddock(p_paddock uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  p paddock;
begin
  if not eh_administrador() then
    raise exception 'Só o administrador pode reativar um paddock.';
  end if;
  select * into p from paddock where id = p_paddock for update;
  if not found or p.estado <> 'suspenso' then
    raise exception 'Este paddock não está suspenso.';
  end if;
  update paddock set estado = 'ativo', suspenso_em = null, motivo_suspensao = null where id = p_paddock;
  perform notificar_membros(p_paddock, 'paddock_reativado', format('O paddock %s voltou.', p.nome));
end
$$;

create function restaurar_paddock(p_paddock uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  p paddock;
begin
  if not eh_administrador() then
    raise exception 'Só o administrador pode restaurar um paddock.';
  end if;
  select * into p from paddock where id = p_paddock for update;
  if not found or p.estado <> 'arquivado' then
    raise exception 'Este paddock não está arquivado.';
  end if;
  if p.arquivado_em <= now() - param('paddock_restauracao_dias') * interval '1 day' then
    raise exception 'Passou o prazo de % dias para restaurar.', param('paddock_restauracao_dias');
  end if;
  update paddock set estado = 'ativo', arquivado_em = null where id = p_paddock;
  perform notificar_membros(p_paddock, 'paddock_reativado', format('O paddock %s voltou.', p.nome));
end
$$;

-- Administrador concede ou retira o papel de Líder. Retirar suspende os paddocks
-- ativos dele; devolver não reativa (o administrador reativa na tela Paddocks).
create function definir_lider_paddock(p_piloto uuid, p_lider boolean) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_id uuid;
begin
  if not eh_administrador() then
    raise exception 'Só o administrador concede o papel de Líder do paddock.';
  end if;
  update piloto set lider_paddock = p_lider where id = p_piloto;
  if not found then
    raise exception 'Piloto não encontrado.';
  end if;
  if not p_lider then
    for v_id in select id from paddock where lider_id = p_piloto and estado = 'ativo' loop
      perform suspender_paddock(v_id, 'Papel de líder retirado');
    end loop;
  end if;
end
$$;

-- ---------------------------------------------------------------------------
-- Membros: convites, link, pedidos, saída, remoção e moderadores
-- ---------------------------------------------------------------------------

create function convidar_paddock(p_paddock uuid, p_psn text) returns void
language plpgsql security definer set search_path = public as $$
declare
  p        paddock := travar_paddock_ativo(p_paddock);
  v_piloto uuid;
  v_psn    text;
  v_de     text;
begin
  perform exigir_gestor_paddock(p_paddock);
  select id, psn_id into v_piloto, v_psn from piloto where lower(psn_id) = lower(btrim(coalesce(p_psn, '')));
  if not found then
    raise exception 'Piloto não cadastrado: ele precisa criar a conta primeiro.';
  end if;
  if exists (select 1 from paddock_membro where paddock_id = p_paddock and piloto_id = v_piloto) then
    raise exception '% já é membro do paddock.', v_psn;
  end if;
  if not ve_modulo_paddock_de(v_piloto) and param('modulo_paddock') < 1 then
    raise exception 'O Paddock ainda está em teste: só o administrador vê.';
  end if;

  update paddock_convite set estado = 'vencido'
  where paddock_id = p_paddock and piloto_id = v_piloto and estado = 'pendente' and vence_em <= now();
  if exists (select 1 from paddock_convite where paddock_id = p_paddock and piloto_id = v_piloto and estado = 'pendente') then
    raise exception '% já tem um convite pendente.', v_psn;
  end if;

  insert into paddock_convite (paddock_id, piloto_id, convidado_por, vence_em)
  values (p_paddock, v_piloto, usuario_atual(), now() + param('paddock_convite_dias') * interval '1 day');

  select psn_id into v_de from piloto where id = usuario_atual();
  perform notificar_paddock(v_piloto, 'paddock_convite', p_paddock,
    format('%s convidou você para o paddock %s (%s).', v_de, p.nome, p.sigla));
end
$$;

-- Líder ou moderador desfaz um convite ainda pendente.
create function cancelar_convite_paddock(p_convite uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  c paddock_convite;
begin
  select * into c from paddock_convite where id = p_convite for update;
  if not found or c.estado <> 'pendente' then
    raise exception 'Convite não encontrado.';
  end if;
  perform exigir_gestor_paddock(c.paddock_id);
  update paddock_convite set estado = 'cancelado', respondido_em = now() where id = p_convite;
end
$$;

create function responder_convite_paddock(p_convite uuid, p_aceitar boolean) returns uuid
language plpgsql security definer set search_path = public as $$
declare
  c paddock_convite;
begin
  select * into c from paddock_convite where id = p_convite for update;
  if not found or c.piloto_id <> usuario_atual() or c.estado <> 'pendente' then
    raise exception 'Convite não encontrado.';
  end if;
  if c.vence_em <= now() then
    update paddock_convite set estado = 'vencido' where id = p_convite;
    raise exception 'Este convite venceu. Peça um novo ao paddock.';
  end if;

  if not p_aceitar then
    update paddock_convite set estado = 'recusado', respondido_em = now() where id = p_convite;
    return c.paddock_id;
  end if;

  perform travar_paddock_ativo(c.paddock_id);
  perform exigir_vaga_paddock(c.paddock_id);
  perform paddock_incluir_membro(c.paddock_id, c.piloto_id);
  return c.paddock_id;
end
$$;

-- Link de convite: só o líder gera (o novo invalida o anterior); líder e moderadores copiam.
create function gerar_link_convite_paddock(p_paddock uuid) returns text
language plpgsql security definer set search_path = public as $$
declare
  p       paddock := travar_paddock_ativo(p_paddock);
  v_token text := replace(gen_random_uuid()::text, '-', '');
begin
  perform exigir_lider_paddock(p);
  insert into paddock_link (paddock_id, token) values (p_paddock, v_token)
  on conflict (paddock_id) do update set token = excluded.token, criado_em = now();
  return v_token;
end
$$;

-- Cartão do paddock para quem abriu um link de convite (antes de entrar).
create function paddock_do_link(p_token text)
returns table (id uuid, nome text, sigla text, escudo_caminho text, descricao text, lider_psn text,
               membros bigint, ja_membro boolean)
language sql stable security definer set search_path = public as $$
  select p.id, p.nome, p.sigla, p.escudo_caminho, p.descricao, lp.psn_id,
         (select count(*) from paddock_membro m where m.paddock_id = p.id),
         exists (select 1 from paddock_membro m where m.paddock_id = p.id and m.piloto_id = auth.uid())
  from paddock_link k
  join paddock p on p.id = k.paddock_id
  join piloto lp on lp.id = p.lider_id
  where k.token = p_token and p.estado = 'ativo' and auth.uid() is not null
$$;

create function entrar_por_link_paddock(p_token text) returns uuid
language plpgsql security definer set search_path = public as $$
declare
  v_usuario uuid := usuario_atual();
  v_paddock uuid;
begin
  select paddock_id into v_paddock from paddock_link where token = p_token;
  if not found then
    raise exception 'Este link de convite não vale mais. Peça um novo ao líder.';
  end if;
  perform travar_paddock_ativo(v_paddock);
  if exists (select 1 from paddock_membro where paddock_id = v_paddock and piloto_id = v_usuario) then
    return v_paddock;
  end if;
  perform exigir_vaga_paddock(v_paddock);
  perform paddock_incluir_membro(v_paddock, v_usuario);
  return v_paddock;
end
$$;

create function pedir_entrada_paddock(p_paddock uuid, p_mensagem text default null) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_usuario  uuid := usuario_atual();
  p          paddock := travar_paddock_ativo(p_paddock);
  v_mensagem text := normalizar_texto(p_mensagem);
  v_recusa   timestamptz;
  v_psn      text;
begin
  perform exigir_modulo_paddock();
  if p.modo_entrada <> 'pedidos' then
    raise exception 'Este paddock só aceita convites.';
  end if;
  if exists (select 1 from paddock_membro where paddock_id = p_paddock and piloto_id = v_usuario) then
    raise exception 'Você já é membro deste paddock.';
  end if;
  if exists (select 1 from paddock_removido where paddock_id = p_paddock and piloto_id = v_usuario) then
    raise exception 'Você não pode pedir para entrar neste paddock.';
  end if;
  if exists (select 1 from paddock_pedido where paddock_id = p_paddock and piloto_id = v_usuario and estado = 'pendente') then
    raise exception 'Você já tem um pedido pendente.';
  end if;
  if char_length(v_mensagem) > param('paddock_pedido_msg_max') then
    raise exception 'A mensagem pode ter no máximo % caracteres.', param('paddock_pedido_msg_max');
  end if;
  select max(respondido_em) into v_recusa from paddock_pedido
  where paddock_id = p_paddock and piloto_id = v_usuario and estado = 'recusado';
  if v_recusa > now() - param('paddock_pedido_espera_dias') * interval '1 day' then
    raise exception 'Você poderá pedir de novo a partir de %.',
      to_char((v_recusa + param('paddock_pedido_espera_dias') * interval '1 day') at time zone 'America/Sao_Paulo', 'DD/MM');
  end if;

  insert into paddock_pedido (paddock_id, piloto_id, mensagem) values (p_paddock, v_usuario, v_mensagem);

  select psn_id into v_psn from piloto where id = v_usuario;
  perform notificar_gestores(p_paddock, 'paddock_pedido', format('%s pediu para entrar no paddock %s.', v_psn, p.nome));
end
$$;

create function cancelar_pedido_paddock(p_paddock uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  update paddock_pedido set estado = 'cancelado', respondido_em = now()
  where paddock_id = p_paddock and piloto_id = usuario_atual() and estado = 'pendente';
  if not found then
    raise exception 'Você não tem pedido pendente neste paddock.';
  end if;
end
$$;

create function responder_pedido_paddock(p_pedido uuid, p_aprovar boolean) returns void
language plpgsql security definer set search_path = public as $$
declare
  r paddock_pedido;
  p paddock;
begin
  select * into r from paddock_pedido where id = p_pedido for update;
  if not found or r.estado <> 'pendente' then
    raise exception 'Pedido não encontrado.';
  end if;
  p := travar_paddock_ativo(r.paddock_id);
  perform exigir_gestor_paddock(r.paddock_id);

  if p_aprovar then
    perform exigir_vaga_paddock(r.paddock_id);
    perform paddock_incluir_membro(r.paddock_id, r.piloto_id);
    update paddock_pedido set respondido_por = usuario_atual() where id = p_pedido;
    perform notificar_paddock(r.piloto_id, 'paddock_pedido_aprovado', r.paddock_id,
      format('Seu pedido foi aprovado: você agora é membro do paddock %s.', p.nome));
  else
    update paddock_pedido set estado = 'recusado', respondido_por = usuario_atual(), respondido_em = now()
    where id = p_pedido;
    perform notificar_paddock(r.piloto_id, 'paddock_pedido_recusado', r.paddock_id,
      format('Seu pedido para entrar no paddock %s não foi aceito desta vez.', p.nome));
  end if;
end
$$;

-- O membro sai quando quiser (o líder não sai: só exclui o paddock).
create function sair_paddock(p_paddock uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_usuario uuid := usuario_atual();
  v_papel   papel_paddock;
begin
  perform 1 from paddock where id = p_paddock for update;
  select papel into v_papel from paddock_membro where paddock_id = p_paddock and piloto_id = v_usuario;
  if not found then
    raise exception 'Você não é membro deste paddock.';
  end if;
  if v_papel = 'lider' then
    raise exception 'O líder não sai do próprio paddock. Para encerrá-lo, exclua o paddock.';
  end if;
  perform paddock_tirar_dos_lobbies(p_paddock, v_usuario, true);
  delete from paddock_membro where paddock_id = p_paddock and piloto_id = v_usuario;
end
$$;

-- Líder remove qualquer membro; moderador, só membros comuns. Sem penalidade
-- nos lobbies; o removido só volta por convite.
create function remover_membro_paddock(p_paddock uuid, p_piloto uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  p       paddock := travar_paddock_ativo(p_paddock);
  v_alvo  papel_paddock;
  v_eu    papel_paddock := papel_no_paddock(p_paddock);
begin
  perform exigir_gestor_paddock(p_paddock);
  select papel into v_alvo from paddock_membro where paddock_id = p_paddock and piloto_id = p_piloto;
  if not found then
    raise exception 'Este piloto não é membro do paddock.';
  end if;
  if v_alvo = 'lider' then
    raise exception 'O líder não pode ser removido do próprio paddock.';
  end if;
  if v_alvo = 'moderador' and not eh_administrador() and v_eu is distinct from 'lider' then
    raise exception 'Só o líder remove moderadores.';
  end if;

  perform paddock_tirar_dos_lobbies(p_paddock, p_piloto, false);
  delete from paddock_membro where paddock_id = p_paddock and piloto_id = p_piloto;
  insert into paddock_removido (paddock_id, piloto_id, removido_por) values (p_paddock, p_piloto, usuario_atual())
  on conflict (paddock_id, piloto_id) do update set removido_por = excluded.removido_por, removido_em = now();
  update paddock_pedido set estado = 'cancelado', respondido_em = now()
  where paddock_id = p_paddock and piloto_id = p_piloto and estado = 'pendente';
  perform notificar_paddock(p_piloto, 'paddock_removido', p_paddock,
    format('Você não faz mais parte do paddock %s.', p.nome));
end
$$;

-- Só o líder promove e rebaixa moderadores (até o limite).
create function definir_moderador_paddock(p_paddock uuid, p_piloto uuid, p_moderador boolean) returns void
language plpgsql security definer set search_path = public as $$
declare
  p      paddock := travar_paddock_ativo(p_paddock);
  v_alvo papel_paddock;
begin
  perform exigir_lider_paddock(p);
  select papel into v_alvo from paddock_membro where paddock_id = p_paddock and piloto_id = p_piloto for update;
  if not found then
    raise exception 'Este piloto não é membro do paddock.';
  end if;
  if v_alvo = 'lider' then
    raise exception 'O líder já tem todos os poderes do moderador.';
  end if;
  if p_moderador = (v_alvo = 'moderador') then
    return;
  end if;
  if p_moderador and not eh_administrador()
     and (select count(*) from paddock_membro where paddock_id = p_paddock and papel = 'moderador')
         >= param('paddock_moderadores_max') then
    raise exception 'O paddock já tem o máximo de % moderadores.', param('paddock_moderadores_max');
  end if;

  update paddock_membro set papel = (case when p_moderador then 'moderador' else 'membro' end)::papel_paddock
  where paddock_id = p_paddock and piloto_id = p_piloto;
  perform notificar_paddock(p_piloto, 'paddock_moderador', p_paddock,
    case when p_moderador
      then format('Você agora é moderador do paddock %s.', p.nome)
      else format('Você deixou de ser moderador do paddock %s.', p.nome) end);
end
$$;

-- Silenciar: deixa de receber só os avisos de lobby novo e de recado.
create function silenciar_paddock(p_paddock uuid, p_silenciar boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  update paddock_membro set silenciado = p_silenciar
  where paddock_id = p_paddock and piloto_id = usuario_atual();
  if not found then
    raise exception 'Você não é membro deste paddock.';
  end if;
end
$$;

-- Recado fixo no topo da página (um por vez). Vazio = tira o recado, sem aviso.
create function publicar_recado_paddock(p_paddock uuid, p_texto text) returns void
language plpgsql security definer set search_path = public as $$
declare
  p       paddock := travar_paddock_ativo(p_paddock);
  v_texto text := nullif(btrim(coalesce(p_texto, '')), '');
begin
  perform exigir_gestor_paddock(p_paddock);
  if v_texto is null then
    delete from paddock_recado where paddock_id = p_paddock;
    return;
  end if;
  if char_length(v_texto) > param('paddock_texto_max') then
    raise exception 'O recado pode ter no máximo % caracteres.', param('paddock_texto_max');
  end if;
  insert into paddock_recado (paddock_id, texto, publicado_por) values (p_paddock, v_texto, usuario_atual())
  on conflict (paddock_id) do update set texto = excluded.texto, publicado_por = excluded.publicado_por,
                                         publicado_em = now();
  perform notificar_membros(p_paddock, 'paddock_recado', format('🔒 %s: recado novo do paddock.', p.sigla),
    usuario_atual(), true);
end
$$;

-- ---------------------------------------------------------------------------
-- Consultas do site
-- ---------------------------------------------------------------------------

-- Meus paddocks (inclusive suspensos, que aparecem como indisponíveis).
-- O motivo da suspensão só vai para líder e moderadores.
create function meus_paddocks()
returns table (id uuid, nome text, sigla text, escudo_caminho text, estado estado_paddock, papel papel_paddock,
               silenciado boolean, motivo_suspensao text, membros bigint,
               proximo_lobby_id uuid, proximo_lobby_em timestamptz)
language sql stable security definer set search_path = public as $$
  select p.id, p.nome, p.sigla, p.escudo_caminho, p.estado, m.papel, m.silenciado,
         case when m.papel in ('lider', 'moderador') then p.motivo_suspensao end,
         (select count(*) from paddock_membro x where x.paddock_id = p.id),
         pl.id, pl.horario_largada
  from paddock_membro m
  join paddock p on p.id = m.paddock_id
  left join lateral (
    select l.id, l.horario_largada from lobby l
    where l.paddock_id = p.id and l.estado = 'agendado' and l.horario_largada > now() and p.estado = 'ativo'
    order by l.horario_largada limit 1
  ) pl on true
  where m.piloto_id = auth.uid() and p.estado <> 'arquivado' and ve_modulo_paddock()
  order by p.nome
$$;

-- Convites recebidos e ainda válidos.
create function meus_convites_paddock()
returns table (id uuid, paddock_id uuid, nome text, sigla text, escudo_caminho text, convidado_por text,
               criado_em timestamptz, vence_em timestamptz)
language sql stable security definer set search_path = public as $$
  select c.id, p.id, p.nome, p.sigla, p.escudo_caminho, cp.psn_id, c.criado_em, c.vence_em
  from paddock_convite c
  join paddock p on p.id = c.paddock_id
  join piloto cp on cp.id = c.convidado_por
  where c.piloto_id = auth.uid() and c.estado = 'pendente' and c.vence_em > now() and p.estado = 'ativo'
  order by c.criado_em desc
$$;

-- Explorar: todos os paddocks ativos, com a relação do usuário com cada um.
-- relacao: membro, convite, pedido, removido, espera (recusa recente) ou null.
create function explorar_paddocks()
returns table (id uuid, nome text, sigla text, escudo_caminho text, descricao text, modo_entrada modo_entrada,
               requisitos text, lider_id uuid, lider_psn text, membros bigint, criado_em timestamptz,
               relacao text, pedir_a_partir timestamptz)
language sql stable security definer set search_path = public as $$
  select p.id, p.nome, p.sigla, p.escudo_caminho, p.descricao, p.modo_entrada, p.requisitos,
         p.lider_id, lp.psn_id,
         (select count(*) from paddock_membro m where m.paddock_id = p.id),
         p.criado_em,
         case
           when exists (select 1 from paddock_membro m where m.paddock_id = p.id and m.piloto_id = auth.uid()) then 'membro'
           when exists (select 1 from paddock_convite c where c.paddock_id = p.id and c.piloto_id = auth.uid()
                          and c.estado = 'pendente' and c.vence_em > now()) then 'convite'
           when exists (select 1 from paddock_pedido r where r.paddock_id = p.id and r.piloto_id = auth.uid()
                          and r.estado = 'pendente') then 'pedido'
           when exists (select 1 from paddock_removido x where x.paddock_id = p.id and x.piloto_id = auth.uid()) then 'removido'
           when rc.ultima > now() - param('paddock_pedido_espera_dias') * interval '1 day' then 'espera'
         end,
         rc.ultima + param('paddock_pedido_espera_dias') * interval '1 day'
  from paddock p
  join piloto lp on lp.id = p.lider_id
  left join lateral (
    select max(r.respondido_em) as ultima from paddock_pedido r
    where r.paddock_id = p.id and r.piloto_id = auth.uid() and r.estado = 'recusado'
  ) rc on true
  where p.estado = 'ativo' and ve_modulo_paddock()
  order by p.nome
$$;

-- Paddocks de um piloto, para o perfil (visíveis para todos que veem o Paddock).
create function paddocks_do_piloto(p_piloto uuid)
returns table (id uuid, nome text, sigla text, escudo_caminho text, papel papel_paddock)
language sql stable security definer set search_path = public as $$
  select p.id, p.nome, p.sigla, p.escudo_caminho, m.papel
  from paddock_membro m
  join paddock p on p.id = m.paddock_id
  where m.piloto_id = p_piloto and p.estado = 'ativo' and ve_modulo_paddock()
  order by p.nome
$$;

-- Tela Paddocks do administrador: todos, em qualquer estado.
create function admin_listar_paddocks()
returns table (id uuid, nome text, sigla text, escudo_caminho text, estado estado_paddock, lider_id uuid,
               lider_psn text, membros bigint, criado_em timestamptz, motivo_suspensao text,
               suspenso_em timestamptz, arquivado_em timestamptz, restauravel_ate timestamptz)
language plpgsql stable security definer set search_path = public as $$
begin
  if not eh_administrador() then
    raise exception 'Só o administrador pode ver todos os paddocks.';
  end if;
  return query
  select p.id, p.nome, p.sigla, p.escudo_caminho, p.estado, p.lider_id, lp.psn_id,
         (select count(*) from paddock_membro m where m.paddock_id = p.id),
         p.criado_em, p.motivo_suspensao, p.suspenso_em, p.arquivado_em,
         p.arquivado_em + param('paddock_restauracao_dias') * interval '1 day'
  from paddock p
  join piloto lp on lp.id = p.lider_id
  order by p.estado, p.nome;
end
$$;

-- Lobbies realizados (os que largaram; cancelados não contam).
create function paddock_lobbies_realizados(p_paddock uuid) returns bigint
language sql stable security definer set search_path = public as $$
  select count(*) from lobby
  where paddock_id = p_paddock and estado <> 'cancelado' and horario_largada <= now()
    and (eh_membro_ativo(p_paddock) or eh_gestor_paddock(p_paddock))
$$;

-- ---------------------------------------------------------------------------
-- Acesso (RLS)
-- ---------------------------------------------------------------------------

alter table paddock          enable row level security;
alter table paddock_membro   enable row level security;
alter table paddock_convite  enable row level security;
alter table paddock_pedido   enable row level security;
alter table paddock_removido enable row level security;
alter table paddock_recado   enable row level security;
alter table paddock_link     enable row level security;

-- Paddock ativo: quem vê o Paddock (Explorar). Suspenso: só líder, moderadores e administrador.
create policy leitura on paddock for select to authenticated
  using ((estado = 'ativo' and ve_modulo_paddock()) or eh_gestor_paddock(id));

-- Membros e recado: só os membros de paddock ativo, líder e moderadores, e o administrador.
create policy leitura on paddock_membro for select to authenticated
  using (eh_membro_ativo(paddock_id) or eh_gestor_paddock(paddock_id));
create policy leitura on paddock_recado for select to authenticated
  using (eh_membro_ativo(paddock_id) or eh_gestor_paddock(paddock_id));

-- Convites e pedidos: o próprio piloto, líder e moderadores.
create policy leitura on paddock_convite for select to authenticated
  using (piloto_id = (select auth.uid()) or eh_gestor_paddock(paddock_id));
create policy leitura on paddock_pedido for select to authenticated
  using (piloto_id = (select auth.uid()) or eh_gestor_paddock(paddock_id));

-- Link de convite: líder e moderadores.
create policy leitura on paddock_link for select to authenticated using (eh_gestor_paddock(paddock_id));
-- paddock_removido: sem política (só as funções usam).

grant select on paddock, paddock_membro, paddock_convite, paddock_pedido, paddock_recado, paddock_link
  to authenticated;

-- ---------------------------------------------------------------------------
-- Storage: escudos (recorte quadrado, como a foto de perfil). Só o líder (e o
-- administrador) mexe na pasta do paddock.
-- ---------------------------------------------------------------------------

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('escudos', 'escudos', true, 1048576, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do nothing;

create function pode_editar_escudo(p_pasta text) returns boolean
language sql stable security definer set search_path = public as $$
  select eh_administrador() or exists (
    select 1 from paddock where id::text = p_pasta and lider_id = auth.uid() and estado = 'ativo')
$$;

create policy "escudo: líder lê a pasta do paddock" on storage.objects
  for select to authenticated
  using (bucket_id = 'escudos' and pode_editar_escudo((storage.foldername(name))[1]));
create policy "escudo: líder envia na pasta do paddock" on storage.objects
  for insert to authenticated
  with check (bucket_id = 'escudos' and pode_editar_escudo((storage.foldername(name))[1]));
create policy "escudo: líder troca na pasta do paddock" on storage.objects
  for update to authenticated
  using (bucket_id = 'escudos' and pode_editar_escudo((storage.foldername(name))[1]));
create policy "escudo: líder apaga na pasta do paddock" on storage.objects
  for delete to authenticated
  using (bucket_id = 'escudos' and pode_editar_escudo((storage.foldername(name))[1]));

-- ---------------------------------------------------------------------------
-- Permissões das funções (uma a uma)
-- ---------------------------------------------------------------------------

-- Internas (só outras funções, gatilhos e RLS)
revoke execute on function papel_no_paddock(uuid)                         from public, anon;
revoke execute on function eh_gestor_paddock(uuid)                        from public, anon;
revoke execute on function eh_membro_ativo(uuid)                          from public, anon;
revoke execute on function ve_modulo_paddock_de(uuid)                     from public, anon, authenticated;
revoke execute on function ve_modulo_paddock()                            from public, anon;
revoke execute on function exigir_modulo_paddock()                        from public, anon, authenticated;
revoke execute on function travar_paddock_ativo(uuid)                     from public, anon, authenticated;
revoke execute on function exigir_gestor_paddock(uuid)                    from public, anon, authenticated;
revoke execute on function exigir_lider_paddock(paddock)                  from public, anon, authenticated;
revoke execute on function paddock_nome_em_uso(text, text, uuid)          from public, anon, authenticated;
revoke execute on function normalizar_texto(text)                         from public, anon, authenticated;
revoke execute on function notificar_paddock(uuid, text, uuid, text, uuid) from public, anon, authenticated;
revoke execute on function notificar_membros(uuid, text, text, uuid, boolean, uuid) from public, anon, authenticated;
revoke execute on function notificar_gestores(uuid, text, text)           from public, anon, authenticated;
revoke execute on function push_reservar(integer)                         from public, anon, authenticated;
revoke execute on function pode_ver_lobby_paddock(uuid, uuid, uuid)       from public, anon;
revoke execute on function pode_ver_lobby(uuid)                           from public, anon;
revoke execute on function exigir_membro_paddock()                        from public, anon, authenticated;
revoke execute on function perfil_corridas(uuid)                          from public, anon;
revoke execute on function paddock_passar_host_ao_lider(uuid)             from public, anon, authenticated;
revoke execute on function paddock_tirar_dos_lobbies(uuid, uuid, boolean) from public, anon, authenticated;
revoke execute on function paddock_cancelar_lobbies(uuid, text)           from public, anon, authenticated;
revoke execute on function exigir_vaga_paddock(uuid)                      from public, anon, authenticated;
revoke execute on function paddock_incluir_membro(uuid, uuid)             from public, anon, authenticated;
revoke execute on function validar_textos_paddock(text, text)             from public, anon, authenticated;
revoke execute on function pode_editar_escudo(text)                       from public, anon;
revoke execute on function criar_lobby(text, text, tipo_corrida, integer, timestamptz,
                                       text, text, boolean, text, jsonb, text, uuid) from public, anon;

-- Usadas pelas regras de acesso (RLS) e pelo Storage
grant execute on function papel_no_paddock(uuid)                   to authenticated;
grant execute on function eh_gestor_paddock(uuid)                  to authenticated;
grant execute on function eh_membro_ativo(uuid)                    to authenticated;
grant execute on function ve_modulo_paddock()                      to authenticated;
grant execute on function pode_ver_lobby_paddock(uuid, uuid, uuid) to authenticated;
grant execute on function pode_ver_lobby(uuid)                     to authenticated;
grant execute on function pode_editar_escudo(text)                 to authenticated;
grant execute on function push_reservar(integer)                   to service_role;
grant execute on function perfil_corridas(uuid)                    to authenticated;
grant execute on function criar_lobby(text, text, tipo_corrida, integer, timestamptz,
                                      text, text, boolean, text, jsonb, text, uuid) to authenticated;

-- Ações e consultas do site
revoke execute on function criar_paddock(text, text, text, modo_entrada, text)                 from public, anon;
revoke execute on function editar_paddock(uuid, text, text, text, modo_entrada, text)          from public, anon;
revoke execute on function definir_escudo_paddock(uuid, text)                                  from public, anon;
revoke execute on function arquivar_paddock(uuid, text)                                        from public, anon;
revoke execute on function suspender_paddock(uuid, text)                                       from public, anon;
revoke execute on function reativar_paddock(uuid)                                              from public, anon;
revoke execute on function restaurar_paddock(uuid)                                             from public, anon;
revoke execute on function definir_lider_paddock(uuid, boolean)                                from public, anon;
revoke execute on function convidar_paddock(uuid, text)                                        from public, anon;
revoke execute on function cancelar_convite_paddock(uuid)                                      from public, anon;
revoke execute on function responder_convite_paddock(uuid, boolean)                            from public, anon;
revoke execute on function gerar_link_convite_paddock(uuid)                                    from public, anon;
revoke execute on function paddock_do_link(text)                                               from public, anon;
revoke execute on function entrar_por_link_paddock(text)                                       from public, anon;
revoke execute on function pedir_entrada_paddock(uuid, text)                                   from public, anon;
revoke execute on function cancelar_pedido_paddock(uuid)                                       from public, anon;
revoke execute on function responder_pedido_paddock(uuid, boolean)                             from public, anon;
revoke execute on function sair_paddock(uuid)                                                  from public, anon;
revoke execute on function remover_membro_paddock(uuid, uuid)                                  from public, anon;
revoke execute on function definir_moderador_paddock(uuid, uuid, boolean)                      from public, anon;
revoke execute on function silenciar_paddock(uuid, boolean)                                    from public, anon;
revoke execute on function publicar_recado_paddock(uuid, text)                                 from public, anon;
revoke execute on function meus_paddocks()                                                     from public, anon;
revoke execute on function meus_convites_paddock()                                             from public, anon;
revoke execute on function explorar_paddocks()                                                 from public, anon;
revoke execute on function paddocks_do_piloto(uuid)                                            from public, anon;
revoke execute on function admin_listar_paddocks()                                             from public, anon;
revoke execute on function paddock_lobbies_realizados(uuid)                                    from public, anon;

grant execute on function criar_paddock(text, text, text, modo_entrada, text)                  to authenticated;
grant execute on function editar_paddock(uuid, text, text, text, modo_entrada, text)           to authenticated;
grant execute on function definir_escudo_paddock(uuid, text)                                   to authenticated;
grant execute on function arquivar_paddock(uuid, text)                                         to authenticated;
grant execute on function suspender_paddock(uuid, text)                                        to authenticated;
grant execute on function reativar_paddock(uuid)                                               to authenticated;
grant execute on function restaurar_paddock(uuid)                                              to authenticated;
grant execute on function definir_lider_paddock(uuid, boolean)                                 to authenticated;
grant execute on function convidar_paddock(uuid, text)                                         to authenticated;
grant execute on function cancelar_convite_paddock(uuid)                                       to authenticated;
grant execute on function responder_convite_paddock(uuid, boolean)                             to authenticated;
grant execute on function gerar_link_convite_paddock(uuid)                                     to authenticated;
grant execute on function paddock_do_link(text)                                                to authenticated;
grant execute on function entrar_por_link_paddock(text)                                        to authenticated;
grant execute on function pedir_entrada_paddock(uuid, text)                                    to authenticated;
grant execute on function cancelar_pedido_paddock(uuid)                                        to authenticated;
grant execute on function responder_pedido_paddock(uuid, boolean)                              to authenticated;
grant execute on function sair_paddock(uuid)                                                   to authenticated;
grant execute on function remover_membro_paddock(uuid, uuid)                                   to authenticated;
grant execute on function definir_moderador_paddock(uuid, uuid, boolean)                       to authenticated;
grant execute on function silenciar_paddock(uuid, boolean)                                     to authenticated;
grant execute on function publicar_recado_paddock(uuid, text)                                  to authenticated;
grant execute on function meus_paddocks()                                                      to authenticated;
grant execute on function meus_convites_paddock()                                              to authenticated;
grant execute on function explorar_paddocks()                                                  to authenticated;
grant execute on function paddocks_do_piloto(uuid)                                             to authenticated;
grant execute on function admin_listar_paddocks()                                              to authenticated;
grant execute on function paddock_lobbies_realizados(uuid)                                     to authenticated;
