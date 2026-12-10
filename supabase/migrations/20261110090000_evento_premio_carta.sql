-- Prêmio de carta no evento (pedido do Vitor em 10/11; seção 42.9 da especificação).
--
-- * O evento pode ter um prêmio da Garagem: evento.premio_item (um item da loja), premio_top (quantos
--   ganham) e premio_so_plus (só concorre quem é do Piloto Plus para cima no encerramento).
-- * Ao encerrar o evento, os premio_top com mais pontos (positivos) entre quem concorre ganham o item
--   para sempre (empate no último lugar: todos), com aviso. Entrega uma vez só: "Refazer a conta da
--   insígnia" não mexe no prêmio (premio_entregue_em).
-- * Evento com prêmio e regra automática (inclui_ate) encerra sozinho, pelo turno_tick, quando
--   passou o prazo, todas as corridas têm o PI processado, o prazo de contestação de todas acabou e
--   não há contestação aberta. A insígnia segue a regra de sempre (o 1º geral).
-- * VICE CITY BABY: a carta Escudo Vice City para o Top 5 do Plus para cima.

alter table evento
  add column premio_item        text references loja_item (id),
  add column premio_top         integer check (premio_top between 1 and 50),
  add column premio_so_plus     boolean not null default false,
  add column premio_entregue_em timestamptz,
  add constraint evento_premio_check check ((premio_item is null) = (premio_top is null));

-- Quem ganha o prêmio do evento: os premio_top primeiros com pontos positivos entre quem concorre;
-- empate com o último colocado do corte entra.
create function evento_premiados(p_evento uuid) returns table (piloto_id uuid, pontos numeric)
language sql stable security definer set search_path = public as $$
  with e as (select * from evento where id = p_evento),
  k as (
    select c.piloto_id, c.pontos, rank() over (order by c.pontos desc) as pos
    from evento_classificacao(p_evento) c, e
    where c.pontos > 0
      and (not e.premio_so_plus or plano_vigente(c.piloto_id) <> 'piloto')
  )
  select k.piloto_id, k.pontos from k, e where e.premio_item is not null and k.pos <= e.premio_top
$$;

create function evento_entregar_premio(p_evento uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  e      evento;
  v      record;
  v_nome text;
begin
  select * into e from evento where id = p_evento for update;
  if e.premio_item is null or e.premio_entregue_em is not null then
    return;
  end if;
  select nome into v_nome from loja_item where id = e.premio_item;
  for v in select * from evento_premiados(p_evento) loop
    insert into loja_posse (piloto_id, item_id, origem) values (v.piloto_id, e.premio_item, 'presente')
    on conflict do nothing;
    insert into notificacao (usuario_id, tipo, texto, url)
    values (v.piloto_id, 'loja',
      format('🏆 Você ficou entre os %s melhores do evento "%s" e ganhou a carta "%s"! Escolha usar em Editar perfil → Minhas cartas.',
             e.premio_top, e.nome, v_nome),
      format('/piloto/%s/editar', v.piloto_id));
  end loop;
  update evento set premio_entregue_em = now() where id = p_evento;
end $$;

-- Igual a 20261104000000_evento_fixo.sql, mais a entrega do prêmio.
create or replace function evento_entregar_selo(p_evento uuid) returns boolean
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
  perform evento_entregar_premio(p_evento);
  return true;
end $$;

-- Eventos com prêmio e prazo: encerram sozinhos quando nada mais pode mudar o resultado.
create function evento_premio_encerrar_pendentes() returns void
language plpgsql security definer set search_path = public as $$
declare
  e evento;
begin
  for e in
    select * from evento x
    where x.encerrado_em is null and x.serie_id is null and x.premio_item is not null
      and x.inclui_ate is not null and now() > x.inclui_ate
      and not evento_tem_pendente(x.id)
      and not exists (
        select 1 from evento_lobby el join corrida c on c.lobby_id = el.lobby_id
        where el.evento_id = x.id
          and (c.publicado_em is null or now() <= c.publicado_em + param('contestacao_prazo_horas') * interval '1 hour'))
      and not exists (
        select 1 from evento_lobby el join corrida c on c.lobby_id = el.lobby_id
        join contestacao ct on ct.corrida_id = c.id
        where el.evento_id = x.id and ct.estado = 'aberta')
  loop
    if not evento_entregar_selo(e.id) then
      -- Ninguém pontuou: encerra sem insígnia nem prêmio.
      update evento set encerrado_em = now(), premio_entregue_em = now() where id = e.id;
    end if;
  end loop;
end $$;

-- Igual a 20261104000000_evento_fixo.sql, mais o encerramento dos eventos com prêmio.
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
  perform evento_premio_encerrar_pendentes();
  perform divisao_atualizar();
end
$$;

revoke execute on function evento_premiados(uuid)              from public, anon, authenticated;
revoke execute on function evento_entregar_premio(uuid)        from public, anon, authenticated;
revoke execute on function evento_entregar_selo(uuid)          from public, anon, authenticated;
revoke execute on function evento_premio_encerrar_pendentes()  from public, anon, authenticated;
revoke execute on function turno_tick()                        from public, anon, authenticated;

update evento set premio_item = 'escudo_vice_city', premio_top = 5, premio_so_plus = true
where nome = 'VICE CITY BABY' and encerrado_em is null;
