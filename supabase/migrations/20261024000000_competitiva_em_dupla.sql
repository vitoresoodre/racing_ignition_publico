-- Competitiva em dupla (24/10, pedido do Vitor; seção 35.9 da especificação).
--
-- A corrida em dupla deixa de ser só amistosa. Na competitiva, o PI continua individual
-- (cada piloto pela própria posição, cálculo 4.7 sem mudança); os pontos da dupla são só o
-- placar do lobby (src/lib/times.ts). Mínimo de 6, DNS, print obrigatório e a virada para
-- amistosa com menos de 6 na largada seguem como em toda competitiva.
--
-- * parâmetro modulo_competitiva_dupla (0 só o administrador, 1 todos; nasce em 1, decisão do Vitor);
-- * saem as travas "formato_time só na amistosa" de lobby e lobby_salvo;
-- * criar_lobby e lobby_salvo_gravar (definições do banco em 24/10) trocam o "só amistosa"
--   pela liberação do parâmetro. A cota do plano segue a mesma: conta como competitiva
--   (exigir_cota_lobby) e exige a corrida em dupla do plano (lobby_time_conferir).

insert into parametros (chave, valor, descricao) values
  ('modulo_competitiva_dupla', 1, 'Competitiva em dupla: 0 só o administrador, 1 todos (seção 35.9)');

alter table lobby drop constraint lobby_time_so_amistosa;
alter table lobby_salvo drop constraint lobby_salvo_check1;

CREATE OR REPLACE FUNCTION public.criar_lobby(p_nome text, p_pista text, p_tipo tipo_corrida, p_vagas integer, p_horario_largada timestamp with time zone, p_categoria text DEFAULT NULL::text, p_carro text DEFAULT NULL::text, p_bop boolean DEFAULT true, p_regiao text DEFAULT NULL::text, p_configuracoes jsonb DEFAULT '{}'::jsonb, p_codigo_sala text DEFAULT NULL::text, p_paddock uuid DEFAULT NULL::uuid, p_formato_time text DEFAULT NULL::text)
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
  p         paddock;
begin
  if p_horario_largada <= now() then
    raise exception 'O início do lobby precisa ser no futuro.';
  end if;
  -- Só o administrador cria competitiva sem categoria (carro livre) e sem BoP (seção 43).
  if p_tipo = 'competitiva' and (nullif(trim(p_categoria), '') is null or not p_bop) and not eh_administrador() then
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
  -- Competitiva não tem PP máximo (13/10): se vier, é ignorado.
  if p_tipo = 'competitiva' then
    v_cfg := v_cfg - 'pp_maximo';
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
  -- Só o administrador guarda competitiva sem categoria (carro livre) e sem BoP (seção 43).
  if p_tipo = 'competitiva' and (v_categoria is null or not coalesce(p_bop, true)) and not eh_administrador() then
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
