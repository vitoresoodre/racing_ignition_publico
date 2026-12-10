-- Racing Ignition — o host fica preso ao próprio lobby
--
-- O host não sai do lobby que criou (sair = desfazer o lobby, pelo cancelar_lobby)
-- e tem a presença confirmada automaticamente sempre que está no grid, inclusive
-- depois de um adiamento, que zera as confirmações.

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
    gera_dns               = i.gera_dns or (i.situacao = 'grid' and saida_gera_dns(l, i)),
    presenca_confirmada_em = null,
    confirmado_por         = null
  where id = i.id;

  if i.situacao = 'grid' then
    perform promover_fila(p_lobby);
  end if;
end
$function$;

create function confirmar_host_automaticamente() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.situacao = 'grid' and new.presenca_confirmada_em is null
     and exists (select 1 from lobby where id = new.lobby_id and host_id = new.piloto_id) then
    new.presenca_confirmada_em := now();
    new.confirmado_por := 'piloto';
  end if;
  return new;
end
$$;

revoke execute on function confirmar_host_automaticamente() from public, anon, authenticated;

create trigger inscricao_host_confirmado
  before insert or update on inscricao
  for each row execute function confirmar_host_automaticamente();

-- Lobbies já abertos: confirma o host que está no grid.
update inscricao i set presenca_confirmada_em = now(), confirmado_por = 'piloto'
from lobby l
where l.id = i.lobby_id and l.host_id = i.piloto_id and l.estado = 'agendado'
  and i.situacao = 'grid' and i.presenca_confirmada_em is null;
