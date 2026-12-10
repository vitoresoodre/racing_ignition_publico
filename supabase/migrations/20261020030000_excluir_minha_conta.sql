-- Excluir minha conta pelas Configurações (seção 28.1, 20/10, pedido do Vitor).
-- O piloto pede a exclusão (com a senha, conferida no site); a conta fica parada por 15 dias
-- (`exclusao_conta_dias`), em que ele pode reativar ao entrar; depois, a Edge Function `excluir-contas`
-- (chamada pelo banco uma vez por dia) faz a mesma exclusão do administrador (seção 28): apaga a conta
-- sem histórico ou anonimiza a com histórico.
--
-- 1. piloto.exclusao_pedida_em (null = conta normal).
-- 2. pedir_exclusao_conta(): recusa administrador, líder de paddock e host de lobby que ainda não largou;
--    tira o piloto do grid e da fila dos lobbies que não largaram (sem DNS; a fila sobe).
-- 3. reativar_conta(): dentro do prazo, a conta volta ao normal.
-- 4. Enquanto a exclusão estiver pedida, não entra em grid nem fila (gatilho em inscricao).
-- 5. contas_para_excluir() e vigiar_exclusoes() (pg_cron, 1x por dia) para a Edge Function.

insert into parametros (chave, valor, descricao) values
  ('exclusao_conta_dias', 15, 'Excluir minha conta (seção 28.1): dias para reativar antes da exclusão de vez')
on conflict (chave) do nothing;

alter table piloto add column exclusao_pedida_em timestamptz;

-- ---------------------------------------------------------------------------
-- Pedir e reativar
-- ---------------------------------------------------------------------------

create function pedir_exclusao_conta() returns timestamptz
language plpgsql security definer set search_path = public as $$
declare
  v_eu      uuid := auth.uid();
  p         piloto;
  v_paddock text;
  v_lobby   text;
  i         inscricao;
begin
  select * into p from piloto where id = v_eu for update;
  if not found then
    raise exception 'Entre na sua conta.';
  end if;
  if p.removido_em is not null then
    raise exception 'Esta conta já foi excluída.';
  end if;
  if p.exclusao_pedida_em is not null then
    return p.exclusao_pedida_em + param('exclusao_conta_dias') * interval '1 day';
  end if;
  if p.papel = 'administrador' then
    raise exception 'A conta de administrador não pode ser excluída por aqui.';
  end if;
  select nome into v_paddock from paddock where lider_id = v_eu and estado <> 'arquivado' limit 1;
  if found then
    raise exception 'Você é líder do paddock "%". Fale com a organização para passar a liderança antes de excluir a conta.', v_paddock;
  end if;
  select nome into v_lobby from lobby
  where host_id = v_eu and estado = 'agendado' and now() < horario_largada
  order by horario_largada limit 1;
  if found then
    raise exception 'Você é o host de "%". Cancele o lobby ou passe o host antes de excluir a conta.', v_lobby;
  end if;

  -- Sai do grid e da fila dos lobbies que ainda não largaram, sem DNS; a fila sobe.
  for i in
    select ins.* from inscricao ins join lobby lo on lo.id = ins.lobby_id
    where ins.piloto_id = v_eu and ins.situacao in ('grid', 'fila')
      and lo.estado = 'agendado' and now() < lo.horario_largada
  loop
    update inscricao set situacao = 'saiu', saiu_em = now(), gera_dns = false,
                         presenca_confirmada_em = null, confirmado_por = null
    where id = i.id;
    if i.situacao = 'grid' then
      perform promover_fila(i.lobby_id);
    end if;
  end loop;

  update piloto set exclusao_pedida_em = now() where id = v_eu;
  return now() + param('exclusao_conta_dias') * interval '1 day';
end $$;

create function reativar_conta() returns void
language plpgsql security definer set search_path = public as $$
declare
  p piloto;
begin
  select * into p from piloto where id = auth.uid() for update;
  if not found then
    raise exception 'Entre na sua conta.';
  end if;
  if p.exclusao_pedida_em is null then
    return;
  end if;
  if p.removido_em is not null or now() >= p.exclusao_pedida_em + param('exclusao_conta_dias') * interval '1 day' then
    raise exception 'O prazo para reativar a conta acabou.';
  end if;
  update piloto set exclusao_pedida_em = null where id = p.id;
end $$;

revoke execute on function pedir_exclusao_conta() from public, anon;
grant  execute on function pedir_exclusao_conta() to authenticated;
revoke execute on function reativar_conta() from public, anon;
grant  execute on function reativar_conta() to authenticated;

-- ---------------------------------------------------------------------------
-- Conta parada não entra em lobby
-- ---------------------------------------------------------------------------

create function barrar_conta_em_exclusao() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.situacao in ('grid', 'fila')
     and (tg_op = 'INSERT' or old.situacao is distinct from new.situacao)
     and exists (select 1 from piloto where id = new.piloto_id and exclusao_pedida_em is not null) then
    raise exception 'Sua conta está com a exclusão pedida. Reative a conta para voltar a correr.';
  end if;
  return new;
end $$;

revoke execute on function barrar_conta_em_exclusao() from public, anon, authenticated;

create trigger inscricao_conta_em_exclusao before insert or update of situacao on inscricao
  for each row execute function barrar_conta_em_exclusao();

-- ---------------------------------------------------------------------------
-- Exclusão de vez, depois do prazo (Edge Function excluir-contas)
-- ---------------------------------------------------------------------------

create function contas_para_excluir(p_limite integer default 50) returns setof uuid
language sql stable security definer set search_path = public as $$
  select id from piloto
  where exclusao_pedida_em is not null and removido_em is null
    and now() >= exclusao_pedida_em + param('exclusao_conta_dias') * interval '1 day'
  order by exclusao_pedida_em
  limit p_limite
$$;

revoke execute on function contas_para_excluir(integer) from public, anon, authenticated;
grant  execute on function contas_para_excluir(integer) to service_role;

create function vigiar_exclusoes() returns void
language plpgsql security definer set search_path = public as $$
begin
  if exists (select 1 from contas_para_excluir(1)) then
    perform chamar_funcao_edge('excluir-contas');
  end if;
end $$;

revoke execute on function vigiar_exclusoes() from public, anon, authenticated;

select cron.schedule('racing-ignition-excluir-contas', '29 7 * * *', 'select public.vigiar_exclusoes()');
