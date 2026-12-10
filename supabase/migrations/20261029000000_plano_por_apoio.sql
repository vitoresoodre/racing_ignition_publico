-- Plano pelo apoio ao paddock (especificação, seção 29.9; pedido do Vitor em 29/10).
--
-- - `paddock.plano_apoiador`: plano que o paddock dá de graça aos seus pilotos apoiadores
--   (`paddock_membro.apoiador_em`), enquanto forem apoiadores e o paddock estiver ativo.
--   Posto pelo banco (sem tela). Começa com o Paddock Exemplo dando o Piloto Plus.
-- - O plano dado pelo apoio fica em `piloto.plano` sem vencimento, com
--   `piloto.plano_apoio_paddock` dizendo de onde veio; deixou de ser apoiador, volta ao que tinha
--   (plano pago valendo ou Piloto). Um plano pago maior (Elite, Líder) vale por cima e, quando
--   vence, o piloto volta ao plano do apoio.
-- - Desconto: o apoiador paga o plano maior com o preço do plano do apoio descontado
--   (Elite mensal: 19,99 − 9,90 = 10,09), calculado pela função `pagamentos`.
-- - `plano_recalcular` decide tudo; gatilhos em `paddock_membro` e `paddock` o chamam.

alter table paddock add column plano_apoiador plano_piloto check (plano_apoiador in ('plus', 'elite'));
alter table piloto add column plano_apoio_paddock uuid references paddock (id) on delete set null;

-- Plano e paddock do apoio de um piloto (o maior, se apoia mais de um).
create function plano_de_apoio(p_piloto uuid)
returns table (plano plano_piloto, paddock_id uuid, paddock_nome text)
language sql stable security definer set search_path = public as $$
  select pd.plano_apoiador, pd.id, pd.nome
  from paddock_membro m join paddock pd on pd.id = m.paddock_id
  where m.piloto_id = p_piloto and m.apoiador_em is not null
    and pd.plano_apoiador is not null and pd.estado = 'ativo'
  order by pd.plano_apoiador desc, m.apoiador_em
  limit 1;
$$;

-- Para a tela Planos: o plano que o próprio piloto ganha pelo apoio (nada = não ganha).
create function meu_plano_apoio()
returns table (plano plano_piloto, paddock_id uuid, paddock_nome text)
language sql stable security definer set search_path = public as $$
  select * from plano_de_apoio(auth.uid());
$$;

CREATE OR REPLACE FUNCTION public.plano_recalcular(p_piloto uuid)
 RETURNS plano_piloto
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  p       piloto;
  a       assinatura;
  v_plano plano_piloto;
  v_ate   timestamptz;
  v_pad   uuid;
  v_apoio plano_piloto;
  v_apoio_pad uuid;
  v_id    uuid;
begin
  select * into p from piloto where id = p_piloto for update;
  if not found then
    return null;
  end if;

  select * into a from assinatura
  where piloto_id = p_piloto and valido_ate > now()
    and status in ('ativa', 'pausada', 'cancelada', 'paga')
  order by plano desc, valido_ate desc
  limit 1;

  if p.plano_ate is null and p.plano <> 'piloto' and p.plano_apoio_paddock is null then
    -- plano do administrador, sem vencimento
    if a.id is null or a.plano <= p.plano then
      return p.plano;
    end if;
    v_plano := a.plano;
    v_ate := a.valido_ate;
  else
    if a.id is not null then
      v_plano := a.plano;
      v_ate := a.valido_ate;
    elsif p.plano_apoio_paddock is not null then
      -- vinha do apoio: sem ele, volta ao Piloto (o apoio é conferido logo abaixo)
      v_plano := 'piloto';
      v_ate := null;
    elsif p.plano <> 'piloto' and p.plano_ate is not null
          -- venceu, ou o plano vinha de um pagamento que deixou de valer (estorno)
          and (p.plano_ate <= now() or exists (select 1 from assinatura where piloto_id = p_piloto)) then
      v_plano := 'piloto';
      v_ate := null;
    else
      v_plano := p.plano;
      v_ate := p.plano_ate;
    end if;

    -- Apoio ao paddock: vale se for maior, ou igual a um plano com vencimento (fica sem vencimento).
    select x.plano, x.paddock_id into v_apoio, v_apoio_pad from plano_de_apoio(p_piloto) x;
    if v_apoio is not null and (v_apoio > v_plano or (v_apoio = v_plano and v_ate is not null)) then
      v_plano := v_apoio;
      v_ate := null;
      v_pad := v_apoio_pad;
    end if;
  end if;

  if v_plano is distinct from p.plano or v_ate is distinct from p.plano_ate or v_pad is distinct from p.plano_apoio_paddock then
    update piloto set plano = v_plano, plano_ate = v_ate, plano_apoio_paddock = v_pad where id = p_piloto;
  end if;
  if eh_plano_lider(p.plano) and not eh_plano_lider(v_plano) then
    for v_id in select id from paddock where lider_id = p_piloto and estado = 'ativo' loop
      perform paddock_suspender_por_plano(v_id);
    end loop;
  end if;
  return p.plano;
end
$function$;

-- Virou ou deixou de ser apoiador, entrou ou saiu do paddock: refaz o plano.
create function paddock_membro_plano_apoio() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'DELETE' then
    perform plano_recalcular(old.piloto_id);
    return old;
  end if;
  if tg_op = 'INSERT' or new.apoiador_em is distinct from old.apoiador_em then
    perform plano_recalcular(new.piloto_id);
  end if;
  return new;
end $$;

create trigger paddock_membro_plano_apoio after insert or delete or update of apoiador_em on paddock_membro
  for each row execute function paddock_membro_plano_apoio();

-- O paddock mudou o plano dos apoiadores, foi suspenso, arquivado ou reativado: refaz os apoiadores.
create function paddock_plano_apoio() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  v_id uuid;
begin
  if new.plano_apoiador is not distinct from old.plano_apoiador and new.estado is not distinct from old.estado then
    return new;
  end if;
  for v_id in select piloto_id from paddock_membro where paddock_id = new.id and apoiador_em is not null loop
    perform plano_recalcular(v_id);
  end loop;
  return new;
end $$;

create trigger paddock_plano_apoio after update of plano_apoiador, estado on paddock
  for each row execute function paddock_plano_apoio();

revoke execute on function plano_de_apoio(uuid) from public, anon, authenticated;
grant  execute on function plano_de_apoio(uuid) to service_role;
revoke execute on function meu_plano_apoio() from public, anon;
grant  execute on function meu_plano_apoio() to authenticated;
revoke execute on function paddock_membro_plano_apoio() from public, anon, authenticated;
revoke execute on function paddock_plano_apoio() from public, anon, authenticated;

-- Paddock Exemplo: apoiadores no Piloto Plus (o gatilho já refaz o plano de cada um).
update paddock set plano_apoiador = 'plus' where id = '00000000-0000-0000-0000-000000000000';
