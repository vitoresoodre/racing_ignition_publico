-- Lobby estruturado só do Piloto Elite para cima (24/10, pedido do Vitor; seção 61.9 da especificação).
--
-- Como o multiclasse: parâmetros lobby_estruturado_<plano> (Piloto e Plus 0; Elite, Líder e Líder Plus 1),
-- que só valem com modulo_planos = 1; pode_lobby_estruturado() para a tela e criar_lobby_estruturado
-- (definição do banco em 24/10) com a trava. O administrador fica de fora.

insert into parametros (chave, valor, descricao) values
  ('lobby_estruturado_piloto',     0, 'Plano Piloto cria lobby estruturado (só com modulo_planos = 1)'),
  ('lobby_estruturado_plus',       0, 'Plano Piloto Plus cria lobby estruturado (só com modulo_planos = 1)'),
  ('lobby_estruturado_elite',      1, 'Plano Piloto Elite cria lobby estruturado (só com modulo_planos = 1)'),
  ('lobby_estruturado_lider',      1, 'Plano Líder do Paddock cria lobby estruturado (só com modulo_planos = 1)'),
  ('lobby_estruturado_lider_plus', 1, 'Plano Líder do Paddock Plus cria lobby estruturado (só com modulo_planos = 1)');

create function pode_lobby_estruturado() returns boolean
language sql stable security definer set search_path = public as $$
  select eh_administrador()
      or (coalesce(param('modulo_lobby_estruturado'), 0) >= 1
          and coalesce(cota_plano(usuario_atual(), 'lobby_estruturado'), 1) >= 1)
$$;

CREATE OR REPLACE FUNCTION public.criar_lobby_estruturado(p_nome text, p_tipo tipo_corrida, p_vagas integer, p_horario_largada timestamp with time zone, p_pista1 text, p_cfg1 jsonb, p_pista2 text, p_cfg2 jsonb, p_categoria text DEFAULT NULL::text, p_carro text DEFAULT NULL::text, p_bop boolean DEFAULT true, p_regiao text DEFAULT NULL::text, p_configuracoes jsonb DEFAULT '{}'::jsonb, p_codigo_sala text DEFAULT NULL::text, p_paddock uuid DEFAULT NULL::uuid, p_intervalo_min integer DEFAULT NULL::integer, p_grid_invertido boolean DEFAULT false)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_usuario   uuid := usuario_atual();
  v_nome      text := trim(coalesce(p_nome, ''));
  v_intervalo integer := coalesce(p_intervalo_min, param('estruturado_intervalo_min')::integer);
  v_comum     jsonb := coalesce(p_configuracoes, '{}');
  v_cfg1      jsonb;
  v_cfg2      jsonb;
  v_est       uuid;
  c1          lobby;
  v_c1        uuid;
  v_c2        uuid;
  v_inicio2   timestamptz;
  v_codigo    text;
begin
  if not pode_lobby_estruturado() then
    if coalesce(param('modulo_lobby_estruturado'), 0) < 1 then
      raise exception 'O lobby estruturado ainda não está liberado.';
    end if;
    raise exception 'O lobby estruturado é dos planos Piloto Elite e Líder do Paddock.';
  end if;
  if v_nome = '' then
    raise exception 'Informe o nome do lobby.';
  end if;
  if v_intervalo is null or v_intervalo not between 0 and 60 then
    raise exception 'Intervalo entre as corridas: de 0 a 60 minutos.';
  end if;
  v_cfg1 := v_comum || coalesce(p_cfg1, '{}');
  v_cfg2 := v_comum || coalesce(p_cfg2, '{}') || jsonb_build_object('grid_invertido', coalesce(p_grid_invertido, false));
  if lobby_eh_multiclasse(v_cfg1) or lobby_eh_multiclasse(v_cfg2) then
    raise exception 'O lobby estruturado ainda não aceita multiclasse.';
  end if;
  if nullif(trim(p_pista2), '') is null then
    raise exception 'Informe a pista da Corrida 2.';
  end if;

  insert into lobby_estrutura (criado_por, intervalo_min, grid_invertido_c2)
  values (v_usuario, v_intervalo, coalesce(p_grid_invertido, false))
  returning id into v_est;

  -- Corrida 1: o caminho de sempre (validações, cota, host no grid, código, aviso ao paddock).
  v_c1 := criar_lobby(
    v_nome || ' · Corrida 1', p_pista1, p_tipo, p_vagas, p_horario_largada, p_categoria, p_carro, p_bop,
    p_regiao, v_cfg1, p_codigo_sala, p_paddock);
  update lobby set estrutura_id = v_est, estrutura_ordem = 1 where id = v_c1;
  select * into c1 from lobby where id = v_c1;

  -- Corrida 2: começa no fim estimado da 1 + intervalo; a cota do plano a conta como mais um lobby.
  v_inicio2 := lobby_fim_estimado(c1.horario_largada, c1.pista, c1.configuracoes) + v_intervalo * interval '1 minute';
  v_cfg2 := validar_configuracoes(p_tipo, v_cfg2);
  if p_tipo = 'competitiva' then
    v_cfg2 := v_cfg2 - 'pp_maximo';
  end if;
  begin
    insert into lobby (host_id, nome, pista, regiao, tipo, categoria, carro, bop, vagas, configuracoes,
                       horario_largada, horario_original, paddock_id, estrutura_id, estrutura_ordem)
    values (c1.host_id, v_nome || ' · Corrida 2', trim(p_pista2), c1.regiao, c1.tipo, c1.categoria, c1.carro,
            c1.bop, c1.vagas, v_cfg2, v_inicio2, v_inicio2, c1.paddock_id, v_est, 2)
    returning id into v_c2;
  exception when others then
    if sqlerrm like 'Seu plano%' or sqlerrm like 'Criar %plano%' then
      raise exception 'O lobby estruturado conta como 2 lobbies na cota do plano. %', sqlerrm;
    end if;
    raise;
  end;

  select codigo into v_codigo from lobby_codigo where lobby_id = c1.id;
  if v_codigo is not null then
    insert into lobby_codigo (lobby_id, codigo) values (v_c2, v_codigo);
  end if;

  -- O host no grid da Corrida 2 (pelo espelho, como todo o resto da inscrição).
  perform set_config('ri.espelho_estrutura', '1', true);
  insert into inscricao (lobby_id, piloto_id, situacao, entrou_grid_em)
  select v_c2, i.piloto_id, i.situacao, i.entrou_grid_em
  from inscricao i where i.lobby_id = c1.id;
  perform set_config('ri.espelho_estrutura', '', true);

  return c1.id;
end
$function$;

revoke execute on function pode_lobby_estruturado() from public, anon;
grant  execute on function pode_lobby_estruturado() to authenticated;
