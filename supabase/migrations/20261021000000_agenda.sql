-- Racing Ignition — Agenda e trava de horário (21/10, pedido do Vitor; seção 59 da especificação)
--
-- Pilotos estavam entrando no grid de lobbies muito próximos e faltando a um deles.
-- Agora cada lobby tem uma duração estimada e o piloto não entra no grid de um lobby
-- cujo horário cruza com o de outro em que já está no grid.
--
-- 1. Parâmetros (modulo_agenda: 0 só administrador vê a tela e a trava não vale; 1 todos).
-- 2. pista_chave(): o nome digitado da pista vira a chave (igual a chaveDaPista, src/lib/pistas.ts).
-- 3. pista_volta_ref: volta de referência por pista (tabela fixa + mediana das melhores voltas
--    registradas), atualizada uma vez por dia.
-- 4. Duração estimada: qualificação (corrida_apos_min) + corrida (minutos + 1 volta, ou
--    voltas × volta de referência × ritmo de corrida) + margem.
-- 5. Trava no grid (gatilho em inscricao): vale para entrar, criar lobby, secundário e link;
--    etapa de campeonato fica de fora (o sistema põe o inscrito), mas conta como compromisso.
-- 6. Fila livre: ao entrar num grid, o piloto sai sozinho das filas que cruzam; a fila pula
--    quem tem conflito (promover_fila).
-- 7. Adiar/editar não tira ninguém: quem passa a ter conflito recebe um aviso.
-- 8. Competitiva exige a duração (voltas ou minutos) e o início da corrida.
-- 9. Consultas do site: meus_compromissos() e lobbies_fim_estimado().

-- ---------------------------------------------------------------------------
-- 1. Parâmetros
-- ---------------------------------------------------------------------------

insert into parametros (chave, valor, descricao) values
  ('modulo_agenda', 0, 'Agenda e trava de horário: 0 só administrador (trava desligada), 1 todos (seção 59)'),
  ('agenda_qualificacao_padrao_min', 15, 'Agenda: minutos de qualificação quando o lobby não informa o início da corrida'),
  ('agenda_corrida_padrao_min', 45, 'Agenda: minutos de corrida quando o lobby não informa a duração'),
  ('agenda_margem_min', 10, 'Agenda: minutos somados ao fim estimado de cada lobby'),
  ('agenda_ritmo_corrida_pct', 8, 'Agenda: % somado à volta de referência (ritmo de corrida mais lento que a melhor volta)'),
  ('agenda_amostras_min', 10, 'Agenda: voltas registradas na pista para usar a mediana no lugar da tabela fixa'),
  ('agenda_volta_padrao_s', 120, 'Agenda: segundos por volta em pista não reconhecida');

-- ---------------------------------------------------------------------------
-- 2. Chave da pista (mesma ordem de chaveDaPista em src/lib/pistas.ts: mudou lá, muda aqui)
-- ---------------------------------------------------------------------------

create function pista_chave(p_pista text) returns text
language plpgsql immutable set search_path = public as $$
declare
  n  text := lower(translate(coalesce(p_pista, ''),
               'áàâãäéèêëíìîïóòôõöúùûüçñÁÀÂÃÄÉÈÊËÍÌÎÏÓÒÔÕÖÚÙÛÜÇÑ',
               'aaaaaeeeeiiiiooooouuuucnAAAAAEEEEIIIIOOOOOUUUUCN'));
  p  text[] := regexp_split_to_array(regexp_replace(n, '^[^a-z0-9]+|[^a-z0-9]+$', '', 'g'), '[^a-z0-9]+');
  j  text := regexp_replace(n, '[^a-z0-9]', '', 'g');
begin
  if 'interlagos' = any(p) or j like '%josecarlospace%' then return 'interlagos'; end if;
  if 'monza' = any(p) then return 'monza'; end if;
  if 'spa' = any(p) or j like '%francorchamps%' then return 'spa'; end if;
  if j like '%nurburgring%' or j like '%nordschleife%' then
    return case when j like '%nordschleife%' or j like '%24h%' then 'nordschleife' else 'nurburgring_gp' end;
  end if;
  if j like '%brandshatch%' then return 'brands_hatch'; end if;
  if j like '%catalunya%' or 'barcelona' = any(p) then return 'catalunya'; end if;
  if j like '%gillesvilleneuve%' or 'montreal' = any(p) then return 'gilles_villeneuve'; end if;
  if 'daytona' = any(p) then return 'daytona'; end if;
  if 'fuji' = any(p) then return 'fuji'; end if;
  if j like '%redbullring%' or 'spielberg' = any(p) then return 'red_bull_ring'; end if;
  if 'suzuka' = any(p) then return 'suzuka'; end if;
  if 'tsukuba' = any(p) then return 'tsukuba'; end if;
  if j like '%watkinsglen%' then return 'watkins_glen'; end if;
  if j like '%lagunaseca%' then return 'laguna_seca'; end if;
  if j like '%willowsprings%' then return 'willow_springs'; end if;
  if j like '%roadatlanta%' then return 'road_atlanta'; end if;
  if 'autopolis' = any(p) then return 'autopolis'; end if;
  if 'sarthe' = any(p) or j like '%lemans%' then return 'le_mans'; end if;
  if 'panorama' = any(p) or 'bathurst' = any(p) then return 'mount_panorama'; end if;
  if 'kyoto' = any(p) then return 'kyoto'; end if;
  if j like '%dragontrail%' then return 'dragon_trail'; end if;
  if j like '%deepforest%' then return 'deep_forest'; end if;
  if j like '%trialmountain%' then return 'trial_mountain'; end if;
  if j like '%bluemoon%' then return 'blue_moon'; end if;
  if 'yas' = any(p) or j like '%abudhabi%' then return 'yas_marina'; end if;
  if 'imola' = any(p) or j like '%enzoedinoferrari%' then return 'imola'; end if;
  if 'sardegna' = any(p) or 'sardenha' = any(p) then return 'sardegna'; end if;
  if j like '%saintecroix%' or j like '%stcroix%' then return 'sainte_croix'; end if;
  if j like '%grandvalley%' or j like '%granvalley%' then return 'grand_valley'; end if;
  if 'sugo' = any(p) then return 'sugo'; end if;
  return null;
end $$;

-- ---------------------------------------------------------------------------
-- 3. Volta de referência por pista
-- ---------------------------------------------------------------------------

-- volta_s: tempo típico de Gr.3 (tabela fixa, ajustável pelo banco).
-- mediana_s/amostras: das melhores voltas registradas nos resultados, refeita uma vez por dia.
create table pista_volta_ref (
  chave         text primary key,
  volta_s       numeric(6,1) not null check (volta_s > 0),
  mediana_s     numeric(6,1),
  amostras      integer not null default 0,
  atualizado_em timestamptz
);

alter table pista_volta_ref enable row level security;
-- Sem acesso direto do site: só as funções abaixo leem.

insert into pista_volta_ref (chave, volta_s) values
  ('interlagos', 100), ('monza', 108), ('spa', 138), ('nurburgring_gp', 118), ('nordschleife', 500),
  ('brands_hatch', 80), ('catalunya', 104), ('gilles_villeneuve', 97), ('daytona', 100), ('fuji', 100),
  ('red_bull_ring', 90), ('suzuka', 120), ('tsukuba', 62), ('watkins_glen', 108), ('laguna_seca', 86),
  ('willow_springs', 85), ('road_atlanta', 82), ('autopolis', 110), ('le_mans', 220), ('mount_panorama', 125),
  ('kyoto', 120), ('dragon_trail', 120), ('deep_forest', 90), ('trial_mountain', 110), ('blue_moon', 70),
  ('yas_marina', 115), ('imola', 102), ('sardegna', 100), ('sainte_croix', 125), ('grand_valley', 100),
  ('sugo', 82);

create function pista_ref_atualizar() returns void
language sql security definer set search_path = public as $$
  with m as (
    select pista_chave(l.pista) as chave,
           round((percentile_cont(0.5) within group (order by rc.melhor_volta_ms) / 1000.0)::numeric, 1) as mediana_s,
           count(*)::integer as amostras
    from resultado_corrida rc
    join corrida c on c.id = rc.corrida_id
    join lobby l on l.id = c.lobby_id
    where rc.melhor_volta_ms is not null
    group by 1
  )
  update pista_volta_ref r set
    mediana_s     = (select m.mediana_s from m where m.chave = r.chave),
    amostras      = coalesce((select m.amostras from m where m.chave = r.chave), 0),
    atualizado_em = now()
  where true
$$;

select pista_ref_atualizar();
select cron.schedule('racing-ignition-pista-ref', '20 7 * * *', 'select public.pista_ref_atualizar()');

-- ---------------------------------------------------------------------------
-- 4. Duração estimada
-- ---------------------------------------------------------------------------

-- Segundos por volta, já com o ritmo de corrida.
create function pista_volta_s(p_pista text) returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce(
           (select case when r.amostras >= param('agenda_amostras_min') and r.mediana_s is not null
                        then r.mediana_s else r.volta_s end
            from pista_volta_ref r where r.chave = pista_chave(p_pista)),
           param('agenda_volta_padrao_s'))
         * (1 + param('agenda_ritmo_corrida_pct') / 100)
$$;

-- Minutos do início do lobby até o fim estimado.
create function lobby_duracao_min(p_pista text, p_cfg jsonb) returns numeric
language sql stable security definer set search_path = public as $$
  select coalesce((p_cfg ->> 'corrida_apos_min')::numeric, param('agenda_qualificacao_padrao_min'))
       + case
           when p_cfg ? 'minutos' then (p_cfg ->> 'minutos')::numeric + pista_volta_s(p_pista) / 60
           when p_cfg ? 'voltas'  then (p_cfg ->> 'voltas')::numeric * pista_volta_s(p_pista) / 60
           else param('agenda_corrida_padrao_min')
         end
       + param('agenda_margem_min')
$$;

create function lobby_fim_estimado(p_inicio timestamptz, p_pista text, p_cfg jsonb) returns timestamptz
language sql stable security definer set search_path = public as $$
  select p_inicio + round(lobby_duracao_min(p_pista, p_cfg)) * interval '1 minute'
$$;

-- ---------------------------------------------------------------------------
-- 5. Trava no grid
-- ---------------------------------------------------------------------------

-- A trava vale para este piloto? (módulo ligado; o administrador fica de fora)
create function agenda_vale(p_piloto uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce(param('modulo_agenda'), 0) >= 1
     and not exists (select 1 from piloto where id = p_piloto and papel = 'administrador')
$$;

-- Primeiro lobby em que o piloto está no grid e cujo horário cruza com [p_inicio, p_fim).
create function agenda_conflito_janela(p_piloto uuid, p_inicio timestamptz, p_fim timestamptz, p_exceto uuid)
returns uuid
language sql stable security definer set search_path = public as $$
  select o.id
  from inscricao i
  join lobby o on o.id = i.lobby_id
  where i.piloto_id = p_piloto and i.situacao = 'grid'
    and o.id <> p_exceto and o.estado = 'agendado' and o.encerrado_em is null
    and o.horario_largada < p_fim
    and p_inicio < lobby_fim_estimado(o.horario_largada, o.pista, o.configuracoes)
  order by o.horario_largada
  limit 1
$$;

create function agenda_conflito(p_piloto uuid, p_lobby uuid) returns uuid
language sql stable security definer set search_path = public as $$
  select agenda_conflito_janela(p_piloto, l.horario_largada,
                                lobby_fim_estimado(l.horario_largada, l.pista, l.configuracoes), l.id)
  from lobby l where l.id = p_lobby
$$;

-- "Spa · 21:00 às ~21:58"
create function agenda_texto(p_lobby uuid) returns text
language sql stable security definer set search_path = public as $$
  select format('"%s", das %s às ~%s', l.nome,
    to_char(l.horario_largada at time zone 'America/Sao_Paulo', 'HH24:MI'),
    to_char(lobby_fim_estimado(l.horario_largada, l.pista, l.configuracoes) at time zone 'America/Sao_Paulo', 'HH24:MI'))
  from lobby l where l.id = p_lobby
$$;

create function agenda_barrar_grid() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  v_outro uuid;
begin
  if new.situacao = 'grid'
     and (tg_op = 'INSERT' or old.situacao is distinct from 'grid')
     and agenda_vale(new.piloto_id)
     and not exists (select 1 from campeonato_lobby where lobby_id = new.lobby_id) then
    v_outro := agenda_conflito(new.piloto_id, new.lobby_id);
    if v_outro is not null then
      raise exception 'Horário perto demais: você já está no grid de %. Saia de lá para entrar neste.',
        agenda_texto(v_outro);
    end if;
  end if;
  return new;
end $$;

create trigger inscricao_agenda_barrar before insert or update of situacao on inscricao
  for each row execute function agenda_barrar_grid();

-- ---------------------------------------------------------------------------
-- 6. Entrou num grid: sai das filas que cruzam
-- ---------------------------------------------------------------------------

create function agenda_sair_filas() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  l lobby;
  f record;
begin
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
        and o.horario_largada < lobby_fim_estimado(l.horario_largada, l.pista, l.configuracoes)
        and l.horario_largada < lobby_fim_estimado(o.horario_largada, o.pista, o.configuracoes)
    loop
      update inscricao set situacao = 'saiu', saiu_em = now() where id = f.id;
      perform notificar(new.piloto_id, 'agenda_saiu_fila', f.lobby_id,
        format('Você saiu da fila de "%s": entrou no grid de "%s", que tem horário perto.', f.nome, l.nome));
    end loop;
  end if;
  return null;
end $$;

create trigger inscricao_agenda_filas after insert or update of situacao on inscricao
  for each row execute function agenda_sair_filas();

-- A fila pula quem tem conflito (igual a 20261020020000_fila_entra_confirmado.sql, com o pulo).
create or replace function promover_fila(p_lobby uuid) returns integer
language plpgsql security definer set search_path = public as $$
declare
  l            lobby;
  i            inscricao;
  v_multi      boolean;
  v_limite     integer;
  v_promovidos integer := 0;
begin
  select * into l from lobby where id = p_lobby;
  if l.estado <> 'agendado' or now() >= l.horario_largada then
    return 0;
  end if;
  v_multi := lobby_eh_multiclasse(l.configuracoes);
  v_limite := case when v_multi then l.vagas / 2 else l.vagas end;

  for i in
    select * from inscricao
    where lobby_id = p_lobby and situacao = 'fila'
    order by entrou_fila_em
  loop
    -- Multiclasse: cada classe tem metade das vagas e a sua fila.
    if (select count(*) from inscricao g
        where g.lobby_id = p_lobby and g.situacao = 'grid' and (not v_multi or g.classe = i.classe)) >= v_limite then
      continue;
    end if;

    -- Agenda (seção 59): já está no grid de um lobby com horário perto; continua na fila.
    if agenda_vale(i.piloto_id)
       and not exists (select 1 from campeonato_lobby where lobby_id = p_lobby)
       and agenda_conflito(i.piloto_id, p_lobby) is not null then
      continue;
    end if;

    update inscricao set
      situacao = 'grid',
      entrou_grid_em = now(),
      isento_dns = now() > l.horario_largada - param('isencao_fila_min_antes') * interval '1 minute',
      presenca_confirmada_em = now(),
      confirmado_por = 'piloto'
    where id = i.id;

    perform notificar(i.piloto_id, 'entrou_no_grid', p_lobby,
      format('Abriu vaga: você entrou no grid de "%s", já com a presença confirmada.', l.nome));
    v_promovidos := v_promovidos + 1;
  end loop;

  return v_promovidos;
end $$;

-- ---------------------------------------------------------------------------
-- 7. Adiar/editar: quem passa a ter conflito recebe um aviso (ninguém sai)
-- ---------------------------------------------------------------------------

create function agenda_avisar_mudanca() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  v_fim_antes  timestamptz := lobby_fim_estimado(old.horario_largada, old.pista, old.configuracoes);
  v_fim_agora  timestamptz := lobby_fim_estimado(new.horario_largada, new.pista, new.configuracoes);
  r            record;
begin
  if new.estado <> 'agendado' or (new.horario_largada = old.horario_largada and v_fim_agora = v_fim_antes) then
    return null;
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
end $$;

create trigger lobby_agenda_avisar after update of horario_largada, configuracoes, pista on lobby
  for each row execute function agenda_avisar_mudanca();

-- ---------------------------------------------------------------------------
-- 8. Competitiva exige a duração e o início da corrida
-- ---------------------------------------------------------------------------

create function competitiva_exigir_duracao() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.tipo = 'competitiva' and coalesce(param('modulo_agenda'), 0) >= 1 and not eh_administrador()
     and (tg_op = 'INSERT' or old.configuracoes is distinct from new.configuracoes) then
    if not (new.configuracoes ? 'voltas' or new.configuracoes ? 'minutos') then
      raise exception 'Na competitiva, informe a duração da corrida (voltas ou minutos).';
    end if;
    if not new.configuracoes ? 'corrida_apos_min' then
      raise exception 'Na competitiva, informe o início da corrida (o tempo de qualificação).';
    end if;
  end if;
  return new;
end $$;

create trigger lobby_competitiva_duracao before insert or update of configuracoes, tipo on lobby
  for each row execute function competitiva_exigir_duracao();

-- ---------------------------------------------------------------------------
-- 9. Consultas do site
-- ---------------------------------------------------------------------------

-- Lobbies em que estou (grid ou fila) e que ainda não acabaram, com o fim estimado.
create function meus_compromissos()
returns table (lobby_id uuid, nome text, pista text, tipo tipo_corrida, horario_largada timestamptz,
               fim_estimado timestamptz, situacao situacao_inscricao)
language sql stable security definer set search_path = public as $$
  select l.id, l.nome, l.pista, l.tipo, l.horario_largada,
         lobby_fim_estimado(l.horario_largada, l.pista, l.configuracoes), i.situacao
  from inscricao i
  join lobby l on l.id = i.lobby_id
  where i.piloto_id = usuario_atual() and i.situacao in ('grid', 'fila')
    and l.estado = 'agendado' and l.encerrado_em is null
    and lobby_fim_estimado(l.horario_largada, l.pista, l.configuracoes) > now()
  order by l.horario_largada
$$;

-- Fim estimado de uma lista de lobbies (só horário; até 300 por vez).
create function lobbies_fim_estimado(p_ids uuid[])
returns table (lobby_id uuid, fim_estimado timestamptz)
language sql stable security definer set search_path = public as $$
  select l.id, lobby_fim_estimado(l.horario_largada, l.pista, l.configuracoes)
  from lobby l
  where l.id = any(p_ids[1:300])
$$;

-- Funções internas: nem o site nem o público chamam.
revoke execute on function pista_chave(text)                                    from public, anon, authenticated;
revoke execute on function pista_ref_atualizar()                                from public, anon, authenticated;
revoke execute on function pista_volta_s(text)                                  from public, anon, authenticated;
revoke execute on function lobby_duracao_min(text, jsonb)                       from public, anon, authenticated;
revoke execute on function lobby_fim_estimado(timestamptz, text, jsonb)         from public, anon, authenticated;
revoke execute on function agenda_vale(uuid)                                    from public, anon, authenticated;
revoke execute on function agenda_conflito_janela(uuid, timestamptz, timestamptz, uuid) from public, anon, authenticated;
revoke execute on function agenda_conflito(uuid, uuid)                          from public, anon, authenticated;
revoke execute on function agenda_texto(uuid)                                   from public, anon, authenticated;
revoke execute on function agenda_barrar_grid()                                 from public, anon, authenticated;
revoke execute on function agenda_sair_filas()                                  from public, anon, authenticated;
revoke execute on function agenda_avisar_mudanca()                              from public, anon, authenticated;
revoke execute on function competitiva_exigir_duracao()                         from public, anon, authenticated;

-- Consultas do site
revoke execute on function meus_compromissos()                                  from public, anon;
grant  execute on function meus_compromissos()                                  to authenticated;
revoke execute on function lobbies_fim_estimado(uuid[])                         from public, anon;
grant  execute on function lobbies_fim_estimado(uuid[])                         to authenticated;
