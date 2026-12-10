-- Fila e trava de horário (24/10, pedido do Vitor; seção 59 da especificação).
--
-- Caso real: no "Paddock Exemplo Blue Moon 40" (24/10, 10:00), FW_Speedkid e Ro-Pires1 estavam na fila
-- e no grid de outro lobby às 11:00. A trava pulava os dois a cada vaga, sem avisar, e aos 5 min
-- JonasRB e Torcedor-3 perderam a vaga "para a fila" sem ninguém subir no lugar.
--
-- * fila_pode_subir: quem da fila pode subir para o grid (sem conflito de horário; administrador
--   e etapa de campeonato de fora, como na trava);
-- * agenda_sair_filas (gatilho inscricao_agenda_filas): ao entrar na fila com conflito, aviso
--   agenda_fila_conflito na hora;
-- * promover_fila: ao pular alguém pela trava, aviso agenda_vaga_pulada (uma vez por entrada na fila);
-- * tick: na remoção dos 5 min, conta só quem da fila pode subir (a especificação já dizia que
--   o não confirmado sem substituto continua no grid).
-- promover_fila, agenda_sair_filas e tick partem das definições do banco em 24/10.

create function fila_pode_subir(p_lobby uuid, p_piloto uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select not agenda_vale(p_piloto)
      or exists (select 1 from campeonato_lobby where lobby_id = p_lobby)
      or agenda_conflito(p_piloto, p_lobby) is null
$$;

CREATE OR REPLACE FUNCTION public.promover_fila(p_lobby uuid)
 RETURNS integer
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  l            lobby;
  i            inscricao;
  v_multi      boolean;
  v_limite     integer;
  v_promovidos integer := 0;
  v_outro      uuid;
begin
  select * into l from lobby where id = p_lobby;
  if l.estado <> 'agendado' or now() >= l.horario_largada then
    return 0;
  end if;
  v_multi := lobby_eh_multiclasse(l.configuracoes);
  v_limite := case when v_multi then l.vagas / 2 else l.vagas end;

  for i in
    select * from inscricao
    where lobby_id = p_lobby and situacao = 'fila'
    order by entrou_fila_em
  loop
    -- Multiclasse: cada classe tem metade das vagas e a sua fila.
    if (select count(*) from inscricao g
        where g.lobby_id = p_lobby and g.situacao = 'grid' and (not v_multi or g.classe = i.classe)) >= v_limite then
      continue;
    end if;

    -- Agenda (seção 59): já está no grid de um lobby com horário perto; continua na fila.
    -- Desde 24/10 avisa, uma vez por entrada na fila, que a vaga abriu e ele foi pulado.
    if not fila_pode_subir(p_lobby, i.piloto_id) then
      v_outro := agenda_conflito(i.piloto_id, p_lobby);
      if not exists (select 1 from notificacao n
                     where n.usuario_id = i.piloto_id and n.lobby_id = p_lobby and n.tipo = 'agenda_vaga_pulada'
                       and n.criada_em >= coalesce(i.entrou_fila_em, '-infinity')) then
        perform notificar(i.piloto_id, 'agenda_vaga_pulada', p_lobby,
          format('Abriu vaga em "%s", mas você está no grid de %s, no mesmo horário. Saia de lá para subir; enquanto isso, você continua na fila.',
                 l.nome, agenda_texto(v_outro)));
      end if;
      continue;
    end if;

    update inscricao set
      situacao = 'grid',
      entrou_grid_em = now(),
      isento_dns = now() > l.horario_largada - param('isencao_fila_min_antes') * interval '1 minute',
      presenca_confirmada_em = now(),
      confirmado_por = 'piloto'
    where id = i.id;

    perform notificar(i.piloto_id, 'entrou_no_grid', p_lobby,
      format('Abriu vaga: você entrou no grid de "%s", já com a presença confirmada.', l.nome));
    v_promovidos := v_promovidos + 1;
  end loop;

  return v_promovidos;
end $function$;

CREATE OR REPLACE FUNCTION public.agenda_sair_filas()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  l       lobby;
  f       record;
  v_outro uuid;
begin
  -- Entrou na fila de um lobby que cruza com outro em que está no grid (24/10): avisa na hora
  -- que não vai subir enquanto estiver lá (antes, só a tela dizia).
  if new.situacao = 'fila'
     and (tg_op = 'INSERT' or old.situacao is distinct from 'fila')
     and not fila_pode_subir(new.lobby_id, new.piloto_id) then
    v_outro := agenda_conflito(new.piloto_id, new.lobby_id);
    perform notificar(new.piloto_id, 'agenda_fila_conflito', new.lobby_id,
      format('Você entrou na fila de "%s", mas já está no grid de %s. Enquanto estiver lá, você não sobe para este grid. Saia de lá se quiser a vaga daqui.',
             (select nome from lobby where id = new.lobby_id), agenda_texto(v_outro)));
    return null;
  end if;

  if new.situacao = 'grid'
     and (tg_op = 'INSERT' or old.situacao is distinct from 'grid')
     and agenda_vale(new.piloto_id) then
    select * into l from lobby where id = new.lobby_id;
    for f in
      select i.id, o.id as lobby_id, o.nome
      from inscricao i
      join lobby o on o.id = i.lobby_id
      where i.piloto_id = new.piloto_id and i.situacao = 'fila'
        and o.id <> l.id and o.estado = 'agendado'
        and o.horario_largada < lobby_fim_estimado(l.horario_largada, l.pista, l.configuracoes)
        and l.horario_largada < lobby_fim_estimado(o.horario_largada, o.pista, o.configuracoes)
    loop
      update inscricao set situacao = 'saiu', saiu_em = now() where id = f.id;
      perform notificar(new.piloto_id, 'agenda_saiu_fila', f.lobby_id,
        format('Você saiu da fila de "%s": entrou no grid de "%s", que tem horário perto.', f.nome, l.nome));
    end loop;
  end if;
  return null;
end $function$;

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
                  where f.lobby_id = l.id and f.situacao = 'fila' and f.classe is not distinct from g.classe
                    and fila_pode_subir(l.id, f.piloto_id)) as na_fila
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

revoke execute on function fila_pode_subir(uuid, uuid) from public, anon, authenticated;
