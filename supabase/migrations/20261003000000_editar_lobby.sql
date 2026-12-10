-- Racing Ignition — host edita o lobby até o início (03/10, seção 5.7 da especificação)
--
-- editar_lobby: o host (em lobby de paddock, também quem tem a permissão "gerenciar_lobby";
-- o administrador sempre) muda nome, pista, região, categoria/carro, BoP (só amistosa),
-- vagas e as configurações (duração, pneus, paradas, desgaste, combustível, reabastecimento,
-- Sistema de Ultrapassagem, clima, dano, regras do host, início da corrida) até o início do
-- lobby. Tipo e horário não mudam aqui (o horário muda pelo adiar_lobby).
-- Vagas não ficam abaixo de quem já está no grid; vagas a mais puxam a fila.
-- Grid e fila recebem um aviso dizendo o que mudou; presenças confirmadas continuam valendo.
--
-- editar_regras_host passa a valer até o início do lobby (antes: até a confirmação abrir).

create function editar_lobby(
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
  v_no_grid  integer;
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
  select count(*) into v_no_grid from inscricao where lobby_id = p_lobby and situacao = 'grid';
  if p_vagas < v_no_grid then
    raise exception 'O grid já tem % pilotos: as vagas não podem ficar abaixo disso.', v_no_grid;
  end if;

  v_cfg := validar_configuracoes(l.tipo, p_configuracoes);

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
      ('corrida_apos_min', 'início da corrida')) as t(chave, rotulo)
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

revoke execute on function editar_lobby(uuid, text, text, integer, text, text, boolean, text, jsonb) from public, anon;
grant  execute on function editar_lobby(uuid, text, text, integer, text, text, boolean, text, jsonb) to authenticated;

-- Igual à versão de 20260930000000, valendo até o início do lobby (travar_lobby_aberto).
create or replace function editar_regras_host(p_lobby uuid, p_regras jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare
  l     lobby := travar_lobby_aberto(p_lobby);
  v_cfg jsonb;
begin
  perform exigir_host(l, 'gerenciar_lobby');

  v_cfg := validar_configuracoes(l.tipo,
    (l.configuracoes - 'regras_host') || jsonb_build_object('regras_host', coalesce(p_regras, '[]'::jsonb)));
  if v_cfg -> 'regras_host' is not distinct from l.configuracoes -> 'regras_host' then
    return;  -- nada mudou: sem aviso
  end if;

  update lobby set configuracoes = v_cfg where id = p_lobby;

  perform notificar_lobby(p_lobby, array['grid', 'fila']::situacao_inscricao[], 'regras_alteradas',
    format('As regras de "%s" mudaram. Confira antes da corrida.', l.nome), usuario_atual());
end
$$;
