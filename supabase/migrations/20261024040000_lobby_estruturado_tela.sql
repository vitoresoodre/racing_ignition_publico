-- Lobby estruturado, etapa 2 (tela). Pedido do Vitor em 24/10; seção 61.11 da especificação.
--
-- * lobby_status: as colunas estrutura_id e estrutura_ordem, no fim (a tela agrupa as corridas);
-- * lobbies_fim_estimado: o fim do bloco inteiro (a prévia e a página do lobby mostram a janela
--   do bloco no aviso de conflito de horário);
-- * lobby_estrutura_barrar: até a largada da Corrida 1, também o host e as vagas da Corrida 2 só
--   mudam pelo bloco (passar o host e editar as vagas pela Corrida 2 deixariam as duas diferentes).

create or replace view lobby_status with (security_invoker = true) as
SELECT l.id,
    l.host_id,
    l.nome,
    l.pista,
    l.regiao,
    l.tipo,
    l.categoria,
    l.carro,
    l.bop,
    l.vagas,
    l.configuracoes,
    l.horario_largada,
    l.horario_original,
    l.estado,
    l.cancelado_por,
    l.cancelado_em,
    l.criado_em,
    l.aviso_confirmacao_em,
    l.remocao_feita_em,
    l.fechado_em,
    l.enviado_supervisor_em,
    l.encerrado_em,
    l.paddock_id,
    l.formato_time,
    l.times_formados_em,
    c.inscritos,
    c.na_fila,
    l.horario_largada > l.horario_original AS adiado,
    lobby_tem_codigo(l.id) AS codigo_informado,
        CASE
            WHEN l.estado = 'cancelado'::estado_lobby THEN 'cancelado'::text
            WHEN l.estado = 'publicado'::estado_lobby THEN 'publicado'::text
            WHEN l.encerrado_em IS NOT NULL THEN 'encerrado'::text
            WHEN s.sem_prazo AND now() >= (l.horario_largada + param('encerramento_auto_horas'::text)::double precision * '01:00:00'::interval) THEN 'encerrado'::text
            WHEN NOT s.sem_prazo AND now() >= (l.horario_largada + param('prazo_resultado_horas'::text)::double precision * '01:00:00'::interval) THEN 'com_supervisor'::text
            WHEN NOT s.sem_prazo AND now() >= (l.horario_largada + param('duracao_na_pista_min'::text)::double precision * '00:01:00'::interval) THEN 'aguardando_resultado'::text
            WHEN now() >= l.horario_largada THEN 'na_pista'::text
            WHEN c.inscritos >= l.vagas THEN 'lotado'::text
            ELSE 'aberto'::text
        END AS status,
    l.virou_amistosa_em,
    l.sem_codigo_em,
    l.estrutura_id,
    l.estrutura_ordem
   FROM lobby l
     CROSS JOIN LATERAL ( SELECT count(*) FILTER (WHERE i.situacao = 'grid'::situacao_inscricao) AS inscritos,
            count(*) FILTER (WHERE i.situacao = 'fila'::situacao_inscricao) AS na_fila
           FROM inscricao i
          WHERE i.lobby_id = l.id) c
     CROSS JOIN LATERAL ( SELECT lobby_sem_resultado_obrigatorio(l.*) AS sem_prazo) s;

CREATE OR REPLACE FUNCTION public.lobbies_fim_estimado(p_ids uuid[])
 RETURNS TABLE(lobby_id uuid, fim_estimado timestamp with time zone)
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
  -- Lobby estruturado (seção 61.7): o fim é o do bloco inteiro.
  select l.id, lobby_janela_fim(l.id)
  from lobby l
  where l.id = any(p_ids[1:300])
$function$;

create or replace function lobby_estrutura_barrar() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  c1 lobby;
begin
  if new.estrutura_ordem is null or new.estrutura_ordem = 1
     or current_setting('ri.propaga_estrutura', true) = '1' then
    return new;
  end if;
  if new.horario_largada is not distinct from old.horario_largada and new.estado is not distinct from old.estado
     and new.host_id is not distinct from old.host_id and new.vagas is not distinct from old.vagas then
    return new;
  end if;
  c1 := estrutura_corrida1(new.id);
  if c1.estado = 'agendado' and c1.fechado_em is null then
    raise exception 'Até a largada da Corrida 1, adie, cancele, passe o host e mude as vagas pela Corrida 1: vale para as duas corridas.';
  end if;
  return new;
end
$$;

drop trigger lobby_estrutura_barrar on lobby;
create trigger lobby_estrutura_barrar before update of horario_largada, estado, host_id, vagas on lobby
  for each row execute function lobby_estrutura_barrar();

revoke execute on function lobby_estrutura_barrar() from public, anon, authenticated;
