-- Teste grátis do Piloto Plus para conta nova (seção 29.7, decisão do Vitor em 19/10).
--
-- Toda conta criada com o módulo ligado ganha o plano Plus por 30 dias, sem cartão nem
-- pedido: é o plano com vencimento (plano_ate) de sempre, e o relógio dos planos
-- (vigiar_planos) devolve ao Piloto quando passa. No primeiro acesso, uma tela avisa.
-- Perto do fim, um aviso; no fim, outro, convidando a assinar. Uma vez só por conta.
--
-- 1. Parâmetros modulo_teste_plus (0 desligado até a cobrança abrir; 1 ligado),
--    teste_plus_dias (30) e teste_plus_lembrete_dias (3).
-- 2. piloto.teste_plus_ate (fim do teste; marca quem já ganhou), teste_plus_visto_em
--    (viu a tela de boas-vindas) e teste_plus_lembrete_em (avisado perto do fim).
-- 3. criar_piloto dá o teste; marcar_teste_plus_visto(); vigiar_planos com os avisos.
-- A mudança de plano entra no registro dos pagamentos pelo gatilho de sempre (seção 33.7).

insert into parametros (chave, valor, descricao) values
  ('modulo_teste_plus', 0, 'Teste grátis do Piloto Plus para conta nova (seção 29.7): 0 desligado; 1 ligado'),
  ('teste_plus_dias', 30, 'Dias do teste grátis do Piloto Plus'),
  ('teste_plus_lembrete_dias', 3, 'Quantos dias antes do fim do teste grátis o piloto é avisado');

alter table piloto
  add column teste_plus_ate         timestamptz,
  add column teste_plus_visto_em    timestamptz,
  add column teste_plus_lembrete_em timestamptz;

-- ---------------------------------------------------------------------------
-- 3. Conta nova ganha o teste
-- ---------------------------------------------------------------------------

create or replace function criar_piloto() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  v_ate timestamptz;
begin
  insert into piloto (id, psn_id, nome_gt7, pi)
  values (new.id, trim(new.raw_user_meta_data ->> 'psn_id'),
          normalizar_nome_gt7(new.raw_user_meta_data ->> 'nome_gt7'), param('pi_entrada'));

  if coalesce((new.raw_user_meta_data ->> 'aceite_termos')::boolean, false) then
    insert into aceite_termos (piloto_id, termos_versao, privacidade_versao, origem)
    values (new.id, param('termos_versao'), param('privacidade_versao'), 'cadastro');
  elsif not coalesce((new.raw_user_meta_data ->> 'criado_pelo_admin')::boolean, false) then
    raise exception 'Para criar a conta, aceite os Termos de uso e a Política de privacidade.';
  end if;

  -- Teste grátis do Plus (seção 29.7): só quem se cadastra pelo site.
  if coalesce(param('modulo_teste_plus'), 0) >= 1
     and not coalesce((new.raw_user_meta_data ->> 'criado_pelo_admin')::boolean, false) then
    v_ate := now() + param('teste_plus_dias') * interval '1 day';
    update piloto set plano = 'plus', plano_ate = v_ate, teste_plus_ate = v_ate where id = new.id;
  end if;
  return new;
end
$$;

-- A tela de boas-vindas do teste foi vista.
create function marcar_teste_plus_visto() returns void
language sql security definer set search_path = public as $$
  update piloto set teste_plus_visto_em = now()
  where id = usuario_atual() and teste_plus_ate is not null and teste_plus_visto_em is null;
$$;

revoke execute on function marcar_teste_plus_visto() from public, anon;
grant  execute on function marcar_teste_plus_visto() to authenticated;

-- ---------------------------------------------------------------------------
-- Relógio dos planos: avisos do teste (perto do fim e no fim)
-- ---------------------------------------------------------------------------

create or replace function vigiar_planos() returns void
language plpgsql security definer set search_path = public as $$
declare
  v_id    uuid;
  v_antes plano_piloto;
  v_teste boolean;
  a       assinatura;
  p       piloto;
begin
  -- Teste grátis perto do fim (só se ainda está no teste: sem pagamento no meio).
  for p in
    select * from piloto
    where teste_plus_ate is not null and teste_plus_lembrete_em is null
      and plano = 'plus' and plano_ate = teste_plus_ate
      and teste_plus_ate > now() and teste_plus_ate <= now() + param('teste_plus_lembrete_dias') * interval '1 day'
  loop
    update piloto set teste_plus_lembrete_em = now() where id = p.id;
    perform notificar(p.id, 'plano', null,
      format('Seu teste grátis do Piloto Plus acaba em %s. Depois, você volta ao plano Piloto, sem cobrança. Quer continuar no Plus? Assine em Configurações → Planos.',
             to_char(p.teste_plus_ate at time zone 'America/Sao_Paulo', 'DD/MM/YYYY')));
  end loop;

  for v_id in
    select id from piloto where plano <> 'piloto' and plano_ate is not null and plano_ate <= now()
  loop
    select plano_ate = teste_plus_ate into v_teste from piloto where id = v_id;
    v_antes := plano_recalcular(v_id);
    if (select plano from piloto where id = v_id) = 'piloto' then
      perform notificar(v_id, 'plano', null,
        case when coalesce(v_teste, false)
          then 'Seu teste grátis do Piloto Plus acabou e você voltou ao plano Piloto, sem nenhuma cobrança. Quer continuar no Plus? Assine em Configurações → Planos.'
          else format('Seu plano %s venceu. Você voltou ao plano Piloto. Renove em Configurações → Planos.', nome_plano(v_antes)) end);
    end if;
  end loop;

  update assinatura set status = 'expirada', atualizada_em = now()
  where status = 'pendente' and criada_em < now() - interval '2 days';

  for a in
    select s.* from assinatura s
    where s.lembrete_em is null and s.valido_ate > now()
      and ((s.meio = 'pix' and s.status = 'paga') or (s.meio = 'cartao' and s.status in ('cancelada', 'pausada')))
      and s.valido_ate <= now() + param(case when s.periodo = 'mensal' then 'pagamento_lembrete_dias_mensal'
                                              else 'pagamento_lembrete_dias' end) * interval '1 day'
      and not exists (
        select 1 from assinatura o
        where o.piloto_id = s.piloto_id and o.id <> s.id and o.plano >= s.plano and o.valido_ate > s.valido_ate
          and o.status in ('ativa', 'pausada', 'cancelada', 'paga'))
  loop
    update assinatura set lembrete_em = now() where id = a.id;
    perform notificar(a.piloto_id, 'plano', null,
      format('Seu plano %s vence em %s. %s Renove em Configurações → Planos.',
             nome_plano(a.plano), to_char(a.valido_ate at time zone 'America/Sao_Paulo', 'DD/MM/YYYY'),
             case when a.meio = 'pix' then 'O Pix não renova sozinho.' else 'A renovação no cartão está cancelada.' end));
  end loop;
end
$$;
