-- Lobby multiclasse (seção 55, 19/10): Gr.3 + Gr.1 na mesma sala.
--
-- As vagas são divididas meio a meio (8 + 8 com 16). Quem entra escolhe a classe; cada classe
-- tem a sua fila. BoP sempre ligado e a regra "Proibido usar carros Gr.1 VGT" sempre nas
-- regras do host. Amistosa ou competitiva. Na competitiva, cada classe é uma corrida à parte:
-- dois vencedores e duas poles; o PI é de 25 a 0 dentro da classe, e a classe que não chega
-- ao mínimo de pilotos fica só com os DNS. Vantagem do Piloto Elite (e do Líder) quando as
-- cotas valem (multiclasse_<plano>, só com modulo_planos = 1); liberado por modulo_multiclasse.
--
-- 1. Parâmetros; colunas inscricao.classe, resultado_corrida.classe e posicao_geral.
-- 2. lobby.configuracoes.multiclasse (true; validado em validar_configuracoes, que põe a regra
--    dos VGT); gatilhos em lobby (permissão, vagas pares, categoria e BoP) e em inscricao (classe).
-- 3. entrar_lobby_classe e trocar_classe; entrar_lobby, promover_fila, tick (5 min antes),
--    competitiva_curta_vira_amistosa, criar_lobby_secundario e ir_para_secundario por classe.
-- 4. publicar_resultado guarda a classe e a posição dentro da classe (a ordem geral fica em
--    posicao_geral); pi_proxima_corrida e pi_aplicar com a classe (multiclasse_classe_vale).
-- Funções copiadas do banco (últimas versões), com as trocas marcadas "Multiclasse".

insert into parametros (chave, valor, descricao) values
  ('modulo_multiclasse', 0, 'Lobby multiclasse Gr.3 + Gr.1 (seção 55): 0 = só o administrador; 1 = liberado (pelo plano, com modulo_planos = 1)'),
  ('multiclasse_piloto', 0, 'Plano Piloto cria lobby multiclasse (só com modulo_planos = 1)'),
  ('multiclasse_plus', 0, 'Plano Piloto Plus cria lobby multiclasse (só com modulo_planos = 1)'),
  ('multiclasse_elite', 1, 'Plano Piloto Elite cria lobby multiclasse (só com modulo_planos = 1)'),
  ('multiclasse_lider', 1, 'Plano Líder do Paddock cria lobby multiclasse (só com modulo_planos = 1)');

alter table inscricao add column classe text check (classe in ('Gr.1', 'Gr.3'));
alter table resultado_corrida
  add column classe text,
  add column posicao_geral integer,
  add column posicao_largada_geral integer;

-- ---------------------------------------------------------------------------
-- Ajudantes
-- ---------------------------------------------------------------------------

create function lobby_eh_multiclasse(p_cfg jsonb) returns boolean
language sql immutable set search_path = public as $$
  select coalesce((p_cfg ->> 'multiclasse')::boolean, false)
$$;

create function multiclasse_regra_vgt() returns text
language sql immutable set search_path = public as $$
  select 'Proibido usar carros Gr.1 VGT'::text
$$;

create function pode_multiclasse() returns boolean
language sql stable security definer set search_path = public as $$
  select eh_administrador()
      or (coalesce(param('modulo_multiclasse'), 0) >= 1 and coalesce(cota_plano(usuario_atual(), 'multiclasse'), 1) >= 1)
$$;

-- A classe chegou ao mínimo de pilotos (sem classe, sempre vale).
create function multiclasse_classe_vale(p_corrida uuid, p_classe text) returns boolean
language sql stable security definer set search_path = public as $$
  select p_classe is null or (
    select count(*) from resultado_corrida
    where corrida_id = p_corrida and classe = p_classe and status <> 'DNS' and piloto_id is not null
  ) >= param('minimo_pilotos_competitiva')
$$;

-- ---------------------------------------------------------------------------
-- Gatilhos
-- ---------------------------------------------------------------------------

create function lobby_multiclasse_conferir() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'UPDATE' and lobby_eh_multiclasse(new.configuracoes) is distinct from lobby_eh_multiclasse(old.configuracoes) then
    raise exception 'O multiclasse não muda depois que o lobby é criado.';
  end if;
  if not lobby_eh_multiclasse(new.configuracoes) then
    return new;
  end if;
  if tg_op = 'INSERT' and not pode_multiclasse() then
    if coalesce(param('modulo_multiclasse'), 0) < 1 then
      raise exception 'O lobby multiclasse ainda não está liberado.';
    end if;
    raise exception 'O lobby multiclasse é dos planos Piloto Elite e Líder do Paddock.';
  end if;
  if new.vagas % 2 <> 0 or new.vagas < 4 then
    raise exception 'No multiclasse, as vagas são divididas meio a meio: escolha um número par, de 4 a 16.';
  end if;
  if new.formato_time is not null then
    raise exception 'O multiclasse não combina com corrida em time.';
  end if;
  new.categoria := 'Gr.1 + Gr.3';
  new.bop       := true;
  new.carro     := null;
  return new;
end
$$;

create trigger lobby_multiclasse_conferir before insert or update on lobby
  for each row execute function lobby_multiclasse_conferir();

create function inscricao_classe_conferir() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  v_cfg  jsonb;
  v_host uuid;
begin
  select configuracoes, host_id into v_cfg, v_host from lobby where id = new.lobby_id;
  if not lobby_eh_multiclasse(v_cfg) then
    new.classe := null;
    return new;
  end if;
  if new.situacao in ('grid', 'fila') and new.classe is null then
    if new.piloto_id = v_host then
      new.classe := 'Gr.3';  -- o host começa na Gr.3 e troca se quiser
    else
      raise exception 'Escolha a classe (Gr.3 ou Gr.1) para entrar neste lobby.';
    end if;
  end if;
  return new;
end
$$;

create trigger inscricao_classe_conferir before insert or update of situacao, classe on inscricao
  for each row execute function inscricao_classe_conferir();

-- ---------------------------------------------------------------------------
-- Entrar e trocar de classe
-- ---------------------------------------------------------------------------

create function entrar_lobby_classe(p_lobby uuid, p_classe text) returns situacao_inscricao
language plpgsql security definer set search_path = public as $$
declare
  v_usuario  uuid  := usuario_atual();
  l          lobby := travar_lobby_aberto(p_lobby);
  v_ocupadas integer;
  v_situacao situacao_inscricao;
begin
  if not lobby_eh_multiclasse(l.configuracoes) then
    raise exception 'Este lobby não é multiclasse.';
  end if;
  if p_classe is null or p_classe not in ('Gr.1', 'Gr.3') then
    raise exception 'Escolha a classe: Gr.3 ou Gr.1.';
  end if;
  if exists (select 1 from inscricao
             where lobby_id = p_lobby and piloto_id = v_usuario and situacao in ('grid', 'fila')) then
    raise exception 'Você já está neste lobby.';
  end if;

  select count(*) into v_ocupadas
  from inscricao where lobby_id = p_lobby and situacao = 'grid' and classe = p_classe;
  v_situacao := case when v_ocupadas < l.vagas / 2 then 'grid' else 'fila' end;

  insert into inscricao (lobby_id, piloto_id, situacao, entrou_grid_em, entrou_fila_em, classe)
  values (p_lobby, v_usuario, v_situacao,
          case when v_situacao = 'grid' then now() end,
          case when v_situacao = 'fila' then now() end, p_classe)
  on conflict (lobby_id, piloto_id) do update set
    situacao               = excluded.situacao,
    entrou_grid_em         = excluded.entrou_grid_em,
    entrou_fila_em         = excluded.entrou_fila_em,
    classe                 = excluded.classe,
    isento_dns             = false,
    presenca_confirmada_em = null,
    confirmado_por         = null,
    saiu_em                = null;

  perform registrar_lobby(p_lobby, l.nome, 'escolheu_classe', v_usuario, p_classe);
  return v_situacao;
end
$$;

-- Troca de classe: para a outra classe se ela tem vaga no grid; quem está na fila também
-- pode ir para a fila da outra classe.
create function trocar_classe(p_lobby uuid, p_classe text) returns situacao_inscricao
language plpgsql security definer set search_path = public as $$
declare
  v_usuario  uuid  := usuario_atual();
  l          lobby := travar_lobby_aberto(p_lobby);
  i          inscricao;
  v_ocupadas integer;
  v_situacao situacao_inscricao;
begin
  if not lobby_eh_multiclasse(l.configuracoes) then
    raise exception 'Este lobby não é multiclasse.';
  end if;
  if p_classe is null or p_classe not in ('Gr.1', 'Gr.3') then
    raise exception 'Escolha a classe: Gr.3 ou Gr.1.';
  end if;
  select * into i from inscricao
  where lobby_id = p_lobby and piloto_id = v_usuario and situacao in ('grid', 'fila') for update;
  if not found then
    raise exception 'Você não está neste lobby.';
  end if;
  if i.classe = p_classe then
    raise exception 'Você já está na %.', p_classe;
  end if;

  select count(*) into v_ocupadas
  from inscricao where lobby_id = p_lobby and situacao = 'grid' and classe = p_classe;
  if v_ocupadas < l.vagas / 2 then
    v_situacao := 'grid';
  elsif i.situacao = 'fila' then
    v_situacao := 'fila';
  else
    raise exception 'A % está cheia.', p_classe;
  end if;

  update inscricao set
    classe         = p_classe,
    situacao       = v_situacao,
    entrou_grid_em = case when v_situacao = 'grid' then coalesce(case when i.situacao = 'grid' then i.entrou_grid_em end, now()) end,
    entrou_fila_em = case when v_situacao = 'fila' then now() end
  where id = i.id;

  perform registrar_lobby(p_lobby, l.nome, 'trocou_classe', v_usuario, format('de %s para %s', i.classe, p_classe));
  if i.situacao = 'grid' then
    perform promover_fila(p_lobby);
  end if;
  return v_situacao;
end
$$;

-- Vaga livre na classe (ou no lobby, sem multiclasse): sobe o primeiro da fila dessa classe.
create or replace function promover_fila(p_lobby uuid) returns integer
language plpgsql security definer set search_path = public as $$
declare
  l            lobby;
  i            inscricao;
  v_multi      boolean;
  v_limite     integer;
  v_promovidos integer := 0;
begin
  select * into l from lobby where id = p_lobby;
  if l.estado <> 'agendado' or now() >= l.horario_largada then
    return 0;
  end if;
  v_multi := lobby_eh_multiclasse(l.configuracoes);
  v_limite := case when v_multi then l.vagas / 2 else l.vagas end;

  for i in
    select * from inscricao
    where lobby_id = p_lobby and situacao = 'fila'
    order by entrou_fila_em
  loop
    -- Multiclasse: cada classe tem metade das vagas e a sua fila.
    if (select count(*) from inscricao g
        where g.lobby_id = p_lobby and g.situacao = 'grid' and (not v_multi or g.classe = i.classe)) >= v_limite then
      continue;
    end if;

    update inscricao set
      situacao = 'grid',
      entrou_grid_em = now(),
      isento_dns = now() > l.horario_largada - param('isencao_fila_min_antes') * interval '1 minute'
    where id = i.id;

    perform notificar(i.piloto_id, 'entrou_no_grid', p_lobby,
      format('Abriu vaga: você entrou no grid de "%s". Não esqueça de confirmar presença.', l.nome));
    v_promovidos := v_promovidos + 1;
  end loop;

  return v_promovidos;
end
$$;

-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.entrar_lobby(p_lobby uuid)
 RETURNS situacao_inscricao
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_usuario  uuid  := usuario_atual();
  l          lobby := travar_lobby_aberto(p_lobby);
  v_ocupadas integer;
  v_situacao situacao_inscricao;
begin
  -- Multiclasse (seção 55): a entrada é por entrar_lobby_classe.
  if lobby_eh_multiclasse(l.configuracoes) then
    raise exception 'Escolha a classe (Gr.3 ou Gr.1) para entrar neste lobby.';
  end if;
  if exists (select 1 from inscricao
             where lobby_id = p_lobby and piloto_id = v_usuario
               and situacao in ('grid', 'fila')) then
    raise exception 'Você já está neste lobby.';
  end if;

  select count(*) into v_ocupadas
  from inscricao where lobby_id = p_lobby and situacao = 'grid';

  v_situacao := case when v_ocupadas < l.vagas then 'grid' else 'fila' end;

  -- Quem saiu e volta recomeça a inscrição, mas o DNS da saída anterior (gera_dns)
  -- é mantido: na publicação, só vira DNS quem não estiver no grid na largada.
  -- Assim, voltar para a fila não "apaga" uma falta.
  insert into inscricao (lobby_id, piloto_id, situacao, entrou_grid_em, entrou_fila_em)
  values (p_lobby, v_usuario, v_situacao,
          case when v_situacao = 'grid' then now() end,
          case when v_situacao = 'fila' then now() end)
  on conflict (lobby_id, piloto_id) do update set
    situacao               = excluded.situacao,
    entrou_grid_em         = excluded.entrou_grid_em,
    entrou_fila_em         = excluded.entrou_fila_em,
    isento_dns             = false,
    presenca_confirmada_em = null,
    confirmado_por         = null,
    saiu_em                = null;

  return v_situacao;
end
$function$;

-- ---------------------------------------------------------------------------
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
CREATE OR REPLACE FUNCTION public.tick()
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  l          lobby;
  i          inscricao;
  v_fila     integer;
  v_pi       boolean  := param('modulo_pi') <> 0;
  v_conf     interval := param('confirmacao_min_antes') * interval '1 minute';
  v_remocao  interval := param('remocao_min_antes') * interval '1 minute';
  v_prazo    interval := param('prazo_resultado_horas') * interval '1 hour';
  v_cancelar interval := param('cancelamento_auto_dias') * interval '1 day';
  v_encerrar interval := param('encerramento_auto_horas') * interval '1 hour';
  v_amist_obrig boolean := param('amistosa_exige_resultado') <> 0;
  v_sem_codigo  boolean := param('modulo_host_sem_codigo') <> 0;
  v_punicao     numeric := param('punicao_host_sem_codigo');
  v_consequencia text;
begin
  -- Seção 5.11: o que acontece se a sala chegar ao início sem código (para os avisos ao host).
  v_consequencia := ' Sem ele no início, o lobby é cancelado'
    || case when v_pi and v_punicao > 0 then format(' e você perde %s PI.', formatar_pi_curto(v_punicao)) else '.' end;

  -- 30 min antes: abre a confirmação; avisa se falta o código da sala
  for l in
    select * from lobby
    where estado = 'agendado' and aviso_confirmacao_em is null
      and now() >= horario_largada - v_conf and now() < horario_largada
    for update skip locked
  loop
    -- Só para quem ainda não confirmou (depois de um adiamento, quem já confirmou continua confirmado).
    insert into notificacao (usuario_id, tipo, lobby_id, texto)
    select g.piloto_id, 'confirmacao_aberta', l.id, format('A confirmação de presença de "%s" está aberta.', l.nome)
    from inscricao g
    where g.lobby_id = l.id and g.situacao = 'grid' and g.presenca_confirmada_em is null;

    if not lobby_tem_codigo(l.id) then
      perform notificar_lobby(l.id, array['grid']::situacao_inscricao[], 'codigo_pendente',
        format('"%s": o host ainda não informou o código da sala.', l.nome), l.host_id);
      perform notificar(l.host_id, 'codigo_pendente', l.id,
        format('Informe o código da sala de "%s".', l.nome) || case when v_sem_codigo then v_consequencia else '' end);
    end if;

    update lobby set aviso_confirmacao_em = now() where id = l.id;
  end loop;

  -- 5 min antes: não confirmados dão lugar à fila; sai primeiro quem entrou no grid por último
  for l in
    select * from lobby
    where estado = 'agendado' and remocao_feita_em is null
      and now() >= horario_largada - v_remocao and now() < horario_largada
    for update skip locked
  loop
    -- Multiclasse (seção 55): cada classe dá lugar só à sua fila (sem multiclasse, classe é null).
    for i in
      select x.* from inscricao x
      where x.id in (
        select s.id from (
          select g.id,
                 row_number() over (partition by g.classe order by g.entrou_grid_em desc) as n,
                 (select count(*) from inscricao f
                  where f.lobby_id = l.id and f.situacao = 'fila' and f.classe is not distinct from g.classe) as na_fila
          from inscricao g
          where g.lobby_id = l.id and g.situacao = 'grid'
            and g.presenca_confirmada_em is null
            and g.piloto_id <> l.host_id
        ) s
        where s.n <= s.na_fila)
    loop
      update inscricao set situacao = 'removido', saiu_em = now(),
        gera_dns = i.gera_dns or saida_gera_dns(l, i)
      where id = i.id;
      perform notificar(i.piloto_id, 'perdeu_vaga', l.id,
        format('Você perdeu a vaga em "%s" por não confirmar presença.', l.nome));
    end loop;

    perform promover_fila(l.id);

    -- Último aviso ao host que ainda não informou o código (seção 5.11).
    if v_sem_codigo and not lobby_tem_codigo(l.id) then
      perform notificar(l.host_id, 'codigo_pendente', l.id,
        format('"%s" começa em poucos minutos e a sala está sem código.', l.nome) || v_consequencia);
    end if;

    update lobby set remocao_feita_em = now() where id = l.id;
  end loop;

  -- Largada: fecha inscrições e encerra a fila (sem penalidade); corrida em time forma os times
  for l in
    select * from lobby
    where estado = 'agendado' and fechado_em is null and now() >= horario_largada
    for update skip locked
  loop
    -- Sem código da sala no início: cancela e pune só o host (seção 5.11).
    if v_sem_codigo and not lobby_tem_codigo(l.id) then
      perform lobby_sem_codigo_cancelar(l.id);
      continue;
    end if;
    perform notificar_lobby(l.id, array['fila']::situacao_inscricao[], 'fila_encerrada',
      format('O lobby "%s" começou e a fila foi encerrada.', l.nome));
    update inscricao set situacao = 'fila_encerrada' where lobby_id = l.id and situacao = 'fila';
    update lobby set fechado_em = now() where id = l.id;
    -- Competitiva que larga com menos pilotos que o mínimo vira amistosa (seção 5.10): os 6 não
    -- vêm mais, então não vale PI, ninguém leva DNS e o lobby encerra sozinho como amistosa.
    if l.tipo = 'competitiva' then
      perform competitiva_curta_vira_amistosa(l.id);
    end if;
    if l.formato_time is not null then
      perform formar_times(l.id);
    end if;
  end loop;

  -- Módulo PI desligado: o lobby encerra sozinho, sem resultado.
  if not v_pi then
    update lobby set encerrado_em = now()
    where estado = 'agendado' and encerrado_em is null
      and now() >= horario_largada + v_encerrar;
    return;
  end if;

  -- Turno do PI (seção 30): fechamento, divisões por decil e reinício suave.
  perform turno_tick();

  -- Amistosa sem resultado obrigatório: encerra sozinha, como no módulo desligado.
  update lobby set encerrado_em = now()
  where estado = 'agendado' and encerrado_em is null and tipo = 'amistosa'
    and not v_amist_obrig and now() >= horario_largada + v_encerrar
    and not exists (select 1 from campeonato_lobby cl where cl.lobby_id = lobby.id);  -- etapa de campeonato: resultado obrigatório

  -- 48 h após a largada sem resultado: vai para os supervisores
  for l in
    select * from lobby
    where estado = 'agendado' and encerrado_em is null and enviado_supervisor_em is null
      and (tipo = 'competitiva' or v_amist_obrig or exists (select 1 from campeonato_lobby cl where cl.lobby_id = lobby.id))
      and now() >= horario_largada + v_prazo
    for update skip locked
  loop
    perform notificar(l.host_id, 'prazo_resultado', l.id,
      format('O prazo para publicar o resultado de "%s" acabou. A corrida foi para os comissários.', l.nome));
    update lobby set enviado_supervisor_em = now() where id = l.id;
  end loop;

  -- 7 dias após a largada sem resultado: cancela (ninguém tem o PI alterado)
  for l in
    select * from lobby
    where estado = 'agendado' and encerrado_em is null and now() >= horario_largada + v_cancelar
      and (tipo = 'competitiva' or v_amist_obrig or exists (select 1 from campeonato_lobby cl where cl.lobby_id = lobby.id))
    for update skip locked
  loop
    update lobby set estado = 'cancelado', cancelado_por = 'sistema', cancelado_em = now()
    where id = l.id;
    perform notificar_lobby(l.id, array['grid']::situacao_inscricao[], 'lobby_cancelado',
      format('"%s" foi cancelado automaticamente: ficou sem resultado.', l.nome), l.host_id);
    perform notificar(l.host_id, 'lobby_cancelado', l.id,
      format('"%s" foi cancelado automaticamente: ficou sem resultado.', l.nome));
  end loop;
end
$function$;

-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.competitiva_curta_vira_amistosa(p_lobby uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  l       lobby;
  v_grid  integer;
  v_min   integer := param('minimo_pilotos_competitiva');
begin
  select * into l from lobby where id = p_lobby for update;
  if not found or l.tipo <> 'competitiva' or exists (select 1 from corrida where lobby_id = p_lobby) then
    return false;
  end if;
  -- Multiclasse (seção 55): vale a classe mais cheia; basta uma chegar ao mínimo.
  select coalesce(max(n), 0) into v_grid from (
    select count(*) as n from inscricao
    where lobby_id = p_lobby and situacao = 'grid' and not coalesce(nao_pontua, false)
    group by classe) s;
  if v_grid >= v_min then
    return false;
  end if;

  update lobby set tipo = 'amistosa', virou_amistosa_em = now() where id = p_lobby;

  perform registrar_lobby(p_lobby, l.nome, 'virou_amistosa', l.host_id,
    format('largou com %s %s; o mínimo da competitiva é %s', v_grid, case when v_grid = 1 then 'piloto' else 'pilotos' end, v_min));
  perform notificar_lobby(p_lobby, array['grid']::situacao_inscricao[], 'virou_amistosa',
    format('"%s" começou com %s %s (o mínimo é %s) e virou amistosa: não vale PI e ninguém leva DNS.',
      l.nome, v_grid, case when v_grid = 1 then 'piloto' else 'pilotos' end, v_min), l.host_id);
  perform notificar(l.host_id, 'virou_amistosa', p_lobby,
    format('"%s" começou com %s %s (o mínimo é %s) e virou amistosa: o resultado não é obrigatório e o lobby encerra sozinho.',
      l.nome, v_grid, case when v_grid = 1 then 'piloto' else 'pilotos' end, v_min));
  return true;
end
$function$;

-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.criar_lobby_secundario(p_lobby uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_usuario uuid  := usuario_atual();
  l         lobby := travar_lobby_aberto(p_lobby);
  v_novo    uuid;
  v_fila    integer;
begin
  if not pode_lobby_secundario() then
    raise exception 'O lobby secundário ainda não está liberado.';
  end if;
  if l.secundario_de is not null then
    raise exception 'Este já é um lobby secundário.';
  end if;
  if exists (select 1 from lobby where secundario_de = p_lobby) then
    raise exception 'Este lobby já tem um lobby secundário.';
  end if;
  if exists (select 1 from campeonato_lobby where lobby_id = p_lobby) then
    raise exception 'Etapa de campeonato não tem lobby secundário.';
  end if;
  if not exists (select 1 from inscricao where lobby_id = p_lobby and piloto_id = v_usuario and situacao = 'fila') then
    raise exception 'Só quem está na fila de espera cria o lobby secundário.';
  end if;
  select count(*) into v_fila from inscricao where lobby_id = p_lobby and situacao = 'fila';
  if v_fila < param('lobby_secundario_fila_min') then
    raise exception 'O lobby secundário só pode ser criado com % ou mais pilotos na fila.', param('lobby_secundario_fila_min');
  end if;
  -- Lobby de paddock: a regra de quem cria lobby do paddock continua valendo.
  if l.paddock_id is not null and not pode_no_paddock(l.paddock_id, 'criar_lobby') then
    raise exception 'Só o líder e os moderadores com permissão criam lobbies do paddock.';
  end if;

  -- Sai da fila do original (sem DNS: estava na fila).
  update inscricao set situacao = 'saiu', saiu_em = now()
  where lobby_id = p_lobby and piloto_id = v_usuario;

  -- A cópia. Os gatilhos de sempre conferem a cota por dia e a suspensão.
  insert into lobby (host_id, nome, pista, regiao, tipo, categoria, carro, bop, vagas,
                     configuracoes, horario_largada, horario_original, paddock_id, formato_time, secundario_de)
  values (v_usuario, left(l.nome, 56) || ' · 2', l.pista, l.regiao, l.tipo, l.categoria, l.carro, l.bop, l.vagas,
          l.configuracoes, l.horario_largada, l.horario_largada, l.paddock_id, l.formato_time, p_lobby)
  returning id into v_novo;

  -- Multiclasse (seção 55): o host do secundário fica na classe em que estava na fila.
  insert into inscricao (lobby_id, piloto_id, situacao, entrou_grid_em, classe)
  values (v_novo, v_usuario, 'grid', now(),
          (select classe from inscricao where lobby_id = p_lobby and piloto_id = v_usuario));

  perform registrar_lobby(p_lobby, l.nome, 'secundario_criado', v_usuario,
    format('lobby secundário %s', left(v_novo::text, 8)));

  -- O convite: cada um da fila decide se vai.
  insert into notificacao (usuario_id, tipo, lobby_id, texto)
  select i.piloto_id, 'lobby_secundario', v_novo,
    format('A fila de "%s" ganhou um lobby igual, no mesmo horário, com %s de host. Quer ir? Toque para ser movido.',
      l.nome, (select psn_id from piloto where id = v_usuario))
  from inscricao i where i.lobby_id = p_lobby and i.situacao = 'fila';

  return v_novo;
end
$function$;

-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.ir_para_secundario(p_lobby uuid)
 RETURNS situacao_inscricao
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_usuario uuid := usuario_atual();
  l         lobby := travar_lobby_aberto(p_lobby);
  v_sec     lobby;
begin
  select * into v_sec from lobby where secundario_de = p_lobby;
  if not found or v_sec.estado <> 'agendado' or now() >= v_sec.horario_largada then
    raise exception 'O lobby secundário não está mais aberto.';
  end if;
  if not exists (select 1 from inscricao where lobby_id = p_lobby and piloto_id = v_usuario and situacao = 'fila') then
    raise exception 'Só quem está na fila de espera vai para o lobby secundário.';
  end if;

  update inscricao set situacao = 'saiu', saiu_em = now()
  where lobby_id = p_lobby and piloto_id = v_usuario;
  perform registrar_lobby(p_lobby, l.nome, 'foi_para_secundario', v_usuario, null);

  -- Multiclasse (seção 55): entra na mesma classe em que estava na fila.
  if lobby_eh_multiclasse(v_sec.configuracoes) then
    return entrar_lobby_classe(v_sec.id,
      coalesce((select classe from inscricao where lobby_id = p_lobby and piloto_id = v_usuario), 'Gr.3'));
  end if;
  return entrar_lobby(v_sec.id);
end
$function$;

-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.publicar_resultado(p_lobby uuid, p_linhas jsonb)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_usuario  uuid := usuario_atual();
  l          lobby;
  c          corrida;
  v_correcao boolean;
  v_antes    jsonb;
  v_problema text;
  v_correram integer;
  v_tipo     tipo_corrida;
  v_modo     text;
begin
  select * into l from lobby where id = p_lobby for update;
  if not found then
    raise exception 'Lobby não encontrado.';
  end if;
  if l.host_id <> v_usuario and not eh_supervisor() then
    raise exception 'Só o host ou um comissário pode publicar o resultado.';
  end if;
  if l.estado = 'cancelado' then
    raise exception 'Este lobby foi cancelado.';
  end if;
  if now() < l.horario_largada then
    raise exception 'O resultado só pode ser enviado depois do início do lobby.';
  end if;
  -- Amistosa sem resultado obrigatório: o host publica, se quiser, só até o lobby encerrar.
  if l.encerrado_em is not null and not eh_supervisor() then
    raise exception 'Este lobby já foi encerrado.';
  end if;
  if l.tipo = 'competitiva' and not eh_supervisor()
     and not exists (select 1 from print_resultado where lobby_id = p_lobby and tipo = 'resultado' and apagado_em is null) then
    raise exception 'Anexe o print da tela de resultado do GT7 para publicar uma corrida competitiva.';
  end if;
  if jsonb_typeof(p_linhas) is distinct from 'array' or jsonb_array_length(p_linhas) = 0 then
    raise exception 'Envie ao menos uma linha de resultado.';
  end if;
  if exists (select 1 from jsonb_to_recordset(p_linhas) as x(nome text)
             where nullif(trim(x.nome), '') is null) then
    raise exception 'Há uma linha sem o nome do piloto.';
  end if;
  if exists (select 1 from jsonb_to_recordset(p_linhas) as x(piloto_id uuid)
             where x.piloto_id is not null group by x.piloto_id having count(*) > 1) then
    raise exception 'Há piloto repetido no resultado.';
  end if;

  -- Trava da fila antes da linha da corrida: mesma ordem de pi_aplicar (evita deadlock).
  perform travar_fila_pi();
  select * into c from corrida where lobby_id = p_lobby for update;
  v_correcao := found;

  if v_correcao then
    select jsonb_agg(to_jsonb(r) - 'id' - 'corrida_id' order by r.posicao nulls last)
    into v_antes
    from resultado_corrida r where r.corrida_id = c.id;

    perform pi_desfazer_desde(c.ordem);
    delete from resultado_corrida where corrida_id = c.id;
  else
    insert into corrida (lobby_id, tipo_final, categoria, publicado_por)
    values (p_lobby, l.tipo, l.categoria, v_usuario)
    returning * into c;
  end if;

  insert into resultado_corrida (corrida_id, piloto_id, nome_informado, posicao, status, melhor_volta_ms,
                                 posicao_largada, tempo_classificacao_ms)
  select c.id, x.piloto_id, trim(x.nome),
         case when coalesce(x.status, 'FIN') = 'DNS' then null else x.posicao end,
         coalesce(x.status, 'FIN'),
         x.melhor_volta_ms,
         -- Classificação (seção 46): quem não largou não tem posição de largada.
         case when coalesce(x.status, 'FIN') = 'DNS' then null else x.posicao_largada end,
         case when coalesce(x.status, 'FIN') = 'DNS' then null else x.tempo_classificacao_ms end
  from jsonb_to_recordset(p_linhas) as x(
    piloto_id uuid, nome text, posicao integer, status status_resultado, melhor_volta_ms integer,
    posicao_largada integer, tempo_classificacao_ms integer);

  if exists (select 1 from resultado_corrida
             where corrida_id = c.id and status = 'FIN' and posicao is null) then
    raise exception 'Informe a posição de todos que terminaram (FIN).';
  end if;
  if exists (select 1 from resultado_corrida
             where corrida_id = c.id and status = 'FIN'
             group by posicao having count(*) > 1) then
    raise exception 'Há posição repetida entre os que terminaram (FIN).';
  end if;

  -- Classificação (seção 46): opcional, só na competitiva; ou vem de todos que largaram, ou de ninguém.
  if exists (select 1 from resultado_corrida
             where corrida_id = c.id and (posicao_largada is not null or tempo_classificacao_ms is not null)) then
    if l.tipo <> 'competitiva' then
      raise exception 'A classificação só entra em corrida competitiva.';
    end if;
    if not pode_classificacao() then
      raise exception 'A classificação ainda não está liberada.';
    end if;
    if exists (select 1 from resultado_corrida
               where corrida_id = c.id and status <> 'DNS' and posicao_largada is null) then
      raise exception 'Informe a posição de largada de todos que largaram, ou tire a classificação.';
    end if;
    if exists (select 1 from resultado_corrida
               where corrida_id = c.id and (posicao_largada < 1 or tempo_classificacao_ms <= 0)) then
      raise exception 'Há posição de largada ou tempo inválido na classificação.';
    end if;
    if exists (select 1 from resultado_corrida
               where corrida_id = c.id and posicao_largada is not null
               group by posicao_largada having count(*) > 1) then
      raise exception 'Há posição de largada repetida na classificação.';
    end if;
    if not exists (select 1 from resultado_corrida where corrida_id = c.id and posicao_largada = 1) then
      raise exception 'Informe quem largou em 1º (a pole) na classificação.';
    end if;
  end if;

  if l.tipo = 'competitiva' then
    -- Piloto do grid ausente e saídas que geraram DNS entram como DNS.
    insert into resultado_corrida (corrida_id, piloto_id, nome_informado, status)
    select c.id, i.piloto_id, p.psn_id, 'DNS'
    from inscricao i
    join piloto p on p.id = i.piloto_id
    where i.lobby_id = p_lobby
      and ((i.situacao = 'grid' and not i.isento_dns) or i.gera_dns)
      and not i.dns_dispensado
      and not exists (select 1 from resultado_corrida r
                      where r.corrida_id = c.id and r.piloto_id = i.piloto_id);

    -- Suplente que subiu da fila a menos de 30 min e não largou: isento de DNS (seção 5.1).
    -- Marcado DNS pelo host, fica fora do resultado (sem PI). O mesmo vale para quem o
    -- comissário dispensou do DNS (seção 20.4a).
    delete from resultado_corrida r
    using inscricao i
    where r.corrida_id = c.id and r.status = 'DNS'
      and i.lobby_id = p_lobby and i.piloto_id = r.piloto_id
      and ((i.situacao = 'grid' and i.isento_dns) or i.dns_dispensado);

    select format('"%s" não tem conta vinculada. Em competitiva, vincule todos os pilotos.', r.nome_informado)
    into v_problema
    from resultado_corrida r
    where r.corrida_id = c.id and r.piloto_id is null
    limit 1;
    if v_problema is not null then
      raise exception '%', v_problema;
    end if;

    select format('%s não estava no grid deste lobby.', p.psn_id)
    into v_problema
    from resultado_corrida r
    join piloto p on p.id = r.piloto_id
    where r.corrida_id = c.id
      and not exists (select 1 from inscricao i
                      where i.lobby_id = p_lobby and i.piloto_id = r.piloto_id
                        and (i.situacao = 'grid' or i.gera_dns))
    limit 1;
    if v_problema is not null then
      raise exception '%', v_problema;
    end if;

    select format('%s saiu do grid antes do início do lobby e só pode constar como DNS.', p.psn_id)
    into v_problema
    from resultado_corrida r
    join piloto p on p.id = r.piloto_id
    where r.corrida_id = c.id and r.status <> 'DNS'
      and not exists (select 1 from inscricao i
                      where i.lobby_id = p_lobby and i.piloto_id = r.piloto_id
                        and i.situacao = 'grid')
    limit 1;
    if v_problema is not null then
      raise exception '%', v_problema;
    end if;
  end if;

  -- Multiclasse (seção 55): a classe vem da inscrição; a posição e a largada passam a ser dentro
  -- da classe (dois vencedores e duas poles). A ordem geral, como no GT7, fica em posicao_geral.
  if lobby_eh_multiclasse(l.configuracoes) then
    update resultado_corrida r set classe = i.classe
    from inscricao i
    where r.corrida_id = c.id and i.lobby_id = p_lobby and i.piloto_id = r.piloto_id;
    update resultado_corrida r set posicao_geral = r.posicao, posicao = s.n
    from (select id, row_number() over (partition by classe order by posicao) as n
          from resultado_corrida where corrida_id = c.id and posicao is not null) s
    where r.id = s.id;
    update resultado_corrida r set posicao_largada_geral = r.posicao_largada, posicao_largada = s.n
    from (select id, row_number() over (partition by classe order by posicao_largada) as n
          from resultado_corrida where corrida_id = c.id and posicao_largada is not null) s
    where r.id = s.id;
  end if;

  -- Tipo final (seção 7): competitiva só com o mínimo de pilotos com conta, sem contar DNS.
  -- Multiclasse: basta uma classe chegar ao mínimo (a outra fica só com os DNS).
  select coalesce(max(n), 0) into v_correram from (
    select count(*) as n
    from resultado_corrida
    where corrida_id = c.id and status <> 'DNS' and piloto_id is not null
    group by classe) s;

  if l.tipo = 'amistosa' or c.tipo_mudado_por_supervisor then
    v_tipo := 'amistosa';    v_modo := 'nenhum';
  elsif v_correram >= param('minimo_pilotos_competitiva') then
    v_tipo := 'competitiva'; v_modo := 'completo';
  else
    v_tipo := 'amistosa';    v_modo := 'so_dns';  -- os DNS continuam valendo
  end if;

  -- Módulo PI desligado: competitiva de teste do administrador não mexe no PI nem gera DNS.
  if param('modulo_pi') = 0 then
    v_modo := 'nenhum';
  end if;

  update corrida set
    tipo_final       = v_tipo,
    modo_pi          = v_modo,
    pi_processado_em = case when v_modo = 'nenhum' then now() end
  where id = c.id;

  update lobby set estado = 'publicado' where id = p_lobby;

  insert into log_edicao_resultado (corrida_id, usuario_id, acao, antes, depois)
  values (
    c.id, v_usuario,
    (case when v_correcao then 'correcao' else 'publicacao' end)::acao_edicao,
    v_antes,
    (select jsonb_agg(to_jsonb(r) - 'id' - 'corrida_id' order by r.posicao nulls last)
     from resultado_corrida r where r.corrida_id = c.id)
  );

  -- Quem não tem variação de PI é avisado agora; os demais, em pi_aplicar.
  if not v_correcao then
    insert into notificacao (usuario_id, tipo, lobby_id, texto)
    select r.piloto_id, 'resultado_publicado', p_lobby,
           format('Resultado de "%s" publicado.', l.nome)
    from resultado_corrida r
    where r.corrida_id = c.id and r.piloto_id is not null
      and (v_modo = 'nenhum' or (v_modo = 'so_dns' and r.status <> 'DNS')
           or (v_modo = 'completo' and r.status <> 'DNS' and not multiclasse_classe_vale(c.id, r.classe)));
  end if;

  return c.id;
end
$function$;

-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.pi_proxima_corrida()
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  c corrida;
begin
  select * into c from corrida where pi_processado_em is null order by ordem limit 1;
  perform pi_aplicar_eventos_pendentes(c.ordem);  -- null (fila vazia) = todos
  if c.id is null then
    perform pi_finalizar_reprocessamento();
    return null;
  end if;

  return jsonb_build_object(
    'corrida_id', c.id,
    'modo', c.modo_pi,
    'participantes', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'piloto_id', r.piloto_id,
        'status', r.status,
        'posicao', r.posicao,
        'posicao_largada', r.posicao_largada,
        'classe', r.classe,
        'classe_vale_pi', multiclasse_classe_vale(c.id, r.classe),
        'pi', p.pi,
        'corridas_competitivas', p.corridas_competitivas,
        'status_pi', p.status_pi,
        'divisao', p.divisao,
        'faltas', p.faltas,
        'correu_fora_da_lista', r.status = 'DNS' and exists (
          select 1 from unnest(c.fora_do_lobby) n
          where lower(trim(n)) in (lower(p.psn_id), lower(coalesce(p.nome_gt7, '')))))), '[]'::jsonb)
      from resultado_corrida r
      join piloto p on p.id = r.piloto_id
      where r.corrida_id = c.id),
    -- Corrida de evento (seção 42): o 1º leva pontos_maximo × multiplicador; o resto da conta é igual.
    'parametros', (select jsonb_object_agg(chave, valor) from parametros)
                  || jsonb_build_object('pontos_maximo', param('pontos_maximo') * evento_multiplicador(c.lobby_id))
  );
end
$function$;

-- ---------------------------------------------------------------------------
CREATE OR REPLACE FUNCTION public.pi_aplicar(p_corrida uuid, p_variacoes jsonb)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  c            corrida;
  l            lobby;
  p            piloto;
  v            record;
  v_esperados  integer;
  v_por_turno  boolean := param('modo_divisao') = 1;
begin
  perform travar_fila_pi();

  select * into c from corrida where pi_processado_em is null order by ordem limit 1 for update;
  if c.id is distinct from p_corrida then
    raise exception using errcode = 'PI001', message = 'A fila do PI mudou; recalcule.';
  end if;

  select * into l from lobby where id = c.lobby_id;

  select count(*) into v_esperados
  from resultado_corrida
  where corrida_id = c.id and piloto_id is not null
    and ((c.modo_pi = 'completo' and multiclasse_classe_vale(c.id, classe)) or status = 'DNS');
  if v_esperados <> jsonb_array_length(p_variacoes) then
    raise exception 'Variações não batem com o resultado (% esperadas, % recebidas).',
      v_esperados, jsonb_array_length(p_variacoes);
  end if;

  for v in
    select * from jsonb_to_recordset(p_variacoes) as x(
      piloto_id uuid, status status_resultado,
      pi_antes numeric, corridas_antes integer,
      k_usado numeric, media_confrontos numeric,
      delta_confrontos numeric, penalidade numeric, delta_total numeric,
      bonus_pole numeric, bonus_posicoes numeric,
      pi_depois numeric, corridas_depois integer, status_pi_depois status_pi,
      divisao_depois divisao, faltas_depois integer)
  loop
    select * into p from piloto where id = v.piloto_id for update;
    if not found or p.pi <> v.pi_antes or p.corridas_competitivas <> v.corridas_antes then
      raise exception using errcode = 'PI001', message = 'O snapshot do PI mudou; recalcule.';
    end if;
    if not exists (select 1 from resultado_corrida
                   where corrida_id = c.id and piloto_id = v.piloto_id and status = v.status) then
      raise exception 'Piloto % fora do resultado da corrida.', v.piloto_id;
    end if;

    insert into historico_pi (
      corrida_id, piloto_id, status,
      pi_antes, status_pi_antes, corridas_competitivas_antes, divisao_antes,
      faltas_antes, ultima_competitiva_em_antes,
      k_usado, media_confrontos, delta_confrontos, penalidade, delta_total, pi_depois,
      bonus_pole, bonus_posicoes)
    values (
      c.id, p.id, v.status,
      p.pi, p.status_pi, p.corridas_competitivas, p.divisao,
      p.faltas, p.ultima_competitiva_em,
      v.k_usado, v.media_confrontos, v.delta_confrontos, v.penalidade, v.delta_total, v.pi_depois,
      coalesce(v.bonus_pole, 0), coalesce(v.bonus_posicoes, 0));

    update piloto set
      pi                    = v.pi_depois,
      corridas_competitivas = v.corridas_depois,
      status_pi             = v.status_pi_depois,
      divisao               = case when v_por_turno then divisao else v.divisao_depois end,
      faltas                = v.faltas_depois,
      -- DNS não conta como atividade para o ranking
      ultima_competitiva_em = case when v.status = 'DNS' then ultima_competitiva_em
                                   else greatest(ultima_competitiva_em, l.horario_largada) end
    where id = p.id;

    -- No reprocessamento, o aviso sai no fim (pi_finalizar_reprocessamento).
    if not exists (select 1 from pi_reprocessamento where piloto_id = p.id) then
      perform notificar(p.id, 'resultado_publicado', l.id,
        format('Resultado de "%s": %s PI.', l.nome, formatar_pi(v.delta_total, true)));
    end if;
  end loop;

  update corrida set pi_processado_em = now() where id = c.id;
end
$function$;

-- ---------------------------------------------------------------------------
-- Permissões das funções novas
-- ---------------------------------------------------------------------------

revoke execute on function lobby_eh_multiclasse(jsonb)              from public, anon;
grant  execute on function lobby_eh_multiclasse(jsonb)              to authenticated;
revoke execute on function multiclasse_regra_vgt()                  from public, anon;
grant  execute on function multiclasse_regra_vgt()                  to authenticated;
revoke execute on function pode_multiclasse()                       from public, anon;
grant  execute on function pode_multiclasse()                       to authenticated;
revoke execute on function multiclasse_classe_vale(uuid, text)      from public, anon, authenticated;
grant  execute on function multiclasse_classe_vale(uuid, text)      to service_role;
revoke execute on function lobby_multiclasse_conferir()             from public, anon, authenticated;
revoke execute on function inscricao_classe_conferir()              from public, anon, authenticated;
revoke execute on function entrar_lobby_classe(uuid, text)          from public, anon;
grant  execute on function entrar_lobby_classe(uuid, text)          to authenticated;
revoke execute on function trocar_classe(uuid, text)                from public, anon;
grant  execute on function trocar_classe(uuid, text)                to authenticated;
