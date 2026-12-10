-- Evento VICE CITY BABY (pedido do Vitor em 10/11; seção 42.8 da especificação).
-- * O evento automático (seção 42.6) ganha a regra por pista: evento.inclui_pistas, lista de
--   padrões (ilike) comparados com lobby.pista. Com ela, inclui_jogo pode ficar vazio (qualquer jogo).
-- * O gatilho evento_incluir_automatico passa a olhar também a troca de pista (o host edita a pista).
-- * O VICE CITY BABY tinha sido criado como evento fixo (sem corridas); vira evento avulso, 3×,
--   com as competitivas em pista dos EUA e largada até 19/11/2026 23:59 de Brasília (lançamento do GTA 6).
-- * O prêmio (carta Vice City para o Top 10) vem numa migration à parte, quando a carta estiver pronta.

alter table evento add column inclui_pistas text[];

alter table evento drop constraint evento_inclui_check;
alter table evento add constraint evento_inclui_check
  check ((inclui_ate is null) = (inclui_jogo is null and inclui_pistas is null));

-- A competitiva cabe na regra automática do evento?
create function evento_regra_casa(p_evento evento, p_lobby lobby) returns boolean
language sql stable set search_path = public as $$
  select p_evento.inclui_ate is not null
    and p_lobby.tipo = 'competitiva'
    and (p_evento.inclui_jogo is null or p_lobby.jogo = p_evento.inclui_jogo)
    and p_lobby.horario_largada <= p_evento.inclui_ate
    and (p_evento.inclui_pistas is null
         or exists (select 1 from unnest(p_evento.inclui_pistas) p where p_lobby.pista ilike p))
$$;

revoke execute on function evento_regra_casa(evento, lobby) from public, anon, authenticated;

create or replace function evento_incluir_automatico() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  v_evento uuid;
begin
  -- Já começou ou foi cancelado: não entra nem sai.
  if new.estado <> 'agendado' or now() >= new.horario_largada then
    return null;
  end if;

  -- Saiu da regra (adiado para depois do prazo, outra pista ou deixou de ser competitiva): sai.
  delete from evento_lobby el using evento e
  where el.lobby_id = new.id and e.id = el.evento_id and e.inclui_ate is not null
    and e.encerrado_em is null and not evento_regra_casa(e, new);

  if new.tipo <> 'competitiva' or exists (select 1 from evento_lobby where lobby_id = new.id) then
    return null;
  end if;
  select e.id into v_evento from evento e
  where e.encerrado_em is null and evento_regra_casa(e, new)
  order by e.criado_em limit 1;
  if v_evento is not null then
    insert into evento_lobby (lobby_id, evento_id) values (new.id, v_evento);
  end if;
  return null;
end $$;

revoke execute on function evento_incluir_automatico() from public, anon, authenticated;

drop trigger evento_incluir_automatico on lobby;
create trigger evento_incluir_automatico after insert or update of tipo, horario_largada, pista on lobby
  for each row execute function evento_incluir_automatico();

-- O evento fixo criado por engano (sem rodada nem corrida) sai; entra o avulso.
delete from evento_serie s
where s.nome = 'VICE CITY BABY'
  and not exists (select 1 from evento e where e.serie_id = s.id);

with e as (
  insert into evento (nome, multiplicador, inclui_ate, inclui_pistas)
  values ('VICE CITY BABY', 3, '2026-11-19 23:59:59-03', array[
    '%daytona%', '%road atlanta%', '%watkins glen%', '%laguna seca%', '%willow springs%',
    '%blue moon%', '%miami%', '%circuit of the americas%', '%las vegas%'])
  returning *
)
insert into evento_lobby (lobby_id, evento_id)
select l.id, e.id from lobby l, e
where l.estado = 'agendado' and now() < l.horario_largada and evento_regra_casa(e, l)
  and not exists (select 1 from evento_lobby x where x.lobby_id = l.id);
