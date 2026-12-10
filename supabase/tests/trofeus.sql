-- Troféus (seção 67): entrega do Top 3 de cada divisão a partir do fechamento do turno 0
-- (já fechado na produção) e o troféu dado à mão. O erro final desfaz tudo.
do $$
declare
  v_esperado integer;
  v_total    integer;
  v_avisos   integer;
  v_piloto   uuid;
begin
  select coalesce(sum(least(3, n)), 0) into v_esperado
  from (select count(*) as n from turno_classificacao where turno_numero = 0 group by divisao_nova) s;

  v_total := trofeus_entregar_turno(0);
  if v_total <> v_esperado then
    raise exception 'Esperava % troféus, vieram %.', v_esperado, v_total;
  end if;
  if exists (select 1 from trofeu where turno_numero = 0 group by categoria, posicao having count(*) > 1) then
    raise exception 'Posição repetida numa divisão.';
  end if;
  if exists (select 1 from trofeu t join turno_classificacao tc on tc.turno_numero = 0 and tc.piloto_id = t.piloto_id
             where t.turno_numero = 0 and t.categoria <> tc.divisao_nova::text) then
    raise exception 'Troféu na divisão errada.';
  end if;
  -- o 1º de cada divisão é quem tem a melhor posição no fechamento
  if exists (select 1 from trofeu t
             where t.turno_numero = 0 and t.posicao = 1
               and exists (select 1 from turno_classificacao a, turno_classificacao b
                           where a.turno_numero = 0 and b.turno_numero = 0 and a.piloto_id = t.piloto_id
                             and b.divisao_nova = a.divisao_nova and b.posicao < a.posicao)) then
    raise exception 'O ouro não ficou com o primeiro da divisão.';
  end if;
  select count(*) into v_avisos from notificacao where tipo = 'trofeu' and criada_em >= now() - interval '1 minute';
  if v_avisos <> v_esperado then
    raise exception 'Esperava % avisos, vieram %.', v_esperado, v_avisos;
  end if;

  -- refazer não duplica nem avisa de novo
  v_total := trofeus_entregar_turno(0);
  if (select count(*) from trofeu where turno_numero = 0) <> v_esperado then
    raise exception 'Refazer duplicou troféus.';
  end if;
  if (select count(*) from notificacao where tipo = 'trofeu' and criada_em >= now() - interval '1 minute') <> v_avisos then
    raise exception 'Refazer avisou de novo.';
  end if;

  -- troféu à mão (Corujas), com a divisão de hoje do piloto
  select id into v_piloto from piloto where removido_em is null and divisao is not null limit 1;
  perform trofeu_entregar(v_piloto, 0, 'corujas', 1::smallint, 180);
  if not exists (select 1 from trofeu t join piloto p on p.id = t.piloto_id
                 where t.piloto_id = v_piloto and t.categoria = 'corujas' and t.divisao = p.divisao and t.valor = 180) then
    raise exception 'Troféu à mão não gravou.';
  end if;
  -- a entrega do turno não apaga os troféus dados à mão
  perform trofeus_entregar_turno(0);
  if not exists (select 1 from trofeu where piloto_id = v_piloto and categoria = 'corujas') then
    raise exception 'A entrega do turno apagou o troféu das Corujas.';
  end if;

  raise exception 'OK: troféus passou';
end
$$;
