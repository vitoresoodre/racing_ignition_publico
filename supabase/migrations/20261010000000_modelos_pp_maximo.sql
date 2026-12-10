-- Racing Ignition — modelos digitados e PP máximo (10/10, pedido do Vitor; seção 41 da especificação)
--
-- 1. Carros permitidos nas categorias sem lista no app (Gr.1, Gr.2, Gr.4, Gr.B): o host
--    digita os modelos. Fica na mesma chave configuracoes.carros_permitidos;
--    validar_configuracoes passa a tirar espaços sobrando e nomes repetidos.
-- 2. PP máximo: configuracoes.pp_maximo (inteiro de 100 a 2000; sem a chave = sem limite),
--    na competitiva e na amistosa. É regra do lobby: quem correr acima leva DSQ do host
--    no resultado (ou do comissário, numa contestação). Nada automático.
--    Obrigatório na competitiva, ao criar e ao editar (criar_lobby e editar_lobby); a
--    validação comum não exige, para as competitivas antigas seguirem valendo nas outras
--    funções (regras do host, lobby salvo).
-- Funções copiadas de 20261008030000_carros_permitidos_dupla.sql e, a criar_lobby, de
-- 20261008000000_corrida_em_time.sql, com os acréscimos marcados
-- (create or replace mantém as permissões já dadas).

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

create or replace function editar_lobby(
  p_lobby         uuid,
  p_nome          text,
  p_pista         text,
  p_vagas         integer,
  p_categoria     text    default null,
  p_carro         text    default null,
  p_bop           boolean default true,
  p_regiao        text    default null,
  p_configuracoes jsonb   default '{}'
) returns void
language plpgsql security definer set search_path = public as $$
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
    if v_categoria is null then
      raise exception 'Corrida competitiva exige uma categoria Gr.';
    end if;
    v_carro := null;
    v_bop   := true;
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
  if l.tipo = 'competitiva' and not v_cfg ? 'pp_maximo' then
    raise exception 'Corrida competitiva exige o PP máximo.';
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
      ('pp_maximo', 'PP máximo')) as t(chave, rotulo)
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
$$;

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
  if p_tipo = 'competitiva' and not v_cfg ? 'pp_maximo' then
    raise exception 'Corrida competitiva exige o PP máximo.';
  end if;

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
