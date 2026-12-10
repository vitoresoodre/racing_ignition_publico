-- Racing Ignition — tela Usuários com filtros
--
-- A tela deixa de carregar todas as contas: abre com os contadores de cada
-- filtro (admin_resumo_usuarios) e busca só o filtro escolhido ou o texto
-- digitado (admin_buscar_usuarios), no máximo p_limite por vez.
-- admin_listar_usuarios continua existindo (versões antigas do site).

create function admin_resumo_usuarios()
returns table (todos bigint, email_pendente bigint, comissarios bigint, administradores bigint,
               lideres bigint, nunca_entraram bigint, novos bigint)
language plpgsql stable security definer set search_path = public as $$
begin
  if not eh_administrador() then
    raise exception 'Só administradores podem ver os usuários.';
  end if;
  return query
  select count(*),
         count(*) filter (where u.email_confirmed_at is null),
         count(*) filter (where p.papel = 'supervisor'),
         count(*) filter (where p.papel = 'administrador'),
         count(*) filter (where p.lider_paddock),
         count(*) filter (where u.last_sign_in_at is null),
         count(*) filter (where p.criado_em >= now() - interval '7 days')
  from piloto p
  join auth.users u on u.id = p.id;
end
$$;

-- p_filtro: todos, email_pendente, comissarios, administradores, lideres, nunca_entraram, novos.
-- p_busca: parte do ID da PSN ou do e-mail (vale junto com o filtro).
create function admin_buscar_usuarios(p_filtro text default 'todos', p_busca text default null,
                                      p_limite integer default 50)
returns table (
  id uuid, psn_id text, email text, papel papel_usuario, pi numeric, status_pi status_pi,
  corridas_competitivas integer, criado_em timestamptz, email_confirmado boolean, ultimo_acesso timestamptz,
  lider_paddock boolean
)
language plpgsql stable security definer set search_path = public as $$
declare
  -- _ e % são comuns no ID da PSN: valem como letras, não como curinga.
  v_busca text := replace(replace(nullif(btrim(coalesce(p_busca, '')), ''), '%', '\%'), '_', '\_');
begin
  if not eh_administrador() then
    raise exception 'Só administradores podem ver os usuários.';
  end if;
  return query
  select p.id, p.psn_id, u.email::text, p.papel, p.pi, p.status_pi, p.corridas_competitivas,
         p.criado_em, u.email_confirmed_at is not null, u.last_sign_in_at, p.lider_paddock
  from piloto p
  join auth.users u on u.id = p.id
  where case coalesce(p_filtro, 'todos')
          when 'email_pendente'  then u.email_confirmed_at is null
          when 'comissarios'     then p.papel = 'supervisor'
          when 'administradores' then p.papel = 'administrador'
          when 'lideres'         then p.lider_paddock
          when 'nunca_entraram'  then u.last_sign_in_at is null
          when 'novos'           then p.criado_em >= now() - interval '7 days'
          else true
        end
    and (v_busca is null
         or p.psn_id ilike '%' || v_busca || '%'
         or u.email ilike '%' || v_busca || '%')
  order by p.criado_em desc
  limit least(greatest(coalesce(p_limite, 50), 1), 200);
end
$$;

revoke execute on function admin_resumo_usuarios()                   from public, anon;
grant  execute on function admin_resumo_usuarios()                   to authenticated;
revoke execute on function admin_buscar_usuarios(text, text, integer) from public, anon;
grant  execute on function admin_buscar_usuarios(text, text, integer) to authenticated;
