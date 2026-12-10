-- Racing Ignition — cálculo do PI 5.0: estrutura, TUDO DESLIGADO (seção 68, decidido em 04/11)
--
-- ⚠️ Só vale depois do fim do Turno 1. Esta migration não muda nenhuma conta: os parâmetros entram
-- desligados (0) e a fase de avaliação com modulo_avaliacao = 0. Quem liga é
-- supabase/pendentes/calculo_pi_5_ligar.sql, depois da revisão do fechamento com o Vitor.
--
-- 1. Parâmetros do fator do grid (68.2), do bônus de superação (68.3) e da avaliação (68.4).
-- 2. historico_pi.fator_grid e historico_pi.bonus_superacao (o que a Edge Function calculou).
-- 3. Fase de avaliação: piloto.em_avaliacao e piloto.avaliacao_concluida_em. Enquanto em
--    avaliação, piloto.ultima_competitiva_em fica como estava (vazia para quem nunca correu), e
--    por isso o piloto fica fora do ranking, da divisão, da nota e das listas que usam
--    piloto_no_ranking, sem mudar nenhuma delas. Na corrida que completa a avaliação, a data é
--    preenchida e ele entra no ranking na atualização diária seguinte (4 h).
-- 4. pi_aplicar: igual a 20261012010000_classificacao.sql, mais as colunas novas, a avaliação e
--    o aviso do resultado sem o PI durante a avaliação.
-- 5. avaliacao_resultado(p_piloto): a tela "Resultado da sua avaliação" (68.4).

-- ---------------------------------------------------------------------------
-- 1. Parâmetros (desligados)
-- ---------------------------------------------------------------------------

insert into parametros (chave, valor, descricao) values
  ('fator_grid_por_100',         0,    'Cálculo 5.0: % de corte dos pontos da posição por 100 de PI acima da média de quem ficou atrás (0 = desligado)'),
  ('fator_grid_piso',            1,    'Cálculo 5.0: menor fator do grid (1 = sem corte)'),
  ('fator_grid_corridas_novato', 5,    'Cálculo 5.0: até quantas competitivas o piloto conta como novato na média do fator do grid'),
  ('fator_grid_pi_novato',       1300, 'Cálculo 5.0: o novato conta na média do fator do grid como pelo menos este PI'),
  ('bonus_superacao_faisca',     0,    'Cálculo 5.0: bônus por degrau de divisão superado, para quem é da Faísca (ou sem divisão)'),
  ('bonus_superacao_chama',      0,    'Cálculo 5.0: bônus por degrau de divisão superado, para quem é da Chama'),
  ('bonus_superacao_combustao',  0,    'Cálculo 5.0: bônus por degrau de divisão superado, para quem é da Combustão'),
  ('bonus_superacao_teto',       0,    'Cálculo 5.0: teto do bônus de superação por corrida (0 = desligado)'),
  ('modulo_avaliacao',           0,    'Fase de avaliação do novato (seção 68.4): 0 desligada, 1 ligada para quem ainda não correu'),
  ('avaliacao_corridas',         5,    'Fase de avaliação: competitivas que o piloto corre (FIN, DNF ou DSQ) antes de entrar no ranking');

-- ---------------------------------------------------------------------------
-- 2. Histórico do PI
-- ---------------------------------------------------------------------------

alter table historico_pi
  add column fator_grid      numeric(6,4) not null default 1,
  add column bonus_superacao numeric(8,2) not null default 0;

-- ---------------------------------------------------------------------------
-- 3. Fase de avaliação
-- ---------------------------------------------------------------------------

alter table piloto
  add column em_avaliacao           boolean not null default false,
  add column avaliacao_concluida_em timestamptz;

-- Todos leem (o perfil e a carta dos outros mostram "Em avaliação"); src/lib/colunasPiloto.ts.
grant select (em_avaliacao, avaliacao_concluida_em) on piloto to authenticated;

-- Conta nova entra em avaliação quando a avaliação está ligada.
create function piloto_avaliacao_inicial() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if coalesce(param('modulo_avaliacao'), 0) = 1 and coalesce(new.corridas_competitivas, 0) = 0 then
    new.em_avaliacao := true;
  end if;
  return new;
end $$;

revoke execute on function piloto_avaliacao_inicial() from public, anon, authenticated;

create trigger piloto_avaliacao_inicial before insert on piloto
  for each row execute function piloto_avaliacao_inicial();

-- ---------------------------------------------------------------------------
-- 4. pi_aplicar
-- ---------------------------------------------------------------------------

create or replace function pi_aplicar(p_corrida uuid, p_variacoes jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare
  c            corrida;
  l            lobby;
  p            piloto;
  v            record;
  v_esperados  integer;
  v_por_turno  boolean := param('modo_divisao') = 1;
  v_meta       integer := coalesce(param('avaliacao_corridas'), 5)::integer;
  v_conclui    boolean;
begin
  perform travar_fila_pi();

  select * into c from corrida where pi_processado_em is null order by ordem limit 1 for update;
  if c.id is distinct from p_corrida then
    raise exception using errcode = 'PI001', message = 'A fila do PI mudou; recalcule.';
  end if;

  select * into l from lobby where id = c.lobby_id;

  select count(*) into v_esperados
  from resultado_corrida
  where corrida_id = c.id and piloto_id is not null
    and (c.modo_pi = 'completo' or status = 'DNS');
  if v_esperados <> jsonb_array_length(p_variacoes) then
    raise exception 'Variações não batem com o resultado (% esperadas, % recebidas).',
      v_esperados, jsonb_array_length(p_variacoes);
  end if;

  for v in
    select * from jsonb_to_recordset(p_variacoes) as x(
      piloto_id uuid, status status_resultado,
      pi_antes numeric, corridas_antes integer,
      k_usado numeric, media_confrontos numeric,
      delta_confrontos numeric, penalidade numeric, delta_total numeric,
      bonus_pole numeric, bonus_posicoes numeric,
      fator_grid numeric, bonus_superacao numeric,
      pi_depois numeric, corridas_depois integer, status_pi_depois status_pi,
      divisao_depois divisao, faltas_depois integer)
  loop
    select * into p from piloto where id = v.piloto_id for update;
    if not found or p.pi <> v.pi_antes or p.corridas_competitivas <> v.corridas_antes then
      raise exception using errcode = 'PI001', message = 'O snapshot do PI mudou; recalcule.';
    end if;
    if not exists (select 1 from resultado_corrida
                   where corrida_id = c.id and piloto_id = v.piloto_id and status = v.status) then
      raise exception 'Piloto % fora do resultado da corrida.', v.piloto_id;
    end if;

    insert into historico_pi (
      corrida_id, piloto_id, status,
      pi_antes, status_pi_antes, corridas_competitivas_antes, divisao_antes,
      faltas_antes, ultima_competitiva_em_antes,
      k_usado, media_confrontos, delta_confrontos, penalidade, delta_total, pi_depois,
      bonus_pole, bonus_posicoes, fator_grid, bonus_superacao)
    values (
      c.id, p.id, v.status,
      p.pi, p.status_pi, p.corridas_competitivas, p.divisao,
      p.faltas, p.ultima_competitiva_em,
      v.k_usado, v.media_confrontos, v.delta_confrontos, v.penalidade, v.delta_total, v.pi_depois,
      coalesce(v.bonus_pole, 0), coalesce(v.bonus_posicoes, 0),
      coalesce(v.fator_grid, 1), coalesce(v.bonus_superacao, 0));

    -- Avaliação (68.4): a corrida que chega à meta (FIN, DNF ou DSQ; DNS não conta) conclui.
    v_conclui := p.em_avaliacao and v.status <> 'DNS' and v.corridas_depois >= v_meta;

    update piloto set
      pi                    = v.pi_depois,
      corridas_competitivas = v.corridas_depois,
      status_pi             = v.status_pi_depois,
      divisao               = case when v_por_turno then divisao else v.divisao_depois end,
      faltas                = v.faltas_depois,
      -- DNS não conta como atividade para o ranking; em avaliação, só a corrida que conclui conta.
      ultima_competitiva_em = case when v.status = 'DNS' or (p.em_avaliacao and not v_conclui) then ultima_competitiva_em
                                   else greatest(ultima_competitiva_em, l.horario_largada) end,
      em_avaliacao          = em_avaliacao and not v_conclui,
      avaliacao_concluida_em = case when v_conclui then now() else avaliacao_concluida_em end
    where id = p.id;

    -- No reprocessamento, o aviso sai no fim (pi_finalizar_reprocessamento).
    if not exists (select 1 from pi_reprocessamento where piloto_id = p.id) then
      if v_conclui then
        perform notificar(p.id, 'resultado_publicado', l.id,
          format('🦊 Resultado de "%s": sua avaliação terminou! Você entra no ranking na próxima atualização das divisões (4 h) e vê o resultado da avaliação no seu perfil.', l.nome));
      elsif p.em_avaliacao then
        perform notificar(p.id, 'resultado_publicado', l.id,
          case when v.status = 'DNS'
               then format('Resultado de "%s": DNS. Ele não conta para a sua avaliação e entra na conta no fim dela.', l.nome)
               else format('Resultado de "%s": corrida %s de %s da sua avaliação.', l.nome, v.corridas_depois, v_meta) end);
      else
        perform notificar(p.id, 'resultado_publicado', l.id,
          format('Resultado de "%s": %s PI.', l.nome, formatar_pi(v.delta_total, true)));
      end if;
    end if;
  end loop;

  update corrida set pi_processado_em = now() where id = c.id;
end
$$;

-- ---------------------------------------------------------------------------
-- 5. Resultado da avaliação
-- ---------------------------------------------------------------------------

-- O que a tela "Resultado da sua avaliação" mostra (68.4). O dono vê depois de concluída; durante
-- a avaliação, só o progresso (o PI fica escondido). O administrador vê sempre.
create function avaliacao_resultado(p_piloto uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  p      piloto;
  v_meta integer := coalesce(param('avaliacao_corridas'), 5)::integer;
  v_pos  record;
begin
  select * into p from piloto where id = p_piloto;
  if not found or (p_piloto <> usuario_atual() and not eh_administrador()) then
    return null;
  end if;
  if not p.em_avaliacao and p.avaliacao_concluida_em is null then
    return null;
  end if;
  if p.em_avaliacao and not eh_administrador() then
    return jsonb_build_object('em_avaliacao', true, 'corridas', p.corridas_competitivas, 'meta', v_meta);
  end if;

  select r.posicao, r.total into v_pos
  from ranking_ordem((select ordem_inicio from turno where fechado_em is null order by numero limit 1)) r
  where r.piloto_id = p_piloto;

  return jsonb_build_object(
    'em_avaliacao', p.em_avaliacao,
    'corridas', p.corridas_competitivas,
    'meta', v_meta,
    'concluida_em', p.avaliacao_concluida_em,
    'pi_entrada', coalesce(param('pi_entrada'), 1200),
    'pi', p.pi,
    'divisao', p.divisao,
    'percentual', p.divisao_percentual,
    'posicao', v_pos.posicao,
    'total', v_pos.total,
    'corridas_lista', (
      select coalesce(jsonb_agg(jsonb_build_object(
               'lobby_id', l.id, 'nome', l.nome, 'pista', l.pista, 'largada', l.horario_largada,
               'status', h.status, 'posicao', r.posicao,
               'pontos', h.delta_confrontos, 'fator_grid', h.fator_grid, 'superacao', h.bonus_superacao,
               'pole', h.bonus_pole, 'posicoes', h.bonus_posicoes, 'penalidade', h.penalidade,
               'total', h.delta_total, 'pi_depois', h.pi_depois) order by c.ordem), '[]'::jsonb)
      from historico_pi h
      join corrida c on c.id = h.corrida_id
      join lobby l on l.id = c.lobby_id
      left join resultado_corrida r on r.corrida_id = c.id and r.piloto_id = h.piloto_id
      where h.piloto_id = p_piloto and h.corrida_id is not null
        and (p.avaliacao_concluida_em is null or c.pi_processado_em <= p.avaliacao_concluida_em)));
  -- Punições fora das corridas (conduta, sem código) e o reinício do turno: a tela mostra a
  -- diferença entre o PI e a soma das corridas como "outros ajustes".
end $$;

revoke execute on function avaliacao_resultado(uuid) from public, anon;
grant  execute on function avaliacao_resultado(uuid) to authenticated;
