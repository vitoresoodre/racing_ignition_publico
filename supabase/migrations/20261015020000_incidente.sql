-- Racing Ignition — abertura de incidente de corrida, etapa 1 (15/10; item 11 da fila dos planos,
-- seção 26 da especificação; o que ficou de cada etapa na seção 26.6)
--
-- - Quem estava no grid de uma competitiva (ou de uma etapa de campeonato) aponta um lance de outro
--   piloto do grid, até 24 h após o início do lobby, com 1 vídeo de até 10 s (print no lugar do vídeo
--   só em "Conduta antidesportiva"). Até 2 por piloto por corrida.
-- - O vídeo fica no espaço privado "incidentes" (até 20 MB, decidido em 15/10), pasta
--   <lobby>/<quem abriu>/; apagado 30 dias após a decisão, pela mesma Edge Function dos prints.
-- - Comissário decide: nesta etapa, "Incidente de corrida" (sem culpado) ou "Advertência".
--   Penalidade de posição e DSQ (resultado corrigido e PI reprocessado) vêm na etapa 2.
-- - O apontado não é avisado ao abrir; só na decisão.
-- - Cota por mês por plano (só com `modulo_planos` = 1); incidente com culpa do apontado não gasta.
-- - Liberado pelo parâmetro `modulo_incidente` (0 só o administrador; 1 todos).

insert into parametros (chave, valor, descricao) values
  ('modulo_incidente',               0, 'Abrir incidente de corrida (seção 26): 0 só administrador, 1 todos'),
  ('incidente_prazo_horas',         24, 'Horas após o início do lobby para abrir incidente'),
  ('incidente_texto_max',          280, 'Caracteres da descrição do incidente e da resposta do comissário'),
  ('incidente_max_por_corrida',      2, 'Incidentes que cada piloto abre por corrida'),
  ('incidente_video_max_segundos',  10, 'Duração máxima do vídeo do lance (o site confere)'),
  ('incidente_video_retencao_dias', 30, 'Dias após a decisão até apagar o vídeo ou print do incidente'),
  ('recurso_prazo_dias',             7, 'Dias após a decisão para pedir recurso por e-mail'),
  ('incidente_cota_mes_piloto',      1, 'Incidentes que o plano Piloto abre por mês'),
  ('incidente_cota_mes_plus',        3, 'Incidentes que o plano Piloto Plus abre por mês'),
  ('incidente_cota_mes_elite',       5, 'Incidentes que o plano Piloto Elite abre por mês'),
  ('incidente_cota_mes_lider',      10, 'Incidentes que o plano Líder do Paddock abre por mês');

create type tipo_incidente as enum
  ('batida_intencional', 'empurrao', 'corte', 'bloqueio', 'regra_host', 'antidesportiva', 'outro');
-- aberto; sem culpado; com culpa (advertência, penalidade de posição, DSQ).
create type estado_incidente as enum ('aberto', 'incidente_corrida', 'advertencia', 'penalidade', 'dsq');

create table incidente (
  id              uuid primary key default gen_random_uuid(),
  lobby_id        uuid not null references lobby (id) on delete cascade,
  autor_id        uuid not null references piloto (id),
  apontado_id     uuid not null references piloto (id),
  tipo            tipo_incidente not null,
  volta           text check (char_length(volta) <= 40),       -- volta e trecho, opcional
  descricao       text not null,
  prova_caminho   text not null unique,                        -- <lobby>/<autor>/<arquivo> no espaço incidentes
  prova_apagada_em timestamptz,                                -- arquivo apagado (prazo de guarda)
  criada_em       timestamptz not null default now(),
  estado          estado_incidente not null default 'aberto',
  posicoes        smallint check (posicoes between 1 and 30),  -- penalidade de posição (etapa 2)
  decidido_por    uuid references piloto (id),
  decidido_em     timestamptz,
  resposta        text,
  check (autor_id <> apontado_id),
  check ((estado = 'aberto') = (decidido_em is null))
);
create index incidente_lobby on incidente (lobby_id);
create index incidente_autor on incidente (autor_id, criada_em);
create index incidente_apontado on incidente (apontado_id);
create index incidente_abertos on incidente (criada_em) where estado = 'aberto';

alter table incidente enable row level security;

-- Vê o incidente: quem abriu, os comissários (e o administrador) e o apontado depois da decisão.
create policy leitura on incidente for select to authenticated using (
  autor_id = (select auth.uid())
  or (select eh_supervisor())
  or (apontado_id = (select auth.uid()) and estado <> 'aberto'));

grant select on incidente to authenticated;
grant select, update on incidente to service_role;

-- ---------------------------------------------------------------------------
-- Quem pode abrir
-- ---------------------------------------------------------------------------

create function incidente_liberado() returns boolean
language sql stable security definer set search_path = public as $$
  select eh_administrador() or coalesce(param('modulo_incidente'), 0) >= 1
$$;

-- Lobby aceita incidente agora, de quem está logado: competitiva ou etapa de campeonato, não
-- cancelado, dentro do prazo após o início do lobby, e o usuário estava no grid.
create function pode_abrir_incidente(p_lobby uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select incidente_liberado() and exists (
    select 1 from lobby l
    where l.id = p_lobby and l.estado <> 'cancelado'
      and (l.tipo = 'competitiva' or exists (select 1 from campeonato_lobby cl where cl.lobby_id = l.id))
      and now() >= l.horario_largada
      and now() <= l.horario_largada + param('incidente_prazo_horas') * interval '1 hour'
      and exists (select 1 from inscricao i
                  where i.lobby_id = l.id and i.piloto_id = auth.uid() and i.situacao = 'grid'))
$$;

-- Vê o arquivo da prova: quem enviou (a própria pasta), os comissários e o apontado depois da decisão.
create function pode_ver_prova_incidente(p_caminho text) returns boolean
language sql stable security definer set search_path = public as $$
  select eh_supervisor()
      or (storage.foldername(p_caminho))[2] = auth.uid()::text
      or exists (select 1 from incidente
                 where prova_caminho = p_caminho and apontado_id = auth.uid() and estado <> 'aberto')
$$;

-- ---------------------------------------------------------------------------
-- Storage: espaço privado, pasta <lobby>/<quem abriu>/, vídeo até 20 MB (ou o print em JPEG)
-- ---------------------------------------------------------------------------

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('incidentes', 'incidentes', false, 20971520,
        array['video/mp4', 'video/webm', 'video/quicktime', 'image/jpeg']);

create policy "incidentes: quem pode ver lê" on storage.objects
  for select to authenticated
  using (bucket_id = 'incidentes' and pode_ver_prova_incidente(name));
create policy "incidentes: quem estava no grid envia na própria pasta" on storage.objects
  for insert to authenticated
  with check (bucket_id = 'incidentes'
              and (storage.foldername(name))[2] = (select auth.uid())::text
              and pode_abrir_incidente(lobby_da_pasta(name)));
-- Apagar: quem enviou, só o que não virou incidente (envio que falhou no registro); comissário sempre.
create policy "incidentes: quem enviou apaga o que não foi registrado" on storage.objects
  for delete to authenticated
  using (bucket_id = 'incidentes'
         and ((select eh_supervisor())
              or ((storage.foldername(name))[2] = (select auth.uid())::text
                  and not exists (select 1 from incidente k where k.prova_caminho = name))));

-- ---------------------------------------------------------------------------
-- Abrir
-- ---------------------------------------------------------------------------

create function abrir_incidente(p_lobby uuid, p_apontado uuid, p_tipo tipo_incidente, p_descricao text,
                                p_caminho text, p_volta text default null) returns uuid
language plpgsql security definer set search_path = public as $$
declare
  v_usuario   uuid := usuario_atual();
  v_descricao text := nullif(regexp_replace(trim(coalesce(p_descricao, '')), '\s+', ' ', 'g'), '');
  v_volta     text := nullif(regexp_replace(trim(coalesce(p_volta, '')), '\s+', ' ', 'g'), '');
  l           lobby;
  v_id        uuid;
begin
  if not incidente_liberado() then
    raise exception 'A abertura de incidente ainda não está liberada.';
  end if;
  select * into l from lobby where id = p_lobby;
  if not found then
    raise exception 'Lobby não encontrado.';
  end if;
  if l.tipo <> 'competitiva' and not exists (select 1 from campeonato_lobby where lobby_id = p_lobby) then
    raise exception 'Incidente só em competitiva e em etapa de campeonato.';
  end if;
  if l.estado = 'cancelado' then
    raise exception 'Este lobby foi cancelado.';
  end if;
  if now() < l.horario_largada then
    raise exception 'O incidente só pode ser aberto depois do início do lobby.';
  end if;
  if now() > l.horario_largada + param('incidente_prazo_horas') * interval '1 hour' then
    raise exception 'O prazo para abrir incidente (% h após o início do lobby) acabou.', param('incidente_prazo_horas');
  end if;
  if not exists (select 1 from inscricao where lobby_id = p_lobby and piloto_id = v_usuario and situacao = 'grid') then
    raise exception 'Só quem estava no grid abre incidente.';
  end if;
  if p_apontado = v_usuario then
    raise exception 'Escolha o outro piloto envolvido.';
  end if;
  if not exists (select 1 from inscricao where lobby_id = p_lobby and piloto_id = p_apontado and situacao = 'grid') then
    raise exception 'O piloto apontado não estava no grid desta corrida.';
  end if;
  if v_descricao is null then
    raise exception 'Descreva o lance.';
  end if;
  if char_length(v_descricao) > param('incidente_texto_max') then
    raise exception 'A descrição pode ter no máximo % caracteres.', param('incidente_texto_max');
  end if;
  if char_length(v_volta) > 40 then
    raise exception 'Volta e trecho: no máximo 40 caracteres.';
  end if;
  if (select count(*) from incidente where lobby_id = p_lobby and autor_id = v_usuario)
     >= param('incidente_max_por_corrida') then
    raise exception 'No máximo % incidentes por piloto em cada corrida.', param('incidente_max_por_corrida');
  end if;

  -- Prova: vídeo (MP4, WebM ou MOV); em "Conduta antidesportiva" vale também o print (JPEG).
  if lobby_da_pasta(p_caminho) is distinct from p_lobby
     or (storage.foldername(p_caminho))[2] is distinct from v_usuario::text then
    raise exception 'Caminho do vídeo inválido.';
  end if;
  if p_caminho !~* '\.(mp4|webm|mov)$' and not (p_tipo = 'antidesportiva' and p_caminho ~* '\.jpg$') then
    raise exception '%', case when p_tipo = 'antidesportiva' then 'Envie o vídeo do lance ou o print da conversa.'
                              else 'Envie o vídeo do lance (MP4, WebM ou MOV).' end;
  end if;
  if not exists (select 1 from storage.objects where bucket_id = 'incidentes' and name = p_caminho) then
    raise exception 'O arquivo não foi encontrado. Envie de novo.';
  end if;

  insert into incidente (lobby_id, autor_id, apontado_id, tipo, volta, descricao, prova_caminho)
  values (p_lobby, v_usuario, p_apontado, p_tipo, v_volta, v_descricao, p_caminho)
  returning id into v_id;

  insert into notificacao (usuario_id, tipo, lobby_id, texto, url)
  select p.id, 'incidente_novo', p_lobby, format('Novo incidente em "%s".', l.nome), '/comissario'
  from piloto p
  where p.papel in ('supervisor', 'administrador') and p.id <> v_usuario;

  return v_id;
end
$$;

-- Cota por mês do plano (seção 26.1; só com `modulo_planos` = 1). Incidente decidido com culpa
-- do apontado não gasta.
create function exigir_cota_incidente() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  v_cota  numeric := cota_plano(new.autor_id, 'incidente_cota_mes');
  v_feitos integer;
  v_mes   timestamptz := date_trunc('month', now() at time zone 'America/Sao_Paulo') at time zone 'America/Sao_Paulo';
begin
  if v_cota is null then
    return new;
  end if;
  select count(*) into v_feitos from incidente
  where autor_id = new.autor_id and criada_em >= v_mes and estado not in ('advertencia', 'penalidade', 'dsq');
  if v_feitos >= v_cota then
    raise exception 'Seu plano % abre % % por mês. No dia 1º libera de novo.',
      nome_plano(plano_vigente(new.autor_id)), v_cota::integer,
      case when v_cota = 1 then 'incidente' else 'incidentes' end;
  end if;
  return new;
end
$$;

create trigger exigir_cota_incidente
  before insert on incidente
  for each row execute function exigir_cota_incidente();

-- ---------------------------------------------------------------------------
-- Decidir (comissário)
-- ---------------------------------------------------------------------------

create function decidir_incidente(p_incidente uuid, p_decisao estado_incidente, p_resposta text,
                                  p_posicoes integer default null) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_usuario  uuid := usuario_atual();
  v_resposta text := nullif(regexp_replace(trim(coalesce(p_resposta, '')), '\s+', ' ', 'g'), '');
  k          incidente;
  l          lobby;
  v_nome     text;
  v_apontado text;
  v_recurso  text := '';
begin
  if not eh_supervisor() then
    raise exception 'Só um comissário pode decidir o incidente.';
  end if;
  select * into k from incidente where id = p_incidente for update;
  if not found then
    raise exception 'Incidente não encontrado.';
  end if;
  if k.estado <> 'aberto' then
    raise exception 'Este incidente já foi decidido.';
  end if;
  if p_decisao = 'aberto' then
    raise exception 'Escolha a decisão.';
  end if;
  if p_decisao in ('penalidade', 'dsq') then
    raise exception 'Penalidade de posição e DSQ chegam na próxima etapa.';
  end if;
  select * into l from lobby where id = k.lobby_id;
  if not eh_administrador()
     and (l.host_id = v_usuario
          or exists (select 1 from inscricao where lobby_id = l.id and piloto_id = v_usuario and situacao = 'grid')) then
    raise exception 'Você correu nesta corrida: outro comissário ou o administrador decide.';
  end if;
  if v_resposta is null then
    raise exception 'Escreva a resposta para os pilotos.';
  end if;
  if char_length(v_resposta) > param('incidente_texto_max') then
    raise exception 'A resposta pode ter no máximo % caracteres.', param('incidente_texto_max');
  end if;

  update incidente set estado = p_decisao, decidido_por = v_usuario, decidido_em = now(), resposta = v_resposta
  where id = k.id;

  v_nome := case p_decisao when 'incidente_corrida' then 'incidente de corrida, sem culpado'
                           when 'advertencia' then 'advertência' end;
  select psn_id into v_apontado from piloto where id = k.apontado_id;
  if p_decisao <> 'incidente_corrida' then
    v_recurso := format(' Discorda? Peça recurso em até %s dias pelo e-mail ignitionracing769@gmail.com.',
                        param('recurso_prazo_dias')::integer);
  end if;

  insert into notificacao (usuario_id, tipo, lobby_id, texto) values
    (k.autor_id, 'incidente_decidido', l.id,
     format('Incidente que você abriu em "%s" contra %s: %s. %s', l.nome, v_apontado, v_nome, v_resposta)),
    (k.apontado_id, 'incidente_decidido', l.id,
     format('Incidente em "%s" envolvendo você: %s. %s%s', l.nome, v_nome, v_resposta, v_recurso));
end
$$;

-- ---------------------------------------------------------------------------
-- Guarda: provas apagadas N dias após a decisão (Edge Function limpar-prints)
-- ---------------------------------------------------------------------------

create function incidentes_vencidos(p_limite integer default 100) returns table (id uuid, caminho text)
language sql stable security definer set search_path = public as $$
  select k.id, k.prova_caminho
  from incidente k
  where k.prova_apagada_em is null and k.estado <> 'aberto'
    and k.decidido_em < now() - param('incidente_video_retencao_dias') * interval '1 day'
  order by k.decidido_em
  limit p_limite
$$;

create function incidentes_marcar_apagados(p_ids uuid[]) returns void
language sql security definer set search_path = public as $$
  update incidente set prova_apagada_em = now() where id = any (p_ids) and prova_apagada_em is null
$$;

create or replace function vigiar_prints() returns void
language plpgsql security definer set search_path = public as $$
begin
  if exists (select 1 from prints_vencidos(1)) or exists (select 1 from incidentes_vencidos(1)) then
    perform chamar_funcao_edge('limpar-prints');
  end if;
end
$$;

-- ---------------------------------------------------------------------------
-- Saldo das cotas (seção 29.2b) com a cota de incidente do mês
-- ---------------------------------------------------------------------------

create or replace function minhas_cotas() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_eu     uuid := auth.uid();
  v_plano  plano_piloto;
  v_hoje   timestamptz := date_trunc('day', now() at time zone 'America/Sao_Paulo') at time zone 'America/Sao_Paulo';
  v_semana timestamptz := date_trunc('week', now() at time zone 'America/Sao_Paulo') at time zone 'America/Sao_Paulo';
  v_mes    timestamptz := date_trunc('month', now() at time zone 'America/Sao_Paulo') at time zone 'America/Sao_Paulo';
begin
  if v_eu is null then
    raise exception 'Entre na sua conta.';
  end if;
  v_plano := plano_vigente(v_eu);
  return jsonb_build_object(
    'valendo', coalesce(param('modulo_planos'), 0) >= 1
               and not exists (select 1 from piloto where id = v_eu and papel = 'administrador'),
    'plano', v_plano,
    'amistosa', jsonb_build_object(
      'cota', param('lobby_amistosa_dia_' || v_plano::text),
      'usadas', (select count(*) from lobby
                 where coalesce(criado_por, host_id) = v_eu and tipo = 'amistosa' and paddock_id is null and criado_em >= v_hoje)),
    'competitiva', jsonb_build_object(
      'cota', param('lobby_competitiva_dia_' || v_plano::text),
      'usadas', (select count(*) from lobby
                 where coalesce(criado_por, host_id) = v_eu and tipo = 'competitiva' and paddock_id is null and criado_em >= v_hoje)),
    'contestacao', jsonb_build_object(
      'cota', param('contestacao_cota_semana_' || v_plano::text),
      'usadas', (select count(*) from contestacao
                 where piloto_id = v_eu and criada_em >= v_semana and estado <> 'corrigida')),
    'incidente', jsonb_build_object(
      'cota', param('incidente_cota_mes_' || v_plano::text),
      'usadas', (select count(*) from incidente
                 where autor_id = v_eu and criada_em >= v_mes and estado not in ('advertencia', 'penalidade', 'dsq')))
  );
end $$;

-- ---------------------------------------------------------------------------
-- Permissões, uma a uma
-- ---------------------------------------------------------------------------

revoke execute on function incidente_liberado()                  from public, anon;
grant  execute on function incidente_liberado()                  to authenticated;
revoke execute on function pode_abrir_incidente(uuid)            from public, anon;
grant  execute on function pode_abrir_incidente(uuid)            to authenticated;
revoke execute on function pode_ver_prova_incidente(text)        from public, anon;
grant  execute on function pode_ver_prova_incidente(text)        to authenticated;
revoke execute on function abrir_incidente(uuid, uuid, tipo_incidente, text, text, text) from public, anon;
grant  execute on function abrir_incidente(uuid, uuid, tipo_incidente, text, text, text) to authenticated;
revoke execute on function exigir_cota_incidente()               from public, anon, authenticated;
revoke execute on function decidir_incidente(uuid, estado_incidente, text, integer) from public, anon;
grant  execute on function decidir_incidente(uuid, estado_incidente, text, integer) to authenticated;
revoke execute on function incidentes_vencidos(integer)          from public, anon, authenticated;
grant  execute on function incidentes_vencidos(integer)          to service_role;
revoke execute on function incidentes_marcar_apagados(uuid[])    from public, anon, authenticated;
grant  execute on function incidentes_marcar_apagados(uuid[])    to service_role;
