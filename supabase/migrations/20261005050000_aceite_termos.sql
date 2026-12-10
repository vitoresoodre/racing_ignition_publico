-- Racing Ignition — aceite obrigatório dos termos (seção 28 da especificação)
--
-- Ninguém usa a plataforma sem aceitar os Termos de uso e a Política de privacidade.
-- - Cadastro: o banco recusa conta nova sem `aceite_termos` no metadata
--   (a conta criada pelo administrador, com `criado_pelo_admin`, passa e aceita no 1º login).
-- - Cada aceite fica guardado com as versões e a hora (prova; nunca apagado, nem ao anonimizar).
-- - Versão exigida = parâmetros `termos_versao` e `privacidade_versao`. Subir um deles
--   (mudança relevante) faz todos aceitarem de novo; correção de texto não sobe.
-- - Sem o aceite em dia não se entra em lobby nem na fila (inclui o host ao criar o lobby).
-- - O administrador fica de fora das restrições.

insert into parametros (chave, valor, descricao) values
  ('termos_versao',      1.0, 'Versão dos Termos de uso que precisa estar aceita'),
  ('privacidade_versao', 1.0, 'Versão da Política de privacidade que precisa estar aceita');

create table aceite_termos (
  id                 bigint generated always as identity primary key,
  piloto_id          uuid not null references piloto (id) on delete cascade,
  termos_versao      numeric not null,
  privacidade_versao numeric not null,
  aceito_em          timestamptz not null default now(),
  origem             text not null check (origem in ('cadastro', 'atualizacao'))
);
create index on aceite_termos (piloto_id, aceito_em desc);

alter table aceite_termos enable row level security;
create policy leitura on aceite_termos for select to authenticated
  using (piloto_id = auth.uid() or eh_administrador());

grant select on aceite_termos to authenticated;
grant select, insert, delete on aceite_termos to service_role;

-- O piloto tem as versões exigidas aceitas (administrador sempre).
create function termos_em_dia(p_piloto uuid) returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from piloto where id = p_piloto and papel = 'administrador')
      or exists (select 1 from aceite_termos
                 where piloto_id = p_piloto
                   and termos_versao >= param('termos_versao')
                   and privacidade_versao >= param('privacidade_versao'));
$$;

-- Para o site: o usuário logado precisa aceitar antes de continuar.
create function precisa_aceitar_termos() returns boolean
language sql stable security definer set search_path = public as $$
  select auth.uid() is not null and not termos_em_dia(auth.uid());
$$;

-- O usuário logado aceita as versões atuais.
create function aceitar_termos() returns void
language plpgsql security definer set search_path = public as $$
declare
  v_piloto uuid := usuario_atual();
begin
  if exists (select 1 from aceite_termos
             where piloto_id = v_piloto
               and termos_versao >= param('termos_versao')
               and privacidade_versao >= param('privacidade_versao')) then
    return;  -- já aceito (clique repetido)
  end if;
  insert into aceite_termos (piloto_id, termos_versao, privacidade_versao, origem)
  values (v_piloto, param('termos_versao'), param('privacidade_versao'), 'atualizacao');
end
$$;

-- Cadastro: cria o piloto (erros de ID da PSN primeiro) e registra o aceite.
create or replace function criar_piloto() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into piloto (id, psn_id, nome_gt7, pi)
  values (new.id, trim(new.raw_user_meta_data ->> 'psn_id'),
          normalizar_nome_gt7(new.raw_user_meta_data ->> 'nome_gt7'), param('pi_inicial'));

  if coalesce((new.raw_user_meta_data ->> 'aceite_termos')::boolean, false) then
    insert into aceite_termos (piloto_id, termos_versao, privacidade_versao, origem)
    values (new.id, param('termos_versao'), param('privacidade_versao'), 'cadastro');
  elsif not coalesce((new.raw_user_meta_data ->> 'criado_pelo_admin')::boolean, false) then
    raise exception 'Para criar a conta, aceite os Termos de uso e a Política de privacidade.';
  end if;
  return new;
end
$$;

-- Sem o aceite em dia, o próprio piloto não entra no grid nem na fila.
-- Só confere quem age por si (o relógio e a troca de host do paddock não travam).
create function exigir_aceite_termos() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.situacao in ('grid', 'fila')
     and (tg_op = 'INSERT' or old.situacao not in ('grid', 'fila'))
     and new.piloto_id = auth.uid()
     and not termos_em_dia(new.piloto_id) then
    raise exception 'Aceite os Termos de uso e a Política de privacidade antes de entrar em um lobby.';
  end if;
  return new;
end
$$;

create trigger exigir_aceite_termos
  before insert or update of situacao on inscricao
  for each row execute function exigir_aceite_termos();

revoke execute on function termos_em_dia(uuid)          from public, anon, authenticated;
revoke execute on function precisa_aceitar_termos()     from public, anon;
grant  execute on function precisa_aceitar_termos()     to authenticated;
revoke execute on function aceitar_termos()             from public, anon;
grant  execute on function aceitar_termos()             to authenticated;
revoke execute on function exigir_aceite_termos()       from public, anon, authenticated;
