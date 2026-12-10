-- Racing Ignition — administrador gerencia os usuários
--
-- A tela Usuários (só administrador) lista todas as contas com e-mail e
-- situação do login. Incluir e excluir contas passam pela Edge Function
-- admin-usuarios, que usa a chave de serviço do Auth; mudar o perfil continua
-- em definir_supervisor.

create function eh_administrador() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from piloto where id = auth.uid() and papel = 'administrador');
$$;

-- Todas as contas, com os dados do login (só administrador).
create function admin_listar_usuarios()
returns table (
  id uuid, psn_id text, email text, papel papel_usuario, pi numeric, status_pi status_pi,
  corridas_competitivas integer, criado_em timestamptz, email_confirmado boolean, ultimo_acesso timestamptz
)
language plpgsql stable security definer set search_path = public as $$
begin
  if not eh_administrador() then
    raise exception 'Só administradores podem ver os usuários.';
  end if;
  return query
  select p.id, p.psn_id, u.email::text, p.papel, p.pi, p.status_pi, p.corridas_competitivas,
         p.criado_em, u.email_confirmed_at is not null, u.last_sign_in_at
  from piloto p
  join auth.users u on u.id = p.id
  order by p.criado_em desc;
end
$$;

-- Motivo que impede excluir a conta, ou null se pode excluir. Conta com
-- histórico (lobbies, inscrições, resultados, PI) fica: apagar quebraria o
-- histórico e o PI dos outros pilotos.
create function motivo_para_nao_excluir(p_piloto uuid) returns text
language plpgsql stable security definer set search_path = public as $$
declare
  v_papel papel_usuario;
begin
  select papel into v_papel from piloto where id = p_piloto;
  if not found then return 'Usuário não encontrado.'; end if;
  if v_papel = 'administrador' then return 'Administradores não podem ser excluídos por aqui.'; end if;
  if exists (select 1 from lobby where host_id = p_piloto)
     or exists (select 1 from inscricao where piloto_id = p_piloto)
     or exists (select 1 from corrida where publicado_por = p_piloto)
     or exists (select 1 from resultado_corrida where piloto_id = p_piloto)
     or exists (select 1 from historico_pi where piloto_id = p_piloto)
     or exists (select 1 from log_edicao_resultado where usuario_id = p_piloto) then
    return 'Este piloto já tem histórico (lobbies, inscrições ou resultados). Excluir quebraria o histórico e o PI dos outros pilotos.';
  end if;
  return null;
end
$$;

revoke execute on function eh_administrador()                from public, anon;
grant  execute on function eh_administrador()                to authenticated, service_role;
revoke execute on function admin_listar_usuarios()           from public, anon;
grant  execute on function admin_listar_usuarios()           to authenticated;
revoke execute on function motivo_para_nao_excluir(uuid)     from public, anon, authenticated;
grant  execute on function motivo_para_nao_excluir(uuid)     to service_role;
