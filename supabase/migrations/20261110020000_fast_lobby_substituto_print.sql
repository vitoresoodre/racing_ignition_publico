-- Fast lobby e substituto pelo print (10/11, pedido do Vitor; seções 74 e 20.4e da especificação).
--
-- 1. Fast lobby (`configuracoes.fast_lobby`): para quando a galera já está na sala do jogo. O host
--    cria o lobby normalmente e marca a opção: quem entra no grid já fica com a presença confirmada
--    (inclusive quem já estava no grid quando a opção é ligada na edição). Amistosa ou competitiva,
--    horário livre. Do Piloto Plus para cima com as cotas ligadas (`fast_lobby_<plano>`), liberado
--    pelo parâmetro `modulo_fast_lobby` (0 só administrador, 1 todos; começa em 0).
--
-- 2. Substituto pelo print: quem a leitura do print (IA) achou no resultado e não estava no lobby,
--    o host ou o comissário inclui no resultado, se quiser. REGRA SUPREMA: só entra quem está numa
--    leitura do print deste lobby (o banco confere o nome lido na resposta guardada da IA); ninguém
--    é incluído à mão. Precisa ter conta (ID da PSN, nome no GT7 ou EA ID igual ao lido); o PI é
--    calculado normalmente. Usa a mesma marca da liberação do administrador (seção 20.4d,
--    `liberado_resultado_*`), com `inscricao.substituto_print`. Fora do multiclasse (a classe vem
--    da inscrição).

-- ---------------------------------------------------------------------------
-- 1. Parâmetros
-- ---------------------------------------------------------------------------

insert into parametros (chave, valor, descricao) values
  ('modulo_fast_lobby',      0, 'Fast lobby (quem entra no grid já fica confirmado): 0 só administrador, 1 todos'),
  ('fast_lobby_piloto',      0, 'Fast lobby no plano Piloto (com modulo_planos = 1): 1 cria, 0 não'),
  ('fast_lobby_plus',        1, 'Fast lobby no plano Piloto Plus (com modulo_planos = 1): 1 cria, 0 não'),
  ('fast_lobby_elite',       1, 'Fast lobby no plano Piloto Elite (com modulo_planos = 1): 1 cria, 0 não'),
  ('fast_lobby_lider',       1, 'Fast lobby no plano Líder do Paddock (com modulo_planos = 1): 1 cria, 0 não'),
  ('fast_lobby_lider_plus',  1, 'Fast lobby no plano Líder do Paddock Plus (com modulo_planos = 1): 1 cria, 0 não')
on conflict (chave) do nothing;

-- ---------------------------------------------------------------------------
-- 2. Fast lobby
-- ---------------------------------------------------------------------------

create function lobby_eh_fast(p_cfg jsonb) returns boolean
language sql immutable as $$
  select coalesce((p_cfg ->> 'fast_lobby')::boolean, false)
$$;

revoke execute on function lobby_eh_fast(jsonb) from public, anon;
grant  execute on function lobby_eh_fast(jsonb) to authenticated;

create function pode_fast_lobby() returns boolean
language sql stable security definer set search_path = public as $$
  select eh_administrador()
      or (coalesce(param('modulo_fast_lobby'), 0) >= 1
          and coalesce(cota_plano(usuario_atual(), 'fast_lobby'), 1) >= 1)
$$;

revoke execute on function pode_fast_lobby() from public, anon;
grant  execute on function pode_fast_lobby() to authenticated;

-- Quem liga a opção precisa poder (o lobby secundário copia a do original, seção 53).
create function lobby_fast_conferir() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if not lobby_eh_fast(new.configuracoes) then
    return new;
  end if;
  if (tg_op = 'INSERT' or not lobby_eh_fast(old.configuracoes))
     and auth.uid() is not null and new.secundario_de is null
     and not pode_fast_lobby() then
    if coalesce(param('modulo_fast_lobby'), 0) < 1 then
      raise exception 'O fast lobby ainda não está liberado.';
    end if;
    raise exception 'O fast lobby é do Piloto Plus para cima.';
  end if;
  return new;
end
$$;

revoke execute on function lobby_fast_conferir() from public, anon, authenticated;

create trigger lobby_fast_conferir before insert or update on lobby
  for each row execute function lobby_fast_conferir();

-- Ligou na edição: quem já está no grid fica confirmado.
create function lobby_fast_confirmar_grid() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if lobby_eh_fast(new.configuracoes) and not lobby_eh_fast(old.configuracoes) and now() < new.horario_largada then
    update inscricao set presenca_confirmada_em = now(), confirmado_por = 'piloto'
    where lobby_id = new.id and situacao = 'grid' and presenca_confirmada_em is null;
  end if;
  return null;
end
$$;

revoke execute on function lobby_fast_confirmar_grid() from public, anon, authenticated;

create trigger lobby_fast_confirmar_grid after update of configuracoes on lobby
  for each row execute function lobby_fast_confirmar_grid();

-- Igual à de antes (o host entra confirmado), mais: no fast lobby, todos que entram no grid.
create or replace function confirmar_host_automaticamente() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.situacao = 'grid' and new.presenca_confirmada_em is null
     and exists (select 1 from lobby
                 where id = new.lobby_id
                   and (host_id = new.piloto_id or lobby_eh_fast(configuracoes))) then
    new.presenca_confirmada_em := now();
    new.confirmado_por := 'piloto';
  end if;
  return new;
end
$$;

-- ---------------------------------------------------------------------------
-- 3. Substituto pelo print
-- ---------------------------------------------------------------------------

alter table inscricao add column substituto_print boolean not null default false;

-- Nome como o site trata o lido no print (leitura.ts): sem ; , tab e quebra, espaços juntos, minúsculo.
create function nome_print_normal(p_nome text) returns text
language sql immutable as $$
  select lower(trim(regexp_replace(regexp_replace(coalesce(p_nome, ''), '[;,\t\r\n]+', ' ', 'g'), '\s+', ' ', 'g')))
$$;

revoke execute on function nome_print_normal(text) from public, anon, authenticated;

-- O nome está em alguma leitura do print do resultado deste lobby (não a da classificação)?
create function nome_no_print(p_lobby uuid, p_nome text) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1
    from leitura_print lp
    cross join lateral regexp_matches(coalesce(lp.resposta ->> 'bruto', ''),
                                      '"(?:piloto|nome)"\s*:\s*"((?:[^"\\]|\\.)*)"', 'g') as m
    where lp.lobby_id = p_lobby and lp.ok and lp.tipo <> 'classificacao'
      and nome_print_normal(replace(m[1], '\"', '"')) = nome_print_normal(p_nome)
  )
$$;

revoke execute on function nome_print_normal(text) from public, anon, authenticated;
revoke execute on function nome_no_print(uuid, text) from public, anon, authenticated;

-- p_incluir: true inclui (devolve o id do piloto), false desfaz (só enquanto o piloto não estiver
-- no resultado publicado).
create function incluir_substituto_print(p_lobby uuid, p_nome text, p_incluir boolean default true) returns uuid
language plpgsql security definer set search_path = public as $$
declare
  l       lobby;
  i       inscricao;
  v_nome  text := trim(coalesce(p_nome, ''));
  v_pil   uuid;
  v_psn   text;
  v_qtos  integer;
begin
  select * into l from lobby where id = p_lobby;
  if l.id is null then raise exception 'Lobby não encontrado.'; end if;
  if l.host_id <> usuario_atual() and not eh_supervisor() then
    raise exception 'Só o host ou um comissário inclui substituto no resultado.';
  end if;
  if l.estado = 'cancelado' then raise exception 'Este lobby foi cancelado.'; end if;
  if now() < l.horario_largada then raise exception 'Só depois do início do lobby.'; end if;
  if lobby_eh_multiclasse(l.configuracoes) then
    raise exception 'No multiclasse não dá para incluir substituto (a classe vem da inscrição).';
  end if;
  if v_nome = '' then raise exception 'Informe o nome lido no print.'; end if;

  -- Quem é: o nome lido precisa ser o ID da PSN, o nome no GT7 ou o EA ID de um piloto.
  select count(*), min(p.id::text)::uuid into v_qtos, v_pil
  from piloto p
  where p.removido_em is null
    and nome_print_normal(v_nome) in (nome_print_normal(p.psn_id), nome_print_normal(p.nome_gt7), nome_print_normal(p.ea_id));
  if v_qtos = 0 then
    raise exception '"%" não tem conta no Racing Ignition: só entra no resultado quem tem conta.', v_nome;
  end if;
  if v_qtos > 1 then
    raise exception '"%" bate com mais de um piloto; fale com um comissário.', v_nome;
  end if;
  select psn_id into v_psn from piloto where id = v_pil;
  select * into i from inscricao where lobby_id = p_lobby and piloto_id = v_pil;

  if not p_incluir then
    if i.id is null or not i.substituto_print then
      raise exception '% não é substituto neste lobby.', v_psn;
    end if;
    if exists (select 1 from resultado_corrida r join corrida c on c.id = r.corrida_id
               where c.lobby_id = p_lobby and r.piloto_id = v_pil) then
      raise exception 'Tire o piloto do resultado antes de desfazer.';
    end if;
    if i.entrou_grid_em is null and i.entrou_fila_em is null then
      delete from inscricao where id = i.id;  -- nunca passou pelo lobby: a linha era só do substituto
    else
      update inscricao set substituto_print = false, liberado_resultado_em = null,
                           liberado_resultado_por = null, liberado_resultado_motivo = null
      where id = i.id;
    end if;
    perform registrar_lobby(p_lobby, l.nome, 'substituto_desfeito', v_pil, null);
    return v_pil;
  end if;

  -- REGRA SUPREMA: só quem está no print (na leitura guardada da IA).
  if not nome_no_print(p_lobby, v_nome) then
    raise exception '"%" não está na leitura do print deste lobby. Só entra no resultado quem aparece no print.', v_nome;
  end if;
  if i.situacao = 'grid' then raise exception '% já está no grid.', v_psn; end if;
  if i.liberado_resultado_em is not null then return v_pil; end if;
  if l.tipo = 'competitiva' and suspenso_ate(v_pil) is not null then
    raise exception '% está suspenso de competitivas.', v_psn;
  end if;

  if i.id is null then
    -- Linha só para o resultado: fora do grid e da fila (as regras de entrada não se aplicam) e
    -- sem o espelho do lobby estruturado (vale só para esta corrida).
    perform set_config('ri.espelho_estrutura', '1', true);
    insert into inscricao (lobby_id, piloto_id, situacao, saiu_em, substituto_print,
                           liberado_resultado_em, liberado_resultado_por, liberado_resultado_motivo)
    values (p_lobby, v_pil, 'saiu', now(), true, now(), usuario_atual(), 'Substituto lido no print: ' || v_nome);
    perform set_config('ri.espelho_estrutura', '', true);
    -- O gatilho anota "saiu"; o certo é a linha de substituto, logo abaixo.
    delete from lobby_registro where lobby_id = p_lobby and piloto_id = v_pil and evento = 'saiu' and em >= now();
  else
    update inscricao set substituto_print = true, liberado_resultado_em = now(),
                         liberado_resultado_por = usuario_atual(),
                         liberado_resultado_motivo = 'Substituto lido no print: ' || v_nome
    where id = i.id;
  end if;
  perform registrar_lobby(p_lobby, l.nome, 'substituto_print', v_pil, 'lido no print como ' || v_nome);
  return v_pil;
end
$$;

revoke execute on function incluir_substituto_print(uuid, text, boolean) from public, anon;
grant  execute on function incluir_substituto_print(uuid, text, boolean) to authenticated;
