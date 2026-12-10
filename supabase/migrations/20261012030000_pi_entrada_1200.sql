-- Racing Ignition — PI de entrada 1200 (12/10, pedido do Vitor; seção 30.2 da especificação; cálculo do PI 4.4)
--
-- Quem ainda vai entrar no ranking começa com 1200, abaixo de quem já corre, para a conta
-- nova não nascer na frente de quem está disputando. Até aqui o parâmetro `pi_inicial`
-- (1300) fazia dois papéis; agora são dois parâmetros:
-- - `pi_entrada` (1200): o PI de quem cria a conta e de quem nunca correu uma competitiva;
-- - `pi_inicial` (1300): continua sendo o centro do reinício suave de cada turno.
-- Quem já correu não muda.
--
-- 1. Parâmetro pi_entrada e versao_calculo_pi = 4.4.
-- 2. criar_piloto: conta nova nasce com pi_entrada (única mudança em relação a
--    20261005050000_aceite_termos.sql).
-- 3. Transição: quem nunca correu vai de 1300 para 1200, com aviso, pelo mesmo evento de PI
--    da mudança de 05/10 (20261005070000_pi_turnos_decis.sql, item 9), para a correção de um
--    resultado antigo refazer a mesma conta.

insert into parametros (chave, valor, descricao) values
  ('pi_entrada', 1200, 'PI de quem cria a conta e de quem nunca correu uma competitiva (1300 até 12/10)');

update parametros set descricao = 'Centro do reinício suave de cada turno (até 12/10 também era o PI de entrada; 1500 até 05/10)'
where chave = 'pi_inicial';

update parametros set valor = 4.4 where chave = 'versao_calculo_pi';

-- Cadastro: cria o piloto (erros de ID da PSN primeiro) e registra o aceite.
create or replace function criar_piloto() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into piloto (id, psn_id, nome_gt7, pi)
  values (new.id, trim(new.raw_user_meta_data ->> 'psn_id'),
          normalizar_nome_gt7(new.raw_user_meta_data ->> 'nome_gt7'), param('pi_entrada'));

  if coalesce((new.raw_user_meta_data ->> 'aceite_termos')::boolean, false) then
    insert into aceite_termos (piloto_id, termos_versao, privacidade_versao, origem)
    values (new.id, param('termos_versao'), param('privacidade_versao'), 'cadastro');
  elsif not coalesce((new.raw_user_meta_data ->> 'criado_pelo_admin')::boolean, false) then
    raise exception 'Para criar a conta, aceite os Termos de uso e a Política de privacidade.';
  end if;
  return new;
end
$$;

do $$
declare
  v_ordem  bigint;
  v_evento bigint;
begin
  if exists (select 1 from corrida where pi_processado_em is null) then
    raise exception 'A fila do PI não está vazia: espere o processamento e rode de novo.';
  end if;
  select coalesce(max(ordem), 0) into v_ordem from corrida;

  insert into pi_evento (tipo, apos_ordem, pi_inicial)
  values ('pi_inicial', v_ordem, param('pi_entrada'))
  returning id into v_evento;

  -- Antes de aplicar: quem vai mudar, para o aviso.
  insert into notificacao (usuario_id, tipo, texto)
  select p.id, 'pi_inicial',
         format('O PI de quem entra no ranking agora é %s. Como você ainda não correu uma competitiva, seu PI foi de %s para %s. Sua primeira competitiva já te coloca no ranking.',
                pi_inteiro(param('pi_entrada')), pi_inteiro(p.pi), pi_inteiro(param('pi_entrada')))
  from piloto p
  where p.corridas_competitivas = 0 and p.removido_em is null and p.pi <> param('pi_entrada');

  perform pi_aplicar_evento(v_evento);
end
$$;
