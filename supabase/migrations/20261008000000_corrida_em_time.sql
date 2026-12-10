-- Racing Ignition — corrida em time, etapa 1 (seção 35 da especificação; 08/10)
--
-- Lobby amistoso em duplas (às vezes um trio), formadas no início do lobby entre quem
-- confirmou presença. Modos: "escolha" (o piloto convida o parceiro) e "aleatorio"
-- (sorteio). No ímpar, quem sobra (sorteado) entra na dupla com a menor média de PI.
-- Não vale PI; os pontos do time saem da ordem de chegada e são calculados no site
-- (src/lib/times.ts). Print e leitura pela IA liberados na corrida em time.
-- Criação liberada pelo parâmetro modulo_corrida_time (0 só administrador, 1 todos).

insert into parametros (chave, valor, descricao) values
  ('modulo_corrida_time', 0, 'Criar corrida em time (seção 35): 0 só o administrador, 1 todos');

-- ---------------------------------------------------------------------------
-- 1. Colunas e tabela
-- ---------------------------------------------------------------------------

alter table lobby add column formato_time text
  check (formato_time in ('escolha', 'aleatorio'));
alter table lobby add column times_formados_em timestamptz;
alter table lobby add constraint lobby_time_so_amistosa
  check (formato_time is null or tipo = 'amistosa');

-- parceiro_id: dupla combinada no modo escolha (vínculo dos dois lados), até o início.
-- time_numero: time formado no início do lobby (1, 2, 3...).
alter table inscricao add column parceiro_id uuid references piloto (id);
alter table inscricao add column time_numero smallint check (time_numero > 0);

create index inscricao_time on inscricao (lobby_id, time_numero) where time_numero is not null;

-- Convite de dupla pendente (modo escolha): um enviado por piloto e lobby.
create table dupla_convite (
  lobby_id    uuid not null references lobby (id) on delete cascade,
  de_piloto   uuid not null references piloto (id) on delete cascade,
  para_piloto uuid not null references piloto (id) on delete cascade,
  criado_em   timestamptz not null default now(),
  primary key (lobby_id, de_piloto),
  check (de_piloto <> para_piloto)
);

create index dupla_convite_para on dupla_convite (lobby_id, para_piloto);

alter table dupla_convite enable row level security;
create policy leitura on dupla_convite for select to authenticated
  using (de_piloto = auth.uid() or para_piloto = auth.uid() or eh_administrador());
grant select on dupla_convite to authenticated;

-- Status exibido: igual ao de 20261005000000, recriado porque l.* ganhou colunas.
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
    when s.sem_prazo
     and now() >= l.horario_largada + param('encerramento_auto_horas') * interval '1 hour'
      then 'encerrado'
    when not s.sem_prazo
     and now() >= l.horario_largada + param('prazo_resultado_horas') * interval '1 hour'
      then 'com_supervisor'
    when not s.sem_prazo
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
) c
cross join lateral (select lobby_sem_resultado_obrigatorio(l) as sem_prazo) s;

grant select on lobby_status to authenticated;

-- ---------------------------------------------------------------------------
-- 2. Criar lobby com o formato
-- ---------------------------------------------------------------------------

drop function criar_lobby(text, text, tipo_corrida, integer, timestamptz,
                          text, text, boolean, text, jsonb, text, uuid);

-- Igual à de 20260930000000_paddock_personalizar.sql, com p_formato_time.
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
  p_codigo_sala     text    default null,
  p_paddock         uuid    default null,
  p_formato_time    text    default null
) returns uuid
language plpgsql security definer set search_path = public as $$
declare
  v_usuario uuid := usuario_atual();
  v_lobby   uuid;
  v_cfg     jsonb;
  v_formato text := nullif(trim(p_formato_time), '');
  p         paddock;
begin
  if p_horario_largada <= now() then
    raise exception 'O início do lobby precisa ser no futuro.';
  end if;
  if p_tipo = 'competitiva' and (nullif(trim(p_categoria), '') is null or not p_bop) then
    raise exception 'Corrida competitiva exige uma categoria Gr. e BoP ligado.';
  end if;
  if v_formato is not null then
    if v_formato not in ('escolha', 'aleatorio') then
      raise exception 'Formato de corrida em time inválido.';
    end if;
    if p_tipo <> 'amistosa' then
      raise exception 'A corrida em time é só amistosa.';
    end if;
    if param('modulo_corrida_time') < 1 and not eh_administrador() then
      raise exception 'A corrida em time ainda não está liberada.';
    end if;
  end if;
  if p_paddock is not null then
    perform exigir_modulo_paddock();
    p := travar_paddock_ativo(p_paddock);
    if not pode_no_paddock(p_paddock, 'criar_lobby') then
      raise exception 'Só o líder e os moderadores com permissão criam lobbies do paddock.';
    end if;
  end if;
  v_cfg := validar_configuracoes(p_tipo, p_configuracoes);

  insert into lobby (host_id, nome, pista, regiao, tipo, categoria, carro, bop, vagas,
                     configuracoes, horario_largada, horario_original, paddock_id, formato_time)
  values (v_usuario, trim(p_nome), trim(p_pista), p_regiao, p_tipo,
          nullif(trim(p_categoria), ''),
          case when p_tipo = 'amistosa' then nullif(trim(p_carro), '') end,
          p_bop, p_vagas, v_cfg,
          p_horario_largada, p_horario_largada, p_paddock, v_formato)
  returning id into v_lobby;

  if nullif(trim(p_codigo_sala), '') is not null then
    insert into lobby_codigo (lobby_id, codigo) values (v_lobby, trim(p_codigo_sala));
  end if;

  insert into inscricao (lobby_id, piloto_id, situacao, entrou_grid_em)
  values (v_lobby, v_usuario, 'grid', now());

  if p_paddock is not null then
    perform notificar_membros(p_paddock, 'paddock_lobby',
      format('🔒 %s: lobby novo, "%s".', p.sigla, trim(p_nome)), v_usuario, true, v_lobby);
  end if;

  return v_lobby;
end
$$;

-- ---------------------------------------------------------------------------
-- 3. Duplas combinadas (modo escolha)
-- ---------------------------------------------------------------------------

-- Lobby em que a dupla ainda pode ser combinada; trava a linha.
create function travar_lobby_escolha(p_lobby uuid) returns lobby
language plpgsql security definer set search_path = public as $$
declare
  l lobby;
begin
  select * into l from lobby where id = p_lobby for update;
  if not found then
    raise exception 'Lobby não encontrado.';
  end if;
  if l.formato_time is distinct from 'escolha' then
    raise exception 'Neste lobby as duplas não são escolhidas pelos pilotos.';
  end if;
  if l.estado <> 'agendado' or now() >= l.horario_largada then
    raise exception 'As duplas só podem ser combinadas até o início do lobby.';
  end if;
  return l;
end
$$;

-- Inscrição ativa (grid ou fila) de um piloto no lobby.
create function inscricao_ativa(p_lobby uuid, p_piloto uuid) returns inscricao
language sql stable security definer set search_path = public as $$
  select * from inscricao
  where lobby_id = p_lobby and piloto_id = p_piloto and situacao in ('grid', 'fila')
$$;

-- Liga os dois e apaga os outros convites deles neste lobby.
create function formar_dupla(p_lobby uuid, p_a uuid, p_b uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  update inscricao set parceiro_id = p_b where lobby_id = p_lobby and piloto_id = p_a;
  update inscricao set parceiro_id = p_a where lobby_id = p_lobby and piloto_id = p_b;
  delete from dupla_convite
  where lobby_id = p_lobby
    and (de_piloto in (p_a, p_b) or para_piloto in (p_a, p_b));
end
$$;

create function convidar_parceiro(p_lobby uuid, p_piloto uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_usuario uuid := usuario_atual();
  l         lobby;
  eu        inscricao;
  ele       inscricao;
  v_nome    text;
begin
  l := travar_lobby_escolha(p_lobby);
  eu := inscricao_ativa(p_lobby, v_usuario);
  if eu.id is null then
    raise exception 'Entre no grid ou na fila para combinar uma dupla.';
  end if;
  if eu.parceiro_id is not null then
    raise exception 'Você já tem dupla neste lobby. Desfaça antes de convidar outro piloto.';
  end if;
  if p_piloto = v_usuario then
    raise exception 'Escolha outro piloto.';
  end if;
  ele := inscricao_ativa(p_lobby, p_piloto);
  if ele.id is null then
    raise exception 'Esse piloto não está no grid nem na fila deste lobby.';
  end if;
  if ele.parceiro_id is not null then
    raise exception 'Esse piloto já tem dupla.';
  end if;

  select psn_id into v_nome from piloto where id = v_usuario;

  -- Os dois se convidaram: a dupla se forma na hora.
  if exists (select 1 from dupla_convite
             where lobby_id = p_lobby and de_piloto = p_piloto and para_piloto = v_usuario) then
    perform formar_dupla(p_lobby, v_usuario, p_piloto);
    perform notificar(p_piloto, 'dupla_formada', p_lobby,
      format('%s aceitou fazer dupla com você em "%s".', v_nome, l.nome));
    return;
  end if;

  insert into dupla_convite (lobby_id, de_piloto, para_piloto)
  values (p_lobby, v_usuario, p_piloto)
  on conflict (lobby_id, de_piloto)
    do update set para_piloto = excluded.para_piloto, criado_em = now();

  perform notificar(p_piloto, 'convite_dupla', p_lobby,
    format('%s convidou você para fazer dupla em "%s".', v_nome, l.nome));
end
$$;

-- Aceitar ou recusar o convite de p_de. Recusar não avisa (o convite só some).
create function responder_convite_dupla(p_lobby uuid, p_de uuid, p_aceitar boolean) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_usuario uuid := usuario_atual();
  l         lobby;
  eu        inscricao;
  ele       inscricao;
  v_nome    text;
begin
  l := travar_lobby_escolha(p_lobby);
  if not exists (select 1 from dupla_convite
                 where lobby_id = p_lobby and de_piloto = p_de and para_piloto = v_usuario) then
    raise exception 'Este convite não existe mais.';
  end if;

  if not p_aceitar then
    delete from dupla_convite where lobby_id = p_lobby and de_piloto = p_de and para_piloto = v_usuario;
    return;
  end if;

  eu := inscricao_ativa(p_lobby, v_usuario);
  ele := inscricao_ativa(p_lobby, p_de);
  if eu.id is null then
    raise exception 'Entre no grid ou na fila para combinar uma dupla.';
  end if;
  if eu.parceiro_id is not null then
    raise exception 'Você já tem dupla neste lobby.';
  end if;
  if ele.id is null or ele.parceiro_id is not null then
    delete from dupla_convite where lobby_id = p_lobby and de_piloto = p_de;
    raise exception 'Esse piloto não está mais disponível para a dupla.';
  end if;

  perform formar_dupla(p_lobby, v_usuario, p_de);
  select psn_id into v_nome from piloto where id = v_usuario;
  perform notificar(p_de, 'dupla_formada', p_lobby,
    format('%s aceitou fazer dupla com você em "%s".', v_nome, l.nome));
end
$$;

-- Desfaz a minha dupla ou, sem dupla, cancela o convite que enviei.
create function desfazer_dupla(p_lobby uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_usuario uuid := usuario_atual();
  l         lobby;
  eu        inscricao;
  v_nome    text;
begin
  l := travar_lobby_escolha(p_lobby);
  eu := inscricao_ativa(p_lobby, v_usuario);
  if eu.id is null then
    raise exception 'Você não está no grid nem na fila deste lobby.';
  end if;

  if eu.parceiro_id is null then
    delete from dupla_convite where lobby_id = p_lobby and de_piloto = v_usuario;
    return;
  end if;

  update inscricao set parceiro_id = null
  where lobby_id = p_lobby and piloto_id in (v_usuario, eu.parceiro_id);
  select psn_id into v_nome from piloto where id = v_usuario;
  perform notificar(eu.parceiro_id, 'dupla_desfeita', p_lobby,
    format('%s desfez a dupla com você em "%s". Convide outro piloto ou entre no sorteio.', v_nome, l.nome));
end
$$;

-- Saiu do grid e da fila (saída, remoção, perda da vaga, fila encerrada): a dupla se
-- desfaz, o parceiro é avisado e os convites dele somem.
create function desfazer_dupla_na_saida() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  v_nome text;
  v_lobby text;
begin
  if old.situacao in ('grid', 'fila') and new.situacao not in ('grid', 'fila') then
    delete from dupla_convite
    where lobby_id = new.lobby_id and (de_piloto = new.piloto_id or para_piloto = new.piloto_id);

    if old.parceiro_id is not null then
      new.parceiro_id := null;
      update inscricao set parceiro_id = null
      where lobby_id = new.lobby_id and piloto_id = old.parceiro_id and parceiro_id = new.piloto_id;
      -- Na largada a fila encerra junto para todos: sem aviso.
      if new.situacao <> 'fila_encerrada' then
        select psn_id into v_nome from piloto where id = new.piloto_id;
        select nome into v_lobby from lobby where id = new.lobby_id;
        perform notificar(old.parceiro_id, 'dupla_desfeita', new.lobby_id,
          format('%s saiu de "%s" e a dupla de vocês se desfez. Convide outro piloto ou entre no sorteio.', v_nome, v_lobby));
      end if;
    end if;
  end if;
  return new;
end
$$;

create trigger inscricao_desfazer_dupla
  before update of situacao on inscricao
  for each row execute function desfazer_dupla_na_saida();

-- ---------------------------------------------------------------------------
-- 4. Formação dos times (no início do lobby, pelo tick)
-- ---------------------------------------------------------------------------

create function formar_times(p_lobby uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  l        lobby;
  r        record;
  v_part   uuid[];
  v_soltos uuid[];
  v_n      integer := 0;
  v_k      integer;
  v_trio   integer;
  v_nomes  text;
  v_qtd    integer;
begin
  select * into l from lobby where id = p_lobby for update;
  if not found or l.formato_time is null or l.times_formados_em is not null then
    return;
  end if;

  update inscricao set time_numero = null where lobby_id = p_lobby and time_numero is not null;

  -- Só quem está no grid com presença confirmada (o host conta sempre).
  v_part := array(select piloto_id from inscricao
                  where lobby_id = p_lobby and situacao = 'grid' and presenca_confirmada_em is not null);

  if cardinality(v_part) >= 2 then
    -- Modo escolha: as duplas combinadas em que os dois confirmaram.
    if l.formato_time = 'escolha' then
      for r in
        select i.piloto_id, i.parceiro_id from inscricao i
        where i.lobby_id = p_lobby and i.piloto_id < i.parceiro_id
          and i.piloto_id = any (v_part) and i.parceiro_id = any (v_part)
        order by random()
      loop
        v_n := v_n + 1;
        update inscricao set time_numero = v_n
        where lobby_id = p_lobby and piloto_id in (r.piloto_id, r.parceiro_id);
      end loop;
    end if;

    -- Os demais (todos, no aleatório): duplas por sorteio.
    v_soltos := array(select piloto_id from inscricao
                      where lobby_id = p_lobby and piloto_id = any (v_part) and time_numero is null
                      order by random());
    for v_k in 1 .. cardinality(v_soltos) / 2 loop
      v_n := v_n + 1;
      update inscricao set time_numero = v_n
      where lobby_id = p_lobby and piloto_id in (v_soltos[2 * v_k - 1], v_soltos[2 * v_k]);
    end loop;

    -- Ímpar: o último do sorteio entra na dupla com a menor média de PI (empate: sorteio).
    if cardinality(v_soltos) % 2 = 1 then
      select i.time_numero into v_trio
      from inscricao i join piloto p on p.id = i.piloto_id
      where i.lobby_id = p_lobby and i.time_numero is not null
      group by i.time_numero
      order by avg(p.pi), random()
      limit 1;
      update inscricao set time_numero = v_trio
      where lobby_id = p_lobby and piloto_id = v_soltos[cardinality(v_soltos)];
    end if;

    for r in select piloto_id, time_numero from inscricao
             where lobby_id = p_lobby and time_numero is not null
    loop
      select string_agg(p.psn_id, ' e ' order by p.psn_id), count(*) into v_nomes, v_qtd
      from inscricao i join piloto p on p.id = i.piloto_id
      where i.lobby_id = p_lobby and i.time_numero = r.time_numero and i.piloto_id <> r.piloto_id;
      perform notificar(r.piloto_id, 'times_formados', p_lobby,
        format(case when v_qtd = 1 then 'Sua dupla em "%s": %s.' else 'Seu trio em "%s": %s.' end,
               l.nome, v_nomes));
    end loop;
  end if;

  update lobby set times_formados_em = now() where id = p_lobby;
end
$$;

-- Igual à de 20261005070000_pi_turnos_decis.sql, formando os times na largada.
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
    and not v_amist_obrig and now() >= horario_largada + v_encerrar;

  -- 48 h após a largada sem resultado: vai para os supervisores
  for l in
    select * from lobby
    where estado = 'agendado' and encerrado_em is null and enviado_supervisor_em is null
      and (tipo = 'competitiva' or v_amist_obrig)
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
      and (tipo = 'competitiva' or v_amist_obrig)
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

-- ---------------------------------------------------------------------------
-- 5. Print e leitura liberados na corrida em time (seção 35.5)
-- ---------------------------------------------------------------------------

create or replace function print_permitido(l lobby) returns boolean
language sql stable security definer set search_path = public as $$
  select l.tipo = 'competitiva' or l.formato_time is not null or param('print_amistosa') >= 1
$$;

-- ---------------------------------------------------------------------------
-- 6. Permissões (uma a uma)
-- ---------------------------------------------------------------------------

revoke execute on function travar_lobby_escolha(uuid)          from public, anon, authenticated;
revoke execute on function inscricao_ativa(uuid, uuid)         from public, anon, authenticated;
revoke execute on function formar_dupla(uuid, uuid, uuid)      from public, anon, authenticated;
revoke execute on function desfazer_dupla_na_saida()           from public, anon, authenticated;
revoke execute on function formar_times(uuid)                  from public, anon, authenticated;
revoke execute on function print_permitido(lobby)              from public, anon, authenticated;

revoke execute on function convidar_parceiro(uuid, uuid)                from public, anon;
revoke execute on function responder_convite_dupla(uuid, uuid, boolean) from public, anon;
revoke execute on function desfazer_dupla(uuid)                         from public, anon;
grant  execute on function convidar_parceiro(uuid, uuid)                to authenticated;
grant  execute on function responder_convite_dupla(uuid, uuid, boolean) to authenticated;
grant  execute on function desfazer_dupla(uuid)                         to authenticated;

revoke execute on function criar_lobby(text, text, tipo_corrida, integer, timestamptz,
                                       text, text, boolean, text, jsonb, text, uuid, text) from public, anon;
grant  execute on function criar_lobby(text, text, tipo_corrida, integer, timestamptz,
                                       text, text, boolean, text, jsonb, text, uuid, text) to authenticated;
