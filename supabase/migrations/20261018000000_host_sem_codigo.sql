-- Host sem código da sala no início do lobby (pedido do Vitor em 18/10; seção 5.11 da especificação;
-- cálculo do PI 4.7). Se, no horário do lobby, a sala ainda não tem código, o lobby é cancelado pelo
-- sistema (ninguém do grid é punido, sem DNS) e só o host perde `punicao_host_sem_codigo` (25) pontos
-- de PI: um evento do PI (`pi_evento`, tipo 'sem_codigo') depois da última corrida da fila, refeito
-- na fila como a penalidade de conduta. Liga e desliga pelo parâmetro `modulo_host_sem_codigo`
-- (entra desligado: liga depois do aviso a todos os pilotos).

insert into parametros (chave, valor, descricao) values
  ('modulo_host_sem_codigo', 0, 'Lobby sem código da sala no início: 1 cancela e pune o host; 0 desliga (seção 5.11)'),
  ('punicao_host_sem_codigo', 25, 'Pontos de PI que o host perde quando o lobby chega ao início sem código da sala (0 = só cancela)');
update parametros set valor = 4.7 where chave = 'versao_calculo_pi';

alter table lobby add column sem_codigo_em timestamptz;
comment on column lobby.sem_codigo_em is
  'Cancelado no início porque o host não informou o código da sala (seção 5.11).';

-- Evento do PI 'sem_codigo': o host perde `valor` pontos; `lobby_id` é o lobby cancelado.
alter table pi_evento drop constraint pi_evento_tipo_check;
alter table pi_evento add constraint pi_evento_tipo_check
  check (tipo in ('reinicio', 'pi_inicial', 'conduta', 'sem_codigo'));
alter table pi_evento drop constraint pi_evento_conduta;
alter table pi_evento add constraint pi_evento_conduta
  check ((tipo in ('conduta', 'sem_codigo')) = (piloto_id is not null and valor is not null));
alter table pi_evento add column lobby_id uuid references lobby (id) on delete set null;

-- PI sem casas quando é inteiro ("25", "12,5"), para os avisos.
create function formatar_pi_curto(p_valor numeric) returns text
language sql immutable set search_path = public as $$
  select rtrim(rtrim(formatar_pi(p_valor, false), '0'), ',')
$$;

-- Igual à de 20261015030000, com 'sem_codigo' no ramo do piloto único.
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

  if e.tipo in ('conduta', 'sem_codigo') then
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

-- Cancela o lobby que chegou ao início sem código e pune o host. Devolve se cancelou.
create function lobby_sem_codigo_cancelar(p_lobby uuid) returns boolean
language plpgsql security definer set search_path = public as $$
declare
  l        lobby;
  v_pontos numeric(7,2) := round(param('punicao_host_sem_codigo'), 2);
  v_pune   boolean;
  v_evento bigint;
begin
  select * into l from lobby where id = p_lobby for update;
  if not found or l.estado <> 'agendado' or lobby_tem_codigo(p_lobby) then
    return false;
  end if;
  v_pune := param('modulo_pi') <> 0 and v_pontos > 0;

  update lobby set estado = 'cancelado', cancelado_por = 'sistema', cancelado_em = now(),
                   fechado_em = now(), sem_codigo_em = now()
  where id = p_lobby;

  perform registrar_lobby(p_lobby, l.nome, 'sem_codigo', l.host_id,
    case when v_pune then format('sem código da sala no início; host perde %s PI', formatar_pi_curto(v_pontos))
         else 'sem código da sala no início' end);

  perform notificar_lobby(p_lobby, array['grid', 'fila']::situacao_inscricao[], 'lobby_cancelado',
    format('"%s" foi cancelado: o host não informou o código da sala até o início. Ninguém do grid é punido.', l.nome),
    l.host_id);
  perform notificar(l.host_id, 'lobby_cancelado', p_lobby,
    case when v_pune
      then format('"%s" foi cancelado porque chegou ao início sem o código da sala. Você perdeu %s PI.',
                  l.nome, formatar_pi_curto(v_pontos))
      else format('"%s" foi cancelado porque chegou ao início sem o código da sala.', l.nome) end);

  if v_pune then
    -- Entra na fila do PI depois da última corrida; com a fila em dia, vale na hora.
    insert into pi_evento (tipo, apos_ordem, pi_inicial, piloto_id, valor, lobby_id)
    values ('sem_codigo', (select coalesce(max(ordem), 0) from corrida), 0, l.host_id, -v_pontos, p_lobby)
    returning id into v_evento;
    if not exists (select 1 from corrida where pi_processado_em is null) then
      perform pi_aplicar_evento(v_evento);
    end if;
  end if;
  return true;
end
$$;

-- Igual à de 20261015100000, mais o cancelamento sem código no início e os avisos ao host.
CREATE OR REPLACE FUNCTION public.tick()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  l          lobby;
  i          inscricao;
  v_fila     integer;
  v_pi       boolean  := param('modulo_pi') <> 0;
  v_conf     interval := param('confirmacao_min_antes') * interval '1 minute';
  v_remocao  interval := param('remocao_min_antes') * interval '1 minute';
  v_prazo    interval := param('prazo_resultado_horas') * interval '1 hour';
  v_cancelar interval := param('cancelamento_auto_dias') * interval '1 day';
  v_encerrar interval := param('encerramento_auto_horas') * interval '1 hour';
  v_amist_obrig boolean := param('amistosa_exige_resultado') <> 0;
  v_sem_codigo  boolean := param('modulo_host_sem_codigo') <> 0;
  v_punicao     numeric := param('punicao_host_sem_codigo');
  v_consequencia text;
begin
  -- Seção 5.11: o que acontece se a sala chegar ao início sem código (para os avisos ao host).
  v_consequencia := ' Sem ele no início, o lobby é cancelado'
    || case when v_pi and v_punicao > 0 then format(' e você perde %s PI.', formatar_pi_curto(v_punicao)) else '.' end;

  -- 30 min antes: abre a confirmação; avisa se falta o código da sala
  for l in
    select * from lobby
    where estado = 'agendado' and aviso_confirmacao_em is null
      and now() >= horario_largada - v_conf and now() < horario_largada
    for update skip locked
  loop
    -- Só para quem ainda não confirmou (depois de um adiamento, quem já confirmou continua confirmado).
    insert into notificacao (usuario_id, tipo, lobby_id, texto)
    select g.piloto_id, 'confirmacao_aberta', l.id, format('A confirmação de presença de "%s" está aberta.', l.nome)
    from inscricao g
    where g.lobby_id = l.id and g.situacao = 'grid' and g.presenca_confirmada_em is null;

    if not lobby_tem_codigo(l.id) then
      perform notificar_lobby(l.id, array['grid']::situacao_inscricao[], 'codigo_pendente',
        format('"%s": o host ainda não informou o código da sala.', l.nome), l.host_id);
      perform notificar(l.host_id, 'codigo_pendente', l.id,
        format('Informe o código da sala de "%s".', l.nome) || case when v_sem_codigo then v_consequencia else '' end);
    end if;

    update lobby set aviso_confirmacao_em = now() where id = l.id;
  end loop;

  -- 5 min antes: não confirmados dão lugar à fila; sai primeiro quem entrou no grid por último
  for l in
    select * from lobby
    where estado = 'agendado' and remocao_feita_em is null
      and now() >= horario_largada - v_remocao and now() < horario_largada
    for update skip locked
  loop
    select count(*) into v_fila from inscricao where lobby_id = l.id and situacao = 'fila';

    for i in
      select * from inscricao
      where lobby_id = l.id and situacao = 'grid'
        and presenca_confirmada_em is null
        and piloto_id <> l.host_id
      order by entrou_grid_em desc
      limit v_fila
    loop
      update inscricao set situacao = 'removido', saiu_em = now(),
        gera_dns = i.gera_dns or saida_gera_dns(l, i)
      where id = i.id;
      perform notificar(i.piloto_id, 'perdeu_vaga', l.id,
        format('Você perdeu a vaga em "%s" por não confirmar presença.', l.nome));
    end loop;

    perform promover_fila(l.id);

    -- Último aviso ao host que ainda não informou o código (seção 5.11).
    if v_sem_codigo and not lobby_tem_codigo(l.id) then
      perform notificar(l.host_id, 'codigo_pendente', l.id,
        format('"%s" começa em poucos minutos e a sala está sem código.', l.nome) || v_consequencia);
    end if;

    update lobby set remocao_feita_em = now() where id = l.id;
  end loop;

  -- Largada: fecha inscrições e encerra a fila (sem penalidade); corrida em time forma os times
  for l in
    select * from lobby
    where estado = 'agendado' and fechado_em is null and now() >= horario_largada
    for update skip locked
  loop
    -- Sem código da sala no início: cancela e pune só o host (seção 5.11).
    if v_sem_codigo and not lobby_tem_codigo(l.id) then
      perform lobby_sem_codigo_cancelar(l.id);
      continue;
    end if;
    perform notificar_lobby(l.id, array['fila']::situacao_inscricao[], 'fila_encerrada',
      format('O lobby "%s" começou e a fila foi encerrada.', l.nome));
    update inscricao set situacao = 'fila_encerrada' where lobby_id = l.id and situacao = 'fila';
    update lobby set fechado_em = now() where id = l.id;
    -- Competitiva que larga com menos pilotos que o mínimo vira amistosa (seção 5.10): os 6 não
    -- vêm mais, então não vale PI, ninguém leva DNS e o lobby encerra sozinho como amistosa.
    if l.tipo = 'competitiva' then
      perform competitiva_curta_vira_amistosa(l.id);
    end if;
    if l.formato_time is not null then
      perform formar_times(l.id);
    end if;
  end loop;

  -- Módulo PI desligado: o lobby encerra sozinho, sem resultado.
  if not v_pi then
    update lobby set encerrado_em = now()
    where estado = 'agendado' and encerrado_em is null
      and now() >= horario_largada + v_encerrar;
    return;
  end if;

  -- Turno do PI (seção 30): fechamento, divisões por decil e reinício suave.
  perform turno_tick();

  -- Amistosa sem resultado obrigatório: encerra sozinha, como no módulo desligado.
  update lobby set encerrado_em = now()
  where estado = 'agendado' and encerrado_em is null and tipo = 'amistosa'
    and not v_amist_obrig and now() >= horario_largada + v_encerrar
    and not exists (select 1 from campeonato_lobby cl where cl.lobby_id = lobby.id);  -- etapa de campeonato: resultado obrigatório

  -- 48 h após a largada sem resultado: vai para os supervisores
  for l in
    select * from lobby
    where estado = 'agendado' and encerrado_em is null and enviado_supervisor_em is null
      and (tipo = 'competitiva' or v_amist_obrig or exists (select 1 from campeonato_lobby cl where cl.lobby_id = lobby.id))
      and now() >= horario_largada + v_prazo
    for update skip locked
  loop
    perform notificar(l.host_id, 'prazo_resultado', l.id,
      format('O prazo para publicar o resultado de "%s" acabou. A corrida foi para os comissários.', l.nome));
    update lobby set enviado_supervisor_em = now() where id = l.id;
  end loop;

  -- 7 dias após a largada sem resultado: cancela (ninguém tem o PI alterado)
  for l in
    select * from lobby
    where estado = 'agendado' and encerrado_em is null and now() >= horario_largada + v_cancelar
      and (tipo = 'competitiva' or v_amist_obrig or exists (select 1 from campeonato_lobby cl where cl.lobby_id = lobby.id))
    for update skip locked
  loop
    update lobby set estado = 'cancelado', cancelado_por = 'sistema', cancelado_em = now()
    where id = l.id;
    perform notificar_lobby(l.id, array['grid']::situacao_inscricao[], 'lobby_cancelado',
      format('"%s" foi cancelado automaticamente: ficou sem resultado.', l.nome), l.host_id);
    perform notificar(l.host_id, 'lobby_cancelado', l.id,
      format('"%s" foi cancelado automaticamente: ficou sem resultado.', l.nome));
  end loop;
end
$function$;

-- A tela do lobby mostra o motivo do cancelamento (coluna nova no fim da visão).
CREATE OR REPLACE VIEW public.lobby_status WITH (security_invoker = true) AS
SELECT l.id,
    l.host_id,
    l.nome,
    l.pista,
    l.regiao,
    l.tipo,
    l.categoria,
    l.carro,
    l.bop,
    l.vagas,
    l.configuracoes,
    l.horario_largada,
    l.horario_original,
    l.estado,
    l.cancelado_por,
    l.cancelado_em,
    l.criado_em,
    l.aviso_confirmacao_em,
    l.remocao_feita_em,
    l.fechado_em,
    l.enviado_supervisor_em,
    l.encerrado_em,
    l.paddock_id,
    l.formato_time,
    l.times_formados_em,
    c.inscritos,
    c.na_fila,
    l.horario_largada > l.horario_original AS adiado,
    lobby_tem_codigo(l.id) AS codigo_informado,
        CASE
            WHEN l.estado = 'cancelado'::estado_lobby THEN 'cancelado'::text
            WHEN l.estado = 'publicado'::estado_lobby THEN 'publicado'::text
            WHEN l.encerrado_em IS NOT NULL THEN 'encerrado'::text
            WHEN s.sem_prazo AND now() >= (l.horario_largada + param('encerramento_auto_horas'::text)::double precision * '01:00:00'::interval) THEN 'encerrado'::text
            WHEN NOT s.sem_prazo AND now() >= (l.horario_largada + param('prazo_resultado_horas'::text)::double precision * '01:00:00'::interval) THEN 'com_supervisor'::text
            WHEN NOT s.sem_prazo AND now() >= (l.horario_largada + param('duracao_na_pista_min'::text)::double precision * '00:01:00'::interval) THEN 'aguardando_resultado'::text
            WHEN now() >= l.horario_largada THEN 'na_pista'::text
            WHEN c.inscritos >= l.vagas THEN 'lotado'::text
            ELSE 'aberto'::text
        END AS status,
    l.virou_amistosa_em,
    l.sem_codigo_em
   FROM lobby l
     CROSS JOIN LATERAL ( SELECT count(*) FILTER (WHERE i.situacao = 'grid'::situacao_inscricao) AS inscritos,
            count(*) FILTER (WHERE i.situacao = 'fila'::situacao_inscricao) AS na_fila
           FROM inscricao i
          WHERE i.lobby_id = l.id) c
     CROSS JOIN LATERAL ( SELECT lobby_sem_resultado_obrigatorio(l.*) AS sem_prazo) s;

revoke execute on function lobby_sem_codigo_cancelar(uuid) from public, anon, authenticated;
revoke execute on function formatar_pi_curto(numeric) from public, anon, authenticated;
