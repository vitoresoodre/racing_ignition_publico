-- Corrida de Liga (15/11, pedido do Vitor; seção 38.17 da especificação).
--
-- A etapa de campeonato do paddock (lobby em campeonato_lobby) é a corrida de "Liga":
-- continua sem PI (tipo amistosa no banco, como na seção 38), mas o host lança o grid de
-- largada (a classificação, seção 46) e o resultado final, como na competitiva.
-- * lobby_eh_liga(lobby): a etapa de campeonato.
-- * anexar_print (de 20261027000000_f1_varias_corridas.sql) aceita o print da classificação na Liga.
-- * publicar_resultado (de 20261113020000_carro_livre_destaque.sql) aceita a posição de largada
--   e o tempo da pole na Liga. Nada muda no PI: a Liga segue com modo_pi = 'nenhum'.
-- * contestar_resultado (de 20261002010000_competitiva_admin_sem_pi.sql): a Liga também é
--   contestada, no mesmo prazo; o comissário corrige o resultado e a tabela do campeonato muda.
--   O incidente na Liga já pune por posições (tabela da seção 26.14, corrida sem PI).

create or replace function lobby_eh_liga(p_lobby uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from campeonato_lobby where lobby_id = p_lobby);
$$;
revoke execute on function lobby_eh_liga(uuid) from public, anon;
grant execute on function lobby_eh_liga(uuid) to authenticated, service_role;

create or replace function anexar_print(p_lobby uuid, p_caminho text, p_tipo text default 'resultado') returns uuid
language plpgsql security definer set search_path = public as $$
declare
  l    lobby;
  v_id uuid;
begin
  select * into l from lobby where id = p_lobby for update;
  if not found then
    raise exception 'Lobby não encontrado.';
  end if;
  if not print_tipo_valido(l, p_tipo) then
    raise exception 'Tipo de print inválido.';
  end if;
  if not pode_enviar_print(p_lobby) then
    raise exception 'Só o host ou um comissário pode enviar o print.';
  end if;
  if l.estado = 'cancelado' then
    raise exception 'Este lobby foi cancelado.';
  end if;
  if not print_permitido(l) then
    raise exception 'O print do resultado é só para lobbies competitivos.';
  end if;
  if p_tipo = 'classificacao' then
    if l.tipo <> 'competitiva' and not lobby_eh_liga(l.id) then
      raise exception 'O print da classificação é só para lobbies competitivos e de Liga.';
    end if;
    if not pode_classificacao() then
      raise exception 'A classificação ainda não está liberada para você.';
    end if;
  end if;
  if now() < l.horario_largada then
    raise exception 'O print só pode ser enviado depois do início do lobby.';
  end if;
  if lobby_da_pasta(p_caminho) is distinct from p_lobby or p_caminho !~ '\.jpg$' then
    raise exception 'Caminho do print inválido.';
  end if;
  if not exists (select 1 from storage.objects where bucket_id = 'prints-resultado' and name = p_caminho) then
    raise exception 'O arquivo do print não foi encontrado. Envie de novo.';
  end if;
  if (select count(*) from print_resultado where lobby_id = p_lobby and tipo = p_tipo and apagado_em is null)
     >= param('prints_max') then
    raise exception 'No máximo % prints por corrida.', param('prints_max');
  end if;

  insert into print_resultado (lobby_id, caminho, enviado_por, tipo)
  values (p_lobby, p_caminho, usuario_atual(), p_tipo)
  returning id into v_id;
  return v_id;
end
$$;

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
     and not exists (select 1 from print_resultado where lobby_id = p_lobby and tipo = 'resultado' and apagado_em is null) then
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
                                 posicao_largada, tempo_classificacao_ms, motivo_dsq)
  select c.id, x.piloto_id, trim(x.nome),
         case when coalesce(x.status, 'FIN') = 'DNS' then null else x.posicao end,
         coalesce(x.status, 'FIN'),
         x.melhor_volta_ms,
         -- Classificação (seção 46): quem não largou não tem posição de largada.
         case when coalesce(x.status, 'FIN') = 'DNS' then null else x.posicao_largada end,
         case when coalesce(x.status, 'FIN') = 'DNS' then null else x.tempo_classificacao_ms end,
         -- Motivo do DSQ (seção 75): só no DSQ, texto curto.
         case when x.status = 'DSQ' then nullif(left(btrim(coalesce(x.motivo_dsq, '')), 80), '') end
  from jsonb_to_recordset(p_linhas) as x(
    piloto_id uuid, nome text, posicao integer, status status_resultado, melhor_volta_ms integer,
    posicao_largada integer, tempo_classificacao_ms integer, motivo_dsq text);

  if exists (select 1 from resultado_corrida
             where corrida_id = c.id and status = 'FIN' and posicao is null) then
    raise exception 'Informe a posição de todos que terminaram (FIN).';
  end if;
  if exists (select 1 from resultado_corrida
             where corrida_id = c.id and status = 'FIN'
             group by posicao having count(*) > 1) then
    raise exception 'Há posição repetida entre os que terminaram (FIN).';
  end if;

  -- Classificação (seção 46): opcional, só na competitiva e na Liga (seção 38.17); ou vem de todos que largaram, ou de ninguém.
  if exists (select 1 from resultado_corrida
             where corrida_id = c.id and (posicao_largada is not null or tempo_classificacao_ms is not null)) then
    if l.tipo <> 'competitiva' and not lobby_eh_liga(l.id) then
      raise exception 'A classificação só entra em corrida competitiva ou de Liga.';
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
                        and (i.situacao = 'grid' or i.gera_dns or i.liberado_resultado_em is not null))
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
                        and (i.situacao = 'grid' or i.liberado_resultado_em is not null))
    limit 1;
    if v_problema is not null then
      raise exception '%', v_problema;
    end if;
  end if;

  -- Multiclasse (seção 55): a classe vem da inscrição; a posição e a largada passam a ser dentro
  -- da classe (dois vencedores e duas poles). A ordem geral, como no GT7, fica em posicao_geral.
  if lobby_eh_multiclasse(l.configuracoes) then
    update resultado_corrida r set classe = i.classe
    from inscricao i
    where r.corrida_id = c.id and i.lobby_id = p_lobby and i.piloto_id = r.piloto_id;
    update resultado_corrida r set posicao_geral = r.posicao, posicao = s.n
    from (select id, row_number() over (partition by classe order by posicao) as n
          from resultado_corrida where corrida_id = c.id and posicao is not null) s
    where r.id = s.id;
    update resultado_corrida r set posicao_largada_geral = r.posicao_largada, posicao_largada = s.n
    from (select id, row_number() over (partition by classe order by posicao_largada) as n
          from resultado_corrida where corrida_id = c.id and posicao_largada is not null) s
    where r.id = s.id;
  end if;

  -- Tipo final (seção 7): competitiva só com o mínimo de pilotos com conta, sem contar DNS.
  -- Multiclasse: basta uma classe chegar ao mínimo (a outra fica só com os DNS).
  select coalesce(max(n), 0) into v_correram from (
    select count(*) as n
    from resultado_corrida
    where corrida_id = c.id and status <> 'DNS' and piloto_id is not null
    group by classe) s;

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
      and (v_modo = 'nenhum' or (v_modo = 'so_dns' and r.status <> 'DNS')
           or (v_modo = 'completo' and r.status <> 'DNS' and not multiclasse_classe_vale(c.id, r.classe)));
  end if;

  return c.id;
end
$function$;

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
  if (l.tipo <> 'competitiva' and not lobby_eh_liga(l.id)) or c.tipo_mudado_por_supervisor then
    raise exception 'Só corridas competitivas e de Liga podem ser contestadas.';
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
