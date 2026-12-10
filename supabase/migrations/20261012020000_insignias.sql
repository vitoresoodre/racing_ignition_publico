-- Racing Ignition — "selos" passam a se chamar "insígnias" na tela (12/10, pedido do Vitor; seção 40)
--
-- Só os textos que o piloto lê: o aviso do vencedor do evento, o erro de evento sem pontos
-- (encerrar_evento, igual a 20261010010000_evento.sql) e os avisos dos líderes do turno
-- (turno_premiar, igual a 20261011030000_lideres_turno.sql). Nomes de tabelas, funções e
-- parâmetros (modulo_selos, selo_<selo>_<nivel>, evento_selo) não mudam.

update notificacao set texto = replace(texto, 'e ganhou o selo no seu perfil.', 'e ganhou a insígnia no seu perfil.')
where texto like '%e ganhou o selo no seu perfil.';

create or replace function encerrar_evento(p_evento uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  e      evento;
  v_max  numeric;
  v      record;
begin
  if not eh_administrador() then
    raise exception 'Só o administrador encerra eventos.';
  end if;
  select * into e from evento where id = p_evento for update;
  if not found then
    raise exception 'Evento não encontrado.';
  end if;
  if exists (select 1 from evento_lobby el join lobby lo on lo.id = el.lobby_id
             left join corrida c on c.lobby_id = lo.id
             where el.evento_id = p_evento and lo.estado <> 'cancelado'
               and (c.id is null or c.pi_processado_em is null)) then
    raise exception 'Ainda há corrida do evento sem resultado publicado (ou com o PI na fila).';
  end if;
  select max(pontos) into v_max from evento_classificacao(p_evento);
  if v_max is null or v_max <= 0 then
    raise exception 'Nenhum piloto pontuou no evento: não há a quem dar a insígnia.';
  end if;

  -- Quem deixou de ser o primeiro (correção) perde o selo; quem passou a ser ganha e é avisado.
  delete from evento_selo s
  where s.evento_id = p_evento
    and s.piloto_id not in (select k.piloto_id from evento_classificacao(p_evento) k where k.pontos = v_max);
  for v in select k.piloto_id from evento_classificacao(p_evento) k where k.pontos = v_max loop
    if exists (select 1 from evento_selo where evento_id = p_evento and piloto_id = v.piloto_id) then
      update evento_selo set pontos = v_max where evento_id = p_evento and piloto_id = v.piloto_id;
    else
      insert into evento_selo (evento_id, piloto_id, pontos) values (p_evento, v.piloto_id, v_max);
      perform notificar(v.piloto_id, 'evento_selo', null,
        format('🏆 Você venceu o evento "%s" e ganhou a insígnia no seu perfil.', e.nome));
    end if;
  end loop;
  update evento set encerrado_em = coalesce(encerrado_em, now()) where id = p_evento;
end
$$;

create or replace function turno_premiar(p_numero integer) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_avisa boolean := coalesce(param('modulo_selos'), 0) >= 1;
  lin     record;
begin
  if p_numero < 1 or not exists (select 1 from turno where numero = p_numero and fechado_em is not null) then
    return;
  end if;

  create temp table if not exists turno_lider_antes (tipo text, divisao divisao, piloto_id uuid) on commit drop;
  delete from turno_lider_antes where true;
  insert into turno_lider_antes select tipo, divisao, piloto_id from turno_lider where turno_numero = p_numero;
  delete from turno_lider where turno_numero = p_numero;

  insert into turno_lider (turno_numero, tipo, divisao, piloto_id, posicao_fim, pi_fechamento, corridas_turno)
  select distinct on (tc.divisao_nova)
         p_numero, 'top1', tc.divisao_nova, tc.piloto_id, tc.posicao, tc.pi_fechamento, tc.corridas_turno
  from turno_classificacao tc
  where tc.turno_numero = p_numero
  order by tc.divisao_nova, tc.posicao;

  insert into turno_lider (turno_numero, tipo, piloto_id, posicao_fim, posicao_inicio, posicoes, pi_fechamento, corridas_turno)
  select p_numero, 'progressao', a.piloto_id, a.posicao, b.posicao, b.posicao - a.posicao, a.pi_fechamento, a.corridas_turno
  from turno_classificacao a
  join turno_classificacao b on b.turno_numero = p_numero - 1 and b.piloto_id = a.piloto_id
  where a.turno_numero = p_numero and b.posicao > a.posicao
  order by b.posicao - a.posicao desc, a.posicao
  limit 1;

  if v_avisa then
    for lin in
      select tl.* from turno_lider tl
      where tl.turno_numero = p_numero
        and not exists (select 1 from turno_lider_antes x
                        where x.tipo = tl.tipo and x.piloto_id = tl.piloto_id and x.divisao is not distinct from tl.divisao)
    loop
      perform notificar(lin.piloto_id, 'turno_lider', null, case lin.tipo
        when 'top1' then format('🏆 Você fechou o Turno %s como Top 1 da %s! A insígnia já está no seu perfil.',
                                p_numero, nome_divisao(lin.divisao))
        else format('📈 Maior progressão do Turno %s: você subiu %s no ranking (%sº → %sº). A insígnia já está no seu perfil.',
                    p_numero, case when lin.posicoes = 1 then '1 posição' else lin.posicoes || ' posições' end,
                    lin.posicao_inicio, lin.posicao_fim) end);
    end loop;
  end if;

  update turno set lideres_em = now() where numero = p_numero;
end
$$;
