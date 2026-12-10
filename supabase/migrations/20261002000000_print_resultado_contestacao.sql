-- Racing Ignition — print do resultado, leitura por IA e contestação (especificação, seção 20)
--
-- Print como prova (obrigatório na competitiva quando o host publica), guardado no
-- espaço privado "prints-resultado" por 30 dias após a publicação; leitura do print
-- por IA (Edge Function ler-print) com limites por corrida e por dia; contestação do
-- resultado pelos pilotos, decidida pelos comissários.

insert into parametros (chave, valor, descricao) values
  ('prints_max',               3, 'Prints do resultado por corrida'),
  ('prints_retencao_dias',    30, 'Dias após a publicação até apagar os prints'),
  ('leitura_print_por_lobby',  3, 'Leituras do print por IA por corrida'),
  ('leitura_print_por_dia',  100, 'Imagens lidas por IA por dia (UTC), no total'),
  ('modulo_leitura_print',     1, 'Leitura do print por IA: 0 só administrador, 1 teste fechado (administrador e comissários), 2 todos'),
  ('contestacao_prazo_horas', 48, 'Horas após a publicação para contestar o resultado'),
  ('contestacao_texto_max',  280, 'Caracteres do motivo da contestação e da resposta do comissário');

-- ---------------------------------------------------------------------------
-- Tabelas
-- ---------------------------------------------------------------------------

create table print_resultado (
  id          uuid primary key default gen_random_uuid(),
  lobby_id    uuid not null references lobby (id) on delete cascade,
  caminho     text not null unique,               -- <lobby_id>/<arquivo>.jpg no espaço prints-resultado
  enviado_por uuid not null references piloto (id),
  enviado_em  timestamptz not null default now(),
  apagado_em  timestamptz                         -- arquivo apagado (prazo de guarda); o resultado fica
);
create index print_resultado_lobby on print_resultado (lobby_id);

create table leitura_print (
  id         uuid primary key default gen_random_uuid(),
  lobby_id   uuid not null references lobby (id) on delete cascade,
  pedido_por uuid not null references piloto (id),
  em         timestamptz not null default now(),
  imagens    smallint not null check (imagens > 0),  -- conta no limite do dia
  ok         boolean,                                -- null = em andamento
  modelo     text,
  erro       text,
  resposta   jsonb                                   -- apagada junto com os prints
);
create index leitura_print_lobby on leitura_print (lobby_id);
create index leitura_print_em on leitura_print (em);

create type tipo_contestacao   as enum ('ordem', 'status', 'outro');
create type estado_contestacao as enum ('aberta', 'mantida', 'corrigida');

create table contestacao (
  id           uuid primary key default gen_random_uuid(),
  corrida_id   uuid not null references corrida (id) on delete cascade,
  piloto_id    uuid not null references piloto (id),
  tipo         tipo_contestacao not null,
  motivo       text not null,
  criada_em    timestamptz not null default now(),
  estado       estado_contestacao not null default 'aberta',
  decidida_por uuid references piloto (id),
  decidida_em  timestamptz,
  resposta     text
);
create unique index contestacao_uma_aberta on contestacao (corrida_id, piloto_id) where estado = 'aberta';
create index contestacao_abertas on contestacao (criada_em) where estado = 'aberta';

alter table print_resultado enable row level security;
alter table leitura_print   enable row level security;
alter table contestacao     enable row level security;

-- ---------------------------------------------------------------------------
-- Quem pode o quê
-- ---------------------------------------------------------------------------

-- Envia e remove prints: o host do lobby, comissários e o administrador.
create function pode_enviar_print(p_lobby uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select eh_supervisor()
      or exists (select 1 from lobby where id = p_lobby and host_id = auth.uid())
$$;

-- Vê os prints: quem pode enviar e os pilotos que estão no resultado (inclusive DNS).
create function pode_ver_prints(p_lobby uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select pode_enviar_print(p_lobby)
      or exists (select 1 from corrida c join resultado_corrida r on r.corrida_id = c.id
                 where c.lobby_id = p_lobby and r.piloto_id = auth.uid())
$$;

-- Leitura do print por IA liberada para o usuário logado (modulo_leitura_print).
-- Sem o módulo PI, só o administrador.
create function leitura_print_liberada() returns boolean
language sql stable security definer set search_path = public as $$
  select eh_administrador()
      or (param('modulo_pi') <> 0
          and (param('modulo_leitura_print') >= 2
               or (param('modulo_leitura_print') >= 1 and eh_supervisor())))
$$;

create policy leitura on print_resultado for select to authenticated using (pode_ver_prints(lobby_id));
create policy leitura on leitura_print   for select to authenticated using (pode_enviar_print(lobby_id));
create policy leitura on contestacao     for select to authenticated using (
  piloto_id = (select auth.uid())
  or (select eh_supervisor())
  or exists (select 1 from corrida c join lobby l on l.id = c.lobby_id
             where c.id = contestacao.corrida_id and l.host_id = (select auth.uid())));

grant select on print_resultado, leitura_print, contestacao to authenticated;
grant select, update on print_resultado, leitura_print to service_role;

-- ---------------------------------------------------------------------------
-- Storage: espaço privado, pasta por lobby, só JPEG até 1,5 MB
-- ---------------------------------------------------------------------------

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('prints-resultado', 'prints-resultado', false, 1572864, array['image/jpeg']);

create function lobby_da_pasta(p_nome text) returns uuid
language plpgsql immutable set search_path = public as $$
begin
  return (storage.foldername(p_nome))[1]::uuid;
exception when others then
  return null;
end
$$;

create policy "prints: quem pode ver lê" on storage.objects
  for select to authenticated
  using (bucket_id = 'prints-resultado' and pode_ver_prints(lobby_da_pasta(name)));
-- Envio só depois do início do lobby e com lobby não cancelado.
create policy "prints: host ou comissário envia" on storage.objects
  for insert to authenticated
  with check (bucket_id = 'prints-resultado'
              and pode_enviar_print(lobby_da_pasta(name))
              and exists (select 1 from lobby l where l.id = lobby_da_pasta(name)
                          and l.estado <> 'cancelado' and now() >= l.horario_largada));
-- Apagar: o host só antes da publicação (depois, o print é prova); comissário sempre.
create policy "prints: host antes da publicação ou comissário apaga" on storage.objects
  for delete to authenticated
  using (bucket_id = 'prints-resultado'
         and ((select eh_supervisor())
              or (pode_enviar_print(lobby_da_pasta(name))
                  and not exists (select 1 from corrida c where c.lobby_id = lobby_da_pasta(name)))));

-- ---------------------------------------------------------------------------
-- Prints: anexar e remover (o site envia o arquivo e depois registra)
-- ---------------------------------------------------------------------------

create function anexar_print(p_lobby uuid, p_caminho text) returns uuid
language plpgsql security definer set search_path = public as $$
declare
  l    lobby;
  v_id uuid;
begin
  select * into l from lobby where id = p_lobby for update;
  if not found then
    raise exception 'Lobby não encontrado.';
  end if;
  if not pode_enviar_print(p_lobby) then
    raise exception 'Só o host ou um comissário pode enviar o print.';
  end if;
  if l.estado = 'cancelado' then
    raise exception 'Este lobby foi cancelado.';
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
  if (select count(*) from print_resultado where lobby_id = p_lobby and apagado_em is null)
     >= param('prints_max') then
    raise exception 'No máximo % prints por corrida.', param('prints_max');
  end if;

  insert into print_resultado (lobby_id, caminho, enviado_por)
  values (p_lobby, p_caminho, usuario_atual())
  returning id into v_id;
  return v_id;
end
$$;

-- Tira o registro; o site apaga o arquivo em seguida. Devolve o caminho.
create function remover_print(p_print uuid) returns text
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
    if exists (select 1 from corrida where lobby_id = p.lobby_id) then
      raise exception 'Depois da publicação, o print é a prova do resultado e não pode ser removido.';
    end if;
  end if;
  delete from print_resultado where id = p_print;
  return p.caminho;
end
$$;

-- ---------------------------------------------------------------------------
-- Publicação: competitiva publicada pelo host exige print (seção 20.1).
-- Igual à versão de 20260927040000, com a conferência do print.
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
  if l.tipo = 'competitiva' and not eh_supervisor()
     and not exists (select 1 from print_resultado where lobby_id = p_lobby and apagado_em is null) then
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

  insert into resultado_corrida (corrida_id, piloto_id, nome_informado, posicao, status, melhor_volta_ms)
  select c.id, x.piloto_id, trim(x.nome),
         case when coalesce(x.status, 'FIN') = 'DNS' then null else x.posicao end,
         coalesce(x.status, 'FIN'),
         x.melhor_volta_ms
  from jsonb_to_recordset(p_linhas) as x(
    piloto_id uuid, nome text, posicao integer, status status_resultado, melhor_volta_ms integer);

  if exists (select 1 from resultado_corrida
             where corrida_id = c.id and status = 'FIN' and posicao is null) then
    raise exception 'Informe a posição de todos que terminaram (FIN).';
  end if;
  if exists (select 1 from resultado_corrida
             where corrida_id = c.id and status = 'FIN'
             group by posicao having count(*) > 1) then
    raise exception 'Há posição repetida entre os que terminaram (FIN).';
  end if;

  if l.tipo = 'competitiva' then
    -- Piloto do grid ausente e saídas que geraram DNS entram como DNS.
    insert into resultado_corrida (corrida_id, piloto_id, nome_informado, status)
    select c.id, i.piloto_id, p.psn_id, 'DNS'
    from inscricao i
    join piloto p on p.id = i.piloto_id
    where i.lobby_id = p_lobby
      and (i.situacao = 'grid' or i.gera_dns)
      and not exists (select 1 from resultado_corrida r
                      where r.corrida_id = c.id and r.piloto_id = i.piloto_id);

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

  -- Tipo final (seção 7): competitiva só com o mínimo de pilotos com conta, sem contar DNS.
  select count(*) into v_correram
  from resultado_corrida
  where corrida_id = c.id and status <> 'DNS' and piloto_id is not null;

  if l.tipo = 'amistosa' or c.tipo_mudado_por_supervisor then
    v_tipo := 'amistosa';    v_modo := 'nenhum';
  elsif v_correram >= param('minimo_pilotos_competitiva') then
    v_tipo := 'competitiva'; v_modo := 'completo';
  else
    v_tipo := 'amistosa';    v_modo := 'so_dns';  -- os DNS continuam valendo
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
      and (v_modo = 'nenhum' or (v_modo = 'so_dns' and r.status <> 'DNS'));
  end if;

  return c.id;
end
$function$;


-- ---------------------------------------------------------------------------
-- Leitura do print por IA (chamadas pela Edge Function ler-print)
-- ---------------------------------------------------------------------------

-- Chamada com o login do usuário: confere permissão e limites, registra a leitura
-- e devolve o id e os caminhos dos prints. O limite do dia conta imagens (UTC).
create function reservar_leitura_print(p_lobby uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  l         lobby;
  v_prints  text[];
  v_id      uuid;
  v_hoje    integer;
begin
  select * into l from lobby where id = p_lobby for update;
  if not found then
    raise exception 'Lobby não encontrado.';
  end if;
  if not pode_enviar_print(p_lobby) then
    raise exception 'Só o host ou um comissário pode ler o print.';
  end if;
  if not leitura_print_liberada() then
    raise exception 'A leitura automática do print ainda não está liberada para você.';
  end if;

  select array_agg(caminho order by enviado_em) into v_prints
  from print_resultado where lobby_id = p_lobby and apagado_em is null;
  if v_prints is null then
    raise exception 'Anexe o print antes de pedir a leitura.';
  end if;

  if (select count(*) from leitura_print where lobby_id = p_lobby) >= param('leitura_print_por_lobby') then
    raise exception 'Limite de % leituras por corrida atingido. Preencha o resultado na mão.', param('leitura_print_por_lobby');
  end if;

  -- Trava o limite do dia (duas leituras ao mesmo tempo não passam juntas do limite).
  perform pg_advisory_xact_lock(hashtext('leitura_print_dia'));
  select coalesce(sum(imagens), 0) into v_hoje
  from leitura_print where em >= date_trunc('day', now(), 'UTC');
  if v_hoje + cardinality(v_prints) > param('leitura_print_por_dia') then
    raise exception 'O limite de leituras de hoje acabou. Preencha o resultado na mão.';
  end if;

  insert into leitura_print (lobby_id, pedido_por, imagens)
  values (p_lobby, usuario_atual(), cardinality(v_prints))
  returning id into v_id;

  return jsonb_build_object('leitura', v_id, 'prints', to_jsonb(v_prints));
end
$$;

-- Chamada pela Edge Function (chave de serviço) ao terminar.
create function concluir_leitura_print(p_leitura uuid, p_ok boolean, p_modelo text, p_erro text, p_resposta jsonb)
returns void
language sql security definer set search_path = public as $$
  update leitura_print set ok = p_ok, modelo = p_modelo, erro = left(p_erro, 500), resposta = p_resposta
  where id = p_leitura
$$;

-- ---------------------------------------------------------------------------
-- Guarda: prints apagados N dias após a publicação (Edge Function limpar-prints)
-- ---------------------------------------------------------------------------

-- Prints vencidos: publicados há mais de prints_retencao_dias, sem contestação aberta.
create function prints_vencidos(p_limite integer default 100) returns table (id uuid, caminho text)
language sql stable security definer set search_path = public as $$
  select p.id, p.caminho
  from print_resultado p
  join corrida c on c.lobby_id = p.lobby_id
  where p.apagado_em is null
    and c.publicado_em < now() - param('prints_retencao_dias') * interval '1 day'
    and not exists (select 1 from contestacao k where k.corrida_id = c.id and k.estado = 'aberta')
  order by c.publicado_em
  limit p_limite
$$;

-- Marca como apagados (depois de apagar os arquivos) e limpa as respostas da IA.
create function prints_marcar_apagados(p_ids uuid[]) returns void
language plpgsql security definer set search_path = public as $$
begin
  update print_resultado set apagado_em = now() where id = any (p_ids) and apagado_em is null;
  update leitura_print lp set resposta = null
  where resposta is not null
    and not exists (select 1 from print_resultado p where p.lobby_id = lp.lobby_id and p.apagado_em is null);
end
$$;

create function vigiar_prints() returns void
language plpgsql security definer set search_path = public as $$
begin
  if exists (select 1 from prints_vencidos(1)) then
    perform chamar_funcao_edge('limpar-prints');
  end if;
end
$$;

select cron.schedule('racing-ignition-limpar-prints', '17 6 * * *', 'select public.vigiar_prints()');

-- ---------------------------------------------------------------------------
-- Contestação (só competitiva; seção 20.3)
-- ---------------------------------------------------------------------------

create function contestar_resultado(p_lobby uuid, p_tipo tipo_contestacao, p_motivo text) returns uuid
language plpgsql security definer set search_path = public as $$
declare
  v_usuario uuid := usuario_atual();
  v_motivo  text := nullif(regexp_replace(trim(coalesce(p_motivo, '')), '\s+', ' ', 'g'), '');
  l         lobby;
  c         corrida;
  v_id      uuid;
begin
  if param('modulo_pi') = 0 and not eh_administrador() then
    raise exception 'Resultados estão desligados no momento.';
  end if;
  select * into l from lobby where id = p_lobby;
  select * into c from corrida where lobby_id = p_lobby;
  if c.id is null then
    raise exception 'Esta corrida não tem resultado publicado.';
  end if;
  if l.tipo <> 'competitiva' or c.tipo_mudado_por_supervisor then
    raise exception 'Só corridas competitivas podem ser contestadas.';
  end if;
  if l.host_id = v_usuario then
    raise exception 'O host não contesta o resultado da própria corrida: corrija o resultado.';
  end if;
  if not exists (select 1 from resultado_corrida where corrida_id = c.id and piloto_id = v_usuario) then
    raise exception 'Só quem está no resultado pode contestar.';
  end if;
  if now() > c.publicado_em + param('contestacao_prazo_horas') * interval '1 hour' then
    raise exception 'O prazo para contestar (% h após a publicação) acabou.', param('contestacao_prazo_horas');
  end if;
  if v_motivo is null then
    raise exception 'Explique o motivo da contestação.';
  end if;
  if char_length(v_motivo) > param('contestacao_texto_max') then
    raise exception 'O motivo pode ter no máximo % caracteres.', param('contestacao_texto_max');
  end if;
  if exists (select 1 from contestacao where corrida_id = c.id and piloto_id = v_usuario and estado = 'aberta') then
    raise exception 'Você já tem uma contestação aberta nesta corrida.';
  end if;

  insert into contestacao (corrida_id, piloto_id, tipo, motivo)
  values (c.id, v_usuario, p_tipo, v_motivo)
  returning id into v_id;

  insert into notificacao (usuario_id, tipo, lobby_id, texto)
  select p.id, 'contestacao_nova', p_lobby,
         format('Nova contestação no resultado de "%s".', l.nome)
  from piloto p
  where p.papel in ('supervisor', 'administrador');

  return v_id;
end
$$;

-- Comissário decide. "corrigida" exige uma correção do resultado (ou a anulação)
-- depois da contestação, e fecha todas as abertas da corrida.
create function decidir_contestacao(p_contestacao uuid, p_estado estado_contestacao, p_resposta text) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_usuario  uuid := usuario_atual();
  v_resposta text := nullif(regexp_replace(trim(coalesce(p_resposta, '')), '\s+', ' ', 'g'), '');
  k          contestacao;
  c          corrida;
  l          lobby;
  v_avisar   uuid[];
begin
  if not eh_supervisor() then
    raise exception 'Só um comissário pode decidir a contestação.';
  end if;
  select * into k from contestacao where id = p_contestacao for update;
  if not found then
    raise exception 'Contestação não encontrada.';
  end if;
  if k.estado <> 'aberta' then
    raise exception 'Esta contestação já foi decidida.';
  end if;
  if p_estado = 'aberta' then
    raise exception 'Escolha manter ou corrigir.';
  end if;
  select * into c from corrida where id = k.corrida_id;
  select * into l from lobby where id = c.lobby_id;
  if not eh_administrador()
     and (l.host_id = v_usuario
          or exists (select 1 from resultado_corrida where corrida_id = c.id and piloto_id = v_usuario)) then
    raise exception 'Você correu nesta corrida: outro comissário ou o administrador decide.';
  end if;
  if v_resposta is null then
    raise exception 'Escreva a resposta para o piloto.';
  end if;
  if char_length(v_resposta) > param('contestacao_texto_max') then
    raise exception 'A resposta pode ter no máximo % caracteres.', param('contestacao_texto_max');
  end if;
  if p_estado = 'corrigida'
     and not c.tipo_mudado_por_supervisor
     and not exists (select 1 from log_edicao_resultado
                     where corrida_id = c.id and acao in ('correcao', 'mudanca_tipo')
                       and feito_em >= k.criada_em) then
    raise exception 'Publique a correção do resultado antes de marcar como corrigida.';
  end if;

  with fechadas as (
    update contestacao set estado = p_estado, decidida_por = v_usuario, decidida_em = now(), resposta = v_resposta
    where estado = 'aberta'
      and (id = k.id or (p_estado = 'corrigida' and corrida_id = c.id))
    returning piloto_id
  )
  select array_agg(distinct piloto_id) into v_avisar from fechadas;

  insert into notificacao (usuario_id, tipo, lobby_id, texto)
  select x, 'contestacao_decidida', l.id,
         format('Contestação do resultado de "%s": %s. %s',
                l.nome, case when p_estado = 'mantida' then 'resultado mantido' else 'resultado corrigido' end, v_resposta)
  from unnest(v_avisar || l.host_id) as x
  group by x;
end
$$;

-- ---------------------------------------------------------------------------
-- Permissões, uma a uma
-- ---------------------------------------------------------------------------

revoke execute on function pode_enviar_print(uuid)                 from public, anon;
grant  execute on function pode_enviar_print(uuid)                 to authenticated;
revoke execute on function pode_ver_prints(uuid)                   from public, anon;
grant  execute on function pode_ver_prints(uuid)                   to authenticated;
revoke execute on function leitura_print_liberada()                from public, anon;
grant  execute on function leitura_print_liberada()                to authenticated;
revoke execute on function lobby_da_pasta(text)                    from public, anon;
grant  execute on function lobby_da_pasta(text)                    to authenticated;
revoke execute on function anexar_print(uuid, text)                from public, anon;
grant  execute on function anexar_print(uuid, text)                to authenticated;
revoke execute on function remover_print(uuid)                     from public, anon;
grant  execute on function remover_print(uuid)                     to authenticated;
revoke execute on function reservar_leitura_print(uuid)            from public, anon;
grant  execute on function reservar_leitura_print(uuid)            to authenticated;
revoke execute on function concluir_leitura_print(uuid, boolean, text, text, jsonb) from public, anon, authenticated;
grant  execute on function concluir_leitura_print(uuid, boolean, text, text, jsonb) to service_role;
revoke execute on function prints_vencidos(integer)                from public, anon, authenticated;
grant  execute on function prints_vencidos(integer)                to service_role;
revoke execute on function prints_marcar_apagados(uuid[])          from public, anon, authenticated;
grant  execute on function prints_marcar_apagados(uuid[])          to service_role;
revoke execute on function vigiar_prints()                         from public, anon, authenticated;
revoke execute on function contestar_resultado(uuid, tipo_contestacao, text)         from public, anon;
grant  execute on function contestar_resultado(uuid, tipo_contestacao, text)         to authenticated;
revoke execute on function decidir_contestacao(uuid, estado_contestacao, text)       from public, anon;
grant  execute on function decidir_contestacao(uuid, estado_contestacao, text)       to authenticated;
