-- Trocar de composto na configuração do lobby (seção 7, 24/10; v2.12.0).
--
-- Opção da etapa "Corrida" do Criar/Editar lobby: cada piloto tem de usar pelo menos
-- dois compostos na corrida. Fica em lobby.configuracoes ("troca_composto": true ou
-- false; sem a chave = não informado), nos dois tipos, como o fantasma. Só informativo.
--
-- validar_configuracoes e editar_lobby copiadas do banco (pg_get_functiondef em 24/10),
-- mais a validação e o rótulo do aviso.

CREATE OR REPLACE FUNCTION public.validar_configuracoes(p_tipo tipo_corrida, p_cfg jsonb)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
  v_carros      jsonb;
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

  -- Só carros de rua (amistosa): sim ou não; na competitiva não se aplica (sai).
  if v_cfg ? 'so_carros_rua' then
    if jsonb_typeof(v_cfg -> 'so_carros_rua') <> 'boolean' then
      raise exception 'Opção "Só carros de rua" inválida.';
    end if;
    if p_tipo = 'competitiva' or not (v_cfg ->> 'so_carros_rua')::boolean then
      v_cfg := v_cfg - 'so_carros_rua';
    end if;
  end if;

  -- Carros permitidos (seção 36): lista de nomes escolhida pelo host (ex.: parte dos Gr.3).
  if v_cfg ? 'carros_permitidos' then
    if jsonb_typeof(v_cfg -> 'carros_permitidos') <> 'array'
       or exists (select 1 from jsonb_array_elements(v_cfg -> 'carros_permitidos') x
                  where jsonb_typeof(x) <> 'string' or char_length(btrim(x #>> '{}')) not between 1 and 80) then
      raise exception 'Lista de carros permitidos inválida.';
    end if;
    if jsonb_array_length(v_cfg -> 'carros_permitidos') = 0 then
      raise exception 'Escolha pelo menos um carro permitido.';
    end if;
    if jsonb_array_length(v_cfg -> 'carros_permitidos') > 100 then
      raise exception 'No máximo 100 carros permitidos.';
    end if;
    -- Nomes digitados (categorias sem lista no app): sem espaços sobrando nem repetição, na ordem do host.
    select jsonb_agg(c order by n) into v_carros
    from (
      select btrim(regexp_replace(x, '\s+', ' ', 'g')) as c, min(n) as n
      from jsonb_array_elements_text(v_cfg -> 'carros_permitidos') with ordinality as t(x, n)
      group by 1
    ) s;
    v_cfg := jsonb_set(v_cfg, '{carros_permitidos}', v_carros);
  end if;

  -- PP máximo (seção 41): número inteiro, nos dois tipos; sem a chave = sem limite.
  if v_cfg ? 'pp_maximo' and (jsonb_typeof(v_cfg -> 'pp_maximo') <> 'number'
     or (v_cfg ->> 'pp_maximo')::numeric not between 100 and 2000
     or (v_cfg ->> 'pp_maximo')::numeric <> trunc((v_cfg ->> 'pp_maximo')::numeric)) then
    raise exception 'PP máximo: de 100 a 2000.';
  end if;

  -- Fantasma (carros sem colisão entre si): sim ou não, nos dois tipos; sem a chave = não informado.
  if v_cfg ? 'fantasma' and jsonb_typeof(v_cfg -> 'fantasma') <> 'boolean' then
    raise exception 'Opção "Fantasma" inválida.';
  end if;

  -- Grid invertido (seção 54): o mais rápido da classificação larga em último; sim ou não,
  -- nos dois tipos; sem a chave = não informado.
  if v_cfg ? 'grid_invertido' and jsonb_typeof(v_cfg -> 'grid_invertido') <> 'boolean' then
    raise exception 'Opção "Grid invertido" inválida.';
  end if;

  -- Trocar de composto (seção 7): cada piloto usa pelo menos dois compostos; sim ou não,
  -- nos dois tipos; sem a chave = não informado.
  if v_cfg ? 'troca_composto' and jsonb_typeof(v_cfg -> 'troca_composto') <> 'boolean' then
    raise exception 'Opção "Trocar de composto" inválida.';
  end if;

  -- Multiclasse (seção 55): sim ou não; com ele, a regra dos Gr.1 VGT vem sempre, em primeiro,
  -- e não há lista de carros permitidos.
  if v_cfg ? 'multiclasse' then
    if jsonb_typeof(v_cfg -> 'multiclasse') <> 'boolean' then
      raise exception 'Opção "Multiclasse" inválida.';
    end if;
    if not (v_cfg ->> 'multiclasse')::boolean then
      v_cfg := v_cfg - 'multiclasse';
    else
      v_cfg := v_cfg - 'carros_permitidos';
      if not coalesce(v_cfg -> 'regras_host', '[]'::jsonb) ? multiclasse_regra_vgt() then
        v_cfg := jsonb_set(v_cfg, '{regras_host}',
          jsonb_build_array(multiclasse_regra_vgt()) || coalesce(v_cfg -> 'regras_host', '[]'::jsonb));
      end if;
    end if;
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
$function$;

-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.editar_lobby(p_lobby uuid, p_nome text, p_pista text, p_vagas integer, p_categoria text DEFAULT NULL::text, p_carro text DEFAULT NULL::text, p_bop boolean DEFAULT true, p_regiao text DEFAULT NULL::text, p_configuracoes jsonb DEFAULT '{}'::jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  l          lobby := travar_lobby_aberto(p_lobby);
  v_nome     text  := btrim(coalesce(p_nome, ''));
  v_pista    text  := btrim(coalesce(p_pista, ''));
  v_categoria text;
  v_carro    text;
  v_bop      boolean;
  v_regiao   text  := nullif(btrim(coalesce(p_regiao, '')), '');
  v_cfg      jsonb;
  v_mudou    text[] := '{}';
  v_chave    text;
  v_rotulo   text;
begin
  if not eh_administrador() then
    perform exigir_host(l, 'gerenciar_lobby');
  end if;

  if char_length(v_nome) not between 3 and 60 then
    raise exception 'O nome do lobby precisa ter de 3 a 60 caracteres.';
  end if;
  if v_pista = '' then
    raise exception 'Informe a pista.';
  end if;
  if l.tipo = 'competitiva' then
    v_categoria := nullif(btrim(coalesce(p_categoria, '')), '');
    -- Só o administrador deixa a competitiva sem categoria (carro livre) e sem BoP (seção 43).
    if v_categoria is null and not eh_administrador() then
      raise exception 'Corrida competitiva exige uma categoria Gr.';
    end if;
    v_carro := null;
    v_bop   := case when eh_administrador() then coalesce(p_bop, true) else true end;
  else
    v_categoria := nullif(btrim(coalesce(p_categoria, '')), '');
    v_carro     := nullif(btrim(coalesce(p_carro, '')), '');
    v_bop       := coalesce(p_bop, true);
  end if;

  if p_vagas is null or p_vagas not between 2 and 16 then
    raise exception 'Vagas: de 2 a 16.';
  end if;
  if p_vagas < l.vagas then
    raise exception 'As vagas só podem aumentar: o lobby tem % vagas.', l.vagas;
  end if;

  v_cfg := validar_configuracoes(l.tipo, p_configuracoes);
  -- Competitiva não tem PP máximo (13/10): se vier, é ignorado.
  if l.tipo = 'competitiva' then
    v_cfg := v_cfg - 'pp_maximo';
  end if;

  -- O que mudou, para o aviso (na ordem do formulário).
  if v_nome      is distinct from l.nome      then v_mudou := v_mudou || 'nome'::text; end if;
  if v_pista     is distinct from l.pista     then v_mudou := v_mudou || 'pista'::text; end if;
  if v_categoria is distinct from l.categoria then v_mudou := v_mudou || 'categoria'::text; end if;
  if v_carro     is distinct from l.carro     then v_mudou := v_mudou || 'carro'::text; end if;
  if v_bop       is distinct from l.bop       then v_mudou := v_mudou || 'BoP'::text; end if;
  if p_vagas     is distinct from l.vagas     then v_mudou := v_mudou || 'vagas'::text; end if;
  for v_chave, v_rotulo in
    select * from (values
      ('voltas', 'duração'), ('minutos', 'duração'),
      ('desgaste', 'desgaste de pneus'), ('combustivel', 'consumo de combustível'),
      ('reabastecimento', 'velocidade de reabastecimento'), ('ultrapassagem', 'Sistema de Ultrapassagem'),
      ('clima', 'clima'), ('dano', 'dano'),
      ('pneus_permitidos', 'pneus permitidos'), ('pneus_obrigatorios', 'pneus obrigatórios'),
      ('paradas', 'parada obrigatória'), ('regras_host', 'regras do host'),
      ('corrida_apos_min', 'início da corrida'), ('so_carros_rua', 'só carros de rua'),
      ('fantasma', 'fantasma'), ('carros_permitidos', 'carros permitidos'),
      ('pp_maximo', 'PP máximo'), ('grid_invertido', 'grid invertido'),
      ('troca_composto', 'trocar de composto')) as t(chave, rotulo)
  loop
    if v_cfg -> v_chave is distinct from l.configuracoes -> v_chave and not v_rotulo = any (v_mudou) then
      v_mudou := v_mudou || v_rotulo;
    end if;
  end loop;
  if v_regiao is distinct from l.regiao then v_mudou := v_mudou || 'região'::text; end if;
  -- Chaves que o formulário não conhece também contam.
  if cardinality(v_mudou) = 0 and v_cfg is distinct from l.configuracoes then
    v_mudou := v_mudou || 'configurações'::text;
  end if;

  if cardinality(v_mudou) = 0 then
    return;  -- nada mudou: sem aviso
  end if;

  update lobby set
    nome = v_nome, pista = v_pista, categoria = v_categoria, carro = v_carro, bop = v_bop,
    vagas = p_vagas, regiao = v_regiao, configuracoes = v_cfg
  where id = p_lobby;

  if p_vagas > l.vagas then
    perform promover_fila(p_lobby);
  end if;

  perform notificar_lobby(p_lobby, array['grid', 'fila']::situacao_inscricao[], 'lobby_alterado',
    format('"%s" mudou (%s). Confira antes da corrida.', l.nome, array_to_string(v_mudou, ', ')),
    usuario_atual());
end
$function$;
