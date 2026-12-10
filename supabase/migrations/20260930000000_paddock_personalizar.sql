-- Racing Ignition — Redesenho da tela do paddock (especificação, seção 18.14)
--
-- 1. Visual do paddock: banner (imagem ou fundo pronto, com escurecimento),
--    cor da página (estampa, até 2 cores, intensidade) e até 3 links.
-- 2. Moderadores com permissões individuais (7 marcações por moderador),
--    conferidas aqui nas funções, não só escondidas na tela.
--
-- O administrador da plataforma continua podendo tudo (regra universal).

-- ---------------------------------------------------------------------------
-- Parâmetros
-- ---------------------------------------------------------------------------

insert into parametros (chave, valor, descricao) values
  ('paddock_links_max', 3, 'Links no cabeçalho do paddock'),
  ('paddock_cores_max', 2, 'Cores do fundo da página do paddock');

-- ---------------------------------------------------------------------------
-- Visual do paddock
-- ---------------------------------------------------------------------------

alter table paddock
  add column banner_caminho   text,
  add column banner_fundo     text     not null default 'ignicao'
    check (banner_fundo in ('asfalto', 'bandeira', 'ignicao', 'noite', 'zebra')),
  add column banner_escurecer smallint not null default 55 check (banner_escurecer between 0 and 90),
  add column estampa          text     not null default 'liso'
    check (estampa in ('liso', 'gradiente', 'listrado', 'fitas', 'bandeirinhas', 'zebra', 'quadriculado', 'velocidade')),
  add column cores            text[]   not null default '{laranja}'
    check (cores <@ array['vermelho', 'laranja', 'amarelo', 'verde', 'azul', 'roxo', 'branco', 'grafite']
           and cardinality(cores) <= 8),
  add column intensidade      smallint not null default 20 check (intensidade between 8 and 45),
  add column links            jsonb    not null default '[]' check (jsonb_typeof(links) = 'array');

-- ---------------------------------------------------------------------------
-- Permissões por moderador
-- ---------------------------------------------------------------------------

-- As 7 permissões (seção 18.14). Quem vira moderador começa com todas.
create function permissoes_paddock_todas() returns text[]
language sql immutable set search_path = public as $$
  select array['criar_lobby', 'gerenciar_lobby', 'sala', 'convidar', 'pedidos', 'remover', 'recado']
$$;

alter table paddock_membro add column permissoes text[] not null default '{}';
update paddock_membro set permissoes = permissoes_paddock_todas() where papel = 'moderador';
alter table paddock_membro
  add constraint paddock_membro_permissoes_validas
    check (permissoes <@ array['criar_lobby', 'gerenciar_lobby', 'sala', 'convidar', 'pedidos', 'remover', 'recado']),
  add constraint paddock_membro_permissoes_so_moderador
    check (papel = 'moderador' or permissoes = '{}');

-- O usuário logado pode fazer isso no paddock? Líder e administrador: tudo;
-- moderador: só o que estiver marcado.
create function pode_no_paddock(p_paddock uuid, p_permissao text) returns boolean
language sql stable security definer set search_path = public as $$
  select eh_administrador() or exists (
    select 1 from paddock_membro
    where paddock_id = p_paddock and piloto_id = auth.uid()
      and (papel = 'lider' or (papel = 'moderador' and p_permissao = any (permissoes))))
$$;

-- Permissões do usuário logado no paddock (para a tela).
create function permissoes_no_paddock(p_paddock uuid) returns text[]
language sql stable security definer set search_path = public as $$
  select case
    when eh_administrador() then permissoes_paddock_todas()
    else coalesce((select case when papel = 'lider' then permissoes_paddock_todas() else permissoes end
                   from paddock_membro where paddock_id = p_paddock and piloto_id = auth.uid()), '{}')
  end
$$;

create function exigir_permissao_paddock(p_paddock uuid, p_permissao text) returns void
language plpgsql stable security definer set search_path = public as $$
begin
  if not pode_no_paddock(p_paddock, p_permissao) then
    raise exception 'Só o líder e os moderadores com essa permissão podem fazer isso.';
  end if;
end
$$;

-- ---------------------------------------------------------------------------
-- Lobbies do paddock: cada ação confere a permissão do moderador
-- ---------------------------------------------------------------------------

-- Host, ou (em lobby do paddock) quem tem a permissão. O administrador pode tudo.
-- Substitui a versão de um argumento, que liberava qualquer moderador.
drop function exigir_host(lobby);
create function exigir_host(l lobby, p_permissao text) returns void
language plpgsql stable set search_path = public as $$
begin
  if l.host_id is distinct from usuario_atual()
     and not (l.paddock_id is not null and pode_no_paddock(l.paddock_id, p_permissao)) then
    raise exception 'Só o host pode fazer isso.';
  end if;
end
$$;

-- Código da sala: host, grid e, em lobby de paddock, quem tem a permissão "sala".
drop policy leitura_host_e_grid on lobby_codigo;
create policy leitura_host_e_grid on lobby_codigo
  for select to authenticated using (
    exists (select 1 from lobby l
            where l.id = lobby_codigo.lobby_id
              and (l.host_id = (select auth.uid())
                   or (l.paddock_id is not null and pode_no_paddock(l.paddock_id, 'sala'))))
    or exists (select 1 from inscricao i
               where i.lobby_id = lobby_codigo.lobby_id
                 and i.piloto_id = (select auth.uid())
                 and i.situacao = 'grid')
  );

-- Igual à versão de 20260926010000, com a permissão "sala".
create or replace function definir_codigo_sala(p_lobby uuid, p_codigo text) returns void
language plpgsql security definer set search_path = public as $$
declare
  l        lobby := travar_lobby_aberto(p_lobby);
  v_codigo text  := nullif(trim(p_codigo), '');
  v_antigo text;
begin
  perform exigir_host(l, 'sala');
  if v_codigo is null then
    raise exception 'Informe o código da sala.';
  end if;

  select codigo into v_antigo from lobby_codigo where lobby_id = p_lobby;

  insert into lobby_codigo (lobby_id, codigo) values (p_lobby, v_codigo)
  on conflict (lobby_id) do update set codigo = excluded.codigo, atualizado_em = now();

  if v_antigo is distinct from v_codigo then
    perform notificar_lobby(p_lobby, array['grid']::situacao_inscricao[], 'codigo_sala',
      format('O código da sala de "%s" está disponível.', l.nome), l.host_id);
  end if;
end
$$;

-- Igual à versão de 20260929000000, com a permissão "sala".
create or replace function confirmar_presenca(p_lobby uuid, p_piloto uuid default null) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_usuario uuid  := usuario_atual();
  l         lobby := travar_lobby_aberto(p_lobby);
  v_piloto  uuid  := coalesce(p_piloto, v_usuario);
begin
  if v_piloto <> v_usuario and l.host_id <> v_usuario
     and not (l.paddock_id is not null and pode_no_paddock(l.paddock_id, 'sala')) then
    raise exception 'Só o host pode confirmar a presença de outro piloto.';
  end if;
  if now() < l.horario_largada - param('confirmacao_min_antes') * interval '1 minute' then
    raise exception 'A confirmação abre % min antes do início do lobby.', param('confirmacao_min_antes');
  end if;

  update inscricao set
    presenca_confirmada_em = now(),
    confirmado_por = (case when v_piloto = v_usuario then 'piloto' else 'host' end)::origem_confirmacao
  where lobby_id = p_lobby and piloto_id = v_piloto and situacao = 'grid';

  if not found then
    raise exception 'Este piloto não está no grid.';
  end if;
end
$$;

-- Adiar, cancelar, encerrar e mudar as regras: permissão "gerenciar_lobby"
-- ("Cancelar e adiar lobbies do paddock"). Corpos iguais às versões anteriores.
create or replace function adiar_lobby(p_lobby uuid, p_novo_horario timestamptz) returns void
language plpgsql security definer set search_path = public as $$
declare
  l lobby := travar_lobby_aberto(p_lobby);
begin
  perform exigir_host(l, 'gerenciar_lobby');
  if p_novo_horario <= l.horario_largada then
    raise exception 'O novo horário precisa ser depois do atual.';
  end if;

  update lobby set
    horario_largada      = p_novo_horario,
    aviso_confirmacao_em = null,
    remocao_feita_em     = null
  where id = p_lobby;

  update inscricao set presenca_confirmada_em = null, confirmado_por = null
  where lobby_id = p_lobby and situacao = 'grid';

  perform notificar_lobby(p_lobby, array['grid', 'fila']::situacao_inscricao[], 'lobby_adiado',
    format('"%s" foi adiado. Confira o novo horário.', l.nome), usuario_atual());
end
$$;

create or replace function cancelar_lobby(p_lobby uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  l lobby := travar_lobby_aberto(p_lobby);
begin
  perform exigir_host(l, 'gerenciar_lobby');

  update lobby set estado = 'cancelado', cancelado_por = 'host', cancelado_em = now()
  where id = p_lobby;

  perform notificar_lobby(p_lobby, array['grid', 'fila']::situacao_inscricao[], 'lobby_cancelado',
    case when l.host_id = usuario_atual()
      then format('"%s" foi cancelado pelo host.', l.nome)
      else format('"%s" foi cancelado pela organização do paddock.', l.nome) end,
    usuario_atual());
end
$$;

create or replace function editar_regras_host(p_lobby uuid, p_regras jsonb) returns void
language plpgsql security definer set search_path = public as $$
declare
  l     lobby := travar_lobby_aberto(p_lobby);
  v_cfg jsonb;
begin
  perform exigir_host(l, 'gerenciar_lobby');
  if now() >= l.horario_largada - param('confirmacao_min_antes') * interval '1 minute' then
    raise exception 'As regras só podem ser alteradas até % min antes do início do lobby.', param('confirmacao_min_antes');
  end if;

  v_cfg := validar_configuracoes(l.tipo,
    (l.configuracoes - 'regras_host') || jsonb_build_object('regras_host', coalesce(p_regras, '[]'::jsonb)));
  if v_cfg -> 'regras_host' is not distinct from l.configuracoes -> 'regras_host' then
    return;  -- nada mudou: sem aviso
  end if;

  update lobby set configuracoes = v_cfg where id = p_lobby;

  perform notificar_lobby(p_lobby, array['grid', 'fila']::situacao_inscricao[], 'regras_alteradas',
    format('As regras de "%s" mudaram. Confira antes da corrida.', l.nome), usuario_atual());
end
$$;

create or replace function encerrar_lobby(p_lobby uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  l lobby;
begin
  select * into l from lobby where id = p_lobby for update;
  if not found then
    raise exception 'Lobby não encontrado.';
  end if;
  perform exigir_host(l, 'gerenciar_lobby');
  if param('modulo_pi') <> 0 then
    raise exception 'Com o PI ligado, o lobby termina com a publicação do resultado.';
  end if;
  if l.estado <> 'agendado' or l.encerrado_em is not null then
    raise exception 'Este lobby já foi encerrado.';
  end if;
  if now() < l.horario_largada then
    raise exception 'O lobby só pode ser encerrado depois do início. Antes disso, cancele.';
  end if;
  update lobby set encerrado_em = now() where id = p_lobby;
end
$$;

-- Criar lobby do paddock: permissão "criar_lobby". Resto igual a 20260929000000.
create or replace function criar_lobby(
  p_nome            text,
  p_pista           text,
  p_tipo            tipo_corrida,
  p_vagas           integer,
  p_horario_largada timestamptz,
  p_categoria       text    default null,
  p_carro           text    default null,
  p_bop             boolean default true,
  p_regiao          text    default null,
  p_configuracoes   jsonb   default '{}',
  p_codigo_sala     text    default null,
  p_paddock         uuid    default null
) returns uuid
language plpgsql security definer set search_path = public as $$
declare
  v_usuario uuid := usuario_atual();
  v_lobby   uuid;
  v_cfg     jsonb;
  p         paddock;
begin
  if p_horario_largada <= now() then
    raise exception 'O início do lobby precisa ser no futuro.';
  end if;
  if p_tipo = 'competitiva' and (nullif(trim(p_categoria), '') is null or not p_bop) then
    raise exception 'Corrida competitiva exige uma categoria Gr. e BoP ligado.';
  end if;
  if p_paddock is not null then
    perform exigir_modulo_paddock();
    p := travar_paddock_ativo(p_paddock);
    if not pode_no_paddock(p_paddock, 'criar_lobby') then
      raise exception 'Só o líder e os moderadores com permissão criam lobbies do paddock.';
    end if;
  end if;
  v_cfg := validar_configuracoes(p_tipo, p_configuracoes);

  insert into lobby (host_id, nome, pista, regiao, tipo, categoria, carro, bop, vagas,
                     configuracoes, horario_largada, horario_original, paddock_id)
  values (v_usuario, trim(p_nome), trim(p_pista), p_regiao, p_tipo,
          nullif(trim(p_categoria), ''),
          case when p_tipo = 'amistosa' then nullif(trim(p_carro), '') end,
          p_bop, p_vagas, v_cfg,
          p_horario_largada, p_horario_largada, p_paddock)
  returning id into v_lobby;

  if nullif(trim(p_codigo_sala), '') is not null then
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
$$;

-- ---------------------------------------------------------------------------
-- Membros: convites, pedidos, remoção e recado conferem a permissão
-- ---------------------------------------------------------------------------

-- Pedido de entrada novo: avisa o líder e os moderadores com a permissão "pedidos".
-- (Só pedir_entrada_paddock usa esta função.)
create or replace function notificar_gestores(p_paddock uuid, p_tipo text, p_texto text) returns void
language sql security definer set search_path = public as $$
  insert into notificacao (usuario_id, tipo, paddock_id, texto)
  select m.piloto_id, p_tipo, p_paddock, p_texto
  from paddock_membro m
  where m.paddock_id = p_paddock
    and (m.papel = 'lider' or (m.papel = 'moderador' and 'pedidos' = any (m.permissoes)))
$$;

create or replace function convidar_paddock(p_paddock uuid, p_psn text) returns void
language plpgsql security definer set search_path = public as $$
declare
  p        paddock := travar_paddock_ativo(p_paddock);
  v_piloto uuid;
  v_psn    text;
  v_de     text;
begin
  perform exigir_permissao_paddock(p_paddock, 'convidar');
  select id, psn_id into v_piloto, v_psn from piloto where lower(psn_id) = lower(btrim(coalesce(p_psn, '')));
  if not found then
    raise exception 'Piloto não cadastrado: ele precisa criar a conta primeiro.';
  end if;
  if exists (select 1 from paddock_membro where paddock_id = p_paddock and piloto_id = v_piloto) then
    raise exception '% já é membro do paddock.', v_psn;
  end if;
  if not ve_modulo_paddock_de(v_piloto) and param('modulo_paddock') < 1 then
    raise exception 'O Paddock ainda está em teste: só o administrador vê.';
  end if;

  update paddock_convite set estado = 'vencido'
  where paddock_id = p_paddock and piloto_id = v_piloto and estado = 'pendente' and vence_em <= now();
  if exists (select 1 from paddock_convite where paddock_id = p_paddock and piloto_id = v_piloto and estado = 'pendente') then
    raise exception '% já tem um convite pendente.', v_psn;
  end if;

  insert into paddock_convite (paddock_id, piloto_id, convidado_por, vence_em)
  values (p_paddock, v_piloto, usuario_atual(), now() + param('paddock_convite_dias') * interval '1 day');

  select psn_id into v_de from piloto where id = usuario_atual();
  perform notificar_paddock(v_piloto, 'paddock_convite', p_paddock,
    format('%s convidou você para o paddock %s (%s).', v_de, p.nome, p.sigla));
end
$$;

create or replace function cancelar_convite_paddock(p_convite uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  c paddock_convite;
begin
  select * into c from paddock_convite where id = p_convite for update;
  if not found or c.estado <> 'pendente' then
    raise exception 'Convite não encontrado.';
  end if;
  perform exigir_permissao_paddock(c.paddock_id, 'convidar');
  update paddock_convite set estado = 'cancelado', respondido_em = now() where id = p_convite;
end
$$;

create or replace function responder_pedido_paddock(p_pedido uuid, p_aprovar boolean) returns void
language plpgsql security definer set search_path = public as $$
declare
  r paddock_pedido;
  p paddock;
begin
  select * into r from paddock_pedido where id = p_pedido for update;
  if not found or r.estado <> 'pendente' then
    raise exception 'Pedido não encontrado.';
  end if;
  p := travar_paddock_ativo(r.paddock_id);
  perform exigir_permissao_paddock(r.paddock_id, 'pedidos');

  if p_aprovar then
    perform exigir_vaga_paddock(r.paddock_id);
    perform paddock_incluir_membro(r.paddock_id, r.piloto_id);
    update paddock_pedido set respondido_por = usuario_atual() where id = p_pedido;
    perform notificar_paddock(r.piloto_id, 'paddock_pedido_aprovado', r.paddock_id,
      format('Seu pedido foi aprovado: você agora é membro do paddock %s.', p.nome));
  else
    update paddock_pedido set estado = 'recusado', respondido_por = usuario_atual(), respondido_em = now()
    where id = p_pedido;
    perform notificar_paddock(r.piloto_id, 'paddock_pedido_recusado', r.paddock_id,
      format('Seu pedido para entrar no paddock %s não foi aceito desta vez.', p.nome));
  end if;
end
$$;

create or replace function remover_membro_paddock(p_paddock uuid, p_piloto uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  p       paddock := travar_paddock_ativo(p_paddock);
  v_alvo  papel_paddock;
  v_eu    papel_paddock := papel_no_paddock(p_paddock);
begin
  perform exigir_permissao_paddock(p_paddock, 'remover');
  select papel into v_alvo from paddock_membro where paddock_id = p_paddock and piloto_id = p_piloto;
  if not found then
    raise exception 'Este piloto não é membro do paddock.';
  end if;
  if v_alvo = 'lider' then
    raise exception 'O líder não pode ser removido do próprio paddock.';
  end if;
  if v_alvo = 'moderador' and not eh_administrador() and v_eu is distinct from 'lider' then
    raise exception 'Só o líder remove moderadores.';
  end if;

  perform paddock_tirar_dos_lobbies(p_paddock, p_piloto, false);
  delete from paddock_membro where paddock_id = p_paddock and piloto_id = p_piloto;
  insert into paddock_removido (paddock_id, piloto_id, removido_por) values (p_paddock, p_piloto, usuario_atual())
  on conflict (paddock_id, piloto_id) do update set removido_por = excluded.removido_por, removido_em = now();
  update paddock_pedido set estado = 'cancelado', respondido_em = now()
  where paddock_id = p_paddock and piloto_id = p_piloto and estado = 'pendente';
  perform notificar_paddock(p_piloto, 'paddock_removido', p_paddock,
    format('Você não faz mais parte do paddock %s.', p.nome));
end
$$;

create or replace function publicar_recado_paddock(p_paddock uuid, p_texto text) returns void
language plpgsql security definer set search_path = public as $$
declare
  p       paddock := travar_paddock_ativo(p_paddock);
  v_texto text := nullif(btrim(coalesce(p_texto, '')), '');
begin
  perform exigir_permissao_paddock(p_paddock, 'recado');
  if v_texto is null then
    delete from paddock_recado where paddock_id = p_paddock;
    return;
  end if;
  if char_length(v_texto) > param('paddock_texto_max') then
    raise exception 'O recado pode ter no máximo % caracteres.', param('paddock_texto_max');
  end if;
  insert into paddock_recado (paddock_id, texto, publicado_por) values (p_paddock, v_texto, usuario_atual())
  on conflict (paddock_id) do update set texto = excluded.texto, publicado_por = excluded.publicado_por,
                                         publicado_em = now();
  perform notificar_membros(p_paddock, 'paddock_recado', format('🔒 %s: recado novo do paddock.', p.sigla),
    usuario_atual(), true);
end
$$;

-- Promover dá todas as permissões; rebaixar tira todas. Resto igual a 20260929000000.
create or replace function definir_moderador_paddock(p_paddock uuid, p_piloto uuid, p_moderador boolean) returns void
language plpgsql security definer set search_path = public as $$
declare
  p      paddock := travar_paddock_ativo(p_paddock);
  v_alvo papel_paddock;
begin
  perform exigir_lider_paddock(p);
  select papel into v_alvo from paddock_membro where paddock_id = p_paddock and piloto_id = p_piloto for update;
  if not found then
    raise exception 'Este piloto não é membro do paddock.';
  end if;
  if v_alvo = 'lider' then
    raise exception 'O líder já tem todos os poderes do moderador.';
  end if;
  if p_moderador = (v_alvo = 'moderador') then
    return;
  end if;
  if p_moderador and not eh_administrador()
     and (select count(*) from paddock_membro where paddock_id = p_paddock and papel = 'moderador')
         >= param('paddock_moderadores_max') then
    raise exception 'O paddock já tem o máximo de % moderadores.', param('paddock_moderadores_max');
  end if;

  update paddock_membro set
    papel      = (case when p_moderador then 'moderador' else 'membro' end)::papel_paddock,
    permissoes = case when p_moderador then permissoes_paddock_todas() else '{}' end
  where paddock_id = p_paddock and piloto_id = p_piloto;
  perform notificar_paddock(p_piloto, 'paddock_moderador', p_paddock,
    case when p_moderador
      then format('Você agora é moderador do paddock %s.', p.nome)
      else format('Você deixou de ser moderador do paddock %s.', p.nome) end);
end
$$;

-- Só o líder marca as permissões de cada moderador (sem aviso ao moderador).
create function definir_permissoes_moderador(p_paddock uuid, p_piloto uuid, p_permissoes text[]) returns void
language plpgsql security definer set search_path = public as $$
declare
  p       paddock := travar_paddock_ativo(p_paddock);
  v_perms text[]  := coalesce(p_permissoes, '{}');
begin
  perform exigir_lider_paddock(p);
  if not v_perms <@ permissoes_paddock_todas() then
    raise exception 'Permissão desconhecida.';
  end if;
  update paddock_membro
  set permissoes = array(select x from unnest(permissoes_paddock_todas()) x where x = any (v_perms))
  where paddock_id = p_paddock and piloto_id = p_piloto and papel = 'moderador';
  if not found then
    raise exception 'Este piloto não é moderador do paddock.';
  end if;
end
$$;

-- ---------------------------------------------------------------------------
-- Personalizar (só o líder): textos, entrada, banner, cor da página e links
-- ---------------------------------------------------------------------------

-- Links do cabeçalho: até paddock_links_max, cada um com nome (até 30, opcional)
-- e endereço https:// completo (até 300). Devolve a lista limpa.
create function validar_links_paddock(p_links jsonb) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_item  jsonb;
  v_nome  text;
  v_url   text;
  v_saida jsonb := '[]';
begin
  if p_links is null then
    return v_saida;
  end if;
  if jsonb_typeof(p_links) <> 'array' then
    raise exception 'Links inválidos.';
  end if;
  if jsonb_array_length(p_links) > param('paddock_links_max') then
    raise exception 'O paddock pode ter no máximo % links.', param('paddock_links_max');
  end if;
  for v_item in select * from jsonb_array_elements(p_links) loop
    if jsonb_typeof(v_item) <> 'object' then
      raise exception 'Links inválidos.';
    end if;
    v_nome := normalizar_texto(v_item ->> 'nome');
    v_url  := btrim(coalesce(v_item ->> 'url', ''));
    if char_length(v_nome) > 30 then
      raise exception 'O nome do link pode ter no máximo 30 caracteres.';
    end if;
    if v_url !~ '^https://[^\s/]+\.[^\s]+$' or char_length(v_url) > 300 then
      raise exception 'Link incompleto: o endereço precisa começar com https:// e estar inteiro.';
    end if;
    v_saida := v_saida || jsonb_build_array(jsonb_build_object('nome', v_nome, 'url', v_url));
  end loop;
  return v_saida;
end
$$;

-- Salva tudo da tela Personalizar numa vez. Nome, sigla, descrição, entrada e
-- requisitos seguem as regras de editar_paddock (chamada aqui dentro).
create function personalizar_paddock(
  p_paddock          uuid,
  p_nome             text,
  p_sigla            text,
  p_descricao        text,
  p_modo_entrada     modo_entrada,
  p_requisitos       text,
  p_banner_fundo     text,
  p_banner_escurecer integer,
  p_estampa          text,
  p_cores            text[],
  p_intensidade      integer,
  p_links            jsonb
) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_cores text[] := coalesce(p_cores, '{}');
begin
  perform editar_paddock(p_paddock, p_nome, p_sigla, p_descricao, p_modo_entrada, p_requisitos);

  if p_banner_fundo is null or p_banner_fundo not in ('asfalto', 'bandeira', 'ignicao', 'noite', 'zebra') then
    raise exception 'Fundo pronto desconhecido.';
  end if;
  if p_banner_escurecer is null or p_banner_escurecer not between 0 and 90 then
    raise exception 'O escurecimento vai de 0 a 90%%.';
  end if;
  if p_estampa is null or p_estampa not in ('liso', 'gradiente', 'listrado', 'fitas', 'bandeirinhas', 'zebra', 'quadriculado', 'velocidade') then
    raise exception 'Estampa desconhecida.';
  end if;
  if not v_cores <@ array['vermelho', 'laranja', 'amarelo', 'verde', 'azul', 'roxo', 'branco', 'grafite'] then
    raise exception 'Cor desconhecida.';
  end if;
  if cardinality(v_cores) <> (select count(distinct c) from unnest(v_cores) c) then
    raise exception 'Cor repetida.';
  end if;
  if cardinality(v_cores) > param('paddock_cores_max') then
    raise exception 'Escolha no máximo % cores.', param('paddock_cores_max');
  end if;
  if cardinality(v_cores) = 0 and p_estampa <> 'liso' then
    raise exception 'Escolha pelo menos uma cor para a estampa.';
  end if;
  if p_intensidade is null or p_intensidade not between 8 and 45 then
    raise exception 'A intensidade vai de 8 a 45%%.';
  end if;

  update paddock set
    banner_fundo     = p_banner_fundo,
    banner_escurecer = p_banner_escurecer,
    estampa          = p_estampa,
    cores            = v_cores,
    intensidade      = p_intensidade,
    links            = validar_links_paddock(p_links)
  where id = p_paddock;
end
$$;

-- Banner: arquivo no Storage (espaço "banners"), na pasta do paddock. Null = sem imagem
-- (vale o fundo pronto).
create function definir_banner_paddock(p_paddock uuid, p_caminho text) returns void
language plpgsql security definer set search_path = public as $$
declare
  p paddock := travar_paddock_ativo(p_paddock);
begin
  perform exigir_lider_paddock(p);
  if p_caminho is not null and p_caminho not like p_paddock::text || '/%' then
    raise exception 'O banner precisa estar na pasta do paddock.';
  end if;
  update paddock set banner_caminho = p_caminho where id = p_paddock;
end
$$;

-- ---------------------------------------------------------------------------
-- Consultas e acesso
-- ---------------------------------------------------------------------------

-- Meus paddocks: agora com as minhas permissões (Criar lobby usa "criar_lobby").
drop function meus_paddocks();
create function meus_paddocks()
returns table (id uuid, nome text, sigla text, escudo_caminho text, estado estado_paddock, papel papel_paddock,
               silenciado boolean, motivo_suspensao text, membros bigint,
               proximo_lobby_id uuid, proximo_lobby_em timestamptz, permissoes text[])
language sql stable security definer set search_path = public as $$
  select p.id, p.nome, p.sigla, p.escudo_caminho, p.estado, m.papel, m.silenciado,
         case when m.papel in ('lider', 'moderador') then p.motivo_suspensao end,
         (select count(*) from paddock_membro x where x.paddock_id = p.id),
         pl.id, pl.horario_largada,
         case when m.papel = 'lider' then permissoes_paddock_todas() else m.permissoes end
  from paddock_membro m
  join paddock p on p.id = m.paddock_id
  left join lateral (
    select l.id, l.horario_largada from lobby l
    where l.paddock_id = p.id and l.estado = 'agendado' and l.horario_largada > now() and p.estado = 'ativo'
    order by l.horario_largada limit 1
  ) pl on true
  where m.piloto_id = auth.uid() and p.estado <> 'arquivado' and ve_modulo_paddock()
  order by p.nome
$$;

-- Cartão do link de convite: agora com o visual (banner, cor, links) e o modo de entrada,
-- para quem abre o link ver o paddock como ele é.
drop function paddock_do_link(text);
create function paddock_do_link(p_token text)
returns table (id uuid, nome text, sigla text, escudo_caminho text, descricao text, lider_psn text,
               membros bigint, ja_membro boolean, modo_entrada modo_entrada,
               banner_caminho text, banner_fundo text, banner_escurecer smallint,
               estampa text, cores text[], intensidade smallint, links jsonb)
language sql stable security definer set search_path = public as $$
  select p.id, p.nome, p.sigla, p.escudo_caminho, p.descricao, lp.psn_id,
         (select count(*) from paddock_membro m where m.paddock_id = p.id),
         exists (select 1 from paddock_membro m where m.paddock_id = p.id and m.piloto_id = auth.uid()),
         p.modo_entrada, p.banner_caminho, p.banner_fundo, p.banner_escurecer,
         p.estampa, p.cores, p.intensidade, p.links
  from paddock_link k
  join paddock p on p.id = k.paddock_id
  join piloto lp on lp.id = p.lider_id
  where k.token = p_token and p.estado = 'ativo' and auth.uid() is not null
$$;

-- Convites pendentes e link: líder e moderadores com a permissão "convidar".
-- Pedidos: com a permissão "pedidos". O próprio piloto continua vendo os seus.
drop policy leitura on paddock_convite;
create policy leitura on paddock_convite for select to authenticated
  using (piloto_id = (select auth.uid()) or pode_no_paddock(paddock_id, 'convidar'));
drop policy leitura on paddock_pedido;
create policy leitura on paddock_pedido for select to authenticated
  using (piloto_id = (select auth.uid()) or pode_no_paddock(paddock_id, 'pedidos'));
drop policy leitura on paddock_link;
create policy leitura on paddock_link for select to authenticated using (pode_no_paddock(paddock_id, 'convidar'));

-- ---------------------------------------------------------------------------
-- Storage: banners (1200 × 360, já reduzidos no aparelho). Só o líder (e o
-- administrador) mexe na pasta do paddock, como nos escudos.
-- ---------------------------------------------------------------------------

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('banners', 'banners', true, 1048576, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do nothing;

create policy "banner: líder lê a pasta do paddock" on storage.objects
  for select to authenticated
  using (bucket_id = 'banners' and pode_editar_escudo((storage.foldername(name))[1]));
create policy "banner: líder envia na pasta do paddock" on storage.objects
  for insert to authenticated
  with check (bucket_id = 'banners' and pode_editar_escudo((storage.foldername(name))[1]));
create policy "banner: líder troca na pasta do paddock" on storage.objects
  for update to authenticated
  using (bucket_id = 'banners' and pode_editar_escudo((storage.foldername(name))[1]));
create policy "banner: líder apaga na pasta do paddock" on storage.objects
  for delete to authenticated
  using (bucket_id = 'banners' and pode_editar_escudo((storage.foldername(name))[1]));

-- ---------------------------------------------------------------------------
-- Permissões das funções (uma a uma)
-- ---------------------------------------------------------------------------

-- Internas
revoke execute on function permissoes_paddock_todas()                  from public, anon, authenticated;
revoke execute on function exigir_permissao_paddock(uuid, text)        from public, anon, authenticated;
revoke execute on function exigir_host(lobby, text)                    from public, anon, authenticated;
revoke execute on function validar_links_paddock(jsonb)                from public, anon, authenticated;
revoke execute on function notificar_gestores(uuid, text, text)        from public, anon, authenticated;

-- Usada pelas regras de acesso (RLS)
revoke execute on function pode_no_paddock(uuid, text)                 from public, anon;
grant  execute on function pode_no_paddock(uuid, text)                 to authenticated;

-- Ações e consultas do site
revoke execute on function permissoes_no_paddock(uuid)                 from public, anon;
revoke execute on function definir_permissoes_moderador(uuid, uuid, text[]) from public, anon;
revoke execute on function personalizar_paddock(uuid, text, text, text, modo_entrada, text,
                                                 text, integer, text, text[], integer, jsonb) from public, anon;
revoke execute on function definir_banner_paddock(uuid, text)          from public, anon;
revoke execute on function meus_paddocks()                             from public, anon;
revoke execute on function paddock_do_link(text)                       from public, anon;
grant  execute on function paddock_do_link(text)                       to authenticated;

grant execute on function permissoes_no_paddock(uuid)                  to authenticated;
grant execute on function definir_permissoes_moderador(uuid, uuid, text[]) to authenticated;
grant execute on function personalizar_paddock(uuid, text, text, text, modo_entrada, text,
                                               text, integer, text, text[], integer, jsonb) to authenticated;
grant execute on function definir_banner_paddock(uuid, text)           to authenticated;
grant execute on function meus_paddocks()                              to authenticated;
