-- Evento com inclusão automática (seção 42.6, 28/10, pedido do Vitor): "todos os lobbies de
-- Fórmula 1 até dia 04 ganham o dobro de pontos".
--
-- * evento.inclui_jogo / evento.inclui_ate: o evento pega sozinho toda competitiva daquele jogo com
--   a largada até inclui_ate (gatilho evento_incluir_automatico, ao criar o lobby, ao virar
--   competitiva ou ao mudar o horário); adiada para depois do prazo antes de largar, sai.
--   Lobby que começou não entra nem sai (seção 42), como no evento de antes.
-- * Evento "Semana da F1": 2×, competitivas de F1 com largada até 04/11/2026 23:59 (Brasília).
--   Só os pontos da posição dobram; DNF, DSQ e DNS não mudam (cálculo 4.1). O selo vai para quem
--   somar mais no encerramento (encerrar_evento, pelo administrador, depois de 04/11).

alter table evento
  add column inclui_jogo text check (inclui_jogo in ('gt7', 'f1')),
  add column inclui_ate  timestamptz,
  add constraint evento_inclui_check check ((inclui_jogo is null) = (inclui_ate is null));

create function evento_incluir_automatico() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  v_evento uuid;
begin
  -- Já começou ou foi cancelado: não entra nem sai.
  if new.estado <> 'agendado' or now() >= new.horario_largada then
    return null;
  end if;

  -- Saiu da regra (adiado para depois do prazo ou deixou de ser competitiva): sai do evento automático.
  delete from evento_lobby el using evento e
  where el.lobby_id = new.id and e.id = el.evento_id and e.inclui_jogo is not null
    and (new.tipo <> 'competitiva' or new.jogo <> e.inclui_jogo or new.horario_largada > e.inclui_ate);

  if new.tipo <> 'competitiva' or exists (select 1 from evento_lobby where lobby_id = new.id) then
    return null;
  end if;
  select id into v_evento from evento
  where encerrado_em is null and inclui_jogo = new.jogo and new.horario_largada <= inclui_ate
  order by criado_em limit 1;
  if v_evento is not null then
    insert into evento_lobby (lobby_id, evento_id) values (new.id, v_evento);
  end if;
  return null;
end $$;

revoke execute on function evento_incluir_automatico() from public, anon, authenticated;

create trigger evento_incluir_automatico after insert or update of tipo, horario_largada on lobby
  for each row execute function evento_incluir_automatico();

-- O evento da F1 e as competitivas de F1 que já estão agendadas no prazo.
with e as (
  insert into evento (nome, multiplicador, inclui_jogo, inclui_ate)
  values ('Semana da F1', 2, 'f1', '2026-11-04 23:59:59-03')
  returning id, inclui_ate
)
insert into evento_lobby (lobby_id, evento_id)
select l.id, e.id from lobby l, e
where l.jogo = 'f1' and l.tipo = 'competitiva' and l.estado = 'agendado' and now() < l.horario_largada
  and l.horario_largada <= e.inclui_ate
  and not exists (select 1 from evento_lobby x where x.lobby_id = l.id);
