-- Compressão extra do PI no começo do Turno 2 (05/11, seção 30.14).
--
-- Mesmo depois do reinício suave do Turno 2 (0,5), a distância entre o topo e a base do
-- ranking ficou em ~597 PI (1724 → 1128). Ajuste feito uma vez só, com a mesma fórmula do
-- reinício: PI = pi_inicial (1300) + 0,7 × (PI − 1300), para quem já correu uma
-- competitiva. É linear: a ordem não muda, e como as divisões saem por decil, ninguém muda
-- de divisão. Quem nunca correu fica no PI de entrada e entra pela fase de avaliação.
--
-- É um evento do PI novo, tipo 'compressao' (como o 'reinicio', mas sem turno): entra na
-- fila depois da última corrida e é reaplicado se uma correção reprocessar a fila.
-- Não muda o cálculo das corridas (a versão continua 5.0) nem o turno_compressao dos
-- próximos fechamentos. Sem aviso aos pilotos aqui (só quando o Vitor liberar).

alter table pi_evento drop constraint pi_evento_tipo_check;
alter table pi_evento add constraint pi_evento_tipo_check
  check (tipo in ('reinicio', 'pi_inicial', 'conduta', 'sem_codigo', 'compressao'));
alter table pi_evento add constraint pi_evento_compressao
  check (tipo <> 'compressao' or compressao is not null);

-- Igual à de 20261018000000, com 'compressao' no mesmo ramo do 'reinicio'.
create or replace function pi_aplicar_evento(p_evento bigint) returns void
language plpgsql security definer set search_path = public as $$
declare
  e   pi_evento;
  alvo piloto;
begin
  perform travar_fila_pi();
  select * into e from pi_evento where id = p_evento for update;
  if not found or e.aplicado_em is not null then
    return;
  end if;

  if e.tipo in ('conduta', 'sem_codigo') then
    select * into alvo from piloto where id = e.piloto_id for update;
    if found then
      insert into historico_pi (
        evento_id, piloto_id, status,
        pi_antes, status_pi_antes, corridas_competitivas_antes, divisao_antes,
        faltas_antes, ultima_competitiva_em_antes, delta_total, pi_depois)
      values (e.id, alvo.id, null,
              alvo.pi, alvo.status_pi, alvo.corridas_competitivas, alvo.divisao,
              alvo.faltas, alvo.ultima_competitiva_em, e.valor, round(alvo.pi + e.valor, 2));
      update piloto set pi = round(pi + e.valor, 2) where id = alvo.id;
    end if;
    update pi_evento set aplicado_em = now() where id = e.id;
    return;
  end if;

  create temp table if not exists pi_evento_alvo (piloto_id uuid primary key, pi_novo numeric(7,2)) on commit drop;
  delete from pi_evento_alvo where true;

  insert into pi_evento_alvo (piloto_id, pi_novo)
  select p.id, x.pi_novo
  from piloto p
  cross join lateral (
    select case when e.tipo in ('reinicio', 'compressao')
                then round(e.pi_inicial + e.compressao * (p.pi - e.pi_inicial), 2)
                else e.pi_inicial end as pi_novo
  ) x
  where p.criado_em <= e.criado_em
    and case when e.tipo in ('reinicio', 'compressao') then p.corridas_competitivas >= 1
             else p.corridas_competitivas = 0 end
    and x.pi_novo <> p.pi;

  insert into historico_pi (
    evento_id, piloto_id, status,
    pi_antes, status_pi_antes, corridas_competitivas_antes, divisao_antes,
    faltas_antes, ultima_competitiva_em_antes, delta_total, pi_depois)
  select e.id, p.id, null,
         p.pi, p.status_pi, p.corridas_competitivas, p.divisao,
         p.faltas, p.ultima_competitiva_em, a.pi_novo - p.pi, a.pi_novo
  from pi_evento_alvo a
  join piloto p on p.id = a.piloto_id
  where e.tipo in ('reinicio', 'compressao') or exists (select 1 from historico_pi h where h.piloto_id = p.id);

  update piloto p set pi = a.pi_novo
  from pi_evento_alvo a
  where p.id = a.piloto_id;

  update pi_evento set aplicado_em = now() where id = e.id;
end
$$;

revoke execute on function pi_aplicar_evento(bigint) from public, anon, authenticated;

-- O ajuste: depois da última corrida; com a fila em dia, vale na hora (senão o próximo
-- processamento da fila aplica na ordem certa).
do $$
declare
  v_evento bigint;
begin
  insert into pi_evento (tipo, apos_ordem, pi_inicial, compressao)
  values ('compressao', (select coalesce(max(ordem), 0) from corrida), param('pi_inicial'), 0.7)
  returning id into v_evento;
  if not exists (select 1 from corrida where pi_processado_em is null) then
    perform pi_aplicar_evento(v_evento);
  end if;
end
$$;
