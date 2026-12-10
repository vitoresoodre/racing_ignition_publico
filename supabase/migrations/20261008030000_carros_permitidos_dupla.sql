-- Racing Ignition — carros permitidos e carro da dupla (08/10, pedido do Vitor; seção 36 da especificação)
--
-- 1. Carros permitidos: o host marca, no Criar lobby, quais carros da categoria valem
--    (por enquanto a lista do app é a dos Gr.3). Fica em configuracoes.carros_permitidos
--    (lista de nomes; sem a chave = todos da categoria). A amistosa passa a poder ter
--    categoria (opcional, só pelo site; o banco já aceitava).
-- 2. Carro da dupla (corrida em time): a dupla escolhe um carro, o mesmo para os dois,
--    até o início da corrida. Opcional; duas duplas podem escolher o mesmo carro.
--    Guardado em inscricao.carro_dupla (igual nas linhas do time).
-- Funções copiadas de 20261008010000_fantasma.sql e 20261008000000_corrida_em_time.sql,
-- com os acréscimos marcados.

alter table inscricao add column carro_dupla text check (char_length(carro_dupla) between 1 and 80);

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
      ('fantasma', 'fantasma'), ('carros_permitidos', 'carros permitidos')) as t(chave, rotulo)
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

create or replace function formar_dupla(p_lobby uuid, p_a uuid, p_b uuid) returns void
language plpgsql security definer set search_path = public as $$
begin
  -- Dupla nova começa sem carro escolhido.
  update inscricao set parceiro_id = p_b, carro_dupla = null where lobby_id = p_lobby and piloto_id = p_a;
  update inscricao set parceiro_id = p_a, carro_dupla = null where lobby_id = p_lobby and piloto_id = p_b;
  delete from dupla_convite
  where lobby_id = p_lobby
    and (de_piloto in (p_a, p_b) or para_piloto in (p_a, p_b));
end
$$;

create or replace function desfazer_dupla(p_lobby uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_usuario uuid := usuario_atual();
  l         lobby;
  eu        inscricao;
  v_nome    text;
begin
  l := travar_lobby_escolha(p_lobby);
  eu := inscricao_ativa(p_lobby, v_usuario);
  if eu.id is null then
    raise exception 'Você não está no grid nem na fila deste lobby.';
  end if;

  if eu.parceiro_id is null then
    delete from dupla_convite where lobby_id = p_lobby and de_piloto = v_usuario;
    return;
  end if;

  update inscricao set parceiro_id = null, carro_dupla = null
  where lobby_id = p_lobby and piloto_id in (v_usuario, eu.parceiro_id);
  select psn_id into v_nome from piloto where id = v_usuario;
  perform notificar(eu.parceiro_id, 'dupla_desfeita', p_lobby,
    format('%s desfez a dupla com você em "%s". Convide outro piloto ou entre no sorteio.', v_nome, l.nome));
end
$$;

create or replace function desfazer_dupla_na_saida() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  v_nome text;
  v_lobby text;
begin
  if old.situacao in ('grid', 'fila') and new.situacao not in ('grid', 'fila') then
    delete from dupla_convite
    where lobby_id = new.lobby_id and (de_piloto = new.piloto_id or para_piloto = new.piloto_id);

    if old.parceiro_id is not null then
      new.parceiro_id := null;
      new.carro_dupla := null;
      update inscricao set parceiro_id = null, carro_dupla = null
      where lobby_id = new.lobby_id and piloto_id = old.parceiro_id and parceiro_id = new.piloto_id;
      -- Na largada a fila encerra junto para todos: sem aviso.
      if new.situacao <> 'fila_encerrada' then
        select psn_id into v_nome from piloto where id = new.piloto_id;
        select nome into v_lobby from lobby where id = new.lobby_id;
        perform notificar(old.parceiro_id, 'dupla_desfeita', new.lobby_id,
          format('%s saiu de "%s" e a dupla de vocês se desfez. Convide outro piloto ou entre no sorteio.', v_nome, v_lobby));
      end if;
    end if;
  end if;
  return new;
end
$$;

create or replace function formar_times(p_lobby uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  l        lobby;
  r        record;
  v_part   uuid[];
  v_soltos uuid[];
  v_n      integer := 0;
  v_k      integer;
  v_trio   integer;
  v_nomes  text;
  v_qtd    integer;
  v_escolha integer := 0;
begin
  select * into l from lobby where id = p_lobby for update;
  if not found or l.formato_time is null or l.times_formados_em is not null then
    return;
  end if;

  update inscricao set time_numero = null where lobby_id = p_lobby and time_numero is not null;

  -- Só quem está no grid com presença confirmada (o host conta sempre).
  v_part := array(select piloto_id from inscricao
                  where lobby_id = p_lobby and situacao = 'grid' and presenca_confirmada_em is not null);

  if cardinality(v_part) >= 2 then
    -- Modo escolha: as duplas combinadas em que os dois confirmaram.
    if l.formato_time = 'escolha' then
      for r in
        select i.piloto_id, i.parceiro_id from inscricao i
        where i.lobby_id = p_lobby and i.piloto_id < i.parceiro_id
          and i.piloto_id = any (v_part) and i.parceiro_id = any (v_part)
        order by random()
      loop
        v_n := v_n + 1;
        update inscricao set time_numero = v_n
        where lobby_id = p_lobby and piloto_id in (r.piloto_id, r.parceiro_id);
      end loop;
    end if;

    v_escolha := v_n;

    -- Os demais (todos, no aleatório): duplas por sorteio.
    v_soltos := array(select piloto_id from inscricao
                      where lobby_id = p_lobby and piloto_id = any (v_part) and time_numero is null
                      order by random());
    for v_k in 1 .. cardinality(v_soltos) / 2 loop
      v_n := v_n + 1;
      update inscricao set time_numero = v_n
      where lobby_id = p_lobby and piloto_id in (v_soltos[2 * v_k - 1], v_soltos[2 * v_k]);
    end loop;

    -- Carro escolhido (seção 36) só fica nas duplas combinadas que valeram.
    update inscricao set carro_dupla = null
    where lobby_id = p_lobby and carro_dupla is not null
      and (time_numero is null or time_numero > v_escolha);

    -- Ímpar: o último do sorteio entra na dupla com a menor média de PI (empate: sorteio).
    if cardinality(v_soltos) % 2 = 1 then
      select i.time_numero into v_trio
      from inscricao i join piloto p on p.id = i.piloto_id
      where i.lobby_id = p_lobby and i.time_numero is not null
      group by i.time_numero
      order by avg(p.pi), random()
      limit 1;
      update inscricao set time_numero = v_trio
      where lobby_id = p_lobby and piloto_id = v_soltos[cardinality(v_soltos)];
    end if;

    -- Quem entra no trio leva o carro da dupla.
    update inscricao i set carro_dupla = t.carro
    from (select time_numero, max(carro_dupla) as carro from inscricao
          where lobby_id = p_lobby and time_numero is not null group by time_numero) t
    where i.lobby_id = p_lobby and i.time_numero = t.time_numero
      and i.carro_dupla is distinct from t.carro;

    for r in select piloto_id, time_numero from inscricao
             where lobby_id = p_lobby and time_numero is not null
    loop
      select string_agg(p.psn_id, ' e ' order by p.psn_id), count(*) into v_nomes, v_qtd
      from inscricao i join piloto p on p.id = i.piloto_id
      where i.lobby_id = p_lobby and i.time_numero = r.time_numero and i.piloto_id <> r.piloto_id;
      perform notificar(r.piloto_id, 'times_formados', p_lobby,
        format(case when v_qtd = 1 then 'Sua dupla em "%s": %s.' else 'Seu trio em "%s": %s.' end,
               l.nome, v_nomes));
    end loop;
  end if;

  update inscricao set carro_dupla = null
  where lobby_id = p_lobby and time_numero is null and carro_dupla is not null;

  update lobby set times_formados_em = now() where id = p_lobby;
end
$$;

-- Prazo para escolher o carro da dupla: o início da corrida (informativo; sem ele, o do lobby).
create function prazo_carro_dupla(l lobby) returns timestamptz
language sql stable security definer set search_path = public as $$
  select l.horario_largada + coalesce((l.configuracoes ->> 'corrida_apos_min')::integer, 0) * interval '1 minute'
$$;

-- Escolhe (ou limpa, com null) o carro da minha dupla; vale para todos do time.
create function escolher_carro_dupla(p_lobby uuid, p_carro text) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_usuario uuid := usuario_atual();
  l         lobby;
  eu        inscricao;
  v_carro   text := nullif(btrim(coalesce(p_carro, '')), '');
  v_lista   jsonb;
  v_membros uuid[];
  v_nome    text;
begin
  select * into l from lobby where id = p_lobby for update;
  if not found then
    raise exception 'Lobby não encontrado.';
  end if;
  if l.formato_time is null then
    raise exception 'Este lobby não é corrida em time.';
  end if;
  if l.estado <> 'agendado' or l.encerrado_em is not null or now() >= prazo_carro_dupla(l) then
    raise exception 'O carro da dupla só pode ser escolhido até o início da corrida.';
  end if;
  if v_carro is not null and char_length(v_carro) > 80 then
    raise exception 'Nome do carro muito longo.';
  end if;
  v_lista := l.configuracoes -> 'carros_permitidos';
  if v_carro is not null and v_lista is not null and not v_lista ? v_carro then
    raise exception 'Esse carro não está entre os permitidos neste lobby.';
  end if;

  select * into eu from inscricao
  where lobby_id = p_lobby and piloto_id = v_usuario and situacao in ('grid', 'fila');
  if not found then
    raise exception 'Você não está no grid deste lobby.';
  end if;

  -- Depois do início: o time formado; antes: a dupla combinada (modo escolha).
  if l.times_formados_em is not null then
    if eu.time_numero is null then
      raise exception 'Você ficou sem time nesta corrida.';
    end if;
    v_membros := array(select piloto_id from inscricao where lobby_id = p_lobby and time_numero = eu.time_numero);
  elsif eu.parceiro_id is not null then
    v_membros := array[v_usuario, eu.parceiro_id];
  else
    raise exception 'Você ainda não tem dupla. No sorteio, o carro é escolhido depois do início do lobby.';
  end if;

  update inscricao set carro_dupla = v_carro
  where lobby_id = p_lobby and piloto_id = any (v_membros);

  select psn_id into v_nome from piloto where id = v_usuario;
  insert into notificacao (usuario_id, tipo, lobby_id, texto)
  select m, 'carro_dupla', p_lobby,
         case when v_carro is null then format('%s tirou o carro da dupla em "%s".', v_nome, l.nome)
              else format('%s escolheu o carro da dupla em "%s": %s.', v_nome, l.nome, v_carro) end
  from unnest(v_membros) m
  where m <> v_usuario;
end
$$;

revoke execute on function prazo_carro_dupla(lobby)          from public, anon, authenticated;
revoke execute on function escolher_carro_dupla(uuid, text)  from public, anon;
grant  execute on function escolher_carro_dupla(uuid, text)  to authenticated;
