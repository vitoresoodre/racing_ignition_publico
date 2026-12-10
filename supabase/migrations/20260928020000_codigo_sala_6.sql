-- Racing Ignition — código da sala com no máximo 6 caracteres (limite do GT7)
--
-- Antes aceitava até 40. O gatilho dá a mensagem para a tela; a restrição garante no banco.

alter table lobby_codigo drop constraint lobby_codigo_codigo_check;
alter table lobby_codigo add constraint lobby_codigo_codigo_check check (char_length(codigo) between 1 and 6);

create function validar_codigo_sala() returns trigger
language plpgsql set search_path = public as $$
begin
  if char_length(new.codigo) > 6 then
    raise exception 'O código da sala tem no máximo 6 caracteres (limite do GT7).';
  end if;
  return new;
end
$$;

create trigger validar_codigo_sala
  before insert or update of codigo on lobby_codigo
  for each row execute function validar_codigo_sala();

revoke execute on function validar_codigo_sala() from public, anon, authenticated;
