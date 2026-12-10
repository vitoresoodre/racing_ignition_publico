-- Rivais e arquétipo de piloto (seção 70, 04/11).
--
-- rivais(p_turno, p_piloto): o cara a cara do piloto com todos que dividiram o grid com ele
-- (largada com FIN, DNF ou DSQ dos dois, na mesma classe): corridas juntos, quantas vezes cada
-- um chegou na frente e o último duelo; com o rival (o placar mais equilibrado entre os que mais
-- correram com ele) e o freguês (o mais folgado sem derrota), as mesmas regras da retrospectiva.
-- p_turno null = desde sempre. duelos_com(p_outro, p_turno, p_piloto): as corridas dos dois juntos.
-- Só do Piloto Plus para cima (com `modulo_planos` = 1) e com `modulo_rivais` = 1 (0 = só o
-- administrador); no plano Piloto volta só `bloqueado`. O administrador vê a de qualquer piloto.
--
-- arquetipo(p_piloto): os números do turno aberto que decidem o arquétipo (Caçador de pole,
-- Escalador, Anfitrião, Coruja, Maratonista, Regular...; a regra fica em src/lib/retrospectiva.ts);
-- com menos de 5 corridas no turno aberto, os do último turno fechado. Aberto a todos (perfil).

insert into parametros (chave, valor, descricao) values
  ('modulo_rivais', 0, 'Rivais (seção 70): 0 só o administrador; 1 todos do Plus para cima')
on conflict (chave) do nothing;

-- Largadas (com FIN, DNF ou DSQ) num intervalo de horário de largada.
create function largadas_entre(p_inicio timestamptz, p_fim timestamptz)
returns table (corrida_id uuid, lobby_id uuid, nome text, pista text, horario timestamptz, host_id uuid,
               cfg jsonb, piloto_id uuid, posicao integer, status status_resultado, largada integer, classe text)
language sql stable security definer set search_path = public as $$
  select c.id, l.id, l.nome, split_part(l.pista, ' · ', 1), l.horario_largada, l.host_id, l.configuracoes,
         r.piloto_id, r.posicao, r.status, r.posicao_largada, coalesce(r.classe, '')
  from lobby l
  join corrida c on c.lobby_id = l.id
  join resultado_corrida r on r.corrida_id = c.id
  where l.estado <> 'cancelado' and r.piloto_id is not null and r.status <> 'DNS'
    and l.horario_largada >= p_inicio and l.horario_largada < p_fim
$$;
revoke execute on function largadas_entre(timestamptz, timestamptz) from public, anon, authenticated;

-- Quem vê os rivais: devolve o piloto a usar, ou null se for o convite (plano Piloto).
create function rivais_quem(p_piloto uuid) returns uuid
language plpgsql stable security definer set search_path = public as $$
declare v_eu uuid := case when p_piloto is not null and eh_administrador() then p_piloto else auth.uid() end;
begin
  if v_eu is null then raise exception 'Entre na sua conta.'; end if;
  if eh_administrador() then return v_eu; end if;
  if param('modulo_rivais') < 1 then raise exception 'A tela de rivais ainda não abriu.'; end if;
  if param('modulo_planos') >= 1 and plano_vigente(v_eu) = 'piloto' then return null; end if;
  return v_eu;
end
$$;
revoke execute on function rivais_quem(uuid) from public, anon, authenticated;

create function rivais(p_turno integer default null, p_piloto uuid default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_eu uuid := rivais_quem(p_piloto);
  v_ini timestamptz := '-infinity';
  v_fim timestamptz := 'infinity';
  v_out jsonb;
begin
  if v_eu is null then return jsonb_build_object('bloqueado', true); end if;
  if p_turno is not null then
    select inicio, fim into v_ini, v_fim from turno where numero = p_turno;
    if v_ini is null then raise exception 'Turno % não existe.', p_turno; end if;
  end if;

  with
  larg as (select * from largadas_entre(v_ini, v_fim)),
  eu as (select * from larg where piloto_id = v_eu),
  pares as (
    select o.piloto_id, m.corrida_id, m.lobby_id, m.nome, m.pista, m.horario,
           m.posicao as minha, m.status as meu_status, o.posicao as dele, o.status as status_dele,
           (m.status = 'FIN' and (o.status <> 'FIN' or m.posicao < o.posicao)) as ganhei,
           (o.status = 'FIN' and (m.status <> 'FIN' or o.posicao < m.posicao)) as perdi
    from eu m join larg o on o.corrida_id = m.corrida_id and o.piloto_id <> v_eu and o.classe = m.classe
  ),
  duelos as (
    select piloto_id, count(*) as n, count(*) filter (where ganhei) as eu, count(*) filter (where perdi) as ele,
           max(horario) as ultima
    from pares group by piloto_id
  ),
  rival as (
    select * from duelos where n >= greatest(3, (select max(n) from duelos) / 2.0)
    order by abs(eu - ele), n desc, eu desc limit 1
  ),
  fregues as (
    select * from duelos where ele = 0 and eu >= 5 and piloto_id is distinct from (select piloto_id from rival)
    order by eu desc limit 1
  ),
  ultimo as (
    select distinct on (piloto_id) piloto_id, lobby_id, nome, pista, horario, minha, meu_status, dele, status_dele
    from pares order by piloto_id, horario desc
  ),
  lista as (
    select d.*, p.psn_id, to_jsonb(u) - 'piloto_id' as duelo
    from duelos d join piloto p on p.id = d.piloto_id join ultimo u on u.piloto_id = d.piloto_id
    order by d.n desc, d.eu desc, p.psn_id limit 150
  )
  select jsonb_build_object(
    'bloqueado', false, 'turno', p_turno,
    'psn', (select psn_id from piloto where id = v_eu),
    'corridas', (select count(*) from eu),
    'rival', (select jsonb_build_object('piloto_id', r.piloto_id, 'psn', p.psn_id, 'n', r.n, 'eu', r.eu, 'ele', r.ele)
              from rival r join piloto p on p.id = r.piloto_id),
    'fregues', (select jsonb_build_object('piloto_id', f.piloto_id, 'psn', p.psn_id, 'n', f.n, 'eu', f.eu, 'ele', f.ele)
                from fregues f join piloto p on p.id = f.piloto_id),
    'lista', (select coalesce(jsonb_agg(jsonb_build_object('piloto_id', piloto_id, 'psn', psn_id, 'n', n, 'eu', eu, 'ele', ele,
                                                          'ultimo', duelo) order by n desc, eu desc, psn_id), '[]') from lista)
  ) into v_out;
  return v_out;
end
$$;
revoke execute on function rivais(integer, uuid) from public, anon;
grant  execute on function rivais(integer, uuid) to authenticated;

create function duelos_com(p_outro uuid, p_turno integer default null, p_piloto uuid default null) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_eu uuid := rivais_quem(p_piloto);
  v_ini timestamptz := '-infinity';
  v_fim timestamptz := 'infinity';
begin
  if v_eu is null then return jsonb_build_object('bloqueado', true); end if;
  if p_turno is not null then select inicio, fim into v_ini, v_fim from turno where numero = p_turno; end if;
  return jsonb_build_object('bloqueado', false, 'corridas', (
    select coalesce(jsonb_agg(jsonb_build_object(
             'lobby_id', m.lobby_id, 'nome', m.nome, 'pista', m.pista, 'horario', m.horario,
             'minha', m.posicao, 'meu_status', m.status, 'dele', o.posicao, 'status_dele', o.status)
           order by m.horario desc), '[]')
    from largadas_entre(v_ini, v_fim) m
    join largadas_entre(v_ini, v_fim) o on o.corrida_id = m.corrida_id and o.piloto_id = p_outro and o.classe = m.classe
    where m.piloto_id = v_eu));
end
$$;
revoke execute on function duelos_com(uuid, integer, uuid) from public, anon;
grant  execute on function duelos_com(uuid, integer, uuid) to authenticated;

-- Números do arquétipo num turno (todos os pilotos, para os percentis).
create function arquetipo_no_turno(p_piloto uuid, p_turno integer) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  t turno;
  b record;
  v_total integer;
begin
  select * into t from turno where numero = p_turno;
  select count(*) into v_total from estatisticas_turno_base(p_turno);
  select * into b from estatisticas_turno_base(p_turno) where piloto_id = p_piloto;
  if b.piloto_id is null then return jsonb_build_object('turno', p_turno, 'corridas', 0); end if;
  return (
    with larg as (select * from largadas_entre(t.inicio, t.fim)),
    ganhas as (select piloto_id, sum(largada - posicao) filter (where largada > posicao) as n
               from larg where status = 'FIN' and largada is not null group by piloto_id),
    base as (select * from estatisticas_turno_base(p_turno)),
    minhas as (select coalesce((select n from ganhas where piloto_id = p_piloto), 0) as n)
    select jsonb_build_object(
      'turno', p_turno, 'fechado', t.fechado_em is not null,
      'corridas', b.corridas, 'poles', b.poles, 'voltas', b.voltas, 'dnf', b.dnf, 'dsq', b.dsq,
      'posicoes_ganhas', (select n from minhas),
      'pct', jsonb_build_object(
        'poles', (select round(100.0 * count(*) filter (where x.poles < b.poles) / greatest(v_total, 1)) from base x),
        'voltas', (select round(100.0 * count(*) filter (where x.voltas < b.voltas) / greatest(v_total, 1)) from base x)),
      'pct_ganhas', (select round(100.0 * count(*) filter (where coalesce(g.n, 0) < (select n from minhas)) / greatest(v_total, 1))
                     from base x left join ganhas g on g.piloto_id = x.piloto_id),
      'host', jsonb_build_object('n', (select count(distinct lobby_id) from larg where host_id = p_piloto)),
      'coruja', (select count(*) from larg where piloto_id = p_piloto
                   and (extract(hour from horario at time zone 'America/Sao_Paulo') >= 23
                        or extract(hour from horario at time zone 'America/Sao_Paulo') < 5)))
  );
end
$$;
revoke execute on function arquetipo_no_turno(uuid, integer) from public, anon, authenticated;

create function arquetipo(p_piloto uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_aberto integer := (select numero from turno where fechado_em is null order by numero desc limit 1);
  v_fechado integer := (select numero from turno where fechado_em is not null order by numero desc limit 1);
  j jsonb;
begin
  if auth.uid() is null then raise exception 'Entre na sua conta.'; end if;
  if v_aberto is not null then
    j := arquetipo_no_turno(p_piloto, v_aberto);
    if (j ->> 'corridas')::int >= 5 or v_fechado is null then return j; end if;
  end if;
  if v_fechado is not null then return arquetipo_no_turno(p_piloto, v_fechado); end if;
  return jsonb_build_object('corridas', 0);
end
$$;
revoke execute on function arquetipo(uuid) from public, anon;
grant  execute on function arquetipo(uuid) to authenticated;
