-- Lobby de F1 com mais de uma corrida (seção 62.10, pedido do Vitor em 27/10).
-- Decisões dele: um lobby só, de 1 a 3 corridas em sequência na mesma sala; cada corrida com o seu
-- circuito e a sua distância (qualificação, clima e o resto da sala valem para todas); todos os
-- planos; resultado opcional de cada corrida.
--
-- * configuracoes.f1_corridas: as corridas 2 e 3, [{pista, distancia?}]; a corrida 1 é lobby.pista
--   e configuracoes.f1_distancia, como antes. Validada em validar_configuracoes_f1; fora da F1 o
--   gatilho lobby_jogo_conferir tira a chave.
-- * Agenda (seção 59): lobby_duracao_min soma as corridas 2 e 3 (intervalo + qualificação + corrida).
-- * Encerramento da amistosa: lobby_encerra_em = o de sempre (2 h depois do início) ou, com mais de
--   uma corrida, o fim estimado + f1_encerrar_depois_min, o que vier depois (tick e lobby_status;
--   a visão ganha a coluna encerra_em no fim).
-- * Resultado: a corrida 1 continua em corrida/resultado_corrida (publicar_resultado, sem mudança);
--   as corridas 2 e 3 vão para corrida_extra/resultado_corrida_extra (publicar_resultado_corrida).
--   Prints e leitura pela IA de cada uma com o tipo 'corrida2'/'corrida3' (print_tipo_valido).
-- * editar_lobby avisa "corridas" quando a lista muda.

insert into parametros (chave, valor, descricao) values
  ('f1_corridas_max', 3, 'Lobby de F1 (seção 62.10): máximo de corridas por lobby'),
  ('f1_encerrar_depois_min', 60, 'Lobby de F1 com mais de uma corrida: minutos depois do fim estimado em que a amistosa encerra sozinha'),
  ('agenda_f1_entre_corridas_min', 5, 'Agenda (seção 59) na F1: minutos entre uma corrida e a próxima no mesmo lobby')
on conflict (chave) do nothing;

-- Quantas corridas o lobby tem (1 fora da F1).
create function lobby_f1_corridas(l lobby) returns integer
language sql stable set search_path = public as $$
  select case when l.jogo = 'f1' and jsonb_typeof(l.configuracoes -> 'f1_corridas') = 'array'
              then 1 + jsonb_array_length(l.configuracoes -> 'f1_corridas') else 1 end
$$;
revoke execute on function lobby_f1_corridas(lobby) from public, anon, authenticated;

-- Minutos de uma corrida da F1 pela distância (porcentagem ou voltas); sem distância, o padrão.
create function f1_distancia_min(p_distancia text) returns numeric
language sql stable security definer set search_path = public as $$
  select case
           when p_distancia like '%\%' then replace(p_distancia, '%', '')::numeric / 100 * param('agenda_f1_corrida_100_min')
           when p_distancia like '% voltas' then split_part(p_distancia, ' ', 1)::numeric * param('agenda_f1_volta_min')
           else param('agenda_corrida_padrao_min')
         end
$$;
revoke execute on function f1_distancia_min(text) from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- Configuração da F1: valida a lista das corridas 2 e 3.
create or replace function validar_configuracoes_f1(p_cfg jsonb) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_cfg   jsonb := coalesce(p_cfg, '{}');
  v_chave text;
  v_lista text[];
  v_nome  text;
  v_corridas jsonb;
  v_extra   jsonb := '[]';
  e         jsonb;
begin
  if jsonb_typeof(v_cfg) <> 'object' then
    raise exception 'Configurações do lobby inválidas.';
  end if;
  v_cfg := v_cfg - array['pneus_permitidos', 'pneus_obrigatorios', 'paradas', 'troca_composto', 'voltas', 'minutos',
                         'desgaste', 'combustivel', 'reabastecimento', 'ultrapassagem', 'so_carros_rua', 'pp_maximo',
                         'multiclasse', 'carros_por_classe', 'grid_invertido'];
  -- Mais de uma corrida (seção 62.10): a validação comum não conhece a lista; volta depois.
  v_corridas := v_cfg -> 'f1_corridas';
  v_cfg := validar_configuracoes('amistosa', v_cfg - 'f1_corridas');

  for v_chave, v_nome, v_lista in
    select * from (values
      ('f1_qualificacao', 'Qualificação', array['Sem qualificação', 'One-shot', 'Curta', 'Completa']),
      ('f1_distancia', 'Distância', array['3 voltas', '5 voltas', '25%', '35%', '50%', '100%']),
      ('clima', 'Clima', array['Dinâmico', 'Seco', 'Chuva']),
      ('dano', 'Danos', array['Desligado', 'Reduzido', 'Padrão', 'Simulação']),
      ('f1_safety_car', 'Safety car', array['Desligado', 'Reduzido', 'Padrão']),
      ('f1_colisoes', 'Colisões', array['Ligadas', 'Desligadas para quem atrapalha', 'Desligadas']),
      ('f1_corte_curva', 'Corte de curva', array['Normal', 'Rígido']),
      ('f1_assistencias', 'Assistências', array['Liberadas', 'Limitadas', 'Proibidas'])) as t(chave, nome, lista)
  loop
    if v_cfg ? v_chave and (jsonb_typeof(v_cfg -> v_chave) <> 'string' or not (v_cfg ->> v_chave) = any (v_lista)) then
      raise exception 'Opção "%" inválida.', v_nome;
    end if;
  end loop;

  foreach v_chave in array array['f1_parc_ferme', 'f1_volta_formacao', 'crossplay'] loop
    if v_cfg ? v_chave and jsonb_typeof(v_cfg -> v_chave) <> 'boolean' then
      raise exception 'Opção "%" inválida.', v_chave;
    end if;
  end loop;
  -- Corridas 2 e 3: circuito obrigatório, distância opcional (a da lista). Lista vazia = uma corrida.
  if v_corridas is not null and jsonb_typeof(v_corridas) <> 'null' then
    if jsonb_typeof(v_corridas) <> 'array' then
      raise exception 'Corridas do lobby inválidas.';
    end if;
    if jsonb_array_length(v_corridas) > param('f1_corridas_max') - 1 then
      raise exception 'No máximo % corridas por lobby.', param('f1_corridas_max');
    end if;
    for e in select * from jsonb_array_elements(v_corridas) loop
      if jsonb_typeof(e) <> 'object' or jsonb_typeof(e -> 'pista') is distinct from 'string'
         or length(btrim(e ->> 'pista')) not between 2 and 80 then
        raise exception 'Informe o circuito de cada corrida.';
      end if;
      if e ? 'distancia' and (jsonb_typeof(e -> 'distancia') <> 'string'
         or not (e ->> 'distancia') = any (array['3 voltas', '5 voltas', '25%', '35%', '50%', '100%'])) then
        raise exception 'Opção "Distância" inválida.';
      end if;
      v_extra := v_extra || jsonb_build_array(jsonb_build_object('pista', btrim(e ->> 'pista'))
                 || case when e ? 'distancia' then jsonb_build_object('distancia', e ->> 'distancia') else '{}' end);
    end loop;
    if jsonb_array_length(v_extra) > 0 then
      v_cfg := v_cfg || jsonb_build_object('f1_corridas', v_extra);
    end if;
  end if;
  return v_cfg;
end $$;

-- ---------------------------------------------------------------------------
-- Fora da F1, a lista das corridas sai.
create or replace function lobby_jogo_conferir() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'UPDATE' and new.jogo is distinct from old.jogo then
    raise exception 'O jogo do lobby não muda depois de criado.';
  end if;
  -- O lobby secundário (seção 53) é do mesmo jogo do original.
  if tg_op = 'INSERT' and new.secundario_de is not null then
    new.jogo := (select jogo from lobby where id = new.secundario_de);
  end if;
  if new.jogo <> 'f1' then
    new.configuracoes := new.configuracoes - 'f1_corridas';  -- mais de uma corrida é só da F1
    return new;
  end if;
  if tg_op = 'INSERT' and new.secundario_de is null and not pode_lobby_f1() then
    raise exception 'O lobby de F1 ainda não está liberado.';
  end if;
  if new.tipo <> 'amistosa' then
    raise exception 'Por enquanto o lobby de F1 é só amistoso: não vale PI.';
  end if;
  if new.estrutura_id is not null then
    raise exception 'O lobby estruturado é só do GT7.';
  end if;
  if lobby_eh_multiclasse(new.configuracoes) then
    raise exception 'O multiclasse é só do GT7.';
  end if;
  return new;
end $$;

-- ---------------------------------------------------------------------------
-- Agenda: a corrida 1 como antes; cada corrida a mais soma intervalo + qualificação + corrida.
CREATE OR REPLACE FUNCTION public.lobby_duracao_min(p_pista text, p_cfg jsonb)
 RETURNS numeric
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce((p_cfg ->> 'qualificacao_min')::numeric, (p_cfg ->> 'corrida_apos_min')::numeric,
                  param('agenda_qualificacao_padrao_min'))
       + case
           when p_cfg ? 'f1_distancia' then f1_distancia_min(p_cfg ->> 'f1_distancia')
           when p_cfg ? 'minutos' then (p_cfg ->> 'minutos')::numeric + pista_volta_s(p_pista) / 60
           when p_cfg ? 'voltas'  then (p_cfg ->> 'voltas')::numeric * pista_volta_s(p_pista) / 60
           else param('agenda_corrida_padrao_min')
         end
       + coalesce((select sum(param('agenda_f1_entre_corridas_min') + coalesce((p_cfg ->> 'qualificacao_min')::numeric, 0)
                              + f1_distancia_min(e ->> 'distancia'))
                   from jsonb_array_elements(case when jsonb_typeof(p_cfg -> 'f1_corridas') = 'array'
                                                  then p_cfg -> 'f1_corridas' else '[]' end) e), 0)
       + param('agenda_margem_min')
$function$;

-- ---------------------------------------------------------------------------
-- Encerramento automático da amistosa: 2 h depois do início ou, na F1 com mais de uma corrida,
-- depois do fim estimado da última (o que vier depois).
create function lobby_encerra_em(l lobby) returns timestamptz
language sql stable security definer set search_path = public as $$
  select greatest(l.horario_largada + param('encerramento_auto_horas') * interval '1 hour',
                  case when lobby_f1_corridas(l) > 1
                       then lobby_fim_estimado(l.horario_largada, l.pista, l.configuracoes)
                            + param('f1_encerrar_depois_min') * interval '1 minute' end)
$$;
revoke execute on function lobby_encerra_em(lobby) from public, anon;
grant  execute on function lobby_encerra_em(lobby) to authenticated;

-- ---------------------------------------------------------------------------
-- Resultado das corridas 2 e 3 (a 1 continua em corrida/resultado_corrida). Amistosa: sem PI.
create table corrida_extra (
  id            uuid primary key default gen_random_uuid(),
  lobby_id      uuid not null references lobby (id) on delete cascade,
  numero        smallint not null check (numero between 2 and 3),
  publicado_em  timestamptz not null default now(),
  publicado_por uuid not null references piloto (id),
  unique (lobby_id, numero)
);

create table resultado_corrida_extra (
  id               uuid primary key default gen_random_uuid(),
  corrida_extra_id uuid not null references corrida_extra (id) on delete cascade,
  piloto_id        uuid references piloto (id) on delete set null,  -- null = sem conta
  nome_informado   text not null,
  posicao          smallint check (posicao > 0),
  status           status_resultado not null check (status <> 'DNS'),
  melhor_volta_ms  integer check (melhor_volta_ms > 0),
  unique (corrida_extra_id, piloto_id)
);
create index resultado_corrida_extra_piloto on resultado_corrida_extra (piloto_id);

alter table corrida_extra enable row level security;
alter table resultado_corrida_extra enable row level security;
create policy leitura on corrida_extra           for select to authenticated using (true);
create policy leitura on resultado_corrida_extra for select to authenticated using (true);
grant select on corrida_extra, resultado_corrida_extra to authenticated;
grant all on corrida_extra, resultado_corrida_extra to service_role;

-- Prints: 'corrida2' e 'corrida3' são os das corridas a mais da F1.
alter table print_resultado drop constraint print_resultado_tipo_check;
alter table print_resultado add constraint print_resultado_tipo_check
  check (tipo in ('resultado', 'classificacao', 'corrida2', 'corrida3'));
alter table leitura_print drop constraint leitura_print_tipo_check;
alter table leitura_print add constraint leitura_print_tipo_check
  check (tipo in ('resultado', 'classificacao', 'corrida2', 'corrida3'));

create function print_tipo_valido(l lobby, p_tipo text) returns boolean
language sql stable set search_path = public as $$
  select coalesce(p_tipo in ('resultado', 'classificacao')
      or (p_tipo in ('corrida2', 'corrida3') and right(p_tipo, 1)::integer <= lobby_f1_corridas(l)), false)
$$;
revoke execute on function print_tipo_valido(lobby, text) from public, anon, authenticated;

-- Publica (ou corrige) o resultado da corrida 2 ou 3 de um lobby de F1. Mesmas regras da
-- amistosa (seção 5.8): host ou comissário, depois do início, até o lobby encerrar; sem DNS.
create function publicar_resultado_corrida(p_lobby uuid, p_numero integer, p_linhas jsonb) returns uuid
language plpgsql security definer set search_path = public as $$
declare
  v_usuario uuid := usuario_atual();
  l         lobby;
  c         corrida_extra;
begin
  select * into l from lobby where id = p_lobby for update;
  if not found then
    raise exception 'Lobby não encontrado.';
  end if;
  if l.host_id <> v_usuario and not eh_supervisor() then
    raise exception 'Só o host ou um comissário pode publicar o resultado.';
  end if;
  if p_numero is null or p_numero < 2 or p_numero > lobby_f1_corridas(l) then
    raise exception 'Este lobby não tem a corrida %.', p_numero;
  end if;
  if l.estado = 'cancelado' then
    raise exception 'Este lobby foi cancelado.';
  end if;
  if now() < l.horario_largada then
    raise exception 'O resultado só pode ser enviado depois do início do lobby.';
  end if;
  if l.encerrado_em is not null and not eh_supervisor() then
    raise exception 'Este lobby já foi encerrado.';
  end if;
  if jsonb_typeof(p_linhas) is distinct from 'array' or jsonb_array_length(p_linhas) = 0 then
    raise exception 'Envie ao menos uma linha de resultado.';
  end if;
  if exists (select 1 from jsonb_to_recordset(p_linhas) as x(nome text) where nullif(trim(x.nome), '') is null) then
    raise exception 'Há uma linha sem o nome do piloto.';
  end if;
  if exists (select 1 from jsonb_to_recordset(p_linhas) as x(piloto_id uuid)
             where x.piloto_id is not null group by x.piloto_id having count(*) > 1) then
    raise exception 'Há piloto repetido no resultado.';
  end if;

  select * into c from corrida_extra where lobby_id = p_lobby and numero = p_numero for update;
  if found then
    delete from resultado_corrida_extra where corrida_extra_id = c.id;
    update corrida_extra set publicado_em = now(), publicado_por = v_usuario where id = c.id;
  else
    insert into corrida_extra (lobby_id, numero, publicado_por) values (p_lobby, p_numero, v_usuario)
    returning * into c;
  end if;

  -- Quem ficou de fora (DNS na tela) não entra: na amistosa não há DNS.
  insert into resultado_corrida_extra (corrida_extra_id, piloto_id, nome_informado, posicao, status, melhor_volta_ms)
  select c.id, x.piloto_id, trim(x.nome), x.posicao, coalesce(x.status, 'FIN'), x.melhor_volta_ms
  from jsonb_to_recordset(p_linhas) as x(piloto_id uuid, nome text, posicao integer, status status_resultado, melhor_volta_ms integer)
  where coalesce(x.status, 'FIN') <> 'DNS';

  if not exists (select 1 from resultado_corrida_extra where corrida_extra_id = c.id) then
    raise exception 'Envie ao menos uma linha de resultado.';
  end if;
  if exists (select 1 from resultado_corrida_extra where corrida_extra_id = c.id and status = 'FIN' and posicao is null) then
    raise exception 'Informe a posição de todos que terminaram (FIN).';
  end if;
  if exists (select 1 from resultado_corrida_extra where corrida_extra_id = c.id and status = 'FIN'
             group by posicao having count(*) > 1) then
    raise exception 'Há posição repetida entre os que terminaram (FIN).';
  end if;
  return c.id;
end $$;
revoke execute on function publicar_resultado_corrida(uuid, integer, jsonb) from public, anon;
grant  execute on function publicar_resultado_corrida(uuid, integer, jsonb) to authenticated;

-- ---------------------------------------------------------------------------
-- Prints e leitura com o tipo das corridas 2 e 3.
create or replace function anexar_print(p_lobby uuid, p_caminho text, p_tipo text default 'resultado') returns uuid
language plpgsql security definer set search_path = public as $$
declare
  l    lobby;
  v_id uuid;
begin
  select * into l from lobby where id = p_lobby for update;
  if not found then
    raise exception 'Lobby não encontrado.';
  end if;
  if not print_tipo_valido(l, p_tipo) then
    raise exception 'Tipo de print inválido.';
  end if;
  if not pode_enviar_print(p_lobby) then
    raise exception 'Só o host ou um comissário pode enviar o print.';
  end if;
  if l.estado = 'cancelado' then
    raise exception 'Este lobby foi cancelado.';
  end if;
  if not print_permitido(l) then
    raise exception 'O print do resultado é só para lobbies competitivos.';
  end if;
  if p_tipo = 'classificacao' then
    if l.tipo <> 'competitiva' then
      raise exception 'O print da classificação é só para lobbies competitivos.';
    end if;
    if not pode_classificacao() then
      raise exception 'A classificação ainda não está liberada para você.';
    end if;
  end if;
  if now() < l.horario_largada then
    raise exception 'O print só pode ser enviado depois do início do lobby.';
  end if;
  if lobby_da_pasta(p_caminho) is distinct from p_lobby or p_caminho !~ '\.jpg$' then
    raise exception 'Caminho do print inválido.';
  end if;
  if not exists (select 1 from storage.objects where bucket_id = 'prints-resultado' and name = p_caminho) then
    raise exception 'O arquivo do print não foi encontrado. Envie de novo.';
  end if;
  if (select count(*) from print_resultado where lobby_id = p_lobby and tipo = p_tipo and apagado_em is null)
     >= param('prints_max') then
    raise exception 'No máximo % prints por corrida.', param('prints_max');
  end if;

  insert into print_resultado (lobby_id, caminho, enviado_por, tipo)
  values (p_lobby, p_caminho, usuario_atual(), p_tipo)
  returning id into v_id;
  return v_id;
end
$$;

CREATE OR REPLACE FUNCTION public.reservar_leitura_print(p_lobby uuid, p_tipo text DEFAULT 'resultado'::text)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  l         lobby;
  v_prints  text[];
  v_id      uuid;
  v_hoje    integer;
  v_admin   boolean := eh_administrador();
begin
  select * into l from lobby where id = p_lobby for update;
  if not found then
    raise exception 'Lobby não encontrado.';
  end if;
  if not print_tipo_valido(l, p_tipo) then
    raise exception 'Tipo de print inválido.';
  end if;
  if not pode_enviar_print(p_lobby) then
    raise exception 'Só o host ou um comissário pode ler o print.';
  end if;
  if not print_permitido(l) then
    raise exception 'A leitura do print é só para lobbies competitivos.';
  end if;
  if not leitura_print_liberada() then
    raise exception 'A leitura automática do print ainda não está liberada para você.';
  end if;
  if p_tipo = 'classificacao' and not pode_classificacao() then
    raise exception 'A classificação ainda não está liberada para você.';
  end if;

  select array_agg(caminho order by enviado_em) into v_prints
  from print_resultado where lobby_id = p_lobby and tipo = p_tipo and apagado_em is null;
  if v_prints is null then
    raise exception 'Anexe o print antes de pedir a leitura.';
  end if;

  if not v_admin
     and (select count(*) from leitura_print where lobby_id = p_lobby and tipo = p_tipo) >= param('leitura_print_por_lobby') then
    raise exception 'Limite de % leituras por corrida atingido. Preencha o resultado na mão.', param('leitura_print_por_lobby');
  end if;

  -- Trava o limite do dia (duas leituras ao mesmo tempo não passam juntas do limite).
  perform pg_advisory_xact_lock(hashtext('leitura_print_dia'));
  select coalesce(sum(imagens), 0) into v_hoje
  from leitura_print where em >= date_trunc('day', now(), 'UTC');
  if not v_admin and v_hoje + cardinality(v_prints) > param('leitura_print_por_dia') then
    raise exception 'O limite de leituras de hoje acabou. Preencha o resultado na mão.';
  end if;

  insert into leitura_print (lobby_id, pedido_por, imagens, tipo)
  values (p_lobby, usuario_atual(), cardinality(v_prints), p_tipo)
  returning id into v_id;

  -- O jogo escolhe o prompt da leitura (a tela de resultado da F1 é outra).
  return jsonb_build_object('leitura', v_id, 'prints', to_jsonb(v_prints), 'jogo', l.jogo);
end
$function$;

create or replace function remover_print(p_print uuid) returns text
language plpgsql security definer set search_path = public as $$
declare
  p print_resultado;
begin
  select * into p from print_resultado where id = p_print for update;
  if not found or p.apagado_em is not null then
    raise exception 'Print não encontrado.';
  end if;
  if not eh_supervisor() then
    if not pode_enviar_print(p.lobby_id) then
      raise exception 'Só o host ou um comissário pode remover o print.';
    end if;
    -- Corridas 2 e 3 da F1 (seção 62.10): cada uma tem a sua publicação.
    if (p.tipo in ('corrida2', 'corrida3')
        and exists (select 1 from corrida_extra where lobby_id = p.lobby_id and numero = right(p.tipo, 1)::smallint))
       or (p.tipo not in ('corrida2', 'corrida3') and exists (select 1 from corrida where lobby_id = p.lobby_id)) then
      raise exception 'Depois da publicação, o print é a prova do resultado e não pode ser removido.';
    end if;
  end if;
  delete from print_resultado where id = p_print;
  return p.caminho;
end
$$;

-- ---------------------------------------------------------------------------
-- Editar lobby: avisa quando a lista de corridas muda.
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
  v_vagas_max integer := case when l.jogo = 'f1' then 20 else 16 end;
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
    v_carro     := case when l.jogo = 'gt7' then nullif(btrim(coalesce(p_carro, '')), '') end;
    v_bop       := coalesce(p_bop, true);
  end if;

  if p_vagas is null or p_vagas not between 2 and v_vagas_max then
    raise exception 'Vagas: de 2 a %.', v_vagas_max;
  end if;
  if p_vagas < l.vagas then
    raise exception 'As vagas só podem aumentar: o lobby tem % vagas.', l.vagas;
  end if;

  if l.jogo = 'f1' then
    v_cfg := validar_configuracoes_f1(p_configuracoes);
  else
    v_cfg := validar_configuracoes(l.tipo, p_configuracoes);
  end if;
  -- Competitiva não tem PP máximo (13/10): se vier, é ignorado.
  if l.tipo = 'competitiva' then
    v_cfg := v_cfg - 'pp_maximo';
  end if;

  -- O que mudou, para o aviso (na ordem do formulário).
  if v_nome      is distinct from l.nome      then v_mudou := v_mudou || 'nome'::text; end if;
  if v_pista     is distinct from l.pista     then v_mudou := v_mudou || 'pista'::text; end if;
  if v_categoria is distinct from l.categoria then v_mudou := v_mudou || 'categoria'::text; end if;
  if v_carro     is distinct from l.carro     then v_mudou := v_mudou || 'carro'::text; end if;
  if v_bop       is distinct from l.bop       then v_mudou := v_mudou || (case when l.jogo = 'f1' then 'performance dos carros' else 'BoP' end)::text; end if;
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
      ('troca_composto', 'trocar de composto'),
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

-- ---------------------------------------------------------------------------
-- Tick: a amistosa encerra sozinha em lobby_encerra_em.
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
begin

  -- 30 min antes: abre a confirmação; avisa se falta o código da sala
  for l in
    select * from lobby
    where estado = 'agendado' and aviso_confirmacao_em is null
      and now() >= horario_largada - v_conf and now() < horario_largada
      and coalesce(estrutura_ordem, 1) = 1  -- lobby estruturado: só pela Corrida 1 (seção 61.4)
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
        format('Informe o código da sala de "%s".', l.nome) || case when v_sem_codigo then sem_codigo_consequencia(l.tipo) else '' end);
    end if;

    update lobby set aviso_confirmacao_em = now() where id = l.id;
  end loop;

  -- 5 min antes: não confirmados dão lugar à fila; sai primeiro quem entrou no grid por último
  for l in
    select * from lobby
    where estado = 'agendado' and remocao_feita_em is null
      and now() >= horario_largada - v_remocao and now() < horario_largada
      and coalesce(estrutura_ordem, 1) = 1  -- lobby estruturado: só pela Corrida 1 (seção 61.4)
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
                  where f.lobby_id = l.id and f.situacao = 'fila' and f.classe is not distinct from g.classe
                    and fila_pode_subir(l.id, f.piloto_id)) as na_fila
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
        format('"%s" começa em poucos minutos e a sala está sem código.', l.nome) || sem_codigo_consequencia(l.tipo));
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
      and now() >= lobby_encerra_em(lobby);
    return;
  end if;

  -- Turno do PI (seção 30): fechamento, divisões por decil e reinício suave.
  perform turno_tick();

  -- Amistosa sem resultado obrigatório: encerra sozinha, como no módulo desligado.
  update lobby set encerrado_em = now()
  where estado = 'agendado' and encerrado_em is null and tipo = 'amistosa'
    and not v_amist_obrig and now() >= lobby_encerra_em(lobby)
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
-- Visão: status "encerrado" por lobby_encerra_em e a coluna encerra_em no fim.
CREATE OR REPLACE VIEW public.lobby_status WITH (security_invoker = true) AS
 SELECT l.id,
    l.host_id,
    l.nome,
    l.pista,
    l.regiao,
    l.tipo,
    l.categoria,
    l.carro,
    l.bop,
    l.vagas,
    l.configuracoes,
    l.horario_largada,
    l.horario_original,
    l.estado,
    l.cancelado_por,
    l.cancelado_em,
    l.criado_em,
    l.aviso_confirmacao_em,
    l.remocao_feita_em,
    l.fechado_em,
    l.enviado_supervisor_em,
    l.encerrado_em,
    l.paddock_id,
    l.formato_time,
    l.times_formados_em,
    c.inscritos,
    c.na_fila,
    (l.horario_largada > l.horario_original) AS adiado,
    lobby_tem_codigo(l.id) AS codigo_informado,
        CASE
            WHEN (l.estado = 'cancelado'::estado_lobby) THEN 'cancelado'::text
            WHEN (l.estado = 'publicado'::estado_lobby) THEN 'publicado'::text
            WHEN (l.encerrado_em IS NOT NULL) THEN 'encerrado'::text
            WHEN (s.sem_prazo AND (now() >= lobby_encerra_em(l.*))) THEN 'encerrado'::text
            WHEN ((NOT s.sem_prazo) AND (now() >= (l.horario_largada + ((param('prazo_resultado_horas'::text))::double precision * '01:00:00'::interval)))) THEN 'com_supervisor'::text
            WHEN ((NOT s.sem_prazo) AND (now() >= (l.horario_largada + ((param('duracao_na_pista_min'::text))::double precision * '00:01:00'::interval)))) THEN 'aguardando_resultado'::text
            WHEN (now() >= l.horario_largada) THEN 'na_pista'::text
            WHEN (c.inscritos >= l.vagas) THEN 'lotado'::text
            ELSE 'aberto'::text
        END AS status,
    l.virou_amistosa_em,
    l.sem_codigo_em,
    l.estrutura_id,
    l.estrutura_ordem,
    l.jogo,
    lobby_encerra_em(l.*) AS encerra_em
   FROM ((lobby l
     CROSS JOIN LATERAL ( SELECT count(*) FILTER (WHERE (i.situacao = 'grid'::situacao_inscricao)) AS inscritos,
            count(*) FILTER (WHERE (i.situacao = 'fila'::situacao_inscricao)) AS na_fila
           FROM inscricao i
          WHERE (i.lobby_id = l.id)) c)
     CROSS JOIN LATERAL ( SELECT lobby_sem_resultado_obrigatorio(l.*) AS sem_prazo) s);
