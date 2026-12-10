-- Leitura do print: o administrador não entra nos limites (pedido do Vitor em 11/10;
-- seção 20 da especificação). Para os outros nada muda: 3 leituras por corrida
-- (`leitura_print_por_lobby`) e 100 imagens por dia no total (`leitura_print_por_dia`).
-- As leituras do administrador continuam registradas e contam no total do dia dos outros.

-- Igual a 20261002020000, sem os dois limites para o administrador.
create or replace function reservar_leitura_print(p_lobby uuid) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  l         lobby;
  v_prints  text[];
  v_id      uuid;
  v_hoje    integer;
  v_admin   boolean := eh_administrador();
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

  if not v_admin
     and (select count(*) from leitura_print where lobby_id = p_lobby) >= param('leitura_print_por_lobby') then
    raise exception 'Limite de % leituras por corrida atingido. Preencha o resultado na mão.', param('leitura_print_por_lobby');
  end if;

  -- Trava o limite do dia (duas leituras ao mesmo tempo não passam juntas do limite).
  perform pg_advisory_xact_lock(hashtext('leitura_print_dia'));
  select coalesce(sum(imagens), 0) into v_hoje
  from leitura_print where em >= date_trunc('day', now(), 'UTC');
  if not v_admin and v_hoje + cardinality(v_prints) > param('leitura_print_por_dia') then
    raise exception 'O limite de leituras de hoje acabou. Preencha o resultado na mão.';
  end if;

  insert into leitura_print (lobby_id, pedido_por, imagens)
  values (p_lobby, usuario_atual(), cardinality(v_prints))
  returning id into v_id;

  return jsonb_build_object('leitura', v_id, 'prints', to_jsonb(v_prints));
end
$$;
