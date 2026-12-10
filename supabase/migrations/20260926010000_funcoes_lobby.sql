-- Racing Ignition — ações dos lobbies e relógio (especificação, seção 5)
--
-- Todas as ações travam a linha do lobby (FOR UPDATE) para evitar corridas
-- entre pilotos disputando a mesma vaga. Mensagens de erro vão direto para a tela.

create extension if not exists pg_cron with schema pg_catalog;

-- ---------------------------------------------------------------------------
-- Auxiliares
-- ---------------------------------------------------------------------------

create function usuario_atual() returns uuid
language plpgsql stable as $$
begin
  if auth.uid() is null then
    raise exception 'Faça login para continuar.';
  end if;
  return auth.uid();
end
$$;

-- Trava o lobby e garante que ainda está antes da largada e não foi encerrado.
create function travar_lobby_aberto(p_lobby uuid) returns lobby
language plpgsql security definer set search_path = public as $$
declare
  l lobby;
begin
  select * into l from lobby where id = p_lobby for update;
  if not found then
    raise exception 'Lobby não encontrado.';
  end if;
  if l.estado <> 'agendado' or now() >= l.horario_largada then
    raise exception 'Este lobby já está fechado.';
  end if;
  return l;
end
$$;

create function exigir_host(l lobby) returns void
language plpgsql stable as $$
begin
  if l.host_id is distinct from usuario_atual() then
    raise exception 'Só o host pode fazer isso.';
  end if;
end
$$;

create function notificar(p_usuario uuid, p_tipo text, p_lobby uuid, p_texto text) returns void
language sql security definer set search_path = public as $$
  insert into notificacao (usuario_id, tipo, lobby_id, texto)
  values (p_usuario, p_tipo, p_lobby, p_texto)
$$;

create function notificar_lobby(
  p_lobby uuid, p_situacoes situacao_inscricao[], p_tipo text, p_texto text,
  p_exceto uuid default null
) returns void
language sql security definer set search_path = public as $$
  insert into notificacao (usuario_id, tipo, lobby_id, texto)
  select i.piloto_id, p_tipo, p_lobby, p_texto
  from inscricao i
  where i.lobby_id = p_lobby
    and i.situacao = any (p_situacoes)
    and (p_exceto is null or i.piloto_id <> p_exceto)
$$;

-- Saída do grid (ou perda da vaga) vira DNS? Especificação, seções 5 e 9.
create function saida_gera_dns(l lobby, i inscricao) returns boolean
language sql stable security definer set search_path = public as $$
  select l.tipo = 'competitiva'
     and not i.isento_dns
     and l.horario_largada = l.horario_original  -- após adiamento, saída livre
     and now() >= l.horario_largada - param('saida_sem_penalidade_min_antes') * interval '1 minute'
$$;

-- Preenche vagas livres do grid com a fila, por ordem de chegada. Retorna quantos entraram.
create function promover_fila(p_lobby uuid) returns integer
language plpgsql security definer set search_path = public as $$
declare
  l lobby;
  i inscricao;
  v_livres integer;
  v_promovidos integer := 0;
begin
  select * into l from lobby where id = p_lobby;
  if l.estado <> 'agendado' or now() >= l.horario_largada then
    return 0;
  end if;

  select l.vagas - count(*) into v_livres
  from inscricao where lobby_id = p_lobby and situacao = 'grid';

  for i in
    select * from inscricao
    where lobby_id = p_lobby and situacao = 'fila'
    order by entrou_fila_em
    limit greatest(v_livres, 0)
  loop
    update inscricao set
      situacao = 'grid',
      entrou_grid_em = now(),
      isento_dns = now() > l.horario_largada - param('isencao_fila_min_antes') * interval '1 minute'
    where id = i.id;

    perform notificar(i.piloto_id, 'entrou_no_grid', p_lobby,
      format('Abriu vaga: você entrou no grid de "%s". Não esqueça de confirmar presença.', l.nome));
    v_promovidos := v_promovidos + 1;
  end loop;

  return v_promovidos;
end
$$;

-- ---------------------------------------------------------------------------
-- Ações do piloto e do host (chamadas pelo site)
-- ---------------------------------------------------------------------------

-- Cria o lobby; o host já entra no grid.
create function criar_lobby(
  p_nome            text,
  p_pista           text,
  p_tipo            tipo_corrida,
  p_vagas           integer,
  p_horario_largada timestamptz,
  p_categoria       text    default null,
  p_carro           text    default null,
  p_bop             boolean default true,
  p_regiao          text    default null,
  p_configuracoes   jsonb   default '{}',
  p_codigo_sala     text    default null
) returns uuid
language plpgsql security definer set search_path = public as $$
declare
  v_usuario uuid := usuario_atual();
  v_lobby   uuid;
begin
  if p_horario_largada <= now() then
    raise exception 'O horário da largada precisa ser no futuro.';
  end if;
  if p_tipo = 'competitiva' and (nullif(trim(p_categoria), '') is null or not p_bop) then
    raise exception 'Corrida competitiva exige uma categoria Gr. e BoP ligado.';
  end if;

  insert into lobby (host_id, nome, pista, regiao, tipo, categoria, carro, bop, vagas,
                     configuracoes, horario_largada, horario_original)
  values (v_usuario, trim(p_nome), trim(p_pista), p_regiao, p_tipo,
          nullif(trim(p_categoria), ''),
          case when p_tipo = 'amistosa' then nullif(trim(p_carro), '') end,
          p_bop, p_vagas, coalesce(p_configuracoes, '{}'),
          p_horario_largada, p_horario_largada)
  returning id into v_lobby;

  if nullif(trim(p_codigo_sala), '') is not null then
    insert into lobby_codigo (lobby_id, codigo) values (v_lobby, trim(p_codigo_sala));
  end if;

  insert into inscricao (lobby_id, piloto_id, situacao, entrou_grid_em)
  values (v_lobby, v_usuario, 'grid', now());

  return v_lobby;
end
$$;

create function definir_codigo_sala(p_lobby uuid, p_codigo text) returns void
language plpgsql security definer set search_path = public as $$
declare
  l        lobby := travar_lobby_aberto(p_lobby);
  v_codigo text  := nullif(trim(p_codigo), '');
  v_antigo text;
begin
  perform exigir_host(l);
  if v_codigo is null then
    raise exception 'Informe o código da sala.';
  end if;

  select codigo into v_antigo from lobby_codigo where lobby_id = p_lobby;

  insert into lobby_codigo (lobby_id, codigo) values (p_lobby, v_codigo)
  on conflict (lobby_id) do update set codigo = excluded.codigo, atualizado_em = now();

  if v_antigo is distinct from v_codigo then
    perform notificar_lobby(p_lobby, array['grid']::situacao_inscricao[], 'codigo_sala',
      format('O código da sala de "%s" está disponível.', l.nome), l.host_id);
  end if;
end
$$;

-- Entra no grid se houver vaga; senão, na fila. Retorna onde o piloto ficou.
create function entrar_lobby(p_lobby uuid) returns situacao_inscricao
language plpgsql security definer set search_path = public as $$
declare
  v_usuario  uuid  := usuario_atual();
  l          lobby := travar_lobby_aberto(p_lobby);
  v_ocupadas integer;
  v_situacao situacao_inscricao;
begin
  if exists (select 1 from inscricao
             where lobby_id = p_lobby and piloto_id = v_usuario
               and situacao in ('grid', 'fila')) then
    raise exception 'Você já está neste lobby.';
  end if;

  select count(*) into v_ocupadas
  from inscricao where lobby_id = p_lobby and situacao = 'grid';

  v_situacao := case when v_ocupadas < l.vagas then 'grid' else 'fila' end;

  -- Quem saiu e volta recomeça a inscrição, mas o DNS da saída anterior (gera_dns)
  -- é mantido: na publicação, só vira DNS quem não estiver no grid na largada.
  -- Assim, voltar para a fila não "apaga" uma falta.
  insert into inscricao (lobby_id, piloto_id, situacao, entrou_grid_em, entrou_fila_em)
  values (p_lobby, v_usuario, v_situacao,
          case when v_situacao = 'grid' then now() end,
          case when v_situacao = 'fila' then now() end)
  on conflict (lobby_id, piloto_id) do update set
    situacao               = excluded.situacao,
    entrou_grid_em         = excluded.entrou_grid_em,
    entrou_fila_em         = excluded.entrou_fila_em,
    isento_dns             = false,
    presenca_confirmada_em = null,
    confirmado_por         = null,
    saiu_em                = null;

  return v_situacao;
end
$$;

create function sair_lobby(p_lobby uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_usuario uuid  := usuario_atual();
  l         lobby := travar_lobby_aberto(p_lobby);
  i         inscricao;
begin
  select * into i from inscricao
  where lobby_id = p_lobby and piloto_id = v_usuario and situacao in ('grid', 'fila');
  if not found then
    raise exception 'Você não está neste lobby.';
  end if;

  update inscricao set
    situacao               = 'saiu',
    saiu_em                = now(),
    gera_dns               = i.gera_dns or (i.situacao = 'grid' and saida_gera_dns(l, i)),
    presenca_confirmada_em = null,
    confirmado_por         = null
  where id = i.id;

  if i.situacao = 'grid' then
    perform promover_fila(p_lobby);
  end if;
end
$$;

-- Confirma a presença do próprio piloto ou, se chamado pelo host, de outro piloto do grid.
create function confirmar_presenca(p_lobby uuid, p_piloto uuid default null) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_usuario uuid  := usuario_atual();
  l         lobby := travar_lobby_aberto(p_lobby);
  v_piloto  uuid  := coalesce(p_piloto, v_usuario);
begin
  if v_piloto <> v_usuario and l.host_id <> v_usuario then
    raise exception 'Só o host pode confirmar a presença de outro piloto.';
  end if;
  if now() < l.horario_largada - param('confirmacao_min_antes') * interval '1 minute' then
    raise exception 'A confirmação abre % min antes da largada.', param('confirmacao_min_antes');
  end if;

  update inscricao set
    presenca_confirmada_em = now(),
    confirmado_por = (case when v_piloto = v_usuario then 'piloto' else 'host' end)::origem_confirmacao
  where lobby_id = p_lobby and piloto_id = v_piloto and situacao = 'grid';

  if not found then
    raise exception 'Este piloto não está no grid.';
  end if;
end
$$;

create function adiar_lobby(p_lobby uuid, p_novo_horario timestamptz) returns void
language plpgsql security definer set search_path = public as $$
declare
  l lobby := travar_lobby_aberto(p_lobby);
begin
  perform exigir_host(l);
  if p_novo_horario <= l.horario_largada then
    raise exception 'O novo horário precisa ser depois do atual.';
  end if;

  -- O ciclo de 30 min / 5 min recomeça pelo novo horário.
  update lobby set
    horario_largada      = p_novo_horario,
    aviso_confirmacao_em = null,
    remocao_feita_em     = null
  where id = p_lobby;

  update inscricao set presenca_confirmada_em = null, confirmado_por = null
  where lobby_id = p_lobby and situacao = 'grid';

  perform notificar_lobby(p_lobby, array['grid', 'fila']::situacao_inscricao[], 'lobby_adiado',
    format('"%s" foi adiado. Confira o novo horário.', l.nome), l.host_id);
end
$$;

create function cancelar_lobby(p_lobby uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  l lobby := travar_lobby_aberto(p_lobby);
begin
  perform exigir_host(l);

  update lobby set estado = 'cancelado', cancelado_por = 'host', cancelado_em = now()
  where id = p_lobby;

  perform notificar_lobby(p_lobby, array['grid', 'fila']::situacao_inscricao[], 'lobby_cancelado',
    format('"%s" foi cancelado pelo host.', l.nome), l.host_id);
end
$$;

-- ---------------------------------------------------------------------------
-- Relógio: roda a cada minuto e executa o que venceu (idempotente)
-- ---------------------------------------------------------------------------

create function tick() returns void
language plpgsql security definer set search_path = public as $$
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
      format('O prazo para publicar o resultado de "%s" acabou. A corrida foi para os supervisores.', l.nome));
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
$$;

select cron.schedule('racing-ignition-tick', '* * * * *', 'select public.tick()');

-- ---------------------------------------------------------------------------
-- Permissões: o Supabase libera toda função nova para anon/authenticated por
-- padrão. Fechamos tudo e abrimos só o que o site chama.
-- Migrations seguintes NÃO devem repetir o "revoke ... all functions" (desfaria os
-- grants abaixo): revogam e liberam uma a uma só as funções que criarem.
-- ---------------------------------------------------------------------------

revoke execute on all functions in schema public from public, anon, authenticated;

-- Usadas pelas visões e pelas regras de acesso (RLS)
grant execute on function param(text)            to anon, authenticated;
grant execute on function lobby_tem_codigo(uuid) to anon, authenticated;
grant execute on function eh_supervisor()        to authenticated;

-- Ações do site
grant execute on function criar_lobby(text, text, tipo_corrida, integer, timestamptz,
                                      text, text, boolean, text, jsonb, text) to authenticated;
grant execute on function definir_codigo_sala(uuid, text)      to authenticated;
grant execute on function entrar_lobby(uuid)                   to authenticated;
grant execute on function sair_lobby(uuid)                     to authenticated;
grant execute on function confirmar_presenca(uuid, uuid)       to authenticated;
grant execute on function adiar_lobby(uuid, timestamptz)       to authenticated;
grant execute on function cancelar_lobby(uuid)                 to authenticated;
