-- Racing Ignition — lobby salvo da competitiva com carro livre e sem BoP (10/10; seção 43)
--
-- O administrador não conseguia salvar como modelo a competitiva sem categoria e sem BoP
-- (20261010020000_competitiva_livre_admin.sql): o molde ainda exigia as duas coisas.
-- O check sai da tabela lobby_salvo e a regra fica em lobby_salvo_gravar, com a mesma
-- exceção do criar_lobby. Função copiada de 20261009000000_lobby_salvo.sql, com o
-- acréscimo marcado (create or replace mantém as permissões).

alter table lobby_salvo drop constraint lobby_salvo_check;

create or replace function lobby_salvo_gravar(
  p_piloto        uuid,
  p_nome          text,
  p_tipo          tipo_corrida,
  p_nome_lobby    text,
  p_pista         text,
  p_vagas         integer,
  p_categoria     text,
  p_carro         text,
  p_bop           boolean,
  p_regiao        text,
  p_configuracoes jsonb,
  p_paddock       uuid,
  p_formato_time  text
) returns uuid
language plpgsql security definer set search_path = public as $$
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
    if p_tipo <> 'amistosa' then
      raise exception 'A corrida em time é só amistosa.';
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
$$;
