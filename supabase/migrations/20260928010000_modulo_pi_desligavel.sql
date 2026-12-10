-- Racing Ignition — módulo PI desligável
--
-- Pedido do cliente (28/09): sem ranking/PI por enquanto. Nada é apagado; o
-- parâmetro `modulo_pi` liga (1) ou desliga (0) o módulo inteiro.
--
-- Desligado:
-- - O host não envia resultado. O lobby fica "Na pista" depois do início e passa a
--   "Encerrado" sozinho `encerramento_auto_horas` depois (o host pode encerrar antes).
-- - Sem prazo de 48 h (comissário) nem cancelamento automático de 7 dias.
-- - Só lobby amistoso (as regras da competitiva não valem).
-- - O site esconde PI, ranking, resultado e o painel do comissário (só o administrador vê).
-- Ligado: tudo como antes.

insert into parametros (chave, valor, descricao) values
  ('modulo_pi',               0, 'Módulo PI (ranking, resultado, comissário): 1 ligado, 0 desligado'),
  ('encerramento_auto_horas', 2, 'Com o módulo PI desligado: lobby encerra sozinho (h após o início do lobby)');

alter table lobby add column encerrado_em timestamptz;

-- Lobbies competitivos ainda por acontecer viram amistosos.
update lobby set tipo = 'amistosa' where estado = 'agendado' and tipo = 'competitiva';

-- Com o módulo desligado, só lobby amistoso.
create function exigir_amistosa_sem_pi() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.tipo = 'competitiva' and param('modulo_pi') = 0 then
    raise exception 'No momento só há lobbies amistosos.';
  end if;
  return new;
end
$$;

create trigger exigir_amistosa_sem_pi
  before insert or update of tipo on lobby
  for each row execute function exigir_amistosa_sem_pi();

-- Status exibido. Recriada (e não substituída) porque l.* ganhou a coluna encerrado_em.
drop view lobby_status;
create view lobby_status with (security_invoker = true) as
select
  l.*,
  c.inscritos,
  c.na_fila,
  l.horario_largada > l.horario_original as adiado,
  lobby_tem_codigo(l.id) as codigo_informado,
  case
    when l.estado = 'cancelado' then 'cancelado'
    when l.estado = 'publicado' then 'publicado'
    when l.encerrado_em is not null then 'encerrado'
    when param('modulo_pi') = 0
     and now() >= l.horario_largada + param('encerramento_auto_horas') * interval '1 hour'
      then 'encerrado'
    when param('modulo_pi') <> 0
     and now() >= l.horario_largada + param('prazo_resultado_horas') * interval '1 hour'
      then 'com_supervisor'
    when param('modulo_pi') <> 0
     and now() >= l.horario_largada + param('duracao_na_pista_min') * interval '1 minute'
      then 'aguardando_resultado'
    when now() >= l.horario_largada then 'na_pista'
    when c.inscritos >= l.vagas then 'lotado'
    else 'aberto'
  end as status
from lobby l
cross join lateral (
  select
    count(*) filter (where i.situacao = 'grid') as inscritos,
    count(*) filter (where i.situacao = 'fila') as na_fila
  from inscricao i
  where i.lobby_id = l.id
) c;

grant select on lobby_status to authenticated;

-- Host encerra o lobby depois do início (só com o módulo PI desligado).
create function encerrar_lobby(p_lobby uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  l lobby;
begin
  select * into l from lobby where id = p_lobby for update;
  if not found then
    raise exception 'Lobby não encontrado.';
  end if;
  perform exigir_host(l);
  if param('modulo_pi') <> 0 then
    raise exception 'Com o PI ligado, o lobby termina com a publicação do resultado.';
  end if;
  if l.estado <> 'agendado' or l.encerrado_em is not null then
    raise exception 'Este lobby já foi encerrado.';
  end if;
  if now() < l.horario_largada then
    raise exception 'O lobby só pode ser encerrado depois do início. Antes disso, cancele.';
  end if;
  update lobby set encerrado_em = now() where id = p_lobby;
end
$$;

revoke execute on function exigir_amistosa_sem_pi() from public, anon, authenticated;
revoke execute on function encerrar_lobby(uuid)     from public, anon;
grant  execute on function encerrar_lobby(uuid)     to authenticated;

-- Relógio: com o módulo desligado, encerra sozinho e pula o prazo do resultado
-- e o cancelamento automático. Resto igual à versão anterior (20260927040000).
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
begin
  -- 30 min antes: abre a confirmação; avisa se falta o código da sala
  for l in
    select * from lobby
    where estado = 'agendado' and aviso_confirmacao_em is null
      and now() >= horario_largada - v_conf and now() < horario_largada
    for update skip locked
  loop
    perform notificar_lobby(l.id, array['grid']::situacao_inscricao[], 'confirmacao_aberta',
      format('A confirmação de presença de "%s" está aberta.', l.nome));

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

  -- Largada: fecha inscrições e encerra a fila (sem penalidade)
  for l in
    select * from lobby
    where estado = 'agendado' and fechado_em is null and now() >= horario_largada
    for update skip locked
  loop
    perform notificar_lobby(l.id, array['fila']::situacao_inscricao[], 'fila_encerrada',
      format('O lobby "%s" começou e a fila foi encerrada.', l.nome));
    update inscricao set situacao = 'fila_encerrada' where lobby_id = l.id and situacao = 'fila';
    update lobby set fechado_em = now() where id = l.id;
  end loop;

  -- Módulo PI desligado: o lobby encerra sozinho, sem resultado.
  if not v_pi then
    update lobby set encerrado_em = now()
    where estado = 'agendado' and encerrado_em is null
      and now() >= horario_largada + v_encerrar;
    return;
  end if;

  -- 48 h após a largada sem resultado: vai para os supervisores
  for l in
    select * from lobby
    where estado = 'agendado' and encerrado_em is null and enviado_supervisor_em is null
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
