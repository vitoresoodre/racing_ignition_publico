-- Votação dos comissários no incidente de corrida (31/10, pedido do Vitor; seção 26.13 da especificação).
--
-- Antes um comissário decidia o incidente sozinho (decidir_incidente). Agora os comissários e o
-- administrador votam, cada um com a justificativa: procedente (com a punição que sugere) ou não.
--   - Votam os comissários e administradores ativos, menos quem foi o host ou estava no grid daquela
--     corrida (o administrador vota mesmo assim, como já decidia) e menos quem abriu ou foi apontado.
--   - Maioria dos aptos decide na hora: com 5 aptos, 3 votos para um lado (aptos ÷ 2 + 1).
--   - Procedente: vale a punição mais votada entre os votos procedentes; no empate, a mais leve
--     (advertência < pontos de PI < posições < DSQ; no mesmo tipo, o menor valor).
--   - Depois de `incidente_votacao_horas` (48) sem maioria, decide a maioria de quem votou; empate ou
--     nenhum voto fica para o administrador, que recebe um aviso.
--   - O administrador pode "Decidir como administrador" a qualquer momento (decidir_incidente), o que
--     encerra a votação.
--   - O voto não muda e só aparece para os outros comissários depois que eles votam (o
--     administrador vê tudo). Os pilotos (quem abriu e o apontado) veem, depois da decisão, o placar e
--     as justificativas sem o nome de quem votou.
--   - Maioria formada que não dá para aplicar (ex.: penalidade antes do resultado publicado) fica
--     aberta com o motivo em incidente.votacao_erro; a tarefa tenta de novo a cada 10 min.
-- Parâmetro modulo_votacao_incidente (1 = votação; 0 = como antes, um comissário decide).
--
-- decidir_incidente vira um invólucro de incidente_aplicar (o corpo de 20261015030000, sem as
-- conferências de quem decide e com a origem da decisão).

insert into parametros (chave, valor, descricao) values
  ('modulo_votacao_incidente', 1, 'Incidente decidido por votação dos comissários: 1 votação, 0 um comissário decide (seção 26.13)'),
  ('incidente_votacao_horas', 48, 'Horas da votação do incidente; depois, decide a maioria de quem votou (seção 26.13)');

-- ---------------------------------------------------------------------------
-- 1. Tabelas
-- ---------------------------------------------------------------------------

alter table incidente
  add column decisao_origem text check (decisao_origem in ('comissario', 'administrador', 'votacao')),
  add column votacao_erro text,
  add column votacao_impasse_em timestamptz;
update incidente set decisao_origem = 'comissario' where estado <> 'aberto';
comment on column incidente.decisao_origem is 'Como saiu a decisão: comissário sozinho (antes de 31/10), administrador ou votação (seção 26.13).';
comment on column incidente.votacao_erro is 'Maioria formada que não pôde ser aplicada, com o motivo; tenta de novo (seção 26.13).';
comment on column incidente.votacao_impasse_em is 'Quando o administrador foi avisado de que a votação precisa do desempate dele.';

create table incidente_voto (
  id            bigint generated always as identity primary key,
  incidente_id  uuid not null references incidente (id) on delete cascade,
  votante_id    uuid not null references piloto (id) on delete cascade,
  decisao       estado_incidente not null check (decisao <> 'aberto'),
  posicoes      smallint check (posicoes between 1 and 30),
  pontos_pi     numeric(6,2) check (pontos_pi > 0),
  justificativa text not null,
  criado_em     timestamptz not null default now(),
  unique (incidente_id, votante_id),
  check ((decisao = 'penalidade') = (posicoes is not null or pontos_pi is not null)
         and not (posicoes is not null and pontos_pi is not null))
);
create index incidente_voto_votante on incidente_voto (votante_id);

alter table incidente_voto enable row level security;
-- Direto na tabela, só o próprio voto (e o administrador). O resto passa por incidente_votacao().
create policy leitura on incidente_voto for select to authenticated using (
  votante_id = (select auth.uid()) or (select eh_administrador()));
grant select on incidente_voto to authenticated;

-- ---------------------------------------------------------------------------
-- 2. Quem vota
-- ---------------------------------------------------------------------------

create function incidente_aptos(p_incidente uuid) returns uuid[]
language sql stable security definer set search_path = public as $$
  select coalesce(array_agg(p.id order by p.id), '{}')
  from incidente k
  join lobby l on l.id = k.lobby_id
  join piloto p on p.papel in ('supervisor', 'administrador') and p.removido_em is null
  where k.id = p_incidente
    and p.id not in (k.autor_id, k.apontado_id)
    and (p.papel = 'administrador'
         or not (l.host_id = p.id
                 or exists (select 1 from inscricao i where i.lobby_id = l.id and i.piloto_id = p.id and i.situacao = 'grid')))
$$;

-- ---------------------------------------------------------------------------
-- 3. Aplicar a decisão (corpo de decidir_incidente de 20261015030000)
-- ---------------------------------------------------------------------------

create function incidente_aplicar(p_incidente uuid, p_decisao estado_incidente, p_resposta text,
                                  p_posicoes integer, p_pontos numeric, p_por uuid, p_origem text) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_resposta text := nullif(regexp_replace(trim(coalesce(p_resposta, '')), '\s+', ' ', 'g'), '');
  k          incidente;
  l          lobby;
  c          corrida;
  r          resultado_corrida;
  v_antes    jsonb;
  v_fin      uuid[];
  v_pos      integer[];
  v_i        integer;
  v_destino  integer;
  v_pontos   numeric(6,2);
  v_mexe     boolean := false;   -- muda o resultado (posições ou DSQ)
  v_nome     text;
  v_apontado text;
  v_recurso  text := '';
begin
  select * into k from incidente where id = p_incidente for update;
  if not found then
    raise exception 'Incidente não encontrado.';
  end if;
  if k.estado <> 'aberto' then
    raise exception 'Este incidente já foi decidido.';
  end if;
  if p_decisao = 'aberto' then
    raise exception 'Escolha a decisão.';
  end if;
  select * into l from lobby where id = k.lobby_id;
  if v_resposta is null then
    raise exception 'Escreva a resposta para os pilotos.';
  end if;
  if p_decisao = 'penalidade' and (p_posicoes is null) = (p_pontos is null) then
    raise exception 'Na penalidade, informe as posições ou os pontos de PI que o piloto perde.';
  end if;
  if p_decisao <> 'penalidade' and (p_posicoes is not null or p_pontos is not null) then
    raise exception 'Posições e pontos só na penalidade.';
  end if;

  if p_decisao in ('penalidade', 'dsq') then
    -- Mexe na corrida: trava a fila do PI antes da linha da corrida (mesma ordem de publicar_resultado).
    perform travar_fila_pi();
    select * into c from corrida where lobby_id = l.id for update;
    if not found then
      raise exception 'Aguarde o resultado ser publicado para aplicar a penalidade.';
    end if;
    select * into r from resultado_corrida where corrida_id = c.id and piloto_id = k.apontado_id;
    if not found then
      raise exception 'O piloto apontado não está no resultado desta corrida.';
    end if;
    select jsonb_agg(to_jsonb(x) - 'id' - 'corrida_id' order by x.posicao nulls last) into v_antes
    from resultado_corrida x where x.corrida_id = c.id;
  end if;

  if p_decisao = 'dsq' then
    if r.status in ('DNS', 'DSQ') then
      raise exception 'O piloto já está como % no resultado.', r.status;
    end if;
    update resultado_corrida set status = 'DSQ' where id = r.id;
    v_mexe := true;
  elsif p_decisao = 'penalidade' and p_posicoes is not null then
    if p_posicoes < 1 or p_posicoes > 30 then
      raise exception 'Perder de 1 a 30 posições.';
    end if;
    if r.status <> 'FIN' then
      raise exception 'Perder posições só vale para quem terminou (FIN). Use DSQ ou pontos de PI.';
    end if;
    -- Desce o piloto entre os que terminaram; os que estavam abaixo sobem uma posição cada.
    select array_agg(piloto_id order by posicao), array_agg(posicao order by posicao) into v_fin, v_pos
    from resultado_corrida where corrida_id = c.id and status = 'FIN';
    v_i := array_position(v_fin, k.apontado_id);
    v_destino := least(v_i + p_posicoes, cardinality(v_fin));
    if v_destino = v_i then
      raise exception 'O piloto já é o último dos que terminaram.';
    end if;
    v_fin := v_fin[1:v_i - 1] || v_fin[v_i + 1:v_destino] || k.apontado_id || v_fin[v_destino + 1:];
    -- As posições dos que terminaram ficam as mesmas; muda quem ocupa cada uma.
    for v_i in 1 .. cardinality(v_fin) loop
      update resultado_corrida set posicao = v_pos[v_i]
      where corrida_id = c.id and piloto_id = v_fin[v_i] and status = 'FIN';
    end loop;
    v_mexe := true;
  elsif p_decisao = 'penalidade' then
    v_pontos := round(p_pontos, 2);
    if v_pontos <= 0 or v_pontos > param('incidente_pontos_max') then
      raise exception 'Tirar de 0,01 a % pontos de PI.', param('incidente_pontos_max')::integer;
    end if;
    if c.tipo_final <> 'competitiva' or c.modo_pi <> 'completo' then
      raise exception 'Perder PI só vale em competitiva que valeu PI. Use advertência, posições ou DSQ.';
    end if;
    insert into pi_evento (tipo, apos_ordem, pi_inicial, piloto_id, valor, incidente_id)
    values ('conduta', c.ordem, 0, k.apontado_id, -v_pontos, k.id);
    -- Corrida já processada: refaz a fila a partir dela, para o evento entrar na ordem certa.
    if c.pi_processado_em is not null then
      perform pi_desfazer_desde(c.ordem);
    end if;
  end if;

  if v_mexe then
    if c.modo_pi <> 'nenhum' then
      perform pi_desfazer_desde(c.ordem);
    end if;
    -- Na votação (sem p_por), o registro da correção fica com quem deu o último voto.
    insert into log_edicao_resultado (corrida_id, usuario_id, acao, antes, depois)
    values (c.id, coalesce(p_por, (select votante_id from incidente_voto where incidente_id = k.id order by id desc limit 1)),
            'correcao', v_antes,
            (select jsonb_agg(to_jsonb(x) - 'id' - 'corrida_id' order by x.posicao nulls last)
             from resultado_corrida x where x.corrida_id = c.id));
  end if;

  update incidente set estado = p_decisao, decidido_por = p_por, decidido_em = now(), resposta = v_resposta,
                       posicoes = case when p_decisao = 'penalidade' then p_posicoes end,
                       pontos_pi = case when p_decisao = 'penalidade' then v_pontos end,
                       decisao_origem = p_origem, votacao_erro = null
  where id = k.id;

  v_nome := case
    when p_decisao = 'incidente_corrida' then 'improcedente (incidente de corrida, sem culpado)'
    when p_decisao = 'advertencia' then 'procedente, com advertência'
    when p_decisao = 'dsq' then 'procedente, DSQ na corrida'
    when p_posicoes is not null then format('procedente, perde %s %s', p_posicoes,
                                            case when p_posicoes = 1 then 'posição' else 'posições' end)
    else format('procedente, perde %s PI', formatar_pi(v_pontos, false))
  end;
  select psn_id into v_apontado from piloto where id = k.apontado_id;
  if p_decisao <> 'incidente_corrida' then
    v_recurso := format(' Discorda? Peça recurso em até %s dias pelo e-mail ignitionracing769@gmail.com.',
                        param('recurso_prazo_dias')::integer);
  end if;

  insert into notificacao (usuario_id, tipo, lobby_id, texto) values
    (k.autor_id, 'incidente_decidido', l.id,
     format('Incidente que você abriu em "%s" contra %s: %s. %s', l.nome, v_apontado, v_nome, v_resposta)),
    (k.apontado_id, 'incidente_decidido', l.id,
     format('Incidente em "%s" envolvendo você: %s. %s%s', l.nome, v_nome, v_resposta, v_recurso));
end
$$;

-- ---------------------------------------------------------------------------
-- 4. Decidir direto: o administrador (com a votação) ou o comissário (sem ela, como antes)
-- ---------------------------------------------------------------------------

drop function decidir_incidente(uuid, estado_incidente, text, integer, numeric);

create function decidir_incidente(p_incidente uuid, p_decisao estado_incidente, p_resposta text,
                                  p_posicoes integer default null, p_pontos numeric default null) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_usuario uuid := usuario_atual();
  l         lobby;
begin
  if coalesce(param('modulo_votacao_incidente'), 0) >= 1 then
    if not eh_administrador() then
      raise exception 'O incidente é decidido pela votação dos comissários. Vote no painel.';
    end if;
  else
    if not eh_supervisor() then
      raise exception 'Só um comissário pode decidir o incidente.';
    end if;
    select l2.* into l from lobby l2 join incidente k on k.lobby_id = l2.id where k.id = p_incidente;
    if not eh_administrador()
       and (l.host_id = v_usuario
            or exists (select 1 from inscricao where lobby_id = l.id and piloto_id = v_usuario and situacao = 'grid')) then
      raise exception 'Você correu nesta corrida: outro comissário ou o administrador decide.';
    end if;
  end if;
  if char_length(coalesce(p_resposta, '')) > param('incidente_texto_max') then
    raise exception 'A resposta pode ter no máximo % caracteres.', param('incidente_texto_max');
  end if;
  perform incidente_aplicar(p_incidente, p_decisao, p_resposta, p_posicoes, p_pontos, v_usuario,
                            case when eh_administrador() then 'administrador' else 'comissario' end);
end
$$;

-- ---------------------------------------------------------------------------
-- 5. Apurar a votação: decide se há maioria (ou se o prazo acabou)
-- ---------------------------------------------------------------------------

-- Devolve a decisão tomada (estado) ou null se continua aberta.
create function incidente_apurar(p_incidente uuid) returns text
language plpgsql security definer set search_path = public as $$
declare
  k         incidente;
  v_aptos   uuid[];
  v_maioria integer;
  v_favor   integer;
  v_contra  integer;
  v_prazo   boolean;
  v         incidente_voto;
  v_proc    boolean;
  v_resposta text;
begin
  select * into k from incidente where id = p_incidente for update;
  if not found or k.estado <> 'aberto' then
    return null;
  end if;
  v_aptos := incidente_aptos(k.id);
  v_maioria := cardinality(v_aptos) / 2 + 1;
  select count(*) filter (where decisao <> 'incidente_corrida'), count(*) filter (where decisao = 'incidente_corrida')
    into v_favor, v_contra
  from incidente_voto where incidente_id = k.id;
  v_prazo := now() >= k.criada_em + param('incidente_votacao_horas') * interval '1 hour';

  if v_contra >= v_maioria or v_favor >= v_maioria then
    v_proc := v_favor >= v_maioria;
  elsif v_prazo and v_favor <> v_contra then
    v_proc := v_favor > v_contra;
  else
    -- Todos votaram (ou o prazo acabou) sem maioria: o administrador desempata; avisa uma vez.
    if k.votacao_impasse_em is null
       and (v_prazo or v_favor + v_contra >= cardinality(v_aptos)) then
      insert into notificacao (usuario_id, tipo, lobby_id, texto, url)
      select p.id, 'incidente_impasse', k.lobby_id,
             format('Votação do incidente empatada (%s a %s): decida como administrador no painel.', v_favor, v_contra), '/comissario'
      from piloto p where p.papel = 'administrador' and p.removido_em is null;
      update incidente set votacao_impasse_em = now() where id = k.id;
    end if;
    return null;
  end if;

  if v_proc then
    -- A punição mais votada entre os procedentes; no empate, a mais leve.
    select x.* into v from incidente_voto x
    join (select decisao, posicoes, pontos_pi, count(*) as n from incidente_voto
          where incidente_id = k.id and decisao <> 'incidente_corrida'
          group by decisao, posicoes, pontos_pi) g
      on g.decisao = x.decisao and g.posicoes is not distinct from x.posicoes and g.pontos_pi is not distinct from x.pontos_pi
    where x.incidente_id = k.id
    order by g.n desc,
             case when x.decisao = 'advertencia' then 1 when x.pontos_pi is not null then 2
                  when x.posicoes is not null then 3 else 4 end,
             coalesce(x.pontos_pi, x.posicoes, 0),
             x.id
    limit 1;
  else
    v.decisao := 'incidente_corrida';
  end if;
  v_resposta := format('Decisão por votação dos comissários: %s por %s a %s. Os motivos de cada voto estão na página do lobby.',
                       case when v_proc then 'procedente' else 'improcedente' end,
                       greatest(v_favor, v_contra), least(v_favor, v_contra));

  begin
    perform incidente_aplicar(k.id, v.decisao, v_resposta, v.posicoes, v.pontos_pi, null, 'votacao');
  exception when others then
    update incidente set votacao_erro = sqlerrm where id = k.id;
    return null;
  end;
  return v.decisao::text;
end
$$;

-- ---------------------------------------------------------------------------
-- 6. Votar
-- ---------------------------------------------------------------------------

-- Devolve a decisão, se o voto fechou a votação (null = continua aberta).
create function votar_incidente(p_incidente uuid, p_decisao estado_incidente, p_justificativa text,
                                p_posicoes integer default null, p_pontos numeric default null) returns text
language plpgsql security definer set search_path = public as $$
declare
  v_usuario uuid := usuario_atual();
  v_texto   text := nullif(regexp_replace(trim(coalesce(p_justificativa, '')), '\s+', ' ', 'g'), '');
  k         incidente;
begin
  if coalesce(param('modulo_votacao_incidente'), 0) < 1 then
    raise exception 'A votação do incidente não está ligada.';
  end if;
  if not eh_supervisor() then
    raise exception 'Só os comissários votam no incidente.';
  end if;
  select * into k from incidente where id = p_incidente for update;
  if not found then
    raise exception 'Incidente não encontrado.';
  end if;
  if k.estado <> 'aberto' then
    raise exception 'Este incidente já foi decidido.';
  end if;
  if not (v_usuario = any (incidente_aptos(k.id))) then
    raise exception 'Você correu nesta corrida ou está no incidente: não vota neste.';
  end if;
  if exists (select 1 from incidente_voto where incidente_id = k.id and votante_id = v_usuario) then
    raise exception 'Você já votou neste incidente.';
  end if;
  if p_decisao is null or p_decisao = 'aberto' then
    raise exception 'Escolha o seu voto.';
  end if;
  if v_texto is null then
    raise exception 'Escreva por que você considera procedente ou não.';
  end if;
  if char_length(v_texto) > param('incidente_texto_max') then
    raise exception 'A justificativa pode ter no máximo % caracteres.', param('incidente_texto_max');
  end if;
  if p_decisao = 'penalidade' and (p_posicoes is null) = (p_pontos is null) then
    raise exception 'Na penalidade, informe as posições ou os pontos de PI que o piloto perde.';
  end if;
  if p_decisao <> 'penalidade' and (p_posicoes is not null or p_pontos is not null) then
    raise exception 'Posições e pontos só na penalidade.';
  end if;
  if p_posicoes is not null and p_posicoes not between 1 and 30 then
    raise exception 'Perder de 1 a 30 posições.';
  end if;
  if p_pontos is not null and (round(p_pontos, 2) <= 0 or p_pontos > param('incidente_pontos_max')) then
    raise exception 'Tirar de 0,01 a % pontos de PI.', param('incidente_pontos_max')::integer;
  end if;

  insert into incidente_voto (incidente_id, votante_id, decisao, posicoes, pontos_pi, justificativa)
  values (k.id, v_usuario, p_decisao, p_posicoes, round(p_pontos, 2), v_texto);
  return incidente_apurar(k.id);
end
$$;

-- ---------------------------------------------------------------------------
-- 7. Ler a votação (painel do comissário e página do lobby)
-- ---------------------------------------------------------------------------

-- Comissário: o placar sempre; os votos com o nome depois de votar (o administrador, sempre).
-- Quem abriu e o apontado: depois da decisão, o placar e os votos sem o nome.
create function incidente_votacao(p_incidente uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_usuario uuid := usuario_atual();
  k         incidente;
  v_aptos   uuid[];
  v_votei   boolean;
  v_com_nome boolean;
  v_lista   boolean;
begin
  select * into k from incidente where id = p_incidente;
  if not found then
    raise exception 'Incidente não encontrado.';
  end if;
  if not (eh_supervisor() or (k.estado <> 'aberto' and v_usuario in (k.autor_id, k.apontado_id))) then
    raise exception 'Sem acesso a esta votação.';
  end if;
  v_aptos := incidente_aptos(k.id);
  v_votei := exists (select 1 from incidente_voto where incidente_id = k.id and votante_id = v_usuario);
  v_com_nome := eh_administrador() or (eh_supervisor() and (v_votei or k.estado <> 'aberto'));
  v_lista := v_com_nome or k.estado <> 'aberto';
  return jsonb_build_object(
    'aptos', cardinality(v_aptos),
    'maioria', cardinality(v_aptos) / 2 + 1,
    'votos', (select count(*) from incidente_voto where incidente_id = k.id),
    'a_favor', (select count(*) from incidente_voto where incidente_id = k.id and decisao <> 'incidente_corrida'),
    'contra', (select count(*) from incidente_voto where incidente_id = k.id and decisao = 'incidente_corrida'),
    'eu_votei', v_votei,
    'posso_votar', eh_supervisor() and k.estado = 'aberto' and not v_votei and v_usuario = any (v_aptos),
    'prazo', k.criada_em + param('incidente_votacao_horas') * interval '1 hour',
    'erro', k.votacao_erro,
    'origem', k.decisao_origem,
    'lista', case when v_lista then coalesce((
      select jsonb_agg(jsonb_build_object(
               'votante', case when v_com_nome then p.psn_id end,
               'decisao', x.decisao, 'posicoes', x.posicoes, 'pontos_pi', x.pontos_pi,
               'justificativa', x.justificativa) order by x.id)
      from incidente_voto x join piloto p on p.id = x.votante_id
      where x.incidente_id = k.id), '[]'::jsonb) else '[]'::jsonb end);
end
$$;

-- ---------------------------------------------------------------------------
-- 8. Relógio: prazo da votação e nova tentativa de aplicar
-- ---------------------------------------------------------------------------

create function incidente_votacao_tick() returns void
language plpgsql security definer set search_path = public as $$
declare
  v_id uuid;
begin
  if coalesce(param('modulo_votacao_incidente'), 0) < 1 then
    return;
  end if;
  for v_id in select id from incidente where estado = 'aberto' order by criada_em loop
    perform incidente_apurar(v_id);
  end loop;
end
$$;

select cron.schedule('racing-ignition-votacao-incidente', '*/10 * * * *', 'select public.incidente_votacao_tick()');

-- ---------------------------------------------------------------------------
-- Permissões
-- ---------------------------------------------------------------------------

revoke execute on function incidente_aptos(uuid)                                       from public, anon, authenticated;
revoke execute on function incidente_aplicar(uuid, estado_incidente, text, integer, numeric, uuid, text) from public, anon, authenticated;
revoke execute on function incidente_apurar(uuid)                                      from public, anon, authenticated;
revoke execute on function incidente_votacao_tick()                                    from public, anon, authenticated;
revoke execute on function decidir_incidente(uuid, estado_incidente, text, integer, numeric) from public, anon;
grant  execute on function decidir_incidente(uuid, estado_incidente, text, integer, numeric) to authenticated;
revoke execute on function votar_incidente(uuid, estado_incidente, text, integer, numeric)   from public, anon;
grant  execute on function votar_incidente(uuid, estado_incidente, text, integer, numeric)   to authenticated;
revoke execute on function incidente_votacao(uuid)                                     from public, anon;
grant  execute on function incidente_votacao(uuid)                                     to authenticated;
