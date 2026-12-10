-- Racing Ignition — tipos de usuário por plano (seção 29 da especificação; seção 7 do progresso)
--
-- Planos: Piloto (grátis) · Piloto Plus · Piloto Elite · Líder do Paddock.
-- - O plano fica no piloto; por enquanto só o administrador muda (a cobrança vem depois).
-- - O plano Líder do Paddock É o papel de Líder (seção 18): `lider_paddock` acompanha o plano.
--   Os líderes de hoje viram plano Líder.
-- - As cotas por plano só valem com `modulo_planos` = 1 (hoje 0, até a cobrança começar).
--   Cota sem parâmetro = sem limite. O administrador fica de fora.
--   * Criar lobby público por dia (meia-noite de Brasília): amistosa e competitiva.
--     Lobby do paddock não conta. Lobby cancelado conta (criar e cancelar não devolve a vaga).
--   * Contestar resultado por semana (segunda a domingo): a "corrigida" não conta.

create type plano_piloto as enum ('piloto', 'plus', 'elite', 'lider');

alter table piloto
  add column plano     plano_piloto not null default 'piloto',
  add column plano_ate timestamptz;   -- vencimento (cobrança); null = sem vencimento

update piloto set plano = 'lider' where lider_paddock;

insert into parametros (chave, valor, descricao) values
  ('modulo_planos',                0, 'Cotas por plano valendo (0 = não, até a cobrança começar; 1 = sim)'),
  ('lobby_amistosa_dia_piloto',    1, 'Amistosas públicas que o plano Piloto cria por dia'),
  ('lobby_amistosa_dia_plus',      3, 'Amistosas públicas que o plano Plus cria por dia'),
  ('lobby_competitiva_dia_piloto', 0, 'Competitivas públicas que o plano Piloto cria por dia'),
  ('lobby_competitiva_dia_plus',   1, 'Competitivas públicas que o plano Plus cria por dia'),
  ('contestacao_cota_semana_piloto', 0, 'Contestações de resultado por semana no plano Piloto'),
  ('contestacao_cota_semana_plus',   1, 'Contestações de resultado por semana no plano Plus'),
  ('contestacao_cota_semana_elite',  3, 'Contestações de resultado por semana no plano Elite'),
  ('contestacao_cota_semana_lider',  9, 'Contestações de resultado por semana no plano Líder do Paddock');

-- Plano e papel de Líder andam juntos (vale também para quem muda só `lider_paddock`,
-- como a exclusão de conta).
create function sincronizar_plano_lider() returns trigger
language plpgsql set search_path = public as $$
begin
  if new.plano is distinct from old.plano then
    new.lider_paddock := new.plano = 'lider';
  elsif new.lider_paddock is distinct from old.lider_paddock then
    new.plano := case when new.lider_paddock then 'lider'::plano_piloto
                      when old.plano = 'lider' then 'piloto'::plano_piloto
                      else old.plano end;
  end if;
  return new;
end
$$;

create trigger sincronizar_plano_lider
  before update of plano, lider_paddock on piloto
  for each row execute function sincronizar_plano_lider();

-- Nome do plano para as mensagens.
create function nome_plano(p plano_piloto) returns text
language sql immutable set search_path = public as $$
  select case p when 'piloto' then 'Piloto' when 'plus' then 'Piloto Plus'
                when 'elite' then 'Piloto Elite' else 'Líder do Paddock' end;
$$;

-- Plano que vale agora (vencido volta para Piloto).
create function plano_vigente(p_piloto uuid) returns plano_piloto
language sql stable security definer set search_path = public as $$
  select case when plano_ate is not null and plano_ate < now() then 'piloto'::plano_piloto else plano end
  from piloto where id = p_piloto;
$$;

-- Cota do plano para um item (null = sem limite, ou cotas desligadas, ou administrador).
create function cota_plano(p_piloto uuid, p_item text) returns numeric
language sql stable security definer set search_path = public as $$
  select case
    when coalesce(param('modulo_planos'), 0) < 1 then null
    when exists (select 1 from piloto where id = p_piloto and papel = 'administrador') then null
    else param(p_item || '_' || plano_vigente(p_piloto)::text)
  end;
$$;

-- Admin escolhe o plano. Sair do plano Líder suspende os paddocks ativos dele
-- (como tirar o papel); voltar não reativa (o administrador reativa na tela Paddocks).
create function definir_plano(p_piloto uuid, p_plano plano_piloto, p_ate timestamptz default null) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_antes plano_piloto;
  v_id    uuid;
begin
  if not eh_administrador() then
    raise exception 'Só o administrador muda o plano.';
  end if;
  select plano into v_antes from piloto where id = p_piloto for update;
  if not found then
    raise exception 'Piloto não encontrado.';
  end if;
  update piloto set plano = p_plano, plano_ate = p_ate where id = p_piloto;
  if v_antes = 'lider' and p_plano <> 'lider' then
    for v_id in select id from paddock where lider_id = p_piloto and estado = 'ativo' loop
      perform suspender_paddock(v_id, 'Plano Líder do Paddock encerrado');
    end loop;
  end if;
end
$$;

-- O botão antigo "Tornar Líder do paddock" passa a dar ou tirar o plano.
create or replace function definir_lider_paddock(p_piloto uuid, p_lider boolean) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not eh_administrador() then
    raise exception 'Só o administrador concede o papel de Líder do paddock.';
  end if;
  perform definir_plano(p_piloto,
    case when p_lider then 'lider'::plano_piloto
         when (select plano from piloto where id = p_piloto) = 'lider' then 'piloto'::plano_piloto
         else (select plano from piloto where id = p_piloto) end);
end
$$;

-- Cota de criação de lobby público por dia.
create function exigir_cota_lobby() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  v_cota  numeric;
  v_feitos integer;
  v_hoje  timestamptz := date_trunc('day', now() at time zone 'America/Sao_Paulo') at time zone 'America/Sao_Paulo';
begin
  if new.paddock_id is not null then
    return new;
  end if;
  v_cota := cota_plano(new.host_id, 'lobby_' || new.tipo::text || '_dia');
  if v_cota is null then
    return new;
  end if;
  if v_cota <= 0 then
    raise exception 'Criar % é do plano Piloto Plus em diante.',
      case when new.tipo = 'competitiva' then 'competitiva' else 'amistosa' end;
  end if;
  select count(*) into v_feitos from lobby
  where host_id = new.host_id and tipo = new.tipo and paddock_id is null and criado_em >= v_hoje;
  if v_feitos >= v_cota then
    raise exception 'Seu plano % cria % % por dia. Amanhã libera de novo.',
      nome_plano(plano_vigente(new.host_id)), v_cota::integer,
      case when new.tipo = 'competitiva' then (case when v_cota = 1 then 'competitiva' else 'competitivas' end)
           else (case when v_cota = 1 then 'amistosa' else 'amistosas' end) end;
  end if;
  return new;
end
$$;

create trigger exigir_cota_lobby
  before insert on lobby
  for each row execute function exigir_cota_lobby();

-- Cota semanal de contestação do resultado (a "corrigida" não gasta).
create function exigir_cota_contestacao() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  v_cota   numeric := cota_plano(new.piloto_id, 'contestacao_cota_semana');
  v_feitas integer;
  v_semana timestamptz := date_trunc('week', now() at time zone 'America/Sao_Paulo') at time zone 'America/Sao_Paulo';
begin
  if v_cota is null then
    return new;
  end if;
  if v_cota <= 0 then
    raise exception 'Contestar resultado é do plano Piloto Plus em diante.';
  end if;
  select count(*) into v_feitas from contestacao
  where piloto_id = new.piloto_id and criada_em >= v_semana and estado <> 'corrigida';
  if v_feitas >= v_cota then
    raise exception 'Seu plano % contesta % % por semana. Na segunda-feira libera de novo.',
      nome_plano(plano_vigente(new.piloto_id)), v_cota::integer,
      case when v_cota = 1 then 'resultado' else 'resultados' end;
  end if;
  return new;
end
$$;

create trigger exigir_cota_contestacao
  before insert on contestacao
  for each row execute function exigir_cota_contestacao();

-- Tela Usuários: o plano entra na lista (o tipo de retorno muda: recriar).
drop function admin_buscar_usuarios(text, text, integer);
create function admin_buscar_usuarios(p_filtro text default 'todos', p_busca text default null,
                                      p_limite integer default 50)
returns table (
  id uuid, psn_id text, email text, papel papel_usuario, pi numeric, status_pi status_pi,
  corridas_competitivas integer, criado_em timestamptz, email_confirmado boolean, ultimo_acesso timestamptz,
  lider_paddock boolean, plano plano_piloto, plano_ate timestamptz
)
language plpgsql stable security definer set search_path = public as $$
declare
  -- _ e % são comuns no ID da PSN: valem como letras, não como curinga.
  v_busca text := replace(replace(nullif(btrim(coalesce(p_busca, '')), ''), '%', '\%'), '_', '\_');
begin
  if not eh_administrador() then
    raise exception 'Só administradores podem ver os usuários.';
  end if;
  return query
  select p.id, p.psn_id, u.email::text, p.papel, p.pi, p.status_pi, p.corridas_competitivas,
         p.criado_em, u.email_confirmed_at is not null, u.last_sign_in_at, p.lider_paddock, p.plano, p.plano_ate
  from piloto p
  join auth.users u on u.id = p.id
  where case coalesce(p_filtro, 'todos')
          when 'email_pendente'  then u.email_confirmed_at is null
          when 'comissarios'     then p.papel = 'supervisor'
          when 'administradores' then p.papel = 'administrador'
          when 'lideres'         then p.lider_paddock
          when 'planos'          then p.plano <> 'piloto'
          when 'nunca_entraram'  then u.last_sign_in_at is null
          when 'novos'           then p.criado_em >= now() - interval '7 days'
          else true
        end
    and (v_busca is null
         or p.psn_id ilike '%' || v_busca || '%'
         or u.email ilike '%' || v_busca || '%')
  order by p.criado_em desc
  limit least(greatest(coalesce(p_limite, 50), 1), 200);
end
$$;

drop function admin_resumo_usuarios();
create function admin_resumo_usuarios()
returns table (todos bigint, email_pendente bigint, comissarios bigint, administradores bigint,
               lideres bigint, planos bigint, nunca_entraram bigint, novos bigint)
language plpgsql stable security definer set search_path = public as $$
begin
  if not eh_administrador() then
    raise exception 'Só administradores podem ver os usuários.';
  end if;
  return query
  select count(*),
         count(*) filter (where u.email_confirmed_at is null),
         count(*) filter (where p.papel = 'supervisor'),
         count(*) filter (where p.papel = 'administrador'),
         count(*) filter (where p.lider_paddock),
         count(*) filter (where p.plano <> 'piloto'),
         count(*) filter (where u.last_sign_in_at is null),
         count(*) filter (where p.criado_em >= now() - interval '7 days')
  from piloto p
  join auth.users u on u.id = p.id;
end
$$;

revoke execute on function sincronizar_plano_lider()                           from public, anon, authenticated;
revoke execute on function nome_plano(plano_piloto)                            from public, anon, authenticated;
revoke execute on function plano_vigente(uuid)                                 from public, anon, authenticated;
revoke execute on function cota_plano(uuid, text)                              from public, anon, authenticated;
revoke execute on function definir_plano(uuid, plano_piloto, timestamptz)      from public, anon;
grant  execute on function definir_plano(uuid, plano_piloto, timestamptz)      to authenticated;
revoke execute on function exigir_cota_lobby()                                 from public, anon, authenticated;
revoke execute on function exigir_cota_contestacao()                           from public, anon, authenticated;
revoke execute on function admin_buscar_usuarios(text, text, integer)          from public, anon;
grant  execute on function admin_buscar_usuarios(text, text, integer)          to authenticated;
revoke execute on function admin_resumo_usuarios()                             from public, anon;
grant  execute on function admin_resumo_usuarios()                             to authenticated;
