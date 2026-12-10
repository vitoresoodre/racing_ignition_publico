-- Racing Ignition — filtro por plano no campeonato do paddock
-- (pedido do Vitor em 09/11; seção 38.13 da especificação)
--
-- - `campeonato.planos`: os planos que se inscrevem ('piloto', 'plus', 'elite', 'lider';
--   'lider' vale para o Líder do Paddock e o Líder do Paddock Plus). null = todos.
-- - Vale o plano do piloto na hora da inscrição (plano vencido conta como Piloto, `plano_vigente`);
--   quem muda de plano depois continua inscrito. O administrador passa por todas as travas.

alter table campeonato
  add column planos text[] check (planos <@ array['piloto', 'plus', 'elite', 'lider']);

-- Plano do piloto para o filtro: o vigente, com os dois de líder juntos.
create function campeonato_plano_do_piloto(p_piloto uuid) returns text
language sql stable security definer set search_path = public as $$
  select case when v in ('lider', 'lider_plus') then 'lider' else v end
  from (select plano_vigente(p_piloto)::text as v) s
$$;

-- "Piloto Plus e Piloto Elite" (para as mensagens).
create function campeonato_texto_planos(p text[]) returns text
language sql immutable set search_path = public as $$
  select case when cardinality(n) > 1
              then array_to_string(n[1:cardinality(n) - 1], ', ') || ' e ' || n[cardinality(n)]
              else n[1] end
  from (select array_agg(case d when 'piloto' then 'Piloto' when 'plus' then 'Piloto Plus'
                                when 'elite' then 'Piloto Elite' else 'Líder do Paddock' end
                         order by array_position(array['piloto', 'plus', 'elite', 'lider'], d)) as n
        from unnest(p) d) s
$$;

-- ---------------------------------------------------------------------------
-- Criar (ou salvar o rascunho): o de 20261109000000 mais p_planos
-- ---------------------------------------------------------------------------

drop function criar_campeonato(uuid, text, text, integer, integer, text, integer[], text[], jsonb, timestamptz, boolean, boolean, text, text[], uuid);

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
  p_campeonato     uuid        default null,
  p_planos         text[]      default null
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
  v_planos   text[];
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
  if exists (select 1 from unnest(coalesce(p_planos, '{}')) d
             where d is null or d not in ('piloto', 'plus', 'elite', 'lider')) then
    raise exception 'Plano inválido no filtro.';
  end if;
  select array_agg(d order by array_position(array['piloto', 'plus', 'elite', 'lider'], d))
  into v_planos from (select distinct d from unnest(coalesce(p_planos, '{}')) d) s;
  -- Nenhum ou todos marcados: sem filtro.
  if coalesce(cardinality(v_planos), 0) in (0, 4) then
    v_planos := null;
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
                            pontuacao, pontos, regras, inscricoes_ate, calendario, avisar, acesso, divisoes, planos)
    values (p_paddock, v_usuario, v_nome, p_categoria, p_etapas, p_pilotos, v_sep,
            case when p_pontos is null then 'padrao' else 'posicao' end, v_pontos, v_regras,
            p_inscricoes_ate, p_calendario, coalesce(p_avisar, true), p_acesso, v_divisoes, v_planos)
    returning id into v_id;
  else
    v_id := p_campeonato;
    update campeonato set
      nome = v_nome, categoria = p_categoria, etapas = p_etapas, pilotos = p_pilotos, separacao = v_sep,
      pontuacao = case when p_pontos is null then 'padrao' else 'posicao' end, pontos = v_pontos,
      regras = v_regras, inscricoes_ate = p_inscricoes_ate, calendario = p_calendario,
      avisar = coalesce(p_avisar, true), acesso = p_acesso, divisoes = v_divisoes, planos = v_planos
    where id = v_id;
  end if;

  if not coalesce(p_rascunho, false) then
    perform campeonato_publicar(v_id);
  end if;
  return v_id;
end
$$;

-- ---------------------------------------------------------------------------
-- Inscrição: o de 20261109000000 mais o filtro do plano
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
    if c.planos is not null and not (campeonato_plano_do_piloto(v_usuario) = any (c.planos)) then
      raise exception 'Este campeonato é só para o plano %. O seu plano hoje não entra.', campeonato_texto_planos(c.planos);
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

-- ---------------------------------------------------------------------------
-- Permissões (uma a uma)
-- ---------------------------------------------------------------------------

revoke execute on function campeonato_plano_do_piloto(uuid) from public, anon, authenticated;
revoke execute on function campeonato_texto_planos(text[])  from public, anon, authenticated;
revoke execute on function criar_campeonato(uuid, text, text, integer, integer, text, integer[], text[], jsonb, timestamptz, boolean, boolean, text, text[], uuid, text[])
  from public, anon;
grant  execute on function criar_campeonato(uuid, text, text, integer, integer, text, integer[], text[], jsonb, timestamptz, boolean, boolean, text, text[], uuid, text[])
  to authenticated;
