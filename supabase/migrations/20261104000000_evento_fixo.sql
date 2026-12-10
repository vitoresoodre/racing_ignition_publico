-- Racing Ignition — evento fixo com rodada por turno (04/11; seção 42.7, pedido do Vitor)
--
-- "Criar um evento e manter ele lá [Coruja, Endurance, F1] e poder incluir corridas desse evento
-- ao longo do round que estiver ativo", em vez de criar um evento novo a cada vez.
-- Decisões do Vitor (04/11): a rodada é o turno de 30 dias; só o campeão da rodada ganha a
-- insígnia; os eventos que já existem ficam como estão; a faixa de campeão fica no perfil
-- (carta) até o fim do turno seguinte.
--
-- * evento_serie: o evento fixo (nome e multiplicador), criado pelo administrador.
-- * Rodada = uma linha de evento por turno (evento.serie_id, evento.turno_numero), com o nome
--   "Coruja · Turno 2". Tudo do evento vale nela: multiplicador, página, classificação, insígnia.
-- * O administrador inclui competitivas no evento fixo; cada uma vai para a rodada do turno da
--   largada (o turno aberto ou o próximo; mais longe, não). Adiada para outro turno antes de
--   largar, muda de rodada sozinha.
-- * A rodada fecha sozinha: depois do fechamento do turno, quando todas as corridas dela têm o PI
--   processado (turno_tick → evento_serie_encerrar_pendentes), a insígnia vai para quem somou
--   mais (empate: todos). Sem ninguém com pontos, encerra sem insígnia. "Refazer a conta" continua.
-- * Faixa da carta (seção 48.5): o campeão da rodada do Turno N fica com a faixa até o Turno N+1
--   fechar. As outras conquistas continuam com lideres_cartao_dias.
-- * A Semana da F1 fica como está aqui; vira a rodada do Turno 1 do evento fixo "Fórmula 1" na
--   revisão do fechamento do Turno 1, com o Vitor (SQL em docs/progresso.md).

-- ---------------------------------------------------------------------------
-- 1. Tabelas
-- ---------------------------------------------------------------------------

create table evento_serie (
  id            uuid primary key default gen_random_uuid(),
  -- Cabe " · Turno NN" no nome da rodada (evento.nome tem até 60).
  nome          text not null check (char_length(nome) between 3 and 48),
  multiplicador numeric(4,2) not null check (multiplicador > 1),
  criado_por    uuid references piloto (id) on delete set null,
  criado_em     timestamptz not null default now()
);

alter table evento_serie enable row level security;
create policy leitura on evento_serie for select to authenticated using (true);
grant select on evento_serie to authenticated, service_role;

alter table evento
  add column serie_id     uuid references evento_serie (id) on delete restrict,
  add column turno_numero integer,
  add constraint evento_serie_turno_check check ((serie_id is null) = (turno_numero is null));
create unique index evento_serie_rodada on evento (serie_id, turno_numero) where serie_id is not null;

-- ---------------------------------------------------------------------------
-- 2. Rodada de cada lobby
-- ---------------------------------------------------------------------------

-- Turno da largada: o aberto ou o seguinte; mais longe, null.
create function evento_serie_turno_de(p_largada timestamptz) returns integer
language plpgsql stable security definer set search_path = public as $$
declare
  t      turno;
  v_dias interval := param('turno_dias') * interval '1 day';
begin
  select * into t from turno where fechado_em is null order by numero limit 1;
  if not found then
    select * into t from turno order by numero desc limit 1;
    if not found then
      return null;
    end if;
    t.numero := t.numero + 1;
    t.fim := t.fim + v_dias;
  end if;
  if p_largada <= t.fim then
    return t.numero;
  elsif p_largada <= t.fim + v_dias then
    return t.numero + 1;
  end if;
  return null;
end $$;

-- A rodada do evento fixo naquele turno (cria se ainda não existe).
create function evento_serie_rodada(p_serie uuid, p_turno integer) returns uuid
language plpgsql security definer set search_path = public as $$
declare
  s evento_serie;
  v uuid;
begin
  select id into v from evento where serie_id = p_serie and turno_numero = p_turno;
  if v is not null then
    return v;
  end if;
  select * into s from evento_serie where id = p_serie;
  insert into evento (nome, multiplicador, criado_por, serie_id, turno_numero)
  values (s.nome || ' · Turno ' || p_turno, s.multiplicador, s.criado_por, p_serie, p_turno)
  returning id into v;
  return v;
end $$;

-- "2×", "1,5×" (como no salvar_evento).
create function evento_texto_mult(p numeric) returns text
language sql immutable set search_path = public as $$
  select replace(trim(trailing '.' from trim(trailing '0' from p::text)), '.', ',') || '×'
$$;

-- Cria (p_serie null) ou altera o evento fixo. p_lobbies é a lista completa das corridas das
-- rodadas abertas que ainda não começaram; as que já começaram ficam sempre.
create function salvar_evento_serie(p_serie uuid, p_nome text, p_multiplicador numeric, p_lobbies uuid[])
returns uuid
language plpgsql security definer set search_path = public as $$
declare
  v_nome  text := btrim(regexp_replace(coalesce(p_nome, ''), '\s+', ' ', 'g'));
  v_mult  numeric := round(p_multiplicador, 2);
  v_lista uuid[] := coalesce(p_lobbies, '{}');
  v_serie uuid := p_serie;
  l       lobby;
  r       record;
  v_id    uuid;
  v_turno integer;
  v_rod   uuid;
begin
  if not eh_administrador() then
    raise exception 'Só o administrador cria e altera eventos.';
  end if;
  if char_length(v_nome) not between 3 and 48 then
    raise exception 'O nome do evento fixo precisa ter de 3 a 48 caracteres.';
  end if;
  if v_mult is null or v_mult <= 1 or v_mult > param('evento_multiplicador_max') then
    raise exception 'Multiplicador: acima de 1 e até %.', param('evento_multiplicador_max');
  end if;

  if v_serie is null then
    insert into evento_serie (nome, multiplicador, criado_por) values (v_nome, v_mult, usuario_atual())
    returning id into v_serie;
  else
    perform 1 from evento_serie where id = v_serie for update;
    if not found then
      raise exception 'Evento não encontrado.';
    end if;
    update evento_serie set nome = v_nome, multiplicador = v_mult where id = v_serie;
    -- Rodadas abertas: o nome acompanha; o multiplicador só onde nenhuma corrida começou
    -- (a rodada já em andamento fica com o de antes).
    for r in select * from evento where serie_id = v_serie and encerrado_em is null loop
      update evento set nome = v_nome || ' · Turno ' || r.turno_numero,
                        multiplicador = case when exists (
                            select 1 from evento_lobby el join lobby lo on lo.id = el.lobby_id
                            where el.evento_id = r.id and evento_lobby_travado(lo))
                          then multiplicador else v_mult end
      where id = r.id;
    end loop;
  end if;

  -- Saem os que não estão mais na lista e ainda não começaram.
  for r in
    select lo.id, lo.nome, lo.estado, e.nome as evento_nome
    from evento e join evento_lobby el on el.evento_id = e.id join lobby lo on lo.id = el.lobby_id
    where e.serie_id = v_serie and e.encerrado_em is null
      and not lo.id = any (v_lista) and not evento_lobby_travado(lo)
  loop
    delete from evento_lobby where lobby_id = r.id;
    if r.estado = 'agendado' then
      perform notificar_lobby(r.id, array['grid', 'fila']::situacao_inscricao[], 'lobby_alterado',
        format('"%s" saiu do evento "%s": os pontos voltam ao normal.', r.nome, r.evento_nome));
    end if;
  end loop;

  -- Entram os novos, na rodada do turno da largada.
  foreach v_id in array v_lista loop
    continue when exists (select 1 from evento_lobby el join evento e on e.id = el.evento_id
                          where el.lobby_id = v_id and e.serie_id = v_serie);
    select * into l from lobby where id = v_id for update;
    if not found then
      raise exception 'Lobby não encontrado.';
    end if;
    if l.tipo <> 'competitiva' then
      raise exception '"%" não é competitiva: só competitiva entra em evento.', l.nome;
    end if;
    if l.estado <> 'agendado' or now() >= l.horario_largada then
      raise exception '"%" já começou ou foi cancelado: não entra mais em evento.', l.nome;
    end if;
    if exists (select 1 from evento_lobby where lobby_id = v_id) then
      raise exception '"%" já está em outro evento.', l.nome;
    end if;
    v_turno := evento_serie_turno_de(l.horario_largada);
    if v_turno is null then
      raise exception '"%" é depois do próximo turno: inclua mais perto da data.', l.nome;
    end if;
    v_rod := evento_serie_rodada(v_serie, v_turno);
    insert into evento_lobby (lobby_id, evento_id) values (v_id, v_rod);
    perform notificar_lobby(v_id, array['grid', 'fila']::situacao_inscricao[], 'lobby_alterado',
      format('"%s" agora faz parte do evento "%s": os pontos da posição valem %s.', l.nome,
             (select nome from evento where id = v_rod),
             evento_texto_mult((select multiplicador from evento where id = v_rod))));
  end loop;

  return v_serie;
end $$;

-- Exclui o evento fixo enquanto nenhuma corrida dele começou.
create function excluir_evento_serie(p_serie uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  r record;
begin
  if not eh_administrador() then
    raise exception 'Só o administrador exclui eventos.';
  end if;
  perform 1 from evento_serie where id = p_serie for update;
  if not found then
    raise exception 'Evento não encontrado.';
  end if;
  if exists (select 1 from evento e join evento_lobby el on el.evento_id = e.id join lobby lo on lo.id = el.lobby_id
             where e.serie_id = p_serie and evento_lobby_travado(lo))
     or exists (select 1 from evento where serie_id = p_serie and encerrado_em is not null) then
    raise exception 'O evento já teve corrida: não dá mais para excluir.';
  end if;
  for r in select lo.id, lo.nome, e.nome as evento_nome
           from evento e join evento_lobby el on el.evento_id = e.id join lobby lo on lo.id = el.lobby_id
           where e.serie_id = p_serie and lo.estado = 'agendado' loop
    perform notificar_lobby(r.id, array['grid', 'fila']::situacao_inscricao[], 'lobby_alterado',
      format('O evento "%s" foi cancelado: em "%s" os pontos voltam ao normal.', r.evento_nome, r.nome));
  end loop;
  delete from evento where serie_id = p_serie;
  delete from evento_serie where id = p_serie;
end $$;

-- Adiado (ou trazido) para outro turno antes de largar: muda de rodada; para depois do próximo
-- turno, sai do evento.
create function evento_serie_reposicionar() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  e       evento;
  v_turno integer;
  v_rod   uuid;
begin
  if new.estado <> 'agendado' or now() >= new.horario_largada then
    return null;
  end if;
  select ev.* into e from evento_lobby el join evento ev on ev.id = el.evento_id
  where el.lobby_id = new.id and ev.serie_id is not null;
  if not found then
    return null;
  end if;
  v_turno := evento_serie_turno_de(new.horario_largada);
  if v_turno is not distinct from e.turno_numero then
    return null;
  end if;
  if v_turno is null then
    delete from evento_lobby where lobby_id = new.id;
    perform notificar_lobby(new.id, array['grid', 'fila']::situacao_inscricao[], 'lobby_alterado',
      format('"%s" saiu do evento "%s": a nova data é depois do próximo turno.', new.nome, e.nome));
  else
    v_rod := evento_serie_rodada(e.serie_id, v_turno);
    update evento_lobby set evento_id = v_rod where lobby_id = new.id;
  end if;
  return null;
end $$;

create trigger evento_serie_reposicionar after update of horario_largada on lobby
  for each row execute function evento_serie_reposicionar();

-- ---------------------------------------------------------------------------
-- 3. Encerrar: a entrega da insígnia separada da tela, para a rodada fechar sozinha
-- ---------------------------------------------------------------------------

-- Dá a insígnia a quem somou mais (empate: todos) e encerra. false (sem mudar nada) se ninguém
-- tem soma positiva. Quem chama confere que as corridas estão processadas.
create function evento_entregar_selo(p_evento uuid) returns boolean
language plpgsql security definer set search_path = public as $$
declare
  e     evento;
  v_max numeric;
  v     record;
begin
  select * into e from evento where id = p_evento for update;
  select max(pontos) into v_max from evento_classificacao(p_evento);
  if v_max is null or v_max <= 0 then
    return false;
  end if;
  -- Quem deixou de ser o primeiro (correção) perde a insígnia; quem passou a ser ganha e é avisado.
  delete from evento_selo s
  where s.evento_id = p_evento
    and s.piloto_id not in (select k.piloto_id from evento_classificacao(p_evento) k where k.pontos = v_max);
  for v in select k.piloto_id from evento_classificacao(p_evento) k where k.pontos = v_max loop
    if exists (select 1 from evento_selo where evento_id = p_evento and piloto_id = v.piloto_id) then
      update evento_selo set pontos = v_max where evento_id = p_evento and piloto_id = v.piloto_id;
    else
      insert into evento_selo (evento_id, piloto_id, pontos) values (p_evento, v.piloto_id, v_max);
      perform notificar(v.piloto_id, 'evento_selo', null,
        format('🏆 Você venceu o evento "%s" e ganhou a insígnia no seu perfil.', e.nome));
    end if;
  end loop;
  update evento set encerrado_em = coalesce(encerrado_em, now()) where id = p_evento;
  return true;
end $$;

create function evento_tem_pendente(p_evento uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from evento_lobby el join lobby lo on lo.id = el.lobby_id
                 left join corrida c on c.lobby_id = lo.id
                 where el.evento_id = p_evento and lo.estado <> 'cancelado'
                   and (c.id is null or c.pi_processado_em is null))
$$;

-- Igual a 20261012020000_insignias.sql, mais: a rodada do evento fixo só encerra depois do
-- fechamento do turno (antes disso fecha sozinha; depois, "Refazer a conta" continua).
create or replace function encerrar_evento(p_evento uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  e evento;
begin
  if not eh_administrador() then
    raise exception 'Só o administrador encerra eventos.';
  end if;
  select * into e from evento where id = p_evento for update;
  if not found then
    raise exception 'Evento não encontrado.';
  end if;
  if e.serie_id is not null and not exists (
       select 1 from turno where numero = e.turno_numero and fechado_em is not null) then
    raise exception 'A rodada fecha sozinha depois do fechamento do Turno %.', e.turno_numero;
  end if;
  if evento_tem_pendente(p_evento) then
    raise exception 'Ainda há corrida do evento sem resultado publicado (ou com o PI na fila).';
  end if;
  if not evento_entregar_selo(p_evento) then
    raise exception 'Nenhum piloto pontuou no evento: não há a quem dar a insígnia.';
  end if;
end $$;

-- Rodadas de turno fechado com todas as corridas processadas: entrega e encerra.
create function evento_serie_encerrar_pendentes() returns void
language plpgsql security definer set search_path = public as $$
declare
  e evento;
begin
  for e in
    select ev.* from evento ev
    join turno t on t.numero = ev.turno_numero and t.fechado_em is not null
    where ev.serie_id is not null and ev.encerrado_em is null
    order by ev.turno_numero, ev.criado_em
  loop
    continue when evento_tem_pendente(e.id);
    if not evento_entregar_selo(e.id) then
      update evento set encerrado_em = now() where id = e.id;
    end if;
  end loop;
end $$;

-- Igual a 20261011030000_lideres_turno.sql, mais o fechamento das rodadas dos eventos fixos.
create or replace function turno_tick() returns void
language plpgsql security definer set search_path = public as $$
begin
  if exists (select 1 from pi_evento where aplicado_em is null)
     and not exists (select 1 from corrida where pi_processado_em is null) then
    perform pi_aplicar_eventos_pendentes(null);
    perform pi_finalizar_reprocessamento();
  end if;
  perform turno_fechar();
  perform turno_premiar_pendentes();
  perform evento_serie_encerrar_pendentes();
  perform divisao_atualizar();
end
$$;

-- ---------------------------------------------------------------------------
-- 4. Faixa da carta: o campeão da rodada fica até o fim do turno seguinte
-- ---------------------------------------------------------------------------

-- Igual a 20261014020000_carta_faixa.sql, menos o prazo da rodada do evento fixo.
create or replace function carta_faixa(p_piloto uuid) returns jsonb
language sql stable security definer set search_path = public as $$
  with prazo as (
    select now() - make_interval(days => greatest(coalesce(param('lideres_cartao_dias'), 7), 0)::integer) as desde
  ),
  conquista as (
    select 'top1' as tipo, tl.divisao::text as divisao, tl.turno_numero as turno, null::text as nome,
           tl.criado_em as em, false as ate_turno_seguinte
    from turno_lider tl
    where tl.piloto_id = p_piloto and tl.tipo = 'top1'
    union all
    select 'progressao', null, tl.turno_numero, null, tl.criado_em, false
    from turno_lider tl
    where tl.piloto_id = p_piloto and tl.tipo = 'progressao'
    union all
    select 'evento', null, null, e.nome, s.ganho_em,
           e.serie_id is not null and not exists (
             select 1 from turno t where t.numero = e.turno_numero + 1 and t.fechado_em is not null)
    from evento_selo s
    join evento e on e.id = s.evento_id
    where s.piloto_id = p_piloto
    union all
    -- Campeão como no título (perfil_indicadores): 1º do seu grupo, com pontos e 2 etapas com resultado.
    select 'campeonato', null, null, c.nome, c.encerrado_em, false
    from campeonato c
    cross join lateral campeonato_classificacao_interna(c.id) k
    where c.encerrado_em is not null and c.encerrado_em > (select desde from prazo)
      and k.piloto_id = p_piloto and k.posicao = 1 and k.pontos > 0
      and (select count(distinct cl.etapa) from campeonato_lobby cl join lobby l on l.id = cl.lobby_id
           where cl.campeonato_id = c.id and l.estado = 'publicado') >= 2
  )
  select jsonb_build_object('tipo', tipo, 'divisao', divisao, 'turno', turno, 'nome', nome, 'em', em)
  from conquista
  where em > (select desde from prazo) or ate_turno_seguinte
  order by em desc
  limit 1
$$;

-- ---------------------------------------------------------------------------
-- 5. Permissões
-- ---------------------------------------------------------------------------

revoke execute on function evento_serie_turno_de(timestamptz)                    from public, anon, authenticated;
revoke execute on function evento_serie_rodada(uuid, integer)                    from public, anon, authenticated;
revoke execute on function evento_texto_mult(numeric)                            from public, anon, authenticated;
revoke execute on function salvar_evento_serie(uuid, text, numeric, uuid[])      from public, anon;
grant  execute on function salvar_evento_serie(uuid, text, numeric, uuid[])      to authenticated;
revoke execute on function excluir_evento_serie(uuid)                            from public, anon;
grant  execute on function excluir_evento_serie(uuid)                            to authenticated;
revoke execute on function evento_serie_reposicionar()                           from public, anon, authenticated;
revoke execute on function evento_entregar_selo(uuid)                            from public, anon, authenticated;
revoke execute on function evento_tem_pendente(uuid)                             from public, anon, authenticated;
revoke execute on function encerrar_evento(uuid)                                 from public, anon;
grant  execute on function encerrar_evento(uuid)                                 to authenticated;
revoke execute on function evento_serie_encerrar_pendentes()                     from public, anon, authenticated;
revoke execute on function carta_faixa(uuid)                                     from public, anon, authenticated;
