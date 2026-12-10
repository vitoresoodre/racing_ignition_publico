-- Racing Ignition — classificação na competitiva: pole e posições ganhas (12/10, pedido do Vitor;
-- seção 46 da especificação; cálculo do PI 4.3)
--
-- No fim da corrida competitiva, o host pode informar a classificação (a ordem de largada).
-- Com ela, o PI ganha dois bônus: +2 para quem largou em 1º (a pole, o melhor tempo da
-- classificação) e +0,5 por posição ganha entre a largada e a chegada, até +3. Sem a
-- classificação, a corrida vale como na 4.2.
--
-- 1. Colunas: resultado_corrida.posicao_largada e tempo_classificacao_ms; historico_pi.bonus_pole
--    e bonus_posicoes (já somados em delta_total).
-- 2. Parâmetros: pontos_pole, pontos_posicao_ganha, pontos_posicoes_teto, modulo_classificacao
--    (0 = só o administrador; 1 = todos) e versao_calculo_pi = 4.3.
-- 3. pode_classificacao().
-- 4. publicar_resultado: aceita e confere a classificação (única mudança em relação a
--    20261012000000_dispensar_dns.sql).
-- 5. pi_proxima_corrida: entrega a posição de largada (única mudança em relação a 20261010010000_evento.sql).
-- 6. pi_aplicar: grava os bônus (única mudança em relação a 20261005070000_pi_turnos_decis.sql).
--    A conta continua em supabase/functions/_shared/pi.ts (Edge Function processar-pi).

alter table resultado_corrida
  add column posicao_largada        integer,
  add column tempo_classificacao_ms integer;

alter table historico_pi
  add column bonus_pole     numeric(7,2) not null default 0,
  add column bonus_posicoes numeric(7,2) not null default 0;

insert into parametros (chave, valor, descricao) values
  ('pontos_pole', 2, 'Classificação (seção 46): bônus de PI de quem largou em 1º (pole)'),
  ('pontos_posicao_ganha', 0.5, 'Classificação (seção 46): bônus de PI por posição ganha entre a largada e a chegada'),
  ('pontos_posicoes_teto', 3, 'Classificação (seção 46): teto do bônus das posições ganhas'),
  ('modulo_classificacao', 0, 'Classificação na competitiva (seção 46): 0 = só o administrador; 1 = todos');

update parametros set valor = 4.3 where chave = 'versao_calculo_pi';

create function pode_classificacao() returns boolean
language sql stable security definer set search_path = public as $$
  select eh_administrador() or coalesce(param('modulo_classificacao'), 0) >= 1
$$;

revoke execute on function pode_classificacao() from public, anon;
grant  execute on function pode_classificacao() to authenticated;

CREATE OR REPLACE FUNCTION public.publicar_resultado(p_lobby uuid, p_linhas jsonb)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
    raise exception 'Só o host ou um comissário pode publicar o resultado.';
  end if;
  if l.estado = 'cancelado' then
    raise exception 'Este lobby foi cancelado.';
  end if;
  if now() < l.horario_largada then
    raise exception 'O resultado só pode ser enviado depois do início do lobby.';
  end if;
  -- Amistosa sem resultado obrigatório: o host publica, se quiser, só até o lobby encerrar.
  if l.encerrado_em is not null and not eh_supervisor() then
    raise exception 'Este lobby já foi encerrado.';
  end if;
  if l.tipo = 'competitiva' and not eh_supervisor()
     and not exists (select 1 from print_resultado where lobby_id = p_lobby and apagado_em is null) then
    raise exception 'Anexe o print da tela de resultado do GT7 para publicar uma corrida competitiva.';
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

  insert into resultado_corrida (corrida_id, piloto_id, nome_informado, posicao, status, melhor_volta_ms,
                                 posicao_largada, tempo_classificacao_ms)
  select c.id, x.piloto_id, trim(x.nome),
         case when coalesce(x.status, 'FIN') = 'DNS' then null else x.posicao end,
         coalesce(x.status, 'FIN'),
         x.melhor_volta_ms,
         -- Classificação (seção 46): quem não largou não tem posição de largada.
         case when coalesce(x.status, 'FIN') = 'DNS' then null else x.posicao_largada end,
         case when coalesce(x.status, 'FIN') = 'DNS' then null else x.tempo_classificacao_ms end
  from jsonb_to_recordset(p_linhas) as x(
    piloto_id uuid, nome text, posicao integer, status status_resultado, melhor_volta_ms integer,
    posicao_largada integer, tempo_classificacao_ms integer);

  if exists (select 1 from resultado_corrida
             where corrida_id = c.id and status = 'FIN' and posicao is null) then
    raise exception 'Informe a posição de todos que terminaram (FIN).';
  end if;
  if exists (select 1 from resultado_corrida
             where corrida_id = c.id and status = 'FIN'
             group by posicao having count(*) > 1) then
    raise exception 'Há posição repetida entre os que terminaram (FIN).';
  end if;

  -- Classificação (seção 46): opcional, só na competitiva; ou vem de todos que largaram, ou de ninguém.
  if exists (select 1 from resultado_corrida
             where corrida_id = c.id and (posicao_largada is not null or tempo_classificacao_ms is not null)) then
    if l.tipo <> 'competitiva' then
      raise exception 'A classificação só entra em corrida competitiva.';
    end if;
    if not pode_classificacao() then
      raise exception 'A classificação ainda não está liberada.';
    end if;
    if exists (select 1 from resultado_corrida
               where corrida_id = c.id and status <> 'DNS' and posicao_largada is null) then
      raise exception 'Informe a posição de largada de todos que largaram, ou tire a classificação.';
    end if;
    if exists (select 1 from resultado_corrida
               where corrida_id = c.id and (posicao_largada < 1 or tempo_classificacao_ms <= 0)) then
      raise exception 'Há posição de largada ou tempo inválido na classificação.';
    end if;
    if exists (select 1 from resultado_corrida
               where corrida_id = c.id and posicao_largada is not null
               group by posicao_largada having count(*) > 1) then
      raise exception 'Há posição de largada repetida na classificação.';
    end if;
    if not exists (select 1 from resultado_corrida where corrida_id = c.id and posicao_largada = 1) then
      raise exception 'Informe quem largou em 1º (a pole) na classificação.';
    end if;
  end if;

  if l.tipo = 'competitiva' then
    -- Piloto do grid ausente e saídas que geraram DNS entram como DNS.
    insert into resultado_corrida (corrida_id, piloto_id, nome_informado, status)
    select c.id, i.piloto_id, p.psn_id, 'DNS'
    from inscricao i
    join piloto p on p.id = i.piloto_id
    where i.lobby_id = p_lobby
      and ((i.situacao = 'grid' and not i.isento_dns) or i.gera_dns)
      and not i.dns_dispensado
      and not exists (select 1 from resultado_corrida r
                      where r.corrida_id = c.id and r.piloto_id = i.piloto_id);

    -- Suplente que subiu da fila a menos de 30 min e não largou: isento de DNS (seção 5.1).
    -- Marcado DNS pelo host, fica fora do resultado (sem PI). O mesmo vale para quem o
    -- comissário dispensou do DNS (seção 20.4a).
    delete from resultado_corrida r
    using inscricao i
    where r.corrida_id = c.id and r.status = 'DNS'
      and i.lobby_id = p_lobby and i.piloto_id = r.piloto_id
      and ((i.situacao = 'grid' and i.isento_dns) or i.dns_dispensado);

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

    select format('%s saiu do grid antes do início do lobby e só pode constar como DNS.', p.psn_id)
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

  -- Módulo PI desligado: competitiva de teste do administrador não mexe no PI nem gera DNS.
  if param('modulo_pi') = 0 then
    v_modo := 'nenhum';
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
$function$;

create or replace function pi_proxima_corrida() returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  c corrida;
begin
  select * into c from corrida where pi_processado_em is null order by ordem limit 1;
  perform pi_aplicar_eventos_pendentes(c.ordem);  -- null (fila vazia) = todos
  if c.id is null then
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
        'posicao_largada', r.posicao_largada,
        'pi', p.pi,
        'corridas_competitivas', p.corridas_competitivas,
        'status_pi', p.status_pi,
        'divisao', p.divisao,
        'faltas', p.faltas,
        'correu_fora_da_lista', r.status = 'DNS' and exists (
          select 1 from unnest(c.fora_do_lobby) n
          where lower(trim(n)) in (lower(p.psn_id), lower(coalesce(p.nome_gt7, '')))))), '[]'::jsonb)
      from resultado_corrida r
      join piloto p on p.id = r.piloto_id
      where r.corrida_id = c.id),
    -- Corrida de evento (seção 42): o 1º leva pontos_maximo × multiplicador; o resto da conta é igual.
    'parametros', (select jsonb_object_agg(chave, valor) from parametros)
                  || jsonb_build_object('pontos_maximo', param('pontos_maximo') * evento_multiplicador(c.lobby_id))
  );
end
$$;

create or replace function pi_aplicar(p_corrida uuid, p_variacoes jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare
  c            corrida;
  l            lobby;
  p            piloto;
  v            record;
  v_esperados  integer;
  v_por_turno  boolean := param('modo_divisao') = 1;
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
      bonus_pole numeric, bonus_posicoes numeric,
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
      k_usado, media_confrontos, delta_confrontos, penalidade, delta_total, pi_depois,
      bonus_pole, bonus_posicoes)
    values (
      c.id, p.id, v.status,
      p.pi, p.status_pi, p.corridas_competitivas, p.divisao,
      p.faltas, p.ultima_competitiva_em,
      v.k_usado, v.media_confrontos, v.delta_confrontos, v.penalidade, v.delta_total, v.pi_depois,
      coalesce(v.bonus_pole, 0), coalesce(v.bonus_posicoes, 0));

    update piloto set
      pi                    = v.pi_depois,
      corridas_competitivas = v.corridas_depois,
      status_pi             = v.status_pi_depois,
      divisao               = case when v_por_turno then divisao else v.divisao_depois end,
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
