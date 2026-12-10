-- Recálculo da FORMULA S23 com o cálculo 4.0 (pedido do Vitor em 06/10; seção 32.3 da
-- especificação) e aviso para quem está sem divisão.
--
-- A FORMULA S23 (a única competitiva com DNF) foi processada pela regra 3.x. A migration
-- desfaz o PI dela e das seguintes e põe na fila; a Edge Function refaz com o modo 2
-- (DNF −15, 25 a 0 só entre quem terminou). No fim do reprocessamento, quem teve o PI
-- alterado recebe um aviso, e a classificação inicial (turno 0) é refeita com o PI novo:
-- quem mudou de divisão recebe outro aviso.

-- ---------------------------------------------------------------------------
-- 1. Motivo novo do reprocessamento
-- ---------------------------------------------------------------------------

alter table pi_reprocessamento drop constraint pi_reprocessamento_motivo_check;
alter table pi_reprocessamento
  add constraint pi_reprocessamento_motivo_check check (motivo in ('correcao', 'novo_calculo', 'calculo_4_0'));

-- ---------------------------------------------------------------------------
-- 2. Refaz a classificação inicial (turno 0) com o PI atual
-- ---------------------------------------------------------------------------

-- Mantém a divisão de antes do turno 0 (divisao_anterior) e avisa quem mudou de divisão.
create function turno_reclassificar_inicial() returns void
language plpgsql security definer set search_path = public as $$
declare
  t1      turno;
  v_total integer;
  lin     record;
begin
  if not exists (select 1 from turno where numero = 0) then
    return;
  end if;
  select * into t1 from turno where numero = 1;

  create temp table turno0_antes on commit drop as
  select piloto_id, divisao_anterior, divisao_nova from turno_classificacao where turno_numero = 0;
  delete from turno_classificacao where turno_numero = 0;

  v_total := turno_classificar(0, 0);
  update turno set ranking_total = v_total where numero = 0;

  update turno_classificacao tc set divisao_anterior = a.divisao_anterior
  from turno0_antes a
  where tc.turno_numero = 0 and tc.piloto_id = a.piloto_id;

  for lin in
    select tc.piloto_id, a.divisao_nova as antes, tc.divisao_nova as depois, tc.percentual
    from turno_classificacao tc
    left join turno0_antes a on a.piloto_id = tc.piloto_id
    where tc.turno_numero = 0 and a.divisao_nova is distinct from tc.divisao_nova
  loop
    perform notificar(lin.piloto_id, 'turno_fechado', null,
      format('Com o recálculo do PI, a classificação inicial foi refeita: você %s (Top %s%%). Ela vale até o fechamento do turno 1, em %s.',
             frase_divisao(lin.antes, lin.depois), lin.percentual,
             to_char(t1.fim at time zone 'America/Sao_Paulo', 'DD/MM')));
  end loop;
end
$$;

revoke execute on function turno_reclassificar_inicial() from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 3. Fim do reprocessamento: aviso do cálculo 4.0 e classificação refeita
-- ---------------------------------------------------------------------------

-- Igual a 20261005080000, com o motivo calculo_4_0.
create or replace function pi_finalizar_reprocessamento() returns void
language plpgsql security definer set search_path = public as $$
declare
  v_calculo_4_0 boolean;
begin
  perform travar_fila_pi();
  if exists (select 1 from corrida where pi_processado_em is null)
     or exists (select 1 from pi_evento where aplicado_em is null) then
    return;
  end if;

  v_calculo_4_0 := exists (select 1 from pi_reprocessamento where motivo = 'calculo_4_0');

  insert into notificacao (usuario_id, tipo, texto)
  select p.id, 'pi_recalculado',
         case
           when r.motivo = 'novo_calculo' then
             format('O cálculo do PI mudou: cada competitiva vale de %s pontos (1º) a 0 (último), sem pontos negativos para quem corre; quem está no lobby e não corre perde %s. Suas corridas foram recalculadas: seu PI foi de %s para %s.',
                    pi_inteiro(param('pontos_maximo')), pi_inteiro(abs(param('pontos_dns'))),
                    pi_inteiro(r.pi_anterior), pi_inteiro(p.pi))
           when r.motivo = 'calculo_4_0' then
             format('Cálculo do PI 4.0: DNF e DSQ perdem %s pontos, e os %s a 0 ficam só entre quem terminou. A FORMULA S23 foi recalculada com essa regra: seu PI foi de %s para %s.',
                    pi_inteiro(abs(param('pontos_dnf'))), pi_inteiro(param('pontos_maximo')),
                    formatar_pi(r.pi_anterior), formatar_pi(p.pi))
           else
             format('Seu PI foi recalculado após a correção de um resultado: %s → %s.',
                    formatar_pi(r.pi_anterior), formatar_pi(p.pi))
         end
  from pi_reprocessamento r
  join piloto p on p.id = r.piloto_id
  where p.pi <> r.pi_anterior and p.removido_em is null;

  delete from pi_reprocessamento where true;

  if v_calculo_4_0 then
    perform turno_reclassificar_inicial();
  end if;
end
$$;

-- ---------------------------------------------------------------------------
-- 4. Recalcula a FORMULA S23 e as seguintes
-- ---------------------------------------------------------------------------

do $$
declare
  v_ordem bigint;
begin
  if exists (select 1 from corrida where pi_processado_em is null) then
    raise exception 'A fila do PI não está vazia: espere o processamento e rode de novo.';
  end if;

  select c.ordem into v_ordem
  from corrida c join lobby l on l.id = c.lobby_id
  where l.nome = 'FORMULA S23' and c.modo_pi = 'completo';
  if v_ordem is null then
    return;  -- banco sem a corrida (ex.: teste local)
  end if;

  perform pi_desfazer_desde(v_ordem);
  update pi_reprocessamento set motivo = 'calculo_4_0' where true;
end
$$;

-- ---------------------------------------------------------------------------
-- 5. Aviso para quem está sem divisão
-- ---------------------------------------------------------------------------

do $$
declare
  t1 turno;
begin
  select * into t1 from turno where numero = 1;
  if t1.numero is null then
    return;
  end if;

  insert into notificacao (usuario_id, tipo, texto)
  select p.id, 'turno_fechado',
         format('Você ainda está sem divisão. As divisões (Ignição, Combustão, Chama e Faísca) são para quem está no ranking: pelo menos 1 competitiva nos últimos %s dias. Corra uma competitiva e ganhe a sua no fechamento do turno 1, em %s.',
                param('janela_ranking_dias'), to_char(t1.fim at time zone 'America/Sao_Paulo', 'DD/MM'))
  from piloto p
  where p.divisao is null and p.removido_em is null;
end
$$;
