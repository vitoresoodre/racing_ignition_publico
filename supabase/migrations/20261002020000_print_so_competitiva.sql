-- Racing Ignition — print do resultado só em lobby competitivo (seção 20.1, 02/10)
--
-- O print é a prova das corridas que valem PI: lobby amistoso não envia print nem
-- usa a leitura por IA. Parâmetro print_amistosa (0 = só competitiva, 1 = amistosa
-- também) para religar sem código.

insert into parametros (chave, valor, descricao) values
  ('print_amistosa', 0, 'Print do resultado e leitura por IA em lobby amistoso: 0 não (só competitiva), 1 sim');

create function print_permitido(l lobby) returns boolean
language sql stable security definer set search_path = public as $$
  select l.tipo = 'competitiva' or param('print_amistosa') >= 1
$$;

create function print_permitido_lobby(p_lobby uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce((select print_permitido(l) from lobby l where l.id = p_lobby), false)
$$;

-- Envio no Storage: igual à de 20261002000000, só em lobby que aceita print.
drop policy "prints: host ou comissário envia" on storage.objects;
create policy "prints: host ou comissário envia" on storage.objects
  for insert to authenticated
  with check (bucket_id = 'prints-resultado'
              and pode_enviar_print(lobby_da_pasta(name))
              and print_permitido_lobby(lobby_da_pasta(name))
              and exists (select 1 from lobby l where l.id = lobby_da_pasta(name)
                          and l.estado <> 'cancelado' and now() >= l.horario_largada));

-- Iguais às versões de 20261002000000, recusando lobby amistoso.
create or replace function anexar_print(p_lobby uuid, p_caminho text) returns uuid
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
  if not print_permitido(l) then
    raise exception 'O print do resultado é só para lobbies competitivos.';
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

create or replace function reservar_leitura_print(p_lobby uuid) returns jsonb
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
  if not print_permitido(l) then
    raise exception 'A leitura do print é só para lobbies competitivos.';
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

revoke execute on function print_permitido(lobby)        from public, anon, authenticated;
revoke execute on function print_permitido_lobby(uuid)   from public, anon;
grant  execute on function print_permitido_lobby(uuid)   to authenticated;
