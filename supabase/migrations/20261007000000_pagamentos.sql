-- Racing Ignition — pagamento dos planos pelo Mercado Pago (seção 33 da especificação;
-- seção 7 do progresso).
--
-- - Mensal: assinatura automática no cartão de crédito (API de Assinaturas do Mercado Pago).
-- - Anual: cartão (assinatura que renova a cada 12 meses) ou Pix (pagamento único, vale
--   12 meses; não renova sozinho: aviso 7 dias antes de vencer).
-- - Quem fala com o Mercado Pago são as Edge Functions `pagamentos` (o site chama) e
--   `mp-webhook` (o Mercado Pago avisa). Elas gravam aqui só pela chave de serviço.
-- - O pagamento muda `piloto.plano` e `piloto.plano_ate`. Venceu sem pagar, o plano volta a
--   Piloto (sem carência); o paddock do Líder fica suspenso (seção 18.3).
-- - Liberação pela chave `modulo_pagamento` (0 = só administrador; 1 = todos).

insert into parametros (chave, valor, descricao) values
  ('modulo_pagamento',            0, 'Pagamento dos planos no site: 0 = só administrador (teste), 1 = todos'),
  ('pagamento_tolerancia_horas',  6, 'Horas depois da data da cobrança até o plano vencer, para o aviso do Mercado Pago chegar (não é carência)'),
  ('pagamento_lembrete_dias',     7, 'Dias antes do vencimento do plano anual no Pix para avisar o piloto');

-- ---------------------------------------------------------------------------
-- 1. Preços
-- ---------------------------------------------------------------------------

create table plano_preco (
  plano   plano_piloto not null check (plano <> 'piloto'),
  periodo text not null check (periodo in ('mensal', 'anual')),
  valor   numeric(8,2) not null check (valor > 0),
  primary key (plano, periodo)
);

insert into plano_preco (plano, periodo, valor) values
  ('plus',  'mensal',   9.90), ('plus',  'anual', 108.90),
  ('elite', 'mensal',  14.90), ('elite', 'anual', 163.90),
  ('lider', 'mensal',  29.90), ('lider', 'anual', 328.90);

alter table plano_preco enable row level security;
create policy plano_preco_ler on plano_preco for select to authenticated using (true);
grant select on plano_preco to authenticated;
grant select on plano_preco to service_role;

-- Planos criados no Mercado Pago (um por plano, período e ambiente), criados pela Edge
-- Function na primeira vez que alguém assina. Só a chave de serviço lê.
create table mp_plano (
  ambiente    text not null check (ambiente in ('teste', 'producao')),
  plano       plano_piloto not null,
  periodo     text not null check (periodo in ('mensal', 'anual')),
  valor       numeric(8,2) not null,
  mp_plano_id text not null unique,
  criado_em   timestamptz not null default now(),
  primary key (ambiente, plano, periodo, valor)
);

alter table mp_plano enable row level security;
grant select, insert on mp_plano to service_role;

-- ---------------------------------------------------------------------------
-- 2. Assinaturas e pagamentos
-- ---------------------------------------------------------------------------

-- Cada linha é uma assinatura no cartão (mp_id = id da assinatura) ou um Pix anual
-- (mp_id = id do pagamento). `valido_ate` = até quando o plano está pago.
create table assinatura (
  id            uuid primary key default gen_random_uuid(),
  piloto_id     uuid not null references piloto (id) on delete cascade,
  plano         plano_piloto not null check (plano <> 'piloto'),
  periodo       text not null check (periodo in ('mensal', 'anual')),
  meio          text not null check (meio in ('cartao', 'pix')),
  ambiente      text not null check (ambiente in ('teste', 'producao')),
  valor         numeric(8,2) not null,
  mp_id         text unique,
  -- pendente: esperando pagar · ativa: cartão em dia · pausada/cancelada: cartão sem renovar
  -- (vale até valido_ate) · paga: Pix pago · recusada/expirada: não pagou
  status        text not null default 'pendente'
                check (status in ('pendente', 'ativa', 'pausada', 'cancelada', 'paga', 'recusada', 'expirada')),
  valido_ate    timestamptz,
  proxima_cobranca timestamptz,
  lembrete_em   timestamptz,
  criada_em     timestamptz not null default now(),
  atualizada_em timestamptz not null default now()
);

create index assinatura_piloto on assinatura (piloto_id, criada_em desc);

alter table assinatura enable row level security;
create policy assinatura_ler on assinatura for select to authenticated
  using (piloto_id = auth.uid() or eh_administrador());
grant select on assinatura to authenticated;
grant select, insert, update on assinatura to service_role;

-- ---------------------------------------------------------------------------
-- 3. Plano do piloto a partir dos pagamentos
-- ---------------------------------------------------------------------------

-- Suspende um paddock quando o plano Líder acaba pelo relógio ou pelo pagamento (sem login
-- de administrador; igual a suspender_paddock). Só o banco chama.
create function paddock_suspender_por_plano(p_paddock uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  p paddock;
begin
  select * into p from paddock where id = p_paddock for update;
  if not found or p.estado <> 'ativo' then
    return;
  end if;
  perform paddock_cancelar_lobbies(p_paddock, 'o paddock foi suspenso');
  update paddock set estado = 'suspenso', suspenso_em = now(), motivo_suspensao = 'Plano Líder do Paddock encerrado'
  where id = p_paddock;
  perform notificar_membros(p_paddock, 'paddock_suspenso',
    format('O paddock %s está indisponível no momento.', p.nome));
end
$$;

-- Recalcula o plano pelo melhor pagamento em vigor. Plano dado pelo administrador sem
-- vencimento (plano_ate null) só é trocado por um plano pago maior. Sair do Líder suspende
-- os paddocks ativos (como em definir_plano). Retorna o plano antes, para o aviso.
create function plano_recalcular(p_piloto uuid) returns plano_piloto
language plpgsql security definer set search_path = public as $$
declare
  p       piloto;
  a       assinatura;
  v_plano plano_piloto;
  v_ate   timestamptz;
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

  if p.plano_ate is null and p.plano <> 'piloto' then
    -- plano do administrador, sem vencimento
    if a.id is null or a.plano <= p.plano then
      return p.plano;
    end if;
    v_plano := a.plano;
    v_ate := a.valido_ate;
  elsif a.id is not null then
    v_plano := a.plano;
    v_ate := a.valido_ate;
  elsif p.plano <> 'piloto' and p.plano_ate is not null
        -- venceu, ou o plano vinha de um pagamento que deixou de valer (estorno)
        and (p.plano_ate <= now() or exists (select 1 from assinatura where piloto_id = p_piloto)) then
    v_plano := 'piloto';
    v_ate := null;
  else
    return p.plano;
  end if;

  if v_plano is distinct from p.plano or v_ate is distinct from p.plano_ate then
    update piloto set plano = v_plano, plano_ate = v_ate where id = p_piloto;
  end if;
  if p.plano = 'lider' and v_plano <> 'lider' then
    for v_id in select id from paddock where lider_id = p_piloto and estado = 'ativo' loop
      perform paddock_suspender_por_plano(v_id);
    end loop;
  end if;
  return p.plano;
end
$$;

-- Grava o que o Mercado Pago informou e ajusta o plano. Só a Edge Function chama.
-- Avisa o piloto quando o plano muda.
create function assinatura_atualizar(
  p_assinatura uuid, p_status text, p_valido_ate timestamptz, p_proxima_cobranca timestamptz
) returns void
language plpgsql security definer set search_path = public as $$
declare
  a        assinatura;
  v_antes  plano_piloto;
  v_depois plano_piloto;
  v_ate    timestamptz;
begin
  update assinatura set
    status = p_status,
    valido_ate = coalesce(p_valido_ate, valido_ate),
    proxima_cobranca = p_proxima_cobranca,
    atualizada_em = now()
  where id = p_assinatura
  returning * into a;
  if not found then
    raise exception 'Assinatura não encontrada.';
  end if;

  v_antes := plano_recalcular(a.piloto_id);
  select plano, plano_ate into v_depois, v_ate from piloto where id = a.piloto_id;

  if v_depois is distinct from v_antes and v_depois <> 'piloto' then
    perform notificar(a.piloto_id, 'plano', null,
      format('Plano %s ativado. Vale até %s%s.', nome_plano(v_depois),
             to_char(v_ate at time zone 'America/Sao_Paulo', 'DD/MM/YYYY'),
             case when a.meio = 'cartao' and p_status = 'ativa' then ', com renovação automática no cartão' else '' end));
  elsif v_depois is distinct from v_antes then
    perform notificar(a.piloto_id, 'plano', null,
      format('Seu plano %s terminou. Você voltou ao plano Piloto.', nome_plano(v_antes)));
  elsif p_status in ('cancelada', 'pausada') and a.valido_ate > now() then
    perform notificar(a.piloto_id, 'plano', null,
      format('Renovação do plano %s cancelada. Ele continua valendo até %s.', nome_plano(a.plano),
             to_char(a.valido_ate at time zone 'America/Sao_Paulo', 'DD/MM/YYYY')));
  end if;
end
$$;

-- Relógio dos planos (a cada 10 min): vence quem passou de plano_ate e lembra o Pix anual.
create function vigiar_planos() returns void
language plpgsql security definer set search_path = public as $$
declare
  v_id    uuid;
  v_antes plano_piloto;
  a       assinatura;
begin
  for v_id in
    select id from piloto where plano <> 'piloto' and plano_ate is not null and plano_ate <= now()
  loop
    v_antes := plano_recalcular(v_id);
    if (select plano from piloto where id = v_id) = 'piloto' then
      perform notificar(v_id, 'plano', null,
        format('Seu plano %s venceu. Você voltou ao plano Piloto. Renove em Configurações → Planos.', nome_plano(v_antes)));
    end if;
  end loop;

  update assinatura set status = 'expirada', atualizada_em = now()
  where status = 'pendente' and criada_em < now() - interval '2 days';

  for a in
    select * from assinatura
    where meio = 'pix' and status = 'paga' and lembrete_em is null
      and valido_ate > now() and valido_ate <= now() + param('pagamento_lembrete_dias') * interval '1 day'
  loop
    update assinatura set lembrete_em = now() where id = a.id;
    perform notificar(a.piloto_id, 'plano', null,
      format('Seu plano %s vence em %s. O Pix não renova sozinho: renove em Configurações → Planos.',
             nome_plano(a.plano), to_char(a.valido_ate at time zone 'America/Sao_Paulo', 'DD/MM/YYYY')));
  end loop;
end
$$;

-- Quem vê a tela de planos e pode pagar (o administrador sempre).
create function pode_pagar() returns boolean
language sql stable security definer set search_path = public as $$
  select eh_administrador() or coalesce(param('modulo_pagamento'), 0) >= 1;
$$;

revoke execute on function paddock_suspender_por_plano(uuid)                       from public, anon, authenticated;
revoke execute on function plano_recalcular(uuid)                                   from public, anon, authenticated;
revoke execute on function assinatura_atualizar(uuid, text, timestamptz, timestamptz) from public, anon, authenticated;
grant  execute on function assinatura_atualizar(uuid, text, timestamptz, timestamptz) to service_role;
revoke execute on function vigiar_planos()                                          from public, anon, authenticated;
revoke execute on function pode_pagar()                                             from public, anon;
grant  execute on function pode_pagar()                                             to authenticated, service_role;

select cron.schedule('racing-ignition-vigiar-planos', '*/10 * * * *', 'select public.vigiar_planos()');
