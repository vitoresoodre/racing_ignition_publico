-- Trocar o ID da PSN (ou a Gamertag, na conta do Xbox) pelo Editar perfil (seção 72, 05/11).
-- Pedido do Vitor: um piloto preencheu o ID errado no cadastro. O novo ID passa pelo mesmo
-- formato do cadastro e não pode estar em uso por outra conta confirmada; conta que nunca
-- confirmou o e-mail não segura o ID (a mesma regra do cadastro, seção 47.2a).
-- Tudo no site é ligado pelo id do piloto (PI, resultado, inscrição, registro), então nada
-- se perde; só o nome que aparece muda. Cada troca fica guardada em piloto_troca_id
-- (nunca apagada), para as contestações. Intervalo entre trocas: troca_id_psn_dias
-- (o administrador não tem intervalo e pode trocar o de qualquer piloto).

insert into parametros (chave, valor, descricao) values
  ('troca_id_psn_dias', 30,
   'Trocar o ID da PSN/Gamertag: dias mínimos entre uma troca e a seguinte do mesmo piloto (0 = sem limite; o administrador não tem limite)');

create table piloto_troca_id (
  id         bigint generated always as identity primary key,
  piloto_id  uuid not null references piloto (id) on delete cascade,
  antes      text not null,
  depois     text not null,
  feito_por  uuid,
  em         timestamptz not null default now()
);
create index piloto_troca_id_piloto on piloto_troca_id (piloto_id, em desc);

alter table piloto_troca_id enable row level security;
create policy piloto_troca_id_ler on piloto_troca_id for select to authenticated
  using (piloto_id = auth.uid() or eh_administrador());
grant select on piloto_troca_id to authenticated;
grant select on piloto_troca_id to service_role;

-- Disponível para este piloto? (o próprio ID com outra caixa conta como livre)
create function id_psn_livre_para(p_novo text, p_piloto uuid default null) returns boolean
language sql stable security definer set search_path = public as $$
  select not exists (
    select 1 from piloto p join auth.users u on u.id = p.id
    where lower(p.psn_id) = lower(btrim(p_novo)) and u.email_confirmed_at is not null
      and p.id <> coalesce(p_piloto, auth.uid())
  );
$$;
revoke execute on function id_psn_livre_para(text, uuid) from public;
revoke execute on function id_psn_livre_para(text, uuid) from anon;
grant  execute on function id_psn_livre_para(text, uuid) to authenticated;

create function trocar_id_psn(p_novo text, p_piloto uuid default null) returns text
language plpgsql security definer set search_path = public as $$
declare
  v_alvo   uuid := coalesce(p_piloto, auth.uid());
  v_admin  boolean := eh_administrador();
  v_atual  text;
  v_plat   text;
  v_novo   text;
  v_dias   numeric := coalesce(param('troca_id_psn_dias'), 0);
  v_ultima timestamptz;
  v_velha  uuid;
begin
  if auth.uid() is null then
    raise exception 'Entre na sua conta.';
  end if;
  if v_alvo <> auth.uid() and not v_admin then
    raise exception 'Só o próprio piloto troca o ID.';
  end if;

  select psn_id, plataforma into v_atual, v_plat from piloto where id = v_alvo for update;
  if v_atual is null then
    raise exception 'Piloto não encontrado.';
  end if;

  if v_plat = 'xbox' then
    v_novo := normalizar_nome_gt7(p_novo);
    if v_novo is null or v_novo !~ '^[[:alnum:]]([[:alnum:] ]{0,13}[[:alnum:]])?(#[0-9]{1,14})?$' or v_novo ~ '  ' then
      raise exception 'Gamertag inválida: de 1 a 15 caracteres, letras, números e espaço (e o número depois do #, se o Xbox mostrar).';
    end if;
  else
    v_novo := btrim(coalesce(p_novo, ''));
    if v_novo !~ '^[A-Za-z][A-Za-z0-9_-]{2,15}$' then
      raise exception 'ID da PSN inválido: de 3 a 16 caracteres, começando com letra, só letras, números, - e _.';
    end if;
  end if;

  if v_novo = v_atual then
    return v_atual;
  end if;

  if not v_admin and v_dias > 0 then
    select max(em) into v_ultima from piloto_troca_id where piloto_id = v_alvo;
    if v_ultima is not null and v_ultima > now() - make_interval(days => v_dias::int) then
      raise exception 'Você já trocou o ID em %. A próxima troca fica liberada em %.',
        to_char(v_ultima at time zone 'America/Sao_Paulo', 'DD/MM'),
        to_char((v_ultima + make_interval(days => v_dias::int)) at time zone 'America/Sao_Paulo', 'DD/MM');
    end if;
  end if;

  -- Em uso por outra conta confirmada: não troca.
  if not id_psn_livre_para(v_novo, v_alvo) then
    raise exception 'Esse ID já está em uso por outro piloto do Racing Ignition.';
  end if;
  -- Preso numa conta que nunca confirmou o e-mail: a conta velha sai (seção 47.2a).
  select p.id into v_velha from piloto p join auth.users u on u.id = p.id
  where lower(p.psn_id) = lower(v_novo) and u.email_confirmed_at is null and p.id <> v_alvo;
  if v_velha is not null and not apagar_conta_nao_confirmada(v_velha) then
    raise exception 'Esse ID já está em uso por outro piloto do Racing Ignition.';
  end if;

  begin
    update piloto set psn_id = v_novo where id = v_alvo;
  exception when unique_violation then
    raise exception 'Esse ID já está em uso por outro piloto do Racing Ignition.';
  end;
  -- O metadata do cadastro acompanha (backup e telas do administrador).
  update auth.users set raw_user_meta_data = coalesce(raw_user_meta_data, '{}') || jsonb_build_object('psn_id', v_novo)
  where id = v_alvo;

  insert into piloto_troca_id (piloto_id, antes, depois, feito_por) values (v_alvo, v_atual, v_novo, auth.uid());
  return v_novo;
end $$;
revoke execute on function trocar_id_psn(text, uuid) from public;
revoke execute on function trocar_id_psn(text, uuid) from anon;
grant  execute on function trocar_id_psn(text, uuid) to authenticated;

-- Quando foi a última troca e quando libera a próxima (para a tela).
create function troca_id_psn_situacao(p_piloto uuid default null) returns jsonb
language sql stable security definer set search_path = public as $$
  select jsonb_build_object(
    'ultima', u.em,
    'libera_em', case when eh_administrador() or coalesce(param('troca_id_psn_dias'), 0) <= 0 or u.em is null then null
                      else u.em + make_interval(days => param('troca_id_psn_dias')::int) end)
  from (select max(em) as em from piloto_troca_id
        where piloto_id = coalesce(p_piloto, auth.uid())
          and (coalesce(p_piloto, auth.uid()) = auth.uid() or eh_administrador())) u;
$$;
revoke execute on function troca_id_psn_situacao(uuid) from public;
revoke execute on function troca_id_psn_situacao(uuid) from anon;
grant  execute on function troca_id_psn_situacao(uuid) to authenticated;
