-- Racing Ignition — notificações push
--
-- Cada aviso gravado em `notificacao` também vai por push para os aparelhos do
-- piloto. Um gatilho aciona a Edge Function enviar-push logo após a gravação, e
-- o vigia (vigiar_filas) tenta de novo o que tiver ficado para trás. Avisos com
-- mais de 30 min não vão mais por push (só ficam no sininho).

-- Avisos antigos não viram push.
update notificacao set push_enviado_em = criada_em where push_enviado_em is null;

-- Reserva os avisos pendentes (cada um sai uma única vez, mesmo com chamadas simultâneas).
create function push_reservar(p_limite integer default 200)
returns table (id bigint, usuario_id uuid, tipo text, lobby_id uuid, texto text)
language plpgsql security definer set search_path = public as $$
begin
  update notificacao n set push_enviado_em = now()
  where n.push_enviado_em is null and n.criada_em <= now() - interval '30 minutes';

  return query
  update notificacao n set push_enviado_em = now()
  where n.id in (
    select x.id from notificacao x
    where x.push_enviado_em is null
    order by x.criada_em
    limit p_limite
    for update skip locked)
  returning n.id, n.usuario_id, n.tipo, n.lobby_id, n.texto;
end
$$;

-- O aparelho do usuário logado passa a receber os avisos dele (o mesmo
-- aparelho pode trocar de conta, por isso atualiza em vez de só inserir).
create function registrar_assinatura_push(p_endpoint text, p_p256dh text, p_auth text) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_usuario uuid := usuario_atual();
begin
  insert into assinatura_push (usuario_id, endpoint, p256dh, auth)
  values (v_usuario, p_endpoint, p_p256dh, p_auth)
  on conflict (endpoint) do update
    set usuario_id = excluded.usuario_id, p256dh = excluded.p256dh, auth = excluded.auth, criada_em = now();
end
$$;

create function acionar_push() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  perform chamar_funcao_edge('enviar-push');
  return null;
end
$$;

create trigger notificacao_push
  after insert on notificacao
  for each statement execute function acionar_push();

create or replace function vigiar_filas() returns void
language plpgsql security definer set search_path = public as $$
begin
  if exists (select 1 from corrida
             where pi_processado_em is null
               and publicado_em < now() - interval '1 minute') then
    perform chamar_funcao_edge('processar-pi');
  end if;

  if exists (select 1 from notificacao
             where push_enviado_em is null
               and criada_em < now() - interval '1 minute') then
    perform chamar_funcao_edge('enviar-push');
  end if;
end
$$;

revoke execute on function push_reservar(integer)                     from public, anon, authenticated;
grant  execute on function push_reservar(integer)                     to service_role;
revoke execute on function registrar_assinatura_push(text, text, text) from public, anon;
grant  execute on function registrar_assinatura_push(text, text, text) to authenticated;
revoke execute on function acionar_push()                              from public, anon, authenticated;
revoke execute on function vigiar_filas()                              from public, anon, authenticated;
