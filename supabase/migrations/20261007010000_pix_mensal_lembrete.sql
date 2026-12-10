-- Pix também no plano mensal e lembrete de vencimento para todo plano que não renova sozinho
-- (pedido do Vitor em 06/10; seção 33 da especificação).
--
-- - Pix mensal: pagamento único que vale 1 mês (a Edge Function soma o mês).
-- - Lembrete (sininho e push): Pix pago ou cartão com a renovação cancelada/pausada, perto de
--   vencer, uma vez, só se não houver outro pagamento que continue depois dele. Mensal avisa
--   `pagamento_lembrete_dias_mensal` (3) dias antes; anual, `pagamento_lembrete_dias` (7).
-- - O site mostra uma faixa no topo com o mesmo prazo (`pagamento_faixa_dias`).

update parametros set descricao = 'Dias antes do vencimento do plano anual que não renova sozinho para avisar o piloto'
where chave = 'pagamento_lembrete_dias';

insert into parametros (chave, valor, descricao) values
  ('pagamento_lembrete_dias_mensal', 3, 'Dias antes do vencimento do plano mensal que não renova sozinho para avisar o piloto'),
  ('pagamento_faixa_dias',           7, 'Dias antes do vencimento (plano que não renova sozinho) em que o site mostra a faixa "Seu plano vence em…"');

-- Igual a 20261007000000, com o lembrete para Pix mensal e anual e cartão sem renovação.
create or replace function vigiar_planos() returns void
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

revoke execute on function vigiar_planos() from public, anon, authenticated;
