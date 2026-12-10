-- Exclusão de conta a pedido do piloto (LGPD; Política de Privacidade, item 7).
--
-- Conta sem histórico continua sendo apagada de vez (Edge Function admin-usuarios).
-- Conta com histórico é anonimizada: os dados pessoais saem e os resultados ficam,
-- para o PI e o histórico dos outros pilotos não mudarem. O login no Auth fica,
-- com e-mail trocado e bloqueado (apagá-lo levaria o piloto junto, pelo
-- "on delete cascade" de piloto.id). As fotos do Storage e o login são tratados
-- pela Edge Function, que chama esta função antes.

alter table piloto add column removido_em timestamptz;

-- Ranking: piloto removido sai (mesma visão de 20261004010000, mais o filtro).
create or replace view ranking with (security_invoker = true) as
select
  rank() over (order by p.pi desc) as posicao,
  p.id, p.psn_id, p.pi, p.divisao, p.ultima_competitiva_em,
  p.pi_atualizado_em,
  p.avatar_caminho,
  p.banner_caminho, p.banner_fundo, p.banner_escurecer,
  rank() over (partition by p.divisao order by p.pi desc) as posicao_divisao,
  ultima_variacao_pi(p.id) as variacao
from piloto p
where p.status_pi = 'estabelecido'
  and p.removido_em is null
  and p.ultima_competitiva_em >= now() - param('janela_ranking_dias') * interval '1 day';

-- Prepara a exclusão. Retorna 'apagar' (sem histórico: a Edge Function apaga o
-- login e o piloto vai junto) ou 'anonimizado' (dados pessoais já apagados aqui).
-- Chamar de novo numa conta já anonimizada só devolve 'anonimizado'.
create function excluir_conta_piloto(p_piloto uuid) returns text
language plpgsql security definer set search_path = public as $$
declare
  p   piloto;
  v_paddock text;
  l   lobby;
  i   inscricao;
  m   paddock_membro;
begin
  select * into p from piloto where id = p_piloto for update;
  if not found then
    raise exception 'Usuário não encontrado.';
  end if;
  if p.removido_em is not null then
    return 'anonimizado';
  end if;
  if p.papel = 'administrador' then
    raise exception 'Administradores não podem ser excluídos por aqui.';
  end if;
  select nome into v_paddock from paddock where lider_id = p_piloto and estado <> 'arquivado' limit 1;
  if found then
    raise exception 'Este piloto é líder do paddock "%". Arquive o paddock antes de excluir a conta.', v_paddock;
  end if;

  -- Sem histórico: a conta é apagada inteira (o cascade leva avisos, push, convites etc.).
  if motivo_para_nao_excluir(p_piloto) is null then
    return 'apagar';
  end if;

  -- Paddocks: sai dos lobbies futuros de cada um (host passa ao líder) e deixa de ser membro.
  for m in select * from paddock_membro where piloto_id = p_piloto loop
    perform paddock_tirar_dos_lobbies(m.paddock_id, p_piloto, true);
  end loop;
  delete from paddock_membro where piloto_id = p_piloto;
  update paddock_convite set estado = 'cancelado', respondido_em = now()
  where piloto_id = p_piloto and estado = 'pendente';
  update paddock_pedido set estado = 'cancelado', respondido_em = now()
  where piloto_id = p_piloto and estado = 'pendente';

  -- Lobbies futuros em que é host: cancelados.
  for l in
    select * from lobby
    where host_id = p_piloto and estado = 'agendado' and now() < horario_largada
    for update
  loop
    update lobby set estado = 'cancelado', cancelado_por = 'sistema', cancelado_em = now() where id = l.id;
    perform notificar_lobby(l.id, array['grid', 'fila']::situacao_inscricao[], 'lobby_cancelado',
      format('"%s" foi cancelado: o host saiu do Racing Ignition.', l.nome), p_piloto);
  end loop;

  -- Lobbies futuros em que está no grid ou na fila: sai sem penalidade, e a fila sobe.
  for i in
    select ins.* from inscricao ins join lobby lo on lo.id = ins.lobby_id
    where ins.piloto_id = p_piloto and ins.situacao in ('grid', 'fila')
      and lo.estado = 'agendado' and now() < lo.horario_largada
  loop
    update inscricao set situacao = 'saiu', saiu_em = now(), gera_dns = false,
                         presenca_confirmada_em = null, confirmado_por = null
    where id = i.id;
    if i.situacao = 'grid' then
      perform promover_fila(i.lobby_id);
    end if;
  end loop;

  delete from assinatura_push where usuario_id = p_piloto;
  delete from notificacao where usuario_id = p_piloto;

  update piloto set
    psn_id         = 'Removido-' || substr(md5(p_piloto::text), 1, 6),
    nome_gt7       = 'Piloto removido',
    avatar_caminho = null,
    frase          = null,
    banner_caminho = null,
    papel          = 'piloto',
    lider_paddock  = false,
    removido_em    = now()
  where id = p_piloto;

  return 'anonimizado';
end
$$;

revoke execute on function excluir_conta_piloto(uuid) from public, anon, authenticated;
grant  execute on function excluir_conta_piloto(uuid) to service_role;
