-- Racing Ignition — incidente de corrida, etapa 2 (15/10; seção 26.9 da especificação; cálculo do PI 4.5)
--
-- Decisão do Vitor (15/10): o comissário decide livremente se a reclamação foi **procedente** e
-- quanto o réu é penalizado. Improcedente = "incidente de corrida" (sem culpado). Procedente:
--   - só advertência;
--   - perde N pontos de PI (valor livre, até `incidente_pontos_max`): um evento do PI (`pi_evento`,
--     tipo 'conduta') logo depois da corrida, refeito na fila como o reinício do turno;
--   - perde N posições (só quem terminou): o resultado é corrigido e o PI reprocessado;
--   - DSQ: o status vira DSQ e o PI é reprocessado.
-- Todo procedente conta como "com culpa" (ficha de conduta e suspensão, etapas 3 e 4).
-- Na etapa de campeonato (amistosa, sem PI) valem advertência, posições e DSQ.

insert into parametros (chave, valor, descricao) values
  ('incidente_pontos_max', 100, 'Pontos de PI que o comissário pode tirar num incidente procedente');
update parametros set valor = 4.5 where chave = 'versao_calculo_pi';

-- Penalidade: posições OU pontos de PI (um dos dois, só na decisão 'penalidade').
alter table incidente add column pontos_pi numeric(6,2) check (pontos_pi > 0);
alter table incidente add constraint incidente_penalidade_valor
  check ((estado = 'penalidade') = (posicoes is not null or pontos_pi is not null)
         and not (posicoes is not null and pontos_pi is not null));

-- Evento do PI 'conduta': um piloto perde `valor` pontos depois da corrida `apos_ordem`.
alter table pi_evento drop constraint pi_evento_tipo_check;
alter table pi_evento add constraint pi_evento_tipo_check check (tipo in ('reinicio', 'pi_inicial', 'conduta'));
alter table pi_evento
  add column piloto_id    uuid references piloto (id) on delete cascade,
  add column valor        numeric(7,2),
  add column incidente_id uuid references incidente (id) on delete set null;
alter table pi_evento add constraint pi_evento_conduta
  check ((tipo = 'conduta') = (piloto_id is not null and valor is not null));

-- Igual à de 20261005070000, com o ramo 'conduta' (só o piloto do evento).
create or replace function pi_aplicar_evento(p_evento bigint) returns void
language plpgsql security definer set search_path = public as $$
declare
  e   pi_evento;
  alvo piloto;
begin
  perform travar_fila_pi();
  select * into e from pi_evento where id = p_evento for update;
  if not found or e.aplicado_em is not null then
    return;
  end if;

  if e.tipo = 'conduta' then
    select * into alvo from piloto where id = e.piloto_id for update;
    if found then
      insert into historico_pi (
        evento_id, piloto_id, status,
        pi_antes, status_pi_antes, corridas_competitivas_antes, divisao_antes,
        faltas_antes, ultima_competitiva_em_antes, delta_total, pi_depois)
      values (e.id, alvo.id, null,
              alvo.pi, alvo.status_pi, alvo.corridas_competitivas, alvo.divisao,
              alvo.faltas, alvo.ultima_competitiva_em, e.valor, round(alvo.pi + e.valor, 2));
      update piloto set pi = round(pi + e.valor, 2) where id = alvo.id;
    end if;
    update pi_evento set aplicado_em = now() where id = e.id;
    return;
  end if;

  create temp table if not exists pi_evento_alvo (piloto_id uuid primary key, pi_novo numeric(7,2)) on commit drop;
  delete from pi_evento_alvo where true;

  insert into pi_evento_alvo (piloto_id, pi_novo)
  select p.id, x.pi_novo
  from piloto p
  cross join lateral (
    select case when e.tipo = 'reinicio' then round(e.pi_inicial + e.compressao * (p.pi - e.pi_inicial), 2)
                else e.pi_inicial end as pi_novo
  ) x
  where p.criado_em <= e.criado_em
    and case when e.tipo = 'reinicio' then p.corridas_competitivas >= 1 else p.corridas_competitivas = 0 end
    and x.pi_novo <> p.pi;

  insert into historico_pi (
    evento_id, piloto_id, status,
    pi_antes, status_pi_antes, corridas_competitivas_antes, divisao_antes,
    faltas_antes, ultima_competitiva_em_antes, delta_total, pi_depois)
  select e.id, p.id, null,
         p.pi, p.status_pi, p.corridas_competitivas, p.divisao,
         p.faltas, p.ultima_competitiva_em, a.pi_novo - p.pi, a.pi_novo
  from pi_evento_alvo a
  join piloto p on p.id = a.piloto_id
  where e.tipo = 'reinicio' or exists (select 1 from historico_pi h where h.piloto_id = p.id);

  update piloto p set pi = a.pi_novo
  from pi_evento_alvo a
  where p.id = a.piloto_id;

  update pi_evento set aplicado_em = now() where id = e.id;
end
$$;

-- ---------------------------------------------------------------------------
-- Decidir (comissário): improcedente, advertência, pontos, posições ou DSQ
-- ---------------------------------------------------------------------------

drop function decidir_incidente(uuid, estado_incidente, text, integer);

create function decidir_incidente(p_incidente uuid, p_decisao estado_incidente, p_resposta text,
                                  p_posicoes integer default null, p_pontos numeric default null) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_usuario  uuid := usuario_atual();
  v_resposta text := nullif(regexp_replace(trim(coalesce(p_resposta, '')), '\s+', ' ', 'g'), '');
  k          incidente;
  l          lobby;
  c          corrida;
  r          resultado_corrida;
  v_antes    jsonb;
  v_fin      uuid[];
  v_pos      integer[];
  v_i        integer;
  v_destino  integer;
  v_pontos   numeric(6,2);
  v_mexe     boolean := false;   -- muda o resultado (posições ou DSQ)
  v_nome     text;
  v_apontado text;
  v_recurso  text := '';
begin
  if not eh_supervisor() then
    raise exception 'Só um comissário pode decidir o incidente.';
  end if;
  select * into k from incidente where id = p_incidente for update;
  if not found then
    raise exception 'Incidente não encontrado.';
  end if;
  if k.estado <> 'aberto' then
    raise exception 'Este incidente já foi decidido.';
  end if;
  if p_decisao = 'aberto' then
    raise exception 'Escolha a decisão.';
  end if;
  select * into l from lobby where id = k.lobby_id;
  if not eh_administrador()
     and (l.host_id = v_usuario
          or exists (select 1 from inscricao where lobby_id = l.id and piloto_id = v_usuario and situacao = 'grid')) then
    raise exception 'Você correu nesta corrida: outro comissário ou o administrador decide.';
  end if;
  if v_resposta is null then
    raise exception 'Escreva a resposta para os pilotos.';
  end if;
  if char_length(v_resposta) > param('incidente_texto_max') then
    raise exception 'A resposta pode ter no máximo % caracteres.', param('incidente_texto_max');
  end if;
  if p_decisao = 'penalidade' and (p_posicoes is null) = (p_pontos is null) then
    raise exception 'Na penalidade, informe as posições ou os pontos de PI que o piloto perde.';
  end if;
  if p_decisao <> 'penalidade' and (p_posicoes is not null or p_pontos is not null) then
    raise exception 'Posições e pontos só na penalidade.';
  end if;

  if p_decisao in ('penalidade', 'dsq') then
    -- Mexe na corrida: trava a fila do PI antes da linha da corrida (mesma ordem de publicar_resultado).
    perform travar_fila_pi();
    select * into c from corrida where lobby_id = l.id for update;
    if not found then
      raise exception 'Aguarde o resultado ser publicado para aplicar a penalidade.';
    end if;
    select * into r from resultado_corrida where corrida_id = c.id and piloto_id = k.apontado_id;
    if not found then
      raise exception 'O piloto apontado não está no resultado desta corrida.';
    end if;
    select jsonb_agg(to_jsonb(x) - 'id' - 'corrida_id' order by x.posicao nulls last) into v_antes
    from resultado_corrida x where x.corrida_id = c.id;
  end if;

  if p_decisao = 'dsq' then
    if r.status in ('DNS', 'DSQ') then
      raise exception 'O piloto já está como % no resultado.', r.status;
    end if;
    update resultado_corrida set status = 'DSQ' where id = r.id;
    v_mexe := true;
  elsif p_decisao = 'penalidade' and p_posicoes is not null then
    if p_posicoes < 1 or p_posicoes > 30 then
      raise exception 'Perder de 1 a 30 posições.';
    end if;
    if r.status <> 'FIN' then
      raise exception 'Perder posições só vale para quem terminou (FIN). Use DSQ ou pontos de PI.';
    end if;
    -- Desce o piloto entre os que terminaram; os que estavam abaixo sobem uma posição cada.
    select array_agg(piloto_id order by posicao), array_agg(posicao order by posicao) into v_fin, v_pos
    from resultado_corrida where corrida_id = c.id and status = 'FIN';
    v_i := array_position(v_fin, k.apontado_id);
    v_destino := least(v_i + p_posicoes, cardinality(v_fin));
    if v_destino = v_i then
      raise exception 'O piloto já é o último dos que terminaram.';
    end if;
    v_fin := v_fin[1:v_i - 1] || v_fin[v_i + 1:v_destino] || k.apontado_id || v_fin[v_destino + 1:];
    -- As posições dos que terminaram ficam as mesmas; muda quem ocupa cada uma.
    for v_i in 1 .. cardinality(v_fin) loop
      update resultado_corrida set posicao = v_pos[v_i]
      where corrida_id = c.id and piloto_id = v_fin[v_i] and status = 'FIN';
    end loop;
    v_mexe := true;
  elsif p_decisao = 'penalidade' then
    v_pontos := round(p_pontos, 2);
    if v_pontos <= 0 or v_pontos > param('incidente_pontos_max') then
      raise exception 'Tirar de 0,01 a % pontos de PI.', param('incidente_pontos_max')::integer;
    end if;
    if c.tipo_final <> 'competitiva' or c.modo_pi <> 'completo' then
      raise exception 'Perder PI só vale em competitiva que valeu PI. Use advertência, posições ou DSQ.';
    end if;
    insert into pi_evento (tipo, apos_ordem, pi_inicial, piloto_id, valor, incidente_id)
    values ('conduta', c.ordem, 0, k.apontado_id, -v_pontos, k.id);
    -- Corrida já processada: refaz a fila a partir dela, para o evento entrar na ordem certa.
    if c.pi_processado_em is not null then
      perform pi_desfazer_desde(c.ordem);
    end if;
  end if;

  if v_mexe then
    if c.modo_pi <> 'nenhum' then
      perform pi_desfazer_desde(c.ordem);
    end if;
    insert into log_edicao_resultado (corrida_id, usuario_id, acao, antes, depois)
    values (c.id, v_usuario, 'correcao', v_antes,
            (select jsonb_agg(to_jsonb(x) - 'id' - 'corrida_id' order by x.posicao nulls last)
             from resultado_corrida x where x.corrida_id = c.id));
  end if;

  update incidente set estado = p_decisao, decidido_por = v_usuario, decidido_em = now(), resposta = v_resposta,
                       posicoes = case when p_decisao = 'penalidade' then p_posicoes end,
                       pontos_pi = case when p_decisao = 'penalidade' then v_pontos end
  where id = k.id;

  v_nome := case
    when p_decisao = 'incidente_corrida' then 'improcedente (incidente de corrida, sem culpado)'
    when p_decisao = 'advertencia' then 'procedente, com advertência'
    when p_decisao = 'dsq' then 'procedente, DSQ na corrida'
    when p_posicoes is not null then format('procedente, perde %s %s', p_posicoes,
                                            case when p_posicoes = 1 then 'posição' else 'posições' end)
    else format('procedente, perde %s PI', formatar_pi(v_pontos, false))
  end;
  select psn_id into v_apontado from piloto where id = k.apontado_id;
  if p_decisao <> 'incidente_corrida' then
    v_recurso := format(' Discorda? Peça recurso em até %s dias pelo e-mail ignitionracing769@gmail.com.',
                        param('recurso_prazo_dias')::integer);
  end if;

  insert into notificacao (usuario_id, tipo, lobby_id, texto) values
    (k.autor_id, 'incidente_decidido', l.id,
     format('Incidente que você abriu em "%s" contra %s: %s. %s', l.nome, v_apontado, v_nome, v_resposta)),
    (k.apontado_id, 'incidente_decidido', l.id,
     format('Incidente em "%s" envolvendo você: %s. %s%s', l.nome, v_nome, v_resposta, v_recurso));
end
$$;

revoke execute on function decidir_incidente(uuid, estado_incidente, text, integer, numeric) from public, anon;
grant  execute on function decidir_incidente(uuid, estado_incidente, text, integer, numeric) to authenticated;
