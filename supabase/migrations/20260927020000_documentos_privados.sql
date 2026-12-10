-- Racing Ignition — documentos só para quem tem login
--
-- Espaço privado "documentos" no Storage (ex.: guia "Como funciona o PI",
-- baixado pela tela de Ranking). Qualquer usuário logado lê; ninguém envia
-- pelo site: o arquivo é colocado pelo painel do Supabase.
-- O site baixa por um link assinado de curta duração.

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('documentos', 'documentos', false, 10485760, array['application/pdf'])
on conflict (id) do nothing;

create policy "documentos: usuários logados leem" on storage.objects
  for select to authenticated
  using (bucket_id = 'documentos');
