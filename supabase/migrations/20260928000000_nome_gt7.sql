-- Racing Ignition — nome do piloto no GT7
--
-- O nome que aparece na tela de resultado do GT7 pode ser diferente do ID da PSN.
-- O host usa qualquer um dos dois no CSV; o site reconhece o piloto pelos dois.
-- Obrigatório no cadastro (o site exige). Contas antigas ficam sem até preencherem:
-- o site pede logo após o login, e sem ele não se entra em lobby nem na fila.
-- Pode repetir entre contas (só o ID da PSN é único).
-- Sem ; , tab ou quebra de linha, que atrapalhariam o CSV.

alter table piloto
  add column nome_gt7 text
    check (char_length(nome_gt7) between 1 and 30 and nome_gt7 !~ '[;,[:cntrl:]]' and nome_gt7 = btrim(nome_gt7));

-- Espaços repetidos viram um; vazio = null.
create function normalizar_nome_gt7(p_nome text) returns text
language sql immutable set search_path = public as $$
  select nullif(btrim(regexp_replace(coalesce(p_nome, ''), '\s+', ' ', 'g')), '');
$$;

-- Cadastro: o nome do GT7 também vem do metadata.
create or replace function criar_piloto() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  insert into piloto (id, psn_id, nome_gt7, pi)
  values (new.id, trim(new.raw_user_meta_data ->> 'psn_id'),
          normalizar_nome_gt7(new.raw_user_meta_data ->> 'nome_gt7'), param('pi_inicial'));
  return new;
end
$$;

-- Nome do GT7 do próprio piloto.
create function definir_nome_gt7(p_nome text) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_nome text := normalizar_nome_gt7(p_nome);
begin
  if v_nome is null then
    raise exception 'Informe o seu nome no GT7.';
  end if;
  if char_length(v_nome) > 30 then
    raise exception 'O nome no GT7 pode ter no máximo 30 caracteres.';
  end if;
  if v_nome ~ '[;,]' then
    raise exception 'O nome no GT7 não pode ter ponto e vírgula nem vírgula.';
  end if;
  update piloto set nome_gt7 = v_nome where id = usuario_atual();
end
$$;

-- Sem nome do GT7 não se entra no grid nem na fila (inclui o host ao criar o lobby).
create function exigir_nome_gt7() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.situacao in ('grid', 'fila')
     and (tg_op = 'INSERT' or old.situacao not in ('grid', 'fila'))
     and exists (select 1 from piloto where id = new.piloto_id and nome_gt7 is null) then
    raise exception 'Informe o seu nome no GT7 no perfil antes de entrar em um lobby.';
  end if;
  return new;
end
$$;

create trigger exigir_nome_gt7
  before insert or update of situacao on inscricao
  for each row execute function exigir_nome_gt7();

revoke execute on function normalizar_nome_gt7(text) from public, anon, authenticated;
revoke execute on function definir_nome_gt7(text)    from public, anon;
grant  execute on function definir_nome_gt7(text)    to authenticated;
revoke execute on function exigir_nome_gt7()         from public, anon, authenticated;
