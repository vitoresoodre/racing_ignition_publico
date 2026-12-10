-- Racing Ignition — pneus e parada obrigatória nos boxes
--
-- As configurações do lobby ganham campos estruturados:
--   pneus_permitidos   ["Corrida|Duro", "Corrida|Macio", ...]  (grupo|tipo)
--   pneus_obrigatorios subconjunto dos permitidos: cada piloto usa pelo menos uma vez
--   paradas            paradas obrigatórias nos boxes (0 = sem parada obrigatória)
-- Na competitiva, pneus permitidos (só de Corrida) e paradas são obrigatórios.
-- Lobbies antigos continuam com o texto livre em "pneus".

insert into parametros (chave, valor, descricao) values
  ('paradas_max', 3, 'Máximo de paradas obrigatórias nos boxes que o host pode exigir');

-- Confere as configurações de pneus e paradas; devolve o jsonb que vai para o lobby.
create function validar_configuracoes(p_tipo tipo_corrida, p_cfg jsonb) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_cfg         jsonb := coalesce(p_cfg, '{}');
  v_validos     text[] := array[
    'Conforto|Duro', 'Conforto|Médio', 'Conforto|Macio',
    'Esportivo|Duro', 'Esportivo|Médio', 'Esportivo|Macio',
    'Corrida|Duro', 'Corrida|Médio', 'Corrida|Macio', 'Corrida|Intermediário', 'Corrida|Chuva forte',
    'Terra e neve|Terra', 'Terra e neve|Neve'];
  v_permitidos  text[];
  v_obrigatorios text[];
begin
  if jsonb_typeof(v_cfg) <> 'object' then
    raise exception 'Configurações do lobby inválidas.';
  end if;

  if v_cfg ? 'pneus_permitidos' then
    if jsonb_typeof(v_cfg -> 'pneus_permitidos') <> 'array' then
      raise exception 'Pneus permitidos inválidos.';
    end if;
    select array_agg(distinct x) into v_permitidos from jsonb_array_elements_text(v_cfg -> 'pneus_permitidos') x;
  end if;
  if v_cfg ? 'pneus_obrigatorios' then
    if jsonb_typeof(v_cfg -> 'pneus_obrigatorios') <> 'array' then
      raise exception 'Pneus obrigatórios inválidos.';
    end if;
    select array_agg(distinct x) into v_obrigatorios from jsonb_array_elements_text(v_cfg -> 'pneus_obrigatorios') x;
  end if;

  if not coalesce(v_permitidos, '{}') <@ v_validos then
    raise exception 'Pneu desconhecido na lista de permitidos.';
  end if;
  if not coalesce(v_obrigatorios, '{}') <@ coalesce(v_permitidos, '{}') then
    raise exception 'Pneu obrigatório precisa estar entre os permitidos.';
  end if;

  if v_cfg ? 'paradas' and (jsonb_typeof(v_cfg -> 'paradas') <> 'number'
     or (v_cfg ->> 'paradas')::numeric not between 0 and param('paradas_max')
     or (v_cfg ->> 'paradas')::numeric <> trunc((v_cfg ->> 'paradas')::numeric)) then
    raise exception 'Paradas obrigatórias: de 0 a %.', param('paradas_max');
  end if;

  if p_tipo = 'competitiva' then
    if coalesce(cardinality(v_permitidos), 0) = 0 then
      raise exception 'Corrida competitiva exige os pneus permitidos.';
    end if;
    if exists (select 1 from unnest(v_permitidos) p where p not like 'Corrida|%') then
      raise exception 'Corrida competitiva só permite pneus de Corrida.';
    end if;
    if not v_cfg ? 'paradas' then
      raise exception 'Corrida competitiva exige informar a parada obrigatória nos boxes.';
    end if;
  end if;

  -- Grava as listas sem repetição.
  if v_permitidos is not null then
    v_cfg := jsonb_set(v_cfg, '{pneus_permitidos}', to_jsonb(v_permitidos));
  end if;
  if v_obrigatorios is not null then
    v_cfg := jsonb_set(v_cfg, '{pneus_obrigatorios}', to_jsonb(v_obrigatorios));
  end if;
  return v_cfg;
end
$$;

revoke execute on function validar_configuracoes(tipo_corrida, jsonb) from public, anon, authenticated;

-- criar_lobby passa a conferir as configurações.
create or replace function criar_lobby(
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
  v_cfg     jsonb;
begin
  if p_horario_largada <= now() then
    raise exception 'O horário da largada precisa ser no futuro.';
  end if;
  if p_tipo = 'competitiva' and (nullif(trim(p_categoria), '') is null or not p_bop) then
    raise exception 'Corrida competitiva exige uma categoria Gr. e BoP ligado.';
  end if;
  v_cfg := validar_configuracoes(p_tipo, p_configuracoes);

  insert into lobby (host_id, nome, pista, regiao, tipo, categoria, carro, bop, vagas,
                     configuracoes, horario_largada, horario_original)
  values (v_usuario, trim(p_nome), trim(p_pista), p_regiao, p_tipo,
          nullif(trim(p_categoria), ''),
          case when p_tipo = 'amistosa' then nullif(trim(p_carro), '') end,
          p_bop, p_vagas, v_cfg,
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

revoke execute on function criar_lobby(text, text, tipo_corrida, integer, timestamptz,
                                       text, text, boolean, text, jsonb, text) from public, anon;
grant execute on function criar_lobby(text, text, tipo_corrida, integer, timestamptz,
                                      text, text, boolean, text, jsonb, text) to authenticated;
