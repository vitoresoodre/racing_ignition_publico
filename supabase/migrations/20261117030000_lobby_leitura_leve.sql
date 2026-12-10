-- Visão lobby_status mais leve, parte 2 (a parte 1 é a 20261117020000_lobby_status_contagem_leve.sql).
--
-- A regra de leitura de `lobby` chamava pode_ver_lobby_paddock para cada lobby de paddock, e ela
-- chama eh_membro_ativo, eh_administrador, ve_modulo_paddock e ve_modulo_paddock_de, cada uma
-- lendo auth.uid() e o banco de novo (~0,75 ms por lobby; ~42 ms dos lobbies de paddock em 17/11,
-- crescendo com o número de lobbies).
--
-- Agora a regra começa por "o paddock está entre os que eu enxergo", uma lista calculada uma vez
-- por consulta (subconsulta sem ligação com a linha). A lista é exatamente a soma de duas partes
-- de pode_ver_lobby_paddock:
--   eh_membro_ativo(p)                       -> administrador (todos) ou membro de p ativo
--   ve_modulo_paddock() and p ativo          -> todos os ativos, para quem enxerga o Paddock
-- As outras duas (host do lobby, no grid do lobby) dependem da linha e continuam na
-- pode_ver_lobby_paddock, chamada só quando o paddock não está na lista. Quem vê o quê não muda.

create function paddocks_que_vejo() returns setof uuid
language sql stable security definer set search_path = public as $$
  select p.id from paddock p where eh_administrador()
  union
  select m.paddock_id from paddock_membro m join paddock p on p.id = m.paddock_id
  where m.piloto_id = auth.uid() and p.estado = 'ativo'
  union
  select p.id from paddock p where p.estado = 'ativo' and ve_modulo_paddock()
$$;
revoke execute on function paddocks_que_vejo() from public, anon;
grant  execute on function paddocks_que_vejo() to authenticated;

drop policy leitura on lobby;
create policy leitura on lobby for select to authenticated
  using (paddock_id is null
         or paddock_id in (select paddocks_que_vejo())
         or pode_ver_lobby_paddock(id, paddock_id, host_id));
