-- Racing Ignition — regras do host e horário de início da corrida
--
-- Duas informações novas nas configurações do lobby:
--   regras_host       ["Proibido o Porsche 911 RSR", ...]: regras específicas do host,
--                     uma por item (até regras_host_max, cada uma com até
--                     regras_host_max_caracteres). Quebrá-las pode levar a DSQ.
--   corrida_apos_min  minutos entre o início do lobby (horario_largada) e o início
--                     da corrida. Só informativo: nenhuma regra usa. Guardado como
--                     diferença para acompanhar o lobby quando ele é adiado.
-- O host pode editar as regras até a confirmação de presença abrir; grid e fila são avisados.

insert into parametros (chave, valor, descricao) values
  ('regras_host_max',            5,   'Máximo de regras específicas do host por lobby'),
  ('regras_host_max_caracteres', 120, 'Máximo de caracteres de cada regra do host');

create or replace function validar_configuracoes(p_tipo tipo_corrida, p_cfg jsonb) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_cfg         jsonb := coalesce(p_cfg, '{}');
  v_validos     text[] := array[
    'Conforto|Duro', 'Conforto|Médio', 'Conforto|Macio',
    'Esportivo|Duro', 'Esportivo|Médio', 'Esportivo|Macio',
    'Corrida|Duro', 'Corrida|Médio', 'Corrida|Macio',
    'Terra e neve|Terra', 'Terra e neve|Neve'];
  v_permitidos  text[];
  v_obrigatorios text[];
  v_regras      text[];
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

  -- Regras do host: textos sem espaços sobrando; vazias são descartadas.
  if v_cfg ? 'regras_host' then
    if jsonb_typeof(v_cfg -> 'regras_host') <> 'array' then
      raise exception 'Regras do host inválidas.';
    end if;
    select array_agg(r order by n) into v_regras
    from (
      select btrim(regexp_replace(x, '\s+', ' ', 'g')) as r, n
      from jsonb_array_elements_text(v_cfg -> 'regras_host') with ordinality as t(x, n)
    ) s
    where r <> '';
    if coalesce(cardinality(v_regras), 0) > param('regras_host_max') then
      raise exception 'No máximo % regras do host.', param('regras_host_max');
    end if;
    if exists (select 1 from unnest(v_regras) r where char_length(r) > param('regras_host_max_caracteres')) then
      raise exception 'Cada regra do host pode ter no máximo % caracteres.', param('regras_host_max_caracteres');
    end if;
    v_cfg := case when coalesce(cardinality(v_regras), 0) = 0 then v_cfg - 'regras_host'
                  else jsonb_set(v_cfg, '{regras_host}', to_jsonb(v_regras)) end;
  end if;

  -- Início da corrida: minutos depois do início do lobby (só informativo).
  if v_cfg ? 'corrida_apos_min' and (jsonb_typeof(v_cfg -> 'corrida_apos_min') <> 'number'
     or (v_cfg ->> 'corrida_apos_min')::numeric not between 0 and 1440
     or (v_cfg ->> 'corrida_apos_min')::numeric <> trunc((v_cfg ->> 'corrida_apos_min')::numeric)) then
    raise exception 'O início da corrida precisa ser depois do início do lobby, no mesmo dia.';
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

-- O host troca as regras específicas até a confirmação de presença abrir.
create function editar_regras_host(p_lobby uuid, p_regras jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare
  l     lobby := travar_lobby_aberto(p_lobby);
  v_cfg jsonb;
begin
  perform exigir_host(l);
  if now() >= l.horario_largada - param('confirmacao_min_antes') * interval '1 minute' then
    raise exception 'As regras só podem ser alteradas até % min antes do início do lobby.', param('confirmacao_min_antes');
  end if;

  v_cfg := validar_configuracoes(l.tipo,
    (l.configuracoes - 'regras_host') || jsonb_build_object('regras_host', coalesce(p_regras, '[]'::jsonb)));
  if v_cfg -> 'regras_host' is not distinct from l.configuracoes -> 'regras_host' then
    return;  -- nada mudou: sem aviso
  end if;

  update lobby set configuracoes = v_cfg where id = p_lobby;

  perform notificar_lobby(p_lobby, array['grid', 'fila']::situacao_inscricao[], 'regras_alteradas',
    format('O host mudou as regras de "%s". Confira antes da corrida.', l.nome), l.host_id);
end
$$;

revoke execute on function editar_regras_host(uuid, jsonb) from public, anon;
grant  execute on function editar_regras_host(uuid, jsonb) to authenticated;
