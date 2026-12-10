-- Racing Ignition — redesenho da tela de perfil (especificação, seção 19)
--
-- 1. Banner do piloto, como o do paddock (18.14): imagem recortada em 10:3
--    (1200 × 360, JPEG, feita no aparelho) ou um fundo pronto, com escurecimento.
--    A frase (até 80) e o nome no GT7 (até 30) já existiam.
-- 2. Espaço "banners-pilotos" no Storage, com uma pasta por piloto (limite de 1 MB
--    por arquivo). Só o dono grava na própria pasta; o administrador pode tudo.
--    O administrador também passa a poder mexer nas fotos de perfil ("avatares").
-- 3. personalizar_perfil grava tudo do "Editar perfil" numa vez, com a validação no
--    servidor. definir_banner_piloto e definir_foto_piloto gravam os caminhos.
--    As três valem para o próprio piloto e, para o administrador, para qualquer um.

alter table piloto
  add column banner_caminho   text,
  add column banner_fundo     text     not null default 'ignicao'
    check (banner_fundo in ('asfalto', 'bandeira', 'ignicao', 'noite', 'zebra')),
  add column banner_escurecer smallint not null default 55 check (banner_escurecer between 0 and 90);

-- ---------------------------------------------------------------------------
-- Funções
-- ---------------------------------------------------------------------------

-- Piloto cujo perfil vai ser mudado: o próprio (null) ou, só para o administrador, outro.
create function alvo_do_perfil(p_piloto uuid) returns uuid
language plpgsql stable security definer set search_path = public as $$
declare
  v_usuario uuid := usuario_atual();
  v_alvo    uuid := coalesce(p_piloto, v_usuario);
begin
  if v_alvo <> v_usuario and not eh_administrador() then
    raise exception 'Só o próprio piloto (ou o administrador) muda este perfil.';
  end if;
  if not exists (select 1 from piloto where id = v_alvo) then
    raise exception 'Piloto não encontrado.';
  end if;
  return v_alvo;
end
$$;

-- Tudo do "Editar perfil" (menos as imagens): nome no GT7, frase e o fundo do banner.
create function personalizar_perfil(
  p_piloto           uuid,
  p_nome_gt7         text,
  p_frase            text,
  p_banner_fundo     text,
  p_banner_escurecer integer
) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_alvo  uuid := alvo_do_perfil(p_piloto);
  v_nome  text := normalizar_nome_gt7(p_nome_gt7);
  v_frase text := nullif(btrim(regexp_replace(coalesce(p_frase, ''), '\s+', ' ', 'g')), '');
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
  if char_length(v_frase) > 80 then
    raise exception 'A frase pode ter no máximo 80 caracteres.';
  end if;
  if p_banner_fundo is null or p_banner_fundo not in ('asfalto', 'bandeira', 'ignicao', 'noite', 'zebra') then
    raise exception 'Fundo do banner inválido.';
  end if;
  if p_banner_escurecer is null or p_banner_escurecer not between 0 and 90 then
    raise exception 'O escurecimento vai de 0 a 90%%.';
  end if;
  update piloto set
    nome_gt7         = v_nome,
    frase            = v_frase,
    banner_fundo     = p_banner_fundo,
    banner_escurecer = p_banner_escurecer
  where id = v_alvo;
end
$$;

-- Banner enviado (null = sem imagem; vale o fundo pronto). Precisa estar na pasta do piloto.
create function definir_banner_piloto(p_piloto uuid, p_caminho text) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_alvo uuid := alvo_do_perfil(p_piloto);
begin
  if p_caminho is not null and (p_caminho not like v_alvo::text || '/%' or char_length(p_caminho) > 200) then
    raise exception 'O banner precisa estar na pasta do piloto.';
  end if;
  update piloto set banner_caminho = p_caminho where id = v_alvo;
end
$$;

-- Foto de perfil (null = sem foto), como definir_avatar, mas também para o administrador.
create function definir_foto_piloto(p_piloto uuid, p_caminho text) returns void
language plpgsql security definer set search_path = public as $$
declare
  v_alvo uuid := alvo_do_perfil(p_piloto);
begin
  if p_caminho is not null and (p_caminho not like v_alvo::text || '/%' or char_length(p_caminho) > 200) then
    raise exception 'A foto precisa estar na pasta do piloto.';
  end if;
  update piloto set avatar_caminho = p_caminho where id = v_alvo;
end
$$;

-- ---------------------------------------------------------------------------
-- Storage
-- ---------------------------------------------------------------------------

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('banners-pilotos', 'banners-pilotos', true, 1048576, array['image/jpeg', 'image/png', 'image/webp'])
on conflict (id) do nothing;

create policy "banner do piloto: dono ou administrador lê" on storage.objects
  for select to authenticated
  using (bucket_id = 'banners-pilotos'
         and ((storage.foldername(name))[1] = (select auth.uid())::text or (select eh_administrador())));
create policy "banner do piloto: dono ou administrador envia" on storage.objects
  for insert to authenticated
  with check (bucket_id = 'banners-pilotos'
              and ((storage.foldername(name))[1] = (select auth.uid())::text or (select eh_administrador())));
create policy "banner do piloto: dono ou administrador troca" on storage.objects
  for update to authenticated
  using (bucket_id = 'banners-pilotos'
         and ((storage.foldername(name))[1] = (select auth.uid())::text or (select eh_administrador())));
create policy "banner do piloto: dono ou administrador apaga" on storage.objects
  for delete to authenticated
  using (bucket_id = 'banners-pilotos'
         and ((storage.foldername(name))[1] = (select auth.uid())::text or (select eh_administrador())));

-- Fotos de perfil: o administrador também mexe em qualquer pasta (o dono já podia).
create policy "avatar: administrador lê" on storage.objects
  for select to authenticated using (bucket_id = 'avatares' and (select eh_administrador()));
create policy "avatar: administrador envia" on storage.objects
  for insert to authenticated with check (bucket_id = 'avatares' and (select eh_administrador()));
create policy "avatar: administrador troca" on storage.objects
  for update to authenticated using (bucket_id = 'avatares' and (select eh_administrador()));
create policy "avatar: administrador apaga" on storage.objects
  for delete to authenticated using (bucket_id = 'avatares' and (select eh_administrador()));

-- ---------------------------------------------------------------------------
-- Permissões das funções (uma a uma)
-- ---------------------------------------------------------------------------

-- Interna
revoke execute on function alvo_do_perfil(uuid)                                  from public, anon, authenticated;

-- Ações do site
revoke execute on function personalizar_perfil(uuid, text, text, text, integer)  from public, anon;
revoke execute on function definir_banner_piloto(uuid, text)                     from public, anon;
revoke execute on function definir_foto_piloto(uuid, text)                       from public, anon;
grant  execute on function personalizar_perfil(uuid, text, text, text, integer)  to authenticated;
grant  execute on function definir_banner_piloto(uuid, text)                     to authenticated;
grant  execute on function definir_foto_piloto(uuid, text)                       to authenticated;
