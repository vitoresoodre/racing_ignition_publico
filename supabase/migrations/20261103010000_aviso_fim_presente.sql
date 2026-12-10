-- Aviso do fim do plano de presente (03/11, pedido do Vitor antes do fim do Turno 1).
-- O plano dado de cortesia (sem pagamento e fora do teste grátis) não "vence" nem pede para
-- "renovar": o aviso diz que o presente acabou, sem cobrança. Quando o fim do presente é o fim
-- de um turno, cita o turno ("acabou com o Turno 1"). Plano pago e teste grátis: como antes.
-- Só muda o texto do aviso em vigiar_planos; o resto da função é o mesmo de 20261019040000.

create or replace function vigiar_planos() returns void
language plpgsql security definer set search_path = public as $$
declare
  v_id       uuid;
  v_antes    plano_piloto;
  v_teste    boolean;
  v_ate      timestamptz;
  v_pago     boolean;
  v_turno    integer;
  a          assinatura;
  p          piloto;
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
    select plano_ate = teste_plus_ate, plano_ate into v_teste, v_ate from piloto where id = v_id;
    -- Veio de um pagamento? (a validade do plano é a de uma assinatura paga)
    v_pago := exists (select 1 from assinatura s
                      where s.piloto_id = v_id and s.status in ('ativa', 'pausada', 'cancelada', 'paga')
                        and s.valido_ate between v_ate - interval '1 minute' and v_ate + interval '1 minute');
    select numero into v_turno from turno
    where fim between v_ate - interval '1 minute' and v_ate + interval '1 minute' limit 1;
    v_antes := plano_recalcular(v_id);
    if (select plano from piloto where id = v_id) = 'piloto' then
      perform notificar(v_id, 'plano', null,
        case
          when coalesce(v_teste, false)
            then 'Seu teste grátis do Piloto Plus acabou e você voltou ao plano Piloto, sem nenhuma cobrança. Quer continuar no Plus? Assine em Configurações → Planos.'
          when not v_pago
            then format('🎁 O %s de presente acabou%s e você voltou ao plano Piloto, sem nenhuma cobrança. Quer continuar no %s? Assine em Configurações → Planos.',
                        nome_plano(v_antes), coalesce(' com o Turno ' || v_turno, ''),
                        replace(nome_plano(v_antes), 'Piloto ', ''))
          else format('Seu plano %s venceu. Você voltou ao plano Piloto. Renove em Configurações → Planos.', nome_plano(v_antes))
        end);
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
