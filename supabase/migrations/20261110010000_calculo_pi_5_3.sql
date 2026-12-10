-- Cálculo do PI 5.3 (10/11): fator do grid desligado (seção 68.2), decisão do Vitor.
-- Quem vencia com PI alto levava menos de 25 pelos pontos da posição (ex.: largou em 5º,
-- venceu e fez 24,07). Agora os pontos da posição voltam a ser 25 × (N − posição) ÷ (N − 1)
-- para todos. Bônus de superação, pole, posições ganhas e fase de avaliação não mudam.
--
-- Recalcula todas as competitivas feitas com o cálculo 5.x (desde a ordem 2923, 05/11), com
-- os parâmetros de hoje: as de 05/11 e 06/11 (5.1) ficam também com o bônus de superação da
-- 5.2 (+2/+1,5/+1, teto +6). O reinício e a compressão do Turno 2 (apos_ordem 2924) e as
-- penalidades de conduta são refeitos na fila, como numa correção.
-- A Edge Function processar-pi lê os parâmetros da tabela; não precisa de novo deploy.

-- ---------------------------------------------------------------------------
-- 1. Parâmetros
-- ---------------------------------------------------------------------------

update parametros set valor = 0   where chave = 'fator_grid_por_100';
update parametros set valor = 1   where chave = 'fator_grid_piso';
update parametros set valor = 5.3 where chave = 'versao_calculo_pi';

-- ---------------------------------------------------------------------------
-- 2. Motivo novo do reprocessamento e o aviso do fim
-- ---------------------------------------------------------------------------

alter table pi_reprocessamento drop constraint pi_reprocessamento_motivo_check;
alter table pi_reprocessamento
  add constraint pi_reprocessamento_motivo_check
  check (motivo in ('correcao', 'novo_calculo', 'calculo_4_0', 'calculo_5_3'));

-- Igual a 20261006050000, com o motivo calculo_5_3 e sem mostrar o PI a quem está em
-- avaliação (o PI dele fica escondido, seção 68.4; vale também para a correção).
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
           when r.motivo = 'calculo_5_3' and p.em_avaliacao then
             'Cálculo do PI 5.3: o fator do grid saiu e quem termina leva os pontos cheios da posição (o 1º sempre 25). Suas corridas da avaliação foram recalculadas com essa regra.'
           when r.motivo = 'calculo_5_3' then
             format('Cálculo do PI 5.3: o fator do grid saiu e quem termina leva os pontos cheios da posição (o 1º sempre 25). As competitivas do Turno 2 foram recalculadas: seu PI foi de %s para %s.',
                    formatar_pi(r.pi_anterior), formatar_pi(p.pi))
           when r.motivo = 'novo_calculo' then
             format('O cálculo do PI mudou: cada competitiva vale de %s pontos (1º) a 0 (último), sem pontos negativos para quem corre; quem está no lobby e não corre perde %s. Suas corridas foram recalculadas: seu PI foi de %s para %s.',
                    pi_inteiro(param('pontos_maximo')), pi_inteiro(abs(param('pontos_dns'))),
                    pi_inteiro(r.pi_anterior), pi_inteiro(p.pi))
           when r.motivo = 'calculo_4_0' then
             format('Cálculo do PI 4.0: DNF e DSQ perdem %s pontos, e os %s a 0 ficam só entre quem terminou. A FORMULA S23 foi recalculada com essa regra: seu PI foi de %s para %s.',
                    pi_inteiro(abs(param('pontos_dnf'))), pi_inteiro(param('pontos_maximo')),
                    formatar_pi(r.pi_anterior), formatar_pi(p.pi))
           when p.em_avaliacao then
             'Uma corrida da sua avaliação foi recalculada após a correção de um resultado.'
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

revoke execute on function pi_finalizar_reprocessamento() from public, anon, authenticated;

-- ---------------------------------------------------------------------------
-- 3. Recalcula desde a primeira competitiva do cálculo 5.x
-- ---------------------------------------------------------------------------

do $$
declare
  v_ordem bigint;
begin
  if exists (select 1 from corrida where pi_processado_em is null)
     or exists (select 1 from pi_evento where aplicado_em is null) then
    raise exception 'A fila do PI não está vazia: espere o processamento e rode de novo.';
  end if;

  select min(c.ordem) into v_ordem
  from corrida c join historico_pi h on h.corrida_id = c.id
  where h.versao_calculo >= 5;
  if v_ordem is null then
    return;  -- banco sem corridas do cálculo 5 (ex.: teste local)
  end if;

  perform pi_desfazer_desde(v_ordem);
  update pi_reprocessamento set motivo = 'calculo_5_3' where true;
end
$$;
