-- Racing Ignition — publicação de resultados e fila do PI (especificação, seções 8 e 10)
--
-- Fluxo:
--   1. O site chama publicar_resultado (valida e grava; na correção, desfaz o PI
--      desta corrida e de todas as publicadas depois).
--   2. Em seguida chama a Edge Function processar-pi, que esvazia a fila na ordem:
--      pi_proxima_corrida → cálculo em TypeScript (functions/_shared/pi.ts) →
--      pi_aplicar (grava tudo de uma corrida numa transação).

-- completo = confrontos + penalidades; so_dns = competitiva que virou amistosa
-- por não cumprir os requisitos (só DNS valem); nenhum = sem efeito no PI.
alter table corrida
  add column modo_pi text not null default 'nenhum'
  check (modo_pi in ('completo', 'so_dns', 'nenhum'));

-- PI de quem foi afetado por uma correção, para avisar no fim do reprocessamento.
create table pi_reprocessamento (
  piloto_id   uuid primary key references piloto (id) on delete cascade,
  pi_anterior numeric(7,2) not null
);

alter table pi_reprocessamento enable row level security;  -- sem políticas: só funções

-- ---------------------------------------------------------------------------
-- Auxiliares
-- ---------------------------------------------------------------------------

-- Uma trava para tudo que mexe no PI: aplicar, desfazer, finalizar.
create function travar_fila_pi() returns void
language sql as $$
  select pg_advisory_xact_lock(hashtext('racing_ignition_pi'))
$$;

create function formatar_pi(p_valor numeric, p_sinal boolean default false) returns text
language sql immutable as $$
  select replace(to_char(p_valor, case when p_sinal then 'FMS99990.00' else 'FM99990.00' end), '.', ',')
$$;

-- Volta cada piloto ao estado de antes da primeira corrida afetada (ordem >= p_ordem),
-- apaga o histórico dessas corridas e as recoloca na fila (especificação 10.7).
create function pi_desfazer_desde(p_ordem bigint) returns void
language plpgsql security definer set search_path = public as $$
begin
  perform travar_fila_pi();

  insert into pi_reprocessamento (piloto_id, pi_anterior)
  select distinct h.piloto_id, p.pi
  from historico_pi h
  join corrida c on c.id = h.corrida_id
  join piloto p on p.id = h.piloto_id
  where c.ordem >= p_ordem
  on conflict (piloto_id) do nothing;

  update piloto p set
    pi                    = h.pi_antes,
    corridas_competitivas = h.corridas_competitivas_antes,
    status_pi             = h.status_pi_antes,
    divisao               = h.divisao_antes,
    faltas                = h.faltas_antes,
    ultima_competitiva_em = h.ultima_competitiva_em_antes
  from (
    select distinct on (h.piloto_id) h.*
    from historico_pi h
    join corrida c on c.id = h.corrida_id
    where c.ordem >= p_ordem
    order by h.piloto_id, c.ordem
  ) h
  where p.id = h.piloto_id;

  delete from historico_pi h
  using corrida c
  where c.id = h.corrida_id and c.ordem >= p_ordem;

  update corrida set pi_processado_em = null
  where ordem >= p_ordem and modo_pi <> 'nenhum';
end
$$;

-- Fim do reprocessamento: avisa quem teve o PI alterado.
create function pi_finalizar_reprocessamento() returns void
language plpgsql security definer set search_path = public as $$
begin
  perform travar_fila_pi();
  if exists (select 1 from corrida where pi_processado_em is null) then
    return;
  end if;

  insert into notificacao (usuario_id, tipo, texto)
  select p.id, 'pi_recalculado',
         format('Seu PI foi recalculado após a correção de um resultado: %s → %s.',
                formatar_pi(r.pi_anterior), formatar_pi(p.pi))
  from pi_reprocessamento r
  join piloto p on p.id = r.piloto_id
  where p.pi <> r.pi_anterior;

  delete from pi_reprocessamento where true;
end
$$;

-- ---------------------------------------------------------------------------
-- Publicação e correção (host ou supervisor)
-- ---------------------------------------------------------------------------

-- p_linhas: [{ "piloto_id": uuid|null, "nome": text, "posicao": int|null,
--              "status": "FIN"|"DNF"|"DSQ"|"DNS"|null, "melhor_volta_ms": int|null }]
-- Status null = FIN. A leitura do CSV e a correção de nomes são feitas no site;
-- aqui só se aceita o resultado já conferido. Retorna o id da corrida.
create function publicar_resultado(p_lobby uuid, p_linhas jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare
  v_usuario  uuid := usuario_atual();
  l          lobby;
  c          corrida;
  v_correcao boolean;
  v_antes    jsonb;
  v_problema text;
  v_correram integer;
  v_tipo     tipo_corrida;
  v_modo     text;
begin
  select * into l from lobby where id = p_lobby for update;
  if not found then
    raise exception 'Lobby não encontrado.';
  end if;
  if l.host_id <> v_usuario and not eh_supervisor() then
    raise exception 'Só o host ou um supervisor pode publicar o resultado.';
  end if;
  if l.estado = 'cancelado' then
    raise exception 'Este lobby foi cancelado.';
  end if;
  if now() < l.horario_largada then
    raise exception 'O resultado só pode ser enviado depois da largada.';
  end if;
  if jsonb_typeof(p_linhas) is distinct from 'array' or jsonb_array_length(p_linhas) = 0 then
    raise exception 'Envie ao menos uma linha de resultado.';
  end if;
  if exists (select 1 from jsonb_to_recordset(p_linhas) as x(nome text)
             where nullif(trim(x.nome), '') is null) then
    raise exception 'Há uma linha sem o nome do piloto.';
  end if;
  if exists (select 1 from jsonb_to_recordset(p_linhas) as x(piloto_id uuid)
             where x.piloto_id is not null group by x.piloto_id having count(*) > 1) then
    raise exception 'Há piloto repetido no resultado.';
  end if;

  -- Trava da fila antes da linha da corrida: mesma ordem de pi_aplicar (evita deadlock).
  perform travar_fila_pi();
  select * into c from corrida where lobby_id = p_lobby for update;
  v_correcao := found;

  if v_correcao then
    select jsonb_agg(to_jsonb(r) - 'id' - 'corrida_id' order by r.posicao nulls last)
    into v_antes
    from resultado_corrida r where r.corrida_id = c.id;

    perform pi_desfazer_desde(c.ordem);
    delete from resultado_corrida where corrida_id = c.id;
  else
    insert into corrida (lobby_id, tipo_final, categoria, publicado_por)
    values (p_lobby, l.tipo, l.categoria, v_usuario)
    returning * into c;
  end if;

  insert into resultado_corrida (corrida_id, piloto_id, nome_informado, posicao, status, melhor_volta_ms)
  select c.id, x.piloto_id, trim(x.nome),
         case when coalesce(x.status, 'FIN') = 'DNS' then null else x.posicao end,
         coalesce(x.status, 'FIN'),
         x.melhor_volta_ms
  from jsonb_to_recordset(p_linhas) as x(
    piloto_id uuid, nome text, posicao integer, status status_resultado, melhor_volta_ms integer);

  if exists (select 1 from resultado_corrida
             where corrida_id = c.id and status = 'FIN' and posicao is null) then
    raise exception 'Informe a posição de todos que terminaram (FIN).';
  end if;
  if exists (select 1 from resultado_corrida
             where corrida_id = c.id and status = 'FIN'
             group by posicao having count(*) > 1) then
    raise exception 'Há posição repetida entre os que terminaram (FIN).';
  end if;

  if l.tipo = 'competitiva' then
    -- Piloto do grid ausente e saídas que geraram DNS entram como DNS.
    insert into resultado_corrida (corrida_id, piloto_id, nome_informado, status)
    select c.id, i.piloto_id, p.psn_id, 'DNS'
    from inscricao i
    join piloto p on p.id = i.piloto_id
    where i.lobby_id = p_lobby
      and (i.situacao = 'grid' or i.gera_dns)
      and not exists (select 1 from resultado_corrida r
                      where r.corrida_id = c.id and r.piloto_id = i.piloto_id);

    select format('"%s" não tem conta vinculada. Em competitiva, vincule todos os pilotos.', r.nome_informado)
    into v_problema
    from resultado_corrida r
    where r.corrida_id = c.id and r.piloto_id is null
    limit 1;
    if v_problema is not null then
      raise exception '%', v_problema;
    end if;

    select format('%s não estava no grid deste lobby.', p.psn_id)
    into v_problema
    from resultado_corrida r
    join piloto p on p.id = r.piloto_id
    where r.corrida_id = c.id
      and not exists (select 1 from inscricao i
                      where i.lobby_id = p_lobby and i.piloto_id = r.piloto_id
                        and (i.situacao = 'grid' or i.gera_dns))
    limit 1;
    if v_problema is not null then
      raise exception '%', v_problema;
    end if;

    select format('%s saiu do grid antes da largada e só pode constar como DNS.', p.psn_id)
    into v_problema
    from resultado_corrida r
    join piloto p on p.id = r.piloto_id
    where r.corrida_id = c.id and r.status <> 'DNS'
      and not exists (select 1 from inscricao i
                      where i.lobby_id = p_lobby and i.piloto_id = r.piloto_id
                        and i.situacao = 'grid')
    limit 1;
    if v_problema is not null then
      raise exception '%', v_problema;
    end if;
  end if;

  -- Tipo final (seção 7): competitiva só com o mínimo de pilotos com conta, sem contar DNS.
  select count(*) into v_correram
  from resultado_corrida
  where corrida_id = c.id and status <> 'DNS' and piloto_id is not null;

  if l.tipo = 'amistosa' or c.tipo_mudado_por_supervisor then
    v_tipo := 'amistosa';    v_modo := 'nenhum';
  elsif v_correram >= param('minimo_pilotos_competitiva') then
    v_tipo := 'competitiva'; v_modo := 'completo';
  else
    v_tipo := 'amistosa';    v_modo := 'so_dns';  -- os DNS continuam valendo
  end if;

  update corrida set
    tipo_final       = v_tipo,
    modo_pi          = v_modo,
    pi_processado_em = case when v_modo = 'nenhum' then now() end
  where id = c.id;

  update lobby set estado = 'publicado' where id = p_lobby;

  insert into log_edicao_resultado (corrida_id, usuario_id, acao, antes, depois)
  values (
    c.id, v_usuario,
    (case when v_correcao then 'correcao' else 'publicacao' end)::acao_edicao,
    v_antes,
    (select jsonb_agg(to_jsonb(r) - 'id' - 'corrida_id' order by r.posicao nulls last)
     from resultado_corrida r where r.corrida_id = c.id)
  );

  -- Quem não tem variação de PI é avisado agora; os demais, em pi_aplicar.
  if not v_correcao then
    insert into notificacao (usuario_id, tipo, lobby_id, texto)
    select r.piloto_id, 'resultado_publicado', p_lobby,
           format('Resultado de "%s" publicado.', l.nome)
    from resultado_corrida r
    where r.corrida_id = c.id and r.piloto_id is not null
      and (v_modo = 'nenhum' or (v_modo = 'so_dns' and r.status <> 'DNS'));
  end if;

  return c.id;
end
$$;

-- Supervisor: competitiva → amistosa a qualquer momento; anula todo o efeito
-- no PI (inclusive DNS) e reprocessa as corridas seguintes.
create function mudar_para_amistosa(p_corrida uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_usuario uuid := usuario_atual();
  c         corrida;
begin
  if not eh_supervisor() then
    raise exception 'Só supervisores podem mudar o tipo da corrida.';
  end if;

  perform travar_fila_pi();
  select * into c from corrida where id = p_corrida for update;
  if not found then
    raise exception 'Corrida não encontrada.';
  end if;
  if c.tipo_mudado_por_supervisor then
    raise exception 'Esta corrida já foi mudada para amistosa.';
  end if;

  perform pi_desfazer_desde(c.ordem);

  update corrida set
    tipo_final                 = 'amistosa',
    tipo_mudado_por_supervisor = true,
    modo_pi                    = 'nenhum',
    pi_processado_em           = now()
  where id = c.id;

  insert into log_edicao_resultado (corrida_id, usuario_id, acao, antes, depois)
  values (c.id, v_usuario, 'mudanca_tipo',
          jsonb_build_object('tipo_final', c.tipo_final, 'modo_pi', c.modo_pi),
          jsonb_build_object('tipo_final', 'amistosa', 'modo_pi', 'nenhum'));
end
$$;

-- ---------------------------------------------------------------------------
-- Fila do PI (chamadas só pela Edge Function, com a chave de serviço)
-- ---------------------------------------------------------------------------

-- Próxima corrida da fila com o snapshot dos participantes e os parâmetros.
-- Fila vazia: finaliza um eventual reprocessamento e retorna null.
create function pi_proxima_corrida() returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  c corrida;
begin
  select * into c from corrida where pi_processado_em is null order by ordem limit 1;
  if not found then
    perform pi_finalizar_reprocessamento();
    return null;
  end if;

  return jsonb_build_object(
    'corrida_id', c.id,
    'modo', c.modo_pi,
    'participantes', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'piloto_id', r.piloto_id,
        'status', r.status,
        'posicao', r.posicao,
        'pi', p.pi,
        'corridas_competitivas', p.corridas_competitivas,
        'status_pi', p.status_pi,
        'divisao', p.divisao,
        'faltas', p.faltas)), '[]'::jsonb)
      from resultado_corrida r
      join piloto p on p.id = r.piloto_id
      where r.corrida_id = c.id),
    'parametros', (select jsonb_object_agg(chave, valor) from parametros)
  );
end
$$;

-- Grava o cálculo de uma corrida. Confere que ela ainda é a primeira da fila e que
-- o snapshot não mudou (erro PI001: a Edge Function busca de novo e recalcula).
create function pi_aplicar(p_corrida uuid, p_variacoes jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare
  c            corrida;
  l            lobby;
  p            piloto;
  v            record;
  v_esperados  integer;
begin
  perform travar_fila_pi();

  select * into c from corrida where pi_processado_em is null order by ordem limit 1 for update;
  if c.id is distinct from p_corrida then
    raise exception using errcode = 'PI001', message = 'A fila do PI mudou; recalcule.';
  end if;

  select * into l from lobby where id = c.lobby_id;

  select count(*) into v_esperados
  from resultado_corrida
  where corrida_id = c.id and piloto_id is not null
    and (c.modo_pi = 'completo' or status = 'DNS');
  if v_esperados <> jsonb_array_length(p_variacoes) then
    raise exception 'Variações não batem com o resultado (% esperadas, % recebidas).',
      v_esperados, jsonb_array_length(p_variacoes);
  end if;

  for v in
    select * from jsonb_to_recordset(p_variacoes) as x(
      piloto_id uuid, status status_resultado,
      pi_antes numeric, corridas_antes integer,
      k_usado numeric, media_confrontos numeric,
      delta_confrontos numeric, penalidade numeric, delta_total numeric,
      pi_depois numeric, corridas_depois integer, status_pi_depois status_pi,
      divisao_depois divisao, faltas_depois integer)
  loop
    select * into p from piloto where id = v.piloto_id for update;
    if not found or p.pi <> v.pi_antes or p.corridas_competitivas <> v.corridas_antes then
      raise exception using errcode = 'PI001', message = 'O snapshot do PI mudou; recalcule.';
    end if;
    if not exists (select 1 from resultado_corrida
                   where corrida_id = c.id and piloto_id = v.piloto_id and status = v.status) then
      raise exception 'Piloto % fora do resultado da corrida.', v.piloto_id;
    end if;

    insert into historico_pi (
      corrida_id, piloto_id, status,
      pi_antes, status_pi_antes, corridas_competitivas_antes, divisao_antes,
      faltas_antes, ultima_competitiva_em_antes,
      k_usado, media_confrontos, delta_confrontos, penalidade, delta_total, pi_depois)
    values (
      c.id, p.id, v.status,
      p.pi, p.status_pi, p.corridas_competitivas, p.divisao,
      p.faltas, p.ultima_competitiva_em,
      v.k_usado, v.media_confrontos, v.delta_confrontos, v.penalidade, v.delta_total, v.pi_depois);

    update piloto set
      pi                    = v.pi_depois,
      corridas_competitivas = v.corridas_depois,
      status_pi             = v.status_pi_depois,
      divisao               = v.divisao_depois,
      faltas                = v.faltas_depois,
      -- DNS não conta como atividade para o ranking
      ultima_competitiva_em = case when v.status = 'DNS' then ultima_competitiva_em
                                   else greatest(ultima_competitiva_em, l.horario_largada) end
    where id = p.id;

    -- No reprocessamento, o aviso sai no fim (pi_finalizar_reprocessamento).
    if not exists (select 1 from pi_reprocessamento where piloto_id = p.id) then
      perform notificar(p.id, 'resultado_publicado', l.id,
        format('Resultado de "%s": %s PI.', l.nome, formatar_pi(v.delta_total, true)));
    end if;
  end loop;

  update corrida set pi_processado_em = now() where id = c.id;
end
$$;

-- ---------------------------------------------------------------------------
-- Permissões das funções novas (o Supabase libera toda função nova por padrão)
-- ---------------------------------------------------------------------------

revoke execute on function travar_fila_pi()                  from public, anon, authenticated;
revoke execute on function formatar_pi(numeric, boolean)     from public, anon, authenticated;
revoke execute on function pi_desfazer_desde(bigint)         from public, anon, authenticated;
revoke execute on function pi_finalizar_reprocessamento()    from public, anon, authenticated;
revoke execute on function publicar_resultado(uuid, jsonb)   from public, anon, authenticated;
revoke execute on function mudar_para_amistosa(uuid)         from public, anon, authenticated;
revoke execute on function pi_proxima_corrida()              from public, anon, authenticated;
revoke execute on function pi_aplicar(uuid, jsonb)           from public, anon, authenticated;

grant execute on function publicar_resultado(uuid, jsonb)    to authenticated;
grant execute on function mudar_para_amistosa(uuid)          to authenticated;
grant execute on function pi_proxima_corrida()               to service_role;
grant execute on function pi_aplicar(uuid, jsonb)            to service_role;
