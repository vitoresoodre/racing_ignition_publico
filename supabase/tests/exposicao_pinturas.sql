-- Teste da exposição das pinturas do campeonato (especificação, seção 79).
--
-- Uso: npx supabase db query --linked -f supabase/tests/exposicao_pinturas.sql
-- Sucesso = "OK: exposição passou" (o erro final desfaz os dados de teste).

create function pg_temp.como(p uuid) returns void language plpgsql as $$
begin
  perform set_config('request.jwt.claims', json_build_object('sub', p, 'role', 'authenticated')::text, true);
end $$;

create function pg_temp.erro_de(p_sql text) returns text language plpgsql as $$
begin
  execute p_sql;
  return '';
exception when others then
  return sqlerrm;
end $$;

create function pg_temp.calendario(n integer) returns jsonb language sql as $$
  select jsonb_agg(jsonb_build_object('inicio', now() + (2 + 7 * (i - 1)) * interval '1 day') order by i)
  from generate_series(1, n) i
$$;

update parametros set valor = 0 where chave in ('modulo_host_sem_codigo', 'modulo_avaliacao', 'modulo_teste_plus',
                                                'modulo_planos', 'modulo_agenda');

do $$
declare
  -- u1 líder; u2 e u3 inscritos; u4 de fora (só vota); u5 administrador
  u    uuid[] := array[]::uuid[];
  pad  uuid;
  camp uuid;
  e    text;
  d    jsonb;
  f    text[];
begin
  update parametros set valor = 1 where chave in ('modulo_pi', 'modulo_lobby_salvo', 'modulo_campeonato', 'modulo_exposicao_pintura');
  update parametros set valor = 2 where chave = 'modulo_paddock';

  for i in 1..5 loop
    u := u || gen_random_uuid();
    insert into auth.users (id, email, raw_user_meta_data, aud, role)
    values (u[i], format('expo%s@racing-ignition.test', i),
            jsonb_build_object('aceite_termos', true, 'psn_id', format('Expo_%s', i), 'nome_gt7', format('Expo %s', i)),
            'authenticated', 'authenticated');
  end loop;
  update piloto set plano = 'lider' where id = u[1];
  update piloto set papel = 'administrador' where id = u[5];
  insert into paddock (nome, sigla, lider_id) values ('Expo Paddock', 'EXP', u[1]) returning id into pad;
  insert into paddock_membro (paddock_id, piloto_id, papel) values (pad, u[1], 'lider');

  perform pg_temp.como(u[1]);
  camp := criar_campeonato(pad, 'Copa Expo', 'Gr.3', 2, 8, p_calendario => pg_temp.calendario(2), p_acesso => 'aberto');
  perform pg_temp.como(u[2]); perform inscrever_campeonato(camp);
  perform pg_temp.como(u[3]); perform inscrever_campeonato(camp);

  -- ===== 1. Só o administrador abre =====
  perform pg_temp.como(u[1]);
  e := pg_temp.erro_de(format('select abrir_exposicao_pintura(%L, now() + interval ''1 day'', now(), now() + interval ''2 days'')', camp));
  assert e like '%Só o administrador%', 'líder não abre: ' || e;
  perform pg_temp.como(u[5]);
  perform abrir_exposicao_pintura(camp, now() + interval '1 day', now() - interval '1 minute', now() + interval '2 days');

  -- ===== 2. Envio: só inscrito, 1 a 3 fotos, na própria pasta =====
  perform pg_temp.como(u[4]);
  e := pg_temp.erro_de(format('select salvar_pintura(%L, array[%L], null)', camp, camp || '/' || u[4] || '/a.webp'));
  assert e like '%Só quem está inscrito%', 'de fora não envia: ' || e;
  assert not pode_enviar_pintura(camp::text), 'Storage barra quem não é inscrito';
  perform pg_temp.como(u[2]);
  assert pode_enviar_pintura(camp::text), 'Storage libera o inscrito';
  assert not pode_enviar_pintura('não-é-uuid'), 'pasta inválida';
  e := pg_temp.erro_de(format('select salvar_pintura(%L, array[%L], null)', camp, camp || '/' || u[3] || '/a.webp'));
  assert e like '%fora da pasta%', 'pasta de outro: ' || e;
  e := pg_temp.erro_de(format('select salvar_pintura(%L, array[%L,%L,%L,%L], null)', camp,
        camp || '/' || u[2] || '/1.webp', camp || '/' || u[2] || '/2.webp', camp || '/' || u[2] || '/3.webp', camp || '/' || u[2] || '/4.webp'));
  assert e like '%de 1 a 3 fotos%', 'quatro fotos: ' || e;
  perform salvar_pintura(camp, array[camp || '/' || u[2] || '/1.webp', camp || '/' || u[2] || '/2.webp'], '  Kaiju   verde ');
  assert (select nome = 'Kaiju verde' and cardinality(fotos) = 2 from pintura where campeonato_id = camp and piloto_id = u[2]), 'pintura do u2';
  perform pg_temp.como(u[3]);
  perform salvar_pintura(camp, array[camp || '/' || u[3] || '/1.webp'], null);

  -- ===== 3. Voto: um por piloto, troca, sem autovoto, placar escondido =====
  perform pg_temp.como(u[2]);
  e := pg_temp.erro_de(format('select votar_pintura(%L, %L)', camp, u[2]));
  assert e like '%própria pintura%', 'autovoto: ' || e;
  perform votar_pintura(camp, u[3]);                 -- u2 → u3
  perform pg_temp.como(u[4]);
  perform votar_pintura(camp, u[3]);                 -- u4 → u3
  perform votar_pintura(camp, u[2]);                 -- u4 troca para u2
  assert (select count(*) from pintura_voto where campeonato_id = camp and eleitor_id = u[4]) = 1, 'um voto só';
  perform pg_temp.como(u[1]);
  perform votar_pintura(camp, u[2]);                 -- u1 → u2
  d := exposicao_pinturas(camp);
  assert (d ->> 'placar')::boolean = false and d -> 'pinturas' -> 0 ->> 'votos' is null, 'placar escondido do piloto';
  assert (d ->> 'meu_voto')::uuid = u[2], 'vê o próprio voto';
  assert (d ->> 'inscrito')::boolean = false, 'u1 não é inscrito';
  perform pg_temp.como(u[5]);
  d := exposicao_pinturas(camp);
  assert (d ->> 'placar')::boolean and (d -> 'pinturas' -> 0 ->> 'piloto_id')::uuid = u[2]
     and (d -> 'pinturas' -> 0 ->> 'votos')::int = 2, 'administrador vê o placar';
  perform pg_temp.como(u[4]);
  assert jsonb_array_length(exposicoes_pintura_abertas()) >= 1, 'aparece no Início';

  -- ===== 4. Módulo desligado: só o administrador =====
  update parametros set valor = 0 where chave = 'modulo_exposicao_pintura';
  e := pg_temp.erro_de(format('select exposicao_pinturas(%L)', camp));
  assert e like '%não está liberada%', 'desligado para o piloto: ' || e;
  perform pg_temp.como(u[5]);
  perform exposicao_pinturas(camp);
  update parametros set valor = 1 where chave = 'modulo_exposicao_pintura';

  -- ===== 5. Saiu do campeonato: a pintura e os votos nela saem =====
  perform pg_temp.como(u[3]);
  perform cancelar_inscricao_campeonato(camp);
  assert not exists (select 1 from pintura where campeonato_id = camp and piloto_id = u[3]), 'pintura saiu';
  assert not exists (select 1 from pintura_voto where campeonato_id = camp and piloto_id = u[3]), 'votos nela saíram';

  -- ===== 6. Envio fechado e votação fechada =====
  update exposicao_pintura set envio_ate = now() - interval '1 second' where campeonato_id = camp;
  perform pg_temp.como(u[2]);
  e := pg_temp.erro_de(format('select salvar_pintura(%L, array[%L], null)', camp, camp || '/' || u[2] || '/9.webp'));
  assert e like '%envio das pinturas já fechou%', 'envio fechado: ' || e;
  e := pg_temp.erro_de(format('select apagar_pintura(%L)', camp));
  assert e like '%envio já fechou%', 'não tira depois do envio: ' || e;
  update exposicao_pintura set votacao_ate = now() - interval '1 second', votacao_de = now() - interval '1 day' where campeonato_id = camp;
  perform pg_temp.como(u[4]);
  e := pg_temp.erro_de(format('select votar_pintura(%L, %L)', camp, u[2]));
  assert e like '%votação já fechou%', 'votação fechada: ' || e;
  d := exposicao_pinturas(camp);
  assert (d ->> 'fechou')::boolean and (d ->> 'placar')::boolean and (d -> 'pinturas' -> 0 ->> 'posicao')::int = 1
     and (d -> 'pinturas' -> 0 ->> 'votos')::int = 2 and (d ->> 'total_votos')::int = 2, 'vencedor à mostra';
  assert jsonb_array_length(coalesce((select jsonb_agg(x) from jsonb_array_elements(exposicoes_pintura_abertas()) x
                                       where (x ->> 'campeonato_id')::uuid = camp), '[]')) = 0, 'some do Início';

  -- O administrador tira a pintura de outro piloto a qualquer hora
  perform pg_temp.como(u[5]);
  f := apagar_pintura(camp, u[2]);
  assert cardinality(f) = 2, 'devolve as fotos para apagar';

  raise exception 'OK: exposição passou (dados de teste desfeitos)';
end $$;
