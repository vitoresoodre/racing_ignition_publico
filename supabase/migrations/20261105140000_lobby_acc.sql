-- Lobby de ACC (Assetto Corsa Competizione), seção 71, etapa 1 (banco), 05/11.
--
-- Decidido com o Vitor em 05/11:
-- * lobby.jogo = 'acc' (terceiro jogo, ao lado do GT7 e da F1); só amistosa: sem PI, ranking
--   nem competitiva; resultado opcional, encerra sozinha como a amistosa;
-- * consoles (PS5 e Xbox têm crossplay no ACC; PC não): o piloto entra pelo nome do cadastro
--   (ID da PSN ou Gamertag, piloto.psn_id); não precisa de nome no GT7 nem de EA ID, e a
--   conta do Xbox também corre ACC;
-- * código/senha da sala opcional (o host pode informar; lobby_tem_codigo conta o ACC como
--   informado: sem aviso e sem cancelar no início);
-- * vale no lobby público, no paddock (lobby privado) e no secundário (que herda o jogo);
--   dupla, multiclasse, lobby estruturado e campeonato ficam de fora; sem print nem leitura;
-- * classe em lobby.categoria (lista em src/lib/acc.ts) e configuração enxuta: treino,
--   classificação e corrida em minutos (acc_treino_min, qualificacao_min, minutos), regras do
--   host, início da corrida, carros permitidos e Discord; conferida por validar_configuracoes_acc;
-- * vagas até acc_vagas_max (30; a PS Store diz até 30 online no PS5);
-- * liberado pelo parâmetro modulo_acc (0 só administrador, 1 todos).
--
-- Funções recriadas copiadas do banco (pg_get_functiondef em 05/11): criar_lobby, editar_lobby,
-- exigir_nome_gt7, lobby_jogo_conferir, lobby_tem_codigo, lobby_duracao_min e responder_passar_host
-- (esta, do arquivo 20261026000000_lobby_f1.sql, a última versão).

insert into parametros (chave, valor, descricao) values
  ('modulo_acc', 0, 'Lobby de ACC (seção 71): 0 só administrador, 1 todos'),
  ('acc_vagas_max', 30, 'Lobby de ACC (seção 71): máximo de vagas (a sala do ACC no console aceita até 30)')
on conflict (chave) do nothing;

-- ---------------------------------------------------------------------------
-- Colunas
alter table lobby drop constraint lobby_jogo_check;
alter table lobby add constraint lobby_jogo_check check (jogo in ('gt7', 'f1', 'acc'));

-- Vagas: 16 no GT7, 20 na F1, até 30 no ACC (o teto do dia a dia é o parâmetro acc_vagas_max).
alter table lobby drop constraint lobby_vagas_check;
alter table lobby add constraint lobby_vagas_check
  check (vagas >= 2 and vagas <= case jogo when 'f1' then 20 when 'acc' then 30 else 16 end);

-- ---------------------------------------------------------------------------
-- ACC visto pelo piloto: administrador sempre; os outros com modulo_acc = 1.
create function pode_lobby_acc() returns boolean
language sql stable security definer set search_path = public as $$
  select eh_administrador() or coalesce(param('modulo_acc'), 0) >= 1
$$;

revoke execute on function pode_lobby_acc() from public, anon;
grant  execute on function pode_lobby_acc() to authenticated;

-- Classes do ACC (a mesma lista de src/lib/acc.ts: mudou aqui, muda lá).
create function acc_classes() returns text[]
language sql immutable as $$
  select array['GT3', 'GT4', 'GT2', 'Porsche Cup', 'Super Trofeo', 'Ferrari Challenge', 'BMW M2 (TCX)']
$$;

revoke execute on function acc_classes() from public, anon, authenticated;

-- Máximo de vagas por jogo (criar e editar).
create function lobby_vagas_max(p_jogo text) returns integer
language sql stable security definer set search_path = public as $$
  select case p_jogo when 'f1' then 20 when 'acc' then least(30, coalesce(param('acc_vagas_max'), 30)::integer) else 16 end
$$;

revoke execute on function lobby_vagas_max(text) from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- Configuração do ACC: fica só o que vale no ACC, passa pela validação comum (regras do host,
-- início da corrida, carros permitidos) e confere os tempos. A qualificação em minutos também é
-- conferida pelo gatilho competitiva_exigir_duracao (de 1 a qualificacao_max_min).
create function validar_configuracoes_acc(p_cfg jsonb) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_cfg   jsonb := coalesce(p_cfg, '{}');
  v_chave text;
  v_nome  text;
  v_min   integer;
  v_max   integer;
begin
  if jsonb_typeof(v_cfg) <> 'object' then
    raise exception 'Configurações do lobby inválidas.';
  end if;
  -- Só as chaves do ACC (as do GT7 e da F1 saem).
  select coalesce(jsonb_object_agg(k, v), '{}') into v_cfg
  from jsonb_each(v_cfg) as t(k, v)
  where k in ('regras_host', 'corrida_apos_min', 'carros_permitidos', 'discord',
              'acc_treino_min', 'qualificacao_min', 'minutos');
  v_cfg := validar_configuracoes('amistosa', v_cfg);

  for v_chave, v_nome, v_min, v_max in
    select * from (values
      ('acc_treino_min', 'Treino', 0, 120),
      ('minutos', 'Corrida', 5, 240)) as t(chave, nome, minimo, maximo)
  loop
    if v_cfg ? v_chave and (jsonb_typeof(v_cfg -> v_chave) <> 'number'
       or (v_cfg ->> v_chave)::numeric not between v_min and v_max
       or (v_cfg ->> v_chave)::numeric <> trunc((v_cfg ->> v_chave)::numeric)) then
      raise exception '%: de % a % minutos.', v_nome, v_min, v_max;
    end if;
  end loop;
  if (v_cfg ->> 'acc_treino_min')::numeric = 0 then
    v_cfg := v_cfg - 'acc_treino_min';
  end if;
  if not v_cfg ? 'minutos' then
    raise exception 'Informe a duração da corrida (em minutos).';
  end if;
  return v_cfg;
end $$;

revoke execute on function validar_configuracoes_acc(jsonb) from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- Regras do lobby por jogo, para qualquer caminho (criar, secundário, comissário).
CREATE OR REPLACE FUNCTION public.lobby_jogo_conferir()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_mudou boolean;
begin
  if tg_op = 'UPDATE' and new.jogo is distinct from old.jogo then
    raise exception 'O jogo do lobby não muda depois de criado.';
  end if;
  -- O lobby secundário (seção 53) é do mesmo jogo do original.
  if tg_op = 'INSERT' and new.secundario_de is not null then
    new.jogo := (select jogo from lobby where id = new.secundario_de);
  end if;

  -- ACC (seção 71): só amistosa, sem dupla, multiclasse nem estruturado; classe da lista.
  if new.jogo = 'acc' then
    new.configuracoes := new.configuracoes - 'f1_corridas';
    if tg_op = 'INSERT' and new.secundario_de is null and not pode_lobby_acc() then
      raise exception 'O lobby de ACC ainda não está liberado.';
    end if;
    if new.tipo <> 'amistosa' then
      raise exception 'O lobby de ACC é só amistoso: não vale PI.';
    end if;
    if new.formato_time is not null then
      raise exception 'A corrida em dupla ainda não vale no ACC.';
    end if;
    if new.estrutura_id is not null then
      raise exception 'O lobby estruturado é só do GT7.';
    end if;
    if lobby_eh_multiclasse(new.configuracoes) then
      raise exception 'O multiclasse é só do GT7.';
    end if;
    if coalesce(new.categoria, '') <> all (acc_classes()) then
      raise exception 'Escolha a classe dos carros do ACC.';
    end if;
    if (tg_op = 'INSERT' or new.vagas > old.vagas) and new.vagas > lobby_vagas_max('acc') then
      raise exception 'Vagas: de 2 a %.', lobby_vagas_max('acc');
    end if;
    return new;
  end if;

  if new.jogo <> 'f1' then
    new.configuracoes := new.configuracoes - 'f1_corridas';  -- mais de uma corrida é só da F1
    return new;
  end if;
  if tg_op = 'INSERT' and new.secundario_de is null and not pode_lobby_f1() then
    raise exception 'O lobby de F1 ainda não está liberado.';
  end if;
  if new.estrutura_id is not null then
    raise exception 'O lobby estruturado é só do GT7.';
  end if;
  if lobby_eh_multiclasse(new.configuracoes) then
    raise exception 'O multiclasse é só do GT7.';
  end if;

  -- Competitiva (seção 62.11): conferida ao criar e quando o tipo, os carros ou a configuração mudam
  -- (o tick() e as outras atualizações não passam por aqui de novo).
  v_mudou := tg_op = 'INSERT' or new.tipo is distinct from old.tipo or new.bop is distinct from old.bop
             or new.categoria is distinct from old.categoria or new.configuracoes is distinct from old.configuracoes;
  if new.tipo = 'competitiva' and v_mudou then
    if new.secundario_de is null and (tg_op = 'INSERT' or old.tipo <> 'competitiva') and not pode_competitiva_f1() then
      raise exception 'A competitiva de F1 ainda não está liberada.';
    end if;
    if jsonb_typeof(new.configuracoes -> 'f1_corridas') = 'array' and jsonb_array_length(new.configuracoes -> 'f1_corridas') > 0 then
      raise exception 'A competitiva de F1 tem uma corrida só.';
    end if;
    if not eh_administrador() and (coalesce(new.categoria, '') not in ('F1', 'F2') or not new.bop) then
      raise exception 'Competitiva de F1 exige a categoria F1 ou F2 e a performance igual.';
    end if;
  end if;
  return new;
end $function$;

-- ---------------------------------------------------------------------------
-- Entrar no grid ou na fila: no GT7, o nome no GT7; na F1, o EA ID; no ACC, o nome do cadastro
-- (ID da PSN ou Gamertag) basta, inclusive para a conta do Xbox.
CREATE OR REPLACE FUNCTION public.exigir_nome_gt7()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_jogo text;
begin
  if new.situacao in ('grid', 'fila')
     and (tg_op = 'INSERT' or old.situacao not in ('grid', 'fila')) then
    select jogo into v_jogo from lobby where id = new.lobby_id;
    if v_jogo = 'acc' then
      return new;
    end if;
    if v_jogo = 'f1' and exists (select 1 from piloto where id = new.piloto_id and ea_id is null) then
      raise exception 'Informe o seu EA ID no perfil antes de entrar em um lobby de F1.';
    end if;
    if v_jogo is distinct from 'f1' and exists (select 1 from piloto where id = new.piloto_id and plataforma = 'xbox') then
      raise exception 'Conta do Xbox corre só lobby de F1 e de ACC.';
    end if;
    if v_jogo is distinct from 'f1' and exists (select 1 from piloto where id = new.piloto_id and nome_gt7 is null) then
      raise exception 'Informe o seu nome no GT7 no perfil antes de entrar em um lobby.';
    end if;
  end if;
  return new;
end
$function$;

-- ---------------------------------------------------------------------------
-- Código da sala: na F1 não existe; no ACC é opcional. Os dois contam como informado, então o
-- tick() não avisa nem cancela por falta de código (seção 5.11).
CREATE OR REPLACE FUNCTION public.lobby_tem_codigo(p_lobby_id uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select exists (select 1 from lobby_codigo where lobby_id = p_lobby_id)
      or exists (select 1 from lobby where id = p_lobby_id and jogo in ('f1', 'acc'))
$function$;

-- ---------------------------------------------------------------------------
-- Agenda (seção 59): no ACC o treino também conta.
CREATE OR REPLACE FUNCTION public.lobby_duracao_min(p_pista text, p_cfg jsonb)
 RETURNS numeric
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce((p_cfg ->> 'acc_treino_min')::numeric, 0)
       + coalesce((p_cfg ->> 'qualificacao_min')::numeric, (p_cfg ->> 'corrida_apos_min')::numeric,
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
-- Passar o host: no ACC o código é opcional (não pede, mas grava se vier).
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
           case when v_tinha and v_codigo is not null then ' A sala mudou: use o código novo.'
                when v_tinha then ' A sala mudou: aguarde o host.'
                when l.jogo = 'f1' then ' Aguarde o convite dele na F1 (pelo EA ID).' else '' end), v_usuario);
  if v_codigo is not null and l.jogo in ('gt7', 'acc') then
    perform definir_codigo_sala(p_lobby, v_codigo);
  end if;
end
$function$;

-- ---------------------------------------------------------------------------
-- Criar lobby: jogo 'acc' com a configuração própria; carro sempre nulo (a classe vai na
-- categoria) e BoP ligado (no ACC o BoP é fixo do jogo); código da sala opcional.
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

-- ---------------------------------------------------------------------------
-- Editar lobby: vagas por jogo, configuração do ACC e os rótulos dela no aviso.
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
    -- Só o administrador deixa a competitiva sem categoria (carro livre) e sem BoP (seção 43).
    if v_categoria is null and not eh_administrador() then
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
