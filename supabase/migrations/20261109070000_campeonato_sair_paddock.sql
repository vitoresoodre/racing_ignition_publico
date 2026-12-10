-- Campeonato: quem sai do paddock (ou é removido) perde a inscrição nos campeonatos do paddock que
-- não são abertos a todos (seção 38.14, 09/11).
--
-- Desde a v2.57.0 a inscrição já põe o piloto no grid das etapas. Ao sair do paddock,
-- paddock_tirar_dos_lobbies tira o piloto dos grids, mas a inscrição ficava: o campeonato contava a
-- vaga como ocupada (16/16) com 15 no grid, e quem se inscrevia ia para a reserva à toa.
-- Agora, ao apagar a linha de paddock_membro, a inscrição nos campeonatos 'membros' e 'apoiadores'
-- com as inscrições abertas é cancelada (o gatilho campeonato_inscricao_grid sobe a reserva).
-- Depois de fechadas as inscrições nada muda, como no cancelar_inscricao_campeonato.

create function paddock_membro_sair_campeonato() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  c campeonato;
begin
  for c in
    select cp.* from campeonato cp
    join campeonato_inscricao ci on ci.campeonato_id = cp.id and ci.piloto_id = old.piloto_id
    where cp.paddock_id = old.paddock_id and cp.acesso <> 'aberto'
      and cp.inscricoes_fechadas_em is null and cp.encerrado_em is null
  loop
    delete from campeonato_inscricao where campeonato_id = c.id and piloto_id = old.piloto_id;
    insert into notificacao (usuario_id, tipo, paddock_id, texto)
    values (old.piloto_id, 'campeonato', c.paddock_id,
            format('🏆 "%s": como você não faz mais parte do paddock, a sua inscrição foi cancelada.', c.nome));
  end loop;
  return old;
end
$$;

create trigger paddock_membro_sair_campeonato after delete on paddock_membro
  for each row execute function paddock_membro_sair_campeonato();

revoke execute on function paddock_membro_sair_campeonato() from public, anon, authenticated;

-- Quem já saiu do paddock e ficou inscrito (Copa GOJIRA, 09/11): cancela agora, sem aviso.
delete from campeonato_inscricao ci
using campeonato c
where c.id = ci.campeonato_id and c.acesso <> 'aberto'
  and c.inscricoes_fechadas_em is null and c.encerrado_em is null
  and not exists (select 1 from paddock_membro pm where pm.paddock_id = c.paddock_id and pm.piloto_id = ci.piloto_id);
