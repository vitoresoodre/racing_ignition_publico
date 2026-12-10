-- Racing Ignition — tudo exige login
--
-- Ranking e perfis deixam de ser públicos: quem não entrou na conta não lê
-- nada pela API. Sobra para visitantes só o necessário ao cadastro: saber se
-- um ID da PSN já tem conta (psn_disponivel), sem expor a tabela de pilotos.

revoke select on piloto, historico_pi         from anon;
revoke select on ranking                      from anon;
revoke execute on function perfil_corridas(uuid)  from anon;
revoke execute on function param(text)            from anon;
revoke execute on function lobby_tem_codigo(uuid) from anon;

create function psn_disponivel(p_psn text) returns boolean
language sql stable security definer set search_path = public as $$
  select not exists (select 1 from piloto where lower(psn_id) = lower(trim(p_psn)));
$$;

revoke execute on function psn_disponivel(text) from public;
grant  execute on function psn_disponivel(text) to anon, authenticated;
