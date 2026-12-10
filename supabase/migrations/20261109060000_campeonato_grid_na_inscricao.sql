-- Campeonato: quem se inscreve já entra no grid de todas as etapas (seção 38.14, 09/11).
--
-- Antes, o piloto só ia para os grids quando as inscrições fechavam. Agora, no campeonato de um lobby
-- por etapa (sem separação, até 16 pilotos), a inscrição já põe o titular no grid das etapas que
-- ainda não começaram; quem passa das vagas fica na reserva. Quem cancela a inscrição sai dos grids e
-- o primeiro da reserva sobe no lugar. Com mais de um lobby por etapa (separação por PI ou por
-- inscrição), a divisão só sai no fechamento, então nada muda: os grids continuam no fechamento.
-- O fechamento (campeonato_fechar_inscricoes) segue igual: refaz titulares e reservas pela ordem de
-- inscrição (a mesma daqui) e põe no grid quem faltar.

-- Põe o titular no grid das etapas do campeonato que ainda não começaram.
create function campeonato_grid_entrar(p_campeonato uuid, p_piloto uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_lobby uuid;
begin
  for v_lobby in
    select cl.lobby_id from campeonato_lobby cl join lobby l on l.id = cl.lobby_id
    where cl.campeonato_id = p_campeonato and cl.numero = 1
      and l.estado = 'agendado' and l.horario_largada > now()
    order by cl.etapa
  loop
    begin
      insert into inscricao (lobby_id, piloto_id, situacao, entrou_grid_em)
      values (v_lobby, p_piloto, 'grid', now())
      on conflict (lobby_id, piloto_id) do update
        set situacao = 'grid', entrou_grid_em = now(), entrou_fila_em = null, saiu_em = null
        where inscricao.situacao not in ('grid', 'fila');
    exception when others then
      null;  -- ex.: saiu do paddock; pode entrar pelo lobby depois (como no fechamento)
    end;
  end loop;
end
$$;

-- Tira o piloto do grid (e da fila) das etapas que ainda não começaram; o host fica.
create function campeonato_grid_sair(p_campeonato uuid, p_piloto uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  update inscricao i set situacao = 'saiu', saiu_em = now(), gera_dns = false,
         presenca_confirmada_em = null, confirmado_por = null
  from campeonato_lobby cl join lobby l on l.id = cl.lobby_id
  where cl.campeonato_id = p_campeonato and i.lobby_id = cl.lobby_id and i.piloto_id = p_piloto
    and i.situacao in ('grid', 'fila') and l.estado = 'agendado' and l.horario_largada > now()
    and l.host_id <> p_piloto;
end
$$;

-- Gatilho da inscrição: na hora, titular (no grid) ou reserva; ao sair, sobe o primeiro da reserva.
create function campeonato_inscricao_grid() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  c          campeonato;
  v_titulares integer;
  v_sobe     uuid;
begin
  select * into c from campeonato
  where id = case when tg_op = 'DELETE' then old.campeonato_id else new.campeonato_id end;
  if not found or c.separacao is not null or c.publicado_em is null
     or c.inscricoes_fechadas_em is not null or c.encerrado_em is not null then
    return null;
  end if;

  if tg_op = 'INSERT' then
    select count(*) into v_titulares from campeonato_inscricao
    where campeonato_id = c.id and not reserva and piloto_id <> new.piloto_id;
    if v_titulares >= c.pilotos then
      update campeonato_inscricao set reserva = true, numero = null
      where campeonato_id = c.id and piloto_id = new.piloto_id;
      insert into notificacao (usuario_id, tipo, paddock_id, texto)
      values (new.piloto_id, 'campeonato', c.paddock_id,
              format('🏆 "%s": as %s vagas já estão ocupadas e você ficou na reserva. Se alguém sair, você sobe e entra nos grids.', c.nome, c.pilotos));
    else
      update campeonato_inscricao set reserva = false, numero = 1
      where campeonato_id = c.id and piloto_id = new.piloto_id;
      perform campeonato_grid_entrar(c.id, new.piloto_id);
    end if;
    return null;
  end if;

  -- DELETE: cancelou a inscrição.
  perform campeonato_grid_sair(c.id, old.piloto_id);
  if not old.reserva then
    select piloto_id into v_sobe from campeonato_inscricao
    where campeonato_id = c.id and reserva
    order by inscrito_em, piloto_id limit 1;
    if v_sobe is not null then
      update campeonato_inscricao set reserva = false, numero = 1
      where campeonato_id = c.id and piloto_id = v_sobe;
      perform campeonato_grid_entrar(c.id, v_sobe);
      insert into notificacao (usuario_id, tipo, paddock_id, texto)
      values (v_sobe, 'campeonato', c.paddock_id,
              format('🏆 "%s": abriu uma vaga e você saiu da reserva. Você já está no grid das etapas; no dia, é só confirmar presença.', c.nome));
    end if;
  end if;
  return null;
end
$$;

create trigger campeonato_inscricao_grid
after insert or delete on campeonato_inscricao
for each row execute function campeonato_inscricao_grid();

revoke execute on function campeonato_grid_entrar(uuid, uuid) from public, anon, authenticated;
revoke execute on function campeonato_grid_sair(uuid, uuid) from public, anon, authenticated;
revoke execute on function campeonato_inscricao_grid() from public, anon, authenticated;

-- Quem já estava inscrito num campeonato aberto, de um lobby por etapa: entra nos grids agora.
do $$
declare
  r record;
begin
  for r in
    select c.id as campeonato_id, ci.piloto_id,
           row_number() over (partition by c.id order by ci.inscrito_em, ci.piloto_id) as ordem, c.pilotos
    from campeonato c join campeonato_inscricao ci on ci.campeonato_id = c.id
    where c.separacao is null and c.publicado_em is not null
      and c.inscricoes_fechadas_em is null and c.encerrado_em is null
  loop
    update campeonato_inscricao set reserva = r.ordem > r.pilotos, numero = case when r.ordem > r.pilotos then null else 1 end
    where campeonato_id = r.campeonato_id and piloto_id = r.piloto_id;
    if r.ordem <= r.pilotos then
      perform campeonato_grid_entrar(r.campeonato_id, r.piloto_id);
    end if;
  end loop;
end
$$;
