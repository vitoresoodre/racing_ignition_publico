-- Teste da retrospectiva do turno (seção 69). Usa os dados reais do Turno 1, só lendo, e
-- termina com erro "OK: retrospectiva passou", que desfaz o que mudou (parâmetros e planos).
do $$
declare
  v_admin uuid := (select id from piloto where papel = 'administrador' order by criado_em limit 1);
  v_alvo  uuid;
  v_plus  uuid;
  j jsonb;
  v_erro text;
begin
  -- Um piloto que correu no Turno 1 e não é administrador.
  select b.piloto_id into v_alvo from estatisticas_turno_base(1) b join piloto p on p.id = b.piloto_id
  where p.papel <> 'administrador' and b.corridas >= 3 order by b.corridas desc limit 1;
  if v_alvo is null then raise exception 'FALHA: sem piloto com corridas no Turno 1'; end if;

  -- 1. O administrador vê a de outro piloto, com os números da base.
  perform set_config('request.jwt.claims', json_build_object('sub', v_admin, 'role', 'authenticated')::text, true);
  j := retrospectiva(1, v_alvo);
  if (j ->> 'bloqueado')::boolean then raise exception 'FALHA: administrador bloqueado'; end if;
  if (j ->> 'corridas')::int <> (select corridas from estatisticas_turno_base(1) where piloto_id = v_alvo) then
    raise exception 'FALHA: corridas diferentes da base';
  end if;
  if j -> 'comunidade' ->> 'corridas' is null or j -> 'pct' is null or j -> 'pi' -> 'curva' is null then
    raise exception 'FALHA: faltam campos (%)', j;
  end if;
  if jsonb_array_length(j -> 'semana') <> 7 or jsonb_array_length(j -> 'hora') <> 24 then
    raise exception 'FALHA: semana/hora com tamanho errado';
  end if;

  -- 2. Piloto comum, com o módulo desligado: não abre.
  update parametros set valor = 0 where chave = 'modulo_retrospectiva';
  perform set_config('request.jwt.claims', json_build_object('sub', v_alvo, 'role', 'authenticated')::text, true);
  begin
    perform retrospectiva(0);
    raise exception 'FALHA: abriu com o módulo desligado';
  exception when others then
    get stacked diagnostics v_erro = message_text;
    if v_erro like 'FALHA%' then raise; end if;
  end;

  -- 3. Módulo ligado, turno fechado (Turno 0), plano Piloto: só o convite; Plus: a retrospectiva.
  update parametros set valor = 1 where chave = 'modulo_retrospectiva';
  update parametros set valor = 1 where chave = 'modulo_planos';
  update piloto set plano = 'piloto', plano_ate = null where id = v_alvo;
  j := retrospectiva(0);
  if not (j ->> 'bloqueado')::boolean then raise exception 'FALHA: plano Piloto viu a retrospectiva'; end if;
  update piloto set plano = 'plus', plano_ate = null where id = v_alvo;
  j := retrospectiva(0);
  if (j ->> 'bloqueado')::boolean then raise exception 'FALHA: Plus bloqueado'; end if;

  -- 3a. Turno aberto a todos os planos (retrospectiva_todos_turno = o turno): o plano Piloto vê a dele;
  -- com o parâmetro em outro turno, só o convite (o Turno 0 acima, com o parâmetro em 1).
  update piloto set plano = 'piloto', plano_ate = null where id = v_alvo;
  update parametros set valor = 0 where chave = 'retrospectiva_todos_turno';
  j := retrospectiva(0);
  if (j ->> 'bloqueado')::boolean then raise exception 'FALHA: Piloto bloqueado no turno aberto a todos'; end if;
  update parametros set valor = 1 where chave = 'retrospectiva_todos_turno';
  update piloto set plano = 'plus', plano_ate = null where id = v_alvo;

  -- 4. Pedir a de outro piloto sem ser administrador devolve a própria.
  j := retrospectiva(0, v_admin);
  if j ->> 'psn' <> (select psn_id from piloto where id = v_alvo) then raise exception 'FALHA: viu a de outro piloto'; end if;

  -- 5. Turno aberto (Turno 1) não abre para o piloto.
  begin
    perform retrospectiva(1);
    if (select fechado_em from turno where numero = 1) is null then raise exception 'FALHA: abriu com o turno aberto'; end if;
  exception when others then
    get stacked diagnostics v_erro = message_text;
    if v_erro like 'FALHA%' then raise; end if;
  end;

  raise exception 'OK: retrospectiva passou (dados de teste desfeitos)';
end $$;
