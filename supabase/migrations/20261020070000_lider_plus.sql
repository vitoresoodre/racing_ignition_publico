-- Racing Ignition — plano Líder do Paddock Plus (pedido do Vitor em 20/10; seção 29.8 da especificação)
--
-- Um plano acima do Líder do Paddock: tudo igual ao Líder (papel de líder, cotas, carta, selo),
-- mas o paddock dele cabe o dobro de membros (`paddock_membros_max_lider_plus` = 64; o Líder
-- segue com `paddock_membros_max` = 32). Preço: R$ 39,90 por mês e R$ 438,90 por ano.
--   - O papel de líder (`piloto.lider_paddock`) acompanha os dois planos de líder.
--   - Trocar entre Líder e Líder Plus não suspende o paddock; sair dos dois, sim (como antes).
--   - Voltar do Plus ao Líder com mais de 32 membros: ninguém sai; só não entra mais ninguém até
--     o paddock ficar abaixo do teto.
--   - O teto vale pelo plano em vigor do líder do paddock, sem depender de `modulo_planos`
--     (o plano de líder já vale hoje, dado pelo administrador).
--   - Cotas do Líder Plus nos parâmetros `<item>_lider_plus`, com os mesmos números do Líder.
-- O campeonato com até 64 pilotos fica para a etapa 2 (seção 29.8).

insert into parametros (chave, valor, descricao) values
  ('paddock_membros_max_lider_plus', 64, 'Membros por paddock quando o líder tem o plano Líder do Paddock Plus (seção 29.8)'),
  ('contestacao_cota_semana_lider_plus', 9, 'Contestações por semana do plano Líder do Paddock Plus'),
  ('incidente_cota_mes_lider_plus', 10, 'Incidentes por mês do plano Líder do Paddock Plus'),
  ('lobby_salvo_max_lider_plus', 10, 'Lobbies salvos do plano Líder do Paddock Plus'),
  ('comparar_lider_plus', 1, 'Comparar pilotos no plano Líder do Paddock Plus (1 sim)'),
  ('multiclasse_lider_plus', 1, 'Criar lobby multiclasse no plano Líder do Paddock Plus (1 sim)')
on conflict (chave) do nothing;

insert into plano_preco (plano, periodo, valor) values
  ('lider_plus', 'mensal', 39.90), ('lider_plus', 'anual', 438.90)
on conflict do nothing;

-- ---------------------------------------------------------------------------
-- Planos de líder: os dois dão o papel de Líder do paddock.
create function eh_plano_lider(p plano_piloto) returns boolean
language sql immutable set search_path = public as $$
  select p in ('lider', 'lider_plus');
$$;

CREATE OR REPLACE FUNCTION public.nivel_plano(p_plano plano_piloto)
 RETURNS integer
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public'
AS $function$
  select case p_plano when 'piloto' then 0 when 'plus' then 1 when 'elite' then 2 when 'lider' then 3
                      when 'lider_plus' then 4 end
$function$;

CREATE OR REPLACE FUNCTION public.nome_plano(p plano_piloto)
 RETURNS text
 LANGUAGE sql
 IMMUTABLE
 SET search_path TO 'public'
AS $function$
  select case p when 'piloto' then 'Piloto' when 'plus' then 'Piloto Plus'
                when 'elite' then 'Piloto Elite' when 'lider_plus' then 'Líder do Paddock Plus'
                else 'Líder do Paddock' end;
$function$;

CREATE OR REPLACE FUNCTION public.sincronizar_plano_lider()
 RETURNS trigger
 LANGUAGE plpgsql
 SET search_path TO 'public'
AS $function$
begin
  if new.plano is distinct from old.plano then
    new.lider_paddock := eh_plano_lider(new.plano);
  elsif new.lider_paddock is distinct from old.lider_paddock then
    new.plano := case when new.lider_paddock then 'lider'::plano_piloto
                      when eh_plano_lider(old.plano) then 'piloto'::plano_piloto
                      else old.plano end;
  end if;
  return new;
end
$function$;

CREATE OR REPLACE FUNCTION public.definir_lider_paddock(p_piloto uuid, p_lider boolean)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_plano plano_piloto := (select plano from piloto where id = p_piloto);
begin
  if not eh_administrador() then
    raise exception 'Só o administrador concede o papel de Líder do paddock.';
  end if;
  perform definir_plano(p_piloto,
    case when p_lider and eh_plano_lider(v_plano) then v_plano
         when p_lider then 'lider'::plano_piloto
         when eh_plano_lider(v_plano) then 'piloto'::plano_piloto
         else v_plano end);
end
$function$;

CREATE OR REPLACE FUNCTION public.definir_plano(p_piloto uuid, p_plano plano_piloto, p_ate timestamp with time zone DEFAULT NULL::timestamp with time zone)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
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
  if eh_plano_lider(v_antes) and not eh_plano_lider(p_plano) then
    for v_id in select id from paddock where lider_id = p_piloto and estado = 'ativo' loop
      perform suspender_paddock(v_id, 'Plano Líder do Paddock encerrado');
    end loop;
  end if;
end
$function$;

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
  if eh_plano_lider(p.plano) and not eh_plano_lider(v_plano) then
    for v_id in select id from paddock where lider_id = p_piloto and estado = 'ativo' loop
      perform paddock_suspender_por_plano(v_id);
    end loop;
  end if;
  return p.plano;
end
$function$;

CREATE OR REPLACE FUNCTION public.pode_tirar_fundo(p_piloto uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  select coalesce(param('modulo_planos'), 0) < 1
      or plano_vigente(p_piloto) in ('elite', 'lider', 'lider_plus')
      or exists (select 1 from piloto where id = p_piloto and papel = 'administrador')
$function$;

-- ---------------------------------------------------------------------------
-- Teto de membros do paddock: pelo plano em vigor do líder.
create function paddock_membros_teto(p_paddock uuid) returns integer
language sql stable security definer set search_path = public as $$
  select case when plano_vigente(p.lider_id) = 'lider_plus'
              then coalesce(param('paddock_membros_max_lider_plus'), param('paddock_membros_max'))
              else param('paddock_membros_max') end::integer
  from paddock p where p.id = p_paddock;
$$;

CREATE OR REPLACE FUNCTION public.exigir_vaga_paddock(p_paddock uuid)
 RETURNS void
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
begin
  if not eh_administrador()
     and (select count(*) from paddock_membro where paddock_id = p_paddock) >= paddock_membros_teto(p_paddock) then
    raise exception 'Paddock cheio.';
  end if;
end
$function$;

-- eh_plano_lider fica liberada: o gatilho sincronizar_plano_lider (sem security definer) a chama.
revoke execute on function paddock_membros_teto(uuid) from public, anon, authenticated;
