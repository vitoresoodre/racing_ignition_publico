-- Racing Ignition — competitiva de teste do administrador com o módulo PI desligado
--
-- Regra "o administrador vê e pode tudo": com modulo_pi = 0, o administrador pode
-- criar lobby competitivo (os outros continuam só com amistoso). A corrida segue as
-- regras da competitiva (print obrigatório para o host, contestação), mas a
-- publicação não calcula PI nem DNS enquanto o módulo estiver desligado.

create or replace function exigir_amistosa_sem_pi() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.tipo = 'competitiva' and param('modulo_pi') = 0 and not eh_administrador() then
    raise exception 'No momento só há lobbies amistosos.';
  end if;
  return new;
end
$$;

-- Igual à versão de 20261002000000, sem PI nem DNS com o módulo desligado.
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


-- Igual à versão de 20261002000000, sem barrar pelo módulo: com ele desligado, só
-- existe competitiva criada pelo administrador, e quem correu pode contestá-la.
create or replace function contestar_resultado(p_lobby uuid, p_tipo tipo_contestacao, p_motivo text) returns uuid
language plpgsql security definer set search_path = public as $$
declare
  v_usuario uuid := usuario_atual();
  v_motivo  text := nullif(regexp_replace(trim(coalesce(p_motivo, '')), '\s+', ' ', 'g'), '');
  l         lobby;
  c         corrida;
  v_id      uuid;
begin
  select * into l from lobby where id = p_lobby;
  select * into c from corrida where lobby_id = p_lobby;
  if c.id is null then
    raise exception 'Esta corrida não tem resultado publicado.';
  end if;
  if l.tipo <> 'competitiva' or c.tipo_mudado_por_supervisor then
    raise exception 'Só corridas competitivas podem ser contestadas.';
  end if;
  if l.host_id = v_usuario then
    raise exception 'O host não contesta o resultado da própria corrida: corrija o resultado.';
  end if;
  if not exists (select 1 from resultado_corrida where corrida_id = c.id and piloto_id = v_usuario) then
    raise exception 'Só quem está no resultado pode contestar.';
  end if;
  if now() > c.publicado_em + param('contestacao_prazo_horas') * interval '1 hour' then
    raise exception 'O prazo para contestar (% h após a publicação) acabou.', param('contestacao_prazo_horas');
  end if;
  if v_motivo is null then
    raise exception 'Explique o motivo da contestação.';
  end if;
  if char_length(v_motivo) > param('contestacao_texto_max') then
    raise exception 'O motivo pode ter no máximo % caracteres.', param('contestacao_texto_max');
  end if;
  if exists (select 1 from contestacao where corrida_id = c.id and piloto_id = v_usuario and estado = 'aberta') then
    raise exception 'Você já tem uma contestação aberta nesta corrida.';
  end if;

  insert into contestacao (corrida_id, piloto_id, tipo, motivo)
  values (c.id, v_usuario, p_tipo, v_motivo)
  returning id into v_id;

  insert into notificacao (usuario_id, tipo, lobby_id, texto)
  select p.id, 'contestacao_nova', p_lobby,
         format('Nova contestação no resultado de "%s".', l.nome)
  from piloto p
  where p.papel in ('supervisor', 'administrador');

  return v_id;
end
$$;

