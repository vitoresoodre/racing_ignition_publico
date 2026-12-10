-- Host sem código da sala: só a competitiva com o mínimo de pilotos pune (24/10, pedido do Vitor;
-- seção 5.11 da especificação; cálculo do PI 4.8).
--
-- Antes, todo lobby que chegava ao início sem código era cancelado e o host perdia 25 PI, também
-- na amistosa. Agora o lobby continua cancelado, mas o host só perde os 25 PI se for competitiva
-- com o mínimo de pilotos no grid (`minimo_pilotos_competitiva`, contado como na competitiva
-- curta da seção 5.10: sem o host que não pontua; no multiclasse, a classe mais cheia). A
-- competitiva abaixo do mínimo e a amistosa só cancelam (decisão do Vitor, 24/10).
--
-- * grid_que_pontua: a contagem da seção 5.10, agora em um lugar só (competitiva_curta_vira_amistosa
--   passa a usar);
-- * sem_codigo_consequencia: o fim dos avisos ao host aos 30 e aos 5 min, conforme o tipo;
-- * lobby_sem_codigo_cancelar, competitiva_curta_vira_amistosa e tick partem das definições do
--   banco em 24/10.

update parametros set valor = 4.8 where chave = 'versao_calculo_pi';

create function grid_que_pontua(p_lobby uuid) returns integer
language sql stable security definer set search_path = public as $$
  -- Multiclasse (seção 55): vale a classe mais cheia; basta uma chegar ao mínimo.
  select coalesce(max(n), 0)::integer from (
    select count(*) as n from inscricao
    where lobby_id = p_lobby and situacao = 'grid' and not coalesce(nao_pontua, false)
    group by classe) s
$$;

create function sem_codigo_consequencia(p_tipo tipo_corrida) returns text
language sql stable security definer set search_path = public as $$
  select ' Sem ele no início, o lobby é cancelado'
    || case when p_tipo = 'competitiva' and param('modulo_pi') <> 0 and param('punicao_host_sem_codigo') > 0
            then format(' e, com %s ou mais pilotos no grid, você perde %s PI.',
                        param('minimo_pilotos_competitiva')::integer, formatar_pi_curto(param('punicao_host_sem_codigo')))
            else '.' end
$$;

CREATE OR REPLACE FUNCTION public.competitiva_curta_vira_amistosa(p_lobby uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  l       lobby;
  v_grid  integer;
  v_min   integer := param('minimo_pilotos_competitiva');
begin
  select * into l from lobby where id = p_lobby for update;
  if not found or l.tipo <> 'competitiva' or exists (select 1 from corrida where lobby_id = p_lobby) then
    return false;
  end if;
  v_grid := grid_que_pontua(p_lobby);
  if v_grid >= v_min then
    return false;
  end if;

  update lobby set tipo = 'amistosa', virou_amistosa_em = now() where id = p_lobby;

  perform registrar_lobby(p_lobby, l.nome, 'virou_amistosa', l.host_id,
    format('largou com %s %s; o mínimo da competitiva é %s', v_grid, case when v_grid = 1 then 'piloto' else 'pilotos' end, v_min));
  perform notificar_lobby(p_lobby, array['grid']::situacao_inscricao[], 'virou_amistosa',
    format('"%s" começou com %s %s (o mínimo é %s) e virou amistosa: não vale PI e ninguém leva DNS.',
      l.nome, v_grid, case when v_grid = 1 then 'piloto' else 'pilotos' end, v_min), l.host_id);
  perform notificar(l.host_id, 'virou_amistosa', p_lobby,
    format('"%s" começou com %s %s (o mínimo é %s) e virou amistosa: o resultado não é obrigatório e o lobby encerra sozinho.',
      l.nome, v_grid, case when v_grid = 1 then 'piloto' else 'pilotos' end, v_min));
  return true;
end
$function$;

CREATE OR REPLACE FUNCTION public.lobby_sem_codigo_cancelar(p_lobby uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  l        lobby;
  v_pontos numeric(7,2) := round(param('punicao_host_sem_codigo'), 2);
  v_pune   boolean;
  v_evento bigint;
  v_grid   integer := grid_que_pontua(p_lobby);
  v_min    integer := param('minimo_pilotos_competitiva');
  v_curta  boolean;
begin
  select * into l from lobby where id = p_lobby for update;
  if not found or l.estado <> 'agendado' or lobby_tem_codigo(p_lobby) then
    return false;
  end if;
  -- Desde 24/10 (cálculo 4.8): só a competitiva com o mínimo de pilotos no grid pune o host;
  -- a que viraria amistosa (seção 5.10) e a amistosa só cancelam.
  v_curta := l.tipo = 'competitiva' and v_grid < v_min;
  v_pune := param('modulo_pi') <> 0 and v_pontos > 0 and l.tipo = 'competitiva' and not v_curta;

  update lobby set estado = 'cancelado', cancelado_por = 'sistema', cancelado_em = now(),
                   fechado_em = now(), sem_codigo_em = now()
  where id = p_lobby;

  perform registrar_lobby(p_lobby, l.nome, 'sem_codigo', l.host_id,
    case when v_pune then format('sem código da sala no início; host perde %s PI', formatar_pi_curto(v_pontos))
         when v_curta then format('sem código da sala no início; grid com %s de %s pilotos, host sem punição', v_grid, v_min)
         else 'sem código da sala no início' end);

  perform notificar_lobby(p_lobby, array['grid', 'fila']::situacao_inscricao[], 'lobby_cancelado',
    format('"%s" foi cancelado: o host não informou o código da sala até o início. Ninguém do grid é punido.', l.nome),
    l.host_id);
  perform notificar(l.host_id, 'lobby_cancelado', p_lobby,
    case when v_pune
      then format('"%s" foi cancelado porque chegou ao início sem o código da sala. Você perdeu %s PI.',
                  l.nome, formatar_pi_curto(v_pontos))
      when v_curta then format('"%s" foi cancelado porque chegou ao início sem o código da sala. Como o grid não tinha os %s pilotos da competitiva, você não perdeu PI.',
                  l.nome, v_min)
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
$function$;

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
begin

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
        format('Informe o código da sala de "%s".', l.nome) || case when v_sem_codigo then sem_codigo_consequencia(l.tipo) else '' end);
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
    -- Multiclasse (seção 55): cada classe dá lugar só à sua fila (sem multiclasse, classe é null).
    for i in
      select x.* from inscricao x
      where x.id in (
        select s.id from (
          select g.id,
                 row_number() over (partition by g.classe order by g.entrou_grid_em desc) as n,
                 (select count(*) from inscricao f
                  where f.lobby_id = l.id and f.situacao = 'fila' and f.classe is not distinct from g.classe) as na_fila
          from inscricao g
          where g.lobby_id = l.id and g.situacao = 'grid'
            and g.presenca_confirmada_em is null
            and g.piloto_id <> l.host_id
        ) s
        where s.n <= s.na_fila)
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
        format('"%s" começa em poucos minutos e a sala está sem código.', l.nome) || sem_codigo_consequencia(l.tipo));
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

revoke execute on function grid_que_pontua(uuid) from public, anon, authenticated;
revoke execute on function sem_codigo_consequencia(tipo_corrida) from public, anon, authenticated;
