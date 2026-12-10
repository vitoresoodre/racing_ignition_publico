-- Racing Ignition — ajustes apontados pelos advisors do Supabase

-- search_path fixo em todas as funções (proteção contra objetos homônimos)
alter function usuario_atual()                 set search_path = public;
alter function exigir_host(lobby)              set search_path = public;
alter function travar_fila_pi()                set search_path = public;
alter function formatar_pi(numeric, boolean)   set search_path = public;

-- Últimas corridas do perfil: função pública explícita no lugar da visão com
-- direitos do dono. Mostra só estes campos (sem código da sala).
drop view perfil_corridas;

create function perfil_corridas(p_piloto uuid)
returns table (
  corrida_id      uuid,
  ordem           bigint,
  publicado_em    timestamptz,
  tipo_final      tipo_corrida,
  categoria       text,
  lobby_nome      text,
  pista           text,
  horario_largada timestamptz,
  posicao         smallint,
  status          status_resultado,
  melhor_volta_ms integer,
  delta_total     numeric,
  pi_depois       numeric
)
language sql stable security definer set search_path = public as $$
  select c.id, c.ordem, c.publicado_em, c.tipo_final, c.categoria,
         l.nome, l.pista, l.horario_largada,
         r.posicao, r.status, r.melhor_volta_ms,
         h.delta_total, h.pi_depois
  from resultado_corrida r
  join corrida c on c.id = r.corrida_id
  join lobby l on l.id = c.lobby_id
  left join historico_pi h on h.corrida_id = r.corrida_id and h.piloto_id = r.piloto_id
  where r.piloto_id = p_piloto
  order by c.ordem desc
$$;

revoke execute on function perfil_corridas(uuid) from public;
grant  execute on function perfil_corridas(uuid) to anon, authenticated;

-- RLS: auth.uid() avaliado uma vez por consulta, não por linha
drop policy leitura_host_e_grid on lobby_codigo;
create policy leitura_host_e_grid on lobby_codigo
  for select to authenticated using (
    exists (select 1 from lobby l
            where l.id = lobby_codigo.lobby_id and l.host_id = (select auth.uid()))
    or exists (select 1 from inscricao i
               where i.lobby_id = lobby_codigo.lobby_id
                 and i.piloto_id = (select auth.uid())
                 and i.situacao = 'grid')
  );

drop policy leitura_propria on notificacao;
create policy leitura_propria on notificacao
  for select to authenticated using (usuario_id = (select auth.uid()));

drop policy leitura_propria  on assinatura_push;
drop policy inclusao_propria on assinatura_push;
drop policy exclusao_propria on assinatura_push;
create policy leitura_propria on assinatura_push
  for select to authenticated using (usuario_id = (select auth.uid()));
create policy inclusao_propria on assinatura_push
  for insert to authenticated with check (usuario_id = (select auth.uid()));
create policy exclusao_propria on assinatura_push
  for delete to authenticated using (usuario_id = (select auth.uid()));
