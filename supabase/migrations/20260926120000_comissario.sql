-- Racing Ignition — "supervisor" passa a se chamar "comissário" (como nas corridas)
--
-- Só os textos que o piloto vê mudam. Por dentro, o papel continua `supervisor`
-- (enum, colunas, funções e rota), para não mexer em regras já testadas.
-- As funções abaixo foram copiadas do banco (pg_get_functiondef) com os textos trocados.

CREATE OR REPLACE FUNCTION public.definir_supervisor(p_piloto uuid, p_supervisor boolean)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_papel papel_usuario;
begin
  if not exists (select 1 from piloto where id = usuario_atual() and papel = 'administrador') then
    raise exception 'Só administradores podem escolher comissários.';
  end if;

  select papel into v_papel from piloto where id = p_piloto for update;
  if not found then
    raise exception 'Piloto não encontrado.';
  end if;
  if v_papel = 'administrador' then
    raise exception 'Administradores já têm todas as permissões de comissário.';
  end if;

  update piloto
  set papel = (case when p_supervisor then 'supervisor' else 'piloto' end)::papel_usuario
  where id = p_piloto;
end
$function$;

CREATE OR REPLACE FUNCTION public.mudar_para_amistosa(p_corrida uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_usuario uuid := usuario_atual();
  c         corrida;
begin
  if not eh_supervisor() then
    raise exception 'Só comissários podem mudar o tipo da corrida.';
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
$function$;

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
  v_conf     interval := param('confirmacao_min_antes') * interval '1 minute';
  v_remocao  interval := param('remocao_min_antes') * interval '1 minute';
  v_prazo    interval := param('prazo_resultado_horas') * interval '1 hour';
  v_cancelar interval := param('cancelamento_auto_dias') * interval '1 day';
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
      format('A largada de "%s" aconteceu e a fila foi encerrada.', l.nome));
    update inscricao set situacao = 'fila_encerrada' where lobby_id = l.id and situacao = 'fila';
    update lobby set fechado_em = now() where id = l.id;
  end loop;

  -- 48 h após a largada sem resultado: vai para os supervisores
  for l in
    select * from lobby
    where estado = 'agendado' and enviado_supervisor_em is null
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
    where estado = 'agendado' and now() >= horario_largada + v_cancelar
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
