-- Troféus dos campeões (seção 67, 03/11): ouro, prata e bronze do Top 3 de cada divisão no
-- fechamento do turno e das Corujas (soma dos eventos da coruja). Um troféu é uma linha;
-- a tela é a Sala de Troféus (/trofeus) e o bloco no perfil.
--
-- A entrega do turno (trofeus_entregar_turno) ainda NÃO roda sozinha no fechamento: o Turno 1
-- fecha em 04/11 e a entrega é feita à mão depois; ligar no turno_premiar depois de conferida.

create table trofeu (
  id           bigint generated always as identity primary key,
  piloto_id    uuid not null references piloto (id) on delete cascade,
  turno_numero integer not null references turno (numero),
  categoria    text not null check (categoria in ('ignicao', 'combustao', 'chama', 'faisca', 'corujas')),
  posicao      smallint not null check (posicao between 1 and 3),
  -- divisão do piloto na entrega (a cor do vórtice cai para ela se o piloto ficar sem divisão)
  divisao      divisao,
  -- PI no fechamento (divisão) ou pontos somados (evento)
  valor        numeric,
  criado_em    timestamptz not null default now(),
  unique (turno_numero, categoria, piloto_id)
);
create index trofeu_piloto on trofeu (piloto_id, turno_numero desc);
create index trofeu_turno on trofeu (turno_numero, categoria, posicao);

alter table trofeu enable row level security;
create policy leitura on trofeu for select to authenticated using (true);
grant select on trofeu to authenticated, service_role;

-- Aviso do troféu, com link para a Sala de Troféus.
create function trofeu_avisar(p_piloto uuid, p_categoria text, p_posicao smallint, p_turno integer) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_metal text := case p_posicao when 1 then 'ouro' when 2 then 'prata' else 'bronze' end;
  v_nome  text := case p_categoria when 'ignicao' then 'Ignição' when 'combustao' then 'Combustão'
                    when 'chama' then 'Chama' when 'faisca' then 'Faísca' else 'Corujas' end;
begin
  insert into notificacao (usuario_id, tipo, texto, url)
  values (p_piloto, 'trofeu',
          format('🏆 Você ganhou o troféu de %s (%sº) %s no Turno %s! Ele já está na sua Sala de Troféus.',
                 v_metal, p_posicao, case when p_categoria = 'corujas' then 'das Corujas' else 'da ' || v_nome end, p_turno),
          '/trofeus');
end
$$;

-- Top 3 de cada divisão no fechamento do turno (a ordem do fechamento já tem os desempates).
-- Refaz os troféus de divisão do turno; avisa só quem ganhou um troféu novo.
-- Pelo site, só o administrador; direto no banco (sem login), o dono do projeto.
create function trofeus_entregar_turno(p_numero integer) returns integer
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
    where turno_numero = p_numero and categoria <> 'corujas';
  delete from trofeu where turno_numero = p_numero and categoria <> 'corujas';

  insert into trofeu (piloto_id, turno_numero, categoria, posicao, divisao, valor)
  select piloto_id, p_numero, divisao_nova::text, n, divisao_nova, pi_fechamento
  from (select tc.*, row_number() over (partition by tc.divisao_nova order by tc.posicao) as n
        from turno_classificacao tc where tc.turno_numero = p_numero) s
  where n <= 3;
  get diagnostics v_total = row_count;

  for r in
    select t.* from trofeu t
    where t.turno_numero = p_numero and t.categoria <> 'corujas'
      and not exists (select 1 from trofeu_antes a
                      where a.piloto_id = t.piloto_id and a.categoria = t.categoria and a.posicao = t.posicao)
  loop
    perform trofeu_avisar(r.piloto_id, r.categoria, r.posicao, p_numero);
  end loop;
  return v_total;
end
$$;

-- Troféu dado à mão (Corujas e outros eventos somados): a cor do vórtice é a divisão de hoje do piloto.
create function trofeu_entregar(p_piloto uuid, p_turno integer, p_categoria text, p_posicao smallint, p_valor numeric)
returns void
language plpgsql security definer set search_path = public as $$
begin
  if auth.uid() is not null and not eh_administrador() then
    raise exception 'Só o administrador entrega troféus.';
  end if;
  insert into trofeu (piloto_id, turno_numero, categoria, posicao, divisao, valor)
  values (p_piloto, p_turno, p_categoria, p_posicao, (select divisao from piloto where id = p_piloto), p_valor)
  on conflict (turno_numero, categoria, piloto_id) do update set posicao = excluded.posicao, valor = excluded.valor;
  perform trofeu_avisar(p_piloto, p_categoria, p_posicao, p_turno);
end
$$;

revoke execute on function trofeu_avisar(uuid, text, smallint, integer) from public, anon, authenticated;
revoke execute on function trofeus_entregar_turno(integer) from public, anon;
grant  execute on function trofeus_entregar_turno(integer) to authenticated;
revoke execute on function trofeu_entregar(uuid, integer, text, smallint, numeric) from public, anon;
grant  execute on function trofeu_entregar(uuid, integer, text, smallint, numeric) to authenticated;
