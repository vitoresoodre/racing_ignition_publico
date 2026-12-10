-- Racing Ignition — lobby salvo (modelo de lobby; 09/10, seção 37 da especificação)
--
-- Molde por usuário com a estrutura do lobby (tipo, nome, pista, categoria ou carro, BoP,
-- vagas, região, formato, onde e configurações). Não guarda data/horário nem código da sala.
-- "Salvar como modelo" e "Usar modelo" no Criar lobby; "Salvar este lobby" na página do lobby.
-- É a base do campeonato do paddock (seção 27.1a): cada etapa pode nascer de um lobby salvo.
--
-- - Liberação: modulo_lobby_salvo (0 só administrador, 1 todos).
-- - Cota por plano (só com modulo_planos = 1): Piloto 0, Plus 1, Elite 5, Líder 10.
-- - Teto fixo por piloto (lobby_salvo_teto), que vale sempre, mesmo com as cotas desligadas.
--   O administrador fica de fora dos dois.
-- - Plano mais baixo com moldes a mais: ficam guardados, mas só os mais antigos, até o
--   limite do plano, podem ser usados (pode_usar).

insert into parametros (chave, valor, descricao) values
  ('modulo_lobby_salvo',     0,  'Salvar lobby como modelo (seção 37): 0 só o administrador, 1 todos'),
  ('lobby_salvo_teto',       10, 'Máximo de lobbies salvos por piloto, com ou sem as cotas por plano'),
  ('lobby_salvo_max_piloto', 0,  'Lobbies salvos no plano Piloto'),
  ('lobby_salvo_max_plus',   1,  'Lobbies salvos no plano Plus'),
  ('lobby_salvo_max_elite',  5,  'Lobbies salvos no plano Elite'),
  ('lobby_salvo_max_lider',  10, 'Lobbies salvos no plano Líder do Paddock');

create table lobby_salvo (
  id            uuid primary key default gen_random_uuid(),
  piloto_id     uuid not null references piloto (id) on delete cascade,
  nome          text not null check (char_length(nome) between 3 and 40),   -- nome do modelo
  tipo          tipo_corrida not null,
  nome_lobby    text not null check (char_length(nome_lobby) between 3 and 60),
  pista         text not null check (pista <> ''),
  regiao        text,
  categoria     text,
  carro         text,
  bop           boolean not null,
  vagas         smallint not null check (vagas between 2 and 16),
  configuracoes jsonb not null default '{}',
  paddock_id    uuid references paddock (id) on delete set null,
  formato_time  text check (formato_time in ('escolha', 'aleatorio')),
  -- clock_timestamp: a ordem de criação decide quais podem ser usados.
  criado_em     timestamptz not null default clock_timestamp(),

  check (tipo = 'amistosa' or (bop and categoria is not null)),
  check (formato_time is null or tipo = 'amistosa')
);

create unique index lobby_salvo_nome on lobby_salvo (piloto_id, lower(nome));

alter table lobby_salvo enable row level security;
create policy leitura on lobby_salvo for select to authenticated
  using (piloto_id = (select auth.uid()) or eh_administrador());
grant select on lobby_salvo to authenticated;

-- Quantos lobbies salvos o piloto pode ter (null = sem limite: administrador).
create function limite_lobby_salvo(p_piloto uuid) returns integer
language sql stable security definer set search_path = public as $$
  select case
    when exists (select 1 from piloto where id = p_piloto and papel = 'administrador') then null
    else least(coalesce(cota_plano(p_piloto, 'lobby_salvo_max'), param('lobby_salvo_teto')),
               param('lobby_salvo_teto'))::integer
  end
$$;

-- Limite do usuário logado (para a tela).
create function meu_limite_lobby_salvo() returns integer
language sql stable security definer set search_path = public as $$
  select limite_lobby_salvo(auth.uid())
$$;

-- Confere tudo e grava o molde. As regras são as do criar_lobby, menos o horário.
create function lobby_salvo_gravar(
  p_piloto        uuid,
  p_nome          text,
  p_tipo          tipo_corrida,
  p_nome_lobby    text,
  p_pista         text,
  p_vagas         integer,
  p_categoria     text,
  p_carro         text,
  p_bop           boolean,
  p_regiao        text,
  p_configuracoes jsonb,
  p_paddock       uuid,
  p_formato_time  text
) returns uuid
language plpgsql security definer set search_path = public as $$
declare
  v_nome       text := btrim(coalesce(p_nome, ''));
  v_nome_lobby text := btrim(coalesce(p_nome_lobby, ''));
  v_pista      text := btrim(coalesce(p_pista, ''));
  v_categoria  text := nullif(btrim(coalesce(p_categoria, '')), '');
  v_formato    text := nullif(btrim(coalesce(p_formato_time, '')), '');
  v_limite     integer;
  v_tem        integer;
  v_cfg        jsonb;
  v_id         uuid;
begin
  if coalesce(param('modulo_lobby_salvo'), 0) < 1 and not eh_administrador() then
    raise exception 'Salvar lobby ainda não está liberado.';
  end if;

  if char_length(v_nome) not between 3 and 40 then
    raise exception 'O nome do modelo precisa ter de 3 a 40 caracteres.';
  end if;
  if char_length(v_nome_lobby) not between 3 and 60 then
    raise exception 'O nome do lobby precisa ter de 3 a 60 caracteres.';
  end if;
  if v_pista = '' then
    raise exception 'Informe a pista.';
  end if;
  if p_vagas is null or p_vagas not between 2 and 16 then
    raise exception 'Vagas: de 2 a 16.';
  end if;
  if p_tipo = 'competitiva' and (v_categoria is null or not coalesce(p_bop, true)) then
    raise exception 'Corrida competitiva exige uma categoria Gr. e BoP ligado.';
  end if;
  if v_formato is not null then
    if v_formato not in ('escolha', 'aleatorio') then
      raise exception 'Formato de corrida em time inválido.';
    end if;
    if p_tipo <> 'amistosa' then
      raise exception 'A corrida em time é só amistosa.';
    end if;
  end if;
  v_cfg := validar_configuracoes(p_tipo, p_configuracoes);

  -- Um de cada vez por piloto, para a contagem valer.
  perform 1 from piloto where id = p_piloto for update;
  v_limite := limite_lobby_salvo(p_piloto);
  select count(*) into v_tem from lobby_salvo where piloto_id = p_piloto;
  if v_limite is not null and v_limite <= 0 then
    raise exception 'Salvar lobby é do plano Piloto Plus em diante.';
  end if;
  if v_limite is not null and v_tem >= v_limite then
    if cota_plano(p_piloto, 'lobby_salvo_max') is null then
      raise exception 'Você já tem % lobbies salvos, o máximo. Exclua um para salvar outro.', v_tem;
    end if;
    raise exception 'Seu plano % guarda % %. Exclua um para salvar outro.',
      nome_plano(plano_vigente(p_piloto)), v_limite,
      case when v_limite = 1 then 'lobby salvo' else 'lobbies salvos' end;
  end if;

  begin
    insert into lobby_salvo (piloto_id, nome, tipo, nome_lobby, pista, regiao, categoria, carro, bop, vagas,
                             configuracoes, paddock_id, formato_time)
    values (p_piloto, v_nome, p_tipo, v_nome_lobby, v_pista, nullif(btrim(coalesce(p_regiao, '')), ''),
            v_categoria,
            case when p_tipo = 'amistosa' then nullif(btrim(coalesce(p_carro, '')), '') end,
            case when p_tipo = 'competitiva' then true else coalesce(p_bop, true) end,
            p_vagas, v_cfg,
            (select id from paddock where id = p_paddock), v_formato)
    returning id into v_id;
  exception when unique_violation then
    raise exception 'Você já tem um lobby salvo com esse nome.';
  end;
  return v_id;
end
$$;

-- "Salvar como modelo", no Criar lobby.
create function salvar_lobby(
  p_nome_modelo   text,
  p_nome          text,
  p_pista         text,
  p_tipo          tipo_corrida,
  p_vagas         integer,
  p_categoria     text    default null,
  p_carro         text    default null,
  p_bop           boolean default true,
  p_regiao        text    default null,
  p_configuracoes jsonb   default '{}',
  p_paddock       uuid    default null,
  p_formato_time  text    default null
) returns uuid
language plpgsql security definer set search_path = public as $$
begin
  return lobby_salvo_gravar(usuario_atual(), p_nome_modelo, p_tipo, p_nome, p_pista, p_vagas, p_categoria,
                            p_carro, p_bop, p_regiao, p_configuracoes, p_paddock, p_formato_time);
end
$$;

-- "Salvar este lobby": a partir de um lobby que existe ou já existiu. Só o host e, em lobby
-- do paddock, quem tem a permissão de gerenciar; o administrador sempre.
create function salvar_lobby_de(p_lobby uuid, p_nome_modelo text) returns uuid
language plpgsql security definer set search_path = public as $$
declare
  v_usuario uuid := usuario_atual();
  l         lobby;
begin
  select * into l from lobby where id = p_lobby;
  if not found then
    raise exception 'Lobby não encontrado.';
  end if;
  if not eh_administrador() then
    perform exigir_host(l, 'gerenciar_lobby');
  end if;
  return lobby_salvo_gravar(v_usuario, p_nome_modelo, l.tipo, l.nome, l.pista, l.vagas, l.categoria,
                            l.carro, l.bop, l.regiao, l.configuracoes, l.paddock_id, l.formato_time);
end
$$;

create function renomear_lobby_salvo(p_id uuid, p_nome text) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_usuario uuid := usuario_atual();
  v_nome    text := btrim(coalesce(p_nome, ''));
begin
  if char_length(v_nome) not between 3 and 40 then
    raise exception 'O nome do modelo precisa ter de 3 a 40 caracteres.';
  end if;
  begin
    update lobby_salvo set nome = v_nome
    where id = p_id and (piloto_id = v_usuario or eh_administrador());
  exception when unique_violation then
    raise exception 'Você já tem um lobby salvo com esse nome.';
  end;
  if not found then
    raise exception 'Lobby salvo não encontrado.';
  end if;
end
$$;

create function excluir_lobby_salvo(p_id uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_usuario uuid := usuario_atual();
begin
  delete from lobby_salvo where id = p_id and (piloto_id = v_usuario or eh_administrador());
  if not found then
    raise exception 'Lobby salvo não encontrado.';
  end if;
end
$$;

-- Meus lobbies salvos, do mais antigo ao mais novo. pode_usar: dentro do limite do plano.
create function meus_lobbies_salvos()
returns table (
  id uuid, nome text, tipo tipo_corrida, nome_lobby text, pista text, regiao text, categoria text,
  carro text, bop boolean, vagas smallint, configuracoes jsonb, paddock_id uuid, formato_time text,
  criado_em timestamptz, pode_usar boolean
)
language sql stable security definer set search_path = public as $$
  select s.id, s.nome, s.tipo, s.nome_lobby, s.pista, s.regiao, s.categoria, s.carro, s.bop, s.vagas,
         s.configuracoes, s.paddock_id, s.formato_time, s.criado_em,
         (eh_administrador() or coalesce(param('modulo_lobby_salvo'), 0) >= 1)
           and (lim.n is null or row_number() over (order by s.criado_em, s.id) <= lim.n)
  from lobby_salvo s
  cross join (select limite_lobby_salvo(auth.uid()) as n) lim
  where s.piloto_id = auth.uid()
  order by s.criado_em, s.id
$$;

revoke execute on function limite_lobby_salvo(uuid)  from public, anon, authenticated;
revoke execute on function meu_limite_lobby_salvo()  from public, anon;
grant  execute on function meu_limite_lobby_salvo()  to authenticated;
revoke execute on function lobby_salvo_gravar(uuid, text, tipo_corrida, text, text, integer, text, text, boolean, text, jsonb, uuid, text)
  from public, anon, authenticated;
revoke execute on function salvar_lobby(text, text, text, tipo_corrida, integer, text, text, boolean, text, jsonb, uuid, text)
  from public, anon;
grant  execute on function salvar_lobby(text, text, text, tipo_corrida, integer, text, text, boolean, text, jsonb, uuid, text)
  to authenticated;
revoke execute on function salvar_lobby_de(uuid, text)       from public, anon;
grant  execute on function salvar_lobby_de(uuid, text)       to authenticated;
revoke execute on function renomear_lobby_salvo(uuid, text)  from public, anon;
grant  execute on function renomear_lobby_salvo(uuid, text)  to authenticated;
revoke execute on function excluir_lobby_salvo(uuid)         from public, anon;
grant  execute on function excluir_lobby_salvo(uuid)         to authenticated;
revoke execute on function meus_lobbies_salvos()             from public, anon;
grant  execute on function meus_lobbies_salvos()             to authenticated;
