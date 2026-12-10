-- PI: pontos de 25 a 0 por posição (seção 31 da especificação; decidido com o Vitor em 05/10).
--
-- Cada competitiva distribui de 25 pontos (1º) a 0 (último), proporcionalmente à posição,
-- entre quem correu (FIN → DNF → DSQ; DNFs e DSQs empatados dividem as posições). Ninguém
-- que corre perde pontos (DNF e DSQ sem penalidade). Quem estava na lista do lobby e não
-- correu (DNS) perde 25. Quem correu sem estar na lista do lobby fica com 0, como hoje:
-- inclusive o DNS cujo nome aparece no print (corrida.fora_do_lobby).
--
-- O cálculo fica em functions/_shared/pi.ts (Edge Function processar-pi). O Elo em pares
-- fica guardado: modo_pontos = 0.
--
-- Transição: as competitivas já publicadas são recalculadas do zero, todos partindo do PI
-- inicial (1300). A migration desfaz o PI de todas e põe na fila; a Edge Function (já com
-- o pi.ts novo) refaz em ordem e cada piloto afetado recebe um aviso com o antes e o depois.

-- ---------------------------------------------------------------------------
-- 1. Parâmetros
-- ---------------------------------------------------------------------------

insert into parametros (chave, valor, descricao) values
  ('modo_pontos',    1, 'Cálculo do PI: 0 = Elo em pares (até 05/10); 1 = pontos de 25 (1º) a 0 (último) por posição'),
  ('pontos_maximo', 25, 'Pontos do 1º colocado (modo_pontos = 1; o último leva 0)'),
  ('pontos_dns',   -25, 'Quem estava na lista do lobby e não correu (modo_pontos = 1)');

update parametros set descricao = descricao || ' (só com modo_pontos = 0)'
where chave in ('k_provisorio', 'k_estabelecido', 'peso_estabelecido_vs_provisorio',
                'penalidade_dnf', 'penalidade_dsq', 'penalidade_dns');

-- ---------------------------------------------------------------------------
-- 2. Aviso do fim do reprocessamento conforme o motivo
-- ---------------------------------------------------------------------------

alter table pi_reprocessamento
  add column motivo text not null default 'correcao' check (motivo in ('correcao', 'novo_calculo'));

create or replace function pi_finalizar_reprocessamento() returns void
language plpgsql security definer set search_path = public as $$
begin
  perform travar_fila_pi();
  if exists (select 1 from corrida where pi_processado_em is null)
     or exists (select 1 from pi_evento where aplicado_em is null) then
    return;
  end if;

  insert into notificacao (usuario_id, tipo, texto)
  select p.id, 'pi_recalculado',
         case when r.motivo = 'novo_calculo' then
           format('O cálculo do PI mudou: cada competitiva vale de %s pontos (1º) a 0 (último), sem pontos negativos para quem corre; quem está no lobby e não corre perde %s. Suas corridas foram recalculadas: seu PI foi de %s para %s.',
                  pi_inteiro(param('pontos_maximo')), pi_inteiro(abs(param('pontos_dns'))),
                  pi_inteiro(r.pi_anterior), pi_inteiro(p.pi))
         else
           format('Seu PI foi recalculado após a correção de um resultado: %s → %s.',
                  formatar_pi(r.pi_anterior), formatar_pi(p.pi))
         end
  from pi_reprocessamento r
  join piloto p on p.id = r.piloto_id
  where p.pi <> r.pi_anterior and p.removido_em is null;

  delete from pi_reprocessamento where true;
end
$$;

-- ---------------------------------------------------------------------------
-- 3. Fila do PI: marca o DNS que aparece no print fora da lista do lobby
-- ---------------------------------------------------------------------------

create or replace function pi_proxima_corrida() returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  c corrida;
begin
  select * into c from corrida where pi_processado_em is null order by ordem limit 1;
  perform pi_aplicar_eventos_pendentes(c.ordem);  -- null (fila vazia) = todos
  if c.id is null then
    perform pi_finalizar_reprocessamento();
    return null;
  end if;

  return jsonb_build_object(
    'corrida_id', c.id,
    'modo', c.modo_pi,
    'participantes', (
      select coalesce(jsonb_agg(jsonb_build_object(
        'piloto_id', r.piloto_id,
        'status', r.status,
        'posicao', r.posicao,
        'pi', p.pi,
        'corridas_competitivas', p.corridas_competitivas,
        'status_pi', p.status_pi,
        'divisao', p.divisao,
        'faltas', p.faltas,
        'correu_fora_da_lista', r.status = 'DNS' and exists (
          select 1 from unnest(c.fora_do_lobby) n
          where lower(trim(n)) in (lower(p.psn_id), lower(coalesce(p.nome_gt7, '')))))), '[]'::jsonb)
      from resultado_corrida r
      join piloto p on p.id = r.piloto_id
      where r.corrida_id = c.id),
    'parametros', (select jsonb_object_agg(chave, valor) from parametros)
  );
end
$$;

-- ---------------------------------------------------------------------------
-- 4. Transição: recalcular as competitivas já publicadas, partindo de 1300
-- ---------------------------------------------------------------------------

do $$
begin
  if exists (select 1 from corrida where pi_processado_em is null) then
    raise exception 'A fila do PI não está vazia: espere o processamento e rode de novo.';
  end if;

  -- Desfaz o PI de todas as corridas e ajustes (cada piloto volta a antes da primeira).
  perform pi_desfazer_desde(0);

  -- O PI inicial 1300 passa a valer antes da primeira corrida, para todos.
  update pi_evento set apos_ordem = 0 where tipo = 'pi_inicial';

  -- Aviso no fim, com o texto do cálculo novo.
  update pi_reprocessamento set motivo = 'novo_calculo' where true;
end
$$;
