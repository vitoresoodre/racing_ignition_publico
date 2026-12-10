-- Saída do grid: janela do DNS em 15 min e saída livre com fila (seção 5.1b), pedido do Vitor em 06/11.
--
-- 1. Quem sai do grid de uma competitiva só leva DNS a partir de 15 min antes da largada (era 30).
--    A confirmação de presença continua abrindo 30 min antes, e quem sobe da fila a menos de 30 min
--    continua isento (isencao_fila_min_antes não muda).
-- 2. Quem sai por vontade própria com alguém na fila (da mesma classe, no multiclasse) não leva DNS:
--    a vaga vai para o 1º da fila. Vale para o "Sair do grid" e para a saída do paddock.
--    Não vale para quem perde a vaga 5 min antes por não confirmar (o tick() continua com o DNS),
--    nem para a Corrida 2 do lobby estruturado depois da largada da Corrida 1 (seção 61.3).

update parametros set valor = 15 where chave = 'saida_sem_penalidade_min_antes';

-- Tem alguém na fila que pode ficar com a vaga de quem sai?
create function saida_tem_fila(l lobby, i inscricao) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (
    select 1 from inscricao f
    where f.lobby_id = l.id and f.situacao = 'fila' and f.id <> i.id
      and (not lobby_eh_multiclasse(l.configuracoes) or f.classe is not distinct from i.classe))
$$;

revoke execute on function saida_tem_fila(lobby, inscricao) from public, anon, authenticated;

-- Saída por vontade própria vira DNS? A regra do horário (saida_gera_dns), menos quando tem fila.
create function saida_voluntaria_gera_dns(l lobby, i inscricao) returns boolean
language sql stable security definer set search_path = public as $$
  select saida_gera_dns(l, i)
     and (not saida_tem_fila(l, i)
          -- Lobby estruturado: depois da largada da Corrida 1, sair da 2 continua dando DNS.
          or exists (select 1 from lobby c
                     where l.estrutura_ordem > 1 and c.estrutura_id = l.estrutura_id
                       and c.estrutura_ordem = 1 and c.fechado_em is not null))
$$;

revoke execute on function saida_voluntaria_gera_dns(lobby, inscricao) from public, anon, authenticated;

CREATE OR REPLACE FUNCTION public.sair_lobby(p_lobby uuid)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_usuario uuid  := usuario_atual();
  l         lobby := travar_lobby_aberto(p_lobby);
  i         inscricao;
begin
  -- O host não sai do próprio lobby: para sair, desfaz (cancela) o lobby.
  if v_usuario = l.host_id then
    raise exception 'O host não pode sair do próprio lobby. Para sair, desfaça o lobby.';
  end if;

  select * into i from inscricao
  where lobby_id = p_lobby and piloto_id = v_usuario and situacao in ('grid', 'fila');
  if not found then
    raise exception 'Você não está neste lobby.';
  end if;

  update inscricao set
    situacao               = 'saiu',
    saiu_em                = now(),
    gera_dns               = i.gera_dns or (i.situacao = 'grid' and saida_voluntaria_gera_dns(l, i)),
    presenca_confirmada_em = null,
    confirmado_por         = null
  where id = i.id;

  if i.situacao = 'grid' then
    perform promover_fila(p_lobby);
  end if;
end
$function$;

CREATE OR REPLACE FUNCTION public.paddock_tirar_dos_lobbies(p_paddock uuid, p_piloto uuid, p_saida_normal boolean)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  l lobby;
  i inscricao;
begin
  for l in
    select * from lobby
    where paddock_id = p_paddock and estado = 'agendado' and now() < horario_largada
    order by horario_largada
    for update
  loop
    if l.host_id = p_piloto then
      perform paddock_passar_host_ao_lider(l.id);
      continue;
    end if;

    select * into i from inscricao
    where lobby_id = l.id and piloto_id = p_piloto and situacao in ('grid', 'fila');
    if not found then
      continue;
    end if;

    update inscricao set
      situacao               = (case when p_saida_normal then 'saiu' else 'removido' end)::situacao_inscricao,
      saiu_em                = now(),
      gera_dns               = i.gera_dns or (p_saida_normal and i.situacao = 'grid' and saida_voluntaria_gera_dns(l, i)),
      presenca_confirmada_em = null,
      confirmado_por         = null
    where id = i.id;

    if i.situacao = 'grid' then
      perform promover_fila(l.id);
    end if;
  end loop;
end
$function$;
