-- Conta que nunca confirmou o e-mail não segura o ID da PSN (ou a Gamertag) (seção 47.2a, 27/10, pedido do Vitor).
-- Quem erra o e-mail no cadastro não consegue abrir a conta e, ao tentar de novo, dava com
-- "Esse ID da PSN já tem conta". Agora:
--   1. psn_disponivel ignora as contas sem e-mail confirmado;
--   2. o cadastro novo com o mesmo ID apaga a conta velha não confirmada (criar_piloto);
--   3. a limpeza diária apaga as contas não confirmadas depois de limpeza_contas_nao_confirmadas_dias (3).
-- Conta sem e-mail confirmado não entra no site, então não tem histórico; apagar o usuário do
-- Auth leva junto o piloto (on delete cascade) e o aceite dos termos.

insert into parametros (chave, valor, descricao) values
  ('limpeza_contas_nao_confirmadas_dias', 3,
   'Limpeza diária: conta que nunca confirmou o e-mail é apagada depois de tantos dias, liberando o ID (0 = não apaga)');

-- Apaga uma conta que nunca confirmou o e-mail. Devolve false se ela não existe, já foi
-- confirmada ou tem algo que a prende (nesse caso não apaga nada).
create function apagar_conta_nao_confirmada(p_id uuid) returns boolean
language plpgsql security definer set search_path = public as $$
begin
  delete from auth.users where id = p_id and email_confirmed_at is null;
  return found;
exception when foreign_key_violation or restrict_violation then
  return false;
end
$$;
revoke execute on function apagar_conta_nao_confirmada(uuid) from public;
revoke execute on function apagar_conta_nao_confirmada(uuid) from anon;
revoke execute on function apagar_conta_nao_confirmada(uuid) from authenticated;

create or replace function psn_disponivel(p_psn text) returns boolean
language sql stable security definer set search_path = public as $$
  select not exists (
    select 1 from piloto p join auth.users u on u.id = p.id
    where lower(p.psn_id) = lower(trim(p_psn)) and u.email_confirmed_at is not null
  );
$$;

create or replace function criar_piloto() returns trigger
language plpgsql security definer set search_path = public as $$
declare
  v_ate  timestamptz;
  v_xbox boolean := coalesce(new.raw_user_meta_data ->> 'plataforma', 'psn') = 'xbox';
  v_ea   text    := normalizar_nome_gt7(new.raw_user_meta_data ->> 'ea_id');
  v_id   text;
  v_velha uuid;
begin
  v_id := case when v_xbox then normalizar_nome_gt7(new.raw_user_meta_data ->> 'psn_id')
               else trim(new.raw_user_meta_data ->> 'psn_id') end;

  -- O ID preso numa conta que nunca confirmou o e-mail fica livre: a conta velha sai.
  select p.id into v_velha from piloto p join auth.users u on u.id = p.id
  where lower(p.psn_id) = lower(v_id) and u.email_confirmed_at is null and p.id <> new.id;
  if v_velha is not null and not apagar_conta_nao_confirmada(v_velha) then
    raise exception 'Esse ID já tem conta no Racing Ignition.';
  end if;

  if v_xbox then
    -- Xbox (seção 62.8): Gamertag no lugar do ID da PSN, sem nome no GT7, com o EA ID.
    if coalesce(param('modulo_f1'), 0) < 1 then
      raise exception 'O cadastro pelo Xbox ainda não está liberado.';
    end if;
    if v_ea is null or char_length(v_ea) not between 2 and 30 or v_ea ~ '[;,[:cntrl:]]' then
      raise exception 'Informe o seu EA ID (de 2 a 30 caracteres, sem vírgula).';
    end if;
    insert into piloto (id, psn_id, nome_gt7, pi, plataforma, ea_id)
    values (new.id, v_id, null, param('pi_entrada'), 'xbox', v_ea);
  else
    insert into piloto (id, psn_id, nome_gt7, pi)
    values (new.id, v_id, normalizar_nome_gt7(new.raw_user_meta_data ->> 'nome_gt7'), param('pi_entrada'));
  end if;

  if coalesce((new.raw_user_meta_data ->> 'aceite_termos')::boolean, false) then
    insert into aceite_termos (piloto_id, termos_versao, privacidade_versao, origem)
    values (new.id, param('termos_versao'), param('privacidade_versao'), 'cadastro');
  elsif not coalesce((new.raw_user_meta_data ->> 'criado_pelo_admin')::boolean, false) then
    raise exception 'Para criar a conta, aceite os Termos de uso e a Política de privacidade.';
  end if;

  -- Teste grátis do Plus (seção 29.7): só quem se cadastra pelo site.
  if coalesce(param('modulo_teste_plus'), 0) >= 1
     and not coalesce((new.raw_user_meta_data ->> 'criado_pelo_admin')::boolean, false) then
    v_ate := now() + param('teste_plus_dias') * interval '1 day';
    update piloto set plano = 'plus', plano_ate = v_ate, teste_plus_ate = v_ate where id = new.id;
  end if;
  return new;
end
$$;

create or replace function limpeza_diaria() returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  v_cron     integer := coalesce(param('limpeza_cron_dias'), 0);
  v_lidos    integer := coalesce(param('limpeza_avisos_lidos_dias'), 0);
  v_avisos   integer := coalesce(param('limpeza_avisos_dias'), 0);
  v_convites integer := coalesce(param('limpeza_convites_dias'), 0);
  v_leituras integer := coalesce(param('limpeza_leituras_dias'), 0);
  v_contas   integer := coalesce(param('limpeza_contas_nao_confirmadas_dias'), 0);
  n_cron     integer := 0;
  n_avisos   integer := 0;
  n_paddock  integer := 0;
  n_host     integer := 0;
  n_dupla    integer := 0;
  n_leituras integer := 0;
  n_contas   integer := 0;
  n          integer;
  v_id       uuid;
begin
  if v_cron > 0 then
    delete from cron.job_run_details where end_time < now() - v_cron * interval '1 day';
    get diagnostics n_cron = row_count;
  end if;

  if v_lidos > 0 then
    delete from notificacao where lida_em is not null and criada_em < now() - v_lidos * interval '1 day';
    get diagnostics n_avisos = row_count;
  end if;
  if v_avisos > 0 then
    delete from notificacao where criada_em < now() - v_avisos * interval '1 day';
    get diagnostics n = row_count;
    n_avisos := n_avisos + n;
  end if;

  if v_convites > 0 then
    -- Paddock: convite respondido ou vencido e pedido respondido. Pendentes ficam.
    delete from paddock_convite
    where estado <> 'pendente' and coalesce(respondido_em, vence_em) < now() - v_convites * interval '1 day';
    get diagnostics n_paddock = row_count;
    delete from paddock_pedido
    where estado <> 'pendente' and coalesce(respondido_em, criado_em) < now() - v_convites * interval '1 day';
    get diagnostics n = row_count;
    n_paddock := n_paddock + n;

    -- Passar o host e dupla: só de lobby que já largou há mais que o prazo (antes da largada
    -- o convite aceito ainda conta para o limite de trocas de host).
    delete from lobby_host_convite c using lobby l
    where l.id = c.lobby_id and l.horario_largada < now() - v_convites * interval '1 day';
    get diagnostics n_host = row_count;
    delete from dupla_convite c using lobby l
    where l.id = c.lobby_id and l.horario_largada < now() - v_convites * interval '1 day';
    get diagnostics n_dupla = row_count;
  end if;

  if v_leituras > 0 then
    delete from leitura_print where em < now() - v_leituras * interval '1 day';
    get diagnostics n_leituras = row_count;
  end if;

  -- Conta que nunca confirmou o e-mail (o link já venceu): sai e libera o ID.
  if v_contas > 0 then
    for v_id in
      select p.id from piloto p join auth.users u on u.id = p.id
      where u.email_confirmed_at is null and u.created_at < now() - v_contas * interval '1 day'
    loop
      if apagar_conta_nao_confirmada(v_id) then n_contas := n_contas + 1; end if;
    end loop;
  end if;

  return jsonb_build_object('tarefas_agendadas', n_cron, 'avisos', n_avisos, 'convites_paddock', n_paddock,
                            'convites_host', n_host, 'convites_dupla', n_dupla, 'leituras_print', n_leituras,
                            'contas_nao_confirmadas', n_contas);
end
$$;
