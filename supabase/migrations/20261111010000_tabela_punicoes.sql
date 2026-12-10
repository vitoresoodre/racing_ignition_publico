-- Tabela padrão de punições no incidente (seção 26.14, etapa 2; pedido do Vitor em 11/11).
--
-- O comissário (e cada voto, na votação da 26.13) deixa de escolher a punição livre: diz o nível
-- da tabela, se o piloto devolveu a posição e, só no caso fora da curva, um ajuste de um nível com
-- o motivo. O banco calcula a punição (`punicao_da_tabela`):
--   0 sem culpa → improcedente · 1 leve → advertência · 2 ganho indevido → perde 2 posições ·
--   3 médio → −5 PI · 4 grave → −10 PI · 5 intencional → DSQ ·
--   conduta → advertência · conduta grave → advertência e suspensão direta de 7 dias.
--   Devolveu a posição: desce um nível (no mínimo o 1). Reincidência na mesma corrida (outro
--   procedente contra o mesmo piloto no mesmo lobby): o 2º sobe um nível, o 3º é DSQ. Ajuste: ±1.
--   Sem PI (etapa de campeonato ou competitiva que não valeu PI; decisão do Vitor em 11/11, "segue a
--   mesma régua"): nível 3 perde 2 posições, nível 4 perde 4.
--   Perder posições sem ter terminado (ou sendo o último dos que terminaram), ou DSQ de quem já é
--   DSQ: fica a advertência.
-- O administrador continua podendo decidir livre (decidir_incidente sem o nível).
-- Parâmetro modulo_tabela_punicoes (1 = tabela; 0 = decisão livre, como antes).

insert into parametros (chave, valor, descricao) values
  ('modulo_tabela_punicoes', 1, 'Incidente decidido pela tabela padrão de punições: 1 tabela, 0 livre (seção 26.14)'),
  ('punicao_n2_posicoes', 2, 'Tabela de punições: posições que o nível 2 (ganho indevido) perde'),
  ('punicao_n3_pi', 5, 'Tabela de punições: PI que o nível 3 (médio) perde'),
  ('punicao_n4_pi', 10, 'Tabela de punições: PI que o nível 4 (grave) perde'),
  ('punicao_n3_posicoes_sem_pi', 2, 'Tabela de punições: posições do nível 3 na corrida sem PI (etapa de campeonato)'),
  ('punicao_n4_posicoes_sem_pi', 4, 'Tabela de punições: posições do nível 4 na corrida sem PI (etapa de campeonato)'),
  ('punicao_conduta_grave_dias', 7, 'Tabela de punições: dias de suspensão da conduta grave');

-- ---------------------------------------------------------------------------
-- 1. Colunas: o nível em cada voto e no incidente decidido
-- ---------------------------------------------------------------------------

alter table incidente_voto
  add column nivel text check (nivel in ('0', '1', '2', '3', '4', '5', 'conduta', 'conduta_grave')),
  add column devolveu boolean not null default false,
  add column ajuste smallint not null default 0 check (ajuste between -1 and 1),
  add column nivel_final smallint,
  add column explicacao text;

alter table incidente
  add column nivel text check (nivel in ('0', '1', '2', '3', '4', '5', 'conduta', 'conduta_grave')),
  add column devolveu boolean not null default false,
  add column ajuste smallint not null default 0 check (ajuste between -1 and 1),
  add column nivel_final smallint,
  add column explicacao text;
comment on column incidente.nivel is 'Nível da tabela padrão de punições escolhido (seção 26.14); null = decisão livre.';
comment on column incidente.explicacao is 'Como a tabela chegou na punição: nível, devolveu, reincidência, ajuste (seção 26.14).';

-- ---------------------------------------------------------------------------
-- 2. A tabela
-- ---------------------------------------------------------------------------

create function punicao_da_tabela(p_incidente uuid, p_nivel text, p_devolveu boolean, p_ajuste integer) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  k        incidente;
  c        corrida;
  r        resultado_corrida;
  v_ajuste integer := coalesce(p_ajuste, 0);
  v_nomes  text[] := array['leve', 'ganho indevido', 'médio', 'grave', 'intencional'];
  v_f      integer;
  v_reinc  integer;
  v_sem_pi boolean;
  v_dec    text;
  v_pos    integer;
  v_pts    numeric;
  v_exp    text[];
  v_pun    text;
  v_ultimo boolean;
begin
  select * into k from incidente where id = p_incidente;
  if not found then
    raise exception 'Incidente não encontrado.';
  end if;
  if p_nivel is null or p_nivel not in ('0', '1', '2', '3', '4', '5', 'conduta', 'conduta_grave') then
    raise exception 'Escolha o nível da tabela padrão de punições.';
  end if;
  if v_ajuste not between -1 and 1 then
    raise exception 'O ajuste é de um nível, para cima ou para baixo.';
  end if;

  if p_nivel in ('0', 'conduta', 'conduta_grave') then
    if v_ajuste <> 0 then
      raise exception 'O ajuste de nível só vale nos lances de pista (níveis 1 a 5).';
    end if;
    return case p_nivel
      when '0' then jsonb_build_object('decisao', 'incidente_corrida', 'nivel_final', 0,
                                       'explicacao', 'Nível 0 (sem culpa): improcedente')
      when 'conduta' then jsonb_build_object('decisao', 'advertencia', 'explicacao', 'Conduta: advertência')
      else jsonb_build_object('decisao', 'advertencia',
                              'explicacao', format('Conduta grave: advertência e suspensão de %s dias', param('punicao_conduta_grave_dias')::integer))
    end;
  end if;

  v_f := p_nivel::integer;
  v_exp := array[format('Nível %s (%s)', v_f, v_nomes[v_f])];
  if coalesce(p_devolveu, false) then
    if v_f > 1 then
      v_f := v_f - 1;
      v_exp := v_exp || 'devolveu a posição: −1'::text;
    else
      v_exp := v_exp || 'devolveu a posição (já no nível mais leve)'::text;
    end if;
  end if;
  select count(*) into v_reinc from incidente
  where lobby_id = k.lobby_id and apontado_id = k.apontado_id and id <> k.id
    and estado not in ('aberto', 'incidente_corrida');
  if v_reinc >= 2 then
    v_f := 5;
    v_exp := v_exp || format('reincidência (%sº lance nesta corrida): DSQ', v_reinc + 1);
  elsif v_reinc = 1 then
    v_f := v_f + 1;
    v_exp := v_exp || 'reincidência (2º lance nesta corrida): +1'::text;
  end if;
  if v_ajuste <> 0 then
    v_f := v_f + v_ajuste;
    v_exp := v_exp || (case when v_ajuste > 0 then 'ajuste do comissário: +1' else 'ajuste do comissário: −1' end);
  end if;
  v_f := greatest(1, least(5, v_f));

  if v_f >= 2 then
    select * into c from corrida where lobby_id = k.lobby_id;
    if not found then
      raise exception 'Aguarde o resultado ser publicado: a punição deste nível mexe no resultado.';
    end if;
    select * into r from resultado_corrida where corrida_id = c.id and piloto_id = k.apontado_id;
    if not found then
      raise exception 'O piloto apontado não está no resultado desta corrida.';
    end if;
    v_sem_pi := c.tipo_final <> 'competitiva' or c.modo_pi <> 'completo';
  end if;

  if v_f = 1 then
    v_dec := 'advertencia';
  elsif v_f = 2 then
    v_dec := 'penalidade'; v_pos := param('punicao_n2_posicoes')::integer;
  elsif v_f in (3, 4) and v_sem_pi then
    v_dec := 'penalidade';
    v_pos := param(case when v_f = 3 then 'punicao_n3_posicoes_sem_pi' else 'punicao_n4_posicoes_sem_pi' end)::integer;
    v_exp := v_exp || 'corrida sem PI: em posições'::text;
  elsif v_f in (3, 4) then
    v_dec := 'penalidade'; v_pts := param(case when v_f = 3 then 'punicao_n3_pi' else 'punicao_n4_pi' end);
  else
    v_dec := 'dsq';
  end if;

  if v_pos is not null then
    v_ultimo := r.status = 'FIN' and not exists (
      select 1 from resultado_corrida where corrida_id = c.id and status = 'FIN' and posicao > r.posicao);
    if r.status <> 'FIN' then
      v_dec := 'advertencia'; v_pos := null;
      v_exp := v_exp || 'não terminou: fica a advertência'::text;
    elsif v_ultimo then
      v_dec := 'advertencia'; v_pos := null;
      v_exp := v_exp || 'já é o último dos que terminaram: fica a advertência'::text;
    end if;
  elsif v_dec = 'dsq' and r.status in ('DSQ', 'DNS') then
    v_dec := 'advertencia';
    v_exp := v_exp || format('já está como %s: fica a advertência', r.status);
  end if;

  v_pun := case
    when v_dec = 'advertencia' then 'advertência'
    when v_dec = 'dsq' then 'DSQ'
    when v_pos is not null then format('perde %s %s', v_pos, case when v_pos = 1 then 'posição' else 'posições' end)
    else format('perde %s PI', formatar_pi(v_pts, false))
  end;
  return jsonb_build_object('decisao', v_dec, 'posicoes', v_pos, 'pontos', v_pts, 'nivel_final', v_f,
    'explicacao', format('%s → nível %s: %s', array_to_string(v_exp, ' · '), v_f, v_pun));
end
$$;

-- Prévia para a tela (o comissário vê a punição antes de votar).
create function previa_punicao(p_incidente uuid, p_nivel text, p_devolveu boolean default false, p_ajuste integer default 0)
returns jsonb
language plpgsql stable security definer set search_path = public as $$
begin
  if not eh_supervisor() then
    raise exception 'Só os comissários.';
  end if;
  return punicao_da_tabela(p_incidente, p_nivel, p_devolveu, p_ajuste);
end
$$;

-- Justificativa com o motivo do ajuste (obrigatório quando há ajuste).
create function punicao_texto_com_ajuste(p_texto text, p_ajuste integer, p_motivo text) returns text
language plpgsql immutable set search_path = public as $$
declare
  v_motivo text := nullif(regexp_replace(trim(coalesce(p_motivo, '')), '\s+', ' ', 'g'), '');
begin
  if coalesce(p_ajuste, 0) = 0 then
    return p_texto;
  end if;
  if v_motivo is null then
    raise exception 'Escreva o motivo do ajuste de nível.';
  end if;
  return format('%s (Ajuste de nível: %s)', p_texto, v_motivo);
end
$$;

-- ---------------------------------------------------------------------------
-- 3. Votar com a tabela (o corpo de 20261031070000 com o nível)
-- ---------------------------------------------------------------------------

drop function votar_incidente(uuid, estado_incidente, text, integer, numeric);

create function votar_incidente(p_incidente uuid, p_decisao estado_incidente, p_justificativa text,
                                p_posicoes integer default null, p_pontos numeric default null,
                                p_nivel text default null, p_devolveu boolean default false,
                                p_ajuste integer default 0, p_motivo_ajuste text default null) returns text
language plpgsql security definer set search_path = public as $$
declare
  v_usuario uuid := usuario_atual();
  v_texto   text := nullif(regexp_replace(trim(coalesce(p_justificativa, '')), '\s+', ' ', 'g'), '');
  k         incidente;
  j         jsonb;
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
    raise exception 'Você está neste lance (abriu ou foi apontado): não vota neste.';
  end if;
  if exists (select 1 from incidente_voto where incidente_id = k.id and votante_id = v_usuario) then
    raise exception 'Você já votou neste incidente.';
  end if;
  if v_texto is null then
    raise exception 'Escreva por que você considera procedente ou não.';
  end if;
  if char_length(v_texto) > param('incidente_texto_max') then
    raise exception 'A justificativa pode ter no máximo % caracteres.', param('incidente_texto_max');
  end if;

  if p_nivel is not null then
    j := punicao_da_tabela(k.id, p_nivel, p_devolveu, p_ajuste);
    v_texto := punicao_texto_com_ajuste(v_texto, p_ajuste, p_motivo_ajuste);
    p_decisao := (j ->> 'decisao')::estado_incidente;
    p_posicoes := (j ->> 'posicoes')::integer;
    p_pontos := (j ->> 'pontos')::numeric;
  elsif coalesce(param('modulo_tabela_punicoes'), 0) >= 1 then
    raise exception 'Escolha o nível da tabela padrão de punições.';
  end if;

  if p_decisao is null or p_decisao = 'aberto' then
    raise exception 'Escolha o seu voto.';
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

  insert into incidente_voto (incidente_id, votante_id, decisao, posicoes, pontos_pi, justificativa,
                              nivel, devolveu, ajuste, nivel_final, explicacao)
  values (k.id, v_usuario, p_decisao, p_posicoes, round(p_pontos, 2), v_texto,
          p_nivel, coalesce(p_devolveu, false) and p_nivel is not null, case when p_nivel is null then 0 else coalesce(p_ajuste, 0) end,
          (j ->> 'nivel_final')::smallint, j ->> 'explicacao');
  return incidente_apurar(k.id);
end
$$;

-- ---------------------------------------------------------------------------
-- 4. Decidir direto com a tabela (o administrador pode ainda decidir livre)
-- ---------------------------------------------------------------------------

-- Grava o nível no incidente decidido e, na conduta grave, suspende.
create function incidente_registrar_nivel(p_incidente uuid, p_nivel text, p_devolveu boolean, p_ajuste integer,
                                          p_nivel_final smallint, p_explicacao text, p_por uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  k incidente;
  l lobby;
begin
  if p_nivel is null then
    return;
  end if;
  update incidente set nivel = p_nivel, devolveu = coalesce(p_devolveu, false), ajuste = coalesce(p_ajuste, 0),
                       nivel_final = p_nivel_final, explicacao = p_explicacao
  where id = p_incidente
  returning * into k;
  if p_nivel = 'conduta_grave' then
    select * into l from lobby where id = k.lobby_id;
    perform aplicar_suspensao(k.apontado_id, param('punicao_conduta_grave_dias')::integer,
                              format('Conduta grave no lobby "%s" (incidente decidido pelos comissários).', l.nome), false, p_por);
  end if;
end
$$;

drop function decidir_incidente(uuid, estado_incidente, text, integer, numeric);

create function decidir_incidente(p_incidente uuid, p_decisao estado_incidente, p_resposta text,
                                  p_posicoes integer default null, p_pontos numeric default null,
                                  p_nivel text default null, p_devolveu boolean default false,
                                  p_ajuste integer default 0, p_motivo_ajuste text default null) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_usuario  uuid := usuario_atual();
  v_resposta text := p_resposta;
  l          lobby;
  j          jsonb;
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
  if p_nivel is not null then
    if nullif(trim(coalesce(p_resposta, '')), '') is null then
      raise exception 'Escreva a resposta para os pilotos.';
    end if;
    j := punicao_da_tabela(p_incidente, p_nivel, p_devolveu, p_ajuste);
    v_resposta := format('%s Tabela padrão: %s.', punicao_texto_com_ajuste(trim(p_resposta), p_ajuste, p_motivo_ajuste),
                         j ->> 'explicacao');
    p_decisao := (j ->> 'decisao')::estado_incidente;
    p_posicoes := (j ->> 'posicoes')::integer;
    p_pontos := (j ->> 'pontos')::numeric;
  elsif coalesce(param('modulo_tabela_punicoes'), 0) >= 1 and not eh_administrador() then
    raise exception 'Escolha o nível da tabela padrão de punições.';
  end if;
  perform incidente_aplicar(p_incidente, p_decisao, v_resposta, p_posicoes, p_pontos, v_usuario,
                            case when eh_administrador() then 'administrador' else 'comissario' end);
  perform incidente_registrar_nivel(p_incidente, p_nivel, p_devolveu, p_ajuste,
                                    (j ->> 'nivel_final')::smallint, j ->> 'explicacao', v_usuario);
end
$$;

-- ---------------------------------------------------------------------------
-- 5. Apurar: o corpo de 20261031060000, com a conduta grave separada e o nível gravado
-- ---------------------------------------------------------------------------

create or replace function incidente_apurar(p_incidente uuid) returns text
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
    -- A punição mais votada entre os procedentes; no empate, a mais leve. A conduta grave
    -- (advertência com suspensão) conta à parte da advertência.
    select x.* into v from incidente_voto x
    join (select decisao, posicoes, pontos_pi, coalesce(nivel = 'conduta_grave', false) as grave, count(*) as n
          from incidente_voto
          where incidente_id = k.id and decisao <> 'incidente_corrida'
          group by 1, 2, 3, 4) g
      on g.decisao = x.decisao and g.posicoes is not distinct from x.posicoes and g.pontos_pi is not distinct from x.pontos_pi
         and g.grave = coalesce(x.nivel = 'conduta_grave', false)
    where x.incidente_id = k.id
    order by g.n desc,
             case when x.decisao = 'advertencia' and not g.grave then 1 when x.decisao = 'advertencia' then 2
                  when x.pontos_pi is not null then 3 when x.posicoes is not null then 4 else 5 end,
             coalesce(x.pontos_pi, x.posicoes, 0),
             x.id
    limit 1;
  else
    -- Na tabela, o improcedente é o nível 0 (guarda o nível do primeiro voto improcedente).
    select x.* into v from incidente_voto x
    where x.incidente_id = k.id and x.decisao = 'incidente_corrida' order by x.id limit 1;
    v.decisao := 'incidente_corrida';
    v.posicoes := null;
    v.pontos_pi := null;
  end if;
  v_resposta := format('Decisão por votação dos comissários: %s por %s a %s.%s Os motivos de cada voto estão na página do lobby.',
                       case when v_proc then 'procedente' else 'improcedente' end,
                       greatest(v_favor, v_contra), least(v_favor, v_contra),
                       case when v.explicacao is not null then format(' Tabela padrão: %s.', v.explicacao) else '' end);

  begin
    perform incidente_aplicar(k.id, v.decisao, v_resposta, v.posicoes, v.pontos_pi, null, 'votacao');
    perform incidente_registrar_nivel(k.id, v.nivel, v.devolveu, v.ajuste, v.nivel_final, v.explicacao, null);
  exception when others then
    update incidente set votacao_erro = sqlerrm where id = k.id;
    return null;
  end;
  return v.decisao::text;
end
$$;

-- ---------------------------------------------------------------------------
-- 6. Ler a votação: o corpo de 20261031060000, com o nível e a explicação de cada voto
-- ---------------------------------------------------------------------------

create or replace function incidente_votacao(p_incidente uuid) returns jsonb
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
               'nivel', x.nivel, 'explicacao', x.explicacao,
               'justificativa', x.justificativa) order by x.id)
      from incidente_voto x join piloto p on p.id = x.votante_id
      where x.incidente_id = k.id), '[]'::jsonb) else '[]'::jsonb end);
end
$$;

-- ---------------------------------------------------------------------------
-- Permissões, uma a uma
-- ---------------------------------------------------------------------------

revoke execute on function punicao_da_tabela(uuid, text, boolean, integer)        from public, anon, authenticated;
revoke execute on function punicao_texto_com_ajuste(text, integer, text)           from public, anon, authenticated;
revoke execute on function incidente_registrar_nivel(uuid, text, boolean, integer, smallint, text, uuid) from public, anon, authenticated;
revoke execute on function previa_punicao(uuid, text, boolean, integer)            from public, anon;
grant  execute on function previa_punicao(uuid, text, boolean, integer)            to authenticated;
revoke execute on function votar_incidente(uuid, estado_incidente, text, integer, numeric, text, boolean, integer, text) from public, anon;
grant  execute on function votar_incidente(uuid, estado_incidente, text, integer, numeric, text, boolean, integer, text) to authenticated;
revoke execute on function decidir_incidente(uuid, estado_incidente, text, integer, numeric, text, boolean, integer, text) from public, anon;
grant  execute on function decidir_incidente(uuid, estado_incidente, text, integer, numeric, text, boolean, integer, text) to authenticated;
revoke execute on function incidente_apurar(uuid)                                  from public, anon, authenticated;
revoke execute on function incidente_votacao(uuid)                                 from public, anon;
grant  execute on function incidente_votacao(uuid)                                 to authenticated;
