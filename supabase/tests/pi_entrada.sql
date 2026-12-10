-- Teste do PI de entrada 1200 (especificação, seção 30.2; cálculo do PI 4.4).
--
-- Uso: npx supabase db query --linked -f supabase/tests/pi_entrada.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: entrada passou".

-- A fase de avaliação do novato (seção 68.4) fica de fora deste teste.
update parametros set valor = 0 where chave = 'modulo_avaliacao';

do $$
declare
  u   uuid[] := array[]::uuid[];
  ev  bigint;
begin
  assert (select valor from parametros where chave = 'pi_entrada') = 1200, 'pi_entrada = 1200';
  assert (select valor from parametros where chave = 'pi_inicial') = 1300, 'o centro do reinício continua 1300';
  -- DNS não conta como corrida: quem só tem DNS (−25 cada) também tem 0 corridas e fica abaixo de 1200.
  -- O mesmo vale para os eventos do PI fora de corrida (host sem código, seção 5.11; conduta, seção 26.9).
  assert not exists (select 1 from piloto p where corridas_competitivas = 0 and removido_em is null and pi <> 1200
                     and not exists (select 1 from historico_pi h where h.piloto_id = p.id and h.status = 'DNS')
                     and not exists (select 1 from pi_evento e where e.piloto_id = p.id)),
    'quem nunca correu está com 1200';

  -- Conta nova nasce com o PI de entrada
  for n in 1..2 loop
    u := u || gen_random_uuid();
    insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (u[n], format('entrada%s@racing-ignition.test', n),
            jsonb_build_object('aceite_termos', true, 'psn_id', format('EntradaTeste_%s', n), 'nome_gt7', format('Entrada %s', n)),
            'authenticated', 'authenticated');
  end loop;
  assert (select bool_and(pi = 1200 and corridas_competitivas = 0) from piloto where id = any (u)), 'conta nova nasce com 1200';

  -- Reinício suave: quem já correu vai para o meio do caminho até 1300; quem nunca correu fica em 1200
  update piloto set pi = 1210, corridas_competitivas = 1 where id = u[1];
  insert into pi_evento (tipo, turno_numero, apos_ordem, pi_inicial, compressao)
  values ('reinicio', (select max(numero) from turno), (select coalesce(max(ordem), 0) from corrida),
          param('pi_inicial'), param('turno_compressao'))
  returning id into ev;
  perform pi_aplicar_evento(ev);
  assert (select pi from piloto where id = u[1]) = 1255, 'reinício: 1210 → 1255';
  assert (select pi from piloto where id = u[2]) = 1200, 'reinício não mexe em quem nunca correu';

  raise exception 'OK: entrada passou (dados de teste desfeitos)';
end $$;
