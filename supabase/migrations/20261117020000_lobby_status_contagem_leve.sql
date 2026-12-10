-- Visão lobby_status mais leve (progresso, item da visão; travamentos de 11/11 e 13/11).
--
-- A contagem de inscritos e fila lia `inscricao` com as permissões de quem chama (a visão é
-- security_invoker), e a regra de leitura de `inscricao` (pode_ver_lobby, que procura o lobby
-- de novo) rodava para cada inscrição já feita: 3.466 chamadas por consulta em 17/11, ~810 ms
-- dos 856 ms da contagem de lobbies abertos, crescendo a cada inscrição.
--
-- Agora a contagem sai de uma função security definer que só conta no índice (inscricao_lobby).
-- Mesmo resultado: a função só é chamada para o lobby que passou pela regra de leitura de
-- `lobby`, e essa regra é a mesma do pode_ver_lobby. Nenhuma outra coluna muda.

create function lobby_contagem(p_lobby uuid, out inscritos bigint, out na_fila bigint)
language sql stable security definer set search_path = public as $$
  select count(*) filter (where situacao = 'grid'),
         count(*) filter (where situacao = 'fila')
  from inscricao where lobby_id = p_lobby
$$;
revoke execute on function lobby_contagem(uuid) from public, anon;
grant  execute on function lobby_contagem(uuid) to authenticated;

CREATE OR REPLACE VIEW public.lobby_status WITH (security_invoker = true) AS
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
    (l.horario_largada > l.horario_original) AS adiado,
    lobby_tem_codigo(l.id) AS codigo_informado,
        CASE
            WHEN (l.estado = 'cancelado'::estado_lobby) THEN 'cancelado'::text
            WHEN (l.estado = 'publicado'::estado_lobby) THEN 'publicado'::text
            WHEN (l.encerrado_em IS NOT NULL) THEN 'encerrado'::text
            WHEN (s.sem_prazo AND (now() >= lobby_encerra_em(l.*))) THEN 'encerrado'::text
            WHEN ((NOT s.sem_prazo) AND (now() >= (l.horario_largada + ((param('prazo_resultado_horas'::text))::double precision * '01:00:00'::interval)))) THEN 'com_supervisor'::text
            WHEN ((NOT s.sem_prazo) AND (now() >= (l.horario_largada + ((param('duracao_na_pista_min'::text))::double precision * '00:01:00'::interval)))) THEN 'aguardando_resultado'::text
            WHEN (now() >= l.horario_largada) THEN 'na_pista'::text
            WHEN (c.inscritos >= l.vagas) THEN 'lotado'::text
            ELSE 'aberto'::text
        END AS status,
    l.virou_amistosa_em,
    l.sem_codigo_em,
    l.estrutura_id,
    l.estrutura_ordem,
    l.jogo,
    lobby_encerra_em(l.*) AS encerra_em
   FROM ((lobby l
     CROSS JOIN LATERAL lobby_contagem(l.id) c(inscritos, na_fila))
     CROSS JOIN LATERAL ( SELECT lobby_sem_resultado_obrigatorio(l.*) AS sem_prazo) s);

alter view lobby_status set (security_invoker = true);
