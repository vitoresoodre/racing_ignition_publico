-- Racing Ignition — foto de perfil e frase de status
--
-- Foto: arquivo no Storage (espaço "avatares"), numa pasta com o id do piloto;
-- o site já envia recortada em 256×256. Cada piloto só mexe na própria pasta.
-- O endereço da foto é público, mas só quem conhece o id do piloto chega nela.
-- Frase: até 80 caracteres, para não quebrar o layout.

alter table piloto
  add column avatar_caminho text,
  add column frase          text check (char_length(frase) <= 80);

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('avatares', 'avatares', true, 1048576, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do nothing;

create policy "avatar: dono lê a própria pasta" on storage.objects
  for select to authenticated
  using (bucket_id = 'avatares' and (storage.foldername(name))[1] = (select auth.uid())::text);
create policy "avatar: dono envia na própria pasta" on storage.objects
  for insert to authenticated
  with check (bucket_id = 'avatares' and (storage.foldername(name))[1] = (select auth.uid())::text);
create policy "avatar: dono troca na própria pasta" on storage.objects
  for update to authenticated
  using (bucket_id = 'avatares' and (storage.foldername(name))[1] = (select auth.uid())::text);
create policy "avatar: dono apaga na própria pasta" on storage.objects
  for delete to authenticated
  using (bucket_id = 'avatares' and (storage.foldername(name))[1] = (select auth.uid())::text);

-- Frase de status do próprio piloto (vazia = sem frase).
create function definir_frase(p_frase text) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_frase text := nullif(btrim(regexp_replace(coalesce(p_frase, ''), '\s+', ' ', 'g')), '');
begin
  if char_length(v_frase) > 80 then
    raise exception 'A frase pode ter no máximo 80 caracteres.';
  end if;
  update piloto set frase = v_frase where id = usuario_atual();
end
$$;

-- Foto do próprio piloto: caminho dentro da pasta dele (null = sem foto).
create function definir_avatar(p_caminho text) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_usuario uuid := usuario_atual();
begin
  if p_caminho is not null and p_caminho not like v_usuario::text || '/%' then
    raise exception 'A foto precisa estar na sua pasta.';
  end if;
  update piloto set avatar_caminho = p_caminho where id = v_usuario;
end
$$;

revoke execute on function definir_frase(text)  from public, anon;
grant  execute on function definir_frase(text)  to authenticated;
revoke execute on function definir_avatar(text) from public, anon;
grant  execute on function definir_avatar(text) to authenticated;
