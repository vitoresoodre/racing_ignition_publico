-- Lobby de F1 (seção 62, 26/10; v2.13.0, etapa 1): o Criar lobby se divide em GT7 e F1 25.
--
-- Etapa 1 (decidida com o Vitor em 26/10):
-- * lobby.jogo ('gt7' ou 'f1'; os de antes ficam 'gt7'); não muda depois de criado;
-- * a F1 é só amistosa (não vale PI, resultado opcional, encerra sozinha como a amistosa);
-- * crossplay: o piloto informa o EA ID no perfil (piloto.ea_id) e só entra no grid ou na
--   fila de um lobby de F1 com ele; o host convida pelo EA ID, sem código da sala
--   (lobby_tem_codigo conta a F1 como informada: sem aviso de código e sem cancelar no início);
-- * até 20 vagas na F1 (16 no GT7);
-- * vale no paddock (lobby privado), na corrida em dupla e no lobby secundário (que herda o jogo);
--   multiclasse, lobby estruturado e campeonato ficam só no GT7;
-- * print e leitura pela IA também na F1 (print_permitido; reservar_leitura_print devolve o jogo
--   para a ler-print usar o prompt da F1);
-- * configuração própria em lobby.configuracoes (chaves f1_*, crossplay, clima, dano, fantasma),
--   conferida por validar_configuracoes_f1; as chaves só do GT7 saem;
-- * liberado pelo parâmetro modulo_f1 (0 só administrador, 1 todos).
--
-- Funções recriadas copiadas do banco (pg_get_functiondef em 26/10): criar_lobby (com p_jogo no
-- fim, por isso o drop), editar_lobby, responder_passar_host, print_permitido,
-- reservar_leitura_print, lobby_duracao_min, lobby_tem_codigo e exigir_nome_gt7; e a visão
-- lobby_status, com a coluna jogo no fim.

insert into parametros (chave, valor, descricao) values
  ('modulo_f1', 0, 'Lobby de F1 (seção 62): 0 só administrador, 1 todos'),
  ('agenda_f1_corrida_100_min', 95, 'Agenda (seção 59) na F1: minutos de uma corrida com 100% da distância'),
  ('agenda_f1_volta_min', 1.6, 'Agenda (seção 59) na F1: minutos por volta nas corridas de 3 e 5 voltas')
on conflict (chave) do nothing;

-- ---------------------------------------------------------------------------
-- Colunas
alter table lobby
  add column jogo text not null default 'gt7' check (jogo in ('gt7', 'f1'));

-- Vagas: 16 no GT7, 20 na F1.
alter table lobby drop constraint lobby_vagas_check;
alter table lobby add constraint lobby_vagas_check
  check (vagas >= 2 and vagas <= case when jogo = 'f1' then 20 else 16 end);

-- EA ID (crossplay da F1): opcional, pode repetir entre contas, mesma regra do nome no GT7.
alter table piloto
  add column ea_id text check (char_length(ea_id) between 2 and 30 and ea_id !~ '[;,[:cntrl:]]' and ea_id = btrim(ea_id));

-- ---------------------------------------------------------------------------
-- O próprio piloto (ou o administrador) grava o EA ID; vazio apaga.
create function definir_ea_id(p_valor text, p_piloto uuid default null) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_alvo  uuid := coalesce(p_piloto, auth.uid());
  v_valor text := nullif(btrim(regexp_replace(coalesce(p_valor, ''), '\s+', ' ', 'g')), '');
begin
  if auth.uid() is null then
    raise exception 'Entre na sua conta.';
  end if;
  if v_alvo <> auth.uid() and not eh_administrador() then
    raise exception 'Só o próprio piloto muda o EA ID.';
  end if;
  if v_valor is not null and (char_length(v_valor) not between 2 and 30 or v_valor ~ '[;,[:cntrl:]]') then
    raise exception 'EA ID: de 2 a 30 caracteres, sem vírgula nem ponto e vírgula.';
  end if;
  update piloto set ea_id = v_valor where id = v_alvo;
end $$;

revoke execute on function definir_ea_id(text, uuid) from public, anon;
grant  execute on function definir_ea_id(text, uuid) to authenticated;

-- ---------------------------------------------------------------------------
-- F1 vista pelo piloto: administrador sempre; os outros com modulo_f1 = 1.
create function pode_lobby_f1() returns boolean
language sql stable security definer set search_path = public as $$
  select eh_administrador() or coalesce(param('modulo_f1'), 0) >= 1
$$;

revoke execute on function pode_lobby_f1() from public, anon;
grant  execute on function pode_lobby_f1() to authenticated;

-- ---------------------------------------------------------------------------
-- Configuração da F1: tira as chaves só do GT7, passa pela validação comum (regras do host,
-- início da corrida, fantasma, Discord) e confere as opções da F1. As listas são as de
-- src/lib/f1.ts: mudou aqui, muda lá.
create function validar_configuracoes_f1(p_cfg jsonb) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_cfg   jsonb := coalesce(p_cfg, '{}');
  v_chave text;
  v_lista text[];
  v_nome  text;
begin
  if jsonb_typeof(v_cfg) <> 'object' then
    raise exception 'Configurações do lobby inválidas.';
  end if;
  v_cfg := v_cfg - array['pneus_permitidos', 'pneus_obrigatorios', 'paradas', 'troca_composto', 'voltas', 'minutos',
                         'desgaste', 'combustivel', 'reabastecimento', 'ultrapassagem', 'so_carros_rua', 'pp_maximo',
                         'multiclasse', 'carros_por_classe', 'grid_invertido'];
  v_cfg := validar_configuracoes('amistosa', v_cfg);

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
  return v_cfg;
end $$;

revoke execute on function validar_configuracoes_f1(jsonb) from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- Regras do lobby de F1 que valem para qualquer caminho (criar, secundário, comissário).
create function lobby_jogo_conferir() returns trigger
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

revoke execute on function lobby_jogo_conferir() from public, anon, authenticated;

create trigger lobby_jogo_conferir before insert or update on lobby
  for each row execute function lobby_jogo_conferir();

-- Etapa de campeonato é só do GT7 (o campeonato cria lobbies do GT7; aqui só a garantia).
create function campeonato_lobby_so_gt7() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if exists (select 1 from lobby where id = new.lobby_id and jogo <> 'gt7') then
    raise exception 'O campeonato do paddock é só do GT7.';
  end if;
  return new;
end $$;

revoke execute on function campeonato_lobby_so_gt7() from public, anon, authenticated;

create trigger campeonato_lobby_so_gt7 before insert or update on campeonato_lobby
  for each row execute function campeonato_lobby_so_gt7();

-- ---------------------------------------------------------------------------
-- Entrar no grid ou na fila: no GT7, o nome no GT7; na F1, o EA ID (crossplay).
CREATE OR REPLACE FUNCTION public.exigir_nome_gt7()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_f1 boolean;
begin
  if new.situacao in ('grid', 'fila')
     and (tg_op = 'INSERT' or old.situacao not in ('grid', 'fila')) then
    v_f1 := exists (select 1 from lobby where id = new.lobby_id and jogo = 'f1');
    if v_f1 and exists (select 1 from piloto where id = new.piloto_id and ea_id is null) then
      raise exception 'Informe o seu EA ID no perfil antes de entrar em um lobby de F1.';
    end if;
    if not v_f1 and exists (select 1 from piloto where id = new.piloto_id and nome_gt7 is null) then
      raise exception 'Informe o seu nome no GT7 no perfil antes de entrar em um lobby.';
    end if;
  end if;
  return new;
end
$function$;

-- ---------------------------------------------------------------------------
-- A F1 não tem código da sala (o host convida pelo EA ID): conta como informado, então o tick()
-- não avisa nem cancela por falta de código (seção 5.11).
CREATE OR REPLACE FUNCTION public.lobby_tem_codigo(p_lobby_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select exists (select 1 from lobby_codigo where lobby_id = p_lobby_id)
      or exists (select 1 from lobby where id = p_lobby_id and jogo = 'f1')
$function$;

-- ---------------------------------------------------------------------------
-- Print e leitura também na F1.
CREATE OR REPLACE FUNCTION public.print_permitido(l lobby)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select l.tipo = 'competitiva' or l.formato_time is not null or param('print_amistosa') >= 1
      or l.jogo = 'f1'
      or exists (select 1 from campeonato_lobby cl where cl.lobby_id = l.id)
$function$;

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
  if p_tipo is null or p_tipo not in ('resultado', 'classificacao') then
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

-- ---------------------------------------------------------------------------
-- Agenda (seção 59): na F1 a duração vem da distância (porcentagem ou voltas).
CREATE OR REPLACE FUNCTION public.lobby_duracao_min(p_pista text, p_cfg jsonb)
 RETURNS numeric
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce((p_cfg ->> 'qualificacao_min')::numeric, (p_cfg ->> 'corrida_apos_min')::numeric,
                  param('agenda_qualificacao_padrao_min'))
       + case
           when p_cfg ->> 'f1_distancia' like '%\%' then
             replace(p_cfg ->> 'f1_distancia', '%', '')::numeric / 100 * param('agenda_f1_corrida_100_min')
           when p_cfg ->> 'f1_distancia' like '% voltas' then
             split_part(p_cfg ->> 'f1_distancia', ' ', 1)::numeric * param('agenda_f1_volta_min')
           when p_cfg ? 'minutos' then (p_cfg ->> 'minutos')::numeric + pista_volta_s(p_pista) / 60
           when p_cfg ? 'voltas'  then (p_cfg ->> 'voltas')::numeric * pista_volta_s(p_pista) / 60
           else param('agenda_corrida_padrao_min')
         end
       + param('agenda_margem_min')
$function$;

-- ---------------------------------------------------------------------------
-- Passar o host: na F1 não há código da sala para pedir.
CREATE OR REPLACE FUNCTION public.responder_passar_host(p_lobby uuid, p_aceita boolean, p_codigo text DEFAULT NULL::text)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_usuario uuid := usuario_atual();
  v_codigo  text := nullif(trim(p_codigo), '');
  l         lobby;
  c         lobby_host_convite;
  v_tinha   boolean;
  v_psn     text;
begin
  select * into l from lobby where id = p_lobby for update;
  if not found then
    raise exception 'Lobby não encontrado.';
  end if;
  select * into c from lobby_host_convite where lobby_id = p_lobby and estado = 'pendente' for update;
  if not found or c.para_id <> v_usuario then
    raise exception 'Não há convite para você ser o host deste lobby.';
  end if;
  if l.estado <> 'agendado' or now() >= l.horario_largada then
    raise exception 'O lobby já começou: o convite para ser o host venceu.';
  end if;
  select psn_id into v_psn from piloto where id = v_usuario;

  if not coalesce(p_aceita, false) then
    update lobby_host_convite set estado = 'recusado', respondido_em = now() where id = c.id;
    if l.host_id is not null then
      perform notificar(l.host_id, 'host_convite', p_lobby,
        format('"%s": %s recusou ser o host. Você continua como host.', l.nome, v_psn));
    end if;
    return;
  end if;

  if not exists (select 1 from inscricao where lobby_id = p_lobby and piloto_id = v_usuario and situacao = 'grid') then
    raise exception 'Você precisa estar no grid deste lobby para ser o host.';
  end if;
  v_tinha := exists (select 1 from lobby_codigo where lobby_id = p_lobby);
  if v_codigo is null and l.jogo = 'gt7'
     and (v_tinha or now() >= l.horario_largada - param('confirmacao_min_antes') * interval '1 minute') then
    raise exception 'Informe o código da sua sala para assumir o host.';
  end if;

  update lobby set host_id = v_usuario, criado_por = coalesce(criado_por, l.host_id) where id = p_lobby;
  delete from lobby_codigo where lobby_id = p_lobby;
  -- O host está sempre confirmado (como em confirmar_host_automaticamente).
  update inscricao set presenca_confirmada_em = coalesce(presenca_confirmada_em, now()),
                       confirmado_por = coalesce(confirmado_por, 'piloto')
  where lobby_id = p_lobby and piloto_id = v_usuario and situacao = 'grid';
  update lobby_host_convite set estado = 'aceito', respondido_em = now() where id = c.id;

  perform notificar_lobby(p_lobby, array['grid', 'fila']::situacao_inscricao[], 'lobby_host_trocado',
    format('"%s": o host agora é %s.%s', l.nome, v_psn,
           case when v_tinha then ' A sala mudou: use o código novo.'
                when l.jogo = 'f1' then ' Aguarde o convite dele na F1 (pelo EA ID).' else '' end), v_usuario);
  if v_codigo is not null and l.jogo = 'gt7' then
    perform definir_codigo_sala(p_lobby, v_codigo);
  end if;
end
$function$;

-- ---------------------------------------------------------------------------
-- Criar lobby: p_jogo no fim ('gt7' por padrão, então as chamadas de antes continuam iguais).
drop function criar_lobby(text, text, tipo_corrida, integer, timestamp with time zone, text, text, boolean, text, jsonb, text, uuid, text);

CREATE FUNCTION public.criar_lobby(p_nome text, p_pista text, p_tipo tipo_corrida, p_vagas integer, p_horario_largada timestamp with time zone, p_categoria text DEFAULT NULL::text, p_carro text DEFAULT NULL::text, p_bop boolean DEFAULT true, p_regiao text DEFAULT NULL::text, p_configuracoes jsonb DEFAULT '{}'::jsonb, p_codigo_sala text DEFAULT NULL::text, p_paddock uuid DEFAULT NULL::uuid, p_formato_time text DEFAULT NULL::text, p_jogo text DEFAULT 'gt7'::text)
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
  if v_jogo not in ('gt7', 'f1') then
    raise exception 'Jogo inválido.';
  end if;
  if p_horario_largada <= now() then
    raise exception 'O início do lobby precisa ser no futuro.';
  end if;
  -- Só o administrador cria competitiva sem categoria (carro livre) e sem BoP (seção 43).
  if v_jogo = 'gt7' and p_tipo = 'competitiva' and (nullif(trim(p_categoria), '') is null or not p_bop) and not eh_administrador() then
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
  if v_jogo = 'f1' then
    -- F1 (seção 62): configuração própria; o carro é a categoria (F1, F2, F1 World).
    v_cfg := validar_configuracoes_f1(p_configuracoes);
  else
    v_cfg := validar_configuracoes(p_tipo, p_configuracoes)
             - array['f1_qualificacao', 'f1_distancia', 'f1_safety_car', 'f1_colisoes', 'f1_corte_curva',
                     'f1_assistencias', 'f1_parc_ferme', 'f1_volta_formacao', 'crossplay'];
  end if;
  -- Competitiva não tem PP máximo (13/10): se vier, é ignorado.
  if p_tipo = 'competitiva' then
    v_cfg := v_cfg - 'pp_maximo';
  end if;

  insert into lobby (host_id, nome, pista, regiao, tipo, categoria, carro, bop, vagas,
                     configuracoes, horario_largada, horario_original, paddock_id, formato_time, jogo)
  values (v_usuario, trim(p_nome), trim(p_pista), p_regiao, p_tipo,
          nullif(trim(p_categoria), ''),
          case when p_tipo = 'amistosa' and v_jogo = 'gt7' then nullif(trim(p_carro), '') end,
          p_bop, p_vagas, v_cfg,
          p_horario_largada, p_horario_largada, p_paddock, v_formato, v_jogo)
  returning id into v_lobby;

  if nullif(trim(p_codigo_sala), '') is not null and v_jogo = 'gt7' then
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

revoke execute on function criar_lobby(text, text, tipo_corrida, integer, timestamp with time zone, text, text, boolean, text, jsonb, text, uuid, text, text) from public, anon;
grant  execute on function criar_lobby(text, text, tipo_corrida, integer, timestamp with time zone, text, text, boolean, text, jsonb, text, uuid, text, text) to authenticated;

-- ---------------------------------------------------------------------------
-- Editar lobby: vagas até 20 na F1, configuração da F1 e os rótulos dela no aviso.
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
      ('f1_volta_formacao', 'volta de formação'), ('crossplay', 'crossplay')) as t(chave, rotulo)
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
-- A visão do lobby com o jogo (no fim, para o create or replace).
CREATE OR REPLACE VIEW public.lobby_status AS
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
            WHEN (s.sem_prazo AND (now() >= (l.horario_largada + ((param('encerramento_auto_horas'::text))::double precision * '01:00:00'::interval)))) THEN 'encerrado'::text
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
    l.jogo
   FROM ((lobby l
     CROSS JOIN LATERAL ( SELECT count(*) FILTER (WHERE (i.situacao = 'grid'::situacao_inscricao)) AS inscritos,
            count(*) FILTER (WHERE (i.situacao = 'fila'::situacao_inscricao)) AS na_fila
           FROM inscricao i
          WHERE (i.lobby_id = l.id)) c)
     CROSS JOIN LATERAL ( SELECT lobby_sem_resultado_obrigatorio(l.*) AS sem_prazo) s);
