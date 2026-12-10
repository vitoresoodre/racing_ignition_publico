-- Racing Ignition — campeonato em rascunho, quem pode participar e filtro por divisão
-- (pedido do Vitor em 09/11; seção 38.13 da especificação)
--
-- - Rascunho: o líder salva o campeonato sem publicar. Só a organização (líder, moderadores
--   com "gerenciar lobby" e administrador) vê a página, com a prévia das etapas. Os lobbies das
--   etapas só são criados ao publicar (`publicar_campeonato`), e só aí os membros são avisados.
--   O rascunho guarda o calendário em `campeonato.calendario`; o prazo das inscrições em branco
--   é calculado na publicação. O rascunho conta como o campeonato do paddock (um por vez).
-- - Quem pode participar (`campeonato.acesso`, escolhido na criação, não muda depois):
--   'aberto' (qualquer piloto, mesmo de fora do paddock; a página fica visível para todos e o
--   titular corre a etapa sem ser membro), 'membros' (como era) ou 'apoiadores' (apoiadores,
--   moderadores e o líder, como no lobby exclusivo).
-- - Divisões (`campeonato.divisoes`): as divisões do ranking que podem se inscrever
--   ('ignicao', 'combustao', 'chama', 'faisca' e 'sem', fora do ranking). null = todas.
--   Vale a divisão do piloto na hora da inscrição.
-- - Conta do Xbox não se inscreve (o campeonato é do GT7).

-- ---------------------------------------------------------------------------
-- 1. Colunas
-- ---------------------------------------------------------------------------

alter table campeonato
  add column publicado_em timestamptz,
  add column calendario   jsonb,
  add column avisar       boolean not null default true,
  add column acesso       text not null default 'membros' check (acesso in ('aberto', 'membros', 'apoiadores')),
  add column divisoes     text[] check (divisoes <@ array['ignicao', 'combustao', 'chama', 'faisca', 'sem']);

-- Os que já existem foram publicados na criação.
update campeonato set publicado_em = criado_em where true;

-- No rascunho, o prazo das inscrições pode ficar em branco (calculado ao publicar).
alter table campeonato alter column inscricoes_ate drop not null;
alter table campeonato add constraint campeonato_publicado_tem_prazo
  check (publicado_em is null or inscricoes_ate is not null);

create index campeonato_abertos on campeonato (criado_em desc)
  where acesso = 'aberto' and publicado_em is not null and encerrado_em is null;

-- ---------------------------------------------------------------------------
-- 2. Quem vê
-- ---------------------------------------------------------------------------

-- Rascunho: só a organização. Publicado: membros e, no aberto, todos.
drop policy leitura on campeonato;
create policy leitura on campeonato for select to authenticated
  using (case when publicado_em is null then pode_gerir_campeonato(paddock_id)
              else acesso = 'aberto' or eh_membro_ativo(paddock_id) end);

-- Os inscritos: quem vê o campeonato (a política de campeonato vale dentro da subconsulta).
drop policy leitura on campeonato_inscricao;
create policy leitura on campeonato_inscricao for select to authenticated
  using (exists (select 1 from campeonato c where c.id = campeonato_inscricao.campeonato_id));

-- ---------------------------------------------------------------------------
-- 3. Apoio
-- ---------------------------------------------------------------------------

-- Divisão do piloto para o filtro: a do ranking, ou 'sem' (fora do ranking).
create function campeonato_divisao_do_piloto(p_piloto uuid) returns text
language sql stable security definer set search_path = public as $$
  select coalesce(divisao::text, 'sem') from piloto where id = p_piloto
$$;

-- "Chama e Faísca" (para as mensagens).
create function campeonato_texto_divisoes(p text[]) returns text
language sql immutable set search_path = public as $$
  select case when cardinality(n) > 1
              then array_to_string(n[1:cardinality(n) - 1], ', ') || ' e ' || n[cardinality(n)]
              else n[1] end
  from (select array_agg(case d when 'ignicao' then 'Ignição' when 'combustao' then 'Combustão'
                                when 'chama' then 'Chama' when 'faisca' then 'Faísca' else 'sem divisão' end
                         order by array_position(array['ignicao', 'combustao', 'chama', 'faisca', 'sem'], d)) as n
        from unnest(p) d) s
$$;

-- ---------------------------------------------------------------------------
-- 4. Publicar (cria os lobbies das etapas e avisa os membros)
-- ---------------------------------------------------------------------------

create function campeonato_publicar(p_campeonato uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  c          campeonato;
  p          paddock;
  v_lobbies  integer;
  v_dois     boolean;
  v_primeira timestamptz;
  v_anterior timestamptz;
  v_limite   timestamptz;
  v_ate      timestamptz;
  v_inicio   timestamptz;
  v_lobby    uuid;
  v_pista    text;
  v_cfg      jsonb;
  e          jsonb;
  m          lobby_salvo;
  v_n        integer;
  v_num      integer;
begin
  select * into c from campeonato where id = p_campeonato for update;
  if not found then
    raise exception 'Campeonato não encontrado.';
  end if;
  if c.publicado_em is not null then
    raise exception 'Este campeonato já foi publicado.';
  end if;
  select * into p from paddock where id = c.paddock_id;
  v_lobbies := ceil(c.pilotos / 16.0)::integer;
  v_dois := v_lobbies > 1;

  -- As datas podem ter passado desde que o rascunho foi salvo: confere de novo.
  for v_n in 1 .. c.etapas loop
    e := c.calendario -> (v_n - 1);
    select min((e ->> campeonato_chave_inicio(k))::timestamptz) into v_inicio
    from generate_series(1, v_lobbies) k;
    if v_inicio is null or v_inicio <= now() then
      raise exception 'A etapa % já passou. Edite o rascunho e mude a data antes de publicar.', v_n;
    end if;
    if v_anterior is not null and v_inicio <= v_anterior then
      raise exception 'As etapas precisam estar em ordem de data (etapa %).', v_n;
    end if;
    v_anterior := v_inicio;
    v_primeira := coalesce(v_primeira, v_inicio);
  end loop;
  v_limite := v_primeira - param('campeonato_inscricao_min_antes') * interval '1 minute';
  if v_limite <= now() then
    raise exception 'A 1ª etapa precisa começar daqui a mais de % min, para dar tempo de inscrever. Edite o rascunho e mude a data.',
      param('campeonato_inscricao_min_antes');
  end if;
  v_ate := coalesce(c.inscricoes_ate, v_limite);
  if v_ate <= now() or v_ate > v_limite then
    raise exception 'As inscrições precisam fechar no futuro e pelo menos % min antes da 1ª etapa. Edite o rascunho e mude o prazo.',
      param('campeonato_inscricao_min_antes');
  end if;

  -- O lobby de cada etapa fica agendado no paddock (igual ao criar_campeonato de 20/10).
  for v_n in 1 .. c.etapas loop
    e := c.calendario -> (v_n - 1);
    m := null;
    if nullif(e ->> 'lobby_salvo', '') is not null then
      select * into m from lobby_salvo
      where id = (e ->> 'lobby_salvo')::uuid and (piloto_id = c.criado_por or eh_administrador());
      if not found then
        raise exception 'O lobby salvo da etapa % não existe mais. Edite o rascunho e escolha outro.', v_n;
      end if;
    end if;
    v_pista := coalesce(nullif(btrim(coalesce(e ->> 'pista', '')), ''), m.pista);
    v_cfg := '{}';
    if m.id is not null then
      v_cfg := m.configuracoes - 'so_carros_rua' - 'exclusivo';
      if m.categoria is distinct from c.categoria then
        v_cfg := v_cfg - 'carros_permitidos';
      end if;
      v_cfg := validar_configuracoes('amistosa', v_cfg);
    end if;

    for v_num in 1 .. v_lobbies loop
      insert into lobby (host_id, nome, pista, regiao, tipo, categoria, carro, bop, vagas,
                         configuracoes, horario_largada, horario_original, paddock_id)
      values (c.criado_por,
              c.nome || ' · Etapa ' || v_n || coalesce(' · ' || campeonato_nome_lobby(c.separacao, v_num), ''),
              coalesce(v_pista, 'A definir'), m.regiao, 'amistosa', c.categoria, null, true,
              case when v_dois then 16 else c.pilotos end, v_cfg,
              (e ->> campeonato_chave_inicio(v_num))::timestamptz,
              (e ->> campeonato_chave_inicio(v_num))::timestamptz,
              c.paddock_id)
      returning id into v_lobby;
      insert into campeonato_lobby (lobby_id, campeonato_id, etapa, numero, a_completar)
      values (v_lobby, c.id, v_n, v_num, v_pista is null);
    end loop;
  end loop;

  update campeonato set publicado_em = now(), inscricoes_ate = v_ate where id = c.id;

  if c.avisar then
    perform notificar_membros(c.paddock_id, 'campeonato',
      format('🏆 %s: campeonato novo, "%s"%s. Inscrições até %s.', p.sigla, c.nome,
             case c.acesso when 'aberto' then ', aberto a todos os pilotos'
                           when 'apoiadores' then ', só para os apoiadores' else '' end,
             campeonato_data(v_ate)),
      c.criado_por, true);
  end if;
end
$$;

-- ---------------------------------------------------------------------------
-- 5. Criar (ou salvar o rascunho)
-- ---------------------------------------------------------------------------

drop function criar_campeonato(uuid, text, text, integer, integer, text, integer[], text[], jsonb, timestamptz, boolean);

-- p_rascunho: salva sem publicar. p_campeonato: o rascunho que está sendo alterado (e, sem
-- p_rascunho, publicado). As conferências são as de antes, mais o acesso e as divisões.
create function criar_campeonato(
  p_paddock        uuid,
  p_nome           text,
  p_categoria      text,
  p_etapas         integer,
  p_pilotos        integer,
  p_separacao      text        default null,
  p_pontos         integer[]   default null,
  p_regras         text[]      default '{}',
  p_calendario     jsonb       default '[]',
  p_inscricoes_ate timestamptz default null,
  p_avisar         boolean     default true,
  p_rascunho       boolean     default false,
  p_acesso         text        default 'membros',
  p_divisoes       text[]      default null,
  p_campeonato     uuid        default null
) returns uuid
language plpgsql security definer set search_path = public as $$
declare
  v_usuario  uuid := usuario_atual();
  p          paddock;
  v_nome     text := btrim(coalesce(p_nome, ''));
  v_sep      text := nullif(btrim(coalesce(p_separacao, '')), '');
  v_pontos   integer[];
  v_regras   text[];
  v_divisoes text[];
  v_lobbies  integer;
  v_id       uuid;
  v_primeira timestamptz;
  v_anterior timestamptz;
  v_limite   timestamptz;
  e          jsonb;
  v_inicio   timestamptz;
  v_n        integer;
  v_i        integer;
begin
  if coalesce(param('modulo_campeonato'), 0) < 1 and not eh_administrador() then
    raise exception 'O campeonato do paddock ainda não está liberado.';
  end if;
  perform exigir_modulo_paddock();
  p := travar_paddock_ativo(p_paddock);
  if p.lider_id <> v_usuario and not eh_administrador() then
    raise exception 'Só o líder do paddock cria campeonato.';
  end if;
  if p_campeonato is not null then
    if not exists (select 1 from campeonato where id = p_campeonato and paddock_id = p_paddock
                     and publicado_em is null and encerrado_em is null) then
      raise exception 'Rascunho não encontrado: talvez já tenha sido publicado ou excluído.';
    end if;
  end if;
  if exists (select 1 from campeonato where paddock_id = p_paddock and encerrado_em is null
               and id is distinct from p_campeonato) then
    raise exception 'Este paddock já tem um campeonato em andamento. Termine ou encerre o atual antes de criar outro.';
  end if;

  if char_length(v_nome) not between 3 and 40 then
    raise exception 'O nome do campeonato precisa ter de 3 a 40 caracteres.';
  end if;
  if p_categoria is null or p_categoria not in ('Gr.1', 'Gr.2', 'Gr.3', 'Gr.4', 'Gr.B') then
    raise exception 'Escolha a categoria do campeonato.';
  end if;
  if p_etapas is null or p_etapas not between 2 and param('campeonato_etapas_max') then
    raise exception 'Etapas: de 2 a %.', param('campeonato_etapas_max');
  end if;
  if p_pilotos is null or p_pilotos not between 6 and campeonato_pilotos_teto(p_paddock) then
    raise exception 'Pilotos no campeonato: de 6 a %.', campeonato_pilotos_teto(p_paddock);
  end if;
  v_lobbies := ceil(p_pilotos / 16.0)::integer;
  if v_lobbies > 1 and (v_sep is null or v_sep not in ('pi', 'inscricao')) then
    raise exception 'Com mais de 16 pilotos, escolha como separar os % lobbies.', v_lobbies;
  end if;
  if v_lobbies = 1 then
    v_sep := null;
  end if;

  if p_acesso is null or p_acesso not in ('aberto', 'membros', 'apoiadores') then
    raise exception 'Escolha quem pode participar: aberto, membros do paddock ou só apoiadores.';
  end if;
  if exists (select 1 from unnest(coalesce(p_divisoes, '{}')) d
             where d is null or d not in ('ignicao', 'combustao', 'chama', 'faisca', 'sem')) then
    raise exception 'Divisão inválida no filtro do ranking.';
  end if;
  select array_agg(d order by array_position(array['ignicao', 'combustao', 'chama', 'faisca', 'sem'], d))
  into v_divisoes from (select distinct d from unnest(coalesce(p_divisoes, '{}')) d) s;
  -- Nenhuma ou todas marcadas: sem filtro.
  if coalesce(cardinality(v_divisoes), 0) in (0, 5) then
    v_divisoes := null;
  end if;

  if p_pontos is null then
    v_pontos := array[25, 18, 15, 12, 10, 8, 6, 4, 2, 1];
  else
    v_pontos := p_pontos;
    if coalesce(cardinality(v_pontos), 0) not between 1 and 16 then
      raise exception 'A tabela de pontos vai do 1º ao 16º.';
    end if;
    for v_i in 1 .. cardinality(v_pontos) loop
      if v_pontos[v_i] is null or v_pontos[v_i] not between 0 and 100 then
        raise exception 'Os pontos de cada posição vão de 0 a 100.';
      end if;
      if v_i > 1 and v_pontos[v_i] > v_pontos[v_i - 1] then
        raise exception 'Cada posição precisa valer igual ou menos que a de cima (%º).', v_i;
      end if;
    end loop;
  end if;

  select coalesce(array_agg(r order by n), '{}') into v_regras
  from (select btrim(regexp_replace(x, '\s+', ' ', 'g')) as r, n
        from unnest(coalesce(p_regras, '{}')) with ordinality as t(x, n)) s
  where r <> '';
  if cardinality(v_regras) > param('campeonato_regras_max') then
    raise exception 'No máximo % regras específicas.', param('campeonato_regras_max');
  end if;
  if exists (select 1 from unnest(v_regras) r where char_length(r) > param('campeonato_regras_max_caracteres')) then
    raise exception 'Cada regra pode ter no máximo % caracteres.', param('campeonato_regras_max_caracteres');
  end if;

  -- Calendário: uma entrada por etapa, no futuro e em ordem; o lobby salvo tem de ser de quem cria.
  if jsonb_typeof(p_calendario) is distinct from 'array' or jsonb_array_length(p_calendario) <> p_etapas then
    raise exception 'Informe a data e a hora de cada etapa.';
  end if;
  for v_n in 1 .. p_etapas loop
    e := p_calendario -> (v_n - 1);
    if exists (select 1 from generate_series(1, v_lobbies) k
               where nullif(e ->> campeonato_chave_inicio(k), '') is null) then
      raise exception 'Falta a data ou a hora da etapa %.', v_n;
    end if;
    select min((e ->> campeonato_chave_inicio(k))::timestamptz) into v_inicio
    from generate_series(1, v_lobbies) k;
    if v_inicio <= now() then
      raise exception 'A etapa % precisa ser no futuro.', v_n;
    end if;
    if v_anterior is not null and v_inicio <= v_anterior then
      raise exception 'As etapas precisam estar em ordem de data (etapa %).', v_n;
    end if;
    v_anterior := v_inicio;
    v_primeira := coalesce(v_primeira, v_inicio);
    if nullif(e ->> 'lobby_salvo', '') is not null
       and not exists (select 1 from lobby_salvo
                       where id = (e ->> 'lobby_salvo')::uuid and (piloto_id = v_usuario or eh_administrador())) then
      raise exception 'Lobby salvo da etapa % não encontrado.', v_n;
    end if;
  end loop;

  v_limite := v_primeira - param('campeonato_inscricao_min_antes') * interval '1 minute';
  if v_limite <= now() then
    raise exception 'A 1ª etapa precisa começar daqui a mais de % min, para dar tempo de inscrever.',
      param('campeonato_inscricao_min_antes');
  end if;
  if p_inscricoes_ate is not null and (p_inscricoes_ate <= now() or p_inscricoes_ate > v_limite) then
    raise exception 'As inscrições precisam fechar no futuro e pelo menos % min antes da 1ª etapa.',
      param('campeonato_inscricao_min_antes');
  end if;

  if p_campeonato is null then
    insert into campeonato (paddock_id, criado_por, nome, categoria, etapas, pilotos, separacao,
                            pontuacao, pontos, regras, inscricoes_ate, calendario, avisar, acesso, divisoes)
    values (p_paddock, v_usuario, v_nome, p_categoria, p_etapas, p_pilotos, v_sep,
            case when p_pontos is null then 'padrao' else 'posicao' end, v_pontos, v_regras,
            p_inscricoes_ate, p_calendario, coalesce(p_avisar, true), p_acesso, v_divisoes)
    returning id into v_id;
  else
    v_id := p_campeonato;
    update campeonato set
      nome = v_nome, categoria = p_categoria, etapas = p_etapas, pilotos = p_pilotos, separacao = v_sep,
      pontuacao = case when p_pontos is null then 'padrao' else 'posicao' end, pontos = v_pontos,
      regras = v_regras, inscricoes_ate = p_inscricoes_ate, calendario = p_calendario,
      avisar = coalesce(p_avisar, true), acesso = p_acesso, divisoes = v_divisoes
    where id = v_id;
  end if;

  if not coalesce(p_rascunho, false) then
    perform campeonato_publicar(v_id);
  end if;
  return v_id;
end
$$;

-- "Publicar campeonato": só o líder (e o administrador).
create function publicar_campeonato(p_campeonato uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_usuario uuid := usuario_atual();
  c         campeonato;
begin
  select * into c from campeonato where id = p_campeonato;
  if not found then
    raise exception 'Campeonato não encontrado.';
  end if;
  if not eh_administrador()
     and not exists (select 1 from paddock where id = c.paddock_id and lider_id = v_usuario) then
    raise exception 'Só o líder do paddock publica o campeonato.';
  end if;
  perform travar_paddock_ativo(c.paddock_id);
  perform campeonato_publicar(p_campeonato);
end
$$;

-- "Excluir rascunho": só o líder (e o administrador); publicado não se exclui (encerra).
create function excluir_rascunho_campeonato(p_campeonato uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_usuario uuid := usuario_atual();
  c         campeonato;
begin
  select * into c from campeonato where id = p_campeonato for update;
  if not found then
    raise exception 'Campeonato não encontrado.';
  end if;
  if not eh_administrador()
     and not exists (select 1 from paddock where id = c.paddock_id and lider_id = v_usuario) then
    raise exception 'Só o líder do paddock exclui o rascunho.';
  end if;
  if c.publicado_em is not null then
    raise exception 'Este campeonato já foi publicado: não dá para excluir, só encerrar.';
  end if;
  delete from campeonato where id = c.id;
end
$$;

-- Prévia das etapas do rascunho: pista, horário de cada lobby e o molde (para quem organiza).
create function campeonato_previa(p_campeonato uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  c campeonato;
begin
  select * into c from campeonato where id = p_campeonato;
  if not found or not pode_gerir_campeonato(c.paddock_id) then
    raise exception 'Campeonato não encontrado.';
  end if;
  if c.publicado_em is not null or c.calendario is null then
    return '[]';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'etapa', t.n,
             'pista', coalesce(nullif(btrim(coalesce(t.e ->> 'pista', '')), ''), m.pista),
             'molde', m.nome,
             'regiao', m.regiao,
             'configuracoes', coalesce(m.configuracoes, '{}'),
             'lobbies', (select jsonb_agg(jsonb_build_object(
                                  'numero', k,
                                  'nome', c.nome || ' · Etapa ' || t.n || coalesce(' · ' || campeonato_nome_lobby(c.separacao, k), ''),
                                  'inicio', t.e ->> campeonato_chave_inicio(k)) order by k)
                         from generate_series(1, ceil(c.pilotos / 16.0)::integer) k))
           order by t.n)
    from jsonb_array_elements(c.calendario) with ordinality as t(e, n)
    left join lobby_salvo m on m.id = nullif(t.e ->> 'lobby_salvo', '')::uuid), '[]');
end
$$;

-- ---------------------------------------------------------------------------
-- 6. Inscrição: publicado, quem pode participar e divisão
-- ---------------------------------------------------------------------------

create or replace function inscrever_campeonato(p_campeonato uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_usuario uuid := usuario_atual();
  c         campeonato;
  v_sigla   text;
begin
  select * into c from campeonato where id = p_campeonato for update;
  if not found or c.publicado_em is null then
    raise exception 'Campeonato não encontrado.';
  end if;
  select sigla into v_sigla from paddock where id = c.paddock_id;
  if not eh_administrador() then
    if exists (select 1 from piloto where id = v_usuario and plataforma = 'xbox') then
      raise exception 'O campeonato é do GT7: conta do Xbox não se inscreve.';
    end if;
    if c.acesso = 'membros'
       and not exists (select 1 from paddock_membro m join paddock p on p.id = m.paddock_id
                       where m.paddock_id = c.paddock_id and m.piloto_id = v_usuario and p.estado = 'ativo') then
      raise exception 'Só membros do paddock % se inscrevem neste campeonato.', v_sigla;
    end if;
    if c.acesso = 'apoiadores' and not pode_correr_exclusivo(c.paddock_id, v_usuario) then
      raise exception 'Este campeonato é só para os pilotos apoiadores do paddock %.', v_sigla;
    end if;
    if c.divisoes is not null and not (campeonato_divisao_do_piloto(v_usuario) = any (c.divisoes)) then
      raise exception 'Este campeonato é só para: %. A sua divisão hoje não entra.', campeonato_texto_divisoes(c.divisoes);
    end if;
  end if;
  if c.encerrado_em is not null or c.inscricoes_fechadas_em is not null or now() >= c.inscricoes_ate then
    raise exception 'As inscrições deste campeonato estão fechadas.';
  end if;
  begin
    insert into campeonato_inscricao (campeonato_id, piloto_id) values (p_campeonato, v_usuario);
  exception when unique_violation then
    raise exception 'Você já está inscrito neste campeonato.';
  end;
end
$$;

-- Rascunho não fecha inscrição nem se encerra (exclui).
create or replace function fechar_inscricoes_campeonato(p_campeonato uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  c campeonato;
begin
  perform usuario_atual();
  select * into c from campeonato where id = p_campeonato;
  if not found then
    raise exception 'Campeonato não encontrado.';
  end if;
  if not pode_gerir_campeonato(c.paddock_id) then
    raise exception 'Só o líder e os moderadores com permissão gerenciam o campeonato.';
  end if;
  if c.publicado_em is null then
    raise exception 'O campeonato ainda é um rascunho: publique antes.';
  end if;
  if c.inscricoes_fechadas_em is not null or c.encerrado_em is not null then
    raise exception 'As inscrições já estão fechadas.';
  end if;
  perform campeonato_fechar_inscricoes(p_campeonato);
end
$$;

create or replace function encerrar_campeonato(p_campeonato uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_usuario uuid := usuario_atual();
  c         campeonato;
begin
  select * into c from campeonato where id = p_campeonato;
  if not found then
    raise exception 'Campeonato não encontrado.';
  end if;
  if not eh_administrador()
     and not exists (select 1 from paddock where id = c.paddock_id and lider_id = v_usuario) then
    raise exception 'Só o líder do paddock encerra o campeonato.';
  end if;
  if c.publicado_em is null then
    raise exception 'O campeonato ainda é um rascunho: para desistir, exclua o rascunho.';
  end if;
  if c.encerrado_em is not null then
    raise exception 'Este campeonato já terminou.';
  end if;
  perform campeonato_encerrar(p_campeonato, true);
end
$$;

-- ---------------------------------------------------------------------------
-- 7. Grid: no campeonato aberto, o titular corre a etapa sem ser membro do paddock
-- ---------------------------------------------------------------------------

-- Igual ao de 20261022040000_lobby_exclusivo.sql, mais a exceção do titular do campeonato aberto
-- (quem entra numa etapa já é conferido por campeonato_conferir_inscricao: só os titulares).
create or replace function exigir_membro_paddock() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  v_paddock uuid;
  v_cfg     jsonb;
  v_sigla   text;
begin
  if new.situacao in ('grid', 'fila') and (tg_op = 'INSERT' or old.situacao not in ('grid', 'fila')) then
    select paddock_id, configuracoes into v_paddock, v_cfg from lobby where id = new.lobby_id;
    if v_paddock is not null
       and exists (select 1 from campeonato_lobby cl
                   join campeonato c on c.id = cl.campeonato_id and c.acesso = 'aberto'
                   join campeonato_inscricao ci on ci.campeonato_id = c.id and ci.piloto_id = new.piloto_id
                                                and ci.numero = cl.numero and not ci.reserva
                   where cl.lobby_id = new.lobby_id) then
      return new;
    end if;
    if v_paddock is not null
       and not exists (select 1 from paddock_membro m join paddock p on p.id = m.paddock_id
                       where m.paddock_id = v_paddock and m.piloto_id = new.piloto_id and p.estado = 'ativo')
       and not exists (select 1 from piloto where id = new.piloto_id and papel = 'administrador') then
      select sigla into v_sigla from paddock where id = v_paddock;
      raise exception 'Só membros do paddock % entram neste lobby.', v_sigla;
    end if;
    if v_paddock is not null and lobby_eh_exclusivo(v_cfg) and not pode_correr_exclusivo(v_paddock, new.piloto_id) then
      select sigla into v_sigla from paddock where id = v_paddock;
      raise exception 'Lobby exclusivo para os pilotos apoiadores do paddock %.', v_sigla;
    end if;
  end if;
  return new;
end
$$;

-- ---------------------------------------------------------------------------
-- 8. Permissões (uma a uma)
-- ---------------------------------------------------------------------------

revoke execute on function campeonato_divisao_do_piloto(uuid) from public, anon, authenticated;
revoke execute on function campeonato_texto_divisoes(text[])  from public, anon, authenticated;
revoke execute on function campeonato_publicar(uuid)          from public, anon, authenticated;
revoke execute on function criar_campeonato(uuid, text, text, integer, integer, text, integer[], text[], jsonb, timestamptz, boolean, boolean, text, text[], uuid)
  from public, anon;
grant  execute on function criar_campeonato(uuid, text, text, integer, integer, text, integer[], text[], jsonb, timestamptz, boolean, boolean, text, text[], uuid)
  to authenticated;
revoke execute on function publicar_campeonato(uuid)          from public, anon;
grant  execute on function publicar_campeonato(uuid)          to authenticated;
revoke execute on function excluir_rascunho_campeonato(uuid)  from public, anon;
grant  execute on function excluir_rascunho_campeonato(uuid)  to authenticated;
revoke execute on function campeonato_previa(uuid)            from public, anon;
grant  execute on function campeonato_previa(uuid)            to authenticated;
