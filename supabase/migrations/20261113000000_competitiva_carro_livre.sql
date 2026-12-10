-- Competitiva com carro livre (13/11, pedido do Vitor; seção 75 da especificação).
--
-- A competitiva do GT7 sem categoria ("Livre (sem categoria)") deixa de ser só do administrador:
-- com o parâmetro modulo_carro_livre (0 só administrador, 1 todos), qualquer host cria, sempre
-- com BoP ligado e com quatro limites obrigatórios em configuracoes.carro_livre:
--   peso_min (kg), pp_max, potencia_max (cv) e o período dos carros (ano_de/ano_ate).
-- O host cobra os limites na sala; fora deles, DSQ no resultado (o site não sabe o carro de cada um).
-- PI, print, mínimo de 6 e DNS: como em toda competitiva. O administrador continua podendo
-- deixar sem BoP e sem limites (seção 43).
--
-- Funções recriadas: criar_lobby e editar_lobby (de 20261105140000_lobby_acc.sql) e
-- lobby_salvo_gravar (de 20261024000000_competitiva_em_dupla.sql), as últimas versões.

insert into parametros (chave, valor, descricao) values
  ('modulo_carro_livre', 0, 'Competitiva com carro livre e limites (seção 75): 0 só administrador, 1 todos')
on conflict (chave) do nothing;

-- ---------------------------------------------------------------------------
-- Confere e limpa os limites. Fora da competitiva do GT7 sem categoria, a chave sai.
create function carro_livre_conferir(p_jogo text, p_tipo tipo_corrida, p_categoria text, p_cfg jsonb)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_cfg jsonb := coalesce(p_cfg, '{}');
  v_cl  jsonb := v_cfg -> 'carro_livre';
  v_lim record;
begin
  if coalesce(p_jogo, 'gt7') <> 'gt7' or p_tipo <> 'competitiva'
     or nullif(btrim(coalesce(p_categoria, '')), '') is not null then
    return v_cfg - 'carro_livre';
  end if;
  if v_cl is null or v_cl = 'null'::jsonb then
    if eh_administrador() then
      return v_cfg - 'carro_livre';   -- competitiva livre do administrador (seção 43)
    end if;
    raise exception 'Competitiva com carro livre: informe o peso mínimo, o PP máximo, a potência máxima e o período dos carros.';
  end if;
  if jsonb_typeof(v_cl) <> 'object' then
    raise exception 'Limites do carro livre inválidos.';
  end if;
  for v_lim in
    select * from (values
      ('peso_min', 'Peso mínimo', 300, 3000), ('pp_max', 'PP máximo', 100, 2000),
      ('potencia_max', 'Potência máxima', 50, 2000),
      ('ano_de', 'Ano inicial', 1900, 2100), ('ano_ate', 'Ano final', 1900, 2100)) as t(chave, nome, minimo, maximo)
  loop
    if jsonb_typeof(v_cl -> v_lim.chave) is distinct from 'number'
       or (v_cl ->> v_lim.chave)::numeric not between v_lim.minimo and v_lim.maximo
       or (v_cl ->> v_lim.chave)::numeric <> trunc((v_cl ->> v_lim.chave)::numeric) then
      raise exception '%: número inteiro de % a %.', v_lim.nome, v_lim.minimo, v_lim.maximo;
    end if;
  end loop;
  if (v_cl ->> 'ano_de')::int > (v_cl ->> 'ano_ate')::int then
    raise exception 'O ano inicial precisa ser até o ano final.';
  end if;
  -- Só as cinco chaves, como números inteiros.
  return jsonb_set(v_cfg, '{carro_livre}', jsonb_build_object(
    'peso_min', (v_cl ->> 'peso_min')::int, 'pp_max', (v_cl ->> 'pp_max')::int,
    'potencia_max', (v_cl ->> 'potencia_max')::int,
    'ano_de', (v_cl ->> 'ano_de')::int, 'ano_ate', (v_cl ->> 'ano_ate')::int));
end
$$;
revoke execute on function carro_livre_conferir(text, tipo_corrida, text, jsonb) from public, anon, authenticated;

-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.criar_lobby(p_nome text, p_pista text, p_tipo tipo_corrida, p_vagas integer, p_horario_largada timestamp with time zone, p_categoria text DEFAULT NULL::text, p_carro text DEFAULT NULL::text, p_bop boolean DEFAULT true, p_regiao text DEFAULT NULL::text, p_configuracoes jsonb DEFAULT '{}'::jsonb, p_codigo_sala text DEFAULT NULL::text, p_paddock uuid DEFAULT NULL::uuid, p_formato_time text DEFAULT NULL::text, p_jogo text DEFAULT 'gt7'::text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_usuario uuid := usuario_atual();
  v_lobby   uuid;
  v_cfg     jsonb;
  v_formato text := nullif(trim(p_formato_time), '');
  v_jogo    text := coalesce(nullif(trim(p_jogo), ''), 'gt7');
  p         paddock;
begin
  if v_jogo not in ('gt7', 'f1', 'acc') then
    raise exception 'Jogo inválido.';
  end if;
  if p_horario_largada <= now() then
    raise exception 'O início do lobby precisa ser no futuro.';
  end if;
  -- Competitiva sem categoria: carro livre com os quatro limites (seção 75, modulo_carro_livre);
  -- BoP sempre ligado. Só o administrador desliga o BoP ou deixa sem limites (seção 43).
  if v_jogo = 'gt7' and p_tipo = 'competitiva' and not eh_administrador() then
    if not p_bop then
      raise exception 'Corrida competitiva exige uma categoria Gr. e BoP ligado.';
    end if;
    if nullif(trim(p_categoria), '') is null and coalesce(param('modulo_carro_livre'), 0) < 1 then
      raise exception 'Corrida competitiva exige uma categoria Gr. e BoP ligado.';
    end if;
  end if;
  if v_formato is not null then
    if v_formato not in ('escolha', 'aleatorio') then
      raise exception 'Formato de corrida em time inválido.';
    end if;
    -- Competitiva em dupla (24/10, seção 35.9): PI individual; liberada por modulo_competitiva_dupla.
    if p_tipo = 'competitiva' and coalesce(param('modulo_competitiva_dupla'), 0) < 1 and not eh_administrador() then
      raise exception 'A competitiva em dupla ainda não está liberada.';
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
  if v_jogo = 'f1' then
    -- F1 (seção 62): configuração própria; o carro é a categoria (F1, F2, F1 World).
    v_cfg := validar_configuracoes_f1(p_configuracoes);
  elsif v_jogo = 'acc' then
    -- ACC (seção 71): configuração própria; a classe é a categoria.
    v_cfg := validar_configuracoes_acc(p_configuracoes);
  else
    v_cfg := validar_configuracoes(p_tipo, p_configuracoes)
             - array['f1_qualificacao', 'f1_distancia', 'f1_safety_car', 'f1_colisoes', 'f1_corte_curva',
                     'f1_assistencias', 'f1_parc_ferme', 'f1_volta_formacao', 'crossplay', 'acc_treino_min'];
  end if;
  -- Competitiva não tem PP máximo (13/10): se vier, é ignorado.
  if p_tipo = 'competitiva' then
    v_cfg := v_cfg - 'pp_maximo';
  end if;
  -- Carro livre (seção 75): os limites só na competitiva do GT7 sem categoria.
  v_cfg := carro_livre_conferir(v_jogo, p_tipo, p_categoria, v_cfg);

  insert into lobby (host_id, nome, pista, regiao, tipo, categoria, carro, bop, vagas,
                     configuracoes, horario_largada, horario_original, paddock_id, formato_time, jogo)
  values (v_usuario, trim(p_nome), trim(p_pista), p_regiao, p_tipo,
          nullif(trim(p_categoria), ''),
          case when p_tipo = 'amistosa' and v_jogo = 'gt7' then nullif(trim(p_carro), '') end,
          case when v_jogo = 'acc' then true else p_bop end, p_vagas, v_cfg,
          p_horario_largada, p_horario_largada, p_paddock, v_formato, v_jogo)
  returning id into v_lobby;

  if nullif(trim(p_codigo_sala), '') is not null and v_jogo in ('gt7', 'acc') then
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
$function$;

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
  v_vagas_max integer := lobby_vagas_max(l.jogo);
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
    -- Sem categoria: carro livre com os limites (seção 75); só o administrador desliga o BoP (seção 43).
    if v_categoria is null and not eh_administrador()
       and (l.jogo <> 'gt7' or coalesce(param('modulo_carro_livre'), 0) < 1) then
      raise exception 'Corrida competitiva exige uma categoria Gr.';
    end if;
    v_carro := null;
    v_bop   := case when eh_administrador() then coalesce(p_bop, true) else true end;
  else
    v_categoria := nullif(btrim(coalesce(p_categoria, '')), '');
    v_carro     := case when l.jogo = 'gt7' then nullif(btrim(coalesce(p_carro, '')), '') end;
    v_bop       := case when l.jogo = 'acc' then true else coalesce(p_bop, true) end;
  end if;

  if p_vagas is null or p_vagas not between 2 and v_vagas_max then
    raise exception 'Vagas: de 2 a %.', v_vagas_max;
  end if;
  if p_vagas < l.vagas then
    raise exception 'As vagas só podem aumentar: o lobby tem % vagas.', l.vagas;
  end if;

  if l.jogo = 'f1' then
    v_cfg := validar_configuracoes_f1(p_configuracoes);
  elsif l.jogo = 'acc' then
    v_cfg := validar_configuracoes_acc(p_configuracoes);
  else
    v_cfg := validar_configuracoes(l.tipo, p_configuracoes);
  end if;
  -- Competitiva não tem PP máximo (13/10): se vier, é ignorado.
  if l.tipo = 'competitiva' then
    v_cfg := v_cfg - 'pp_maximo';
  end if;
  -- Carro livre (seção 75): os limites só na competitiva do GT7 sem categoria.
  v_cfg := carro_livre_conferir(l.jogo, l.tipo, v_categoria, v_cfg);

  -- O que mudou, para o aviso (na ordem do formulário).
  if v_nome      is distinct from l.nome      then v_mudou := v_mudou || 'nome'::text; end if;
  if v_pista     is distinct from l.pista     then v_mudou := v_mudou || 'pista'::text; end if;
  if v_categoria is distinct from l.categoria then v_mudou := v_mudou || (case when l.jogo = 'acc' then 'classe' else 'categoria' end)::text; end if;
  if v_carro     is distinct from l.carro     then v_mudou := v_mudou || 'carro'::text; end if;
  if v_bop       is distinct from l.bop       then v_mudou := v_mudou || (case when l.jogo = 'f1' then 'performance dos carros' else 'BoP' end)::text; end if;
  if p_vagas     is distinct from l.vagas     then v_mudou := v_mudou || 'vagas'::text; end if;
  for v_chave, v_rotulo in
    select * from (values
      ('acc_treino_min', 'treino'), ('qualificacao_min', 'qualificação'),
      ('voltas', 'duração'), ('minutos', 'duração'),
      ('desgaste', 'desgaste de pneus'), ('combustivel', 'consumo de combustível'),
      ('reabastecimento', 'velocidade de reabastecimento'), ('ultrapassagem', 'Sistema de Ultrapassagem'),
      ('clima', 'clima'), ('dano', 'dano'),
      ('pneus_permitidos', 'pneus permitidos'), ('pneus_obrigatorios', 'pneus obrigatórios'),
      ('paradas', 'parada obrigatória'), ('regras_host', 'regras do host'),
      ('corrida_apos_min', 'início da corrida'), ('so_carros_rua', 'só carros de rua'),
      ('fantasma', 'fantasma'), ('carros_permitidos', 'carros permitidos'),
      ('pp_maximo', 'PP máximo'), ('grid_invertido', 'grid invertido'),
      ('troca_composto', 'trocar de composto'), ('carro_livre', 'limites do carro'),
      ('f1_qualificacao', 'qualificação'), ('f1_distancia', 'distância'),
      ('f1_safety_car', 'safety car'), ('f1_colisoes', 'colisões'), ('f1_corte_curva', 'corte de curva'),
      ('f1_assistencias', 'assistências'), ('f1_parc_ferme', 'parc fermé'),
      ('f1_volta_formacao', 'volta de formação'), ('crossplay', 'crossplay'),
      ('f1_corridas', 'corridas')) as t(chave, rotulo)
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

CREATE OR REPLACE FUNCTION public.lobby_salvo_gravar(p_piloto uuid, p_nome text, p_tipo tipo_corrida, p_nome_lobby text, p_pista text, p_vagas integer, p_categoria text, p_carro text, p_bop boolean, p_regiao text, p_configuracoes jsonb, p_paddock uuid, p_formato_time text)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_nome       text := btrim(coalesce(p_nome, ''));
  v_nome_lobby text := btrim(coalesce(p_nome_lobby, ''));
  v_pista      text := btrim(coalesce(p_pista, ''));
  v_categoria  text := nullif(btrim(coalesce(p_categoria, '')), '');
  v_formato    text := nullif(btrim(coalesce(p_formato_time, '')), '');
  v_limite     integer;
  v_tem        integer;
  v_cfg        jsonb;
  v_id         uuid;
begin
  if coalesce(param('modulo_lobby_salvo'), 0) < 1 and not eh_administrador() then
    raise exception 'Salvar lobby ainda não está liberado.';
  end if;

  if char_length(v_nome) not between 3 and 40 then
    raise exception 'O nome do modelo precisa ter de 3 a 40 caracteres.';
  end if;
  if char_length(v_nome_lobby) not between 3 and 60 then
    raise exception 'O nome do lobby precisa ter de 3 a 60 caracteres.';
  end if;
  if v_pista = '' then
    raise exception 'Informe a pista.';
  end if;
  if p_vagas is null or p_vagas not between 2 and 16 then
    raise exception 'Vagas: de 2 a 16.';
  end if;
  -- Competitiva: BoP ligado; sem categoria, só o carro livre com os limites (seção 75).
  -- O administrador guarda sem BoP e sem limites (seção 43).
  if p_tipo = 'competitiva' and not eh_administrador()
     and (not coalesce(p_bop, true) or (v_categoria is null and coalesce(param('modulo_carro_livre'), 0) < 1)) then
    raise exception 'Corrida competitiva exige uma categoria Gr. e BoP ligado.';
  end if;
  if v_formato is not null then
    if v_formato not in ('escolha', 'aleatorio') then
      raise exception 'Formato de corrida em time inválido.';
    end if;
    -- Competitiva em dupla (24/10, seção 35.9): PI individual; liberada por modulo_competitiva_dupla.
    if p_tipo = 'competitiva' and coalesce(param('modulo_competitiva_dupla'), 0) < 1 and not eh_administrador() then
      raise exception 'A competitiva em dupla ainda não está liberada.';
    end if;
  end if;
  v_cfg := validar_configuracoes(p_tipo, p_configuracoes);
  v_cfg := carro_livre_conferir('gt7', p_tipo, v_categoria, v_cfg);

  -- Um de cada vez por piloto, para a contagem valer.
  perform 1 from piloto where id = p_piloto for update;
  v_limite := limite_lobby_salvo(p_piloto);
  select count(*) into v_tem from lobby_salvo where piloto_id = p_piloto;
  if v_limite is not null and v_limite <= 0 then
    raise exception 'Salvar lobby é do plano Piloto Plus em diante.';
  end if;
  if v_limite is not null and v_tem >= v_limite then
    if cota_plano(p_piloto, 'lobby_salvo_max') is null then
      raise exception 'Você já tem % lobbies salvos, o máximo. Exclua um para salvar outro.', v_tem;
    end if;
    raise exception 'Seu plano % guarda % %. Exclua um para salvar outro.',
      nome_plano(plano_vigente(p_piloto)), v_limite,
      case when v_limite = 1 then 'lobby salvo' else 'lobbies salvos' end;
  end if;

  begin
    insert into lobby_salvo (piloto_id, nome, tipo, nome_lobby, pista, regiao, categoria, carro, bop, vagas,
                             configuracoes, paddock_id, formato_time)
    values (p_piloto, v_nome, p_tipo, v_nome_lobby, v_pista, nullif(btrim(coalesce(p_regiao, '')), ''),
            v_categoria,
            case when p_tipo = 'amistosa' then nullif(btrim(coalesce(p_carro, '')), '') end,
            case when p_tipo = 'competitiva' and not eh_administrador() then true else coalesce(p_bop, true) end,
            p_vagas, v_cfg,
            (select id from paddock where id = p_paddock), v_formato)
    returning id into v_id;
  exception when unique_violation then
    raise exception 'Você já tem um lobby salvo com esse nome.';
  end;
  return v_id;
end
$function$;
