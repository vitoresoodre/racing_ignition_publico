-- Racing Ignition — lobby privado: qualquer membro cria (22/10; seção 60.6, parte 1)
--
-- 1. Lobby privado = todo lobby criado dentro de um paddock (todos veem, só membros participam).
--    Qualquer membro do paddock cria, sem aprovação do líder; a permissão "criar_lobby" do
--    moderador sai (ele cria pelo próprio plano, como qualquer membro).
-- 2. Cotas por plano de quem cria (só valem com `modulo_planos` = 1; até a cobrança, tudo aberto):
--    - Piloto (grátis) não cria lobby privado (`lobby_paddock_piloto` = 0);
--    - Piloto Plus: 2 competitivas por semana, públicas e privadas somadas
--      (`lobby_competitiva_semana_plus`; substitui as 2 por dia do Plus); amistosa sem limite;
--    - Elite e Líder sem limite (sem parâmetro = sem limite).
--    A cota por dia do Piloto nas competitivas públicas (`lobby_competitiva_dia_piloto`) continua.
-- 3. Os moldes que o líder salva para o paddock aparecem para todos os moderadores (antes, só para
--    os com a permissão de criar, que saiu); membro comum não vê (decisão do Vitor em 22/10).
-- 4. Quando o líder, um moderador ou o administrador cancela o lobby de outro, o host recebe um
--    aviso dizendo quem cancelou; o grid e a fila continuam com o aviso de sempre.

-- ---------------------------------------------------------------------------
-- 1. Quem cria lobby no paddock: qualquer membro
-- ---------------------------------------------------------------------------

-- Igual à de antes, menos "criar_lobby": vale para qualquer membro do paddock.
create or replace function pode_no_paddock(p_paddock uuid, p_permissao text) returns boolean
language sql stable security definer set search_path = public as $$
  select eh_administrador() or exists (
    select 1 from paddock_membro
    where paddock_id = p_paddock and piloto_id = auth.uid()
      and (papel = 'lider'
           or p_permissao = 'criar_lobby'
           or (papel = 'moderador' and p_permissao = any (permissoes))))
$$;

-- Para a tela: o membro (e o moderador) recebe "criar_lobby" junto com as dele.
create or replace function permissoes_no_paddock(p_paddock uuid) returns text[]
language sql stable security definer set search_path = public as $$
  select case
    when eh_administrador() then permissoes_paddock_todas()
    else coalesce((select case when papel = 'lider' then permissoes_paddock_todas()
                               else array_append(array_remove(permissoes, 'criar_lobby'), 'criar_lobby') end
                   from paddock_membro where paddock_id = p_paddock and piloto_id = auth.uid()), '{}')
  end
$$;

update paddock_membro set permissoes = array_remove(permissoes, 'criar_lobby')
where 'criar_lobby' = any (permissoes);

-- ---------------------------------------------------------------------------
-- 2. Cotas por plano
-- ---------------------------------------------------------------------------

insert into parametros (chave, valor, descricao) values
  ('lobby_paddock_piloto',          0, 'Lobbies privados (no paddock) que o plano Piloto cria: 0 = não cria (sem parâmetro = sem limite)'),
  ('lobby_competitiva_semana_plus', 2, 'Competitivas que o plano Plus cria por semana, públicas e privadas somadas');

delete from parametros where chave = 'lobby_competitiva_dia_plus';

create or replace function exigir_cota_lobby() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  v_cota   numeric;
  v_feitos integer;
  v_hoje   timestamptz := date_trunc('day', now() at time zone 'America/Sao_Paulo') at time zone 'America/Sao_Paulo';
  v_semana timestamptz := date_trunc('week', now() at time zone 'America/Sao_Paulo') at time zone 'America/Sao_Paulo';
begin
  -- Lobby privado: o plano precisa criar no paddock.
  if new.paddock_id is not null then
    v_cota := cota_plano(new.host_id, 'lobby_paddock');
    if v_cota is not null and v_cota <= 0 then
      raise exception 'Criar lobby no paddock é do plano Piloto Plus em diante.';
    end if;
  end if;

  -- Competitivas por semana, públicas e privadas somadas.
  if new.tipo = 'competitiva' then
    v_cota := cota_plano(new.host_id, 'lobby_competitiva_semana');
    if v_cota is not null then
      select count(*) into v_feitos from lobby
      where coalesce(criado_por, host_id) = new.host_id and tipo = 'competitiva' and criado_em >= v_semana;
      if v_feitos >= v_cota then
        raise exception 'Seu plano % cria % % por semana (públicas e privadas). Na segunda-feira libera de novo.',
          nome_plano(plano_vigente(new.host_id)), v_cota::integer,
          case when v_cota = 1 then 'competitiva' else 'competitivas' end;
      end if;
    end if;
  end if;

  -- Por dia: só os lobbies públicos.
  if new.paddock_id is not null then
    return new;
  end if;
  v_cota := cota_plano(new.host_id, 'lobby_' || new.tipo::text || '_dia');
  if v_cota is null then
    return new;
  end if;
  if v_cota <= 0 then
    raise exception 'Criar % é do plano Piloto Plus em diante.',
      case when new.tipo = 'competitiva' then 'competitiva' else 'amistosa' end;
  end if;
  select count(*) into v_feitos from lobby
  where coalesce(criado_por, host_id) = new.host_id and tipo = new.tipo and paddock_id is null and criado_em >= v_hoje;
  if v_feitos >= v_cota then
    raise exception 'Seu plano % cria % % por dia. Amanhã libera de novo.',
      nome_plano(plano_vigente(new.host_id)), v_cota::integer,
      case when new.tipo = 'competitiva' then (case when v_cota = 1 then 'competitiva' else 'competitivas' end)
           else (case when v_cota = 1 then 'amistosa' else 'amistosas' end) end;
  end if;
  return new;
end
$$;

-- Saldo das cotas (seção 29.2b), agora com a cota semanal de competitivas e a do lobby privado.
create or replace function minhas_cotas() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_eu     uuid := auth.uid();
  v_plano  plano_piloto;
  v_hoje   timestamptz := date_trunc('day', now() at time zone 'America/Sao_Paulo') at time zone 'America/Sao_Paulo';
  v_semana timestamptz := date_trunc('week', now() at time zone 'America/Sao_Paulo') at time zone 'America/Sao_Paulo';
  v_mes    timestamptz := date_trunc('month', now() at time zone 'America/Sao_Paulo') at time zone 'America/Sao_Paulo';
begin
  if v_eu is null then
    raise exception 'Entre na sua conta.';
  end if;
  v_plano := plano_vigente(v_eu);
  return jsonb_build_object(
    'valendo', coalesce(param('modulo_planos'), 0) >= 1
               and not exists (select 1 from piloto where id = v_eu and papel = 'administrador'),
    'plano', v_plano,
    'amistosa', jsonb_build_object(
      'cota', param('lobby_amistosa_dia_' || v_plano::text),
      'usadas', (select count(*) from lobby
                 where coalesce(criado_por, host_id) = v_eu and tipo = 'amistosa' and paddock_id is null and criado_em >= v_hoje)),
    'competitiva', jsonb_build_object(
      'cota', param('lobby_competitiva_dia_' || v_plano::text),
      'usadas', (select count(*) from lobby
                 where coalesce(criado_por, host_id) = v_eu and tipo = 'competitiva' and paddock_id is null and criado_em >= v_hoje)),
    'competitiva_semana', jsonb_build_object(
      'cota', param('lobby_competitiva_semana_' || v_plano::text),
      'usadas', (select count(*) from lobby
                 where coalesce(criado_por, host_id) = v_eu and tipo = 'competitiva' and criado_em >= v_semana)),
    'paddock', jsonb_build_object(
      'cota', param('lobby_paddock_' || v_plano::text),
      'usadas', 0),
    'contestacao', jsonb_build_object(
      'cota', param('contestacao_cota_semana_' || v_plano::text),
      'usadas', (select count(*) from contestacao
                 where piloto_id = v_eu and criada_em >= v_semana and estado <> 'corrigida')),
    'incidente', jsonb_build_object(
      'cota', param('incidente_cota_mes_' || v_plano::text),
      'usadas', (select count(*) from incidente
                 where autor_id = v_eu and criada_em >= v_mes and estado not in ('advertencia', 'penalidade', 'dsq')))
  );
end $$;

-- ---------------------------------------------------------------------------
-- 3. Moldes do líder para o paddock: todos os moderadores usam
-- ---------------------------------------------------------------------------

create or replace function lobbies_salvos_do_paddock()
returns table (id uuid, nome text, tipo tipo_corrida, nome_lobby text, pista text, regiao text, categoria text,
               carro text, bop boolean, vagas smallint, configuracoes jsonb, paddock_id uuid, formato_time text,
               criado_em timestamptz, pode_usar boolean, lider_psn text, paddock_sigla text, paddock_nome text)
language sql stable security definer set search_path = public as $$
  with do_lider as (
    -- Ordem de todos os moldes do líder: o limite do plano conta por eles, não só pelos do paddock.
    select s.*, row_number() over (partition by s.piloto_id order by s.criado_em, s.id) as ordem
    from lobby_salvo s
    where s.piloto_id in (select p.lider_id from paddock p
                          join paddock_membro m on m.paddock_id = p.id
                          where m.piloto_id = auth.uid() and m.papel = 'moderador')
  )
  select s.id, s.nome, s.tipo, s.nome_lobby, s.pista, s.regiao, s.categoria, s.carro, s.bop, s.vagas,
         s.configuracoes, s.paddock_id, s.formato_time, s.criado_em,
         (eh_administrador() or coalesce(param('modulo_lobby_salvo'), 0) >= 1)
           and (limite_lobby_salvo(p.lider_id) is null or s.ordem <= limite_lobby_salvo(p.lider_id)),
         l.psn_id, p.sigla, p.nome
  from do_lider s
  join paddock p on p.id = s.paddock_id and p.lider_id = s.piloto_id and p.estado = 'ativo'
  join paddock_membro m on m.paddock_id = p.id and m.piloto_id = auth.uid() and m.papel = 'moderador'
  join piloto l on l.id = p.lider_id
  order by p.sigla, s.criado_em, s.id
$$;


-- ---------------------------------------------------------------------------
-- 4. Cancelamento por outra pessoa: o host fica sabendo quem cancelou
-- ---------------------------------------------------------------------------

-- Igual à de antes; quando quem cancela não é o host, o host recebe um aviso próprio, com o
-- nome de quem cancelou e o papel (líder ou moderador do paddock, ou a administração).
create or replace function cancelar_lobby(p_lobby uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  l       lobby := travar_lobby_aberto(p_lobby);
  v_eu    uuid;
  v_papel papel_paddock;
  v_quem  text;
begin
  perform exigir_host(l, 'gerenciar_lobby');
  v_eu := usuario_atual();

  update lobby set estado = 'cancelado', cancelado_por = 'host', cancelado_em = now()
  where id = p_lobby;

  if l.host_id = v_eu then
    perform notificar_lobby(p_lobby, array['grid', 'fila']::situacao_inscricao[], 'lobby_cancelado',
      format('"%s" foi cancelado pelo host.', l.nome), v_eu);
    return;
  end if;

  -- Grid e fila: o aviso de sempre (sem o host, que recebe o dele, e sem quem cancelou).
  insert into notificacao (usuario_id, tipo, lobby_id, texto)
  select i.piloto_id, 'lobby_cancelado', p_lobby, format('"%s" foi cancelado pela organização do paddock.', l.nome)
  from inscricao i
  where i.lobby_id = p_lobby and i.situacao in ('grid', 'fila') and i.piloto_id not in (v_eu, l.host_id);

  select papel into v_papel from paddock_membro where paddock_id = l.paddock_id and piloto_id = v_eu;
  select psn_id || case v_papel when 'lider' then ', líder do paddock'
                                when 'moderador' then ', moderador do paddock'
                                else ', da administração' end
  into v_quem from piloto where id = v_eu;
  insert into notificacao (usuario_id, tipo, lobby_id, texto)
  values (l.host_id, 'lobby_cancelado', p_lobby,
          format('Seu lobby "%s" foi cancelado por %s.', l.nome, coalesce(v_quem, 'outra pessoa')));
end
$$;

-- As funções já existiam: `create or replace` mantém as permissões de cada uma.
