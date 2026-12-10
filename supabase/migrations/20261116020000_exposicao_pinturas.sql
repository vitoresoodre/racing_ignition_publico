-- Racing Ignition — exposição das pinturas do campeonato (16/11, seção 79 da especificação)
--
-- Pedido do Vitor para a Copa GOJIRA, feito genérico (vale para qualquer campeonato):
-- - O administrador abre a exposição de um campeonato com o prazo do envio e o da votação.
-- - Só quem está inscrito no campeonato (titular ou reserva) põe a sua pintura: até 3 fotos e um
--   nome opcional; troca e apaga enquanto o envio está aberto. Saiu do campeonato (a inscrição
--   some), a pintura e os votos nela saem junto (cascata).
-- - Qualquer piloto do app vota uma vez (troca o voto até fechar), nunca na própria pintura.
-- - Placar escondido durante a votação (só o administrador vê); depois do prazo, todos veem os
--   votos e o vencedor: mais votos e, no empate, quem enviou a pintura primeiro. Prêmio à mão.
-- - Liberação: modulo_exposicao_pintura (0 só o administrador, 1 todos).
-- - Fotos no espaço público "pinturas", pasta <campeonato>/<piloto>/.

insert into parametros (chave, valor, descricao) values
  ('modulo_exposicao_pintura', 0, 'Exposição das pinturas do campeonato (seção 79): 0 só o administrador, 1 todos')
on conflict (chave) do nothing;

-- ---------------------------------------------------------------------------
-- 1. Tabelas (lidas e gravadas só pelas funções abaixo)
-- ---------------------------------------------------------------------------

create table exposicao_pintura (
  campeonato_id uuid primary key references campeonato (id) on delete cascade,
  envio_ate     timestamptz not null,
  votacao_de    timestamptz not null,
  votacao_ate   timestamptz not null,
  criada_por    uuid references piloto (id) on delete set null,
  criada_em     timestamptz not null default now(),
  check (votacao_ate > votacao_de),
  check (envio_ate <= votacao_ate)
);

create table pintura (
  campeonato_id uuid not null,
  piloto_id     uuid not null,
  fotos         text[] not null check (cardinality(fotos) between 1 and 3),
  nome          text check (char_length(nome) <= 40),
  enviada_em    timestamptz not null default clock_timestamp(),
  atualizada_em timestamptz not null default clock_timestamp(),
  primary key (campeonato_id, piloto_id),
  foreign key (campeonato_id) references exposicao_pintura (campeonato_id) on delete cascade,
  -- Só quem está inscrito: a inscrição saiu, a pintura sai.
  foreign key (campeonato_id, piloto_id) references campeonato_inscricao (campeonato_id, piloto_id) on delete cascade
);

create table pintura_voto (
  campeonato_id uuid not null,
  eleitor_id    uuid not null references piloto (id) on delete cascade,
  piloto_id     uuid not null,
  votado_em     timestamptz not null default clock_timestamp(),
  primary key (campeonato_id, eleitor_id),
  foreign key (campeonato_id, piloto_id) references pintura (campeonato_id, piloto_id) on delete cascade,
  check (eleitor_id <> piloto_id)
);

create index pintura_voto_pintura on pintura_voto (campeonato_id, piloto_id);

alter table exposicao_pintura enable row level security;
alter table pintura           enable row level security;
alter table pintura_voto      enable row level security;
grant select, insert, update, delete on exposicao_pintura, pintura, pintura_voto to service_role;

-- ---------------------------------------------------------------------------
-- 2. Apoio
-- ---------------------------------------------------------------------------

create function exposicao_pintura_liberada() returns boolean
language sql stable security definer set search_path = public as $$
  select coalesce(param('modulo_exposicao_pintura'), 0) >= 1 or eh_administrador()
$$;

-- O piloto logado pode gravar fotos na pasta deste campeonato agora? (usada pelo Storage)
create function pode_enviar_pintura(p_campeonato text) returns boolean
language sql stable security definer set search_path = public as $$
  select p_campeonato ~ '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
     and exposicao_pintura_liberada()
     and exists (select 1 from exposicao_pintura e
                 join campeonato_inscricao i on i.campeonato_id = e.campeonato_id and i.piloto_id = auth.uid()
                 where e.campeonato_id = p_campeonato::uuid and now() < e.envio_ate)
$$;

-- ---------------------------------------------------------------------------
-- 3. Administrador abre (ou muda os prazos da) exposição
-- ---------------------------------------------------------------------------

create function abrir_exposicao_pintura(p_campeonato uuid, p_envio_ate timestamptz,
                                        p_votacao_de timestamptz, p_votacao_ate timestamptz) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not eh_administrador() then
    raise exception 'Só o administrador abre a exposição das pinturas.';
  end if;
  if not exists (select 1 from campeonato where id = p_campeonato) then
    raise exception 'Campeonato não encontrado.';
  end if;
  insert into exposicao_pintura (campeonato_id, envio_ate, votacao_de, votacao_ate, criada_por)
  values (p_campeonato, p_envio_ate, p_votacao_de, p_votacao_ate, auth.uid())
  on conflict (campeonato_id) do update
    set envio_ate = excluded.envio_ate, votacao_de = excluded.votacao_de, votacao_ate = excluded.votacao_ate;
end
$$;

-- ---------------------------------------------------------------------------
-- 4. Piloto inscrito põe, troca e tira a pintura
-- ---------------------------------------------------------------------------

create function salvar_pintura(p_campeonato uuid, p_fotos text[], p_nome text) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_eu   uuid := usuario_atual();
  v_nome text := nullif(regexp_replace(trim(coalesce(p_nome, '')), '\s+', ' ', 'g'), '');
  e      exposicao_pintura;
  f      text;
begin
  if not exposicao_pintura_liberada() then
    raise exception 'A exposição das pinturas não está liberada.';
  end if;
  select * into e from exposicao_pintura where campeonato_id = p_campeonato;
  if not found then
    raise exception 'Este campeonato não tem exposição de pinturas.';
  end if;
  if now() >= e.envio_ate then
    raise exception 'O envio das pinturas já fechou.';
  end if;
  if not exists (select 1 from campeonato_inscricao where campeonato_id = p_campeonato and piloto_id = v_eu) then
    raise exception 'Só quem está inscrito no campeonato põe a pintura na exposição.';
  end if;
  if p_fotos is null or cardinality(p_fotos) not between 1 and 3 then
    raise exception 'Envie de 1 a 3 fotos da pintura.';
  end if;
  foreach f in array p_fotos loop
    if f is null or f not like p_campeonato::text || '/' || v_eu::text || '/%' or char_length(f) > 200 then
      raise exception 'Foto fora da pasta do piloto.';
    end if;
  end loop;
  if char_length(v_nome) > 40 then
    raise exception 'O nome da pintura pode ter no máximo 40 caracteres.';
  end if;
  insert into pintura (campeonato_id, piloto_id, fotos, nome)
  values (p_campeonato, v_eu, p_fotos, v_nome)
  on conflict (campeonato_id, piloto_id) do update
    set fotos = excluded.fotos, nome = excluded.nome, atualizada_em = clock_timestamp();
end
$$;

-- O dono tira a sua enquanto o envio está aberto; o administrador tira qualquer uma, a qualquer hora.
-- Devolve as fotos, para o site apagar os arquivos.
create function apagar_pintura(p_campeonato uuid, p_piloto uuid default null) returns text[]
language plpgsql security definer set search_path = public as $$
declare
  v_eu    uuid := usuario_atual();
  v_alvo  uuid := coalesce(p_piloto, v_eu);
  v_fotos text[];
begin
  if v_alvo <> v_eu and not eh_administrador() then
    raise exception 'Só o administrador tira a pintura de outro piloto.';
  end if;
  if not eh_administrador() and not exists (select 1 from exposicao_pintura
                                            where campeonato_id = p_campeonato and now() < envio_ate) then
    raise exception 'O envio já fechou: a pintura fica na exposição.';
  end if;
  delete from pintura where campeonato_id = p_campeonato and piloto_id = v_alvo returning fotos into v_fotos;
  return coalesce(v_fotos, '{}');
end
$$;

-- ---------------------------------------------------------------------------
-- 5. Voto: um por piloto, troca até fechar, nunca na própria pintura (null tira o voto)
-- ---------------------------------------------------------------------------

create function votar_pintura(p_campeonato uuid, p_piloto uuid) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_eu uuid := usuario_atual();
  e    exposicao_pintura;
begin
  if not exposicao_pintura_liberada() then
    raise exception 'A exposição das pinturas não está liberada.';
  end if;
  select * into e from exposicao_pintura where campeonato_id = p_campeonato;
  if not found then
    raise exception 'Este campeonato não tem exposição de pinturas.';
  end if;
  if now() < e.votacao_de then
    raise exception 'A votação ainda não abriu.';
  end if;
  if now() >= e.votacao_ate then
    raise exception 'A votação já fechou.';
  end if;
  if not exists (select 1 from piloto where id = v_eu and exclusao_pedida_em is null) then
    raise exception 'Sua conta não pode votar.';
  end if;
  if p_piloto is null then
    delete from pintura_voto where campeonato_id = p_campeonato and eleitor_id = v_eu;
    return;
  end if;
  if p_piloto = v_eu then
    raise exception 'Você não vota na sua própria pintura.';
  end if;
  if not exists (select 1 from pintura where campeonato_id = p_campeonato and piloto_id = p_piloto) then
    raise exception 'Pintura não encontrada.';
  end if;
  insert into pintura_voto (campeonato_id, eleitor_id, piloto_id)
  values (p_campeonato, v_eu, p_piloto)
  on conflict (campeonato_id, eleitor_id) do update set piloto_id = excluded.piloto_id, votado_em = clock_timestamp();
end
$$;

-- ---------------------------------------------------------------------------
-- 6. Leitura: a página da exposição e o cartão do Início
-- ---------------------------------------------------------------------------

create function exposicao_pinturas(p_campeonato uuid) returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_eu      uuid := usuario_atual();
  v_admin   boolean := eh_administrador();
  e         exposicao_pintura;
  v_fechou  boolean;
  v_placar  boolean;
  v_lista   jsonb;
begin
  if not exposicao_pintura_liberada() then
    raise exception 'A exposição das pinturas não está liberada.';
  end if;
  select * into e from exposicao_pintura where campeonato_id = p_campeonato;
  if not found then
    raise exception 'Este campeonato não tem exposição de pinturas.';
  end if;
  v_fechou := now() >= e.votacao_ate;
  v_placar := v_fechou or v_admin;

  select coalesce(jsonb_agg(jsonb_build_object(
           'piloto_id', x.piloto_id, 'psn_id', x.psn_id, 'avatar_caminho', x.avatar_caminho,
           'fotos', x.fotos, 'nome', x.nome, 'enviada_em', x.enviada_em,
           'votos', case when v_placar then x.votos end,
           'posicao', case when v_placar then x.posicao end)
         order by case when v_placar then x.posicao end, x.enviada_em), '[]')
    into v_lista
    from (select p.piloto_id, pl.psn_id, pl.avatar_caminho, p.fotos, p.nome, p.enviada_em,
                 count(v.eleitor_id)::int as votos,
                 row_number() over (order by count(v.eleitor_id) desc, p.enviada_em)::int as posicao
            from pintura p
            join piloto pl on pl.id = p.piloto_id
            left join pintura_voto v on v.campeonato_id = p.campeonato_id and v.piloto_id = p.piloto_id
           where p.campeonato_id = p_campeonato
           group by p.piloto_id, pl.psn_id, pl.avatar_caminho, p.fotos, p.nome, p.enviada_em) x;

  return jsonb_build_object(
    'campeonato_id', e.campeonato_id,
    'campeonato', (select nome from campeonato where id = e.campeonato_id),
    'paddock', (select jsonb_build_object('id', d.id, 'nome', d.nome) from campeonato c join paddock d on d.id = c.paddock_id
                 where c.id = e.campeonato_id),
    'envio_ate', e.envio_ate, 'votacao_de', e.votacao_de, 'votacao_ate', e.votacao_ate,
    'envio_aberto', now() < e.envio_ate,
    'votacao_aberta', now() >= e.votacao_de and not v_fechou,
    'fechou', v_fechou,
    'placar', v_placar,
    'total_votos', case when v_placar then (select count(*) from pintura_voto where campeonato_id = p_campeonato) end,
    'inscrito', exists (select 1 from campeonato_inscricao where campeonato_id = p_campeonato and piloto_id = v_eu),
    'meu_voto', (select piloto_id from pintura_voto where campeonato_id = p_campeonato and eleitor_id = v_eu),
    'pinturas', v_lista);
end
$$;

-- Exposições com envio ou votação abertos (cartão do Início; vazio se não liberada).
create function exposicoes_pintura_abertas() returns jsonb
language plpgsql stable security definer set search_path = public as $$
declare
  v_eu uuid := usuario_atual();
begin
  if not exposicao_pintura_liberada() then
    return '[]';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'campeonato_id', e.campeonato_id, 'campeonato', c.nome,
             'votacao_ate', e.votacao_ate, 'votacao_aberta', now() >= e.votacao_de,
             'pinturas', (select count(*) from pintura p where p.campeonato_id = e.campeonato_id),
             'capa', (select p.fotos[1] from pintura p where p.campeonato_id = e.campeonato_id
                       order by p.atualizada_em desc limit 1),
             'votei', exists (select 1 from pintura_voto v where v.campeonato_id = e.campeonato_id and v.eleitor_id = v_eu),
             'inscrito', exists (select 1 from campeonato_inscricao i where i.campeonato_id = e.campeonato_id and i.piloto_id = v_eu))
           order by e.votacao_ate)
      from exposicao_pintura e
      join campeonato c on c.id = e.campeonato_id
     where now() < e.votacao_ate), '[]');
end
$$;

-- ---------------------------------------------------------------------------
-- 7. Storage: espaço público "pinturas", pasta <campeonato>/<piloto>/
-- ---------------------------------------------------------------------------

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('pinturas', 'pinturas', true, 1572864, array['image/jpeg', 'image/webp'])
on conflict (id) do nothing;

create policy "pintura: inscrito envia na própria pasta" on storage.objects
  for insert to authenticated
  with check (bucket_id = 'pinturas'
              and (((storage.foldername(name))[2] = (select auth.uid())::text
                    and pode_enviar_pintura((storage.foldername(name))[1]))
                   or (select eh_administrador())));
create policy "pintura: dono ou administrador apaga" on storage.objects
  for delete to authenticated
  using (bucket_id = 'pinturas'
         and ((storage.foldername(name))[2] = (select auth.uid())::text or (select eh_administrador())));
create policy "pintura: dono ou administrador lê" on storage.objects
  for select to authenticated
  using (bucket_id = 'pinturas'
         and ((storage.foldername(name))[2] = (select auth.uid())::text or (select eh_administrador())));

-- ---------------------------------------------------------------------------
-- 8. Copa GOJIRA: envio e votação abertos já, até o fim do dia da última etapa (05/12)
-- ---------------------------------------------------------------------------

insert into exposicao_pintura (campeonato_id, envio_ate, votacao_de, votacao_ate)
select id, '2026-12-05 23:59:00-03', now(), '2026-12-05 23:59:00-03'
  from campeonato where id = '785d7e23-ba86-427a-a094-e99d9ebcb3e3'
on conflict (campeonato_id) do nothing;

-- ---------------------------------------------------------------------------
-- 9. Permissões das funções (uma a uma)
-- ---------------------------------------------------------------------------

-- Internas
revoke execute on function exposicao_pintura_liberada()                                      from public, anon, authenticated;

-- Storage (roda como o piloto logado)
revoke execute on function pode_enviar_pintura(text)                                          from public, anon;
grant  execute on function pode_enviar_pintura(text)                                          to authenticated;

-- Ações e leituras do site
revoke execute on function abrir_exposicao_pintura(uuid, timestamptz, timestamptz, timestamptz) from public, anon;
revoke execute on function salvar_pintura(uuid, text[], text)                                  from public, anon;
revoke execute on function apagar_pintura(uuid, uuid)                                          from public, anon;
revoke execute on function votar_pintura(uuid, uuid)                                           from public, anon;
revoke execute on function exposicao_pinturas(uuid)                                            from public, anon;
revoke execute on function exposicoes_pintura_abertas()                                        from public, anon;
grant  execute on function abrir_exposicao_pintura(uuid, timestamptz, timestamptz, timestamptz) to authenticated;
grant  execute on function salvar_pintura(uuid, text[], text)                                  to authenticated;
grant  execute on function apagar_pintura(uuid, uuid)                                          to authenticated;
grant  execute on function votar_pintura(uuid, uuid)                                           to authenticated;
grant  execute on function exposicao_pinturas(uuid)                                            to authenticated;
grant  execute on function exposicoes_pintura_abertas()                                        to authenticated;
