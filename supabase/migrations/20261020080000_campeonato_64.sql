-- Racing Ignition — campeonato do paddock com até 64 pilotos (etapa 2 do Líder do Paddock Plus;
-- pedido do Vitor em 20/10; seção 38.12 da especificação)
--
-- - Até 64 pilotos quando o líder do paddock tem o plano Líder do Paddock Plus
--   (`campeonato_pilotos_max_lider_plus`); os outros seguem com `campeonato_pilotos_max` = 32.
--   O administrador cria com até 64 em qualquer paddock.
-- - Um lobby a cada 16 pilotos: até 4 por etapa, cada um com o seu horário no calendário
--   (`inicio`, `inicio2`, `inicio3`, `inicio4`).
-- - Por PI as divisões são Ouro, Prata, Bronze e Cobre, uma classificação e um campeão em cada.
-- - Ao fechar as inscrições, os titulares são divididos por igual entre os lobbies (antes: por PI
--   a metade de maior PI no Ouro; por inscrição, os 16 primeiros no lobby 1).
-- Campeonatos já criados ficam com os lobbies que têm; a divisão por igual vale para todo
-- fechamento de inscrições daqui em diante.

insert into parametros (chave, valor, descricao) values
  ('campeonato_pilotos_max_lider_plus', 64, 'Máximo de pilotos do campeonato quando o líder tem o plano Líder do Paddock Plus (seção 38.12)')
on conflict (chave) do nothing;

alter table campeonato drop constraint campeonato_pilotos_check;
alter table campeonato add constraint campeonato_pilotos_check check (pilotos between 6 and 64);
alter table campeonato_lobby drop constraint campeonato_lobby_numero_check;
alter table campeonato_lobby add constraint campeonato_lobby_numero_check check (numero between 1 and 4);
alter table campeonato_inscricao drop constraint campeonato_inscricao_numero_check;
alter table campeonato_inscricao add constraint campeonato_inscricao_numero_check check (numero between 1 and 4);

-- Teto de pilotos do campeonato no paddock (o site mostra no Criar campeonato).
create function campeonato_pilotos_teto(p_paddock uuid) returns integer
language sql stable security definer set search_path = public as $$
  select case when eh_administrador()
                or plano_vigente((select lider_id from paddock where id = p_paddock)) = 'lider_plus'
              then coalesce(param('campeonato_pilotos_max_lider_plus'), param('campeonato_pilotos_max'))
              else param('campeonato_pilotos_max') end::integer;
$$;

-- Chave do horário do lobby N no calendário: inicio, inicio2, inicio3, inicio4.
create function campeonato_chave_inicio(p_numero integer) returns text
language sql immutable set search_path = public as $$
  select case when p_numero = 1 then 'inicio' else 'inicio' || p_numero end;
$$;

CREATE OR REPLACE FUNCTION public.campeonato_nome_lobby(p_separacao text, p_numero integer)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public'
AS $function$
  select case when p_separacao = 'pi' then (array['Ouro', 'Prata', 'Bronze', 'Cobre'])[p_numero]
              when p_separacao = 'inscricao' then 'Lobby ' || p_numero
              else null end
$function$;

CREATE OR REPLACE FUNCTION public.criar_campeonato(p_paddock uuid, p_nome text, p_categoria text, p_etapas integer, p_pilotos integer, p_separacao text DEFAULT NULL::text, p_pontos integer[] DEFAULT NULL::integer[], p_regras text[] DEFAULT '{}'::text[], p_calendario jsonb DEFAULT '[]'::jsonb, p_inscricoes_ate timestamp with time zone DEFAULT NULL::timestamp with time zone, p_avisar boolean DEFAULT true)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_usuario  uuid := usuario_atual();
  p          paddock;
  v_nome     text := btrim(coalesce(p_nome, ''));
  v_sep      text := nullif(btrim(coalesce(p_separacao, '')), '');
  v_pontos   integer[];
  v_regras   text[];
  v_dois     boolean;
  v_lobbies  integer;   -- lobbies por etapa: 1 a 4, um a cada 16 pilotos
  v_id       uuid;
  v_lobby    uuid;
  v_primeira timestamptz;
  v_anterior timestamptz;
  v_limite   timestamptz;
  v_ate      timestamptz;
  e          jsonb;
  m          lobby_salvo;
  v_inicio   timestamptz;
  v_pista    text;
  v_cfg      jsonb;
  v_n        integer;
  v_num      integer;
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
  if exists (select 1 from campeonato where paddock_id = p_paddock and encerrado_em is null) then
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
  v_dois := v_lobbies > 1;
  if v_dois and (v_sep is null or v_sep not in ('pi', 'inscricao')) then
    raise exception 'Com mais de 16 pilotos, escolha como separar os % lobbies.', v_lobbies;
  end if;
  if not v_dois then
    v_sep := null;
  end if;

  -- Pontuação: padrão, ou a tabela por posição (inteiros de 0 a 100, sem subir).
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

  -- Calendário: uma entrada por etapa, no futuro e em ordem.
  if jsonb_typeof(p_calendario) is distinct from 'array' or jsonb_array_length(p_calendario) <> p_etapas then
    raise exception 'Informe a data e a hora de cada etapa.';
  end if;
  for v_n in 1 .. p_etapas loop
    e := p_calendario -> (v_n - 1);
    -- Um horário por lobby: inicio, inicio2, inicio3, inicio4.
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
  end loop;

  -- Inscrições: em branco = até o limite (N min antes da 1ª etapa).
  v_limite := v_primeira - param('campeonato_inscricao_min_antes') * interval '1 minute';
  v_ate := coalesce(p_inscricoes_ate, v_limite);
  if v_limite <= now() then
    raise exception 'A 1ª etapa precisa começar daqui a mais de % min, para dar tempo de inscrever.',
      param('campeonato_inscricao_min_antes');
  end if;
  if v_ate <= now() or v_ate > v_limite then
    raise exception 'As inscrições precisam fechar no futuro e pelo menos % min antes da 1ª etapa.',
      param('campeonato_inscricao_min_antes');
  end if;

  insert into campeonato (paddock_id, criado_por, nome, categoria, etapas, pilotos, separacao,
                          pontuacao, pontos, regras, inscricoes_ate)
  values (p_paddock, v_usuario, v_nome, p_categoria, p_etapas, p_pilotos, v_sep,
          case when p_pontos is null then 'padrao' else 'posicao' end, v_pontos, v_regras, v_ate)
  returning id into v_id;

  -- O lobby de cada etapa já fica agendado no paddock.
  for v_n in 1 .. p_etapas loop
    e := p_calendario -> (v_n - 1);
    m := null;
    if nullif(e ->> 'lobby_salvo', '') is not null then
      select * into m from lobby_salvo
      where id = (e ->> 'lobby_salvo')::uuid and (piloto_id = v_usuario or eh_administrador());
      if not found then
        raise exception 'Lobby salvo da etapa % não encontrado.', v_n;
      end if;
    end if;
    -- A pista da etapa troca a do molde; sem nenhuma, fica "A completar".
    v_pista := coalesce(nullif(btrim(coalesce(e ->> 'pista', '')), ''), m.pista);
    -- Do molde: as configurações (as regras do host somam com as do campeonato). Vale a
    -- categoria do campeonato: a lista de carros do molde só serve se for da mesma categoria.
    v_cfg := '{}';
    if m.id is not null then
      v_cfg := m.configuracoes - 'so_carros_rua';
      if m.categoria is distinct from p_categoria then
        v_cfg := v_cfg - 'carros_permitidos';
      end if;
      v_cfg := validar_configuracoes('amistosa', v_cfg);
    end if;

    for v_num in 1 .. v_lobbies loop
      insert into lobby (host_id, nome, pista, regiao, tipo, categoria, carro, bop, vagas,
                         configuracoes, horario_largada, horario_original, paddock_id)
      values (v_usuario,
              v_nome || ' · Etapa ' || v_n || coalesce(' · ' || campeonato_nome_lobby(v_sep, v_num), ''),
              coalesce(v_pista, 'A definir'), m.regiao, 'amistosa', p_categoria, null, true,
              case when v_dois then 16 else p_pilotos end, v_cfg,
              (e ->> campeonato_chave_inicio(v_num))::timestamptz,
              (e ->> campeonato_chave_inicio(v_num))::timestamptz,
              p_paddock)
      returning id into v_lobby;
      insert into campeonato_lobby (lobby_id, campeonato_id, etapa, numero, a_completar)
      values (v_lobby, v_id, v_n, v_num, v_pista is null);
    end loop;
  end loop;

  if coalesce(p_avisar, true) then
    perform notificar_membros(p_paddock, 'campeonato',
      format('🏆 %s: campeonato novo, "%s". Inscrições até %s.', p.sigla, v_nome, campeonato_data(v_ate)),
      v_usuario, true);
  end if;
  return v_id;
end
$function$;

CREATE OR REPLACE FUNCTION public.campeonato_fechar_inscricoes(p_campeonato uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  c        campeonato;
  r        record;
  v_n      integer;
  v_grupos integer;
  v_lobby  uuid;
begin
  select * into c from campeonato where id = p_campeonato for update;
  if not found or c.inscricoes_fechadas_em is not null or c.encerrado_em is not null then
    return;
  end if;

  -- Titulares: os primeiros a se inscrever, até as vagas; o resto é reserva.
  update campeonato_inscricao ci set reserva = o.ordem > c.pilotos
  from (select piloto_id, row_number() over (order by inscrito_em, piloto_id) as ordem
        from campeonato_inscricao where campeonato_id = c.id) o
  where ci.campeonato_id = c.id and ci.piloto_id = o.piloto_id;

  update campeonato_inscricao ci set pi_na_divisao = p.pi
  from piloto p
  where ci.campeonato_id = c.id and p.id = ci.piloto_id;

  if c.separacao is null then
    update campeonato_inscricao set numero = 1 where campeonato_id = c.id and not reserva;
  else
    -- Seção 38.12: os titulares divididos por igual entre os lobbies (diferença de no máximo 1, os
    -- maiores primeiro),
    -- na ordem: por PI, maior PI primeiro (quem nunca correu competitiva fica no fim); por
    -- inscrição, quem se inscreveu antes. Por PI usa todas as divisões criadas; por inscrição,
    -- só os lobbies necessários (um a cada 16), e os que sobram são cancelados abaixo.
    select count(*) into v_n from campeonato_inscricao where campeonato_id = c.id and not reserva;
    v_grupos := ceil(c.pilotos / 16.0)::integer;
    if c.separacao = 'inscricao' then
      v_grupos := greatest(1, least(v_grupos, ceil(v_n / 16.0)::integer));
    end if;
    update campeonato_inscricao ci set numero = o.grupo
    from (select ci2.piloto_id,
                 ntile(v_grupos) over (order by
                   case when c.separacao = 'pi' then (p.corridas_competitivas > 0) end desc,
                   case when c.separacao = 'pi' then p.pi end desc,
                   ci2.inscrito_em, ci2.piloto_id) as grupo
          from campeonato_inscricao ci2 join piloto p on p.id = ci2.piloto_id
          where ci2.campeonato_id = c.id and not ci2.reserva) o
    where ci.campeonato_id = c.id and ci.piloto_id = o.piloto_id;
  end if;

  update campeonato set inscricoes_fechadas_em = now() where id = c.id;

  -- Lobby sem nenhum piloto (ex.: 2 lobbies por inscrição e só 12 inscritos): cancelado.
  for v_lobby in
    select cl.lobby_id from campeonato_lobby cl join lobby l on l.id = cl.lobby_id
    where cl.campeonato_id = c.id and l.estado = 'agendado'
      and not exists (select 1 from campeonato_inscricao ci
                      where ci.campeonato_id = c.id and ci.numero = cl.numero and not ci.reserva)
  loop
    update lobby set estado = 'cancelado', cancelado_por = 'sistema', cancelado_em = now() where id = v_lobby;
  end loop;

  -- Cada titular no grid das etapas do lobby dele que ainda não começaram.
  for r in
    select ci.piloto_id, cl.lobby_id
    from campeonato_inscricao ci
    join campeonato_lobby cl on cl.campeonato_id = ci.campeonato_id and cl.numero = ci.numero
    join lobby l on l.id = cl.lobby_id
    where ci.campeonato_id = c.id and not ci.reserva
      and l.estado = 'agendado' and l.horario_largada > now()
    order by cl.etapa, ci.inscrito_em
  loop
    begin
      insert into inscricao (lobby_id, piloto_id, situacao, entrou_grid_em)
      values (r.lobby_id, r.piloto_id, 'grid', now())
      on conflict (lobby_id, piloto_id) do nothing;
    exception when others then
      null;  -- ex.: saiu do paddock depois de se inscrever; pode entrar pelo lobby depois
    end;
  end loop;

  insert into notificacao (usuario_id, tipo, paddock_id, texto)
  select ci.piloto_id, 'campeonato', c.paddock_id,
         case when ci.reserva
              then format('🏆 "%s": as inscrições fecharam e você ficou na reserva (as %s vagas já estavam ocupadas).', c.nome, c.pilotos)
              else format('🏆 "%s": inscrições fechadas. %sConfirme presença no dia de cada etapa.', c.nome,
                          coalesce('Você corre no ' || (case when c.separacao = 'pi' then 'lobby ' else '' end)
                                   || campeonato_nome_lobby(c.separacao, ci.numero) || '. ', ''))
         end
  from campeonato_inscricao ci
  where ci.campeonato_id = c.id;
end
$function$;

revoke execute on function campeonato_pilotos_teto(uuid) from public, anon;
grant execute on function campeonato_pilotos_teto(uuid) to authenticated;
revoke execute on function campeonato_chave_inicio(integer) from public, anon, authenticated;
