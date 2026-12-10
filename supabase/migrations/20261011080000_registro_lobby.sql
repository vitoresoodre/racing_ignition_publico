-- Racing Ignition — Registro dos lobbies (11/10, pedido do Vitor; seção 45 da especificação)
--
-- Documento para as contestações: cada lobby criado e cada entrada e saída do grid e da
-- fila, com o horário. A tabela inscricao só guarda o estado atual (quem sai e volta
-- sobrescreve a própria linha), então o histórico se perdia.
--
-- O registro mora em arquivos de texto na máquina do Vitor (`npm run registro`,
-- scripts/registro-lobbies.mjs). O banco só segura as linhas até serem baixadas: o
-- comando grava nos arquivos e apaga daqui o que já baixou.
--
-- 1. Tabela lobby_registro (sem chave estrangeira: a linha sobrevive ao lobby e ao piloto;
--    os nomes ficam copiados como estavam na hora).
-- 2. Gatilho em lobby: criado, adiado, cancelado, host trocado.
-- 3. Gatilho em inscricao: entrou no grid ou na fila, subiu da fila, saiu, removido pelo
--    host, perdeu a vaga, fila encerrada, presença confirmada.
-- 4. Lobbies que ainda não largaram entram com o estado de agora (criação e quem está no
--    grid e na fila), para o arquivo deles não começar pela metade.

-- ---------------------------------------------------------------------------
-- 1. Tabela
-- ---------------------------------------------------------------------------

create table lobby_registro (
  id         bigint generated always as identity primary key,
  em         timestamptz not null default now(),
  lobby_id   uuid not null,
  lobby_nome text not null,
  evento     text not null,
  -- De quem é o evento (o piloto que entrou ou saiu; na criação, o host).
  piloto_id  uuid,
  piloto_psn text,
  -- Quem fez (null = o sistema, pelo relógio).
  autor_id   uuid,
  autor_psn  text,
  detalhe    text
);

alter table lobby_registro enable row level security;
-- Só os comissários (e o administrador) leem; ninguém grava pelo site.
create policy leitura on lobby_registro for select to authenticated using ((select eh_supervisor()));
grant select on lobby_registro to authenticated, service_role;

create function registrar_lobby(p_lobby uuid, p_nome text, p_evento text, p_piloto uuid, p_detalhe text,
                                p_em timestamptz default now()) returns void
language sql security definer set search_path = public as $$
  insert into lobby_registro (em, lobby_id, lobby_nome, evento, piloto_id, piloto_psn, autor_id, autor_psn, detalhe)
  values (p_em, p_lobby, p_nome, p_evento, p_piloto,
          (select psn_id from piloto where id = p_piloto),
          auth.uid(), (select psn_id from piloto where id = auth.uid()), p_detalhe)
$$;

-- Horário de Brasília, para os textos do registro.
create function registro_hora(p timestamptz) returns text
language sql stable set search_path = public as $$
  select to_char(p at time zone 'America/Sao_Paulo', 'DD/MM/YYYY HH24:MI')
$$;

-- ---------------------------------------------------------------------------
-- 2. Lobby
-- ---------------------------------------------------------------------------

create function registrar_lobby_mudou() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'INSERT' then
    perform registrar_lobby(new.id, new.nome, 'lobby_criado', new.host_id,
      format('%s; %s; largada %s; %s vagas', new.tipo, new.pista, registro_hora(new.horario_largada), new.vagas));
    return null;
  end if;

  if new.horario_largada is distinct from old.horario_largada then
    perform registrar_lobby(new.id, new.nome, 'adiado', null,
      format('largada de %s para %s', registro_hora(old.horario_largada), registro_hora(new.horario_largada)));
  end if;
  if new.host_id is distinct from old.host_id then
    perform registrar_lobby(new.id, new.nome, 'host_trocado', new.host_id,
      format('antes: %s', coalesce((select psn_id from piloto where id = old.host_id), '?')));
  end if;
  if new.estado = 'cancelado' and old.estado <> 'cancelado' then
    perform registrar_lobby(new.id, new.nome, 'cancelado', null,
      case when new.cancelado_por = 'host' then 'pelo host' else 'pelo sistema' end);
  end if;
  return null;
end
$$;

create trigger registrar_lobby_mudou
  after insert or update of horario_largada, host_id, estado on lobby
  for each row execute function registrar_lobby_mudou();

-- ---------------------------------------------------------------------------
-- 3. Inscrição
-- ---------------------------------------------------------------------------

create function registrar_inscricao_mudou() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  v_nome   text;
  v_antes  situacao_inscricao := case when tg_op = 'UPDATE' then old.situacao end;
  v_dentro boolean := coalesce(v_antes in ('grid', 'fila'), false);
  v_evento text;
  v_det    text[] := array[]::text[];
begin
  select nome into v_nome from lobby where id = new.lobby_id;

  if new.situacao is distinct from v_antes then
    if new.situacao = 'grid' then
      v_evento := case when v_antes = 'fila' then 'subiu_da_fila' else 'entrou_grid' end;
      if new.isento_dns then
        v_det := array_append(v_det, 'isento de DNS');
      end if;
    elsif new.situacao = 'fila' then
      v_evento := 'entrou_fila';
    elsif new.situacao = 'fila_encerrada' then
      v_evento := 'fila_encerrada';
    else
      -- saiu ou removido
      v_evento := case
        when new.situacao = 'saiu' then 'saiu'
        when new.removido_pelo_host and auth.uid() is not null then 'removido_host'
        when auth.uid() is null and v_antes = 'grid' and old.presenca_confirmada_em is null then 'perdeu_vaga'
        else 'removido' end;
      if v_dentro then
        v_det := array_append(v_det, case when v_antes = 'grid' then 'do grid' else 'da fila' end);
        if old.presenca_confirmada_em is not null then
          v_det := array_append(v_det, 'presença estava confirmada');
        end if;
      end if;
      if new.gera_dns and not old.gera_dns then
        v_det := array_append(v_det, 'gera DNS');
      end if;
    end if;
    perform registrar_lobby(new.lobby_id, coalesce(v_nome, '?'), v_evento, new.piloto_id,
                            nullif(array_to_string(v_det, '; '), ''));
  end if;

  -- Presença confirmada (a do host, automática, vem junto com a entrada e não é anotada).
  if tg_op = 'UPDATE' and v_antes = 'grid' and new.situacao = 'grid'
     and old.presenca_confirmada_em is null and new.presenca_confirmada_em is not null then
    perform registrar_lobby(new.lobby_id, coalesce(v_nome, '?'), 'confirmou_presenca', new.piloto_id,
                            case when new.confirmado_por = 'host' then 'pelo host' end);
  end if;
  return null;
end
$$;

create trigger registrar_inscricao_mudou
  after insert or update of situacao, presenca_confirmada_em on inscricao
  for each row execute function registrar_inscricao_mudou();

revoke execute on function registrar_lobby(uuid, text, text, uuid, text, timestamptz) from public, anon, authenticated;
revoke execute on function registro_hora(timestamptz)                                from public, anon, authenticated;
revoke execute on function registrar_lobby_mudou()                                   from public, anon, authenticated;
revoke execute on function registrar_inscricao_mudou()                               from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 4. Lobbies que ainda não largaram: o estado de agora
-- ---------------------------------------------------------------------------

insert into lobby_registro (em, lobby_id, lobby_nome, evento, piloto_id, piloto_psn, detalhe)
select x.em, x.lobby_id, x.nome, x.evento, x.piloto_id, p.psn_id, x.detalhe
from (
  select l.criado_em as em, l.id as lobby_id, l.nome, 'lobby_criado' as evento, coalesce(l.criado_por, l.host_id) as piloto_id,
         format('%s; %s; largada %s; %s vagas (anotado em 11/10, quando o registro começou)',
                l.tipo, l.pista, registro_hora(l.horario_largada), l.vagas) as detalhe
  from lobby l
  where l.estado = 'agendado' and now() < l.horario_largada
  union all
  select coalesce(i.entrou_grid_em, i.entrou_fila_em, l.criado_em), l.id, l.nome,
         case when i.situacao = 'grid' then 'entrou_grid' else 'entrou_fila' end, i.piloto_id,
         'já estava quando o registro começou'
  from inscricao i join lobby l on l.id = i.lobby_id
  where l.estado = 'agendado' and now() < l.horario_largada and i.situacao in ('grid', 'fila')
) x
left join piloto p on p.id = x.piloto_id
order by x.em, (x.evento <> 'lobby_criado');
