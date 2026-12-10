-- Campeonato só de apoiadores: quem deixa de poder correr (deixou de ser apoiador ou de ser
-- moderador, sem ser apoiador) perde a inscrição (seção 38.14, 09/11).
--
-- Complementa 20261109070000_campeonato_sair_paddock.sql (saída do paddock). Vale só com as
-- inscrições abertas; o gatilho campeonato_inscricao_grid tira dos grids e sobe a reserva.
-- Quem pode correr é o mesmo do lobby exclusivo: pode_correr_exclusivo (líder, moderadores,
-- apoiadores e o administrador).

create function paddock_membro_apoio_campeonato() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  c campeonato;
begin
  if pode_correr_exclusivo(new.paddock_id, new.piloto_id) then
    return new;
  end if;
  for c in
    select cp.* from campeonato cp
    join campeonato_inscricao ci on ci.campeonato_id = cp.id and ci.piloto_id = new.piloto_id
    where cp.paddock_id = new.paddock_id and cp.acesso = 'apoiadores'
      and cp.inscricoes_fechadas_em is null and cp.encerrado_em is null
  loop
    delete from campeonato_inscricao where campeonato_id = c.id and piloto_id = new.piloto_id;
    insert into notificacao (usuario_id, tipo, paddock_id, texto)
    values (new.piloto_id, 'campeonato', c.paddock_id,
            format('🏆 "%s": o campeonato é só para os apoiadores do paddock e você não é mais apoiador, então a sua inscrição foi cancelada.', c.nome));
  end loop;
  return new;
end
$$;

create trigger paddock_membro_apoio_campeonato after update of apoiador_em, papel on paddock_membro
  for each row
  when (old.apoiador_em is distinct from new.apoiador_em or old.papel is distinct from new.papel)
  execute function paddock_membro_apoio_campeonato();

revoke execute on function paddock_membro_apoio_campeonato() from public, anon, authenticated;

-- Quem já está inscrito num campeonato de apoiadores aberto sem poder correr: cancela agora, sem aviso.
delete from campeonato_inscricao ci
using campeonato c
where c.id = ci.campeonato_id and c.acesso = 'apoiadores'
  and c.inscricoes_fechadas_em is null and c.encerrado_em is null
  and not pode_correr_exclusivo(c.paddock_id, ci.piloto_id);
