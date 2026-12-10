-- Campeonato em dupla, etapa 2 (especificação, seção 38.17; pedido do Vitor em 10/11).
--
-- Escolha dos inscritos: convites entre os inscritos (um enviado e um recebido por vez, como a
-- seção 35.2), antes e depois do fechamento, até a 1ª etapa. Escolha do líder: o líder monta as
-- duplas depois do fechamento, até a 1ª etapa. Os dois modos: a dupla pode ser desfeita até lá;
-- com mais de um lobby, os lobbies são divididos de novo a cada dupla formada ou desfeita depois
-- do fechamento (quem muda de lobby é avisado); quando abre a confirmação de presença da 1ª etapa,
-- as duplas fecham e quem ainda está sem par vai para a reserva (campeonato_duplas_vigiar, no
-- campeonato_tick). Cancelar a inscrição desfaz a dupla e os convites.

alter table campeonato add column duplas_fechadas_em timestamptz;
comment on column campeonato.duplas_fechadas_em is
  'Campeonato em dupla (seção 38.17): quando as duplas fecharam (abertura da confirmação da 1ª etapa).';

create table campeonato_dupla_convite (
  campeonato_id uuid not null references campeonato (id) on delete cascade,
  de_id         uuid not null references piloto (id) on delete cascade,
  para_id       uuid not null references piloto (id) on delete cascade,
  criado_em     timestamptz not null default now(),
  primary key (campeonato_id, de_id),       -- um convite enviado por vez
  unique (campeonato_id, para_id),          -- um convite recebido por vez
  check (de_id <> para_id)
);

alter table campeonato_dupla_convite enable row level security;
-- Os convites pendentes são vistos por quem vê o campeonato (como os da corrida em dupla).
create policy campeonato_dupla_convite_ler on campeonato_dupla_convite for select to authenticated
  using (exists (select 1 from campeonato c where c.id = campeonato_id));
grant select on campeonato_dupla_convite to authenticated;

-- ---------------------------------------------------------------------------
-- Peças internas
-- ---------------------------------------------------------------------------

-- As duplas ainda podem mudar: campeonato em dupla pelo líder ou pelos inscritos, publicado, não
-- encerrado e antes de as duplas fecharem.
create function campeonato_duplas_abertas(c campeonato) returns boolean
language sql stable set search_path = public as $$
  select c.dupla in ('lider', 'inscritos') and c.publicado_em is not null
         and c.encerrado_em is null and c.duplas_fechadas_em is null
$$;

-- Os grids das etapas que não começaram de acordo com o lobby de cada inscrito (o mesmo que o
-- fechamento faz, campeonato_fechar_inscricoes de 20261110040000).
create function campeonato_grids_sincronizar(p_campeonato uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  c campeonato;
  r record;
begin
  select * into c from campeonato where id = p_campeonato;
  if not found or c.inscricoes_fechadas_em is null then
    return;
  end if;

  update inscricao i set situacao = 'saiu', saiu_em = now(), gera_dns = false,
         presenca_confirmada_em = null, confirmado_por = null
  from campeonato_lobby cl
  join lobby l on l.id = cl.lobby_id
  join campeonato_inscricao ci on ci.campeonato_id = cl.campeonato_id
  where cl.campeonato_id = c.id and i.lobby_id = cl.lobby_id and ci.piloto_id = i.piloto_id
    and i.situacao in ('grid', 'fila') and l.estado = 'agendado' and l.horario_largada > now()
    and l.host_id <> i.piloto_id
    and (ci.reserva or ci.numero is distinct from cl.numero);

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
      null;
    end;
  end loop;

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
end
$$;

-- Depois do fechamento, com mais de um lobby: divide de novo (a mesma regra do fechamento nos
-- modos do líder e dos inscritos: a dupla vai junta, por PI pela média, por inscrição pela mais
-- antiga; campeonato_duplas_formar de 20261110040000), acerta os grids e avisa quem mudou.
create function campeonato_duplas_redividir(p_campeonato uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  c      campeonato;
  v_n    integer;
  v_g    integer;
  v_ant  jsonb;
begin
  select * into c from campeonato where id = p_campeonato;
  if not found or c.separacao is null or c.inscricoes_fechadas_em is null then
    return;
  end if;
  select count(*) into v_n from campeonato_inscricao where campeonato_id = c.id and not reserva;
  if v_n = 0 then
    return;
  end if;
  select jsonb_object_agg(piloto_id::text, numero) into v_ant
  from campeonato_inscricao where campeonato_id = c.id and not reserva;

  v_g := ceil(c.pilotos / 16.0)::integer;
  if c.separacao = 'inscricao' then
    -- Só os lobbies que já têm piloto (os vazios foram cancelados no fechamento).
    v_g := greatest(1, least(v_g, (select count(distinct numero) from campeonato_inscricao
                                   where campeonato_id = c.id and not reserva)::integer));
  end if;

  update campeonato_inscricao ci set numero = o.grupo
  from (select u.unidade,
               least(v_g, floor((coalesce(sum(u.tam) over (order by u.forte desc, u.media desc, u.inscrito, u.unidade
                                                           rows between unbounded preceding and 1 preceding), 0)
                                + u.tam / 2.0) * v_g / v_n)::integer + 1) as grupo
        from (select coalesce(ci2.dupla::text, ci2.piloto_id::text) as unidade, count(*) as tam,
                     case when c.separacao = 'pi' then bool_and(p.corridas_competitivas > 0) end as forte,
                     case when c.separacao = 'pi' then avg(coalesce(ci2.pi_na_divisao, p.pi)) end as media,
                     min(ci2.inscrito_em) as inscrito
              from campeonato_inscricao ci2 join piloto p on p.id = ci2.piloto_id
              where ci2.campeonato_id = c.id and not ci2.reserva
              group by 1) u) o
  where ci.campeonato_id = c.id and not ci.reserva
    and coalesce(ci.dupla::text, ci.piloto_id::text) = o.unidade;

  perform campeonato_grids_sincronizar(c.id);

  insert into notificacao (usuario_id, tipo, paddock_id, texto)
  select ci.piloto_id, 'campeonato', c.paddock_id,
         format('🏆 "%s": com as duplas, você agora corre no %s%s.', c.nome,
                case when c.separacao = 'pi' then 'lobby ' else '' end,
                campeonato_nome_lobby(c.separacao, ci.numero))
  from campeonato_inscricao ci
  where ci.campeonato_id = c.id and not ci.reserva
    and (v_ant ->> ci.piloto_id::text)::integer is distinct from ci.numero;
end
$$;

-- Forma a dupla (confere os dois), apaga os convites deles e avisa.
create function campeonato_dupla_juntar(p_campeonato uuid, p_a uuid, p_b uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  c       campeonato;
  v_dupla integer;
begin
  select * into c from campeonato where id = p_campeonato for update;
  if p_a = p_b then
    raise exception 'Escolha dois pilotos diferentes.';
  end if;
  if (select count(*) from campeonato_inscricao
      where campeonato_id = c.id and piloto_id in (p_a, p_b) and not reserva) <> 2 then
    raise exception 'Os dois precisam estar inscritos no campeonato, fora da reserva.';
  end if;
  if exists (select 1 from campeonato_inscricao
             where campeonato_id = c.id and piloto_id in (p_a, p_b) and dupla is not null) then
    raise exception 'Um dos dois já tem dupla.';
  end if;
  select coalesce(max(dupla), 0) + 1 into v_dupla from campeonato_inscricao where campeonato_id = c.id;
  update campeonato_inscricao set dupla = v_dupla where campeonato_id = c.id and piloto_id in (p_a, p_b);
  delete from campeonato_dupla_convite
  where campeonato_id = c.id and (de_id in (p_a, p_b) or para_id in (p_a, p_b));

  insert into notificacao (usuario_id, tipo, paddock_id, texto)
  select x.eu, 'campeonato', c.paddock_id,
         format('🏆 "%s": sua dupla é %s.', c.nome, (select psn_id from piloto where id = x.outro))
  from (values (p_a, p_b), (p_b, p_a)) x(eu, outro);

  perform campeonato_duplas_redividir(c.id);
end
$$;

-- Desfaz a dupla de um piloto (os dois ficam sem par) e avisa.
create function campeonato_dupla_separar(p_campeonato uuid, p_piloto uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  c       campeonato;
  v_dupla smallint;
begin
  select * into c from campeonato where id = p_campeonato for update;
  select dupla into v_dupla from campeonato_inscricao where campeonato_id = c.id and piloto_id = p_piloto;
  if v_dupla is null then
    raise exception 'Este piloto não tem dupla.';
  end if;
  insert into notificacao (usuario_id, tipo, paddock_id, texto)
  select piloto_id, 'campeonato', c.paddock_id,
         format('🏆 "%s": a sua dupla foi desfeita. Você está sem par.', c.nome)
  from campeonato_inscricao where campeonato_id = c.id and dupla = v_dupla and piloto_id <> usuario_atual();
  update campeonato_inscricao set dupla = null where campeonato_id = c.id and dupla = v_dupla;
  perform campeonato_duplas_redividir(c.id);
end
$$;

-- ---------------------------------------------------------------------------
-- Escolha dos inscritos: convites
-- ---------------------------------------------------------------------------

create function convidar_dupla_campeonato(p_campeonato uuid, p_para uuid) returns text
language plpgsql security definer set search_path = public as $$
declare
  v_eu uuid := usuario_atual();
  c    campeonato;
begin
  select * into c from campeonato where id = p_campeonato for update;
  if not found or c.dupla is distinct from 'inscritos' then
    raise exception 'Neste campeonato os inscritos não escolhem a dupla.';
  end if;
  if not campeonato_duplas_abertas(c) then
    raise exception 'As duplas deste campeonato já fecharam.';
  end if;
  if p_para is null or p_para = v_eu then
    raise exception 'Escolha outro piloto para a sua dupla.';
  end if;
  if not exists (select 1 from campeonato_inscricao where campeonato_id = c.id and piloto_id = v_eu
                   and not reserva and dupla is null) then
    raise exception 'Só quem está inscrito, fora da reserva e sem dupla convida.';
  end if;
  if not exists (select 1 from campeonato_inscricao where campeonato_id = c.id and piloto_id = p_para
                   and not reserva and dupla is null) then
    raise exception 'Este piloto não está disponível: precisa estar inscrito, fora da reserva e sem dupla.';
  end if;

  -- Os dois se convidaram: a dupla se forma na hora.
  if exists (select 1 from campeonato_dupla_convite where campeonato_id = c.id and de_id = p_para and para_id = v_eu) then
    perform campeonato_dupla_juntar(c.id, v_eu, p_para);
    return 'dupla';
  end if;
  if exists (select 1 from campeonato_dupla_convite where campeonato_id = c.id and para_id = p_para and de_id <> v_eu) then
    raise exception 'Este piloto já tem um convite esperando resposta.';
  end if;

  delete from campeonato_dupla_convite where campeonato_id = c.id and de_id = v_eu;
  insert into campeonato_dupla_convite (campeonato_id, de_id, para_id) values (c.id, v_eu, p_para);
  insert into notificacao (usuario_id, tipo, paddock_id, texto)
  values (p_para, 'campeonato', c.paddock_id,
          format('🏆 "%s": %s convidou você para a dupla. Responda na página do campeonato.', c.nome,
                 (select psn_id from piloto where id = v_eu)));
  return 'convite';
end
$$;

create function cancelar_convite_dupla_campeonato(p_campeonato uuid) returns void
language sql security definer set search_path = public as $$
  delete from campeonato_dupla_convite where campeonato_id = p_campeonato and de_id = usuario_atual()
$$;

create function responder_convite_dupla_campeonato(p_campeonato uuid, p_de uuid, p_aceitar boolean) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_eu uuid := usuario_atual();
  c    campeonato;
begin
  select * into c from campeonato where id = p_campeonato for update;
  if not exists (select 1 from campeonato_dupla_convite where campeonato_id = p_campeonato
                   and de_id = p_de and para_id = v_eu) then
    raise exception 'Convite não encontrado: talvez já tenha sido cancelado.';
  end if;
  if coalesce(p_aceitar, false) then
    if not campeonato_duplas_abertas(c) then
      raise exception 'As duplas deste campeonato já fecharam.';
    end if;
    perform campeonato_dupla_juntar(c.id, p_de, v_eu);
  else
    delete from campeonato_dupla_convite where campeonato_id = c.id and de_id = p_de;
    insert into notificacao (usuario_id, tipo, paddock_id, texto)
    values (p_de, 'campeonato', c.paddock_id,
            format('🏆 "%s": %s recusou o convite para a dupla.', c.nome, (select psn_id from piloto where id = v_eu)));
  end if;
end
$$;

-- ---------------------------------------------------------------------------
-- Escolha do líder: monta depois do fechamento. Desfazer: o líder (e o administrador) em qualquer
-- dupla; no modo dos inscritos, também um dos dois.
-- ---------------------------------------------------------------------------

create function montar_dupla_campeonato(p_campeonato uuid, p_a uuid, p_b uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  c campeonato;
begin
  select * into c from campeonato where id = p_campeonato for update;
  if not found then
    raise exception 'Campeonato não encontrado.';
  end if;
  if not eh_administrador()
     and not exists (select 1 from paddock where id = c.paddock_id and lider_id = usuario_atual()) then
    raise exception 'Só o líder do paddock monta as duplas.';
  end if;
  if c.dupla is distinct from 'lider' then
    raise exception 'Neste campeonato o líder não monta as duplas.';
  end if;
  if c.inscricoes_fechadas_em is null then
    raise exception 'As duplas são montadas depois que as inscrições fecham.';
  end if;
  if not campeonato_duplas_abertas(c) then
    raise exception 'As duplas deste campeonato já fecharam.';
  end if;
  perform campeonato_dupla_juntar(c.id, p_a, p_b);
end
$$;

create function desfazer_dupla_campeonato(p_campeonato uuid, p_piloto uuid default null) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_eu    uuid := usuario_atual();
  v_alvo  uuid := coalesce(p_piloto, usuario_atual());
  c       campeonato;
  v_lider boolean;
begin
  select * into c from campeonato where id = p_campeonato for update;
  if not found then
    raise exception 'Campeonato não encontrado.';
  end if;
  if not campeonato_duplas_abertas(c) then
    raise exception 'As duplas deste campeonato já não mudam.';
  end if;
  v_lider := eh_administrador()
             or exists (select 1 from paddock where id = c.paddock_id and lider_id = v_eu);
  if not v_lider then
    if c.dupla <> 'inscritos' then
      raise exception 'Só o líder do paddock desfaz as duplas neste campeonato.';
    end if;
    if not exists (select 1 from campeonato_inscricao a join campeonato_inscricao b
                     on b.campeonato_id = a.campeonato_id and b.dupla = a.dupla
                   where a.campeonato_id = c.id and a.piloto_id = v_eu and b.piloto_id = v_alvo) then
      raise exception 'Você só desfaz a sua própria dupla.';
    end if;
  end if;
  perform campeonato_dupla_separar(c.id, v_alvo);
end
$$;

-- ---------------------------------------------------------------------------
-- Cancelar a inscrição (ou perdê-la ao sair do paddock): a dupla se desfaz e os convites somem.
-- ---------------------------------------------------------------------------

create function campeonato_inscricao_dupla_sair() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  c campeonato;
begin
  delete from campeonato_dupla_convite
  where campeonato_id = old.campeonato_id and (de_id = old.piloto_id or para_id = old.piloto_id);
  if old.dupla is not null then
    select * into c from campeonato where id = old.campeonato_id;
    insert into notificacao (usuario_id, tipo, paddock_id, texto)
    select ci.piloto_id, 'campeonato', c.paddock_id,
           format('🏆 "%s": %s saiu do campeonato e a sua dupla foi desfeita. Você está sem par.', c.nome,
                  (select psn_id from piloto where id = old.piloto_id))
    from campeonato_inscricao ci
    where ci.campeonato_id = old.campeonato_id and ci.dupla = old.dupla and ci.piloto_id <> old.piloto_id;
    update campeonato_inscricao set dupla = null
    where campeonato_id = old.campeonato_id and dupla = old.dupla;
  end if;
  return old;
end
$$;

create trigger campeonato_inscricao_dupla_sair after delete on campeonato_inscricao
  for each row execute function campeonato_inscricao_dupla_sair();

-- ---------------------------------------------------------------------------
-- As duplas fecham quando abre a confirmação de presença da 1ª etapa: quem está sem par vai para
-- a reserva e sai dos grids.
-- ---------------------------------------------------------------------------

create function campeonato_duplas_vigiar() returns void
language plpgsql security definer set search_path = public as $$
declare
  c campeonato;
begin
  for c in
    select * from campeonato k
    where k.dupla in ('lider', 'inscritos') and k.inscricoes_fechadas_em is not null
      and k.duplas_fechadas_em is null and k.encerrado_em is null
      and now() >= (select min(l.horario_largada) from campeonato_lobby cl join lobby l on l.id = cl.lobby_id
                    where cl.campeonato_id = k.id and l.estado <> 'cancelado')
                   - param('confirmacao_min_antes') * interval '1 minute'
    for update
  loop
    insert into notificacao (usuario_id, tipo, paddock_id, texto)
    select ci.piloto_id, 'campeonato', c.paddock_id,
           format('🏆 "%s": as duplas fecharam e você ficou sem par, por isso foi para a reserva.', c.nome)
    from campeonato_inscricao ci
    where ci.campeonato_id = c.id and not ci.reserva and ci.dupla is null;
    update campeonato_inscricao set reserva = true, numero = null
    where campeonato_id = c.id and not reserva and dupla is null;
    delete from campeonato_dupla_convite where campeonato_id = c.id;
    update campeonato set duplas_fechadas_em = now() where id = c.id;
    perform campeonato_grids_sincronizar(c.id);
  end loop;
end
$$;

-- O relógio do campeonato (20261009020000) mais as duplas.
create or replace function campeonato_tick() returns void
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

  -- Campeonato em dupla: as duplas fecham na abertura da confirmação da 1ª etapa
  perform campeonato_duplas_vigiar();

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

revoke execute on function campeonato_duplas_abertas(campeonato) from public, anon, authenticated;
revoke execute on function campeonato_grids_sincronizar(uuid) from public, anon, authenticated;
revoke execute on function campeonato_duplas_redividir(uuid) from public, anon, authenticated;
revoke execute on function campeonato_dupla_juntar(uuid, uuid, uuid) from public, anon, authenticated;
revoke execute on function campeonato_dupla_separar(uuid, uuid) from public, anon, authenticated;
revoke execute on function campeonato_inscricao_dupla_sair() from public, anon, authenticated;
revoke execute on function campeonato_duplas_vigiar() from public, anon, authenticated;
revoke execute on function campeonato_tick() from public, anon, authenticated;
revoke execute on function convidar_dupla_campeonato(uuid, uuid) from public, anon;
grant  execute on function convidar_dupla_campeonato(uuid, uuid) to authenticated;
revoke execute on function cancelar_convite_dupla_campeonato(uuid) from public, anon;
grant  execute on function cancelar_convite_dupla_campeonato(uuid) to authenticated;
revoke execute on function responder_convite_dupla_campeonato(uuid, uuid, boolean) from public, anon;
grant  execute on function responder_convite_dupla_campeonato(uuid, uuid, boolean) to authenticated;
revoke execute on function montar_dupla_campeonato(uuid, uuid, uuid) from public, anon;
grant  execute on function montar_dupla_campeonato(uuid, uuid, uuid) to authenticated;
revoke execute on function desfazer_dupla_campeonato(uuid, uuid) from public, anon;
grant  execute on function desfazer_dupla_campeonato(uuid, uuid) to authenticated;
