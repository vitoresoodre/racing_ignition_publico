-- Eventos automáticos fora durante o teste (ex.: VICE CITY BABY pega Daytona); desfeito no fim.
update evento set encerrado_em = now() where inclui_ate is not null and encerrado_em is null;

-- Teste do aviso aos comissários do lobby sem resultado e do registro guardado depois de baixado
-- (especificação, seções 20.3a e 45.4).
--
-- Uso: npx supabase db query --linked -f supabase/tests/aviso_sem_resultado.sql
--
-- Como os outros testes: tudo roda numa transação que termina com um erro
-- proposital, para desfazer os dados de teste. Sucesso = "OK: aviso sem resultado passou".

create function pg_temp.como(p uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true);
end $$;

-- Desde 24/10 a cobrança está aberta: o teste começa com o teste grátis e as cotas desligados.
update parametros set valor = 0 where chave in ('modulo_teste_plus', 'modulo_planos', 'modulo_agenda');

-- A fase de avaliação do novato (seção 68.4) fica de fora deste teste.
update parametros set valor = 0 where chave = 'modulo_avaliacao';

do $$
declare
  u    uuid[] := array[]::uuid[];
  lob  uuid;
  amis uuid;
  pub  uuid;
begin
  -- u1 host; u2 piloto; u3 comissário; u4 administrador
  for n in 1..4 loop
    u := u || gen_random_uuid();
    insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (u[n], format('semres%s@racing-ignition.test', n),
            jsonb_build_object('aceite_termos', true, 'psn_id', format('SemResTeste_%s', n), 'nome_gt7', format('SemRes %s', n)),
            'authenticated', 'authenticated');
  end loop;
  update piloto set papel = 'supervisor' where id = u[3];
  update piloto set papel = 'administrador' where id = u[4];

  perform pg_temp.como(u[1]);
  lob  := criar_lobby('Sem resultado teste', 'Daytona', 'amistosa', 8, now() + interval '3 hours');
  amis := criar_lobby('Amistosa sem resultado', 'Daytona', 'amistosa', 8, now() + interval '4 hours');
  pub  := criar_lobby('Já publicada', 'Daytona', 'amistosa', 8, now() + interval '5 hours');
  -- Competitiva que largou há 50 h sem resultado (com os comissários); a amistosa não precisa de resultado.
  update lobby set tipo = 'competitiva', horario_largada = now() - interval '50 hours',
                   horario_original = now() - interval '50 hours', fechado_em = now() - interval '50 hours'
  where id in (lob, pub);
  update lobby set horario_largada = now() - interval '50 hours', horario_original = now() - interval '50 hours',
                   fechado_em = now() - interval '50 hours'
  where id = amis;
  update lobby set estado = 'publicado' where id = pub;
  assert (select status from lobby_status where id = lob) = 'com_supervisor', 'competitiva com os comissários';

  -- O aviso vai para o comissário e o administrador, uma vez só
  perform aviso_sem_resultado();
  assert (select count(*) from notificacao where lobby_id = lob and tipo = 'sem_resultado' and usuario_id = u[3]) = 1, 'comissário avisado';
  assert (select count(*) from notificacao where lobby_id = lob and tipo = 'sem_resultado' and usuario_id = u[4]) = 1, 'administrador avisado';
  assert (select count(*) from notificacao where lobby_id = lob and tipo = 'sem_resultado' and usuario_id in (u[1], u[2])) = 0,
    'host e piloto não recebem';
  assert (select url from notificacao where lobby_id = lob and usuario_id = u[3] and tipo = 'sem_resultado') = '/comissario', 'leva ao painel';
  assert (select comissario_avisado_em is not null from lobby where id = lob), 'marcado como avisado';
  perform aviso_sem_resultado();
  assert (select count(*) from notificacao where lobby_id = lob and tipo = 'sem_resultado' and usuario_id = u[3]) = 1, 'sem aviso repetido';
  assert (select count(*) from notificacao where lobby_id in (amis, pub) and tipo = 'sem_resultado') = 0,
    'amistosa e publicada não avisam';

  -- Registro: a linha baixada continua legível pelo comissário; só sai depois de registro_banco_dias
  update lobby_registro set baixado_em = now() - interval '2 days' where lobby_id = lob;
  set local role authenticated;
  perform pg_temp.como(u[3]);
  assert (select count(*) from lobby_registro where lobby_id = lob) > 0, 'comissário lê o registro baixado';
  perform pg_temp.como(u[2]);
  assert (select count(*) from lobby_registro where lobby_id = lob) = 0, 'piloto não lê o registro';
  reset role;
  assert param('registro_banco_dias') = 15, 'registro_banco_dias = 15';

  raise exception 'OK: aviso sem resultado passou (dados de teste desfeitos)';
end $$;
