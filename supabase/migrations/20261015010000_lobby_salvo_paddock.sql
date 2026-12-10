-- Racing Ignition — lobbies salvos do líder divididos com os moderadores (15/10; item 6 da fila dos
-- planos, seção 37.9 da especificação)
--
-- `lobbies_salvos_do_paddock()`: os moldes que o líder salvou para um paddock (onde = o paddock)
-- aparecem no "Usar modelo" dos moderadores desse paddock que têm a permissão "criar_lobby".
-- O moderador só usa: renomear e excluir continuam só do dono. Não há tabela nova; o molde segue
-- sendo do líder e conta no limite dele (só os mais antigos, até o limite do plano do líder, podem
-- ser usados, como em `meus_lobbies_salvos`). Paddock suspenso ou arquivado não divide nada.

create function lobbies_salvos_do_paddock()
returns table (id uuid, nome text, tipo tipo_corrida, nome_lobby text, pista text, regiao text, categoria text,
               carro text, bop boolean, vagas smallint, configuracoes jsonb, paddock_id uuid, formato_time text,
               criado_em timestamptz, pode_usar boolean, lider_psn text, paddock_sigla text, paddock_nome text)
language sql stable security definer set search_path = public as $$
  with do_lider as (
    -- Ordem de todos os moldes do líder: o limite do plano conta por eles, não só pelos do paddock.
    select s.*, row_number() over (partition by s.piloto_id order by s.criado_em, s.id) as ordem
    from lobby_salvo s
    where s.piloto_id in (select p.lider_id from paddock p
                          join paddock_membro m on m.paddock_id = p.id
                          where m.piloto_id = auth.uid() and m.papel = 'moderador')
  )
  select s.id, s.nome, s.tipo, s.nome_lobby, s.pista, s.regiao, s.categoria, s.carro, s.bop, s.vagas,
         s.configuracoes, s.paddock_id, s.formato_time, s.criado_em,
         (eh_administrador() or coalesce(param('modulo_lobby_salvo'), 0) >= 1)
           and (limite_lobby_salvo(p.lider_id) is null or s.ordem <= limite_lobby_salvo(p.lider_id)),
         l.psn_id, p.sigla, p.nome
  from do_lider s
  join paddock p on p.id = s.paddock_id and p.lider_id = s.piloto_id and p.estado = 'ativo'
  join paddock_membro m on m.paddock_id = p.id and m.piloto_id = auth.uid()
                       and m.papel = 'moderador' and 'criar_lobby' = any (m.permissoes)
  join piloto l on l.id = p.lider_id
  order by p.sigla, s.criado_em, s.id
$$;

revoke execute on function lobbies_salvos_do_paddock() from public, anon;
grant  execute on function lobbies_salvos_do_paddock() to authenticated;
