-- Racing Ignition — lobby exclusivo (22/10; seção 60, parte 4 de 5; 60.2 e itens 6 a 8 da 60.6)
--
-- 1. Lobby exclusivo: lobby privado que só o líder do paddock cria (e o administrador), marcado em
--    `configuracoes.exclusivo` = true. Qualquer modo, inclusive competitiva. Todos da plataforma o
--    veem (como os outros lobbies privados); só os apoiadores, os moderadores e o líder entram no
--    grid ou na fila (e o administrador). Não muda depois de criado. O lobby secundário de um
--    exclusivo também é exclusivo (quem cria é um apoiador da fila).
-- 2. Deixar de ser apoiador tira o piloto, na hora, dos lobbies exclusivos do paddock que ainda não
--    começaram (grid ou fila, sem penalidade); a vaga vai para a fila e ele é avisado. Lobby que já
--    começou não muda. Se ele era o host, o host passa ao líder (como na remoção do paddock).
-- 3. Link de apoio: `paddock.link_apoio` (só https://, até 300), do líder, no Personalizar; aparece
--    no botão "Para correr, torne-se apoiador" de quem não pode entrar.
-- 4. Os membros comuns salvos em `paddock_apoiador_inicial` (pedido do Vitor em 22/10) viram
--    apoiadores agora, sem aviso individual (o aviso a todos vem no fim, na parte 5).

-- ---------------------------------------------------------------------------
-- 1. Lobby exclusivo
-- ---------------------------------------------------------------------------

create function lobby_eh_exclusivo(p_cfg jsonb) returns boolean
language sql immutable set search_path = public as $$
  select coalesce(p_cfg ->> 'exclusivo', 'false') = 'true'
$$;

-- Pode correr no lobby exclusivo do paddock: líder, moderador ou apoiador (o administrador, sempre).
create function pode_correr_exclusivo(p_paddock uuid, p_piloto uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from piloto where id = p_piloto and papel = 'administrador')
      or exists (select 1 from paddock_membro
                 where paddock_id = p_paddock and piloto_id = p_piloto
                   and (papel in ('lider', 'moderador') or apoiador_em is not null))
$$;

-- Quem cria, onde e que não muda depois.
create function validar_lobby_exclusivo() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.configuracoes ? 'exclusivo' then
    if jsonb_typeof(new.configuracoes -> 'exclusivo') <> 'boolean' then
      raise exception 'Opção "Exclusivo" inválida.';
    end if;
    if not (new.configuracoes ->> 'exclusivo')::boolean then
      new.configuracoes := new.configuracoes - 'exclusivo';
    end if;
  end if;

  if tg_op = 'UPDATE' then
    -- Não muda depois de criado: vale o que estava.
    if lobby_eh_exclusivo(old.configuracoes) then
      new.configuracoes := new.configuracoes || '{"exclusivo": true}';
    else
      new.configuracoes := new.configuracoes - 'exclusivo';
    end if;
    return new;
  end if;

  if lobby_eh_exclusivo(new.configuracoes) then
    if new.paddock_id is null then
      raise exception 'Lobby exclusivo só existe dentro de um paddock.';
    end if;
    if new.secundario_de is null and not eh_administrador()
       and not exists (select 1 from paddock where id = new.paddock_id and lider_id = new.host_id) then
      raise exception 'Só o líder do paddock cria lobby exclusivo.';
    end if;
  end if;
  return new;
end
$$;

create trigger validar_lobby_exclusivo
  before insert or update of configuracoes on lobby
  for each row execute function validar_lobby_exclusivo();

-- Entrada no grid ou na fila: membro do paddock e, no exclusivo, apoiador (ou moderador e líder).
create or replace function exigir_membro_paddock() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  v_paddock uuid;
  v_cfg     jsonb;
  v_sigla   text;
begin
  if new.situacao in ('grid', 'fila') and (tg_op = 'INSERT' or old.situacao not in ('grid', 'fila')) then
    select paddock_id, configuracoes into v_paddock, v_cfg from lobby where id = new.lobby_id;
    if v_paddock is not null
       and not exists (select 1 from paddock_membro m join paddock p on p.id = m.paddock_id
                       where m.paddock_id = v_paddock and m.piloto_id = new.piloto_id and p.estado = 'ativo')
       and not exists (select 1 from piloto where id = new.piloto_id and papel = 'administrador') then
      select sigla into v_sigla from paddock where id = v_paddock;
      raise exception 'Só membros do paddock % entram neste lobby.', v_sigla;
    end if;
    if v_paddock is not null and lobby_eh_exclusivo(v_cfg) and not pode_correr_exclusivo(v_paddock, new.piloto_id) then
      select sigla into v_sigla from paddock where id = v_paddock;
      raise exception 'Lobby exclusivo para os pilotos apoiadores do paddock %.', v_sigla;
    end if;
  end if;
  return new;
end
$$;

-- ---------------------------------------------------------------------------
-- 2. Deixar de ser apoiador: sai dos exclusivos que não começaram
-- ---------------------------------------------------------------------------

create function paddock_tirar_dos_exclusivos(p_paddock uuid, p_piloto uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  l lobby;
  i inscricao;
begin
  if pode_correr_exclusivo(p_paddock, p_piloto) then
    return;  -- moderador ou líder continua podendo
  end if;
  for l in
    select * from lobby
    where paddock_id = p_paddock and estado = 'agendado' and now() < horario_largada
      and lobby_eh_exclusivo(configuracoes)
    order by horario_largada
    for update
  loop
    if l.host_id = p_piloto then
      perform paddock_passar_host_ao_lider(l.id);
    else
      select * into i from inscricao
      where lobby_id = l.id and piloto_id = p_piloto and situacao in ('grid', 'fila');
      if not found then
        continue;
      end if;
      update inscricao set situacao = 'removido', saiu_em = now(), presenca_confirmada_em = null, confirmado_por = null
      where id = i.id;
      if i.situacao = 'grid' then
        perform promover_fila(l.id);
      end if;
    end if;
    insert into notificacao (usuario_id, tipo, lobby_id, texto)
    values (p_piloto, 'lobby_removido', l.id,
            format('Você saiu de "%s": o lobby é exclusivo para os pilotos apoiadores do paddock.', l.nome));
  end loop;
end
$$;

-- Igual à da parte 3 (20261022020000_piloto_apoiador.sql), mais a saída dos exclusivos.
create or replace function definir_apoiador(p_paddock uuid, p_piloto uuid, p_apoiador boolean) returns void
language plpgsql security definer set search_path = public as $$
declare
  p       paddock := travar_paddock_ativo(p_paddock);
  m       paddock_membro;
  v_teto  integer;
begin
  perform exigir_modulo_paddock();
  if not pode_no_paddock(p_paddock, 'apoiador') then
    raise exception 'Só o líder e os moderadores com permissão marcam apoiadores.';
  end if;
  select * into m from paddock_membro where paddock_id = p_paddock and piloto_id = p_piloto for update;
  if not found then
    raise exception 'Este piloto não é membro do paddock.';
  end if;

  if p_apoiador then
    if m.apoiador_em is not null then
      return;
    end if;
    if m.papel <> 'membro' then
      raise exception 'Só membros comuns viram apoiadores: o líder e os moderadores já participam de tudo.';
    end if;
    v_teto := paddock_apoiadores_teto(p_paddock);
    if not eh_administrador() and v_teto is not null
       and (select count(*) from paddock_membro
            where paddock_id = p_paddock and papel = 'membro' and apoiador_em is not null) >= v_teto then
      raise exception 'O paddock já tem % apoiadores, o limite do plano do líder.', v_teto;
    end if;
    update paddock_membro set apoiador_em = now(), apoiador_por = usuario_atual()
    where paddock_id = p_paddock and piloto_id = p_piloto;
    perform notificar_paddock(p_piloto, 'paddock_apoiador', p_paddock,
      format('Você agora é piloto apoiador do paddock %s.', p.nome));
  else
    if m.apoiador_em is null then
      return;
    end if;
    update paddock_membro set apoiador_em = null, apoiador_por = null
    where paddock_id = p_paddock and piloto_id = p_piloto;
    perform notificar_paddock(p_piloto, 'paddock_apoiador', p_paddock,
      format('Você deixou de ser piloto apoiador do paddock %s.', p.nome));
    perform paddock_tirar_dos_exclusivos(p_paddock, p_piloto);
  end if;
end
$$;

-- ---------------------------------------------------------------------------
-- 3. Link de apoio do paddock
-- ---------------------------------------------------------------------------

alter table paddock add column link_apoio text
  check (link_apoio is null or (link_apoio ~ '^https://[^\s]+$' and char_length(link_apoio) <= 300));

create function definir_link_apoio(p_paddock uuid, p_link text) returns void
language plpgsql security definer set search_path = public as $$
declare
  p      paddock := travar_paddock_ativo(p_paddock);
  v_link text := nullif(btrim(coalesce(p_link, '')), '');
begin
  perform exigir_lider_paddock(p);
  if v_link is not null and (v_link !~ '^https://[^\s]+$' or char_length(v_link) > 300) then
    raise exception 'Link de apoio: use um endereço completo começando com https:// (até 300 caracteres).';
  end if;
  update paddock set link_apoio = v_link where id = p_paddock;
end
$$;

-- ---------------------------------------------------------------------------
-- 4. Apoiadores iniciais (lista salva em 22/10)
-- ---------------------------------------------------------------------------

update paddock_membro m set apoiador_em = now()
from paddock_apoiador_inicial a
where a.paddock_id = m.paddock_id and a.piloto_id = m.piloto_id
  and m.papel = 'membro' and m.apoiador_em is null;

-- ---------------------------------------------------------------------------
-- Permissões, uma a uma
-- ---------------------------------------------------------------------------

revoke execute on function lobby_eh_exclusivo(jsonb)                  from public, anon;
grant  execute on function lobby_eh_exclusivo(jsonb)                  to authenticated;
revoke execute on function pode_correr_exclusivo(uuid, uuid)          from public, anon, authenticated;
revoke execute on function validar_lobby_exclusivo()                  from public, anon, authenticated;
revoke execute on function paddock_tirar_dos_exclusivos(uuid, uuid)   from public, anon, authenticated;
revoke execute on function definir_link_apoio(uuid, text)             from public, anon;
grant  execute on function definir_link_apoio(uuid, text)             to authenticated;
-- exigir_membro_paddock e definir_apoiador já existiam: `create or replace` mantém as permissões.
