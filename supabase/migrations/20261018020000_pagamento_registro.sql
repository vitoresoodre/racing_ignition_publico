-- Registro permanente dos pagamentos (pedido do Vitor em 18/10; seção 33.7 da especificação).
--
-- A conferência das vendas mostrou que o banco guardava só o último estado de cada assinatura
-- (o status era sobrescrito), que as cobranças mensais do cartão não ficavam gravadas, que a
-- compra podia ser apagada junto com a conta e que nada do momento da compra (IP, aparelho,
-- termos aceitos) ficava guardado. Numa contestação no cartão (chargeback), essa é a prova.
--
-- - `pagamento_registro`: só recebe linhas novas. Nunca é alterada nem apagada (gatilho), não
--   depende da conta (sem chave estrangeira; guarda o ID da PSN e o e-mail da hora) e não entra
--   na limpeza diária. Guardada pelo prazo da lei fiscal (política de privacidade, item 6).
--   · pedido: o piloto abriu um pagamento (IP, aparelho, versão dos termos, aceite da renovação);
--   · acao_piloto: voltou do Mercado Pago, cancelou a renovação ou o pedido;
--   · aviso_mp: o Mercado Pago avisou (webhook), com a assinatura do aviso conferida;
--   · estado_mp: o que a API do Mercado Pago respondeu (pagamento, assinatura ou cobrança do
--     cartão), resumido e com e-mail e documento mascarados; repetido só quando muda;
--   · assinatura: cada mudança de status/validade de uma assinatura (gatilho);
--   · plano: cada mudança do plano do piloto (gatilho): a prova de que o plano foi entregue.
-- - Quem tem pedido de pagamento não é mais apagado de vez: a exclusão anonimiza a conta.
-- - Parâmetro `pagamento_cartao_por_pedido` (0): com 1, cada pedido no cartão cria a própria
--   assinatura no Mercado Pago, ligada ao pedido pelo id; com 0, segue o link do plano.

insert into parametros (chave, valor, descricao) values
  ('pagamento_cartao_por_pedido', 0,
   'Cartão: 1 = cada pedido cria a própria assinatura no Mercado Pago, ligada pelo id do pedido; 0 = link do plano (seção 33.7)');

create table pagamento_registro (
  id            bigint generated always as identity primary key,
  em            timestamptz not null default now(),
  evento        text not null check (evento in ('pedido', 'acao_piloto', 'aviso_mp', 'estado_mp', 'assinatura', 'plano')),
  origem        text not null check (origem in ('site', 'webhook', 'banco')),
  piloto_id     uuid,          -- sem chave estrangeira: o registro sobrevive à conta
  psn_id        text,          -- da hora do registro
  email_conta   text,          -- da hora do registro
  assinatura_id uuid,
  mp_tipo       text,          -- payment, preapproval, authorized_payment
  mp_id         text,
  status        text,
  valor         numeric(8,2),
  ip            text,
  aparelho      text,
  dados         jsonb not null default '{}'
);
create index pagamento_registro_piloto on pagamento_registro (piloto_id, em);
create index pagamento_registro_mp on pagamento_registro (mp_id, id);
create index pagamento_registro_assinatura on pagamento_registro (assinatura_id, em);
comment on table pagamento_registro is
  'Prova dos pagamentos (seção 33.7): só recebe linhas; nunca alterada nem apagada.';

alter table pagamento_registro enable row level security;
create policy leitura on pagamento_registro for select to authenticated using ((select eh_administrador()));
grant select on pagamento_registro to authenticated;
grant select on pagamento_registro to service_role;

create function pagamento_registro_imutavel() returns trigger
language plpgsql set search_path = public as $$
begin
  raise exception 'O registro dos pagamentos não pode ser alterado nem apagado.';
end
$$;
create trigger pagamento_registro_imutavel before update or delete on pagamento_registro
  for each row execute function pagamento_registro_imutavel();
create trigger pagamento_registro_sem_truncate before truncate on pagamento_registro
  for each statement execute function pagamento_registro_imutavel();

-- Grava uma linha, com o ID da PSN e o e-mail da hora. O estado lido do Mercado Pago só é
-- gravado quando muda (a tela do Pix confere a cada 5 s).
create function pagamento_registrar(
  p_evento text, p_origem text, p_piloto uuid default null, p_assinatura uuid default null,
  p_mp_tipo text default null, p_mp_id text default null, p_status text default null,
  p_valor numeric default null, p_ip text default null, p_aparelho text default null,
  p_dados jsonb default '{}'
) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_piloto uuid := p_piloto;
begin
  if v_piloto is null and p_assinatura is not null then
    select piloto_id into v_piloto from assinatura where id = p_assinatura;
  end if;
  if p_evento = 'estado_mp' and exists (
    select 1 from (
      select r.status, r.dados from pagamento_registro r
      where r.evento = 'estado_mp' and r.mp_tipo is not distinct from p_mp_tipo and r.mp_id = p_mp_id
      order by r.id desc limit 1
    ) ultimo
    where ultimo.status is not distinct from p_status and ultimo.dados = coalesce(p_dados, '{}')
  ) then
    return;
  end if;
  insert into pagamento_registro (evento, origem, piloto_id, psn_id, email_conta, assinatura_id,
                                  mp_tipo, mp_id, status, valor, ip, aparelho, dados)
  values (p_evento, p_origem, v_piloto,
          (select psn_id from piloto where id = v_piloto),
          (select email from auth.users where id = v_piloto),
          p_assinatura, p_mp_tipo, p_mp_id, p_status, p_valor,
          left(p_ip, 100), left(p_aparelho, 400), coalesce(p_dados, '{}'));
end
$$;

-- Cada mudança de uma assinatura (status, validade, id no Mercado Pago, próxima cobrança).
create function assinatura_registrar() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if tg_op = 'UPDATE' and new.status is not distinct from old.status
     and new.valido_ate is not distinct from old.valido_ate
     and new.mp_id is not distinct from old.mp_id
     and new.proxima_cobranca is not distinct from old.proxima_cobranca then
    return null;
  end if;
  perform pagamento_registrar('assinatura', 'banco', new.piloto_id, new.id,
    case when new.meio = 'pix' then 'payment' else 'preapproval' end, new.mp_id, new.status, new.valor,
    p_dados => jsonb_build_object(
      'plano', new.plano, 'periodo', new.periodo, 'meio', new.meio, 'ambiente', new.ambiente,
      'valido_ate', new.valido_ate, 'proxima_cobranca', new.proxima_cobranca,
      'antes', case when tg_op = 'UPDATE' then jsonb_build_object(
        'status', old.status, 'valido_ate', old.valido_ate, 'mp_id', old.mp_id) end));
  return null;
end
$$;
create trigger assinatura_registrar after insert or update on assinatura
  for each row execute function assinatura_registrar();

-- Cada mudança do plano do piloto (pagamento, vencimento ou administrador).
create function plano_registrar() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.plano is not distinct from old.plano and new.plano_ate is not distinct from old.plano_ate then
    return null;
  end if;
  perform pagamento_registrar('plano', 'banco', new.id, p_status => new.plano::text,
    p_dados => jsonb_build_object('plano', new.plano, 'plano_ate', new.plano_ate,
                                  'antes', jsonb_build_object('plano', old.plano, 'plano_ate', old.plano_ate),
                                  'por', auth.uid()));
  return null;
end
$$;
create trigger plano_registrar after update of plano, plano_ate on piloto
  for each row execute function plano_registrar();

-- Quem tem pedido de pagamento não é apagado de vez (a exclusão anonimiza), e o banco recusa
-- apagar a assinatura junto com o piloto.
create or replace function motivo_para_nao_excluir(p_piloto uuid) returns text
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
  if exists (select 1 from assinatura where piloto_id = p_piloto) then
    return 'Este piloto tem pedidos de pagamento, que ficam guardados pelo prazo da lei fiscal.';
  end if;
  return null;
end
$$;

alter table assinatura drop constraint assinatura_piloto_id_fkey;
alter table assinatura add constraint assinatura_piloto_id_fkey
  foreign key (piloto_id) references piloto (id) on delete restrict;

-- O que já existe entra no registro como ponto de partida.
insert into pagamento_registro (evento, origem, piloto_id, psn_id, email_conta, assinatura_id, mp_tipo, mp_id, status, valor, dados)
select 'assinatura', 'banco', a.piloto_id, p.psn_id, u.email, a.id,
       case when a.meio = 'pix' then 'payment' else 'preapproval' end, a.mp_id, a.status, a.valor,
       jsonb_build_object('plano', a.plano, 'periodo', a.periodo, 'meio', a.meio, 'ambiente', a.ambiente,
                          'valido_ate', a.valido_ate, 'criada_em', a.criada_em,
                          'observacao', 'estado em 18/10, quando o registro começou')
from assinatura a
left join piloto p on p.id = a.piloto_id
left join auth.users u on u.id = a.piloto_id
order by a.criada_em;

revoke execute on function pagamento_registro_imutavel() from public, anon, authenticated;
revoke execute on function pagamento_registrar(text, text, uuid, uuid, text, text, text, numeric, text, text, jsonb)
  from public, anon, authenticated;
grant  execute on function pagamento_registrar(text, text, uuid, uuid, text, text, text, numeric, text, text, jsonb)
  to service_role;
revoke execute on function assinatura_registrar() from public, anon, authenticated;
revoke execute on function plano_registrar() from public, anon, authenticated;
