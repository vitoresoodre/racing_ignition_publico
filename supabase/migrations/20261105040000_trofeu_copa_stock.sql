-- Troféu da Copa Stock (seção 67.4, 04/11): ouro, prata e bronze para o Top 3 da soma das duas
-- Copa Stock ignition (a encerrada em 03/11 e a de 04/11), entregue à mão com trofeu_entregar,
-- como as Corujas. Abre a categoria, o texto do aviso e protege os troféus à mão na entrega do turno; nada é entregue aqui.

alter table trofeu drop constraint trofeu_categoria_check;
alter table trofeu add constraint trofeu_categoria_check
  check (categoria in ('ignicao', 'combustao', 'chama', 'faisca', 'corujas', 'copa_stock'));

create or replace function trofeu_avisar(p_piloto uuid, p_categoria text, p_posicao smallint, p_turno integer) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_metal text := case p_posicao when 1 then 'ouro' when 2 then 'prata' else 'bronze' end;
  v_nome  text := case p_categoria when 'ignicao' then 'da Ignição' when 'combustao' then 'da Combustão'
                    when 'chama' then 'da Chama' when 'faisca' then 'da Faísca'
                    when 'copa_stock' then 'da Copa Stock' else 'das Corujas' end;
begin
  insert into notificacao (usuario_id, tipo, texto, url)
  values (p_piloto, 'trofeu',
          format('🏆 Você ganhou o troféu de %s (%sº) %s no Turno %s! Ele já está na sua Sala de Troféus.',
                 v_metal, p_posicao, v_nome, p_turno),
          '/trofeus');
end
$$;

revoke execute on function trofeu_avisar(uuid, text, smallint, integer) from public, anon, authenticated;

-- A entrega do turno refaz só os troféus de divisão (antes: tudo menos as Corujas, o que apagaria a Copa Stock).
create or replace function trofeus_entregar_turno(p_numero integer) returns integer
language plpgsql security definer set search_path = public as $$
declare
  v_total integer;
  r record;
begin
  if auth.uid() is not null and not eh_administrador() then
    raise exception 'Só o administrador entrega troféus.';
  end if;
  if not exists (select 1 from turno where numero = p_numero and fechado_em is not null) then
    raise exception 'O turno % ainda não fechou.', p_numero;
  end if;

  drop table if exists trofeu_antes;
  create temp table trofeu_antes on commit drop as
    select piloto_id, categoria, posicao from trofeu
    where turno_numero = p_numero and categoria in ('ignicao', 'combustao', 'chama', 'faisca');
  delete from trofeu where turno_numero = p_numero and categoria in ('ignicao', 'combustao', 'chama', 'faisca');

  insert into trofeu (piloto_id, turno_numero, categoria, posicao, divisao, valor)
  select piloto_id, p_numero, divisao_nova::text, n, divisao_nova, pi_fechamento
  from (select tc.*, row_number() over (partition by tc.divisao_nova order by tc.posicao) as n
        from turno_classificacao tc where tc.turno_numero = p_numero) s
  where n <= 3;
  get diagnostics v_total = row_count;

  for r in
    select t.* from trofeu t
    where t.turno_numero = p_numero and t.categoria in ('ignicao', 'combustao', 'chama', 'faisca')
      and not exists (select 1 from trofeu_antes a
                      where a.piloto_id = t.piloto_id and a.categoria = t.categoria and a.posicao = t.posicao)
  loop
    perform trofeu_avisar(r.piloto_id, r.categoria, r.posicao, p_numero);
  end loop;
  return v_total;
end
$$;

revoke execute on function trofeus_entregar_turno(integer) from public, anon;
grant  execute on function trofeus_entregar_turno(integer) to authenticated;
