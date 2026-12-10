-- Contestação resolvida avisa os outros comissários (seção 20.4f, pedido do Vitor em 11/11).
-- Mesma decisão de antes (manter ou corrigir; corrigir fecha todas as abertas da corrida);
-- a novidade é o aviso, com link para o painel, a cada comissário e administrador que não decidiu.

create or replace function decidir_contestacao(p_contestacao uuid, p_estado estado_contestacao, p_resposta text) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_usuario  uuid := usuario_atual();
  v_resposta text := nullif(regexp_replace(trim(coalesce(p_resposta, '')), '\s+', ' ', 'g'), '');
  k          contestacao;
  c          corrida;
  l          lobby;
  v_avisar   uuid[];
  v_qtd      int;
  v_decisor  text;
begin
  if not eh_supervisor() then
    raise exception 'Só um comissário pode decidir a contestação.';
  end if;
  select * into k from contestacao where id = p_contestacao for update;
  if not found then
    raise exception 'Contestação não encontrada.';
  end if;
  if k.estado <> 'aberta' then
    raise exception 'Esta contestação já foi decidida por outro comissário.';
  end if;
  if p_estado = 'aberta' then
    raise exception 'Escolha manter ou corrigir.';
  end if;
  select * into c from corrida where id = k.corrida_id;
  select * into l from lobby where id = c.lobby_id;
  if not eh_administrador()
     and (l.host_id = v_usuario
          or exists (select 1 from resultado_corrida where corrida_id = c.id and piloto_id = v_usuario)) then
    raise exception 'Você correu nesta corrida: outro comissário ou o administrador decide.';
  end if;
  if v_resposta is null then
    raise exception 'Escreva a resposta para o piloto.';
  end if;
  if char_length(v_resposta) > param('contestacao_texto_max') then
    raise exception 'A resposta pode ter no máximo % caracteres.', param('contestacao_texto_max');
  end if;
  if p_estado = 'corrigida'
     and not c.tipo_mudado_por_supervisor
     and not exists (select 1 from log_edicao_resultado
                     where corrida_id = c.id and acao in ('correcao', 'mudanca_tipo')
                       and feito_em >= k.criada_em) then
    raise exception 'Publique a correção do resultado antes de marcar como corrigida.';
  end if;

  with fechadas as (
    update contestacao set estado = p_estado, decidida_por = v_usuario, decidida_em = now(), resposta = v_resposta
    where estado = 'aberta'
      and (id = k.id or (p_estado = 'corrigida' and corrida_id = c.id))
    returning piloto_id
  )
  select array_agg(distinct piloto_id), count(*) into v_avisar, v_qtd from fechadas;

  insert into notificacao (usuario_id, tipo, lobby_id, texto)
  select x, 'contestacao_decidida', l.id,
         format('Contestação do resultado de "%s": %s. %s',
                l.nome, case when p_estado = 'mantida' then 'resultado mantido' else 'resultado corrigido' end, v_resposta)
  from unnest(v_avisar || l.host_id) as x
  group by x;

  -- Os outros comissários: o caso sai da fila deles e fica no Histórico.
  select psn_id into v_decisor from piloto where id = v_usuario;
  insert into notificacao (usuario_id, tipo, lobby_id, texto, url)
  select p.id, 'contestacao_resolvida', l.id,
         format('%s resolvida por %s: "%s", %s. Não está mais pendente.',
                case when v_qtd > 1 then format('%s contestações do resultado', v_qtd) else 'Contestação do resultado' end,
                coalesce(v_decisor, 'um comissário'), l.nome,
                case when p_estado = 'mantida' then 'resultado mantido' else 'resultado corrigido' end),
         '/comissario'
  from piloto p
  where p.papel in ('supervisor', 'administrador') and p.removido_em is null
    and p.id <> v_usuario
    and p.id <> all (coalesce(v_avisar, '{}') || l.host_id);
end
$$;

revoke execute on function decidir_contestacao(uuid, estado_contestacao, text) from public, anon;
grant  execute on function decidir_contestacao(uuid, estado_contestacao, text) to authenticated;
