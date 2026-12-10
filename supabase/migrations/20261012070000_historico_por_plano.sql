-- Racing Ignition — histórico de corridas por plano (12/10, item 1 da fila dos planos; seção 29.2a)
--
-- Em Minhas corridas → Participei → Resultados, cada plano vê um tanto do próprio histórico:
-- Piloto as últimas 30 corridas, Plus as últimas 60, Elite e Líder todas. Como as outras cotas,
-- só vale com modulo_planos = 1 (hoje 0: todos veem tudo) e nunca para o administrador.
-- Os números do resumo e o perfil não mudam.
--
-- 1. Parâmetros historico_corridas_piloto e historico_corridas_plus (sem parâmetro = tudo).
-- 2. minhas_corridas_lista(): a mesma lista de 20261005010000_historico_amistosas.sql, cortada
--    nas mais recentes pelo limite do plano.

insert into parametros (chave, valor, descricao) values
  ('historico_corridas_piloto', 30, 'Quantas corridas do próprio histórico o plano Piloto vê em Minhas corridas'),
  ('historico_corridas_plus', 60, 'Quantas corridas do próprio histórico o plano Plus vê em Minhas corridas');

create or replace function minhas_corridas_lista()
returns table (
  corrida_id        uuid,
  tipo_final        tipo_corrida,
  categoria         text,
  lobby_id          uuid,
  lobby_nome        text,
  pista             text,
  horario_largada   timestamptz,
  posicao           smallint,
  status            status_resultado,
  melhor_volta_ms   integer,
  delta_total       numeric,
  paddock_sigla     text,
  privado           boolean,
  volta_mais_rapida boolean,
  encerrado         boolean,
  inscritos         bigint
)
language sql stable security definer set search_path = public as $$
  select * from (
  select pc.corrida_id, pc.tipo_final, pc.categoria, pc.lobby_id, pc.lobby_nome, pc.pista,
         pc.horario_largada, pc.posicao, pc.status, pc.melhor_volta_ms, pc.delta_total,
         pc.paddock_sigla, pc.privado, pc.volta_mais_rapida, false, null::bigint
  from perfil_corridas(usuario_atual()) pc
  union all
  select null, s.tipo, s.categoria,
         case when v.ve then s.id end,
         case when v.ve then s.nome else format('🔒 %s · lobby privado', p.sigla) end,
         case when v.ve then s.pista end,
         s.horario_largada, null, null, null, null,
         p.sigla, not v.ve, false, true, s.inscritos
  from lobby_status s
  left join paddock p on p.id = s.paddock_id
  cross join lateral (select s.paddock_id is null or pode_ver_lobby_paddock(s.id, s.paddock_id, s.host_id) as ve) v
  where s.status = 'encerrado'
    and exists (select 1 from inscricao i where i.lobby_id = s.id and i.piloto_id = usuario_atual() and i.situacao = 'grid')
  ) x
  order by x.horario_largada desc
  -- Histórico por plano (seção 29.2a): sem cota para o plano, sem limite.
  limit (select cota_plano(usuario_atual(), 'historico_corridas')::integer)
$$;
