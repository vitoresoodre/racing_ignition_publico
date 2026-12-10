-- Competitiva que larga com menos pilotos que o mínimo vira amistosa na largada (pedido do Vitor
-- em 15/10; seção 5.10 da especificação). Antes ela esperava o resultado (48 h → comissário, 7 dias
-- → cancelada) e só então caía para amistosa, com os DNS valendo. Agora, se o grid que pontua (sem o
-- host que "não pontua") já é menor que `minimo_pilotos_competitiva` na largada, ela vira amistosa:
-- sem PI, sem DNS, resultado opcional e encerramento sozinho 2 h depois, como toda amistosa.
-- Com o grid cheio na largada, nada muda: se faltarem pilotos de fato, o resultado decide (DNS valem).
-- Muda quando o DNS vale: cálculo do PI 4.6 (docs/versoes-pi.md).

update parametros set valor = 4.6 where chave = 'versao_calculo_pi';

alter table lobby add column virou_amistosa_em timestamptz;
comment on column lobby.virou_amistosa_em is
  'Competitiva que largou com menos pilotos que o mínimo e virou amistosa (seção 5.10).';

-- Vira a competitiva em amistosa se o grid que pontua não alcança o mínimo. Devolve se virou.
create function competitiva_curta_vira_amistosa(p_lobby uuid) returns boolean
language plpgsql security definer set search_path = public as $$
declare
  l       lobby;
  v_grid  integer;
  v_min   integer := param('minimo_pilotos_competitiva');
begin
  select * into l from lobby where id = p_lobby for update;
  if not found or l.tipo <> 'competitiva' or exists (select 1 from corrida where lobby_id = p_lobby) then
    return false;
  end if;
  select count(*) into v_grid from inscricao
  where lobby_id = p_lobby and situacao = 'grid' and not coalesce(nao_pontua, false);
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
$$;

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
        format('Informe o código da sala de "%s".', l.nome));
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
    update lobby set remocao_feita_em = now() where id = l.id;
  end loop;

  -- Largada: fecha inscrições e encerra a fila (sem penalidade); corrida em time forma os times
  for l in
    select * from lobby
    where estado = 'agendado' and fechado_em is null and now() >= horario_largada
    for update skip locked
  loop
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

-- A tela do lobby mostra o aviso (coluna nova no fim da visão).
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
    l.virou_amistosa_em
   FROM lobby l
     CROSS JOIN LATERAL ( SELECT count(*) FILTER (WHERE i.situacao = 'grid'::situacao_inscricao) AS inscritos,
            count(*) FILTER (WHERE i.situacao = 'fila'::situacao_inscricao) AS na_fila
           FROM inscricao i
          WHERE i.lobby_id = l.id) c
     CROSS JOIN LATERAL ( SELECT lobby_sem_resultado_obrigatorio(l.*) AS sem_prazo) s;;

-- Competitivas que já largaram com menos pilotos que o mínimo e esperam resultado (ex.: "Spa", 12/10):
-- viram amistosa agora; o tick encerra na próxima volta (já passaram 2 h do início).
select competitiva_curta_vira_amistosa(l.id)
from lobby l
where l.tipo = 'competitiva' and l.estado = 'agendado' and l.encerrado_em is null
  and l.fechado_em is not null
  and not exists (select 1 from corrida c where c.lobby_id = l.id);

revoke execute on function competitiva_curta_vira_amistosa(uuid) from public, anon, authenticated;
