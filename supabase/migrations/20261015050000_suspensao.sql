-- Racing Ignition — incidente de corrida, etapa 4: suspensão (15/10; seções 26.4 e 26.11 da especificação)
--
-- - Acúmulo: o 3º incidente procedente contra o piloto em 60 dias (`conduta_advertencias_suspensao`,
--   `conduta_janela_dias`) suspende por 2 dias (`conduta_suspensao_dias`); a contagem recomeça depois
--   de cada suspensão. O comissário (e o administrador) também suspende direto, com motivo.
-- - Suspenso não entra nem cria competitiva (nem na fila); amistosa e paddock continuam.
-- - Ao suspender: sai sem penalidade das competitivas que ainda não largaram (grid ou fila; a fila
--   anda). Onde ele é o host, o lobby continua e ele fica como "não pontua" (decisão do Vitor, 15/10):
--   não entra no resultado e não leva DNS. A marca `inscricao.nao_pontua` serve também para o futuro
--   botão "host não pontua" (para quem só organiza).
-- - O administrador cancela uma suspensão (recurso, seção 26.2a).

insert into parametros (chave, valor, descricao) values
  ('conduta_advertencias_suspensao', 3, 'Incidentes procedentes na janela que suspendem o piloto'),
  ('conduta_suspensao_dias',         2, 'Dias de suspensão de competitivas pelo acúmulo'),
  ('suspensao_dias_max',            30, 'Dias máximos de uma suspensão direta pelo comissário')
on conflict (chave) do nothing;

-- ---------------------------------------------------------------------------
-- "Não pontua": fica no grid, fora do resultado e sem DNS
-- ---------------------------------------------------------------------------

alter table inscricao add column nao_pontua boolean not null default false;

-- Quem não pontua não entra no resultado da corrida (qualquer status, inclusive o DNS automático).
create function pular_quem_nao_pontua() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.piloto_id is not null and exists (
       select 1 from inscricao i join corrida c on c.lobby_id = i.lobby_id
       where c.id = new.corrida_id and i.piloto_id = new.piloto_id and i.nao_pontua) then
    return null;
  end if;
  return new;
end
$$;

create trigger pular_quem_nao_pontua
  before insert on resultado_corrida
  for each row execute function pular_quem_nao_pontua();

-- ---------------------------------------------------------------------------
-- Suspensão
-- ---------------------------------------------------------------------------

create table suspensao (
  id            uuid primary key default gen_random_uuid(),
  piloto_id     uuid not null references piloto (id) on delete cascade,
  inicio        timestamptz not null default now(),
  fim           timestamptz not null,
  motivo        text not null,
  automatica    boolean not null,                  -- pelo acúmulo de incidentes procedentes
  criada_por    uuid references piloto (id),       -- comissário (null na automática)
  cancelada_em  timestamptz,
  cancelada_por uuid references piloto (id),
  check (fim > inicio)
);
create index suspensao_piloto on suspensao (piloto_id, fim);

alter table suspensao enable row level security;
create policy leitura on suspensao for select to authenticated using (
  piloto_id = (select auth.uid()) or (select eh_supervisor()));
grant select on suspensao to authenticated;

-- Fim da suspensão em vigor (null = não está suspenso).
create function suspenso_ate(p_piloto uuid) returns timestamptz
language sql stable security definer set search_path = public as $$
  select max(fim) from suspensao
  where piloto_id = p_piloto and cancelada_em is null and inicio <= now() and fim > now()
$$;

create function data_brasilia(p timestamptz) returns text
language sql immutable set search_path = public as $$
  select to_char(p at time zone 'America/Sao_Paulo', 'DD/MM "às" HH24:MI')
$$;

-- Aplica a suspensão: tira o piloto das competitivas que não largaram e avisa.
create function aplicar_suspensao(p_piloto uuid, p_dias integer, p_motivo text, p_automatica boolean, p_por uuid)
returns uuid
language plpgsql security definer set search_path = public as $$
declare
  v_id  uuid;
  v_fim timestamptz := now() + p_dias * interval '1 day';
  i     record;
begin
  insert into suspensao (piloto_id, fim, motivo, automatica, criada_por)
  values (p_piloto, v_fim, p_motivo, p_automatica, p_por)
  returning id into v_id;

  for i in
    select x.id, x.lobby_id, x.situacao, l.host_id
    from inscricao x join lobby l on l.id = x.lobby_id
    where x.piloto_id = p_piloto and x.situacao in ('grid', 'fila')
      and l.tipo = 'competitiva' and l.estado = 'agendado' and l.horario_largada > now()
  loop
    if i.host_id = p_piloto then
      -- Host: o lobby continua; ele organiza, mas não pontua.
      update inscricao set nao_pontua = true where id = i.id;
    else
      update inscricao set situacao = 'saiu', saiu_em = now(), gera_dns = false,
                           presenca_confirmada_em = null, confirmado_por = null
      where id = i.id;
      if i.situacao = 'grid' then
        perform promover_fila(i.lobby_id);
      end if;
    end if;
  end loop;

  insert into notificacao (usuario_id, tipo, texto, url)
  values (p_piloto, 'suspensao',
          format('Você está suspenso de competitivas até %s. Motivo: %s. Amistosas e paddock continuam liberados; nas competitivas em que você é host, o lobby continua, mas você não pontua. Discorda? Peça recurso em até %s dias pelo e-mail ignitionracing769@gmail.com.',
                 data_brasilia(v_fim), p_motivo, param('recurso_prazo_dias')::integer),
          '/piloto/' || p_piloto);
  return v_id;
end
$$;

-- Comissário (e administrador) suspende direto, com motivo.
create function suspender_piloto(p_piloto uuid, p_dias integer, p_motivo text) returns uuid
language plpgsql security definer set search_path = public as $$
declare
  v_motivo text := nullif(regexp_replace(trim(coalesce(p_motivo, '')), '\s+', ' ', 'g'), '');
begin
  if not eh_supervisor() then
    raise exception 'Só um comissário pode suspender.';
  end if;
  if not incidente_liberado() then
    raise exception 'A suspensão ainda não está liberada.';
  end if;
  if p_piloto = usuario_atual() then
    raise exception 'Você não pode suspender a si mesmo.';
  end if;
  if exists (select 1 from piloto where id = p_piloto and papel = 'administrador') then
    raise exception 'O administrador não pode ser suspenso.';
  end if;
  if p_dias is null or p_dias < 1 or p_dias > param('suspensao_dias_max') then
    raise exception 'Suspensão de 1 a % dias.', param('suspensao_dias_max')::integer;
  end if;
  if v_motivo is null then
    raise exception 'Escreva o motivo da suspensão.';
  end if;
  if char_length(v_motivo) > param('incidente_texto_max') then
    raise exception 'O motivo pode ter no máximo % caracteres.', param('incidente_texto_max');
  end if;
  return aplicar_suspensao(p_piloto, p_dias, v_motivo, false, usuario_atual());
end
$$;

-- Administrador cancela (recurso). Nos lobbies que ainda não largaram, o host volta a pontuar,
-- se não houver outra suspensão em vigor. Quem saiu do grid não volta sozinho.
create function cancelar_suspensao(p_suspensao uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  s suspensao;
begin
  if not eh_administrador() then
    raise exception 'Só o administrador cancela uma suspensão.';
  end if;
  select * into s from suspensao where id = p_suspensao for update;
  if not found or s.cancelada_em is not null then
    raise exception 'Suspensão não encontrada.';
  end if;
  update suspensao set cancelada_em = now(), cancelada_por = usuario_atual() where id = s.id;
  if suspenso_ate(s.piloto_id) is null then
    update inscricao x set nao_pontua = false
    from lobby l
    where l.id = x.lobby_id and x.piloto_id = s.piloto_id and x.nao_pontua
      and l.host_id = s.piloto_id and l.estado = 'agendado' and l.horario_largada > now();
  end if;
  insert into notificacao (usuario_id, tipo, texto, url)
  values (s.piloto_id, 'suspensao', 'Sua suspensão de competitivas foi cancelada pelo administrador.', '/piloto/' || s.piloto_id);
end
$$;

-- Acúmulo: o N-ésimo procedente na janela (desde a última suspensão) suspende.
create function suspender_por_acumulo() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  v_ultima timestamptz;
  v_n      integer;
begin
  if new.estado not in ('advertencia', 'penalidade', 'dsq') or old.estado <> 'aberto' then
    return new;
  end if;
  -- Recomeça do zero depois da última suspensão: só os decididos depois do início dela.
  select max(inicio) into v_ultima from suspensao where piloto_id = new.apontado_id and cancelada_em is null;
  select count(*) into v_n from incidente
  where apontado_id = new.apontado_id and estado in ('advertencia', 'penalidade', 'dsq')
    and decidido_em >= now() - param('conduta_janela_dias') * interval '1 day'
    and (v_ultima is null or decidido_em > v_ultima);
  if v_n >= param('conduta_advertencias_suspensao')
     and not exists (select 1 from piloto where id = new.apontado_id and papel = 'administrador') then
    perform aplicar_suspensao(new.apontado_id, param('conduta_suspensao_dias')::integer,
      format('%s incidentes procedentes em %s dias', v_n, param('conduta_janela_dias')::integer), true, null);
  end if;
  return new;
end
$$;

create trigger suspender_por_acumulo
  after update of estado on incidente
  for each row execute function suspender_por_acumulo();

-- ---------------------------------------------------------------------------
-- Bloqueios: suspenso não entra nem cria competitiva
-- ---------------------------------------------------------------------------

create function barrar_suspenso_lobby() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  v_fim timestamptz;
begin
  if new.tipo = 'competitiva' then
    v_fim := suspenso_ate(new.host_id);
    if v_fim is not null then
      raise exception 'Você está suspenso de competitivas até %. Amistosas e paddock continuam liberados.', data_brasilia(v_fim);
    end if;
  end if;
  return new;
end
$$;

create trigger barrar_suspenso_lobby
  before insert on lobby
  for each row execute function barrar_suspenso_lobby();

create function barrar_suspenso_inscricao() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  v_fim timestamptz;
begin
  if new.situacao not in ('grid', 'fila') or (tg_op = 'UPDATE' and old.situacao in ('grid', 'fila')) then
    return new;
  end if;
  if exists (select 1 from lobby where id = new.lobby_id and tipo = 'competitiva') then
    v_fim := suspenso_ate(new.piloto_id);
    if v_fim is not null then
      raise exception 'Você está suspenso de competitivas até %. Amistosas e paddock continuam liberados.', data_brasilia(v_fim);
    end if;
  end if;
  return new;
end
$$;

create trigger barrar_suspenso_inscricao
  before insert or update of situacao on inscricao
  for each row execute function barrar_suspenso_inscricao();

-- ---------------------------------------------------------------------------
-- Ficha de conduta (seção 26.10) com a suspensão em vigor (para o dono e os comissários)
-- ---------------------------------------------------------------------------

create or replace function ficha_conduta(p_piloto uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_desde    timestamptz := now() - param('conduta_janela_dias') * interval '1 day';
  v_corridas integer;
  v_culpa    integer;
  v_indice   numeric;
  v_faixa    text;
  s          suspensao;
begin
  if not incidente_liberado() then
    return null;
  end if;

  select count(distinct c.id) into v_corridas
  from resultado_corrida r
  join corrida c on c.id = r.corrida_id
  join lobby l on l.id = c.lobby_id
  where r.piloto_id = p_piloto and r.status in ('FIN', 'DNF', 'DSQ')
    and l.horario_largada >= v_desde
    and (c.tipo_final = 'competitiva' or exists (select 1 from campeonato_lobby cl where cl.lobby_id = l.id));

  select count(*) into v_culpa
  from incidente k
  join lobby l on l.id = k.lobby_id
  where k.apontado_id = p_piloto and k.estado in ('advertencia', 'penalidade', 'dsq')
    and l.horario_largada >= v_desde;

  v_indice := case when v_corridas > 0 then round(100.0 * v_culpa / v_corridas, 1) end;
  v_faixa := case
    when v_corridas < param('conduta_min_corridas') then 'poucas'
    when v_culpa = 0 then 'limpo'
    when v_indice <= param('conduta_faixa_bom') then 'bom'
    when v_indice <= param('conduta_faixa_atencao') then 'atencao'
    else 'risco'
  end;

  if auth.uid() = p_piloto or eh_supervisor() then
    select * into s from suspensao
    where piloto_id = p_piloto and cancelada_em is null and inicio <= now() and fim > now()
    order by fim desc limit 1;
    return jsonb_build_object('completo', true, 'faixa', v_faixa, 'corridas', v_corridas, 'com_culpa', v_culpa,
                              'indice', v_indice, 'janela_dias', param('conduta_janela_dias'),
                              'min_corridas', param('conduta_min_corridas'), 'piloto_limpo', v_faixa = 'limpo',
                              'suspensao', case when s.id is null then null
                                                else jsonb_build_object('id', s.id, 'fim', s.fim, 'motivo', s.motivo,
                                                                        'automatica', s.automatica) end);
  end if;
  return jsonb_build_object('completo', false, 'piloto_limpo', v_faixa = 'limpo');
end
$$;

-- ---------------------------------------------------------------------------
-- Permissões, uma a uma
-- ---------------------------------------------------------------------------

revoke execute on function pular_quem_nao_pontua()                              from public, anon, authenticated;
revoke execute on function suspenso_ate(uuid)                                   from public, anon;
grant  execute on function suspenso_ate(uuid)                                   to authenticated;
revoke execute on function data_brasilia(timestamptz)                           from public, anon;
grant  execute on function data_brasilia(timestamptz)                           to authenticated;
revoke execute on function aplicar_suspensao(uuid, integer, text, boolean, uuid) from public, anon, authenticated;
revoke execute on function suspender_piloto(uuid, integer, text)                from public, anon;
grant  execute on function suspender_piloto(uuid, integer, text)                to authenticated;
revoke execute on function cancelar_suspensao(uuid)                             from public, anon;
grant  execute on function cancelar_suspensao(uuid)                             to authenticated;
revoke execute on function suspender_por_acumulo()                              from public, anon, authenticated;
revoke execute on function barrar_suspenso_lobby()                              from public, anon, authenticated;
revoke execute on function barrar_suspenso_inscricao()                          from public, anon, authenticated;
